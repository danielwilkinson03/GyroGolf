class_name Terrain
extends MultiMeshInstance3D
## Draws the ground out to the horizon with small patches near the camera and ever larger ones farther
## away. The shader lifts them to the ground height, so nothing is rebuilt while playing.

const SMALLEST := 32.0        ## metres across; 32 squares, so a metre each, finer than any height map
const LEVELS := 8
const FIRST_RANGE := 64.0
const MAX_PATCHES := 700

var course: CourseData
var _last := Vector3(INF, 0, 0)
var _last_dir := Vector3.ZERO
var _buffer := PackedFloat32Array()
var _count := 0


func _init() -> void:
	process_priority = CourseView.AFTER_CAMERA
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3(-5000, -500, -5000), Vector3(10000, 1500, 10000))
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = _patch()
	multimesh.instance_count = MAX_PATCHES
	var material := ShaderMaterial.new()
	material.shader = preload("res://render/shaders/ground.gdshader")
	material.set_shader_parameter(&"ground_albedo", preload("res://assets/nature/ground_albedo.jpg"))
	material.set_shader_parameter(&"ground_detail", preload("res://assets/nature/ground_detail.jpg"))
	material_override = material
	_buffer.resize(MAX_PATCHES * 16)


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if not camera or not course:
		return
	var pos := camera.global_position
	var dir := -camera.global_basis.z
	if pos.distance_squared_to(_last) < 0.25 and dir.dot(_last_dir) > 0.9998:
		return
	_last = pos
	_last_dir = dir
	_count = 0
	var eye := Vector3(pos.x, maxf(pos.y - course.height_at(pos.x, pos.z) - Trees.far_hills(course, pos.x, pos.z), 0.0), pos.z)
	var planes := camera.get_frustum()
	var top := SMALLEST * (1 << (LEVELS - 1))
	var cx := floorf(pos.x / top)
	var cz := floorf(pos.z / top)
	for z in range(-1, 2):
		for x in range(-1, 2):
			_split(Vector2((cx + x + 0.5) * top, (cz + z + 0.5) * top), LEVELS - 1, eye, planes)
	multimesh.visible_instance_count = _count
	multimesh.buffer = _buffer


func _split(center: Vector2, level: int, eye: Vector3, planes: Array[Plane]) -> void:
	var size := SMALLEST * (1 << level)
	var half := size * 0.5
	var ground := course.height_at(center.x, center.y)
	var radius := size * 0.71 + 40.0 + size * 0.1
	for plane in planes:
		if plane.distance_to(Vector3(center.x, ground, center.y)) > radius:
			return
	if level > 0:
		var gap := Vector3(maxf(absf(eye.x - center.x) - half, 0.0), eye.y, maxf(absf(eye.z - center.y) - half, 0.0)).length()
		if gap < _range(level - 1):
			var q := half * 0.5
			for d: Vector2 in [Vector2(-q, -q), Vector2(q, -q), Vector2(-q, q), Vector2(q, q)]:
				_split(center + d, level - 1, eye, planes)
			return
	if _count >= MAX_PATCHES:
		return
	var o := _count * 16
	_buffer[o] = 1.0
	_buffer[o + 5] = 1.0
	_buffer[o + 10] = 1.0
	_buffer[o + 3] = center.x
	_buffer[o + 11] = center.y
	_buffer[o + 12] = size
	_buffer[o + 13] = _range(level)
	_buffer[o + 14] = eye.y
	_count += 1


static func _range(level: int) -> float:
	return FIRST_RANGE * (1 << level)


static func _patch() -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var index := PackedInt32Array()
	for z in 33:
		for x in 33:
			verts.append(Vector3(x / 32.0 - 0.5, 0, z / 32.0 - 0.5))
			normals.append(Vector3.UP)
	for z in 32:
		for x in 32:
			var i := z * 33 + x
			index.append_array([i, i + 1, i + 34, i, i + 34, i + 33])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
