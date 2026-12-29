class_name PracticeRules
extends RoundRules
## The driving range and the practice greens: one player, no score, the same shot for as long as they
## like. The ball always comes back to the chosen spot.

const LIES := { &"fairway": Surface.FAIRWAY, &"rough": Surface.ROUGH, &"sand": Surface.BUNKER }
const PUTT_MIN_M := 0.6
const PUTT_MAX_M := 14.0
const CHIP_MIN_M := 14.0
const CHIP_MAX_M := 60.0
## Which side of the hole the ball starts on, as a compass heading. The greens rise to the north.
const PUTT_SIDES := { &"uphill": 180.0, &"downhill": 0.0, &"left": 90.0, &"right": 270.0 }

## The last accepted choice, and what happened from there.
var spot := {}
var tries := 0
var holed := 0


func saves() -> bool:
	return false


func flies_over() -> bool:
	return false


func start(p_course: CourseData, p_players: Array[PlayerInfo], p_config: RoundConfig) -> void:
	super(p_course, p_players.slice(0, 1), p_config)
	hole_numbers.clear()
	_set_up.clear()
	for h in course.holes:
		hole_numbers.append(h.number)
	set_spot({ kind = &"range", target = 2 } if config.mode == &"range" else { kind = &"putt", distance_m = 3.048, slope = &"flat", way = &"uphill" })


## False if the choice makes no sense, and nothing changes.
## - {kind = range, target: 0..4}
## - {kind = putt, distance_m, slope: flat/gentle/steep, way: uphill/downhill/left/right (the break)}
## - {kind = chip, distance_m, lie: fairway/rough/sand}
func set_spot(choice: Dictionary) -> bool:
	var number := 0
	var at := PracticeGround.RANGE_TEE
	var distance: Variant = choice.get("distance_m")
	match StringName(str(choice.get("kind", ""))):
		&"range":
			var target: Variant = choice.get("target")
			if not target is int or target < 0 or target >= PracticeGround.RANGE_HOLES.size():
				return false
			number = PracticeGround.RANGE_HOLES[target]
		&"putt":
			var slope := StringName(str(choice.get("slope", "")))
			var way := StringName(str(choice.get("way", "")))
			if not _is_length(distance) or not PracticeGround.PUTT_HOLES.has(slope) or not PUTT_SIDES.has(way):
				return false
			number = PracticeGround.PUTT_HOLES[slope]
			at = _beside(number, PUTT_SIDES[way], clampf(distance, PUTT_MIN_M, PUTT_MAX_M))
		&"chip":
			var lie := StringName(str(choice.get("lie", "")))
			if not _is_length(distance) or not LIES.has(lie):
				return false
			number = PracticeGround.CHIP_HOLE
			var metres := clampf(distance, CHIP_MIN_M, CHIP_MAX_M)
			if lie == &"sand":
				metres = clampf(metres, PracticeGround.SAND_NEAR + 1.5, PracticeGround.SAND_FAR - 1.5)
			at = _beside(number, PracticeGround.CHIP_SIDES[lie], metres)
		_:
			return false
	hole_index = hole_numbers.find(number)
	spot = choice.duplicate()
	tries = 0
	holed = 0
	var from := course.ground(at.x, at.y)
	for id: String in balls:
		var strokes: int = balls[id].strokes
		balls[id] = _new_ball(from)
		balls[id].lie = course.surface_at(at.x, at.y)
		# Never the same number twice, or the picture would take the next shot for the one before.
		balls[id].strokes = strokes
	return true


## Adds to the usual result: mark_m, the distance left to the flag; side_m, how far right of the aimed
## target it finished; tries and holed from this spot.
func apply_shot(player_id: String, shot: ShotResult) -> Dictionary:
	var b: Dictionary = balls[player_id]
	b.strokes += 1
	tries += 1
	var pin := course.pin_position(hole())
	var way := Heading.to_dir(Heading.between(b.pos, pin))
	var in_hole := shot.outcome == ShotResult.HOLED
	if in_hole:
		holed += 1
	var message := ""
	if shot.outcome == ShotResult.OUT:
		message = "Out of bounds"
	elif in_hole:
		message = "Holed!"
	return {
		# The golfer and the crowd judge a holed ball by its strokes, and here each shot stands alone.
		strokes = 1 if in_hole else b.strokes, penalty = 0, message = message, lie = shot.end_surface, pos = shot.end, done = false,
		mark_m = 0.0 if in_hole else Heading.dist(shot.end, pin), side_m = (shot.end - b.pos).dot(way.cross(Vector3.UP)), tries = tries, holed = holed,
	}


func take_drop(_player_id: String) -> Dictionary:
	return {}


func pick_up(_player_id: String) -> Dictionary:
	return {}


func _beside(number: int, side_deg: float, metres: float) -> Vector2:
	var way := Heading.to_dir(side_deg)
	return course.hole(number).pin + Vector2(way.x, way.z) * metres


static func _is_length(v: Variant) -> bool:
	return (v is float or v is int) and is_finite(v)
