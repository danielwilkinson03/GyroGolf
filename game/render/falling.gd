class_name Falling
extends GPUParticles3D
## Rain or snow around the camera.


func _init() -> void:
	process_priority = CourseView.AFTER_CAMERA
	emitting = false
	visible = false
	lifetime = 1.0
	preprocess = 1.0
	local_coords = false
	visibility_aabb = AABB(Vector3(-20, -25, -20), Vector3(40, 50, 40))
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func apply(w: WeatherState) -> void:
	visible = w.rain_mm_h > 0.05
	emitting = visible
	if not visible:
		return
	var wind := w.wind_vector()
	var motion := ParticleProcessMaterial.new()
	motion.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	motion.emission_box_extents = Vector3(13, 1, 13)
	motion.gravity = Vector3.ZERO
	motion.spread = 2.0 if not w.snow else 12.0
	var fall := Vector3(wind.x, -11.0, wind.z) if not w.snow else Vector3(wind.x * 0.6, -1.6, wind.z * 0.6)
	# Start upwind, so that the flakes reach the camera instead of blowing past it.
	var drift := Vector3(fall.x, 0, fall.z) * (9.0 / -fall.y)
	motion.emission_shape_offset = -drift
	visibility_aabb = AABB(Vector3(-20, -25, -20), Vector3(40, 50, 40)).expand(-drift * 1.5).expand(drift * 1.5)
	motion.direction = fall.normalized()
	motion.initial_velocity_min = fall.length() * 0.9
	motion.initial_velocity_max = fall.length() * 1.1
	process_material = motion
	lifetime = 1.3 if not w.snow else 7.0
	preprocess = lifetime
	var heavy := clampf(w.rain_mm_h / 6.0, 0.12, 1.0)
	amount = int((2600.0 if not w.snow else 3500.0) * heavy)
	var quad := QuadMesh.new()
	quad.size = Vector2(0.006, 0.42) if not w.snow else Vector2(0.03, 0.03)
	var look := StandardMaterial3D.new()
	look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.albedo_color = Color(0.78, 0.84, 0.9, 0.26) if not w.snow else Color(0.95, 0.97, 1.0, 0.85)
	look.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y if not w.snow else BaseMaterial3D.BILLBOARD_ENABLED
	look.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA      # a drop at the lens is a thick white bar
	look.distance_fade_min_distance = 1.5
	look.distance_fade_max_distance = 5.0
	quad.material = look
	draw_pass_1 = quad


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if visible and camera:
		var ahead := -camera.global_basis.z
		global_position = camera.global_position + Vector3(ahead.x, 0, ahead.z) * 8.0 + Vector3.UP * 9.0
