class_name BallPhysics
## Turns a swing into ball flight. Pure functions, safe on any thread, and the same inputs always
## give the same shot. The flight itself is worked out in BallSim.

const MPH := 0.44704
## Ball speed (m/s) of a 100% putt: rolls about 12 m on a level, average green.
const FULL_PUTT_SPEED := 4.1
## Ball speed grows slower than the stroke. With a real putter a stroke twice as fast rolls four times
## as far, which can't be judged without feeling the club. This makes it two and a half times.
const PUTT_CURVE := 2.0 / 3.0
const MAX_PUTT_SPEED := 12.0

## Club speed of a full swing compared with a tour player.
const LEVEL_SPEED := { &"pro": 1.0, &"amateur": 0.85, &"junior": 0.65 }

## Spin axis tilt of a full chosen draw or fade.
const CURVE_AXIS_DEG := 13.0

## How much of a swing error reaches the ball. Errors under `dead` degrees vanish, the rest is scaled
## and stops at `cap`. strike and lie: share of the off-centre and bad-lie losses that count.
## Power is never helped. The phone follows the hands, whose path through impact swings about twice
## as wide as a club head's, so path is reduced even on pro.
const HELP := {
	&"easy": { face = 0.3, path = 0.2, dead = 3.0, cap = 6.0, strike = 0.3, lie = 0.4 },
	&"normal": { face = 0.55, path = 0.35, dead = 2.0, cap = 12.0, strike = 0.6, lie = 0.75 },
	&"pro": { face = 1.0, path = 0.6, dead = 0.0, cap = 25.0, strike = 1.0, lie = 1.0 },
}

## What the lie does to a mid iron: share of ball speed and spin kept, degrees added to the launch.
const LIES := {
	Surface.ROUGH: [0.92, 0.7, 1.0],
	Surface.DEEP_ROUGH: [0.75, 0.5, 2.5],
	Surface.WOODS: [0.85, 0.65, 1.0],
	Surface.BUNKER: [0.8, 0.75, 1.5],
	Surface.PATH: [0.97, 0.9, 0.0],
	Surface.OUT: [0.9, 0.7, 1.0],
}


## Swing + club + lie -> launch conditions.
static func launch(swing: SwingResult, setup: ShotSetup, lie: int, player: PlayerInfo) -> Launch:
	var help: Dictionary = HELP.get(player.difficulty, HELP[&"normal"])
	# A computer golfer's level already says how far off they are.
	var exact := player.rival != &""
	var face := _finite(swing.face_deg) if exact else _soften(_finite(swing.face_deg), help.face, help)
	var path := _finite(swing.path_deg) if exact else _soften(_finite(swing.path_deg), help.path, help)
	# Swings and shapes are measured as open/closed and draw/fade, which are mirrored for left-handers.
	var side := -1.0 if player.left_handed else 1.0
	var l := Launch.new()
	if Clubs.is_putter(setup.club_id):
		l.speed = clampf(putt_speed(_finite(swing.omega)), 0.0, MAX_PUTT_SPEED)
		l.club_speed = l.speed / 1.2
		l.azimuth_deg = side * (face * 0.9 + path * 0.1)
		return l

	var tour: Array = Clubs.TOUR[setup.club_id]
	var loft: float = tour[4]
	l.loft_deg = loft
	var level: float = LEVEL_SPEED.get(player.level, LEVEL_SPEED[&"amateur"])
	# Swinging harder than your calibrated full swing helps, but less and less.
	var power := maxf(_finite(swing.power), 0.0)
	if power > 1.0:
		power = minf(1.0 + (power - 1.0) * 0.5, 1.08)
	var ratio := power * level
	var strike := 1.0 - (1.0 - clampf(_finite(swing.strike), 0.0, 1.0)) * float(help.strike)
	l.club_speed = tour[0] * MPH * ratio
	l.speed = tour[1] * MPH * ratio * (0.85 + 0.15 * strike)
	l.spin_rpm = tour[3] * pow(ratio, 0.85)
	# Slower swings catch the ball less on the way down, so it starts a little higher.
	l.launch_deg = tour[2] + 20.0 * (1.0 - level)

	if LIES.has(lie):
		var effect: Array = LIES[lie]
		# Loft gets the ball out of trouble; long clubs suffer most.
		var share: float = help.lie * remap(loft, 10.0, 60.0, 1.35, 0.65)
		l.speed *= 1.0 - (1.0 - effect[0]) * share
		l.spin_rpm *= 1.0 - (1.0 - effect[1]) * share
		l.launch_deg += effect[2] * share
	if setup.club_id == &"DR" and lie != Surface.TEE:
		l.speed *= 0.93
		l.launch_deg -= 2.0

	# The ball starts mostly where the face points, less so with more loft. The gap between face and
	# path tilts the spin axis, and the same gap tilts it more when there is less loft.
	var face_share := remap(loft, 10.0, 60.0, 0.85, 0.7)
	l.azimuth_deg = face * face_share + path * (1.0 - face_share)
	var spin_loft := 8.0 + loft * 0.55
	l.spin_axis_deg = rad_to_deg(atan((face - path) / spin_loft))

	# Shot shape: a chosen draw or fade starts to the other side and curves back to the aim line.
	var curve := clampf(setup.curve, -1.0, 1.0)
	var height := clampf(setup.height, -1.0, 1.0)
	var spin := clampf(setup.spin, -1.0, 1.0)
	l.spin_axis_deg = clampf(l.spin_axis_deg + curve * CURVE_AXIS_DEG, -50.0, 50.0)
	l.azimuth_deg -= curve * (7.0 - 0.1 * maxf(loft - 36.0, 0.0)) * pow(ratio, 1.15)
	l.launch_deg += height * remap(loft, 10.0, 60.0, 2.5, 5.0) - spin * 0.7
	l.spin_rpm *= (1.0 + height * 0.12) * (1.0 + spin * 0.25)
	l.speed *= 1.0 - absf(height) * 0.015
	l.launch_deg = maxf(l.launch_deg, 3.0)
	l.azimuth_deg *= side
	l.spin_axis_deg *= side
	return l


## Ball speed (m/s) for a putting stroke of `omega` rad/s.
static func putt_speed(omega: float) -> float:
	return FULL_PUTT_SPEED * pow(maxf(omega, 0.0) / SwingProfile.PUTT_OMEGA, PUTT_CURVE)


## The stroke (rad/s) that gives this ball speed.
static func putt_omega(speed: float) -> float:
	return SwingProfile.PUTT_OMEGA * pow(speed / FULL_PUTT_SPEED, 1.0 / PUTT_CURVE)


## Simulates until the ball stops. `cup` is the hole position (Vector3.INF = no cup). `seed_value`
## drives gusts and tree luck. predict = true leaves out luck: the caddie and the aim line use it.
static func simulate(course: CourseData, start: Vector3, l: Launch, aim_deg: float, weather: WeatherState, cup := Vector3.INF, seed_value := 0, predict := false) -> ShotResult:
	return BallSim.new(course, weather, cup, seed_value, predict).run(start, l, aim_deg)


## Today's green speed as a Stimpmeter reading in feet: the course's own, slower when soaked and
## faster when baked. WeatherState's default firmness changes nothing. Snow holds the ball back.
static func green_speed(course: CourseData, weather: WeatherState) -> float:
	return course.stimp * (1.0 + 0.25 * (turf_firmness(weather) - 0.6)) * (0.7 if weather.snow else 1.0)


## How wet the ball, the club face and the top of the grass are right now: 0 dry .. 1 steady rain.
static func wetness(weather: WeatherState) -> float:
	return clampf(weather.rain_mm_h / 2.5, 0.0, 1.0)


## Firmness as the ball feels it, 0..1. WeatherState has the soil after the last days; water still
## standing on the grass makes it play softer, and snow covers it.
static func turf_firmness(weather: WeatherState) -> float:
	return 0.0 if weather.snow else clampf(weather.firmness - 0.15 * wetness(weather), 0.0, 1.0)


## Slowing of a rolling ball on a green that reads `stimp` feet. The ball leaves a Stimpmeter at 1.83 m/s.
static func green_drag(stimp: float) -> float:
	return 1.83 * 1.83 / (2.0 * stimp * 0.3048)


static func _soften(value: float, scale: float, help: Dictionary) -> float:
	return signf(value) * minf(maxf(absf(value) - help.dead, 0.0) * scale, help.cap)


## Swings can come from another phone, so a broken number counts as nothing.
static func _finite(value: float) -> float:
	return value if is_finite(value) else 0.0
