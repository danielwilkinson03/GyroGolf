class_name Ribbon
extends MeshInstance3D
## A camera-facing line through a list of points: tracer, aim line, landing ring, putting line.

const SHADER := preload("res://stage/ribbon.gdshader")

var _mat := ShaderMaterial.new()


func _init(settings: Dictionary = {}) -> void:
	_mat.shader = SHADER
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for key: String in settings:
		_mat.set_shader_parameter(key, settings[key])


func set_param(key: StringName, value: Variant) -> void:
	_mat.set_shader_parameter(key, value)


## `along` is each point's UV.x: seconds for a tracer, metres for a line.
func set_path(points: PackedVector3Array, along: PackedFloat32Array) -> void:
	if points.size() < 2:
		mesh = null
		return
	var verts := PackedVector3Array()
	var dirs := PackedVector3Array()
	var uvs := PackedVector2Array()
	var last := points.size() - 1
	for i in points.size():
		var dir := points[mini(i + 1, last)] - points[maxi(i - 1, 0)]
		dir = dir.normalized() if dir.length_squared() > 1e-8 else Vector3.UP
		for side: float in [-1.0, 1.0]:
			verts.append(points[i])
			dirs.append(dir)
			uvs.append(Vector2(along[i], side))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = dirs
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLE_STRIP, arrays)
	m.surface_set_material(0, _mat)
	mesh = m
	# The shader widens the line, so culling needs some slack.
	extra_cull_margin = 5.0


static func lengths(points: PackedVector3Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var d := 0.0
	for i in points.size():
		if i > 0:
			d += points[i].distance_to(points[i - 1])
		out.append(d)
	return out
