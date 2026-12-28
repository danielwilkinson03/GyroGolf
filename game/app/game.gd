class_name Game
extends Node
## Runs a round: takes commands, emits events, and owns the only copy of the truth. It knows nothing
## about screens, sensors or the network, so the same code serves one phone, several phones and tests.
## Events and commands are listed in docs/ARCHITECTURE.md.

signal event(name: StringName, data: Dictionary)

enum Phase { IDLE, INTRO, AIMING, FLYING, OUTCOME, SCORECARD, OVER }

var phase := Phase.IDLE
var course: CourseData
var weather: WeatherState
var rules: RoundRules
var turn: TurnInfo

var _turn_serial := 0
var _shots := 0


func start(p_course: CourseData, players: Array[PlayerInfo], config: RoundConfig, p_weather: WeatherState) -> void:
	course = p_course
	weather = p_weather
	rules = RoundRules.new()
	rules.start(course, players, config)
	_announce_round()
	_begin_hole()


## Continues a round saved with save_state().
func resume(p_course: CourseData, state: Dictionary, p_weather: WeatherState) -> void:
	course = p_course
	weather = p_weather
	rules = RoundRules.from_dict(course, state)
	_announce_round()
	_begin_hole()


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
				event.emit(&"swing_state", { player_id = turn.player_id, state = StringName(str(args.get("state", ""))) })
		&"swing":
			if phase == Phase.AIMING and _may_play(player_id) and args.get("swing") is Dictionary:
				_swing(SwingResult.new().from_dict(args.swing), args.get("practice") == true)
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
		&"remove_player":
			if player_id == "" and rules and rules.players.size() > 1:
				rules.remove_player(str(args.get("id", "")))
				if phase == Phase.AIMING:
					_next_turn()


func _may_play(player_id: String) -> bool:
	return player_id == "" or player_id == turn.player_id


func _announce_round() -> void:
	event.emit(&"round", {
		course_id = course.id, course_name = course.name, config = rules.config.to_dict(), weather = weather.to_dict(),
		players = rules.players.map(func(p: PlayerInfo) -> Dictionary: return p.to_dict()),
	})


func _begin_hole() -> void:
	phase = Phase.INTRO
	event.emit(&"hole", { hole = rules.hole().to_dict(), index = rules.hole_index, count = rules.hole_numbers.size() })


func _next_turn() -> void:
	var id := rules.current_player()
	if id == "":
		phase = Phase.SCORECARD
		event.emit(&"scorecard", rules.scorecard())
		return
	phase = Phase.OUTCOME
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
	for p in rules.players:
		if p.id != id and not rules.balls[p.id].done:
			t.balls[p.id] = rules.balls[p.id].pos
	turn = t
	_turn_serial += 1
	var serial := _turn_serial
	var out := []
	await _in_background(func() -> void: out.append(Caddie.suggest(course, hole, t.ball, t.lie, weather, player)))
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
			if id in Clubs.ORDER:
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
	event.emit(&"turn", t.to_dict())
	var setup: ShotSetup = ShotSetup.new().from_dict(t.setup.to_dict())
	var hole := rules.hole()
	var player := rules.player(t.player_id)
	var out := []
	await _in_background(func() -> void: out.append(Caddie.predict(course, hole, t.ball, t.lie, setup, weather, player)))
	if serial != _turn_serial or phase != Phase.AIMING:
		return
	t.preview = out[0].preview
	t.preview_carry_m = out[0].carry_m
	t.target_power = out[0].target_power
	event.emit(&"turn", t.to_dict())


func _swing(swing: SwingResult, practice: bool) -> void:
	_turn_serial += 1
	var player := rules.player(turn.player_id)
	var l := BallPhysics.launch(swing, turn.setup, turn.lie, player)
	_shots += 1
	var shot := BallPhysics.simulate(course, turn.ball, l, turn.setup.aim_deg, weather, turn.pin, hash([_shots, turn.ball, swing.omega]))
	var data := { player_id = turn.player_id, club_id = turn.setup.club_id, aim_deg = turn.setup.aim_deg, swing = swing.to_dict(), shot = shot.to_dict() }
	if practice:
		event.emit(&"practice", data)
		return
	phase = Phase.FLYING
	_last_shot = shot
	event.emit(&"shot", data)


var _last_shot: ShotResult


func _after_shot() -> void:
	phase = Phase.OUTCOME
	var id := turn.player_id
	var result := { strokes = 0, penalty = 0, message = "", done = false }
	if rules.player(id):
		result = rules.apply_shot(id, _last_shot)
	result.player_id = id
	event.emit(&"outcome", result)
	await get_tree().create_timer(OUTCOME_SECONDS).timeout
	_next_turn()


const OUTCOME_SECONDS := 1.8


func _in_background(work: Callable) -> void:
	var id := WorkerThreadPool.add_task(work)
	while not WorkerThreadPool.is_task_completed(id):
		await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(id)
