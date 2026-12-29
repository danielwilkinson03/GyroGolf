class_name CourseBuilder
## Turns the map, the holes, the heights and the canopy into a playable CourseData. Pure work, run
## on a worker thread.

const _MAX_HEIGHT_POINTS := 1100000
const _MAX_SURFACE_CELLS := 12000000

var _map: OsmMap
var _course := CourseData.new()
var _drafts: Array = []
var _rect: Rect2
## surface -> Array of shapes (rings), in the order they are painted
var _shapes := {}
var _streams: Array[bool] = []   ## for each water shape: runs downhill
var _seas: Array[bool] = []


## `loop` is one entry of HolePlan.build().
static func build(id: String, name: String, place: String, map: OsmMap, loop: Dictionary, heights: HeightMap, canopy: CanopyMap) -> CourseData:
	var b := CourseBuilder.new()
	b._map = map
	b._drafts = loop.holes
	b._rect = area(map, [loop])
	var c := b._course
	c.id = id
	c.name = name
	c.place = place
	c.lat = map.frame.lat0
	c.lon = map.frame.lon0
	c.attribution = _credits(heights, canopy)
	b._collect_shapes()
	b._sample_heights(heights)
	c.climate = b._climate(canopy)
	if c.climate == "desert" or map.course.wild:
		b._add_unmown_land()
	b._paint(canopy)
	b._add_holes()
	b._shape_ground(heights.fine)
	TreePlanter.plant(c, map, canopy, b._shapes[Surface.WOODS] as Array[Array])
	c.prepare()
	return c


## The ground needed for these loops: the course with some land round it, but not the far corners of
## a big resort.
static func area(map: OsmMap, loops: Array) -> Rect2:
	var outline := Rect2()
	for rings: Array in map.course.pieces:
		var box := Shapes.bounds(rings[0])
		outline = box if outline.size == Vector2.ZERO else outline.merge(box)
	var played := Rect2()
	for loop: Dictionary in loops:
		for d: HolePlan.Draft in loop.holes:
			var points := d.line + d.tees
			if d.green.size():
				points += d.green[0]
			var box := Shapes.bounds(points)
			played = box if played.size == Vector2.ZERO else played.merge(box)
	var r := outline.grow(80.0).intersection(played.grow(250.0)).merge(played.grow(90.0))
	var a := r.position.floor()
	return Rect2(a, (r.end - a).ceil())


# ---------- outlines ----------

func _collect_shapes() -> void:
	for s in Surface.PAINT_ORDER:
		_shapes[s] = [] as Array[Array]
	var course_area: float = _map.course.area
	for s in _map.shapes:
		if not _rect.intersects(s.bounds):
			continue
		var surface: int = s.surface
		if surface == Surface.DEEP_ROUGH and Shapes.area(s.rings[0]) > course_area * 0.6:
			continue # someone tagged the whole course as meadow
		if surface == Surface.PATH and not _in_course(s.bounds.get_center()):
			continue
		var cut := 1.2 if surface == Surface.TEE else 4.0
		var rounded: Array = s.rings
		if surface != Surface.PATH:
			rounded = s.rings.map(func(r: PackedVector2Array) -> PackedVector2Array: return Shapes.smooth(r, cut))
		for rings in Shapes.clip_to_rect(rounded, _rect):
			_shapes[surface].append(rings)
			if surface == Surface.WATER:
				_streams.append(s.flow)
				_seas.append(s.tags.get("natural") == "coastline")
	for d: HolePlan.Draft in _drafts:
		_add_missing(d)
	for green: Array in _shapes[Surface.GREEN]:
		_shapes[Surface.FRINGE].append([Shapes.grow(green[0], 1.5)])
	_open_water_round_play()


func _in_course(p: Vector2) -> bool:
	return _map.course.pieces.any(func(rings: Array) -> bool: return Shapes.contains(rings, p))


func _add_missing(d: HolePlan.Draft) -> void:
	var length := Shapes.line_length(d.line)
	var along := (d.pin - Shapes.point_along(d.line, length - 60.0)).normalized()
	if d.green.is_empty() or not Shapes.contains(d.green, d.pin):
		d.green = [Shapes.blob(d.pin, along, 14.0, 11.0, d.number)]
		_shapes[Surface.GREEN].append(d.green)
	for i in d.tees.size():
		var on_tee: bool = _shapes[Surface.TEE].any(func(rings: Array) -> bool: return Shapes.contains(rings, d.tees[i]))
		if on_tee:
			continue
		var ahead := (Shapes.point_along(d.line, 60.0) - d.tees[i]).normalized()
		var p := d.tees[i]
		for step in 14:
			p = d.tees[i] + ahead * step * 3.0
			if not _is_wet_or_sand(p):
				break
		d.tees[i] = p
		var side := ahead.orthogonal()
		var box := PackedVector2Array([p - ahead * 4.5 - side * 3.5, p + ahead * 4.5 - side * 3.5, p + ahead * 4.5 + side * 3.5, p - ahead * 4.5 + side * 3.5])
		_shapes[Surface.TEE].append([Shapes.smooth(box, 1.0)])
	d.line[0] = d.tees[0]
	_add_missing_fairway(d, length)


func _add_missing_fairway(d: HolePlan.Draft, length: float) -> void:
	if length < 140.0:
		return
	var first := 25.0 if length < 225.0 else clampf(length * 0.33, 70.0, 150.0)
	first = length - 35.0 if length < 225.0 else first
	var hits := 0
	var n := 0
	for at in range(int(first), int(length) - 15, 12):
		n += 1
		var p := Shapes.point_along(d.line, at)
		if _shapes[Surface.FAIRWAY].any(func(rings: Array) -> bool:
				return Shapes.bounds(rings[0]).grow(14.0).has_point(p) and (Shapes.contains(rings, p) or Shapes.edge_distance(rings[0], p) < 14.0)):
			hits += 1
	if n == 0 or hits >= n * 0.25 or (length < 225.0 and _map.shapes.any(func(s: Dictionary) -> bool: return s.surface == Surface.FAIRWAY)):
		return
	# Round the bends, then widen.
	var line := PackedVector2Array()
	var at := first
	while at < length - 14.0:
		line.append((Shapes.point_along(d.line, at - 25.0) + Shapes.point_along(d.line, at) * 2.0 + Shapes.point_along(d.line, minf(at + 25.0, length))) * 0.25)
		at += 12.0
	line.append(Shapes.point_along(d.line, length - 14.0))
	for rings in Shapes.widen_line(line, 32.0 if length > 225.0 else 20.0):
		_shapes[Surface.FAIRWAY].append(rings)


## Where someone has outlined the mown rough of a desert or prairie course, the rest of its land is
## wild. Elsewhere it is more likely mown and only partly mapped. Holes without those outlines keep mown grass round them, as there is no telling.
func _add_unmown_land() -> void:
	var grass: Array[Array] = []
	for d: HolePlan.Draft in _drafts:
		if not _has_mapped_rough(d):
			grass.append_array(Shapes.widen_line(d.line, 90.0))
			grass.append([Shapes.grow(d.green[0], 30.0)])
	if grass.size() and not _drafts.any(_has_mapped_rough):
		return
	var land: Array[Array] = []
	for rings: Array in _map.course.pieces:
		# A little past the outline, where play beside a hole is still in bounds.
		land.append_array(Shapes.clip_to_rect([Shapes.grow(rings[0], 35.0)] + rings.slice(1), _rect))
	for mown: Array[Array] in [_shapes[Surface.ROUGH], grass, _shapes[Surface.FAIRWAY], _shapes[Surface.GREEN], _shapes[Surface.TEE]]:
		for rings in mown:
			# Starting a few metres off the grass closes the narrow gaps that paths leave between
			# outlines. An outline that almost closes on itself then goes right round some wild land.
			var grown := Shapes.offset(rings[0], 2.5)
			var gaps := grown.filter(func(r: PackedVector2Array) -> bool: return Geometry2D.is_polygon_clockwise(r))
			if mown == _shapes[Surface.ROUGH]:
				for i in range(1, rings.size()):
					gaps.append_array(Shapes.offset(rings[i], -2.5))
			var next: Array[Array] = []
			for piece in land:
				next.append_array(Shapes.subtract(piece, Shapes.grow(rings[0], 2.5)))
				for gap in gaps:
					next.append_array(Shapes.overlap(piece, gap))
			land = next
	_shapes[Surface.DEEP_ROUGH].append_array(land.filter(func(rings: Array) -> bool: return Shapes.area(rings[0]) > 60.0))


func _has_mapped_rough(d: HolePlan.Draft) -> bool:
	var mown := _map.shapes.filter(func(s: Dictionary) -> bool: return s.surface == Surface.ROUGH and s.tags.get("golf") != "driving_range")
	var length := Shapes.line_length(d.line)
	var hits := 0
	var n := 0
	for at in range(int(length * 0.4), int(length), 15):
		var p := Shapes.point_along(d.line, at)
		var side := (Shapes.point_along(d.line, at + 10.0) - Shapes.point_along(d.line, at - 10.0)).normalized().orthogonal()
		for off: float in [-28.0, -20.0, 20.0, 28.0]:
			n += 1
			hits += int(mown.any(func(s: Dictionary) -> bool: return Shapes.contains(s.rings, p + side * off)))
	return hits > n * 0.2


func _is_wet_or_sand(p: Vector2) -> bool:
	for s: int in [Surface.WATER, Surface.BUNKER, Surface.GREEN]:
		for rings: Array in _shapes[s]:
			if Shapes.contains(rings, p):
				return true
	return false


## Water and sand are painted last. Cut greens and tees out of them, or an island green mapped
## inside its lake would drown.
func _open_water_round_play() -> void:
	var keep: Array[PackedVector2Array] = []
	for rings: Array in _shapes[Surface.GREEN]:
		keep.append(Shapes.grow(rings[0], 2.0))
	for rings: Array in _shapes[Surface.TEE]:
		keep.append(Shapes.grow(rings[0], 1.0))
	for d: HolePlan.Draft in _drafts:
		for t in d.tees:
			keep.append(Shapes.blob(t, Vector2.RIGHT, 3.0, 3.0, 0))
	for surface: int in [Surface.WATER, Surface.BUNKER]:
		var streams: Array[bool] = []
		var seas: Array[bool] = []
		var out: Array[Array] = []
		for i in _shapes[surface].size():
			var pieces: Array[Array] = [_shapes[surface][i]]
			for k in keep:
				var box := Shapes.bounds(k)
				var next: Array[Array] = []
				for rings in pieces:
					if Shapes.bounds(rings[0]).intersects(box) and Geometry2D.intersect_polygons(rings[0], k).size():
						next.append_array(Shapes.subtract(rings, k))
					else:
						next.append(rings)
				pieces = next
			for rings in pieces:
				out.append(rings)
				if surface == Surface.WATER:
					streams.append(_streams[i])
					seas.append(_seas[i])
		_shapes[surface] = out
		if surface == Surface.WATER:
			_streams = streams
			_seas = seas


# ---------- grids ----------

func _sample_heights(heights: HeightMap) -> void:
	var c := _course
	c.origin = _rect.position
	c.cell = 2.0
	while (_rect.size.x / c.cell + 1) * (_rect.size.y / c.cell + 1) > _MAX_HEIGHT_POINTS:
		c.cell += 0.5
	c.cols = ceili(_rect.size.x / c.cell) + 1
	c.rows = ceili(_rect.size.y / c.cell) + 1
	c.heights = heights.sample(c.origin, c.cell, c.cols, c.rows)
	if _map.by_sea:
		for i in c.heights.size():
			c.heights[i] = maxf(c.heights[i], 0.6) # dry land; the sea itself is lowered to 0 later
	var low := INF
	for h in c.heights:
		low = minf(low, h)
	c.altitude_m = floorf(low)
	if _map.by_sea:
		c.altitude_m = minf(c.altitude_m, 0.0)
	for i in c.heights.size():
		c.heights[i] -= c.altitude_m


func _paint(canopy: CanopyMap) -> void:
	var c := _course
	c.s_cell = 1.0 if _rect.get_area() <= _MAX_SURFACE_CELLS else 2.0
	c.s_cols = ceili(_rect.size.x / c.s_cell)
	c.s_rows = ceili(_rect.size.y / c.s_cell)
	var img := Image.create_empty(c.s_cols, c.s_rows, false, Image.FORMAT_L8)
	img.fill(_code(Surface.ROUGH))
	for surface in Surface.PAINT_ORDER:
		if surface == Surface.WOODS and canopy:
			_paint_canopy(img, canopy)
		for rings: Array in _shapes[surface]:
			_fill(img, rings, surface)
	# In bounds is inside the course outline (but not gardens left out of it), on a neighbouring
	# course, since most clubs let you play off it, and right beside any hole. Water counts anywhere.
	var bounds := Image.create_empty(c.s_cols, c.s_rows, false, Image.FORMAT_LA8)
	for rings: Array in _map.course.pieces:
		_fill_color(bounds, rings, Color.WHITE)
	for o in _map.others:
		for rings: Array in o.pieces:
			if _rect.intersects(Shapes.bounds(rings[0])):
				_fill_color(bounds, rings, Color.WHITE)
	for d: HolePlan.Draft in _drafts:
		_fill_color(bounds, [Shapes.grow(d.green[0], 25.0)], Color.WHITE)
		for rings in Shapes.widen_line(d.line, 70.0):
			_fill_color(bounds, [rings[0]], Color.WHITE)
		for t in d.tees:
			_fill_color(bounds, [Shapes.blob(t, Vector2.RIGHT, 15.0, 15.0, 0)], Color.WHITE)
	for rings: Array in _shapes[Surface.WATER]:
		_fill_color(bounds, rings, Color.WHITE)
	var painted := img
	img = Image.create_empty(c.s_cols, c.s_rows, false, Image.FORMAT_L8)
	img.fill(_code(Surface.OUT))
	img.blit_rect_mask(painted, bounds, Rect2i(0, 0, c.s_cols, c.s_rows), Vector2i.ZERO)
	c.surfaces = img.get_data()
	for surface in Surface.PAINT_ORDER:
		for rings: Array in _shapes[surface]:
			var typed: Array[PackedVector2Array] = []
			typed.assign(rings)
			c.areas.append({ surface = surface, rings = typed })


func _fill(img: Image, rings: Array, surface: int) -> void:
	_fill_color(img, rings, _code(surface))


func _fill_color(img: Image, rings: Array, color: Color) -> void:
	var c := _course
	for s in Shapes.spans(rings, c.origin + Vector2.ONE * c.s_cell * 0.5, c.s_cell, c.s_cols, c.s_rows):
		img.fill_rect(Rect2i(s.y, s.x, s.z - s.y, 1), color)


## Woods as the canopy map shows them: a soft-edged patch wherever most of the ground is covered.
func _paint_canopy(img: Image, canopy: CanopyMap) -> void:
	const STEP := 5.0
	var c := _course
	var cols := ceili(_rect.size.x / STEP) + 1
	var rows := ceili(_rect.size.y / STEP) + 1
	var cover := PackedFloat32Array()
	cover.resize(cols * rows)
	for r in rows:
		for col in cols:
			if canopy.at(c.origin + Vector2(col, r) * STEP) >= 4:
				cover[r * cols + col] = 1.0
	cover = HeightMap._blur_rows(HeightMap._blur_rows(cover, cols, rows, 1), rows, cols, 1)
	for y in c.s_rows:
		var fz := (y + 0.5) * c.s_cell / STEP
		var r := mini(int(fz), rows - 2)
		fz -= r
		var from := -1.0
		var before := 0.0
		for col in cols:
			var v := lerpf(cover[r * cols + col], cover[(r + 1) * cols + col], fz) - 0.6
			if (v > 0.0) != (from >= 0.0):
				var x := (col - v / (v - before) if col > 0 else 0.0) * STEP / c.s_cell
				if from < 0.0:
					from = x
				else:
					img.fill_rect(Rect2i(roundi(from), y, roundi(x) - roundi(from), 1), _code(Surface.WOODS))
					from = -1.0
			before = v
		if from >= 0.0:
			img.fill_rect(Rect2i(roundi(from), y, c.s_cols - roundi(from), 1), _code(Surface.WOODS))


## The grey that an 8-bit image stores as exactly this number, whether Godot rounds it (since 4.8) or cuts it off.
static func _code(surface: int) -> Color:
	var v := (surface + 0.25) / 255.0
	return Color(v, v, v)


# ---------- the rest ----------

func _add_holes() -> void:
	for d: HolePlan.Draft in _drafts:
		var h := HoleData.new()
		h.number = d.number
		h.par = d.par
		h.stroke_index = d.stroke_index
		h.name = d.name
		h.tees = d.tees
		h.pin = d.pin
		h.line = d.line
		h.length_m = Shapes.line_length(d.line)
		_course.holes.append(h)


func _shape_ground(fine: bool) -> void:
	var c := _course
	var levels := PackedFloat32Array()
	var water: Array[Array] = _shapes[Surface.WATER]
	for i in water.size():
		levels.append(GroundShaper.water_level(c, water[i][0], _streams[i], _seas[i]))
	var noise := FastNoiseLite.new()
	noise.seed = hash(c.id) & 0xffff
	noise.frequency = 1.0 / 26.0
	var flats: Array[Array] = []
	flats.assign(_shapes[Surface.GREEN] + _shapes[Surface.TEE])
	var owner := GroundShaper.owners(c, flats)
	for k in flats.size():
		var rings := flats[k]
		if k >= _shapes[Surface.GREEN].size():
			GroundShaper.tee(c, rings, owner, k, fine)
			continue
		var pins := PackedVector2Array()
		for d: HolePlan.Draft in _drafts:
			if Geometry2D.is_point_in_polygon(d.pin, rings[0]):
				pins.append(d.pin)
		GroundShaper.green(c, rings, owner, k, pins, fine, noise)
	for rings: Array in _shapes[Surface.BUNKER]:
		if Shapes.area(rings[0]) < 3000.0:
			GroundShaper.bunker(c, rings)
	GroundShaper.water(c, water, levels)


func _climate(canopy: CanopyMap) -> String:
	var lat := _course.lat
	var lon := _course.lon
	if absf(lat) < 23.5 or lat > 15.0 and lat < 28.5 and lon < -50.0:
		if not (lon > 34.0 and lon < 60.0 and lat > 12.0):
			return "tropical"
	for box: Array in [[31.0, 37.5, -116.8, -106.0], [22.0, 31.0, -116.0, -104.0], [12.0, 33.0, -17.0, 60.0], [-32.0, -19.0, 118.0, 145.0], [-31.0, -17.0, 13.0, 21.0]]:
		if lat > box[0] and lat < box[1] and lon > box[2] and lon < box[3]:
			return "desert"
	if _map.by_sea and absf(lat) > 35.0:
		var covered := 0
		for i in 900:
			var p := _rect.position + _rect.size * Vector2(i % 30 + 0.5, i / 30 + 0.5) / 30.0
			if canopy and canopy.at(p) >= 4:
				covered += 1
		if canopy and covered < 90 or not canopy and _shapes[Surface.WOODS].is_empty():
			return "links"
	return "temperate"


static func _credits(heights: HeightMap, canopy: CanopyMap) -> String:
	const CREDIT := {
		ned = "3DEP, U.S. Geological Survey", ned13 = "3DEP, U.S. Geological Survey", ned19 = "3DEP, U.S. Geological Survey", ned_topobathy = "3DEP, U.S. Geological Survey",
		srtm = "SRTM, U.S. Geological Survey", gmted = "GMTED2010, U.S. Geological Survey", etopo1 = "ETOPO1, NOAA",
		eudem = "EU-DEM, produced using Copernicus data and information funded by the European Union",
		uk_lidar = "© Environment Agency copyright and/or database right 2015", austria = "© offene Daten Österreichs – DGM Österreich",
		data_gov_au = "© Commonwealth of Australia (Geoscience Australia) 2017", nzlinz = "© Crown copyright (c) Land Information New Zealand 2011",
		kartverket = "© Kartverket", mx_lidar = "INEGI, Continental relief, 2016", cdem = "Open Government Licence – Canada", nrcan_cdem = "Open Government Licence – Canada", arcticdem = "ArcticDEM, DigitalGlobe, Inc., NSF awards 1043681, 1559691 and 1542736",
	}
	var ground := PackedStringArray()
	for s: String in heights.sources:
		var credit: String = CREDIT.get(s, "")
		if credit != "" and not ground.has(credit):
			ground.append(credit)
	var text := "Course map © OpenStreetMap contributors (ODbL). Heights: Mapzen Terrain Tiles"
	if ground.size():
		text += " (%s)" % "; ".join(ground)
	if canopy:
		text += ". Trees: Meta and World Resources Institute canopy height maps, imagery © 2016 Vantor (CC BY 4.0)"
	return text + "."
