class_name Net
extends Node
## A room of players who drive together. Two ways to meet: the same Wi-Fi or hotspot (ENet, the host
## passes everything on) and the internet (a public MQTT broker; the room code is part of the topic).
## Above the transport both look the same: small binary packets, checked before anybody uses them.

signal opened                              ## In a room; the host's weather is known.
signal closed(why: String)                 ## Not in a room any more; `why` is a text to show.
signal joined(id: int)
signal left(id: int)
signal shift_called                        ## The host starts a shift for the whole room.
signal host_changed                        ## New weather, clock or shared destination.

enum {OFF, OPENING, OPEN}
enum {STATE = 1, INFO = 2, BYE = 3, JOB = 4}

const MAGIC := 0xB5
const VERSION := 3
const MAX_PLAYERS := 8
const PORT := 24690
const BEACON_PORT := 24691
const BEACON := "UBSIM1"
const TIMEOUT := 12.0
const LETTERS := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
## The first letter of a room code says which broker the room is on.
const BROKERS := {
	"A": ["wss://broker.emqx.io:8084/mqtt"],
	"B": ["wss://broker.hivemq.com:8884/mqtt"],
	"C": ["wss://test.mosquitto.org:8081/mqtt"],
}

class Peer:
	var id := 0
	var name := ""
	var color := Color.WHITE
	var accent := Color.WHITE
	var metallic := 0.5
	var horn := 0
	var body := 0                ## Place in Bodies.NAMES
	var host := false
	var heard := 0.0
	var shots: Array = []        ## Snapshots [local time, pos: Vector2, yaw, speed m/s, steer, flags, riders]
	var offset := INF            ## Local clock minus the sender's, as low as seen: the least delayed packets.
	var stamp := -1
	var job := {}                ## Career shift, see send_job(); empty before the first one

var phase := OFF
var online := false
var hosting := false
var code := ""
var me := 0
var peers := {}                  ## id -> Peer, only players whose name and bus are known
var profile := Peer.new()        ## This player, set by the game before entering a room.
var look := 0                    ## Decided by the host
var clock := -1.0
var goal := -1
var job := {}                    ## This player's shift, written by the game
var call_ := {}                  ## The host's current one: line, run, seed
var career := false              ## The room drives career shifts
var found := {}                  ## Games heard on the Wi-Fi: address -> [name, players, seen]
var brokers := BROKERS           ## Replaced by the test.
var _enet: ENetMultiplayerPeer
var _mqtt: Mqtt
var _ears: PacketPeerUDP
var _listening := false
var _ears_wait := 0.0
var _mouth: PacketPeerUDP
var _peek := {}                  ## Senders known only by position so far
var _info := 0.0
var _beacon := 0.0
var _wait := 0.0
var _heard_host := false
var _full := false
var _retry := 0
var _again := 0.0
var _budget := {}

static func now() -> float:
	return Time.get_ticks_usec() * 1e-6

# --- Rooms -----------------------------------------------------------------

func host_lan() -> bool:
	leave()
	_enet = ENetMultiplayerPeer.new()
	if _enet.create_server(PORT, MAX_PLAYERS - 1) != OK:
		_enet = null
		return false
	_enet.peer_disconnected.connect(_gone)
	online = false
	hosting = true
	me = 1
	code = my_address()
	_mouth = PacketPeerUDP.new()
	_mouth.set_broadcast_enabled(true)
	phase = OPEN
	return true

func join_lan(address: String) -> bool:
	leave()
	if not address.is_valid_ip_address():
		return false
	_enet = ENetMultiplayerPeer.new()
	if _enet.create_client(address, PORT) != OK:
		_enet = null
		return false
	online = false
	hosting = false
	me = _enet.get_unique_id()
	code = address
	_start_wait(8.0)
	return true

func host_online() -> void:
	leave()
	online = true
	hosting = true
	_retry = 0
	_open_broker(0)

func join_online(room: String) -> bool:
	leave()
	room = clean_code(room)
	if room.length() != 6 or not brokers.has(room[0]):
		return false
	online = true
	hosting = false
	code = room
	me = randi_range(2, 0x7FFFFFFF)
	_connect_broker()
	_start_wait(14.0)
	return true

func leave() -> void:
	if phase != OFF:
		_send(BYE, PackedByteArray())
		if _enet and _enet.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			_enet.poll()
	if _enet:
		if _enet.peer_disconnected.is_connected(_gone):
			_enet.peer_disconnected.disconnect(_gone)
		_enet.close()
	if _mqtt:
		_mqtt.close()
	if _mouth:
		_mouth.close()
	_enet = null
	_mqtt = null
	_mouth = null
	phase = OFF
	hosting = false
	peers = {}
	_peek = {}
	job = {}
	call_ = {}
	career = false
	_budget = {}
	_heard_host = false
	_again = 0.0
	_retry = 0
	look = 0
	clock = -1.0
	goal = -1

func _start_wait(seconds: float) -> void:
	phase = OPENING
	_heard_host = false
	_full = false
	_wait = seconds

func _open_broker(i: int) -> void:
	var keys := brokers.keys()
	if i >= keys.size():
		_fail("No internet connection")
		return
	code = keys[i]
	for k in 5:
		code += LETTERS[randi() % LETTERS.length()]
	me = 1
	_connect_broker()
	_start_wait(7.0)

func _connect_broker() -> void:
	_mqtt = Mqtt.new()
	_mqtt.open(brokers[code[0]][0], "ubsim/1/%s" % code, me, _packet(BYE, PackedByteArray()))

func _fail(why: String) -> void:
	leave()
	closed.emit(why)

## Capitals and digits only; easily confused characters are read as the one that codes use.
static func clean_code(s: String) -> String:
	var out := ""
	for c in s.to_upper().replace("O", "Q").replace("0", "Q").replace("I", "J").replace("1", "J"):
		if LETTERS.contains(c):
			out += c
	return out.left(6)

## A name other players may see: no control characters, no line breaks, short.
static func clean_name(s: String) -> String:
	var out := ""
	for c in s.strip_edges():
		var u := c.unicode_at(0)
		if u >= 32 and not (u >= 0x7F and u < 0xA0) and not (u >= 0x200B and u <= 0x200F) and not (u >= 0x2028 and u <= 0x202E) and not (u >= 0x2060 and u <= 0x206F) and u != 0xFEFF:
			out += c
	return out.left(14)

## The address others on the same Wi-Fi or hotspot can type in.
static func my_address() -> String:
	var best := ""
	for a in IP.get_local_addresses():
		if a.count(".") != 3 or a.begins_with("127.") or a.begins_with("169.254."):
			continue
		if a.begins_with("192.168.") or best == "":
			best = a
	return best

# --- Finding games on the Wi-Fi --------------------------------------------

func listen(on: bool) -> void:
	_listening = on
	_ears_wait = 1.0
	if on and _ears == null:
		_ears = PacketPeerUDP.new()
		_ears.set_broadcast_enabled(true)   # On Android this also lets broadcasts through the Wi-Fi filter.
		if _ears.bind(BEACON_PORT) != OK:
			_ears = null
	elif not on and _ears:
		_ears.close()
		_ears = null
	found = {}

func _hear_beacons() -> void:
	for i in 32:
		if _ears.get_available_packet_count() == 0:
			break
		var p := _ears.get_packet()
		var from := _ears.get_packet_ip()
		if p.size() > 120 or not from.is_valid_ip_address():
			continue
		var t := p.get_string_from_utf8().split("\t")
		if t.size() == 3 and t[0] == BEACON and t[1].is_valid_int() and (found.has(from) or found.size() < 12):
			found[from] = [clean_name(t[2]), clampi(t[1].to_int(), 1, MAX_PLAYERS), now()]
	for a: String in found.keys():
		if now() - found[a][2] > 4.0:
			found.erase(a)

func _send_beacon() -> void:
	var p := ("%s\t%d\t%s" % [BEACON, peers.size() + 1, profile.name]).to_utf8_buffer()
	var to := ["255.255.255.255", "127.0.0.1"]
	for a in IP.get_local_addresses():   # Hotspots often drop the global address but not that of the subnet.
		if a.count(".") == 3 and not a.begins_with("127."):
			to.append(a.get_slice(".", 0) + "." + a.get_slice(".", 1) + "." + a.get_slice(".", 2) + ".255")
	for a: String in to:
		_mouth.set_dest_address(a, BEACON_PORT)
		_mouth.put_packet(p)

# --- Packets ---------------------------------------------------------------

func _packet(type: int, body: PackedByteArray) -> PackedByteArray:
	var p := PackedByteArray([MAGIC, VERSION, type, 0, 0, 0, 0])
	p.encode_u32(3, me)
	p.append_array(body)
	return p

func _send(type: int, body: PackedByteArray) -> void:
	var p := _packet(type, body)
	if _mqtt and _mqtt.ready:
		_mqtt.publish(p)
	elif _enet and _enet.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_put(p, 0 if hosting else 1, type != STATE)

func _put(p: PackedByteArray, to: int, sure: bool) -> void:
	_enet.set_target_peer(to)
	_enet.transfer_mode = MultiplayerPeer.TRANSFER_MODE_RELIABLE if sure else MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED
	_enet.put_packet(p)

## flags: 1 head lamps, 2 brake, 4 left, 8 right, 16 door, 32 horn, 64 wipers, 128 moved at once (no gliding)
func send_state(at: Vector2, yaw: float, speed: float, steer: float, flags: int, riders: int) -> void:
	var b := PackedByteArray()
	b.resize(21)
	b.encode_u32(0, Time.get_ticks_msec() & 0xFFFFFFFF)
	b.encode_float(4, at.x)
	b.encode_float(8, at.y)
	b.encode_half(12, wrapf(yaw, -PI, PI))
	b.encode_half(14, speed)
	b.encode_half(16, steer)
	b.encode_u16(18, flags)
	b.encode_u8(20, clampi(riders, 0, 255))
	_send(STATE, b)

func send_info() -> void:
	_info = 2.0 if phase == OPEN else 0.7
	var n := profile.name.to_utf8_buffer()
	var b := PackedByteArray([int(hosting), profile.color.r8, profile.color.g8, profile.color.b8, profile.accent.r8, profile.accent.g8, profile.accent.b8, int(profile.metallic * 255.0), profile.horn | profile.body << 4, look, goal & 0xFF, 0, 0, 0])
	b.encode_half(11, clock)
	if hosting:   # Who is in, so that a newcomer knows whether there was room for one more.
		b[13] = peers.size()
		for id: int in peers:
			b.resize(b.size() + 4)
			b.encode_u32(b.size() - 4, id)
	b.append_array(n)
	_send(INFO, b)

## state: 0 no shift yet, 1 on the road, 2 finished. The host's line, run and seed are the ones everybody drives.
func send_job() -> void:
	if not career:
		return
	var b := PackedByteArray()
	b.resize(13)
	b[0] = job.get("line", 0)
	b[1] = job.get("run", 0)
	b.encode_u16(2, job.get("seed", 0))
	b[4] = job.get("state", 0)
	b[5] = job.get("stop", 0)
	b.encode_u16(6, clampi(job.get("carried", 0), 0, 65535))
	b.encode_u16(8, clampi(job.get("pay", 0), 0, 65535))
	b[10] = clampi(roundi(job.get("stars", 0.0) * 10.0), 0, 50)
	b[11] = clampi(job.get("rank", 0), 0, 255)
	b[12] = 0
	_send(JOB, b)

func _take_job(id: int, b: PackedByteArray) -> void:
	if b.size() != 13 or not peers.has(id) or b[0] >= Career.lines.size() or b[4] > 2:
		return
	var q: Peer = peers[id]
	q.heard = now()
	q.job = {"line": b[0], "run": b[1], "seed": b.decode_u16(2), "state": b[4], "stop": mini(b[5], Career.lines[b[0]]["stops"].size()), "carried": b.decode_u16(6), "pay": b.decode_u16(8), "stars": minf(b[10] / 10.0, 5.0), "rank": mini(b[11], Career.ranks.size() - 1)}
	if q.host and not hosting:
		career = true
		if b[4] == 1 and b[1] != 0 and call_.get("run", 0) != b[1]:
			call_ = q.job
			shift_called.emit()

func _take(p: PackedByteArray, from: int) -> void:
	if p.size() < 7 or p.size() > 128 or p[0] != MAGIC or p[1] != VERSION:
		return
	var id := p.decode_u32(3)
	if id == me or id == 0 or (from != 0 and id != from):
		return
	# Nobody needs more than this; the rest of a flood is dropped.
	var use: Array = _budget.get(id, [now(), 0])
	if now() - use[0] > 1.0:
		use = [now(), 0]
	use[1] += 1
	if _budget.size() < 64 or _budget.has(id):
		_budget[id] = use
	if use[1] > 60:
		return
	var b := p.slice(7)
	match p[2]:
		STATE: _take_state(id, b)
		INFO: _take_info(id, b)
		JOB: _take_job(id, b)
		BYE: _gone(id)

func _take_state(id: int, b: PackedByteArray) -> void:
	if b.size() != 21 or not peers.has(id):
		return
	var q: Peer = peers[id]
	var at := Vector2(b.decode_float(4), b.decode_float(8))
	var yaw := b.decode_half(12)
	var speed := b.decode_half(14)
	var steer := b.decode_half(16)
	if not (at.is_finite() and is_finite(yaw) and is_finite(speed) and is_finite(steer)) or absf(at.x) > 20000.0 or absf(at.y) > 20000.0:
		return
	var stamp := b.decode_u32(0)
	if q.stamp >= 0 and stamp <= q.stamp and q.stamp - stamp < 5000:
		return
	q.stamp = stamp
	q.heard = now()
	var t := stamp * 0.001
	var gap := now() - t
	q.offset = gap if absf(gap - q.offset) > 3.0 or q.offset == INF else minf(q.offset + 0.0015, gap)
	q.shots.append([t, at, yaw, clampf(speed, -10.0, 35.0), clampf(steer, -0.8, 0.8), b.decode_u16(18), mini(b.decode_u8(20), 60)])
	if q.shots.size() > 24:
		q.shots.pop_front()

func _take_info(id: int, b: PackedByteArray) -> void:
	if b.size() < 14 or b[13] >= MAX_PLAYERS or b.size() < 14 + b[13] * 4:
		return
	var is_host := b[0] == 1 and id == 1   # Only the room's founder has number 1.
	var fresh := not peers.has(id)
	if fresh and peers.size() >= MAX_PLAYERS - 1:
		if hosting or not is_host:
			return
		peers.erase(peers.keys()[0])
	var q: Peer = Peer.new() if fresh else peers[id]
	q.id = id
	q.host = is_host
	q.heard = now()
	q.color = Color8(b[1], b[2], b[3])
	q.accent = Color8(b[4], b[5], b[6])
	q.metallic = b[7] / 255.0
	q.horn = (b[8] & 15) % 4
	q.body = (b[8] >> 4) % Bodies.NAMES.size()
	q.name = clean_name(b.slice(14 + b[13] * 4).get_string_from_utf8())
	if q.name == "":
		q.name = "Driver"
	peers[id] = q
	if is_host and not hosting:
		var c := b.decode_half(11)
		c = clampf(c, -1.0, 24.0) if is_finite(c) else -1.0
		var g := -1 if b[10] == 255 else int(b[10])
		if phase == OPENING:
			var inside := false
			for i in b[13]:
				inside = inside or b.decode_u32(14 + i * 4) == me
			_full = b[13] >= MAX_PLAYERS - 1 and not inside
			if not inside:
				peers[id] = q
				return
		var changed := not _heard_host or look != b[9] or goal != g
		look = b[9]
		goal = g
		clock = c
		_heard_host = true
		if changed and phase == OPEN:
			host_changed.emit()
	if fresh:
		send_info()   # So the newcomer knows everybody at once.
		send_job()
		joined.emit(id)

func _gone(id: int) -> void:
	if not peers.has(id):
		return
	var was_host: bool = peers[id].host
	left.emit(id)
	peers.erase(id)
	if was_host and not hosting:
		_fail("The host closed the room")

# --- Every frame -----------------------------------------------------------

func _process(delta: float) -> void:
	if _ears:
		_hear_beacons()
	elif _listening:   # The port was taken; try again now and then.
		_ears_wait -= delta
		if _ears_wait <= 0.0:
			listen(true)
	if phase == OFF:
		return
	if _enet:
		_poll_lan()
	elif online:
		_poll_online(delta)
	if phase == OFF:
		return
	_info -= delta
	if _info <= 0.0:
		send_info()
		send_job()
	if _mouth:
		_beacon -= delta
		if _beacon <= 0.0:
			_beacon = 1.0
			_send_beacon()
	for id: int in peers.keys():
		if peers.has(id) and now() - peers[id].heard > TIMEOUT:
			_gone(id)
	if phase == OPENING:
		_wait -= delta
		if _heard_host:
			phase = OPEN
			opened.emit()
		elif _wait <= 0.0:
			if hosting:
				_mqtt.close()
				_open_broker(brokers.keys().find(code[0]) + 1)
			else:
				_fail("The room is full" if _full else "Room not found")

func _poll_lan() -> void:
	_enet.poll()
	if _enet.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
		_fail("Room not found" if phase == OPENING else "Connection lost")
		return
	for i in 256:
		if _enet == null or _enet.get_available_packet_count() == 0:
			return
		var from := _enet.get_packet_peer()
		var sure := _enet.get_packet_mode() == MultiplayerPeer.TRANSFER_MODE_RELIABLE
		var p := _enet.get_packet()
		if hosting:
			if p.size() < 7 or p.size() > 128 or p.decode_u32(3) != from:
				continue
			for id: int in peers:
				if id != from:
					_put(p, id, sure)
			_take(p, from)
		else:
			_take(p, 0)   # The host vouches for the sender.

func _poll_online(delta: float) -> void:
	if _mqtt == null:
		_again -= delta
		if _again <= 0.0:
			_connect_broker()
		return
	_mqtt.poll(delta)
	if _mqtt.lost:
		_mqtt = null
		if phase == OPENING:
			if hosting:
				_open_broker(brokers.keys().find(code[0]) + 1)
			else:
				_fail("No internet connection")
		elif _retry < 3:
			_retry += 1
			_again = 1.5 * _retry
			for q: Peer in peers.values():
				q.heard = now() + 6.0
		else:
			_fail("Connection lost")
		return
	if _mqtt.ready:
		if _mqtt.fresh:
			_mqtt.fresh = false
			send_info()
			if phase == OPENING and hosting:
				phase = OPEN
				opened.emit()
		_retry = 0
	while _mqtt and not _mqtt.inbox.is_empty():
		var m: Array = _mqtt.inbox.pop_front()
		_take(m[1], m[0])

# --- Where another bus is right now ----------------------------------------

## The bus of a player a moment ago, so that there is always a newer packet to glide towards.
## Returns [pos, yaw, speed, steer, flags, riders] or an empty array.
func sample(q: Peer) -> Array:
	if q.shots.is_empty():
		return []
	var t := now() - q.offset - (0.28 if online else 0.13)
	var s := q.shots
	while s.size() > 2 and s[1][0] <= t:
		s.pop_front()
	var a: Array = s[0]
	if s.size() > 1 and t >= a[0]:
		var b: Array = s[1]
		if b[5] & 128 or a[1].distance_to(b[1]) > 25.0:
			a = b if t >= b[0] else a
			return [a[1], a[2], a[3], a[4], a[5], a[6]]
		if t <= b[0]:
			var k: float = (t - a[0]) / maxf(b[0] - a[0], 0.001)
			return [(a[1] as Vector2).lerp(b[1], k), lerp_angle(a[2], b[2], k), lerpf(a[3], b[3], k), lerpf(a[4], b[4], k), b[5], b[6]]
		a = b
	# Nothing newer: roll on for a moment along the last course, then stand still.
	var late := clampf(t - a[0], 0.0, 0.6)
	var yaw: float = a[2] - a[3] / Bodies.of(Bodies.NAMES[q.body])["wheelbase"] * tan(a[4]) * late
	return [a[1] + Vector2(-sin(yaw), -cos(yaw)) * a[3] * late, yaw, a[3] if late < 0.6 else 0.0, a[4], a[5], a[6]]

func _exit_tree() -> void:
	leave()
	listen(false)


## Just enough of MQTT 3.1.1 over a WebSocket: connect, one subscription, publish at QoS 0.
class Mqtt:
	const LIMIT := 4096

	var ready := false
	var fresh := false
	var lost := false
	var inbox: Array = []          ## [sender from the topic, payload]
	var _ws := WebSocketPeer.new()
	var _topic := ""
	var _id := 0
	var _will := PackedByteArray()
	var _asked := false
	var _ping := 20.0
	var _buf := PackedByteArray()

	func open(url: String, topic: String, id: int, will: PackedByteArray) -> void:
		_topic = topic
		_id = id
		_will = will
		_ws.supported_protocols = PackedStringArray(["mqtt"])
		_ws.inbound_buffer_size = 1 << 17
		if _ws.connect_to_url(url) != OK:
			lost = true

	## Without MQTT's own goodbye: the broker then still delivers the farewell given at the start.
	func close() -> void:
		if _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
			_ws.close()
			_ws.poll()

	func publish(p: PackedByteArray) -> void:
		_ws.send(_frame(0x30, _text("%s/%d" % [_topic, _id]) + p))

	func _text(s: String) -> PackedByteArray:
		return _blob(s.to_utf8_buffer())

	func _blob(b: PackedByteArray) -> PackedByteArray:
		return PackedByteArray([b.size() >> 8, b.size() & 255]) + b

	func _frame(head: int, body: PackedByteArray) -> PackedByteArray:
		var out := PackedByteArray([head])
		var n := body.size()
		while true:
			var d := n & 127
			n >>= 7
			out.append(d | (128 if n > 0 else 0))
			if n == 0:
				break
		return out + body

	func poll(delta: float) -> void:
		if lost:
			return
		_ws.poll()
		match _ws.get_ready_state():
			WebSocketPeer.STATE_CLOSED:
				lost = true
				ready = false
				return
			WebSocketPeer.STATE_OPEN: pass
			_: return
		if not _asked:
			_asked = true
			# Clean session, with a farewell the broker sends for us should the connection break.
			var body := _text("MQTT") + PackedByteArray([4, 2 | 4, 0, 30])
			body += _text("ubs%08x%08x" % [randi(), randi()]) + _text("%s/%d" % [_topic, _id]) + _blob(_will)
			_ws.send(_frame(0x10, body))
		_ping -= delta
		if _ping <= 0.0 and ready:
			_ping = 20.0
			_ws.send(PackedByteArray([0xC0, 0]))
		while _ws.get_available_packet_count() > 0:
			_buf.append_array(_ws.get_packet())
		_read()

	func _read() -> void:
		var at := 0
		while _buf.size() - at >= 2:
			var n := 0
			var i := at + 1
			var shift := 0
			var whole := false
			while i < _buf.size() and shift < 28:
				n |= (_buf[i] & 127) << shift
				shift += 7
				i += 1
				if _buf[i - 1] < 128:
					whole = true
					break
			if n > LIMIT or (not whole and shift >= 28):   # Not from us; do not trust the rest either.
				lost = true
				ready = false
				_ws.close()
				return
			if not whole or _buf.size() - i < n:
				break
			_handle(_buf[at] >> 4, _buf.slice(i, i + n), (_buf[at] >> 1) & 3)
			if lost:
				return
			at = i + n
		_buf = _buf.slice(at)

	func _handle(kind: int, b: PackedByteArray, qos: int) -> void:
		match kind:
			2:   # Connected, or refused
				if b.size() < 2 or b[1] != 0:
					lost = true
					_ws.close()
					return
				_ws.send(_frame(0x82, PackedByteArray([0, 1]) + _text(_topic + "/+") + PackedByteArray([0])))
			9:   # Subscribed, or refused
				if b.size() < 3 or b[2] == 0x80:
					lost = true
					_ws.close()
					return
				ready = true
				fresh = true
			3:
				if b.size() < 2:
					return
				var n := (b[0] << 8) | b[1]
				var start := 2 + n + (2 if qos > 0 else 0)
				if start > b.size() or inbox.size() > 400:
					return
				var tail := b.slice(2, 2 + n).get_string_from_utf8().get_slice("/", 3)
				if tail.is_valid_int():
					inbox.append([tail.to_int(), b.slice(start)])
