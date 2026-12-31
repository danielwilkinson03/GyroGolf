class_name CourseImporter
extends Node
## Finds real courses on OpenStreetMap and builds them. CourseLibrary owns one of these.

signal progress(fraction: float, message: String)

const _SEARCH := "https://nominatim.openstreetmap.org/search?format=jsonv2&addressdetails=1&accept-language=en&limit=30&q="
## The first is open to any project; the second asks apps to go easy, so it is only the fallback.
const _MAPS: Array[String] = ["https://overpass.private.coffee/api/interpreter", "https://overpass-api.de/api/interpreter"]
const _MAP_PATIENCE_MS := 120000
const _MOST_HEIGHTS := 8000000    ## about 7 x 7 km in Scotland, 9 x 9 km nearer the equator
const _MAX_SIDE_DEG := 0.09       ## about 10 km

const NO_INTERNET := "Couldn't reach the course map. Check your internet connection and try again."
const BUSY := "The course map service is busy right now. Try again in a minute."
const NOT_MAPPED := "This course's holes haven't been mapped yet, so it can't be played. Try another course."

var _work := BackgroundWork.new()
var _fetcher: Fetcher
var _last_search := -100000


func _init() -> void:
	add_child(_work)


func cancel() -> void:
	if _fetcher:
		_fetcher.cancelled = true


func is_cancelling() -> bool:
	return _fetcher != null and _fetcher.cancelled


## Awaitable. {ok, error, results: [{ref, name, place, lat, lon, box}]}
func search(text: String) -> Dictionary:
	text = text.strip_edges().left(100)
	if text.length() < 3:
		return { ok = false, error = "Type at least 3 letters.", results = [] }
	var fetcher := Fetcher.new()
	add_child(fetcher)
	var words := _own_words(text)
	var found := {}
	var answered := await _look(fetcher, found, _SEARCH + (text if text.containsn("golf") else text + " golf course").uri_encode())
	# The search only answers when every word fits one name, and people mix names and towns ("Old
	# Course St Andrews", "Bandon, Oregon"). So also find the place, then every course round it.
	if words.size() < 2 or _best_match(found, words) < words.size():
		for place in _places(words):
			var spots: Variant = await _ask_search(fetcher, _SEARCH + place.uri_encode())
			answered = answered or spots is Array
			if not spots is Array or spots.is_empty() or not spots[0] is Dictionary:
				continue
			var lat := str(spots[0].get("lat")).to_float()
			var lon := str(spots[0].get("lon")).to_float()
			var wide := 0.15 / maxf(cos(deg_to_rad(lat)), 0.2)
			await _look(fetcher, found, _SEARCH + "[leisure=golf_course]".uri_encode() + "&bounded=1&viewbox=%f,%f,%f,%f" % [lon - wide, lat - 0.15, lon + wide, lat + 0.15])
			if _best_match(found, words) >= words.size():
				break
	fetcher.queue_free()
	if not answered:
		return { ok = false, error = NO_INTERNET, results = [] }
	var results := found.values()
	results.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return _order(x, words, text) > _order(y, words, text))
	return { ok = true, error = "" if results.size() else "No golf courses found for \"%s\". Try the course's full name or the nearest town." % text, results = results.slice(0, 20) }


## Adds what the search service finds to `found`. False if it didn't answer.
func _look(fetcher: Fetcher, found: Dictionary, url: String) -> bool:
	var list: Variant = await _ask_search(fetcher, url)
	if not list is Array:
		return false
	for r: Variant in list:
		var hit := _hit(r) if r is Dictionary else {}
		if not hit.is_empty() and not found.has(hit.ref):
			hit.at = found.size()
			found[hit.ref] = hit
	return true


## Parts of what was typed that may be a place, most promising first.
static func _places(words: Array) -> Array[String]:
	var out: Array[String] = []
	for part: Array in [words, words.slice(-2), words.slice(0, 2)]:
		var place := " ".join(part)
		if place != "" and not out.has(place):
			out.append(place)
	return out


static func _best_match(found: Dictionary, words: Array) -> int:
	return found.values().reduce(func(best: int, h: Dictionary) -> int: return maxi(best, _matches(h.name + " " + h.place, words)), 0)


static func _matches(text: String, words: Variant) -> int:
	return Array(words).filter(func(w: String) -> bool: return text.containsn(w.trim_suffix(","))).size()


static func _order(hit: Dictionary, words: Array, text: String) -> int:
	return 1000 * _matches(hit.name + " " + hit.place, words) + 500 * _matches(hit.name, words) + 50 * _matches(hit.name, text.split(" ", false)) - int(hit.at)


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
	await _work.run(func() -> void:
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
	if maxf(land.size.x, land.size.y) > 9000.0 or HeightMap.area_pixels(map.frame, land).get_area() > _MOST_HEIGHTS:
		return { error = "That course is too large to import.", courses = [] }

	progress.emit(0.4, "Measuring the ground")
	var heights := await _measure(map, land)
	if not heights:
		return { error = "Couldn't download the ground heights. Try again.", courses = [] }
	progress.emit(0.55, "Finding the trees")
	var canopy := await CanopyMap.download(_fetcher, map.frame, land, func(f: float) -> void: progress.emit(0.55 + 0.15 * f, "Finding the trees"))
	if _fetcher.cancelled:
		return {}
	if canopy and canopy.failed:
		return { error = "Couldn't download the tree map. Check your internet connection and try again.", courses = [] }

	var courses: Array[CourseData] = []
	var course_name := str(hit.get("name", "Golf course")).left(80)
	for i: int in read.loops.size():
		progress.emit(0.7 + 0.26 * i / read.loops.size(), "Shaping greens, bunkers and water")
		var loop: Dictionary = read.loops[i]
		var full := course_name
		if read.loops.size() > 1 and not (loop.name != "" and course_name.containsn(loop.name)):
			full += " – " + (loop.name if loop.name != "" else "Course %d" % (i + 1))
		var id := ref if i == 0 else "%s-%d" % [ref, i + 1]
		await _work.run(func() -> void:
			courses.append(CourseBuilder.build(id, full, str(hit.get("place", "")).left(80), map, loop, heights, canopy)))
		if _fetcher.cancelled:
			return {}
	progress.emit(0.97, "Checking the scorecard")
	await CardFinder.fit(courses, _fetcher, _work)
	if _fetcher.cancelled:
		return {}
	return { error = "", courses = courses }


## Awaitable. Null if the heights couldn't be downloaded.
func _measure(map: OsmMap, land: Rect2) -> HeightMap:
	return await HeightMap.download(_fetcher, map.frame, land, map.by_sea, func(f: float) -> void: progress.emit(0.4 + 0.15 * f, "Measuring the ground"))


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
		# A query that ran out of time or memory still answers 200, with only part of the map and a remark.
		if a.code == 200 and a.body.slice(-2000).get_string_from_utf8().contains("runtime error"):
			a.code = 504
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


## The search service allows one question a second, and sometimes turns one away for no reason.
func _ask_search(fetcher: Fetcher, url: String) -> Variant:
	for wait_ms: int in [1100, 2500]:
		while Time.get_ticks_msec() - _last_search < wait_ms:
			await get_tree().process_frame
		var a := await fetcher.fetch(url, 2000000, 15.0)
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
