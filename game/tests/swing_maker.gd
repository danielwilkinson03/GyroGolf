class_name SwingMaker
extends RefCounted
## Makes motion samples of a swing with a known face and path, for tests. It moves a real 3D phone:
## up is +y, the target is +x, a right-handed player faces +z.

const HZ := 200.0

var speed := 22.0           ## shaft rotation at impact, rad/s
var back := 2.6             ## backswing, rad
var back_s := 0.8
var face_deg := 0.0
var path_deg := 0.0
var left_handed := false
var grip_deg := 0.0         ## phone turned about the shaft in the hands
var shaft_deg := 50.0       ## shaft below horizontal at address
var takeaway_deg := 0.0     ## swing plane turned about the shaft
var roll_back := 1.4        ## forearm roll during the backswing, rad
var pause_s := 0.0          ## at the top
var follow := 1.5           ## rad past the ball
var hold_s := 0.7
var end_s := 1.5            ## still at the finish
var stop_at := -INF         ## stop dead when the club is this far (rad) from the ball coming down
var noise := 0.02
var gravity := true
var start_ms := 312345678.0 ## the phone's clock, which is never near 0

var _frames: Array[Vector3] = []  ## swing angle, roll, how much of the path has been applied


func samples() -> PackedFloat64Array:
	_plan()
	var out := PackedFloat64Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in range(1, _frames.size() - 1):
		var delta := (_pose(_frames[i - 1]).inverse() * _pose(_frames[i + 1])).normalized()
		if delta.w < 0.0:
			delta = -delta
		var gyro := Vector3(delta.x, delta.y, delta.z) * 2.0 * HZ / 2.0
		gyro += Vector3(rng.randfn(), rng.randfn(), rng.randfn()) * noise
		var accel := _pose(_frames[i]).inverse() * Vector3(0, 9.81, 0) if gravity else Vector3.ZERO
		out.append_array(PackedFloat64Array([start_ms + i * 1000.0 / HZ, gyro.x, gyro.y, gyro.z, accel.x, accel.y, accel.z]))
	return out


func _plan() -> void:
	_frames.clear()
	_stay(hold_s, Vector3.ZERO)
	for i in int(back_s * HZ):
		var a := back * 0.5 * (1.0 - cos(PI * i / (back_s * HZ)))
		_frames.append(Vector3(a, roll_back * a / back, 0))
	_stay(pause_s, Vector3(back, roll_back, 0))
	var down_s := 3.0 * back / speed
	var t := 0.0
	var a := back
	while a > -follow:
		t += 1.0 / HZ
		# Speeding up to the ball, then slowing down evenly.
		if t < down_s:
			a = back * (1.0 - pow(t / down_s, 3.0))
		else:
			var left := 1.0 - (t - down_s) * speed / (2.0 * follow)
			if left <= 0.0:
				break
			a = -follow * (1.0 - left * left)
		if a < stop_at:
			break
		_frames.append(Vector3(a, roll_back * a / back, smoothstep(0.0, 0.5, t / down_s)))
	_stay(end_s, _frames[-1])


func _stay(seconds: float, frame: Vector3) -> void:
	for i in int(seconds * HZ):
		_frames.append(frame)


func _pose(frame: Vector3) -> Quaternion:
	var hand := -1.0 if left_handed else 1.0
	var outward := Vector3(0, 0, hand)
	var lie := deg_to_rad(shaft_deg)
	var shaft := Vector3.DOWN * sin(lie) + outward * cos(lie)
	var path := deg_to_rad(path_deg) * frame.z
	# The club head's direction at the ball: level heading `path`, at a right angle to the shaft.
	var head := Vector3.RIGHT * cos(path) + outward * sin(path) + Vector3.UP * sin(path) / tan(lie)
	var swing := Quaternion(Quaternion(shaft, deg_to_rad(takeaway_deg)) * shaft.cross(head).normalized(), -frame.x)
	var twist := atan(tan(deg_to_rad(face_deg)) / shaft.cross(Vector3.RIGHT).dot(outward))
	var roll := Quaternion(shaft, twist * frame.z + hand * frame.y)
	var address := Quaternion(Basis(shaft.cross(Vector3.RIGHT), shaft, Vector3.RIGHT))
	return swing * roll * address * Quaternion(Vector3.UP, deg_to_rad(grip_deg))
