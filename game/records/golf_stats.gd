class_name GolfStats
## Averages and personal bests from saved rounds.

const SCORES: Array[String] = ["eagles", "birdies", "pars", "bogeys", "doubles"]


## Everything per 18 holes, or as a part of 1. A value that has nothing to go on yet is -1.
## {rounds, holes, to_par, putts, penalties, fairways, greens, scrambles: par or better after missing
## the green, sand_saves: the same from a bunker, three_putts, drive_m: average drive in play,
## eagles, birdies, pars, bogeys, doubles: how many of each, "or better" and "or worse" at the ends}
static func summary(rounds: Array[RoundRecord]) -> Dictionary:
	var out := { rounds = rounds.size(), holes = 0, to_par = 0 }
	for key in SCORES:
		out[key] = 0
	var counts := {}                    ## name -> [sum, number of]
	var add := func(name: String, value: float) -> void:
		var c: Array = counts.get_or_add(name, [0.0, 0])
		c[0] += value
		c[1] += 1
	var over := 0
	for r in rounds:
		if r.is_team():
			continue
		var row := r.my_row()
		for h: Dictionary in r.played():
			var up: bool = h.number in row.picked_up
			if up and r.card.format != &"stroke":
				continue                   # not a real score
			var to_par: int = row.scores[h.number] - h.par
			out.holes += 1
			over += to_par
			out[SCORES[clampi(to_par, -2, 2) + 2]] += 1
			if not r.stats.has(h.number):
				continue
			var s: Dictionary = r.stats[h.number]
			add.call("penalties", s.penalties * 18.0)
			add.call("greens", float(s.green))
			if s.putts >= 0:
				add.call("putts", s.putts * 18.0)
				add.call("three_putts", float(s.putts >= 3))
			if s.fairway >= 0:
				add.call("fairways", s.fairway)
			if not s.green:
				add.call("scrambles", float(to_par <= 0))
			if s.sand:
				add.call("sand_saves", float(to_par <= 0))
			if s.drive_m > 0.0:
				add.call("drive_m", s.drive_m)
	out.to_par = over * 18.0 / out.holes if out.holes else 0.0
	for name: String in ["putts", "penalties", "fairways", "greens", "scrambles", "sand_saves", "three_putts", "drive_m"]:
		var c: Array = counts.get(name, [0.0, 0])
		out[name] = c[0] / c[1] if c[1] else -1.0
	return out


## Personal bests: key -> {value, id: of the round}. Keys that nothing has been done for are missing.
## 18 and 9: to par, over exactly that many holes. Rounds newest first; an equal later one doesn't
## take a record away.
static func bests(rounds: Array[RoundRecord]) -> Dictionary:
	var out := {}
	for i in range(rounds.size() - 1, -1, -1):
		var r := rounds[i]
		var round_bests := of_round(r)
		for key: String in round_bests:
			if not out.has(key) or beats(key, round_bests[key], out[key].value):
				out[key] = { value = round_bests[key], id = r.id }
	return out


static func beats(key: String, value: float, old: float) -> bool:
	return value < old if key in LOW else value > old


## Bests where less is better.
const LOW: Array[String] = ["score_18", "score_9", "putts_18", "near"]


## What one round puts forward for bests(): key -> value.
static func of_round(r: RoundRecord) -> Dictionary:
	var out := {}
	if not r.counts():
		return out
	var row := r.my_row()
	var n := r.played().size()
	if r.is_whole() and n in [9, 18]:
		out["score_%d" % n] = float(row.to_par)
	if r.card.format == &"stableford" and n == 18:
		out.points_18 = float(row.points)
	var putts := 0
	for s: Dictionary in r.stats.values():
		putts += s.putts
		for pair: Array in [["drive", s.drive_m], ["putt", s.putt_m], ["chip", s.chip_m]]:
			if pair[1] > 0.0:
				out[pair[0]] = maxf(out.get(pair[0], 0.0), pair[1])
		if s.near_m >= 0.0:
			out.near = minf(out.get("near", INF), s.near_m)
	if r.is_whole() and n == 18 and r.stats.size() == 18 and r.stats.values().all(func(s: Dictionary) -> bool: return s.putts >= 0):
		out.putts_18 = float(putts)
	var birdies := r.played().filter(func(h: Dictionary) -> bool: return row.scores[h.number] < h.par and not h.number in row.picked_up).size()
	if birdies:
		out.birdies = float(birdies)
	return out
