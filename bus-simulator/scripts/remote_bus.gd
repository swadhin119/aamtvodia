class_name RemoteBus
extends BusController
## Another player's bus: same model, but it follows the packets of its driver instead of the pedals.

const SOLID_WIDTH := 2.75

var net: Net
var peer: Net.Peer
var solid := false               ## Starts as a ghost; becomes solid once it stands clear of the player's bus.
var speed := 0.0
var course := Vector2.UP
var _tag: Label3D
var _engine: AudioStreamPlayer3D
var _klaxon: AudioStreamPlayer3D
var _shown := false

func setup_remote(p_world: BusWorld, p_net: Net, p: Net.Peer) -> void:
	world = p_world
	net = p_net
	peer = p
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	use_body(Bodies.NAMES[p.body])
	_build()
	_cockpit.visible = false
	_probe.visible = false
	for g: GeometryInstance3D in _body.find_children("*", "GeometryInstance3D", true, false):
		if g.name in ["cabin"] or g is MultiMeshInstance3D:
			g.visibility_range_end = 70.0
			g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	collision_layer = 0
	visible = false
	_tag = Label3D.new()
	_tag.font = load("res://assets/fonts/Rajdhani-Bold.ttf")
	_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_tag.fixed_size = true
	_tag.pixel_size = 0.0011
	_tag.font_size = 40
	_tag.outline_size = 12
	_tag.outline_modulate = Color(0.03, 0.05, 0.08, 0.9)
	_tag.position = Vector3(0, shape["tall"] + 0.8, 0)
	_tag.visibility_range_end = 350.0
	add_child(_tag)
	_engine = Sounds.spot(self, "diesel_950_off", shape["engine"], "World", 8.0, 140.0)
	_klaxon = Sounds.spot(self, BusAudio.HORNS[0], Vector3(0, 0.9, 0.2 - shape["half"]), "World", 24.0, 420.0)
	refresh()

## Name and colours, which may change while driving together.
func refresh() -> void:
	_tag.text = peer.name
	_tag.modulate = peer.color.lerp(Color.WHITE, 0.65)
	paint(peer.color, peer.accent, peer.metallic)
	set_board(peer.name)

func set_headlights(on: bool) -> void:
	super(on)
	# Real lamps are kept for the player's own bus; phones can only draw a few.
	for s in _spots:
		s.visible = false
	_cabin_light.visible = false

func become_ghost() -> void:
	solid = false
	collision_layer = 0

func _physics_process(delta: float) -> void:
	var s := net.sample(peer)
	if s.is_empty():
		return
	var at: Vector2 = s[0]
	var jump := not _shown or at.distance_to(Vector2(global_position.x, global_position.z)) > 12.0
	if jump:
		_shown = true
		visible = true
		place(Transform3D(Basis(Vector3.UP, s[1]), Vector3(at.x, 0, at.y)))
		become_ghost()
	speed = s[2]
	steer_angle = s[3]
	var flags: int = s[4]
	global_basis = Basis(Vector3.UP, s[1])
	global_position = Vector3(at.x, global_position.y, at.y)
	course = Vector2(-global_basis.z.x, -global_basis.z.z)
	velocity = Vector3(course.x, 0, course.y) * speed
	current_speed_kmh = speed * 3.6
	var accel := clampf((speed - _last_v) / delta, -8.0, 4.0)
	_read_ground()
	_suspend(delta, accel if not jump else 0.0, speed * speed / wheelbase * tan(steer_angle))
	_last_v = speed
	if headlights != bool(flags & 1):
		set_headlights(bool(flags & 1))
	_was_braking = bool(flags & 2)
	signal_side = 2 if flags & 12 == 12 else -1 if flags & 4 else 1 if flags & 8 else 0
	_signal_t += delta
	signal_lit = signal_side != 0 and fmod(_signal_t, 0.72) < 0.38
	door_open = bool(flags & 16)
	wipers = bool(flags & 64)
	if riders != mini(s[5], seats):
		set_riders(mini(s[5], seats))
	_update_visuals(delta, speed)
	Sounds.level(_engine, 0.55 + 0.35 * clampf(absf(speed) / 15.0, 0.0, 1.0), shape["pitch"] * 0.75 + 0.9 * fmod(clampf(absf(speed) / 24.0, 0.0, 1.0) * 3.0, 1.0) * 0.5 + 0.3 * clampf(absf(speed) / 24.0, 0.0, 1.0))
	var horn := bool(flags & 32)
	if horn and not _klaxon.playing:
		_klaxon.stream = Sounds.get_wav(BusAudio.HORNS[peer.horn])
		_klaxon.play()
	elif not horn and _klaxon.playing and peer.horn != 3:
		_klaxon.stop()

## Turns solid when nothing overlaps any more, judged from the player's bus.
func settle(own: BusController) -> void:
	if solid or not _shown:
		return
	for pair: Array in [[self, own], [own, self]]:
		var r: Vector3 = (pair[0] as Node3D).global_transform.affine_inverse() * (pair[1] as Node3D).global_position
		var turn := absf(sin((pair[0] as Node3D).global_rotation.y - (pair[1] as Node3D).global_rotation.y))
		if absf(r.x) > SOLID_WIDTH + turn * 5.0 or absf(r.z) > shape["half"] + own.shape["half"] + 0.3:
			solid = true
			collision_layer = 1
			return
