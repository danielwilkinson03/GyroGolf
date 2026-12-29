class_name SwingPath
extends Dto
## How the club turned during one swing, for the replay. Directions are as the player sees them, the
## same for left- and right-handers: x away from the player, y up, z away from the target.
## The phone measures how the club turns, not where the hands are, so the replay's path is approximate.

const BEFORE_S := 0.25                 ## shown before the takeaway
const FOLLOW_S := 0.8                  ## shown after the ball
## Every sample close to the ball, where the club is fast; fewer elsewhere, to keep the file small.
const FAST_S := 0.35
const SLOW_STEP_S := 0.015
const MAX_POINTS := 1500

var times := PackedFloat32Array()      ## seconds from impact
var shafts := PackedVector3Array()     ## grip to club head
var faces := PackedVector3Array()      ## where the face points
var top_t := 0.0


static func from_track(track: SwingTrack) -> SwingPath:
	var r := track.recording()
	var path := SwingPath.new()
	path.top_t = (r.top_t - r.strike_t) / 1000.0
	var from: float = (r.start_t - r.strike_t) / 1000.0 - BEFORE_S
	var last := -INF
	for i: int in r.times.size():
		var t: float = (r.times[i] - r.strike_t) / 1000.0
		if t < from or t > FOLLOW_S or (absf(t) > FAST_S and t - last < SLOW_STEP_S):
			continue
		last = t
		path.times.append(t)
		path.shafts.append(_seen(r.poses[i] * Vector3.UP, r))
		path.faces.append(_seen(r.poses[i] * r.target, r))
	return path


static func _seen(v: Vector3, r: Dictionary) -> Vector3:
	return Vector3(v.dot(r.out), v.dot(r.up), -v.dot(r.target))


## False for a path from a damaged file.
func usable() -> bool:
	if times.size() < 10 or times.size() > MAX_POINTS or shafts.size() != times.size() or faces.size() != times.size():
		return false
	if not is_finite(top_t) or top_t >= 0.0 or times[0] >= top_t or times[-1] < 0.0:
		return false
	for i in times.size():
		if not is_finite(times[i]) or (i > 0 and times[i] <= times[i - 1]) \
				or not _is_direction(shafts[i]) or not _is_direction(faces[i]):
			return false
	return true


static func _is_direction(v: Vector3) -> bool:
	return v.is_finite() and absf(v.length() - 1.0) < 0.05


## Index of the point at `t`, as a whole number and a fraction toward the next.
func at(t: float) -> float:
	var i := clampi(times.bsearch(t), 1, times.size() - 1)
	return i - 1 + clampf(inverse_lerp(times[i - 1], times[i], t), 0.0, 1.0)
