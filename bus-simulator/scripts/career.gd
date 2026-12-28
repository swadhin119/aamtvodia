class_name Career
extends RefCounted
## The player's own bus company: rank, stars, diesel, wear, hired drivers, the bank, insurance,
## the second-hand market and the lines they may drive.

const DIESEL := 12              ## ₹ per percent of a tank
const REPAIR := 15              ## ₹ per percent of condition, at least
const PER_KM := 3.0             ## Percent of a tank
const PUMP := 10                ## ₹ per percent of a tank at a fuel station on the road
## Parts that wear, in the order of the workshop's list: ₹ per percent and percent lost per km.
const PARTS := {"oil": [5, 1.7], "tyres": [8, 1.0], "brakes": [7, 0.9], "clean": [1, 4.0]}
const WAGE_RANK := 3            ## Rank from which others can be hired
const MAX_CREW := 5
const CREW_INCOME := 180        ## ₹ each driver brings in while one shift is driven
const SPARE_INCOME := 150       ## More for a driver who has one of the player's other buses
const MAX_FLEET := 8
const TERMS := [[10, 0.10], [20, 0.18]]   ## Shifts to pay back, flat interest
const LATE_FEE := 0.05          ## Of the missing part of an instalment
const PATIENCE := 3             ## Instalments missed in a row before the bank takes a bus
const DOWN := 0.2               ## Own share when a bus is bought on a loan
const PREMIUM := 60             ## ₹ per shift
const COVER := 0.75             ## Share of fines and damage the insurance bears
const MARKET_SHIFTS := 3        ## The offers change this often
const PAINTS := ["7a2a22", "2d4a6b", "b8b2a2", "2f5a45", "a86a2a", "55504a", "8f8f94"]
const WEATHER := ["day", "day", "sunset", "rain", "day", "night", "day", "night_rain"]

static var ranks: Array = []
static var lines: Array = []

var xp := 0
var day := 1
var trips := 0
var carried := 0
var earned := 0
var stars := 4.0                ## Average of the last shifts
var fuel: float:                ## Of the bus in use, as is `condition`
	get: return car()["fuel"]
	set(v): car()["fuel"] = clampf(v, 0.0, 100.0)
var condition: float:
	get: return car()["condition"]
	set(v): car()["condition"] = clampf(v, 0.0, 100.0)
var oil: float:                 ## Old oil lets the engine wear three times as fast.
	get: return car()["oil"]
	set(v): car()["oil"] = clampf(v, 0.0, 100.0)
var tyres: float:
	get: return car()["tyres"]
	set(v): car()["tyres"] = clampf(v, 0.0, 100.0)
var brakes: float:
	get: return car()["brakes"]
	set(v): car()["brakes"] = clampf(v, 0.0, 100.0)
var clean: float:
	get: return car()["clean"]
	set(v): car()["clean"] = clampf(v, 0.0, 100.0)
var active := "city"            ## Id of the bus in use
var cars := {}                  ## id -> fuel, condition, km and the PARTS
var used := {}                  ## id -> model, age, color of the second-hand buses owned
var gone: Array = []            ## Offers of the present market already taken
var loan := {}                  ## base, total, left, emi, missed; empty without one
var insured := false
var crew := 0
var team_xp := 0                ## From shifts driven together with others
var team_trips := 0

static func install(data: Dictionary) -> void:
	ranks = data.get("ranks", [])
	lines = data.get("lines", [])

func to_dict() -> Dictionary:
	return {"xp": xp, "day": day, "trips": trips, "carried": carried, "earned": earned, "stars": stars, "cars": cars, "used": used, "gone": gone, "loan": loan, "insured": insured, "crew": crew, "team_xp": team_xp, "team_trips": team_trips}

func from_dict(d: Dictionary) -> void:
	var num := func(k: String, old: float, low: float, high: float) -> float:
		var v: Variant = d.get(k, old)
		return clampf(float(v), low, high) if (v is float or v is int) and is_finite(float(v)) else old
	xp = int(num.call("xp", 0, 0, 1e9))
	day = int(num.call("day", 1, 1, 1e6))
	trips = int(num.call("trips", 0, 0, 1e6))
	carried = int(num.call("carried", 0, 0, 1e9))
	earned = int(num.call("earned", 0, 0, 1e9))
	stars = num.call("stars", 4.0, 0.0, 5.0)
	cars = {}
	used = {}
	gone = []
	loan = {}
	insured = d.get("insured") is bool and d["insured"]
	fuel = num.call("fuel", 100.0, 0.0, 100.0)             # Up to v0.7 there was one bus's worth of these.
	condition = num.call("condition", 100.0, 0.0, 100.0)
	var part := func(from: Variant, k: String, old: float, low: float, high: float) -> float:
		var v: Variant = from.get(k, old)
		return clampf(float(v), low, high) if (v is float or v is int) and is_finite(float(v)) else old
	if d.get("used") is Dictionary:
		for id: String in d["used"]:
			var u: Variant = d["used"][id]
			if u is Dictionary and u.get("model") is String and Color.html_is_valid(str(u.get("color", ""))) and used.size() < MAX_FLEET:
				used[id] = {"model": u["model"], "age": int(part.call(u, "age", 5, 1, 15)), "color": str(u["color"])}
	if d.get("cars") is Dictionary:
		for id: String in d["cars"]:
			var u: Variant = d["cars"][id]
			if u is Dictionary:
				cars[id] = {"fuel": part.call(u, "fuel", 100.0, 0.0, 100.0), "condition": part.call(u, "condition", 100.0, 0.0, 100.0), "km": part.call(u, "km", 0.0, 0.0, 1e7)}
				for k: String in PARTS:   # New in v0.9
					cars[id][k] = part.call(u, k, 100.0, 0.0, 100.0)
	if d.get("gone") is Array:
		gone = d["gone"].filter(func(g: Variant) -> bool: return g is String).slice(0, 12)
	if d.get("loan") is Dictionary and not d["loan"].is_empty():
		var l: Dictionary = d["loan"]
		var total := int(part.call(l, "total", 0, 0, 1e6))
		var owing := int(part.call(l, "left", 0, 0, 1e6))
		var emi := int(part.call(l, "emi", 0, 0, 1e6))
		if total > 0 and owing > 0 and emi > 0:
			loan = {"base": int(part.call(l, "base", total, 0, total)), "total": total, "left": owing, "emi": emi, "missed": int(part.call(l, "missed", 0, 0, PATIENCE))}
	crew = int(num.call("crew", 0, 0, MAX_CREW))
	team_xp = int(num.call("team_xp", 0, 0, 1e9))
	team_trips = int(num.call("team_trips", 0, 0, 1e6))

func rank() -> int:
	var r := 0
	for i in ranks.size():
		if xp >= int(ranks[i]["xp"]):
			r = i
	return r

static func rank_name(i: int) -> String:
	return ranks[clampi(i, 0, ranks.size() - 1)]["name"]

## XP at which the next rank begins, or -1 at the top.
func next_xp() -> int:
	return int(ranks[rank() + 1]["xp"]) if rank() + 1 < ranks.size() else -1

func open_line(i: int) -> bool:
	return rank() >= int(lines[i]["rank"])

func weather() -> String:
	return WEATHER[(day - 1) % WEATHER.size()]

static func line_km(l: Dictionary) -> float:
	var m := 0.0
	for x: float in l["legs"]:
		m += x
	return m / 1000.0

func team_level() -> int:
	return 1 + team_xp / 800

## Extra share of the fares when everybody in a room finishes.
func team_bonus() -> float:
	return minf(0.15 + 0.02 * (team_level() - 1), 0.35)

func crew_price() -> int:
	return 2500 * (crew + 1)

func can_hire() -> bool:
	return rank() >= WAGE_RANK and crew < MAX_CREW

## What `coins` can buy of a refill or repair: [percent, ₹]
static func top_up(have: float, price: int, coins: int, top := 100.0) -> Array:
	var p := minf(top - have, float(coins) / price)
	return [p, mini(coins, ceili(p * price))]

## A worn bus pulls less, and so does one without oil.
func pull() -> float:
	return lerpf(0.65, 1.0, smoothstep(10.0, 60.0, condition)) * lerpf(0.85, 1.0, smoothstep(0.0, 15.0, oil))

func tread() -> float:
	return lerpf(0.72, 1.0, smoothstep(0.0, 45.0, tyres))

func bite() -> float:
	return lerpf(0.55, 1.0, smoothstep(0.0, 45.0, brakes))

## How much faster the engine wears with old oil
func grind() -> float:
	return lerpf(3.0, 1.0, smoothstep(0.0, 40.0, oil))

## The part in the worst state: [name, percent]
func worst() -> Array:
	var out := ["condition", condition / best() * 100.0]
	for k: String in PARTS:
		if k != "clean" and car()[k] < out[1]:
			out = [k, car()[k]]
	return out

## Wear for the kilometres driven, diesel aside. Hard braking and rain come on top.
func roll(km: float, wet: bool, braking: bool) -> void:
	condition -= km * wear() * grind()
	oil -= km * PARTS["oil"][1]
	tyres -= km * PARTS["tyres"][1]
	brakes -= km * PARTS["brakes"][1] * (4.0 if braking else 0.7)
	clean -= km * PARTS["clean"][1] * (2.0 if wet else 1.0)

## Books a shift. Returns the promotion's name or "".
func book(s: Shift, pay: int, together: bool) -> String:
	var was := rank()
	var got := s.xp()
	xp += got
	if together:
		team_xp += got
		team_trips += 1
	trips += 1
	day += 1
	carried += s.carried
	earned += pay
	stars = lerpf(stars, s.stars(), 0.3)
	return rank_name(rank()) if rank() > was else ""

# --- Buses ------------------------------------------------------------------

func car(id := active) -> Dictionary:
	if not cars.has(id):
		cars[id] = {"fuel": 100.0, "condition": 100.0, "km": 0.0, "oil": 100.0, "tyres": 100.0, "brakes": 100.0, "clean": 100.0}
	return cars[id]

func age(id := active) -> int:
	return used[id]["age"] if used.has(id) else 0

## An old bus never gets quite as good as new.
func best(id := active) -> float:
	return 100.0 - 2.5 * age(id)

## Percent of condition lost per km
func wear(id := active) -> float:
	return 0.4 + 0.12 * age(id)

## ₹ per percent; always more than the percent adds to the bus's worth, so repairs are no business.
static func repair_price(price: int, years: int) -> int:
	return maxi(REPAIR, ceili(price * 0.005 * pow(0.88, years)))

static func worth(price: int, years: int, state: float) -> int:
	return int(snappedf(price * pow(0.88, years) * 0.8 * (0.4 + 0.6 * state / 100.0), 10.0))

## Offers of the week: [{id, model, age, color, condition, km, price}]. The same until the market changes.
func market(models: Array) -> Array:
	var round_ := (day - 1) / MARKET_SHIFTS
	var r := RandomNumberGenerator.new()
	r.seed = 7919 * (round_ + 3)
	var out: Array = []
	var pool: Array = models.filter(func(m: Dictionary) -> bool: return int(m["price"]) > 0)
	for i in 4:
		var m: Dictionary = pool[(i + round_) % pool.size()] if i < pool.size() else pool[r.randi() % pool.size()]
		var years := r.randi_range(2, 10)
		var state := roundf(r.randf_range(45.0, 90.0) - years)
		var o := {"id": "u%d_%d" % [round_, i], "model": m["id"], "age": years, "color": PAINTS[r.randi() % PAINTS.size()], "condition": state, "km": years * r.randi_range(38, 72) * 1000}
		# Dealers ask more than they would pay; now and then there is a bargain.
		o["price"] = ceili(worth(int(m["price"]), years, state) * r.randf_range(1.02, 1.3) / 10.0 + 0.1) * 10
		if not gone.has(o["id"]) and not used.has(o["id"]):
			out.append(o)
	return out

func market_left() -> int:
	return MARKET_SHIFTS - (day - 1) % MARKET_SHIFTS

func add_used(o: Dictionary) -> void:
	used[o["id"]] = {"model": o["model"], "age": o["age"], "color": o["color"]}
	cars[o["id"]] = {"fuel": 40.0, "condition": o["condition"], "km": float(o["km"]), "oil": 45.0, "tyres": o["condition"], "brakes": o["condition"], "clean": 50.0}
	gone.append(o["id"])
	gone = gone.slice(-12)

func drop(id: String) -> void:
	used.erase(id)
	cars.erase(id)

## What the hired drivers bring in; those with a bus of their own make more.
func crew_income(fleet: int) -> int:
	return crew * CREW_INCOME + mini(crew, fleet - 1) * SPARE_INCOME

# --- Bank and insurance -----------------------------------------------------

func limit() -> int:
	return int(snappedf((3000 + 2500 * rank()) * clampf(stars / 4.0, 0.5, 1.2), 100.0))

static func emi(amount: int, term: int) -> int:
	return ceili(amount * (1.0 + TERMS[term][1]) / TERMS[term][0] - 0.001)

func borrow(amount: int, term: int) -> bool:
	if not loan.is_empty() or amount <= 0 or amount > limit():
		return false
	var total := emi(amount, term) * int(TERMS[term][0])
	loan = {"base": amount, "total": total, "left": total, "emi": emi(amount, term), "missed": 0}
	return true

## Paying early saves the interest that is not due yet.
func settle_price() -> int:
	return 0 if loan.is_empty() else ceili(float(loan["left"]) * loan["base"] / loan["total"])

func shifts_left() -> int:
	return 0 if loan.is_empty() else ceili(float(loan["left"]) / loan["emi"])

## The instalment after a shift. Returns [₹ paid, late?]; never more than there is.
func pay_emi(coins: int) -> Array:
	if loan.is_empty():
		return [0, false]
	var due := mini(loan["emi"], loan["left"])
	var paid := clampi(coins, 0, due)
	loan["left"] -= paid
	if paid < due:
		loan["left"] += ceili((due - paid) * LATE_FEE)
		loan["missed"] += 1
		stars = maxf(0.0, stars - 0.2)
		return [paid, true]
	loan["missed"] = 0
	if loan["left"] <= 0:
		loan = {}
	return [paid, false]

func bank_acts() -> bool:
	return not loan.is_empty() and loan["missed"] >= PATIENCE

## The bank sold a bus for `value`. Returns what is left over for the player.
func seize(value: int) -> int:
	var rest := settle_price() - value
	if rest <= 0:
		loan = {}
		return -rest
	loan["left"] = maxi(1, int(loan["left"]) - value)
	loan["missed"] = 0
	return 0

static func finance(price: int) -> int:
	return ceili(price * DOWN - 0.001)

func can_finance(price: int, coins: int) -> bool:
	return loan.is_empty() and coins >= finance(price) and price - finance(price) <= limit()
