class_name StageGolfer
extends Node3D
## Places the golfer at the ball and plays the swing in step with the player's own.
## The model's origin is the ground under the ball, facing -Z, right-handed. See docs/ARCHITECTURE.md.

const MODEL := preload("res://assets/golfer/golfer.glb")
const CLUBS := "res://assets/items/club_%s.glb"
const TOP := 1.0              ## seconds into every swing clip
const IMPACT := 1.25
const FINISH := 3.0
## Butt to sole, as the clips assume.
const LENGTHS := { driver = 1.14, iron = 0.94, chip = 0.9, putt = 0.86 }
## Waits here, just before the ball, until the measured shot arrives.
const READY := 1.12

var _model: Golfer
var _player: AnimationPlayer
var _hand := BoneAttachment3D.new()
var _club := ""
var _kind := "driver"
var _swinging := false
var _until := 0.0


func _ready() -> void:
	_model = MODEL.instantiate()
	add_child(_model)
	_player = _model.find_children("*", "AnimationPlayer", true, false)[0]
	for clip in _player.get_animation_list():
		if clip == "idle" or clip.begins_with("address_"):
			_player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	var skeleton: Skeleton3D = _model.find_children("*", "Skeleton3D", true, false)[0]
	_hand.bone_name = "club"
	skeleton.add_child(_hand)


## `look` is the player's place in the round. `cut` = the camera cuts too, so nothing needs easing.
func address(course: CourseData, player: PlayerInfo, look: int, turn: TurnInfo, cut: bool) -> void:
	visible = true
	_kind = swing_kind(turn)
	_model.wear(look, player.color)
	_hold_club(turn.setup.club_id)
	place(course, turn.ball, turn.setup.aim_deg, player.left_handed)
	_loop("address_" + _kind, 0.0 if cut else 0.25)
	if cut:
		_player.seek(0.0, true)


## Leans the model with the slope, so the feet and the club both meet the ground.
func place(course: CourseData, ball: Vector3, aim_deg: float, left_handed: bool) -> void:
	var ahead := Heading.to_dir(aim_deg)
	var right := ahead.cross(Vector3.UP)
	var here := course.ground(ball.x, ball.z)
	var feet := here - right * (-0.75 if left_handed else 0.75)
	var across := (here.y - course.height_at(feet.x, feet.z)) / 0.75 * (-1.0 if left_handed else 1.0)
	var toward := here + ahead * 0.4
	var back := here - ahead * 0.4
	var along := (course.height_at(back.x, back.z) - course.height_at(toward.x, toward.z)) / 0.8
	var side := (right + Vector3.UP * clampf(across, -0.4, 0.4)) * (-1.0 if left_handed else 1.0)
	transform = Transform3D(Basis(side, Vector3.UP, -ahead + Vector3.UP * clampf(along, -0.4, 0.4)), here)


func swing_state(state: StringName) -> void:
	match state:
		&"back":
			_start_swing()
			_until = TOP
		&"down":
			if not _swinging:
				_start_swing()
			if _player.current_animation_position < 0.6:
				_player.seek(0.6)
			_until = READY
			_player.speed_scale = 1.6
		&"idle", &"arming", &"address", &"missed":
			_loop("address_" + _kind, 0.3)


## The shot is known: carry on through the ball. Returns the seconds until impact.
func strike() -> float:
	if not _swinging:
		_start_swing()
	elif _player.current_animation_position < TOP:
		_player.seek(TOP)
	_until = FINISH
	_player.speed_scale = 1.0
	return maxf(IMPACT - _player.current_animation_position, 0.0)


func react(happy: bool) -> void:
	_loop("celebrate" if happy else "react_bad", 0.3)


static func swing_kind(turn: TurnInfo) -> String:
	if turn.putting:
		return "putt"
	if turn.setup.club_id in [&"DR", &"3W", &"5W"]:
		return "driver"
	if turn.distance_m < 35.0 and turn.lie != Surface.TEE:
		return "chip"
	return "iron"


func _process(_delta: float) -> void:
	if _swinging and _player.current_animation_position >= _until:
		_player.speed_scale = 0.0


## Eases in, because the golfer may be looking at the target when the backswing starts.
func _start_swing() -> void:
	_player.speed_scale = 1.0
	_player.play("swing_" + _kind, 0.15)
	_swinging = true


func _loop(clip: String, blend: float) -> void:
	_swinging = false
	_player.speed_scale = 1.0
	_player.play(clip, blend)


func _hold_club(id: StringName) -> void:
	var file := "iron"
	match id:
		&"DR": file = "driver"
		&"3W", &"5W": file = "wood"
		&"4H": file = "hybrid"
		&"PW", &"GW", &"SW", &"LW": file = "wedge"
		&"PT": file = "putter"
	if _club == file:
		return
	_club = file
	for old in _hand.get_children():
		old.queue_free()
	if ResourceLoader.exists(CLUBS % file):
		_hand.add_child((load(CLUBS % file) as PackedScene).instantiate())
	else:
		_hand.add_child(_plain_club(LENGTHS[_kind]))


## Shaft and head only, until the modelled clubs are in assets/items/.
static func _plain_club(length: float) -> Node3D:
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.62, 0.64, 0.67)
	steel.metallic = 0.8
	steel.roughness = 0.35
	var shaft := CylinderMesh.new()
	shaft.top_radius = 0.0045
	shaft.bottom_radius = 0.009
	shaft.height = length
	shaft.material = steel
	var head := BoxMesh.new()
	head.size = Vector3(0.08, 0.045, 0.03)
	head.material = steel
	var club := Node3D.new()
	for part: Array in [[shaft, Vector3(0, length * 0.5, 0)], [head, Vector3(0.03, length - 0.02, 0)]]:
		var node := MeshInstance3D.new()
		node.mesh = part[0]
		node.position = part[1]
		club.add_child(node)
	return club
