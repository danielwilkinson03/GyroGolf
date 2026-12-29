extends TestCase
## Rules and scoring. The course here is flat and drawn by hand, so every drop has a known answer.
## Each hole runs north from its tee (z = 0) to its pin (z = -400), with a pond across it from
## z = -200 to -230, out of bounds from x = 50 and a bunker at z = -350.

const PARS: Array[int] = [4, 3, 5, 4]
const PIN := Vector3(0, 0, -400)


func _course() -> CourseData:
	var c := CourseData.new()
	c.cell = 100.0
	c.cols = 11
	c.rows = 11
	c.origin = Vector2(-500, -500)
	c.heights.resize(121)
	c.s_cols = 1000
	c.s_rows = 1000
	c.surfaces.resize(1000 * 1000)
	c.surfaces.fill(Surface.ROUGH)
	_paint(c, Rect2i(50, -500, 450, 1000), Surface.OUT)
	_paint(c, Rect2i(-20, -230, 40, 30), Surface.WATER)
	_paint(c, Rect2i(-60, -300, 30, 30), Surface.WOODS)
	_paint(c, Rect2i(-10, -355, 10, 10), Surface.BUNKER)
	_paint(c, Rect2i(-10, -410, 20, 20), Surface.GREEN)
	for i in PARS.size():
		var h := HoleData.new()
		h.number = i + 1
		h.par = PARS[i]
		h.tees = PackedVector2Array([Vector2.ZERO])
		h.pin = Vector2(PIN.x, PIN.z)
		h.line = PackedVector2Array([Vector2.ZERO, h.pin])
		c.holes.append(h)
	c.prepare()
	return c


func _paint(c: CourseData, r: Rect2i, surface: int) -> void:
	for z in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			c.surfaces[(z + 500) * c.s_cols + x + 500] = surface


func _round(format: StringName, ids: Array, holes := PackedInt32Array(), options := {}) -> RoundRules:
	var players: Array[PlayerInfo] = []
	for id: String in ids:
		var p := PlayerInfo.new()
		p.id = id
		p.name = id.to_upper()
		players.append(p)
	var config := RoundConfig.new()
	config.format = format
	config.holes = holes
	config.from_dict(options)
	var r := RoundRules.new()
	r.start(_course(), players, config)
	return r


## A straight shot along the ground plan from where the player's ball lies.
func _shot(r: RoundRules, id: String, end: Vector3, outcome := ShotResult.REST) -> Dictionary:
	var s := ShotResult.new()
	var start: Vector3 = r.balls[id].pos
	var steps := maxi(1, int(Heading.dist(start, end)))
	for i in steps + 1:
		s.points.append(start.lerp(end, float(i) / steps))
	s.outcome = outcome
	s.end = end
	s.end_surface = r.course.surface_at(end.x, end.z)
	return r.apply_shot(id, s)


## Finishes the hole with these scores, playing in turn; 0 = never holes out.
func _play(r: RoundRules, wanted: Dictionary) -> void:
	for i in 100:
		var id := r.current_player()
		if id == "":
			return
		if r.balls[id].strokes + 1 == wanted[id]:
			_shot(r, id, PIN, ShotResult.HOLED)
		else:
			_shot(r, id, Vector3(0, 0, -100))


func _play_round(r: RoundRules, holes: Array) -> void:
	for i in holes.size():
		_play(r, holes[i])
		if i < holes.size() - 1:
			check(r.next_hole(), "round goes on after hole %d" % (i + 1))


func _row(r: RoundRules, id: String) -> Dictionary:
	for row: Dictionary in r.scorecard().rows:
		if row.id == id:
			return row
	return {}


# --- Turn order ---

func test_turn_order_and_honours() -> void:
	var r := _round(&"stroke", ["a", "b", "c"])
	check(r.current_player() == "a", "first listed tees off first")
	_shot(r, "a", Vector3(0, 0, -150))
	check(r.current_player() == "b", "everyone tees off before second shots")
	_shot(r, "b", Vector3(0, 0, -100))
	_shot(r, "c", Vector3(0, 0, -190))
	check(r.current_player() == "b", "farthest from the hole plays")
	_shot(r, "b", Vector3(0, 0, -390))
	check(r.current_player() == "a", "then the next farthest")
	_play(r, { a = 5, b = 4, c = 4 })
	r.next_hole()
	check(r.honours == ["b", "c", "a"], "lowest score has the honour, level players keep their order: %s" % [r.honours])
	check(r.current_player() == "b", "honour tees off first")
	_play(r, { a = 3, b = 3, c = 3 })
	r.next_hole()
	check(r.current_player() == "b", "honour is kept after a tie")


# --- Penalties ---

func test_water_drops_where_it_crossed() -> void:
	var r := _round(&"stroke", ["a"])
	_shot(r, "a", Vector3(0, 0, -150))
	var out := _shot(r, "a", Vector3(0, 0, -215), ShotResult.WATER)
	check(out.penalty == 1 and out.strokes == 3, "one penalty stroke: %s" % out)
	check(out.lie == Surface.ROUGH and not out.done, "dry lie")
	check(out.pos.z > -200.0 and out.pos.z < -195.0, "just short of the pond: %s" % out.pos)
	check("water" in out.message and "dropped" in out.message, out.message)


func test_water_rolling_back_in_drops_on_the_far_bank() -> void:
	# It last crossed the edge on the far side, so sideways relief is there.
	var r := _round(&"stroke", ["a"])
	_shot(r, "a", Vector3(0, 0, -150))
	var s := ShotResult.new()
	s.points = PackedVector3Array([Vector3(0, 0, -150), Vector3(0, 0, -232), Vector3(0, 0, -225)])
	s.outcome = ShotResult.WATER
	s.end = s.points[-1]
	var out := r.apply_shot("a", s)
	check(out.pos.z < -231.0 and out.pos.z > -235.0, "on the bank it rolled off: %s" % out.pos)
	check(Heading.dist(out.pos, PIN) >= Heading.dist(Vector3(0, 0, -232), PIN) - 0.01, "no nearer the hole")


func test_water_against_the_green_drops_behind_the_pond() -> void:
	# The far bank is all green, where a ball is never dropped.
	var r := _round(&"stroke", ["a"])
	_paint(r.course, Rect2i(-100, -240, 200, 10), Surface.GREEN)
	_shot(r, "a", Vector3(0, 0, -150))
	var s := ShotResult.new()
	s.points = PackedVector3Array([Vector3(0, 0, -150), Vector3(0, 0, -232), Vector3(0, 0, -225)])
	s.outcome = ShotResult.WATER
	s.end = s.points[-1]
	var out := r.apply_shot("a", s)
	check(out.pos.z > -200.0 and out.pos.z < -195.0, "straight back over the water: %s" % out.pos)


func test_out_of_bounds() -> void:
	var r := _round(&"stroke", ["a"])
	var out := _shot(r, "a", Vector3(100, 0, -200), ShotResult.OUT)
	check(out.penalty == 2 and out.strokes == 3, "two strokes and a drop: %s" % out)
	check(out.pos.x < 50.0 and out.pos.x > 40.0 and absf(out.pos.z + 100.0) < 6.0, "by where it went out: %s" % out.pos)
	check(Heading.dist(out.pos, PIN) >= Heading.dist(Vector3(50, 0, -100), PIN) - 1.5, "no nearer the hole")
	var spot: Vector3 = out.pos
	out = _shot(r, "a", spot + Vector3(20, 0, -10), ShotResult.OUT)
	check(out.penalty == 1 and out.pos == spot and out.strokes == 5, "a short shot is played again for one: %s" % out)
	check("same spot" in out.message, out.message)


func test_sideways_out_of_bounds_is_replayed() -> void:
	var out := _shot(_round(&"stroke", ["a"]), "a", Vector3(70, 0, -28), ShotResult.OUT)
	check(out.penalty == 1 and out.pos == Vector3.ZERO, "no two-stroke drop for no progress: %s" % out)


func test_over_the_green_into_water_drops_on_that_bank() -> void:
	var r := _round(&"stroke", ["a"])
	_paint(r.course, Rect2i(-100, -460, 200, 40), Surface.WATER)
	_shot(r, "a", Vector3(0, 0, -250))
	var out := _shot(r, "a", Vector3(0, 0, -440), ShotResult.WATER)
	check(out.pos.z > -421.0 and out.pos.z < -418.0, "not across the pond: %s" % out.pos)


func test_tee_shot_replayed_from_the_tee() -> void:
	var r := _round(&"stroke", ["a", "b"])
	var out := _shot(r, "a", Vector3(60, 0, 20), ShotResult.OUT)
	check(out.penalty == 1 and out.lie == Surface.TEE, "backwards out of bounds: tee it up again: %s" % out)
	check(r.current_player() == "b", "after the others have teed off")
	_shot(r, "b", Vector3(0, 0, -150))
	check(r.current_player() == "a", "then from the tee, farthest away")


func test_unplayable() -> void:
	var r := _round(&"stroke", ["a"])
	check(r.take_drop("a").is_empty(), "not before the tee shot")
	check(r.take_drop("nobody").is_empty(), "not for a stranger")
	_shot(r, "a", Vector3(-45, 0, -285))
	check(r.balls.a.lie == Surface.WOODS, "trees can be played from")
	var out := r.take_drop("a")
	check(out.penalty == 1 and out.strokes == 2 and out.lie == Surface.ROUGH, "out of the trees for one: %s" % out)
	check(Heading.dist(out.pos, PIN) > Heading.dist(Vector3(-45, 0, -285), PIN), "straight back, not nearer")


func test_unplayable_in_a_bunker_costs_two() -> void:
	var r := _round(&"stroke", ["a"])
	_shot(r, "a", Vector3(-5, 0, -350))
	var out := r.take_drop("a")
	check(out.penalty == 2 and out.strokes == 3 and out.lie == Surface.ROUGH and out.pos.z > -345.0, "behind the bunker: %s" % out)


func test_drops_keep_clear_of_trees() -> void:
	var r := _round(&"stroke", ["a"])
	r.course.trees = PackedFloat32Array([0, -190, 12, 8, 0])
	r.course.prepare()
	_shot(r, "a", Vector3(0, 0, -150))
	var out := _shot(r, "a", Vector3(0, 0, -215), ShotResult.WATER)
	check(Heading.dist(out.pos, Vector3(0, 0, -190)) >= 8.0, "outside the branches: %s" % out.pos)


func test_no_clear_ground_plays_again() -> void:
	var r := _round(&"stroke", ["a"])
	_shot(r, "a", Vector3(0, 0, -150))
	r.course.surfaces.fill(Surface.WOODS)
	_paint(r.course, Rect2i(-500, -230, 1000, 30), Surface.WATER)
	var out := _shot(r, "a", Vector3(0, 0, -215), ShotResult.WATER)
	check(out.pos == Vector3(0, 0, -150) and out.penalty == 1, "same spot: %s" % out)
	out = r.take_drop("a")
	check(out.is_empty() and r.balls.a.strokes == 3, "nothing charged when a drop can't help")
	_shot(r, "a", Vector3(0, 0, -180))
	out = r.take_drop("a")
	check(out.pos == Vector3(0, 0, -150) and out.penalty == 1 and out.strokes == 5, "back to where it was last played: %s" % out)


# --- Formats ---

func test_pick_up_at_the_limit() -> void:
	var r := _round(&"stroke", ["a", "b"])
	_play(r, { a = 0, b = 4 })
	check(r.scores == { a = { 1: 10 }, b = { 1: 4 } }, "the limit goes on the card: %s" % r.scores)
	check(_row(r, "a").picked_up == [1] and r.balls.a.picked_up, "marked as picked up")
	r.next_hole()
	r.balls.a.strokes = 8
	var out := _shot(r, "a", Vector3(0, 0, -215), ShotResult.WATER)
	check(out.done and out.strokes == 10, "a penalty can reach it too: %s" % out)
	out = r.pick_up("b")
	check(out.done and out.strokes == 10 and r.hole_complete(), "giving up counts as the limit: %s" % out)
	check(r.pick_up("b").is_empty(), "only once")
	r = _round(&"stroke", ["a"], [1])
	r.config.max_strokes = RoundConfig.NO_LIMIT
	check(r.pick_up("a").strokes == r.hole().par * 2, "without a limit it is double par: %s" % r.scores)


func test_stroke_play() -> void:
	var r := _round(&"stroke", ["a", "b", "c"])
	_play(r, { a = 4, b = 5, c = 5 })
	var card := r.scorecard()
	check(card.leader == "a" and card.summary == "A leads by 1 stroke" and not card.finished, card.summary)
	check(card.rows.map(func(x: Dictionary) -> int: return x.position) == [1, 2, 2], "shared second place")
	r.next_hole()
	_play_round(r, [{ a = 3, b = 2, c = 4 }, { a = 5, b = 5, c = 5 }, { a = 4, b = 3, c = 4 }])
	card = r.scorecard()
	check(card.finished and not r.next_hole(), "over after the last hole")
	check(card.leader == "b" and card.rows[0].total == 15 and card.rows[0].to_par == -1, "best first: %s" % card)
	check(card.summary == "B wins by 1 stroke", card.summary)
	check(card.holes[2] == { number = 3, par = 5, winner = "" }, "holes with par")


func test_stroke_play_tie_and_solo() -> void:
	var r := _round(&"stroke", ["a", "b"], [1])
	_play(r, { a = 5, b = 5 })
	var card := r.scorecard()
	check(card.leader == "" and card.summary == "A and B tie at 1 over par", card.summary)
	r = _round(&"stroke", ["a"], [1])
	_play(r, { a = 3 })
	card = r.scorecard()
	check(card.leader == "a" and card.summary == "1 under par", card.summary)


func test_stableford() -> void:
	var r := _round(&"stableford", ["a", "b"])
	_play_round(r, [{ a = 3, b = 4 }, { a = 1, b = 0 }, { a = 6, b = 7 }, { a = 0, b = 2 }])
	# a: birdie 3, hole in one 4, bogey 1, nothing 0. b: par 2, nothing, nothing, eagle 4.
	check(_row(r, "a").points == 8 and _row(r, "b").points == 6, "points: %s" % [r.scorecard().rows])
	check(r.scores.b[2] == 5 and r.scores.b[3] == 7, "picked up once no points are left: %s" % r.scores)
	check(r.scorecard().summary == "A wins with 8 points", r.scorecard().summary)


func test_match_play() -> void:
	var r := _round(&"match", ["a", "b"])
	_play(r, { a = 4, b = 4 })
	check(r.scorecard().summary == "All square, 3 to play" and r.scorecard().leader == "", r.scorecard().summary)
	r.next_hole()
	_play(r, { a = 3, b = 0 })
	check(r.balls.b.picked_up and r.scores.b[2] == 4, "out of the hole once it can't be tied: %s" % r.scores)
	check(r.scorecard().summary == "A is 1 up, 2 to play" and r.scorecard().holes[1].winner == "a", r.scorecard().summary)
	r.next_hole()
	check(r.current_player() == "a", "winner has the honour")
	_play(r, { a = 4, b = 5 })
	var card := r.scorecard()
	check(card.finished and card.summary == "A wins 2 & 1" and card.rows[0].points == 2, card.summary)
	check(not r.next_hole(), "the match stops when it is won")


func test_match_play_last_hole() -> void:
	var r := _round(&"match", ["a", "b"], [1, 2])
	_play_round(r, [{ a = 4, b = 3 }, { a = 3, b = 3 }])
	check(r.scorecard().finished and r.scorecard().summary == "B wins 1 up", r.scorecard().summary)
	r = _round(&"match", ["a", "b"], [1, 2])
	_play_round(r, [{ a = 4, b = 3 }, { a = 2, b = 3 }])
	check(r.scorecard().finished and r.scorecard().summary == "Match tied", r.scorecard().summary)
	r = _round(&"match", ["a", "b"], [1])
	_play(r, { a = 0, b = 0 })
	check(r.scorecard().summary == "Match tied", "nobody holed out: " + r.scorecard().summary)


func test_match_play_for_three() -> void:
	var r := _round(&"match", ["a", "b", "c"])
	_play_round(r, [{ a = 3, b = 4, c = 5 }, { a = 3, b = 3, c = 4 }, { a = 5, b = 4, c = 5 }])
	check(r.scorecard().summary == "A and B are level, 1 to play", r.scorecard().summary)


func test_skins_carry_over() -> void:
	var r := _round(&"skins", ["a", "b", "c"])
	_play(r, { a = 4, b = 4, c = 5 })
	check(r.scorecard().summary == "No skins won. The next hole is worth 2 skins", r.scorecard().summary)
	r.next_hole()
	_play(r, { a = 3, b = 3, c = 2 })
	check(_row(r, "c").points == 2 and r.scorecard().holes[1].winner == "c", "two skins at once")
	check(r.scorecard().summary == "C leads with 2 skins. The next hole is worth 1 skin", r.scorecard().summary)
	r.next_hole()
	_play_round(r, [{ a = 4, b = 5, c = 5 }, { a = 4, b = 4, c = 4 }])
	check(r.scorecard().finished and r.scorecard().summary == "C wins with 2 skins. 1 skin not won", r.scorecard().summary)


func test_messages() -> void:
	var r := _round(&"stroke", ["a"])
	check(_shot(r, "a", PIN, ShotResult.HOLED).message == "Hole in one!", "hole in one")
	r = _round(&"match", ["a", "b"])
	r.balls.a.strokes = 2
	r.balls.b.strokes = 3
	check(_shot(r, "a", PIN, ShotResult.HOLED).message == "Birdie! Wins the hole.", "wins against a ball that can't tie")
	check(r.hole_complete(), "so the hole ends at once")


func test_giving_up_the_hole() -> void:
	var r := _round(&"match", ["a", "b"])
	_shot(r, "a", Vector3(0, 0, -150))
	check(r.pick_up("b").message == "Picked up. A wins the hole", "conceded")
	check(r.hole_complete() and r.scorecard().holes[0].winner == "a", "hole over at once")
	check(r.scores == { a = { 1: 4 }, b = { 1: 6 } }, "sensible scores on the card: %s" % r.scores)
	r = _round(&"stableford", ["a"], [1])
	r.pick_up("a")
	check(_row(r, "a").points == 0 and _row(r, "a").to_par == 2, "no points, and no false under par")


# --- Mulligans, gimmes, flags, chosen holes ---

func test_mulligan() -> void:
	var r := _round(&"stroke", ["a", "b"], [], { mulligans = 2 })
	check(r.mulligan_for() == "" and r.take_mulligan("a").is_empty(), "nothing to take back yet")
	_shot(r, "a", Vector3(0, 0, -215), ShotResult.WATER)
	check(r.mulligan_for() == "a" and r.mulligans_left("a") == 2, "a may play that again")
	check(r.take_mulligan("b").is_empty(), "b may not take back a's shot")
	var again := r.take_mulligan("a")
	check(again.mulligan and again.strokes == 0 and again.pos == Vector3.ZERO and again.penalty == 0, "taken: %s" % again)
	check(r.balls.a.strokes == 0 and r.balls.a.pos == Vector3.ZERO and r.current_player() == "a", "as if it never happened: %s" % r.balls.a)
	check(r.mulligan_for() == "" and r.mulligans_left("a") == 1, "one left, and nothing more to take back")
	_shot(r, "a", Vector3(0, 0, -150))
	_shot(r, "b", Vector3(0, 0, -100))
	check(r.mulligan_for() == "b" and r.take_mulligan("a").is_empty(), "too late once b has played")
	_shot(r, "b", Vector3(0, 0, -160))
	r.pick_up("a")
	check(r.mulligan_for() == "", "a pick-up can't be taken back")
	_shot(r, "b", PIN, ShotResult.HOLED)
	check(r.mulligan_for() == "", "nor a ball in the hole")
	r.next_hole()
	_shot(r, "b", Vector3(0, 0, -100))
	r.take_mulligan("b")
	_shot(r, "b", Vector3(0, 0, -100))
	r.take_mulligan("b")
	_shot(r, "b", Vector3(0, 0, -100))
	check(r.mulligan_for() == "" and _row(r, "b").mulligans == 2, "two for the whole round, and the card says so")
	check(_round(&"stroke", ["a"]).mulligans_left("a") == 0, "none unless chosen")


func test_mulligan_undoes_a_finished_hole() -> void:
	var r := _round(&"stableford", ["a"], [], { mulligans = 1 })
	for i in 4:
		_shot(r, "a", Vector3(0, 0, -100))
	_shot(r, "a", Vector3(0, 0, -300))
	check(r.hole_complete() and r.scorecard().mulligan_for == "a", "out of points, but one may be taken back")
	check(not r.take_mulligan("a").is_empty() and not r.hole_complete(), "the hole is open again")
	check(r.balls.a.strokes == 4 and r.scores.a.is_empty() and r.pickups.a.is_empty(), "with a clean card: %s" % r.scores)


func test_gimme() -> void:
	var r := _round(&"stroke", ["a"], [], { gimme_m = 1.5 })
	_shot(r, "a", Vector3(0, 0, -300))
	var out := _shot(r, "a", Vector3(0, 0, -398))
	check(not out.done and not out.gimme, "2 m is too far")
	out = _shot(r, "a", Vector3(0, 0, -399))
	check(out.done and out.gimme and out.strokes == 4 and out.penalty == 0, "1 m is given, for one more stroke: %s" % out)
	check(out.message == "Putt given. Par." and r.scores.a == { 1: 4 } and not r.balls.a.picked_up, out.message)
	r = _round(&"stroke", ["a"])
	check(not _shot(r, "a", Vector3(0, 0, -399.9)).done, "nothing is given unless chosen")
	r = _round(&"stroke", ["a"], [], { gimme_m = 1.5, max_strokes = 2 })
	_shot(r, "a", Vector3(0, 0, -300))
	check(_shot(r, "a", Vector3(0, 0, -399)).message.begins_with("Picked up"), "the stroke limit still holds")


func test_moved_flags() -> void:
	var r := _round(&"stroke", ["a", "b"], [], { pin_seed = 7 })
	# In these tests every hole shares one green, which keeps each flag at home.
	for other in r.course.holes.slice(1):
		other.pin = Vector2(200, 0)
	r._set_up.clear()
	var h := r.hole()
	check(h.pin != r.course.holes[0].pin and FlagPicker.suits(r.course, h.pin), "a new, fair flag: %s" % h.pin)
	check(h.line[-1] == h.pin and r.course.holes[0].line[-1] == r.course.holes[0].pin, "the line follows, the course is untouched")
	check(RoundRules.from_dict(r.course, r.to_dict()).hole().pin == h.pin, "the same after resuming")
	check(_round(&"stroke", ["a"]).hole().pin == r.course.holes[0].pin, "the course's own unless chosen")


func test_any_holes_in_any_order() -> void:
	var r := _round(&"stroke", ["a"], [4, 1, 3])
	check(r.hole().number == 4, "starts where chosen")
	_play_round(r, [{ a = 4 }, { a = 4 }, { a = 5 }])
	check(r.scores.a.keys() == [4, 1, 3] and r.scorecard().finished and _row(r, "a").to_par == 0, "in that order: %s" % r.scores)


# --- Teams ---

func test_scramble() -> void:
	var r := _round(&"scramble", ["a", "b"])
	var out := _shot(r, "a", Vector3(0, 0, -180))
	check(out.strokes == 1 and not out.done and r.current_player() == "b", "the partner plays too")
	check(r.other_balls("b") == { a = Vector3(0, 0, -180) } and r.balls.b.pos == Vector3.ZERO, "from the same tee")
	out = _shot(r, "b", Vector3(0, 0, -150))
	check(out.message == "Rough. Playing A's ball", out.message)
	check(r.balls.a.pos == r.balls.b.pos and r.balls.b.pos == Vector3(0, 0, -180) and r.balls.b.strokes == 1, "both go to the best ball, for one stroke")
	check(r.other_balls("a").is_empty(), "one spot, one ball")
	_shot(r, "a", Vector3(0, 0, -215), ShotResult.WATER)
	_shot(r, "b", Vector3(0, 0, -240))
	check(r.balls.a.strokes == 2 and r.balls.a.pos.z == -240.0, "a penalty on a ball that isn't used costs nothing")
	_shot(r, "a", Vector3(-5, 0, -352))
	_shot(r, "b", Vector3(0, 0, -345))
	check(r.balls.a.lie == Surface.ROUGH, "a good lie beats a slightly closer bunker")
	out = _shot(r, "a", PIN, ShotResult.HOLED)
	check(out.done and out.strokes == 4 and out.message == "Par." and r.hole_complete(), "holed: b can't do better: %s" % out)
	var card := r.scorecard()
	check(card.rows.size() == 1 and card.rows[0].name == "A & B" and card.rows[0].id == "a" and card.rows[0].scores == { 1: 4 }, "one card: %s" % card)
	check(card.summary == "level par" and card.rows[0].members.size() == 2, card.summary)


func test_scramble_teams() -> void:
	var r := _round(&"scramble", ["a", "b", "c", "d"], [1, 2], { teams = PackedInt32Array([0, 1, 0, 1]) })
	_play(r, { a = 4, b = 3, c = 4, d = 3 })
	check(r.scores == { a = { 1: 4 }, b = { 1: 3 }, c = { 1: 4 }, d = { 1: 3 } }, "scores: %s" % r.scores)
	check(r.scorecard().summary == "B & D lead by 1 stroke" and r.scorecard().leader == "b", r.scorecard().summary)
	r.next_hole()
	_play(r, { a = 3, b = 3, c = 3, d = 3 })
	check(r.scorecard().finished and r.scorecard().summary == "B & D win by 1 stroke", r.scorecard().summary)
	r = _round(&"scramble", ["a", "b", "c", "d"], [1], { teams = PackedInt32Array([0, 0, 0, 1]) })
	check(r.scorecard().rows.map(func(x: Dictionary) -> String: return x.name) == ["Team 1", "D"], "uneven teams have names")


func test_scramble_odd_moments() -> void:
	# A drop costs that player's ball a stroke, so a holed ball can still be beaten.
	var r := _round(&"scramble", ["a", "b"], [], { mulligans = 1, gimme_m = 1.0 })
	_shot(r, "a", Vector3(-45, 0, -285))
	r.pick_up("b")
	check(r.balls.b.lie == Surface.WOODS and not r.balls.b.picked_up, "b sat out one stroke only")
	check(not r.take_drop("a").is_empty() and r.current_player() == "a", "a drops and still plays: %s" % r.balls)
	check(not _shot(r, "a", PIN, ShotResult.HOLED).done and r.current_player() == "b", "b could still hole out for less")
	_shot(r, "b", PIN, ShotResult.HOLED)
	check(r.scores.a == { 1: 2 } and r.hole_complete(), "and does: %s" % r.scores)
	r.next_hole()
	_shot(r, "a", Vector3(0, 0, -150))
	_shot(r, "b", Vector3(0, 0, -120))
	check(not r.take_mulligan("b").is_empty() and r.balls.a.waiting and r.current_player() == "b", "a mulligan takes back the team's move too")
	_shot(r, "b", Vector3(0, 0, -399.5))
	check(r.hole_complete() and r.scores.a[2] == 2, "a close ball is given once everyone has played: %s" % r.scores)
	r.next_hole()
	r.pick_up("a")
	r.pick_up("b")
	check(r.hole_complete() and r.scores.a[3] == 10 and r.scorecard().rows[0].picked_up == [3], "the whole team gives up")
	r.next_hole()
	for i in 20:
		if not r.hole_complete():
			_shot(r, r.current_player(), Vector3(0, 0, -100))
	check(r.scores.b[4] == 10, "the stroke limit: %s" % r.scores)


func test_scramble_when_someone_leaves() -> void:
	var r := _round(&"scramble", ["a", "b", "c"])
	_shot(r, "a", Vector3(0, 0, -150))
	r.remove_player("b")
	check(r.current_player() == "c", "c still plays the stroke")
	r.remove_player("c")
	check(r.current_player() == "a" and r.balls.a.strokes == 1, "a isn't left waiting for nobody")
	_shot(r, "a", PIN, ShotResult.HOLED)
	check(r.scores.a == { 1: 2 }, "and finishes alone")


func test_best_ball() -> void:
	var r := _round(&"best_ball", ["a", "b", "c", "d"], [1, 2], { teams = PackedInt32Array([0, 0, 1, 1]) })
	_play(r, { a = 4, b = 5, c = 5, d = 0 })
	check(r.balls.b.picked_up and not r.balls.a.picked_up, "no need to finish once a partner did better")
	var card := r.scorecard()
	check(card.rows[0].scores == { 1: 4 } and card.rows[1].scores == { 1: 5 } and card.rows[0].picked_up.is_empty(), "the best score counts: %s" % [card.rows])
	check(card.summary == "A & B lead by 1 stroke", card.summary)
	r.next_hole()
	r.remove_player("a")
	r.pick_up("b")
	_play(r, { c = 3, d = 3 })
	card = r.scorecard()
	var row: Dictionary = card.rows[1]
	check(row.name == "B" and row.scores == { 1: 4, 2: 10 } and row.picked_up == [2], "a's score still counts after leaving, and giving up costs the limit: %s" % row)


func test_best_ball_keeps_the_score_of_someone_who_leaves() -> void:
	var r := _round(&"best_ball", ["a", "b", "c", "d"], [1], { teams = PackedInt32Array([0, 0, 1, 1]) })
	for id: String in ["a", "b", "c", "d"]:
		_shot(r, id, Vector3(0, 0, -150))
	_shot(r, "a", PIN, ShotResult.HOLED)
	check(r.balls.b.picked_up, "b picks up because of a")
	r.remove_player("a")
	check(r.scorecard().rows.any(func(x: Dictionary) -> bool: return x.name == "B" and x.scores == { 1: 2 }), "a's 2 still counts: %s" % [r.scorecard().rows])


func test_scramble_takes_a_given_ball_over_a_putt() -> void:
	var r := _round(&"scramble", ["a", "b"], [1], { gimme_m = 2.4 })
	_paint(r.course, Rect2i(-10, -399, 20, 9), Surface.FRINGE)
	_shot(r, "a", Vector3(0, 0, -398.1))
	_shot(r, "b", Vector3(0, 0, -409))
	check(r.hole_complete() and r.scores.a == { 1: 2 }, "the ball on the fringe is given: %s" % r.balls)


func test_mulligan_survives_someone_else_leaving() -> void:
	var r := _round(&"stroke", ["a", "b", "c"], [], { mulligans = 1 })
	_shot(r, "a", Vector3(0, 0, -100))
	r.remove_player("c")
	check(not r.take_mulligan("a").is_empty() and r.balls.keys() == ["a", "b"] and r.current_player() == "a", "and c stays gone")
	_shot(r, "b", Vector3(0, 0, -100))
	r.remove_player("b")
	check(r.mulligan_for() == "", "but not the shot of the one who left")


# --- Leaving, saving ---

func test_players_leaving() -> void:
	var r := _round(&"skins", ["a", "b", "c"])
	_play(r, { a = 3, b = 4, c = 4 })
	r.next_hole()
	r.remove_player("a")
	check(r.current_player() == "b" and r.players.size() == 2, "the round goes on")
	_play(r, { b = 3, c = 2 })
	var card := r.scorecard()
	check(card.rows.size() == 2 and _row(r, "c").points == 1, "a skin won by someone who left isn't won again: %s" % [card.rows])
	check(card.holes[0].winner == "", "and is shown as nobody's")
	r = _round(&"skins", ["a", "b", "c"], [1])
	for i in 3:
		_shot(r, r.current_player(), Vector3(0, 0, -100))
	_shot(r, "a", PIN, ShotResult.HOLED)
	r.remove_player("a")
	_shot(r, "b", PIN, ShotResult.HOLED)
	r.pick_up("c")
	check(_row(r, "b").points == 1, "leaving during a hole gives it up")
	r = _round(&"match", ["a", "b"])
	_play(r, { a = 4, b = 5 })
	r.next_hole()
	r.remove_player("a")
	_play(r, { b = 3 })
	check(r.scorecard().summary == "B wins, everyone else has left", r.scorecard().summary)
	check(r.next_hole(), "and may play on alone")


func test_resume_anywhere() -> void:
	for format: StringName in [&"stroke", &"match", &"skins", &"stableford", &"scramble", &"best_ball"]:
		var r := _round(format, ["a", "b"], [], { mulligans = 3, gimme_m = 0.5, pin_seed = 3, teams = PackedInt32Array([0, 1]) })
		_play(r, { a = 5, b = 4 })
		r.next_hole()
		_shot(r, "b", Vector3(0, 0, -150))
		_shot(r, "a", Vector3(0, 0, -100))
		var saved := r.to_dict()
		var bytes := var_to_bytes(saved)
		var copy := RoundRules.from_dict(r.course, bytes_to_var(bytes))
		_shot(r, "a", Vector3(0, 0, -300))
		check(var_to_bytes(saved) == bytes, "a save doesn't change as play goes on")
		check(copy.current_player() == "a" and copy.balls.a.strokes == 1, "back on the same shot")
		_shot(copy, "a", Vector3(0, 0, -300))
		for x: RoundRules in [r, copy]:
			_play(x, { a = 3, b = 3 })
			x.next_hole()
			_play(x, { a = 5, b = 4 })
		check(copy.scorecard() == r.scorecard() and copy.honours == r.honours, "%s ends the same" % format)


func test_resume_keeps_options() -> void:
	var r := _round(&"scramble", ["a", "b"], [3, 1], { mulligans = 2, gimme_m = 1.0 })
	_shot(r, "a", Vector3(0, 0, -150))
	r.take_mulligan("a")
	_shot(r, "a", Vector3(0, 0, -100))
	var copy := RoundRules.from_dict(r.course, bytes_to_var(var_to_bytes(r.to_dict())))
	check(copy.current_player() == "b" and copy.balls.a.waiting, "in the middle of the team's stroke")
	check(copy.mulligans_left("a") == 1 and copy.mulligan_for() == "a" and not copy.take_mulligan("a").is_empty(), "the last shot can still be taken back")
	check(copy.balls.a.strokes == 0 and copy.config.gimme_m == 1.0 and copy.hole().number == 3, "with the same options")


func test_older_saves_still_open() -> void:
	var r := _round(&"stroke", ["a", "b"])
	_play(r, { a = 5, b = 4 })
	r.next_hole()
	_shot(r, "b", Vector3(0, 0, -150))
	var d: Dictionary = bytes_to_var(var_to_bytes(r.to_dict()))
	for key: String in ["teams", "mulligans_used", "before"]:
		d.erase(key)
	for key: String in ["mulligans", "gimme_m", "pin_seed", "time_of_day", "teams", "own_wind_ms"]:
		d.config.erase(key)
	for id: String in d.balls:
		d.balls[id].erase("waiting")
		d.balls[id].erase("holed")
	var copy := RoundRules.from_dict(r.course, d)
	check(copy != null and copy.current_player() == "a" and copy.mulligan_for() == "", "a round saved by version 0.83 opens")
	_play(copy, { a = 4, b = 4 })
	check(copy.scores == { a = { 1: 5, 2: 4 }, b = { 1: 4, 2: 4 } }, "and plays on: %s" % copy.scores)


func test_damaged_saves_are_refused() -> void:
	var r := _round(&"stroke", ["a", "b"])
	check(RoundRules.from_dict(r.course, {}) == null, "empty")
	for key: String in ["players", "hole_numbers", "balls", "scores", "pickups", "honours"]:
		var d := r.to_dict()
		d[key] = d[key].duplicate()
		d[key].clear()
		check(RoundRules.from_dict(r.course, d) == null, "no " + key)
	for damage: Callable in [
		func(x: Dictionary) -> void: x.players = [1, 2],
		func(x: Dictionary) -> void: x.balls.a = {},
		func(x: Dictionary) -> void: x.balls.a.pos = "here",
		func(x: Dictionary) -> void: x.scores.a = 3,
		func(x: Dictionary) -> void: x.pickups.erase("a"),
		func(x: Dictionary) -> void: x.hole_index = 2,
		func(x: Dictionary) -> void: x.teams = 1,
	]:
		var broken := r.to_dict()
		damage.call(broken)
		check(RoundRules.from_dict(r.course, broken) == null, "broken inside")
	var d := r.to_dict()
	d.hole_numbers = PackedInt32Array([1, 17])
	check(RoundRules.from_dict(r.course, d) == null, "a hole that isn't on the course")


func test_bad_hole_list() -> void:
	check(_round(&"stroke", ["a"], [2, 99, 2, 1]).hole_numbers == PackedInt32Array([2, 1]), "unknown and repeated holes are left out")
	check(_round(&"stroke", ["a"], [99]).hole_numbers.size() == 4, "all holes when none are known")
	var r := _round(&"stroke", ["a"])
	check(r.hole_numbers.size() == 4 and r.config.holes.is_empty(), "\"all holes\" stays that way in the saved settings")


func test_front_tee_is_the_front_one() -> void:
	var h := HoleData.new()
	for count: Array in [[1, 0, 0], [2, 1, 1], [3, 1, 2], [6, 3, 5]]:
		h.tees.resize(count[0])
		check([h.tee_for(0), h.tee_for(1), h.tee_for(2)] == [0, count[1], count[2]], "%d tees" % count[0])
