extends TestCase
## Every camera on every kind of shot: never underground, never in a tree, never losing the ball.

var course := DemoCourse.build()
var weather := WeatherState.new()


## Plays `club` from `ball` and checks each moment of the planned pictures. Returns what went wrong.
func _faults(ball: Vector3, club: StringName, aim: float, power: float, pin: Vector3) -> String:
	var setup := ShotSetup.new()
	setup.club_id = club
	setup.aim_deg = aim
	var swing := SwingResult.new()
	swing.putt = Clubs.is_putter(club)
	swing.power = power
	swing.omega = power * SwingProfile.new().putt_omega
	var lie := course.surface_at(ball.x, ball.z)
	var shot := BallPhysics.simulate(course, ball, BallPhysics.launch(swing, setup, lie, PlayerInfo.new()), aim, weather, pin, 1)
	var target := ball + Heading.to_dir(aim) * Heading.dist(ball, pin)
	target.y = pin.y
	var view := ShotDirector.address(course, ball, aim, target, swing.putt, false)
	var tracks := ShotDirector.plan(course, shot, view, aim, pin)
	var hidden := 0
	var longest := 0
	var before := {}
	var t := 0.0
	while t <= shot.duration() + ShotDirector.HOLD:
		var track := ShotDirector.track_at(tracks, t)
		var v := track.at(t)
		var at := shot.position_at(t)
		if v.pos.y < course.height_at(v.pos.x, v.pos.z) + 0.3:
			return "underground at %.1f s" % t
		if Sight.in_tree(course, v.pos, 0.0):
			return "in a tree at %.1f s" % t
		var off := rad_to_deg((v.dir as Vector3).angle_to(at - v.pos))
		if off > v.fov * 0.45:
			return "ball out of the picture at %.1f s (%.0f of %.0f degrees)" % [t, off, v.fov]
		if before.get("track") == track:
			var turned := rad_to_deg((v.dir as Vector3).angle_to(before.view.dir)) / CameraTrack.STEP
			if turned > 130.0:
				return "camera whips round at %.1f s (%.0f degrees a second)" % [t, turned]
		before = { track = track, view = v }
		var seen := Sight.clear(course, v.pos, at + Vector3.UP * 0.1) or Sight.in_tree(course, at, 0.3)
		hidden = 0 if seen else hidden + 1
		longest = maxi(longest, hidden)
		t += CameraTrack.STEP
	if longest * CameraTrack.STEP > 0.7:
		return "ball hidden for %.1f s" % (longest * CameraTrack.STEP)
	return ""


func test_shots_from_everywhere() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var clubs: Array[StringName] = [&"DR", &"5I", &"8I", &"PW", &"LW"]
	var bad := []
	var worst_ms := 0.0
	for i in 300:
		var hole := course.holes[i % 3]
		var pin := course.pin_position(hole)
		var along := hole.line[rng.randi() % (hole.line.size() - 1)].lerp(hole.pin, rng.randf_range(0.0, 0.95))
		var ball := course.ground(along.x + rng.randf_range(-45, 45), along.y + rng.randf_range(-45, 45))
		var aim := Heading.between(ball, pin) + rng.randf_range(-12, 12)
		var club := clubs[i % clubs.size()]
		var began := Time.get_ticks_usec()
		var fault := _faults(ball, club, aim, rng.randf_range(0.15, 1.0), pin)
		worst_ms = maxf(worst_ms, (Time.get_ticks_usec() - began) / 1000.0)
		if fault != "":
			bad.append("%d %s: %s" % [i, club, fault])
	print("     slowest shot planned and checked in %.0f ms" % worst_ms)
	check(bad.is_empty(), "%d of 300 shots: %s" % [bad.size(), bad.slice(0, 12)])


func test_putts() -> void:
	var bad := []
	for hole in course.holes:
		var pin := course.pin_position(hole)
		for i in 24:
			var away := 0.6 + i * 0.45
			var ball := course.ground(pin.x + cos(i * 1.7) * away, pin.z + sin(i * 1.7) * away)
			var putt := ShotSetup.new()
			putt.club_id = &"PT"
			putt.aim_deg = Heading.between(ball, pin)
			var power: float = Caddie.predict(course, hole, ball, Surface.GREEN, putt, weather, PlayerInfo.new()).target_power
			for share: float in [0.6, 1.0, 1.5]:
				var fault := _faults(ball, &"PT", putt.aim_deg + (share - 1.0) * 6.0, power * share, pin)
				if fault != "":
					bad.append("hole %d, %.1f m x%.1f: %s" % [hole.number, away, share, fault])
	check(bad.is_empty(), "%d putts: %s" % [bad.size(), bad.slice(0, 12)])


func test_address_view() -> void:
	var bad := []
	for hole in course.holes:
		var pin := course.pin_position(hole)
		for i in 80:
			var ball := course.ground(pin.x + cos(i * 2.4) * (2.0 + i * 2.5), pin.z + sin(i * 2.4) * (2.0 + i * 2.5))
			for left: bool in [false, true]:
				var v := ShotDirector.address(course, ball, Heading.between(ball, pin), pin, i < 5, left)
				var off := rad_to_deg((v.dir as Vector3).angle_to(ball - v.pos))
				if Sight.in_tree(course, v.pos, 0.0) or v.pos.y < course.height_at(v.pos.x, v.pos.z) + 0.3 or off > v.fov * 0.45:
					bad.append([hole.number, i, left, off])
				# The swing meter covers the bottom 29% on a TV.
				var camera := Transform3D(Basis.looking_at(v.dir), v.pos)
				var seen := camera.affine_inverse() * ball
				var height := 0.5 - 0.5 * seen.y / (-seen.z * tan(deg_to_rad(v.fov * 0.5)))
				if height > 0.67:
					bad.append([hole.number, i, left, "ball at %.2f of the height" % height])
	check(bad.is_empty(), "bad views: %s" % [bad])


func test_upright_phone_shows_the_golfer_the_ball_and_the_way() -> void:
	var bad := []
	var hidden_flags := 0
	var turn := TurnInfo.new()
	for hole in course.holes:
		turn.pin = course.pin_position(hole)
		for i in 60:
			turn.ball = course.ground(turn.pin.x + cos(i * 2.4) * (3.0 + i * 3.0), turn.pin.z + sin(i * 2.4) * (3.0 + i * 3.0))
			turn.distance_m = Heading.dist(turn.ball, turn.pin)
			turn.setup.aim_deg = Heading.between(turn.ball, turn.pin)
			turn.putting = i < 5
			for left: bool in [false, true]:
				var v := ShotDirector.turn_view(course, turn, left, 0.45)
				var right := Heading.to_dir(turn.setup.aim_deg).cross(Vector3.UP)
				var camera := Transform3D(Basis.looking_at(v.dir), v.pos).affine_inverse()
				var wide := tan(deg_to_rad(StageCamera.tall_fov(v.fov, 0.45)) * 0.5) * 0.45
				for at: Vector3 in [turn.ball, turn.ball + right * (0.7 if left else -0.7), turn.pin]:
					var seen := camera * at
					if absf(seen.x / (-seen.z * wide)) < 0.9:
						continue
					if at == turn.pin:
						hidden_flags += 1
					else:
						bad.append([hole.number, i, left, snappedf(seen.x / (-seen.z * wide), 0.01)])
	check(bad.is_empty(), "%d out of sight: %s" % [bad.size(), bad.slice(0, 12)])
	check(hidden_flags < 12, "%d of 360 flags out of sight" % hidden_flags)


func test_flyover() -> void:
	for hole in course.holes:
		var track := ShotDirector.flyover(course, hole)
		var pin := course.pin_position(hole)
		var fault := ""
		for i in track.pos.size():
			if Sight.in_tree(course, track.pos[i], 0.3) or track.pos[i].y < course.height_at(track.pos[i].x, track.pos[i].z) + 3.0:
				fault = "blocked at %d" % i
		var last := track.at(track.end())
		check(fault == "", "hole %d flyover %s" % [hole.number, fault])
		check((last.dir as Vector3).angle_to(pin - last.pos) < 0.12, "hole %d ends on the pin" % hole.number)
		check(track.end() < 10.0, "hole %d flyover is short" % hole.number)


func test_smoothing_holds_still_points() -> void:
	var still := PackedVector3Array()
	still.resize(20)
	still.fill(Vector3(3, 4, 5))
	check(CameraTrack.smooth(still, 0.5)[10].is_equal_approx(Vector3(3, 4, 5)), "still stays still")


## The stage from events alone, as the app and a guest phone drive it.
func test_events() -> void:
	var stage := ShotStage.new()
	add_child(stage)
	stage.set_course(course)
	var hole := course.holes[0]
	var said := { flyover = 0, shot = 0, first = INF }
	stage.flyover_finished.connect(func() -> void: said.flyover += 1)
	stage.shot_finished.connect(func() -> void: said.shot += 1)
	stage.shot_time.connect(func(t: float) -> void: said.first = minf(said.first, t))
	var p := PlayerInfo.new()
	p.id = "a"
	stage.handle_event(&"round", { players = [p.to_dict()] })
	stage.handle_event(&"hole", { hole = hole.to_dict(), index = 0, count = 3 })
	await tree.process_frame
	check(said.flyover == 0, "the flyover takes time")
	stage.skip()
	check(await wait_until(func() -> bool: return said.flyover == 1, 2.0), "skipping ends the flyover once")
	var turn := TurnInfo.new()
	turn.player_id = "a"
	turn.ball = course.tee_position(hole, 0)
	turn.pin = course.pin_position(hole)
	turn.distance_m = Heading.dist(turn.ball, turn.pin)
	turn.setup.aim_deg = Heading.between(turn.ball, turn.pin)
	stage.handle_event(&"turn", turn.to_dict())
	var swing := SwingResult.new()
	swing.power = 1.0
	var shot := BallPhysics.simulate(course, turn.ball, BallPhysics.launch(swing, turn.setup, Surface.TEE, p), turn.setup.aim_deg, weather, turn.pin)
	var data := { player_id = "a", club_id = &"DR", aim_deg = turn.setup.aim_deg, swing = swing.to_dict(), shot = shot.to_dict() }
	Engine.time_scale = 20.0
	stage.handle_event(&"practice", data)
	await tree.create_timer(shot.duration() + 4.0).timeout
	check(said.shot == 0, "a practice swing is not a shot")
	said.first = INF
	stage.handle_event(&"swing_state", { player_id = "a", state = "back" })
	stage.handle_event(&"swing_state", { player_id = "a", state = "down" })
	stage.handle_event(&"shot", data)
	check(await wait_until(func() -> bool: return said.shot == 1, 5.0), "the shot finishes once")
	Engine.time_scale = 1.0
	check(said.first >= 0.0, "shot time starts at impact")
	stage.handle_event(&"outcome", { player_id = "a", strokes = 1, penalty = 0, message = "", lie = 3, pos = shot.end, done = false })
	check(said.shot == 1 and said.flyover == 1, "nothing is said twice")
	stage.handle_event(&"turn", turn.to_dict())
	stage.handle_event(&"shot", data)
	stage.stop()
	await tree.create_timer(0.3).timeout
	check(said.shot == 1 and stage._show._ball == null, "a stopped shot is dropped silently")


func test_reactions_are_filmed_from_the_front() -> void:
	var ball := course.tee_position(course.holes[0], 0)
	for left: bool in [false, true]:
		var v := ShotDirector.reaction(course, ball, 0.0, left)
		var side := -1.0 if left else 1.0
		# Aiming north, a right-hander faces east and turns toward the target.
		var front := Vector3(side, 0, 0).rotated(Vector3.UP, deg_to_rad(55.0 * side))
		var from: Vector3 = v.dir * -1.0
		from.y = 0.0
		check(rad_to_deg(from.angle_to(front)) < 45.0, "left-handed: %s" % left)


func test_golfer_keeps_time_with_the_player() -> void:
	var golfer := StageGolfer.new()
	add_child(golfer)
	var turn := TurnInfo.new()
	turn.ball = course.tee_position(course.holes[0], 0)
	golfer.address(course, PlayerInfo.new(), 1, turn, true)
	check_near(golfer.strike(), StageGolfer.IMPACT, 0.01, "a shot with no backswing plays the whole swing")
	golfer.swing_state(&"idle")
	golfer.swing_state(&"back")
	await tree.create_timer(1.3).timeout
	check_near(golfer._player.current_animation_position, StageGolfer.TOP, 0.08, "holds at the top")
	golfer.swing_state(&"down")
	await tree.create_timer(0.4).timeout
	check_near(golfer._player.current_animation_position, StageGolfer.READY, 0.08, "waits just before the ball")
	check(golfer.strike() < 0.2, "then hits at once")


func test_every_club_reaches_the_ground() -> void:
	var golfer := StageGolfer.new()
	add_child(golfer)
	for id in Clubs.ORDER:
		for away: float in [20.0, 150.0]:
			var turn := TurnInfo.new()
			turn.ball = course.tee_position(course.holes[0], 0)
			turn.lie = Surface.FAIRWAY
			turn.distance_m = away
			turn.setup.club_id = id
			turn.putting = Clubs.is_putter(id)
			golfer.address(course, PlayerInfo.new(), 0, turn, true)
			for i in 2:
				await tree.process_frame
			# In the golfer's own space, where the ground is flat at height 0.
			var lowest := INF
			for part: MeshInstance3D in golfer._held.find_children("*", "MeshInstance3D", true, false):
				var here := golfer.global_transform.affine_inverse() * part.global_transform
				for corner in part.mesh.get_faces():
					lowest = minf(lowest, (here * corner).y)
			check(absf(lowest) < 0.02, "%s from %d m (%s): sole at %.3f m" % [id, away, golfer._kind, lowest])


## Each player keeps their own golfer, and left-overs from the last round are gone.
func test_every_player_has_their_own_golfer() -> void:
	var golfer := StageGolfer.new()
	add_child(golfer)
	var players: Array[PlayerInfo] = []
	for i in 3:
		players.append(PlayerInfo.new())
		players[i].id = "p%d" % i
	players[1].look.chosen = true
	players[1].look.body = &"b"
	players[1].look.legs = &"shorts"
	golfer.cast(players)
	golfer.cast(players)
	await tree.process_frame
	check(golfer.find_children("*", "Skeleton3D", true, false).size() == 3, "one golfer each")
	var turn := TurnInfo.new()
	turn.ball = course.tee_position(course.holes[0], 0)
	for i: int in [0, 1, 2, 1]:
		golfer.address(course, players[i], i, turn, true)
		await tree.process_frame
		var shown := golfer.get_children().filter(func(c: Node) -> bool: return c is Golfer and c.visible)
		check(shown.size() == 1 and shown[0].scene_file_path == Golfer.MODELS[players[i].look.body], "player %d stands there alone" % i)
		check(golfer._hand.get_child_count() == 1 and golfer._held.is_inside_tree(), "holding a club")
	check(golfer._model.find_child("shorts_0", true, false).visible, "in the shorts they picked")
	golfer.swing_state(&"back")
	golfer.cast(players)
	await tree.process_frame
	await tree.process_frame
	check(not golfer._swinging, "a new round in the middle of a swing starts afresh")
