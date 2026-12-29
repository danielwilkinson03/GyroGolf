class_name ShotStage
extends Node3D
## The show on top of the course: cameras, balls, aim line, tracer, flyover, golfer.
## Everything it needs arrives as game events. ShotDirector decides the camera work.

signal flyover_finished
signal shot_finished                    ## the ball has stopped on screen
signal told(name: StringName, data: Dictionary)   ## `replay` and `video`, for this phone's screen
signal shot_time(t: float)              ## each frame while a shot plays, 0 = impact

const TEE_HEIGHT := 0.0599          ## centre of a ball sitting on the tee peg
const FAR := 2500.0

enum Mode { STILL, FLYOVER, ADDRESS, SHOT }

var course: CourseData
var camera := Camera3D.new()

var _mode := Mode.STILL
var _players := {}                      ## id -> PlayerInfo
var _turn: TurnInfo
var _guide := AimGuide.new()
var _golfer := StageGolfer.new()
var _ball: StageBall
var _others := {}                       ## id -> StageBall
var _other_spots := {}
var _tracer := Ribbon.new()
var _tee_peg: Node3D = preload("res://assets/items/tee_peg.glb").instantiate()

var _view := {}                         ## address view being eased towards
var _take: CameraTrack                  ## the flyover
var _t := 0.0

var _shot: ShotResult
var _practice := false
var _tracks: Array[CameraTrack] = []
var _planning := -1                     ## worker task id, -1 = none
var _track: CameraTrack
var _raised := 0.0                      ## ball height on its tee peg
var _next_hit := 0
var _struck := false
var _holed := false


func _ready() -> void:
	camera.near = 0.1
	camera.far = FAR
	add_child(camera)
	add_child(_guide)
	add_child(_golfer)
	add_child(_tracer)
	add_child(_tee_peg)
	_clear_hole()


func _exit_tree() -> void:
	_finish_planning()


func set_course(p_course: CourseData) -> void:
	stop()
	course = p_course


func handle_event(event_name: StringName, data: Dictionary) -> void:
	match event_name:
		&"round":
			_players.clear()
			for d: Dictionary in data.players:
				var p: PlayerInfo = PlayerInfo.new().from_dict(d)
				_players[p.id] = p
			_golfer.cast(_players.values())
		&"hole":
			if data.get("fly_over", true):
				_start_flyover(HoleData.new().from_dict(data.hole))
			else:
				stop()
				flyover_finished.emit.call_deferred()
		&"turn":
			_show_turn(TurnInfo.new().from_dict(data))
		&"swing_state":
			_on_swing_state(StringName(str(data.state)))
		&"practice", &"shot":
			_play_shot(ShotResult.new().from_dict(data.shot), event_name == &"practice", float(data.aim_deg))
		&"outcome":
			_react(data)


## Replays and videos, on this phone only: `replay` {shot, angle, slow}, `stop_replay`, `save_video`
## {shot, angle, slow}, `cancel_video`, `share_video`. Answers with `told`. STUB: group 4.
func replay_command(_name: StringName, _args: Dictionary) -> void:
	pass


## Drops whatever is playing without reporting it, when the round ends or moves on.
func stop() -> void:
	_finish_planning()
	_mode = Mode.STILL
	_shot = null
	_turn = null
	_clear_hole()


## Tap during a flyover or a flight.
func skip() -> void:
	if _mode == Mode.FLYOVER:
		_t = _take.end()
	elif _mode == Mode.SHOT and not _practice:
		_t = maxf(_t, _shot.duration())


func _process(delta: float) -> void:
	match _mode:
		Mode.FLYOVER:
			# The first frame of a round also includes loading everybody's golfer.
			_t += minf(delta, 0.1)
			_use(_take.at(_t))
			if _t >= _take.end():
				_mode = Mode.STILL
				flyover_finished.emit()
		Mode.ADDRESS:
			_ease_to_view(delta)
			_ball.place(course, camera, _turn.ball + Vector3.UP * _raised)
		Mode.SHOT:
			_advance_shot(delta)
	for id: String in _others:
		_others[id].place(course, camera, _other_spots[id])


func _clear_hole() -> void:
	_guide.hide_all()
	_golfer.visible = false
	_tee_peg.visible = false
	_tracer.mesh = null
	if _ball:
		_ball.queue_free()
		_ball = null
	_show_others({})


func _start_flyover(hole: HoleData) -> void:
	stop()
	_take = ShotDirector.flyover(course, hole)
	_t = 0.0
	_mode = Mode.FLYOVER
	_use(_take.at(0.0))


func _player(id: String) -> PlayerInfo:
	return _players.get(id, PlayerInfo.new())


func _show_turn(turn: TurnInfo) -> void:
	# The same shot again with a new aim, club or prediction?
	var same := _turn != null and _mode == Mode.ADDRESS and _turn.player_id == turn.player_id and _turn.stroke == turn.stroke and _turn.ball == turn.ball
	var player := _player(turn.player_id)
	var changed := not same or _turn.setup.club_id != turn.setup.club_id or _turn.setup.aim_deg != turn.setup.aim_deg
	_turn = turn
	if not same:
		_finish_planning()
		_shot = null
		_holed = false
		_tracer.mesh = null
		_new_ball(turn.player_id, false)
		_show_others(turn.balls)
	_mode = Mode.ADDRESS
	_raised = TEE_HEIGHT if turn.lie == Surface.TEE and turn.setup.club_id == &"DR" else 0.0
	_tee_peg.visible = _raised > 0.0
	_tee_peg.position = turn.ball
	_guide.show_turn(course, turn, player.difficulty == &"pro")
	if changed:
		_golfer.address(course, player, maxi(_players.keys().find(turn.player_id), 0), turn, not same)
		_set_view(not same)


func _set_view(cut: bool) -> void:
	var target := _turn.pin
	if not _turn.putting:
		target = _turn.ball + Heading.to_dir(_turn.setup.aim_deg) * _turn.distance_m
		target.y = _turn.pin.y
	_view = ShotDirector.address(course, _turn.ball, _turn.setup.aim_deg, target, _turn.putting, _player(_turn.player_id).left_handed)
	if cut:
		_use(_view)


func _new_ball(id: String, ghost: bool) -> void:
	if _ball:
		_ball.queue_free()
	_ball = StageBall.new(_player(id).color, "", ghost)
	add_child(_ball)


func _show_others(balls: Dictionary) -> void:
	for id: String in _others:
		_others[id].queue_free()
	_others.clear()
	_other_spots = balls
	for id: String in balls:
		var p := _player(id)
		_others[id] = StageBall.new(p.color, p.name)
		add_child(_others[id])


func _on_swing_state(state: StringName) -> void:
	if _mode == Mode.SHOT and _practice:
		_end_practice()
	if _mode == Mode.ADDRESS:
		_golfer.swing_state(state)


func _play_shot(shot: ShotResult, practice: bool, aim_deg: float) -> void:
	if not _turn or shot.points.is_empty():
		if not practice:
			shot_finished.emit.call_deferred()
		return
	_finish_planning()
	_shot = shot
	_practice = practice
	_t = -_golfer.strike()
	_next_hit = 0
	_struck = false
	_holed = shot.outcome == ShotResult.HOLED
	_mode = Mode.SHOT
	if practice:
		_new_ball(_turn.player_id, true)
	else:
		_guide.hide_all()
	_set_tracer(practice)
	_track = null
	_tracks = []
	if not practice:
		var view := { pos = camera.global_position, dir = -camera.global_basis.z, fov = camera.fov }
		var pin := _turn.pin
		var out := _tracks
		var on := course
		_planning = WorkerThreadPool.add_task(func() -> void: out.append_array(ShotDirector.plan(on, shot, view, aim_deg, pin)))


## Waits for the worker, which needs a few milliseconds and has the whole downswing to finish.
func _finish_planning() -> void:
	if _planning >= 0:
		WorkerThreadPool.wait_for_task_completion(_planning)
		_planning = -1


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
	var color := _player(_turn.player_id).color
	if color.get_luminance() > 0.85:
		color = Color(1.0, 0.36, 0.12)
	_tracer.set_param(&"color", Color(color, 0.35 if ghost else 0.9))
	_tracer.set_param(&"screen_width", 0.004 if ghost else 0.009)
	_tracer.set_param(&"near_fade", 14.0)
	_tracer.set_param(&"toward_camera", 0.002)
	_tracer.set_param(&"head", 0.0)
	_tracer.set_param(&"fade", 0.0)


func _advance_shot(delta: float) -> void:
	_t += delta
	if _t < 0.0:
		_ball.place(course, camera, _turn.ball + Vector3.UP * _raised)
		return
	if not _struck:
		_struck = true
		_finish_planning()
		_strike_effect()
	if not _practice:
		var track := ShotDirector.track_at(_tracks, _t)
		if track != _track:
			_track = track
			# The golfer would block the view of cameras near the ball's old spot only on long shots.
			_golfer.visible = track == _tracks[0] or _shot.total_m < 60.0
		_use(track.at(_t))
	shot_time.emit(_t)
	var over := _t - _shot.duration()
	var at := _shot.position_at(_t) + Vector3.UP * _raised * clampf(1.0 - _t * 8.0, 0.0, 1.0)
	var holed := _shot.outcome == ShotResult.HOLED and over >= 0.0
	if holed:
		at.y -= minf(over * 0.6, 0.1)
	_ball.place(course, camera, at, holed)
	_ball.visible = over < 0.17 if holed else not (_shot.outcome == ShotResult.WATER and over > 0.0)
	_tracer.set_param(&"head", _t)
	# The tracer lingers, then fades once the ball is down.
	_tracer.set_param(&"fade", clampf((_t - _shot.landing_t - 0.5) / 1.0, 0.0, 1.0))
	while _next_hit < _shot.hit_times.size() and _shot.hit_times[_next_hit] <= _t:
		_hit_effect(_shot.hit_kinds[_next_hit], _shot.position_at(_shot.hit_times[_next_hit]))
		_next_hit += 1
	if over >= (0.6 if _practice else ShotDirector.HOLD):
		if _practice:
			_end_practice()
		else:
			_mode = Mode.STILL
			_shot = null
			shot_finished.emit()


func _end_practice() -> void:
	_tracer.mesh = null
	_shot = null
	_new_ball(_turn.player_id, false)
	_mode = Mode.ADDRESS
	_tee_peg.visible = _raised > 0.0
	_golfer.swing_state(&"idle")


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
	add_child(b)
	b.emitting = true


## Cuts to the golfer after something worth reacting to; otherwise the picture holds.
func _react(data: Dictionary) -> void:
	# After a drop or a pick-up there was no shot to react to.
	if not _turn or _mode != Mode.STILL:
		return
	var good: bool = _holed and int(data.strokes) <= _turn.par
	var bad: bool = int(data.penalty) > 0 or (_holed and int(data.strokes) > _turn.par + 1)
	if not good and not bad:
		return
	_mode = Mode.STILL
	_golfer.visible = true
	_golfer.react(good)
	_use(ShotDirector.reaction(course, _turn.ball, _turn.setup.aim_deg, _player(_turn.player_id).left_handed))


func _ease_to_view(delta: float) -> void:
	var f := 1.0 - exp(-9.0 * delta)
	var dir := (-camera.global_basis.z).slerp(_view.dir, f)
	_use({ pos = camera.global_position.lerp(_view.pos, f), dir = dir, fov = lerpf(camera.fov, _view.fov, f) })


func _use(view: Dictionary) -> void:
	camera.fov = view.fov
	camera.look_at_from_position(view.pos, view.pos + view.dir)
