class_name GolferPreview
extends SubViewportContainer
## A golfer to look at while designing one. Drag sideways to turn them round.

const TURN_PER_UNIT := 0.008
const SECONDS := 0.45                 ## to move the camera
## How far away the camera is and how much it looks down, for the whole golfer and for the head. The
## golfer looks down at the ball, so the head is seen from a little below.
const VIEWS := { false: [4.1, 0.06], true: [1.5, -0.32] }
const MIDDLE := Vector3(0.0, 0.93, 0.0)

var _view := SubViewport.new()
var _table := Node3D.new()            ## turns with the golfer on it
var _camera := Camera3D.new()
var _golfer: Golfer
var _body: StringName = &""
var _left := false
var _close := false
var _nearness := 0.0
var _tween: Tween


func _init() -> void:
	stretch = true
	mouse_filter = MOUSE_FILTER_STOP
	_view.own_world_3d = true
	_view.transparent_bg = true
	_view.msaa_3d = Viewport.MSAA_4X
	add_child(_view)
	_view.add_child(_table)
	_table.rotation.y = 0.35
	_camera.fov = 28.0
	_view.add_child(_camera)
	_aim(0.0)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38.0, 35.0, 0.0)
	sun.light_energy = 1.35
	sun.light_color = Color(1.0, 0.96, 0.9)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 8.0
	_view.add_child(sun)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color(0.72, 0.8, 0.92)
	world.environment.ambient_light_energy = 0.75
	# As on the course: filmic would burn white clothes out.
	world.environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	world.environment.tonemap_exposure = 1.18
	_view.add_child(world)


func show_golfer(look: GolferLook, ball: Color, left_handed: bool) -> void:
	if not _golfer or _body != look.body or _left != left_handed:
		if _golfer:
			_golfer.free()
		_body = look.body
		_left = left_handed
		_golfer = Golfer.create(look.body)
		_table.add_child(_golfer)
		_golfer.scale.x = -1.0 if left_handed else 1.0
		# The model faces the ball, +X: turn it to face the camera, standing on the table's middle.
		_golfer.rotation.y = PI / 2.0 if left_handed else -PI / 2.0
		_golfer.position = Vector3(-0.12, 0.0, 0.95)
		var player: AnimationPlayer = _golfer.find_children("*", "AnimationPlayer", true, false)[0]
		player.get_animation("idle").loop_mode = Animation.LOOP_LINEAR
		player.play("idle")
		var hand := BoneAttachment3D.new()
		hand.bone_name = "club"
		_golfer.find_children("*", "Skeleton3D", true, false)[0].add_child(hand)
		hand.add_child((load("res://assets/items/club_iron.glb") as PackedScene).instantiate())
	_golfer.put_on(look, ball)


## Moves in to the head, or back out to show everything.
func look_closer(close: bool) -> void:
	if close == _close:
		return
	_close = close
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_method(func(t: float) -> void:
		_nearness = t
		_aim(t), _nearness, 1.0 if close else 0.0, SECONDS).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)


## t: 0 = the whole golfer, 1 = the head.
func _aim(t: float) -> void:
	var at := MIDDLE
	if t > 0.0:
		var skeleton: Skeleton3D = _golfer.find_children("*", "Skeleton3D", true, false)[0]
		at = at.lerp(skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("head")).origin + Vector3(0.0, 0.02, 0.0), t)
	var away := lerpf(VIEWS[false][0], VIEWS[true][0], t)
	_camera.position = at + Vector3(0.0, away * lerpf(VIEWS[false][1], VIEWS[true][1], t), away)
	_camera.basis = Basis.looking_at(at - _camera.position)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_table.rotation.y += event.relative.x * TURN_PER_UNIT
		_aim(_nearness)
