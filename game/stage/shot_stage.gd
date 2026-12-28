class_name ShotStage
extends Node3D
## The show on top of the course: cameras, balls, aim line, tracer, flyover, golfer.
## STUB, owned by the camera piece. Everything it needs arrives as game events.

signal flyover_finished
signal shot_finished                    ## the ball has stopped on screen
signal shot_time(t: float)              ## each frame while a shot plays

var course: CourseData
var camera := Camera3D.new()

var _ball := MeshInstance3D.new()
var _shot: ShotResult
var _t := 0.0


func _ready() -> void:
	camera.far = 2500.0
	add_child(camera)
	var mesh := SphereMesh.new()
	mesh.radius = 0.12
	mesh.height = 0.24
	_ball.mesh = mesh
	add_child(_ball)


func set_course(p_course: CourseData) -> void:
	course = p_course


func handle_event(name: StringName, data: Dictionary) -> void:
	if name in [&"round", &"hole", &"turn"]:
		stop()
	match name:
		&"hole":
			flyover_finished.emit.call_deferred()
		&"turn":
			var turn: TurnInfo = TurnInfo.new().from_dict(data)
			_ball.position = turn.ball + Vector3.UP * 0.12
			_look(turn.ball, Heading.to_dir(turn.setup.aim_deg))
		&"shot":
			_shot = ShotResult.new().from_dict(data.shot)
			_t = 0.0


## Drops a shot in progress without reporting it, when the round ends or moves on.
func stop() -> void:
	_shot = null


## Tap during a flyover or a flight.
func skip() -> void:
	if _shot:
		_t = _shot.duration()


func _process(delta: float) -> void:
	if not _shot:
		return
	_t += delta
	shot_time.emit(_t)
	_ball.position = _shot.position_at(_t) + Vector3.UP * 0.12
	var dir := _shot.end - _shot.points[0]
	dir.y = 0.0
	_look(_ball.position, dir.normalized() if dir.length() > 0.1 else Vector3.FORWARD)
	if _t >= _shot.duration():
		_shot = null
		shot_finished.emit()


func _look(at: Vector3, dir: Vector3) -> void:
	var pos := at - dir * 6.0
	pos.y = maxf(at.y, course.height_at(pos.x, pos.z)) + 2.2
	camera.look_at_from_position(pos, at + dir * 20.0 + Vector3.UP)
