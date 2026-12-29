class_name UiGallery
extends Node
## Puts GameUi through every screen with made-up events. The tests check the layout of each one, and
## ui_pictures.tscn saves a picture of each one.

const COLORS: Array[Color] = [Color("ffffff"), Color("ff8a3d"), Color("5cc8ff"), Color("ff7ac8")]

var ui := GameUi.new()
var course := DemoCourse.build()
var sent: Array = []                   ## [name, args] of every command
var tv := false
var long_names := false
var weather := WeatherState.new()


func _ready() -> void:
	ui.command.connect(func(name: StringName, args: Dictionary) -> void: sent.append([name, args]))
	add_child(ui)
	ui.records = Records.new()
	ui.records.folder = "user://gallery"
	add_child(ui.records)


## name -> what to do. Each starts from a fresh menu.
func scenes() -> Dictionary:
	return {
		"home_first_time": func() -> void: menu(false, false),
		"home": func() -> void: menu(),
		"courses": func() -> void: ui.show_page(CoursesScreen.new()),
		"course_results": func() -> void:
			ui.show_page(CoursesScreen.new())
			ui.handle_event(&"search_results", { ok = true, error = "", results = [
				{ ref = 1, name = "Seaside Municipal Golf Course", place = "Example Bay, Somewhere", lat = 0.0, lon = 0.0 },
				{ ref = 2, name = "The Very Long Named Royal and Ancient Championship Links at Example Head", place = "A town with a long name, A region with a long name, Country", lat = 0.0, lon = 0.0 }] }),
		"course_import": func() -> void:
			ui.show_page(CoursesScreen.new())
			ui.handle_event(&"search_results", { ok = true, error = "", results = [{ ref = 1, name = "Seaside Municipal", place = "Example Bay", lat = 0.0, lon = 0.0 }] })
			press("Add")
			ui.handle_event(&"import_progress", { fraction = 0.4, text = "Shaping the greens" }),
		"course_remove": func() -> void: ui.open(ConfirmSheet.new("Remove Pinewood Muni?", "You can add it again later with a search.", "Remove course", func() -> void: pass)),
		"setup_no_courses": func() -> void:
			ui.courses = []
			ui.show_page(SetupScreen.new()),
		"setup": func() -> void: ui.show_page(SetupScreen.new("big")),
		"player": func() -> void: ui.open(PlayerSheet.new(ui.settings.player, func() -> void: pass)),
		"lobby_choice": func() -> void: ui.show_page(LobbyScreen.new()),
		"lobby_host": func() -> void:
			ui.show_page(LobbyScreen.new())
			lobby(true, "a")
			ui.handle_event(&"hosted", { ok = true, error = "", code = "7K3M9X", link = "gyrogolf://join?c=7K3M9X&h=192.0.2.14&p=45678&k=0123456789abcdef0123456789abcdef" }),
		"lobby_guest": func() -> void:
			ui.show_page(LobbyScreen.new())
			lobby(false, "b")
			ui.handle_event(&"joined", { ok = true, error = "" }),
		"join_request": func() -> void: ui.handle_event(&"join_request", { code = "7K3M9X", in_round = true }),
		"loading": func() -> void: ui.handle_event(&"loading", { text = "Building the course", fraction = 0.6 }),
		"hole_intro": func() -> void: start_hole(),
		"tee": func() -> void:
			start_hole()
			turn(),
		"long_names": func() -> void:
			long_names = true
			start_hole(4)
			turn(1)
			ui.handle_event(&"shot", shot()),
		"long_names_card": func() -> void:
			long_names = true
			start_hole(4)
			ui.handle_event(&"round_over", card(18, 18, 4, &"skins")),
		"long_names_intro": func() -> void:
			long_names = true
			start_hole(4),
		"long_names_tee": func() -> void:
			long_names = true
			start_hole(4)
			turn(2),
		"tee_metres": func() -> void:
			ui.settings.units = &"metres"
			start_hole()
			turn(),
		"tee_storm": func() -> void:
			storm()
			start_hole()
			turn(),
		"intro_storm": func() -> void:
			storm()
			start_hole(),
		"tee_snow": func() -> void:
			weather = WeatherState.new().from_dict({ live = true, snow = true, rain_mm_h = 1.5, cloud = 1.0, temp_c = -2.0, wind_ms = 0.0, gust_ms = 0.0 })
			start_hole()
			turn(),
		"conditions": func() -> void:
			start_hole()
			turn()
			press("Conditions"),
		"conditions_light_wind": func() -> void:
			weather = WeatherState.new().from_dict({ live = true, wind_ms = 0.4, gust_ms = 5.0 })
			start_hole()
			turn()
			press("Conditions"),
		"conditions_storm": func() -> void:
			storm()
			start_hole()
			turn()
			press("Conditions"),
		"pass_phone": func() -> void:
			start_hole(4)
			turn(1),
		"other_player": func() -> void:
			lobby(true, "a")
			start_hole(3)
			turn(1)
			ui.handle_event(&"swing_state", { player_id = "b", state = &"back" }),
		"approach": func() -> void:
			start_hole()
			turn(0, 118.0, Surface.BUNKER),
		"putt": func() -> void:
			start_hole()
			turn(0, 6.4, Surface.GREEN),
		"clubs": func() -> void:
			start_hole()
			turn()
			press("Club"),
		"shape": func() -> void:
			start_hole()
			turn()
			press("Shape"),
		"map": func() -> void:
			start_hole()
			turn()
			ui.open(MapSheet.new(ui.page())),
		"stance": func() -> void: swing(&"arming"),
		"swing": func() -> void:
			swing(&"address")
			ui.handle_event(&"swing_state", { player_id = "a", state = &"back" })
			ui.set_meter({ phase = &"back", value = 0.83 }),
		"missed": func() -> void: swing(&"missed", "That was too soft to count. Swing through the ball."),
		"practice": func() -> void:
			start_hole()
			turn()
			ui.handle_event(&"practice", shot()),
		"flight": func() -> void:
			start_hole()
			turn()
			ui.handle_event(&"shot", shot()),
		"outcome": func() -> void:
			start_hole()
			turn()
			ui.handle_event(&"shot", shot())
			ui.handle_event(&"outcome", { player_id = "a", strokes = 3, penalty = 1, message = "In the water. Dropped where it crossed.", lie = Surface.ROUGH, pos = Vector3.ZERO, done = false }),
		"scorecard_3": func() -> void:
			start_hole()
			ui.handle_event(&"scorecard", card(3, 1, 1, &"stroke")),
		"scorecard_18": func() -> void:
			start_hole(4)
			ui.handle_event(&"scorecard", card(18, 11, 4, &"stableford")),
		"scorecard_guest": func() -> void:
			lobby(false, "b")
			start_hole(3)
			ui.handle_event(&"scorecard", card(9, 4, 3, &"skins")),
		"round_over": func() -> void:
			start_hole(4)
			ui.handle_event(&"round_over", card(18, 18, 4, &"stroke")),
		"round_over_alone": func() -> void:
			start_hole()
			ui.handle_event(&"round_over", card(9, 9, 1, &"stroke")),
		"pause": func() -> void:
			start_hole(4)
			turn()
			press("Pause"),
		"calibrate_hand": func() -> void: ui.open(CalibrationSheet.new()),
		"calibrate_swings": func() -> void:
			ui.open(CalibrationSheet.new())
			press("Next")
			press("I have room")
			ui.handle_event(&"calibration", { done = 1, total = 3, message = "Good. Two more like that.", finished = false }),
		"calibrate_done": func() -> void:
			ui.open(CalibrationSheet.new())
			press("Next")
			press("I have room")
			ui.handle_event(&"calibration", { done = 3, total = 3, message = "Calibrated", finished = true }),
		"settings": func() -> void: ui.open(SettingsSheet.new()),
		"scores_none": func() -> void:
			history(0)
			ui.show_page(HistoryScreen.new()),
		"scores_rounds": func() -> void: ui.show_page(HistoryScreen.new()),
		"scores_averages": func() -> void: ui.show_page(HistoryScreen.new(HistoryScreen.Tab.STATS)),
		"scores_averages_first": func() -> void:
			history(1)
			ui.show_page(HistoryScreen.new(HistoryScreen.Tab.STATS)),
		"scores_bests": func() -> void: ui.show_page(HistoryScreen.new(HistoryScreen.Tab.BESTS)),
		"scores_achievements": func() -> void: ui.show_page(HistoryScreen.new(HistoryScreen.Tab.ACHIEVEMENTS)),
		"scores_round": func() -> void:
			ui.show_page(HistoryScreen.new())
			ui.open(RoundSheet.new(ui.records.rounds[1])),
		"scores_long_names": func() -> void:
			long_names = true
			history(3)
			ui.show_page(HistoryScreen.new())
			ui.open(RoundSheet.new(ui.records.rounds[0])),
		"scores_remove": func() -> void:
			ui.show_page(HistoryScreen.new())
			ui.open(RoundSheet.new(ui.records.rounds[0]))
			ui.top()._ask(),
		"backup": func() -> void: ui.open(BackupSheet.new()),
		"backup_done": func() -> void:
			ui.open(BackupSheet.new())
			ui.handle_event(&"backup", { busy = false, text = "Restored 24 rounds and 3 courses, with your settings and swing setup." }),
		"record": func() -> void: ui.open(RecordSheet.new()),
		"help_hold": func() -> void: ui.open(HelpSheet.new(0)),
		"help_aim": func() -> void: ui.open(HelpSheet.new(1)),
		"help_swing": func() -> void: ui.open(HelpSheet.new(2)),
		"help_putt": func() -> void: ui.open(HelpSheet.new(3)),
		"help_cast": func() -> void: ui.handle_event(&"cast_opened", { ok = false }),
		"notice": func() -> void: ui.handle_event(&"device", { thermal = 4, battery = 80, charging = false, power_saver = false }),
	}


func show_scene(name: String) -> void:
	long_names = false
	weather = WeatherState.new()
	weather.live = true
	ui.leave_lobby()
	ui.players.clear()
	history()
	menu()
	sent.clear()
	scenes()[name].call()


## Made-up rounds that slowly get better, and a few achievements.
func history(count := 24) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	ui.records.rounds.clear()
	ui.records.earned = {}
	for i in count:
		var n := 9 if i % 5 == 3 else 18
		var c := card(n, n, 1 + i % 4, &"stroke" if i % 4 != 2 else &"match")
		var row: Dictionary = c.rows[0]
		row.picked_up = []
		var stats := {}
		for h: Dictionary in c.holes:
			h.length_m = 95.0 * h.par
			row.scores[h.number] = h.par + [0, 1, 0, 1, 2, 0, -1, 1][rng.randi_range(0, 7)] + int(rng.randf() < i * 0.02)
			stats[h.number] = { strokes = row.scores[h.number], holed = true, replayed = false, putts = rng.randi_range(1, 3), fairway = -1 if h.par == 3 else rng.randi_range(0, 1), green = rng.randf() < 0.4,
				penalties = int(rng.randf() < 0.06), sand = rng.randf() < 0.15, drive_m = 0.0 if h.par == 3 else rng.randf_range(180.0, 250.0), putt_m = rng.randf_range(0.3, 9.0), chip_m = 0.0, near_m = rng.randf_range(1.0, 15.0) if h.par == 3 else -1.0 }
		var totals: Array = c.rows.map(func(other: Dictionary) -> int: return other.scores.values().reduce(func(a: int, b: int) -> int: return a + b))
		c.leader = c.rows[totals.find(totals.min())].id
		c.summary = "%s wins" % c.rows[totals.find(totals.min())].name if c.rows.size() > 1 else ""
		var at := 1766000000 - i * 260000
		ui.records.rounds.append(RoundRecord.read({ version = 1, id = "%d-00ab" % at, at = at, me = "a", course_id = "demo", difficulty = &"normal", stats = stats, card = c, wind_ms = 3.6, temp_c = 19.0,
			course_name = "The Royal and Ancient Championship Links at Example Head" if long_names else ["GyroGolf Links", "Pinewood Muni", "Lakeside Nine"][i % 3] }))
	for id: String in ["par", "birdie", "round", "break_100", "putt_20", "win", "rounds_10"].slice(0, count):
		ui.records.earned[id] = 1766000000 - id.length() * 100000


## The longest words the conditions can need.
func storm() -> void:
	weather = WeatherState.new().from_dict({ live = true, thunder = true, rain_mm_h = 12.0, cloud = 1.0, temp_c = 38.0, wind_ms = 19.0, gust_ms = 31.0, wind_from_deg = 315.0, firmness = 0.2 })


func menu(calibrated := true, can_resume := true) -> void:
	var s := GameSettings.new()
	s.player.name = "Alex"
	s.profile.calibrated = calibrated
	s.last_round.course_id = "demo"
	s.tv_layout = &"on" if tv else &"off"
	ui.handle_event(&"menu", { settings = s.to_dict(), can_resume = can_resume, courses = [
		{ id = "demo", name = "GyroGolf Links", place = "Practice course", holes = 3, par = 12, builtin = true },
		{ id = "big", name = "Pinewood Muni", place = "Example Town", holes = 18, par = 72, builtin = false },
		{ id = "nine", name = "Lakeside Nine", place = "Example Lake", holes = 9, par = 35, builtin = false }] })


func people(count: int) -> Array:
	var out := []
	for i in count:
		var p := PlayerInfo.new()
		p.id = ["a", "b", "c", "d"][i]
		p.name = ["Alex", "Sam", "Charlie the 3rd", "Jo"][i]
		if long_names:
			p.name = "WWWWWWWWWWWWWW"
		p.color = COLORS[i]
		out.append(p.to_dict())
	return out


func lobby(hosting: bool, you: String) -> void:
	var list := people(3)
	list[2].online = false
	ui.handle_event(&"lobby", { players = list, hosting = hosting, you = you })


func start_hole(count := 1) -> void:
	ui.set_course(course)
	ui.handle_event(&"round", { course_id = "demo", course_name = "The Royal and Ancient Championship Links at Example Head" if long_names else "GyroGolf Links", config = RoundConfig.new().to_dict(), weather = weather.to_dict(), players = people(count) })
	var hole := course.holes[0].to_dict()
	if long_names:
		hole.name = "The Old Lighthouse Keeper's Garden Wall"
	ui.handle_event(&"hole", { hole = hole, index = 0, count = 3 })


## A shot from `back` metres out, or from the tee.
func turn(player := 0, back := 0.0, lie := Surface.TEE) -> TurnInfo:
	var h := course.holes[0]
	var t := TurnInfo.new()
	t.player_id = ["a", "b", "c", "d"][player]
	t.player_name = people(4)[player].name
	t.par = h.par
	t.lie = lie
	t.pin = course.pin_position(h)
	t.ball = course.tee_position(h, 0)
	if back > 0.0:
		var way := (t.ball - t.pin).normalized()
		t.ball = course.ground(t.pin.x + way.x * back, t.pin.z + way.z * back)
		t.stroke = 3
	t.distance_m = Heading.dist(t.ball, t.pin)
	t.elevation_m = 0.12 if lie == Surface.GREEN else -3.4
	t.setup.aim_deg = Heading.between(t.ball, t.pin)
	t.putting = lie == Surface.GREEN
	t.setup.club_id = &"PT" if t.putting else &"DR" if back == 0.0 else &"9I"
	t.suggested_club = t.setup.club_id
	t.club_name = Clubs.display_name(t.setup.club_id)
	t.target_power = 0.62 if t.putting else 1.0
	t.preview_carry_m = minf(t.distance_m, 226.0)
	t.preview = PackedVector3Array([t.ball, t.ball + Heading.to_dir(t.setup.aim_deg) * t.preview_carry_m])
	for i in ui.players.size():
		var id: String = ui.players.keys()[i]
		if id != t.player_id:
			t.balls[id] = t.ball.lerp(t.pin, 0.3 + 0.15 * i)
	ui.handle_event(&"turn", t.to_dict())
	return t


func swing(state: StringName, text := "") -> void:
	start_hole()
	turn()
	press("Swing")
	ui.handle_event(&"swing_state", { player_id = "a", state = state, text = text })


func shot() -> Dictionary:
	var s := SwingResult.new()
	s.power = 0.97
	s.face_deg = 3.4
	s.path_deg = -1.2
	var r := ShotResult.new()
	r.carry_m = 214.0
	r.total_m = 231.0
	r.apex_m = 27.0
	r.launch.speed = 69.0
	r.launch.launch_deg = 12.4
	r.launch.spin_rpm = 2650.0
	return { player_id = "a", club_id = &"DR", aim_deg = 0.0, swing = s.to_dict(), shot = r.to_dict() }


func card(holes: int, played: int, count: int, format: StringName) -> Dictionary:
	var list := []
	for i in holes:
		list.append({ number = i + 1, par = [4, 5, 3, 4][i % 4], winner = "" if format == &"stroke" or i >= played else ["a", "b", ""][i % 3] })
	var rows := []
	for p: Dictionary in people(count):
		var scores := {}
		var total := 0
		var par := 0
		for i in played:
			var strokes: int = list[i].par + [0, 1, -1, 0, 2, 0, -2][(i + rows.size() * 3) % 7]
			scores[i + 1] = strokes
			total += strokes
			par += list[i].par
		rows.append({ id = p.id, name = p.name, color = p.color, scores = scores, total = total, to_par = total - par, points = 21 - rows.size(), picked_up = [5] if rows.is_empty() and played > 5 else [], position = rows.size() + 1 })
	return { format = format, holes = list, rows = rows, leader = "a", summary = "", finished = played == holes }


## Presses the button with this text or node name on whatever is on top. False if there is none.
func press(what: String) -> bool:
	for b: Button in ui.top().find_children("*", "Button", true, false):
		if (b.text == what or b.name == what) and b.is_visible_in_tree() and not b.disabled:
			b.pressed.emit()
			return true
	push_error("No button '%s'" % what)
	return false


## What is wrong with the layout of the top screen: cut off, too small to tap, or overlapping.
func problems() -> Array[String]:
	var out: Array[String] = []
	var full := ui.get_viewport().get_visible_rect().grow(0.5)
	var seen: Array[Control] = []
	for c: Control in ui.top().find_children("*", "Control", true, false):
		if c is ScoreCell and not c.text_fits():
			out.append("%s: a score is cut off" % c.name)
		if not c.is_visible_in_tree() or not (c is Button or c is Label or c is LineEdit or c is HSlider or c is HoleMap or c is WindDial):
			continue
		if c is Label and c.text == "":
			continue
		var box := c.get_global_rect()
		var list := _scroller(c)
		var room := full
		if list:
			var inner := list.get_global_rect()
			room = Rect2(inner.position.x, -1e5, inner.size.x, 2e5).grow(0.5)
		var id := "%s '%s'" % [c.name, c.text if "text" in c else ""]
		if not room.encloses(box):
			out.append("%s is cut off: %s" % [id, box])
		if c is Button and (box.size.y < 104.0 or box.size.x < 84.0):
			out.append("%s is too small to tap: %s" % [id, box.size])
		if c is Label and c.autowrap_mode == TextServer.AUTOWRAP_OFF and c.get_theme_font("font").get_string_size(c.text, HORIZONTAL_ALIGNMENT_LEFT, -1, c.get_theme_font_size("font_size")).x > box.size.x + 1.0:
			if c.text_overrun_behavior == TextServer.OVERRUN_NO_TRIMMING:
				out.append("%s text is wider than its place" % id)
		if list and not list.get_global_rect().intersects(box):
			continue
		for other in seen:
			var shared := box.intersection(other.get_global_rect())
			if shared.size.x > 1.0 and shared.size.y > 1.0 and not other.is_ancestor_of(c) and not (list and _scroller(other) != list) and not (_scroller(other) and not list) and shared.size.y > 12.0:
				out.append("%s overlaps %s" % [id, other.name + " '" + (other.text if "text" in other else "") + "'"])
		seen.append(c)
	return out


func _scroller(c: Node) -> ScrollContainer:
	while c and c != ui:
		if c is ScrollContainer:
			return c
		c = c.get_parent()
	return null
