class_name StageBall
extends Node3D
## A golf ball at real size up close, drawn larger with distance so it never disappears.

const RADIUS := 0.02134
const SMALLEST := 0.0042      ## radius as a share of the picture's height
const MODEL := preload("res://assets/items/ball.glb")

var _look: Node3D
var _materials: Array[StandardMaterial3D] = []
var _name := Label3D.new()
var _at := Vector3.ZERO
var _shadow: SoftShadow


func _init(color := Color.WHITE, label := "", ghost := false) -> void:
	if ghost:
		_look = _ghost()
	else:
		_look = MODEL.instantiate()
	add_child(_look)
	for part: MeshInstance3D in _look.find_children("*", "MeshInstance3D", true, false):
		var mat: StandardMaterial3D = part.get_active_material(0).duplicate()
		mat.emission_enabled = true
		mat.emission = Color.WHITE
		part.material_override = mat
		_materials.append(mat)
	if SoftShadow.needed and not ghost:
		_shadow = SoftShadow.new(Vector2.ONE * RADIUS * 3.4, 0.55)
		add_child(_shadow)
	_name.text = label
	_name.modulate = color.lerp(Color.WHITE, 0.4)
	_name.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_name.fixed_size = true
	_name.pixel_size = 0.0007
	_name.font_size = 40
	_name.outline_size = 12
	_name.offset = Vector2(0, 46)
	_name.visible = label != ""
	add_child(_name)


## Puts the ball at `at` (its centre), never sunk into the ground.
func place(course: CourseData, camera: Camera3D, at: Vector3, sunk := false) -> void:
	var away := (camera.global_position - at).length()
	var size := maxf(1.0, away * tan(deg_to_rad(camera.fov * 0.5)) * 2.0 * SMALLEST / RADIUS)
	if not sunk:
		at.y = maxf(at.y, course.height_at(at.x, at.z) + RADIUS * size)
	var moved := at - _at
	_at = at
	position = at
	_look.scale = Vector3.ONE * size
	if _shadow:
		var ground := course.height_at(at.x, at.z)
		_shadow.global_basis = Basis(Quaternion(Vector3.UP, course.normal_at(at.x, at.z))).scaled(Vector3.ONE * size)
		_shadow.global_position = Vector3(at.x, ground + 0.004 * size, at.z)
		# Gone at two metres up, and never in the cup.
		_shadow.set_dark(0.0 if sunk else 0.55 * clampf(1.0 - (at.y - ground - RADIUS * size) / 2.0, 0.0, 1.0))
	# A distant ball glows a little, or it would be a grey speck in the shade.
	for mat in _materials:
		mat.emission_energy_multiplier = clampf((size - 1.0) * 0.25, 0.0, 0.5)
	var axis := Vector3.UP.cross(moved)
	if moved.length() < 3.0 and axis.length() > 0.0001:
		_look.basis = Basis(axis.normalized(), minf(axis.length() / (RADIUS * size), 0.9)) * _look.basis.orthonormalized() * Basis.from_scale(Vector3.ONE * size)


## See-through, for a practice swing.
static func _ghost() -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = RADIUS
	mesh.height = RADIUS * 2.0
	mesh.radial_segments = 24
	mesh.rings = 12
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1, 1, 1, 0.55)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mesh.material = mat
	var body := MeshInstance3D.new()
	body.mesh = mesh
	return body
