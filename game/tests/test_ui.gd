extends TestCase


func _gallery(size := Vector2i(2410, 1080), tv := false) -> UiGallery:
	# The screen of the test before is gone after a frame. Two would fight over the window's scale.
	await tree.process_frame
	tree.root.size = size
	tree.root.content_scale_size = Vector2i(1920, 1080)
	tree.root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	tree.root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	var g := UiGallery.new()
	g.tv = tv
	add_child(g)
	return g


func _layout(size: Vector2i, tv: bool) -> void:
	var g := await _gallery(size, tv)
	for name: String in g.scenes():
		g.show_scene(name)
		for i in 3:
			await tree.process_frame
		var bad := g.problems()
		check(bad.is_empty(), "%s: %s" % [name, "; ".join(bad)])


func test_phone_layout() -> void:
	await _layout(Vector2i(2410, 1080), false)


func test_tv_layout() -> void:
	await _layout(Vector2i(1920, 1080), true)


func test_big_text_on_a_phone() -> void:
	await _layout(Vector2i(2410, 1080), true)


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


func _press(app: App, what: String) -> bool:
	for b: Button in app.ui.top().find_children("*", "Button", true, false):
		if (b.text == what or b.name == what) and b.is_visible_in_tree() and not b.disabled:
			b.pressed.emit()
			return true
	return false
