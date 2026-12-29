extends Node
## Pictures of the course from typical camera positions, to judge the look without playing.
##   tools/render_views.sh out-dir [view,view...] [weather,weather...] [course file] [hole]
## DATE=2026-10-25,2027-01-10 shows the course as it looks on those days.

const VIEWS := {
	tee = [1, 0.0, 1.75, 7.0, 0.0], fairway = [1, 0.45, 1.6, 5.0, 0.0], approach = [1, 0.8, 2.2, 5.0, 0.0],
	green = [1, 0.965, 1.5, 4.0, 0.0], ball = [1, 0.5, 0.35, 1.3, 0.0], aerial = [1, 0.25, 45.0, 60.0, 0.0],
	sand = [1, 1.0, 1.7, 4.0, 0.0], sand_low = [1, 1.0, 0.7, 2.0, 0.0], water = [1, 1.0, 1.9, 5.0, 0.0],
	putt = [1, 1.0, 1.1, 5.0, 0.0], cup = [1, 1.0, 0.7, 1.4, 0.001], furniture = [1, 0.0, 1.7, -14.0, 1.0],
	geese = [1, 1.0, 1.6, 11.0, 0.0], house = [1, 0.0, 1.8, 30.0, 0.0], group = [1, 0.0, 1.8, 16.0, 0.0], flowers = [1, 0.0, 1.4, 7.0, 0.0], beams = [1, 0.5, 1.7, 45.0, 0.0],
	crowd = [1, 1.0, 1.7, 28.0, 0.0], crowd_side = [1, 1.0, 1.7, 20.0, 0.0], crowd_near = [1, 1.0, 1.7, 7.0, 0.0], crowd_seats = [1, 1.0, 3.0, 10.0, 0.0], crowd_cheer = [1, 1.0, 1.7, 7.0, 0.0],
	par3 = [2, 0.0, 1.9, 6.0, 0.0], rough = [1, 0.4, 1.6, 5.0, 24.0], bunker = [1, 1.0, 1.6, 6.0, 23.0], trees = [1, 0.5, 1.7, 0.0, 40.0], crown = [1, 0.5, 1.7, -42.0, 58.0],
}


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var course := CourseLibrary.read_file(args[3]) if args.size() > 3 and args[3] else DemoCourse.build()
	var first := int(args[4]) if args.size() > 4 else 1
	var view := CourseView.new()
	add_child(view)
	var camera := Camera3D.new()
	camera.far = 2500.0
	camera.near = 0.1
	camera.fov = 50.0
	add_child(camera)
	camera.make_current()
	for date in OS.get_environment("DATE").split(","):
		var start := Time.get_ticks_msec()
		# Nothing to look at while loading. The scene uses no fixed frame rate, so only drawing stops here.
		RenderingServer.render_loop_enabled = false
		if date:
			view.date = Time.get_unix_time_from_datetime_string(date + "T12:00:00")
		await view.load_course(course)
		RenderingServer.render_loop_enabled = true
		print("loaded in %d ms" % (Time.get_ticks_msec() - start))
		for weather_name: String in args[2].split(",") if args.size() > 2 else ["partly"]:
			start = Time.get_ticks_msec()
			RenderingServer.render_loop_enabled = false
			await view.set_weather(_weather(weather_name))
			RenderingServer.render_loop_enabled = true
			print("%s set in %d ms" % [weather_name, Time.get_ticks_msec() - start])
			for id: String in args[1].split(",") if args.size() > 1 and args[1] != "all" else VIEWS.keys():
				var v: Array = VIEWS[id]
				var hole := course.holes[clampi(first + int(v[0]) - 2, 0, course.holes.size() - 1)]
				view.show_hole(hole)
				if id.begins_with("sand") or id == "water":
					_place_beside(camera, course, hole, Surface.WATER if id == "water" else Surface.BUNKER, v)
				elif id in ["geese", "house", "group", "flowers", "beams"]:
					_look_at(camera, course, view, id, v)
				elif id.begins_with("crowd"):
					# Only the closing greens have one, so pass the last hole.
					# It is planned beside the game over a few frames, which take seconds each here unless nothing is drawn.
					RenderingServer.render_loop_enabled = false
					for i in 100:
						await get_tree().process_frame
						OS.delay_msec(10)
					_look_at_crowd(camera, course, view, hole, id, v)
				else:
					_place(camera, course, hole, v)
				# Things settle around the camera first; a frame takes seconds here, so only the last ones are drawn.
				RenderingServer.render_loop_enabled = false
				await get_tree().create_timer(0.3).timeout
				RenderingServer.render_loop_enabled = true
				await get_tree().process_frame
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png("%s/%s-%s%s.png" % [args[0], id, weather_name, "-" + date if date else ""])
				print("%s %s: %s" % [id, weather_name, _cost()])
				if id.begins_with("crowd"):
					view._crowd.set_level(0)
					await get_tree().process_frame
					await RenderingServer.frame_post_draw
					print("   without the crowd: %s" % _cost())
					view._crowd.set_level(2)
	get_tree().quit()


static func _cost() -> String:
	return "%d triangles, %d draw calls, %d MB of textures" % [
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / 1048576]


## View: hole, how far along it (0 to 1), camera height, metres behind that point, metres to the side.
func _place(camera: Camera3D, course: CourseData, hole: HoleData, v: Array) -> void:
	var left: float = hole.length_m * v[1]
	var at := hole.line[-1]
	var dir := (hole.line[-1] - hole.line[-2]).normalized()
	for i in hole.line.size() - 1:
		var piece := hole.line[i].distance_to(hole.line[i + 1])
		if left <= piece:
			dir = (hole.line[i + 1] - hole.line[i]).normalized()
			at = hole.line[i] + dir * left
			break
		left -= piece
	at += dir.orthogonal() * -v[4]
	var from: Vector2 = at - dir * v[3]
	var target := course.ground(at.x + dir.x * 45.0, at.y + dir.y * 45.0) + Vector3.UP * 1.5
	if v[4] != 0.0 and v[1] == 1.0:
		target = course.pin_position(hole) + Vector3.UP
	if v[1] == 0.5 and v[2] < 1.0:
		target = course.ground(at.x, at.y)
	if v[2] < 1.2 and v[1] == 1.0:
		var pin := course.pin_position(hole)
		camera.look_at_from_position(pin + Vector3(dir.x * -v[3], v[2], dir.y * -v[3]), pin)
		return
	if v[3] < -10.0 and v[1] == 0.0:                 # looking back at the tee
		target = course.ground(at.x, at.y)
	camera.look_at_from_position(course.ground(from.x, from.y) + Vector3.UP * v[2], target)


## Looks at the flag across the bunker or pond that is nearest to it.
func _place_beside(camera: Camera3D, course: CourseData, hole: HoleData, surface: int, v: Array) -> void:
	var edge := Vector2.INF
	for area in course.areas:
		if area.surface == surface:
			for p: Vector2 in area.rings[0]:
				if p.distance_to(hole.pin) < edge.distance_to(hole.pin):
					edge = p
	if not edge.is_finite():
		push_error("no such surface on this course")
		return
	var out := (edge - hole.pin).normalized()
	var at := edge
	while course.surface_at(at.x, at.y) == surface or at.distance_to(edge) < 3.0:
		at += out
	at += out * v[3]
	camera.look_at_from_position(course.ground(at.x, at.y) + Vector3.UP * v[2], course.ground(edge.x, edge.y) + Vector3.UP * 0.2)


## Looks at one of the things that liven up the course, from the side it is seen best.
func _look_at(camera: Camera3D, course: CourseData, view: CourseView, id: String, v: Array) -> void:
	var at := Vector3.INF
	match id:
		"geese":
			for node: Node3D in view._wildlife._resting.get_children():
				at = node.position
		"house":
			at = view._company._club_house.position if view._company._club_house else at
		"group":
			at = view._company._people[0].position
		"flowers":
			var most := 0
			for node in view._undergrowth._nodes:
				if node.get_meta(&"reach") == Undergrowth.REACH.flowers and node.multimesh.instance_count > most:
					most = node.multimesh.instance_count
					at = node.position + node.multimesh.get_instance_transform(0).origin
		"beams":                                  # from the shaded side of the biggest tree near the hole
			var best := 0.0
			for i in course.tree_count():
				var o := i * CourseData.TREE_STRIDE
				var p := Vector2(course.trees[o], course.trees[o + 1])
				var size := course.trees[o + 3] * float(course.trees_near(p.x, p.y).size()) / (1.0 + Scatter.from_play(course, p) * 0.05)
				if size > best:
					best = size
					at = course.ground(p.x, p.y)
	if not at.is_finite():
		push_error("nothing to look at here")
		return
	var from := Vector3(0.6, 0, 0.8)
	if id == "beams":
		from = -Vector3(view._light.to_sun.x, 0, view._light.to_sun.z).normalized()
	from = at + from * float(v[3])
	camera.look_at_from_position(course.ground(from.x, from.z) + Vector3.UP * v[2], at + Vector3.UP * (3.0 if id in ["house", "beams"] else 0.5))


func _look_at_crowd(camera: Camera3D, course: CourseData, view: CourseView, hole: HoleData, id: String, v: Array) -> void:
	var crowd := view._crowd
	if crowd._rows.is_empty():
		push_error("no crowd here")
		return
	print("crowd: %d people, %d stands, %d ropes" % [crowd._rows.size(), crowd._stands.size(), crowd._plan.ropes.size()])
	var pin := course.pin_position(hole)
	crowd._watch(pin)
	var someone: Dictionary = crowd._plan.people[0]
	var at: Vector3 = pin
	var back := -(hole.line[-1] - hole.line[-2]).normalized()
	if id == "crowd_side":
		back = back.rotated(1.1)
	if id in ["crowd_near", "crowd_cheer"]:
		@warning_ignore("integer_division")
		someone = crowd._plan.people[crowd._plan.people.filter(func(p: Dictionary) -> bool: return not p.seat).size() / 2]
	elif id == "crowd_seats":
		someone = crowd._plan.people[-60]
	if id not in ["crowd", "crowd_side"]:
		at = someone.at + Vector3.UP
		back = someone.facing
	var strong := float(id == "crowd_cheer")
	crowd._cheer = Vector2(strong * 0.6, 1000.0)
	crowd._clap = Vector2(strong, 1000.0)
	var from: Vector2 = Vector2(at.x, at.z) + back * float(v[3])
	camera.look_at_from_position(course.ground(from.x, from.y) + Vector3.UP * v[2], at + Vector3.UP * (1.5 if at == pin else 0.2))


static func _weather(name: String) -> WeatherState:
	var w := WeatherState.new()
	match name:
		"clear": w.cloud = 0.0
		"low": w.sun_elevation_deg = 18.0; w.cloud = 0.0; w.sun_azimuth_deg = 285.0
		"sunset": w.sun_elevation_deg = 5.0; w.sun_azimuth_deg = 300.0
		"rain": w.rain_mm_h = 5.0; w.cloud = 1.0; w.wind_ms = 9.0
		"fog": w.fog = 0.7; w.cloud = 1.0
		"dusk": w.sun_elevation_deg = -4.0; w.sun_azimuth_deg = 310.0
		"night": w.sun_elevation_deg = -40.0; w.sun_azimuth_deg = 0.0
		"snow": w.snow = true; w.rain_mm_h = 2.0; w.cloud = 1.0; w.temp_c = -2.0
	return w
