class_name GameAudio
extends Node
## Sound effects and course atmosphere, driven only by game events. The sound files are real
## recordings, cut and levelled by source/make_sounds.py; how loud each one plays is decided here.
## It also tells the caddie, the commentator and the music what is going on.

signal played(sound: StringName)

const FOLDER := "res://audio/sounds/"
## Sound -> how many takes of it there are.
const TAKES: Dictionary[StringName, int] = {
	&"strike_driver": 3, &"strike_wood": 3, &"strike_iron": 3, &"strike_wedge": 3, &"strike_putter": 3, &"strike_mishit": 2,
	&"lie_turf": 3, &"lie_rough": 3, &"lie_sand": 3, &"lie_path": 2, &"whoosh": 4,
	&"land_turf": 3, &"land_sand": 3, &"land_water": 4, &"land_tree": 2, &"cup": 3, &"flag": 1,
	&"clap_small": 2, &"clap_big": 2, &"bird": 5, &"thunder": 3,
	&"ui_tap": 1, &"ui_tick": 1, &"ui_club": 1, &"ui_turn": 1, &"ui_ready": 1, &"ui_address": 1, &"ui_missed": 1, &"ui_penalty": 1,
	&"ui_notice": 1, &"ui_done": 1, &"ui_hole": 1, &"ui_scorecard": 1, &"ui_round_over": 1,
}
const LOOPS: Array[StringName] = [&"breeze", &"gale", &"rain", &"downpour", &"crickets", &"birds"]
const HIT_SOUNDS := { "bounce": &"land_turf", "sand": &"land_sand", "tree": &"land_tree", "splash": &"land_water", "cup": &"cup", "flag": &"flag" }
const EFFECTS := &"Effects"
const AMBIENCE := &"Ambience"
## A hit this long past, in seconds, was jumped over by a skip and is not played late.
const STALE := 0.25
## Aiming sends a turn for every small movement; ticks come no faster than this, in seconds.
const TICK_GAP := 0.06

var _takes: Dictionary[StringName, Array] = {}
var _last_take: Dictionary[StringName, int] = {}
var _voices: AudioStreamPlaybackPolyphonic
var _loops: Dictionary[StringName, AudioStreamPlayer] = {}
var _levels: Dictionary[StringName, float] = {}

var _weather: WeatherState             ## null = not on a course
var _gusts := FastNoiseLite.new()
var _clock := 0.0
var _next_bird := 0.0
var _next_thunder := 0.0
var _next_tick := 0.0

var _turn: TurnInfo
var _shot: ShotResult
var _next_hit := 0
var _at_rest := false                  ## the ball has finished moving on this phone
## For the caddie's distances: yards or metres.
var units: StringName = &"yards":
	set(value):
		units = value
		_caddie.units = value

var _booth := Booth.new()
var _caddie := CaddieVoice.new(_booth)
var _tv := Commentary.new(_booth)
var _music := Music.new()
var _switches := { caddie = true, tv = true, music = true }
var _difficulty: Dictionary[String, StringName] = {}   ## player id -> difficulty, computer golfers left out
var _mode: StringName = &"round"       ## see RoundConfig.mode
## This phone's player when several phones play together, else "".
var _me := ""
var _hosting := false

var _outcome := {}                     ## what the ending sounds need, held until the ball is at rest


func _ready() -> void:
	_make_bus(EFFECTS)
	_make_bus(AMBIENCE)
	_make_bus(Booth.BUS)
	_make_bus(Music.BUS)
	add_child(_booth)
	add_child(_music)
	if AudioServer.get_bus_effect_count(0) == 0:
		var limiter := AudioEffectHardLimiter.new()
		limiter.ceiling_db = -1.0
		AudioServer.add_bus_effect(0, limiter)
	for sound in TAKES:
		_takes[sound] = range(1, TAKES[sound] + 1).map(func(i: int) -> AudioStream: return _load_sound("%s_%d" % [sound, i]))
	var player := AudioStreamPlayer.new()
	var many := AudioStreamPolyphonic.new()
	many.polyphony = 32
	player.stream = many
	add_child(player)
	player.play()
	_voices = player.get_stream_playback()
	for layer in LOOPS:
		var stream: AudioStreamOggVorbis = _load_sound("loop_" + layer)
		stream.loop = true
		var p := AudioStreamPlayer.new()
		p.stream = stream
		p.bus = AMBIENCE
		add_child(p)
		_loops[layer] = p
		_levels[layer] = 0.0
	get_tree().node_added.connect(_on_node_added)


func handle_event(name: StringName, data: Dictionary) -> void:
	match name:
		&"round":
			_weather = WeatherState.new().from_dict(data.weather)
			_turn = null
			_difficulty.clear()
			for d: Dictionary in data.get("players", []):
				var p: PlayerInfo = PlayerInfo.new().from_dict(d)
				if p.rival == &"":
					_difficulty[p.id] = p.difficulty
			_mode = RoundConfig.new().from_dict(data.get("config", {})).mode
			_booth.stop()
			_booth.unhush()
			_caddie.new_round()
			if _full_round():
				_tv.new_round(_weather)
			_music.place = Music.BETWEEN
			_next_bird = _clock + randf_range(1.0, 3.0)
			_next_thunder = _clock + randf_range(6.0, 20.0)
		&"hole":
			if data.has("weather"):
				_weather = WeatherState.new().from_dict(data.weather)
			_turn = null
			_end_shot()
			_play(&"ui_hole", -13.0)
			_booth.unhush()
			_booth.next_hole()
			_music.place = Music.BETWEEN
			if _full_round() and data.get("fly_over", true) and data.has("hole"):
				var hole: HoleData = HoleData.new().from_dict(data.hole)
				_tv.hole(hole.number, hole.par, data.get("index", 0), data.get("count", 1))
		&"turn":
			_on_turn(TurnInfo.new().from_dict(data))
		&"swing_state":
			_on_swing_state(StringName(str(data.get("state", ""))))
		&"practice":
			_end_shot()
			_after_swing()
			_practice_swing()
		&"shot":
			_strike(StringName(str(data.club_id)), SwingResult.new().from_dict(data.swing), ShotResult.new().from_dict(data.shot), data.aim_deg)
		&"outcome":
			if data.get("mulligan", false):
				# The shot was taken back, so nobody comments on it.
				_booth.stop()
				_end_shot()
				return
			_outcome = data
			# On a guest's phone this can arrive while its own ball is still in the air.
			if not _shot or _at_rest:
				_finish_shot()
		&"scorecard":
			_play(&"ui_scorecard", -13.0)
			_music.place = Music.BETWEEN
			if _full_round():
				_tv.scorecard(data)
		&"round_over":
			_play(&"ui_round_over", -9.0)
			_play(&"clap_big", -13.0)
			_music.place = Music.BETWEEN
			if _full_round():
				_tv.round_over(data)
		&"menu":
			_booth.stop()
			_booth.unhush()
			_music.place = Music.MENU
			_weather = null
			_turn = null
			_end_shot()
		&"notice":
			_play(&"ui_notice", -13.0)
		&"calibration":
			if data.get("finished", false):
				_play(&"ui_done", -10.0)
				_booth.unhush()
				_music.place = Music.COURSE if _weather else Music.MENU
			else:
				_on_swing_state(StringName(str(data.get("state", ""))))
		&"import_done", &"hosted", &"joined":
			_play(&"ui_done" if data.get("ok", false) else &"ui_missed", -12.0)
		&"lobby":
			# The host's phone is the one on the TV, so it alone has the commentator and the music.
			_me = "" if data.get("players", []).is_empty() else str(data.get("you", ""))
			_hosting = data.get("hosting", false)
			_apply_switches()
		&"cast":
			if data.get("on", false):
				_play(&"ui_done", -12.0)


## Called every frame while a shot is drawn: seconds since the strike.
func shot_time(t: float) -> void:
	if not _shot:
		return
	_tv.shot_time(t)
	while _next_hit < _shot.hit_times.size() and _shot.hit_times[_next_hit] <= t:
		var at := _shot.hit_times[_next_hit]
		var kind := _shot.hit_kinds[_next_hit]
		_next_hit += 1
		# After a skip the ball is already at rest, but how it ended must still be heard.
		if t - at < STALE or kind == "cup" or kind == "splash":
			_land(kind, at)
	if t >= _shot.duration():
		_at_rest = true
		if not _outcome.is_empty():
			_finish_shot()


func set_volume(effects: float, ambience: float) -> void:
	for bus: Array in [[EFFECTS, effects], [AMBIENCE, ambience]]:
		var i := AudioServer.get_bus_index(bus[0])
		AudioServer.set_bus_volume_db(i, linear_to_db(maxf(bus[1], 0.0001)))
		AudioServer.set_bus_mute(i, bus[1] <= 0.0)


## The player's three switches. Each one silences only its own sound.
func set_switches(caddie: bool, commentary: bool, music: bool) -> void:
	_switches = { caddie = caddie, tv = commentary, music = music }
	_apply_switches()


func _apply_switches() -> void:
	var guest := _me != "" and not _hosting
	_booth.switch(Booth.CADDIE, _switches.caddie)
	_booth.switch(Booth.TV, _switches.tv and not guest)
	_music.on = _switches.music and not guest


func _process(delta: float) -> void:
	_music.under_voice = _booth.talking()
	_music.swinging = _booth.hushed()
	_clock += delta
	var wanted := _atmosphere()
	for layer in LOOPS:
		var level := move_toward(_levels[layer], wanted.get(layer, 0.0), delta * 0.5)
		_levels[layer] = level
		var p := _loops[layer]
		p.volume_db = linear_to_db(maxf(level, 0.0001))
		if level > 0.001 and not p.playing:
			p.play(randf() * p.stream.get_length())
		elif level <= 0.001 and p.playing:
			p.stop()
	if not _weather:
		return
	if _clock >= _next_bird:
		# A nearer bird now and then, over the steady birdsong.
		if randf() < _bird_activity():
			_play(&"bird", randf_range(-26.0, -15.0), 0.03, AMBIENCE)
		_next_bird = _clock + randf_range(8.0, 25.0)
	if _weather.thunder and _clock >= _next_thunder:
		_play(&"thunder", randf_range(-14.0, -5.0), 0.1, AMBIENCE)
		_next_thunder = _clock + randf_range(14.0, 45.0)


## Loudness 0..1 of each background loop for the weather right now.
func _atmosphere() -> Dictionary:
	if not _weather:
		return {}
	var gust := clampf(0.5 + _gusts.get_noise_1d(_clock * 12.0), 0.0, 1.0)
	var wind := lerpf(_weather.wind_ms * 0.7, maxf(_weather.gust_ms, _weather.wind_ms), gust)
	var rain := 0.0 if _weather.snow else _weather.rain_mm_h
	var warm_night := _weather.sun_elevation_deg < -2.0 and _weather.temp_c > 10.0 and rain < 0.2
	return {
		&"breeze": 0.06 + 0.40 * clampf(wind / 9.0, 0.0, 1.0),
		&"gale": 0.55 * clampf((wind - 6.0) / 12.0, 0.0, 1.0),
		&"rain": 0.45 * clampf(sqrt(rain / 4.0), 0.0, 1.0),
		&"downpour": 0.60 * clampf((rain - 3.0) / 8.0, 0.0, 1.0),
		&"crickets": 0.35 if warm_night else 0.0,
		&"birds": 0.30 * _bird_activity(),
	}


## 0..1: birds sing by day and go quiet in bad weather.
func _bird_activity() -> float:
	if _weather.thunder or _weather.snow or _weather.sun_elevation_deg < -4.0:
		return 0.0
	return clampf(1.0 - _weather.rain_mm_h / 2.0, 0.0, 1.0) * clampf(1.4 - _weather.wind_ms / 12.0, 0.15, 1.0)


## A turn arrives for a new shot, for each change of club, aim or shape, and once more with the preview.
func _on_turn(turn: TurnInfo) -> void:
	var before := _turn
	_turn = turn
	_end_shot() # The stage drops its shot too.
	if _has_caddie(turn.player_id):
		_caddie.turn(turn, _weather, _difficulty[turn.player_id])
	if not before or before.player_id != turn.player_id or before.stroke != turn.stroke or before.hole != turn.hole:
		_after_swing()
		_play(&"ui_turn", -15.0)
	elif before.setup.club_id != turn.setup.club_id:
		_play(&"ui_club", -15.0)
	elif before.setup.to_dict() != turn.setup.to_dict() and _clock >= _next_tick:
		_next_tick = _clock + TICK_GAP
		_play(&"ui_tick", -22.0)


## Nobody talks over a swing: no new lines from the moment the player gets ready, and silence from
## the address on.
func _on_swing_state(state: StringName) -> void:
	if state in [&"arming", &"address", &"back", &"down"]:
		_booth.hush(state != &"arming")
	elif state in [&"missed", &"idle"]:
		_after_swing()
	match state:
		&"arming":
			_play(&"ui_ready", -15.0)
		&"address":
			_play(&"ui_address", -12.0)
		&"back":
			_play(&"whoosh", -34.0, 0.03, EFFECTS, 0.5)
		&"down":
			if _turn and _turn.putting:
				_play(&"whoosh", -36.0, 0.03, EFFECTS, 0.6)
			else:
				_play(&"whoosh", -14.0)
		&"missed":
			_play(&"ui_missed", -13.0)


func _after_swing() -> void:
	_booth.unhush()
	_music.place = Music.COURSE if _weather else Music.MENU


## Only the club brushing the ground: there is no ball.
func _practice_swing() -> void:
	if _turn and not _turn.putting:
		_play(_lie_sound(_turn.lie), -12.0)


func _strike(club: StringName, swing: SwingResult, shot: ShotResult, aim_deg: float) -> void:
	_end_shot()
	_shot = shot
	_next_hit = 0
	_after_swing()
	if _turn and not _just_hitting_balls():
		_tv.strike(_turn, shot, aim_deg, swing.strike)
	_finish_hits(shot)
	if Clubs.is_putter(club):
		_play(&"strike_putter", lerpf(-20.0, -7.0, clampf(shot.launch.speed / 6.0, 0.0, 1.0)))
		return
	var lie := _turn.lie if _turn else Surface.FAIRWAY
	var softer := lerpf(-15.0, 0.0, clampf(swing.power, 0.0, 1.0))
	var buried := lie in [Surface.BUNKER, Surface.DEEP_ROUGH, Surface.WOODS]
	# Thick grass and sand come between the face and the ball and dull the click.
	_play(_club_sound(club), softer - (9.0 if buried else 4.0 if lie == Surface.ROUGH else 2.0))
	var off_centre := 1.0 - clampf(swing.strike, 0.0, 1.0)
	if off_centre > 0.3:
		_play(&"strike_mishit", softer + lerpf(-14.0, -4.0, off_centre))
	if lie != Surface.TEE:
		_play(_lie_sound(lie), softer - (3.0 if buried else 7.0))
	elif club != &"DR":
		_play(&"lie_turf", softer - 13.0)


static func _club_sound(club: StringName) -> StringName:
	match Clubs.family(club):
		&"driver":
			return &"strike_driver"
		&"wood", &"hybrid":
			return &"strike_wood"
		&"wedge":
			return &"strike_wedge"
	return &"strike_iron"


static func _lie_sound(lie: int) -> StringName:
	match lie:
		Surface.BUNKER:
			return &"lie_sand"
		Surface.ROUGH, Surface.DEEP_ROUGH, Surface.WOODS, Surface.OUT:
			return &"lie_rough"
		Surface.PATH:
			return &"lie_path"
	return &"lie_turf"


## Makes sure a holed or drowned ball ends with its sound, even if the physics listed no such hit.
static func _finish_hits(shot: ShotResult) -> void:
	var last := "cup" if shot.outcome == ShotResult.HOLED else "splash" if shot.outcome == ShotResult.WATER else ""
	if last != "" and not last in shot.hit_kinds:
		shot.hit_times.append(shot.duration())
		shot.hit_kinds.append(last)


func _land(kind: String, at: float) -> void:
	var sound: StringName = HIT_SOUNDS.get(kind, &"land_turf")
	if kind == "cup":
		_play(sound, -7.0)
		return
	if kind == "flag":
		_play(sound, -12.0)
		return
	var from := _shot.position_at(at - 0.05)
	var to := _shot.position_at(at)
	# How hard it hits: mostly the fall, a little the skid. 25 m/s is a full iron shot coming down.
	var speed := (from.y - to.y) / 0.05 if kind != "tree" else from.distance_to(to) / 0.05
	speed = maxf(speed, from.distance_to(to) / 0.05 * 0.2)
	var hardness := clampf(speed / 25.0, 0.02, 1.0)
	_play(sound, linear_to_db(hardness) * 0.8 - 8.0)


func _end_shot() -> void:
	_shot = null
	_at_rest = false
	_outcome = {}


## The player's result: a penalty, or a hand from the crowd.
func _finish_shot() -> void:
	var data := _outcome
	var shot := _shot
	_end_shot()
	if data.get("penalty", 0) > 0:
		_play(&"ui_penalty", -13.0)
	if _turn and not _just_hitting_balls():
		var moment := _moment(data, shot)
		if _booth.on[Booth.TV]:
			_tv.result(moment)
		elif _has_caddie(_turn.player_id):
			_caddie.react(moment)
	if not shot or not _turn:
		return
	if shot.outcome == ShotResult.HOLED:
		if data.get("strokes", 99) < _turn.par:
			_play(&"clap_big", -9.0)
		else:
			_play(&"clap_small", -13.0)
	elif shot.outcome == ShotResult.REST and _turn.distance_m > 40.0 and Heading.dist(shot.end, _turn.pin) < 3.0:
		_play(&"clap_small", -10.0)


## A round with holes and a score, not a contest for one shot.
func _full_round() -> bool:
	return _mode in [&"round", &"daily"]


## On the range and the practice green, ball after ball, talk would only get in the way.
func _just_hitting_balls() -> bool:
	return _mode in [&"range", &"green"]


## People get advice, on their own phone.
func _has_caddie(player_id: String) -> bool:
	return not _just_hitting_balls() and _difficulty.has(player_id) and (_me == "" or player_id == _me)


## What just happened, for the people who talk about it. `shot` is false for a drop or a pick-up.
func _moment(data: Dictionary, shot: ShotResult) -> Dictionary:
	var strokes: int = data.get("strokes", 0)
	var out := {
		strokes = strokes, par = _turn.par, to_par = strokes - _turn.par, penalty = data.get("penalty", 0), picked_up = data.get("picked_up", false),
		stroke = _turn.stroke, lie = _turn.lie, putting = _turn.putting, from_m = _turn.distance_m,
		shot = shot != null, holed = false, gimme = bool(data.get("gimme", false)), outcome = ShotResult.REST, end_surface = _turn.lie, left_m = _turn.distance_m, travelled_m = 0.0,
	}
	if shot:
		out.holed = shot.outcome == ShotResult.HOLED
		out.outcome = shot.outcome
		out.end_surface = shot.end_surface
		out.left_m = Heading.dist(shot.end, _turn.pin)
		out.travelled_m = Heading.dist(shot.end, _turn.ball)
	return out


func _play(sound: StringName, volume_db: float, detune := 0.02, bus := EFFECTS, pitch := 1.0) -> void:
	var takes := _takes[sound]
	var i := randi() % takes.size()
	if i == _last_take.get(sound, -1):
		i = (i + 1) % takes.size()
	_last_take[sound] = i
	if sound.begins_with("ui_"):
		detune = 0.0
	_voices.play_stream(takes[i], 0.0, volume_db, pitch * randf_range(1.0 - detune, 1.0 + detune), AudioServer.PLAYBACK_TYPE_DEFAULT, bus)
	played.emit(sound)


## Every button in the app clicks, whichever screen adds it.
func _on_node_added(node: Node) -> void:
	if node is BaseButton and not node.pressed.is_connected(_on_button_pressed):
		node.pressed.connect(_on_button_pressed)


func _on_button_pressed() -> void:
	_play(&"ui_tap", -16.0)


static func _load_sound(file: String) -> AudioStream:
	var path := FOLDER + file
	return load(path + ".wav" if ResourceLoader.exists(path + ".wav") else path + ".ogg")


static func _make_bus(bus: StringName) -> void:
	if AudioServer.get_bus_index(bus) == -1:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, bus)
