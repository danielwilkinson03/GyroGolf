extends TestCase
## Made-up swing histories with a known fault, club averages, and what is saved.

const PIECE := "test_swings"
const FILE := Store.FOLDER + PIECE + ".dat"
const GALLERY := preload("res://tests/gallery_coach.gd")

var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.seed = 5


## `count` ordinary full swings with a little natural scatter, changed by `spoil`.
func _history(count: int, spoil := Callable(), putts := false) -> Array[SwingRecord]:
	var out: Array[SwingRecord] = []
	for i in count:
		var s := SwingRecord.new()
		s.club = &"PT" if putts else &"7I"
		s.kind = &"putt" if putts else &"iron"
		s.calibration = 1
		s.target = 0.7 if putts else 1.0
		s.power = s.target * _rng.randfn(1.0, 0.04)
		s.face_deg = _rng.randfn(0.0, 0.6 if putts else 2.0)
		s.path_deg = _rng.randfn(0.0, 2.5)
		s.tempo = _rng.randfn(2.0, 0.15)
		s.strike = clampf(_rng.randfn(0.9, 0.05), 0.0, 1.0)
		if spoil.is_valid():
			spoil.call(s)
		out.append(s)
	return out


func _title(spoil: Callable, putts := false, left_handed := false) -> String:
	return SwingAdvice.look(_history(12, spoil, putts), putts, left_handed, 1).title


func test_known_faults_get_their_advice() -> void:
	var faults := {
		"Your club face is open": func(s: SwingRecord) -> void: s.face_deg += 9.0; s.path_deg += 6.0,
		"Your club face is closed": func(s: SwingRecord) -> void: s.face_deg -= 9.0; s.path_deg -= 6.0,
		"You swing across the ball": func(s: SwingRecord) -> void: s.path_deg -= 14.0; s.face_deg -= 4.0,
		"You swing too far out to the right": func(s: SwingRecord) -> void: s.path_deg += 14.0; s.face_deg += 4.0,
		"You slice the ball": func(s: SwingRecord) -> void: s.face_deg += 5.0; s.path_deg -= 7.0,
		"You hook the ball": func(s: SwingRecord) -> void: s.face_deg -= 5.0; s.path_deg += 7.0,
		"You rush your backswing": func(s: SwingRecord) -> void: s.tempo -= 0.9,
		"Your backswing is very slow": func(s: SwingRecord) -> void: s.tempo += 2.2,
		"You miss the middle of the club": func(s: SwingRecord) -> void: s.strike -= 0.45,
		"Your power changes a lot": func(s: SwingRecord) -> void: s.power *= [0.75, 1.15][_rng.randi() % 2],
	}
	for title: String in faults:
		for i in 20:
			var got := _title(faults[title])
			check(got == title, "wanted '%s', got '%s'" % [title, got])
	var putts := {
		"Your putter face is open": func(s: SwingRecord) -> void: s.face_deg += 3.5,
		"Your putter face is closed": func(s: SwingRecord) -> void: s.face_deg -= 3.5,
		"You leave putts short": func(s: SwingRecord) -> void: s.power *= 0.8,
		"You hit putts too hard": func(s: SwingRecord) -> void: s.power *= 1.25,
	}
	for title: String in putts:
		for i in 20:
			var got := _title(putts[title], true)
			check(got == title, "wanted '%s', got '%s'" % [title, got])


func test_left_handers_hear_their_own_side() -> void:
	var open := func(s: SwingRecord) -> void: s.face_deg += 9.0; s.path_deg += 6.0
	check("to the left" in SwingAdvice.look(_history(12, open), false, true, 1).seen, "an open face starts left for a left-hander")
	check("to the right" in SwingAdvice.look(_history(12, open), false, false, 1).seen, "and right for a right-hander")


func test_no_advice_without_a_pattern() -> void:
	var open := func(s: SwingRecord) -> void: s.face_deg += 12.0
	for count in SwingAdvice.MIN_SWINGS:
		var a := SwingAdvice.look(_history(count, open), false, false, 1)
		check(a.state == &"too_few" and a.tip == "" and a.needed == SwingAdvice.MIN_SWINGS - count, "%d swings give no advice" % count)
	check(SwingAdvice.look([] as Array[SwingRecord], true, false, 1).state == &"too_few", "no putts, no advice")
	for i in 40:
		check(SwingAdvice.look(_history(12), false, false, 1).state == &"steady", "ordinary swings show no fault")
		check(SwingAdvice.look(_history(12, Callable(), true), true, false, 1).state == &"steady", "ordinary putts show no fault")
	# Three wild ones out of twelve are not a habit.
	var some := _history(9)
	some.append_array(_history(3, func(s: SwingRecord) -> void: s.face_deg += 25.0))
	check(SwingAdvice.look(some, false, false, 1).state == &"steady", "a few wild swings are not a habit")


func test_a_new_set_up_starts_afresh() -> void:
	var swings := _history(12, func(s: SwingRecord) -> void: s.face_deg += 10.0)
	swings.append_array(_history(2, func(s: SwingRecord) -> void: s.calibration = 2))
	check(SwingAdvice.look(swings, false, false, 2).state == &"too_few", "swings from the old set-up don't count")
	check(SwingAdvice.look(swings, false, false, 0).state == &"set_up", "without a set-up, that comes first")


func _player(level := &"amateur", name := "Alex") -> PlayerInfo:
	var p := PlayerInfo.new()
	p.name = name
	p.level = level
	return p


func _measured(club: StringName, swing: SwingResult, player: PlayerInfo) -> SwingRecord:
	var t := TurnInfo.new()
	t.setup.club_id = club
	var r := SwingRecord.from_swing(swing, t, player, 1)
	r.measure(swing, player)
	return r


func test_distances_match_the_simulated_average() -> void:
	var book := SwingBook.new()
	var player := _player()
	for club: StringName in [&"DR", &"7I", &"PW"]:
		var sum := 0.0
		for i in 12:
			var s := SwingResult.new()
			s.power = _rng.randfn(0.92, 0.04)
			s.face_deg = _rng.randfn(0.0, 3.0)
			s.strike = 0.9
			# The real course physics, on an open field, is the answer to compare with.
			var setup := ShotSetup.new()
			setup.club_id = club
			var l := BallPhysics.launch(s, setup, Surface.TEE if club == &"DR" else Surface.FAIRWAY, player)
			sum += BallPhysics.simulate(SwingRecord._level_fairway(), Vector3(0, 0, 900), l, 0.0, SwingRecord._calm_day(), Vector3.INF, 0, true).carry_m
			book.add(_player(), _measured(club, s, player), null)
		var found: Array = book.distances("Alex", &"amateur", 1).filter(func(d: Dictionary) -> bool: return d.club == club)
		check(found.size() == 1 and found[0].count == 12, "%s is listed" % club)
		check_near(found[0].carry_m, sum / 12.0, 0.5, "%s average carry" % club)
		check(found[0].shortest_m < found[0].carry_m and found[0].longest_m > found[0].carry_m, "%s range" % club)
	check(book.distances("Alex", &"pro", 1).is_empty(), "another level has its own distances")
	check(book.distances("Sam", &"amateur", 1).is_empty(), "so does another person")
	# Book distances sanity: the full carry of a perfect swing is what the pace is measured against.
	var power := book.club_power("Alex", &"amateur", 1)
	check(power.size() == Clubs.ORDER.size() - 1 and not power.has(&"PT"), "every club but the putter has a strength")
	check(power[&"7I"] > 0.85 and power[&"7I"] < 0.95, "7 iron strength %.2f" % power[&"7I"])
	check(power[&"8I"] > 0.85 and power[&"8I"] < 0.95, "an unused club gets the usual strength")


func test_only_real_full_swings_count_for_distance() -> void:
	var t := TurnInfo.new()
	t.setup.club_id = &"9I"
	t.target_power = 0.6
	var s := SwingResult.new()
	s.power = 0.6
	check(not SwingRecord.from_swing(s, t, _player(), 1).is_full(), "a planned part swing")
	t.target_power = 1.0
	s.power = 0.3
	check(not SwingRecord.from_swing(s, t, _player(), 1).is_full(), "a dab at the ball")
	check(SwingRecord.kind_of(&"3W", 1.0) == &"wood" and SwingRecord.kind_of(&"PW", 1.0) == &"iron" and SwingRecord.kind_of(&"4H", 1.0) == &"iron", "kinds of club")
	var book := SwingBook.new()
	for i in SwingBook.ENOUGH - 1:
		book.add(_player(), _history(1)[0], null)
	check(book.club_power("Alex", &"amateur", 1).is_empty(), "the caddie waits for enough swings")


## A swing through the real detector, delivered in batches, with the coach listening like App does.
func _swing_with(coach: SwingCoach, detector: SwingDetector, m: SwingMaker) -> void:
	var samples := m.samples()
	detector.arm()
	for i in range(0, samples.size(), SwingDetector.STRIDE * 7):
		var batch := samples.slice(i, i + SwingDetector.STRIDE * 7)
		coach.feed(batch)
		if detector.armed:
			detector.feed(batch)


func _coach(detector: SwingDetector) -> SwingCoach:
	var coach := SwingCoach.new()
	coach.book = SwingBook.new()
	coach.save_name = PIECE
	add_child(coach)
	coach.watch(detector, GameSettings.new())
	coach.local_ids = ["p1"]
	var guest := _player()
	guest.id = "p1"
	coach.handle_event(&"round", { players = [guest.to_dict()] })
	return coach


func test_a_whole_swing_is_remembered_and_saved() -> void:
	DirAccess.remove_absolute(FILE)
	for left in [false, true]:
		var detector := SwingDetector.new()
		detector.profile.left_handed = left
		detector.profile.lift_bias_deg = 0.0
		detector.profile.calibrated = true
		var coach := _coach(detector)
		var results: Array[SwingResult] = []
		var done := [0]
		coach.motion_done.connect(func() -> void: done[0] += 1)
		detector.swung.connect(func(r: SwingResult) -> void:
			check(coach.wants_motion(), "the sensors stay on for the follow-through")
			results.append(r))
		var turn := TurnInfo.new()
		turn.player_id = "p1"
		turn.setup.club_id = &"7I"
		coach.handle_event(&"turn", turn.to_dict())
		var m := SwingMaker.new()
		m.left_handed = left
		m.face_deg = 4.0
		_swing_with(coach, detector, m)
		check(results.size() == 1, "one swing")
		check(done[0] == 1 and not coach.wants_motion(), "the sensors may rest afterwards")
		coach.handle_event(&"shot", { player_id = "p1", swing = results[0].to_dict() })
		check(await wait_until(func() -> bool: return FileAccess.file_exists(FILE) and not coach._saving, 10.0), "saved")
		var book := SwingBook.open(PIECE)
		check(book.swings("alex").size() == 1, "read back")
		var path: SwingPath = book.people["alex"].last.path
		check(path.usable() and path.times[-1] > 0.6 and path.times[0] < -1.0, "the path covers the whole swing: %.2f to %.2f" % [path.times[0], path.times[-1]])
		var start := path.shafts[0]
		check(start.y < -0.6 and start.x > 0.4 and absf(start.z) < 0.1, "at address the club points down and away: %s" % start)
		var top := path.shafts[roundi(path.at(path.top_t))]
		check(top.y > 0.3, "at the top it points up: %s" % top)
		var early := path.shafts[roundi(path.at(-0.05))]
		var late := path.shafts[roundi(path.at(0.05))]
		check(early.z > late.z, "it comes through toward the target")
		var face := path.faces[roundi(path.at(0.0))]
		check_near(rad_to_deg(atan2(face.x, -face.z)), 4.0, 5.0, "the face at impact")
		coach.queue_free()
		DirAccess.remove_absolute(FILE)


func test_what_does_not_count() -> void:
	var detector := SwingDetector.new()
	var coach := _coach(detector)
	coach.handle_event(&"turn", TurnInfo.new().to_dict())
	var shot := { player_id = "p1", swing = {} }
	detector.swung.connect(func(r: SwingResult) -> void: shot.swing = r.to_dict())
	coach.handle_event(&"shot", shot)
	_swing_with(coach, detector, SwingMaker.new())
	coach.handle_event(&"practice", shot)
	coach.handle_event(&"shot", shot)
	_swing_with(coach, detector, SwingMaker.new())
	coach.handle_event(&"shot", { player_id = "p2", swing = shot.swing })
	_swing_with(coach, detector, SwingMaker.new())
	coach.handle_event(&"shot", { player_id = "p1", swing = SwingResult.new().to_dict() })
	for i in 30:
		await tree.process_frame
	check(coach.book.people.is_empty(), "no swing, a practice swing, someone else's shot and a test swing are not remembered")
	_swing_with(coach, detector, SwingMaker.new())
	coach.handle_event(&"shot", shot)
	check(await wait_until(func() -> bool: return not coach.book.people.is_empty(), 10.0), "but the next real one is")
	await wait_until(func() -> bool: return not coach._saving, 10.0)
	coach.queue_free()
	DirAccess.remove_absolute(FILE)


func _path() -> SwingPath:
	var p := SwingPath.new()
	for i in 100:
		var a := i * 0.02
		p.times.append(-1.0 + i * 0.015)
		p.shafts.append(Vector3(cos(a), -sin(a), 0))
		p.faces.append(Vector3.FORWARD)
	p.top_t = -0.3
	return p


func test_putts_on_the_old_scale_are_left_out() -> void:
	var book := SwingBook.new()
	var player := PlayerInfo.new()
	player.name = "Alex"
	book.add(player, _history(1)[0], _path())
	book.add(player, _history(1, Callable(), true)[0], _path())
	var saved := book.to_dict()
	var now: Dictionary = SwingBook.from_dict(saved).people["alex"]
	check(now.swings.size() == 2 and now.last and now.best.has(&"putt"), "today's putts are kept")
	saved.version = 1
	var old: Dictionary = SwingBook.from_dict(saved).people["alex"]
	check(old.swings.size() == 1 and old.last == null and not old.best.has(&"putt") and old.best.has(&"iron"), "old putts go, full swings stay")


func test_the_best_swing_is_kept() -> void:
	var book := SwingBook.new()
	var good := _history(1, func(s: SwingRecord) -> void: s.face_deg = 0.5; s.path_deg = 0.0; s.power = 1.0; s.strike = 1.0)[0]
	var bad := _history(1, func(s: SwingRecord) -> void: s.face_deg = 11.0)[0]
	var putt := _history(1, Callable(), true)[0]
	for s: SwingRecord in [bad, good, bad, putt, bad]:
		book.add(_player(), s, _path())
	var person: Dictionary = book.people["alex"]
	check(person.best[&"iron"].swing == good and person.last.swing == bad, "best and last")
	check(person.best[&"putt"].swing == putt, "putts have their own best")
	for i in 60:
		book.add(_player(), bad, null)
	check(book.swings("Alex").size() == SwingBook.PER_CLUB + 1, "old swings make room")
	check(person.best[&"iron"].swing == good, "but the best stays")
	for i in 30:
		book.add(_player(&"amateur", "Friend %d" % i), bad, null)
	check(book.people.size() == SwingBook.MAX_PEOPLE, "and so do people long gone")


func test_damaged_files_are_survived() -> void:
	var book := SwingBook.new()
	book.add(_player(), _history(1)[0], _path())
	var good := book.to_dict()
	check(SwingBook.from_dict(good).to_dict() == good, "a good file reads back the same")
	DirAccess.make_dir_recursive_absolute(Store.FOLDER)
	var f := FileAccess.open(FILE, FileAccess.WRITE)
	f.store_buffer(PackedByteArray([1, 2, 3, 4, 5, 6, 7, 8, 9]))
	f.close()
	check(SwingBook.open(PIECE).people.is_empty(), "rubbish opens as an empty book")
	DirAccess.remove_absolute(FILE)
	check(SwingBook.open(PIECE).people.is_empty(), "so does no file")
	for broken: Variant in [{}, { people = 3 }, { people = { a = 1, b = { name = 5 }, c = { name = "C", swings = [1, {}, { power = NAN }, { club = &"XX" }], last = 7, best = { iron = { swing = {}, path = {} } } } } }]:
		var read := SwingBook.from_dict(broken)
		for p: Dictionary in read.people.values():
			check(p.last == null and p.best.is_empty() and p.swings.size() <= 1, "broken parts are left out")
	var bent := good.duplicate(true)
	bent.people["alex"].last.path.shafts = PackedVector3Array([Vector3(NAN, 0, 0)])
	check(SwingBook.from_dict(bent).people["alex"].last == null, "a broken path is left out")
	check(SwingBook.from_dict({ version = 99, people = good.people, extra = true }).people.size() == 1, "a newer file still opens")


## The replay's club must meet the ball, and move without jumps, for short and long swings alike.
func test_replay_meets_the_ball_smoothly() -> void:
	for kind: Array in [[&"DR", 3.0, 24.0], [&"7I", 1.6, 16.0], [&"SW", 1.0, 9.0], [&"PT", 0.5, 2.5]]:
		for way: Array in [[false, &"a"], [true, &"a"], [false, &"b"], [true, &"b"]]:
			var left: bool = way[0]
			var m := SwingMaker.new()
			m.back = kind[1]
			m.speed = kind[2]
			m.follow = minf(1.5, kind[1])
			m.left_handed = left
			var made := GALLERY.swing_path(m, kind[0] == &"PT", left)
			var path: SwingPath = made[1]
			var record := SwingRecord.new()
			record.club = kind[0]
			record.kind = SwingRecord.kind_of(kind[0], 0.5 if kind[0] == &"SW" else 1.0)
			var replay := SwingReplay.new()
			add_child(replay)
			replay.playing = false
			var look := GolferLook.new()
			look.body = way[1]
			replay.dress(look, Color.RED)
			replay.show_swings(record, path, path, left)
			var heads := replay._swings[0].heads
			var impact := heads[roundi(path.at(0.0))]
			check(impact.length() < 0.16, "%s: the club is at the ball at impact: %s" % [kind[0], impact])
			var fastest := 0.0
			for i in range(1, heads.size()):
				fastest = maxf(fastest, heads[i].distance_to(heads[i - 1]) / (path.times[i] - path.times[i - 1]))
			# Hands and club together; a jump of the hands would be many times faster.
			check(fastest < kind[2] * 2.2, "%s: no jumps: %.1f m/s" % [kind[0], fastest])
			replay.jump(0.0)
			replay.queue_free()


func test_setting_up_again_starts_afresh() -> void:
	var book := SwingBook.new()
	var old := _history(1, func(s: SwingRecord) -> void: s.face_deg = 0.0; s.path_deg = 0.0; s.strike = 1.0; s.power = 1.0; s.pace = 0.6)[0]
	var fresh := _history(1, func(s: SwingRecord) -> void: s.calibration = 2; s.face_deg = 6.0)[0]
	for i in 6:
		book.add(_player(), old, _path())
	book.add(_player(), fresh, _path())
	check(book.people["alex"].best[&"iron"].swing == fresh, "the best swing is one from the new set-up")
	check(book.distances("Alex", &"amateur", 2)[0].count == 1, "so are the distances")
	check(book.club_power("Alex", &"amateur", 2).is_empty(), "and the caddie waits again")


func test_everyone_gets_their_own_report() -> void:
	var coach := SwingCoach.new()
	coach.book = SwingBook.new()
	var settings := GameSettings.new()
	settings.profile.calibrated = true
	coach.watch(SwingDetector.new(), settings)
	var id := SwingCoach.calibration_id(settings.profile)
	var junior := _player(&"junior", "Kim")
	junior.left_handed = true
	for s in _history(12, func(s: SwingRecord) -> void: s.face_deg += 9.0; s.path_deg += 6.0; s.level = &"junior"; s.calibration = id):
		coach.book.add(junior, s, _path())
	var kim := coach.describe("kim")
	check(kim.left_handed and kim.clubs.size() == 1 and "to the left" in kim.full.seen, "with their own hand and level")
	var sam := coach.describe("Sam")
	check(sam.name == "Sam" and sam.last.is_empty() and sam.clubs.is_empty() and sam.full.state == &"too_few", "nobody sees another player's swings as their own")
	coach.fill(junior)
	check(junior.club_power.size() == Clubs.ORDER.size() - 1, "and the caddie hears about them")
	settings.profile = SwingProfile.new()
	check(coach.describe("Kim").full.state == &"set_up", "without a set-up, that comes first")
	var read := SwingBook.from_dict(coach.book.to_dict())
	check(read.people["kim"].left_handed and read.people["kim"].level == &"junior", "hand and level are saved")
	coach.free()


func test_the_replay_shows_the_players_own_golfer() -> void:
	var detector := SwingDetector.new()
	var coach := _coach(detector)
	var friend := _player(&"amateur", "Sam")
	friend.id = "p2"
	var designer := _player(&"amateur", "Kim")
	designer.id = "p3"
	designer.color = Color.BLUE
	designer.look.chosen = true
	designer.look.body = &"b"
	coach.local_ids = ["p1", "p2", "p3"]
	var first := _player()
	first.id = "p1"
	coach.handle_event(&"round", { players = [first.to_dict(), friend.to_dict(), designer.to_dict()] })
	for p: PlayerInfo in coach._players.values():
		coach.book.add(p, _history(1)[0], _path())
	coach.book = SwingBook.from_dict(coach.book.to_dict())
	check(coach.describe("Sam").look == Golfer.stock(1).to_dict(), "without a design, the one they wore on the course")
	var kim := coach.describe("Kim")
	check(kim.look.body == &"b" and kim.color == Color.BLUE, "their own design, also after a restart")
	designer.look.hair = &"bob"
	designer.color = Color.GREEN
	coach.handle_event(&"round", { players = [designer.to_dict()] })
	kim = coach.describe("Kim")
	check(kim.look.hair == &"bob" and kim.color == Color.GREEN, "a new design shows before the next swing")
	coach._settings.player.name = "Kim"
	coach._settings.player.color = Color.RED
	kim = coach.describe("Kim")
	check(kim.look.hair == &"bob" and kim.color == Color.RED, "the owner's newest ball colour, without a design too")
	coach._settings.player.look.chosen = true
	coach._settings.player.look.hair = &"bun"
	check(coach.describe("Kim").look.hair == &"bun", "the owner's newest design")
	var bent := coach.book.to_dict()
	bent.people["kim"].look = { body = 5, hair = "x", shirt_color = "red" }
	bent.people["sam"].erase("look")
	bent.people["alex"].color = Color(NAN, INF, -5.0, 0.0)
	bent.people["alex"].look.hair_color = Color(7.0, -1.0, 0.5, 0.0)
	bent.people["sam"].color = 3
	var read := SwingBook.from_dict(bent)
	check(read.people.size() == 3 and read.people["sam"].color == Color.WHITE, "older and damaged looks are replaced")
	check(read.people["alex"].color == Color.WHITE and read.people["alex"].look.hair_color == Color(1.0, 0.0, 0.5), "so are impossible colours")
	coach.free()


func test_pro_putts_are_not_judged_on_pace() -> void:
	var pro := _player(&"pro")
	pro.difficulty = &"pro"
	var turn := TurnInfo.new()
	turn.setup.club_id = &"PT"
	turn.target_power = 0.7
	var swings: Array[SwingRecord] = []
	for i in 12:
		var s := SwingResult.new()
		s.power = 0.9
		swings.append(SwingRecord.from_swing(s, turn, pro, 1))
	check(SwingAdvice.look(swings, true, false, 1).state == &"steady", "uphill putts are allowed to be firm")


## A player whose full swings come up short needs more club, and must get there with it.
func test_the_caddie_knows_your_distances() -> void:
	var course := DemoCourse.build()
	var hole := course.holes[0]
	var weather := SwingRecord._calm_day()
	var book_player := _player()
	var short := _player()
	for club in Clubs.ORDER:
		if not Clubs.is_putter(club):
			short.club_power[club] = 0.85
	var longer := 0
	for back: float in [75.0, 90.0, 105.0, 120.0]:
		var way := (hole.tees[0] - hole.pin).normalized() * back
		var ball := course.ground(hole.pin.x + way.x, hole.pin.y + way.y)
		var usual := Caddie.suggest(course, hole, ball, Surface.FAIRWAY, weather, book_player)
		var mine := Caddie.suggest(course, hole, ball, Surface.FAIRWAY, weather, short)
		check(Clubs.ORDER.find(mine.club_id) <= Clubs.ORDER.find(usual.club_id), "never a shorter club")
		longer += int(mine.club_id != usual.club_id)
		var full := ShotSetup.new()
		full.club_id = &"7I"
		full.aim_deg = Heading.between(ball, course.pin_position(hole))
		var swing := SwingResult.new()
		swing.power = 0.85
		var real := BallPhysics.simulate(course, ball, BallPhysics.launch(swing, full, Surface.FAIRWAY, short), full.aim_deg, weather, Vector3.INF, 0, true)
		var told := Caddie.predict(course, hole, ball, Surface.FAIRWAY, full, weather, short)
		check_near(told.carry_m, real.carry_m, 1.0, "the aim line shows your own carry")
	check(longer >= 3, "a longer club for a shorter hitter: %d of 4" % longer)
	# The strength asked for must be the one that gets there, or part swings fly over the green.
	var ball := course.ground(hole.pin.x, hole.pin.y + 70.0)
	var setup := ShotSetup.new()
	setup.club_id = &"9I"
	setup.aim_deg = Heading.between(ball, course.pin_position(hole))
	var a := Caddie.predict(course, hole, ball, Surface.FAIRWAY, setup, weather, short)
	var b := Caddie.predict(course, hole, ball, Surface.FAIRWAY, setup, weather, book_player)
	check(a.target_power < 0.85, "within reach: %.2f" % a.target_power)
	check_near(a.target_power, b.target_power, 0.01, "a part swing needs the same strength from everyone")
	setup.club_id = &"LW"
	check(Caddie.predict(course, hole, ball, Surface.FAIRWAY, setup, weather, short).target_power == 1.0, "out of reach is a full swing")


func test_names_the_game_gave_are_not_people() -> void:
	var book := SwingBook.new()
	for name: String in ["Player 2", "Player", "Alex"]:
		book.add(_player(&"amateur", name), _history(1)[0], _path())
	check(book.snapshot().people.keys() == ["player", "alex"], "guests aren't saved: %s" % [book.snapshot().people.keys()])
	book.forget_guests()
	check(book.people.size() == 2, "and are gone by the next round")
	var coach := SwingCoach.new()
	coach.book = book
	coach.local_ids = ["p1", "p2"]
	var one := _player()
	one.id = "p1"
	var two := _player()
	two.id = "p2"
	coach.handle_event(&"round", { players = [one.to_dict(), two.to_dict()] })
	check(coach._players.keys() == ["p1"], "two people with one name don't share a history")
	coach.free()


func test_chips_do_not_push_out_full_swings() -> void:
	var book := SwingBook.new()
	var chip := _history(1)[0]
	chip.target = 0.4
	for s in _history(10):
		book.add(_player(), s, null)
	for i in 50:
		book.add(_player(), chip, null)
	check(book.distances("Alex", &"amateur", 1)[0].count == 10, "the distances stay")
	check(book.swings("Alex").size() == 10 + SwingBook.PER_CLUB, "and old chips make room")
	var asked := _history(1)[0]
	asked.target = 0.91
	asked.power = 0.91
	check(not asked.is_full(), "hitting an asked-for 91% is not a weak full swing")


## The real app: a measured swing on the first tee, then the coach from the pause menu.
func test_real_app() -> void:
	DirAccess.remove_absolute(App.ROUND_PATH)
	var app: App = load("res://app/app.tscn").instantiate()
	app.coach.save_name = PIECE
	app.coach.book = SwingBook.new()
	add_child(app)
	app.settings.profile.lift_bias_deg = 0.0
	var config := RoundConfig.new()
	config.course_id = "demo"
	config.weather = &"calm"
	app._on_command(&"start_round", { config = config.to_dict(), players = [] })
	check(await wait_until(func() -> bool: return app.ui.page() is PlayScreen, 60.0), "reached the hole")
	app._on_command(&"skip", {})
	var play: PlayScreen = app.ui.page()
	check(await wait_until(func() -> bool: return play.mode == PlayScreen.Mode.AIM and not play.turn.preview.is_empty(), 60.0), "reached the tee")
	app._on_command(&"arm", { practice = false, putting = false })
	var samples := SwingMaker.new().samples()
	for i in range(0, samples.size(), SwingDetector.STRIDE * 5):
		Platform.motion.emit(samples.slice(i, i + SwingDetector.STRIDE * 5))
	check(await wait_until(func() -> bool: return not app.coach.book.people.is_empty(), 10.0), "the coach remembers the swing")
	check(await wait_until(func() -> bool: return play.mode == PlayScreen.Mode.FLIGHT, 10.0), "and the ball flies")
	app._tell(&"back", {})
	app.ui.open(CoachScreen.new())
	var screen: CoachScreen = app.ui.top()
	check(not screen._report.is_empty() and not screen._report.last.is_empty(), "the coach's screen gets its report")
	screen._show_tab(&"replay")
	check(screen.find_children("*", "SubViewportContainer", true, false).size() == 1, "with the swing in 3D")
	await wait_until(func() -> bool: return not app.coach._saving, 10.0)
	app.queue_free()
	await tree.process_frame
	DirAccess.remove_absolute(FILE)
	DirAccess.remove_absolute(App.ROUND_PATH)
