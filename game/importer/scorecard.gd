class_name Scorecard
## Moves a course's tees to the lengths on its scorecard. The map has tees where someone drew them, often
## without the back ones, so where none has the length on the card a new one is built along the hole.
## A card has one entry per hole, by number: [par, handicap, back, middle, front] in yards, 0 = unknown.
## An empty entry leaves its hole alone.

const YARD := 0.9144
const _HALF_WIDTH := 4.0
const _HALF_LENGTH := 5.0
## How far to the side of the hole a tee may be, tried in turn: beside water they can be far off.
const _ASIDE: Array[float] = [30.0, 80.0]


## Returns the tees that couldn't be placed, as [hole number, wanted yards, yards it has].
static func apply(c: CourseData, card: Array) -> Array:
	var missed := []
	var built: Array[Dictionary] = []
	for h in c.holes:
		if h.number > card.size() or card[h.number - 1].is_empty():
			continue
		var row: Array = card[h.number - 1]
		h.par = int(row[0])
		if row[1] > 0:
			h.stroke_index = int(row[1])
		var wanted: Array = row.slice(2).filter(func(y: float) -> bool: return y > 0.0)
		var tees := PackedVector2Array()
		for yards: float in wanted:
			var length := yards * YARD
			var at := _find(c, h, length, built)
			if not at.is_finite():
				at = _closest(h, length)
				missed.append([h.number, yards, roundi(h.length_from(at) / YARD)])
			tees.append(at)
		# A tee without room at its length can end up in front of the next one.
		var in_order := Array(tees)
		in_order.sort_custom(func(a: Vector2, b: Vector2) -> bool: return h.length_from(a) > h.length_from(b))
		tees = PackedVector2Array(in_order)
		if tees.size():
			_start_at(h, tees[0])
		if wanted.size() == 1: # a card of only one tee says nothing about the others
			for t in h.tees:
				if t.distance_to(tees[0]) >= 6.0 and h.length_from(t) < h.length_m - 5.0:
					tees.append(t)
		if tees.size():
			h.tees = tees
	if built.size():
		c.areas.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return Surface.PAINT_ORDER.find(a.surface) < Surface.PAINT_ORDER.find(b.surface))
	open_ground(c)
	for a in built:
		repaint(c, a.rings)
	_level(c, built)
	clear_trees(c, built)
	c.prepare()
	return missed


static func _start_at(h: HoleData, tee: Vector2) -> void:
	var next := h.next_from(tee)
	h.line = PackedVector2Array([tee]) + h.line.slice(next)
	h.length_m = Shapes.line_length(h.line)


static func _closest(h: HoleData, length: float) -> Vector2:
	var best := h.tees[0]
	for t in h.tees:
		if absf(h.length_from(t) - length) < absf(h.length_from(best) - length):
			best = t
	return best


## The best spot that plays this long. Vector2.INF if there is none on dry ground.
static func _find(c: CourseData, h: HoleData, length: float, built: Array[Dictionary]) -> Vector2:
	for worst: float in [20.0, 100.0]: # a good spot farther off beats a poor one close by
		for aside in _ASIDE:
			var at := _find_within(c, h, length, aside, worst, built)
			if at.is_finite():
				return at
	return Vector2.INF


static func _find_within(c: CourseData, h: HoleData, length: float, aside: float, worst: float, built: Array[Dictionary]) -> Vector2:
	var total := h.length_m
	var base := Shapes.point_along(h.line, total - length) if length < total else h.line[0] + (h.line[0] - h.line[1]).normalized() * (length - total)
	var ahead := (h.line[h.next_from(base)] - base).normalized()
	var best := Vector2.INF
	var best_cost := worst
	var on_tee := false
	for step in range(-10, 11):
		var p := base + ahead.orthogonal() * step * aside / 10.0
		for i in 3:
			p -= (h.line[h.next_from(p)] - p).normalized() * (length - h.length_from(p))
		if absf(h.length_from(p) - length) > 0.5:
			continue
		var own := _tee_at(c, p)
		var from_line := absf(step) * aside / 50.0
		var from_tees := _closest_tee(h, p) * 0.1
		var cost := from_line + from_tees + _trouble(c, h, p, ahead)
		if not own.is_empty() and Shapes.edge_distance(own.rings[0], p) > 1.7:
			cost = from_line * 0.5 + from_tees - 12.0 + _taken(c, h, p)
		if cost < best_cost:
			best_cost = cost
			best = p
			on_tee = not own.is_empty() and Shapes.edge_distance(own.rings[0], p) > 1.7
	if best.is_finite() and not on_tee:
		var out := (h.line[h.next_from(best)] - best).normalized()
		var side := out.orthogonal()
		var ring := PackedVector2Array([best - out * _HALF_LENGTH - side * _HALF_WIDTH, best + out * _HALF_LENGTH - side * _HALF_WIDTH, best + out * _HALF_LENGTH + side * _HALF_WIDTH, best - out * _HALF_LENGTH + side * _HALF_WIDTH])
		var rings: Array[PackedVector2Array] = [Shapes.smooth(ring, 1.0)]
		built.append({ surface = Surface.TEE, rings = rings })
		c.areas.append(built[-1])
	return best


static func _closest_tee(h: HoleData, p: Vector2) -> float:
	return Array(h.tees).reduce(func(least: float, t: Vector2) -> float: return minf(least, t.distance_to(p)), INF)


static func _tee_at(c: CourseData, p: Vector2) -> Dictionary:
	for a in c.areas:
		# The bounds too, because Godot now and then finds a point inside a shape that is far away.
		if a.surface == Surface.TEE and Shapes.bounds(a.rings[0]).has_point(p) and Shapes.contains(a.rings, p):
			return a
	return {}


## How bad a spot is for a new tee. 100 or more rules it out.
static func _trouble(c: CourseData, h: HoleData, p: Vector2, ahead: Vector2) -> float:
	var room := Rect2(c.origin, c.size_m()).grow(-12.0)
	if not room.has_point(p):
		return 1000.0
	var cost := _taken(c, h, p)
	# Sand is painted over a tee, so none may reach where the ball is teed up.
	for along: float in [-0.6, 0.0, 0.6]:
		for aside: float in [-0.6, 0.0, 0.6]:
			var q := p + ahead * along * _HALF_LENGTH + ahead.orthogonal() * aside * _HALF_WIDTH
			cost += 100.0 if c.surface_at(q.x, q.y) == Surface.BUNKER else 0.0
	for along: float in [-1.3, 0.0, 1.3]:
		for aside: float in [-1.3, 0.0, 1.3]:
			var q := p + ahead * along * _HALF_LENGTH + ahead.orthogonal() * aside * _HALF_WIDTH
			match c.surface_at(q.x, q.y):
				Surface.WATER, Surface.GREEN, Surface.FRINGE: cost += 100.0
				Surface.BUNKER: cost += 25.0
				Surface.PATH, Surface.OUT: cost += 1.5
				Surface.FAIRWAY: cost += 4.0
				Surface.WOODS: cost += 0.5
	var low := INF
	var high := -INF
	for k in 8:
		var q := p + Vector2.from_angle(k * TAU / 8.0) * 6.0
		for reach in range(5, 11): # beside water there is no room to level the ground, and a stream is narrow
			var bank := p + Vector2.from_angle(k * TAU / 8.0) * reach
			cost += 3.0 if c.surface_at(bank.x, bank.y) == Surface.WATER else 0.0
		var y := c.height_at(q.x, q.y)
		low = minf(low, y)
		high = maxf(high, y)
	return cost + maxf(0.0, high - low - 0.5) * 4.0


## Another hole's tee or green nearby.
static func _taken(c: CourseData, h: HoleData, p: Vector2) -> float:
	var cost := 0.0
	for o in c.holes:
		if o != h:
			cost += 60.0 if o.pin.distance_to(p) < 25.0 else 0.0
			cost += 4.0 if Array(o.tees).any(func(t: Vector2) -> bool: return t.distance_to(p) < 8.0) else 0.0
	return cost


static func _level(c: CourseData, built: Array[Dictionary]) -> void:
	var shapes: Array[Array] = []
	for a in built:
		shapes.append(a.rings)
	for a in c.areas:
		if a.surface in [Surface.GREEN, Surface.TEE] and not a in built:
			shapes.append(a.rings)
	var owner := GroundShaper.owners(c, shapes)
	var before := c.heights.duplicate()
	for k in built.size():
		GroundShaper.tee(c, shapes[k], owner, k, true)
	# A narrow tee, or one that meets another, can still slope where the ball is teed up.
	for again in 3:
		for h in c.holes:
			for t in h.tees:
				if rad_to_deg(c.normal_at(t.x, t.y).angle_to(Vector3.UP)) > 1.0:
					GroundShaper.tee(c, [Shapes.blob(t, Vector2.RIGHT, 4.0, 4.0, 0)], {}, 0, true)
	# Greens keep their shape and water stays level, up to the grid points just outside it.
	for i in before.size():
		if c.heights[i] == before[i]:
			continue
		@warning_ignore("integer_division")
		var p := c.origin + Vector2(i % c.cols, i / c.cols) * c.cell
		for d: Vector2 in [Vector2.ZERO, Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
			var q := p + d * c.cell * 0.8
			var there := c.surface_at(q.x, q.y)
			if there == Surface.WATER or (there == Surface.GREEN and d == Vector2.ZERO):
				c.heights[i] = before[i]


## The ground round every tee, and the first stretch in front of it, is in bounds.
static func open_ground(c: CourseData) -> void:
	var first := c.origin + Vector2.ONE * c.s_cell * 0.5
	for h in c.holes:
		for t in h.tees:
			var ahead := (h.line[h.next_from(t)] - t).normalized()
			for s in Shapes.spans([Shapes.blob(t + ahead * 35.0, ahead, 50.0, 18.0, 0)], first, c.s_cell, c.s_cols, c.s_rows):
				for col in range(s.y, s.z):
					var i := s.x * c.s_cols + col
					if c.surfaces[i] == Surface.OUT:
						c.surfaces[i] = Surface.ROUGH


## Paints the ground inside an outline again from everything that is drawn there.
static func repaint(c: CourseData, rings: Array) -> void:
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


static func clear_trees(c: CourseData, added: Array[Dictionary]) -> void:
	var bare := added.map(func(a: Dictionary) -> PackedVector2Array: return Shapes.grow(a.rings[0], 2.0))
	var lines: Array[PackedVector2Array] = []
	for h in c.holes:
		for t in h.tees:
			var aim := Shapes.point_along(h.line, h.length_m - h.length_from(t) + 130.0)
			lines.append(PackedVector2Array([t, t + (aim - t).normalized() * 75.0]))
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
