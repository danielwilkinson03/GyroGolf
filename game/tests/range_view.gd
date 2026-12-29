extends Node
## Pictures of the practice ground with its scenery: godot res://tests/range_view.tscn -- <out-dir>

const VIEWS := { "tee": [Vector2(-70, 187), Vector2(-70, 100), 1.9], "target": [Vector2(-62, 75), Vector2(-85, 45), 1.8], "green": [Vector2(110, 10), Vector2(110, -20), 1.8], "chip": [Vector2(110, -105), Vector2(116, -140), 1.8] }


func _ready() -> void:
	var out := OS.get_cmdline_user_args()[0]
	var course := PracticeGround.build()
	var view := CourseView.new()
	var scenery := PracticeScenery.new()
	var camera := Camera3D.new()
	camera.far = 2500.0
	camera.fov = 46.0
	for node: Node in [view, scenery, camera]:
		add_child(node)
	camera.make_current()
	RenderingServer.render_loop_enabled = false
	await view.load_course(course)
	scenery.set_course(course)
	var weather := WeatherState.new()
	await view.set_weather(weather)
	scenery.turn_flags(weather)
	for id: String in VIEWS:
		var v: Array = VIEWS[id]
		view.show_hole(course.hole({ "green": 8, "chip": 9 }.get(id, 5)))
		camera.look_at_from_position(course.ground(v[0].x, v[0].y) + Vector3.UP * v[2], course.ground(v[1].x, v[1].y) + Vector3.UP * 0.5)
		await get_tree().create_timer(0.3).timeout
		RenderingServer.render_loop_enabled = true
		for i in 4:
			await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg("%s/%s.jpg" % [out, id])
		print("%s: %d triangles, %d draw calls" % [id, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)])
		RenderingServer.render_loop_enabled = false
	get_tree().quit()
