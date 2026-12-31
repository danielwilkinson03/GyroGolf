class_name ShotReplay
extends RefCounted
## A shot that was played on this hole, with everything needed to show it again. Every phone keeps
## its own from the events it gets, so replays need nothing from the other phones.

var course: CourseData
var turn: TurnInfo
var player: PlayerInfo
var look := 0                       ## the player's place in the round, which picks the golfer's look
var shot: ShotResult
var swing: SwingResult
var weather := WeatherState.new()
var course_name := ""
## What it was worth; see ShotValue.
var value := 0.0
## The `outcome` event, {} until it arrives.
var outcome := {}


static func best_of(replays: Array[ShotReplay]) -> ShotReplay:
	var best: ShotReplay
	for r in replays:
		if r.value >= ShotValue.WORTH_SEEING and (not best or r.value > best.value):
			best = r
	return best


## The words that go with it: {name, color, where, result, credit}.
func caption(units: StringName) -> Dictionary:
	var club := Clubs.display_name(turn.setup.club_id)
	return {
		name = player.name, color = player.color,
		# The practice ground's holes are only targets.
		where = club if course.id == PracticeGround.ID else "Hole %d, par %d  ·  %s" % [turn.hole, turn.par, club],
		course = course_name, result = result(units), credit = course.attribution,
	}


## "Holed for birdie", "4 ft from the hole", "268 yd".
func result(units: StringName) -> String:
	match shot.outcome:
		ShotResult.HOLED:
			var strokes := turn.stroke
			var name: String = { -3: "albatross", -2: "eagle", -1: "birdie", 0: "par" }.get(strokes - turn.par, "")
			return "Hole in one" if strokes == 1 else "Holed for " + name if name != "" else "Holed"
		ShotResult.WATER:
			return "In the water"
		ShotResult.OUT:
			return "Out of bounds"
	var left := Heading.dist(shot.end, turn.pin)
	if left < 25.0:
		return Kit.short_distance(left, units) + " from the hole"
	return Kit.distance(shot.total_m, units)
