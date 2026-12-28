extends SceneTree
## Draws backdrop.gdshader once into backdrop.jpg, the picture behind the menus:
##   godot --path game -s res://ui/backdrop/bake.gd


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var view := SubViewport.new()
	view.size = Vector2i(2400, 1080)
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	var rect := ColorRect.new()
	rect.size = view.size
	rect.material = ShaderMaterial.new()
	rect.material.shader = load("res://ui/backdrop/backdrop.gdshader")
	rect.material.set_shader_parameter("aspect", 2400.0 / 1080.0)
	view.add_child(rect)
	root.add_child(view)
	for i in 3:
		await process_frame
	view.get_texture().get_image().save_jpg("res://ui/backdrop/backdrop.jpg", 0.9)
	quit()
