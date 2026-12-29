extends RefCounted
## The swing coach's screens for UiGallery.


static func scenes(g: UiGallery) -> Dictionary:
	return {
		"coach_new": func() -> void: coach(g, 0),
		"coach_advice": func() -> void: coach(g, 12),
		"coach_distances": func() -> void: coach(g, 12, &"distances"),
		"coach_replay": func() -> void: coach(g, 12, &"replay"),
		"coach_replay_behind": func() -> void:
			coach(g, 12, &"replay")
			g.press("Behind"),
		"coach_replay_woman": func() -> void: coach(g, 12, &"replay", _designed()),
	}


static func _designed() -> GolferLook:
	var look := GolferLook.new()
	look.chosen = true
	look.body = &"b"
	look.skin = &"c"
	look.hair = &"ponytail"
	look.hair_color = Golfer.BLACK
	look.headwear = &"none"
	look.shirt = &"stripe"
	look.legs = &"shorts"
	look.legs_color = Golfer.NAVY
	return look


## The coach's screen after `count` swings with each club. The last one and the best are made with the
## real swing detector.
static func coach(g: UiGallery, count: int, tab: StringName = &"advice", look := Golfer.stock(0)) -> void:
	var brain := SwingCoach.new()
	brain.book = SwingBook.new()
	var alex := PlayerInfo.new()
	alex.name = "Alex"
	alex.color = Color("e5533d")
	alex.look = look
	var sam := PlayerInfo.new()
	sam.name = "Sam"
	var settings := GameSettings.new()
	settings.profile.calibrated = true
	brain.watch(SwingDetector.new(), settings)
	var set_up := SwingCoach.calibration_id(settings.profile)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for club in Clubs.ORDER:
		var usual := SwingRecord.new()
		usual.club = club
		var full := SwingResult.new()
		full.power = 0.95
		if count > 0 and not Clubs.is_putter(club):
			usual.measure(full, alex)
		for i in count:
			var s := SwingRecord.new()
			s.club = club
			s.kind = SwingRecord.kind_of(club, 1.0)
			s.calibration = set_up
			s.power = rng.randfn(1.0, 0.03)
			s.face_deg = rng.randfn(1.0, 0.8) if s.kind == &"putt" else rng.randfn(8.0, 2.0)
			s.path_deg = rng.randfn(-1.0, 2.0)
			s.tempo = 2.1
			s.carry_m = usual.carry_m * s.power
			s.total_m = usual.total_m * s.power
			brain.book.add(alex, s, null)
	if count > 0:
		for swing: Array in [[1.0, 0.5, 2.7], [9.0, -6.0, 2.2]]:
			var m := SwingMaker.new()
			m.face_deg = swing[0]
			m.path_deg = swing[1]
			m.back = swing[2]
			var made := swing_path(m)
			var t := TurnInfo.new()
			t.setup.club_id = &"DR"
			var record := SwingRecord.from_swing(made[0], t, alex, set_up)
			record.measure(made[0], alex)
			brain.book.add(alex, record, made[1])
		brain.book.add(sam, SwingRecord.new(), null)
	g.ui.open(CoachScreen.new())
	g.ui.handle_event(&"coach", brain.describe("Alex"))
	brain.free()
	var screen: CoachScreen = g.ui.top()
	screen._show_tab(tab)
	for view: ReplayView in screen.find_children("*", "ReplayView", true, false):
		view.replay.playing = false
		view.replay.jump(-0.12)


## A made-up swing through the real detector: [SwingResult, SwingPath].
static func swing_path(m: SwingMaker, putting := false, left_handed := false) -> Array:
	var d := SwingDetector.new()
	d.putting = putting
	d.profile.left_handed = left_handed
	var out := []
	d.swung.connect(func(r: SwingResult) -> void: out.append(r))
	d.arm()
	var samples := m.samples()
	var last_t := 0.0
	var last_gyro := Vector3.ZERO
	for i in range(0, samples.size(), SwingDetector.STRIDE):
		var gyro := Vector3(samples[i + 1], samples[i + 2], samples[i + 3])
		if d.armed:
			d.feed(samples.slice(i, i + SwingDetector.STRIDE))
		elif d.last_track:
			d.last_track.step(samples[i], (samples[i] - last_t) / 1000.0, (gyro + last_gyro) * 0.5)
		last_t = samples[i]
		last_gyro = gyro
	return [out[0], SwingPath.from_track(d.last_track)]
