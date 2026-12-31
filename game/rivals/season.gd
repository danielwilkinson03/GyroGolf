class_name Season
extends RefCounted
## A season of real events for the player and 155 invented golfers: points, who reaches the playoffs,
## and a champion. The best 70 on points start the playoffs, 50 the second event and 30 the final;
## whoever wins the final is the champion. A season of majors only goes to the most points.

const GOLFERS := 156                   ## with the player, who is Tournament.YOU
## Points for a win. The rest of the field gets SHARES of it.
const WIN_POINTS := { RealEvents.Kind.REGULAR: 500.0, RealEvents.Kind.SIGNATURE: 700.0, RealEvents.Kind.MAJOR: 750.0, RealEvents.Kind.PLAYOFF: 2000.0, RealEvents.Kind.FINAL: 0.0 }
## Second place to tenth. From there it falls evenly to nothing at 70th.
const SHARES: Array[float] = [1.0, 0.6, 0.38, 0.27, 0.22, 0.2, 0.18, 0.17, 0.16, 0.15]
const LAST_PAID := 70

var year := RealEvents.YEAR
var scope: StringName = &"big"
var level: StringName = &"tour"
var rounds := 2
var holes_a_round := 9
var index := 0                         ## of the event being played or up next
var ratings := {}
var points := {}                       ## golfer -> points
var wins := {}                         ## golfer -> events won
## One for each finished event: {key, winner, position, tied, points, cut, played}. position 0 = not in it.
var results: Array = []
var tournament: Tournament
var champion := -1


static func create(p_scope: StringName, p_level: StringName, p_rounds: int, p_holes: int, rng: RandomNumberGenerator) -> Season:
	var s := Season.new()
	s.scope = p_scope
	s.level = p_level
	s.rounds = p_rounds
	s.holes_a_round = p_holes
	s.ratings = make_ratings(GOLFERS, rng)
	for g: int in s.ratings:
		s.points[g] = 0.0
		s.wins[g] = 0
	return s


## A few golfers stand out and most are close together, the same ones each season give or take their form.
static func make_ratings(count: int, rng: RandomNumberGenerator) -> Dictionary:
	var out := { Tournament.YOU: 0.0 }
	for g in range(1, count):
		out[g] = lerpf(-2.0, 1.2, pow(float(g) / GOLFERS, 0.6)) + rng.randfn(0.0, 0.35)
	return out


func events() -> Array[Dictionary]:
	return RealEvents.list(scope)


func is_over() -> bool:
	return index >= events().size()


## The event being played or up next, {} when the season is over.
func current() -> Dictionary:
	return {} if is_over() else events()[index]


## Everyone with their points, best first: [{golfer, name, points, wins, you, position}].
func standings() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for g: int in points:
		rows.append({ golfer = g, name = "You" if g == Tournament.YOU else GolferNames.of(g), points = points[g], wins = wins[g], you = g == Tournament.YOU, position = 1 })
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if (a.golfer == champion) != (b.golfer == champion):
			return a.golfer == champion
		return a.points > b.points if a.points != b.points else a.golfer < b.golfer)
	for i in rows.size():
		rows[i].position = i + 1
	return rows


## Has the player the points for the next event? Only the playoffs ask for any.
func qualified() -> bool:
	return not is_over() and _field(current()).has(Tournament.YOU)


## Starts the next event. A player who sits it out, or didn't qualify, is not in the field.
func begin_event(holes: Dictionary, playing: bool) -> void:
	var e := current()
	var field := {}
	for g in _field(e):
		if g != Tournament.YOU or playing:
			field[g] = ratings[g]
	tournament = Tournament.create(e, level, rounds, holes_a_round, holes, field)


## Adds a finished event to the season and moves on.
func finish_event() -> void:
	var e := current()
	var board := tournament.leaderboard()
	var i := 0
	var mine := { key = e.key, winner = tournament.winner, position = 0, tied = false, points = 0.0, cut = false, played = tournament.has_player() }
	while i < board.size():
		# Golfers who are level share the points of the places they fill.
		var last := i
		while last + 1 < board.size() and board[last + 1].position == board[i].position:
			last += 1
		var sum := 0.0
		for place in range(i, last + 1):
			sum += WIN_POINTS[e.kind] * share(place + 1)
		for place in range(i, last + 1):
			var row := board[place]
			var won: float = 0.0 if row.cut else snappedf(sum / (last - i + 1), 0.1)
			points[row.golfer] += won
			if row.you:
				mine.merge({ position = row.position, tied = row.tied, points = won, cut = row.cut }, true)
		i = last + 1
	wins[tournament.winner] += 1
	results.append(mine)
	if e.kind == RealEvents.Kind.FINAL:
		champion = tournament.winner
	tournament = null
	index += 1
	if is_over() and champion < 0:
		champion = standings()[0].golfer


## The player leaves the next event to the others.
func skip_event(holes: Dictionary, rng: RandomNumberGenerator) -> void:
	begin_event(holes, false)
	tournament.play_out(rng)
	finish_event()


static func share(place: int) -> float:
	if place <= SHARES.size():
		return SHARES[place - 1]
	return SHARES[-1] * maxf(0.0, float(LAST_PAID + 1 - place) / (LAST_PAID + 1 - SHARES.size()))


## Playoff places go on points. Other events take the best golfers, and always the player.
func _field(e: Dictionary) -> Array:
	var size: int = e.field
	if e.kind in [RealEvents.Kind.PLAYOFF, RealEvents.Kind.FINAL]:
		return standings().slice(0, size).map(func(row: Dictionary) -> int: return row.golfer)
	return range(0, size)


func to_dict() -> Dictionary:
	return {
		year = year, scope = scope, level = level, rounds = rounds, holes_a_round = holes_a_round, index = index, ratings = ratings,
		points = points, wins = wins, results = results, champion = champion, tournament = tournament.to_dict() if tournament else {},
	}


## Null if it is damaged.
static func from_dict(d: Dictionary) -> Season:
	var s := Season.new()
	for field: String in ["year", "scope", "level", "rounds", "holes_a_round", "index", "ratings", "points", "wins", "results", "champion"]:
		if typeof(d.get(field)) != typeof(s.get(field)):
			return null
		s.set(field, d[field])
	if not RealEvents.SCOPES.has(s.scope) or not RivalGolfer.is_level(s.level) or not s.rounds in [1, 2, 4] or not s.holes_a_round in [3, 9, 18] \
			or s.index != s.results.size() or s.index > s.events().size() or s.is_over() != (s.champion >= 0) or s.champion >= GOLFERS:
		return null
	for g in GOLFERS:
		if not (s.ratings.get(g) is float and s.points.get(g) is float and s.wins.get(g) is int):
			return null
	if s.points.size() != GOLFERS or s.ratings.size() != GOLFERS:
		return null
	for i in s.results.size():
		var r: Variant = s.results[i]
		if not r is Dictionary:
			return null
		for field: Array in [["key", TYPE_STRING], ["winner", TYPE_INT], ["position", TYPE_INT], ["tied", TYPE_BOOL], ["points", TYPE_FLOAT], ["cut", TYPE_BOOL], ["played", TYPE_BOOL]]:
			if typeof(r.get(field[0])) != field[1]:
				return null
	if d.get("tournament") is Dictionary and not d.tournament.is_empty():
		s.tournament = Tournament.from_dict(d.tournament)
		if not s.tournament or s.is_over() or s.tournament.key != s.current().key:
			return null
	return s
