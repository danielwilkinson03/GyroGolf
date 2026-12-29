class_name ReplaySound
extends GameAudio
## The sounds of a replay. It plays the shot through the game's own sound rules without a speaker and
## writes down what they would have played, so a replay and its video sound like the live shot.
## Never added to the tree.

const FADE := 0.8              ## seconds

var _written: Array[Dictionary] = []
var _screen_t := 0.0


## What to play and when, in screen time: {at, stream, volume_db, pitch}. Safe on a worker thread.
static func cues(replay: ShotReplay, plan: ReplayDirector.Plan) -> Array[Dictionary]:
	var audio := ReplaySound.new()
	audio._turn = replay.turn
	audio._mode = &"range" # no talk: the commentator speaks of the live game only
	var swung := false
	var struck := false
	for i in plan.clock.size():
		var t := plan.clock[i]
		audio._screen_t = i * CameraTrack.STEP
		# The club starts down a quarter of a second before the ball.
		if not swung and t >= -0.25:
			swung = true
			audio._on_swing_state(&"down")
		if t < 0.0:
			continue
		if not struck:
			struck = true
			audio._strike(replay.turn.setup.club_id, replay.swing, replay.shot, replay.turn.setup.aim_deg)
			# Known in advance, so the applause comes as the ball stops.
			audio._outcome = replay.outcome
		audio.shot_time(t)
	var out := audio._written
	_discard(audio)
	return out


## The birds, wind and rain behind a video, as loops: {stream, volume_db}.
static func atmosphere(weather: WeatherState) -> Array[Dictionary]:
	var audio := ReplaySound.new()
	audio._weather = weather
	var levels := audio._atmosphere()
	_discard(audio)
	var out: Array[Dictionary] = []
	for layer: StringName in levels:
		if levels[layer] > 0.01:
			out.append({ stream = _load_sound("loop_" + layer), volume_db = linear_to_db(levels[layer] * 0.6) })
	return out


## The voices and music come with GameAudio, but only _ready() would make them its children.
static func _discard(audio: ReplaySound) -> void:
	for part: Node in [audio._booth._player, audio._booth, audio._music._player, audio._music, audio]:
		part.free()


## Everything mixed into one stereo track of `seconds`, at AudioServer.get_mix_rate(). Takes about a
## second, so run it on a worker thread.
static func mix(p_cues: Array[Dictionary], loops: Array[Dictionary], seconds: float) -> PackedVector2Array:
	var rate := AudioServer.get_mix_rate()
	var out := PackedVector2Array()
	out.resize(ceili(seconds * rate))
	for loop in loops:
		var stream: AudioStreamOggVorbis = loop.stream.duplicate()
		stream.loop = true
		_add(out, stream, 0, out.size(), db_to_linear(loop.volume_db), 1.0)
	var fade := mini(roundi(FADE * rate), out.size())
	for i in fade:
		out[i] *= float(i) / fade
	for cue in p_cues:
		var from := roundi(cue.at * rate)
		var length := ceili((cue.stream as AudioStream).get_length() / cue.pitch * rate)
		_add(out, cue.stream, from, mini(length, out.size() - from), db_to_linear(cue.volume_db), cue.pitch)
	for i in fade:
		out[out.size() - 1 - i] *= float(i) / fade
	return out


static func _add(out: PackedVector2Array, stream: AudioStream, from: int, count: int, volume: float, pitch: float) -> void:
	if count <= 0:
		return
	var playback := stream.instantiate_playback()
	playback.start()
	var sound := playback.mix_audio(pitch, count)
	for i in mini(sound.size(), count):
		out[from + i] += sound[i] * volume


func _play(sound: StringName, volume_db: float, detune := 0.02, _bus := EFFECTS, pitch := 1.0) -> void:
	if sound.begins_with("ui_"):
		return
	var take := _load_sound("%s_%d" % [sound, randi_range(1, TAKES[sound])])
	_written.append({ at = _screen_t, stream = take, volume_db = volume_db, pitch = pitch * randf_range(1.0 - detune, 1.0 + detune) })
