class_name ContestRules
extends RoundRules
## Closest to the pin and longest drive: everyone gets the same number of tries from the same tee, and
## the best one counts.
##
## Closest to the pin: any ball that stays in play counts, measured to the flag.
## Longest drive: the ball must finish on short grass, as in real contests, measured from the tee.

const NO_MARK := -1.0
const MAX_TRIES := 10
const SHORT_GRASS: Array[int] = [Surface.FAIRWAY, Surface.FRINGE, Surface.GREEN, Surface.TEE]
## Where people wait, beside the tee.
const WAIT_M := 3.0

## player id -> [metres or NO_MARK, one for each try].
var marks := {}
## The first player's, so that everyone plays the same shot. It stays when they leave.
var _tee_index := 0


func saves() -> bool:
	return false


func start(p_course: CourseData, p_players: Array[PlayerInfo], p_config: RoundConfig) -> void:
	for p in p_players:
		marks[p.id] = []
	_tee_index = p_players[0].tee_index if p_players else 0
	super(p_course, p_players, p_config)
	var chosen := hole_numbers[0] if not p_config.holes.is_empty() else best_hole(course, config.mode)
	hole_numbers = PackedInt32Array([chosen])
	_set_up.clear()
	_tee_off()


func is_closest() -> bool:
	return config.mode == &"closest"


func tries_each() -> int:
	return clampi(config.attempts, 1, MAX_TRIES)


## In turn, so nobody waits for someone else to finish all their tries.
func current_player() -> String:
	var best := ""
	for id in honours:
		if not balls[id].done and (best == "" or marks[id].size() < marks[best].size()):
			best = id
	return best


## Adds to the usual result: mark_m (NO_MARK when it didn't count), best_m, and new_best.
func apply_shot(player_id: String, shot: ShotResult) -> Dictionary:
	var b: Dictionary = balls[player_id]
	var before := best_of(player_id)
	var mark := _measure(shot)
	marks[player_id].append(mark)
	b.strokes += 1
	b.done = marks[player_id].size() >= tries_each()
	if mark != NO_MARK:
		b.pos = shot.end
		b.lie = shot.end_surface
	else:
		b.pos = _waiting_place(player_id)
	_tee_up()
	var holed := shot.outcome == ShotResult.HOLED
	return {
		# As in practice: a holed ball is always worth celebrating.
		strokes = 1 if holed else b.strokes, penalty = 0, message = _message(shot, mark), lie = shot.end_surface, pos = shot.end, done = b.done,
		mark_m = mark, best_m = best_of(player_id), new_best = mark != NO_MARK and mark != before and best_of(player_id) == mark,
	}


func take_drop(_player_id: String) -> Dictionary:
	return {}


## Gives up the tries that are left.
func pick_up(player_id: String) -> Dictionary:
	var b: Dictionary = balls.get(player_id, {})
	if b.is_empty() or b.done:
		return {}
	while marks[player_id].size() < tries_each():
		marks[player_id].append(NO_MARK)
	b.done = true
	_tee_up()
	var result := _result(b, 0, "No more tries")
	result.merge({ mark_m = NO_MARK, best_m = best_of(player_id), new_best = false, picked_up = true }, true)
	return result


func marks_so_far() -> Dictionary:
	return marks.duplicate(true)


func next_hole() -> bool:
	return false


func remove_player(player_id: String) -> void:
	super(player_id)
	marks.erase(player_id)
	_tee_up()


func best_of(player_id: String) -> float:
	return best_in(marks[player_id], is_closest())


static func best_in(list: Array, closest: bool) -> float:
	var best := NO_MARK
	for m: float in list:
		if m >= 0.0 and (best == NO_MARK or beats(m, best, closest)):
			best = m
	return best


static func beats(a: float, b: float, closest: bool) -> bool:
	return a < b if closest else a > b


## Like a round's card, so other phones accept it, with `marks` and `best_m` in each row.
func scorecard() -> Dictionary:
	var rows: Array[Dictionary] = []
	for p in players:
		rows.append({
			id = p.id, name = p.name, color = p.color, scores = {}, picked_up = [], total = 0, to_par = 0, points = 0, position = 1,
			marks = marks[p.id].duplicate(), best_m = best_of(p.id),
		})
	var listed := rows.duplicate()
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return _ranks_before(a.best_m, b.best_m) if a.best_m != b.best_m else listed.find(a) < listed.find(b))
	for i in range(1, rows.size()):
		rows[i].position = rows[i - 1].position if rows[i].best_m == rows[i - 1].best_m else i + 1
	var winners := rows.filter(func(r: Dictionary) -> bool: return r.position == 1 and r.best_m != NO_MARK)
	var summary := ""
	if winners.is_empty():
		summary = "No ball in play" if is_closest() else "No drive found the short grass"
	elif rows.size() > 1:
		summary = " and ".join(winners.map(func(r: Dictionary) -> String: return r.name)) + (" tie" if winners.size() > 1 else " wins")
	return {
		format = config.mode, holes = [{ number = hole().number, par = hole().par, winner = "" }], rows = rows,
		leader = winners[0].id if winners.size() == 1 else "", summary = summary, finished = hole_complete(), tries = tries_each(),
	}


## The hole that suits the contest best: a par 3 of the usual length, or the par 4 or 5 with the most
## fairway where drives come down.
static func best_hole(p_course: CourseData, mode: StringName) -> int:
	const USUAL_PAR_3_M := 140.0
	var best := p_course.holes[0].number
	var best_score := -INF
	for h in p_course.holes:
		var fits := (h.par == 3) == (mode == &"closest")
		var score := -absf(h.length_m - USUAL_PAR_3_M) if mode == &"closest" else float(_landing_room(p_course, h))
		if not fits:
			score -= 10000.0
		if score > best_score:
			best_score = score
			best = h.number
	return best


## How much of the ground in a straight line down the hole is fairway, from a short drive to a long one.
static func _landing_room(p_course: CourseData, h: HoleData) -> int:
	var from := h.tees[0]
	var way := Vector2.ZERO
	var gone := 0.0
	for i in h.line.size() - 1:
		gone += h.line[i].distance_to(h.line[i + 1])
		way = (h.line[i + 1] - from).normalized()
		if gone > 200.0:
			break
	var room := 0
	for far in range(150, 311, 5):
		for side: float in [-12.0, -6.0, 0.0, 6.0, 12.0]:
			var p := from + way * far + way.orthogonal() * side
			if p_course.surface_at(p.x, p.y) == Surface.FAIRWAY:
				room += 1
	return room


func _measure(shot: ShotResult) -> float:
	if shot.outcome == ShotResult.HOLED:
		return 0.0 if is_closest() else Heading.dist(_tee(), shot.end)
	if shot.outcome != ShotResult.REST:
		return NO_MARK
	if is_closest():
		return Heading.dist(shot.end, course.pin_position(hole()))
	return Heading.dist(_tee(), shot.end) if shot.end_surface in SHORT_GRASS else NO_MARK


func _message(shot: ShotResult, mark: float) -> String:
	match shot.outcome:
		ShotResult.HOLED:
			return "Hole in one!"
		ShotResult.WATER:
			return "In the water. No mark."
		ShotResult.OUT:
			return "Out of bounds. No mark."
	return "" if mark != NO_MARK else "Missed the fairway. No mark."


func _ranks_before(a: float, b: float) -> bool:
	if a == NO_MARK or b == NO_MARK:
		return b == NO_MARK and a != NO_MARK
	return beats(a, b, is_closest())


func _tee() -> Vector3:
	return course.tee_position(hole(), hole().tee_for(_tee_index))


func _tee_off() -> void:
	balls.clear()
	for p in players:
		balls[p.id] = _new_ball(_waiting_place(p.id))
	_tee_up()


## Puts the next player's ball on the tee. Everyone else's stays where it last counted, for all to see.
func _tee_up() -> void:
	var id := current_player()
	if id != "":
		balls[id].pos = _tee()
		balls[id].lie = Surface.TEE


func _waiting_place(player_id: String) -> Vector3:
	var way := (hole().line[1] - hole().line[0]).normalized()
	var tee := _tee()
	var place := maxi(players.find_custom(func(p: PlayerInfo) -> bool: return p.id == player_id), 0)
	var at := Vector2(tee.x, tee.z) + way.orthogonal() * WAIT_M - way * place * 0.5
	return course.ground(at.x, at.y)
