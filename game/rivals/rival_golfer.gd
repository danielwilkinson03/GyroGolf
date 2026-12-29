class_name RivalGolfer
## How well a computer golfer plays. It swings through the same physics as a person: the caddie
## says what a perfect swing would be, and the level decides how far from perfect this one is.

## Weakest first. `body` is PlayerInfo.level (how far they hit it) and `tee` PlayerInfo.tee_index.
## The rest are usual errors: face and path in degrees at the ball, power as a share, strike as a
## share off centre, `duff` the chance of catching the ball badly, and the same for putts.
const LEVELS := {
	&"beginner": { name = "Beginner", body = &"junior", tee = 2, face = 3.6, path = 3.0, power = 0.13, strike = 0.3, duff = 0.12, putt_face = 2.6, putt_power = 0.2 },
	&"casual": { name = "Casual", body = &"amateur", tee = 1, face = 2.9, path = 2.4, power = 0.1, strike = 0.22, duff = 0.06, putt_face = 2.15, putt_power = 0.165 },
	&"club": { name = "Club player", body = &"amateur", tee = 1, face = 2.3, path = 1.9, power = 0.08, strike = 0.17, duff = 0.03, putt_face = 1.65, putt_power = 0.125 },
	&"expert": { name = "Expert", body = &"pro", tee = 1, face = 1.9, path = 1.55, power = 0.061, strike = 0.13, duff = 0.012, putt_face = 1.35, putt_power = 0.11 },
	&"tour": { name = "Tour pro", body = &"pro", tee = 0, face = 1.42, path = 1.15, power = 0.045, strike = 0.09, duff = 0.0, putt_face = 1.07, putt_power = 0.09 },
}

## Average strokes over par for 18 holes in a light wind that each level is tuned to stay within, over
## the season's courses. tests/rival_scores.gd measures it.
const TO_PAR := { &"tour": [-3.0, 1.0], &"expert": [1.0, 6.0], &"club": [7.0, 14.0], &"casual": [15.0, 24.0], &"beginner": [27.0, 40.0] }


static func is_level(level: StringName) -> bool:
	return LEVELS.has(level)


## A golfer of this level, ready for a round. Easy difficulty gives them the caddie's best advice;
## swing() undoes the help it also gives, so their mistakes are exactly the ones in LEVELS.
static func player(id: String, name: String, level: StringName, color: Color) -> PlayerInfo:
	var p := PlayerInfo.new()
	p.id = id
	p.name = name
	p.color = color
	p.rival = level
	p.level = LEVELS[level].body
	p.tee_index = LEVELS[level].tee
	p.difficulty = &"easy"
	return p


## Their swing at a shot whose perfect strength is `target_power` (see TurnInfo).
static func swing(level: StringName, putting: bool, target_power: float, rng: RandomNumberGenerator) -> SwingResult:
	var l: Dictionary = LEVELS[level]
	var s := SwingResult.new()
	s.putt = putting
	s.tempo = 3.0
	if putting:
		s.omega = target_power * SwingProfile.new().putt_omega * maxf(0.2, 1.0 + _error(rng, l.putt_power))
		s.face_deg = _before_help(_error(rng, l.putt_face), &"face")
		return s
	s.power = target_power * maxf(0.2, 1.0 + _error(rng, l.power))
	if rng.randf() < l.duff:
		s.power *= rng.randf_range(0.25, 0.7)
	s.omega = s.power * SwingProfile.new().full_omega
	s.face_deg = _before_help(_error(rng, l.face), &"face")
	s.path_deg = _before_help(_error(rng, l.path), &"path")
	s.strike = clampf(1.0 - absf(_error(rng, l.strike)), 0.0, 1.0)
	return s


static func _error(rng: RandomNumberGenerator, usual: float) -> float:
	return clampf(rng.randfn(0.0, usual), -2.5 * usual, 2.5 * usual)


## The swing error that is still `error` after the easy difficulty has softened it.
static func _before_help(error: float, key: StringName) -> float:
	var help: Dictionary = BallPhysics.HELP[&"easy"]
	return 0.0 if error == 0.0 else signf(error) * (help.dead + absf(error) / help[key])
