class_name GroundData
extends RefCounted
## Turns a CourseData into the pictures the course shaders read. `build` is slow and runs on a worker
## thread; `publish` hands the result to the graphics card on the main thread.
##
## Zone pictures hold the distance to the nearest edge of each kind of surface, not the surface itself.
## That is what keeps fairway and bunker edges smooth and sharp from a one metre grid.

const REACH := 4.0            ## metres of distance stored on each side of an edge, as in course.gdshaderinc
const STRAIGHT := 0.02         ## metres an outline may stray from a straight line and still count as one
const MOW_CELL := 8.0
const TOP_UNIT := 0.16        ## metres, as in ground.gdshader

## Surface -> picture (0 or 1) and colour channel.
const CHANNELS := {
	Surface.FAIRWAY: Vector2i(0, 0), Surface.TEE: Vector2i(0, 0), Surface.GREEN: Vector2i(0, 1),
	Surface.FRINGE: Vector2i(0, 2), Surface.BUNKER: Vector2i(0, 3), Surface.WATER: Vector2i(1, 0),
	Surface.PATH: Vector2i(1, 1), Surface.DEEP_ROUGH: Vector2i(1, 2), Surface.WOODS: Vector2i(1, 3),
}

## Grass tint and sand colour (linear) for each climate.
const CLIMATES := {
	temperate = [Vector3(0.98, 1.20, 1.08), Vector3(0.71, 0.60, 0.42)],
	links = [Vector3(1.08, 1.17, 0.96), Vector3(0.68, 0.58, 0.40)],
	desert = [Vector3(1.04, 1.21, 1.00), Vector3(0.72, 0.56, 0.36)],
	tropical = [Vector3(0.93, 1.26, 1.04), Vector3(0.80, 0.74, 0.62)],
}

var course: CourseData
var _height: Image
var _normal: Image
var _zones: Array[Image] = []
var _mow: Image
var _boxes: Array[Rect2] = []             ## around the line of play of each hole
var _open := PackedByteArray()
var _tops := PackedByteArray()            ## treetops above the ground in units of TOP_UNIT, for reflections in water
var _season: TimeOfYear
var _litter := PackedByteArray()          ## how close a tree that sheds its leaves stands, 255 = far
var _shade_cell := 2.0
var _shade_size := Vector2i.ZERO
var _textures := {}                        ## shader parameter -> its picture; a new shade replaces the last


func _init(p_course: CourseData, p_season := TimeOfYear.new()) -> void:
	course = p_course
	_season = p_season


func build(progress: Callable) -> void:
	_height = Image.create_from_data(course.cols, course.rows, false, Image.FORMAT_RF, course.heights.to_byte_array())
	# All with high priority (true): Godot runs the others on only a third of the processor cores.
	var jobs: Array[int] = [
		WorkerThreadPool.add_task(_build_normals, true),
		WorkerThreadPool.add_task(_build_mowing, true),
		WorkerThreadPool.add_task(_build_open_sky, true),
	]
	_build_zones(progress)
	for job in jobs:
		WorkerThreadPool.wait_for_task_completion(job)


func publish() -> void:
	var size := course.size_m()
	RenderingServer.global_shader_parameter_set(&"course_rect", Vector4(course.origin.x, course.origin.y, size.x, size.y))
	RenderingServer.global_shader_parameter_set(&"course_grid", Vector4(course.cols, course.rows, course.cell, 1.0 if course.climate == "desert" else 0.0))
	var look: Array = CLIMATES.get(course.climate, CLIMATES.temperate)
	RenderingServer.global_shader_parameter_set(&"course_grass_tint", look[0])
	RenderingServer.global_shader_parameter_set(&"course_sand", look[1])
	RenderingServer.global_shader_parameter_set(&"course_sizes", Vector4(course.s_cols * course.s_cell, course.s_rows * course.s_cell,
			_shade_size.x * _shade_cell, _shade_size.y * _shade_cell))
	_set_texture(&"course_height", _height)
	_set_texture(&"course_normal", _normal)
	_set_texture(&"course_zone_a", _zones[0])
	_set_texture(&"course_zone_b", _zones[1])
	_set_texture(&"course_mow", _mow)


## Shade under and beside the trees, for the light coming from `to_sun`. Safe on a worker thread.
func shade_image(to_sun: Vector3) -> Image:
	var w := _shade_size.x
	var h := _shade_size.y
	var sun := PackedByteArray()
	sun.resize(w * h)
	sun.fill(255)
	var flat := Vector2(to_sun.x, to_sun.z)
	var slope := clampf(flat.length() / maxf(to_sun.y, 0.05), 0.0, 6.0)
	var away := -flat.normalized() if flat.length() > 0.01 else Vector2.ZERO
	for i in course.tree_count():
		var o := i * CourseData.TREE_STRIDE
		var tall := course.trees[o + 2]
		var r := course.trees[o + 3] * 0.9
		var middle := tall * 0.6
		# A crown's shadow is its outline pulled out along the light.
		var long := sqrt(r * r + pow(tall * 0.38 * slope, 2.0))
		var c := (Vector2(course.trees[o], course.trees[o + 1]) + away * middle * slope - course.origin) / _shade_cell
		_stamp(sun, w, h, c, away if away != Vector2.ZERO else Vector2.RIGHT, maxf(long / _shade_cell, 0.8), maxf(r / _shade_cell, 0.8), lerpf(0.22, 0.72, _season.thinned(int(course.trees[o + 4]))))
	var both := PackedByteArray()
	both.resize(w * h * 4)
	for i in w * h:
		both[i * 4] = _open[i]
		both[i * 4 + 1] = sun[i]
		both[i * 4 + 2] = _tops[i]
		both[i * 4 + 3] = _litter[i]
	return Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, both)


func publish_shade(image: Image) -> void:
	_set_texture(&"course_shade", image)


func _set_texture(name: StringName, image: Image) -> void:
	var texture := ImageTexture.create_from_image(image)
	_textures[name] = texture                      # globals do not keep textures alive
	RenderingServer.global_shader_parameter_set(name, texture)


func _build_normals() -> void:
	var bytes := PackedByteArray()
	var heights := course.heights
	var cols := course.cols
	bytes.resize(cols * course.rows * 2)
	var k := 1.0 / (2.0 * course.cell)
	var i := 0
	for r in course.rows:
		var up := maxi(r - 1, 0) * cols
		var down := mini(r + 1, course.rows - 1) * cols
		var row := r * cols
		for c in cols:
			var dx := (heights[row + mini(c + 1, cols - 1)] - heights[row + maxi(c - 1, 0)]) * k
			var dz := (heights[down + c] - heights[up + c]) * k
			var len := sqrt(1.0 + dx * dx + dz * dz)
			bytes[i] = int((-dx / len * 0.5 + 0.5) * 255.0 + 0.5)
			bytes[i + 1] = int((-dz / len * 0.5 + 0.5) * 255.0 + 0.5)
			i += 2
	_normal = Image.create_from_data(course.cols, course.rows, false, Image.FORMAT_RG8, bytes)


func _build_zones(progress: Callable) -> void:
	# One texel per surface cell, so its centre is half a cell in; course_uv spans the height grid.
	var layers: Array[PackedByteArray] = [PackedByteArray(), PackedByteArray()]
	for k in 2:
		layers[k].resize(course.s_cols * course.s_rows * 4)
	# One job for each kind of surface: they write different bytes, so they cannot get in each other's way.
	var kinds := {}
	for area in course.areas:
		var at: Vector2i = CHANNELS.get(area.surface, Vector2i(-1, -1))
		if at.x >= 0:
			kinds.get_or_add(at, []).append(area)
	var places := kinds.keys()
	var job := WorkerThreadPool.add_group_task(func(i: int) -> void:
		var at: Vector2i = places[i]
		for area in kinds[at]:
			_fill(layers[at.x], at.y, area.rings)
		_edges(layers[at.x], at.y, kinds[at])
		progress.call(0.1 + 0.6 * i / places.size()), places.size(), -1, true)
	WorkerThreadPool.wait_for_group_task_completion(job)
	# Woods found from the air have no outline, only cells in the surface grid.
	var second := layers[1]
	var surfaces := course.surfaces             # its own copy of the reference: threads that share one hold each other up
	var wide := course.s_cols
	job = WorkerThreadPool.add_group_task(func(row: int) -> void:
		for i in range(row * wide, (row + 1) * wide):
			var here := surfaces[i]
			if here == Surface.WOODS:
				if second[i * 4 + 3] < 190:
					second[i * 4 + 3] = 190
			elif here == Surface.TEE:               # tees share a channel with fairways, but lie on top of paths
				second[i * 4 + 1] = 0, course.s_rows, -1, true)
	WorkerThreadPool.wait_for_group_task_completion(job)
	if course.climate == "desert":
		_fill_desert_outside(layers[1])
	for k in 2:
		_zones.append(Image.create_from_data(course.s_cols, course.s_rows, false, Image.FORMAT_RGBA8, layers[k]))


## Nobody waters the land round a desert course either. It has no outline, only cells in the surface grid.
## The picture's edge goes on for ever, so this also covers the hills beyond the map.
func _fill_desert_outside(bytes: PackedByteArray) -> void:
	var deep: int = CHANNELS[Surface.DEEP_ROUGH].y
	var w := course.s_cols
	var reach := ceili(REACH / course.s_cell)
	for i in course.surfaces.size():
		if course.surfaces[i] != Surface.OUT:
			continue
		bytes[i * 4 + deep] = 255
		var x := i % w
		@warning_ignore("integer_division")
		var y := i / w
		# Desert on both sides of the course boundary: no line between them.
		for n: Vector2i in [Vector2i(x - 1, y), Vector2i(x + 1, y), Vector2i(x, y - 1), Vector2i(x, y + 1)]:
			if n.x < 0 or n.y < 0 or n.x >= w or n.y >= course.s_rows or course.surfaces[n.y * w + n.x] != Surface.DEEP_ROUGH:
				continue
			for r in range(maxi(0, y - reach), mini(course.s_rows, y + reach + 1)):
				for c in range(maxi(0, x - reach), mini(w, x + reach + 1)):
					if course.surfaces[r * w + c] == Surface.DEEP_ROUGH:
						bytes[(r * w + c) * 4 + deep] = 255
			break


## Everything well inside the outline gets the largest distance.
func _fill(bytes: PackedByteArray, channel: int, rings: Array) -> void:
	var top := INF
	var bottom := -INF
	for p: Vector2 in rings[0]:
		top = minf(top, p.y)
		bottom = maxf(bottom, p.y)
	var o := course.origin
	var cell := course.s_cell
	for row in range(maxi(0, floori((top - o.y) / cell)), mini(course.s_rows, ceili((bottom - o.y) / cell))):
		var z := o.y + (row + 0.5) * cell
		var cuts := PackedFloat32Array()
		for ring: PackedVector2Array in rings:
			var a := ring[-1]
			for b in ring:
				if (a.y <= z) != (b.y <= z):
					cuts.append(a.x + (z - a.y) / (b.y - a.y) * (b.x - a.x))
				a = b
		cuts.sort()
		for i in range(0, cuts.size() - 1, 2):
			var from := maxi(0, ceili((cuts[i] - o.x) / cell - 0.5))
			var to := mini(course.s_cols, ceili((cuts[i + 1] - o.x) / cell - 0.5))
			var at := (row * course.s_cols + from) * 4 + channel
			for _c in range(from, to):
				bytes[at] = 255
				at += 4


## Near an outline the stored value slopes from 0 (REACH outside) to 255 (REACH inside).
func _edges(bytes: PackedByteArray, channel: int, areas: Array) -> void:
	var best := PackedFloat32Array()          # smallest squared distance to an outline, for every cell
	best.resize(course.s_cols * course.s_rows)
	best.fill(INF)
	var near := PackedInt32Array()            # the cells that have one
	for area in areas:
		for ring: PackedVector2Array in area.rings:
			var corners := _corners(ring)
			var a := corners[-1]
			for b in corners:
				var steps := maxi(1, ceili(a.distance_to(b) / 6.0))
				for i in steps:
					var from := a.lerp(b, float(i) / steps)
					var to := a.lerp(b, float(i + 1) / steps)
					if from != to and not (areas.size() > 1 and _is_inner(bytes, channel, from, to)):
						_near(best, near, from, to)
				a = b
	for i in near:
		var at := i * 4 + channel
		var dist := sqrt(best[i])
		if bytes[at] == 255:
			bytes[at] = int(minf(254.0, 127.5 + dist / REACH * 127.5))
		else:
			bytes[at] = int(127.5 - dist / REACH * 127.5)


## The outline without the points that lie on a straight line, to within what one step of the picture can show.
## Traced curves have a point every metre or less, and every piece of outline costs the same.
static func _corners(ring: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array([ring[0]])
	var last := 0
	for i in range(2, ring.size()):
		var a := ring[last]
		var way := a.direction_to(ring[i])
		var straight := a.distance_to(ring[i]) < 12.0
		for k in range(last + 1, i):
			if not straight:
				break
			var off := ring[k] - a
			straight = absf(off.cross(way)) < STRAIGHT and off.dot(way) >= 0.0
		if not straight:
			last = i - 1
			out.append(ring[last])
	if ring.size() > 1:
		out.append(ring[-1])
	return out


## A piece of outline with the same surface on both sides, where two areas overlap, is not an edge.
func _is_inner(bytes: PackedByteArray, channel: int, a: Vector2, b: Vector2) -> bool:
	var side := (b - a).normalized().orthogonal() * course.s_cell * 1.5
	for p: Vector2 in [(a + b) * 0.5 + side, (a + b) * 0.5 - side]:
		var cell := Vector2i(((p - course.origin) / course.s_cell).floor())
		if cell.x < 0 or cell.y < 0 or cell.x >= course.s_cols or cell.y >= course.s_rows:
			return false
		if bytes[(cell.y * course.s_cols + cell.x) * 4 + channel] != 255:
			return false
	return true


## Keeps the smallest squared distance from every cell near this piece of outline. Runs millions of times, hence the plain numbers.
func _near(best: PackedFloat32Array, near: PackedInt32Array, a: Vector2, b: Vector2) -> void:
	var o := course.origin
	var cell := course.s_cell
	var dx := b.x - a.x
	var dy := b.y - a.y
	var over := 1.0 / (dx * dx + dy * dy)
	var c0 := maxi(0, floori((minf(a.x, b.x) - REACH - o.x) / cell))
	var c1 := mini(course.s_cols - 1, floori((maxf(a.x, b.x) + REACH - o.x) / cell))
	var r0 := maxi(0, floori((minf(a.y, b.y) - REACH - o.y) / cell))
	var r1 := mini(course.s_rows - 1, floori((maxf(a.y, b.y) + REACH - o.y) / cell))
	for r in range(r0, r1 + 1):
		var y := o.y + (r + 0.5) * cell - a.y
		var x := o.x + (c0 + 0.5) * cell - a.x
		var i := r * course.s_cols + c0
		for _c in range(c0, c1 + 1):
			var along := clampf((x * dx + y * dy) * over, 0.0, 1.0)
			var ex := x - along * dx
			var ey := y - along * dy
			var dist := ex * ex + ey * ey
			if dist < REACH * REACH and dist < best[i]:
				if best[i] == INF:
					near.append(i)
				best[i] = dist
			i += 1
			x += cell


## Each hole is mown along its own line. Near a tee the direction is stored half as long: narrow stripes.
func _build_mowing() -> void:
	var size := course.size_m()
	var w := maxi(1, ceili(size.x / MOW_CELL))
	var h := maxi(1, ceili(size.y / MOW_CELL))
	var bytes := PackedByteArray()
	bytes.resize(w * h * 2)
	if course.climate == "links":                    # shared fairways and greens: one direction for all, faint
		_mow = Image.create(1, 1, false, Image.FORMAT_RG8)
		_mow.fill(Color(0.5, 0.56, 0.0))
		return
	for hole in course.holes:
		var box := Rect2(hole.line[0], Vector2.ZERO)
		for p in hole.line:
			box = box.expand(p)
		_boxes.append(box)
	var nearest := 0
	for r in h:
		for c in w:
			nearest = _nearest_hole(course.origin + Vector2((c + 0.5) / w * size.x, (r + 0.5) / h * size.y), nearest)
			_mow_cell(bytes, r * w + c, _line_of(course.holes[nearest]))
	for area in course.areas:                           # one direction for a whole fairway or green, even beside another hole
		if area.surface == Surface.FAIRWAY or area.surface == Surface.GREEN:
			_mow_area(bytes, w, h, area.rings[0])
	for hole in course.holes:
		var dir := (hole.line[1] - hole.line[0]).normalized() * 0.5
		for tee in hole.tees:
			for r in range(maxi(0, floori((tee.y - 16.0 - course.origin.y) / size.y * h)), mini(h, ceili((tee.y + 16.0 - course.origin.y) / size.y * h))):
				for c in range(maxi(0, floori((tee.x - 16.0 - course.origin.x) / size.x * w)), mini(w, ceili((tee.x + 16.0 - course.origin.x) / size.x * w))):
					var p := course.origin + Vector2((c + 0.5) / w * size.x, (r + 0.5) / h * size.y)
					if tee.distance_squared_to(p) < 260.0 and _has_tee(p):
						_mow_cell(bytes, r * w + c, dir)
	_mow = Image.create_from_data(w, h, false, Image.FORMAT_RG8, bytes)


static func _line_of(hole: HoleData) -> Vector2:
	return (hole.line[-1] - hole.line[0]).normalized()


## The hole whose line of play is closest. `guess` is tried first: neighbours mostly have the same one, and then a
## look at the box around each other hole is enough to rule it out.
func _nearest_hole(p: Vector2, guess: int) -> int:
	var winner := guess
	var best := Scatter.from_line(course.holes[guess], p)
	for i in course.holes.size():
		var box := _boxes[i]
		if i != guess and p.distance_to(p.clamp(box.position, box.end)) < best:
			var dist := Scatter.from_line(course.holes[i], p)
			if dist < best:
				best = dist
				winner = i
	return winner


## Whether a mowing cell shows a tee, and not mostly the fairway beside it.
func _has_tee(p: Vector2) -> bool:
	if course.surface_at(p.x, p.y) == Surface.FAIRWAY:
		return false
	for x in range(-1, 2):
		for z in range(-1, 2):
			if course.surface_at(p.x + x * MOW_CELL * 0.45, p.y + z * MOW_CELL * 0.45) == Surface.TEE:
				return true
	return false


static func _mow_cell(bytes: PackedByteArray, i: int, dir: Vector2) -> void:
	bytes[i * 2] = int((dir.x * 0.5 + 0.5) * 255.0)
	bytes[i * 2 + 1] = int((dir.y * 0.5 + 0.5) * 255.0)


## Mows an area along the hole that most of its outline is closest to.
func _mow_area(bytes: PackedByteArray, w: int, h: int, ring: PackedVector2Array) -> void:
	var votes := {}
	var nearest := 0
	for p in ring:
		nearest = _nearest_hole(p, nearest)
		votes[nearest] = votes.get(nearest, 0) + 1
	var most: int = votes.keys().reduce(func(a: int, b: int) -> int: return a if votes[a] >= votes[b] else b)
	var dir := _line_of(course.holes[most])
	var scale := Vector2(w, h) / course.size_m()
	var top := Vector2(INF, INF)
	var end := -top
	for p in ring:
		top = top.min(p)
		end = end.max(p)
	var from := Vector2i(((top - course.origin) * scale).floor()).clampi(0, maxi(w, h))
	var to := Vector2i(((end - course.origin) * scale).ceil())
	for r in range(from.y, mini(h, to.y)):
		for c in range(from.x, mini(w, to.x)):
			if Geometry2D.is_point_in_polygon(course.origin + Vector2(c + 0.5, r + 0.5) / scale, ring):
				_mow_cell(bytes, r * w + c, dir)
	# The cells that the outline runs through have their middle outside, but show some of this area.
	var a := ring[-1]
	for b in ring:
		for i in maxi(1, ceili(a.distance_to(b) / 4.0)):
			var cell := Vector2i(((a.move_toward(b, i * 4.0) - course.origin) * scale).floor())
			if cell.x >= 0 and cell.y >= 0 and cell.x < w and cell.y < h:
				_mow_cell(bytes, cell.y * w + cell.x, dir)
		a = b


func _build_open_sky() -> void:
	var size := course.size_m()
	_shade_cell = 1.0 if size.x * size.y < 800000.0 else 2.0
	_shade_size = Vector2i(ceili(size.x / _shade_cell), ceili(size.y / _shade_cell))
	_open.resize(_shade_size.x * _shade_size.y)
	_open.fill(255)
	_litter.resize(_open.size())
	_litter.fill(255)
	_tops.resize(_open.size())
	for i in course.tree_count():
		var o := i * CourseData.TREE_STRIDE
		var r := course.trees[o + 3] * 1.25 / _shade_cell
		_stamp(_open, _shade_size.x, _shade_size.y, (Vector2(course.trees[o], course.trees[o + 1]) - course.origin) / _shade_cell, Vector2.RIGHT, r, r, lerpf(0.45, 0.85, _season.thinned(int(course.trees[o + 4]))))
		if course.trees[o + 4] == 0.0:
			_stamp(_litter, _shade_size.x, _shade_size.y, (Vector2(course.trees[o], course.trees[o + 1]) - course.origin) / _shade_cell, Vector2.RIGHT, r * 1.25, r * 1.25, 0.0)
		_stamp_top((Vector2(course.trees[o], course.trees[o + 1]) - course.origin) / _shade_cell, course.trees[o + 3] / _shade_cell, course.trees[o + 2])


## A dome as high and wide as the tree.
func _stamp_top(c: Vector2, r: float, tall: float) -> void:
	r = maxf(r, 0.8)
	for y in range(maxi(0, floori(c.y - r)), mini(_shade_size.y - 1, ceili(c.y + r)) + 1):
		for x in range(maxi(0, floori(c.x - r)), mini(_shade_size.x - 1, ceili(c.x + r)) + 1):
			var k := (Vector2(x + 0.5, y + 0.5) - c).length_squared() / (r * r)
			if k < 1.0:
				var i := y * _shade_size.x + x
				_tops[i] = maxi(_tops[i], int(minf(tall * (1.0 - 0.45 * k) / TOP_UNIT, 255.0)))


## Darkens a soft-edged ellipse down to `darkest`.
static func _stamp(bytes: PackedByteArray, w: int, h: int, c: Vector2, axis: Vector2, a: float, b: float, darkest: float) -> void:
	var r := maxf(a, b)
	for y in range(maxi(0, floori(c.y - r)), mini(h - 1, ceili(c.y + r)) + 1):
		for x in range(maxi(0, floori(c.x - r)), mini(w - 1, ceili(c.x + r)) + 1):
			var d := Vector2(x + 0.5, y + 0.5) - c
			var u := d.dot(axis) / a
			var v := d.cross(axis) / b
			var k := u * u + v * v
			if k < 1.0:
				var i := y * w + x
				var value := int(255.0 * lerpf(darkest, 1.0, smoothstep(0.35, 1.0, k)))
				if value < bytes[i]:
					bytes[i] = value
