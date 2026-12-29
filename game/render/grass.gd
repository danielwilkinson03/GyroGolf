class_name Grass
extends Node3D
## Three rings of real grass blades that follow the camera. The blades never move in the world: the rings
## step a whole metre at a time and the shader decides what grows at each spot.

const SECTORS := 24
## Metres where a ring starts and ends, its mesh, and how wide the blades are.
const RINGS: Array[Dictionary] = [
	{ inner = 0.0, reach = 5.5, mesh = "grass_near", width = 1.0 },
	{ inner = 5.0, reach = 15.0, mesh = "grass_mid", width = 1.0 },
	{ inner = 14.0, reach = 38.0, mesh = "grass_far", width = 0.8 },
]
const HIGHEST := 14.0         ## metres above the ground where blades are too small to see

var course: CourseData
## Below 0.3 only the middle ring is drawn, below 0.6 not the outer one.
var density := 1.0: set = _set_density
var _rings: Array[MultiMeshInstance3D] = []
var _lists := {}
var _shown := Vector2i(-1, 0)              ## sector and half the width of the view in degrees


func _init() -> void:
	process_priority = CourseView.AFTER_CAMERA
	for ring in RINGS:
		var node := MultiMeshInstance3D.new()
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.custom_aabb = AABB(Vector3(-60, -60, -60), Vector3(120, 120, 120))
		var scene: Node = load("res://assets/nature/%s.glb" % ring.mesh).instantiate()
		var source: MeshInstance3D = scene.find_children("*", "MeshInstance3D")[0]
		var material := ShaderMaterial.new()
		material.shader = preload("res://render/shaders/grass.gdshader")
		material.set_shader_parameter(&"inner", ring.inner)
		material.set_shader_parameter(&"reach", ring.reach)
		material.set_shader_parameter(&"width_scale", ring.width)
		node.material_override = material
		node.multimesh = MultiMesh.new()
		node.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		# Always white, but without it OpenGL reads the blades' own colours wrong and draws them black.
		node.multimesh.use_colors = true
		node.multimesh.mesh = source.mesh
		scene.free()
		add_child(node)
		_rings.append(node)


## The squares of a ring that can be on screen when looking in this direction. Remembered, as the same few come up again.
func _list(ring: int, sector: int, half_width: int, from_feet: bool) -> PackedFloat32Array:
	var key := Vector4i(ring, sector, half_width, int(from_feet))
	if _lists.has(key):
		return _lists[key]
	var a := TAU * sector / SECTORS
	var dir := Vector2(sin(a), -cos(a))
	var limit := cos(deg_to_rad(half_width + 180.0 / SECTORS))
	var inner: float = 0.0 if from_feet else RINGS[ring].inner
	var size := ceili(RINGS[ring].reach) + 1
	var list := PackedFloat32Array()
	for z in range(-size, size + 1):
		for x in range(-size, size + 1):
			var p := Vector2(x, z)
			var d := p.length()
			if d > RINGS[ring].reach + 1.0 or d < inner * 0.8 - 1.5:
				continue
			if d > 3.0 and p.dot(dir) < d * limit - 1.2:
				continue
			list.append_array([1, 0, 0, x, 0, 1, 0, 0, 0, 0, 1, z, 1, 1, 1, 1])
	_lists[key] = list
	return list


func _set_density(value: float) -> void:
	density = value
	_rings[0].visible = density > 0.3
	_rings[2].visible = density > 0.6
	_shown.x = -1
	_rings[1].material_override.set_shader_parameter(&"inner", RINGS[1].inner if _rings[0].visible else 0.0)


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if not camera or not course:
		return
	var pos := camera.global_position
	visible = pos.y - course.height_at(pos.x, pos.z) < HIGHEST
	if not visible:
		return
	global_position = Vector3(roundf(pos.x), roundf(pos.y), roundf(pos.z))
	var dir := -camera.global_basis.z
	if absf(dir.y) > 0.97:
		dir = camera.global_basis.y
	var sector := posmod(roundi(atan2(dir.x, -dir.z) / TAU * SECTORS), SECTORS)
	var screen := get_viewport().get_visible_rect().size
	var tall := tan(deg_to_rad(camera.fov * 0.5))
	var down := -camera.global_basis.z.y
	# How far to the side the lower corners of the picture reach. The more you look down, the farther.
	var half := rad_to_deg(atan2(tall * screen.x / maxf(screen.y, 1.0), sqrt(maxf(1.0 - down * down, 0.0)) - tall * down))
	var shown := Vector2i(sector, clampi(ceili(half / 6.0) * 6, 6, 168))
	if shown != _shown:
		_shown = shown
		for i in _rings.size():
			if not _rings[i].visible:
				continue
			var list := _list(i, sector, shown.y, i == 1 and not _rings[0].visible)
			var mm := _rings[i].multimesh
			@warning_ignore("integer_division")
			var count := list.size() / 16
			if mm.instance_count != count:
				mm.instance_count = count
			mm.buffer = list
