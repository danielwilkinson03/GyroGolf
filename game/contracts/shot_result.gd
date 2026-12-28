class_name ShotResult
extends Dto
## A simulated shot, from strike to rest. Everything drawn afterwards comes from this.

enum { REST = 0, WATER = 1, OUT = 2, HOLED = 3 }

## Ball centre positions at the matching `times` (seconds from impact). First = start, last = end.
var points := PackedVector3Array()
var times := PackedFloat32Array()
var outcome := REST
var end := Vector3.ZERO
## Surface at `end` (see Surface).
var end_surface := Surface.FAIRWAY
## First touchdown, and when.
var landing := Vector3.ZERO
var landing_t := 0.0
## Times the ball hit something, with what: bounce, tree, sand, splash, cup, flag. For sound and effects.
var hit_times := PackedFloat32Array()
var hit_kinds := PackedStringArray()
var carry_m := 0.0
var total_m := 0.0
var apex_m := 0.0
var launch := Launch.new()


func duration() -> float:
	return times[-1] if times.size() else 0.0


func position_at(t: float) -> Vector3:
	if points.is_empty():
		return end
	var i := times.bsearch(t)
	if i <= 0:
		return points[0]
	if i >= points.size():
		return points[-1]
	return points[i - 1].lerp(points[i], inverse_lerp(times[i - 1], times[i], t))
