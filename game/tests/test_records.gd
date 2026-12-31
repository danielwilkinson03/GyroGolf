extends TestCase
## Round history, stats, personal bests, handicap, achievements and backups.

const HOME := "user://test_records"


func _records(clean := true) -> Records:
	if clean:
		_wipe(HOME)
		_wipe(Store.FOLDER)
		DirAccess.remove_absolute(Records.PROGRESS)
	var r := Records.new()
	r.courses_folder = HOME.path_join("courses")
	r.owner_id = "p0"
	add_child(r)
	return r


func _wipe(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for d in DirAccess.get_directories_at(path):
		_wipe(path.path_join(d))
	for f in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(f))
	DirAccess.remove_absolute(path)


## A round with these scores on par 4s of `length_m`, unless `pars` says otherwise.
func _round(at: int, scores: Array, more := {}) -> RoundRecord:
	var holes := []
	var mine := {}
	for i in scores.size():
		holes.append({ number = i + 1, par = more.pars[i] if more.has("pars") else 4, winner = "", length_m = more.get("length_m", 350.0) })
		mine[i + 1] = scores[i]
	var r := RoundRecord.read({
		version = 1, id = "%d-00ab" % at, at = at, course_id = more.get("course_id", "demo"), course_name = "Demo", me = "p1", difficulty = more.get("difficulty", &"normal"),
		stats = more.get("stats", {}), wind_ms = more.get("wind_ms", 3.0),
		card = { format = more.get("format", &"stroke"), holes = holes, rows = [{ id = "p1", name = "Alex", color = Color.WHITE, scores = mine, picked_up = more.get("picked_up", []), mulligans = more.get("mulligans", 0), members = more.get("members", []) }], leader = "p1", summary = "" },
	})
	return r


func _filled(n: int, value: int) -> Array:
	var out := []
	out.resize(n)
	out.fill(value)
	return out


func _stats(more := {}) -> Dictionary:
	return { strokes = 4, holed = true, putts = 2, fairway = 1, green = true, penalties = 0, sand = false, drive_m = 200.0, putt_m = 1.0, chip_m = 0.0, near_m = -1.0, replayed = false }.merged(more, true)


# --- Following a round ---

## One hole by hand: tee shot in the water (1 penalty), a second into a bunker, out onto the green,
## two putts. Par 4, 6 strokes.
func _play_hole(rec: RoundRecorder, twice := false) -> Dictionary:
	var pin := Vector3(0, 0, -300)
	var out := {}
	var shots := [
		[1, Surface.TEE, Vector3.ZERO, ShotResult.WATER, Surface.WATER, 2, 1, Surface.ROUGH],
		[3, Surface.ROUGH, Vector3(0, 0, -150), ShotResult.REST, Surface.BUNKER, 3, 0, Surface.BUNKER],
		[4, Surface.BUNKER, Vector3(0, 0, -280), ShotResult.REST, Surface.GREEN, 4, 0, Surface.GREEN],
		[5, Surface.GREEN, Vector3(0, 0, -294), ShotResult.REST, Surface.GREEN, 5, 0, Surface.GREEN],
		[6, Surface.GREEN, Vector3(0, 0, -298), ShotResult.HOLED, Surface.GREEN, 6, 0, Surface.GREEN]]
	for s: Array in shots:
		for i in 2 if twice else 1:
			var turn := { player_id = "p1", stroke = s[0], lie = s[1], ball = s[2], pin = pin }
			rec.handle_event(&"turn", turn)
			rec.handle_event(&"turn", turn)
			var shot := ShotResult.new()
			shot.outcome = s[3]
			shot.end_surface = s[4]
			shot.end = pin if s[3] == ShotResult.HOLED else Vector3(0, 0, -200)
			shot.total_m = 200.0
			rec.handle_event(&"shot", { player_id = "p1", shot = shot.to_dict() })
			rec.handle_event(&"shot", { player_id = "p2", shot = shot.to_dict() })
			out = rec.handle_event(&"outcome", { player_id = "p1", strokes = s[5], penalty = s[6], lie = s[7], done = s[3] == ShotResult.HOLED })
	return out


func _start(rec: RoundRecorder, index := 0, id := "1000-00aa") -> void:
	var p := PlayerInfo.new()
	p.id = "p1"
	rec.me = "p1"
	rec.handle_event(&"round", { id = id, course_id = "demo", course_name = "Demo", config = {}, weather = {}, players = [p.to_dict()] })
	var h := HoleData.new()
	h.number = index + 1
	h.tees = PackedVector2Array([Vector2.ZERO])
	h.pin = Vector2(0, -300)
	h.line = PackedVector2Array([Vector2.ZERO, h.pin])
	h.length_m = 300.0
	rec.handle_event(&"hole", { hole = h.to_dict(), index = index })


func test_a_hole_by_hand() -> void:
	for twice: bool in [false, true]:
		var rec := RoundRecorder.new()
		_start(rec)
		var s := _play_hole(rec, twice)
		check(s.strokes == 6 and s.putts == 2 and s.penalties == 1 and s.sand and s.holed, "counted, events twice %s: %s" % [twice, s])
		check(s.fairway == 0 and not s.green and s.drive_m == 0.0, "water is no fairway, no green in regulation, no drive")
		check_near(s.putt_m, 2.0, 0.001, "holed putt")


func test_gimmes_and_mulligans() -> void:
	var pin := Vector3(0, 0, -300)
	var rec := RoundRecorder.new()
	_start(rec)
	var play := func(stroke: int, lie: int, end_lie: int, gimme := false) -> Dictionary:
		rec.handle_event(&"turn", { player_id = "p1", stroke = stroke, lie = lie, ball = Vector3.ZERO, pin = pin })
		var shot := ShotResult.new()
		shot.end_surface = end_lie
		rec.handle_event(&"shot", { player_id = "p1", shot = shot.to_dict() })
		return rec.handle_event(&"outcome", { player_id = "p1", strokes = stroke + int(gimme), penalty = 0, lie = end_lie, done = gimme, gimme = gimme })
	play.call(1, Surface.TEE, Surface.FAIRWAY)
	play.call(2, Surface.FAIRWAY, Surface.GREEN)
	var s: Dictionary = play.call(3, Surface.GREEN, Surface.GREEN, true)
	check(s.strokes == 4 and s.putts == 2 and s.holed and s.putt_m == 0.0 and not s.replayed, "a given putt counts as one: %s" % s)
	check(Achievements.from_hole(s, 4) == ["par"], "and par is par")
	play.call(1, Surface.TEE, Surface.ROUGH)
	play.call(1, Surface.TEE, Surface.FAIRWAY)
	play.call(2, Surface.FAIRWAY, Surface.GREEN)
	s = play.call(3, Surface.GREEN, Surface.GREEN, true)
	check(s.strokes == 4 and s.fairway == 1 and s.replayed, "the shot taken back is forgotten: %s" % s)
	check(Achievements.from_hole(s, 4).is_empty(), "but earns nothing")
	_start(rec, 1)
	play.call(1, Surface.TEE, Surface.GREEN)
	check(play.call(2, Surface.GREEN, Surface.GREEN, true).strokes == 3, "holed out")
	check(rec.handle_event(&"outcome", { player_id = "p1", strokes = 1, penalty = 0, lie = Surface.GREEN, done = false, mulligan = true }).is_empty(), "a mulligan opens the hole again")
	s = play.call(2, Surface.GREEN, Surface.GREEN, true)
	check(s.strokes == 3 and s.putts == 2 and s.replayed, "the last putt counts once: %s" % s)
	_start(rec, 1, "1000-00ab")
	s = play.call(1, Surface.TEE, Surface.GREEN, true)
	check(s.strokes == 2 and s.green, "a tee shot next to the hole is a green in regulation, putt given or not: %s" % s)


func test_teams_and_mulligans_stay_out_of_your_figures() -> void:
	var fair := _round(1000, _filled(18, 5))
	var helped := _round(2000, _filled(18, 3), { mulligans = 2 })
	var team := _round(3000, _filled(18, 3), { members = [{ id = "p1", name = "Alex" }, { id = "p2", name = "Sam", scores = { 1: 4, 77: 3, 2: "x" }, picked_up = [1, 9] }], format = &"best_ball" })
	check(team.my_row().members[1].scores == { 1: 4 } and team.my_row().members[1].picked_up == [1], "a team mate's own card is kept, without the nonsense")
	ScorecardSheet.table(team.card).free()
	var second := team.to_dict()
	second.me = "p2"
	check(RoundRecord.read(second).my_row().id == "p1" and RoundRecord.read(second).won() == false, "a team mate finds the team's row")
	var all: Array[RoundRecord] = [team, helped, fair]
	check(GolfStats.bests(all).score_18.value == 18.0, "personal bests")
	check(Handicap.differentials(all, &"normal").size() == 1, "handicap")
	check(GolfStats.summary(all).holes == 36, "averages leave out the team")
	check(not "under_par" in Achievements.from_round(all) and "round" in Achievements.from_round(all), "achievements")
	var rec := RoundRecorder.new()
	rec.me = "p1"
	rec.handle_event(&"round", { course_id = "demo", course_name = "Demo", config = { mode = &"range" }, weather = {}, players = [{ id = "p1" }] })
	check(rec.finish(fair.card, 1) == null, "practice is not a round")


func test_progress_survives_a_restart_and_a_new_round_does_not_inherit() -> void:
	var rec := RoundRecorder.new()
	_start(rec)
	_play_hole(rec)
	_start(rec, 1)
	_play_hole(rec)
	var again := RoundRecorder.new()
	again.from_dict(bytes_to_var(var_to_bytes(rec.to_dict())))
	_start(again, 1)
	var card := { format = &"stroke", rows = [{ id = "p1", name = "A", color = Color.WHITE, scores = { 1: 6, 2: 6 }, picked_up = [] }], holes = [{ number = 1, par = 4 }, { number = 2, par = 4 }] }
	check(again.finish(card, 1000).stats.size() == 2, "both holes known after resuming")
	_start(again, 0, "2000-00aa")
	check(again.finish(card, 1000).stats.is_empty(), "another round on the same course starts afresh")
	check(not _play_hole(again).replayed, "and its first stroke is no mulligan")


## Whole rounds by the automated player: what was recorded must agree with the scorecard.
func test_whole_rounds() -> void:
	for format: StringName in [&"stroke", &"match", &"stableford"]:
		var records := _records()
		var players: Array[PlayerInfo] = []
		for i in 2:
			var p := PlayerInfo.new()
			p.id = "p%d" % i
			players.append(p)
		var config := RoundConfig.new()
		config.format = format
		var bot := RoundBot.new()
		var card := await bot.play(self, DemoCourse.build(), players, config, WeatherState.new(), 1.0, records.handle_event)
		check(records.rounds.size() == 1, "%s: one round saved" % format)
		if records.rounds.is_empty():
			continue
		var r := records.rounds[0]
		check(r.my_row().total == card.rows.filter(func(row: Dictionary) -> bool: return row.id == "p0")[0].total, "same total")
		check(r.stats.size() + r.my_row().picked_up.size() >= r.played().size(), "%s: every finished hole is known: %s of %s" % [format, r.stats.size(), r.played().size()])
		for h: Dictionary in r.played():
			check(h.length_m > 90.0, "hole length")
		records.queue_free()
		await tree.process_frame
		var reopened := _records(false)
		check(reopened.rounds.size() == 1 and reopened.rounds[0].to_dict() == r.to_dict(), "the same after a restart")
		reopened.queue_free()
		await tree.process_frame


func test_the_same_result_twice_is_one_round() -> void:
	var records := _records()
	var card := { format = &"stroke", rows = [{ id = "p0", name = "A", color = Color.WHITE, scores = { 1: 6 }, picked_up = [] }], holes = [{ number = 1, par = 4 }] }
	var p := PlayerInfo.new()
	p.id = "p0"
	for id: String in ["1000-00aa", "1000-00aa", "2000-00aa"]:
		records.handle_event(&"round", { id = id, course_id = "demo", course_name = "Demo", config = {}, weather = {}, players = [p.to_dict()] })
		records.handle_event(&"round_over", card)
	check(records.rounds.size() == 2, "a reconnecting phone hears the result again, but the same score in a new round counts")
	records.handle_event(&"round", { id = 5, course_name = "Demo", config = {}, weather = {}, players = [p.to_dict()] })
	records.queue_free()


func test_a_paused_round_outlives_other_rounds() -> void:
	var records := _records()
	records.owner_id = "p1"
	var forward := func(id: String, index: int) -> void:
		var h := HoleData.new()
		h.number = index + 1
		h.tees = PackedVector2Array([Vector2.ZERO])
		h.pin = Vector2(0, -300)
		h.line = PackedVector2Array([Vector2.ZERO, h.pin])
		h.length_m = 300.0
		records.handle_event(&"round", { id = id, course_id = "demo", course_name = "Demo", config = {}, weather = {}, players = [{ id = "p1", difficulty = &"normal", level = &"amateur", tee_index = 0 }] })
		records.handle_event(&"hole", { hole = h.to_dict(), index = index })
	forward.call("1000-00aa", 0)
	_play_hole(records._recorder)
	records._keep_progress()
	forward.call("2000-00aa", 0)
	records.handle_event(&"round_over", { format = &"stroke", rows = [{ id = "p1", scores = { 1: 6 } }], holes = [{ number = 1, par = 4 }] })
	forward.call("1000-00aa", 1)
	records.handle_event(&"round_over", { format = &"stroke", rows = [{ id = "p1", scores = { 1: 6, 2: 5 } }], holes = [{ number = 1, par = 4 }, { number = 2, par = 4 }] })
	check(records.rounds.size() == 2 and records.round_by_id("1000-00aa").stats.has(1), "the first hole is still known")
	check(Store.read(Records.PROGRESS).is_empty(), "nothing is left of finished rounds")
	for i in 9:
		forward.call("%d-00bb" % i, 0)
	check(Store.read(Records.PROGRESS).keys() == ["4-00bb", "5-00bb", "6-00bb", "7-00bb", "8-00bb"], "only the newest unfinished rounds are kept")
	records.queue_free()


func test_holes_won_without_playing() -> void:
	var given := _round(1, _filled(18, 4), { format = &"skins" })
	check(not given.is_whole() and GolfStats.bests([given]).is_empty() and GolfStats.summary([given]).holes == 0, "no best scores or averages")
	check(Handicap.differentials([given], &"normal").is_empty(), "no handicap")
	var got := Achievements.from_round([given])
	check("round" in got and not "no_bogeys" in got and not "break_80" in got, "finishing counts, the scores don't: %s" % [got])
	var stats := {}
	for i in 18:
		stats[i + 1] = _stats()
	check(_round(1, _filled(18, 4), { format = &"skins", stats = stats }).is_whole(), "played holes do")
	check("round" in Achievements.from_round([_round(1, _filled(18, 6), { format = &"stableford", picked_up = [3] })]), "nor does picking up spoil finishing")


# --- Sums, worked out by hand ---

func test_stats_by_hand() -> void:
	# Pars 4 4 3 5. Scores 3 5 3 8: birdie, bogey, par, triple.
	var r := _round(1000, [3, 5, 3, 8], { pars = [4, 4, 3, 5], stats = {
		1: _stats({ strokes = 3, putts = 1, drive_m = 240.0 }),
		2: _stats({ strokes = 5, putts = 3, fairway = 0, drive_m = 200.0 }),
		3: _stats({ strokes = 3, putts = 1, fairway = -1, green = false, sand = true, drive_m = 0.0 }),
		4: _stats({ strokes = 8, putts = 2, fairway = 0, green = false, penalties = 2, drive_m = 0.0 }) } })
	var s := GolfStats.summary([r])
	check(s.birdies == 1 and s.bogeys == 1 and s.pars == 1 and s.doubles == 1 and s.eagles == 0, "score kinds")
	check_near(s.to_par, 3.0 * 18.0 / 4.0, 0.001, "3 over in 4 holes, per 18")
	check_near(s.putts, 7.0 * 18.0 / 4.0, 0.001, "7 putts in 4 holes")
	check_near(s.fairways, 1.0 / 3.0, 0.001, "1 fairway of 3")
	check_near(s.greens, 0.5, 0.001, "2 greens of 4")
	check_near(s.scrambles, 0.5, 0.001, "1 of 2 missed greens saved")
	check_near(s.sand_saves, 1.0, 0.001, "1 of 1 from sand")
	check_near(s.three_putts, 0.25, 0.001, "1 three-putt in 4")
	check_near(s.penalties, 9.0, 0.001, "2 penalties in 4 holes")
	check_near(s.drive_m, 220.0, 0.001, "drives in play")
	var none := GolfStats.summary([])
	check(none.holes == 0 and none.putts == -1.0, "nothing played yet")


func test_bests() -> void:
	var rounds: Array[RoundRecord] = [
		_round(3000, _filled(18, 5), { stats = { 1: _stats({ drive_m = 260.0, putt_m = 3.0 }) } }),
		_round(2000, _filled(18, 4), { stats = { 1: _stats({ drive_m = 230.0, putt_m = 9.0 }) } }),
		_round(1000, _filled(9, 5))]
	var b := GolfStats.bests(rounds)
	check(b.score_18 == { value = 0.0, id = "2000-00ab" } and b.score_9.value == 9.0, "best scores")
	check(b.drive == { value = 260.0, id = "3000-00ab" } and b.putt.value == 9.0, "longest shots")
	check(not b.has("near") and not b.has("putts_18"), "nothing made up")


## One hole of 350 m is 382.8 yd, so 18 of them are 6889.7 yd: rated 6889.7 / 220 + 40.9 = 72.217.
func test_handicap_by_hand() -> void:
	var rounds: Array[RoundRecord] = [_round(1000, _filled(18, 5)), _round(2000, _filled(18, 5))]
	rounds.reverse()
	var h := Handicap.of(rounds, &"normal")
	check(not h.ready and h.needed == 1, "3 rounds needed: %s" % h)
	rounds.push_front(_round(3000, _filled(18, 6)))
	h = Handicap.of(rounds, &"normal")
	# 90 - 72.217 = 17.783, the best of three, less 2.
	check(h.ready and is_equal_approx(h.value, 15.8), "three rounds: %s" % h)
	check(not Handicap.of(rounds, &"easy").ready, "Easy has its own")
	var nines: Array[RoundRecord] = []
	for i in 6:
		nines.append(_round(6000 - i, _filled(9, 5)))
	check(is_equal_approx(Handicap.of(nines, &"normal").value, 15.8), "six nines are three eighteens")
	var disaster := _filled(18, 5)
	disaster[0] = 40
	check_near(Handicap.differentials([_round(1, disaster)], &"normal")[0], 17.783 + 4.0, 0.01, "one hole counts at most 5 over")
	check(Handicap.differentials([_round(1, _filled(3, 5)), _round(1, _filled(18, 5), { format = &"match", picked_up = [2] }), _round(1, _filled(18, 5), { length_m = 0.0 })], &"normal").is_empty(), "short, given up and unmeasured rounds don't count")
	var many: Array[RoundRecord] = []
	for i in 30:
		# Newest first: 20 rounds of 90, then older ones of 72 that no longer count.
		many.append(_round(9000 - i, _filled(18, 5 if i < 20 else 4)))
	check(is_equal_approx(Handicap.of(many, &"normal").value, 17.8), "best 8 of the last 20: %s" % Handicap.of(many, &"normal"))
	check(Handicap.text(-1.25) in ["+1.2", "+1.3"] and Handicap.text(0.0) == "0.0", "plus handicaps")


func test_achievements() -> void:
	check(Achievements.from_hole(_stats({ strokes = 1, putts = 0, putt_m = 0.0, chip_m = 150.0, near_m = 0.0, drive_m = 0.0 }), 3) == ["eagle", "ace", "near"], "an ace is an eagle and no chip-in")
	check(Achievements.from_hole(_stats({ strokes = 6, putts = 3 }), 4).is_empty(), "nothing for a double bogey")
	check(Achievements.from_hole(_stats({ holed = false, strokes = 4 }), 4).is_empty(), "nor for picking up")
	var run := _filled(18, 4)
	run[3] = 3; run[4] = 3; run[5] = 3
	var got := Achievements.from_round([_round(1, run)])
	for id: String in ["round", "no_bogeys", "turkey", "break_80", "break_90", "break_100", "under_par"]:
		check(id in got, "%s for three under: %s" % [id, got])
	check(not "win" in got and not "rounds_10" in got and not "wind" in got, "not the others")
	check(not "break_100" in Achievements.from_round([_round(1, _filled(18, 3), { pars = _filled(18, 3) })]), "a par 3 course can't break 100")


func test_achievements_come_once() -> void:
	var records := _records()
	var heard := []
	records.told.connect(func(_name: StringName, data: Dictionary) -> void: heard.append(data.text))
	records._earn(["par", "birdie"])
	records._earn(["par"])
	check(heard == [ScoreWords.achievement(["par", "birdie"])], "told once: %s" % [heard])
	records.queue_free()
	await tree.process_frame
	var again := _records(false)
	check(again.earned.keys() == ["par", "birdie"], "and remembered")
	again.queue_free()


# --- Backup ---

func _some_history() -> Records:
	var records := _records()
	for i in 3:
		var r := _round(1000 + i, _filled(18, 4 + i), { stats = { 1: _stats() } })
		records.rounds.push_front(r)
	records._save_rounds()
	records._earn(["par"])
	var course := DemoCourse.build()
	course.id = "w123"
	CourseLibrary.write_file(course, records.courses_folder.path_join("w123.course"))
	return records


func test_backup_restores_into_a_fresh_install() -> void:
	var records := _some_history()
	var settings := GameSettings.new()
	settings.player.name = "Alex"
	settings.units = &"metres"
	settings.profile.calibrated = true
	settings.profile.full_omega = 17.5
	Store.save_piece("practice", { best = 12.5 })
	var made := await records.make_backup(settings.to_dict())
	check(made.error == "", made.error)
	var kept := "user://test_backup.gyrogolf"
	check(await records.copy_backup(made.path, kept), "copied")
	var before := records.rounds.map(func(r: RoundRecord) -> Dictionary: return r.to_dict())
	records.queue_free()
	await tree.process_frame

	var fresh := _records()
	check(fresh.rounds.is_empty() and fresh.earned.is_empty(), "nothing there yet")
	var got := await fresh.restore(kept)
	check(got.error == "" and got.rounds == 3 and got.courses == 1 and got.skipped == 0, "%s" % got)
	check(GameSettings.new().from_dict(Store.read(App.SETTINGS_PATH)).to_dict() == settings.to_dict(), "settings and the measured swing")
	check(fresh.rounds.map(func(r: RoundRecord) -> Dictionary: return r.to_dict()) == before, "the same rounds in the same order")
	check(Store.load_piece("practice") == { best = 12.5 }, "what other pieces saved")
	check(CourseLibrary.read_file(fresh.courses_folder.path_join("w123.course")) != null, "the course opens")
	got = await fresh.restore(kept)
	check(got.rounds == 0 and got.courses == 0 and fresh.rounds.size() == 3, "a second time adds nothing")
	fresh.queue_free()
	await tree.process_frame
	fresh = _records(false)
	check(fresh.rounds.size() == 3 and fresh.earned.has("par"), "still there after a restart")
	fresh.queue_free()


func test_damaged_and_hostile_backups_change_nothing() -> void:
	var records := _some_history()
	var made := await records.make_backup(GameSettings.new().to_dict())
	var good := FileAccess.get_file_as_bytes(made.path)
	var before := [records.rounds.size(), records.earned.duplicate()]
	var bad := "user://test_bad.gyrogolf"
	var files := { "empty" = PackedByteArray(), "text" = "hello, this is not a backup at all, but it is long enough to look".to_utf8_buffer(), "short" = good.slice(0, good.size() / 2) }
	var flipped := good.duplicate()
	flipped[good.size() / 3] ^= 1
	files["one bit"] = flipped
	var newer := good.duplicate()
	newer.encode_u32(8, 99)
	files["newer"] = newer
	# Files made on purpose, with a correct checksum.
	files["huge index"] = _sealed(var_to_bytes({}), 0x7fffffff)
	files["no index"] = _sealed(var_to_bytes([1, 2]))
	files["size past the end"] = _forged({ "settings": var_to_bytes({}) }, 1 << 19)
	files["negative size"] = _forged({ "settings": var_to_bytes({}) }, -5)
	files["not a dictionary"] = _forged({ "earned": var_to_bytes("x") })
	files["odd settings"] = _forged({ "settings": var_to_bytes({ effects_volume = NAN }) })
	files["round without a card"] = _forged({ "rounds/1-00ab": var_to_bytes({ version = 1, id = "1-00ab" }) })
	var climbing := records.rounds[0].to_dict()
	climbing.id = "../../settings"
	files["round that climbs out"] = _forged({ "rounds/1-00ab": var_to_bytes(climbing) })
	for name: String in files:
		_write(bad, files[name])
		var got := await records.restore(bad)
		check(got.error != "", "%s is refused" % name)
		check([records.rounds.size(), records.earned] == before, "%s changes nothing" % name)
	_write(bad, _forged({ "courses/../../settings": good.slice(0, 200), "courses/w999": good.slice(0, 200), "something new": var_to_bytes({}) }))
	var odd := await records.restore(bad)
	check(odd.error == "" and odd.skipped == 2 and odd.courses == 0, "bad courses are left out: %s" % odd)
	_write(bad, _forged({ "others/practice": var_to_bytes({ best = INF }), "courses/demo": good.slice(0, 200) }))
	odd = await records.restore(bad)
	check(odd.error == "" and odd.left_out == PackedStringArray(["practice"]) and odd.skipped == 1, "an odd piece doesn't cost the rest: %s" % odd)
	check(Store.load_piece("practice").is_empty(), "and isn't kept")
	_write(bad, good)
	records.rounds.clear()
	check((await records.restore(bad, func() -> bool: return false)).error == Records.IN_USE and records.rounds.is_empty(), "not over a round that has started")
	check((await records.restore("user://no such file")).error != "", "missing file")
	records.queue_free()


## Random damage inside the parts, under a correct checksum, must never crash or slip something odd in.
func test_scrambled_backups() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var round_bytes := var_to_bytes(_round(1000, _filled(18, 4), { stats = { 1: _stats() } }).to_dict())
	var opened := 0
	for i in 400:
		var b := round_bytes.duplicate()
		for k in rng.randi_range(1, 4):
			# Kinds and lengths are where decoding can go wrong; they are whole 4-byte numbers.
			b[rng.randi_range(0, b.size() / 4 - 1) * 4] = rng.randi_range(0, 40)
		var value: Variant = bytes_to_var(b)
		var r := RoundRecord.read(value) if value is Dictionary else null
		if r:
			opened += 1
			check(RoundRecord.is_valid_id(r.id) and RoundRecord.read(r.to_dict()).to_dict() == r.to_dict(), "what is accepted is clean")
			GolfStats.bests([r])
			GolfStats.summary([r])
			Handicap.of([r], r.difficulty)
			Achievements.from_round([r])
	check(opened > 20 and opened < 400, "some still open: %d" % opened)


func test_pieces_too_odd_to_restore_are_named() -> void:
	var records := _some_history()
	Store.save_piece("season", { points = NAN })
	Store.save_piece("swings", { much = PackedByteArray(range(256)) })
	var made := await records.make_backup(GameSettings.new().to_dict())
	check(made.error == "" and ScoreWords.left_out(made.left_out) == " Your season couldn't be included.", "%s" % made)
	check((await records.restore(made.path)).error == "", "the rest can be restored")
	records.queue_free()


func test_a_flood_of_rounds_is_cut_short() -> void:
	var records := _records()
	var files := {}
	for i in Backup.MAX_ROUNDS + 500:
		files["rounds/%d" % i] = var_to_bytes(_round(i, [4]).to_dict())
	_write("user://test_bad.gyrogolf", _forged(files))
	var start := Time.get_ticks_msec()
	var got := await records.restore("user://test_bad.gyrogolf")
	check(got.error == "" and records.rounds.size() == Backup.MAX_ROUNDS, "%s" % got)
	check(Time.get_ticks_msec() - start < 20000, "in reasonable time")
	records.queue_free()


func test_a_full_phone_is_no_success() -> void:
	var records := _some_history()
	var made := await records.make_backup(GameSettings.new().to_dict())
	# A folder in the way makes the write fail, as a full phone would.
	var blocker := Store.FOLDER.path_join("records.dat.new")
	DirAccess.make_dir_recursive_absolute(blocker)
	check((await records.restore(made.path)).error != "", "told that not all was saved")
	DirAccess.remove_absolute(blocker)
	records.queue_free()


func test_hostile_settings_are_tamed() -> void:
	var s := GameSettings.new()
	s.player.name = "A" .repeat(500)
	s.player.level = &"giant"
	s.effects_volume = 900.0
	s.profile.full_omega = 0.0
	s.units = &"cubits"
	s.last_round.format = &"nonsense"
	var got: GameSettings = GameSettings.new().from_dict(Backup._check_settings(s.to_dict()))
	check(got.player.name.length() <= 16 and got.player.level == &"amateur" and got.effects_volume == 1.0, "player and sound")
	check(got.profile.full_omega >= 5.0 and got.units == &"yards" and got.last_round.format == &"stroke", "swing, units and format")


func _write(path: String, bytes: PackedByteArray) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()


func _forged(files: Dictionary, claimed := 0) -> PackedByteArray:
	var index := []
	var body := PackedByteArray()
	for name: String in files:
		index.append([name, claimed if claimed else files[name].size()])
		body.append_array(files[name])
	return _sealed(var_to_bytes({ files = index }), 0, body)


func _sealed(head: PackedByteArray, claimed := 0, body := PackedByteArray()) -> PackedByteArray:
	var out := "GYROGOLF".to_ascii_buffer()
	out.resize(16)
	out.encode_u32(8, 1)
	out.encode_u32(12, claimed if claimed else head.size())
	out.append_array(head)
	out.append_array(body)
	var sum := HashingContext.new()
	sum.start(HashingContext.HASH_SHA256)
	sum.update(out)
	out.append_array(sum.finish())
	return out


# --- Words and the picture ---

func test_words() -> void:
	check(ScoreWords.best("score_18", -2.0, &"yards") == "-2" and ScoreWords.best("drive", 250.0, &"yards") == "273 yd", "bests")
	check(ScoreWords.percent(-1.0) == "–" and ScoreWords.percent(0.333) == "33%", "parts")
	var r := _round(1000, _filled(18, 3), { stats = { 1: _stats({ drive_m = 250.0 }) } })
	check(ScoreWords.news(["score_18", "drive"], r, &"yards") == "New personal best: best 18 holes: -18, longest drive: 273 yd", ScoreWords.news(["score_18", "drive"], r, &"yards"))
	check(ScoreWords.news([], r, &"yards") == "", "nothing new")
	check(ScoreWords.achievement(["par"]) == "Achievement: Par for the course. Make a par.", ScoreWords.achievement(["par"]))
	for values: Array in [[0.0], [3.0, 30.0], [-4.0, 12.0], [40.0, 41.0], [0.0, 162.0]]:
		var s := ScoreChart.scale_for(PackedFloat32Array(values))
		check(s.low <= values.min() and s.high >= values.max() and (s.high - s.low) / s.step <= 6.0, "scale for %s: %s" % [values, s])


func test_picture_fits() -> void:
	for n: int in [3, 18]:
		var r := _round(1000, _filled(n, 5))
		for i in 12:
			var row: Dictionary = r.card.rows[0].duplicate(true)
			row.id = "x%d" % i
			row.name = "WWWWWWWWWWWWWWWW"
			r.card.rows.push_front(row)
		r.course_name = "The Royal and Ancient Championship Links at Example Head, Old Course"
		var picture := ScorecardPicture.layout(r, &"yards")
		add_child(picture)
		await tree.process_frame
		await tree.process_frame
		check(picture.size.x == ScorecardPicture.WIDTH, "%d holes fit the width: %s" % [n, picture.size])
		check(picture.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return l.text == "Alex"), "your own row is always in it")
		for c: ScoreCell in picture.find_children("*", "Control", true, false).filter(func(c: Node) -> bool: return c is ScoreCell):
			check(c.text_fits(), "score fits")
		picture.free()


# --- Rounds that don't count, and starting over ---

func _play_round(records: Records, id: String, config := {}, during := Callable()) -> void:
	var h := HoleData.new()
	h.number = 1
	h.tees = PackedVector2Array([Vector2.ZERO])
	h.pin = Vector2(0, -300)
	h.line = PackedVector2Array([Vector2.ZERO, h.pin])
	h.length_m = 300.0
	records.handle_event(&"round", { id = id, course_id = "demo", course_name = "Demo", config = config, weather = {}, players = [{ id = "p1", difficulty = &"normal", level = &"amateur", tee_index = 0 }] })
	records.handle_event(&"hole", { hole = h.to_dict(), index = 0 })
	if during.is_valid():
		during.call()
	# An ace.
	records.handle_event(&"turn", { player_id = "p1", stroke = 1, lie = Surface.TEE, ball = Vector3.ZERO, pin = Vector3(0, 0, -300) })
	var shot := ShotResult.new()
	shot.outcome = ShotResult.HOLED
	shot.end = Vector3(0, 0, -300)
	records.handle_event(&"shot", { player_id = "p1", shot = shot.to_dict() })
	records.handle_event(&"outcome", { player_id = "p1", strokes = 1, penalty = 0, lie = Surface.GREEN, done = true })


func _end_round(records: Records) -> void:
	records.handle_event(&"round_over", { format = &"stroke", rows = [{ id = "p1", scores = { 1: 1 } }], holes = [{ number = 1, par = 4 }] })


func test_a_round_that_does_not_count_leaves_no_trace() -> void:
	var records := _records()
	records.owner_id = "p1"
	var heard := []
	records.told.connect(func(_name: StringName, data: Dictionary) -> void: heard.append(data.text))
	_play_round(records, "1000-00aa", { counts = false })
	check(records.is_following() and not records.is_counting(), "chosen before the round")
	_end_round(records)
	check(records.rounds.is_empty() and records.earned.is_empty() and Store.read(Records.PROGRESS).is_empty(), "nothing kept")
	check(heard.size() == 1 and "didn't count" in heard[0], "said once: %s" % [heard])
	# Chosen from the pause menu, then left and resumed on a game that was closed in between.
	_play_round(records, "2000-00aa", {}, func() -> void: records.count_round(false))
	check(records.earned.is_empty(), "no achievements either")
	records.queue_free()
	await tree.process_frame
	records = _records(false)
	records.owner_id = "p1"
	_play_round(records, "2000-00aa")
	check(not records.is_counting(), "still left out after resuming")
	_end_round(records)
	_play_round(records, "2000-00aa")
	_end_round(records)
	check(records.rounds.is_empty(), "a phone that hears the end twice still leaves it out")
	_play_round(records, "3000-00aa", {}, func() -> void: records.count_round(false))
	records.count_round(true)
	_end_round(records)
	check(records.rounds.size() == 1 and records.earned.has("ace"), "switched back on, all of it counts")
	_play_round(records, "4000-00aa")
	check(records.is_counting(), "and the next round counts by itself")
	records.queue_free()


func test_choice_follows_a_restart_on_every_phone() -> void:
	for chosen: bool in [true, false]:
		var records := _records()
		records.owner_id = "p1"
		_play_round(records, "1000-00aa", { counts = not chosen }, func() -> void: records.count_round(chosen))
		var again := { id = "2000-00aa", restarts = "1000-00aa", course_id = "demo", course_name = "Demo", config = { counts = not chosen }, weather = {}, players = [{ id = "p1", difficulty = &"normal", level = &"amateur", tee_index = 0 }] }
		records.handle_event(&"round", again)
		check(records.is_counting() == chosen and Store.read(Records.PROGRESS).is_empty(), "restarted, counting %s" % chosen)
		again.id = "3000-00aa"
		again.restarts = ""
		records.handle_event(&"round", again)
		check(records.is_counting() == not chosen, "another round goes by its own setup")
		records.queue_free()
		await tree.process_frame


func test_leaving_a_round_out_takes_back_what_it_unlocked() -> void:
	var records := _records()
	records.owner_id = "p1"
	records._earn(["par"])
	_play_round(records, "1000-00aa")
	check(records.earned.has("ace"), "earned")
	records.queue_free()
	await tree.process_frame
	records = _records(false)
	records.owner_id = "p1"
	records.handle_event(&"round", { id = "1000-00aa", course_id = "demo", course_name = "Demo", config = {}, weather = {}, players = [{ id = "p1", difficulty = &"normal", level = &"amateur", tee_index = 0 }] })
	records.count_round(false)
	check(records.earned.keys() == ["par"] and Store.load_piece(Records.ACHIEVEMENTS).keys() == ["par"], "only what this round unlocked is gone: %s" % records.earned)
	records.queue_free()


func test_leaving_a_round_out_keeps_what_another_round_earned() -> void:
	var records := _records()
	records.owner_id = "p1"
	# The first round unlocks it, is left halfway, and another one with the same feat is finished.
	_play_round(records, "1000-00aa")
	_play_round(records, "2000-00aa")
	_end_round(records)
	records.handle_event(&"round", { id = "1000-00aa", course_id = "demo", course_name = "Demo", config = {}, weather = {}, players = [{ id = "p1", difficulty = &"normal", level = &"amateur", tee_index = 0 }] })
	records.count_round(false)
	check(records.earned.has("ace"), "the finished round earned it too")
	records.queue_free()


func test_restarts_a_phone_missed_and_what_they_unlocked() -> void:
	var records := _records()
	records.owner_id = "p1"
	_play_round(records, "1000-00aa")
	var again := func(id: String) -> void:
		records.handle_event(&"round", { id = id, restarts = "1000-00aa", course_id = "demo", course_name = "Demo", config = {}, weather = {}, players = [{ id = "p1", difficulty = &"normal", level = &"amateur", tee_index = 0 }] })
	again.call("2000-00aa")
	check(records.earned.has("ace"), "restarting keeps what was unlocked")
	records.count_round(false)
	check(records.earned.is_empty(), "leaving it out then takes that back too")
	# The third one never reached this phone.
	again.call("4000-00aa")
	check(not records.is_counting(), "the choice outlasts a missed restart")
	again.call("4000-00aa")
	check(not records.is_counting(), "and hearing about it again")
	records.count_round(true)
	check(records.earned.has("ace"), "counting it after all gives it back")
	records.queue_free()


func test_reset_leaves_out_unfinished_rounds() -> void:
	var records := _records()
	records.owner_id = "p1"
	_play_round(records, "1000-00aa")
	_play_round(records, "2000-00aa")
	check(records.reset() and records.earned.is_empty(), "reset")
	_end_round(records)
	check(records.rounds.is_empty() and records.earned.is_empty(), "the round being played brings nothing back")
	_play_round(records, "1000-00aa")
	_end_round(records)
	check(records.rounds.is_empty() and records.earned.is_empty(), "nor does one resumed later")
	records.queue_free()


func test_reset_stays_reset() -> void:
	var records := _some_history()
	var book := PracticeBook.new()
	book.days = { "2027-01-01": { course_name = "Demo", hole = 1, par = 4, best = { "Alex": 4 } } }
	book.contests = { "closest|demo|1": [{ name = "Alex", mark_m = 2.0, day = "2027-01-01" }] }
	book._save()
	check(records.reset() and book.reset(), "saved")
	check(records.rounds.is_empty() and records.earned.is_empty() and book.days.is_empty() and book.contests.is_empty(), "empty at once")
	records.queue_free()
	book.free()
	await tree.process_frame
	records = _records(false)
	book = PracticeBook.new()
	check(records.rounds.is_empty() and records.earned.is_empty() and book.days.is_empty() and book.contests.is_empty(), "and after a restart")
	check(FileAccess.file_exists(records.courses_folder.path_join("w123.course")), "courses stay")
	records._earn(["par"])
	check(records.earned.has("par"), "achievements can be earned again")
	records.queue_free()
	book.free()
