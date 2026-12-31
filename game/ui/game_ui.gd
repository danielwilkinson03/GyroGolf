class_name GameUi
extends CanvasLayer
## Every screen, menu and read-out. Shows what events say and reports what the player does through
## `command`. Holds one page (home, setup, play…) with any number of sheets on top.

signal command(name: StringName, args: Dictionary)

## The canvas across and down on the upright phone.
const CANVAS := Vector2i(1080, 1920)
## Everything is this much bigger with the bigger text of the settings.
const BIG_TEXT := 1.15
const EDGE := 36.0
const NOTICE_SECONDS := 4.5

var settings := GameSettings.new()
var courses: Array = []
var can_resume := false
var casting := false
## The TV shows the game itself (see TvScreen) and this phone is only the remote: no course behind
## the screens here, and only what there is to press during a round.
var remote := false
var course: CourseData
## In a contest everyone plays from the first player's tee, also once that player has left.
var contest_tee := 0

# Playing with other phones. Without a session everyone is on this phone.
var in_lobby := false
var joining := false                   ## waiting for the `joined` answer
var hosting := false
var my_id := ""
var lobby: Array = []
var link := {}                         ## the `hosted` answer: code and link

# The round being played.
var players := {}                      ## id -> PlayerInfo, in playing order
var config := RoundConfig.new()
var weather := WeatherState.new()
var course_name := ""
var card := {}                         ## last scorecard, {} before the first

var replays := { last = false, best = false }   ## which shots of this hole there are to watch again

# Set by App before this enters the tree. Their screens find them here.
var coach: SwingCoach
var records: Records
var rivals: Rivals
var practice_book: PracticeBook
var updater: Updater

var _root := Control.new()
var _dark := ColorRect.new()           ## in place of the course while this is the remote
var _page: UiScreen
var _new_round := false
var _sheets: Array[UiScreen] = []
var _notices := VBoxContainer.new()
var _warned := {}
var _pressed_on := 0                   ## the screen that got the press now being handled, as an instance id


func _ready() -> void:
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = Kit.theme()
	add_child(_root)
	_dark.color = Kit.INK
	_dark.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dark.visible = false
	_root.add_child(_dark)
	_notices.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_notices.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_notices.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_notices.z_index = 10
	_root.add_child(_notices)
	get_viewport().size_changed.connect(_place)
	_place()


## Godot reports one press of a finger twice: as a mouse, then as a touch. If the first already closed
## or opened a menu, the second would press whatever is there now, so it stops here.
func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		_pressed_on = top().get_instance_id() if event.pressed and top() else 0
	elif event is InputEventScreenTouch and event.pressed:
		if _pressed_on and _pressed_on != top().get_instance_id():
			get_viewport().set_input_as_handled()
		_pressed_on = 0


func go_back() -> void:
	if not _sheets.is_empty():
		_sheets[-1].back()
	elif _page:
		_page.back()


## Called every frame while a swing is awaited; see SwingDetector.progress().
func set_meter(progress: Dictionary) -> void:
	if _page is PlayScreen:
		_page.set_meter(progress)


## The course about to be played, for the mini-map.
func set_course(p_course: CourseData) -> void:
	course = p_course


func handle_event(name: StringName, data: Dictionary) -> void:
	match name:
		&"replay":
			replays = { last = data.last, best = data.best }
		&"back":
			go_back()
			return
		&"menu":
			settings.from_dict(data.settings)
			courses = data.courses
			can_resume = data.can_resume
			card = {}
			_place()
			# Joining ends any round of our own first, and the lobby must stay to show the answer.
			if joining:
				return
			show_page(LobbyScreen.new() if in_lobby else HomeScreen.new())
		&"loading":
			if not _page is LoadingScreen:
				show_page(LoadingScreen.new())
		&"notice":
			notice(data.text)
		&"courses":
			courses = data.courses
		&"round_dropped":
			can_resume = false
		&"lobby":
			lobby = data.players
			hosting = data.hosting
			my_id = data.you
			in_lobby = my_id != ""
		&"hosted":
			if data.ok:
				link = data
		&"joined":
			joining = false
		&"calibration":
			if data.finished:
				settings.profile.calibrated = true
		&"join_request":
			open(JoinRequestSheet.new(str(data.code), data.in_round))
		&"cast":
			casting = data.on
		&"cast_opened":
			if not data.ok:
				open(HelpSheet.new(HelpSheet.CASTING))
		&"device":
			_check_device(data)
		&"round":
			course_name = data.course_name
			config = RoundConfig.new().from_dict(data.config)
			weather = WeatherState.new().from_dict(data.weather)
			if config.weather == &"live" and not weather.live:
				notice("Live weather can't be reached, so this is saved or typical weather.")
			card = {}
			# On a guest's phone the last round can still be up, perhaps of another kind.
			_new_round = true
			_read_players(data.players)
			contest_tee = players.values()[0].tee_index if players else 0
		&"hole":
			if data.has("weather"):
				weather = WeatherState.new().from_dict(data.weather)
			# Another practice shot can be on another green, and the player is still choosing.
			if not top() is SpotSheet:
				close_all()
			if not _page is PlayScreen or _new_round:
				_new_round = false
				show_page(PlayScreen.new())
		&"scorecard", &"round_over":
			card = data
			close_all()
			var special := Practice.result_sheet(config, name)
			open(special if special else ScorecardSheet.new(name))
	if _page:
		_page.handle_event(name, data)
	for sheet: UiScreen in _sheets.duplicate():
		sheet.handle_event(name, data)


func show_page(page: UiScreen) -> void:
	close_all()
	if _page:
		_page.closed()
		_root.remove_child(_page)
		_page.queue_free()
	_page = page
	_add(page)


func open(sheet: UiScreen) -> void:
	_sheets.append(sheet)
	_add(sheet)
	_show_top()


func close(sheet: UiScreen) -> void:
	if sheet in _sheets:
		_sheets.erase(sheet)
		sheet.closed()
		_root.remove_child(sheet)
		sheet.queue_free()
		_show_top()


## Hides what a covering sheet is on top of.
func _show_top() -> void:
	var covered := false
	for i in range(_sheets.size() - 1, -1, -1):
		_sheets[i].visible = not covered
		covered = covered or _sheets[i].covers
	if _page:
		_page.visible = not covered


## The TV has taken over the picture, or given it back.
func set_remote(on: bool) -> void:
	remote = on
	_dark.visible = on
	Kit.dress_remote(_root.theme, on)
	notice("Your phone is now the remote" if on else "Playing on your phone")
	if _page is PlayScreen:
		_page.refresh()
	elif _page is HomeScreen:
		_page.refresh()
	for sheet: UiScreen in _sheets:
		if sheet is PauseSheet:
			sheet.refresh()


## The two ways to play. Without a TV to play on yet, Android's own picker opens to choose one.
func mode_choice() -> Control:
	var choice := Kit.choice({ false: "This phone", true: "TV" }, remote, func(_tv: bool) -> void: pass)
	(choice.get_child(0) as Button).pressed.connect(_play_on.bind(false))
	(choice.get_child(1) as Button).pressed.connect(func() -> void:
		if not remote:
			# It stays on the phone until a TV has really come.
			(choice.get_child(0) as Button).button_pressed = true
		_play_on(true))
	return choice


func _play_on(tv: bool) -> void:
	if settings.play_on_tv != tv:
		settings.play_on_tv = tv
		save_settings()
	if tv and not remote:
		command.emit(&"cast", {})


func close_all() -> void:
	for sheet: UiScreen in _sheets.duplicate():
		close(sheet)


func is_sheet(screen: UiScreen) -> bool:
	return screen in _sheets


func page() -> UiScreen:
	return _page


func top() -> UiScreen:
	return _sheets[-1] if not _sheets.is_empty() else _page


## Whether a screen that lets nothing through is up and has faded in.
func hides_course() -> bool:
	return ([_page] + _sheets).any(func(s: UiScreen) -> bool: return s and s.opaque and s.is_visible_in_tree() and s.modulate.a >= 1.0)


func save_settings() -> void:
	var d := settings.to_dict()
	# The measured swing belongs to App. Our copy may be older than the last calibration.
	d.erase("profile")
	command.emit(&"settings", d)
	_place()
	if _page is PlayScreen:
		_page.refresh()


## A short message over whatever is showing.
func notice(text: String) -> void:
	for old: Control in _notices.get_children():
		if old.get_child(0).text == text:
			return
	var l := Kit.label(text, "Strong")
	l.add_theme_color_override("font_color", Kit.INK)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var p := Kit.panel(l, "Notice")
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_notices.add_child(p)
	Kit.wrap_at(l, minf(_root.size.x - EDGE * 2.0 - 80.0, 1100.0))
	_notices.move_to_front()
	var t := p.create_tween()
	t.tween_interval(NOTICE_SECONDS)
	t.tween_property(p, "modulate:a", 0.0, 0.25)
	t.tween_callback(p.queue_free)


## Does this player swing this phone? Without a session everyone does, except computer golfers.
func is_local(player_id: String) -> bool:
	var p: PlayerInfo = players.get(player_id)
	return (my_id == "" or player_id == my_id) and not (p and p.rival != &"")


## May this phone move the round on (next hole, remove a player)?
func leads() -> bool:
	return my_id == "" or hosting


func leave_round() -> void:
	leave_lobby()
	command.emit(&"leave_round", {})


func leave_lobby() -> void:
	joining = false
	in_lobby = false
	hosting = false
	my_id = ""
	lobby = []
	link = {}


func _add(screen: UiScreen) -> void:
	screen.ui = self
	_root.add_child(screen)
	screen.add_child(screen.body)
	_place()
	screen.build()
	_notices.move_to_front()
	screen.modulate.a = 0.0
	screen.create_tween().tween_property(screen, "modulate:a", 1.0, 0.12)


func _read_players(list: Array) -> void:
	players.clear()
	for d: Dictionary in list:
		var p: PlayerInfo = PlayerInfo.new().from_dict(d)
		players[p.id] = p


## Text size, and room for the camera hole and rounded corners.
func _place() -> void:
	var window := get_window()
	var factor := BIG_TEXT if settings.tv_layout == &"on" else 1.0
	# Setting these announces a new size, which leads back here.
	if window.content_scale_size != CANVAS:
		window.content_scale_size = CANVAS
	if not is_equal_approx(window.content_scale_factor, factor):
		window.content_scale_factor = factor
	var edges := _edges(window)
	for screen: UiScreen in [_page] + _sheets:
		if screen:
			screen.body.offset_left = edges.x
			screen.body.offset_top = edges.y
			screen.body.offset_right = -edges.z
			screen.body.offset_bottom = -edges.w
	_notices.offset_top = edges.y


## Left, top, right, bottom, in canvas units.
func _edges(window: Window) -> Vector4:
	var safe := Rect2(DisplayServer.get_display_safe_area())
	var full := Vector2(window.size)
	var unit := get_viewport().get_visible_rect().size.x / maxf(full.x, 1.0)
	if not OS.has_feature("mobile") or safe.size.x <= 0.0:
		return Vector4.ONE * EDGE
	return Vector4(maxf(safe.position.x * unit, EDGE), maxf(safe.position.y * unit, EDGE), maxf((full.x - safe.end.x) * unit, EDGE), maxf((full.y - safe.end.y) * unit, EDGE))


func _check_device(info: Dictionary) -> void:
	var low: bool = info.get("battery", 100) <= 15 and not info.get("charging", false)
	_warn_once(&"heat", info.get("thermal", 0) >= 3, "Your phone is getting hot. The picture is simpler until it cools down.")
	_warn_once(&"battery", low, "Battery at %d%%. Plug in soon." % info.get("battery", 0))
	_warn_once(&"saver", info.get("power_saver", false), "Battery saver is on. The game runs smoother with it off.")


func _warn_once(key: StringName, on: bool, text: String) -> void:
	if on and not _warned.get(key, false):
		notice(text)
	_warned[key] = on
