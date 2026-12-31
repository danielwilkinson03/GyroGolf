class_name RoundRecord
extends RefCounted
## One finished round as it is kept on the phone. Also read from backup files, which anyone can make,
## so read() checks every value and works out the totals again.

const VERSION := 1
const MAX_HOLES := 72
const MAX_ROWS := 200

## Given to the round when it starts: seconds since 1970, then a few random letters.
var id := ""
## When it ended.
var at := 0
var course_id := ""
var course_name := ""
var wind_ms := 0.0
var temp_c := 0.0
var rain := false
## Whose phone this is, how they played, and what happened on each hole they saw through.
var me := ""
var difficulty: StringName = &"normal"
var level: StringName = &"amateur"
## hole number -> what RoundRecorder.hole_stats() says about it.
var stats := {}
## The final RoundRules.scorecard(). Each hole also has length_m, from the tee `me` played.
var card := {}


func to_dict() -> Dictionary:
	return {
		version = VERSION, id = id, at = at, course_id = course_id, course_name = course_name, wind_ms = wind_ms, temp_c = temp_c,
		rain = rain, me = me, difficulty = difficulty, level = level, stats = stats, card = card,
	}


## Null if it isn't a round that can be shown.
static func read(d: Dictionary) -> RoundRecord:
	var version: Variant = d.get("version")
	if not version is int or version < 1 or version > VERSION or not d.get("card") is Dictionary:
		return null
	var r := RoundRecord.new()
	r.id = _string(d.get("id"), 40)
	r.at = clampi(_int(d.get("at")), 0, 1 << 40)
	r.me = _string(d.get("me"), 64)
	r.card = read_card(d.card)
	if not is_valid_id(r.id) or r.card.is_empty() or r.my_row().is_empty():
		return null
	r.course_id = _string(d.get("course_id"), 48)
	r.course_name = _string(d.get("course_name"), 80)
	r.wind_ms = clampf(_float(d.get("wind_ms")), 0.0, 100.0)
	r.temp_c = clampf(_float(d.get("temp_c")), -90.0, 70.0)
	r.rain = d.get("rain") is bool and d.rain
	r.difficulty = _one_of(d.get("difficulty"), [&"normal", &"easy", &"pro"])
	r.level = _one_of(d.get("level"), [&"amateur", &"pro", &"junior"])
	if d.get("stats") is Dictionary:
		for h: Dictionary in r.card.holes:
			if d.stats.get(h.number) is Dictionary and r.my_row().scores.has(h.number):
				r.stats[h.number] = _read_stats(d.stats[h.number])
	return r


## Ids become file names, and can come from a backup file.
static func is_valid_id(text: String) -> bool:
	return RegEx.create_from_string("^[0-9]{1,13}-[0-9a-f]{4,8}$").search(text) != null


static func new_id(time: int) -> String:
	return "%d-%06x" % [time, randi() & 0xffffff]


## This phone's player, or their team.
func my_row() -> Dictionary:
	for row: Dictionary in card.rows:
		if row.id == me or row.members.any(func(m: Dictionary) -> bool: return m.id == me):
			return row
	return {}


## A team's score says little about one player.
func is_team() -> bool:
	return not my_row().members.is_empty()


## Good for a handicap, a personal best or a score to be proud of: one's own ball, every shot once.
func counts() -> bool:
	return not is_team() and my_row().mulligans == 0


## The holes this phone's player has a score for, in playing order.
func played() -> Array:
	var scores: Dictionary = my_row().scores
	return card.holes.filter(func(h: Dictionary) -> bool: return scores.has(h.number))


func par() -> int:
	return played().reduce(func(sum: int, h: Dictionary) -> int: return sum + h.par, 0)


## Every hole was played and has a score that means something.
func is_whole() -> bool:
	return played().size() == card.holes.size() and played().all(is_real_score)


## Whether the score on a hole says how it was played. Picking up in stroke play costs the most
## strokes a hole can; in other formats it says little. In match play and skins a hole is also won
## when the others pick up, with a score that nobody played.
func is_real_score(h: Dictionary) -> bool:
	if h.number in my_row().picked_up:
		return card.format == &"stroke"
	return not card.format in [&"match", &"skins"] or stats.get(h.number, {}).get("holed", false)


func won() -> bool:
	return card.rows.size() > 1 and card.leader == my_row().id


# --- Reading ---

## A scorecard with only known, sensible values, or {}.
static func read_card(d: Dictionary) -> Dictionary:
	if not (d.get("holes") is Array and d.get("rows") is Array) or d.holes.is_empty() or d.holes.size() > MAX_HOLES or d.rows.is_empty() or d.rows.size() > MAX_ROWS:
		return {}
	var pars := {}
	var holes := []
	for h: Variant in d.holes:
		if not (h is Dictionary and h.get("number") is int and h.get("par") is int) or h.number < 1 or h.number > 99 or h.par < 2 or h.par > 9 or pars.has(h.number):
			return {}
		pars[h.number] = h.par
		holes.append({ number = h.number, par = h.par, winner = _string(h.get("winner"), 64), length_m = clampf(_float(h.get("length_m")), 0.0, 2000.0) })
	var rows := []
	for r: Variant in d.rows:
		if not (r is Dictionary and r.get("id") is String and r.get("scores") is Dictionary):
			return {}
		var total := 0
		var par_sum := 0
		var scores := _read_scores(r, pars)
		for n: int in scores:
			total += scores[n]
			par_sum += pars[n]
		# The players of a team, each with their own scores.
		var members: Array = r.members.slice(0, 8).filter(func(m: Variant) -> bool: return m is Dictionary) if r.get("members") is Array else []
		rows.append(_read_player(r, pars).merged({
			total = total, to_par = total - par_sum, members = members.map(_read_player.bind(pars)),
			mulligans = clampi(_int(r.get("mulligans")), 0, 999),
			points = clampi(_int(r.get("points")), -9999, 9999), position = clampi(_int(r.get("position")), 1, MAX_ROWS),
		}))
	return {
		format = StringName(_string(d.get("format"), 24)), holes = holes, rows = rows, leader = _string(d.get("leader"), 64),
		summary = _string(d.get("summary"), 120), finished = true,
	}


static func _read_player(d: Dictionary, pars: Dictionary) -> Dictionary:
	var name := _string(d.get("name"), 40)
	var scores := _read_scores(d, pars)
	return {
		id = _string(d.get("id"), 64), name = name if name != "" else "Player",
		color = Color(d.color.clamp(), 1.0) if d.get("color") is Color and is_finite(d.color.r + d.color.g + d.color.b) else Color.WHITE,
		scores = scores, picked_up = d.picked_up.filter(func(n: Variant) -> bool: return n is int and scores.has(n)) if d.get("picked_up") is Array else [],
	}


static func _read_scores(d: Dictionary, pars: Dictionary) -> Dictionary:
	var out := {}
	for n: int in pars:
		var strokes: Variant = d.scores.get(n) if d.get("scores") is Dictionary else null
		if strokes is int and strokes > 0 and strokes < 1000:
			out[n] = strokes
	return out


static func _read_stats(d: Dictionary) -> Dictionary:
	return {
		strokes = clampi(_int(d.get("strokes")), 0, 999), holed = d.get("holed") is bool and d.holed,
		putts = clampi(_int(d.get("putts"), -1), -1, 99), fairway = clampi(_int(d.get("fairway"), -1), -1, 1),
		replayed = d.get("replayed") is bool and d.replayed, green = d.get("green") is bool and d.green, penalties = clampi(_int(d.get("penalties")), 0, 99), sand = d.get("sand") is bool and d.sand,
		drive_m = clampf(_float(d.get("drive_m")), 0.0, 600.0), putt_m = clampf(_float(d.get("putt_m")), 0.0, 200.0),
		chip_m = clampf(_float(d.get("chip_m")), 0.0, 600.0), near_m = clampf(_float(d.get("near_m"), -1.0), -1.0, 600.0),
	}


static func _string(v: Variant, length: int) -> String:
	return NetGuard.text(str(v), length) if v is String or v is StringName else ""


static func _int(v: Variant, fallback := 0) -> int:
	return v if v is int else fallback


static func _float(v: Variant, fallback := 0.0) -> float:
	return float(v) if v is int or (v is float and is_finite(v)) else fallback


## The first one is the fallback.
static func _one_of(v: Variant, options: Array[StringName]) -> StringName:
	return StringName(v) if (v is String or v is StringName) and StringName(v) in options else options[0]
