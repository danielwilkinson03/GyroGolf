extends TestCase
## Complete rounds, first tee to final scorecard, in every format and on every built-in course.


func _players(count: int) -> Array[PlayerInfo]:
	var out: Array[PlayerInfo] = []
	for i in count:
		var p := PlayerInfo.new()
		p.id = "p%d" % i
		p.name = "Player %d" % (i + 1)
		p.difficulty = [&"easy", &"normal", &"pro"][i % 3]
		out.append(p)
	return out


func _play(format: StringName, count: int, wind: float, course := DemoCourse.build(), options := {}) -> void:
	var config := RoundConfig.new()
	config.format = format
	config.from_dict(options)
	var weather := WeatherState.new()
	weather.wind_ms = wind
	weather.wind_from_deg = 200.0
	var bot := RoundBot.new()
	var card := await bot.play(self, course, _players(count), config, weather)
	check(not card.is_empty(), "%s: reached the final scorecard" % format)
	check(bot.problems.is_empty(), "%s: %s" % [format, "; ".join(bot.problems)])
	print("     %s: %d players, %d strokes, slowest wait %d ms, slowest shot %d ms, %s" % [format, count, bot.strokes, bot.slowest_ready, bot.slowest_shot, card.get("summary", "")])


func test_stroke_play_alone() -> void:
	await _play(&"stroke", 1, 0.0)


func test_match_play_in_wind() -> void:
	await _play(&"match", 2, 9.0)


func test_skins_with_four() -> void:
	await _play(&"skins", 4, 4.0)


func test_stableford_with_three() -> void:
	await _play(&"stableford", 3, 4.0)


func test_scramble_with_two_teams() -> void:
	await _play(&"scramble", 4, 4.0, DemoCourse.build(), { teams = PackedInt32Array([0, 1, 0, 1]), gimme_m = 1.0, pin_seed = 11 })


func test_best_ball_with_three() -> void:
	await _play(&"best_ball", 3, 4.0, DemoCourse.build(), { teams = PackedInt32Array([0, 0, 1]), gimme_m = 1.0, pin_seed = 12 })


func test_every_bundled_course() -> void:
	var library := CourseLibrary.new()
	add_child(library)
	for entry: Dictionary in library.list():
		var course := await library.load_course(entry.id)
		print("     %s, %d holes" % [entry.name, course.holes.size()])
		# All 18 on each of the season's courses would take most of the time GitHub gives all tests.
		await _play(&"stroke", 1, 4.0, course, PackedInt32Array([1, 5, 9, 13, 17, 18]) if CourseScores.TOUR.has(entry.id) else PackedInt32Array())
