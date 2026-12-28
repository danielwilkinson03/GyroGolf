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
