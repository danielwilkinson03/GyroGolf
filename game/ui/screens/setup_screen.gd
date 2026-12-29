class_name SetupScreen
extends UiScreen
## Course, format, weather and who is playing. Remembers the last round.

const MAX_PLAYERS := 4

## Extra players sharing this phone, kept while the app is open.
static var _friends: Array[PlayerInfo] = []

var _config := RoundConfig.new()
var _course := {}
var _options := Kit.column()
var _people := Kit.column([], 12)


func _init(course_id := "") -> void:
	super()
	_config.course_id = course_id


func build() -> void:
	backing()
	var picked := _config.course_id
	_config.from_dict(ui.settings.last_round.to_dict())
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
	start.custom_minimum_size.x = 340
	start.disabled = _course.is_empty()
	page("Set up your round", Kit.row([Kit.scroll(_options), Kit.scroll(_people)], 48), [start])
	_people.get_parent().get_parent().size_flags_stretch_ratio = 0.62
	_show_options()
	_show_people()


func back() -> void:
	ui.show_page(LobbyScreen.new() if ui.in_lobby else HomeScreen.new())


func handle_event(name: StringName, _data: Dictionary) -> void:
	if name == &"lobby":
		_show_people()


func _show_options() -> void:
	Kit.clear(_options)
	var course := Kit.button(_course.get("name", "Choose a course"), func() -> void: ui.show_page(CoursesScreen.new()))
	course.alignment = HORIZONTAL_ALIGNMENT_LEFT
	course.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_options.add_child(Kit.setting("Course", course))
	var holes := _hole_choices()
	if holes.size() > 1:
		_options.add_child(Kit.setting("Holes", Kit.choice(holes, _config.holes, func(v: PackedInt32Array) -> void: _config.holes = v)))
	_options.add_child(Kit.setting("Format", Kit.choice(Kit.FORMATS, _config.format, func(v: StringName) -> void: _config.format = v)))
	_options.add_child(Kit.setting("Weather", Kit.choice(Kit.WEATHERS, _config.weather, func(v: StringName) -> void: _config.weather = v)))
	_options.add_child(Kit.setting("Pick up after", Kit.choice({ 6: "6 strokes", 8: "8", 10: "10", RoundConfig.NO_LIMIT: "Never" }, _config.max_strokes, func(v: int) -> void: _config.max_strokes = v)))


## Hole lists -> names. Empty = all.
func _hole_choices() -> Dictionary:
	var count: int = _course.get("holes", 0)
	var out := { PackedInt32Array(): "All %d" % count }
	if count >= 18:
		out[PackedInt32Array(range(1, 10))] = "Front 9"
		out[PackedInt32Array(range(10, 19))] = "Back 9"
	if count > 3:
		out[PackedInt32Array(range(1, 4))] = "First 3"
	return out


func _show_people() -> void:
	Kit.clear(_people)
	_people.add_child(Kit.label("Players", "Heading"))
	if ui.in_lobby:
		for d: Dictionary in ui.lobby:
			_people.add_child(PlayerRow.new(PlayerInfo.new().from_dict(d), "" if d.get("online", true) else "Reconnecting"))
		return
	_people.add_child(_editable(ui.settings.player, 0))
	for i in _friends.size():
		_people.add_child(_editable(_friends[i], i + 1))
	if _friends.size() + 1 < MAX_PLAYERS:
		var add := Kit.button("Add a player", _add_friend, "Quiet", "plus")
		add.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_people.add_child(add)
		var rival := Kit.button("Add a computer golfer", func() -> void: ui.open(RivalSheet.new(_add_rival)), "Quiet", "plus")
		rival.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_people.add_child(rival)
	if _friends.is_empty():
		_people.add_child(Kit.label("Friends can take turns with this phone.", "Small", true))


func _editable(p: PlayerInfo, order: int) -> Control:
	var buttons: Array = [Kit.button("", func() -> void: ui.open(PlayerSheet.new(p, _changed, order)), "Quiet", "pencil")]
	if order > 0:
		buttons.append(Kit.button("", func() -> void:
			_friends.erase(p)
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
	ui.settings.last_round = _config
	var list: Array = []
	if not ui.in_lobby:
		for p: PlayerInfo in [ui.settings.player] + _friends:
			list.append(p.to_dict())
			list[-1].id = "p%d" % list.size()
	send(&"start_round", { config = _config.to_dict(), players = list })
