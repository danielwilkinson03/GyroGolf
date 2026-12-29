extends TestCase
## Practice, contests and the daily challenge: the rules, the ground and the saved book.


func _players(count: int) -> Array[PlayerInfo]:
	var out: Array[PlayerInfo] = []
	for i in count:
		var p := PlayerInfo.new()
		p.id = "p%d" % i
		p.name = "Player %d" % (i + 1)
		p.tee_index = i % 3
		out.append(p)
	return out


func _config(mode: StringName) -> RoundConfig:
	var c := RoundConfig.new()
	c.mode = mode
	return c


func _start(mode: StringName, count := 1, course := DemoCourse.build()) -> RoundRules:
	var config := _config(mode)
	var rules := Practice.rules_for(config)
	rules.start(course, _players(count), config)
	return rules


func _shot(end: Vector3, surface := Surface.GREEN, outcome := ShotResult.REST) -> ShotResult:
	var s := ShotResult.new()
	s.points = PackedVector3Array([Vector3.ZERO, end])
	s.times = PackedFloat32Array([0.0, 5.0])
	s.end = end
	s.end_surface = surface
	s.outcome = outcome
	return s


# --- The practice ground ---

func test_ground_is_sound() -> void:
	var from := Time.get_ticks_msec()
	var c := PracticeGround.build()
	print("     built in %d ms, %d trees" % [Time.get_ticks_msec() - from, c.tree_count()])
	check(CourseData.from_dict(c.to_dict()) != null, "a valid course")
	check(c.surface_at(PracticeGround.RANGE_TEE.x, PracticeGround.RANGE_TEE.y) == Surface.TEE, "a tee to hit from")
	for i in 5:
		var h := c.hole(PracticeGround.RANGE_HOLES[i])
		check(c.surface_at(h.pin.x, h.pin.y) == Surface.GREEN, "target %d is a green" % i)
		check_near(h.pin.distance_to(PracticeGround.RANGE_TEE), PracticeGround.RANGE_TARGETS[i].x, 0.01, "target %d distance" % i)
		for step in 40:
			var p := PracticeGround.RANGE_TEE.lerp(h.pin, step / 40.0)
			check(c.trees_near(p.x, p.y).is_empty(), "nothing in the way of target %d" % i)
	for h in c.holes:
		check(c.origin.x + 5 < h.pin.x and c.origin.y + 5 < h.pin.y, "inside the map")


func test_putting_greens_have_the_slope_they_say() -> void:
	var c := PracticeGround.build()
	for id: StringName in PracticeGround.PUTT_HOLES:
		var pin := c.hole(PracticeGround.PUTT_HOLES[id]).pin
		for i in 60:
			var p := pin + Vector2.from_angle(i * 0.7) * (i * 0.25)
			check(c.surface_at(p.x, p.y) == Surface.GREEN, "%s is green at %s" % [id, p - pin])
			var n := c.normal_at(p.x, p.y)
			check_near(n.z / n.y, PracticeGround.SLOPES[id], 0.002, "%s rises to the north" % id)
			check_near(n.x / n.y, 0.0, 0.002, "%s is level across" % id)


func _spots() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in 5:
		out.append({ kind = &"range", target = i })
	for slope: StringName in PracticeGround.PUTT_HOLES:
		for way: StringName in PracticeRules.PUTT_SIDES:
			for metres: float in [1.0, 5.0, 12.2]:
				out.append({ kind = &"putt", distance_m = metres, slope = slope, way = way })
	for lie: StringName in PracticeRules.LIES:
		for metres: float in [14.0, 20.0, 27.4, 36.0, 55.0]:
			out.append({ kind = &"chip", distance_m = metres, lie = lie })
	return out


func test_every_spot_is_what_was_asked_for() -> void:
	var rules: PracticeRules = _start(&"green", 1, PracticeGround.build())
	for spot in _spots():
		check(rules.set_spot(spot), "%s accepted" % spot)
		var ball: Dictionary = rules.balls["p0"]
		var pin := rules.course.pin_position(rules.hole())
		var metres := Heading.dist(ball.pos, pin)
		match spot.kind:
			&"range":
				check(ball.lie == Surface.TEE, "on the tee")
			&"putt":
				check(ball.lie == Surface.GREEN, "on the green: %s" % spot)
				check_near(metres, spot.distance_m, 0.01, "%s distance" % spot)
				var rise: float = pin.y - ball.pos.y
				var want: float = PracticeGround.SLOPES[spot.slope] * metres * { &"uphill": 1.0, &"downhill": -1.0 }.get(spot.way, 0.0)
				check_near(rise, want, 0.02, "%s rise" % spot)
			&"chip":
				check(ball.lie == PracticeRules.LIES[spot.lie], "%s lies on %s" % [spot, Surface.NAMES[ball.lie]])
				if spot.lie != &"sand":
					check_near(metres, spot.distance_m, 0.01, "%s distance" % spot)


func test_putts_break_the_way_they_say() -> void:
	var c := PracticeGround.build()
	var rules: PracticeRules = _start(&"green", 1, c)
	for way: StringName in [&"left", &"right"]:
		rules.set_spot({ kind = &"putt", distance_m = 6.0, slope = &"steep", way = way })
		var ball: Vector3 = rules.balls["p0"].pos
		var pin := c.pin_position(rules.hole())
		var setup := ShotSetup.new()
		setup.club_id = &"PT"
		setup.aim_deg = Heading.between(ball, pin)
		var player := _players(1)[0]
		var weather := WeatherState.new()
		var swing := SwingResult.new()
		swing.putt = true
		swing.omega = Caddie.predict(c, rules.hole(), ball, Surface.GREEN, setup, weather, player).target_power * SwingProfile.new().putt_omega
		var shot := BallPhysics.simulate(c, ball, BallPhysics.launch(swing, setup, Surface.GREEN, player), setup.aim_deg, weather)
		var side: float = rules.apply_shot("p0", shot).side_m
		check(side < -0.2 if way == &"left" else side > 0.2, "breaks %s: %.2f m" % [way, side])


func test_the_same_shot_comes_back() -> void:
	var rules: PracticeRules = _start(&"green", 3, PracticeGround.build())
	check(rules.players.size() == 1, "practice is for one")
	rules.set_spot({ kind = &"putt", distance_m = 4.0, slope = &"flat", way = &"left" })
	var from: Vector3 = rules.balls["p0"].pos
	var pin := rules.course.pin_position(rules.hole())
	var last := {}
	for i in 30:
		last = rules.apply_shot("p0", _shot(pin, Surface.GREEN, ShotResult.HOLED if i % 3 == 0 else ShotResult.REST))
		check(rules.current_player() == "p0" and rules.balls["p0"].pos == from and not last.done, "again from the same place")
	check(last.tries == 30 and last.holed == 10, "counted")
	check(rules.balls["p0"].strokes == 30, "each try has its own number")
	rules.set_spot({ kind = &"chip", distance_m = 20.0, lie = &"rough" })
	check(rules.tries == 0 and rules.balls["p0"].strokes == 30, "a new spot starts a new count")


func test_silly_spots_are_refused() -> void:
	var rules: PracticeRules = _start(&"range", 1, PracticeGround.build())
	var before: Dictionary = rules.balls.duplicate(true)
	for bad: Dictionary in [{}, { kind = &"range" }, { kind = &"range", target = 9 }, { kind = &"range", target = "1" }, { kind = &"putt", distance_m = NAN, slope = &"flat", way = &"left" },
			{ kind = &"putt", distance_m = 3.0, slope = &"cliff", way = &"left" }, { kind = &"chip", distance_m = 20.0, lie = &"water" }, { kind = 7 }]:
		check(not rules.set_spot(bad), "refused %s" % bad)
	check(rules.balls == before, "nothing moved")


# --- Contests ---

func test_closest_to_the_pin() -> void:
	var rules: ContestRules = _start(&"closest", 3)
	check(rules.hole().par == 3, "picks a par 3")
	var pin := rules.course.pin_position(rules.hole())
	var tee: Vector3 = rules.balls["p0"].pos
	# p0: 9, water, 4. p1: 6, 6, 7. p2: always out.
	var results := { "p0": [9.0, -1.0, 4.0], "p1": [6.0, 6.0, 7.0], "p2": [-1.0, -1.0, -1.0] }
	var order := []
	while rules.current_player() != "":
		var id := rules.current_player()
		check(rules.balls[id].pos == tee and rules.balls[id].lie == Surface.TEE, "%s plays from the tee" % id)
		order.append(id)
		var m: float = results[id][rules.marks[id].size()]
		var out := rules.apply_shot(id, _shot(pin + Vector3(maxf(m, 0.0), 0, 0), Surface.GREEN, ShotResult.WATER if m < 0.0 else ShotResult.REST))
		check_near(out.mark_m, m, 0.001, "%s mark" % id)
	check(order == ["p0", "p1", "p2", "p0", "p1", "p2", "p0", "p1", "p2"], "in turn: %s" % [order])
	var card := rules.scorecard()
	check(card.rows.map(func(r: Dictionary) -> String: return r.id) == ["p0", "p1", "p2"], "best first")
	check(card.leader == "p0" and card.summary == "Player 1 wins" and card.finished, card.summary)
	check(card.rows[2].best_m == ContestRules.NO_MARK and card.rows[2].position == 3, "no mark comes last")
	check(not rules.next_hole(), "one hole only")
	check(not NetGuard.event(&"round_over", card).is_empty(), "other phones accept the card")
	check(NetGuard.event(&"round_over", card).rows[0].marks.size() == 3, "with the marks")


func test_longest_drive() -> void:
	var rules: ContestRules = _start(&"longest", 2)
	check(rules.hole().par > 3, "not on a par 3")
	var tee: Vector3 = rules.balls["p0"].pos
	var first := rules.apply_shot("p0", _shot(tee + Vector3(0, 0, -210), Surface.FAIRWAY))
	check(first.new_best and is_equal_approx(first.mark_m, 210.0), "210 m counts")
	var wild := rules.apply_shot("p1", _shot(tee + Vector3(0, 0, -260), Surface.ROUGH))
	check(wild.mark_m == ContestRules.NO_MARK and not wild.new_best, "the rough does not count")
	check(not rules.apply_shot("p0", _shot(tee + Vector3(0, 0, -190), Surface.FAIRWAY)).new_best, "shorter is no improvement")
	check(rules.scorecard().leader == "p0", "p0 leads")


func test_contest_when_someone_leaves_or_gives_up() -> void:
	var rules: ContestRules = _start(&"closest", 3)
	rules.remove_player("p0")
	check(rules.current_player() == "p1" and rules.balls["p1"].lie == Surface.TEE, "p1 is next")
	check(rules.pick_up("p1").done, "p1 has had enough")
	check(rules.current_player() == "p2", "p2 plays on")
	rules.pick_up("p2")
	check(rules.current_player() == "" and rules.scorecard().summary == "No ball in play", "over, without a winner")


func test_contest_tee_stays_when_the_first_player_leaves() -> void:
	var rules: ContestRules = _start(&"longest", 3)
	var tee: Vector3 = rules.balls["p0"].pos
	rules.remove_player("p0")
	check(rules.balls["p1"].pos == tee, "p1 plays from the tee the contest began on")


func test_only_giving_up_is_a_pick_up() -> void:
	var r := _start(&"closest")
	var result := {}
	var id := r.players[0].id
	for i in r.config.attempts:
		result = r.apply_shot(id, _shot(r.course.pin_position(r.hole()) + Vector3(3, 0, 0)))
	check(result.done and not result.get("picked_up", false), "the last try isn't")
	r = _start(&"closest")
	check(r.pick_up(id).picked_up, "leaving the rest is")


func test_giving_up_keeps_the_best() -> void:
	var rules: ContestRules = _start(&"closest", 2)
	var flag := rules.course.pin_position(rules.hole())
	rules.apply_shot("p0", _shot(flag + Vector3(1.2, 0, 0)))
	var given_up := rules.pick_up("p0")
	check(is_equal_approx(given_up.best_m, 1.2) and given_up.mark_m == ContestRules.NO_MARK, "%s" % given_up)
	check(is_equal_approx(rules.best_in(rules.marks_so_far()["p0"], true), 1.2), "and everyone still hears of it")


func test_odd_contest_news_is_refused() -> void:
	var rules := _start(&"closest", 2)
	var card := rules.scorecard()
	for change: Dictionary in [{ holes = [] }, { rows = [] }, { summary = 3 }]:
		check(NetGuard.event(&"round_over", card.merged(change, true)).is_empty(), "%s" % change)
	for change: Dictionary in [{ marks = "x" }, { marks = ["x"] }, { best_m = "x" }, { color = 1 }, { picked_up = 2 }]:
		check(NetGuard.event(&"round_over", card.merged({ rows = [card.rows[0].merged(change, true)] }, true)).is_empty(), "%s" % change)
	var good := { player_id = "a", strokes = 1, penalty = 0, message = "", done = false, mark_m = 1.0 }
	check(not NetGuard.event(&"outcome", good).is_empty(), "a good outcome")
	for change: Dictionary in [{ mark_m = "x" }, { best_m = [] }, { tries = 1.5 }, { new_best = 1 }]:
		check(NetGuard.event(&"outcome", good.merged(change, true)).is_empty(), "%s" % change)
	var t := TurnInfo.new()
	t.marks = { a = ["x"] }
	check(NetGuard.event(&"turn", t.to_dict()).is_empty(), "turn with odd marks")


## A guest that has the course goes straight from one contest to the next.
func test_panel_starts_afresh_and_names_people() -> void:
	var g := UiGallery.new()
	add_child(g)
	g.show_scene("contest_wait")
	var words := func() -> String: return " | ".join([g.ui.page()._panel._status.text, g.ui.page()._panel._detail.text, g.ui.page()._panel._more.text])
	check(words.call() == "Try 2 of 3 | Sam's best: 8 ft 4 in | Alex leads with 6 ft 7 in", words.call())
	var old := g.ui.page()
	g.ui.handle_event(&"round", { course_id = "demo", course_name = "Links", config = _config(&"closest").to_dict(), weather = g.weather.to_dict(), players = g.people(2) })
	g.ui.handle_event(&"hole", { hole = g.course.holes[0].to_dict(), index = 0, count = 1 })
	g.turn(0)
	check(g.ui.page() != old and words.call() == "Try 1 of 3 |  | ", words.call())
	g.queue_free()


## Menus only offer these for rounds, but the daily hole has to be the same test for everyone.
func test_daily_flag_moves_and_allows_no_second_chance() -> void:
	var moved := 0
	for i in 10:
		var config := _config(&"daily")
		config.day = "2027-03-%02d" % (i + 1)
		var course := DailyChallenge.prepare(config)
		var rules := Practice.rules_for(config)
		rules.start(course, _players(1), config)
		var own := course.hole(config.holes[0]).pin
		moved += int(rules.hole().pin != own)
		check(course.surface_at(rules.hole().pin.x, rules.hole().pin.y) == Surface.GREEN, "%s: on the green" % config.day)
		check(rules.mulligans_left("p0") == 0 and config.gimme_m == 0.0, "no mulligans or gimmes")
	check(moved >= 5, "the flag moves on most days: %d of 10" % moved)


func test_contest_holes_on_every_course() -> void:
	for file in DirAccess.get_files_at(CourseLibrary.BUILTIN):
		var c := CourseLibrary.read_file(CourseLibrary.BUILTIN.path_join(file))
		var short := c.hole(ContestRules.best_hole(c, &"closest"))
		var long := c.hole(ContestRules.best_hole(c, &"longest"))
		print("     %s: closest on %d (%d m), longest on %d (par %d, %d m)" % [c.name, short.number, short.length_m, long.number, long.par, long.length_m])
		check(short.par == 3 or c.holes.all(func(h: HoleData) -> bool: return h.par != 3), "%s: a par 3" % c.name)
		check(long.par > 3 or c.holes.all(func(h: HoleData) -> bool: return h.par == 3), "%s: a long hole" % c.name)


# --- The daily challenge ---

func test_same_date_same_challenge() -> void:
	var courses := {}
	for i in 400:
		var day := Time.get_date_string_from_unix_time(1798416000 + i * 86400)
		courses[DailyChallenge.course_id(day)] = true
		var w := DailyChallenge.weather(day)
		check(w.to_dict() == DailyChallenge.weather(day).to_dict() and w.wind_ms < 12.5 and w.gust_ms >= w.wind_ms, "%s weather" % day)
	check(courses.size() == DirAccess.get_files_at(CourseLibrary.BUILTIN).size(), "every course gets its day: %d" % courses.size())
	var pins := {}
	for i in 6:
		var day := Time.get_date_string_from_unix_time(1798416000 + i * 86400)
		var a := _config(&"daily")
		a.day = day
		var b := _config(&"daily")
		b.day = day
		var one := DailyChallenge.prepare(a)
		var two := DailyChallenge.prepare(b)
		check(a.holes == b.holes and a.holes.size() == 1 and a.course_id == b.course_id, "%s: same hole" % day)
		var first := Practice.rules_for(a)
		var second := Practice.rules_for(b)
		first.start(one, _players(1), a)
		second.start(two, _players(1), b)
		var pin := first.hole().pin
		check(pin == second.hole().pin, "same flag")
		check(one.surface_at(pin.x, pin.y) == Surface.GREEN, "on the green")
		pins[pin] = true
	check(pins.size() == 6, "a new one every day")


## Another phone, or a later version, must agree. If this fails, players on different versions
## get different challenges: only change it on purpose.
func test_a_known_day() -> void:
	var config := _config(&"daily")
	config.day = "2027-01-01"
	DailyChallenge.prepare(config)
	check(config.course_id == "w70764331" and config.holes == PackedInt32Array([18]), "%s hole %s" % [config.course_id, config.holes])
	check_near(DailyChallenge.weather(config.day).wind_ms, 5.3, 0.01, "wind")


func test_modes_get_their_own_course_and_weather() -> void:
	var library := CourseLibrary.new()
	add_child(library)
	for mode: StringName in [&"range", &"green", &"daily"]:
		var config := _config(mode)
		var course := await Practice.load_course(library, config)
		check(course != null and course.id == config.course_id, "%s: a course" % mode)
		check(config.weather == &"calm" or mode != &"daily", "never waits for the real weather")
	var daily := _config(&"daily")
	daily.day = "2027-01-01"
	check(Practice.weather_for(daily, WeatherState.new()).to_dict() == DailyChallenge.weather("2027-01-01").to_dict(), "the day's weather")
	library.queue_free()


func test_everyone_plays_the_same_tee() -> void:
	var rules := _start(&"daily", 3)
	check(rules.balls["p0"].pos == rules.balls["p1"].pos and rules.balls["p1"].pos == rules.balls["p2"].pos, "same tee")


func test_days() -> void:
	check(DailyChallenge.is_day(DailyChallenge.today()), "today is a day")
	for bad: String in ["", "2026-02-30", "2026-1-1", "yesterday..", "2026-13-01"]:
		check(not DailyChallenge.is_day(bad), "'%s' is not" % bad)


# --- The book ---

func _play_into(book: PracticeBook, config: RoundConfig, rows: Array) -> void:
	book.handle_event(&"round", { config = config.to_dict(), course_id = "demo", course_name = "Links", players = [{ id = "bot", rival = &"tour" }] })
	book.handle_event(&"hole", { hole = DemoCourse.build().holes[1].to_dict() })
	book.handle_event(&"round_over", { rows = rows })


func test_book_keeps_the_best() -> void:
	Store.save_piece(PracticeBook.PIECE, {})
	var book := PracticeBook.new()
	for i in 14:
		_play_into(book, _config(&"closest"), [{ id = "a", name = "Alex", best_m = 20.0 - i }, { id = "b", name = "Sam", best_m = -1.0 }, { id = "bot", name = "Robo", best_m = 0.1 }])
	_play_into(book, _config(&"longest"), [{ id = "a", name = "Alex", best_m = 200.0 }, { id = "b", name = "Sam", best_m = 220.0 }])
	var daily := _config(&"daily")
	daily.day = "2027-01-01"
	for strokes: int in [5, 3, 4]:
		_play_into(book, daily, [{ id = "a", name = "Alex", total = strokes, picked_up = [] }, { id = "b", name = "Sam", total = 10, picked_up = [2] }])
	_play_into(book, _config(&"round"), [{ id = "a", name = "Alex", total = 1 }])
	for i in 2:
		book.handle_event(&"round", { id = "1000-00aa", config = _config(&"longest").to_dict(), course_id = "demo", course_name = "Links", players = [] })
		book.handle_event(&"hole", { hole = DemoCourse.build().holes[1].to_dict() })
		book.handle_event(&"round_over", { rows = [{ id = "a", name = "Alex", best_m = 150.0 }] })
	check(book.marks(&"longest", "demo", 2).size() == 3, "the same result told twice counts once")

	var again := PracticeBook.new()
	var list := again.marks(&"closest", "demo", 2)
	check(list.size() == PracticeBook.MAX_MARKS and list[0].mark_m == 7.0 and list[-1].mark_m == 16.0, "ten closest, best first, people only")
	check(again.marks(&"longest", "demo", 2)[0].name == "Sam", "the longest first")
	check(again.best_on("2027-01-01", "Alex") == 3, "best of the day")
	check(again.best_on("2027-01-01", "Sam") == 0, "a pick-up is no score")
	Store.save_piece(PracticeBook.PIECE, {})
	for b: PracticeBook in [book, again]:
		b.free()


func test_a_worn_book_keeps_what_is_whole() -> void:
	var book := PracticeBook.new()
	var jo := { name = "Jo", mark_m = 2.0, day = "2027-01-01" }
	book.read({ contests = { "a": 3, "b": [{ name = 1 }, jo, { name = "X", mark_m = NAN, day = "" }], 7: [] }, days = { "x": [], 4: {}, "y": { course_name = "C", hole = 1, par = 4, best = { "Jo": "3" } } } })
	check(book.contests == { "b": [jo] } and book.days.is_empty(), "%s %s" % [book.contests, book.days])
	book.free()


# --- Played through ---

## Plays every mode in the real Game with a golfer who makes human mistakes.
func test_automated_players_finish_each_contest() -> void:
	var courses: Array[CourseData] = [DemoCourse.build(), CourseLibrary.read_file(CourseLibrary.BUILTIN.path_join("w66324581.course"))]
	for mode: StringName in [&"closest", &"longest", &"daily"]:
		for course in courses:
			var config := _config(mode)
			config.day = "2027-01-01"
			var played := DailyChallenge.prepare(config) if mode == &"daily" else course
			var bot := RoundBot.new()
			var card := await bot.play(self, played, _players(1 if mode == &"daily" else 3), config, DailyChallenge.weather(config.day) if mode == &"daily" else WeatherState.new())
			check(not card.is_empty() and bot.problems.is_empty(), "%s on %s: %s" % [mode, played.name, "; ".join(bot.problems)])
			if mode == &"daily":
				check(card.rows[0].total > 0, "a score")
				break
			check(card.rows.all(func(r: Dictionary) -> bool: return r.marks.size() == 3), "three tries each")
			check(card.rows[0].best_m > 0.0, "%s on %s: somebody made a mark" % [mode, played.name])
			print("     %s on %s: %s" % [mode, played.name, card.rows.map(func(r: Dictionary) -> Array: return r.marks)])


func test_automated_practice_from_every_spot() -> void:
	var game := Game.new()
	add_child(game)
	var outcomes := []
	game.event.connect(func(name: StringName, data: Dictionary) -> void:
		if name == &"outcome":
			outcomes.append(data))
	Engine.time_scale = 100.0
	var weather := WeatherState.new()
	weather.wind_ms = 0.0
	weather.gust_ms = 0.0
	game.start(PracticeGround.build(), _players(1), _config(&"green"), weather)
	game.command("", &"intro_done", {})
	var ready := func() -> bool: return game.phase == Game.Phase.AIMING and not game.turn.preview.is_empty()
	var count := 0
	for spot in _spots():
		if not await wait_until(ready, 10.0):
			check(false, "ready for %s" % spot)
			break
		game.command("", &"practice_spot", spot)
		if game.phase == Game.Phase.INTRO:
			game.command("", &"intro_done", {})
		await wait_until(ready, 10.0)
		var t := game.turn
		check(t.putting == (spot.kind == &"putt"), "%s: %s" % [spot, t.club_name])
		var swing := { putt = t.putting, power = t.target_power, omega = t.target_power * (SwingProfile.new().putt_omega if t.putting else 22.0) }
		game.command("p0", &"swing", { swing = swing })
		game.command("", &"shot_shown", {})
		count += 1
		await wait_until(func() -> bool: return outcomes.size() == count, 5.0)
		var left: float = outcomes[-1].mark_m
		# A straight swing without luck: near for a flat putt or a chip, further for a full shot.
		var fair := 40.0 if spot.kind == &"range" else 12.0 if spot.kind == &"chip" else 1.0 if spot.slope == &"flat" else 5.0
		check(left <= fair, "%s left %.1f m" % [spot, left])
	Engine.time_scale = 1.0
	check(outcomes.size() == _spots().size(), "a result from every spot")
	check(game.rules.balls["p0"].strokes == count, "all counted")
	game.queue_free()


func test_quick_choices_all_count() -> void:
	var game := Game.new()
	add_child(game)
	game.start(PracticeGround.build(), _players(1), _config(&"green"), WeatherState.new())
	for slope: StringName in [&"steep", &"gentle"]:
		for metres: float in [6.0, 9.0]:
			game.command("", &"practice_spot", { kind = &"putt", distance_m = metres, slope = slope, way = &"left" })
	check(await wait_until(func() -> bool: return game.phase == Game.Phase.AIMING, 10.0), "ready to putt")
	check(game.turn.hole == PracticeGround.PUTT_HOLES[&"gentle"] and absf(game.turn.distance_m - 9.0) < 0.05, "the last choice")
	game.queue_free()


# --- In the real app ---

func test_real_app_practice_and_contest() -> void:
	const KEPT := "a round to resume"
	Store.write(App.ROUND_PATH, { note = KEPT })
	var app: App = load("res://app/app.tscn").instantiate()
	add_child(app)
	# The driving range: hit one, change the target, hit another.
	_press(app, "Practice and contests")
	check(_press(app, "Driving range") and _press(app, "Start"), "start the range")
	check(await _at_ball(app), "reached the range")
	check(await _hit(app) and app.game.rules.tries == 1, "a ball away")
	check(await wait_until(_press.bind(app, "ChangeShot"), 5.0) and _press(app, "50 yd"), "another target")
	await wait_until(func() -> bool: return app.game.phase == Game.Phase.AIMING and app.ui.page().turn.hole == PracticeGround.RANGE_HOLES[0], 20.0)
	check(_press(app, "Done") and await _at_ball(app), "the ball is ready again")
	check(await _hit(app) and app.game.rules.tries == 1, "counts from the new target")
	check(_press(app, "Pause") and _press(app, "Leave practice"), "leave")
	check(app.ui.page() is HomeScreen, "home at once")
	# A contest to its end, and once more.
	_press(app, "Practice and contests")
	check(_press(app, "Closest to the pin") and _press(app, "1") and _press(app, "Start"), "start a contest")
	for i in 2:
		check(await _at_ball(app) and await _hit(app, false), "one try")
		check(await wait_until(func() -> bool: return app.ui.top() is ContestBoard and app.ui.top().find_children("*", "Button", true, false).size() > 0, 30.0), "the result")
		check(_press(app, "Play again" if i == 0 else "Finish"), "go on")
	check(app.ui.page() is HomeScreen, "home after it")
	check(Store.read(App.ROUND_PATH).get("note") == KEPT, "practice leaves the saved round alone")
	DirAccess.remove_absolute(App.ROUND_PATH)
	app.queue_free()


func _at_ball(app: App) -> bool:
	return await wait_until(func() -> bool:
		var play := app.ui.page() as PlayScreen
		return play and play.mode == PlayScreen.Mode.AIM and not play.turn.preview.is_empty(), 60.0)


func _hit(app: App, back_again := true) -> bool:
	var stroke: int = app.ui.page().turn.stroke
	if not _press(app, "Test swing"):
		return false
	Engine.time_scale = 8.0
	var done := not back_again or await wait_until(func() -> bool:
		return app.ui.page().mode == PlayScreen.Mode.AIM and app.ui.page().turn.stroke > stroke, 60.0)
	Engine.time_scale = 1.0
	return done


## Also finds the controls beside an open sheet.
func _press(app: App, what: String) -> bool:
	for b: Button in app.ui.find_children("*", "Button", true, false):
		if (b.text == what or b.name == what) and b.is_visible_in_tree() and not b.disabled:
			if b.toggle_mode:
				b.button_pressed = true
			b.pressed.emit()
			return true
	return false
