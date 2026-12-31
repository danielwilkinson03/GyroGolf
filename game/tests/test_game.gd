extends TestCase
## Game's behaviour when things don't go to plan.

var game: Game
var events: Array = []


func _begin(options := {}) -> void:
	game = Game.new()
	add_child(game)
	game.event.connect(func(name: StringName, data: Dictionary) -> void: events.append([name, data]))
	var players: Array[PlayerInfo] = []
	for id: String in ["a", "b", "c"]:
		var p := PlayerInfo.new()
		p.id = id
		players.append(p)
	game.start(DemoCourse.build(), players, RoundConfig.new().from_dict(options), WeatherState.new())
	game.command("", &"intro_done", {})


func _ready_to_swing() -> bool:
	return await wait_until(func() -> bool: return game.phase == Game.Phase.AIMING and not game.turn.preview.is_empty(), 10.0)


func test_player_leaves_as_their_turn_is_prepared() -> void:
	_begin()
	check(game.phase == Game.Phase.PREPARING, "still preparing")
	game.command("", &"remove_player", { id = "a" })
	check(await _ready_to_swing(), "the next player can play")
	check(game.turn.player_id == "b", "it is b's turn")


func test_someone_else_leaving_keeps_my_setup() -> void:
	_begin()
	await _ready_to_swing()
	game.command("a", &"club", { id = "7I" })
	game.command("", &"remove_player", { id = "c" })
	check(game.phase == Game.Phase.AIMING, "a can still swing")
	check(game.turn.setup.club_id == &"7I", "a keeps the 7 iron")
	check(not game.turn.balls.has("c"), "c's ball is gone")


func test_bad_swings_are_ignored() -> void:
	_begin()
	await _ready_to_swing()
	for bad: float in [NAN, INF, -1.0, 1.0e9]:
		game.command("a", &"swing", { swing = { power = bad, omega = bad } })
		check(game.phase == Game.Phase.AIMING, "ignored %s" % bad)
	game.command("b", &"swing", { swing = { power = 1.0 } })
	check(game.phase == Game.Phase.AIMING, "b can't play a's turn")


func test_practice_swing_keeps_the_aim_line_coming() -> void:
	_begin()
	await _ready_to_swing()
	game.command("a", &"club", { id = "7I" })
	game.command("a", &"swing", { swing = { power = 1.0 }, practice = true })
	check(events[-1][0] == &"practice", "the practice shot is shown")
	check(await _ready_to_swing(), "preview still arrives (%s)" % [events.map(func(e: Array) -> StringName: return e[0])])
	check(game.rules.balls["a"].strokes == 0, "nothing recorded")


func test_resume_keeps_strokes_on_the_hole() -> void:
	_begin()
	await _ready_to_swing()
	game.command("a", &"swing", { swing = { power = 0.5 } })
	game.command("", &"shot_shown", {})
	var saved: Dictionary = bytes_to_var(var_to_bytes(game.save_state()))
	var again := Game.new()
	add_child(again)
	again.resume(DemoCourse.build(), saved, WeatherState.new())
	check(again.rules.balls["a"].strokes >= 1, "the stroke survives")
	check(game.rules.config.holes.is_empty(), "\"all holes\" stays \"all holes\"")


func test_a_wild_swing_still_counts() -> void:
	_begin()
	await _ready_to_swing()
	game.command("a", &"swing", { swing = { power = 0.8, omega = 18.0, face_deg = 140.0, path_deg = -110.0, tempo = 80.0 } })
	check(game.phase == Game.Phase.FLYING and game._last_shot.end.is_finite(), "played")


func test_new_weather_waits_for_the_next_hole() -> void:
	_begin()
	await _ready_to_swing()
	var storm := WeatherState.new()
	storm.wind_ms = 14.0
	game.next_weather = storm
	game.command("a", &"aim", { delta = 1.0 })
	check(game.weather.wind_ms != 14.0, "not while someone is aiming")
	game._begin_hole()
	check(game.weather.wind_ms == 14.0 and game.next_weather == null, "from the next hole on")
	check(events[-1][0] == &"hole" and events[-1][1].weather.wind_ms == 14.0, "every phone is told")
	check(NetGuard.event(&"hole", events[-1][1]).weather.wind_ms == 14.0, "and believes it")


## Stands in for the weather service.
class FakeWeather extends WeatherService:
	var answer := WeatherState.new()

	func fetch(_lat: float, _lon: float, _mode: StringName) -> WeatherState:
		await get_tree().process_frame
		return answer


func test_live_weather_is_read_again_after_each_hole() -> void:
	_begin()
	var app := App.new()
	app.weather = FakeWeather.new()
	add_child(app.weather)
	game.weather.wind_ms = 5.0
	game.weather.live = true
	app.weather.answer.wind_ms = 9.0
	game.rules.config.weather = &"windy"
	await app._refresh_weather(game)
	check(game.next_weather == null, "chosen weather stays as chosen")
	game.rules.config.weather = &"live"
	await app._refresh_weather(game)
	check(game.next_weather == null and game.weather.wind_ms == 5.0, "out of reach: the last weather stays")
	game.weather.read_at = Time.get_unix_time_from_system() - 60.0
	game._begin_hole()
	check(game.weather.live, "a minute old is still live")
	game.weather.read_at -= 3600.0
	game._begin_hole()
	check(not game.weather.live and not events[-1][1].weather.live, "an hour old is not")
	app.weather.answer.live = true
	await app._refresh_weather(game)
	check(game.next_weather.wind_ms == 9.0 and game.next_weather.live, "the new weather")
	app.free()


func test_mulligan() -> void:
	_begin({ mulligans = 1 })
	await _ready_to_swing()
	game.command("a", &"swing", { swing = { power = 0.5 } })
	game.command("", &"shot_shown", {})
	check(game.phase == Game.Phase.OUTCOME, "the result is showing")
	check(await wait_until(func() -> bool: return game.turn.player_id == "b", 10.0) and await _ready_to_swing(), "b is up")
	check(game.turn.mulligan_for == "a" and game.turn.mulligans_left == 1, "and a may still play again")
	game.command("b", &"mulligan", {})
	check(game.turn.player_id == "b", "b can't take it for a")
	game.command("b", &"swing_state", { state = "address" })
	game.command("a", &"mulligan", {})
	check(game.turn.player_id == "b", "never while b is swinging")
	game.command("b", &"swing_state", { state = "idle" })
	game.command("a", &"mulligan", {})
	check(await _ready_to_swing() and game.turn.player_id == "a" and game.turn.stroke == 1, "a plays the first shot again")
	check(game.turn.mulligan_for == "", "and has none left")


func test_mulligan_while_the_result_shows() -> void:
	_begin({ mulligans = 1 })
	await _ready_to_swing()
	game.command("a", &"swing", { swing = { power = 0.5 } })
	game.command("", &"shot_shown", {})
	game.command("a", &"mulligan", {})
	check(await wait_until(func() -> bool: return game.phase == Game.Phase.AIMING, 10.0), "play goes on")
	check(game.turn.player_id == "a" and game.turn.stroke == 1, "with a's shot again")
