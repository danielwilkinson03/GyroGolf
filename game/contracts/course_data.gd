class_name CourseData
extends RefCounted
## A playable course: heights, surfaces, outlines, trees and holes, plus the ground queries physics
## and graphics both use, so what you see is what you hit. Never changes after loading, so it is
## safe to read from any thread.

const FORMAT := 1

var id := ""
var name := ""
var place := ""
var attribution := ""
var lat := 0.0
var lon := 0.0
var altitude_m := 0.0         ## of height 0
var stimp := 10.0             ## green speed, feet
var climate := "temperate"    ## temperate, links, desert or tropical: the look of the planting

## Height grid: metres above altitude_m, row by row. Cell (0,0) is at `origin` = Vector2(min x, min z);
## columns go +x (east), rows go +z (south).
var origin := Vector2.ZERO
var cols := 0
var rows := 0
var cell := 2.0
var heights := PackedFloat32Array()

## Surface grid (Surface values, one byte each), same origin and directions.
var s_cols := 0
var s_rows := 0
var s_cell := 1.0
var surfaces := PackedByteArray()

## Area outlines for drawing crisp edges: {surface: int, rings: Array[PackedVector2Array]}.
## rings[0] is the outside, the rest are holes in it. Points are Vector2(x, z).
var areas: Array[Dictionary] = []

## Trees, 5 numbers each: x, z, height, crown radius, kind (0 broadleaf, 1 conifer, 2 palm, 3 bush,
## 4 tall pine: bare trunk, crown from 45% of the height).
const TREE_STRIDE := 5
var trees := PackedFloat32Array()

var holes: Array[HoleData] = []

var _tree_cells := {}
const _TREE_CELL := 16.0


## Call once after filling the fields (load and import do it).
func prepare() -> void:
	_tree_cells.clear()
	for i in tree_count():
		var o := i * TREE_STRIDE
		var r := trees[o + 3]
		var a := _tree_key(trees[o] - r, trees[o + 1] - r)
		var b := _tree_key(trees[o] + r, trees[o + 1] + r)
		for cx in range(a.x, b.x + 1):
			for cz in range(a.y, b.y + 1):
				var k := Vector2i(cx, cz)
				if not _tree_cells.has(k):
					_tree_cells[k] = PackedInt32Array()
				_tree_cells[k].append(i)


func size_m() -> Vector2:
	return Vector2((cols - 1) * cell, (rows - 1) * cell)


func height_at(x: float, z: float) -> float:
	var fx := clampf((x - origin.x) / cell, 0.0, cols - 1.001)
	var fz := clampf((z - origin.y) / cell, 0.0, rows - 1.001)
	var c := int(fx)
	var i := int(fz) * cols + c
	fx -= c
	fz -= int(fz)
	return lerpf(lerpf(heights[i], heights[i + 1], fx), lerpf(heights[i + cols], heights[i + cols + 1], fx), fz)


func ground(x: float, z: float) -> Vector3:
	return Vector3(x, height_at(x, z), z)


func normal_at(x: float, z: float) -> Vector3:
	var d := cell * 0.5
	return Vector3(height_at(x - d, z) - height_at(x + d, z), 2.0 * d, height_at(x, z - d) - height_at(x, z + d)).normalized()


func surface_at(x: float, z: float) -> int:
	var c := floori((x - origin.x) / s_cell)
	var r := floori((z - origin.y) / s_cell)
	if c < 0 or r < 0 or c >= s_cols or r >= s_rows:
		return Surface.OUT
	return surfaces[r * s_cols + c]


func tree_count() -> int:
	@warning_ignore("integer_division")
	return trees.size() / TREE_STRIDE


## Indexes of trees whose crown may reach (x, z).
func trees_near(x: float, z: float) -> PackedInt32Array:
	return _tree_cells.get(_tree_key(x, z), PackedInt32Array())


func hole(number: int) -> HoleData:
	for h in holes:
		if h.number == number:
			return h
	return null


func tee_position(h: HoleData, tee_index: int) -> Vector3:
	var t := h.tees[clampi(tee_index, 0, h.tees.size() - 1)]
	return ground(t.x, t.y)


func pin_position(h: HoleData) -> Vector3:
	return ground(h.pin.x, h.pin.y)


func to_dict() -> Dictionary:
	return {
		format = FORMAT, id = id, name = name, place = place, attribution = attribution, lat = lat, lon = lon,
		altitude_m = altitude_m, stimp = stimp, climate = climate, origin = origin, cols = cols, rows = rows, cell = cell,
		heights = heights, s_cols = s_cols, s_rows = s_rows, s_cell = s_cell, surfaces = surfaces,
		areas = areas, trees = trees, holes = holes.map(func(h: HoleData) -> Dictionary: return h.to_dict()),
	}


## Reads a saved or received course. Returns null if it is damaged or from an unknown version.
static func from_dict(d: Dictionary) -> CourseData:
	if d.get("format") != FORMAT or not (d.get("holes") is Array) or not (d.get("areas") is Array):
		return null
	var c := CourseData.new()
	for key: String in ["id", "name", "place", "attribution", "lat", "lon", "altitude_m", "stimp", "origin", "cols", "rows", "cell", "heights", "s_cols", "s_rows", "s_cell", "surfaces", "trees"]:
		if typeof(d.get(key)) != typeof(c.get(key)):
			return null
		c.set(key, d[key])
	if d.get("climate") is String:
		c.climate = d.climate
	if not (is_finite(c.cell) and is_finite(c.s_cell) and c.origin.is_finite() and is_finite(c.altitude_m) and is_finite(c.stimp) and is_finite(c.lat) and is_finite(c.lon)):
		return null
	if c.cols < 2 or c.rows < 2 or c.cell <= 0.0 or c.s_cell <= 0.0 or c.s_cols < 1 or c.s_rows < 1:
		return null
	if c.heights.size() != c.cols * c.rows or c.surfaces.size() != c.s_cols * c.s_rows or c.trees.size() % TREE_STRIDE != 0:
		return null
	var sorted := c.surfaces.duplicate()
	sorted.sort()
	if sorted[-1] >= Surface.COUNT:
		return null
	for v in c.heights:
		if not is_finite(v):
			return null
	for v in c.trees:
		if not is_finite(v):
			return null
	for i in c.tree_count():
		if c.trees[i * TREE_STRIDE + 3] < 0.0 or c.trees[i * TREE_STRIDE + 3] > 30.0:
			return null
	for a: Variant in d.areas:
		if not (a is Dictionary and a.get("surface") is int and a.surface >= 0 and a.surface < Surface.COUNT and a.get("rings") is Array):
			return null
		for ring: Variant in a.rings:
			if not ring is PackedVector2Array or not _all_finite(ring):
				return null
		c.areas.append(a)
	for h: Variant in d.holes:
		if not h is Dictionary:
			return null
		var hd: HoleData = HoleData.new().from_dict(h)
		if hd.tees.is_empty() or hd.line.size() < 2 or not (_all_finite(hd.tees) and _all_finite(hd.line) and hd.pin.is_finite()):
			return null
		c.holes.append(hd)
	if c.holes.is_empty():
		return null
	c.prepare()
	return c


static func _all_finite(points: PackedVector2Array) -> bool:
	for p in points:
		if not p.is_finite():
			return false
	return true


static func _tree_key(x: float, z: float) -> Vector2i:
	return Vector2i(floori(x / _TREE_CELL), floori(z / _TREE_CELL))
