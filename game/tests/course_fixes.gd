class_name CourseFixes
## Corrects a built-in course where OpenStreetMap is behind or incomplete, from a file made by
## art/courses/compare.py: `card` is the tournament par and yards of each hole, `remove` lists
## [surface, lat, lon] of outlines that are gone, `add` lists {surface, ring: [[lat, lon], ...]}, and
## `order` the holes by the numbers the map gives them, in the order the tournament plays them. `green_from_water`
## keeps greens that many metres off streams and ponds, and `name` replaces the course's name.

const _YARD := 0.9144
const CREDIT := " Corrected from U.S. Department of Agriculture aerial photos (public domain)."


static func apply(c: CourseData, fixes: Dictionary) -> void:
	c.name = fixes.get("name", c.name)
	var frame := GeoFrame.new(c.lat, c.lon)
	for r: Array in fixes.get("remove", []):
		_remove(c, int(r[0]), frame.to_local(r[1], r[2]))
	var added: Array[Dictionary] = []
	for a: Dictionary in fixes.get("add", []):
		var ring := PackedVector2Array()
		for p: Array in a.ring:
			ring.append(frame.to_local(p[0], p[1]))
		var smooth := Shapes.smooth(ring, 1.2 if int(a.surface) == Surface.TEE else 4.0)
		_add(c, int(a.surface), smooth, added)
	if added.size():
		c.areas.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return Surface.PAINT_ORDER.find(a.surface) < Surface.PAINT_ORDER.find(b.surface))
		for a in added:
			_repaint(c, a.rings)
		_shape(c, added)
		if not c.attribution.contains(CREDIT):
			c.attribution += CREDIT
	if fixes.has("green_from_water"):
		_trim_greens(c, fixes.green_from_water)
	var order: Array = fixes.get("order", [])
	if order.size():
		for h in c.holes:
			h.number = order.find(float(h.number)) + 1
		c.holes.sort_custom(func(a: HoleData, b: HoleData) -> bool: return a.number < b.number)
	var card: Array = fixes.get("card", [])
	for h in c.holes:
		if h.number <= card.size():
			h.par = int(card[h.number - 1][0])
			_fit_back_tee(c, h, card[h.number - 1][1] * _YARD, added)
	_open_tees(c)
	_clear_trees(c, added)
	c.prepare()


static func _remove(c: CourseData, surface: int, at: Vector2) -> void:
	for i in c.areas.size():
		if c.areas[i].surface == surface and Shapes.contains(c.areas[i].rings, at):
			var rings: Array = c.areas[i].rings
			c.areas.remove_at(i)
			_repaint(c, rings)
			if surface == Surface.BUNKER:
				_fill(c, rings[0])
			return
	push_error("%s: no %s at %s" % [c.name, Surface.NAMES[surface], at])


## Evens out the hollow and lip that the import dug for a bunker, from the ground around it.
static func _fill(c: CourseData, ring: PackedVector2Array) -> void:
	var inside := {}
	for s in Shapes.spans([Shapes.grow(ring, 3.0)], c.origin, c.cell, c.cols, c.rows):
		for col in range(s.y, s.z):
			var p := c.origin + Vector2(col, s.x) * c.cell
			if c.surface_at(p.x, p.y) not in [Surface.GREEN, Surface.TEE, Surface.WATER, Surface.BUNKER]:
				inside[s.x * c.cols + col] = true
	for step in 400:
		for i: int in inside:
			c.heights[i] = (c.heights[i - 1] + c.heights[i + 1] + c.heights[i - c.cols] + c.heights[i + c.cols]) / 4.0


static func _add(c: CourseData, surface: int, ring: PackedVector2Array, added: Array[Dictionary]) -> void:
	var rings: Array[PackedVector2Array] = [ring]
	if surface == Surface.GREEN:
		var fringe: Array[PackedVector2Array] = [Shapes.grow(ring, 1.5)]
		added.append({ surface = Surface.FRINGE, rings = fringe })
		c.areas.append(added[-1])
	added.append({ surface = surface, rings = rings })
	c.areas.append(added[-1])


## Paints the ground inside an outline again from everything that is drawn there.
static func _repaint(c: CourseData, rings: Array) -> void:
	var first := c.origin + Vector2.ONE * c.s_cell * 0.5
	var here := [rings[0]]
	var over := c.areas.filter(func(a: Dictionary) -> bool: return Shapes.bounds(a.rings[0]).intersects(Shapes.bounds(rings[0])))
	var fresh := {}
	for s in Shapes.spans(here, first, c.s_cell, c.s_cols, c.s_rows):
		for col in range(s.y, s.z):
			var i := s.x * c.s_cols + col
			fresh[i] = c.surfaces[i] if c.surfaces[i] == Surface.WOODS else Surface.ROUGH
	for a: Dictionary in over:
		for s in Shapes.spans(a.rings, first, c.s_cell, c.s_cols, c.s_rows):
			for col in range(s.y, s.z):
				var i := s.x * c.s_cols + col
				if fresh.has(i):
					fresh[i] = a.surface
	for i: int in fresh:
		c.surfaces[i] = fresh[i]


static func _shape(c: CourseData, added: Array[Dictionary]) -> void:
	var flats: Array[Array] = []
	var kinds: Array[int] = []
	for a in c.areas:
		if a.surface == Surface.GREEN or a.surface == Surface.TEE:
			flats.append(a.rings)
			kinds.append(a.surface)
	var owner := GroundShaper.owners(c, flats)
	for a in added:
		for k in flats.size():
			if flats[k] == a.rings and kinds[k] == a.surface:
				if a.surface == Surface.TEE:
					GroundShaper.tee(c, a.rings, owner, k, true)
				else:
					var pins := PackedVector2Array()
					for h in c.holes:
						pins.append(h.pin)
					GroundShaper.green(c, a.rings, owner, k, pins, true, FastNoiseLite.new())
	var water: Array[Array] = []
	var levels := PackedFloat32Array()
	for a in added:
		if a.surface == Surface.BUNKER:
			GroundShaper.bunker(c, a.rings)
		elif a.surface == Surface.WATER:
			water.append(a.rings)
			levels.append(GroundShaper.water_level(c, a.rings[0], false, false))
	GroundShaper.water(c, water, levels)


## Puts the back markers on whichever part of a tee gives the length on the card.
static func _fit_back_tee(c: CourseData, h: HoleData, wanted: float, added: Array[Dictionary]) -> void:
	var next := h.line[1]
	var rest := h.length_m - h.line[0].distance_to(next)
	var back := (h.line[0] - next).normalized()
	var best := h.line[0]
	var best_cost := absf(h.length_m - wanted) - 3.0
	for a in c.areas:
		# The tee of a par 3, or one that was drawn, can stand well to the side of the others, if no other hole starts there.
		var shared := c.holes.any(func(o: HoleData) -> bool: return o != h and Array(o.tees).any(func(t: Vector2) -> bool: return Shapes.contains(a.rings, t)))
		var widest := 90.0 if (h.par == 3 or a in added) and not shared else 35.0
		if a.surface != Surface.TEE or Shapes.bounds(a.rings[0]).grow(1.0).get_center().distance_to(h.line[0]) > 150.0:
			continue
		for s in Shapes.spans(a.rings, Vector2.ZERO + c.origin, 1.0, int(c.size_m().x), int(c.size_m().y)):
			for col in range(s.y, s.z):
				var p := c.origin + Vector2(col, s.x)
				var aside := absf((p - next).cross(back))
				if Shapes.edge_distance(a.rings[0], p) < 1.7 or aside > widest or (p - next).dot(back) < 0.0:
					continue
				var length := p.distance_to(next) + rest
				# Well behind the card is another hole's tee.
				if length > wanted + (15.0 if shared else 30.0) and length > h.length_m:
					continue
				var cost := absf(length - wanted) + aside * 0.12 - minf(Shapes.edge_distance(a.rings[0], p), 3.0) * 0.5
				if cost < best_cost:
					best_cost = cost
					best = p
	if best != h.line[0]:
		var kept := PackedVector2Array([best])
		for t in h.tees:
			if t.distance_to(best) >= 6.0 and (t - next).dot(back) < (best - next).dot(back) + 2.0:
				kept.append(t)
		if kept.size() > 6:
			kept.remove_at(1)
		h.tees = kept
		h.line[0] = best
		h.length_m = Shapes.line_length(h.line)
	print("  %d: par %d, %d yards, card %d%s" % [h.number, h.par, roundi(h.length_m / _YARD), roundi(wanted / _YARD), "  <<<" if absf(h.length_m - wanted) > 9.0 else ""])


## The ground round every tee is in bounds.
static func _open_tees(c: CourseData) -> void:
	var first := c.origin + Vector2.ONE * c.s_cell * 0.5
	for h in c.holes:
		for t in h.tees:
			for s in Shapes.spans([Shapes.blob(t, Vector2.RIGHT, 15.0, 15.0, 0)], first, c.s_cell, c.s_cols, c.s_rows):
				for col in range(s.y, s.z):
					var i := s.x * c.s_cols + col
					if c.surfaces[i] == Surface.OUT:
						c.surfaces[i] = Surface.ROUGH


## Where a green runs right up to a stream, the top of the bank is fringe, not putting surface.
static func _trim_greens(c: CourseData, from_water: float) -> void:
	var water := c.areas.filter(func(a: Dictionary) -> bool: return a.surface == Surface.WATER)
	for a in c.areas:
		if a.surface != Surface.GREEN:
			continue
		var before: Array = a.rings
		var ring: PackedVector2Array = before[0]
		for w: Dictionary in water:
			var pieces := Geometry2D.clip_polygons(ring, Shapes.grow(w.rings[0], from_water))
			if pieces.size() and Shapes.bounds(w.rings[0]).grow(from_water).intersects(Shapes.bounds(ring)):
				pieces.sort_custom(func(x: PackedVector2Array, y: PackedVector2Array) -> bool: return Shapes.area(x) > Shapes.area(y))
				ring = pieces[0]
		if ring != before[0]:
			var rings: Array[PackedVector2Array] = [ring]
			a.rings = rings
			_repaint(c, before)


static func _clear_trees(c: CourseData, added: Array[Dictionary]) -> void:
	var bare := added.map(func(a: Dictionary) -> PackedVector2Array: return Shapes.grow(a.rings[0], 2.0))
	var lines: Array[PackedVector2Array] = []
	for h in c.holes:
		lines.append(PackedVector2Array([h.tees[0], h.tees[0] + (Shapes.point_along(h.line, 130.0) - h.tees[0]).normalized() * 75.0]))
	var left := PackedFloat32Array()
	for i in c.tree_count():
		var t := c.trees.slice(i * CourseData.TREE_STRIDE, (i + 1) * CourseData.TREE_STRIDE)
		var p := Vector2(t[0], t[1])
		if bare.any(func(r: PackedVector2Array) -> bool: return Geometry2D.is_point_in_polygon(p, r)):
			continue
		if lines.any(func(l: PackedVector2Array) -> bool: return l[0].distance_to(p) < 90.0 and Shapes.line_distance(l, p) < 4.0 + t[2] * 0.25):
			continue
		left.append_array(t)
	c.trees = left
