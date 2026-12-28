class_name CoursePlayer
## A careful automated golfer for checking that a course can be played: from each lie it tries
## several clubs and directions with the game's own ball physics and keeps the best result. It tries
## wider directions only while the straighter ones give nothing good.

const _TURNS: Array[float] = [0.0, 8.0, -8.0, 18.0, -18.0, 32.0, -32.0, 50.0, -50.0]
const MOST_STROKES := 12


## {strokes, par, stuck: Array of reasons}
static func play_course(c: CourseData) -> Dictionary:
	var out := { strokes = 0, par = 0, stuck = [] }
	for h in c.holes:
		for tee in h.tees.size():
			var r := play_hole(c, h, tee)
			if tee == 0:
				out.strokes += r.strokes
				out.par += h.par
			if r.error != "":
				out.stuck.append("hole %d tee %d: %s" % [h.number, tee, r.error])
	return out


## Plays until the ball is on the green, then allows two putts. {strokes, error}
static func play_hole(c: CourseData, h: HoleData, tee: int) -> Dictionary:
	var ball := c.tee_position(h, tee)
	var pin := c.pin_position(h)
	if c.surface_at(pin.x, pin.z) != Surface.GREEN:
		return { strokes = 0, error = "pin is not on a green" }
	if c.surface_at(ball.x, ball.z) != Surface.TEE:
		return { strokes = 0, error = "tee is on " + Surface.NAMES[c.surface_at(ball.x, ball.z)] }
	var strokes := 0
	while c.surface_at(ball.x, ball.z) != Surface.GREEN or not Geometry2D.is_point_in_circle(Vector2(ball.x, ball.z), h.pin, 60.0):
		if strokes >= MOST_STROKES:
			return { strokes = strokes, error = "still %.0f m away after %d shots" % [Heading.dist(ball, pin), strokes] }
		var next := _best_shot(c, h, ball)
		if next == Vector3.INF:
			return { strokes = strokes, error = "no safe shot from (%.0f, %.0f), %.0f m out" % [ball.x, ball.z, Heading.dist(ball, pin)] }
		ball = next
		strokes += 1
	return { strokes = strokes + 2, error = "" }


static func _best_shot(c: CourseData, h: HoleData, ball: Vector3) -> Vector3:
	var lie := c.surface_at(ball.x, ball.z)
	var calm := WeatherState.new()
	calm.wind_ms = 0.0
	calm.gust_ms = 0.0
	var here := Vector2(ball.x, ball.z)
	var to_go := _remaining(h, here)
	var ahead := Shapes.point_along(h.line, Shapes.line_length(h.line) - to_go + minf(200.0, to_go))
	var player := PlayerInfo.new()
	var best := Vector3.INF
	var best_score := INF
	var on_green := false
	for turn in _TURNS:
		for target: Vector2 in [ahead, h.pin]:
			for club: StringName in [&"DR", &"5I", &"8I", &"SW"]:
				if club == &"DR" and lie != Surface.TEE:
					continue
				for power: float in ([1.0, 0.8, 0.6, 0.4] if to_go > 60.0 else [0.6, 0.45, 0.3, 0.2, 0.12]):
					var swing := SwingResult.new()
					swing.power = power
					var setup := ShotSetup.new()
					setup.club_id = club
					var aim := Heading.between(ball, Vector3(target.x, 0.0, target.y)) + turn
					var shot := BallPhysics.simulate(c, ball, BallPhysics.launch(swing, setup, lie, player), aim, calm, Vector3.INF, 0, true)
					if shot.outcome != ShotResult.REST:
						continue
					var left := _remaining(h, Vector2(shot.end.x, shot.end.z))
					if left > to_go - 5.0 and shot.end_surface != Surface.GREEN:
						continue
					var score := left + (40.0 if shot.end_surface in [Surface.BUNKER, Surface.WOODS, Surface.DEEP_ROUGH] else 0.0)
					if score < best_score:
						best_score = score
						best = shot.end
						on_green = shot.end_surface == Surface.GREEN and shot.end.distance_to(Vector3(h.pin.x, shot.end.y, h.pin.y)) < 60.0
		if on_green or best_score < maxf(to_go * 0.5, to_go - 110.0):
			break
	return best


## Distance still to go, following the hole.
static func _remaining(h: HoleData, p: Vector2) -> float:
	var best := INF
	var after := 0.0
	for i in range(h.line.size() - 2, -1, -1):
		var q := Geometry2D.get_closest_point_to_segment(p, h.line[i], h.line[i + 1])
		best = minf(best, p.distance_to(q) + q.distance_to(h.line[i + 1]) + after)
		after += h.line[i].distance_to(h.line[i + 1])
	return best
