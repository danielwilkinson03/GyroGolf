class_name ReplayView
extends SubViewportContainer
## A window onto a SwingReplay. Drag to look around.

const FRONT := Vector2(90.0, 8.0)      ## degrees round and up: facing the player
const BEHIND := Vector2(0.0, 10.0)     ## looking at the target
const DEG_PER_UNIT := 0.3
const CENTRE := Vector3(-0.35, 1.15, 0.0)
const DISTANCE := 6.4

var replay := SwingReplay.new()
var angle := FRONT

var _viewport := SubViewport.new()
var _pivot := Node3D.new()
var _camera := Camera3D.new()


func _init() -> void:
	stretch = true
	custom_minimum_size = Vector2(300, 300)
	_viewport.own_world_3d = true
	_viewport.msaa_3d = Viewport.MSAA_4X
	add_child(_viewport)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Kit.INK.lerp(Kit.RAISED, 0.6)
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color("c9d8e6")
	world.environment.ambient_light_energy = 0.55
	# As on the course: filmic would burn white clothes out.
	world.environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	world.environment.tonemap_exposure = 1.18
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, 55, 0)
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 12.0
	_camera.fov = 28.0
	_camera.position.z = DISTANCE
	_pivot.add_child(_camera)
	for node: Node in [world, sun, replay, _pivot]:
		_viewport.add_child(node)
	look(FRONT)


func look(p_angle: Vector2) -> void:
	angle = p_angle
	var side := signf(replay.scale.x)
	_pivot.position = CENTRE * Vector3(side, 1, 1)
	_pivot.rotation_degrees = Vector3(-angle.y, angle.x * side, 0)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		look(Vector2(angle.x - event.relative.x * DEG_PER_UNIT * signf(replay.scale.x), clampf(angle.y + event.relative.y * DEG_PER_UNIT, 0.0, 85.0)))
		accept_event()
