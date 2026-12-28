class_name RoundRules
extends RefCounted
## Turn order, penalties and scores. No drawing, no waiting. STUB: stroke play with simple drops.
## Owned by the rules piece.

var course: CourseData
var config: RoundConfig
var players: Array[PlayerInfo] = []
var hole_numbers := PackedInt32Array()
var hole_index := 0
## player id -> {pos: Vector3, lie: int, strokes: int, done: bool, picked_up: bool}
var balls := {}
## player id -> {hole number: strokes}
var scores := {}


func start(p_course: CourseData, p_players: Array[PlayerInfo], p_config: RoundConfig) -> void:
	course = p_course
	players = p_players
	config = p_config
	hole_numbers = config.holes.duplicate()
	if hole_numbers.is_empty():
		for h in course.holes:
			hole_numbers.append(h.number)
	for p in players:
		scores[p.id] = {}
	_tee_off()


func hole() -> HoleData:
	return course.hole(hole_numbers[hole_index])


func player(id: String) -> PlayerInfo:
	for p in players:
		if p.id == id:
			return p
	return null


## Whose shot it is, or "" when everyone has finished the hole.
func current_player() -> String:
	var best := ""
	var far := -1.0
	var pin := course.pin_position(hole())
	for p in players:
		var b: Dictionary = balls[p.id]
		if b.done:
			continue
		if b.strokes == 0:
			return p.id
		var d := Heading.dist(b.pos, pin)
		if d > far:
			far = d
			best = p.id
	return best


## Records a shot. Returns {strokes, penalty, message, lie, pos, done}.
func apply_shot(player_id: String, shot: ShotResult) -> Dictionary:
	var b: Dictionary = balls[player_id]
	var penalty := 0
	var message := ""
	b.strokes += 1
	match shot.outcome:
		ShotResult.HOLED:
			b.done = true
			b.pos = shot.end
			message = "In the hole!"
		ShotResult.WATER, ShotResult.OUT:
			penalty = 1
			message = "Penalty stroke. Play again from the same spot."
		_:
			b.pos = shot.end
			b.lie = shot.end_surface
			message = Surface.NAMES[b.lie]
	b.strokes += penalty
	if not b.done and b.strokes >= config.max_strokes:
		b.done = true
		b.picked_up = true
		message = "Picked up"
	if b.done:
		scores[player_id][hole().number] = b.strokes
	return { strokes = b.strokes, penalty = penalty, message = message, lie = b.lie, pos = b.pos, done = b.done }


## Unplayable ball: a penalty stroke and a drop. Like apply_shot; empty if not allowed.
func take_drop(_player_id: String) -> Dictionary:
	return {}


## Give up on the hole. Like apply_shot; empty if not allowed.
func pick_up(_player_id: String) -> Dictionary:
	return {}


func hole_complete() -> bool:
	return current_player() == ""


## Moves on. False when the round is over.
func next_hole() -> bool:
	if hole_index + 1 >= hole_numbers.size():
		return false
	hole_index += 1
	_tee_off()
	return true


## For the scorecard screen: {format, holes: [{number, par}], rows: [{id, name, color, scores: {hole: strokes},
## total, to_par, points}], leader: id, summary: String, finished: bool}. Best first.
func scorecard() -> Dictionary:
	var holes := []
	for n in hole_numbers:
		holes.append({ number = n, par = course.hole(n).par })
	var rows := []
	for p in players:
		var total := 0
		var par := 0
		for n: int in scores[p.id]:
			total += scores[p.id][n]
			par += course.hole(n).par
		rows.append({ id = p.id, name = p.name, color = p.color, scores = scores[p.id], total = total, to_par = total - par, points = 0 })
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.to_par < b.to_par)
	return { format = config.format, holes = holes, rows = rows, leader = rows[0].id, summary = "", finished = hole_index + 1 >= hole_numbers.size() and hole_complete() }


## A player left for good. The round goes on with the others.
func remove_player(player_id: String) -> void:
	players = players.filter(func(p: PlayerInfo) -> bool: return p.id != player_id)
	balls.erase(player_id)


## Save and resume. The course is not included. from_dict gives null for a save it can't use.
func to_dict() -> Dictionary:
	return { config = config.to_dict(), players = players.map(func(p: PlayerInfo) -> Dictionary: return p.to_dict()), hole_numbers = hole_numbers, hole_index = hole_index, balls = balls, scores = scores }


static func from_dict(p_course: CourseData, d: Dictionary) -> RoundRules:
	var r := RoundRules.new()
	r.course = p_course
	r.config = RoundConfig.new().from_dict(d.config)
	for p: Dictionary in d.players:
		r.players.append(PlayerInfo.new().from_dict(p))
	r.hole_numbers = d.hole_numbers
	r.hole_index = d.hole_index
	r.balls = d.balls
	r.scores = d.scores
	return r


func _tee_off() -> void:
	for p in players:
		balls[p.id] = { pos = course.tee_position(hole(), p.tee_index), lie = Surface.TEE, strokes = 0, done = false, picked_up = false }
