class_name CourseImporter
extends Node
## Finds real courses on OpenStreetMap and builds them. CourseLibrary owns one of these.

signal progress(fraction: float, message: String)

const _SEARCH := "https://nominatim.openstreetmap.org/search?format=jsonv2&addressdetails=1&accept-language=en&limit=20&q="
## The first is open to any project; the second asks apps to go easy, so it is only the fallback.
const _MAPS: Array[String] = ["https://overpass.private.coffee/api/interpreter", "https://overpass-api.de/api/interpreter"]
const _MAX_SIDE_DEG := 0.09       ## about 10 km

const NO_INTERNET := "Couldn't reach the course map. Check your internet connection and try again."
const BUSY := "The course map service is busy right now. Try again in a minute."
const NOT_MAPPED := "This course's holes haven't been mapped yet, so it can't be played. Try another course."

var _fetcher: Fetcher
var _last_search := -100000


func cancel() -> void:
	if _fetcher:
		_fetcher.cancelled = true


## Awaitable. {ok, error, results: [{ref, name, place, lat, lon, box}]}
func search(text: String) -> Dictionary:
	text = text.strip_edges().left(100)
	if text.length() < 3:
		return { ok = false, error = "Type at least 3 letters.", results = [] }
	var fetcher := Fetcher.new()
	add_child(fetcher)
	var found: Array[Dictionary] = []
	var answered := false
	var spot := {}
	var queries := [text] if text.to_lower().contains("golf") else [text + " golf course", text]
	for q: String in queries:
		var list: Variant = await _ask_search(fetcher, q)
		if not list is Array:
			continue
		answered = true
		for r: Variant in list:
			if not r is Dictionary:
				continue
			var hit := _hit(r)
			if not hit.is_empty() and not found.any(func(f: Dictionary) -> bool: return f.ref == hit.ref):
				found.append(hit)
			elif spot.is_empty() and q == text and r.get("category") in ["boundary", "place"]:
				spot = r
	if found.is_empty() and not spot.is_empty():
		found = await _courses_near(fetcher, str(spot.get("lat")).to_float(), str(spot.get("lon")).to_float(), str(spot.get("name", "")))
	fetcher.queue_free()
	if not answered:
		return { ok = false, error = NO_INTERNET, results = [] }
	return { ok = true, error = "" if found.size() else "No golf courses found for \"%s\". Try the course's full name or the nearest town." % text, results = found }


## Awaitable. {error, courses: Array[CourseData]}. `error` is empty when it worked.
func import_course(hit: Dictionary) -> Dictionary:
	var ref := str(hit.get("ref", ""))
	var box: Variant = hit.get("box")
	if not RegEx.create_from_string("^[wr][0-9]{1,15}$").search(ref) or not _good_box(box):
		return { error = "That course can't be imported. Search for it again.", courses = [] }
	_fetcher = Fetcher.new()
	add_child(_fetcher)
	var result := await _import(ref, box, hit)
	if _fetcher.cancelled:
		result = { error = "Import cancelled.", courses = [] }
	_fetcher.queue_free()
	_fetcher = null
	return result


func _import(ref: String, box: Array, hit: Dictionary) -> Dictionary:
	progress.emit(0.02, "Finding the holes")
	# About 200 m more on each side: some holes and tees poke out of the outline.
	var pad := 0.0018
	var wide := pad / maxf(cos(deg_to_rad(box[0])), 0.2)
	box = [box[0] - pad, box[1] - wide, box[2] + pad, box[3] + wide]
	var answer := await _ask_map(_fetcher, OsmMap.query(ref, box))
	if answer.code != 200:
		return { error = NO_INTERNET if answer.code == 0 else BUSY, courses = [] }
	var body: PackedByteArray = answer.body
	progress.emit(0.35, "Reading the map")
	var read := {}
	await _in_background(func() -> void:
		var json: Variant = JSON.parse_string(body.get_string_from_utf8())
		var map := OsmMap.parse(json, ref, box) if json is Dictionary else null
		if map:
			read.map = map
			read.loops = HolePlan.build(map)
	)
	if not read.has("map"):
		return { error = "The course map came back incomplete. Try again in a minute.", courses = [] }
	if read.loops.is_empty():
		return { error = NOT_MAPPED, courses = [] }
	var map: OsmMap = read.map
	var land := CourseBuilder.area(map, read.loops)
	if maxf(land.size.x, land.size.y) > 9000.0:
		return { error = "That course is too large to import.", courses = [] }

	progress.emit(0.4, "Measuring the ground")
	var heights := await HeightMap.download(_fetcher, map.frame, land, func(f: float) -> void: progress.emit(0.4 + 0.15 * f, "Measuring the ground"))
	if not heights:
		return { error = "Couldn't download the ground heights. Try again.", courses = [] }
	progress.emit(0.55, "Finding the trees")
	var canopy := await CanopyMap.download(_fetcher, map.frame, land, func(f: float) -> void: progress.emit(0.55 + 0.15 * f, "Finding the trees"))
	if _fetcher.cancelled:
		return {}

	var courses: Array[CourseData] = []
	var course_name := str(map.course.name if map.course.name != "" else hit.get("name", "Golf course")).left(80)
	for i: int in read.loops.size():
		progress.emit(0.7 + 0.28 * i / read.loops.size(), "Shaping greens, bunkers and water")
		var loop: Dictionary = read.loops[i]
		var full := course_name
		if read.loops.size() > 1 and not (loop.name != "" and course_name.containsn(loop.name)):
			full += " – " + (loop.name if loop.name != "" else "Course %d" % (i + 1))
		var id := ref if i == 0 else "%s-%d" % [ref, i + 1]
		await _in_background(func() -> void:
			courses.append(CourseBuilder.build(id, full, str(hit.get("place", "")).left(80), map, loop, heights, canopy)))
		if _fetcher.cancelled:
			return {}
	return { error = "", courses = courses }


## Awaitable. The free map servers are often too busy for a few seconds, so take turns and wait as
## long as they ask before trying one again. Returns the last answer.
func _ask_map(fetcher: Fetcher, query: String) -> Dictionary:
	var ready_at := [0, 0]
	var a := {}
	var worst := 0
	for attempt in 8:
		var i := attempt % _MAPS.size()
		while Time.get_ticks_msec() < ready_at[i] and not fetcher.cancelled:
			await get_tree().process_frame
		a = await fetcher.fetch(_MAPS[i], 40000000, 60.0, PackedStringArray(), "data=" + query.uri_encode())
		if a.code == 200 or a.code == 400 or fetcher.cancelled:
			return a
		worst = maxi(worst, a.code)
		ready_at[i] = Time.get_ticks_msec() + 1000 * clampi(str(a.headers.get("retry-after", "5")).to_int(), 3, 15)
	a.code = worst
	return a


func _in_background(work: Callable) -> void:
	var task := WorkerThreadPool.add_task(work)
	while not WorkerThreadPool.is_task_completed(task):
		await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(task)


## The search service allows one question a second.
func _ask_search(fetcher: Fetcher, q: String) -> Variant:
	while Time.get_ticks_msec() - _last_search < 1100:
		await get_tree().process_frame
	_last_search = Time.get_ticks_msec()
	var a := await fetcher.fetch(_SEARCH + q.uri_encode(), 2000000, 15.0)
	return JSON.parse_string(a.body.get_string_from_utf8()) if a.code == 200 else null


static func _hit(r: Dictionary) -> Dictionary:
	if r.get("type") != "golf_course" or not r.get("osm_type") in ["way", "relation"] or str(r.get("name", "")) == "":
		return {}
	var b: Variant = r.get("boundingbox")
	if not b is Array or b.size() != 4:
		return {}
	var box := [str(b[0]).to_float(), str(b[2]).to_float(), str(b[1]).to_float(), str(b[3]).to_float()]
	if not _good_box(box):
		return {}
	var where: Dictionary = r.address if r.get("address") is Dictionary else {}
	var town := ""
	for key: String in ["city", "town", "village", "hamlet", "municipality", "county"]:
		if town == "":
			town = str(where.get(key, ""))
	var place := PackedStringArray()
	for part: String in [town, where.get("state", ""), where.get("country", "")]:
		if part != "" and not place.has(part):
			place.append(part)
	return { ref = str(r.osm_type)[0] + str(int(r.osm_id)), name = str(r.name).left(80), place = ", ".join(place).left(80), lat = str(r.lat).to_float(), lon = str(r.lon).to_float(), box = box }


## For a search that names a town: the courses round it, nearest first.
func _courses_near(fetcher: Fetcher, lat: float, lon: float, town: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var q := '[out:json][timeout:25];wr["leisure"="golf_course"]["name"](around:25000,%.4f,%.4f);out tags bb 60;' % [lat, lon]
	var a := await _ask_map(fetcher, q)
	var json: Variant = JSON.parse_string(a.body.get_string_from_utf8()) if a.code == 200 else null
	if not json is Dictionary or not json.get("elements") is Array:
		return out
	for e: Variant in json.elements:
		if not e is Dictionary or not e.get("bounds") is Dictionary or not e.get("tags") is Dictionary:
			continue
		var b: Dictionary = e.bounds
		var box := [b.get("minlat"), b.get("minlon"), b.get("maxlat"), b.get("maxlon")]
		if _good_box(box):
			var mid := Vector2(box[1] + box[3], box[0] + box[2]) * 0.5
			out.append({ ref = str(e.type)[0] + str(int(e.id)), name = str(e.tags.name).left(80), place = "Near " + town.left(60), lat = mid.y, lon = mid.x, box = box })
	var squash := cos(deg_to_rad(lat))
	var away := func(h: Dictionary) -> float: return Vector2((h.lon - lon) * squash, h.lat - lat).length()
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return away.call(x) < away.call(y))
	return out.slice(0, 20)


## [south, west, north, east] of a sensible size.
static func _good_box(b: Variant) -> bool:
	if not b is Array or b.size() != 4 or not b.all(func(v: Variant) -> bool: return v is float and is_finite(v)):
		return false
	return b[0] > -75.0 and b[2] < 75.0 and b[0] < b[2] and b[2] - b[0] < _MAX_SIDE_DEG and b[1] >= -180.0 and b[3] <= 180.0 and b[1] < b[3] and (b[3] - b[1]) * cos(deg_to_rad(b[0])) < _MAX_SIDE_DEG
