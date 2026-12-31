class_name TreePlanter
## Decides where trees stand, how big they are and what kind. Uses the canopy map where there is
## one, then trees drawn on the map, and makes some up only when neither shows any.

const MAX_TREES := 12000
const _CELL := 6.0

enum { BROADLEAF = 0, CONIFER = 1, PALM = 2, BUSH = 3, TALL_PINE = 4 }

var _course: CourseData
var _rng := RandomNumberGenerator.new()
var _clumps := FastNoiseLite.new()
var _mix: Array[float] = []        ## share of each kind
var _grid := {}                    ## cell -> positions of trees in it
var _found: Array[Dictionary] = [] ## {pos, height, kind, wooded}


static func plant(c: CourseData, map: OsmMap, canopy: CanopyMap, woods: Array[Array]) -> void:
	var p := TreePlanter.new()
	p._course = c
	p._rng.seed = hash(c.id)
	p._clumps.seed = hash(c.id) & 0xffff
	p._clumps.frequency = 1.0 / 70.0
	p._mix = _mix_for(c)
	if canopy:
		p._from_canopy(canopy)
	for t in map.trees:
		p._add(t.pos, t.height if t.height > 0.0 else p._rng.randf_range(7.0, 15.0), t.kind, false, 5.0)
	if not canopy:
		for rings in woods:
			p._scatter(Shapes.bounds(rings[0]), 6.5, func(q: Vector2) -> bool: return Shapes.contains(rings, q), true)
		if p._found.size() < 150 and c.climate in ["temperate", "tropical"]:
			p._scatter(Rect2(c.origin, c.size_m()), 13.0, func(q: Vector2) -> bool: return p._clumps.get_noise_2dv(q) > 0.12 and p._hole_distance(q) > 30.0, false)
	p._clear_tee_shots()
	p._save()


func _from_canopy(canopy: CanopyMap) -> void:
	var tops := Array(canopy.tree_tops(2))
	tops.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.y > b.y)
	for t: Vector3 in tops:
		var pos := Vector2(t.x, t.z)
		var wooded := _is_wooded(canopy, pos)
		var gap := clampf(t.y * (0.24 if wooded else 0.36), 2.5, 7.0)
		_add(pos, t.y + _rng.randf_range(-0.4, 0.6), -1, wooded, gap)
	# Even, closed canopy has few tops of its own. Fill it in so woods look like woods.
	_scatter(Rect2(_course.origin, _course.size_m()), 6.5, func(q: Vector2) -> bool: return canopy.at(q) >= 5, true, canopy)


func _is_wooded(canopy: CanopyMap, p: Vector2) -> bool:
	var n := 0
	for i in 8:
		if canopy.at(p + Vector2.from_angle(TAU * i / 8.0) * 9.0) >= 3:
			n += 1
	return n >= 5


func _scatter(area: Rect2, spacing: float, allowed: Callable, wooded: bool, canopy: CanopyMap = null) -> void:
	var box := area.intersection(Rect2(_course.origin, _course.size_m()))
	var z := box.position.y
	while z < box.end.y:
		var x := box.position.x
		while x < box.end.x:
			var q := Vector2(x, z) + Vector2(_rng.randf(), _rng.randf()) * spacing * 0.8
			if allowed.call(q):
				_add(q, canopy.at(q) + _rng.randf_range(-0.8, 0.8) if canopy else _rng.randf_range(8.0, 17.0), -1, wooded, spacing * 0.75)
			x += spacing
		z += spacing


## Adds a tree unless it would stand on something it shouldn't, or on top of another.
func _add(pos: Vector2, height: float, kind: int, wooded: bool, gap: float) -> void:
	if not Rect2(_course.origin, _course.size_m()).grow(-1.0).has_point(pos):
		return
	if not _course.surface_at(pos.x, pos.y) in [Surface.ROUGH, Surface.DEEP_ROUGH, Surface.WOODS, Surface.OUT]:
		return
	var key := Vector2i((pos / _CELL).floor())
	var reach := ceili(gap / _CELL)
	for x in range(-reach, reach + 1):
		for z in range(-reach, reach + 1):
			for q: Vector2 in _grid.get(key + Vector2i(x, z), []):
				if q.distance_squared_to(pos) < gap * gap:
					return
	if not _grid.has(key):
		_grid[key] = []
	_grid[key].append(pos)
	if kind < 0:
		kind = _pick_kind(pos, height)
	_found.append({ pos = pos, height = clampf(height, 1.0, 40.0), kind = kind, wooded = wooded })


## Same kinds stand together, with the odd stranger among them.
func _pick_kind(pos: Vector2, height: float) -> int:
	if height < 3.0:
		return BUSH
	var x := clampf(0.5 + _clumps.get_noise_2dv(pos) * 0.9 + _rng.randfn(0.0, 0.13), 0.0, 0.999)
	for kind in _mix.size():
		x -= _mix[kind]
		if x < 0.0:
			return kind
	return BROADLEAF


static func _mix_for(c: CourseData) -> Array[float]:
	var lat := absf(c.lat)
	var america := c.lat > 15.0 and c.lon < -50.0
	match c.climate:
		"tropical": return [0.62, 0.0, 0.38, 0.0, 0.0]
		"desert": return [0.6, 0.0, 0.25, 0.15, 0.0]
		"links": return [0.4, 0.3, 0.0, 0.3, 0.0]
	if lat > 57.0 or c.altitude_m > 1200.0:
		return [0.3, 0.55, 0.0, 0.0, 0.15]
	if america and c.lon < -104.0:
		return [0.3, 0.3, 0.0, 0.0, 0.4]
	if america and lat < 36.5 and c.lon > -96.0:
		return [0.4, 0.0, 0.0, 0.0, 0.6]
	if c.lat > 30.0 and c.lat < 45.0 and c.lon > -10.0 and c.lon < 40.0:
		return [0.55, 0.05, 0.0, 0.0, 0.4]
	return [0.75, 0.15, 0.0, 0.0, 0.1]


## A mapped tree a few metres out of place could block a tee completely. Open the first stretch.
func _clear_tee_shots() -> void:
	var lines: Array[PackedVector2Array] = []
	for h in _course.holes:
		for t in h.tees:
			lines.append(PackedVector2Array([t, t + (Shapes.point_along(h.line, 130.0) - t).normalized() * 75.0]))
	_found = _found.filter(func(t: Dictionary) -> bool:
		return not lines.any(func(l: PackedVector2Array) -> bool:
			return absf(l[0].x - t.pos.x) < 90.0 and absf(l[0].y - t.pos.y) < 90.0 and Shapes.line_distance(l, t.pos) < 4.0 + t.height * 0.25))


func _hole_distance(p: Vector2) -> float:
	var best := INF
	for h in _course.holes:
		best = minf(best, Shapes.line_distance(h.line, p))
	return best


func _save() -> void:
	if _found.size() > MAX_TREES:
		for t in _found:
			t.away = _hole_distance(t.pos) * _rng.randf_range(0.5, 1.7) # thins out, no hard edge
		_found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.away < b.away)
		_found.resize(MAX_TREES)
	for t in _found:
		var share := 0.0
		match t.kind:
			BROADLEAF: share = _rng.randf_range(0.2, 0.3) if t.wooded else _rng.randf_range(0.35, 0.48)
			CONIFER, TALL_PINE: share = _rng.randf_range(0.16, 0.22)
			PALM: share = _rng.randf_range(0.2, 0.3)
			BUSH: share = _rng.randf_range(0.5, 0.7)
		_course.trees.append_array(PackedFloat32Array([t.pos.x, t.pos.y, t.height, clampf(t.height * share, 0.5, 9.0), t.kind]))
