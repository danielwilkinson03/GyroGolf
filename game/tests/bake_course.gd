extends SceneTree
## Builds the courses that OpenStreetMap has only an outline of, or has wrong in places. A layout's
## `elements` were traced from public laser surveys and aerial photos by art/courses/trace.py; its
## `retag` corrects tags in OpenStreetMap, by id with w for way or r for relation. Everything else comes from OpenStreetMap.
##   godot --headless --path game -s res://tests/bake_course.gd -- <out-dir> <layout.json> "name" "place" s,w,n,e

const ImportTool := preload("res://tests/import_tool.gd")
const CREDIT := "Golf holes traced from U.S. Geological Survey 3DEP lidar and U.S. Department of Agriculture aerial photos (public domain)."


class TracedImporter extends CourseImporter:
	var traced: Array
	var retag: Dictionary

	func _ask_map(fetcher: Fetcher, query: String) -> Dictionary:
		var answer := await super(fetcher, query)
		if answer.code == 200:
			var map: Dictionary = JSON.parse_string(answer.body.get_string_from_utf8())
			map.elements = map.elements.filter(func(e: Dictionary) -> bool: return not _is_traced_too(e)) + traced
			for e: Dictionary in map.elements:
				e.tags = retag.get(str(e.type)[0] + str(int(e.id)), e.get("tags", {}))
			answer.body = JSON.stringify(map).to_utf8_buffer()
		return answer

	## Someone already mapped a few of the bunkers: keep only the ones the survey doesn't show.
	func _is_traced_too(e: Dictionary) -> bool:
		if e.get("tags", {}).get("golf") != "bunker" or not e.has("geometry"):
			return false
		return traced.any(func(t: Dictionary) -> bool: return t.tags.get("golf") == "bunker" and _middle(t).distance_to(_middle(e)) < 0.00012)

	static func _middle(e: Dictionary) -> Vector2:
		var sum := Vector2.ZERO
		for p: Dictionary in e.geometry:
			sum += Vector2(p.lat - e.geometry[0].lat, p.lon - e.geometry[0].lon)
		return Vector2(e.geometry[0].lat, e.geometry[0].lon) + sum / e.geometry.size()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var layout: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[1]))
	var importer := TracedImporter.new()
	importer.traced = layout.get("elements", [])
	importer.retag = layout.get("retag", {})
	root.add_child(importer)
	var box := Array(args[4].split(",")).map(func(s: String) -> float: return s.to_float())
	var result := await importer.import_course({ ref = layout.ref, name = args[2], place = args[3], box = box })
	if result.error != "":
		printerr(result.error)
		quit(1)
		return
	for c: CourseData in result.courses:
		if importer.traced.size():
			c.attribution += " " + CREDIT
		CourseLibrary.write_file(c, args[0].path_join(c.id + ".course"))
		ImportTool.describe(c)
		var played := CoursePlayer.play_course(c)
		print("  PLAYED %s: %d strokes for par %d %s" % [c.name, played.strokes, played.par, played.stuck])
		ImportTool.picture(c).save_png(args[0].path_join(c.id + ".png"))
	quit()
