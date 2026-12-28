class_name BallSim
extends RefCounted
## One shot, worked out from strike to rest: flight, trees, bounces, roll and the cup. Used only
## through BallPhysics.simulate(). Heights are the ground under the ball: the ball's own radius is
## left out, so a ball at rest has the ground's height.

const MASS := 0.04593
const RADIUS := 0.02134
const AREA := PI * RADIUS * RADIUS
const G := 9.80665
const STEP := 1.0 / 120.0
const SAMPLE := 1.0 / 30.0           ## between stored points
const MAX_TIME := 90.0

const MAX_PULL := 0.75               ## share of the rolling drag a slope can cancel

## A ball that keeps touching the ground without getting away from it is rolling.
const MAX_GRAZES := 4

const CUP_RADIUS := 0.054
const POLE_HEIGHT := 2.13
const POLE_REACH := 0.028            ## ball centre to pole centre when they touch

## Turf: bounce (share of a firm green's), softness (how much a landing digs in), grip (friction while
## the ball skids), roll (slowing in m/s²; a green uses its Stimpmeter speed instead).
const TURF := {
	Surface.OUT: [0.8, 0.8, 0.45, 4.0],
	Surface.ROUGH: [0.7, 0.8, 0.5, 4.0],
	Surface.WOODS: [0.7, 0.8, 0.5, 4.5],
	Surface.FAIRWAY: [1.0, 0.8, 0.45, 1.4],
	Surface.TEE: [1.0, 0.8, 0.45, 1.3],
	Surface.FRINGE: [1.0, 1.0, 0.45, 1.0],
	Surface.GREEN: [1.0, 1.1, 0.45, 0.55],
	Surface.BUNKER: [0.25, 1.6, 0.7, 12.0],
	Surface.WATER: [0.0, 0.0, 0.0, 12.0],
	Surface.PATH: [2.2, 0.0, 0.3, 0.7],
	Surface.DEEP_ROUGH: [0.4, 1.0, 0.6, 8.0],
}

## Crown from this share of the tree's height to its top, by kind: broadleaf, conifer, palm, bush,
## tall pine. The drawn models use the same shapes.
const CROWN_BASE: Array[float] = [0.25, 0.1, 0.78, 0.0, 0.45]
const TRUNK_RADIUS := 0.02           ## share of the tree's height
const CROWN_FREE_PATH := 5.0         ## average metres through leaves between hits

var _course: CourseData
var _cup: Vector3
var _predict: bool
var _rng := RandomNumberGenerator.new()
var _wind := Vector3.ZERO            ## at 10 m
var _gust := 0.0                     ## extra share of the wind in a full gust
var _gust_phase := Vector3.ZERO
var _air := 0.0                      ## 0.5 * density * area / mass
var _wet := 0.0                      ## 0..1, water between the ball and the club face
var _firmness := 0.6
var _green_drag := 0.55

var _start := Vector3.ZERO
## Relative to the start, because Vector3 is too coarse for a slow putt far from the course's origin.
var _p := Vector3.ZERO
var _v := Vector3.ZERO
var _spin := Vector3.ZERO            ## rad/s
var _t := 0.0
var _sampled := -1.0
var _leaf_tree := -1                 ## crown already clipped, until the ball leaves it
var _pole_hit := false               ## in the air, once per shot
var _rammed := false                 ## rolled hard into the pole and is bouncing away
var _landed := false
var _touched := -1.0                 ## time of the last contact with the ground
var _grazes := 0                     ## contacts in a row without leaving the ground
var _r := ShotResult.new()


func _init(course: CourseData, weather: WeatherState, cup: Vector3, seed_value: int, predict: bool) -> void:
	_course = course
	_cup = cup
	_predict = predict
	_rng.seed = seed_value
	_wind = weather.wind_vector()
	if not predict and weather.wind_ms > 0.1:
		_gust = maxf(weather.gust_ms - weather.wind_ms, 0.0) / weather.wind_ms
		_gust_phase = Vector3(_rng.randf(), _rng.randf(), _rng.randf()) * TAU
	_air = 0.5 * air_density(weather, course.altitude_m) * AREA / MASS
	_wet = BallPhysics.wetness(weather)
	_firmness = BallPhysics.turf_firmness(weather)
	_green_drag = BallPhysics.green_drag(BallPhysics.green_speed(course, weather))


## kg/m³. Warm, humid or high air is thinner, and the ball flies further.
static func air_density(weather: WeatherState, altitude_m: float) -> float:
	var pressure := weather.pressure_hpa
	if pressure <= 0.0:
		pressure = 1013.25 * pow(1.0 - 2.25577e-5 * altitude_m, 5.25588)
	var kelvin := weather.temp_c + 273.15
	var vapour := weather.humidity / 100.0 * 6.1078 * exp(17.27 * weather.temp_c / (weather.temp_c + 237.3))
	return 100.0 * ((pressure - vapour) / 287.058 + vapour / 461.495) / kelvin


func run(start: Vector3, l: Launch, aim_deg: float) -> ShotResult:
	_start = start
	if _wet > 0.0 and l.launch_deg > 0.0:
		l = _wet_strike(l)
	_r.launch = l
	_r.end = start
	_store()
	var dir := Heading.to_dir(aim_deg + l.azimuth_deg)
	if l.launch_deg <= 0.0:
		_v = dir * l.speed
		_roll()
	else:
		var up := deg_to_rad(l.launch_deg)
		var side := dir.cross(Vector3.UP)
		_v = dir * (l.speed * cos(up)) + Vector3.UP * (l.speed * sin(up))
		# Backspin turns about the axis to the player's right. Tilting that axis curves the ball.
		var tilt := deg_to_rad(l.spin_axis_deg)
		_spin = (side * cos(tilt) - Vector3.UP * sin(tilt)) * (l.spin_rpm * TAU / 60.0)
		# On a slope the stance leans with the ground: uphill shots start higher, and with the ball
		# above the feet they start left of a right-hander's aim.
		var lean := Quaternion(Vector3.UP, Vector3.UP.slerp(_normal(), minf(1.0, 0.35 / maxf(_normal().angle_to(Vector3.UP), 0.001))))
		_v = lean * _v
		_spin = lean * _spin
		if _fly():
			_roll()
	return _finish()


## Water on the face adds spin to the long clubs, which costs them distance, and takes it off the
## wedges, which then stop less. After Golf Monthly's launch monitor test of dry and wet shots, toned
## down a little because other tests differ on the middle irons. The lost speed matches Golf Digest's
## robot, whose slower wet drives finished 15 yards shorter.
func _wet_strike(l: Launch) -> Launch:
	var change := remap(l.launch_deg, 10.0, 18.0, 0.25, 0.15) if l.launch_deg < 18.0 else remap(l.launch_deg, 18.0, 34.0, 0.15, -0.35)
	var wet: Launch = Launch.new().from_dict(l.to_dict())
	wet.spin_rpm *= 1.0 + clampf(change, -0.35, 0.25) * _wet
	wet.speed *= 1.0 - 0.03 * _wet
	return wet


## Flies and bounces. True when the ball has started to roll, false when the shot is over.
func _fly() -> bool:
	while _t < MAX_TIME:
		var height := _p.y + _start.y - _ground_y(_p)
		var wind := _wind_at(height)
		var a := _acceleration(_v, wind)
		var mid := _v + a * (STEP * 0.5)
		var next_v := _v + _acceleration(mid, wind) * STEP
		var next := _p + mid * STEP
		if not _predict and (_hit_trunk(next, height) or _hit_leaves(next, height)):
			_v.y -= G * STEP
			_advance(STEP)
			continue
		if _hit_pole(next, height):
			continue
		var next_height := next.y + _start.y - _ground_y(next)
		if next_height > 0.0:
			_p = next
			_v = next_v
			_spin *= 1.0 - STEP / 24.0
			_advance(STEP)
			continue
		var part := clampf(height / maxf(height - next_height, 1e-6), 0.0, 1.0)
		_p = _p.lerp(next, part)
		_p.y = _ground_y(_p) - _start.y
		_v = _v.lerp(next_v, part)
		_advance(maxf(STEP * part, 0.0005))
		if not _landed:
			_landed = true
			_r.landing = _world()
			_r.landing_t = _t
			_r.carry_m = Vector2(_p.x, _p.z).length()
		if _in_cup() and _v.length() < 25.0:
			_hole_out()
			return false
		var surface := _surface()
		if surface == Surface.WATER:
			_splash()
			return false
		_hit("sand" if surface == Surface.BUNKER else "bounce")
		_grazes = _grazes + 1 if _t - _touched < STEP else 0
		_touched = _t
		if not _bounce(surface) or _grazes > MAX_GRAZES:
			return true
	return false


## Lift and drag fitted to TrackMan's tour averages for carry, height and landing angle.
func _acceleration(v: Vector3, wind: Vector3) -> Vector3:
	var rel := v - wind
	var speed := maxf(rel.length(), 0.01)
	var spin := _spin.length()
	var ratio := minf(RADIUS * spin / speed, 1.5)
	var slow := maxf(0.0, 1.0 - speed / 60.0)
	var drag := 0.2057 + 0.239 * ratio + 0.099 * slow
	var a := rel * (-_air * drag * speed)
	if spin > 1.0:
		var lift := 0.446 * pow(ratio, 0.363) * (1.0 - 0.1765 * slow)
		# Only the part of the spin across the flight lifts the ball.
		a += _spin.cross(rel) * (_air * lift * speed / spin)
	a.y -= G
	return a


## Wind is weaker near the ground. In a real shot it also comes and goes in gusts.
func _wind_at(height: float) -> Vector3:
	var w := _wind * (log(maxf(height, 0.3) / 0.03) / log(10.0 / 0.03))
	if _gust > 0.0:
		w *= 1.0 + _gust * 0.5 * (0.6 * sin(_t * 0.9 + _gust_phase.x) + 0.4 * sin(_t * 2.3 + _gust_phase.y))
		w = w.rotated(Vector3.UP, 0.12 * sin(_t * 0.7 + _gust_phase.z))
	return w


## Bounces the ball. False when it is moving too gently to leave the ground again.
## After A. R. Penner, "The run of a golf ball" (2002): soft turf gives way in front of a fast ball,
## which acts like ground tilted towards it, and friction trades spin for speed.
func _bounce(surface: int) -> bool:
	var turf: Array = TURF[surface]
	var n := _normal()
	if _v.dot(n) >= 0.0:
		# The smoothed ground says the ball is leaving, yet it is in the ground: the foot of a bank.
		n = _exact_normal()
		if _v.dot(n) >= 0.0:
			return true
	var speed := _v.length()
	var across := _v.slide(n)
	if across.length() > 0.01 and turf[1] > 0.0:
		var steep := atan2(-_v.dot(n), across.length())
		var dig: float = deg_to_rad(15.4) * (speed / 18.6) * (steep / deg_to_rad(44.4)) * turf[1] * (1.3 - 0.5 * _firmness)
		n = n.rotated(n.cross(-across).normalized(), minf(dig, steep * 0.6))
	var down := -_v.dot(n)
	if down <= 0.0:
		return false
	var spring := 0.12 if down > 20.0 else 0.51 - 0.0375 * down + 0.000903 * down * down
	spring = minf(spring * turf[0] * (0.7 + 0.5 * _firmness), 0.75)
	_apply_friction(n, turf[2] * down * (1.0 + spring))
	# Grass also drags on the ball as it ploughs through.
	_v = _v.slide(n) * (1.0 - 0.12 * minf(turf[1], 1.0)) + n * (down * spring)
	if _v.dot(_normal()) <= 0.35:
		return false
	# In a hollow the ground just ahead can be steeper than the smoothed ground: leave along it, or
	# the ball would hit the same spot for ever.
	var ahead := _exact_normal()
	if _v.dot(ahead) < 0.0:
		_v = _v.slide(ahead) + ahead * 0.1
	return true


## Friction at the contact point, up to `limit` m/s, until the ball rolls without skidding.
func _apply_friction(n: Vector3, limit: float) -> void:
	var skid := (_v + _spin.cross(n * -RADIUS)).slide(n)
	if skid.length() < 1e-5:
		return
	var change := -skid * minf(2.0 / 7.0, limit / skid.length())
	_v += change
	_spin += (n * -RADIUS).cross(change) / (0.4 * RADIUS * RADIUS)


## Slowing of a rolling ball, m/s². A Stimpmeter reading only covers slow balls; a fast one presses
## into the grass.
static func roll_drag(surface: int, speed: float, firmness: float, green_drag: float) -> float:
	var slow: float = green_drag if surface == Surface.GREEN else TURF[surface][3] * (1.24 - 0.4 * firmness)
	return slow * (1.0 + 0.3 * maxf(speed - 2.0, 0.0))


func _roll() -> void:
	_v = _v.slide(_normal())
	# A ball that lands with spin skids for a moment first; that is when a wedge shot zips back.
	if _spin.length() > 1.0:
		_apply_friction(_normal(), 1e9)
	while _t < MAX_TIME:
		var surface := _surface()
		if surface == Surface.WATER:
			_splash()
			return
		var n := _normal()
		_v.y = 0.0
		var speed := _v.length()
		var drag := roll_drag(surface, speed, _firmness, _green_drag)
		# A rolling ball feels 5/7 of the slope's pull; the rest goes into turning it.
		var pull := Vector3(n.x * n.y, 0.0, n.z * n.y) * (G * 5.0 / 7.0)
		# Mapped ground can be steeper than any real green or fairway. Grass always holds the ball in
		# the end, or a hole could become impossible to finish.
		pull = pull.limit_length(roll_drag(surface, 0.0, _firmness, _green_drag) * MAX_PULL)
		if speed < 0.02:
			return
		var before := _v
		var a := pull - _v * (drag / speed)
		var next_v := _v + a * STEP
		if before.dot(next_v) <= 0.0:
			_p += before * (speed / drag * 0.5)
			_advance(speed / drag)
			return
		var from := _p
		var next := _p + (before + next_v) * (STEP * 0.5)
		if not _predict and _hit_trunk(next, 0.0):
			_advance(STEP)
			continue
		_p = next
		_p.y = _ground_y(_p) - _start.y
		_v = next_v
		_advance(STEP)
		if _cup.is_finite() and _pass_cup(from):
			_hole_out()
			return


## Rolling over the cup on the way from `from`. True when the ball drops.
func _pass_cup(from: Vector3) -> bool:
	var hole := Vector2(_cup.x - _start.x, _cup.z - _start.z)
	var a := Vector2(from.x, from.z)
	var b := Vector2(_p.x, _p.z)
	if b.distance_squared_to(hole) > 0.25:
		_rammed = false
		return false
	var miss := Geometry2D.get_closest_point_to_segment(hole, a, b).distance_to(hole)
	if _rammed or miss >= CUP_RADIUS:
		return false
	var speed := _v.length()
	# A ball in the middle of the cup drops at up to 1.63 m/s, one on the edge only when dying
	# (B. W. Holmes, "Putting: how a golf ball and hole interact", 1991).
	if speed <= 1.63 * sqrt(1.0 - (miss / CUP_RADIUS) ** 2):
		return true
	# Too fast, but squarely into the pole.
	if miss < POLE_REACH:
		if speed < 3.0:
			return true
		if not _rammed:
			_rammed = true
			_hit("flag")
			_v *= -0.25
		return false
	# Lips out: slower, and turned towards the cup.
	var side := signf((b - a).cross(hole - a))
	_v = _v.rotated(Vector3.UP, -side * 0.35 * STEP * speed / CUP_RADIUS) * (1.0 - 0.15 * STEP * speed / CUP_RADIUS)
	return false


func _hit_pole(next: Vector3, height: float) -> bool:
	if not _cup.is_finite() or _pole_hit or height > POLE_HEIGHT:
		return false
	var pole := Vector2(_cup.x - _start.x, _cup.z - _start.z)
	var closest := Geometry2D.get_closest_point_to_segment(pole, Vector2(_p.x, _p.z), Vector2(next.x, next.z))
	if closest.distance_to(pole) > POLE_REACH:
		return false
	_pole_hit = true
	_hit("flag")
	# The pole bends and takes most of the speed, and the ball drops close by.
	var away := closest - pole
	var out := Vector3(away.x, 0.0, away.y).normalized() if away.length() > 1e-4 else -Vector3(_v.x, 0.0, _v.z).normalized()
	var flat := Vector3(_v.x, 0.0, _v.z)
	flat = (flat - out * (2.0 * flat.dot(out))) * 0.15
	_v = Vector3(flat.x, _v.y * 0.4, flat.z)
	_spin *= 0.3
	return true


## A trunk turns the ball back and takes most of its speed.
func _hit_trunk(next: Vector3, height: float) -> bool:
	var from := Vector2(_p.x, _p.z)
	var to := Vector2(next.x, next.z)
	var flat := Vector2(_v.x, _v.z)
	if flat.length() < 0.05:
		return false
	for i in _course.trees_near(_start.x + _p.x, _start.z + _p.z):
		var o := i * CourseData.TREE_STRIDE
		var tall := _course.trees[o + 2]
		if height >= tall * _crown_base(_course, i):
			continue
		var trunk := Vector2(_course.trees[o] - _start.x, _course.trees[o + 1] - _start.z)
		var touch := Geometry2D.get_closest_point_to_segment(trunk, from, to)
		if touch.distance_to(trunk) >= tall * TRUNK_RADIUS or flat.dot(trunk - from) <= 0.0:
			continue
		var out := (touch - trunk).normalized() if touch.distance_to(trunk) > 0.001 else -flat.normalized()
		if flat.dot(out) < 0.0:
			flat = flat.bounce(out)
		flat = flat.rotated(_rng.randf_range(-0.6, 0.6)) * _rng.randf_range(0.15, 0.35)
		_v = Vector3(flat.x, _v.y * 0.3, flat.y)
		_spin *= 0.3
		_hit("tree")
		return true
	return false


## Leaves let the ball through or knock it down, by luck.
func _hit_leaves(next: Vector3, height: float) -> bool:
	var x := _start.x + _p.x
	var z := _start.z + _p.z
	if _leaf_tree >= 0 and tree_part(_course, _leaf_tree, x, z, height) != 1:
		_leaf_tree = -1
	for i in _course.trees_near(x, z):
		if i == _leaf_tree or tree_part(_course, i, x, z, height) != 1:
			continue
		if _rng.randf() > _p.distance_to(next) / CROWN_FREE_PATH:
			continue
		_leaf_tree = i
		_hit("tree")
		var branch := _rng.randf() < 0.45
		var keep := _rng.randf_range(0.15, 0.35) if branch else _rng.randf_range(0.5, 0.85)
		var turn := _rng.randf_range(-1.0, 1.0) * (2.6 if branch else 0.35)
		var flat := Vector3(_v.x, 0.0, _v.z).rotated(Vector3.UP, turn) * keep
		_v = Vector3(flat.x, _v.y * keep * (0.5 if _v.y > 0.0 else 1.0), flat.z)
		_spin *= 0.3
		return true
	return false


static func _crown_base(course: CourseData, i: int) -> float:
	return CROWN_BASE[clampi(int(course.trees[i * CourseData.TREE_STRIDE + 4]), 0, CROWN_BASE.size() - 1)]


## What of tree `i` is at this point: 0 nothing, 1 leaves, 2 trunk.
static func tree_part(course: CourseData, i: int, x: float, z: float, height: float) -> int:
	var o := i * CourseData.TREE_STRIDE
	var tall := course.trees[o + 2]
	if height >= tall:
		return 0
	var dx := x - course.trees[o]
	var dz := z - course.trees[o + 1]
	var off := sqrt(dx * dx + dz * dz)
	var base := _crown_base(course, i)
	var up := (height / tall - base) / (1.0 - base)
	if up < 0.0:
		return 2 if off < tall * TRUNK_RADIUS else 0
	var wide := 1.0 - up if int(course.trees[o + 4]) == 1 else sqrt(maxf(0.0, 1.0 - (2.0 * up - 1.0) ** 2))
	return 1 if off < course.trees[o + 3] * wide else 0


func _in_cup() -> bool:
	return _cup.is_finite() and Vector2(_cup.x - _start.x - _p.x, _cup.z - _start.z - _p.z).length() < CUP_RADIUS * 0.8


func _hole_out() -> void:
	_hit("cup")
	_r.outcome = ShotResult.HOLED


func _splash() -> void:
	_hit("splash")
	_r.outcome = ShotResult.WATER


func _finish() -> ShotResult:
	_p.y = _ground_y(_p) - _start.y
	_r.end = _cup if _r.outcome == ShotResult.HOLED else _world()
	_store()
	_r.points[-1] = _r.end
	_r.total_m = Heading.dist(_start, _r.end)
	_r.end_surface = _course.surface_at(_r.end.x, _r.end.z)
	if _r.outcome == ShotResult.REST and _r.end_surface == Surface.OUT:
		_r.outcome = ShotResult.OUT
	return _r


func _advance(dt: float) -> void:
	_t += dt
	_r.apex_m = maxf(_r.apex_m, _p.y)
	if _t - _sampled >= SAMPLE:
		_store()


func _hit(kind: String) -> void:
	_store()
	_r.hit_times.append(_t)
	_r.hit_kinds.append(kind)


func _store() -> void:
	if _sampled == _t:
		return
	_r.points.append(_world())
	_r.times.append(_t)
	_sampled = _t


func _world() -> Vector3:
	return _start + _p


func _ground_y(p: Vector3) -> float:
	return _course.height_at(_start.x + p.x, _start.z + p.z)


func _normal() -> Vector3:
	return _course.normal_at(_start.x + _p.x, _start.z + _p.z)


## Of the ground just ahead of the ball, where _normal() is smoothed over a height cell.
func _exact_normal() -> Vector3:
	const D := 0.05
	var ahead := Vector2(_v.x, _v.z).limit_length(1.0) * D * 2.0
	var x := _start.x + _p.x + ahead.x
	var z := _start.z + _p.z + ahead.y
	return Vector3(_course.height_at(x - D, z) - _course.height_at(x + D, z), 2.0 * D, _course.height_at(x, z - D) - _course.height_at(x, z + D)).normalized()


func _surface() -> int:
	return _course.surface_at(_start.x + _p.x, _start.z + _p.z)
