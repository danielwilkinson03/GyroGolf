class_name Handicap
## A GyroGolf handicap: the World Handicap System's sums, but not an official handicap. Real ones need
## a course rating set by people who measured the course. Here a course is rated by its length, with
## the old USGA yardage rating for a scratch golfer (yards / 220 + 40.9).
##
## Easy, Normal and Pro each have their own, because the same swing scores differently on them.

## How many rounds of the last 20 count, and what is taken off, by how many there are.
const COUNTING := { 3: [1, 2.0], 4: [1, 1.0], 5: [1, 0.0], 6: [2, 1.0], 7: [2, 0.0], 9: [3, 0.0], 12: [4, 0.0], 15: [5, 0.0], 17: [6, 0.0], 19: [7, 0.0], 20: [8, 0.0] }
const NEEDED := 3
const LIMIT := 54.0
const LAST := 20
## Fewer holes than this don't count.
const MIN_HOLES := 9
## From here a round counts as 18 holes, scaled up in proportion, as the World Handicap System once did.
const FULL_HOLES := 14
## The most a single hole adds: a disaster should not hide a good round.
const MAX_OVER_PAR := 5


## {ready, value, rounds: how many count so far, needed: how many more it takes}. rounds: newest first.
static func of(rounds: Array[RoundRecord], difficulty: StringName) -> Dictionary:
	var results := differentials(rounds, difficulty)
	if results.size() < NEEDED:
		return { ready = false, value = 0.0, rounds = results.size(), needed = NEEDED - results.size() }
	var last := results.slice(-LAST)
	var rule: Array = []
	for n: int in COUNTING:
		if last.size() >= n:
			rule = COUNTING[n]
	last.sort()
	var sum := 0.0
	for d: float in last.slice(0, rule[0]):
		sum += d
	return { ready = true, value = minf(snappedf(sum / rule[0] - rule[1], 0.1), LIMIT), rounds = results.size(), needed = 0 }


## Each 18 holes compared with a scratch golfer, oldest first. Two nines in a row make one.
static func differentials(rounds: Array[RoundRecord], difficulty: StringName) -> Array[float]:
	var out: Array[float] = []
	var nine := NAN
	for i in range(rounds.size() - 1, -1, -1):
		var r := rounds[i]
		if r.difficulty != difficulty or not _counts(r):
			continue
		var n := r.played().size()
		var over := _over_scratch(r)
		if n >= FULL_HOLES:
			out.append(over * 18.0 / n)
		elif is_nan(nine):
			nine = over * 9.0 / n
		else:
			out.append(nine + over * 9.0 / n)
			nine = NAN
	return out


## Golfers better than scratch give strokes back, and that is written with a plus.
static func text(value: float) -> String:
	return "+%.1f" % -value if value < -0.04 else "%.1f" % absf(value)


## In match play and the like a picked-up hole has no honest score.
static func _counts(r: RoundRecord) -> bool:
	return r.counts() and r.played().size() >= MIN_HOLES and r.played().all(func(h: Dictionary) -> bool: return h.length_m > 0.0) \
		and (r.card.format == &"stroke" or r.my_row().picked_up.is_empty())


static func _over_scratch(r: RoundRecord) -> float:
	var strokes := 0
	var yards := 0.0
	for h: Dictionary in r.played():
		strokes += mini(r.my_row().scores[h.number], h.par + MAX_OVER_PAR)
		yards += h.length_m * 1.09361
	return strokes - (yards / 220.0 + 40.9 * r.played().size() / 18.0)
