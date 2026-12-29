extends RefCounted
## The practice and contest screens, for UiGallery.


static func scenes(g: UiGallery) -> Dictionary:
	return {
		"practice_range_menu": func() -> void: _menu(g, &"range"),
		"practice_contest_menu": func() -> void: _menu(g, &"closest"),
		"practice_daily_menu": func() -> void:
			_book(g)
			_menu(g, &"daily"),
		"practice_range": func() -> void:
			_start(g, &"range")
			g.turn(),
		"practice_range_result": func() -> void:
			_start(g, &"range")
			g.turn()
			g.ui.handle_event(&"shot", g.shot())
			_outcome(g, { mark_m = 11.3, side_m = -4.2, tries = 4, holed = 0 }),
		"practice_range_target": func() -> void:
			_start(g, &"range")
			g.turn()
			g.press("ChangeShot"),
		"practice_putt": func() -> void:
			_start(g, &"green")
			g.turn(0, 3.0, Surface.GREEN)
			_outcome(g, { mark_m = 0.43, side_m = 0.21, tries = 8, holed = 3 })
			g.turn(0, 3.0, Surface.GREEN),
		"practice_putt_choices": func() -> void:
			_start(g, &"green")
			g.turn(0, 3.0, Surface.GREEN)
			g.press("ChangeShot")
			SpotSheet._slope = &"steep"
			g.ui.top()._show(),
		"practice_chip_choices": func() -> void:
			_start(g, &"green")
			g.turn(0, 20.0, Surface.FAIRWAY)
			g.press("ChangeShot")
			SpotSheet._kind = &"chip"
			g.ui.top()._show(),
		"contest_turn": func() -> void:
			_start(g, &"closest", 3)
			_contest_turn(g, { a = [6.31], b = [2.54], c = [-1.0] })
			g.press("I'm ready"),
		"contest_wait": func() -> void:
			g.lobby(true, "a")
			_start(g, &"closest", 3)
			_contest_turn(g, { a = [6.31, 2.0], b = [2.54], c = [-1.0, 9.0] }, 1),
		"contest_mark": func() -> void:
			_start(g, &"longest")
			_contest_turn(g, { a = [214.0] })
			g.ui.handle_event(&"shot", g.shot())
			_outcome(g, { mark_m = 231.0, best_m = 231.0, new_best = true }),
		"contest_board": func() -> void:
			_book(g)
			_start(g, &"closest", 4)
			g.ui.handle_event(&"round_over", _card(g, 4, 5)),
		"contest_board_long_names": func() -> void:
			g.long_names = true
			_book(g)
			_start(g, &"closest", 4)
			g.ui.handle_event(&"round_over", _card(g, 4, 10)),
		"contest_board_alone": func() -> void:
			g.ui.practice_book.read({})
			_start(g, &"longest")
			g.ui.handle_event(&"round_over", _card(g, 1, 1)),
		"daily_result": func() -> void:
			_book(g)
			_start(g, &"daily")
			g.ui.handle_event(&"round_over", g.card(1, 1, 1, &"stroke")),
	}


static func _menu(g: UiGallery, mode: StringName) -> void:
	PracticeMenu._last = RoundConfig.new()
	PracticeMenu._last.mode = mode
	g.ui.show_page(PracticeMenu.new())


static func _start(g: UiGallery, mode: StringName, count := 1) -> void:
	g.ui.set_course(g.course)
	var config := RoundConfig.new()
	config.mode = mode
	config.course_id = "demo"
	config.day = DailyChallenge.today()
	g.ui.handle_event(&"round", { course_id = "demo", course_name = "GyroGolf Links", config = config.to_dict(), weather = g.weather.to_dict(), players = g.people(count) })
	g.ui.handle_event(&"hole", { hole = g.course.holes[0].to_dict(), index = 0, count = 1 })


static func _contest_turn(g: UiGallery, marks: Dictionary, player := 0) -> void:
	var t := g.turn(player)
	t.marks = marks
	g.ui.handle_event(&"turn", t.to_dict())


static func _outcome(g: UiGallery, extra: Dictionary, id := "a") -> void:
	extra.merge({ player_id = id, strokes = 1, penalty = 0, message = "", lie = Surface.GREEN, pos = Vector3.ZERO, done = false })
	g.ui.handle_event(&"outcome", extra)


static func _card(g: UiGallery, count: int, tries: int) -> Dictionary:
	var rows := []
	for p: Dictionary in g.people(count):
		var marks := []
		for i in tries:
			marks.append(-1.0 if (i + rows.size()) % 3 == 2 else 1.27 + rows.size() * 2.3 + i * 1.9)
		rows.append({ id = p.id, name = p.name, color = p.color, scores = {}, picked_up = [], total = 0, to_par = 0, points = 0, position = rows.size() + 1, marks = marks, best_m = marks[0] })
	return { format = g.ui.config.mode, holes = [{ number = 1, par = 3, winner = "" }], rows = rows, leader = "a", summary = "%s wins" % rows[0].name if count > 1 else "", finished = true, tries = tries }


## A book with something in it, so that every line of the screens shows.
static func _book(g: UiGallery) -> void:
	var book := g.ui.practice_book
	var today := DailyChallenge.today()
	book.contests = { "closest|demo|1": [] }
	for i in 10:
		book.contests["closest|demo|1"].append({ name = ["Alex", "Charlie the 3rd", "WWWWWWWWWWWWWW"][i % 3], mark_m = 0.62 + i * 1.13, day = today if i in [0, 4] else "2026-11-02" })
	book.days = { today: { course_name = "Pinewood Muni", hole = 7, par = 4, best = { "Alex": 3 } } }
	for i in 6:
		book.days["2026-11-0%d" % (i + 1)] = { course_name = "Bethpage State Park Golf Courses – Black", hole = 14, par = 3, best = { "Alex": 2 + i } }
