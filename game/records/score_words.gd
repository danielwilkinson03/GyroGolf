class_name ScoreWords
## Dates, scores and bests in words, the same on every records screen.

const MONTHS: Array[String] = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

## GolfStats.bests() keys -> title, in the order they are shown.
const BESTS := {
	"score_18": "Best 18 holes", "score_9": "Best 9 holes", "points_18": "Most Stableford points", "birdies": "Most birdies in a round",
	"putts_18": "Fewest putts, 18 holes", "drive": "Longest drive", "putt": "Longest putt holed", "chip": "Longest shot holed", "near": "Closest tee shot, par 3",
}


## In the phone's own time zone.
static func date(at: int) -> String:
	var d := Time.get_datetime_dict_from_unix_time(at + int(Time.get_time_zone_from_system().bias) * 60)
	return "%s %d, %d" % [MONTHS[d.month - 1], d.day, d.year]


static func best(key: String, value: float, units: StringName) -> String:
	match key:
		"score_18", "score_9":
			return Kit.to_par(roundi(value))
		"drive", "chip":
			return Kit.distance(value, units)
		"putt":
			return Kit.short_distance(value, units)
		"near":
			return "Hole in one" if value == 0.0 else Kit.short_distance(value, units)
	return str(roundi(value))


## A part of 1, or a dash when there is nothing to go on.
static func percent(v: float) -> String:
	return "–" if v < 0.0 else "%d%%" % roundi(v * 100.0)


static func number(v: float) -> String:
	return "–" if v < 0.0 else "%.1f" % v


## What a round just beat, or "".
static func news(new_bests: Array[String], r: RoundRecord, units: StringName) -> String:
	var parts := PackedStringArray()
	for key: String in BESTS:
		if key in new_bests:
			parts.append("%s: %s" % [BESTS[key].to_lower(), best(key, GolfStats.of_round(r)[key], units)])
	return "" if parts.is_empty() else "New personal best: " + ", ".join(parts.slice(0, 3))


## Just earned, however many at once.
static func achievement(ids: Array[String]) -> String:
	if ids.size() == 1:
		return "Achievement: %s. %s." % [Achievements.ALL[ids[0]][0], Achievements.ALL[ids[0]][1]]
	return "%d achievements: %s" % [ids.size(), ", ".join(ids.slice(0, 4).map(func(id: String) -> String: return Achievements.ALL[id][0]))]


## What Records.restore() brought back.
static func restored(got: Dictionary) -> String:
	var parts := PackedStringArray()
	for pair: Array in [[got.rounds, "round"], [got.courses, "course"]]:
		if pair[0]:
			parts.append(Kit.plural(pair[0], pair[1]))
	var text := "Restored your settings and swing setup%s." % (", and " + " and ".join(parts) if parts.size() else "")
	return text + (" %s couldn't be used." % Kit.plural(got.skipped, "course") if got.skipped else "") + left_out(got.left_out)


## Backup.OTHERS that had to stay out of a backup or a restore. Starts with a space, or is "".
static func left_out(pieces: PackedStringArray) -> String:
	const NAMES := { "practice": "practice", "swings": "coach's swings", "season": "season" }
	return " Your %s couldn't be included." % " and ".join(Array(pieces).map(func(p: String) -> String: return NAMES.get(p, p))) if pieces.size() else ""
