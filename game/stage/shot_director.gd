class_name ShotDirector
## Chooses the cameras: where they stand, when to cut, and the hole flyover. Pure functions on
## CourseData, so planning runs on a worker thread and tests can check every frame of it.

const HOLD := 1.1              ## seconds the picture holds after the ball stops
const FULL_FOV := 46.0
const PUTT_FOV := 42.0
## At address the ball sits this far below the middle, as a share of half the picture's height, so
## that it and the golfer's feet clear the swing meter along the bottom.
const BALL_BELOW_MIDDLE := 0.26


const GOLFER_STANDS := 0.7             ## metres from the ball


## The view before a shot: {pos, dir, fov}. Behind the ball, on the open side of the golfer.
static func address(course: CourseData, ball: Vector3, aim_deg: float, target: Vector3, putting: bool, left_handed: bool) -> Dictionary:
	var ahead := Heading.to_dir(aim_deg)
	var right := ahead.cross(Vector3.UP) * (-1.0 if left_handed else 1.0)
	var fov := PUTT_FOV if putting else FULL_FOV
	var reach := maxf(Heading.dist(ball, target), 2.0)
	var backs: Array[float] = [6.2, 5.0, 4.0, 3.0, 2.2]
	var heights: Array[float] = [2.0, 1.4, 2.8, 1.0]
	if putting:
		var back := clampf(3.9 + reach * 0.1, 4.3, 5.4)
		backs = [back, back * 0.75, 2.4]
		heights = [1.3, 1.1, 2.0]
	var best := {}
	var best_score := -INF
	var rank := 0.0
	for back in backs:
		for height in heights:
			for side: float in [0.75, 0.25, 1.6, -1.6, 3.5, -3.5]:
				rank += 1.0
				var p := ball - ahead * back + right * side
				p.y = maxf(course.height_at(p.x, p.z) + minf(height, 1.0), ball.y + height)
				var score := -rank * 0.02
				if Sight.in_tree(course, p, 0.3):
					score -= 4.0
				if not Sight.clear(course, p, ball + Vector3.UP * 0.1):
					score -= 2.0
				if not Sight.clear(course, p, p + ahead * minf(12.0, reach) + Vector3.UP * 0.5):
					score -= 1.0
				if score > best_score:
					best_score = score
					best = { pos = p, fov = fov }
				if score > -1.0:
					break
			if best_score > -1.0:
				break
		if best_score > -1.0:
			break
	var pos: Vector3 = best.pos
	var to_ball := ball - pos
	var level := clampf(atan2(target.y - pos.y, Heading.dist(pos, target)), -0.3, 0.3)
	var down := atan2(to_ball.y, Vector2(to_ball.x, to_ball.z).length())
	var pitch := minf(level, down + atan(BALL_BELOW_MIDDLE * tan(deg_to_rad(fov * 0.5))))
	best.dir = CameraTrack.keep_in_frame(ahead * cos(pitch) + Vector3.UP * sin(pitch), to_ball, fov)
	return best


## The address view for a turn, on a screen `aspect` times as wide as tall.
static func turn_view(course: CourseData, turn: TurnInfo, left_handed: bool, aspect := 16.0 / 9.0) -> Dictionary:
	var target := turn.pin
	if not turn.putting:
		target = turn.ball + Heading.to_dir(turn.setup.aim_deg) * turn.distance_m
		target.y = turn.pin.y
	var view := address(course, turn.ball, turn.setup.aim_deg, target, turn.putting, left_handed)
	var stands := Heading.to_dir(turn.setup.aim_deg).cross(Vector3.UP) * (GOLFER_STANDS if left_handed else -GOLFER_STANDS)
	view.dir = _toward(view, turn.ball, turn.ball + stands, aspect)
	return view


## Turns a view sideways just far enough that a narrow screen doesn't cut the golfer off. The target
## stays in the picture on the other side, unless trees pushed the camera so far out that the ball needs the room.
static func _toward(view: Dictionary, ball: Vector3, golfer: Vector3, aspect: float) -> Vector3:
	var dir: Vector3 = view.dir
	var ahead := Vector2(dir.x, dir.z)
	var off := ahead.angle_to(Vector2(golfer.x - view.pos.x, golfer.z - view.pos.z))
	var ball_off := ahead.angle_to(Vector2(ball.x - view.pos.x, ball.z - view.pos.z))
	var half := atan(tan(deg_to_rad(StageCamera.tall_fov(view.fov, aspect)) * 0.5) * aspect)
	var turn := clampf(absf(off) - half * 0.6, 0.0, half * 0.55) * signf(off)
	turn = clampf(turn, ball_off - half * 0.6, ball_off + half * 0.6)
	return dir.rotated(Vector3.UP, -turn)


## The takes for a shot, in order. `view` is the address view, `pin` may be Vector3.INF.
static func plan(course: CourseData, shot: ShotResult, view: Dictionary, aim_deg: float, pin: Vector3) -> Array[CameraTrack]:
	var last := shot.duration() + HOLD
	if shot.landing_t < 0.3 or shot.launch.launch_deg < 1.0:
		return _plan_putt(course, shot, view, aim_deg, pin, last)
	var flight := shot.landing_t
	var out: Array[CameraTrack] = []
	if shot.carry_m < 12.0:
		out.append(from_address(shot, view, last))
		if _seen(course, out[0], shot) > 0.95:
			return out
		out.clear()
	var first := clampf(flight * 0.4, 0.7, 2.2)
	if flight < 3.6:
		first = clampf(flight * 0.55, 0.5, 1.6)
	# Leave the golfer's view as soon as a tree or a hill would hide the ball.
	var t := 0.4
	while t < first:
		if not Sight.clear(course, view.pos, shot.position_at(t)):
			first = maxf(t - 0.1, 0.4)
			break
		t += 0.1
	out.append(from_address(shot, view, first))
	var landing := maxf(flight - 1.3, first)
	if landing - first < 0.9:
		landing = first
	else:
		out.append(_chase(course, shot, first, landing))
	out.append(landing_view(course, shot, landing, last, pin))
	return out


static func track_at(tracks: Array[CameraTrack], t: float) -> CameraTrack:
	for track in tracks:
		if t < track.end():
			return track
	return tracks[-1]


## Fixed camera behind the golfer that follows the ball up.
static func from_address(shot: ShotResult, view: Dictionary, until: float) -> CameraTrack:
	var track := CameraTrack.new()
	var balls := ball_path(shot, 0.0, until)
	for i in balls.size():
		var look := (balls[i] - (view.pos as Vector3)).normalized()
		# Keep the ground in the picture for as long as the ball allows.
		look.y = minf(look.y, sin(deg_to_rad(view.fov * 0.3)))
		var since := smoothstep(0.0, 0.9, i * CameraTrack.STEP)
		track.pos.append(view.pos)
		track.dir.append((view.dir as Vector3).slerp(look.normalized(), since))
		track.fov.append(view.fov + 8.0 * since)
	track.finish(balls, 0.35)
	return track


## Flies along behind the ball.
static func _chase(course: CourseData, shot: ShotResult, from: float, until: float) -> CameraTrack:
	var best: CameraTrack
	var best_seen := -1.0
	for back: float in [13.0, 7.0, 3.5]:
		var track := CameraTrack.new()
		track.start = from
		var balls := ball_path(shot, from, until)
		var landing := shot.landing
		var line := landing - shot.points[0]
		line.y = 0.0
		line = line.normalized()
		for ball in balls:
			track.pos.append(ball - line * back + Vector3.UP * back * 0.24)
			track.fov.append(52.0)
		float_over(course, track)
		for i in balls.size():
			var to_ball := (balls[i] - track.pos[i]).normalized()
			var to_landing := (landing - track.pos[i]).normalized()
			track.dir.append(to_ball.slerp(to_landing, 0.45))
		track.finish(balls, 0.5)
		var seen := _seen(course, track, shot)
		if seen > best_seen + 0.02:
			best_seen = seen
			best = track
		if seen >= 1.0:
			break
	return best


## A camera near where the ball comes to rest, usually past it and looking back, zooming as it arrives.
static func landing_view(course: CourseData, shot: ShotResult, from: float, until: float, pin: Vector3) -> CameraTrack:
	var line := shot.landing - shot.points[0]
	line.y = 0.0
	line = line.normalized() if line.length() > 0.1 else Vector3.FORWARD
	var roll := Heading.dist(shot.landing, shot.end)
	var middle := shot.end.lerp(shot.landing, 0.3)
	var near_pin := pin.is_finite() and Heading.dist(shot.end, pin) < 25.0
	var balls := ball_path(shot, from, until)
	var best_pos := shot.end + Vector3.UP * 12.0
	var best_score := -INF
	# With a flag nearby, put it in the background of the ball's resting place.
	var angles: Array[float] = [35.0, -35.0, 65.0, -65.0, 100.0, -100.0, 140.0, -140.0, 170.0]
	for height: float in [2.4, 4.5, 8.0, 14.0]:
		for radius: float in [11.0, 16.0, 7.0, 24.0]:
			for k in angles.size():
				var p := middle + line.rotated(Vector3.UP, deg_to_rad(angles[k])) * (radius + minf(roll * 0.35, 12.0))
				p.y = maxf(course.height_at(p.x, p.z) + minf(height, 2.0), shot.end.y + height)
				var score := -0.03 * k - 0.05 * height - 0.01 * absf(radius - 11.0)
				if near_pin:
					var to_end := shot.end - p
					var to_pin := pin - p
					score += 0.5 * (1.0 - clampf(rad_to_deg(Vector2(to_end.x, to_end.z).angle_to(Vector2(to_pin.x, to_pin.z))) ** 2 / 400.0, 0.0, 1.0))
					if Heading.dist(p, pin) < 3.0:
						score -= 1.0
				if course.surface_at(p.x, p.z) == Surface.OUT:
					score -= 0.4
				if score <= best_score:
					continue
				if Sight.in_tree(course, p, 1.0):
					continue
				var hidden := 0
				var pan := 0.0
				var step := (balls.size() - 1) / 12.0
				for i in 13:
					var ball := balls[int(step * i)]
					if i > 0:
						pan = maxf(pan, (ball - p).angle_to(balls[int(step * (i - 1))] - p) / (step * CameraTrack.STEP))
					if not Sight.clear(course, p, ball + Vector3.UP * 0.08):
						hidden += 3 if i == 12 else 1
				score -= hidden * 0.6
				# A ball passing close by would make the camera whip round.
				score -= maxf(rad_to_deg(pan) - 50.0, 0.0) * 0.03
				if score > best_score:
					best_score = score
					best_pos = p
	var track := CameraTrack.new()
	track.start = from
	for ball in balls:
		# Wide enough for the ball and the spot it is heading for, closing in as they meet.
		var to_ball := ball - best_pos
		var to_middle := middle - best_pos
		var close := clampf(rad_to_deg(2.0 * atan(6.5 / maxf(to_ball.length(), 1.0))), 20.0, 44.0)
		var both := rad_to_deg(to_ball.angle_to(to_middle)) / 0.65
		track.pos.append(best_pos)
		track.fov.append(clampf(both, close, 62.0))
		track.dir.append(to_ball.normalized().slerp(to_middle.normalized(), 0.5 * smoothstep(3.0, 15.0, both)))
	track.finish(balls, 0.3)
	return track


static func _plan_putt(course: CourseData, shot: ShotResult, view: Dictionary, aim_deg: float, pin: Vector3, last: float) -> Array[CameraTrack]:
	var out: Array[CameraTrack] = []
	var ahead := Heading.to_dir(aim_deg)
	var length := Heading.dist(shot.points[0], shot.end)
	var cup_cam := pin.is_finite() and length > 4.0 and Heading.dist(shot.end, pin) < 2.5
	var until := shot.duration() * 0.5 if cup_cam else last
	# Walk after the ball, never closer than the address view was.
	var follow := CameraTrack.new()
	var balls := ball_path(shot, 0.0, until)
	var offset: Vector3 = view.pos - shot.points[0]
	for ball in balls:
		var gone := maxf((ball - shot.points[0]).dot(ahead), 0.0)
		var p := shot.points[0] + offset + ahead * maxf(gone - 0.8, 0.0) * 0.85
		p.y = course.height_at(p.x, p.z) + maxf(offset.y - gone * 0.03, 1.1)
		follow.pos.append(p)
		follow.fov.append(view.fov)
	follow.pos = CameraTrack.smooth(follow.pos, 0.5)
	for i in balls.size():
		follow.pos[i] = Sight.lift(course, follow.pos[i])
		var to_ball := (balls[i] - follow.pos[i]).normalized()
		follow.dir.append((view.dir as Vector3).slerp(to_ball, smoothstep(0.0, 1.2, i * CameraTrack.STEP) * 0.7))
	follow.finish(balls, 0.4)
	out.append(follow)
	if cup_cam:
		out.append(cup_view(course, shot, until, last, pin))
	return out


## Low behind the hole, watching the ball come in.
static func cup_view(course: CourseData, shot: ShotResult, from: float, until: float, pin: Vector3) -> CameraTrack:
	var line := pin - shot.position_at(from)
	line.y = 0.0
	line = line.normalized()
	var past := maxf((shot.end - pin).dot(line), 0.0)
	var balls := ball_path(shot, from, until)
	var best := pin + Vector3.UP * 3.0
	for height: float in [0.6, 1.0, 1.6, 2.4]:
		var found := false
		for angle: float in [22.0, -22.0, 45.0, -45.0]:
			var p := pin + line.rotated(Vector3.UP, deg_to_rad(angle)) * (past + 2.8)
			p.y = course.height_at(p.x, p.z) + height
			if not Sight.in_tree(course, p) and Sight.clear(course, p, balls[0] + Vector3.UP * 0.06):
				best = p
				found = true
				break
		if found:
			break
	var track := CameraTrack.new()
	track.start = from
	for ball in balls:
		track.pos.append(best)
		track.dir.append((ball.lerp(pin, 0.4) - best).normalized())
		track.fov.append(clampf(rad_to_deg(2.0 * atan(1.5 / maxf(ball.distance_to(best), 0.5))), 24.0, 42.0))
	track.finish(balls, 0.3)
	return track


## The view of the golfer after a holed or a lost ball. `at` is the ball's old position.
static func reaction(course: CourseData, at: Vector3, aim_deg: float, left_handed: bool) -> Dictionary:
	var ahead := Heading.to_dir(aim_deg)
	var golfer := at - ahead.cross(Vector3.UP) * (-0.7 if left_handed else 0.7)
	var chest := course.ground(golfer.x, golfer.z) + Vector3.UP * 1.15
	var facing := (at - golfer).normalized()
	# Both reactions turn the golfer 55 degrees toward the target.
	var toward := -1.0 if left_handed else 1.0
	var front := facing.rotated(Vector3.UP, deg_to_rad(55.0 * toward))
	var best := chest + front * 3.0
	for angle: float in [15.0, -15.0, 40.0, -40.0, 70.0, -70.0, 100.0, -100.0]:
		for distance: float in [4.6, 3.2]:
			var p := chest + front.rotated(Vector3.UP, deg_to_rad(angle * toward)) * distance
			p.y = maxf(chest.y + 0.25, course.height_at(p.x, p.z) + 0.5)
			if not Sight.in_tree(course, p) and Sight.clear(course, p, chest):
				return { pos = p, dir = (chest - p).normalized(), fov = 34.0 }
	return { pos = best, dir = (chest - best).normalized(), fov = 34.0 }


## Along the hole from behind the tee, over the trees, ending on the green.
static func flyover(course: CourseData, hole: HoleData) -> CameraTrack:
	var pin := course.pin_position(hole)
	var line := Curve2D.new()
	var tee := hole.tees[0]
	line.add_point(tee)
	for i in range(1, hole.line.size() - 1):
		line.add_point(hole.line[i])
	line.add_point(hole.pin)
	var length := line.get_baked_length()
	var seconds := clampf(length / 48.0, 5.5, 9.5)
	var last_way := (hole.pin - line.sample_baked(maxf(length - 60.0, 0.0))).normalized()
	var track := CameraTrack.new()
	var n := ceili(seconds / CameraTrack.STEP)
	var first_way := (line.sample_baked(minf(40.0, length)) - tee).normalized()
	for i in n + 1:
		var f := smoothstep(0.0, 1.0, float(i) / n)
		# From 25 m behind the tee to 32 m short of the pin.
		var d := lerpf(-25.0, maxf(length - 32.0, 5.0), f)
		var p := line.sample_baked(maxf(d, 0.0)) + first_way * minf(d, 0.0)
		var height := lerpf(9.0, 24.0, smoothstep(0.0, 0.3, f)) * lerpf(1.0, 0.5, smoothstep(0.65, 1.0, f))
		# A gentle swing to the side at the end shows the shape of the green.
		p += last_way.orthogonal() * 14.0 * smoothstep(0.6, 1.0, f)
		track.pos.append(course.ground(p.x, p.y) + Vector3.UP * height)
		track.fov.append(lerpf(55.0, 42.0, smoothstep(0.6, 1.0, f)))
	track.pos = CameraTrack.smooth(track.pos, 0.9)
	float_over(course, track)
	for i in n + 1:
		var f := smoothstep(0.0, 1.0, float(i) / n)
		var d := lerpf(-25.0, maxf(length - 32.0, 5.0), f)
		var ahead := line.sample_baked(clampf(d + 95.0, 0.0, length))
		var look := course.ground(ahead.x, ahead.y).lerp(pin, smoothstep(0.55, 0.9, f))
		track.dir.append((look - track.pos[i]).normalized())
	track.dir = CameraTrack.smooth(track.dir, 0.8)
	return track


## Raises a moving camera over the ground and trees in its way, early and gently.
static func float_over(course: CourseData, track: CameraTrack) -> void:
	var n := track.pos.size()
	var raise := PackedFloat32Array()
	for p in track.pos:
		raise.append(Sight.lift(course, p).y - p.y)
	const REACH := 15
	var wide := PackedFloat32Array()
	for i in n:
		var most := 0.0
		for k in range(maxi(i - REACH, 0), mini(i + REACH + 1, n)):
			most = maxf(most, raise[k])
		wide.append(most)
	wide = CameraTrack.smooth_floats(wide, REACH * 2 * CameraTrack.STEP / 3.0)
	for i in n:
		track.pos[i].y += maxf(wide[i], raise[i])


static func ball_path(shot: ShotResult, from: float, until: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in maxi(ceili((until - from) / CameraTrack.STEP), 1) + 1:
		out.append(shot.position_at(from + i * CameraTrack.STEP))
	return out


## Share of the take in which nothing hides the ball.
static func _seen(course: CourseData, track: CameraTrack, shot: ShotResult) -> float:
	var good := 0
	for i in 16:
		var t := lerpf(track.start, track.end(), i / 15.0)
		if Sight.clear(course, track.at(t).pos, shot.position_at(t) + Vector3.UP * 0.08):
			good += 1
	return good / 16.0
