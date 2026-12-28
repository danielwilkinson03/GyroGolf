class_name Sight
## What a camera can see on a course: clear of the ground, clear of trees, clear line to the ball.
## Pure functions on CourseData, safe on any thread.

const GROUND_CLEARANCE := 0.35


## Bottom of a tree's crown, as a share of its height.
static func _crown_base(kind: int) -> float:
	match kind:
		1, 3: return 0.03       # conifer, bush: leaves almost to the ground
		2: return 0.7           # palm
		4: return 0.45          # tall pine
	return 0.22


static func in_tree(course: CourseData, p: Vector3, margin := 0.6) -> bool:
	return tree_top(course, p, margin) > -INF


## Top of the tree that `p` is inside of, or -INF.
static func tree_top(course: CourseData, p: Vector3, margin := 0.6) -> float:
	var top := -INF
	for i in course.trees_near(p.x, p.z):
		var o := i * CourseData.TREE_STRIDE
		var x := course.trees[o]
		var z := course.trees[o + 1]
		var d := Vector2(p.x - x, p.z - z).length()
		if d > course.trees[o + 3] + margin:
			continue
		var base := course.height_at(x, z)
		var h := course.trees[o + 2]
		var y := p.y - base
		if y < h + margin and (d < 0.3 + margin or y > h * _crown_base(int(course.trees[o + 4])) - margin):
			top = maxf(top, base + h)
	return top


## Lowest height at which a camera above (p.x, p.z) is out of the ground and any tree.
static func lift(course: CourseData, p: Vector3) -> Vector3:
	p.y = maxf(p.y, course.height_at(p.x, p.z) + GROUND_CLEARANCE)
	var top := tree_top(course, p)
	if top > -INF:
		p.y = top + 1.0
	return p


static func clear(course: CourseData, from: Vector3, to: Vector3) -> bool:
	return not _ground_blocks(course, from, to) and not _tree_blocks(course, from, to)


static func _ground_blocks(course: CourseData, from: Vector3, to: Vector3) -> bool:
	var steps := clampi(ceili(from.distance_to(to) / 2.0), 2, 60)
	for i in range(1, steps):
		var p := from.lerp(to, float(i) / steps)
		if p.y < course.height_at(p.x, p.z):
			return true
	return false


static func _tree_blocks(course: CourseData, from: Vector3, to: Vector3) -> bool:
	var seen := {}
	var steps := maxi(1, ceili(Heading.dist(from, to) / 8.0))
	for s in steps + 1:
		var p := from.lerp(to, float(s) / steps)
		for i in course.trees_near(p.x, p.z):
			if seen.has(i):
				continue
			seen[i] = true
			if _hits_tree(course, i, from, to):
				return true
	return false


## Crown as an ellipsoid, trunk as a thin upright post.
static func _hits_tree(course: CourseData, i: int, from: Vector3, to: Vector3) -> bool:
	var o := i * CourseData.TREE_STRIDE
	var x := course.trees[o]
	var z := course.trees[o + 1]
	var h := course.trees[o + 2]
	var ground := course.height_at(x, z)
	var low := h * _crown_base(int(course.trees[o + 4]))
	var radii := Vector3(course.trees[o + 3], (h - low) * 0.5, course.trees[o + 3])
	var center := Vector3(x, ground + (h + low) * 0.5, z)
	var a := (from - center) / radii
	var b := (to - center) / radii
	if Geometry3D.get_closest_point_to_segment(Vector3.ZERO, a, b).length() < 1.0:
		return true
	var flat := Geometry2D.get_closest_point_to_segment(Vector2(x, z), Vector2(from.x, from.z), Vector2(to.x, to.z))
	if flat.distance_to(Vector2(x, z)) > 0.25:
		return false
	var whole := Vector2(from.x, from.z).distance_to(Vector2(to.x, to.z))
	var share := Vector2(from.x, from.z).distance_to(flat) / maxf(whole, 0.001)
	return lerpf(from.y, to.y, share) < ground + low
