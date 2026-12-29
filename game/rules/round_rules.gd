class_name RoundRules
extends RefCounted
## Turn order, penalties and scores for one round. No drawing, no waiting.
##
## Formats, all without handicaps:
## - stroke: fewest strokes.
## - stableford: points per hole, 2 for par, 1 more or less per stroke, never below 0.
## - match: the lowest score alone wins the hole; ends early once nobody can catch the leader.
##   Also works for 3 or 4 players: the lead is over whoever is second.
## - skins: the lowest score alone wins the hole's skin; a tie carries it to the next hole.
##
## Where the Rules of Golf give the player a choice of relief, the usual one is taken for them,
## so a penalty never stops play with a question.

## Two club-lengths, the Rules' sideways relief.
const SIDEWAYS_M := 2.3
## After out of bounds the ball may come this far sideways to find a clear spot (Model Local Rule E-5).
const OUT_SIDEWAYS_M := 50.0
## A shot that got less than this closer to the hole before going out is replayed for 1 stroke, not
## dropped for 2.
const OUT_MIN_GAIN_M := 50.0
## How far straight back from the hole to look for a clear spot.
const BACK_M := 150.0
const DROP_SURFACES: Array[int] = [Surface.ROUGH, Surface.FAIRWAY, Surface.TEE, Surface.FRINGE, Surface.DEEP_ROUGH]

## Tells this round from every other, also after it was saved and resumed. Set by Game.
var id := ""
var course: CourseData
var config: RoundConfig
var players: Array[PlayerInfo] = []
var hole_numbers := PackedInt32Array()
var hole_index := 0
## player id -> {pos: Vector3, lie: int, strokes: int, done: bool, picked_up: bool,
## from: Vector3, from_lie: int}. `from` is where the last stroke was played.
var balls := {}
## player id -> {hole number: strokes}. Players who left stay in here, so skins they won stay won.
var scores := {}
## player id -> [hole numbers they did not finish]. `scores` then holds what goes on the card.
var pickups := {}
## Player ids in the order they tee off on this hole.
var honours: Array[String] = []


func start(p_course: CourseData, p_players: Array[PlayerInfo], p_config: RoundConfig) -> void:
	course = p_course
	players = p_players.duplicate()
	config = p_config
	# The list may come from another phone or an older import of the course.
	for n in config.holes:
		if course.hole(n) and not hole_numbers.has(n):
			hole_numbers.append(n)
	if hole_numbers.is_empty():
		for h in course.holes:
			hole_numbers.append(h.number)
	for p in players:
		scores[p.id] = {}
		pickups[p.id] = []
		honours.append(p.id)
	_tee_off()


## Whether a round like this is kept to resume later.
func saves() -> bool:
	return true


## Whether the camera flies over each hole before play.
func flies_over() -> bool:
	return true


## Practice only: a new place to hit from (plain values, from PracticePanel). May change hole_index.
## False if nothing changes.
func set_spot(_args: Dictionary) -> bool:
	return false


## Who may take the last shot again now, "" for nobody. STUB: group 7.
func mulligan_for() -> String:
	return ""


## STUB: group 7.
func mulligans_left(_player_id: String) -> int:
	return 0


## Takes the last shot back. Returns the same as apply_shot, or {} if it isn't allowed. STUB: group 7.
func take_mulligan(_player_id: String) -> Dictionary:
	return {}


func hole() -> HoleData:
	return course.hole(hole_numbers[hole_index])


func player(id: String) -> PlayerInfo:
	for p in players:
		if p.id == id:
			return p
	return null


## Whose shot it is, or "" when everyone has finished the hole. Tee shots go in honour order, then
## the ball farthest from the hole plays.
func current_player() -> String:
	var best := ""
	var far := -1.0
	var pin := course.pin_position(hole())
	for id in honours:
		var b: Dictionary = balls[id]
		if b.done:
			continue
		if b.strokes == 0:
			return id
		var d := Heading.dist(b.pos, pin)
		if d > far:
			far = d
			best = id
	return best


## Records a shot. Returns {strokes, penalty, message, lie, pos, done}.
func apply_shot(player_id: String, shot: ShotResult) -> Dictionary:
	var b: Dictionary = balls[player_id]
	var penalty := 0
	var message := ""
	b.strokes += 1
	b.from = b.pos
	b.from_lie = b.lie
	match shot.outcome:
		ShotResult.HOLED:
			b.done = true
			b.pos = shot.end
			b.lie = shot.end_surface
			scores[player_id][hole().number] = b.strokes
			message = _holed_message(b.strokes, hole().par)
		ShotResult.WATER:
			penalty = _drop_or_replay(b, _last_point_off(shot, Surface.WATER), SIDEWAYS_M, 1)
			message = "In the water. " + _penalty_message(b, penalty)
		ShotResult.OUT:
			var crossed := _last_point_off(shot, Surface.OUT)
			var pin := course.pin_position(hole())
			if crossed.is_finite() and Heading.dist(b.from, pin) - Heading.dist(crossed, pin) < OUT_MIN_GAIN_M:
				crossed = Vector3.INF
			penalty = _drop_or_replay(b, crossed, OUT_SIDEWAYS_M, 2)
			message = "Out of bounds. " + _penalty_message(b, penalty)
		_:
			b.pos = shot.end
			b.lie = shot.end_surface
			message = Surface.NAMES[b.lie]
	return _settle(player_id, penalty, message)


## The player calls their ball unplayable: a penalty drop at the nearest clear spot, no nearer the
## hole, or where they last played from if there is none. Returns the same as apply_shot, or {} when
## it isn't allowed (before the tee shot) or wouldn't help.
func take_drop(player_id: String) -> Dictionary:
	var b: Dictionary = balls.get(player_id, {})
	if b.is_empty() or b.done or b.strokes == 0:
		return {}
	# Sideways relief from a bunker must stay in the sand. Going back out of it costs 2.
	var in_bunker: bool = b.lie == Surface.BUNKER
	var spot := _clear_spot(b.pos, SIDEWAYS_M, 0.0 if in_bunker else SIDEWAYS_M)
	var penalty := 1
	if spot.is_finite():
		_place(b, spot)
		penalty = 2 if in_bunker else 1
	elif b.pos != b.from:
		_place_back(b)
	else:
		return {}
	return _settle(player_id, penalty, "Unplayable. " + _penalty_message(b, penalty))


## The player gives up on this hole. In match play and skins, the last one still playing then wins it.
## Returns the same as apply_shot, or {} if they had finished it.
func pick_up(player_id: String) -> Dictionary:
	var b: Dictionary = balls.get(player_id, {})
	if b.is_empty() or b.done:
		return {}
	var par := hole().par
	_end_without_holing(player_id)
	if config.format != &"stroke":
		# Giving up early must not look like a good score on the card.
		b.strokes = maxi(b.strokes, mini(par + 2, config.max_strokes))
		scores[player_id][hole().number] = b.strokes
	var message := "Picked up"
	var others := players.filter(func(p: PlayerInfo) -> bool: return not balls[p.id].picked_up)
	if _is_hole_by_hole() and others.size() == 1 and not balls[others[0].id].done:
		var winner: Dictionary = balls[others[0].id]
		winner.done = true
		winner.strokes = maxi(winner.strokes + 1, par)
		scores[others[0].id][hole().number] = winner.strokes
		message += ". %s wins the hole" % others[0].name
	return _result(b, 0, message)


func hole_complete() -> bool:
	return current_player() == ""


## Moves on. False when the round is over, which in match play can be before the last hole.
func next_hole() -> bool:
	if _round_over():
		return false
	_set_honours()
	hole_index += 1
	_tee_off()
	return true


## For the scorecard screen: {format, holes: [{number, par, winner}], rows: [{id, name, color,
## scores: {hole: strokes}, picked_up: [hole numbers], total, to_par, points, position}], leader: id,
## summary: String, finished: bool}. Best first.
## points: Stableford points, skins, or holes won in match play; 0 in stroke play.
## position: 1 for the best; players who are level share it. leader is "" when the best are level.
## winner: who won the hole in match play or skins, "" for nobody or someone who has left.
func scorecard() -> Dictionary:
	var played := _played_holes()
	var points := _points(played)
	var holes := []
	for n in hole_numbers:
		var winner := _hole_winner(n) if _is_hole_by_hole() and played.has(n) else ""
		holes.append({ number = n, par = course.hole(n).par, winner = winner if player(winner) else "" })
	var rows: Array[Dictionary] = []
	for p in players:
		var total := 0
		var par := 0
		for n: int in scores[p.id]:
			total += scores[p.id][n]
			par += course.hole(n).par
		rows.append({
			id = p.id, name = p.name, color = p.color, scores = scores[p.id].duplicate(), picked_up = pickups[p.id].duplicate(),
			total = total, to_par = total - par, points = points[p.id], position = 1,
		})
	# Rows that are level keep the order the players were listed in.
	var listed := rows.duplicate()
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return _standing(a) < _standing(b) if _standing(a) != _standing(b) else listed.find(a) < listed.find(b))
	for i in range(1, rows.size()):
		rows[i].position = rows[i - 1].position if _standing(rows[i]) == _standing(rows[i - 1]) else i + 1
	var level: bool = rows.size() > 1 and rows[1].position == 1
	var finished := hole_complete() and _round_over()
	return {
		format = config.format, holes = holes, rows = rows, leader = "" if level else rows[0].id,
		summary = _summary(rows, played, finished), finished = finished,
	}


## A player left for good. The round goes on with the others.
func remove_player(player_id: String) -> void:
	if not player(player_id):
		return
	# The others are still playing for this hole, so a score already made on it no longer counts.
	if not hole_complete():
		scores[player_id].erase(hole().number)
		pickups[player_id].erase(hole().number)
	players = players.filter(func(p: PlayerInfo) -> bool: return p.id != player_id)
	balls.erase(player_id)
	honours.erase(player_id)


## Save and resume, at any moment of the round. The course is not included.
func to_dict() -> Dictionary:
	return {
		id = id, config = config.to_dict(), players = players.map(func(p: PlayerInfo) -> Dictionary: return p.to_dict()),
		hole_numbers = hole_numbers.duplicate(), hole_index = hole_index, balls = balls.duplicate(true),
		scores = scores.duplicate(true), pickups = pickups.duplicate(true), honours = honours.duplicate(),
	}


## Null if the saved round is damaged, or its holes are no longer on the course.
static func from_dict(p_course: CourseData, d: Dictionary) -> RoundRules:
	var blank := { config = {}, players = [], hole_numbers = PackedInt32Array(), hole_index = 0, balls = {}, scores = {}, pickups = {}, honours = [] }
	for key: String in blank:
		if typeof(d.get(key)) != typeof(blank[key]):
			return null
	var saved: RoundConfig = RoundConfig.new().from_dict(d.config)
	var r := Practice.rules_for(saved)
	r.id = d.id if d.get("id") is String else ""
	r.course = p_course
	r.config = saved
	r.hole_numbers = d.hole_numbers.duplicate()
	r.hole_index = d.hole_index
	r.balls = d.balls.duplicate(true)
	r.scores = d.scores.duplicate(true)
	r.pickups = d.pickups.duplicate(true)
	r.honours.assign(d.honours)
	for n in r.hole_numbers:
		if not p_course.hole(n):
			return null
	for id: Variant in r.scores:
		if not (r.scores[id] is Dictionary and r.pickups.get(id) is Array):
			return null
	if r.hole_index < 0 or r.hole_index >= r.hole_numbers.size() or d.players.is_empty() or r.honours.size() != d.players.size():
		return null
	for p: Variant in d.players:
		if not p is Dictionary:
			return null
		var info: PlayerInfo = PlayerInfo.new().from_dict(p)
		var b: Variant = r.balls.get(info.id)
		if not (b is Dictionary and r.scores.has(info.id) and r.honours.has(info.id)):
			return null
		var whole := _new_ball(Vector3.ZERO)
		for key: String in whole:
			if typeof(b.get(key)) != typeof(whole[key]):
				return null
		for n in r.hole_numbers.slice(0, r.hole_index + (1 if b.done else 0)):
			if not r.scores[info.id].get(n) is int:
				return null
		r.players.append(info)
	return r


func _tee_off() -> void:
	balls.clear()
	for p in players:
		balls[p.id] = _new_ball(course.tee_position(hole(), hole().tee_for(p.tee_index)))


static func _new_ball(tee: Vector3) -> Dictionary:
	return { pos = tee, lie = Surface.TEE, strokes = 0, done = false, picked_up = false, from = tee, from_lie = Surface.TEE }


## Best on the hole just played goes first; players who were level keep their order.
func _set_honours() -> void:
	var n := hole().number
	var before := honours.duplicate()
	honours.sort_custom(func(a: String, b: String) -> bool:
		var sa := _rank_score(a, n)
		var sb := _rank_score(b, n)
		return sa < sb if sa != sb else before.find(a) < before.find(b))


# --- Penalties ---

## Adds the penalty, ends the hole for anyone who can gain nothing more on it, and reports.
func _settle(player_id: String, penalty: int, message: String) -> Dictionary:
	var b: Dictionary = balls[player_id]
	b.strokes += penalty
	if b.done:
		for id: String in balls:
			if not balls[id].done and _out_of_reach(id):
				_end_without_holing(id)
		if _is_hole_by_hole() and players.size() > 1 and hole_complete() and _hole_winner(hole().number) == player_id:
			message += " Wins the hole."
	elif b.strokes >= config.max_strokes:
		_end_without_holing(player_id)
		message = "Picked up: %d strokes is the most on a hole" % config.max_strokes
	elif _out_of_reach(player_id):
		_end_without_holing(player_id)
		message = "Picked up: no points left on this hole" if config.format == &"stableford" else "Picked up: can't win or tie this hole"
	return _result(b, penalty, message)


func _result(b: Dictionary, penalty: int, message: String) -> Dictionary:
	return { strokes = b.strokes, penalty = penalty, message = message, lie = b.lie, pos = b.pos, done = b.done }


## True when even holing the next stroke would earn nothing.
func _out_of_reach(id: String) -> bool:
	var next: int = balls[id].strokes + 1
	if config.format == &"stableford":
		return next >= hole().par + 2
	if _is_hole_by_hole():
		for other: String in balls:
			var b: Dictionary = balls[other]
			if other != id and b.done and not b.picked_up and next > b.strokes:
				return true
	return false


## The card shows the limit in stroke play (double par if there is none), otherwise the best score that was still possible.
func _end_without_holing(id: String) -> void:
	var b: Dictionary = balls[id]
	var score := config.max_strokes
	if score == RoundConfig.NO_LIMIT:
		score = maxi(b.strokes + 1, hole().par * 2)
	if config.format != &"stroke":
		score = mini(b.strokes + 1, config.max_strokes)
	b.strokes = score
	b.done = true
	b.picked_up = true
	scores[id][hole().number] = score
	pickups[id].append(hole().number)


## Where the ball last crossed the edge of the water or the course: the end of its path that is
## still off `surface`. INF if there is none.
func _last_point_off(shot: ShotResult, surface: int) -> Vector3:
	for i in range(shot.points.size() - 1, -1, -1):
		var p := shot.points[i]
		if course.surface_at(p.x, p.z) != surface:
			return p
	return Vector3.INF


## After water or out of bounds: a drop near where the ball crossed, for `cost` strokes, or for 1 the
## same shot again when nothing clear is closer to the hole. Returns the strokes.
func _drop_or_replay(b: Dictionary, crossed: Vector3, sideways_m: float, cost: int) -> int:
	var spot := _clear_spot(crossed, 1.0, sideways_m) if crossed.is_finite() else Vector3.INF
	var pin := course.pin_position(hole())
	if not spot.is_finite() or Heading.dist(spot, pin) >= Heading.dist(b.from, pin):
		_place_back(b)
		return 1
	_place(b, spot)
	return cost


func _place(b: Dictionary, spot: Vector3) -> void:
	b.pos = spot
	b.lie = course.surface_at(spot.x, spot.z)


func _place_back(b: Dictionary) -> void:
	b.pos = b.from
	b.lie = b.from_lie


func _penalty_message(b: Dictionary, penalty: int) -> String:
	var strokes := "1 penalty stroke" if penalty == 1 else "%d penalty strokes" % penalty
	return strokes + (", play again from the same spot" if b.pos == b.from else ", ball dropped")


## Nearest clear ground no nearer the hole than `near`: sideways from from_m to to_m, then straight
## back. INF if there is none.
func _clear_spot(near: Vector3, from_m: float, to_m: float) -> Vector3:
	var pin := course.pin_position(hole())
	var limit := Heading.dist(near, pin) - 0.01
	# Off the very edge if possible, where the ball would look wet or out.
	for margin: float in [1.0, 0.0]:
		var r := from_m
		while r <= to_m:
			for i in 24:
				var p := near + Heading.to_dir(i * 15.0) * r
				if Heading.dist(p, pin) >= limit and _is_clear(p, margin):
					return course.ground(p.x, p.z)
			r += 0.5
	var back := Heading.to_dir(Heading.between(pin, near))
	for m in range(1, int(BACK_M) + 1):
		var p := near + back * m
		if _is_clear(p, 1.0):
			return course.ground(p.x, p.z)
	return Vector3.INF


func _is_clear(p: Vector3, edge_margin: float) -> bool:
	if not course.surface_at(p.x, p.z) in DROP_SURFACES:
		return false
	for side: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		if course.surface_at(p.x + side.x * edge_margin, p.z + side.y * edge_margin) in [Surface.WATER, Surface.OUT]:
			return false
	for i in course.trees_near(p.x, p.z):
		var o := i * CourseData.TREE_STRIDE
		if Vector2(course.trees[o], course.trees[o + 1]).distance_to(Vector2(p.x, p.z)) < course.trees[o + 3]:
			return false
	return true


static func _holed_message(strokes: int, par: int) -> String:
	if strokes == 1:
		return "Hole in one!"
	match strokes - par:
		-4: return "Condor!"
		-3: return "Albatross!"
		-2: return "Eagle!"
		-1: return "Birdie!"
		0: return "Par."
		1: return "Bogey."
		2: return "Double bogey."
		3: return "Triple bogey."
	return "Holed in %d." % strokes


# --- Scores ---

## Formats where holes are won one at a time.
func _is_hole_by_hole() -> bool:
	return config.format == &"match" or config.format == &"skins"


## Holes everyone has finished.
func _played_holes() -> PackedInt32Array:
	return hole_numbers.slice(0, hole_index + (1 if hole_complete() else 0))


## A score to compare on one hole, lower is better.
func _rank_score(id: String, n: int) -> int:
	if config.format == &"stableford":
		return -_stableford(id, n)
	if _is_hole_by_hole() and n in pickups[id]:
		return 999
	return scores[id][n]


func _stableford(id: String, n: int) -> int:
	return 0 if n in pickups[id] else maxi(0, course.hole(n).par + 2 - scores[id][n])


## Who holed out in the fewest strokes, or "" if nobody did or it was tied.
func _hole_winner(n: int) -> String:
	var winner := ""
	var best := 999
	for id: String in scores:
		if not scores[id].has(n):
			continue
		var s := _rank_score(id, n)
		if s < best:
			best = s
			winner = id
		elif s == best:
			winner = ""
	return winner


## Points of everyone who started, including players who left.
func _points(played: PackedInt32Array) -> Dictionary:
	var out := {}
	for id: String in scores:
		out[id] = 0
		if config.format == &"stableford":
			for n: int in scores[id]:
				out[id] += _stableford(id, n)
	if _is_hole_by_hole():
		var value := 1
		for n in played:
			var winner := _hole_winner(n)
			if winner != "":
				out[winner] += value
				value = 1
			elif config.format == &"skins":
				value += 1
	return out


## Skins waiting to be won after the holes played so far.
func _carried_skins(played: PackedInt32Array) -> int:
	var carried := 0
	for n in played:
		carried = 0 if _hole_winner(n) != "" else carried + 1
	return carried


## What rows are ranked by, lower is better.
func _standing(row: Dictionary) -> int:
	return row.to_par if config.format == &"stroke" else -row.points


func _round_over() -> bool:
	return hole_index + 1 >= hole_numbers.size() or _match_decided()


## With one player left there is nobody to beat, so they may play all the holes.
func _match_decided() -> bool:
	if config.format != &"match" or players.size() < 2:
		return false
	var played := _played_holes()
	return _match_lead(_points(played)) > hole_numbers.size() - played.size()


func _match_lead(points: Dictionary) -> int:
	var won: Array = players.map(func(p: PlayerInfo) -> int: return points[p.id])
	won.sort()
	return won[-1] - won[-2]


## One line on how the round stands, or how it ended.
func _summary(rows: Array[Dictionary], played: PackedInt32Array, finished: bool) -> String:
	var best := rows[0]
	if rows.size() == 1:
		if config.format == &"stableford":
			return _count(best.points, "point")
		if config.format == &"match" and scores.size() > 1:
			return "%s wins, everyone else has left" % best.name
		return _to_par_text(best.to_par)
	var level := rows.filter(func(r: Dictionary) -> bool: return r.position == 1)
	var tied := level.size() > 1
	var names := " and ".join(level.map(func(r: Dictionary) -> String: return r.name))
	match config.format:
		&"match":
			var left := hole_numbers.size() - played.size()
			var lead: int = best.points - rows[1].points
			if finished:
				if tied:
					return "Match tied"
				return "%s wins %d & %d" % [names, lead, left] if left else "%s wins %d up" % [names, lead]
			return "All square, %d to play" % left if tied and level.size() == rows.size() else "%s %s, %d to play" % [names, "are level" if tied else "is %d up" % lead, left]
		&"skins":
			var carried := _carried_skins(played)
			var text := "%s tie with %s" % [names, _count(best.points, "skin")]
			if best.points == 0:
				text = "No skins won"
			elif not tied:
				text = "%s %s with %s" % [names, "wins" if finished else "leads", _count(best.points, "skin")]
			if finished:
				return text + (". %s not won" % _count(carried, "skin") if carried and best.points else "")
			return text + ". The next hole is worth %s" % _count(carried + 1, "skin")
		&"stableford":
			return "%s %s with %s" % [names, "tie" if tied else ("wins" if finished else "leads"), _count(best.points, "point")]
	if tied:
		return "%s tie at %s" % [names, _to_par_text(best.to_par)]
	return "%s %s by %s" % [names, "wins" if finished else "leads", _count(rows[1].to_par - best.to_par, "stroke")]


static func _count(n: int, what: String) -> String:
	return "%d %s%s" % [n, what, "" if n == 1 else "s"]


static func _to_par_text(to_par: int) -> String:
	return "level par" if to_par == 0 else "%d %s par" % [absi(to_par), "over" if to_par > 0 else "under"]
