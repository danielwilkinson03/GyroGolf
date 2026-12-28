class_name DemoCourse
## A small made-up course so everything works offline and in tests. Same result every time.


static func build() -> CourseData:
	var c := CourseData.new()
	c.id = "demo"
	c.name = "GyroGolf Links"
	c.place = "Practice course"
	c.lat = 56.34
	c.lon = -2.80
	c.altitude_m = 12.0
	c.cell = 2.0
	c.cols = 301
	c.rows = 301
	c.origin = Vector2(-300, -300)
	var noise := FastNoiseLite.new()
	noise.seed = 7
	noise.frequency = 0.006
	noise.fractal_octaves = 3
	c.heights.resize(c.cols * c.rows)
	for r in c.rows:
		for col in c.cols:
			c.heights[r * c.cols + col] = 6.0 + 9.0 * noise.get_noise_2d(col * c.cell, r * c.cell)
	c.s_cell = 1.0
	c.s_cols = 600
	c.s_rows = 600
	c.surfaces.resize(c.s_cols * c.s_rows)
	c.surfaces.fill(Surface.ROUGH)

	_hole(c, 1, 4, PackedVector2Array([Vector2(-230, 250), Vector2(-215, 60), Vector2(-160, -80)]))
	_hole(c, 2, 3, PackedVector2Array([Vector2(-110, -150), Vector2(40, -190)]))
	_hole(c, 3, 5, PackedVector2Array([Vector2(110, -240), Vector2(150, -20), Vector2(60, 200)]))
	_area(c, Surface.WATER, _blob(Vector2(-35, -168), 26, 17, 3))
	_shape_ground(c, noise)

	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for i in 900:
		var p := Vector2(rng.randf_range(-290, 290), rng.randf_range(-290, 290))
		if c.surface_at(p.x, p.y) == Surface.ROUGH and _far_from_play(c, p):
			var h := rng.randf_range(7.0, 16.0)
			c.trees.append_array(PackedFloat32Array([p.x, p.y, h, h * 0.24, rng.randi_range(0, 1)]))
	c.prepare()
	return c


static func _shape_ground(c: CourseData, noise: FastNoiseLite) -> void:
	var by_surface := func(surface: int) -> Array: return c.areas.filter(func(a: Dictionary) -> bool: return a.surface == surface).map(func(a: Dictionary) -> PackedVector2Array: return a.rings[0])
	var ponds: Array[Array] = []
	var levels := PackedFloat32Array()
	for ring: PackedVector2Array in by_surface.call(Surface.WATER):
		ponds.append([ring])
		levels.append(GroundShaper.water_level(c, ring, false, false))
	noise.frequency = 1.0 / 26.0
	for ring: PackedVector2Array in by_surface.call(Surface.GREEN):
		GroundShaper.green(c, [ring], {}, 0, PackedVector2Array([Shapes.bounds(ring).get_center()]), false, noise)
	for ring: PackedVector2Array in by_surface.call(Surface.TEE):
		GroundShaper.tee(c, [ring], {}, 0, false)
	for ring: PackedVector2Array in by_surface.call(Surface.BUNKER):
		GroundShaper.bunker(c, [ring])
	GroundShaper.water(c, ponds, levels)


static func _hole(c: CourseData, number: int, par: int, line: PackedVector2Array) -> void:
	var h := HoleData.new()
	h.number = number
	h.par = par
	h.stroke_index = number
	h.line = line
	var start := line[0]
	var pin := line[-1]
	var out := (line[1] - start).normalized()
	h.tees = PackedVector2Array([start, start + out * 25.0])
	h.pin = pin
	for i in line.size() - 1:
		h.length_m += line[i].distance_to(line[i + 1])
	if par > 3:
		var path := PackedVector2Array([start + out * 70.0])
		path.append_array(line.slice(1))
		for poly in Geometry2D.offset_polyline(path, 17.0, Geometry2D.JOIN_ROUND, Geometry2D.END_ROUND):
			if not Geometry2D.is_polygon_clockwise(poly):
				_area(c, Surface.FAIRWAY, poly)
	for t in h.tees:
		_area(c, Surface.TEE, PackedVector2Array([t + Vector2(-5, -5), t + Vector2(5, -5), t + Vector2(5, 5), t + Vector2(-5, 5)]))
	_area(c, Surface.FRINGE, _blob(pin, 16, 14, number))
	_area(c, Surface.GREEN, _blob(pin, 13, 11, number))
	var side := out.orthogonal() * 23.0
	_area(c, Surface.BUNKER, _blob(pin + side, 6, 4, number + 5))
	_area(c, Surface.BUNKER, _blob(pin - side * 0.95, 5, 5, number + 9))
	c.holes.append(h)


static func _blob(center: Vector2, rx: float, ry: float, wobble: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in 40:
		var a := TAU * i / 40.0
		var k := 1.0 + 0.12 * sin(a * 3.0 + wobble)
		out.append(center + Vector2(cos(a) * rx, sin(a) * ry) * k)
	return out


static func _area(c: CourseData, surface: int, ring: PackedVector2Array) -> void:
	c.areas.append({ surface = surface, rings = [ring] })
	var box := Rect2(ring[0], Vector2.ZERO)
	for p in ring:
		box = box.expand(p)
	for z in range(floori(box.position.y), ceili(box.end.y)):
		for x in range(floori(box.position.x), ceili(box.end.x)):
			if Geometry2D.is_point_in_polygon(Vector2(x + 0.5, z + 0.5), ring):
				var col := int(x - c.origin.x)
				var row := int(z - c.origin.y)
				if col >= 0 and row >= 0 and col < c.s_cols and row < c.s_rows:
					c.surfaces[row * c.s_cols + col] = surface


static func _far_from_play(c: CourseData, p: Vector2) -> bool:
	for h in c.holes:
		for i in h.line.size() - 1:
			if Geometry2D.get_closest_point_to_segment(p, h.line[i], h.line[i + 1]).distance_to(p) < 34.0:
				return false
	return true
