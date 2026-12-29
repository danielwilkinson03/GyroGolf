class_name FieldScores
## Scores for the golfers nobody sees: a whole field has no time to play every shot, so their hole
## scores are drawn from averages that were measured by playing RivalGolfer through the real courses
## (tests/rival_scores.gd).

## Strokes over par that a hole costs a level more than a tour pro, for par 3, 4 and 5.
const MORE_THAN_TOUR := {
	&"beginner": [1.2, 1.9, 2.0],
	&"casual": [0.7, 1.1, 1.1],
	&"club": [0.4, 0.6, 0.65],
	&"expert": [0.12, 0.2, 0.22],
	&"tour": [0.0, 0.0, 0.0],
}
## How much one hole's score varies.
const HOLE_SPREAD := { &"beginner": 1.1, &"casual": 0.95, &"club": 0.85, &"expert": 0.75, &"tour": 0.66 }
## How much a golfer's day varies, in strokes over 18 holes.
const DAY_SPREAD := 0.9
## The measured averages are for a light wind; each m/s more costs this much over 18 holes.
const WIND_COST := 0.3
const USUAL_WIND := 3.0
## Tour averages over par by par, and what each 100 m longer than usual adds, for unmeasured courses.
const TOUR_AVERAGE := { 3: [0.0, 165.0, 0.25], 4: [0.0, 390.0, 0.2], 5: [-0.4, 500.0, 0.3] }


## hole number -> [par, a tour pro's average over par].
static func holes_of(course: CourseData) -> Dictionary:
	var measured: Array = CourseScores.TOUR.get(course.id, [])
	var out := {}
	for i in course.holes.size():
		var h := course.holes[i]
		out[h.number] = [h.par, measured[i][1] if measured.size() == course.holes.size() and measured[i][0] == h.par else usual(h)]
	return out


## What a hole of this par and length usually costs a tour pro.
static func usual(h: HoleData) -> float:
	var average: Array = TOUR_AVERAGE[clampi(h.par, 3, 5)]
	return average[0] + clampf((h.length_m - average[1]) / 100.0, -1.5, 1.5) * average[2]


## The same without loading the course: {} if it isn't one of the measured ones.
static func holes_by_id(course_id: String) -> Dictionary:
	var out := {}
	for i in CourseScores.TOUR.get(course_id, []).size():
		out[i + 1] = CourseScores.TOUR[course_id][i]
	return out


## One golfer's strokes on each of `numbers`. `rating`: strokes per 18 holes better (-) or worse (+)
## than usual for the level.
static func draw(holes: Dictionary, numbers: PackedInt32Array, level: StringName, rating: float, wind_ms: float, rng: RandomNumberGenerator) -> PackedInt32Array:
	var day := (rating + rng.randfn(0.0, DAY_SPREAD) + (wind_ms - USUAL_WIND) * WIND_COST) / 18.0
	var out := PackedInt32Array()
	for n in numbers:
		var par: int = holes[n][0]
		var mean: float = holes[n][1] + MORE_THAN_TOUR[level][clampi(par, 3, 5) - 3] + day
		var over := roundi(rng.randfn(mean, HOLE_SPREAD[level]))
		out.append(par + clampi(over, -1 if par == 3 else -2, 10 - par))
	return out
