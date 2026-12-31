class_name Achievements
## What can be earned, and how it is recognised. Ids are saved on phones: never rename or reuse one.

## Yards, as everyone quotes them; the screens show them in the player's own units.
const YARD := 0.9144
const FOOT := 0.3048

## id -> [name, what to do, kind, test]. kind says what the test gets:
## hole: the hole's stats with its par added, right after it is finished.
## round: a finished RoundRecord.
## career: all rounds, newest first.
static var ALL := {
	"par": ["Par for the course", "Make a par", "hole", func(h: Dictionary) -> bool: return h.holed and h.strokes == h.par],
	"birdie": ["Tweet tweet", "Make a birdie", "hole", func(h: Dictionary) -> bool: return h.holed and h.strokes == h.par - 1],
	"eagle": ["The eagle has landed", "Make an eagle", "hole", func(h: Dictionary) -> bool: return h.holed and h.strokes == h.par - 2],
	"ace": ["Hole in one", "Hole your tee shot", "hole", func(h: Dictionary) -> bool: return h.holed and h.strokes == 1],
	"drive_250": ["Big hitter", "Hit a drive of 250 yards that stays in play", "hole", func(h: Dictionary) -> bool: return h.drive_m >= 250.0 * YARD],
	"drive_300": ["Bomber", "Hit a drive of 300 yards that stays in play", "hole", func(h: Dictionary) -> bool: return h.drive_m >= 300.0 * YARD],
	"putt_20": ["Drained it", "Hole a putt from 20 feet", "hole", func(h: Dictionary) -> bool: return h.putt_m >= 20.0 * FOOT],
	"putt_50": ["Across the county", "Hole a putt from 50 feet", "hole", func(h: Dictionary) -> bool: return h.putt_m >= 50.0 * FOOT],
	"chip_in": ["No putter needed", "Hole a shot from 10 yards or more", "hole", func(h: Dictionary) -> bool: return h.strokes > 1 and h.chip_m >= 10.0 * YARD],
	"near": ["Kick-in", "Hit a par 3 tee shot to within 3 feet", "hole", func(h: Dictionary) -> bool: return h.near_m >= 0.0 and h.near_m <= 3.0 * FOOT],
	"sand_save": ["Beach life", "Make par or better after being in a bunker", "hole", func(h: Dictionary) -> bool: return h.holed and h.sand and h.strokes <= h.par],
	"dry_land": ["Great escape", "Make par or better despite a penalty", "hole", func(h: Dictionary) -> bool: return h.holed and h.penalties > 0 and h.strokes <= h.par],

	"round": ["In the clubhouse", "Finish a round of 9 holes or more", "round", func(r: RoundRecord) -> bool: return r.played().size() >= 9],
	"no_bogeys": ["Clean card", "Play 9 holes or more without a bogey", "round", func(r: RoundRecord) -> bool:
		return r.counts() and r.is_whole() and r.played().size() >= 9 and r.played().all(func(h: Dictionary) -> bool: return r.my_row().scores[h.number] <= h.par)],
	"turkey": ["Hat trick", "Make three birdies in a row", "round", func(r: RoundRecord) -> bool: return r.counts() and _longest_run(r, func(over: int) -> bool: return over < 0) >= 3],
	"no_three_putts": ["Smooth roller", "Play 18 holes without a three-putt", "round", func(r: RoundRecord) -> bool:
		return r.counts() and r.is_whole() and r.stats.size() == r.card.holes.size() and r.stats.size() >= 18 and r.stats.values().all(func(s: Dictionary) -> bool: return s.putts >= 0 and s.putts < 3)],
	"break_100": ["Double digits", "Score under 100 over 18 holes", "round", func(r: RoundRecord) -> bool: return _breaks(r, 100)],
	"break_90": ["Eighties club", "Score under 90 over 18 holes", "round", func(r: RoundRecord) -> bool: return _breaks(r, 90)],
	"break_80": ["Single-minded", "Score under 80 over 18 holes", "round", func(r: RoundRecord) -> bool: return _breaks(r, 80)],
	"under_par": ["Red numbers", "Finish 18 holes under par", "round", func(r: RoundRecord) -> bool: return r.counts() and r.is_whole() and r.played().size() >= 18 and r.my_row().to_par < 0],
	"wind": ["Hold on to your cap", "Finish 9 holes or more in wind of 20 mph", "round", func(r: RoundRecord) -> bool: return r.played().size() >= 9 and r.wind_ms >= 20.0 / 2.23694],
	"rain": ["Wet socks", "Finish 9 holes or more started in the rain", "round", func(r: RoundRecord) -> bool: return r.played().size() >= 9 and r.rain],
	"win": ["Bragging rights", "Beat another player", "round", func(r: RoundRecord) -> bool: return r.won()],

	"rounds_10": ["Regular", "Finish 10 rounds", "career", func(all: Array[RoundRecord]) -> bool: return all.size() >= 10],
	"rounds_50": ["Member for life", "Finish 50 rounds", "career", func(all: Array[RoundRecord]) -> bool: return all.size() >= 50],
	"courses_5": ["Away days", "Finish a round on 5 different courses", "career", func(all: Array[RoundRecord]) -> bool: return _courses(all) >= 5],
	"courses_15": ["Globetrotter", "Finish a round on 15 different courses", "career", func(all: Array[RoundRecord]) -> bool: return _courses(all) >= 15],
	"handicap_18": ["Bogey golfer", "Reach a GyroGolf handicap of 18", "career", func(all: Array[RoundRecord]) -> bool: return _best_handicap(all) <= 18.0],
	"handicap_9": ["Single figures", "Reach a GyroGolf handicap of 9", "career", func(all: Array[RoundRecord]) -> bool: return _best_handicap(all) <= 9.0],
	"handicap_0": ["Scratch", "Reach a GyroGolf handicap of 0", "career", func(all: Array[RoundRecord]) -> bool: return _best_handicap(all) <= 0.0],
}


## Ids earned by one finished hole; none with a mulligan. `stats` is what RoundRecorder.hole_stats() gives.
static func from_hole(stats: Dictionary, par: int) -> Array[String]:
	return _earned("hole", stats.merged({ par = par })) if not stats.replayed else [] as Array[String]


## Ids earned by the newest round, also counting its holes.
static func from_round(rounds: Array[RoundRecord]) -> Array[String]:
	var r := rounds[0]
	return _earned("round", r) + _earned("career", rounds) + from_holes(r)


## Ids earned by the single holes of a finished round.
static func from_holes(r: RoundRecord) -> Array[String]:
	var out: Array[String] = []
	for h: Dictionary in r.played():
		if r.stats.has(h.number):
			for id in from_hole(r.stats[h.number], h.par):
				if not id in out:
					out.append(id)
	return out


static func _earned(kind: String, what: Variant) -> Array[String]:
	var out: Array[String] = []
	for id: String in ALL:
		if ALL[id][2] == kind and ALL[id][3].call(what):
			out.append(id)
	return out


## Only on a course of ordinary length: breaking 80 on eighteen par 3s is no feat.
static func _breaks(r: RoundRecord, score: int) -> bool:
	return r.counts() and r.is_whole() and r.played().size() == 18 and r.par() >= 68 and r.my_row().total < score


static func _longest_run(r: RoundRecord, wanted: Callable) -> int:
	var best := 0
	var run := 0
	for h: Dictionary in r.played():
		run = run + 1 if not h.number in r.my_row().picked_up and wanted.call(r.my_row().scores[h.number] - h.par) else 0
		best = maxi(best, run)
	return best


static func _courses(all: Array[RoundRecord]) -> int:
	var seen := {}
	for r in all:
		seen[r.course_id] = true
	return seen.size()


static func _best_handicap(all: Array[RoundRecord]) -> float:
	var best := INF
	for difficulty: StringName in [&"easy", &"normal", &"pro"]:
		var h := Handicap.of(all, difficulty)
		if h.ready:
			best = minf(best, h.value)
	return best
