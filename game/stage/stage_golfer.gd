class_name StageGolfer
extends Node3D
## Places the golfer at the ball and plays the swing in step with the player's own.
## The model's origin is the ground under the ball, facing -Z, right-handed. See docs/ARCHITECTURE.md.

const CLUBS := "res://assets/items/club_%s.glb"
const TOP := 1.0              ## seconds into every swing clip
const IMPACT := 1.25
const FINISH := 3.0
## Butt to sole in metres: what each swing clip assumes, and what each club model measures.
const CLIP_LENGTHS := { driver = 1.14, iron = 0.94, chip = 0.9, putt = 0.86 }
const LENGTHS := { driver = 1.14, wood = 1.14, hybrid = 0.94, iron = 0.94, wedge = 0.9, putter = 0.86 }
## Waits here, just before the ball, until the measured shot arrives.
const READY := 1.12

## player id -> a Golfer already dressed, so passing the turn on never waits for pictures to load.
var _golfers := {}
var _model: Golfer
var _player: AnimationPlayer
var _hand: BoneAttachment3D
var _held: Node3D
var _club := ""
var _kind := "driver"
var _swinging := false
var _until := 0.0


## Everybody in the round, in playing order. Call it while the course is loading.
func cast(players: Array) -> void:
	for golfer: Golfer in _golfers.values():
		golfer.queue_free()
	_golfers.clear()
	_model = null
	_swinging = false
	for i in players.size():
		_add(players[i], i)


## `order`: the player's place in the round.
func _add(player: PlayerInfo, order: int) -> void:
	var golfer := Golfer.create(Golfer.look_of(player, order).body)
	add_child(golfer)
	golfer.dress(player, order)
	_animations(golfer).active = false
	golfer.hide()
	_golfers[player.id] = golfer


func _bring_on(golfer: Golfer) -> void:
	if golfer == _model:
		return
	if _model:
		_model.hide()
		_player.active = false
		_hand.queue_free()
	_model = golfer
	_model.show()
	_player = _animations(golfer)
	_player.active = true
	for clip in _player.get_animation_list():
		if clip == "idle" or clip.begins_with("address_"):
			_player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	_hand = BoneAttachment3D.new()
	_hand.bone_name = "club"
	golfer.find_children("*", "Skeleton3D", true, false)[0].add_child(_hand)
	_held = null
	_club = ""


static func _animations(golfer: Golfer) -> AnimationPlayer:
	return golfer.find_children("*", "AnimationPlayer", true, false)[0]


## `order`: the player's place in the round. `cut` = the camera cuts too, so nothing needs easing.
func address(course: CourseData, player: PlayerInfo, order: int, turn: TurnInfo, cut: bool) -> void:
	visible = true
	_kind = swing_kind(turn)
	if not _golfers.has(player.id):
		_add(player, order)
	_bring_on(_golfers[player.id])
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
	if not _model:
		return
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
	if not _model:
		return IMPACT
	if not _swinging:
		_start_swing()
	elif _player.current_animation_position < TOP:
		_player.seek(TOP)
	_until = FINISH
	_player.speed_scale = 1.0
	return maxf(IMPACT - _player.current_animation_position, 0.0)


## The swing at `t` seconds from impact, for a replay at any speed.
func pose(t: float) -> void:
	if _player.current_animation != "swing_" + _kind:
		_loop("swing_" + _kind, 0.0)
	_player.speed_scale = 0.0
	_player.seek(clampf(IMPACT + t, 0.0, FINISH - 0.01), true)


func react(happy: bool) -> void:
	if not _model:
		return
	_loop("celebrate" if happy else "react_bad", 0.3)


static func swing_kind(turn: TurnInfo) -> String:
	if turn.putting:
		return "putt"
	if Clubs.family(turn.setup.club_id) in [&"driver", &"wood"]:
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
	var file := String(Clubs.family(id))
	if _club != file:
		_club = file
		if _held:
			_held.queue_free()
		_held = (load(CLUBS % file) as PackedScene).instantiate()
		_hand.add_child(_held)
	# The clip decides where the ground is, so a shorter club is gripped a little lower.
	_held.position.y = CLIP_LENGTHS[_kind] - LENGTHS[file]
