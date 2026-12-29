class_name FlagPicker
## Other places for the flag on a hole's green. The same seed gives the same place on every phone.
## STUB: group 7.


static func pick(_course: CourseData, hole: HoleData, _seed: int) -> Vector2:
	return hole.pin
