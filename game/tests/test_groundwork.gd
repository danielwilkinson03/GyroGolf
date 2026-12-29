extends TestCase
## What the pieces rely on from each other: new round options, computer golfers, bags and saved files.


func test_a_practice_mode_runs_in_game_without_a_scorecard() -> void:
	var g := Game.new()
	add_child(g)
	var seen: Array[StringName] = []
	g.event.connect(func(name: StringName, data: Dictionary) -> void:
		seen.append(name)
		if name == &"hole":
			check(not data.fly_over, "straight to the ball"))
	var config := RoundConfig.new()
	config.mode = &"range"
	Engine.time_scale = 50.0
	g.start(PracticeGround.build(), [_player("a")], config, WeatherState.new())
	g.command("", &"intro_done", {})
	for i in 3:
		await wait_until(func() -> bool: return g.phase == Game.Phase.AIMING, 10.0)
		g.command("a", &"swing", { swing = { power = 0.5, omega = 11.0 } })
		g.command("", &"shot_shown", {})
	await wait_until(func() -> bool: return g.phase == Game.Phase.AIMING, 10.0)
	Engine.time_scale = 1.0
	check(g.rules.balls.a.strokes == 3 and &"scorecard" not in seen, "ball after ball: %s" % [seen])
	check(not g.rules.saves(), "never replaces a saved round")
	g.queue_free()


func test_only_a_computer_golfer_plays_its_own_turn() -> void:
	var g := Game.new()
	add_child(g)
	var bot := _player("bot")
	bot.rival = &"tour"
	g.start(DemoCourse.build(), [bot], RoundConfig.new(), WeatherState.new())
	g.command("", &"intro_done", {})
	await wait_until(func() -> bool: return g.phase == Game.Phase.AIMING, 10.0)
	var swing := { swing = { power = 0.5, omega = 11.0 } }
	g.command("", &"swing", swing)
	check(g.phase == Game.Phase.AIMING, "the owner of the phone can't swing for it")
	g.command("bot", &"swing", swing)
	check(g.phase == Game.Phase.FLYING, "it swings for itself")
	g.queue_free()


func test_a_chosen_bag_is_all_the_caddie_and_the_player_can_use() -> void:
	var course := DemoCourse.build()
	var hole := course.holes[0]
	var p := _player("a")
	p.bag = PackedStringArray(["5I", "9I", "nonsense"])
	check(Clubs.bag(p) == ([&"5I", &"9I", &"PT"] as Array[StringName]), "the putter always comes along: %s" % [Clubs.bag(p)])
	for back: float in [15.0, 60.0, 130.0, 330.0]:
		var way := (hole.tees[0] - hole.pin).normalized() * back
		var s := Caddie.suggest(course, hole, course.ground(hole.pin.x + way.x, hole.pin.y + way.y), Surface.FAIRWAY, WeatherState.new(), p)
		check(s.club_id in Clubs.bag(p), "%d m: %s" % [back, s.club_id])
	p.bag = PackedStringArray()
	check(Clubs.bag(p) == Clubs.USUAL, "nothing chosen: the usual bag")
	p.bag = PackedStringArray(["none"])
	check(Caddie.suggest(course, hole, course.tee_position(hole, 0), Surface.TEE, WeatherState.new(), p).club_id == &"PT", "only a putter still plays")


func test_new_options_survive_saving_and_old_saves_open() -> void:
	var s := GameSettings.new()
	s.last_round.own_wind_ms = 9.0
	s.last_round.gimme_m = 0.6
	s.player.look.hair = &"long"
	s.player.bag = PackedStringArray(["7I"])
	var copy: GameSettings = GameSettings.new().from_dict(bytes_to_var(var_to_bytes(s.to_dict())))
	check(copy.last_round.own_wind_ms == 9.0 and copy.last_round.gimme_m == 0.6 and copy.player.look.hair == &"long" and copy.player.bag == s.player.bag, "kept")
	var old: GameSettings = GameSettings.new().from_dict({ player = { name = "Alex" }, last_round = { course_id = "demo", format = &"skins" } })
	check(old.player.name == "Alex" and old.last_round.format == &"skins" and old.last_round.mode == Practice.ROUND and old.player.bag.is_empty(), "a save from before")


func test_players_from_other_phones_are_tidied() -> void:
	var p := NetGuard.player({ name = "Eve", rival = &"tour", bag = PackedStringArray(["7I", "bazooka"]), club_power = { &"7I": 1e9, "x": 3.0 }, look = { shirt_color = Color(5, 0, 0, 0) } }, "eve")
	check(p.rival == &"" and p.bag == PackedStringArray(["7I"]), "no computer golfers, no unknown clubs")
	check(p.club_power == { &"7I": 1.5 }, "sensible distances: %s" % p.club_power)
	check(p.look.shirt_color == Color(1, 0, 0, 1), "a colour that can be drawn")


func test_store_keeps_the_old_file_until_the_new_one_is_whole() -> void:
	check(Store.save_piece("test_store", { a = 1 }) and Store.load_piece("test_store") == { a = 1 }, "saved")
	var f := FileAccess.open(Store.FOLDER + "test_store.dat", FileAccess.WRITE)
	f.store_string("rubbish")
	f.close()
	check(Store.load_piece("test_store") == {}, "a damaged file reads as nothing")
	DirAccess.remove_absolute(Store.FOLDER + "test_store.dat")
	check(Store.load_piece("test_store") == {}, "so does a missing one")


func _player(id: String) -> PlayerInfo:
	var p := PlayerInfo.new()
	p.id = id
	return p
