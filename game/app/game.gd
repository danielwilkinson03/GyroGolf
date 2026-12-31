class_name Game
extends Node
## Runs a round: takes commands, emits events, and owns the only copy of the truth. It knows nothing
## about screens, sensors or the network, so the same code serves one phone, several phones and tests.
## Events and commands are listed in docs/ARCHITECTURE.md.

signal event(name: StringName, data: Dictionary)

const OUTCOME_SECONDS := 1.8
## The weather service has news every 15 minutes; a reading older than that is not live any more.
const LIVE_S := 900.0

enum Phase { IDLE, INTRO, PREPARING, AIMING, FLYING, OUTCOME, SCORECARD, OVER }

var phase := Phase.IDLE
var course: CourseData
var weather: WeatherState
## Takes over when the next hole starts, so conditions never change under someone who is aiming.
var next_weather: WeatherState
var rules: RoundRules
var turn: TurnInfo

## The round this one starts again, or "": the very first one, so that a phone that was away for some still knows it.
var restarts := ""

var _turn_serial := 0
var _shots := 0
## The player whose turn it is has started a swing.
var _swinging := false
var _last_shot: ShotResult
var _work := BackgroundWork.new()


func _init() -> void:
	add_child(_work)


func start(p_course: CourseData, players: Array[PlayerInfo], config: RoundConfig, p_weather: WeatherState) -> void:
	course = p_course
	weather = p_weather
	rules = Practice.rules_for(config)
	rules.start(course, players, config)
	rules.id = RoundRecord.new_id(int(Time.get_unix_time_from_system()))
	_announce_round()
	_begin_hole()


## Continues a round saved with save_state(). False if the save can't be used.
func resume(p_course: CourseData, state: Dictionary, p_weather: WeatherState) -> bool:
	course = p_course
	weather = p_weather
	rules = RoundRules.from_dict(course, state)
	if not rules:
		return false
	_announce_round()
	_begin_hole()
	return true


func save_state() -> Dictionary:
	return rules.to_dict()


## player_id is who sent it: "" means this phone's owner acting as host.
func command(player_id: String, name: StringName, args: Dictionary) -> void:
	match name:
		&"intro_done":
			if phase == Phase.INTRO and player_id == "":
				_next_turn()
		&"aim", &"club", &"shape":
			if phase == Phase.AIMING and _may_play(player_id):
				_change_setup(name, args)
		&"swing_state":
			if phase == Phase.AIMING and _may_play(player_id):
				_swinging = StringName(str(args.get("state", ""))) in [&"arming", &"address", &"back", &"down", &"missed"]
				event.emit(&"swing_state", { player_id = turn.player_id, state = StringName(str(args.get("state", ""))), text = str(args.get("text", "")).left(120) })
		&"swing":
			if phase == Phase.AIMING and _may_play(player_id) and args.get("swing") is Dictionary:
				var swing: SwingResult = SwingResult.new().from_dict(args.swing)
				if _tidy(swing):
					_swing(swing, args.get("practice") == true)
		&"drop", &"pick_up":
			if phase == Phase.AIMING and _may_play(player_id):
				_play_no_shot(turn.player_id, rules.take_drop(turn.player_id) if name == &"drop" else rules.pick_up(turn.player_id))
		&"mulligan":
			_mulligan(player_id)
		&"shot_shown":
			if phase == Phase.FLYING and player_id == "":
				_after_shot()
		&"next":
			if phase == Phase.SCORECARD and player_id == "":
				if rules.next_hole():
					_begin_hole()
				else:
					phase = Phase.OVER
					event.emit(&"round_over", rules.scorecard())
		&"practice_spot":
			# Quick taps come before the last choice is ready, and the newest one counts.
			if phase in [Phase.INTRO, Phase.PREPARING, Phase.AIMING] and player_id == "":
				_move_spot(args)
		&"remove_player":
			if player_id == "" and rules and rules.players.size() > 1:
				_remove_player(str(args.get("id", "")))


## The last player takes their shot again. Too late once the next player is getting ready to swing.
func _mulligan(player_id: String) -> void:
	if not phase in [Phase.PREPARING, Phase.AIMING, Phase.OUTCOME, Phase.SCORECARD] or _swinging:
		return
	var id := rules.mulligan_for()
	if id == "" or not player_id in ["", id]:
		return
	var result := rules.take_mulligan(id)
	if phase != Phase.OUTCOME:
		_play_no_shot(id, result)
	elif not result.is_empty():
		# The next turn is already on its way.
		result.player_id = id
		event.emit(&"outcome", result)


func _remove_player(id: String) -> void:
	rules.remove_player(id)
	if not turn:
		return
	turn.balls.erase(id)
	turn.marks.erase(id)
	if id != turn.player_id:
		turn.mulligan_for = rules.mulligan_for()
		turn.mulligans_left = rules.mulligans_left(turn.mulligan_for)
		if phase == Phase.AIMING:
			_send_turn()
	elif phase == Phase.AIMING or phase == Phase.PREPARING:
		_next_turn()


## A drop, pick-up or mulligan. `result` is {} when it wasn't allowed.
func _play_no_shot(id: String, result: Dictionary) -> void:
	if not result.is_empty():
		_turn_serial += 1
		_finish_stroke(id, result)


## The swing may come from another phone, so its numbers can't be trusted. But a real one must always
## count, however wild: rolled wrists can measure a face more than 90 degrees open.
static func _tidy(s: SwingResult) -> bool:
	for v: float in [s.power, s.omega, s.face_deg, s.path_deg, s.tempo, s.strike]:
		if not is_finite(v):
			return false
	if s.power < 0.0 or s.power > 100.0 or s.omega < 0.0 or s.omega > 100.0:
		return false
	s.face_deg = clampf(s.face_deg, -90.0, 90.0)
	s.path_deg = clampf(s.path_deg, -90.0, 90.0)
	s.tempo = clampf(s.tempo, 0.0, 50.0)
	s.strike = clampf(s.strike, 0.0, 1.0)
	return true


func _may_play(player_id: String) -> bool:
	# Nobody plays for a computer golfer: Rivals sends its shots under its own id.
	return player_id == turn.player_id or (player_id == "" and rules.player(turn.player_id).rival == &"")


func _announce_round() -> void:
	event.emit(&"round", {
		id = rules.id, restarts = restarts, course_id = course.id, course_name = course.name, config = rules.config.to_dict(), weather = weather.to_dict(),
		players = rules.players.map(func(p: PlayerInfo) -> Dictionary: return p.to_dict()),
	})


func _begin_hole() -> void:
	phase = Phase.INTRO
	if next_weather:
		weather = next_weather
		next_weather = null
	if weather.live and Time.get_unix_time_from_system() - weather.read_at > LIVE_S:
		weather.live = false
	event.emit(&"hole", { hole = rules.hole().to_dict(), index = rules.hole_index, count = rules.hole_numbers.size(), weather = weather.to_dict(), fly_over = rules.flies_over() })


## Practice moves to another spot, maybe on another hole.
func _move_spot(args: Dictionary) -> void:
	var before := rules.hole_index
	if not rules.set_spot(args):
		return
	_turn_serial += 1
	if rules.hole_index != before:
		_begin_hole()
	else:
		_next_turn()


func _next_turn() -> void:
	var id := rules.current_player()
	if id == "":
		phase = Phase.SCORECARD
		event.emit(&"scorecard", rules.scorecard())
		return
	phase = Phase.PREPARING
	_swinging = false
	var hole := rules.hole()
	var ball: Dictionary = rules.balls[id]
	var player := rules.player(id)
	var t := TurnInfo.new()
	t.player_id = id
	t.player_name = player.name
	t.hole = hole.number
	t.par = hole.par
	t.stroke = ball.strokes + 1
	t.ball = ball.pos
	t.lie = ball.lie
	t.pin = course.pin_position(hole)
	t.distance_m = Heading.dist(t.ball, t.pin)
	t.elevation_m = t.pin.y - t.ball.y
	t.balls = rules.other_balls(id)
	t.mulligan_for = rules.mulligan_for()
	t.mulligans_left = rules.mulligans_left(t.mulligan_for)
	t.marks = rules.marks_so_far()
	turn = t
	_turn_serial += 1
	var serial := _turn_serial
	var out := []
	await _work.run(func() -> void: out.append(Caddie.suggest(course, hole, t.ball, t.lie, weather, player)))
	if serial != _turn_serial:
		return
	t.setup = out[0]
	t.suggested_club = t.setup.club_id
	phase = Phase.AIMING
	_send_turn()


func _change_setup(name: StringName, args: Dictionary) -> void:
	var s := turn.setup
	match name:
		&"aim":
			var deg: Variant = args.get("deg")
			var delta: Variant = args.get("delta")
			if deg is float and is_finite(deg):
				s.aim_deg = fposmod(deg, 360.0)
			elif delta is float and is_finite(delta):
				s.aim_deg = fposmod(s.aim_deg + delta, 360.0)
		&"club":
			var id := StringName(str(args.get("id", "")))
			if id in Clubs.bag(rules.player(turn.player_id)):
				s.club_id = id
		&"shape":
			var key := str(args.get("key", ""))
			var value: Variant = args.get("value")
			if key in ["curve", "height", "spin"] and value is float and is_finite(value):
				s.set(key, clampf(value, -1.0, 1.0))
	_send_turn()


## Sends the turn at once, then again with the prediction when it is ready.
func _send_turn() -> void:
	_turn_serial += 1
	var serial := _turn_serial
	var t := turn
	t.putting = Clubs.is_putter(t.setup.club_id)
	t.club_name = Clubs.display_name(t.setup.club_id)
	t.preview = PackedVector3Array()
	event.emit(&"turn", t.to_dict())
	var setup: ShotSetup = ShotSetup.new().from_dict(t.setup.to_dict())
	var hole := rules.hole()
	var player := rules.player(t.player_id)
	var out := []
	await _work.run(func() -> void: out.append(Caddie.predict(course, hole, t.ball, t.lie, setup, weather, player)))
	if serial != _turn_serial or phase != Phase.AIMING:
		return
	t.preview = out[0].preview
	t.preview_carry_m = out[0].carry_m
	t.target_power = out[0].target_power
	event.emit(&"turn", t.to_dict())


func _swing(swing: SwingResult, practice: bool) -> void:
	_swinging = false
	var player := rules.player(turn.player_id)
	var l := BallPhysics.launch(swing, turn.setup, turn.lie, player)
	_shots += 1
	var shot := BallPhysics.simulate(course, turn.ball, l, turn.setup.aim_deg, weather, turn.pin, hash([_shots, turn.ball, swing.omega]))
	var data := { player_id = turn.player_id, club_id = turn.setup.club_id, aim_deg = turn.setup.aim_deg, swing = swing.to_dict(), shot = shot.to_dict() }
	if swing.putt and player.rival == &"":
		# For tuning the feel of putting from the logs players send.
		Platform.log_line("putt", "%s%.1f m to go, needed %d%%, made %d%% (%.2f rad/s, back %d°, tempo %.1f), rolled %.1f m" % ["practice, " if practice else "", turn.distance_m,
			roundi(turn.target_power * 100.0), roundi(swing.omega / SwingProfile.PUTT_OMEGA * 100.0), swing.omega, roundi(swing.back_angle_deg), swing.tempo, shot.total_m])
	if practice:
		event.emit(&"practice", data)
		return
	_turn_serial += 1
	phase = Phase.FLYING
	_last_shot = shot
	event.emit(&"shot", data)


func _after_shot() -> void:
	phase = Phase.OUTCOME
	var id := turn.player_id
	if rules.player(id):
		_finish_stroke(id, rules.apply_shot(id, _last_shot))
	else:
		_next_turn()


func _finish_stroke(id: String, result: Dictionary) -> void:
	phase = Phase.OUTCOME
	result.player_id = id
	event.emit(&"outcome", result)
	await get_tree().create_timer(OUTCOME_SECONDS).timeout
	_next_turn()
