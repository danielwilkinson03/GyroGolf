class_name StageBall
extends Node3D
## A golf ball at real size up close, drawn larger with distance so it never disappears.

const RADIUS := 0.02134
const SMALLEST := 0.0042      ## radius as a share of the picture's height
const MODEL := "res://assets/items/ball.glb"

var _look: Node3D
var _name := Label3D.new()
var _at := Vector3.ZERO


func _init(color := Color.WHITE, label := "", ghost := false) -> void:
	if ResourceLoader.exists(MODEL) and not ghost:
		_look = (load(MODEL) as PackedScene).instantiate()
	else:
		var mesh := SphereMesh.new()
		mesh.radius = RADIUS
		mesh.height = RADIUS * 2.0
		mesh.radial_segments = 24
		mesh.rings = 12
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(1, 1, 1, 0.55 if ghost else 1.0)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if ghost else BaseMaterial3D.TRANSPARENCY_DISABLED
		mat.roughness = 0.35
		mat.emission_enabled = true
		mat.emission = Color.WHITE
		mat.emission_energy_multiplier = 0.25
		mesh.material = mat
		var body := MeshInstance3D.new()
		body.mesh = mesh
		_look = body
	add_child(_look)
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
		at.y = maxf(at.y, course.height_at(at.x, at.z) + RADIUS * size * 0.9)
	var moved := at - _at
	_at = at
	position = at
	_look.scale = Vector3.ONE * size
	var axis := Vector3.UP.cross(moved)
	if moved.length() < 3.0 and axis.length() > 0.0001:
		_look.basis = Basis(axis.normalized(), minf(axis.length() / (RADIUS * size), 0.9)) * _look.basis.orthonormalized() * Basis.from_scale(Vector3.ONE * size)
