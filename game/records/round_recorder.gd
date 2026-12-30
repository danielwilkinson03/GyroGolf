class_name RoundRecorder
extends RefCounted
## Follows one player through a round by its events and turns it into a RoundRecord. What it knows so
## far can be saved and read back, because a round may be resumed days later.
##
## The same event can come twice (a phone that reconnects gets the newest one again), so shots are
## kept by stroke number: a repeat replaces itself, and a stroke played over replaces the first try.

## Raise it when what is kept changes shape: older progress is then dropped, not misread.
const VERSION := 2

var me := ""

## The course, conditions and how this player plays; empty when no round is being followed.
var _round := {}
## hole number -> length from this player's tee, in metres.
var _lengths := {}
## hole number -> {shots: {stroke: {...}}, results: {strokes after it: {...}}, replayed}
var _holes := {}
var _hole := 0
var _par := 4
var _turn := {}


## Returns what is known about the hole when this player has just finished it, otherwise {}.
func handle_event(name: StringName, data: Dictionary) -> Dictionary:
	if name == &"round":
		_begin(data)
	if _round.is_empty():
		return {}
	match name:
		&"hole":
			_begin_hole(data)
		&"turn" when data.player_id == me and _holes.has(_hole):
			var h: Dictionary = _holes[_hole]
			# A stroke that already had its result: a mulligan.
			h.replayed = h.replayed or h.results.keys().any(func(strokes: int) -> bool: return strokes >= data.stroke)
			_take_back(h, data.stroke)
			_turn = { stroke = data.stroke, lie = data.lie, pin = data.pin, distance_m = Heading.dist(data.ball, data.pin) }
		&"shot" when data.player_id == me and not _turn.is_empty():
			var end: Vector3 = data.shot.end
			_holes[_hole].shots[_turn.stroke] = {
				lie = _turn.lie, from_m = _turn.distance_m, left_m = Heading.dist(end, _turn.pin), outcome = data.shot.outcome,
				end_lie = data.shot.end_surface, total_m = data.shot.total_m,
			}
		&"outcome" when data.player_id == me and _holes.has(_hole) and data.get("mulligan", false):
			_holes[_hole].replayed = true
			_take_back(_holes[_hole], data.strokes + 1)
			_turn = {}
		&"outcome" when data.player_id == me and _holes.has(_hole):
			_holes[_hole].results[data.strokes] = { lie = data.get("lie", Surface.ROUGH), penalty = data.penalty, gimme = data.get("gimme", false) }
			_turn = {}
			if data.done:
				return hole_stats(_holes[_hole], _par, data.strokes)
	return {}


## The finished round, or null if this player wasn't in it to the end. `card` is the last scorecard.
func finish(card: Dictionary, time: int) -> RoundRecord:
	if _round.is_empty():
		return null
	var r := RoundRecord.new()
	r.id = round_id() if RoundRecord.is_valid_id(round_id()) else RoundRecord.new_id(time)
	r.at = time
	r.me = me
	r.course_id = _round.course_id
	r.course_name = _round.course_name
	r.wind_ms = _round.wind_ms
	r.temp_c = _round.temp_c
	r.rain = _round.rain
	r.difficulty = _round.difficulty
	r.level = _round.level
	r.card = RoundRecord.read_card(card)
	if r.card.is_empty() or r.my_row().is_empty() or r.my_row().scores.is_empty():
		return null
	var row := r.my_row()
	for h: Dictionary in r.card.holes:
		h.length_m = _lengths.get(h.number, 0.0)
	for h: Dictionary in r.played():
		if _holes.has(h.number):
			var picked_up: bool = h.number in row.picked_up
			var s := hole_stats(_holes[h.number], h.par, row.scores[h.number], picked_up)
			if not s.is_empty():
				r.stats[h.number] = s
	# Through the reader, so what is shown now is exactly what a restart will show.
	return RoundRecord.read(r.to_dict())


## What happened on a hole: {strokes, holed: or given, replayed: a mulligan was used on it, putts, fairway: 1 hit, 0 missed, -1 none to hit, green: reached in
## regulation, penalties, sand, drive_m, putt_m: length of the holed putt, chip_m: how far off the
## green it was holed from, near_m: how close a par 3 tee shot finished}. {} if part of it is missing,
## such as after joining halfway. Picked-up holes have no putts (-1): they weren't finished.
static func hole_stats(h: Dictionary, par: int, score: int, picked_up := false) -> Dictionary:
	var shots: Dictionary = h.shots
	var results: Dictionary = h.results
	if not shots.has(1):
		return {}
	var penalties := 0
	var gimme := 0
	for strokes: int in results:
		penalties += results[strokes].penalty
		gimme += int(results[strokes].gimme)
	if not picked_up and shots.size() + penalties + gimme != score:
		return {}
	var last: Dictionary = shots[shots.keys().max()]
	var holed: bool = last.outcome == ShotResult.HOLED
	var on_green := shots.values().filter(func(s: Dictionary) -> bool: return s.lie == Surface.GREEN)
	var tee: Dictionary = shots[1]
	var tee_in_play: bool = tee.outcome in [ShotResult.REST, ShotResult.HOLED]
	var green := holed and score <= par - 2
	for strokes: int in results:
		green = green or (strokes - int(results[strokes].gimme) <= par - 2 and results[strokes].lie == Surface.GREEN)
	return {
		strokes = score, holed = holed or gimme > 0, replayed = h.replayed, putts = -1 if picked_up else on_green.size() + gimme,
		fairway = -1 if par < 4 else int(tee_in_play and tee.end_lie in [Surface.FAIRWAY, Surface.FRINGE, Surface.GREEN]),
		green = green, penalties = penalties, sand = shots.values().any(func(s: Dictionary) -> bool: return s.lie == Surface.BUNKER),
		drive_m = tee.total_m if par >= 4 and tee_in_play else 0.0,
		putt_m = last.from_m if holed and last.lie == Surface.GREEN else 0.0,
		chip_m = last.from_m if holed and last.lie != Surface.GREEN else 0.0,
		near_m = tee.left_m if par == 3 and tee.outcome == ShotResult.REST and tee.end_lie == Surface.GREEN else 0.0 if par == 3 and tee.outcome == ShotResult.HOLED else -1.0,
	}


func is_following() -> bool:
	return not _round.is_empty()


## "" when no round is being followed.
func round_id() -> String:
	return _round.get("id", "")


## Whether the round goes into this phone's stats and achievements.
func counts() -> bool:
	return _round.get("counts", true)


func set_counts(on: bool) -> void:
	if is_following():
		_round.counts = on


## Whether a `round` event with this in `restarts` starts the round being followed again.
func is_restarted_by(restarts: String) -> bool:
	return is_following() and restarts != "" and restarts in [round_id(), _round.get("restarts", "")]


## The achievements this round and the ones it starts again unlocked, to take back if it turns out not to count.
func unlocked() -> Array:
	return _round.get("unlocked", [])


func set_unlocked(ids: Array) -> void:
	if is_following():
		_round.unlocked = ids


func to_dict() -> Dictionary:
	return { version = VERSION, me = me, round = _round, lengths = _lengths, holes = _holes }


## Takes back what was saved, for the next `round` event to pick up if it is the same round.
func from_dict(d: Dictionary) -> void:
	if d.get("version") == VERSION and d.get("me") is String and d.get("round") is Dictionary and d.get("lengths") is Dictionary and d.get("holes") is Dictionary:
		me = d.me
		_round = d.round
		_lengths = d.lengths
		_holes = d.holes


## A resumed round has the same id.
func _begin(data: Dictionary) -> void:
	_turn = {}
	_hole = 0
	var mine := {}
	for p: Dictionary in data.players:
		if p.id == me:
			mine = p
	var weather: WeatherState = WeatherState.new().from_dict(data.weather)
	# What the player chose while playing outlasts leaving and resuming.
	var counted: bool = counts()
	var had := unlocked()
	if _round.is_empty() or round_id() != str(data.get("id", "")):
		counted = data.config.get("counts", true)
		had = []
		_lengths = {}
		_holes = {}
	# Practice and contests are no rounds.
	if mine.is_empty() or data.config.get("mode", &"round") != &"round":
		_round = {}
		return
	_round = {
		id = str(data.get("id", "")), course_id = data.get("course_id", ""), course_name = data.course_name,
		wind_ms = weather.wind_ms, temp_c = weather.temp_c, rain = weather.rain_mm_h > 0.0, difficulty = mine.difficulty, level = mine.level, tee_index = mine.tee_index,
		counts = counted, unlocked = had, restarts = str(data.get("restarts", "")),
	}


## This stroke and any after it never happened.
static func _take_back(h: Dictionary, from_stroke: int) -> void:
	for part: Dictionary in [h.shots, h.results]:
		for stroke: int in part.keys():
			if stroke >= from_stroke:
				part.erase(stroke)


func _begin_hole(data: Dictionary) -> void:
	var h: HoleData = HoleData.new().from_dict(data.hole)
	_turn = {}
	_hole = h.number
	_par = h.par
	if not _holes.has(_hole):
		_holes[_hole] = { shots = {}, results = {}, replayed = false }
	# length_m is from the back tee.
	var tee := h.tees[h.tee_for(_round.tee_index)]
	_lengths[_hole] = maxf(0.0, h.length_m - (h.tees[0].distance_to(h.pin) - tee.distance_to(h.pin)))
