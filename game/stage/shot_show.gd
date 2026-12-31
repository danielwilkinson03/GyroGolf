class_name ShotShow
extends Node3D
## One shot as it looks from outside: the ball, its tee peg, the tracer and the sprays. Everything
## follows from the time since impact, so a live shot and a slow-motion replay draw the same thing.

const TEE_HEIGHT := 0.0599          ## centre of a ball sitting on the tee peg

## How fast time runs on screen; 1 = live. The sprays follow it.
var pace := 1.0:
	set(value):
		pace = value
		for child in get_children():
			if child is GroundBurst:
				child.speed_scale = pace

var _course: CourseData
var _turn: TurnInfo
var _color := Color.WHITE
var _ball: StageBall
var _raised := 0.0                  ## ball height on its tee peg
var _shot: ShotResult
var _next_hit := 0
var _struck := false
var _tracer := Ribbon.new()
var _tee_peg: Node3D = preload("res://assets/items/tee_peg.glb").instantiate()


func _init() -> void:
	add_child(_tracer)
	add_child(_tee_peg)
	clear()


func clear() -> void:
	_shot = null
	_tracer.mesh = null
	_tee_peg.visible = false
	if _ball:
		_ball.queue_free()
		_ball = null


## A ball waiting to be hit.
func tee_up(course: CourseData, turn: TurnInfo, color: Color) -> void:
	_course = course
	_color = color
	_shot = null
	_tracer.mesh = null
	_new_ball(false)
	change_setup(turn)


## The same ball with another club or aim.
func change_setup(turn: TurnInfo) -> void:
	_turn = turn
	_raised = TEE_HEIGHT if turn.lie == Surface.TEE and turn.setup.club_id == &"DR" else 0.0
	_tee_peg.visible = _raised > 0.0
	_tee_peg.position = turn.ball


## `ghost`: the see-through ball of a practice swing.
func play(shot: ShotResult, ghost := false) -> void:
	_shot = shot
	_next_hit = 0
	_struck = false
	if ghost:
		_new_ball(true)
	_set_tracer(ghost)


## Seconds since impact; the ball waits where it was until 0.
func show_at(t: float, camera: Camera3D) -> void:
	if not _ball:
		return
	if not _shot or t < 0.0:
		_ball.place(_course, camera, _turn.ball + Vector3.UP * _raised)
		return
	if not _struck:
		_struck = true
		_strike_effect()
	var over := t - _shot.duration()
	var at := _shot.position_at(t) + Vector3.UP * _raised * clampf(1.0 - t * 8.0, 0.0, 1.0)
	var holed := _shot.outcome == ShotResult.HOLED and over >= 0.0
	if holed:
		at.y -= minf(over * 0.6, 0.1)
	_ball.place(_course, camera, at, holed)
	_ball.visible = over < 0.17 if holed else not (_shot.outcome == ShotResult.WATER and over > 0.0)
	_tracer.set_param(&"head", t)
	# The tracer lingers, then fades once the ball is down.
	_tracer.set_param(&"fade", clampf((t - _shot.landing_t - 0.5) / 1.0, 0.0, 1.0))
	while _next_hit < _shot.hit_times.size() and _shot.hit_times[_next_hit] <= t:
		_hit_effect(_shot.hit_kinds[_next_hit], _shot.position_at(_shot.hit_times[_next_hit]))
		_next_hit += 1


func _new_ball(ghost: bool) -> void:
	if _ball:
		_ball.queue_free()
	_ball = StageBall.new(_color, "", ghost)
	add_child(_ball)


func _set_tracer(ghost: bool) -> void:
	_tracer.mesh = null
	if _shot.launch.launch_deg < 1.0:
		return
	var points := PackedVector3Array()
	var times := PackedFloat32Array()
	var t := 0.0
	while t < _shot.landing_t:
		points.append(_shot.position_at(t))
		times.append(t)
		t += 0.05
	points.append(_shot.landing)
	times.append(_shot.landing_t)
	_tracer.set_path(points, times)
	var color := _color
	if color.get_luminance() > 0.85:
		color = Color(1.0, 0.36, 0.12)
	_tracer.set_param(&"color", Color(color, 0.35 if ghost else 0.9))
	_tracer.set_param(&"screen_width", 0.004 if ghost else 0.009)
	_tracer.set_param(&"near_fade", 14.0)
	_tracer.set_param(&"toward_camera", 0.002)
	_tracer.set_param(&"head", 0.0)
	_tracer.set_param(&"fade", 0.0)


func _strike_effect() -> void:
	_tee_peg.visible = false
	if _turn.putting or _turn.lie == Surface.GREEN:
		return
	if _turn.lie == Surface.BUNKER:
		_burst("sand", _turn.ball, 1.0)
	elif _turn.lie != Surface.TEE:
		_burst("turf", _turn.ball, 1.0)


func _hit_effect(kind: String, at: Vector3) -> void:
	match kind:
		"sand", "splash":
			_burst(kind, at, 0.8)
		"bounce":
			if _next_hit == 0 and _shot.carry_m > 40.0:
				_burst("turf", at, 0.7)


func _burst(kind: String, at: Vector3, strength: float) -> void:
	var b := GroundBurst.make(kind, strength)
	b.position = at
	b.speed_scale = pace
	add_child(b)
	b.emitting = true
