class_name PracticeBook
extends Companion
## What this phone remembers of contests and daily challenges: the best marks on each hole, and the
## best score for each day. Guests' phones keep a book too.

const PIECE := "practice"
const MAX_MARKS := 10
const MAX_DAYS := 400
const NAME_LENGTH := 24

## "mode|course|hole" -> [{name, mark_m, day}], best first.
var contests := {}
## "YYYY-MM-DD" -> {course_name, hole, par, best: {player name: strokes}}
var days := {}

var _config := RoundConfig.new()
var _round_id := ""
var _written := ""                      ## the round whose result is in the book already
var _course_id := ""
var _course_name := ""
var _computers: Array[String] = []     ## ids of computer golfers, who don't get into the book
var _hole := HoleData.new()


func _init() -> void:
	read(Store.load_piece(PIECE))


func handle_event(name: StringName, data: Dictionary) -> void:
	match name:
		&"round":
			_config = RoundConfig.new().from_dict(data.config)
			_round_id = str(data.get("id", ""))
			_course_id = data.get("course_id", "")
			_course_name = data.course_name
			_computers.clear()
			for p: Dictionary in data.players:
				if p.get("rival", &"") != &"":
					_computers.append(p.id)
		&"hole":
			_hole = HoleData.new().from_dict(data.hole)
		&"round_over":
			# A phone that reconnects while the result is showing is told about it again.
			if _round_id != "" and _round_id == _written:
				return
			_written = _round_id
			if _config.mode in Practice.CONTESTS:
				for row: Dictionary in data.rows:
					var mark: Variant = row.get("best_m")
					if mark is float and is_finite(mark) and mark >= 0.0 and row.id not in _computers:
						_add_mark(row.name, mark)
				_save()
			elif _config.mode == &"daily" and DailyChallenge.is_day(_config.day):
				for row: Dictionary in data.rows:
					if row.get("picked_up", []).is_empty() and row.total > 0:
						_add_day(row.name, row.total)
				_save()


func marks(mode: StringName, course_id: String, hole: int) -> Array:
	return contests.get(_key(mode, course_id, hole), [])


## 0 if they have not finished that day's hole.
func best_on(day: String, player_name: String) -> int:
	return days.get(day, {}).get("best", {}).get(player_name.left(NAME_LENGTH), 0)


## Fills the book from a saved one, which may be damaged or come from a stranger's backup. Keeps what
## is whole, so one bad entry doesn't lose the rest.
func read(data: Dictionary) -> void:
	contests = {}
	days = {}
	if data.get("contests") is Dictionary:
		for key: Variant in data.contests:
			var list: Variant = data.contests[key]
			if key is String and list is Array:
				contests[key] = list.filter(_is_mark).slice(0, MAX_MARKS)
	if data.get("days") is Dictionary:
		for day: Variant in data.days:
			if day is String and _is_day(data.days[day]):
				days[day] = data.days[day]


static func _is_mark(m: Variant) -> bool:
	return m is Dictionary and m.get("name") is String and m.get("mark_m") is float and is_finite(m.mark_m) and m.mark_m >= 0.0 and m.get("day") is String


static func _is_day(d: Variant) -> bool:
	return d is Dictionary and d.get("course_name") is String and d.get("hole") is int and d.get("par") is int and d.get("best") is Dictionary \
		and d.best.keys().all(func(n: Variant) -> bool: return n is String) and d.best.values().all(func(s: Variant) -> bool: return s is int and s > 0)


static func _key(mode: StringName, course_id: String, hole: int) -> String:
	return "%s|%s|%d" % [mode, course_id, hole]


func _add_mark(player_name: String, mark: float) -> void:
	var list: Array = contests.get_or_add(_key(_config.mode, _course_id, _hole.number), [])
	list.append({ name = player_name.left(NAME_LENGTH), mark_m = mark, day = DailyChallenge.today() })
	var closest := _config.mode == &"closest"
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return ContestRules.beats(a.mark_m, b.mark_m, closest))
	list.resize(mini(list.size(), MAX_MARKS))


func _add_day(player_name: String, strokes: int) -> void:
	player_name = player_name.left(NAME_LENGTH)
	var day: Dictionary = days.get_or_add(_config.day, { course_name = _course_name, hole = _hole.number, par = _hole.par, best = {} })
	day.best[player_name] = mini(day.best.get(player_name, strokes), strokes)
	var known := days.keys()
	known.sort()
	for old: String in known.slice(0, maxi(0, known.size() - MAX_DAYS)):
		days.erase(old)


## Forgets every mark and every day. False if the phone could not save that.
func reset() -> bool:
	contests = {}
	days = {}
	return _save()


func _save() -> bool:
	return Store.save_piece(PIECE, { contests = contests, days = days })
