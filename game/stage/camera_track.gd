class_name CameraTrack
extends RefCounted
## One continuous camera take, worked out in advance: position, direction and zoom at 30 points a
## second. Planning ahead keeps it smooth at any frame rate and lets tests check every moment.

const STEP := 1.0 / 30.0
## How far from the centre the ball may drift, as a share of the vertical field of view.
const FRAME := 0.36

var start := 0.0
var pos := PackedVector3Array()
var dir := PackedVector3Array()
var fov := PackedFloat32Array()


func end() -> float:
	return start + (pos.size() - 1) * STEP


## Returns {pos, dir, fov} at time t, held at both ends.
func at(t: float) -> Dictionary:
	var f := clampf((t - start) / STEP, 0.0, pos.size() - 1.0)
	var i := mini(int(f), pos.size() - 1)
	var j := mini(i + 1, pos.size() - 1)
	f -= i
	return { pos = pos[i].lerp(pos[j], f), dir = dir[i].lerp(dir[j], f).normalized(), fov = lerpf(fov[i], fov[j], f) }


## Smooths the panning like a camera operator, then makes sure `subject` never leaves the picture.
func finish(subject: PackedVector3Array, pan_seconds: float) -> void:
	dir = smooth(dir, pan_seconds)
	fov = smooth_floats(fov, 0.5)
	for i in dir.size():
		dir[i] = keep_in_frame(dir[i].normalized(), subject[i] - pos[i], fov[i])


static func keep_in_frame(look: Vector3, to_subject: Vector3, p_fov: float) -> Vector3:
	var want := to_subject.normalized()
	var limit := deg_to_rad(p_fov) * FRAME
	var off := look.angle_to(want)
	return want.slerp(look, limit / off) if off > limit else look


## Three passes of a moving average: no jerks and no overshoot. The ends are held.
static func smooth(values: PackedVector3Array, seconds: float) -> PackedVector3Array:
	var r := roundi(seconds / STEP / 2.0)
	var n := values.size()
	if r < 1 or n < 3:
		return values
	for pass_index in 3:
		var out := PackedVector3Array()
		out.resize(n)
		var sum := Vector3.ZERO
		for k in range(-r, r + 1):
			sum += values[clampi(k, 0, n - 1)]
		for i in n:
			out[i] = sum / (2 * r + 1)
			sum += values[mini(i + r + 1, n - 1)] - values[maxi(i - r, 0)]
		values = out
	return values


static func smooth_floats(values: PackedFloat32Array, seconds: float) -> PackedFloat32Array:
	var v := PackedVector3Array()
	for f in values:
		v.append(Vector3(f, 0, 0))
	var out := PackedFloat32Array()
	for p in smooth(v, seconds):
		out.append(p.x)
	return out
