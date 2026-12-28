extends SceneTree
## Imports real courses from the internet and saves each with a picture from above.
##   godot --headless --path game -s res://tests/import_tool.gd -- <out-dir> "course name"|ref@s,w,n,e ...

const COLORS: Array[Color] = [Color(0.30, 0.30, 0.27), Color(0.33, 0.50, 0.24), Color(0.16, 0.32, 0.16), Color(0.45, 0.70, 0.32), Color(0.75, 0.85, 0.45), Color(0.52, 0.76, 0.40), Color(0.62, 0.92, 0.52), Color(0.95, 0.88, 0.66), Color(0.25, 0.48, 0.75), Color(0.72, 0.70, 0.68), Color(0.50, 0.50, 0.24)]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var library := CourseLibrary.new()
	library.folder = args[0]
	root.add_child(library)
	for a in args.slice(1):
		var hit := {}
		if a.contains("@"):
			var box := Array(a.get_slice("@", 1).split(",")).map(func(s: String) -> float: return s.to_float())
			hit = { ref = a.get_slice("@", 0), name = "Course", place = "", box = box }
		else:
			var found := await library.search(a)
			print("search '%s': %s %s" % [a, found.error, found.results.map(func(r: Dictionary) -> String: return "%s (%s, %s)" % [r.name, r.ref, r.place])])
			if found.results.is_empty():
				continue
			hit = found.results[0]
		var marks: Array[String] = []
		var start := Time.get_ticks_msec()
		var on_progress := func(f: float, m: String) -> void:
			if marks.is_empty() or marks[-1].get_slice("=", 0) != m:
				marks.append("%s=%.1fs" % [m, (Time.get_ticks_msec() - start) / 1000.0])
		library.import_progress.connect(on_progress)
		var result := await library.import_course(hit)
		library.import_progress.disconnect(on_progress)
		print("IMPORT %s: %s %.1fs [%s]" % [hit.name, "ok" if result.ok else result.error, (Time.get_ticks_msec() - start) / 1000.0, ", ".join(marks)])
		if result.ok:
			for about in library.list():
				if about.id == result.id or about.id.begins_with(result.id + "-"):
					var c := await library.load_course(about.id)
					describe(c)
					var played := CoursePlayer.play_course(c)
					print("  PLAYED %s: %d strokes for par %d%s" % [c.name, played.strokes, played.par, "" if played.stuck.is_empty() else "  STUCK " + str(played.stuck)])
					picture(c).save_png(args[0].path_join(c.id + ".png"))
	quit()


static func describe(c: CourseData) -> void:
	print("  %s | %s | %s | %s | %.0fx%.0f m, cell %.1f, %d trees, %d areas, heights 0..%.0f" % [c.id, c.name, c.place, c.climate, c.size_m().x, c.size_m().y, c.cell, c.tree_count(), c.areas.size(), Array(c.heights).max()])
	print("  ", c.attribution)
	var on := {}
	var woods := 0
	for i in c.tree_count():
		var s := Surface.NAMES[c.surface_at(c.trees[i * 5], c.trees[i * 5 + 1])]
		on[s] = on.get(s, 0) + 1
	for s in c.surfaces:
		if s == Surface.WOODS:
			woods += 1
	print("  trees on ", on, ", woods %.1f ha" % (woods * c.s_cell * c.s_cell / 10000.0))
	for h in c.holes:
		print("   %2d par %d si %2d %4.0f m tees %d pin on %s tee on %s %s" % [h.number, h.par, h.stroke_index, h.length_m, h.tees.size(), Surface.NAMES[c.surface_at(h.pin.x, h.pin.y)], Surface.NAMES[c.surface_at(h.tees[0].x, h.tees[0].y)], h.name])


static func picture(c: CourseData) -> Image:
	var img := Image.create_empty(c.s_cols, c.s_rows, false, Image.FORMAT_RGB8)
	for z in c.s_rows:
		for x in c.s_cols:
			var p := c.origin + Vector2(x + 0.5, z + 0.5) * c.s_cell
			var n := c.normal_at(p.x, p.y)
			var light := clampf(1.0 + (n.x * -0.7 + n.z * -0.7) * 2.2, 0.35, 1.6)
			img.set_pixel(x, z, COLORS[c.surfaces[z * c.s_cols + x]] * light)
	for i in c.tree_count():
		var o := i * CourseData.TREE_STRIDE
		var at := (Vector2(c.trees[o], c.trees[o + 1]) - c.origin) / c.s_cell
		var r := maxi(1, roundi(c.trees[o + 3] / c.s_cell * 1.5))
		var tint: Color = [Color(0.25, 0.42, 0.05), Color(0.0, 0.35, 0.35), Color(0.7, 0.6, 0.1), Color(0.45, 0.35, 0.2), Color(0.05, 0.3, 0.0)][int(c.trees[o + 4])]
		img.fill_rect(Rect2i(Vector2i(at) - Vector2i(r / 2, r / 2), Vector2i(r, r)), tint)
	for h in c.holes:
		for d in range(0, int(h.length_m), 3):
			var p := (Shapes.point_along(h.line, d) - c.origin) / c.s_cell
			img.set_pixelv(Vector2i(p).clamp(Vector2i.ZERO, img.get_size() - Vector2i.ONE), Color.WHITE)
		for t in h.tees:
			img.fill_rect(Rect2i(Vector2i((t - c.origin) / c.s_cell) - Vector2i(2, 2), Vector2i(4, 4)), Color.MAGENTA)
		img.fill_rect(Rect2i(Vector2i((h.pin - c.origin) / c.s_cell) - Vector2i(2, 2), Vector2i(5, 5)), Color.RED)
	return img
