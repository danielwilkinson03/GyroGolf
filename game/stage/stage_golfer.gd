class_name StageGolfer
extends Node3D
## Places the golfer at the ball and plays the swing in step with the player's own.
## The model's origin is the ground under the ball, facing -Z, right-handed. See docs/ARCHITECTURE.md.

const MODEL := "res://assets/golfer/golfer.glb"
const CLUBS := "res://assets/items/club_%s.glb"
const TOP := 1.0              ## seconds into every swing clip
const IMPACT := 1.25
const FINISH := 3.0
## Waits here, just before the ball, until the measured shot arrives.
const READY := 1.12

var _player: AnimationPlayer
var _hand: Node3D
var _stand_in: GolferStandIn
var _kind := "driver"
var _swing := -1.0            ## seconds into the swing clip; -1 = not swinging
var _until := 0.0
var _speed := 1.0


func _ready() -> void:
	if not ResourceLoader.exists(MODEL):
		_stand_in = GolferStandIn.new()
		add_child(_stand_in)
		return
	var model: Node = (load(MODEL) as PackedScene).instantiate()
	add_child(model)
	_player = model.find_children("*", "AnimationPlayer", true, false)[0]
	for clip in _player.get_animation_list():
		if clip == "idle" or clip.begins_with("address_"):
			_player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	var skeleton: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
	var hand := BoneAttachment3D.new()
	hand.bone_name = "club"
	skeleton.add_child(hand)
	_hand = hand


func address(course: CourseData, player: PlayerInfo, turn: TurnInfo) -> void:
	visible = true
	_kind = swing_kind(turn)
	_hold_club(turn.setup.club_id)
	_swing = -1.0
	place(course, turn.ball, turn.setup.aim_deg, player.left_handed)
	if _stand_in:
		_stand_in.tint(player.color)
	_play("address_" + _kind, 0.25)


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
			_swing = 0.0
			_until = TOP
			_speed = 1.0
		&"down":
			_swing = maxf(_swing, 0.6)
			_until = READY
			_speed = 1.6
		&"idle", &"arming", &"address", &"missed":
			_swing = -1.0
			_play("address_" + _kind, 0.3)


## The shot is known: carry on through the ball. Returns the seconds until impact.
func strike() -> float:
	if _swing < 0.0:
		_swing = 0.0
	elif _swing < TOP:
		_swing = TOP
	_until = FINISH
	_speed = 1.0
	return maxf(IMPACT - _swing, 0.0)


func react(happy: bool) -> void:
	_swing = -1.0
	_play("celebrate" if happy else "react_bad", 0.3)


static func swing_kind(turn: TurnInfo) -> String:
	if turn.putting:
		return "putt"
	if turn.setup.club_id in [&"DR", &"3W", &"5W"]:
		return "driver"
	if turn.distance_m < 35.0 and turn.lie != Surface.TEE:
		return "chip"
	return "iron"


func _process(delta: float) -> void:
	if _swing < 0.0:
		return
	_swing = minf(_swing + delta * _speed, _until)
	if _stand_in:
		_stand_in.pose(_kind, _swing)
		return
	var clip := "swing_" + _kind
	if _player.current_animation != clip:
		_player.play(clip)
		_player.pause()
	_player.seek(_swing, true)


func _play(clip: String, blend: float) -> void:
	if _stand_in:
		_stand_in.pose(_kind, 0.0)
	else:
		_player.play(clip, blend)


func _hold_club(id: StringName) -> void:
	if not _hand:
		return
	var file := "iron"
	match id:
		&"DR": file = "driver"
		&"3W", &"5W": file = "wood"
		&"4H": file = "hybrid"
		&"PW", &"GW", &"SW", &"LW": file = "wedge"
		&"PT": file = "putter"
	if _hand.has_meta(&"club") and _hand.get_meta(&"club") == file:
		return
	_hand.set_meta(&"club", file)
	for old in _hand.get_children():
		old.queue_free()
	if ResourceLoader.exists(CLUBS % file):
		_hand.add_child((load(CLUBS % file) as PackedScene).instantiate())
