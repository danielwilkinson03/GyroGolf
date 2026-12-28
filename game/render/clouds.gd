class_name Clouds
extends MultiMeshInstance3D
## Clouds that drift with the wind over the photographed sky. As many as the live cloud cover asks for.

const COUNT := 22
const SPAN := 11000.0         ## metres: a cloud that leaves on one side comes back on the other
const KINDS := 8
const HEIGHT := 900.0

var _at: Array[Vector3] = []
var _wide := PackedFloat32Array()
var _mirrored := PackedByteArray()
var _drift := Vector2(8, 0)
var _to_sun := Vector3.UP
var _shown := 0
var _strength := 1.0
var _camera_at := Vector3(INF, 0, 0)
var _material := ShaderMaterial.new()


func _init() -> void:
	process_priority = CourseView.AFTER_CAMERA
	_material.shader = preload("res://render/shaders/cloud.gdshader")
	_material.set_shader_parameter(&"picture", preload("res://assets/nature/clouds.png"))
	_material.render_priority = -100
	material_override = _material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3(-5000, -500, -5000), Vector3(10000, 1500, 10000))
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.use_custom_data = true
	multimesh.mesh = QuadMesh.new()
	multimesh.instance_count = COUNT
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	# Spread evenly, in an order that leaves no gap when only some are shown.
	for i in COUNT:
		var p := Vector2(fposmod(0.5 + (i + 1) * 0.7548777, 1.0), fposmod(0.5 + (i + 1) * 0.5698403, 1.0))
		_at.append(Vector3(p.x * SPAN, HEIGHT * rng.randf_range(0.85, 1.35), p.y * SPAN))
		_wide.append(rng.randf_range(650.0, 1350.0))
		_mirrored.append(0)


func apply(w: WeatherState, look: StringName, to_sun: Vector3, sun: Color, sky: Color, haze: Color) -> void:
	_to_sun = to_sun
	# Real clouds move with the wind higher up. Never quite still, or the sky looks painted.
	_drift = Vector2(w.wind_vector().x, w.wind_vector().z)
	_drift = (_drift.normalized() if _drift.length() > 0.05 else Vector2.RIGHT) * clampf(_drift.length() * 2.5, 8.0, 32.0)
	_shown = roundi(lerpf(6.0, COUNT, clampf(w.cloud * 1.5, 0.0, 1.0)))
	_strength = 1.0
	if look in [&"overcast", &"storm"]:                      # one grey lid; only low scraps stand out from it
		_shown = 9
		_strength = 0.55
	if w.fog > 0.3:
		_shown = 0
	visible = _shown > 0
	_material.set_shader_parameter(&"to_sun", to_sun)
	_material.set_shader_parameter(&"sunlight", Vector3(sun.r, sun.g, sun.b))
	_material.set_shader_parameter(&"skylight", Vector3(sky.r, sky.g, sky.b))
	_material.set_shader_parameter(&"haze", haze)
	_camera_at = Vector3(INF, 0, 0)


func _process(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if not visible or not camera:
		return
	var cut := not camera.global_position.distance_squared_to(_camera_at) < 400.0
	_camera_at = camera.global_position
	var buffer := PackedFloat32Array()
	for i in COUNT:
		_at[i] += Vector3(_drift.x, 0, _drift.y) * delta
		var x := fposmod(_at[i].x - _camera_at.x, SPAN) - SPAN * 0.5
		var z := fposmod(_at[i].z - _camera_at.z, SPAN) - SPAN * 0.5
		var away := Vector2(x, z).length()
		# Gone before it jumps across, and before it stands overhead, where a flat picture gives itself away.
		var fade := smoothstep(SPAN * 0.5, SPAN * 0.42, away) * smoothstep(700.0, 1300.0, away)
		if cut or fade == 0.0:
			_mirrored[i] = int(x * _to_sun.z - z * _to_sun.x > 0.0)
		buffer.append_array([1, 0, 0, x, 0, 1, 0, _at[i].y, 0, 0, 1, z, 1, 1, 1, 1,
			i % KINDS, _wide[i], _mirrored[i], fade * _strength if i < _shown else 0.0])
	multimesh.buffer = buffer
