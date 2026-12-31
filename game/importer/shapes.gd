class_name Shapes
## Polygon helpers for the importer. A shape is rings: rings[0] outside, the rest holes in it.


static func bounds(points: PackedVector2Array) -> Rect2:
	var a := Vector2.INF
	var b := -Vector2.INF
	for p in points:
		a = a.min(p)
		b = b.max(p)
	return Rect2(a, b - a) if points.size() else Rect2()


static func area(ring: PackedVector2Array) -> float:
	var s := 0.0
	var prev := ring[-1]
	for p in ring:
		s += prev.cross(p)
		prev = p
	return absf(s) * 0.5


static func contains(rings: Array, p: Vector2) -> bool:
	if not Geometry2D.is_point_in_polygon(p, rings[0]):
		return false
	for i in range(1, rings.size()):
		if Geometry2D.is_point_in_polygon(p, rings[i]):
			return false
	return true


## Distance from `p` to the outline.
static func edge_distance(ring: PackedVector2Array, p: Vector2) -> float:
	var best := INF
	var prev := ring[-1]
	for q in ring:
		best = minf(best, p.distance_squared_to(Geometry2D.get_closest_point_to_segment(p, prev, q)))
		prev = q
	return sqrt(best)


static func line_distance(line: PackedVector2Array, p: Vector2) -> float:
	var best := INF
	for i in line.size() - 1:
		best = minf(best, p.distance_squared_to(Geometry2D.get_closest_point_to_segment(p, line[i], line[i + 1])))
	return sqrt(best)


static func line_length(line: PackedVector2Array) -> float:
	var l := 0.0
	for i in line.size() - 1:
		l += line[i].distance_to(line[i + 1])
	return l


static func point_along(line: PackedVector2Array, distance: float) -> Vector2:
	for i in line.size() - 1:
		var d := line[i].distance_to(line[i + 1])
		if distance <= d and d > 0.0:
			return line[i].lerp(line[i + 1], maxf(distance, 0.0) / d)
		distance -= d
	return line[-1]


## The point furthest from any edge: a safe spot for a pin or a tee marker in any shape.
static func deepest_point(rings: Array) -> Vector2:
	var box := bounds(rings[0])
	var step := maxf(1.0, maxf(box.size.x, box.size.y) / 24.0)
	var best := box.get_center()
	var best_d := -1.0
	var z := box.position.y + step * 0.5
	while z < box.end.y:
		var x := box.position.x + step * 0.5
		while x < box.end.x:
			var p := Vector2(x, z)
			if contains(rings, p):
				var d := edge_distance(rings[0], p)
				if d > best_d:
					best_d = d
					best = p
			x += step
		z += step
	return best


## Rounds the corners of a hand-drawn outline and drops duplicate points.
static func smooth(ring: PackedVector2Array, max_cut: float) -> PackedVector2Array:
	var out := ring
	for pass_i in 2:
		var next := PackedVector2Array()
		for i in out.size():
			var a := out[i]
			var b := out[(i + 1) % out.size()]
			var d := a.distance_to(b)
			if d < 0.4:
				continue
			var k := minf(0.25, max_cut / d)
			next.append(a.lerp(b, k))
			next.append(b.lerp(a, k))
		if next.size() < 3:
			return ring
		out = next
	return out


## `rings` with `cut` removed: zero or more shapes. Rings of a shape never overlap each other, so a
## hole the cut touches is joined to it first.
static func subtract(rings: Array, cut: PackedVector2Array) -> Array[Array]:
	var outers: Array[Array] = []
	var inners: Array[PackedVector2Array] = []
	var pockets: Array[Array] = []
	for i in range(1, rings.size()):
		var union := Geometry2D.merge_polygons(cut, rings[i])
		var joined := union.filter(func(p: PackedVector2Array) -> bool: return not Geometry2D.is_polygon_clockwise(p))
		if joined.size() == 1:
			cut = joined[0]
			# Ground shut in between the two is still part of the shape.
			for pocket in union:
				if Geometry2D.is_polygon_clockwise(pocket) and area(pocket) > 1.0:
					var left := overlap([rings[0]], pocket)
					for k in range(1, rings.size()):
						var next: Array[Array] = []
						for piece in left:
							next.append_array([piece] if k == i else subtract(piece, rings[k]))
						left = next
					pockets.append_array(left)
		else:
			inners.append(rings[i])
	# A hole that the joined cut now goes right round is part of the cut.
	inners = inners.filter(func(p: PackedVector2Array) -> bool: return not Geometry2D.is_point_in_polygon(p[0], cut))
	for piece in Geometry2D.clip_polygons(rings[0], cut):
		if Geometry2D.is_polygon_clockwise(piece): # Godot returns holes clockwise
			inners.append(piece)
		elif area(piece) > 1.0:
			outers.append([piece])
	return _with_holes(outers, inners) + pockets


## The part of `rings` inside `other`: zero or more shapes.
static func overlap(rings: Array, other: PackedVector2Array) -> Array[Array]:
	var out: Array[Array] = []
	if other.size() < 3:
		return out
	for piece in Geometry2D.intersect_polygons(rings[0], other):
		if Geometry2D.is_polygon_clockwise(piece) or area(piece) <= 1.0:
			continue
		var pieces: Array[Array] = [[piece]]
		for i in range(1, rings.size()):
			var next: Array[Array] = []
			for p in pieces:
				next.append_array(subtract(p, rings[i]))
			pieces = next
		out.append_array(pieces)
	return out


static func clip_to_rect(rings: Array, rect: Rect2) -> Array[Array]:
	if rect.encloses(bounds(rings[0])):
		return [rings]
	var frame := PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)])
	var outers: Array[Array] = []
	for piece in Geometry2D.intersect_polygons(rings[0], frame):
		if area(piece) > 1.0:
			outers.append([piece])
	var inners: Array[PackedVector2Array] = []
	for i in range(1, rings.size()):
		for piece in Geometry2D.intersect_polygons(rings[i], frame):
			inners.append(piece)
	return _with_holes(outers, inners)


static func widen_line(line: PackedVector2Array, width: float) -> Array[Array]:
	var out: Array[Array] = []
	if line.size() < 2:
		return out
	var holes: Array[PackedVector2Array] = []
	for poly in Geometry2D.offset_polyline(line, width * 0.5, Geometry2D.JOIN_ROUND, Geometry2D.END_ROUND):
		if Geometry2D.is_polygon_clockwise(poly):
			holes.append(poly)
		else:
			out.append([poly])
	return _with_holes(out, holes)


static func grow(ring: PackedVector2Array, by: float) -> PackedVector2Array:
	var best := ring
	var best_area := 0.0
	for poly in offset(ring, by):
		if area(poly) > best_area:
			best_area = area(poly)
			best = poly
	return best


## All that comes of moving the outline outwards, or inwards if `by` is negative. None if it was too
## narrow; holes run clockwise.
static func offset(ring: PackedVector2Array, by: float) -> Array[PackedVector2Array]:
	# offset_polygon grows or shrinks depending on winding, so always hand it the same one.
	var r := ring.duplicate()
	if Geometry2D.is_polygon_clockwise(r):
		r.reverse()
	return Geometry2D.offset_polygon(r, by, Geometry2D.JOIN_ROUND)


## A soft, slightly irregular oval, for greens the map leaves out.
static func blob(center: Vector2, along: Vector2, half_length: float, half_width: float, seed_value: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	var side := along.orthogonal()
	for i in 36:
		var a := TAU * i / 36.0
		var k := 1.0 + 0.07 * sin(a * 2.0 + seed_value) + 0.05 * sin(a * 3.0 + seed_value * 1.7)
		out.append(center + (along * cos(a) * half_length + side * sin(a) * half_width) * k)
	return out


## Runs of grid cells whose centre is inside: x = row, y = first column, z = one past the last.
## `first` is the position of the centre of cell (0, 0).
static func spans(rings: Array, first: Vector2, cell: float, cols: int, rows: int) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	var box := bounds(rings[0])
	var r0 := maxi(0, ceili((box.position.y - first.y) / cell))
	var r1 := mini(rows - 1, floori((box.end.y - first.y) / cell))
	if r1 < r0 or box.end.x < first.x - cell or box.position.x > first.x + cols * cell:
		return out
	var cross: Array[PackedFloat32Array] = []
	cross.resize(r1 - r0 + 1)
	for ring: PackedVector2Array in rings:
		var a := ring[-1]
		for b in ring:
			var za := (a.y - first.y) / cell
			var zb := (b.y - first.y) / cell
			if za != zb:
				var top := maxi(r0, ceili(minf(za, zb)))
				var end := mini(r1 + 1, ceili(maxf(za, zb)))
				var slope := (b.x - a.x) / (zb - za)
				for r in range(top, end):
					cross[r - r0].append((a.x + (r - za) * slope - first.x) / cell)
			a = b
	for i in cross.size():
		var xs := cross[i]
		xs.sort()
		for k in range(0, xs.size() - 1, 2):
			var c0 := clampi(ceili(xs[k]), 0, cols)
			var c1 := clampi(ceili(xs[k + 1]), 0, cols)
			if c1 > c0:
				out.append(Vector3i(r0 + i, c0, c1))
	return out


static func _with_holes(outers: Array[Array], inners: Array[PackedVector2Array]) -> Array[Array]:
	for hole in inners:
		if hole.size() < 3:
			continue
		for o in outers:
			if Geometry2D.is_point_in_polygon(hole[0], o[0]) or Geometry2D.is_point_in_polygon(hole[hole.size() / 2], o[0]):
				o.append(hole)
				break
	return outers
