extends Node
## Saves a picture of every screen: tools/ui_pictures.sh. With `tv` a TV shows the game: its picture is
## saved, and the phone's beside it when that is different from without a TV.


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var gallery := UiGallery.new()
	gallery.remote = "tv" in args
	var view := CourseView.new()
	var stage := ShotStage.new()
	add_child(gallery)
	var place: Node = gallery.tv.screen if gallery.remote else self
	place.add_child(view)
	place.add_child(stage)
	stage.set_course(gallery.course)
	await view.load_course(gallery.course)
	# The course is only a backdrop here, and slow to draw without a graphics chip.
	view.set_quality(&"low")
	view.get_viewport().scaling_3d_scale = 0.3
	var bad := 0
	for name: String in gallery.scenes():
		if args.size() > 2 and not name.contains(args[2]):
			continue
		# Drawing the course without a graphics chip is slow, so only the saved frames are drawn.
		RenderingServer.render_loop_enabled = false
		gallery.show_scene(name)
		if gallery.remote and not gallery.on_tv(name):
			continue
		if gallery.ui.page() is PlayScreen and gallery.ui.page().turn:
			stage.handle_event(&"turn", gallery.ui.page().turn.to_dict())
		await get_tree().create_timer(0.2).timeout
		var top := gallery.ui.top()
		while top is ConditionsSheet and not top.ready_to_read():
			await get_tree().process_frame
		RenderingServer.render_loop_enabled = true
		for i in 2:
			await RenderingServer.frame_post_draw
		var found := gallery.problems()
		if gallery.remote:
			gallery.tv.screen.get_texture().get_image().save_jpg("%s/%s.jpg" % [args[0], name], 0.9)
			found += gallery.problems(gallery.tv.hud)
			if gallery.ui.top() is PlayScreen:
				get_viewport().get_texture().get_image().save_jpg("%s/%s_phone.jpg" % [args[0], name], 0.9)
		else:
			get_viewport().get_texture().get_image().save_jpg("%s/%s.jpg" % [args[0], name], 0.9)
		for p in found:
			bad += 1
			print("PROBLEM %s: %s" % [name, p])
	print("UI PICTURES DONE, %d problems" % bad)
	# Godot never finishes closing if it is still preparing shaders in the background: give it time, undrawn.
	RenderingServer.render_loop_enabled = false
	await get_tree().create_timer(3.0, true, false, true).timeout
	get_tree().quit(1 if bad else 0)
