class_name Tournament
extends RefCounted
## One stroke-play tournament: a field, up to four rounds, a cut, a leaderboard and a winner.
## Golfer 0 is the person playing; the rest are numbers for GolferNames. No drawing, no waiting.

const YOU := 0
enum State { PLAYING, PLAYOFF, DONE }

var key := ""                         ## a RealEvents key, or "" for one made up by the player
var name := ""
var course_id := ""
var level: StringName = &"tour"
var rounds := 4
var cut := 0                          ## how many, and ties, play on after half the rounds; 0 = everyone
var state := State.PLAYING
var round_index := 0
var holes := {}                       ## hole number -> [par, tour average]
var round_holes: Array = []           ## PackedInt32Array of hole numbers for each round
var golfers := PackedInt32Array()
var ratings := {}                     ## golfer -> strokes a round better (-) or worse than the level
var cards: Array = []                 ## one Dictionary a round: golfer -> PackedInt32Array of strokes
var starts: Array = []                ## one Dictionary a round: golfer -> holes ahead of (+) you
var missed_cut := PackedInt32Array()
var playoff := PackedInt32Array()     ## still level for the win
var winner := -1
var withdrew := false                 ## the player left before the end
var serial := 0                       ## tells a saved round of this tournament from one of another


## `about`: {key, name, course_id, cut}. `holes_a_round` is 3, 9 or 18; shorter rounds use different
## holes each day.
static func create(about: Dictionary, p_level: StringName, p_rounds: int, holes_a_round: int, p_holes: Dictionary, p_ratings: Dictionary) -> Tournament:
	var t := Tournament.new()
	t.key = about.key
	t.name = about.name
	t.course_id = about.course_id
	t.level = p_level
	t.rounds = p_rounds
	t.cut = about.cut if p_rounds > 1 else 0
	t.holes = p_holes
	t.ratings = p_ratings
	t.serial = randi()
	for g: int in p_ratings:
		t.golfers.append(g)
	var all := PackedInt32Array(p_holes.keys())
	var count := mini(holes_a_round, all.size())
	for r in p_rounds:
		var list := PackedInt32Array()
		for i in count:
			list.append(all[(r * count + i) % all.size()])
		t.round_holes.append(list)
	return t


func has_player() -> bool:
	return golfers.has(YOU)


func cut_round() -> int:
	@warning_ignore("integer_division")
	return rounds / 2 if cut > 0 else 0


## The holes the player plays next.
func next_holes() -> PackedInt32Array:
	return round_holes[-1].slice(-1) if state == State.PLAYOFF else round_holes[round_index]


## Everyone else's round is settled as the player tees off, so playing it again changes nothing.
func begin_round(wind_ms: float, rng: RandomNumberGenerator) -> void:
	if state != State.PLAYING or cards.size() > round_index:
		return
	var card := {}
	var ahead := {}
	var length: int = round_holes[round_index].size()
	for g in _still_in():
		if g != YOU:
			card[g] = FieldScores.draw(holes, round_holes[round_index], level, ratings[g], wind_ms, rng)
			ahead[g] = rng.randi_range(-length, length)
	cards.append(card)
	starts.append(ahead)


## The player's strokes on each hole of next_holes(). Moves the tournament on.
func finish_round(strokes: PackedInt32Array, rng: RandomNumberGenerator) -> void:
	if state == State.PLAYOFF:
		_play_off(strokes[0], rng)
		return
	begin_round(FieldScores.USUAL_WIND, rng)
	cards[round_index][YOU] = strokes
	_end_round(rng)


## Plays whatever is left without the player. One who leaves early is out.
func play_out(rng: RandomNumberGenerator) -> void:
	if state == State.PLAYOFF:
		playoff.remove_at(playoff.find(YOU))
		_settle_playoff(rng)
		return
	if state == State.PLAYING and has_player() and not missed_cut.has(YOU):
		missed_cut.append(YOU)
		withdrew = true
	while state == State.PLAYING:
		begin_round(FieldScores.USUAL_WIND, rng)
		_end_round(rng)


## Strokes over par after all finished rounds.
func to_par(golfer: int) -> int:
	var sum := 0
	for r in round_index:
		sum += _over(r, golfer, 99)
	return sum


## Best first: [{golfer, name, position, tied, to_par, today, thru, you, cut}]. During a round, pass the
## player's strokes so far; the others are as far round as their tee times put them. Without them it
## stands as it did after the last finished round. `thru` is the holes played, or -1 before the first.
func leaderboard(mine := PackedInt32Array()) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var live := state == State.PLAYING and cards.size() > round_index and not mine.is_empty()
	for g in golfers:
		var row := { golfer = g, name = "You" if g == YOU else GolferNames.of(g), position = 1, tied = false, to_par = to_par(g), today = 0, thru = -1, you = g == YOU, cut = missed_cut.has(g) }
		if live and not row.cut:
			var length: int = round_holes[round_index].size()
			var thru := mine.size() if g == YOU else clampi(mine.size() + int(starts[round_index].get(g, 0)), 0, length)
			if g == YOU:
				for i in thru:
					row.today += mine[i] - int(holes[round_holes[round_index][i]][0])
			else:
				row.today = _over(round_index, g, thru)
			row.thru = thru if thru > 0 else -1
			row.to_par += row.today
		elif not row.cut and round_index > 0:
			row.thru = round_holes[round_index - 1].size()
			row.today = _over(round_index - 1, g, 99)
		rows.append(row)
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.cut != b.cut:
			return b.cut
		if a.to_par != b.to_par:
			return a.to_par < b.to_par
		if a.golfer == winner or b.golfer == winner:
			return a.golfer == winner
		return a.golfer < b.golfer)
	for i in range(1, rows.size()):
		var level_with: bool = rows[i].to_par == rows[i - 1].to_par and rows[i].cut == rows[i - 1].cut and rows[i - 1].golfer != winner
		rows[i].position = rows[i - 1].position if level_with else i + 1
		if level_with:
			rows[i].tied = true
			rows[i - 1].tied = true
	return rows


## What the end of a tournament or round means for the player, in a sentence.
func summary() -> String:
	if state == State.DONE and winner == YOU:
		return "You won %s!" % _the_name()
	var mine := {}
	for row in leaderboard():
		if row.you:
			mine = row
	if mine.get("cut", false):
		return "%s %s won." % ["You withdrew." if withdrew else "You missed the cut.", GolferNames.of(winner)]
	if state == State.PLAYOFF:
		var others := playoff.size() - 1
		return "You're level at the top with %s. Play the last hole again to settle it." % ("one other" if others == 1 else "%d others" % others)
	if state == State.DONE:
		return "%s won.%s" % [GolferNames.of(winner), "" if mine.is_empty() else " You finished %s." % place_text(mine)]
	return "You're %s with %s to play." % [place_text(mine), "1 round" if rounds - round_index == 1 else "%d rounds" % (rounds - round_index)] if mine else ""


static func place_text(row: Dictionary) -> String:
	return ("tied for " if row.tied else "") + ordinal(row.position)


static func ordinal(n: int) -> String:
	var ending := "th" if n % 100 in [11, 12, 13] else { 1: "st", 2: "nd", 3: "rd" }.get(n % 10, "th") as String
	return "%d%s" % [n, ending]


func to_dict() -> Dictionary:
	return {
		key = key, name = name, course_id = course_id, level = level, rounds = rounds, cut = cut, state = state, round_index = round_index,
		holes = holes, round_holes = round_holes, golfers = golfers, ratings = ratings, cards = cards, starts = starts,
		missed_cut = missed_cut, playoff = playoff, winner = winner, withdrew = withdrew, serial = serial,
	}


## Null if it is damaged.
static func from_dict(d: Dictionary) -> Tournament:
	var t := Tournament.new()
	for field: String in t.to_dict():
		if typeof(d.get(field)) != typeof(t.get(field)):
			return null
		t.set(field, d[field])
	return t if t._is_whole() else null


func _is_whole() -> bool:
	if not RivalGolfer.is_level(level) or rounds < 1 or rounds > 4 or round_index < 0 or round_index > rounds or round_holes.size() != rounds \
			or state < 0 or state > State.DONE or golfers.is_empty() or starts.size() != cards.size() \
			or cards.size() > rounds or cards.size() < round_index or (state == State.PLAYING) != (round_index < rounds):
		return false
	for n: Variant in holes:
		if not (n is int and holes[n] is Array and holes[n].size() == 2 and holes[n][0] is int and (holes[n][1] is float or holes[n][1] is int)):
			return false
	for list: Variant in round_holes:
		if not list is PackedInt32Array or list.is_empty() or not Array(list).all(func(n: int) -> bool: return holes.has(n)):
			return false
	for g in golfers:
		if not (ratings.get(g) is float or ratings.get(g) is int) or g < 0:
			return false
	for list: PackedInt32Array in [missed_cut, playoff]:
		if not Array(list).all(func(g: int) -> bool: return golfers.has(g)):
			return false
	for r in cards.size():
		if not (cards[r] is Dictionary and starts[r] is Dictionary):
			return false
		for g: Variant in cards[r]:
			if not (g is int and golfers.has(g) and cards[r][g] is PackedInt32Array and cards[r][g].size() == round_holes[r].size()):
				return false
		for g: Variant in starts[r]:
			if not starts[r][g] is int:
				return false
		for g in golfers:
			var due := r < round_index or g != YOU
			if due and not missed_cut.has(g) and not cards[r].has(g):
				return false
	return (state != State.DONE or golfers.has(winner)) and (state != State.PLAYOFF or (playoff.has(YOU) and playoff.size() > 1))


func _the_name() -> String:
	return name if name.to_lower().begins_with("the ") else "the " + name


func _still_in() -> Array:
	return Array(golfers).filter(func(g: int) -> bool: return not missed_cut.has(g))


func _over(r: int, golfer: int, thru: int) -> int:
	var strokes: PackedInt32Array = cards[r].get(golfer, PackedInt32Array())
	var sum := 0
	for i in mini(thru, strokes.size()):
		sum += strokes[i] - int(holes[round_holes[r][i]][0])
	return sum


func _end_round(rng: RandomNumberGenerator) -> void:
	round_index += 1
	if round_index == rounds:
		var best: int = _still_in().map(to_par).min()
		playoff = PackedInt32Array(_still_in().filter(func(g: int) -> bool: return to_par(g) == best))
		if playoff.has(YOU) and playoff.size() > 1:
			state = State.PLAYOFF
		else:
			_settle_playoff(rng)
	elif round_index == cut_round():
		var totals := _still_in().map(to_par)
		totals.sort()
		var line: int = totals[mini(cut, totals.size()) - 1]
		for g: int in _still_in():
			if to_par(g) > line:
				missed_cut.append(g)
	if state == State.PLAYING and missed_cut.has(YOU):
		play_out(rng)


## Sudden death on the last hole.
func _play_off(mine: int, rng: RandomNumberGenerator) -> void:
	var strokes := {}
	for g in playoff:
		strokes[g] = mine if g == YOU else FieldScores.draw(holes, round_holes[-1].slice(-1), level, ratings[g], FieldScores.USUAL_WIND, rng)[0]
	var best: int = strokes.values().min()
	playoff = PackedInt32Array(strokes.keys().filter(func(g: int) -> bool: return strokes[g] == best))
	if playoff.size() == 1 or not playoff.has(YOU):
		_settle_playoff(rng)


## Nobody watches a play-off between computer golfers.
func _settle_playoff(rng: RandomNumberGenerator) -> void:
	winner = playoff[rng.randi_range(0, playoff.size() - 1)]
	state = State.DONE
