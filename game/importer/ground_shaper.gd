class_name GroundShaper
## Shapes the height grid: level water, gently sloping greens, flat tees, bunkers with a steep face
## and a lip. Survey data is far too coarse for these, so they are formed from the outlines.

## Slopes as height per metre. A ball can't rest on a green steeper than about 0.08.
const _GREEN_TILT_MIN := 0.010
const _GREEN_TILT_MAX := 0.017
const _GREEN_STEEPEST := 0.038
const _TEE_TILT_MAX := 0.008
const _BANK := 0.15


static func green(c: CourseData, rings: Array, owner: Dictionary, me: int, pins: PackedVector2Array, fine: bool, noise: FastNoiseLite) -> void:
	var cells := _cells(c, rings, 9.0, owner, me)
	var inside: Array[Vector4] = [] # x, z, height, index
	for cell in cells:
		if cell.z <= 1.0:
			var i := int(cell.w)
			inside.append(Vector4(cell.x, cell.y, c.heights[i], i))
	if inside.size() < 3:
		return
	var plane := _fit(inside, _GREEN_TILT_MIN, _GREEN_TILT_MAX)
	# Keep the green's own humps where the survey is good enough to show them, else make gentle ones.
	var bumps := {}
	for cell in cells:
		var i := int(cell.w)
		var on_plane := plane.z + plane.x * cell.x + plane.y * cell.y
		var b := clampf(c.heights[i] - on_plane, -0.3, 0.3) * 0.5 if fine else noise.get_noise_2d(cell.x, cell.y) * 0.22
		for p in pins:
			b *= smoothstep(2.0, 9.0, p.distance_to(Vector2(cell.x, cell.y))) * 0.85 + 0.15
		bumps[i] = b
	var steepest := 0.0
	for cell in cells:
		var i := int(cell.w)
		if cell.z <= 0.5:
			var b: float = bumps[i]
			var gx: float = absf(bumps.get(i + 1, b) - b) / c.cell
			var gz: float = absf(bumps.get(i + c.cols, b) - b) / c.cell
			steepest = maxf(steepest, sqrt(gx * gx + gz * gz))
	var keep := 1.0 if steepest <= 0.0 else minf(1.0, (_GREEN_STEEPEST - Vector2(plane.x, plane.y).length()) / steepest)
	var raise := 0.0 if fine else 0.25
	for cell in cells:
		var i := int(cell.w)
		var target: float = plane.z + raise + plane.x * cell.x + plane.y * cell.y + bumps[i] * keep
		c.heights[i] = lerpf(target, c.heights[i], smoothstep(c.cell * 0.75, 9.0, cell.z))


static func tee(c: CourseData, rings: Array, owner: Dictionary, me: int, fine: bool) -> void:
	var cells := _cells(c, rings, 6.0, owner, me)
	var inside: Array[Vector4] = []
	for cell in cells:
		if cell.z <= 1.0:
			inside.append(Vector4(cell.x, cell.y, c.heights[int(cell.w)], cell.w))
	if inside.size() < 3:
		return
	var plane := _fit(inside, 0.0, _TEE_TILT_MAX)
	for cell in cells:
		var i := int(cell.w)
		var target := plane.z + (0.0 if fine else 0.3) + plane.x * cell.x + plane.y * cell.y
		c.heights[i] = lerpf(target, c.heights[i], smoothstep(c.cell * 0.75, 6.0, cell.z))


static func bunker(c: CourseData, rings: Array) -> void:
	var cells := _cells(c, rings, 2.5, {}, 0)
	var deepest := 0.1
	for cell in cells:
		deepest = maxf(deepest, -cell.z)
	var depth := clampf(0.5 + sqrt(Shapes.area(rings[0])) * 0.035, 0.6, 1.2)
	var face := minf(2.5, deepest)
	for cell in cells:
		var i := int(cell.w)
		if cell.z <= 0.0:
			c.heights[i] -= depth * smoothstep(0.0, face, -cell.z)
		elif c.surface_at(cell.x, cell.y) not in [Surface.GREEN, Surface.TEE, Surface.WATER, Surface.BUNKER]:
			c.heights[i] += 0.18 * (1.0 - cell.z / 2.5)


## Level the water, then lift any bank that would sit below it. `levels` must come from
## water_level() before anything else was shaped.
static func water(c: CourseData, shapes: Array[Array], levels: PackedFloat32Array) -> void:
	var level_at := {}
	var flat_at := {}
	# Streams first, so that where one meets a lake or the sea the flat level wins. Where a pond
	# is drawn over the sea, the lower one does.
	for flat: bool in [false, true]:
		for k in shapes.size():
			if is_nan(levels[k]) == flat:
				continue
			# One cell wider, so the whole drawn surface is level right up to its edge.
			var rings: Array = shapes[k]
			for s in Shapes.spans([Shapes.grow(rings[0], c.cell * 0.8)] + rings.slice(1), c.origin, c.cell, c.cols, c.rows):
				for col in range(s.y, s.z):
					var i := s.x * c.cols + col
					if c.surface_at(c.origin.x + col * c.cell, c.origin.y + s.x * c.cell) in [Surface.GREEN, Surface.TEE]:
						continue
					if flat:
						flat_at[i] = minf(flat_at.get(i, INF), levels[k])
					else:
						level_at[i] = c.heights[i] - 0.55
	level_at.merge(flat_at, true)
	for i: int in level_at:
		c.heights[i] = level_at[i]
	for i: int in level_at:
		var col := i % c.cols
		var low: float = level_at[i] + _BANK
		for n: int in [i - 1 if col > 0 else i, i + 1 if col < c.cols - 1 else i, i - c.cols, i + c.cols]:
			if n >= 0 and n < c.heights.size() and not level_at.has(n) and c.heights[n] < low:
				c.heights[n] = low


## Height for flat water, or NAN if it should follow the ground, as a stream or a falling river does.
static func water_level(c: CourseData, ring: PackedVector2Array, river: bool, sea: bool) -> float:
	if sea:
		return -c.altitude_m
	var edge := PackedFloat32Array()
	var length := 0.0
	for i in ring.size():
		length += ring[i].distance_to(ring[i - 1])
	var step := maxf(length / 200.0, 1.0)
	for i in ring.size():
		var a := ring[i - 1]
		var n := maxi(1, int(a.distance_to(ring[i]) / step))
		for k in n:
			var p := a.lerp(ring[i], float(k) / n)
			if Rect2(c.origin, c.size_m()).has_point(p):
				edge.append(c.height_at(p.x, p.y))
	if edge.is_empty():
		return NAN
	edge.sort()
	if river and edge[edge.size() * 9 / 10] - edge[edge.size() / 10] > 4.0:
		return NAN
	return edge[edge.size() / 10] - 0.35


## Which green or tee each grid point belongs to, by its place in `shapes`, so that shaping one leaves
## its neighbours alone.
static func owners(c: CourseData, shapes: Array[Array]) -> Dictionary:
	var out := {}
	for margin: float in [0.0, c.cell * 0.75]:
		for k in shapes.size():
			var rings: Array = shapes[k] if margin == 0.0 else [Shapes.grow(shapes[k][0], margin)]
			for s in Shapes.spans(rings, c.origin, c.cell, c.cols, c.rows):
				for col in range(s.y, s.z):
					out.get_or_add(s.x * c.cols + col, k)
	return out


## Grid points in or within `reach` of the shape, apart from those another shape
## owns: x, z, signed distance (- inside), index.
static func _cells(c: CourseData, rings: Array, reach: float, owner: Dictionary, me: int) -> Array[Vector4]:
	var out: Array[Vector4] = []
	var box := Shapes.bounds(rings[0]).grow(reach)
	var c0 := maxi(0, ceili((box.position.x - c.origin.x) / c.cell))
	var c1 := mini(c.cols - 1, floori((box.end.x - c.origin.x) / c.cell))
	var r0 := maxi(0, ceili((box.position.y - c.origin.y) / c.cell))
	var r1 := mini(c.rows - 1, floori((box.end.y - c.origin.y) / c.cell))
	for r in range(r0, r1 + 1):
		for col in range(c0, c1 + 1):
			var p := c.origin + Vector2(col, r) * c.cell
			if owner.get(r * c.cols + col, me) != me:
				continue
			var d := INF
			for ring: PackedVector2Array in rings:
				d = minf(d, Shapes.edge_distance(ring, p))
			if Shapes.contains(rings, p):
				d = -d
			if d <= reach:
				out.append(Vector4(p.x, p.y, d, r * c.cols + col))
	return out


## Best flat plane through the points, its tilt held between two limits: (dx, dz, height at 0,0).
static func _fit(points: Array[Vector4], tilt_min: float, tilt_max: float) -> Vector3:
	var mean := Vector3.ZERO
	for p in points:
		mean += Vector3(p.x, p.y, p.z)
	mean /= points.size()
	var xx := 0.0
	var zz := 0.0
	var xz := 0.0
	var xh := 0.0
	var zh := 0.0
	for p in points:
		var x := p.x - mean.x
		var z := p.y - mean.y
		var h := p.z - mean.z
		xx += x * x
		zz += z * z
		xz += x * z
		xh += x * h
		zh += z * h
	var det := xx * zz - xz * xz
	var tilt := Vector2.ZERO
	if det > 0.001:
		tilt = Vector2(xh * zz - zh * xz, zh * xx - xh * xz) / det
	if tilt.length() < 0.0001 and tilt_min > 0.0:
		tilt = Vector2(0.0001, 0.0)
	if tilt.length() > 0.0:
		tilt = tilt.normalized() * clampf(tilt.length(), tilt_min, tilt_max)
	return Vector3(tilt.x, tilt.y, mean.z - tilt.x * mean.x - tilt.y * mean.y)
