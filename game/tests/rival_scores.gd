extends SceneTree
## Plays computer golfers through real courses with the game's own rules and physics, without the
## pauses of a real round, and prints their average score by level and hole.
##   godot --headless --path game -s res://tests/rival_scores.gd -- <level,level> <rounds> <course file or built-in id> ...


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for path in args.slice(2):
		var course: CourseData = DemoCourse.build() if path == "demo" else CourseLibrary.read_file(path if path.ends_with(".course") else CourseLibrary.BUILTIN.path_join(path + ".course"))
		for level in args[0].split(","):
			var start := Time.get_ticks_msec()
			var r := measure(course, StringName(level), args[1].to_int())
			print("SCORES ", JSON.stringify({ course = course.id, name = course.name, level = level, rounds = args[1].to_int(), par = r.par, to_par = snappedf(r.to_par, 0.01), spread = snappedf(r.spread, 0.01),
				holes = r.holes, by_par = r.by_par, stuck = r.stuck, seconds = (Time.get_ticks_msec() - start) / 1000.0 }))
	quit()


## Average strokes over par by hole, and the spread of whole rounds.
static func measure(course: CourseData, level: StringName, rounds: int) -> Dictionary:
	var n := course.holes.size()
	var strokes := PackedInt32Array()
	strokes.resize(n * rounds)
	# High priority: Godot otherwise uses only one core in four.
	var group := WorkerThreadPool.add_group_task(func(i: int) -> void:
		strokes[i] = play_hole(course, course.holes[i % n], level, i), strokes.size(), -1, true)
	WorkerThreadPool.wait_for_group_task_completion(group)
	var out := { holes = [], by_par = {}, to_par = 0.0, par = 0, spread = 0.0, stuck = 0 }
	var totals := PackedFloat32Array()
	totals.resize(rounds)
	for h in n:
		var sum := 0.0
		for r in rounds:
			var over := strokes[r * n + h] - course.holes[h].par
			sum += over
			totals[r] += over
			out.stuck += int(strokes[r * n + h] >= 10)
		out.holes.append(snappedf(sum / rounds, 0.01))
		out.to_par += sum / rounds
		out.par += course.holes[h].par
		var key := str(course.holes[h].par)
		if not out.by_par.has(key):
			out.by_par[key] = []
		out.by_par[key].append(sum / rounds)
	for key: String in out.by_par:
		out.by_par[key] = snappedf(out.by_par[key].reduce(func(a: float, b: float) -> float: return a + b) / out.by_par[key].size(), 0.01)
	for t in totals:
		out.spread += pow(t - out.to_par, 2) / rounds
	out.spread = sqrt(out.spread)
	return out


static func play_hole(course: CourseData, hole: HoleData, level: StringName, seed_value: int) -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed_value, hole.number, level])
	var weather := WeatherState.new()
	weather.wind_from_deg = rng.randf_range(0.0, 360.0)
	var config := RoundConfig.new()
	config.holes = [hole.number]
	var p := RivalGolfer.player("r", "R", level, Color.WHITE)
	var rules := RoundRules.new()
	rules.start(course, [p] as Array[PlayerInfo], config)
	while rules.current_player() != "":
		var b: Dictionary = rules.balls.r
		var setup := Caddie.suggest(course, hole, b.pos, b.lie, weather, p)
		var plan := Caddie.predict(course, hole, b.pos, b.lie, setup, weather, p)
		var s := RivalGolfer.swing(level, Clubs.is_putter(setup.club_id), plan.target_power, rng)
		rules.apply_shot("r", BallPhysics.simulate(course, b.pos, BallPhysics.launch(s, setup, b.lie, p), setup.aim_deg, weather, course.pin_position(hole), rng.randi()))
	return rules.scores.r[hole.number]
