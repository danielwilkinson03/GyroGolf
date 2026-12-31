class_name ShotValue
## How good a shot was, as strokes gained: how many shots a tour professional needs on average from
## where the ball was, less how many from where it ended, less the one just played. It compares a
## drive, a chip and a putt fairly. The averages are close to those published by Mark Broadie.

## Less than this and the hole had nothing worth replaying: a tap-in gains almost nothing.
const WORTH_SEEING := 0.1

const YARD := 0.9144
const FOOT := 0.3048
## Distance -> average strokes to hole out.
const TEE := { 100: 2.92, 150: 2.98, 200: 3.12, 240: 3.25, 280: 3.65, 320: 3.79, 360: 3.92, 400: 3.99, 440: 4.08, 480: 4.41, 520: 4.65, 560: 4.74, 600: 4.82 }
const FAIRWAY := { 0: 2.1, 20: 2.40, 40: 2.60, 60: 2.70, 100: 2.80, 140: 2.91, 180: 3.08, 200: 3.19, 240: 3.45, 280: 3.69, 320: 3.78, 400: 3.88, 500: 4.25, 600: 4.6 }
const PUTT := { 0: 1.0, 3: 1.04, 4: 1.13, 5: 1.23, 6: 1.34, 8: 1.50, 10: 1.61, 15: 1.78, 20: 1.87, 30: 1.98, 40: 2.06, 60: 2.21, 90: 2.40 }


static func of(turn: TurnInfo, shot: ShotResult) -> float:
	# Lost balls cost a penalty and are never the best shot.
	if shot.outcome in [ShotResult.WATER, ShotResult.OUT]:
		return -1.0
	var after := 0.0
	if shot.outcome != ShotResult.HOLED:
		after = expected(shot.end_surface, Heading.dist(shot.end, turn.pin))
	return expected(turn.lie, turn.distance_m) - after - 1.0


static func expected(lie: int, distance_m: float) -> float:
	match lie:
		Surface.GREEN:
			return _read(PUTT, distance_m / FOOT)
		Surface.TEE:
			return _read(TEE, distance_m / YARD)
		Surface.ROUGH:
			return _read(FAIRWAY, distance_m / YARD) + 0.2
		Surface.BUNKER, Surface.DEEP_ROUGH:
			return _read(FAIRWAY, distance_m / YARD) + 0.35
		Surface.WOODS:
			return _read(FAIRWAY, distance_m / YARD) + 0.8
	return _read(FAIRWAY, distance_m / YARD)


static func _read(table: Dictionary, x: float) -> float:
	var before := -1
	for at: int in table:
		if x <= at:
			return table[at] if before < 0 else remap(x, before, at, table[before], table[at])
		before = at
	return table[before] + (x - before) * 0.004
