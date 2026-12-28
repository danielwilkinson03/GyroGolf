extends TestCase
## Made-up swings with a known answer. The real recordings are in test_swing_recordings.gd.

var _log: Array[String] = []
var _swings: Array[SwingResult] = []


## Plays samples to a fresh detector, in uneven batches like a stuttering game would deliver them.
func _play(samples: PackedFloat64Array, profile := SwingProfile.new(), putting := false) -> SwingResult:
	_log.clear()
	_swings.clear()
	var d := SwingDetector.new()
	d.profile = profile
	d.putting = putting
	d.address_set.connect(_log.append.bind("address"))
	d.backswing_started.connect(_log.append.bind("back"))
	d.top_reached.connect(_log.append.bind("top"))
	d.missed.connect(func(_reason: String) -> void: _log.append("missed"))
	d.swung.connect(func(s: SwingResult) -> void:
		_log.append("swung")
		_swings.append(s))
	d.arm()
	var rows := samples.size() / SwingDetector.STRIDE
	var at := 0
	var batch := 1
	while at < rows:
		d.feed(samples.slice(at * SwingDetector.STRIDE, mini(at + batch, rows) * SwingDetector.STRIDE))
		at += batch
		batch = batch * 3 % 301 + 1
	return _swings[0] if _swings.size() == 1 else null


func _profile(left_handed := false) -> SwingProfile:
	var p := SwingProfile.new()
	p.left_handed = left_handed
	p.lift_bias_deg = 0.0
	return p


func _check_reads(m: SwingMaker, name: String, putting := false) -> void:
	var s := _play(m.samples(), _profile(m.left_handed), putting)
	check(s != null, "%s: registers once (%s)" % [name, _log])
	if s:
		check(_log == ["address", "back", "top", "swung"], "%s: told in order: %s" % [name, _log])
		check_near(s.face_deg, m.face_deg, 2.0, name + " face")
		check_near(s.path_deg, m.path_deg, 2.0, name + " path")
		check_near(s.omega, m.speed, m.speed * 0.05, name + " speed")
		check_near(s.back_angle_deg, rad_to_deg(m.back), 12.0, name + " backswing")
		check(s.strike > 0.9, "%s: strike %.2f" % [name, s.strike])
		check(s.putt == putting, name + " putt")


func test_face_and_path_read_back() -> void:
	for left in [false, true]:
		for gravity in [true, false]:
			for face in [-12.0, -4.0, 0.0, 5.0, 15.0]:
				for path in [-10.0, 0.0, 6.0]:
					var m := SwingMaker.new()
					m.left_handed = left
					m.gravity = gravity
					m.face_deg = face
					m.path_deg = path
					_check_reads(m, "left %s gravity %s face %d path %d" % [left, gravity, face, path])


func test_any_grip_and_shaft_angle() -> void:
	for grip in [0.0, 37.0, 90.0, 180.0, -90.0]:
		for shaft in [35.0, 50.0, 70.0]:
			var m := SwingMaker.new()
			m.grip_deg = grip
			m.shaft_deg = shaft
			m.face_deg = 5.0
			m.path_deg = -4.0
			_check_reads(m, "grip %d shaft %d" % [grip, shaft])


func test_every_size_of_swing() -> void:
	for size: Array in [[30.0, 4.0, 1.0], [22.0, 3.4, 0.9], [12.0, 1.6, 0.7], [6.0, 0.9, 0.6], [3.5, 0.6, 0.6]]:
		var m := SwingMaker.new()
		m.speed = size[0]
		m.back = size[1]
		m.back_s = size[2]
		m.roll_back = size[1] * 0.4
		m.follow = size[1] * 0.6
		m.face_deg = 4.0
		m.path_deg = 3.0
		_check_reads(m, "speed %.1f" % m.speed)


func test_putts() -> void:
	for left in [false, true]:
		for size: Array in [[0.9, 0.16, 0.4], [1.5, 0.2, 0.5], [2.6, 0.35, 0.6], [5.0, 0.8, 0.7], [0.8, 0.14, 0.6], [1.0, 0.2, 0.8], [1.2, 0.25, 1.0], [1.4, 0.3, 1.2]]:
			var m := SwingMaker.new()
			m.left_handed = left
			m.speed = size[0]
			m.back = size[1]
			m.back_s = size[2]
			m.follow = size[1]
			m.roll_back = 0.0
			m.face_deg = 2.0
			m.path_deg = -3.0
			_check_reads(m, "putt %.1f" % m.speed, true)


## Many players do not take the club back exactly along the line.
func test_takeaway_off_the_line() -> void:
	for turn in [-20.0, -10.0, 10.0, 20.0]:
		for putting in [true, false]:
			var m := SwingMaker.new()
			m.takeaway_deg = turn
			if putting:
				m.speed = 1.5
				m.back = 0.2
				m.follow = 0.2
				m.roll_back = 0.0
			var s := _play(m.samples(), _profile(), putting)
			check(s != null, "turned %d putting %s: %s" % [turn, putting, _log])
			if s:
				check_near(s.omega, m.speed, m.speed * 0.05, "turned %d speed" % turn)


## A waggle that just reaches the ball, then the real swing without a pause.
func test_waggle_straight_into_a_swing() -> void:
	for past in [-0.05, 0.05, 0.08]:
		var waggle := SwingMaker.new()
		waggle.speed = 5.0
		waggle.back = 0.6
		waggle.roll_back = 0.0
		waggle.back_s = 0.4
		waggle.follow = maxf(past, 0.0)
		waggle.stop_at = -INF if past > 0.0 else -past
		waggle.end_s = 0.0
		var m := SwingMaker.new()
		m.hold_s = 0.01
		m.back += waggle.follow
		var samples := waggle.samples()
		m.start_ms = samples[-SwingDetector.STRIDE] + 5.0
		samples.append_array(m.samples())
		var s := _play(samples)
		check(s != null, "past %.2f: %s" % [past, _log])
		if s:
			check_near(s.omega, 22.0, 1.5, "past %.2f speed" % past)
			check(s.back_angle_deg > 120.0, "past %.2f: backswing %.0f" % [past, s.back_angle_deg])


## Whatever the player was told must be taken back when the swing is given up.
func test_giving_up_is_announced() -> void:
	var m := SwingMaker.new()
	m.pause_s = 7.0
	_play(m.samples())
	check(_log.slice(0, 3) == ["address", "back", "missed"], "held at the top: %s" % [_log])
	var samples := SwingMaker.new().samples().slice(0, 100 * SwingDetector.STRIDE)
	samples.append_array(PackedFloat64Array([samples[-SwingDetector.STRIDE] + 400.0, 0, 0, 0, 0, 0, 0]))
	_play(samples)
	check(_log == ["address", "missed"], "sensor gap at address: %s" % [_log])


func test_pause_at_the_top() -> void:
	for pause in [0.15, 0.4, 0.8]:
		var m := SwingMaker.new()
		m.pause_s = pause
		m.gravity = false
		m.face_deg = 3.0
		_check_reads(m, "pause %.2f" % pause)


func test_power_and_corrections_come_from_the_profile() -> void:
	var m := SwingMaker.new()
	m.speed = 15.0
	m.face_deg = 8.0
	var p := _profile()
	p.full_omega = 20.0
	p.face_bias_deg = 5.0
	p.path_bias_deg = -2.0
	var s := _play(m.samples(), p)
	check_near(s.power, 0.75, 0.04, "power")
	check_near(s.face_deg, 3.0, 2.0, "face corrected")
	check_near(s.path_deg, 2.0, 2.0, "path corrected")


func test_stopping_before_the_ball_is_a_miss() -> void:
	var m := SwingMaker.new()
	m.stop_at = 0.8
	check(_play(m.samples()) == null and _log.has("missed") and not _log.has("swung"), "missed: %s" % [_log])


func test_club_waggles_are_not_swings() -> void:
	var m := SwingMaker.new()
	m.hold_s = 0.4
	m.back = 0.01
	var samples := m.samples()
	var t := samples[-SwingDetector.STRIDE]
	for i in 2000:
		var k := i / SwingMaker.HZ
		t += 5.0
		samples.append_array(PackedFloat64Array([t, 1.6 * sin(k * 9.0), 1.5 * sin(k * 3.0), 1.1 * cos(k * 7.0), 0, -7.5, 6.3]))
	check(_play(samples) == null and _swings.is_empty(), "full: %s" % [_log])
	check(not _log.has("top") and not _log.has("missed"), "no false alarms: %s" % [_log])


## The phone buzzes when the address is found; that must not cancel it.
func test_buzz_at_address() -> void:
	var m := SwingMaker.new()
	m.face_deg = 3.0
	var samples := m.samples()
	for row in range(42, 46):
		samples[row * SwingDetector.STRIDE + 1] += 2.0 if row % 2 else -2.0
	var s := _play(samples)
	check(s != null and _log.count("address") == 1, "one address, one swing: %s" % [_log])


func test_gap_in_the_samples_starts_over() -> void:
	var samples := SwingMaker.new().samples()
	# Cut out 0.4 s in the middle of the backswing.
	var cut := samples.slice(0, 200 * SwingDetector.STRIDE)
	cut.append_array(samples.slice(280 * SwingDetector.STRIDE))
	check(_play(cut) == null and _swings.is_empty(), "no swing from half a recording: %s" % [_log])


func test_calibration() -> void:
	var c := Calibration.new()
	var p := _profile()
	p.full_omega = 5.0
	var state := { done = 0, finished = null, heard = [] }
	c.updated.connect(func(done: int, _message: String, s: StringName) -> void:
		state.done = done
		state.heard.append(s))
	c.finished.connect(func(profile: SwingProfile) -> void: state.finished = profile)
	c.start(p)
	var at := 1.0e8
	# A gentle rehearsal is not counted; the odd fourth swing must not shift the result much.
	for shot: Array in [[6.0, 0.0], [20.0, 6.0], [21.0, 8.0], [26.0, 30.0]]:
		check(not p.calibrated, "not finished early")
		var m := SwingMaker.new()
		m.speed = shot[0]
		m.face_deg = shot[1]
		m.path_deg = -5.0
		m.start_ms = at
		c.feed(m.samples())
		at += 20000.0
	check(state.done == 2, "progress was reported: %d" % state.done)
	check(state.heard.slice(0, 3) == [&"arming", &"address", &"arming"], "each step has its state: %s" % [state.heard])
	await wait_until(func() -> bool: return state.finished != null, 1.0)
	check(state.finished == p and p.calibrated, "finished")
	check_near(p.full_omega, 21.0, 1.0, "full swing speed")
	check_near(p.face_bias_deg, 8.0, 2.0, "usual face")
	check_near(p.path_bias_deg, -5.0, 2.0, "usual path")
	check_near(p.lift_bias_deg, 0.0, 2.0, "usual height")
