class_name PracticeMenu
extends SetupScreen
## Practice, contests and the daily challenge: pick one on the left, its few settings on the right.
## The players on this phone are the same as for a round. With other phones only contests make sense.

const MODES := { &"range": "Driving range", &"green": "Putting and chipping", &"closest": "Closest to the pin", &"longest": "Longest drive", &"daily": "Daily challenge" }
const ABOUT := {
	&"range": "Hit to five targets from 50 to 250 yards. You see carry, height and spin after every ball.",
	&"green": "Pick a putt or a chip, then play the same one until you have it.",
	&"closest": "One par 3, and the ball nearest the flag wins.",
	&"longest": "One wide hole, and the longest drive on the fairway wins.",
	&"daily": "One hole a day, with the same flag and wind for everyone. Play it as often as you like: your best score counts.",
}
const PRACTICE_WEATHERS := { &"calm": "Calm", &"windy": "Windy", &"wet": "Wet" }
const CONTEST_WEATHERS := { &"live": "Live", &"calm": "Calm", &"windy": "Windy", &"wet": "Wet" }
const DAYS_SHOWN := 5

## Kept while the app is open, to come back to the same place.
static var _last := RoundConfig.new()

var _start_button: Button


func build() -> void:
	backing()
	_config.from_dict(_last.to_dict())
	if not MODES.has(_config.mode) or (ui.in_lobby and not _config.mode in Practice.CONTESTS):
		_config.mode = Practice.CONTESTS[0] if ui.in_lobby else &"range"
	_find_course(_config.course_id if _config.course_id != "" else ui.settings.last_round.course_id)
	var modes := Kit.column([], 12)
	var group := ButtonGroup.new()
	for mode: StringName in MODES:
		if ui.in_lobby and not mode in Practice.CONTESTS:
			continue
		var b := Kit.button(MODES[mode], _pick_mode.bind(mode), "Choice")
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = mode == _config.mode
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		modes.add_child(b)
	_start_button = Kit.button("Start", _start, "Primary")
	_start_button.custom_minimum_size.x = 340
	var list := Kit.scroll(modes)
	list.size_flags_stretch_ratio = 0.5
	page("Practice and contests", Kit.row([list, Kit.scroll(_options)], 48), [_start_button])
	_show_options()


func handle_event(name: StringName, _data: Dictionary) -> void:
	if name == &"lobby":
		_show_options()


## The players only show for some modes.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(_people) and not _people.get_parent():
		_people.free()


func _find_course(id: String) -> void:
	_course = {}
	for c: Dictionary in ui.courses:
		if c.id == id or _course.is_empty():
			_course = c


func _pick_mode(mode: StringName) -> void:
	_config.mode = mode
	_show_options()


func _show_options() -> void:
	if _people.get_parent():
		_people.get_parent().remove_child(_people)
	Kit.clear(_options)
	_options.add_child(Kit.label(ABOUT[_config.mode], "Body", true))
	_start_button.disabled = false
	match _config.mode:
		&"range", &"green":
			if not PRACTICE_WEATHERS.has(_config.weather):
				_config.weather = &"calm"
			_options.add_child(Kit.setting("Weather", Kit.choice(PRACTICE_WEATHERS, _config.weather, func(v: StringName) -> void: _config.weather = v)))
		&"daily":
			_show_daily()
		_:
			_start_button.disabled = _course.is_empty()
			var course := Kit.button(_course.get("name", "No courses yet"), func() -> void: ui.open(CoursePick.new(_pick_course)))
			course.alignment = HORIZONTAL_ALIGNMENT_LEFT
			course.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			_options.add_child(Kit.setting("Course", course))
			_options.add_child(Kit.setting("Tries each", Kit.choice({ 1: "1", 3: "3", 5: "5", 10: "10" }, _config.attempts, func(v: int) -> void: _config.attempts = v)))
			_options.add_child(Kit.setting("Weather", Kit.choice(CONTEST_WEATHERS, _config.weather, func(v: StringName) -> void: _config.weather = v)))
			_options.add_child(_people)
			_show_people()


func _show_daily() -> void:
	var today := DailyChallenge.today()
	var id := DailyChallenge.course_id(today)
	var course_name := ""
	for c: Dictionary in ui.courses:
		if c.id == id:
			course_name = c.name
	var w := DailyChallenge.weather(today)
	var me := ui.settings.player.name
	var book := ui.practice_book
	_options.add_child(Kit.label("Today" + (": " + course_name if course_name != "" else ""), "Heading", true))
	_options.add_child(Kit.label("%s, wind %s from the %s, %s" % [Kit.sky(w)[0], Kit.wind(w.wind_ms, ui.settings.units), Kit.compass(w.wind_from_deg), Kit.temperature(w.temp_c, ui.settings.units)], "Body", true))
	var best := book.best_on(today, me)
	_options.add_child(Kit.label("Your best today: %s" % _score(best, book.days[today].par) if best else "You haven't finished it yet today.", "Strong", true))
	var before := book.days.keys().filter(func(d: String) -> bool: return d != today and book.best_on(d, me) > 0)
	before.sort()
	before.reverse()
	for day: String in before.slice(0, DAYS_SHOWN):
		var d: Dictionary = book.days[day]
		_options.add_child(Kit.label("%s: %s, hole %d of %s" % [day, _score(d.best[me], d.par), d.hole, d.course_name], "Small", true))


static func _score(strokes: int, par: int) -> String:
	return "%s (%s)" % [Kit.plural(strokes, "stroke"), Kit.to_par(strokes - par)]


func _pick_course(id: String) -> void:
	_find_course(id)
	_show_options()


func _start() -> void:
	_config.course_id = _course.get("id", "")
	_config.holes = PackedInt32Array()
	_last = RoundConfig.new().from_dict(_config.to_dict())
	var config: RoundConfig = RoundConfig.new().from_dict(_config.to_dict())
	config.day = DailyChallenge.today() if _config.mode == &"daily" else ""
	var list: Array = []
	if not ui.in_lobby:
		for p: PlayerInfo in [ui.settings.player] + (_friends if _config.mode in Practice.CONTESTS else []):
			list.append(p.to_dict())
			list[-1].id = "p%d" % list.size()
	send(&"start_round", { config = config.to_dict(), players = list })


## A plain list of the courses on this phone.
class CoursePick extends UiScreen:
	var _picked: Callable

	func _init(picked: Callable) -> void:
		super()
		_picked = picked

	func build() -> void:
		backing()
		var list := Kit.column([], 12)
		for c: Dictionary in ui.courses:
			var b := Kit.button(c.name, func() -> void:
				ui.close(self)
				_picked.call(c.id))
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			list.add_child(b)
		page("Choose a course", Kit.scroll(list))
