class_name BallPhysics
## Turns a swing into ball flight. Pure functions, safe on any thread, and the same inputs always
## give the same shot. STUB: a plain arc, so the rest of the game can run. The ball-physics piece
## replaces the insides and keeps these signatures.


## Swing + club + lie -> launch conditions.
static func launch(swing: SwingResult, setup: ShotSetup, lie: int, player: PlayerInfo) -> Launch:
	var l := Launch.new()
	if Clubs.is_putter(setup.club_id):
		l.speed = swing.omega * 1.35
		l.azimuth_deg = swing.face_deg
		return l
	var carry: float = Clubs._CARRY[setup.club_id] * clampf(swing.power, 0.0, 1.15) * (0.7 if lie == Surface.BUNKER else 1.0)
	l.launch_deg = 30.0
	l.speed = sqrt(carry * 9.81 / sin(deg_to_rad(60.0)))
	l.azimuth_deg = swing.face_deg * (0.5 if player.difficulty == &"easy" else 1.0)
	return l


## Simulates until the ball stops. `cup` is the hole position (Vector3.INF = no cup). `seed_value`
## drives gusts and tree luck. predict = true leaves out luck: the caddie and the aim line use it.
static func simulate(course: CourseData, start: Vector3, l: Launch, aim_deg: float, weather: WeatherState, cup := Vector3.INF, _seed_value := 0, _predict := false) -> ShotResult:
	var r := ShotResult.new()
	r.launch = l
	var dir := Heading.to_dir(aim_deg + l.azimuth_deg)
	var flying := l.launch_deg > 1.0
	var angle := deg_to_rad(l.launch_deg)
	var flight := 2.0 * l.speed * sin(angle) / 9.81 if flying else 0.0
	var carry := l.speed * cos(angle) * flight
	var decel := 0.6 if not flying else 4.0
	var roll_v := l.speed if not flying else sqrt(2.0 * decel * carry * 0.06 * (0.5 + weather.firmness))
	var roll_t := roll_v / decel
	var t := 0.0
	while true:
		var d := carry * (t / flight) if t < flight else carry + roll_v * (t - flight) - 0.5 * decel * (t - flight) ** 2
		var p := start + dir * d
		p.y = course.height_at(p.x, p.z)
		if t < flight:
			p.y = maxf(p.y, start.y + l.speed * sin(angle) * t - 0.5 * 9.81 * t * t)
		r.points.append(p)
		r.times.append(t)
		r.apex_m = maxf(r.apex_m, p.y - start.y)
		r.end = p
		if t >= flight:
			if r.landing_t == 0.0:
				r.landing = p
				r.landing_t = t
				r.carry_m = d
				if flying:
					r.hit_times.append(t)
					r.hit_kinds.append("bounce")
			var speed := roll_v - decel * (t - flight)
			if cup.is_finite() and speed < 2.5 and Heading.dist(p, cup) < maxf(0.1, speed / 60.0):
				r.outcome = ShotResult.HOLED
				r.end = cup
				break
			var s := course.surface_at(p.x, p.z)
			if s == Surface.WATER:
				r.outcome = ShotResult.WATER
				break
		if t >= flight + roll_t:
			break
		t = minf(t + 1.0 / 60.0, flight + roll_t)
	r.points[-1] = r.end
	r.total_m = Heading.dist(start, r.end)
	r.end_surface = course.surface_at(r.end.x, r.end.z)
	if r.outcome == ShotResult.REST and r.end_surface == Surface.OUT:
		r.outcome = ShotResult.OUT
	return r
