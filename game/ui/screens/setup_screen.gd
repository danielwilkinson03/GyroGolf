class_name SetupScreen
extends UiScreen
## Course, format, weather, options and who is playing. Remembers the last round.

const MAX_PLAYERS := 4
const FORMAT_HINTS := {
	&"stroke": "Fewest strokes wins.",
	&"match": "Win the most holes.",
	&"skins": "Win a hole outright to take its skin. Ties carry over.",
	&"stableford": "Points for each hole: 2 for par, more for better.",
	&"scramble": "Everyone on a team hits, then all play on from the best ball.",
	&"best_ball": "Everyone plays their own ball. The team's lowest score counts.",
}
const TIMES := { &"auto": "As it is", &"dawn": "Dawn", &"morning": "Morning", &"noon": "Midday", &"afternoon": "Afternoon", &"sunset": "Sunset", &"night": "Night" }
const MULLIGANS := { 0: "None", 1: "1 each", 3: "3 each", 5: "5 each", RoundConfig.NO_LIMIT: "Unlimited" }
const GIMMES_M: Array[float] = [0.0, 0.6, 0.9, 1.5, 2.4]

## Extra players sharing this phone, kept while the app is open.
static var _friends: Array[PlayerInfo] = []
## Who (see _key) -> team, 0 or 1. Kept by person, so nobody changes sides when someone else leaves.
static var _team_of := {}
static var _two_teams := false

var _config := RoundConfig.new()
var _course := {}
var _options := Kit.column()
var _people := Kit.column([], 12)
var _format_hint: Label


func _init(course_id := "") -> void:
	super()
	_config.course_id = course_id


func build() -> void:
	backing()
	var picked := _config.course_id
	_config.from_dict(ui.settings.last_round.to_dict())
	# Chosen for each round, or stats would quietly stop growing.
	_config.counts = true
	if picked != "":
		_config.course_id = picked
	for c: Dictionary in ui.courses:
		if c.id == _config.course_id:
			_course = c
	if _course.is_empty() and not ui.courses.is_empty():
		_course = ui.courses[0]
	_config.course_id = _course.get("id", "")
	# Hole choices from another course may not fit this one.
	if _config.course_id != ui.settings.last_round.course_id:
		_config.holes = PackedInt32Array()
	var start := Kit.button("Tee off", _start, "Primary")
	start.disabled = _course.is_empty()
	page("Set up your round", Kit.scroll(_options), [start])
	_show_options()


func back() -> void:
	ui.show_page(LobbyScreen.new() if ui.in_lobby else HomeScreen.new())


func handle_event(name: StringName, _data: Dictionary) -> void:
	if name == &"lobby":
		_show_people()


## The list of players outlives the settings around it, which are made anew after some choices.
func _clear_options() -> void:
	if _people.get_parent():
		_people.get_parent().remove_child(_people)
	Kit.clear(_options)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(_people) and not _people.get_parent():
		_people.free()


func _show_options() -> void:
	_clear_options()
	var course := Kit.button(_course.get("name", "Choose a course"), func() -> void: ui.show_page(CoursesScreen.new()))
	course.alignment = HORIZONTAL_ALIGNMENT_LEFT
	course.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_options.add_child(Kit.setting("Course", course))
	if _course.get("holes", 0) > 1:
		_options.add_child(Kit.setting("Holes", _hole_picker()))
	_format_hint = Kit.label("", "Small", true)
	_options.add_child(Kit.setting("Format", Kit.column([Kit.choice(Kit.FORMATS, _config.format, _pick_format), _format_hint], 8)))
	_pick_format(_config.format)
	_options.add_child(_people)
	_options.add_child(Kit.setting("Weather", _weather_picker()))
	_options.add_child(Kit.setting("Time of day", Kit.choice(TIMES, _config.time_of_day, func(v: StringName) -> void: _config.time_of_day = v)))
	_options.add_child(Kit.setting("Flags", Kit.choice({ false: "The usual spots", true: "New every round" }, _config.pin_seed != 0, func(v: bool) -> void: _config.pin_seed = int(v))))
	_options.add_child(Kit.setting("Mulligans", Kit.choice(MULLIGANS, _config.mulligans, func(v: int) -> void: _config.mulligans = v)))
	_options.add_child(Kit.setting("Gimmes", Kit.choice(_gimme_choices(), _config.gimme_m, func(v: float) -> void: _config.gimme_m = v)))
	_options.add_child(Kit.setting("Pick up after", Kit.choice({ 6: "6 strokes", 8: "8", 10: "10", RoundConfig.NO_LIMIT: "Never" }, _config.max_strokes, func(v: int) -> void: _config.max_strokes = v)))
	_options.add_child(Kit.setting("Stats and achievements", Kit.choice({ true: "Count this round", false: "Don't count it" }, _config.counts, func(v: bool) -> void: _config.counts = v)))


func _hole_picker() -> Control:
	var choices := _hole_choices()
	var own := not choices.has(_config.holes)
	var flow := Kit.choice(choices, _config.holes, func(v: PackedInt32Array) -> void:
		_config.holes = v
		# A list picked by hand is no longer the one shown on its button.
		if own:
			_show_options.call_deferred())
	var pick := Kit.button("Holes " + _list(_config.holes) if own else "Choose", func() -> void:
		ui.open(HolesSheet.new(_numbers(), _config.holes, func(v: PackedInt32Array) -> void:
			_config.holes = v
			_show_options())), "Choice")
	pick.name = "ChooseHoles"
	pick.toggle_mode = own
	pick.button_pressed = own
	flow.add_child(pick)
	return flow


## "2, 5 and 3 more"
static func _list(holes: PackedInt32Array) -> String:
	var shown := ", ".join(Array(holes.slice(0, 5)).map(func(n: int) -> String: return str(n)))
	return shown if holes.size() <= 5 else "%s and %d more" % [shown, holes.size() - 5]


func _weather_picker() -> Control:
	var flow := Kit.choice(Kit.WEATHERS, _config.weather, func(v: StringName) -> void:
		_config.weather = v
		if v == &"own":
			_edit_weather()
		_show_options.call_deferred())
	if _config.weather != &"own":
		return flow
	var edit := Kit.button(OwnWeatherSheet.describe(_config, ui.settings.units), _edit_weather, "Quiet", "pencil")
	edit.name = "EditWeather"
	edit.alignment = HORIZONTAL_ALIGNMENT_LEFT
	edit.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return Kit.column([flow, edit], 8)


func _edit_weather() -> void:
	ui.open(OwnWeatherSheet.new(_config, _show_options))


func _gimme_choices() -> Dictionary:
	var out := {}
	for m in GIMMES_M:
		out[m] = "Off" if m == 0.0 else "Inside " + Kit.short_distance(m, ui.settings.units)
	return out


func _pick_format(v: StringName) -> void:
	_config.format = v
	_format_hint.text = FORMAT_HINTS.get(v, "")
	_show_people()


## Hole lists -> names. Empty = all.
func _hole_choices() -> Dictionary:
	var numbers := _numbers()
	var count := numbers.size()
	var out := { PackedInt32Array(): "All %d" % count }
	if count >= 18:
		out[numbers.slice(0, 9)] = "Front 9"
		out[numbers.slice(9, 18)] = "Back 9"
	if count > 3:
		out[numbers.slice(0, 3)] = "First 3"
	return out


## The holes this course has: the map may lack some.
func _numbers() -> PackedInt32Array:
	return _course.get("numbers", PackedInt32Array(range(1, _course.get("holes", 0) + 1)))


func _show_people() -> void:
	Kit.clear(_people)
	_people.add_child(Kit.label("Players", "Heading"))
	var count := ui.lobby.size() if ui.in_lobby else _friends.size() + 1
	if _config.format in Kit.TEAM_FORMATS:
		if count > 2:
			_people.add_child(Kit.choice({ false: "One team", true: "Two teams" }, _two_teams, func(v: bool) -> void:
				_two_teams = v
				_show_people.call_deferred()))
		elif count == 1:
			_people.add_child(Kit.label("This is a team game. Add someone to play it with.", "Small", true))
	if ui.in_lobby:
		for i in ui.lobby.size():
			var d: Dictionary = ui.lobby[i]
			_people.add_child(PlayerRow.new(PlayerInfo.new().from_dict(d), "" if d.get("online", true) else "Reconnecting", _team_button(i, count)))
		return
	_people.add_child(_editable(ui.settings.player, 0, _team_button(0, count)))
	for i in _friends.size():
		_people.add_child(_editable(_friends[i], i + 1, _team_button(i + 1, count)))
	if _friends.size() + 1 < MAX_PLAYERS:
		var add := Kit.button("Add a player", _add_friend, "Quiet", "plus")
		add.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_people.add_child(add)
		var rival := Kit.button("Add a computer golfer", func() -> void: ui.open(RivalSheet.new(_add_rival)), "Quiet", "plus")
		rival.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_people.add_child(rival)
	if _friends.is_empty():
		_people.add_child(Kit.label("Friends can take turns with this phone.", "Small", true))


## Which team someone is on; a tap moves them to the other. None unless there are two teams.
func _team_button(place: int, count: int) -> Array:
	if not (_two_teams and count > 2 and _config.format in Kit.TEAM_FORMATS):
		return []
	var b := Kit.button("Team %d" % (_team(place) + 1), func() -> void:
		_team_of[_key(place)] = 1 - _team(place)
		_show_people.call_deferred())
	b.name = "Team%d" % place
	return [b]


## Every other player starts on the second team.
func _team(place: int) -> int:
	return _team_of.get_or_add(_key(place), place % 2)


## Someone in the list: a phone's id in a lobby, otherwise the player themselves.
func _key(place: int) -> Variant:
	if ui.in_lobby:
		return ui.lobby[place].id
	return _friends[place - 1] if place > 0 else ""


## The team of each player, in the order of the list.
func _teams(count: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	if _two_teams and count > 2 and _config.format in Kit.TEAM_FORMATS:
		for i in count:
			out.append(_team(i))
	return out


func _editable(p: PlayerInfo, order: int, extra: Array) -> Control:
	var buttons: Array = extra.duplicate()
	if p.rival == &"":
		buttons.append(Kit.button("", func() -> void: ui.open(PlayerSheet.new(p, _changed, order)), "Quiet", "pencil"))
	if order > 0:
		buttons.append(Kit.button("", func() -> void:
			_friends.erase(p)
			_team_of.erase(p)
			_show_people(), "Quiet", "close"))
	return PlayerRow.new(p, PlayerRow.describe(p), buttons)


func _add_friend() -> void:
	var p := PlayerInfo.new()
	p.name = "Player %d" % (_friends.size() + 2)
	var used := [ui.settings.player.color] + _friends.map(func(f: PlayerInfo) -> Color: return f.color)
	for c in Kit.PLAYER_COLORS:
		if c not in used:
			p.color = c
			break
	_friends.append(p)
	_show_people()
	ui.open(PlayerSheet.new(p, _changed, _friends.size()))


func _add_rival(p: PlayerInfo) -> void:
	_friends.append(p)
	_show_people()


func _changed() -> void:
	ui.save_settings()
	_show_people()


func _start() -> void:
	if _config.pin_seed != 0:
		_config.pin_seed = randi_range(1, 0x7fffffff)
	_config.teams = _teams(ui.lobby.size() if ui.in_lobby else _friends.size() + 1)
	ui.settings.last_round = _config
	var list: Array = []
	if not ui.in_lobby:
		for p: PlayerInfo in [ui.settings.player] + _friends:
			list.append(p.to_dict())
			list[-1].id = "p%d" % list.size()
	send(&"start_round", { config = _config.to_dict(), players = list })
