class_name ShotStage
extends Node3D
## The show on top of the course: cameras, balls, aim line, tracer, flyover, golfer.
## Everything it needs arrives as game events. ShotDirector decides the camera work.

signal flyover_finished
signal shot_finished                    ## the ball has stopped on screen
signal told(name: StringName, data: Dictionary)   ## `replay` and `video`, for this phone's screen
signal replay_moved(shot: ShotResult, t: float)   ## the same for a shot shown again; null when it ends
signal shot_time(t: float)              ## each frame while a shot plays, 0 = impact

const FAR := 2500.0
const MOST_REPLAYS := 60

enum Mode { STILL, FLYOVER, ADDRESS, SHOT }

var course: CourseData
var camera := StageCamera.new()

var _mode := Mode.STILL
var _players := {}                      ## id -> PlayerInfo
var _turn: TurnInfo
var _guide := AimGuide.new()
var _golfer := StageGolfer.new()
var _show := ShotShow.new()
var _others := {}                       ## id -> StageBall
var _other_spots := {}
var _live := Node3D.new()               ## everything but the camera and a replay

var _view := {}                         ## address view being eased towards
var _take: CameraTrack                  ## the flyover
var _t := 0.0

var _shot: ShotResult
var _practice := false
var _tracks: Array[CameraTrack] = []
var _planning := -1                     ## worker task id, -1 = none
var _track: CameraTrack
var _struck := false
var _holed := false

var _replays: Array[ShotReplay] = []    ## the shots of this hole, oldest first
var _weather := WeatherState.new()
var _course_name := ""
var _replay := ReplayPlayer.new()
var _video := ReplayVideo.new()
var _replaying := 0                     ## goes up with each replay; a plan that comes too late is dropped
var _planning_replay := false
var _filming := false                   ## a video is being prepared or made
var _before_replay := {}                ## the view to go back to
var _work := BackgroundWork.new()


func _ready() -> void:
	camera.near = 0.1
	camera.far = FAR
	add_child(camera)
	add_child(_live)
	add_child(_replay)
	_replay.moved.connect(replay_moved.emit)
	add_child(_work)
	add_child(_video)
	_video.progress.connect(func(f: float) -> void: told.emit(&"video", { fraction = f, done = false }))
	_video.finished.connect(func(error: String) -> void:
		_filming = false
		told.emit(&"video", { fraction = 1.0, done = true, ok = error == "", error = error }))
	for node: Node in [_guide, _golfer, _show]:
		_live.add_child(node)
	_clear_hole()


## Again each time the picture moves between the phone and the TV.
func _enter_tree() -> void:
	get_viewport().size_changed.connect(_reframe)
	_reframe.call_deferred()


func _exit_tree() -> void:
	get_viewport().size_changed.disconnect(_reframe)
	_finish_planning()


func _reframe() -> void:
	if _mode == Mode.ADDRESS:
		_set_view(true)


func set_course(p_course: CourseData) -> void:
	stop()
	course = p_course


func handle_event(event_name: StringName, data: Dictionary) -> void:
	# The live game goes first. Only aiming, which many small events report, can wait for a replay.
	if event_name not in [&"turn", &"scorecard", &"round_over"] and not (event_name == &"swing_state" and str(data.state) == "idle"):
		stop_replay()
	match event_name:
		&"round":
			_weather.from_dict(data.get("weather", {}))
			_course_name = data.get("course_name", "")
			_players.clear()
			for d: Dictionary in data.players:
				var p: PlayerInfo = PlayerInfo.new().from_dict(d)
				_players[p.id] = p
			_golfer.cast(_players.values())
			_replay.forget_golfers()
		&"hole":
			_replays.clear()
			_weather.from_dict(data.get("weather", {}))
			if data.get("fly_over", true):
				_start_flyover(HoleData.new().from_dict(data.hole))
			else:
				stop()
				flyover_finished.emit.call_deferred()
			_tell_replay()
		&"turn":
			_show_turn(TurnInfo.new().from_dict(data))
		&"swing_state":
			_on_swing_state(StringName(str(data.state)))
		&"practice", &"shot":
			var shot: ShotResult = ShotResult.new().from_dict(data.shot)
			if event_name == &"shot":
				_keep(shot, data)
			_play_shot(shot, event_name == &"practice", float(data.aim_deg))
		&"outcome":
			if _replays and data.player_id == _replays[-1].turn.player_id:
				if data.get("mulligan", false):
					_replays.pop_back() # taken back, so it can't be the shot of the hole
					_tell_replay()
				else:
					_replays[-1].outcome = data
			_react(data)


## Whether the camera, the ball or a replay is on the move.
func moving() -> bool:
	return _mode in [Mode.FLYOVER, Mode.SHOT] or replaying() or _filming


## Drops whatever is playing without reporting it, when the round ends or moves on.
func stop() -> void:
	stop_replay()
	_finish_planning()
	_mode = Mode.STILL
	_shot = null
	_turn = null
	_clear_hole()


## Tap during a flyover or a flight.
func skip() -> void:
	if replaying():
		stop_replay()
	elif _mode == Mode.FLYOVER:
		_t = _take.end()
	elif _mode == Mode.SHOT and not _practice:
		_t = maxf(_t, _shot.duration())


## The last shot played on this hole, or null.
func last_shot() -> ShotReplay:
	return _replays[-1] if _replays else null


## The best shot of this hole by any player, or null if nothing was worth seeing again.
func best_shot() -> ShotReplay:
	return ShotReplay.best_of(_replays)


## Is a replay on the screen? It holds its last picture until it is stopped.
func replaying() -> bool:
	return _replay.visible


## Replays and videos, on this phone only: `replay` {shot: last or best, angle, slow, units},
## `stop_replay`, `save_video` (as `replay`), `cancel_video`, `share_video`. Answers with `told`.
func replay_command(command: StringName, args: Dictionary) -> void:
	match command:
		&"replay":
			_start_replay(args)
		&"save_video":
			_start_replay(args, true)
		&"stop_replay":
			stop_replay()
		&"cancel_video":
			_cancel_video()
		&"share_video":
			Platform.share_file(ReplayVideo.PATH)


func _start_replay(args: Dictionary, as_video := false) -> void:
	var replay := best_shot() if args.get("shot") == &"best" else last_shot()
	if not replay or _mode not in [Mode.STILL, Mode.ADDRESS]:
		_tell_replay({ interrupted = true })
		return
	_cancel_video()
	_replaying += 1
	var mine := _replaying
	var angle := StringName(str(args.get("angle", ReplayDirector.HIGHLIGHT)))
	var slow: bool = args.get("slow", false) == true
	var made := {}
	var aspect := 16.0 / 9.0 if as_video else camera.aspect()
	_filming = as_video
	_planning_replay = true
	await _work.run(func() -> void:
		made.plan = ReplayDirector.plan(replay, angle, slow, aspect)
		made.cues = ReplaySound.cues(replay, made.plan)
		if as_video:
			made.sound = ReplaySound.mix(made.cues, ReplaySound.atmosphere(replay.weather), made.plan.length()))
	if mine != _replaying:
		return
	_planning_replay = false
	if not replaying():
		_before_replay = camera.now()
	_live.visible = false
	var silent: Array[Dictionary] = []
	_replay.begin(replay, made.plan, silent if as_video else made.cues, camera)
	var caption := replay.caption(StringName(str(args.get("units", "yards"))))
	if as_video:
		_video.begin(_replay, camera, caption, made.sound)
	else:
		_tell_replay({ playing = true, angle = angle, slow = slow, angles = ReplayDirector.angles(replay.shot), caption = caption, rests_at = made.plan.screen_time(replay.shot.duration()) })


func _cancel_video() -> void:
	if not _filming:
		return
	_filming = false
	_replaying += 1
	_video.cancel()
	told.emit(&"video", { fraction = 0.0, done = true, ok = false, error = "The video was not saved." })


## Back to the live picture.
func stop_replay() -> void:
	_replaying += 1
	_cancel_video()
	if not replaying() and not _planning_replay:
		return
	_planning_replay = false
	if replaying():
		_replay.end()
		_live.visible = true
		_use(_view if _mode == Mode.ADDRESS else _before_replay)
	_tell_replay({ interrupted = true })


## `playing`, and `rests_at`, the seconds until the ball is still; `interrupted`: the live picture is back; `last` and `best`: which shots there are to show.
func _tell_replay(data := {}) -> void:
	data.merge({ playing = false, interrupted = false, last = last_shot() != null, best = best_shot() != null })
	told.emit(&"replay", data)


func _process(delta: float) -> void:
	if _video.running():
		_video.film(delta)
		return
	if replaying():
		if not _replay.finished():
			_replay.advance(delta, camera)
			if _replay.finished():
				_tell_replay()
		return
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
			_show.show_at(-1.0, camera)
		Mode.SHOT:
			_advance_shot(delta)
	for id: String in _others:
		_others[id].place(course, camera, _other_spots[id])


func _clear_hole() -> void:
	_guide.hide_all()
	_golfer.visible = false
	_show.clear()
	_show_others({})


func _start_flyover(hole: HoleData) -> void:
	stop()
	_take = ShotDirector.flyover(course, hole)
	_t = 0.0
	_mode = Mode.FLYOVER
	_use(_take.at(0.0))


func _player(id: String) -> PlayerInfo:
	return _players.get(id, PlayerInfo.new())


## The player's place in the round.
func _look(id: String) -> int:
	return maxi(_players.keys().find(id), 0)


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
		_show.tee_up(course, turn, player.color)
		_show_others(turn.balls)
	_mode = Mode.ADDRESS
	_show.change_setup(turn)
	_guide.show_turn(course, turn, player.difficulty == &"pro")
	if changed:
		_golfer.address(course, player, _look(turn.player_id), turn, not same)
		_set_view(not same)


func _set_view(cut: bool) -> void:
	_view = ShotDirector.turn_view(course, _turn, _player(_turn.player_id).left_handed, camera.aspect())
	# A replay has the camera; it hands it back to this view when it ends.
	if cut and not replaying():
		_use(_view)


func _show_others(balls: Dictionary) -> void:
	for id: String in _others:
		_others[id].queue_free()
	_others.clear()
	_other_spots = balls
	for id: String in balls:
		var p := _player(id)
		_others[id] = StageBall.new(p.color, p.name)
		_live.add_child(_others[id])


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
	_struck = false
	_holed = shot.outcome == ShotResult.HOLED
	_mode = Mode.SHOT
	if not practice:
		_guide.hide_all()
	_show.play(shot, practice)
	_track = null
	_tracks = []
	if not practice:
		var view := camera.now()
		var pin := _turn.pin
		var out := _tracks
		var on := course
		_planning = WorkerThreadPool.add_task(func() -> void: out.append_array(ShotDirector.plan(on, shot, view, aim_deg, pin)))


func _keep(shot: ShotResult, data: Dictionary) -> void:
	if not _turn or shot.points.is_empty():
		return
	var r := ShotReplay.new()
	r.course = course
	r.course_name = _course_name
	r.weather = _weather
	r.turn = TurnInfo.new().from_dict(_turn.to_dict())
	r.turn.setup.aim_deg = float(data.aim_deg)
	r.player = _player(_turn.player_id)
	r.look = _look(_turn.player_id)
	r.shot = shot
	r.swing = SwingResult.new().from_dict(data.swing)
	r.value = ShotValue.of(r.turn, shot)
	_replays.append(r)
	# The driving range goes on for as long as the player likes.
	if _replays.size() > MOST_REPLAYS:
		_replays.pop_front()
	_tell_replay()


## Waits for the worker, which needs a few milliseconds and has the whole downswing to finish.
func _finish_planning() -> void:
	if _planning >= 0:
		WorkerThreadPool.wait_for_task_completion(_planning)
		_planning = -1


func _advance_shot(delta: float) -> void:
	_t += delta
	if _t < 0.0:
		_show.show_at(_t, camera)
		return
	if not _struck:
		_struck = true
		_finish_planning()
	if not _practice:
		var track := ShotDirector.track_at(_tracks, _t)
		if track != _track:
			_track = track
			# The golfer would block the view of cameras near the ball's old spot only on long shots.
			_golfer.visible = track == _tracks[0] or _shot.total_m < 60.0
		_use(track.at(_t))
	shot_time.emit(_t)
	_show.show_at(_t, camera)
	var over := _t - _shot.duration()
	if over >= (0.6 if _practice else ShotDirector.HOLD):
		if _practice:
			_end_practice()
		else:
			_mode = Mode.STILL
			_shot = null
			shot_finished.emit()


func _end_practice() -> void:
	_shot = null
	_show.tee_up(course, _turn, _player(_turn.player_id).color)
	_mode = Mode.ADDRESS
	_golfer.swing_state(&"idle")
	# The picture may have turned since.
	_set_view(false)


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
	_use({ pos = camera.global_position.lerp(_view.pos, f), dir = dir, fov = lerpf(camera.view_fov, _view.fov, f) })


func _use(view: Dictionary) -> void:
	camera.show_view(view)
