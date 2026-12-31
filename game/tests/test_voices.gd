extends TestCase
## The caddie, the commentator and the music.

var audio: GameAudio
var said: Array[StringName] = []


func _start() -> void:
	audio = GameAudio.new()
	add_child(audio)
	audio._booth.said.connect(func(line: StringName) -> void: said.append(line))
	said.clear()


## Everything said since the last call, letting each line finish at once.
func _listen() -> Array[StringName]:
	for i in 12:
		audio._booth._process(0.25)
		audio._booth._player.stop()
	var out := said.duplicate()
	said.clear()
	return out


func _round(difficulty := &"normal", weather := {}, players := 1) -> void:
	var list := []
	for i in players:
		var p := _player("p%d" % (i + 1))
		p.difficulty = difficulty
		list.append(p.to_dict())
	audio.handle_event(&"round", { weather = WeatherState.new().from_dict(weather).to_dict(), players = list })


func _player(id: String) -> PlayerInfo:
	var p := PlayerInfo.new()
	p.id = id
	return p


func _hole(number := 1, par := 4, index := 0) -> void:
	var h := HoleData.new()
	h.number = number
	h.par = par
	audio.handle_event(&"hole", { hole = h.to_dict(), index = index, count = 18 })


func _turn(changes := {}) -> TurnInfo:
	var t := TurnInfo.new()
	t.player_id = "p1"
	t.distance_m = 129.8
	t.pin = Vector3(0, 0, -129.8)
	t.stroke = 2
	t.lie = Surface.FAIRWAY
	t.suggested_club = &"7I"
	t.preview = PackedVector3Array([Vector3.ZERO, Vector3(0, 0, -129.8)])
	return t.from_dict(changes)


func _shot(end: Vector3, surface: int, outcome := ShotResult.REST) -> ShotResult:
	var r := ShotResult.new()
	r.points = PackedVector3Array([Vector3.ZERO, end * 0.5 + Vector3.UP * 25.0, end, end])
	r.times = PackedFloat32Array([0.0, 2.5, 5.0, 6.0])
	r.landing = end
	r.landing_t = 5.0
	r.carry_m = end.length()
	r.total_m = end.length()
	r.end = end
	r.end_surface = surface
	r.outcome = outcome
	return r


func _play_shot(t: TurnInfo, shot: ShotResult, strokes := -1, outcome := {}) -> void:
	audio.handle_event(&"turn", t.to_dict())
	audio.handle_event(&"shot", { player_id = t.player_id, club_id = t.setup.club_id, aim_deg = 0.0, swing = SwingResult.new().to_dict(), shot = shot.to_dict() })
	audio.shot_time(1.4)
	audio.shot_time(6.0)
	var result := { strokes = t.stroke if strokes < 0 else strokes, penalty = 0, done = shot.outcome == ShotResult.HOLED }
	result.merge(outcome, true)
	audio.handle_event(&"outcome", result)


func test_every_line_has_its_recordings() -> void:
	var missing := []
	var counted := 0
	for line in VoiceLines.TAKES:
		for i in range(1, VoiceLines.TAKES[line] + 1):
			counted += 1
			if not ResourceLoader.exists("%s%s_%d.ogg" % [Booth.FOLDER, line, i]):
				missing.append("%s_%d" % [line, i])
	check(counted > 900 and missing.is_empty(), "%d recordings, missing: %s" % [counted, missing])
	for id in Clubs.ORDER:
		check(Clubs.is_putter(id) or VoiceLines.TAKES.has(StringName("caddie_club_%s" % id)), "the caddie can name %s" % id)
	for i in range(1, Music.PIECES + 1):
		check(ResourceLoader.exists("%smusic_%d.ogg" % [Music.FOLDER, i]), "music %d" % i)


## The caddie must be able to say every distance that can come up.
func test_every_distance_is_recorded() -> void:
	_start()
	for units: StringName in [&"yards", &"metres"]:
		audio.units = units
		for d in range(30, 5900):
			var line := audio._caddie.length(d / 10.0)
			if not VoiceLines.TAKES.has(StringName("caddie_" + line)):
				check(false, "%s: %.1f m has no recording (%s)" % [units, d / 10.0, line])
		for d in range(10, 450):
			var line := audio._caddie.putt_length(d / 10.0)
			if not VoiceLines.TAKES.has(StringName("caddie_" + line)):
				check(false, "%s: a %.1f m putt has no recording (%s)" % [units, d / 10.0, line])
	check(true, "")


## A line the code asks for but nobody recorded would be a silent mistake.
func test_code_only_uses_recorded_lines() -> void:
	var names := RegEx.create_from_string("&\"([a-z_]+)\"")
	for file: Array in [["caddie_voice", "caddie"], ["commentary", "tv"]]:
		var skip := ["yards", "metres", "normal", "pro", "stroke", ""]
		for m in names.search_all(FileAccess.get_file_as_string("res://audio/%s.gd" % file[0])):
			var line := m.get_string(1)
			check(line in skip or VoiceLines.TAKES.has(StringName("%s_%s" % [file[1], line])), "%s: %s is recorded" % [file[0], line])


func test_caddie_before_a_full_shot() -> void:
	_start()
	_round()
	_listen()
	audio.handle_event(&"turn", _turn({ preview = PackedVector3Array() }).to_dict())
	check(_listen().is_empty(), "waits for the preview")
	audio.handle_event(&"turn", _turn().to_dict())
	check(_listen() == [&"caddie_dist_142", &"caddie_call_7I"], "distance in yards, then the club")
	var aimed := _turn()
	aimed.setup.aim_deg = 5.0
	audio.handle_event(&"turn", aimed.to_dict())
	check(_listen().is_empty(), "aiming doesn't set the caddie off again")
	audio.units = &"metres"
	audio.handle_event(&"turn", _turn({ stroke = 3, lie = Surface.BUNKER }).to_dict())
	check(_listen() == [&"caddie_dist_130", &"caddie_call_7I", &"caddie_lie_bunker"], "metres, then the lie")


func test_caddie_reads_wind_and_hills() -> void:
	_start()
	for c: Array in [[0.0, &"caddie_wind_into"], [180.0, &"caddie_wind_help"], [90.0, &"caddie_wind_right"], [270.0, &"caddie_wind_left"]]:
		_round(&"normal", { wind_ms = 7.0, wind_from_deg = c[0] })
		_listen()
		audio.handle_event(&"turn", _turn().to_dict())
		var got := _listen()
		check(c[1] in got, "wind from %d: %s" % [c[0], got])
	_round(&"normal", { wind_ms = 1.0 })
	_listen()
	audio.handle_event(&"turn", _turn({ elevation_m = 9.0 }).to_dict())
	check(&"caddie_uphill" in _listen(), "uphill")
	_round(&"pro", { wind_ms = 12.0, wind_from_deg = 0.0 })
	_listen()
	audio.handle_event(&"turn", _turn({ elevation_m = 9.0 }).to_dict())
	check(_listen() == [&"caddie_dist_142", &"caddie_call_7I"], "on pro the wind and the hill stay the player's puzzle")


func test_caddie_reads_putts() -> void:
	_start()
	_round()
	_listen()
	var putt := { putting = true, lie = Surface.GREEN, distance_m = 4.0, pin = Vector3(0, 0, -4) }
	var line := func(changes: Dictionary, bend: float) -> Array[StringName]:
		var t := _turn(putt.merged(changes, true))
		t.preview = PackedVector3Array([Vector3.ZERO, Vector3(bend, 0, -4)])
		audio.handle_event(&"turn", t.to_dict())
		return _listen()
	check(line.call({}, 0.0) == [&"caddie_feet_13", &"caddie_straight"], "straight putt")
	check(line.call({ stroke = 3, elevation_m = 0.1 }, 0.3) == [&"caddie_feet_13", &"caddie_putt_up", &"caddie_break_right"], "uphill, to the right")
	check(line.call({ stroke = 4, elevation_m = -0.1 }, -0.3) == [&"caddie_feet_13", &"caddie_putt_down", &"caddie_break_left"], "downhill, to the left")
	check(line.call({ stroke = 5, distance_m = 0.5 }, 0.0) == [&"caddie_short_putt"], "a tap-in")
	_round(&"pro")
	_listen()
	check(line.call({ elevation_m = 0.1 }, 0.3) == [&"caddie_feet_13"], "on pro only the length")


func test_commentary_follows_the_shot() -> void:
	_start()
	audio.set_switches(false, true, true)
	_round()
	_hole(7, 3)
	check(&"tv_hole_7_3" in _listen(), "announces the hole")
	var tee := { stroke = 1, lie = Surface.TEE, par = 4, distance_m = 380.0, pin = Vector3(0, 0, -380) }
	var approach := { distance_m = 140.0, pin = Vector3(0, 0, -140) }
	var putt := { putting = true, lie = Surface.GREEN, distance_m = 4.0, pin = Vector3(0, 0, -4), stroke = 3 }
	var chip := { distance_m = 25.0, pin = Vector3(0, 0, -25), lie = Surface.BUNKER }
	for c: Array in [
		[tee, _shot(Vector3(0, 0, -230), Surface.FAIRWAY), {}, [&"tv_air_drive", &"tv_fairway"]],
		[tee, _shot(Vector3(0, 0, -280), Surface.FAIRWAY), {}, [&"tv_air_drive", &"tv_big_drive"]],
		[tee, _shot(Vector3(0, 0, -40), Surface.FAIRWAY), {}, []],
		[tee, _shot(Vector3(50, 0, -200), Surface.WOODS), {}, [&"tv_air_right", &"tv_trees"]],
		[tee, _shot(Vector3(-50, 0, -200), Surface.ROUGH), {}, [&"tv_air_left", &"tv_rough"]],
		[tee, _shot(Vector3(0, 0, -200), Surface.WATER, ShotResult.WATER), { penalty = 1 }, [&"tv_air_trouble", &"tv_water"]],
		[approach, _shot(Vector3(0, 0, -139), Surface.GREEN), {}, [&"tv_air_flag", &"tv_stiff"]],
		[approach, _shot(Vector3(0, 0, -128), Surface.GREEN), {}, [&"tv_green"]],
		[approach, _shot(Vector3(0, 0, -140), Surface.GREEN, ShotResult.HOLED), {}, [&"tv_air_flag", &"tv_holed_out", &"tv_eagle"]],
		[chip, _shot(Vector3(0, 0, -24), Surface.GREEN), {}, [&"tv_chip_close"]],
		[chip, _shot(Vector3(0, 0, -15), Surface.GREEN), {}, [&"tv_sand_out"]],
		[putt, _shot(Vector3(0, 0, -4.4), Surface.GREEN), { gimme = true, done = true }, [&"tv_gimme"]],
		[putt, _shot(Vector3(0, 0, -4.4), Surface.GREEN), { done = true, picked_up = true }, [&"tv_picked_up"]],
		[putt, _shot(Vector3(0, 0, -4), Surface.GREEN, ShotResult.HOLED), {}, [&"tv_birdie"]],
		[putt, _shot(Vector3(0, 0, -1), Surface.GREEN), {}, [&"tv_putt_short"]],
		[putt, _shot(Vector3(0, 0, -7), Surface.GREEN), {}, [&"tv_putt_past"]],
		[putt, _shot(Vector3(0, 0, -4.4), Surface.GREEN), {}, [&"tv_putt_near"]],
	]:
		_hole(2, 4, 1)
		_listen()
		_play_shot(_turn(c[0]), c[1], -1, c[2])
		var got := _listen()
		check(got == Array(c[3], TYPE_STRING_NAME, &"", null), "expected %s, got %s" % [c[3], got])
	audio.handle_event(&"turn", _turn().to_dict())
	audio.handle_event(&"outcome", { strokes = 3, penalty = 1, done = false })
	check(_listen() == [&"tv_drop"], "a drop")


func test_scores_and_round_over() -> void:
	_start()
	_round()
	_listen()
	audio.handle_event(&"scorecard", { format = &"stroke", rows = [{ to_par = -2 }], leader = "p1", finished = false })
	check(_listen() == [&"tv_to_par_m2"], "two under")
	audio.handle_event(&"scorecard", { format = &"stroke", rows = [{ to_par = -2 }], leader = "p1", finished = false })
	check(_listen().is_empty(), "no news, no words")
	audio.handle_event(&"round_over", { format = &"stroke", rows = [{ to_par = 3 }, { to_par = 5 }], leader = "p1", finished = true })
	check(_listen() == [&"tv_over_winner"], "a winner")


func test_switches_silence_only_their_own() -> void:
	_start()
	var hear := func(caddie: bool, tv: bool, music: bool) -> Dictionary:
		audio.set_switches(caddie, tv, music)
		_round()
		_hole()
		var lines := _listen()
		_play_shot(_turn(), _shot(Vector3(0, 0, -129), Surface.GREEN))
		audio.handle_event(&"turn", _turn({ stroke = 3 }).to_dict())
		lines += _listen()
		for i in 12:
			audio._music._process(0.5)
		return { caddie = lines.any(func(l: StringName) -> bool: return l.begins_with("caddie")), tv = lines.any(func(l: StringName) -> bool: return l.begins_with("tv")), music = audio._music.playing() }
	for c: Array in [[true, true, true], [false, true, true], [true, false, true], [true, true, false], [false, false, false]]:
		var got: Dictionary = hear.call(c[0], c[1], c[2])
		check(got == { caddie = c[0], tv = c[1], music = c[2] }, "switches %s give %s" % [c, got])
	check(audio._voices != null, "sound effects have no part in it")


## Real time: the audio really has to be running.
func test_nobody_talks_over_a_swing() -> void:
	_start()
	_round()
	audio.handle_event(&"turn", _turn().to_dict())
	check(await wait_until(func() -> bool: return audio._booth.talking(), 2.0), "somebody is talking")
	audio.handle_event(&"swing_state", { state = "arming" })
	check(audio._booth.talking(), "the line may finish while the player gets ready")
	audio.handle_event(&"swing_state", { state = "address" })
	check(await wait_until(func() -> bool: return not audio._booth.talking(), 0.6), "quiet at address")
	said.clear()
	audio.handle_event(&"scorecard", { format = &"stroke", rows = [{ to_par = -1 }], leader = "", finished = false })
	audio._booth.say(Booth.TV, [&"par"], 60.0)
	audio.handle_event(&"swing_state", { state = "down" })
	audio._booth.say(Booth.TV, [&"par"], 60.0)
	for i in 20:
		audio._booth._process(0.1)
	check(said.is_empty(), "nobody starts during the swing: %s" % [said])
	audio._process(0.0)
	check(audio._music.swinging, "nor the music")
	audio.handle_event(&"swing_state", { state = "missed" })
	audio._booth._process(0.1)
	check(said.is_empty(), "what was asked for meanwhile is not said late")
	audio._booth.say(Booth.TV, [&"par"], 60.0)
	audio._booth._process(0.1)
	check(said == [&"tv_par"], "and afterwards they may")
	audio.handle_event(&"swing_state", { state = "address" })
	audio._booth._process(Booth.LONGEST_SWING + 1.0)
	audio._process(0.0)
	check(not audio._music.swinging, "a swing nobody finishes doesn't end the music")


## Two lines asked for at once come one after the other.
func test_voices_take_turns() -> void:
	_start()
	var overlaps := [0]
	audio._booth.said.connect(func(_line: StringName) -> void:
		if audio._booth.clock - audio._booth._ends < Booth.GAP:
			overlaps[0] += 1)
	audio._booth.clock = 10.0
	audio._booth.say(Booth.TV, [&"par"], 9.0)
	audio._booth.say(Booth.CADDIE, [&"feet_5"], 9.0)
	check(await wait_until(func() -> bool: return said.size() == 2, 6.0), "both are said: %s" % [said])
	check(overlaps[0] == 0, "with a pause between")


## Three rounds by four players, with every kind of result: the same recording never comes back within
## a few holes, unless it is a fact.
func test_lines_do_not_repeat() -> void:
	_start()
	seed(7)
	var log: Array[Dictionary] = []
	var hole_now := [0]
	audio._booth.said.connect(func(line: StringName) -> void:
		if VoiceLines.TAKES[line] > 1:
			log.append({ file = audio._booth._player.stream.resource_path, hole = hole_now[0] }))
	for i in 54:
		if i % 18 == 0:
			_round(&"normal", { wind_ms = 6.0 }, 4)
		hole_now[0] += 1
		_hole(i % 18 + 1, [3, 4, 5].pick_random(), i % 18)
		_listen()
		for p in ["p1", "p2", "p3", "p4"]:
			for stroke in range(1, 5):
				var putt := stroke > 2
				var d := randf_range(1.0, 12.0) if putt else randf_range(80.0, 400.0)
				var t := _turn({ player_id = p, stroke = stroke, putting = putt, distance_m = d, pin = Vector3(0, 0, -d), lie = Surface.GREEN if putt else Surface.TEE if stroke == 1 else Surface.FAIRWAY, suggested_club = &"DR" if stroke == 1 else &"7I" })
				audio.handle_event(&"turn", t.to_dict())
				_listen()
				_play_shot(t, _shot(Vector3(randf_range(-20, 20), 0, -d * randf_range(0.7, 1.1)), [Surface.FAIRWAY, Surface.GREEN, Surface.ROUGH, Surface.BUNKER].pick_random(), ShotResult.HOLED if stroke == 4 else ShotResult.REST))
				_listen()
	var last := {}
	var worst := 99
	for l in log:
		if last.has(l.file):
			worst = mini(worst, l.hole - last[l.file])
		last[l.file] = l.hole
	check(log.size() > 300, "plenty was said (%d)" % log.size())
	check(worst >= Booth.HOLES_BETWEEN, "closest repeat: %d holes" % worst)


func test_guests_leave_the_show_to_the_host() -> void:
	_start()
	var lobby := func(hosting: bool, you: String) -> void:
		audio.handle_event(&"lobby", { players = [{ id = "p1" }, { id = "p2" }], hosting = hosting, you = you })
	lobby.call(false, "p2")
	_round(&"normal", {}, 2)
	_hole()
	check(_listen().is_empty(), "no commentator on a guest's phone")
	audio.handle_event(&"turn", _turn().to_dict())
	check(_listen().is_empty(), "the caddie doesn't advise someone else")
	audio.handle_event(&"turn", _turn({ player_id = "p2" }).to_dict())
	check(&"caddie_dist_142" in _listen(), "but does advise the phone's own player")
	check(not audio._music.on, "music is the host's")
	lobby.call(true, "p1")
	_hole(2, 4, 1)
	check(&"tv_hole_2_4" in _listen(), "the host hears the commentator")
	audio.handle_event(&"lobby", { players = [], hosting = false, you = "" })
	check(audio._music.on, "and after leaving, everyone has their own again")


func test_practice_and_contests() -> void:
	_start()
	var play := func(mode: StringName) -> Array[StringName]:
		var c := RoundConfig.new()
		c.mode = mode
		audio.handle_event(&"round", { weather = WeatherState.new().to_dict(), players = [_player("p1").to_dict()], config = c.to_dict() })
		_hole()
		_play_shot(_turn(), _shot(Vector3(0, 0, -129), Surface.GREEN))
		return _listen()
	check(play.call(&"range").is_empty() and play.call(&"green").is_empty(), "peace and quiet for practice")
	var contest: Array[StringName] = play.call(&"closest")
	check(&"tv_stiff" in contest and not contest.any(func(l: StringName) -> bool: return l.begins_with("tv_hole") or l.begins_with("tv_welcome")), "a contest gets the shot, not the round: %s" % [contest])
	check(&"tv_welcome" in play.call(&"daily"), "the daily challenge is a round")
	# The last try, and a scramble hole a team-mate has finished, are done but nobody picked up.
	_round()
	_hole()
	_play_shot(_turn(), _shot(Vector3(0, 0, -129), Surface.GREEN), -1, { done = true })
	check(&"tv_stiff" in _listen(), "done is not picked up")
	_play_shot(_turn(), _shot(Vector3(0, 0, -129), Surface.GREEN), -1, { done = true, picked_up = true })
	check(&"tv_picked_up" in _listen(), "picked up is")


func test_no_advice_for_computer_golfers() -> void:
	_start()
	var bot := _player("p1")
	bot.rival = &"tour"
	audio.handle_event(&"round", { weather = WeatherState.new().to_dict(), players = [bot.to_dict()] })
	_listen()
	audio.handle_event(&"turn", _turn().to_dict())
	check(_listen().is_empty(), "computer golfers know what they're doing")


func test_music_makes_room() -> void:
	_start()
	audio._music.level = Music.MENU
	audio._music.under_voice = true
	for i in 10:
		audio._music._process(0.1)
	check_near(audio._music.level, Music.MENU * Music.UNDER_VOICE, 0.01, "softer under a voice")
	_round()
	audio.handle_event(&"turn", _turn().to_dict())
	check(audio._music.place == Music.COURSE, "low on the course")
	audio.handle_event(&"menu", {})
	check(audio._music.place == Music.MENU, "full in the menu")


func test_nobody_comments_on_a_shot_that_was_taken_back() -> void:
	_start()
	_round()
	_hole()
	audio.handle_event(&"turn", _turn().to_dict())
	_listen()
	audio.handle_event(&"outcome", { player_id = "p1", strokes = 0, penalty = 0, done = false, mulligan = true })
	var lines := _listen()
	check(lines.is_empty(), "said %s" % [lines])
