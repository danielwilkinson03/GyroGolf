class_name Caddie
## Suggestions and predictions for the shot about to be played. STUB, owned by the ball-physics piece.
## May take a while: the game calls these on a worker thread.


## Best starting setup: club and aim (dog-legs aim along the hole line, not straight at the pin).
static func suggest(_course: CourseData, hole: HoleData, ball: Vector3, lie: int, _weather: WeatherState, _player: PlayerInfo) -> ShotSetup:
	var s := ShotSetup.new()
	var pin := Vector3(hole.pin.x, 0.0, hole.pin.y)
	var d := Heading.dist(ball, pin)
	s.aim_deg = Heading.between(ball, pin)
	s.club_id = &"PT"
	if lie != Surface.GREEN:
		s.club_id = &"LW"
		for id in Clubs.ORDER:
			if id != &"PT" and (id != &"DR" or lie == Surface.TEE) and Clubs._CARRY[id] <= d * 1.02:
				s.club_id = id
				break
	return s


## The windless preview line for a full swing, and the swing strength that reaches the pin.
## Returns {preview: PackedVector3Array, carry_m: float, target_power: float}.
static func predict(course: CourseData, hole: HoleData, ball: Vector3, lie: int, setup: ShotSetup, _weather: WeatherState, player: PlayerInfo) -> Dictionary:
	var calm := WeatherState.new()
	calm.wind_ms = 0.0
	calm.gust_ms = 0.0
	var d := Heading.dist(ball, course.pin_position(hole))
	var swing := SwingResult.new()
	swing.power = 1.0
	if Clubs.is_putter(setup.club_id):
		var speed := sqrt(2.0 * 0.6 * (d + 0.3))
		swing.putt = true
		swing.omega = speed / 1.35
		var putt := BallPhysics.simulate(course, ball, BallPhysics.launch(swing, setup, lie, player), setup.aim_deg, calm, Vector3.INF, 0, true)
		return { preview = putt.points, carry_m = d, target_power = swing.omega / SwingProfile.new().putt_omega }
	var shot := BallPhysics.simulate(course, ball, BallPhysics.launch(swing, setup, lie, player), setup.aim_deg, calm, Vector3.INF, 0, true)
	return { preview = shot.points, carry_m = shot.carry_m, target_power = clampf(d / maxf(shot.carry_m, 1.0), 0.1, 1.0) }
