class_name CrowdPlan
extends RefCounted
## Where the grandstands, ropes and people of one green go. Decoration only: everything stays clear of the green, of
## every line of play and of anything that is not plain rough. Pure functions, so tests can check them.

## The model in art/items/grandstand.py. Keep them equal.
const STAND_WIDTH := 12.0
const ROWS := 7
const FIRST_FLOOR := 0.75
const RISE := 0.40
const DEPTH := 0.80
const AISLE := 1.2
const SEAT_GAP := 0.58
const STAND_DEPTH := ROWS * DEPTH

const FROM_GREEN := 13.0      ## metres between the edge of the green and the first spectators
const FROM_PLAY := 17.0       ## and from the line to the flag of any hole
const ROPE_STEP := 3.0
const STANDS := 2
const MOST := 330             ## people around one green


## The holes with a crowd: the last two of the round, and the ninth of a full one. `order` is the holes as they are played.
static func has_crowd(order: PackedInt32Array, number: int) -> bool:
	var place := order.rfind(number) + 1
	return place > 0 and (place == order.size() or (place == order.size() - 1 and order.size() >= 6) or (place == 9 and order.size() >= 18))


## stands: [{at: Vector3, facing: Vector2}], ropes: [Transform3D], people: [{at: Vector3, facing: Vector2, seat: bool, stand: int}].
## `others` are things that already stand there: x, z and radius.
static func plan(course: CourseData, hole: HoleData, others: PackedVector3Array) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(course.id) + hole.number * 977
	var out := { stands = [], ropes = [], people = [] }
	var green := _green(course, hole.pin)
	if green.is_empty():
		return out
	var middle := Vector2.ZERO
	for p in green:
		middle += p / green.size()
	var approach := (hole.line[-1] - hole.line[-2]).normalized()
	_stands(course, hole, green, middle, approach, others, out)
	_standing(course, others, green, middle, approach, rng, out)
	for i in out.stands.size():
		_seat(out.stands[i], i, rng, out)
	return out


static func _green(course: CourseData, pin: Vector2) -> PackedVector2Array:
	var best := PackedVector2Array()
	var nearest := 30.0
	for area in course.areas:
		if area.surface != Surface.GREEN:
			continue
		var ring: PackedVector2Array = area.rings[0]
		if ring.size() < 3:
			continue
		var away := 0.0 if Geometry2D.is_point_in_polygon(pin, ring) else _edge(ring, pin)
		if away < nearest:
			nearest = away
			best = ring
	return best


static func _edge(ring: PackedVector2Array, p: Vector2) -> float:
	var best := INF
	for i in ring.size():
		best = minf(best, Geometry2D.get_closest_point_to_segment(p, ring[i], ring[(i + 1) % ring.size()]).distance_to(p))
	return best


## Metres from the middle, in this direction, to the first place clear of the green.
static func _reach(green: PackedVector2Array, middle: Vector2, way: Vector2) -> float:
	var r := 6.0
	while r < 70.0 and (Geometry2D.is_point_in_polygon(middle + way * r, green) or _edge(green, middle + way * r) < FROM_GREEN):
		r += 1.0
	return r


## Behind the green and on its sides, never on the side the ball comes from.
static func _stands(course: CourseData, hole: HoleData, green: PackedVector2Array, middle: Vector2, approach: Vector2, others: PackedVector3Array, out: Dictionary) -> void:
	var taken: Array[float] = []
	for turn: float in [0.35, -0.35, 0.0, 0.75, -0.75, 1.15, -1.15, 1.6, -1.6]:
		if out.stands.size() >= STANDS:
			return
		if taken.any(func(other: float) -> bool: return absf(other - turn) < 0.65):
			continue
		var way := approach.rotated(turn)
		var first := _reach(green, middle, way)
		for more in range(0, 13, 3):
			var at := middle + way * (first + more)
			var facing := (hole.pin - at).normalized()
			var level := _stand_level(course, others, at, facing)
			if is_finite(level):
				out.stands.append({ at = Vector3(at.x, level, at.y), facing = facing })
				taken.append(turn)
				break


## The height for a stand's front edge, or NAN where it does not fit.
static func _stand_level(course: CourseData, others: PackedVector3Array, at: Vector2, facing: Vector2) -> float:
	var across := facing.orthogonal()
	var low := INF
	var high := -INF
	for v in range(-1, 8, 2):
		for u in range(-7, 8, 2):
			var p := at + across * u - facing * v
			if not _is_free(course, others, p, 1.5):
				return NAN
			var y := course.height_at(p.x, p.y)
			low = minf(low, y)
			high = maxf(high, y)
	# The skirt reaches 2.5 m down, and nobody's feet may be in a bank.
	return high - 0.1 if high - low < 2.2 else NAN


static func _is_free(course: CourseData, others: PackedVector3Array, p: Vector2, room: float) -> bool:
	if not Scatter.inside(course, p) or course.surface_at(p.x, p.y) not in [Surface.ROUGH, Surface.DEEP_ROUGH, Surface.OUT]:
		return false
	for o in others:
		if Vector2(o.x, o.y).distance_to(p) < o.z:
			return false
	for i in course.trees_near(p.x, p.y):
		var o := i * CourseData.TREE_STRIDE
		# People stand under a tall crown, but not in a bush.
		var clear := room if course.trees[o + 2] > 7.0 and course.trees[o + 4] in [0.0, 2.0, 4.0] else course.trees[o + 3] + 0.4
		if Vector2(course.trees[o], course.trees[o + 1]).distance_to(p) < clear:
			return false
	return Scatter.from_play(course, p) >= FROM_PLAY


static func in_stand(stand: Dictionary, p: Vector2, margin: float) -> bool:
	var d := p - Vector2(stand.at.x, stand.at.z)
	var facing: Vector2 = stand.facing
	return absf(d.dot(facing.orthogonal())) < STAND_WIDTH * 0.5 + margin and d.dot(facing) < 1.0 + margin and d.dot(facing) > -STAND_DEPTH - margin


## A rope follows the edge of the green at a distance, with people two or three deep behind it.
static func _standing(course: CourseData, others: PackedVector3Array, green: PackedVector2Array, middle: Vector2, approach: Vector2, rng: RandomNumberGenerator, out: Dictionary) -> void:
	var before := Vector2.INF
	var turn := -2.1
	while turn < 2.1:
		var way := approach.rotated(turn)
		var r := _reach(green, middle, way)
		var at := middle + way * r
		turn += ROPE_STEP / r
		var free: bool = _is_free(course, others, at, 0.6) and course.normal_at(at.x, at.y).y > 0.9
		free = free and not out.stands.any(func(s: Dictionary) -> bool: return in_stand(s, at, 1.5))
		if not free:
			before = Vector2.INF
			continue
		if before.is_finite() and before.distance_to(at) < 5.0:
			out.ropes.append(_rope(course, before, at))
			var span := at - before
			var back := span.orthogonal().normalized()
			if back.dot(way) < 0.0:
				back = -back
			for row in 3:
				var p := before + span * rng.randf_range(0.0, 0.15) + back * (0.75 + row * 0.8)
				var left := span.length()
				while left > 0.3:
					var spot := p + back * rng.randf_range(-0.15, 0.2)
					if rng.randf() < [0.85, 0.6, 0.3][row] and out.people.size() < MOST - 90 * out.stands.size() and _is_free(course, others, spot, 0.8) \
							and not out.stands.any(func(s: Dictionary) -> bool: return in_stand(s, spot, 0.5)):
						out.people.append({ at = course.ground(spot.x, spot.y), facing = -back, seat = false, stand = -1 })
					var step := rng.randf_range(0.62, 1.1)
					p += span.normalized() * step
					left -= step
		before = at


## The model is a post with three metres of rope towards -z; stretch it to reach the next post.
static func _rope(course: CourseData, from: Vector2, to: Vector2) -> Transform3D:
	var a := course.ground(from.x, from.y)
	var b := course.ground(to.x, to.y)
	var side := Vector3.UP.cross(b - a).normalized()
	return Transform3D(Basis(-side, Vector3.UP, (a - b) / ROPE_STEP), a)


static func _seat(stand: Dictionary, index: int, rng: RandomNumberGenerator, out: Dictionary) -> void:
	var facing: Vector2 = stand.facing
	var across := facing.orthogonal()
	for row in ROWS:
		var u := -STAND_WIDTH * 0.5 + 0.4
		while u < STAND_WIDTH * 0.5 - 0.35:
			if absf(u) > AISLE * 0.5 + 0.25 and rng.randf() < 0.78 and out.people.size() < MOST:
				var p := Vector2(stand.at.x, stand.at.z) + across * u - facing * (row * DEPTH + 0.47)
				out.people.append({ at = Vector3(p.x, stand.at.y + FIRST_FLOOR + row * RISE, p.y), facing = facing, seat = true, stand = index })
			u += SEAT_GAP + rng.randf_range(0.0, 0.05)
