class_name SwingTrack
extends RefCounted
## Follows one possible swing from one address pose. Internal to SwingDetector.
##
## Everything is measured in the "address frame": the phone's own axes at the moment it was held
## still. The shaft is the phone's y axis, so at address it is +y. The target line is the opposite of
## the takeaway, which makes the result independent of how the phone is turned in the hands.

enum Phase { WAIT, BACK, DOWN, STRUCK, FAILED }

## Rotation (rad) that ends the wait at address, the shortest backswing that is not a waggle, how far
## past the ball counts as going through it, and the slowest strike (rad/s).
const FULL := { lift_off = 0.2, min_back = 0.45, follow = 0.12, min_speed = 2.5 }
const PUTT := { lift_off = 0.04, min_back = 0.12, follow = 0.02, min_speed = 0.7 }
## A real backswing takes longer than this; a flick of the wrists does not.
const MIN_BACK_MS := 200.0
const MAX_SWING_MS := 6000.0
## Shaft angle below horizontal at address, for recordings without acceleration.
const USUAL_SHAFT_ANGLE := deg_to_rad(50.0)

var phase := Phase.WAIT
var fail_reason := ""
var result: SwingResult
## Shaft angle travelled from address in the swing plane, and its largest value (rad).
var angle := 0.0
var top := 0.0
var speed := 0.0            ## shaft rotation now, rad/s
var lift_deg := 0.0         ## how much higher the shaft was at impact than at address

var _limits: Dictionary
var _profile: SwingProfile
var _putting: bool
var _up: Vector3            ## zero when gravity is unknown
var _pose := Quaternion.IDENTITY
var _axis := Vector3.ZERO   ## the backswing turns around this
var _target := Vector3.ZERO
var _out := Vector3.ZERO    ## away from the player, level
var _offset := 0.0          ## shaft position along the target line, 0 = as at address
var _peak := 0.0
var _start_t := 0.0
var _top_t := 0.0
var _last_t := 0.0
## The backswing so far, to find where it began once its top is known.
var _times := PackedFloat64Array()
var _shafts := PackedVector3Array()
var _speeds := PackedFloat32Array()
var _poses: Array[Quaternion] = []
var _strike_t := 0.0


func _init(profile: SwingProfile, putting: bool, up: Vector3) -> void:
	_profile = profile
	_putting = putting
	_limits = PUTT if putting else FULL
	_up = up


## True once this is more than a waggle.
func is_swinging() -> bool:
	return phase == Phase.DOWN or (phase == Phase.BACK and top >= _limits.min_back)


## `gyro` is the mean rotation rate (rad/s, phone axes) over the `dt` seconds that end at `t` (ms).
func step(t: float, dt: float, gyro: Vector3) -> void:
	var before := _pose
	var turn := gyro * dt
	if turn.length() > 1e-9:
		_pose = (_pose * Quaternion(turn.normalized(), turn.length())).normalized()
	var shaft := _pose * Vector3.UP
	var spin := _pose * gyro
	spin -= shaft * spin.dot(shaft)  # rolling the phone about the shaft does not move the club head
	speed = spin.length()
	_remember(t, shaft)
	match phase:
		Phase.WAIT:
			if shaft.angle_to(Vector3.UP) > _limits.lift_off:
				phase = Phase.BACK
				_axis = Vector3.UP.cross(shaft).normalized()
				angle = shaft.angle_to(Vector3.UP)
				top = angle
				_top_t = t
		Phase.BACK:
			angle += spin.dot(_axis) * dt
			if angle > top:
				top = angle
				_top_t = t
			elif top < _limits.min_back and shaft.angle_to(Vector3.UP) < _limits.lift_off * 0.7:
				phase = Phase.WAIT
			elif top >= _limits.min_back and top - angle > maxf(0.03, top * 0.12):
				_start_down()
		Phase.DOWN:
			angle += spin.dot(_axis) * dt
			if angle > top:  # a pause or a second hinge near the top, not the downswing yet
				phase = Phase.BACK
				result = null  # a waggle that only just reached the ball
				top = angle
				_top_t = t
				return
			if result == null:
				_peak = maxf(_peak, speed)
			var offset := (shaft - Vector3.UP).dot(_target)
			if result == null and _offset < 0.0 and offset >= 0.0 and shaft.y > 0.0:
				var f := _offset / (_offset - offset)
				_strike(_last_t + (t - _last_t) * f, before.slerp(_pose, f), gyro)
			_offset = offset
			if result and phase == Phase.DOWN and offset > _limits.follow:
				phase = Phase.STRUCK
	_last_t = t
	if phase in [Phase.BACK, Phase.DOWN] and t - _start_time() > MAX_SWING_MS:
		_fail("Took too long to come back to the ball")


## The whole movement once the ball is struck, for the swing coach's replay: `times` (ms) and phone
## `poses` in the address frame, when it began, turned and struck (ms), and the directions `up`,
## `target` and `out`. Calling step() after the strike adds the follow-through.
func recording() -> Dictionary:
	return { times = _times, poses = _poses, start_t = _start_t, top_t = _top_t, strike_t = _strike_t, up = _up, target = _target, out = _out }


func _fail(reason: String) -> void:
	phase = Phase.FAILED
	fail_reason = reason


func _start_time() -> float:
	return _start_t if phase == Phase.DOWN else _times[0]


func _remember(t: float, shaft: Vector3) -> void:
	# While waiting only the last moments matter, and waiting can last minutes.
	if phase == Phase.WAIT and _times.size() >= 400:
		_times = _times.slice(200)
		_shafts = _shafts.slice(200)
		_speeds = _speeds.slice(200)
		_poses = _poses.slice(200)
	_times.append(t)
	_shafts.append(shaft)
	_speeds.append(speed)
	_poses.append(_pose)


## The top is known: find where the takeaway began and which way it went.
func _start_down() -> void:
	# Walk from the top back to the ball, so a fidget before the takeaway does not count.
	var i := _times.bsearch(_top_t)
	while i > 0 and _off_ball(i) > minf(0.5, top * 0.6):
		i -= 1
	var away := _shafts[i + 1]
	# The takeaway began where the club was closest to the ball or hardly moving.
	var near: float = _limits.lift_off * 0.5
	var quickest := 0.0
	while i > 0 and (_off_ball(i) > near or (_speeds[i] > quickest * 0.2 and _off_ball(i - 1) <= _off_ball(i))):
		quickest = maxf(quickest, _speeds[i])
		i -= 1
	_start_t = _times[i]
	if _top_t - _start_t < MIN_BACK_MS:
		_fail("Too quick to count as a swing")
		return
	away.y = 0.0
	_target = -away.normalized()
	var hand := -1.0 if _profile.left_handed else 1.0
	if _up == Vector3.ZERO:
		_out = _target.cross(Vector3.UP) * -hand
		_up = Vector3.UP * -sin(USUAL_SHAFT_ANGLE) + _out * cos(USUAL_SHAFT_ANGLE)
	_target = (_target - _up * _target.dot(_up)).normalized()
	_out = _target.cross(_up) * hand
	_offset = (_pose * Vector3.UP - Vector3.UP).dot(_target)
	_peak = 0.0
	phase = Phase.DOWN


func _off_ball(i: int) -> float:
	return _shafts[i].angle_to(Vector3.UP)


## The shaft is back where it was at address: this is the moment of impact.
func _strike(t: float, pose: Quaternion, gyro: Vector3) -> void:
	if _peak < _limits.min_speed:
		_fail("Too gentle to count as a swing")
		return
	_strike_t = t
	var shaft := pose * Vector3.UP
	var head := (pose * gyro).cross(shaft)
	var face := pose * _target
	lift_deg = rad_to_deg(asin(clampf(shaft.dot(_up), -1.0, 1.0)) - asin(clampf(_up.y, -1.0, 1.0)))
	result = SwingResult.new()
	result.putt = _putting
	result.omega = _peak
	result.power = _peak / (SwingProfile.PUTT_OMEGA if _putting else _profile.full_omega)
	result.face_deg = _heading(face)
	result.path_deg = _heading(head)
	var usual_lift := 0.0
	if not _putting:
		result.face_deg -= _profile.face_bias_deg
		result.path_deg -= _profile.path_bias_deg
		usual_lift = _profile.lift_bias_deg * minf(result.power, 1.0)
	result.strike = 1.0 - smoothstep(4.0, 30.0, absf(lift_deg - usual_lift))
	result.tempo = (_top_t - _start_t) / maxf(t - _top_t, 1.0)
	result.back_angle_deg = rad_to_deg(top)


## Level direction compared with the target line, + = away from the player.
func _heading(v: Vector3) -> float:
	return rad_to_deg(atan2(v.dot(_out), v.dot(_target)))
