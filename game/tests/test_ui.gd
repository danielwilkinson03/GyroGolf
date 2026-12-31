extends TestCase


func _gallery(size := Vector2i(1080, 2410), big := false, remote := false) -> UiGallery:
	# The screen of the test before is gone after a frame. Two would fight over the window's scale.
	await tree.process_frame
	tree.root.size = size
	tree.root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	tree.root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	var g := UiGallery.new()
	g.big = big
	g.remote = remote
	add_child(g)
	return g


func _layout(size: Vector2i, big: bool, remote := false) -> void:
	var g := await _gallery(size, big, remote)
	for name: String in g.scenes():
		g.show_scene(name)
		# This one works out its numbers on a worker thread before it shows them.
		var top := g.ui.top()
		if top is ConditionsSheet:
			check(await wait_until(top.ready_to_read, 5.0), "%s: numbers arrive" % name)
		for i in 3:
			await tree.process_frame
		var bad := g.problems()
		if remote:
			bad += g.problems(g.tv.hud)
		check(bad.is_empty(), "%s: %s" % [name, "; ".join(bad)])


func test_phone_layout() -> void:
	await _layout(Vector2i(1080, 2410), false)


func test_short_phone_layout() -> void:
	await _layout(Vector2i(1080, 1920), false)


func test_remote_and_tv_layout() -> void:
	await _layout(Vector2i(1080, 2410), false, true)


func test_big_text_on_a_phone() -> void:
	await _layout(Vector2i(1080, 2410), true)


## What can be seen on the phone, as text.
func _seen(g: UiGallery) -> String:
	var words := PackedStringArray()
	for c: Control in g.ui.top().find_children("*", "Control", true, false):
		if (c is Label or c is Button) and c.is_visible_in_tree():
			words.append(c.text)
	return " | ".join(words)


func test_the_phone_is_only_a_remote_while_a_tv_shows_the_game() -> void:
	var g := await _gallery(Vector2i(1080, 2410), false, true)
	var hud := g.tv.hud
	g.show_scene("home")
	check(hud.show_now == TvHud.Show.TITLE and hud.hides_course(), "the TV says where to start")
	g.start_hole(2)
	check(hud.show_now == TvHud.Show.INTRO, "the flyover is on the TV")
	check(g.press("SkipShot"), "and can be skipped from the phone")
	g.turn()
	g.press("I'm ready")
	check(hud.show_now == TvHud.Show.AIM, "the shot is on the TV")
	var words := _seen(g)
	check(words.contains("Swing") and words.contains("Driver") and words.contains("Slide left or right"), "aim, club and swing: " + words)
	check(not words.contains("Hole 1") and not words.contains("downhill") and not words.contains("ground"), "nothing to read: " + words)
	g.press("Swing")
	g.ui.handle_event(&"swing_state", { player_id = "a", state = &"arming" })
	check(hud.show_now == TvHud.Show.SWING and not _seen(g).contains("stance"), "the TV has the meter")
	var ghost := g.shot()
	ghost.shot.points = ghost.shot.points.slice(0, 2)
	g.ui.handle_event(&"practice", ghost)
	check(hud.show_now == TvHud.Show.FLIGHT and g.ui.page().mode == PlayScreen.Mode.AIM, "a practice ball flies on the TV")
	g.ui.handle_event(&"swing_state", { player_id = "a", state = &"arming" })
	check(hud.show_now == TvHud.Show.SWING, "and doesn't hold up the next swing")
	g.ui.handle_event(&"shot", g.shot())
	check(hud.show_now == TvHud.Show.FLIGHT and not _seen(g).contains("Carry"), "the numbers are on the TV")
	g.ui.handle_event(&"scorecard", g.card(3, 1, 1, &"stroke"))
	check(hud.show_now == TvHud.Show.CARD, "so is the card")
	check(_seen(g).contains("Next hole"), "with its button on the phone")


func test_a_tv_can_come_and_go_during_a_round() -> void:
	var g := await _gallery(Vector2i(1080, 2410), false, true)
	var hud := g.tv.hud
	hud.rest()
	g.start_hole(2)
	g.turn()
	hud.wake()
	check(hud.show_now == TvHud.Show.AIM, "the TV joins in halfway")
	g.ui.set_remote(false)
	check(_seen(g).contains("Hole 1") and _seen(g).contains("ground"), "without a TV the phone shows it all: " + _seen(g))
	g.menu()
	hud.wake()
	check(hud.show_now == TvHud.Show.TITLE, "an old round is forgotten")


func test_the_pause_menu_follows_the_tv() -> void:
	var g := await _gallery()
	g.show_scene("pause")
	check(not _seen(g).contains("Aim on the map"), "on the phone the map is on the play screen")
	g.ui.set_remote(true)
	check(_seen(g).contains("Aim on the map"), "on the remote it is here: " + _seen(g))
	g.ui.set_remote(false)
	check(not _seen(g).contains("Aim on the map"), "and back")


func test_choosing_where_to_play() -> void:
	var g := await _gallery()
	g.show_scene("home")
	g.press("TV")
	check(g.ui.settings.play_on_tv and g.sent.any(func(c: Array) -> bool: return c[0] == &"cast"), "without a TV the picker opens")
	var phone: Button = g.ui.page().find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.text == "This phone")[0]
	check(phone.button_pressed, "and it says phone until a TV comes")
	g.sent.clear()
	g.ui.set_remote(true)
	g.press("This phone")
	check(not g.ui.settings.play_on_tv and g.sent.any(func(c: Array) -> bool: return c[0] == &"settings" and not c[1].play_on_tv), "back to the phone, and remembered")


## Events can arrive late or in any order, above all from another phone. None may break a screen.
func test_any_event_on_any_screen() -> void:
	var g := await _gallery()
	var done := 0
	for name: String in g.scenes():
		for event: String in ["swing_state", "practice", "shot", "outcome", "turn", "courses", "search_results", "import_progress", "import_done", "calibration", "lobby", "cast", "device", "hosted", "joined", "notice", "back", "scorecard", "round_over", "loading", "menu"]:
			g.show_scene(name)
			if event == "back" and g.ui.top() is HomeScreen:
				continue                   # that closes the app
			g.ui.handle_event(StringName(event), _sample(g, event))
			done += 1
		await tree.process_frame
	check(done > 700 and g.ui.page() is HomeScreen, "all sent")


## Screens come and go all evening, so none may leave pieces of itself in memory.
func test_closed_screens_are_freed() -> void:
	var g := await _gallery()
	for name: String in g.scenes():
		g.menu()
		await tree.process_frame
		var before := Node.get_orphan_node_ids().size()
		g.show_scene(name)
		g.menu()
		await tree.process_frame
		check(Node.get_orphan_node_ids().size() == before, "%s leaves nodes behind" % name)


func _sample(g: UiGallery, event: String) -> Dictionary:
	match event:
		"swing_state":
			return { player_id = "a", state = &"address" }
		"practice", "shot":
			return g.shot()
		"outcome":
			return { player_id = "a", strokes = 2, penalty = 0, message = "Fairway", lie = 3, pos = Vector3.ZERO, done = false }
		"turn":
			var t := TurnInfo.new()
			t.player_id = "a"
			return t.to_dict()
		"courses":
			return { courses = [] }
		"search_results":
			return { ok = false, error = "No internet.", results = [] }
		"import_progress":
			return { fraction = 0.5, text = "Trees" }
		"import_done":
			return { ok = false, error = "Too few holes mapped there.", id = "" }
		"calibration":
			return { done = 1, total = 3, message = "Good", finished = false }
		"lobby":
			return { players = [], hosting = false, you = "" }
		"cast":
			return { on = false }
		"device":
			return { thermal = 0, battery = 10, charging = false, power_saver = true }
		"hosted":
			return { ok = false, error = "No Wi-Fi.", code = "", link = "" }
		"joined":
			return { ok = false, error = "No round with that code." }
		"notice":
			return { text = "Hello" }
		"scorecard", "round_over":
			return g.card(3, 3, 2, &"match")
		"loading":
			return { text = "Loading", fraction = 0.1 }
		"menu":
			return { settings = GameSettings.new().to_dict(), courses = [], can_resume = false }
	return {}


func test_phone_is_only_passed_between_people() -> void:
	var g := await _gallery()
	g.start_hole(2)
	g.turn()
	check(g.ui.page().mode == PlayScreen.Mode.HANDOVER, "two people pass the phone")
	g.start_hole(2)
	g.ui.players.values()[1].rival = &"tour"
	g.ui.page()._last_local = ""
	g.turn()
	check(g.ui.page().mode == PlayScreen.Mode.AIM, "one person against the computer doesn't")


func test_shot_controls() -> void:
	var g := await _gallery()
	g.show_scene("tee")
	var play: PlayScreen = g.ui.page()
	g.sent.clear()
	check(g.press("ShorterClub") and g.sent.pop_back() == [&"club", { id = &"3W" }], "next club")
	g.press("Swing")
	check(g.sent.pop_back() == [&"arm", { practice = false, putting = false }], "swing arms the detector")
	g.press("Practice")
	check(g.sent.pop_back() == [&"arm", { practice = true, putting = false }], "practice arms too")
	var drag := InputEventMouseMotion.new()
	drag.button_mask = MOUSE_BUTTON_MASK_LEFT
	drag.relative = Vector2(100, 0)
	play._on_drag(drag)
	play._on_drag(drag)
	await tree.process_frame
	await tree.process_frame
	var aims := g.sent.filter(func(c: Array) -> bool: return c[0] == &"aim")
	check(aims.size() == 1 and is_equal_approx(aims[0][1].delta, 200.0 * PlayScreen.AIM_DEG_PER_UNIT), "one aim change per frame: %s" % [aims])
	g.ui.handle_event(&"swing_state", { player_id = "a", state = &"address" })
	g.sent.clear()
	g.ui.handle_event(&"back", {})
	check(g.sent == [[&"disarm", {}]], "back stops a swing")


func test_map_tap_aims_where_you_tapped() -> void:
	var g := await _gallery()
	g.show_scene("map")
	for i in 3:
		await tree.process_frame
	var sheet: MapSheet = g.ui.top()
	var map := sheet._map
	var play: PlayScreen = g.ui.page()
	var spot := Vector2(play.turn.ball.x, play.turn.ball.z).lerp(play.hole.pin, 0.5) + Vector2(12, 5)
	check(map.to_world(map.to_map(spot)).distance_to(spot) < 0.01, "map maths goes both ways")
	var tap := InputEventMouseButton.new()
	tap.button_index = MOUSE_BUTTON_LEFT
	tap.pressed = true
	tap.position = map.to_map(spot)
	map._gui_input(tap)
	var last: Array = g.sent.pop_back()
	check(last[0] == &"aim", "sends an aim")
	check_near(last[1].deg, Heading.between(play.turn.ball, Vector3(spot.x, 0, spot.y)), 0.1, "toward the spot")


## With other phones, each phone only swings for its own player, and only the host moves on.
func test_other_phones() -> void:
	var g := await _gallery()
	g.show_scene("other_player")
	var play: PlayScreen = g.ui.page()
	check(play.mode == PlayScreen.Mode.WAIT and not play._swing_button.is_visible_in_tree(), "no swing on another player's turn")
	g.turn(0)
	check(play.mode == PlayScreen.Mode.AIM and play._swing_button.is_visible_in_tree(), "swing on your own turn")
	g.show_scene("scorecard_guest")
	check(not _has_button(g, "Next hole"), "a guest can't move the round on")
	g.lobby(false, "b")
	check(g.ui.page() is PlayScreen, "a lobby update mid-round stays on the course")


func _has_button(g: UiGallery, text: String) -> bool:
	return g.ui.top().find_children("*", "Button", true, false).any(func(b: Button) -> bool: return b.text == text)


func test_lost_connection_leaves_the_lobby() -> void:
	var g := await _gallery()
	g.show_scene("lobby_guest")
	g.ui.handle_event(&"lobby", { players = [], hosting = false, you = "" })
	g.menu()
	check(g.ui.page() is HomeScreen, "back home")


## App ends any round of its own before joining, which sends `menu` before the answer.
func test_failed_join_says_why() -> void:
	(await _gallery()).queue_free()
	await tree.process_frame
	var app: App = load("res://app/app.tscn").instantiate()
	add_child(app)
	app.ui.show_page(LobbyScreen.new())
	for c in "7K3M9X":
		_press(app, "Key" + c)
	check(_press(app, "Join"), "Join is ready after six letters")
	await wait_until(func() -> bool: return not app.ui.joining, 20.0)
	check(app.ui.page() is LobbyScreen and _press(app, "Key7"), "still on the lobby, ready to try again")


func test_settings_keep_the_calibration() -> void:
	var g := await _gallery()
	g.show_scene("home_first_time")
	g.ui.handle_event(&"calibration", { done = 3, total = 3, message = "", finished = true })
	check(not _has_button(g, "Set up your swing (1 minute)"), "no longer asks for it")
	g.ui.save_settings()
	check(not g.sent.back()[1].has("profile"), "saving settings can't undo it")


func test_leaving_a_screen_stops_what_it_started() -> void:
	var g := await _gallery()
	g.show_scene("calibrate_swings")
	g.ui.handle_event(&"scorecard", g.card(3, 1, 2, &"stroke"))
	check(g.sent.back()[0] == &"cancel_calibration", "calibration")
	g.show_scene("course_import")
	g.press("Play here")
	check(g.sent.back()[0] == &"cancel_import", "import")
	g.show_scene("record")
	g.press("Start recording")
	g.menu()
	check(g.sent.back()[0] == &"stop_recording", "recording")


func test_holes_fit_the_course() -> void:
	var g := await _gallery()
	g.show_scene("home")
	g.ui.settings.last_round.course_id = "removed"
	g.ui.settings.last_round.holes = PackedInt32Array(range(10, 19))
	g.ui.show_page(SetupScreen.new())
	g.press("Tee off")
	check(g.sent.back()[1].config.course_id == "demo" and g.sent.back()[1].config.holes.is_empty(), "all holes of the course that is left")


func test_controls_wait_after_a_drop() -> void:
	var g := await _gallery()
	g.show_scene("approach")
	var play: PlayScreen = g.ui.page()
	g.ui.handle_event(&"outcome", _sample(g, "outcome"))
	check(not play._swing_button.is_visible_in_tree(), "hidden while the result shows")
	g.turn(0, 100.0, Surface.ROUGH)
	check(play._swing_button.is_visible_in_tree(), "back for the next shot")
	g.ui.settings.units = &"metres"
	g.ui.save_settings()
	check(play._distance.text == "100 m", "units change at once: " + play._distance.text)
	g.press("Shape")
	g.ui.handle_event(&"swing_state", { player_id = "a", state = &"arming" })
	check(g.ui.top() == play, "shaping closes when a swing starts")
	g.ui.handle_event(&"swing_state", { player_id = "a", state = &"idle" })
	g.turn(0, 100.0, Surface.ROUGH)
	g.press("Shape")
	g.turn(0, 100.0, Surface.ROUGH)
	check(g.ui.top() is ShapeSheet, "stays for the same shot")
	g.turn(0, 60.0, Surface.ROUGH)
	check(g.ui.top() == play, "closes when the shot is another, as after a mulligan")
	g.press("Shape")
	g.ui.handle_event(&"outcome", _sample(g, "outcome"))
	check(g.ui.top() == play, "closes when the turn is over")


func _touch(at: Vector2, pressed: bool) -> void:
	var t := InputEventScreenTouch.new()
	t.position = at * Vector2(tree.root.size) / tree.root.get_visible_rect().size
	t.pressed = pressed
	Input.parse_input_event(t)
	for i in 3:
		await tree.process_frame


func _tap(at: Vector2) -> void:
	await _touch(at, true)
	await _touch(at, false)


## In build 0.153 the first touch of a slider closed the sheet and pressed Swing underneath. Only the
## whole game showed it: there every change to the shot is answered with a new turn.
func test_sliders_do_not_press_what_is_under_them() -> void:
	(await _gallery()).queue_free()
	await tree.process_frame
	var app: App = load("res://app/app.tscn").instantiate()
	add_child(app)
	app.ui.command.emit(&"start_round", { config = { course_id = "demo", weather = &"calm" }, players = [] })
	check(await wait_until(func() -> bool: return app.game != null and app.game.phase == Game.Phase.INTRO, 60.0), "round starts")
	app.ui.command.emit(&"skip", {})
	check(await wait_until(func() -> bool: return app.game.phase == Game.Phase.AIMING, 60.0), "ready to aim")
	var play: PlayScreen = app.ui.page()
	await tree.process_frame
	var sent: Array[StringName] = []
	app.ui.command.connect(func(name: StringName, _args: Dictionary) -> void: sent.append(name))
	await _tap(play._shape.get_global_rect().get_center())
	var sheet := app.ui.top() as ShapeSheet
	check(sheet != null, "Shape opens")
	if not sheet:
		return
	for key: String in sheet._sliders:
		var box: Rect2 = sheet._sliders[key].get_global_rect()
		for part: float in [0.8, 0.3]:
			await _tap(box.position + box.size * Vector2(part, 0.5))
			check(app.ui.top() == sheet, "still open after a touch on %s" % key)
		check(app.game.turn.setup.get(key) < 0.0, "%s is set" % key)
	check(sent.all(func(name: StringName) -> bool: return name == &"shape"), "nothing else was pressed: %s" % [sent])
	app.queue_free()


## A menu that a press closes or opens must not hand that same press on.
func test_one_press_reaches_one_screen() -> void:
	var g := await _gallery()
	g.show_scene("shape")
	var play: PlayScreen = g.ui.page()
	for i in 3:
		await tree.process_frame
	var slider: HSlider = g.ui.top()._sliders.spin
	slider.value_changed.connect(func(_v: float) -> void: g.ui.close(g.ui.top()))
	g.sent.clear()
	var swing := play._swing_button.get_global_rect().get_center()
	check(slider.get_global_rect().has_point(swing), "the slider lies over Swing")
	await _tap(swing)
	check(g.ui.top() == play and g.sent.all(func(c: Array) -> bool: return c[0] == &"shape"), "closed, and Swing not pressed: %s" % [g.sent])
	await _tap(swing)
	check(g.sent.back()[0] == &"arm", "the next press counts")


## Wherever a menu draws a plate, also between its controls, a touch stays on it.
func test_plates_block_touches() -> void:
	var g := await _gallery()
	var plates := 0
	for name: String in g.scenes():
		g.show_scene(name)
		var top := g.ui.top()
		if not g.ui.is_sheet(top):
			continue
		for i in 3:
			await tree.process_frame
		for plate: PanelContainer in top.find_children("*", "PanelContainer", true, false):
			if not plate.is_visible_in_tree() or plate.theme_type_variation != &"Sheet":
				continue
			plates += 1
			var box := plate.get_global_rect().grow(-2.0)
			for x in 12:
				for y in 12:
					var move := InputEventMouseMotion.new()
					move.position = box.position + box.size * Vector2(x, y) / 11.0
					move.global_position = move.position
					tree.root.push_input(move, true)
					var hit := tree.root.gui_get_hovered_control()
					check(hit != null and top.is_ancestor_of(hit), "%s lets a touch through at %s" % [name, move.position])
	check(plates >= 4, "found the menus: %d" % plates)


func test_cancel_needs_two_taps() -> void:
	var g := await _gallery()
	g.show_scene("stance")
	g.sent.clear()
	g.press("Tap twice to cancel")
	check(g.sent.is_empty(), "one is not enough")
	g.press("Tap twice to cancel")
	check(g.sent == [[&"disarm", {}]], "two are")


func test_host_keeps_the_group_after_a_round() -> void:
	var g := await _gallery()
	g.lobby(true, "a")
	g.start_hole(3)
	g.ui.handle_event(&"round_over", g.card(3, 3, 3, &"stroke"))
	g.sent.clear()
	g.press("Finish")
	check(g.ui.page() is LobbyScreen and g.sent.is_empty(), "back to the lobby, nobody is cut off")


func test_calibration_from_home_ends_on_its_own_screen() -> void:
	var g := await _gallery()
	g.show_scene("calibrate_done")
	check(g.ui.top() is CalibrationSheet and _has_button(g, "Done"), "says it worked")
	g.press("Done")
	check(g.ui.top() is HomeScreen, "then home")


func test_round_setup_is_remembered() -> void:
	var g := await _gallery()
	g.show_scene("setup")
	for choice: String in ["Back 9", "Skins", "Windy"]:
		g.press(choice)
	g.press("Tee off")
	var last: Array = g.sent.pop_back()
	var c: Dictionary = last[1].config
	check(last[0] == &"start_round" and c.course_id == "big" and c.format == &"skins" and c.weather == &"windy", "sends the choices: %s" % c)
	check(Array(c.holes) == range(10, 19), "back nine")
	check(last[1].players.size() == 1 and last[1].players[0].id == "p1", "one player with an id")


func test_advice() -> void:
	var s := SwingResult.new()
	check(ShotReadout.advice(s).begins_with("Pure"), "straight")
	s.face_deg = 4.0
	check(ShotReadout.advice(s).contains("faded"), "open face fades")
	s.path_deg = 4.0
	check(ShotReadout.advice(s).contains("Pushed"), "both right is a push")
	s.face_deg = -1.0
	check(ShotReadout.advice(s).contains("drew"), "closed to path draws")


func test_weather_words() -> void:
	var words := func(d: Dictionary) -> String: return Kit.sky(WeatherState.new().from_dict(d))[0]
	check(words.call({ cloud = 0.0 }) == "Sunny" and words.call({ cloud = 0.0, sun_elevation_deg = -9.0 }) == "Clear", "clear sky by day and night")
	check(words.call({ cloud = 1.0 }) == "Overcast" and words.call({ rain_mm_h = 0.5 }) == "Light rain" and words.call({ rain_mm_h = 9.0 }) == "Heavy rain", "cloud and rain")
	check(words.call({ snow = true }) == "Light snow" and words.call({ thunder = true, rain_mm_h = 9.0 }) == "Thunderstorm" and words.call({ fog = 0.9 }) == "Fog", "snow, thunder, fog")
	check(Kit.ground(WeatherState.new()) == "Medium" and Kit.ground(WeatherService.preset(&"wet")) == "Soaked", "ground")
	check(Kit.compass(350.0) == "north" and Kit.compass(240.0) == "south-west", "compass")


func test_weather_is_on_screen() -> void:
	var g := await _gallery()
	g.show_scene("tee_storm")
	var shown := func() -> String: return " | ".join(g.ui.page().find_child("Conditions", true, false).find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text))
	check(shown.call().contains("43 mph") and shown.call().contains("thunderstorm") and shown.call().contains("Soaked") and shown.call().contains("Live"), shown.call())
	g.show_scene("tee_snow")
	check(shown.call().contains("Calm") and shown.call().contains("Snow-covered"), shown.call())
	g.weather.live = false
	g.start_hole()
	g.turn()
	check(shown.call().contains("Not live"), "says when it is not live: " + shown.call())
	g.show_scene("conditions_storm")
	check(g.ui.top() is ConditionsSheet, "tapping it opens the details")
	g.show_scene("conditions_light_wind")
	var top := g.ui.top() as ConditionsSheet
	check(await wait_until(top.ready_to_read, 5.0), "numbers arrive")
	check(top.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return l.text == "Calm, gusts 11 mph"), "gusts count when the average is calm")
	g.ui.handle_event(&"outcome", { player_id = "a", strokes = 1, penalty = 0, message = "", lie = Surface.ROUGH, pos = Vector3.ZERO, done = true })
	check(not g.ui.top() is ConditionsSheet, "it makes way when the turn is over")
	g.queue_free()


func test_units() -> void:
	check(Kit.distance(100.0, &"yards") == "109 yd" and Kit.distance(100.0, &"metres") == "100 m", "distance")
	check(Kit.temperature(20.0, &"yards") == "68°F" and Kit.wind(10.0, &"yards") == "22 mph", "weather")
	check(Kit.to_par(0) == "E" and Kit.to_par(3) == "+3" and Kit.to_par(-2) == "-2", "to par")


## Pictures of these texts were read back correctly by an independent QR reader.
func test_qr() -> void:
	for text: String in QR_KNOWN:
		var img := Qr.image(text)
		check(img and img.get_data().hex_encode().md5_text() == QR_KNOWN[text], "QR for %d letters" % text.length())
	check(Qr.image("x".repeat(214)) == null, "too long is refused")


const QR_KNOWN := {
	"7K3M9X": "e50e72ec2d74c02a6a866af44419b065",
	"gyrogolf://join?c=7K3M9X&h=192.0.2.14&p=45678&k=0123456789abcdef0123456789abcdef": "45db260cfba9a26601e1315365654e5e",
	"https://example.com/a-link-of-middle-length?code=7K3M9X": "646548913ccbdc65b5483a355b65e7fe",
	"é ok": "199ddd608118db85da4822d1c4b2c2ed",
	"Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/": "b36fcd40f8ed0f81d94ebf3c4928e0a7",
	"Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/": "170fecbdae7205a62de1fb4821bf37b3",
	"Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab": "8d3646e708c1dacf2f558b8a80372446",
	"Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab": "0f2ba90ca4ab0d3fd41a1b100273e2b2",
	"Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/": "d3c54fe84bc2d7907982f5586be2b44c",
	"Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/Ab3/A": "6510ffedbd1dabd601c9a3899d044b3a",
}


## The real app, from the menu to a second shot, by pressing what a player presses.
func test_real_app() -> void:
	DirAccess.remove_absolute(App.ROUND_PATH)
	(await _gallery()).queue_free()
	await tree.process_frame
	var app: App = load("res://app/app.tscn").instantiate()
	add_child(app)
	check(_press(app, "Play"), "Play")
	check(_press(app, "Tee off"), "Tee off")
	check(await wait_until(func() -> bool: return app.ui.page() is PlayScreen, 60.0), "reached the hole")
	var play: PlayScreen = app.ui.page()
	check(await wait_until(func() -> bool: return play.mode == PlayScreen.Mode.AIM and not play.turn.preview.is_empty(), 60.0), "reached the tee")
	check(_press(app, "Test swing"), "Test swing")
	Engine.time_scale = 8.0
	check(await wait_until(func() -> bool: return play.mode == PlayScreen.Mode.AIM and play.turn.stroke >= 2, 60.0), "second shot")
	Engine.time_scale = 1.0
	check(_press(app, "Pause") and _press(app, "Leave round") and _press(app, "Leave round"), "leave")
	check(app.ui.page() is HomeScreen and app.ui.can_resume, "home, with the round kept")
	# Back out while the course is still building, then play after all.
	app.ui.command.emit(&"resume_round", {})
	check(app.ui.page() is LoadingScreen and _press(app, "Cancel"), "loading can be cancelled")
	for i in 30:
		await tree.process_frame
	check(app.ui.page() is HomeScreen and app.game == null, "and stays cancelled")
	app.ui.command.emit(&"resume_round", {})
	await tree.process_frame
	_press(app, "Cancel")
	app.ui.command.emit(&"resume_round", {})
	check(await wait_until(func() -> bool: return app.ui.page() is PlayScreen, 60.0), "the next try still opens the round")


func _press(app: App, what: String) -> bool:
	for b: Button in app.ui.top().find_children("*", "Button", true, false):
		if (b.text == what or b.name == what) and b.is_visible_in_tree() and not b.disabled:
			b.pressed.emit()
			return true
	return false


func _app() -> App:
	(await _gallery()).queue_free()
	await tree.process_frame
	var app: App = load("res://app/app.tscn").instantiate()
	add_child(app)
	return app


## A guest's swing can be made just as the connection to the host breaks.
func test_swing_while_reconnecting_is_not_lost_silently() -> void:
	var app := await _app()
	await app._prepare_course(DemoCourse.build())
	app.ui.my_id = "me"
	var t := TurnInfo.new()
	t.player_id = "me"
	var guest := PlayerInfo.new()
	guest.id = "me"
	app._show(&"round", { course_name = "", config = {}, weather = {}, players = [guest.to_dict()] })
	app._show(&"hole", { hole = DemoCourse.build().holes[0].to_dict(), index = 0, count = 3 })
	app._show(&"turn", t.to_dict())
	var play: PlayScreen = app.ui.page()
	var swinging := func() -> void:
		app.detector.arm()
		app._show(&"swing_state", { player_id = "me", state = &"arming" })
	swinging.call()
	check(play.mode == PlayScreen.Mode.SWING, "swinging")
	app._show(&"turn", t.to_dict())
	check(play.mode == PlayScreen.Mode.SWING, "news about the turn doesn't interrupt a swing")
	app.session._away = 0.0
	app._on_swung(SwingResult.new())
	check(play.mode == PlayScreen.Mode.AIM, "back to aiming when it can't be sent")
	app.session._away = -1.0
	swinging.call()
	app.detector.disarm()
	app._show(&"turn", t.to_dict())
	check(play.mode == PlayScreen.Mode.AIM, "and when it was sent but never arrived")
	swinging.call()
	app._show(&"hole", { hole = DemoCourse.build().holes[0].to_dict(), index = 0, count = 3 })
	check(not app.detector.armed, "a restart by the host puts the club down")


func test_others_playing_does_not_stop_a_calibration() -> void:
	var app := await _app()
	app.ui.command.emit(&"calibrate", {})
	Platform._moving = true
	app._disarm()
	check(Platform._moving, "the sensors stay on for a calibration")
	app.calibration = null
	Platform.recording = true
	app._disarm()
	check(Platform._moving, "and for a recording")
	Platform.recording = false
	Platform._moving = false


func test_saved_round_can_be_hosted_again() -> void:
	var app := await _app()
	app.ui.can_resume = true
	app.ui.in_lobby = true
	app.ui.hosting = true
	app.ui.show_page(LobbyScreen.new())
	var sent := []
	app.ui.command.connect(func(name: StringName, _args: Dictionary) -> void: sent.append(name))
	check(_press(app, "Resume saved round") and sent.has(&"resume_round"), "offered in the lobby")
	app.ui.leave_round()


func test_round_options_reach_the_game() -> void:
	var g := await _gallery()
	g.menu()
	g.ui.show_page(SetupScreen.new("big"))
	g.press("ChooseHoles")
	check(g.ui.top() is HolesSheet, "any holes can be picked")
	for n: int in [12, 3, 7]:
		g.ui.top().find_child("Hole%d" % n, true, false).button_pressed = true
	g.press("Play 3 holes")
	g.press("New every round")
	for pick: String in ["3 each", "Inside 3 ft", "Sunset", "Best ball", "Your own"]:
		g.press(pick)
	check(g.ui.top() is OwnWeatherSheet, "the weather can be set")
	g.press("Heavy")
	g.press("NE")
	g.press("Done")
	await tree.process_frame
	g.sent.clear()
	g.press("Tee off")
	var config: RoundConfig = RoundConfig.new().from_dict(g.sent.pop_back()[1].config)
	check(config.holes == PackedInt32Array([3, 7, 12]), "holes in order: %s" % config.holes)
	check(config.pin_seed > 0 and config.mulligans == 3 and config.gimme_m == 0.9 and config.time_of_day == &"sunset", "options")
	check(config.weather == &"own" and config.own_rain_mm_h == 9.0 and config.own_wind_from_deg == 45.0, "own weather")
	check(config.format == &"best_ball" and config.teams.is_empty(), "alone there are no teams to split")
	var first := config.pin_seed
	g.ui.show_page(SetupScreen.new())
	g.press("Tee off")
	config.from_dict(g.sent.pop_back()[1].config)
	check(config.pin_seed != first and config.pin_seed > 0 and config.holes.size() == 3, "remembered, with other flags next time")


func test_teams() -> void:
	var g := await _gallery()
	g.show_scene("setup_team_game")
	await tree.process_frame
	g.press("Tee off")
	check(g.sent.back()[1].config.teams == PackedInt32Array([0, 1, 0]), "every other player: %s" % g.sent.back()[1].config.teams)
	g.press("Team0")
	await tree.process_frame
	g.press("Tee off")
	check(g.sent.back()[1].config.teams == PackedInt32Array([1, 1, 0]), "a tap moves someone over")
	SetupScreen._team_of.clear()
	g.press("Match play")
	g.press("Tee off")
	check(g.sent.back()[1].config.teams.is_empty(), "no teams in other formats")


func test_mulligan_buttons() -> void:
	var g := await _gallery()
	for scene: String in ["mulligan", "mulligan_pass_phone", "mulligan_scorecard"]:
		g.show_scene(scene)
		g.sent.clear()
		check(g.press("Mulligan") and g.sent.is_empty() and g.press("Take it again") and g.sent.pop_back()[0] == &"mulligan", scene)
	g.turn()
	check(g.ui.top() is PlayScreen, "the card makes way when the hole opens again")
	g.show_scene("tee")
	check(g.ui.top().find_children("Mulligan", "Button", true, false).all(func(b: Button) -> bool: return not b.is_visible_in_tree()), "none to take, no button")


func test_nobody_changes_sides_when_someone_leaves() -> void:
	var g := await _gallery()
	g.show_scene("setup_team_game")
	await tree.process_frame
	var list := g.people(4)
	g.ui.handle_event(&"lobby", { players = list, hosting = true, you = "a" })
	list.remove_at(1)
	g.ui.handle_event(&"lobby", { players = list, hosting = true, you = "a" })
	await tree.process_frame
	g.press("Tee off")
	check(g.sent.back()[1].config.teams == PackedInt32Array([0, 0, 1]), "c and d stay where they were: %s" % g.sent.back()[1].config.teams)


func test_courses_with_holes_missing() -> void:
	var g := await _gallery()
	g.menu()
	g.ui.courses[1].holes = 4
	g.ui.courses[1].numbers = PackedInt32Array([1, 2, 5, 9])
	g.ui.show_page(SetupScreen.new("big"))
	g.press("ChooseHoles")
	g.ui.top().find_child("Hole9", true, false).button_pressed = true
	check(g.ui.top().find_child("Hole3", true, false) == null, "only holes that exist")
	g.press("Play 1 hole")
	g.sent.clear()
	g.press("Tee off")
	check(g.sent.pop_back()[1].config.holes == PackedInt32Array([9]), "hole 9 alone")


## Waits until this stroke of the hole can be played.
func _at_stroke(app: App, stroke: int) -> bool:
	return await wait_until(func() -> bool:
		var play := app.ui.page() as PlayScreen
		return play and play.mode == PlayScreen.Mode.AIM and play.turn.stroke == stroke and not play.turn.preview.is_empty(), 60.0)


func test_restart_a_round() -> void:
	DirAccess.remove_absolute(App.ROUND_PATH)
	var app := await _app()
	app.ui.command.emit(&"start_round", { config = { course_id = "demo", holes = PackedInt32Array([2, 3]), mulligans = 3 }, players = [] })
	check(await _at_stroke(app, 1), "on the tee")
	var old := app.game
	var first := old.rules.id
	Engine.time_scale = 8.0
	check(_press(app, "Test swing") and await _at_stroke(app, 2), "second shot")
	check(_press(app, "Pause") and _press(app, "Don't count this round") and _press(app, "Restart round"), "asked for")
	check(app.game == old and _press(app, "Restart"), "after a question")
	check(app.game != old and app.ui.top() is PlayScreen, "back on the course at once")
	check(app.game.rules.id != first and app.game.rules.hole().number == 2 and app.game.rules.config.mulligans == 3, "a new round with the same holes and options")
	check(await _at_stroke(app, 1) and app.game.rules.scores.p1.is_empty(), "with a clean card")
	check(not app.records.is_counting(), "still left out of the stats")
	check(Store.read(App.ROUND_PATH).get("id") == app.game.rules.id, "leaving now resumes the new round")
	var unfinished := Store.read(Records.PROGRESS)
	check(unfinished.has(app.game.rules.id) and not unfinished.has(first), "the old one is forgotten")

	# With a shot in the air: nothing of the old round may reach the new one.
	check(_press(app, "Test swing") and await wait_until(func() -> bool: return app.game.phase == Game.Phase.FLYING, 20.0), "in the air")
	app.ui.command.emit(&"restart_round", {})
	app.ui.command.emit(&"restart_round", {})
	check(await _at_stroke(app, 1), "back on the tee")
	await tree.create_timer(Game.OUTCOME_SECONDS * 2.0).timeout
	check(app.game.turn.stroke == 1 and app.game.phase == Game.Phase.AIMING, "and nothing arrives late")
	app.ui.command.emit(&"leave_round", {})

	# Contests and the daily challenge start again too, in the weather of the day.
	for config: Dictionary in [{ course_id = "demo", mode = &"closest", weather = &"calm" }, { mode = &"daily", day = "2027-01-02" }]:
		app.ui.command.emit(&"start_round", { config = config, players = [] })
		check(await _at_stroke(app, 1), "%s begins" % config.mode)
		var weather := app.game.weather.to_dict()
		old = app.game
		check(_press(app, "Pause") and _press(app, "Start again") and _press(app, "Restart") and app.game != old, "%s starts again" % config.mode)
		check(await _at_stroke(app, 1) and app.game.weather.to_dict() == weather, "in the same weather")
		app.ui.command.emit(&"leave_round", {})
	Engine.time_scale = 1.0


func test_restart_without_someone_who_left() -> void:
	var app := await _app()
	var players := []
	for i in 4:
		var p := PlayerInfo.new()
		p.name = "P%d" % i
		players.append(p.to_dict())
	app.ui.command.emit(&"start_round", { config = { course_id = "demo", format = &"best_ball", teams = PackedInt32Array([0, 0, 1, 1]) }, players = players })
	check(await wait_until(func() -> bool: return app.game != null, 60.0), "started")
	app.ui.command.emit(&"remove_player", { id = "p1" })
	app.ui.command.emit(&"restart_round", {})
	check(app.game.rules.teams == { "p2": 0, "p3": 1, "p4": 1 }, "the others keep their teams: %s" % app.game.rules.teams)
	app.ui.command.emit(&"leave_round", {})


func test_only_the_leader_restarts() -> void:
	var g := await _gallery()
	for hosting: bool in [true, false]:
		g.show_scene("tee")
		g.lobby(hosting, "a" if hosting else "b")
		g.start_hole(3)
		g.turn()
		g.ui.open(PauseSheet.new())
		check(_has_button(g, "Restart round") == hosting, "host %s" % hosting)


func test_a_tournament_score_stands() -> void:
	var app := await _app()
	app.ui.command.emit(&"start_round", { config = { course_id = "demo", event = "single:1:0" }, players = [] })
	check(await _at_stroke(app, 1), "on the tee")
	var old := app.game
	check(_press(app, "Pause") and not _press(app, "Restart round"), "no restart to press")
	app.ui.command.emit(&"restart_round", {})
	check(app.game == old, "and none to ask for")
	app.ui.command.emit(&"leave_round", {})


func test_pause_menu_knows_about_a_reset() -> void:
	var g := await _gallery()
	g.show_scene("restart")
	g.press("Cancel")
	g.press("Settings")
	g.press("Reset stats and achievements")
	g.press("Reset")
	g.ui.top().back()
	check(g.ui.top() is PauseSheet and _has_button(g, "Count this round again"), "it says the round is left out")


func test_leaving_a_round_out_is_chosen_each_time() -> void:
	var g := await _gallery()
	g.menu()
	g.ui.show_page(SetupScreen.new("big"))
	g.press("Don't count it")
	g.press("Tee off")
	check(g.sent.pop_back()[1].config.counts == false, "chosen")
	g.ui.show_page(SetupScreen.new("big"))
	g.press("Tee off")
	check(g.sent.pop_back()[1].config.counts == true, "the next round counts again")


func test_reset_asks_first() -> void:
	var g := await _gallery()
	g.show_scene("scores_rounds")
	g.press("Reset stats")
	check(g.ui.records.rounds.size() > 0, "nothing happens before the answer")
	g.press("Cancel")
	check(g.ui.records.rounds.size() > 0, "or after a no")
	g.press("Reset stats")
	g.press("Reset")
	check(g.ui.records.rounds.is_empty() and g.ui.records.earned.is_empty() and g.ui.top() is HistoryScreen, "gone")


func test_the_length_shown_is_from_the_tee_that_is_played() -> void:
	var g := await _gallery(Vector2i(1080, 2410), false, true)
	g.start_hole(2)
	var h: HoleData = HoleData.new().from_dict(g.course.holes[0].to_dict())
	h.line = PackedVector2Array([Vector2.ZERO, Vector2(0, -400 * 0.9144)])
	h.pin = h.line[1]
	h.tees = PackedVector2Array([Vector2.ZERO, Vector2(0, -40 * 0.9144), Vector2(0, -100 * 0.9144)])
	var players: Array = g.ui.players.values()
	players[0].tee_index = 0
	players[1].tee_index = 2
	for i in 2:
		var t: TurnInfo = g.turn(i)
		check(PlayScreen.hole_text(g.ui, t, h).ends_with(["400 yd", "300 yd"][i]), "player %d: %s" % [i, PlayScreen.hole_text(g.ui, t, h)])
	check(HoleIntro._length(g.ui, h) == "400 yd / 300 yd", "both on the way to the hole: " + HoleIntro._length(g.ui, h))
	g.ui.config.mode = &"closest"
	check(HoleIntro._length(g.ui, h) == "400 yd", "a contest is played from the first player's tee: " + HoleIntro._length(g.ui, h))
	g.ui.players.erase(g.ui.players.keys()[0])
	check(HoleIntro._length(g.ui, h) == "400 yd", "also once that player has left: " + HoleIntro._length(g.ui, h))
