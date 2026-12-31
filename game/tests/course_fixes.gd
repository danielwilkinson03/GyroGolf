class_name CourseFixes
## Corrects a built-in course where OpenStreetMap is behind or incomplete, from a file made by
## art/courses/compare.py: `remove` lists
## [surface, lat, lon] of outlines that are gone, `add` lists {surface, ring: [[lat, lon], ...]}, and
## `order` the holes by the numbers the map gives them, in the order the tournament plays them. `green_from_water`
## keeps greens that many metres off streams and ponds, and `name` replaces the course's name.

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
			Scorecard.repaint(c, a.rings)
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
	Scorecard.clear_trees(c, added)
	c.prepare()


static func _remove(c: CourseData, surface: int, at: Vector2) -> void:
	for i in c.areas.size():
		if c.areas[i].surface == surface and Shapes.contains(c.areas[i].rings, at):
			var rings: Array = c.areas[i].rings
			c.areas.remove_at(i)
			Scorecard.repaint(c, rings)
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
			Scorecard.repaint(c, before)
