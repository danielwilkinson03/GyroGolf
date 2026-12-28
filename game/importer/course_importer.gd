class_name CourseImporter
extends Node
## Finds real courses on OpenStreetMap and builds them. CourseLibrary owns one of these.

signal progress(fraction: float, message: String)

const _SEARCH := "https://nominatim.openstreetmap.org/search?format=jsonv2&addressdetails=1&accept-language=en&limit=30&q="
## The first is open to any project; the second asks apps to go easy, so it is only the fallback.
const _MAPS: Array[String] = ["https://overpass.private.coffee/api/interpreter", "https://overpass-api.de/api/interpreter"]
const _MAP_PATIENCE_MS := 120000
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
	var all_words := Array(text.split(" ", false))
	var words := _own_words(text)
	var queries := _queries(text, words)
	for i in queries.size():
		var list: Variant = await _ask_search(fetcher, queries[i])
		if not list is Array:
			continue
		answered = true
		for r: Variant in list:
			var hit := _hit(r) if r is Dictionary else {}
			if not hit.is_empty() and not found.any(func(f: Dictionary) -> bool: return f.ref == hit.ref):
				hit.order = found.size() - 100 * words.filter(func(w: String) -> bool: return hit.name.containsn(w.trim_suffix(","))).size()
				hit.order -= 5 * all_words.filter(func(w: String) -> bool: return hit.name.containsn(w)).size()
				found.append(hit)
		# Several words that all fit name one course. A single word may also be a town, so look round it.
		if found.size() and (i >= 1 or words.size() > 1 and found.any(func(f: Dictionary) -> bool: return f.order <= -100 * words.size() + 30)):
			break
	found.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return x.order < y.order)
	fetcher.queue_free()
	if not answered:
		return { ok = false, error = NO_INTERNET, results = [] }
	return { ok = true, error = "" if found.size() else "No golf courses found for \"%s\". Try the course's full name or the nearest town." % text, results = found }


## The search only answers when every word fits, and names differ: people type "Kapalua Plantation
## Course", the map says "Kapalua Golf". So also ask what is near the words that matter.
static func _queries(text: String, words: Array) -> PackedStringArray:
	var out := PackedStringArray([text if text.containsn("golf") else text + " golf course"])
	if words.size():
		out.append("golf course near " + " ".join(words))
		out.append(" ".join(words) + " golf course")
		if words.size() > 1:
			out.append("golf course near " + words[0])
	return out


static func _own_words(text: String) -> Array:
	const COMMON := ["golf", "course", "courses", "club", "links", "country", "the", "resort", "gc", "cc", "at", "of", "and", "&", "no.", "near", "real", "de"]
	return Array(text.split(" ", false)).filter(func(w: String) -> bool: return not w.to_lower() in COMMON)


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
	var heights := await HeightMap.download(_fetcher, map.frame, land, map.by_sea, func(f: float) -> void: progress.emit(0.4 + 0.15 * f, "Measuring the ground"))
	if not heights:
		return { error = "Couldn't download the ground heights. Try again.", courses = [] }
	progress.emit(0.55, "Finding the trees")
	var canopy := await CanopyMap.download(_fetcher, map.frame, land, func(f: float) -> void: progress.emit(0.55 + 0.15 * f, "Finding the trees"))
	if _fetcher.cancelled:
		return {}

	var courses: Array[CourseData] = []
	var course_name := str(hit.get("name", "Golf course")).left(80)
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
	var start := Time.get_ticks_msec()
	var i := -1
	while Time.get_ticks_msec() - start < _MAP_PATIENCE_MS:
		i = (i + 1) % _MAPS.size()
		while Time.get_ticks_msec() < ready_at[i] and not fetcher.cancelled:
			await get_tree().process_frame
		a = await fetcher.fetch(_MAPS[i], 40000000, 60.0, PackedStringArray(), "data=" + query.uri_encode())
		if a.code == 200 or a.code == 400 or fetcher.cancelled:
			return a
		worst = maxi(worst, a.code)
		if worst > 0:
			progress.emit(0.02, "The free map service is busy, still trying")
		elif i == _MAPS.size() - 1 and Time.get_ticks_msec() - start > 20000:
			break # nothing answers at all: no internet
		ready_at[i] = Time.get_ticks_msec() + 1000 * clampi(str(a.headers.get("retry-after", "5")).to_int(), 3, 15)
	a.code = worst
	return a


func _in_background(work: Callable) -> void:
	var task := WorkerThreadPool.add_task(work)
	while not WorkerThreadPool.is_task_completed(task):
		await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(task)


## The search service allows one question a second, and sometimes turns one away for no reason.
func _ask_search(fetcher: Fetcher, q: String) -> Variant:
	for wait_ms: int in [1100, 2500]:
		while Time.get_ticks_msec() - _last_search < wait_ms:
			await get_tree().process_frame
		var a := await fetcher.fetch(_SEARCH + q.uri_encode(), 2000000, 15.0)
		_last_search = Time.get_ticks_msec()
		if a.code == 200:
			return JSON.parse_string(a.body.get_string_from_utf8())
	return null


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


## [south, west, north, east] of a sensible size.
static func _good_box(b: Variant) -> bool:
	if not b is Array or b.size() != 4 or not b.all(func(v: Variant) -> bool: return v is float and is_finite(v)):
		return false
	return b[0] > -75.0 and b[2] < 75.0 and b[0] < b[2] and b[2] - b[0] < _MAX_SIDE_DEG and b[1] >= -180.0 and b[3] <= 180.0 and b[1] < b[3] and (b[3] - b[1]) * cos(deg_to_rad(b[0])) < _MAX_SIDE_DEG
