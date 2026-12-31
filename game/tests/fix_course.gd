extends SceneTree
## Applies art/courses/fixes/<id>.json and the scorecard art/courses/cards/<id>.json to a course file and
## has the automated golfer play it. Also writes its outlines as <id>.json for art/courses/compare.py.
##   godot --headless --path game -s res://tests/fix_course.gd -- <from-dir> <to-dir> <id> ...
## A course in the game already has its fixes, so from res://course/builtin only the scorecard is applied.

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for id in args.slice(2):
		var c := CourseLibrary.read_file(args[0].path_join(id + ".course"))
		var fixes := _read("fixes", id)
		if fixes.size() and args[0] != CourseLibrary.BUILTIN:
			CourseFixes.apply(c, fixes)
		print(id, " ", c.name)
		var card: Array = _read("cards", id).get("holes", [])
		for missed: Array in Scorecard.apply(c, card):
			print("  MISSED %s hole %d: %d yards on the card, %d here" % ([id] + missed))
		var played := CoursePlayer.play_course(c)
		print("  PLAYED %s: %d strokes for par %d %s" % [id, played.strokes, played.par, played.stuck])
		CourseLibrary.write_file(c, args[1].path_join(id + ".course"))
		_write_outlines(c, card, args[1].path_join(id + ".json"))
	quit()


func _read(kind: String, id: String) -> Dictionary:
	var path := "res://../art/courses/%s/%s.json" % [kind, id]
	return JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else {}


func _write_outlines(c: CourseData, card: Array, path: String) -> void:
	var frame := GeoFrame.new(c.lat, c.lon)
	var points := func(ring: PackedVector2Array) -> Array: return Array(ring).map(func(p: Vector2) -> Array: return [p.x, p.y])
	var holes := c.holes.map(func(h: HoleData) -> Dictionary:
		var yards: float = card[h.number - 1][2] if h.number <= card.size() else 0.0
		return { number = h.number, par = h.par, length_m = h.length_m, card = yards, line = points.call(h.line), pin = [h.pin.x, h.pin.y], tees = points.call(h.tees) })
	var areas := c.areas.map(func(a: Dictionary) -> Dictionary: return { s = a.surface, r = a.rings.map(points) })
	var out := { id = c.id, name = c.name, px0 = frame.px0, py0 = frame.py0, mx = frame.mx, mz = frame.mz, holes = holes, areas = areas }
	FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(out))
