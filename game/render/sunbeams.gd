class_name Sunbeams
extends MultiMeshInstance3D
## Shafts of light under the trees around the camera, strongest towards a low sun and in damp air.

const MOST := 28
const NEAR := 14.0
const FAR := 115.0

var course: CourseData
## A phone that is slow or hot goes without.
var allowed := true: set = _set_allowed
var _to_sun := Vector3.UP
var _strength := 0.0
var _last := Vector3(INF, 0, 0)
var _last_dir := Vector3.ZERO
var _material := ShaderMaterial.new()


func _init() -> void:
	process_priority = CourseView.AFTER_CAMERA
	_material.shader = preload("res://render/shaders/sunbeam.gdshader")
	material_override = _material
	multimesh = Trees._multimesh(QuadMesh.new())
	multimesh.instance_count = MOST
	multimesh.visible_instance_count = 0
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3(-5000, -500, -5000), Vector3(10000, 1500, 10000))


func apply(w: WeatherState, look: StringName, to_sun: Vector3, sun: Color) -> void:
	_to_sun = to_sun
	var has_sun := look not in [&"overcast", &"storm", &"dusk", &"night"]
	_strength = (0.55 + 0.45 * clampf(w.humidity / 100.0, 0.0, 1.0) + 1.5 * w.fog) * float(has_sun) * lerpf(0.9, 0.22, smoothstep(0.2, 0.75, to_sun.y))
	visible = allowed and _strength > 0.0
	_material.set_shader_parameter(&"to_sun", to_sun)
	_material.set_shader_parameter(&"tint", Vector3(sun.r, sun.g, sun.b))
	_last = Vector3(INF, 0, 0)


func _set_allowed(value: bool) -> void:
	allowed = value
	visible = allowed and _strength > 0.0


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if not visible or not course or not camera:
		return
	var pos := camera.global_position
	var dir := -camera.global_basis.z
	if pos.distance_squared_to(_last) < 64.0 and dir.dot(_last_dir) > 0.97:
		return
	_last = pos
	_last_dir = dir
	var flat := Vector2(dir.x, dir.z).normalized()
	var found := []
	var seen := {}
	var step := 16.0                               # the size of the course's own tree squares
	for cz in range(-8, 9):
		for cx in range(-8, 9):
			var corner := Vector2(pos.x + cx * step, pos.z + cz * step)
			for i in course.trees_near(corner.x, corner.y):
				if seen.has(i):
					continue
				seen[i] = true
				var o := i * CourseData.TREE_STRIDE
				var away := Vector2(course.trees[o] - pos.x, course.trees[o + 1] - pos.z)
				var dist := away.length()
				if dist < NEAR or dist > FAR or course.trees[o + 2] < 6.0 or away.dot(flat) < dist * 0.6:
					continue
				# Trees between the camera and the sun first, then the nearest.
				found.append(Vector2(dist * (1.6 - (away.x * _to_sun.x + away.y * _to_sun.z) / dist), i))
	found.sort()
	var buffer := PackedFloat32Array()
	for k in MOST:
		@warning_ignore("integer_division")
		var n := k / 2
		if n >= found.size():
			break
		var i := int(found[n].y)
		var o := i * CourseData.TREE_STRIDE
		var random := fposmod(sin(i * 12.9 + k % 2 * 4.1) * 437.5, 1.0)
		var turn := random * TAU
		var spread := course.trees[o + 3] * 0.6
		var ground := course.height_at(course.trees[o], course.trees[o + 1])
		var top := Vector3(course.trees[o] + cos(turn) * spread, ground + course.trees[o + 2] * (0.45 + 0.3 * random), course.trees[o + 1] + sin(turn) * spread)
		var length := minf((top.y - ground) / maxf(_to_sun.y, 0.15), 45.0)
		buffer.append_array(Scatter.row(top, 0.0, 1.0, Color(length, course.trees[o + 3] * (0.7 + 0.7 * random), random, _strength)))
	@warning_ignore("integer_division")
	var count := buffer.size() / Trees.FLOATS
	buffer.resize(MOST * Trees.FLOATS)
	multimesh.buffer = buffer
	multimesh.visible_instance_count = count
