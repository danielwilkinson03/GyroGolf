class_name HoleData
extends Dto
## x/z ground positions as Vector2(x, z).

var number := 1
var par := 4
var stroke_index := 0         ## 0 = unknown
var name := ""
var tees := PackedVector2Array() ## back tee first, always at least one
var pin := Vector2.ZERO
var line := PackedVector2Array() ## tee to green, always at least two points
var length_m := 0.0


## Holes have different numbers of tees, so back, middle and front (0, 1, 2) mean different ones.
func tee_for(choice: int) -> int:
	return [0, tees.size() / 2, tees.size() - 1][clampi(choice, 0, 2)]


## The point of the line to aim for from here: the first bend that isn't behind.
func next_from(at: Vector2) -> int:
	var i := 1
	while i < line.size() - 1 and (at - line[i]).dot(line[i + 1] - line[i]) > 0.0:
		i += 1
	return i


## How long the hole plays from here, along its line, as scorecards measure it.
func length_from(at: Vector2) -> float:
	var next := next_from(at)
	var out := at.distance_to(line[next])
	for i in range(next, line.size() - 1):
		out += line[i].distance_to(line[i + 1])
	return out
