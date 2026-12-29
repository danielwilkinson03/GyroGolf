class_name RoundBot
extends RefCounted
## Plays whole rounds through the real Game, with human-sized mistakes, and collects what went wrong.

var game: Game
var problems: Array[String] = []
var strokes := 0
## Longest wait for a shot to be ready, and for one to be worked out, in ms.
var slowest_ready := 0
var slowest_shot := 0
var _rng := RandomNumberGenerator.new()


## The final scorecard, or {} if the round got stuck. `course` must be playable; `skill` 0 never misses.
## `listener` hears every event.
func play(test: TestCase, course: CourseData, players: Array[PlayerInfo], config: RoundConfig, weather: WeatherState, skill := 1.0, listener := Callable()) -> Dictionary:
	_rng.seed = 7
	game = Game.new()
	test.add_child(game)
	var final := []
	game.event.connect(func(name: StringName, data: Dictionary) -> void:
		if name == &"round_over":
			final.append(data))
	if listener.is_valid():
		game.event.connect(listener)
	# Only the pause after each shot is sped up: everything else in Game waits for work, not time.
	Engine.time_scale = 100.0
	game.start(course, players, config, weather)
	while final.is_empty():
		match game.phase:
			Game.Phase.INTRO:
				game.command("", &"intro_done", {})
			Game.Phase.SCORECARD:
				game.command("", &"next", {})
			Game.Phase.FLYING:
				game.command("", &"shot_shown", {})
			_:
				var from := Time.get_ticks_msec()
				if not await test.wait_until(_can_act, 20.0):
					problems.append("stuck in %s on hole %d" % [Game.Phase.keys()[game.phase], game.rules.hole().number])
					break
				if game.phase == Game.Phase.AIMING:
					slowest_ready = maxi(slowest_ready, Time.get_ticks_msec() - from)
					_swing(skill)
	Engine.time_scale = 1.0
	game.queue_free()
	return final[0] if final else {}


func _can_act() -> bool:
	return game.phase in [Game.Phase.INTRO, Game.Phase.SCORECARD, Game.Phase.OVER] or \
		(game.phase == Game.Phase.AIMING and not game.turn.preview.is_empty())


func _swing(skill: float) -> void:
	var t := game.turn
	_check_turn(t)
	var s := SwingResult.new()
	s.putt = t.putting
	s.power = t.target_power * (1.0 + _rng.randfn(0.0, 0.05) * skill)
	s.omega = s.power * (SwingProfile.new().putt_omega if t.putting else SwingProfile.new().full_omega)
	s.face_deg = _rng.randfn(0.0, 0.6 if t.putting else 2.0) * skill
	s.path_deg = 0.0 if t.putting else _rng.randfn(0.0, 2.0) * skill
	strokes += 1
	var from := Time.get_ticks_msec()
	game.command(t.player_id, &"swing", { swing = s.to_dict() })
	slowest_shot = maxi(slowest_shot, Time.get_ticks_msec() - from)


func _check_turn(t: TurnInfo) -> void:
	var where := "hole %d stroke %d" % [t.hole, t.stroke]
	if not t.ball.is_finite() or t.ball.y < game.course.height_at(t.ball.x, t.ball.z) - 0.1:
		problems.append("%s: ball under the ground or nowhere (%s)" % [where, t.ball])
	if t.lie in [Surface.OUT, Surface.WATER]:
		problems.append("%s: playing from %s" % [where, t.lie])
	if not is_finite(t.target_power) or t.target_power <= 0.0:
		problems.append("%s: no usable swing strength (%f)" % [where, t.target_power])
