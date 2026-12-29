class_name ReplayDirector
## Plans how a shot is shown again: which cameras, and how fast time runs. Pure functions, like
## ShotDirector, so planning runs on a worker thread and tests can check every frame.

const START := -StageGolfer.IMPACT      ## the replay opens with the whole swing
const HOLD := 1.6                       ## seconds the picture holds at the end
const SWING_VIEW_ENDS := 0.45           ## when the view of the golfer cuts away, in shot time
const SLOWEST := 0.2

const HIGHLIGHT := &"highlight"
const NAMES: Dictionary[StringName, String] = {
	HIGHLIGHT: "Highlight", &"tv": "TV", &"ball": "Ball", &"side": "Side", &"green": "Green", &"hole": "Hole",
}


class Plan:
	var tracks: Array[CameraTrack] = []
	## The shot time to show at each CameraTrack.STEP of screen time.
	var clock := PackedFloat32Array()

	func length() -> float:
		return (clock.size() - 1) * CameraTrack.STEP

	func shot_time(screen_t: float) -> float:
		var f := clampf(screen_t / CameraTrack.STEP, 0.0, clock.size() - 1.0)
		var i := int(f)
		return lerpf(clock[i], clock[mini(i + 1, clock.size() - 1)], f - i)

	func screen_time(shot_t: float) -> float:
		return clock.bsearch(shot_t) * CameraTrack.STEP


static func is_putt(shot: ShotResult) -> bool:
	return shot.landing_t < 0.3 or shot.launch.launch_deg < 1.0


## The angles on offer for a shot, best first.
static func angles(shot: ShotResult) -> Array[StringName]:
	if is_putt(shot):
		return [HIGHLIGHT, &"tv", &"side", &"hole"]
	return [HIGHLIGHT, &"tv", &"ball", &"side", &"green"]


static func plan(replay: ShotReplay, angle: StringName, slow: bool, aspect := 16.0 / 9.0) -> Plan:
	var course := replay.course
	var turn := replay.turn
	var shot := replay.shot
	var aim := turn.setup.aim_deg
	var left := replay.player.left_handed
	var view := ShotDirector.turn_view(course, turn, left, aspect)
	var last := shot.duration() + HOLD
	var out := Plan.new()
	match angle:
		&"ball" when not is_putt(shot):
			out.tracks.append(_ride(course, shot, view, last))
			_close_in(out.tracks[0], shot, turn.pin)
		&"side":
			out.tracks.append(ShotDirector.from_address(shot, view, minf(0.5, last)))
			out.tracks.append(_side(course, shot, 0.5, last))
		&"green" when not is_putt(shot):
			out.tracks.append(ShotDirector.from_address(shot, view, 0.5))
			out.tracks.append(ShotDirector.landing_view(course, shot, 0.5, last, turn.pin))
			_close_in(out.tracks[1], shot, turn.pin)
		&"hole" when is_putt(shot):
			out.tracks.append(ShotDirector.cup_view(course, shot, START, last, turn.pin))
		_:
			out.tracks = ShotDirector.plan(course, shot, view, aim, turn.pin)
			if angle != &"tv":
				_close_in(out.tracks[-1], shot, turn.pin)
				out.tracks.push_front(_golfer(course, turn, left))
	out.clock = _clock(shot, last, slow, slow or angle == HIGHLIGHT)
	return out


## `slow`: the whole shot at half speed. `linger`: slower still through the strike and the finish.
static func _clock(shot: ShotResult, last: float, slow: bool, linger: bool) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var t := START
	# What the finish is depends on the shot: the ball dropping, or how it lands.
	var from := shot.landing_t - 0.15
	var until := shot.landing_t + 0.5
	if shot.outcome == ShotResult.HOLED or is_putt(shot):
		from = shot.duration() - 0.5
		until = shot.duration() + 0.1
	while t < last:
		out.append(t)
		var speed := 0.5 if slow and t > 0.0 and t < shot.duration() else 1.0
		if linger:
			speed = lerpf(speed, SLOWEST, _within(t, -0.22, 0.1))
			speed = lerpf(speed, 0.35, _within(t, from, until))
		t += CameraTrack.STEP * speed
	out.append(last)
	return out


## 1 between the two times, easing over a moment outside them.
static func _within(t: float, from: float, until: float) -> float:
	return smoothstep(from - 0.15, from, t) * (1.0 - smoothstep(until, until + 0.15, t))


## Zooms in on the ball as it settles. The live camera stays wider, because a player wants to see where
## the ball is. Near the flag the picture stays wide enough for both.
static func _close_in(track: CameraTrack, shot: ShotResult, pin: Vector3) -> void:
	if is_putt(shot) or Heading.dist(shot.end, pin) < 25.0:
		return
	for i in track.pos.size():
		var t := track.start + i * CameraTrack.STEP
		var share := smoothstep(shot.landing_t + 0.4, maxf(shot.duration() - 0.5, shot.landing_t + 1.0), t)
		var to_ball := shot.position_at(t) - track.pos[i]
		var close := rad_to_deg(2.0 * atan(1.3 / maxf(to_ball.length(), 1.0)))
		track.fov[i] = lerpf(track.fov[i], minf(close, track.fov[i]), share)
		track.dir[i] = CameraTrack.keep_in_frame(track.dir[i].slerp(to_ball.normalized(), share * 0.7).normalized(), to_ball, track.fov[i])


## Facing the golfer across the ball, a little toward the target.
static func _golfer(course: CourseData, turn: TurnInfo, left_handed: bool) -> CameraTrack:
	var ahead := Heading.to_dir(turn.setup.aim_deg)
	var across := ahead.cross(Vector3.UP) * (-1.0 if left_handed else 1.0)
	var middle := course.ground(turn.ball.x, turn.ball.z) - across * 0.35 + Vector3.UP * 0.95
	var best := middle + across * 4.3
	best.y = maxf(best.y, course.height_at(best.x, best.z) + Sight.GROUND_CLEARANCE)
	var found := false
	for distance: float in [4.6, 3.6]:
		for angle: float in [-22.0, -5.0, 15.0, -40.0, 35.0, 60.0]:
			var p := middle + (across.rotated(Vector3.UP, deg_to_rad(angle) * (1.0 if left_handed else -1.0))) * distance
			p.y = maxf(middle.y + 0.1, course.height_at(p.x, p.z) + 0.6)
			if not found and not Sight.in_tree(course, p, 0.3) and Sight.clear(course, p, middle):
				best = p
				found = true
	var track := CameraTrack.new()
	track.start = START
	for i in ceili((SWING_VIEW_ENDS - START) / CameraTrack.STEP) + 1:
		track.pos.append(best)
		track.dir.append((middle - best).normalized())
		track.fov.append(36.0)
	return track


## One take from behind the golfer to where the ball stops, trailing the ball like a drone.
static func _ride(course: CourseData, shot: ShotResult, view: Dictionary, last: float) -> CameraTrack:
	var track := CameraTrack.new()
	var balls := ShotDirector.ball_path(shot, 0.0, last)
	var line := shot.end - shot.points[0]
	line.y = 0.0
	line = line.normalized()
	var back := clampf(shot.total_m * 0.06, 3.5, 9.0)
	var at: Vector3 = view.pos
	for ball in balls:
		var want := ball - line * back + Vector3.UP * back * 0.35
		at = at.lerp(want, 1.0 - exp(-4.0 * CameraTrack.STEP))
		track.pos.append(at)
	track.pos = CameraTrack.smooth(track.pos, 0.3)
	ShotDirector.float_over(course, track)
	for i in balls.size():
		var since := smoothstep(0.0, 0.9, i * CameraTrack.STEP)
		track.dir.append((view.dir as Vector3).slerp((balls[i] - track.pos[i]).normalized(), since).normalized())
		track.fov.append(lerpf(view.fov, 50.0, since))
	track.finish(balls, 0.4)
	return track


## From beside the line, far enough out to see the whole shape of the flight.
static func _side(course: CourseData, shot: ShotResult, from: float, until: float) -> CameraTrack:
	var track := CameraTrack.new()
	track.start = from
	var balls := ShotDirector.ball_path(shot, from, until)
	var line := shot.end - shot.points[0]
	line.y = 0.0
	var length := line.length()
	line = line.normalized() if length > 0.1 else Vector3.FORWARD
	var across := line.cross(Vector3.UP)
	var middle := shot.points[0].lerp(shot.end, 0.55)
	var best := middle + Vector3.UP * 20.0
	var best_score := -INF
	for share: float in [0.55, 0.4, 0.28, 0.75]:
		for height: float in [0.1, 0.2, 0.35]:
			for side: float in [1.0, -1.0]:
				var away := maxf(length * share, 3.0)
				var p := middle + across * side * away
				p.y = maxf(course.height_at(p.x, p.z), middle.y) + maxf(away * height, 1.0)
				var score := -height - absf(share - 0.55)
				if Sight.in_tree(course, p, 1.0):
					continue
				for i in 13:
					if not Sight.clear(course, p, balls[(balls.size() - 1) * i / 12] + Vector3.UP * 0.08):
						score -= 0.6 if i < 12 else 1.8
				if score > best_score:
					best_score = score
					best = p
	for ball in balls:
		var away := ball.distance_to(best)
		track.pos.append(best)
		track.dir.append((ball - best).normalized())
		# Closes in as the ball settles.
		var settled := smoothstep(shot.landing_t - 0.5, shot.duration(), from + track.fov.size() * CameraTrack.STEP)
		track.fov.append(lerpf(44.0, clampf(rad_to_deg(2.0 * atan(maxf(4.0, away * 0.09) / away)), 10.0, 40.0), settled))
	track.finish(balls, 0.4)
	return track
