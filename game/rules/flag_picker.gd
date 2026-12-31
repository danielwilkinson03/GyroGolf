class_name FlagPicker
## Moves the flag around the green from round to round, only to places a real greenkeeper would use.

## Clear green all around the flag. The Rules' advice to committees is at least four paces.
const EDGE_M := 4.0
## Steepest ground within a club-length of the flag, metres of rise per metre. The course's own
## smoothed heights are used, so what is checked is what the ball rolls on.
const MAX_SLOPE := 0.03
## Shared greens carry two flags, so stay on this hole's part.
const REACH_M := 25.0
const TRIES := 400


## The same course, hole and seed give the same place on every phone. hole.pin if nowhere suits.
static func pick(course: CourseData, hole: HoleData, seed_value: int) -> Vector2:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([course.id, hole.number, seed_value])
	for i in TRIES:
		var p := hole.pin + Vector2(rng.randf_range(-REACH_M, REACH_M), rng.randf_range(-REACH_M, REACH_M))
		if p.distance_to(hole.pin) <= REACH_M and suits(course, p) and _same_green(course, hole, p):
			return p
	return hole.pin


## Flat enough and away from the edge.
static func suits(course: CourseData, p: Vector2) -> bool:
	if course.surface_at(p.x, p.y) != Surface.GREEN:
		return false
	for i in 16:
		var way := Vector2.from_angle(i * TAU / 16.0)
		for far: float in [EDGE_M, EDGE_M * 0.5]:
			if course.surface_at(p.x + way.x * far, p.y + way.y * far) != Surface.GREEN:
				return false
	for i in 9:
		var at := p + (Vector2.from_angle(i * TAU / 8.0) if i < 8 else Vector2.ZERO)
		var up := course.normal_at(at.x, at.y)
		if Vector2(up.x, up.z).length() > MAX_SLOPE * up.y:
			return false
	return true


static func _same_green(course: CourseData, hole: HoleData, p: Vector2) -> bool:
	for other in course.holes:
		if other.number != hole.number and p.distance_to(other.pin) < maxf(p.distance_to(hole.pin), 2.0 * EDGE_M):
			return false
	var steps := ceili(p.distance_to(hole.pin))
	for i in range(1, steps):
		var q := hole.pin.lerp(p, float(i) / steps)
		if course.surface_at(q.x, q.y) != Surface.GREEN:
			return false
	return true
