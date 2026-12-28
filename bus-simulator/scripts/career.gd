class_name Career
extends RefCounted
## The player's own bus company: rank, stars, diesel, wear, hired drivers and the lines they may drive.

const DIESEL := 12              ## ₹ per percent of a tank
const REPAIR := 15              ## ₹ per percent of condition
const PER_KM := 3.0             ## Percent of a tank
const WAGE_RANK := 3            ## Rank from which others can be hired
const MAX_CREW := 5
const CREW_INCOME := 180        ## ₹ each driver brings in while one shift is driven
const WEATHER := ["day", "day", "sunset", "rain", "day", "night", "day", "night_rain"]

static var ranks: Array = []
static var lines: Array = []

var xp := 0
var day := 1
var trips := 0
var carried := 0
var earned := 0
var stars := 4.0                ## Average of the last shifts
var fuel := 100.0
var condition := 100.0
var crew := 0
var team_xp := 0                ## From shifts driven together with others
var team_trips := 0

static func install(data: Dictionary) -> void:
	ranks = data.get("ranks", [])
	lines = data.get("lines", [])

func to_dict() -> Dictionary:
	return {"xp": xp, "day": day, "trips": trips, "carried": carried, "earned": earned, "stars": stars, "fuel": fuel, "condition": condition, "crew": crew, "team_xp": team_xp, "team_trips": team_trips}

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
	fuel = num.call("fuel", 100.0, 0.0, 100.0)
	condition = num.call("condition", 100.0, 0.0, 100.0)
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
static func top_up(have: float, price: int, coins: int) -> Array:
	var p := minf(100.0 - have, float(coins) / price)
	return [p, mini(coins, ceili(p * price))]

## A worn bus pulls less.
func pull() -> float:
	return lerpf(0.65, 1.0, smoothstep(10.0, 60.0, condition))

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
