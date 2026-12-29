extends TestCase
## Computer golfers, tournaments and the season.

const SAVE := "test_season"


func _rng(value := 5) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = value
	return r


func _holes(count := 18) -> Dictionary:
	var out := {}
	for i in count:
		out[i + 1] = [[4, 5, 3, 4][i % 4], [0.1, -0.4, 0.0, 0.0][i % 4]]
	return out


func _tournament(rounds := 4, holes := 18, cut := 65, field := 120) -> Tournament:
	return Tournament.create({ key = "", name = "Test Open", course_id = "demo", cut = cut }, &"tour", rounds, holes, _holes(), Season.make_ratings(field, _rng()))


## A round of the player's, `over` par in all.
func _mine(t: Tournament, over: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for n in t.next_holes():
		out.append(t.holes[n][0])
	out[0] += over
	return out


func test_names_are_all_different() -> void:
	var seen := {}
	for g in Season.GOLFERS:
		seen[GolferNames.of(g)] = true
	check(seen.size() == Season.GOLFERS, "every golfer has their own name")


## The easy difficulty softens errors; a computer golfer's must come out as written in LEVELS.
func test_errors_reach_the_ball_in_full() -> void:
	for level: StringName in RivalGolfer.LEVELS:
		var p := RivalGolfer.player("r", "R", level, Color.WHITE)
		var rng := _rng()
		var setup := ShotSetup.new()
		setup.club_id = &"PT"
		var sum := 0.0
		for i in 2000:
			var s := RivalGolfer.swing(level, true, 1.0, rng)
			sum += pow(BallPhysics.launch(s, setup, Surface.GREEN, p).azimuth_deg / 0.9, 2)
		check_near(sqrt(sum / 2000.0), RivalGolfer.LEVELS[level].putt_face, 0.15, "%s putting error" % level)


func _play_with_rivals(format: StringName, levels: Array[StringName]) -> void:
	var game := Game.new()
	add_child(game)
	var rivals := Rivals.new()
	rivals.piece = SAVE
	add_child(rivals)
	var players: Array[PlayerInfo] = []
	for i in levels.size():
		players.append(RivalGolfer.player("r%d" % i, GolferNames.short(i + 1), levels[i], Color.WHITE))
	var final := []
	game.event.connect(func(name: StringName, data: Dictionary) -> void:
		if name == &"round_over":
			final.append(data))
	rivals.game_started(game)
	Engine.time_scale = 100.0
	var config := RoundConfig.new()
	config.format = format
	game.start(DemoCourse.build(), players, config, WeatherState.new())
	var done := await wait_until(func() -> bool:
		match game.phase:
			Game.Phase.INTRO: game.command("", &"intro_done", {})
			Game.Phase.SCORECARD: game.command("", &"next", {})
			Game.Phase.FLYING: game.command("", &"shot_shown", {})
		return not final.is_empty(), 90.0)
	Engine.time_scale = 1.0
	check(done, "%s: computer golfers finish the round by themselves" % format)
	if done:
		print("     %s: %s" % [format, final[0].summary])
	game.queue_free()
	rivals.queue_free()


func test_stroke_play_by_themselves() -> void:
	await _play_with_rivals(&"stroke", [&"tour", &"beginner"])


func test_match_play_by_themselves() -> void:
	await _play_with_rivals(&"match", [&"club", &"expert"])


func test_skins_by_themselves() -> void:
	await _play_with_rivals(&"skins", [&"casual", &"club", &"tour"])


func test_stableford_by_themselves() -> void:
	await _play_with_rivals(&"stableford", [&"expert", &"casual"])


func test_scramble_by_themselves() -> void:
	await _play_with_rivals(&"scramble", [&"expert", &"casual"])


func test_best_ball_by_themselves() -> void:
	await _play_with_rivals(&"best_ball", [&"club", &"casual", &"tour"])


func test_a_person_plays_their_own_turn() -> void:
	var game := Game.new()
	add_child(game)
	var driver := RivalDriver.new(game)
	add_child(driver)
	var shots := []
	game.event.connect(func(name: StringName, data: Dictionary) -> void:
		if name == &"shot":
			shots.append(data.player_id))
	Engine.time_scale = 100.0
	var me := PlayerInfo.new()
	me.id = "me"
	game.start(DemoCourse.build(), [me, RivalGolfer.player("r", "R", &"tour", Color.WHITE)] as Array[PlayerInfo], RoundConfig.new(), WeatherState.new())
	game.command("", &"intro_done", {})
	await wait_until(func() -> bool: return game.phase == Game.Phase.AIMING and not game.turn.preview.is_empty(), 20.0)
	await get_tree().create_timer(20.0).timeout
	check(shots.is_empty(), "nobody swings for a person")
	game.command("me", &"swing", { swing = RivalGolfer.swing(&"tour", false, 1.0, _rng()).to_dict() })
	game.command("", &"shot_shown", {})
	check(await wait_until(func() -> bool: return shots.size() == 2, 20.0) and shots == ["me", "r"], "the computer golfer goes next: %s" % [shots])
	Engine.time_scale = 1.0
	game.queue_free()


## Average rounds of the hidden field, by level, over a par 72: these are the ranges the game promises.
func test_field_averages() -> void:
	var previous := -99.0
	for level: StringName in [&"tour", &"expert", &"club", &"casual", &"beginner"]:
		var rng := _rng()
		var sum := 0.0
		for i in 400:
			for s in FieldScores.draw(_holes(), PackedInt32Array(range(1, 19)), level, 0.0, 3.0, rng):
				sum += s
		var over := sum / 400.0 - 72.0
		print("     %s: %+.1f" % [level, over])
		var limits: Array = RivalGolfer.TO_PAR[level]
		check(over > limits[0] and over < limits[1], "%s averages %.1f over par" % [level, over])
		check(over > previous, "%s scores worse than the level above" % level)
		previous = over


## Leaving a round halfway must not compare your finished rounds with the others' unfinished one.
func test_board_stands_still_between_rounds() -> void:
	var t := _tournament()
	t.finish_round(_mine(t, 0), _rng())
	var before := t.leaderboard()
	t.begin_round(3.0, _rng())
	check(t.leaderboard() == before, "a round left halfway shows nothing yet")
	check(t.leaderboard(PackedInt32Array([4])) != before, "and playing it does")


func test_withdrawing_drops_the_saved_round() -> void:
	Store.save_piece(SAVE, {})
	var r := Rivals.new()
	r.piece = SAVE
	r.round_path = "user://test_rivals_round.dat"
	add_child(r)
	await r.ask(&"new_tournament", { key = "masters", level = &"club", rounds = 2, holes = 9 })
	var told := []
	r.told.connect(func(name: StringName, _data: Dictionary) -> void: told.append(name))
	Store.write(r.round_path, { config = { event = "single:1:0" } })
	r.single.serial = 2
	check(not r.board(r.single).saved_round, "a round of another tournament isn't this one's")
	Store.write(r.round_path, { config = { event = Rivals._id_of(r.single, false) } })
	check(r.board(r.single).saved_round, "its own round is")
	r.ask(&"withdraw")
	check(not FileAccess.file_exists(r.round_path) and told.has(&"round_dropped"), "and goes when the player withdraws")
	r.queue_free()


func test_a_restored_season_drops_a_round_of_another() -> void:
	Store.save_piece(SAVE, {})
	const ROUND := "user://test_rivals_round.dat"
	for kept: bool in [true, false]:
		var r := Rivals.new()
		r.piece = SAVE
		r.round_path = ROUND
		add_child(r)
		await r.ask(&"new_tournament", { key = "masters", level = &"club", rounds = 2, holes = 9 })
		Store.write(ROUND, { config = { event = Rivals._id_of(r.single, false) } })
		r.free()
		if not kept:
			Store.save_piece(SAVE, {})
		var after := Rivals.new()
		after.piece = SAVE
		after.round_path = ROUND
		add_child(after)
		check(FileAccess.file_exists(ROUND) == kept, "a half-played round stays only with its tournament: %s" % kept)
		after.free()
	Store.write(ROUND, { config = { event = "" } })
	var plain := Rivals.new()
	plain.piece = SAVE
	plain.round_path = ROUND
	add_child(plain)
	check(FileAccess.file_exists(ROUND), "an ordinary round is left alone")
	plain.free()
	DirAccess.remove_absolute(ROUND)


func test_a_rival_leaves_time_for_a_mulligan() -> void:
	var game := Game.new()
	add_child(game)
	add_child(RivalDriver.new(game))
	Engine.time_scale = 10.0
	var me := PlayerInfo.new()
	me.id = "me"
	var config := RoundConfig.new()
	config.mulligans = 1
	game.start(DemoCourse.build(), [me, RivalGolfer.player("r", "R", &"tour", Color.WHITE)] as Array[PlayerInfo], config, WeatherState.new())
	game.command("", &"intro_done", {})
	await wait_until(func() -> bool: return game.phase == Game.Phase.AIMING and not game.turn.preview.is_empty(), 20.0)
	game.command("me", &"swing", { swing = RivalGolfer.swing(&"tour", false, 1.0, _rng()).to_dict() })
	game.command("", &"shot_shown", {})
	await wait_until(func() -> bool: return game.phase == Game.Phase.AIMING and game.turn.player_id == "r" and not game.turn.preview.is_empty(), 20.0)
	await get_tree().create_timer(RivalDriver.MULLIGAN_S - 2.0).timeout
	game.command("me", &"mulligan", {})
	check(await wait_until(func() -> bool: return game.turn.player_id == "me" and game.turn.stroke == 1, 20.0), "the shot can still be taken back")
	Engine.time_scale = 1.0
	game.queue_free()


func test_cut_and_finish() -> void:
	var t := _tournament()
	var rng := _rng()
	for r in 2:
		t.finish_round(_mine(t, -5), rng)
	var through := t.leaderboard().filter(func(row: Dictionary) -> bool: return not row.cut)
	check(through.size() >= 65 and through.size() < 90, "65 and ties make the cut: %d" % through.size())
	var worst: int = through[-1].to_par
	check(through[64].to_par == worst, "only ties for 65th are added")
	check(t.leaderboard().all(func(row: Dictionary) -> bool: return not row.cut or row.to_par > worst), "everyone cut was worse")
	for r in 2:
		t.finish_round(_mine(t, -20), rng)
	check(t.state == Tournament.State.DONE and t.winner == Tournament.YOU, "a runaway leader wins")
	var board := t.leaderboard()
	check(board[0].you and board[0].position == 1 and board[0].to_par == -50, "and tops the board at -50")
	check(t.summary() == "You won the Test Open!", t.summary())


func test_missing_the_cut_ends_it() -> void:
	var t := _tournament()
	for r in 2:
		t.finish_round(_mine(t, 30), _rng())
	check(t.state == Tournament.State.DONE and t.winner > 0, "the others play on without you")
	check(t.summary().begins_with("You missed the cut."), t.summary())


func test_playoff() -> void:
	var t := _tournament(1, 3, 0, 10)
	t.begin_round(3.0, _rng())
	var best := 99
	for g: int in t.cards[0]:
		best = mini(best, t._over(0, g, 99))
	t.finish_round(_mine(t, best), _rng())
	check(t.state == Tournament.State.PLAYOFF and t.playoff.has(Tournament.YOU), "level at the top means a play-off")
	check(t.next_holes() == PackedInt32Array([3]), "on the last hole")
	check(Tournament.from_dict(t.to_dict()) != null, "which can be saved")
	t.finish_round(PackedInt32Array([1]), _rng())
	check(t.state == Tournament.State.DONE and t.winner == Tournament.YOU, "a hole in one wins it")
	check(t.leaderboard()[0].you and t.leaderboard()[1].position == 2, "the winner stands alone at the top")


func test_live_board_follows_the_player() -> void:
	var t := _tournament()
	t.begin_round(3.0, _rng())
	var before: Dictionary = t.cards[0].duplicate(true)
	t.begin_round(9.0, _rng(8))
	check(t.cards[0] == before, "playing a round again doesn't change the others' scores")
	var mine := _mine(t, -2).slice(0, 6)
	var me: Dictionary = t.leaderboard(mine).filter(func(r: Dictionary) -> bool: return r.you)[0]
	check(me.thru == 6 and me.to_par == -2, "you are -2 through 6")
	check(t.leaderboard(mine).any(func(r: Dictionary) -> bool: return r.thru == 18) and t.leaderboard(mine).any(func(r: Dictionary) -> bool: return r.thru < 6), "others are ahead and behind")


func test_short_rounds_use_different_holes() -> void:
	var t := _tournament(2, 9)
	check(t.round_holes[0][0] == 1 and t.round_holes[1][0] == 10, "front nine, then back nine")
	check(t.cut_round() == 1 and _tournament(1).cut_round() == 0, "a cut after half the rounds")


func test_calendar() -> void:
	var events := RealEvents.list()
	var last := ""
	var library := CourseLibrary.new()
	add_child(library)
	var ids := library.list().map(func(c: Dictionary) -> String: return c.id)
	for e in events:
		check(e.first > last and e.last > e.first, "%s follows the one before" % e.key)
		last = e.last
		check(e.course_id in ids, "%s: the course comes with the game" % e.key)
		check(not FieldScores.holes_by_id(e.course_id).is_empty(), "%s: the course has measured scores" % e.key)
		check(e.field <= Season.GOLFERS and e.cut < e.field, "%s: a possible field" % e.key)
	check(RealEvents.list(&"majors").size() == 4, "four majors")


func test_measured_scores_match_the_courses() -> void:
	for id: String in CourseScores.TOUR:
		var course := CourseLibrary.read_file(CourseLibrary.BUILTIN.path_join(id + ".course"))
		check(course != null and course.holes.size() == CourseScores.TOUR[id].size(), "%s: a score for each hole" % id)
		for i in course.holes.size():
			check(course.holes[i].number == i + 1 and course.holes[i].par == CourseScores.TOUR[id][i][0], "%s hole %d: same par" % [id, i + 1])


## Whole seasons through the same commands the screens send, with a made-up player.
func _play_season(scope: StringName, over: int, skip_every := 0) -> Season:
	Store.save_piece(SAVE, {})
	var r := Rivals.new()
	r.piece = SAVE
	add_child(r)
	r.rng = _rng()
	r.ask(&"new_season", { scope = scope, level = &"tour", rounds = 4, holes = 18 })
	var asked := []
	r.command.connect(func(_name: StringName, args: Dictionary) -> void: asked.append(args.config))
	var steps := 0
	while not r.season.is_over() and steps < 400:
		steps += 1
		if (skip_every and r.season.index % skip_every == 0 and not r.season.tournament) or (not r.season.qualified() and not r.season.tournament):
			r.ask(&"skip_event", {})
			continue
		r.ask(&"play_event", { season = true })
		var t := r.season.tournament
		check(asked[-1].holes == t.next_holes() and asked[-1].course_id == t.course_id, "the round asked for is the tournament's")
		t.finish_round(_mine(t, over), r.rng)
		r._settle(t, true)
		# Closing and opening the app changes nothing.
		if steps % 10 == 0:
			var before := r.season.to_dict()
			r._load()
			check(r.season != null and r.season.to_dict() == before, "a season survives being saved")
	var s := r.season
	check(s.is_over() and s.results.size() == s.events().size(), "%s: every event was played" % scope)
	print("     %s at %+d: %d wins, champion %s, you %d with %.0f points" % [scope, over, s.wins[0], GolferNames.of(s.champion) if s.champion else "you", s.standings().filter(func(x: Dictionary) -> bool: return x.you)[0].position, s.points[0]])
	r.queue_free()
	return s


func test_whole_season_won() -> void:
	var s := _play_season(&"all", -9)
	check(s.champion == Tournament.YOU and s.wins[0] > 20, "nine under every day wins the season")


func test_whole_season_lost() -> void:
	var s := _play_season(&"all", 12)
	check(s.points[0] == 0.0 and s.champion > 0, "twelve over every day wins nothing")
	check(not s.results[-1].played, "and doesn't reach the final")


func test_season_with_events_skipped() -> void:
	var s := _play_season(&"big", -3, 3)
	check(not s.results[0].played and s.results[1].played, "skipped events are played by the others")


func test_majors_season() -> void:
	var s := _play_season(&"majors", -4)
	check(s.champion == s.standings()[0].golfer, "most points wins a season of majors")


func test_points_are_shared_by_ties() -> void:
	var s := Season.create(&"big", &"tour", 1, 3, _rng())
	s.begin_event(_holes(), true)
	s.tournament.finish_round(_mine(s.tournament, 0), _rng())
	if s.tournament.state == Tournament.State.PLAYOFF:
		s.tournament.play_out(_rng())
	s.finish_event()
	var total: float = s.points.values().reduce(func(a: float, b: float) -> float: return a + b)
	var due := 0.0
	for place in range(1, 71):
		due += 700.0 * Season.share(place)
	check_near(total, due, 5.0, "all the points are handed out")


func test_damaged_saves_are_refused() -> void:
	var s := Season.create(&"big", &"tour", 2, 9, _rng())
	s.begin_event(_holes(), true)
	s.tournament.finish_round(_mine(s.tournament, 0), _rng())
	var good := s.to_dict()
	check(Season.from_dict(good) != null, "a good save opens")
	for field: String in good:
		for bad: Variant in [null, "x", -5, 9999, [], { 1: "x" }]:
			var d := good.duplicate(true)
			d[field] = bad
			var opened := Season.from_dict(d)
			if opened:
				opened.standings()
				opened.qualified()
	for field: String in good.tournament:
		for bad: Variant in [null, "x", -5, 9999, [], { 1: "x" }, PackedInt32Array([999])]:
			var d := good.duplicate(true)
			d.tournament[field] = bad
			var opened := Season.from_dict(d)
			if opened:
				opened.tournament.leaderboard(PackedInt32Array([4]))
				opened.tournament.summary()
	check(true, "none of them crashed")


## A tournament round through the real Game: the scorecard feeds the board and the event moves on.
func test_round_counts_for_its_tournament() -> void:
	Store.save_piece(SAVE, {})
	var r := Rivals.new()
	r.piece = SAVE
	add_child(r)
	var asked := []
	var boards := []
	r.command.connect(func(_name: StringName, args: Dictionary) -> void: asked.append(args.config))
	r.told.connect(func(name: StringName, data: Dictionary) -> void:
		if name == &"leaderboard":
			boards.append(data))
	await r.ask(&"new_tournament", { name = "Test Open", course_id = "demo", level = &"club", rounds = 1, holes = 3 })
	r.ask(&"play_event", {})
	var game := Game.new()
	add_child(game)
	# The person is played by a driver of their own here.
	r.game_started(game)
	game.event.connect(r.handle_event)
	Engine.time_scale = 100.0
	game.start(DemoCourse.build(), [RivalGolfer.player("p1", "Me", &"tour", Color.WHITE)] as Array[PlayerInfo], RoundConfig.new().from_dict(asked[0]), WeatherState.new())
	await wait_until(func() -> bool:
		match game.phase:
			Game.Phase.INTRO: game.command("", &"intro_done", {})
			Game.Phase.SCORECARD: game.command("", &"next", {})
			Game.Phase.FLYING: game.command("", &"shot_shown", {})
		return game.phase == Game.Phase.OVER, 60.0)
	Engine.time_scale = 1.0
	check(boards.size() == 3 and boards[0].playing and not boards[2].playing, "a board after each hole and at the end: %d" % boards.size())
	check(r.single.round_index == 1, "the round counted")
	check(r._find(asked[0].event) == null, "and can't count twice")
	game.queue_free()
	r.queue_free()
