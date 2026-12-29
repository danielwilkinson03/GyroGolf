class_name ReplayPlayer
extends Node3D
## Shows a planned replay on the course: its own golfer, ball and tracer, and the camera it is given.

signal moved(shot: ShotResult, t: float)   ## each step of the replay; null when it ends

var replay: ShotReplay
var plan: ReplayDirector.Plan
var clock := 0.0                    ## screen time since the replay began

var _show := ShotShow.new()
var _golfer := StageGolfer.new()
var _speaker := AudioStreamPlayer.new()
var _cues: Array[Dictionary] = []
var _next_cue := 0


func _init() -> void:
	add_child(_show)
	add_child(_golfer)
	add_child(_speaker)
	visible = false


func _ready() -> void:
	_golfer.visible = false
	_speaker.stream = AudioStreamPolyphonic.new()
	_speaker.bus = GameAudio.EFFECTS


## `cues`: the sounds, played as their time comes; see ReplaySound.
func begin(p_replay: ShotReplay, p_plan: ReplayDirector.Plan, cues: Array[Dictionary], camera: Camera3D) -> void:
	replay = p_replay
	plan = p_plan
	clock = 0.0
	_cues = cues
	_next_cue = 0
	_show.tee_up(replay.course, replay.turn, replay.player.color)
	_show.play(replay.shot)
	_golfer.address(replay.course, replay.player, replay.look, replay.turn, true)
	visible = true
	if not cues.is_empty():
		_speaker.play()
	advance(0.0, camera)


## A new round may bring other people, or the same ones in new clothes.
func forget_golfers() -> void:
	_golfer.cast([])


func end() -> void:
	visible = false
	_speaker.stop()
	_show.clear()
	moved.emit(null, 0.0)


func finished() -> bool:
	return clock > plan.length() - 0.001


## Moves on by `seconds` of screen time. `real_seconds` differs only while a video is being made.
func advance(seconds: float, camera: Camera3D, real_seconds := seconds) -> void:
	var before := plan.shot_time(clock)
	clock = minf(clock + seconds, plan.length())
	var t := plan.shot_time(clock)
	var view := ShotDirector.track_at(plan.tracks, t).at(t)
	camera.fov = view.fov
	camera.look_at_from_position(view.pos, view.pos + view.dir)
	_show.pace = (t - before) / real_seconds if real_seconds > 0.0 else 1.0
	_show.show_at(t, camera)
	_golfer.pose(t)
	moved.emit(replay.shot, t)
	# The camera that flies after the ball passes right by the golfer.
	_golfer.visible = camera.global_position.distance_to(_golfer.global_position + Vector3.UP) > 2.4
	while _next_cue < _cues.size() and _cues[_next_cue].at <= clock:
		var cue := _cues[_next_cue]
		_next_cue += 1
		var voices: AudioStreamPlaybackPolyphonic = _speaker.get_stream_playback()
		voices.play_stream(cue.stream, 0.0, cue.volume_db, cue.pitch)
