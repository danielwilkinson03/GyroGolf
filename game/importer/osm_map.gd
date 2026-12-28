class_name OsmMap
## Reads an OpenStreetMap (Overpass) answer into local metres, sorted into what a golf course needs.

const _WATERWAY_WIDTH := { river = 9.0, canal = 7.0, stream = 2.4, ditch = 1.6, drain = 1.6 }
const _MAX_POINTS := 400000

var frame: GeoFrame
## The course itself and every other golf course on the map: {name, rings, area}.
var course := {}
var others: Array[Dictionary] = []
## {surface, rings, bounds, tags, flow: bool (runs downhill, like a stream)}
var shapes: Array[Dictionary] = []
## {line, tags}
var hole_lines: Array[Dictionary] = []
var pins := PackedVector2Array()
var tee_spots := PackedVector2Array()
var green_spots := PackedVector2Array()
## {pos, height, kind}; kind -1 = unknown
var trees: Array[Dictionary] = []
var by_sea := false


## Query for everything needed, in one request. `box` = [south, west, north, east].
static func query(ref: String, box: Array) -> String:
	var b := "(%.6f,%.6f,%.6f,%.6f)" % box
	var kind := "way" if ref.begins_with("w") else "relation"
	return ("[out:json][timeout:25][maxsize:33554432];(%s(%s);" % [kind, ref.substr(1)]
		+ 'nwr["golf"]%s;' % b
		+ 'nwr["leisure"="golf_course"]%s;' % b
		+ 'way["natural"~"^(water|wood|scrub|heath|sand|beach|wetland|grassland|coastline|tree_row)$"]%s;' % b
		+ 'relation["natural"~"^(water|wood|scrub|heath|sand|beach|wetland)$"]%s;' % b
		+ 'nwr["landcover"="trees"]%s;' % b
		+ 'way["landuse"~"^(forest|meadow|reservoir|basin)$"]%s;' % b
		+ 'relation["landuse"~"^(forest|reservoir|basin)$"]%s;' % b
		+ 'way["waterway"~"^(river|stream|canal|ditch|drain)$"]%s;' % b
		+ 'way["highway"~"^(service|track|path|footway|cycleway|unclassified|residential|tertiary|secondary|primary)$"]%s;' % b
		+ 'node["natural"="tree"]%s;' % b
		+ ");out geom;")


## Returns null if the course outline is not in the answer.
static func parse(json: Dictionary, ref: String, box: Array) -> OsmMap:
	var elements: Variant = json.get("elements")
	if not elements is Array:
		return null
	var m := OsmMap.new()
	m.frame = GeoFrame.new((box[0] + box[2]) * 0.5, (box[1] + box[3]) * 0.5)
	var lines_of_coast: Array[PackedVector2Array] = []
	var points := 0
	for e: Variant in elements:
		if not e is Dictionary:
			continue
		var t: Dictionary = e.tags if e.get("tags") is Dictionary else {}
		var type := str(e.get("type"))
		if type == "node":
			m._add_node(e, t)
			continue
		var geometry: Variant = e.get("geometry") if type == "way" else e.get("members")
		if not geometry is Array:
			continue
		points += geometry.size()
		if points > _MAX_POINTS:
			break
		if t.get("leisure") == "golf_course" or (type[0] + str(int(e.get("id", 0)))) == ref:
			m._add_course(e, t, ref)
		elif t.get("golf") == "hole":
			var line := m._line(geometry)
			if line.size() >= 2:
				m.hole_lines.append({ line = line, tags = t })
		elif t.get("natural") == "coastline":
			lines_of_coast.append(m._line(geometry))
		elif t.get("natural") == "tree_row":
			m._add_tree_row(m._line(geometry), t)
		elif type == "way" and (t.has("waterway") or t.has("highway") or t.get("golf") in ["cartpath", "path"]) and t.get("area") != "yes":
			m._add_line_shape(m._line(geometry), t)
		else:
			m._add_shape(e, t)
	if m.course.is_empty():
		return null
	m._add_sea(lines_of_coast, box)
	for s in m.shapes:
		s.bounds = Shapes.bounds(s.rings[0])
	return m


static func surface_of(t: Dictionary) -> int:
	for g: String in str(t.get("golf", "")).split(";"):
		match g:
			"fairway": return Surface.FAIRWAY
			"green": return Surface.GREEN
			"tee": return Surface.TEE
			"bunker": return Surface.BUNKER
			"water_hazard", "lateral_water_hazard": return Surface.WATER
			"rough", "driving_range": return Surface.ROUGH
			"fringe", "collar", "apron": return Surface.FRINGE
			"cartpath", "path": return Surface.PATH
	if t.has("golf"):
		return -1
	var natural := str(t.get("natural"))
	if natural == "water" or t.get("landuse") in ["reservoir", "basin"]:
		return Surface.WATER
	if natural == "wood" or t.get("landuse") == "forest" or t.get("landcover") == "trees":
		return Surface.WOODS
	if natural in ["scrub", "heath", "wetland", "grassland"] or t.get("landuse") == "meadow":
		return Surface.DEEP_ROUGH
	if natural in ["sand", "beach"]:
		return Surface.BUNKER
	return -1


func _add_node(e: Dictionary, t: Dictionary) -> void:
	if not (e.get("lat") is float and e.get("lon") is float):
		return
	var p := frame.to_local(e.lat, e.lon)
	match t.get("golf"):
		"pin": pins.append(p)
		"tee": tee_spots.append(p)
		"green": green_spots.append(p)
	if t.get("natural") == "tree":
		trees.append({ pos = p, height = _height(t), kind = _tree_kind(t) })


func _add_course(e: Dictionary, t: Dictionary, ref: String) -> void:
	var is_this := (str(e.type)[0] + str(int(e.id))) == ref
	var pieces := _rings(e)
	if pieces.is_empty():
		return
	var total := 0.0
	for rings: Array in pieces:
		total += Shapes.area(rings[0])
	var c := { name = str(t.get("name", "")), pieces = pieces, area = total, wild = t.get("natural") == "grassland" }
	if is_this:
		course = c
	else:
		others.append(c)


func _add_tree_row(line: PackedVector2Array, t: Dictionary) -> void:
	var length := minf(Shapes.line_length(line), 4000.0)
	var d := 0.0
	while d <= length:
		trees.append({ pos = Shapes.point_along(line, d), height = _height(t), kind = _tree_kind(t) })
		d += 7.0


func _add_line_shape(line: PackedVector2Array, t: Dictionary) -> void:
	if t.get("tunnel") in ["yes", "culvert"] or t.get("bridge") == "yes" and t.has("waterway"):
		return
	var width := str(t.get("width", "")).to_float()
	var surface := Surface.PATH
	var fallback := 2.6
	if t.has("waterway"):
		surface = Surface.WATER
		fallback = _WATERWAY_WIDTH.get(str(t.waterway), 2.0)
	elif t.get("highway") in ["residential", "unclassified", "tertiary", "secondary", "primary"]:
		fallback = 6.5
	elif t.get("highway") in ["path", "footway"] and not t.has("golf"):
		fallback = 1.8
	for rings in Shapes.widen_line(line, clampf(width if width > 0.0 else fallback, 1.4, 60.0)):
		shapes.append({ surface = surface, rings = rings, tags = t, flow = t.has("waterway") })


func _add_shape(e: Dictionary, t: Dictionary) -> void:
	var surface := surface_of(t)
	if surface < 0:
		return
	for rings: Array in _rings(e):
		if rings.size() and Shapes.area(rings[0]) >= 4.0:
			shapes.append({ surface = surface, rings = rings, tags = t, flow = t.get("water") in ["river", "stream", "canal"] or t.has("waterway") })


## Every closed shape in a way or multipolygon relation, as rings.
func _rings(e: Dictionary) -> Array[Array]:
	var out: Array[Array] = []
	if e.type == "way":
		var ring := _line(e.geometry)
		if ring.size() >= 4 and ring[0].distance_to(ring[-1]) < 0.5:
			out.append([ring.slice(0, -1)])
		return out
	var parts := { outer = [] as Array[PackedVector2Array], inner = [] as Array[PackedVector2Array] }
	for member: Variant in e.members:
		if member is Dictionary and member.get("geometry") is Array:
			parts["inner" if member.get("role") == "inner" else "outer"].append(_line(member.geometry))
	for ring in join_lines(parts.outer):
		if ring.size() >= 4 and ring[0].distance_to(ring[-1]) < 0.5:
			out.append([ring.slice(0, -1)])
	var inners: Array[PackedVector2Array] = []
	for ring in join_lines(parts.inner):
		if ring.size() >= 4:
			inners.append(ring.slice(0, -1))
	return Shapes._with_holes(out, inners)


## Joins open lines that share end points.
static func join_lines(lines: Array[PackedVector2Array]) -> Array[PackedVector2Array]:
	var pool := lines.filter(func(l: PackedVector2Array) -> bool: return l.size() >= 2)
	var out: Array[PackedVector2Array] = []
	while pool.size():
		var line: PackedVector2Array = pool.pop_back()
		var grew := true
		while grew and line[0].distance_to(line[-1]) > 0.05:
			grew = false
			for i in pool.size():
				var other: PackedVector2Array = pool[i]
				if other[0].distance_to(line[-1]) < 0.05:
					line.append_array(other.slice(1))
				elif other[-1].distance_to(line[-1]) < 0.05:
					other.reverse()
					line.append_array(other.slice(1))
				elif other[-1].distance_to(line[0]) < 0.05:
					line = other.slice(0, -1) + line
				elif other[0].distance_to(line[0]) < 0.05:
					other.reverse()
					line = other.slice(0, -1) + line
				else:
					continue
				pool.remove_at(i)
				grew = true
				break
		out.append(line)
	return out


func _line(geometry: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for g: Variant in geometry:
		if g is Dictionary and g.get("lat") is float and g.get("lon") is float:
			var p := frame.to_local(g.lat, g.lon)
			if out.is_empty() or out[-1].distance_to(p) > 0.02:
				out.append(p)
	return out


## The coast is mapped as a line with water on its right. Close it along the edge of the map.
func _add_sea(coast: Array[PackedVector2Array], box: Array) -> void:
	if coast.is_empty():
		return
	var a := frame.to_local(box[2], box[1])
	var rect := Rect2(a, frame.to_local(box[0], box[3]) - a)
	var frame_ring := PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)])
	var pieces: Array[PackedVector2Array] = []
	var islands: Array[PackedVector2Array] = []
	var seas: Array[Array] = []
	for line in _join_directed(coast):
		var closed := line[0].distance_to(line[-1]) < 0.05
		var outside := -1
		for i in line.size():
			if not rect.has_point(line[i]):
				outside = i
		if closed and outside < 0:
			# Water on the right: an island has it all round, a lagoon inside.
			if _water_inside(line):
				seas.append([line.slice(0, -1)])
			else:
				islands.append(line.slice(0, -1))
		else:
			if closed: # start off the map, so that the clipper gives whole pieces of coast
				line = line.slice(outside, -1) + line.slice(0, outside + 1)
			for p in Geometry2D.intersect_polyline_with_polygon(line, frame_ring):
				# The clipper may hand a piece back reversed, which would put the sea on the wrong side.
				if _distance_along(line, p[0]) > _distance_along(line, p[-1]):
					p.reverse()
				pieces.append(p)
	# Walk each coast piece with the sea on the right, then along the map edge, sea still on the
	# right, to where the next piece comes in. With z pointing south that is clockwise on the map.
	var open: Array[Dictionary] = []
	for p in pieces:
		if p.size() >= 2 and _on_edge(rect, p[0]) and _on_edge(rect, p[-1]):
			open.append({ line = p, start = _edge_position(rect, p[0]), end = _edge_position(rect, p[-1]) })
	if open.is_empty() and islands.size():
		seas.append([frame_ring])
	var perimeter := 2.0 * (rect.size.x + rect.size.y)
	while open.size():
		var first: Dictionary = open.pop_back()
		var ring: PackedVector2Array = first.line.duplicate()
		var at: float = first.end
		while true:
			var to_first := fposmod(first.start - at, perimeter)
			var next := -1
			var gap := to_first
			for i in open.size():
				var d := fposmod(open[i].start - at, perimeter)
				if d < gap:
					gap = d
					next = i
			_walk_edge(ring, rect, at, gap)
			if next < 0:
				break
			ring.append_array(open[next].line)
			at = open[next].end
			open.remove_at(next)
		if ring.size() >= 3:
			seas.append([ring])
	by_sea = seas.size() > 0
	for rings in Shapes._with_holes(seas, islands):
		shapes.append({ surface = Surface.WATER, rings = rings, tags = { natural = "coastline" }, flow = false })


## Whether a closed coast runs clockwise as seen on a map, where z points south.
static func _water_inside(line: PackedVector2Array) -> bool:
	var twice := 0.0
	for i in line.size() - 1:
		twice += line[i].cross(line[i + 1])
	return twice > 0.0


static func _join_directed(lines: Array[PackedVector2Array]) -> Array[PackedVector2Array]:
	var pool := lines.filter(func(l: PackedVector2Array) -> bool: return l.size() >= 2)
	var out: Array[PackedVector2Array] = []
	while pool.size():
		var line: PackedVector2Array = pool.pop_back()
		var grew := true
		while grew and line[0].distance_to(line[-1]) > 0.05:
			grew = false
			for i in pool.size():
				var other: PackedVector2Array = pool[i]
				if other[0].distance_to(line[-1]) < 0.05:
					line.append_array(other.slice(1))
				elif other[-1].distance_to(line[0]) < 0.05:
					line = other.slice(0, -1) + line
				else:
					continue
				pool.remove_at(i)
				grew = true
				break
		out.append(line)
	return out


static func _distance_along(line: PackedVector2Array, p: Vector2) -> float:
	var best := INF
	var at := 0.0
	var walked := 0.0
	for i in line.size() - 1:
		var q := Geometry2D.get_closest_point_to_segment(p, line[i], line[i + 1])
		if q.distance_to(p) < best:
			best = q.distance_to(p)
			at = walked + line[i].distance_to(q)
		walked += line[i].distance_to(line[i + 1])
	return at


static func _on_edge(r: Rect2, p: Vector2) -> bool:
	return minf(minf(absf(p.x - r.position.x), absf(p.x - r.end.x)), minf(absf(p.y - r.position.y), absf(p.y - r.end.y))) < 0.5


## Distance clockwise (as seen on a map) round the edge from the north-west corner.
static func _edge_position(r: Rect2, p: Vector2) -> float:
	var w := r.size.x
	var h := r.size.y
	if absf(p.y - r.position.y) < 0.5:
		return p.x - r.position.x
	if absf(p.x - r.end.x) < 0.5:
		return w + p.y - r.position.y
	if absf(p.y - r.end.y) < 0.5:
		return w + h + r.end.x - p.x
	return 2.0 * w + h + r.end.y - p.y


static func _walk_edge(ring: PackedVector2Array, r: Rect2, from: float, distance: float) -> void:
	var w := r.size.x
	var h := r.size.y
	var corners := [Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y), r.position]
	var at := [w, w + h, 2.0 * w + h, 2.0 * (w + h)]
	for lap in 2:
		for i in 4:
			var d: float = at[i] + lap * 2.0 * (w + h) - from
			if d > 0.0 and d < distance:
				ring.append(corners[i])


static func _height(t: Dictionary) -> float:
	var h := str(t.get("height", "")).to_float()
	return clampf(h, 1.5, 45.0) if h > 0.0 else 0.0


static func _tree_kind(t: Dictionary) -> int:
	var words := " ".join([t.get("leaf_type", ""), t.get("genus", ""), t.get("species", ""), t.get("taxon", ""), t.get("type", "")]).to_lower()
	if words.contains("palm") or words.contains("washingtonia") or words.contains("phoenix"):
		return 2
	if words.contains("pinus"):
		return 4
	if words.contains("needle") or words.contains("conifer") or words.contains("picea") or words.contains("abies"):
		return 1
	if words.contains("broad"):
		return 0
	return -1
