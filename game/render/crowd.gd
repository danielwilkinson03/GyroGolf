class_name Crowd
extends Node3D
## Spectators, grandstands and ropes around the closing greens. They follow the ball with their eyes, go quiet when
## someone putts or stands over a shot, and clap, cheer or groan at what happens. All of it comes from the round's
## events, so every phone shows the same. CrowdPlan decides where they stand; the shader moves them.

const KINDS := 6              ## models in assets/crowd
const LEVELS := 4             ## detail levels of each
const LEVEL_ENDS: Array[float] = [12.0, 24.0, 42.0]      ## metres
const STAND_ENDS: Array[float] = [32.0, 130.0]
const NEAREST := 14           ## at most this many at full detail
const SHADOW_END := 60.0
const FARTHEST := 420.0

var course: CourseData
var _order := PackedInt32Array()                         ## holes of this round as played, empty = the course's own
var _practice := false
var _plan := {}
var _material: ShaderMaterial
var _groups: Array[MultiMeshInstance3D] = []             ## every level of each kind, then a shadow caster for each kind
var _rows: Array[PackedFloat32Array] = []                ## one per person
var _stands: Array[Node3D] = []
var _ropes: MultiMeshInstance3D
var _sound := CrowdSound.new()
var _work := BackgroundWork.new()
var _planned := 0                                        ## counts plans, so a late one for an old hole is dropped
var _level := 2
var _outside := true
var _cold := 0.0

var _turn: TurnInfo
var _shot: ShotResult
var _at_rest := false
var _stopped_at := Vector3.INF                           ## where the last shot ended, until the next turn
var _outcome := {}
var _ball := Vector3.INF                                 ## what to keep clear of people: where the shot is played from
var _replay: ShotResult                                  ## a shot being shown again
var _replay_at := Vector3.INF                            ## where its ball is now
var _over_ball := false                                  ## a player is about to swing
var _clap := Vector2.ZERO                                ## how strong and how many seconds more
var _cheer := Vector2.ZERO
var _groan := Vector2.ZERO
var _shown := { clapping = 0.0, cheering = 0.0, sorry = 0.0, still = 0.0 }
var _seen_from := Transform3D(Basis(), Vector3(INF, 0, 0))


func _init() -> void:
	process_priority = CourseView.AFTER_CAMERA
	add_child(_work)
	add_child(_sound)
	hide()


## The models load with the first crowd, not with the app.
func _make() -> void:
	_material = ShaderMaterial.new()
	_material.shader = preload("res://render/shaders/crowd.gdshader")
	_material.set_shader_parameter(&"picture", load("res://assets/crowd/people.png"))
	var casters: Array[MultiMeshInstance3D] = []
	for kind in KINDS:
		var scene: Node = load("res://assets/crowd/person_%d.glb" % kind).instantiate()
		for level in LEVELS:
			var mesh: Mesh = (scene.find_child("lod%d" % level) as MeshInstance3D).mesh
			_groups.append(_group(mesh))
			if level == LEVELS - 1:
				casters.append(_group(mesh))
				casters[-1].cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		scene.free()
	_groups.append_array(casters)


func _group(mesh: Mesh) -> MultiMeshInstance3D:
	var node := Scatter.node(mesh, _material, PackedFloat32Array(), AABB(Vector3(-5000, -500, -5000), Vector3(10000, 1500, 10000)))
	add_child(node)
	return node


func set_course(p_course: CourseData) -> void:
	course = p_course
	_clear()


func _clear() -> void:
	_planned += 1
	_plan = {}
	_rows.clear()
	for stand in _stands:
		stand.queue_free()
	_stands.clear()
	if _ropes:
		_ropes.queue_free()
		_ropes = null
	_turn = null
	_over_ball = false
	_stopped_at = Vector3.INF
	_ball = Vector3.INF
	_forget_shot()
	_clap = Vector2.ZERO
	_cheer = Vector2.ZERO
	_groan = Vector2.ZERO
	_sound.stop()
	_show()


## `others` are things that already stand on the course: x, z and radius.
func show_hole(hole: HoleData, others: PackedVector3Array) -> void:
	_clear()
	var order := _order.duplicate()            # arrays are shared, and this one belongs to the round's settings
	if order.is_empty():
		for h in course.holes:
			order.append(h.number)
	if _practice or not CrowdPlan.has_crowd(order, hole.number):
		return
	var mine := _planned
	var on := course
	var made := {}
	await _work.run(func() -> void: made.plan = CrowdPlan.plan(on, hole, others))
	if mine != _planned:
		return
	_plan = made.plan
	if _plan.people.is_empty():
		return
	if _groups.is_empty():
		_make()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(course.id) + hole.number
	for person: Dictionary in _plan.people:
		var size := rng.randf_range(0.94, 1.05)
		var way: Vector2 = person.facing
		_rows.append(Scatter.row(person.at, atan2(-way.x, -way.y) + rng.randf_range(-0.12, 0.12), size,
				Color(rng.randf(), [0, 0, 1, 1, 2, 3][rng.randi() % 6], float(person.seat), rng.randf())))
		person.kind = rng.randi() % KINDS
	for stand: Dictionary in _plan.stands:
		var node: Node3D = load("res://assets/items/grandstand.glb").instantiate()
		node.position = stand.at
		node.rotation.y = atan2(-stand.facing.x, -stand.facing.y)
		# Every closing green shows them whole, so they lose detail sooner than other course items.
		var detail: Array[Node] = [node.find_child("lod0"), node.find_child("lod1"), node.find_child("lod2")]
		detail[0].visibility_range_end = STAND_ENDS[0]
		detail[1].visibility_range_begin = STAND_ENDS[0]
		detail[1].visibility_range_end = STAND_ENDS[1]
		detail[2].visibility_range_begin = STAND_ENDS[1]
		add_child(node)
		_stands.append(node)
	var ropes := PackedFloat32Array()
	for t: Transform3D in _plan.ropes:
		var b := t.basis
		ropes.append_array([b.x.x, b.y.x, b.z.x, t.origin.x, b.x.y, b.y.y, b.z.y, t.origin.y, b.x.z, b.y.z, b.z.z, t.origin.z, 1, 1, 1, 1, 0, 0, 0, 0])
	var rope: Node = load("res://assets/items/rope.glb").instantiate()
	_ropes = Scatter.node((rope.find_child("lod1") as MeshInstance3D).mesh, null, ropes, AABB(Vector3(-5000, -500, -5000), Vector3(10000, 1500, 10000)))
	rope.free()
	add_child(_ropes)
	_show()


func handle_event(name: StringName, data: Dictionary) -> void:
	match name:
		&"round":
			var config: RoundConfig = RoundConfig.new().from_dict(data.config)
			_practice = config.mode != &"round"
			_order = config.holes.duplicate()
		&"turn":
			_turn = TurnInfo.new().from_dict(data)
			_ball = _turn.ball
			_over_ball = false
			_stopped_at = Vector3.INF
			_look_again()
			_forget_shot()
		&"swing_state":
			_over_ball = String(data.get("state", "")) in ["address", "back", "down"]
		&"shot":
			_forget_shot()
			_shot = ShotResult.new().from_dict(data.shot)
			_look_again()
		&"outcome":
			_outcome = data
			# On a guest's phone this can arrive while its own ball is still rolling.
			if not _shot or _at_rest:
				_react()
		&"practice", &"scorecard", &"round_over":
			_over_ball = false
		&"menu":
			_clear()


## Each frame while a shot plays, 0 = impact.
func shot_time(t: float) -> void:
	if not _shot:
		return
	_over_ball = false
	_watch(_shot.position_at(t))
	if t >= _shot.duration():
		_at_rest = true
		if not _outcome.is_empty():
			_react()


## A replay changes nothing for the crowd, but they watch it and keep out of its cameras' way.
func replay_moved(shot: ShotResult, t: float) -> void:
	if shot != _replay:
		_look_again()
	_replay = shot
	_replay_at = shot.position_at(t) if shot else Vector3.INF


func _forget_shot() -> void:
	_shot = null
	_at_rest = false
	_outcome = {}


func _react() -> void:
	var data := _outcome
	var shot := _shot
	_forget_shot()
	if shot:
		_stopped_at = shot.end
	if not visible or not shot or not _turn:
		return
	var mood := mood_for(shot, _turn, int(data.get("strokes", 99)))
	_clap = Vector2(mood.clap, 4.5)
	_cheer = Vector2(mood.cheer, 3.5)
	_groan = Vector2(mood.groan, 1.6)
	var near := _nearness()
	if mood.cheer > 0.4:
		_sound.play(&"crowd_roar", mood.cheer * near)
		_sound.play(&"clap_big", mood.clap * near * 0.8)
	elif mood.clap > 0.0:
		_sound.play(&"clap_small", mood.clap * near * 0.7)
	if mood.groan > 0.0:
		_sound.play(&"crowd_groan", mood.groan * near * 0.8)


## How the crowd takes a shot: clap, cheer and groan, each 0 to 1.
static func mood_for(shot: ShotResult, turn: TurnInfo, strokes: int) -> Dictionary:
	var mood := { clap = 0.0, cheer = 0.0, groan = 0.0 }
	var before := Heading.dist(turn.ball, turn.pin)
	var after := Heading.dist(shot.end, turn.pin)
	if shot.outcome == ShotResult.HOLED:
		mood.clap = 1.0 if strokes <= turn.par else 0.6
		if strokes < turn.par or not turn.putting:
			mood.cheer = 1.0
		elif before > 6.0:
			mood.cheer = 0.7
	elif shot.outcome != ShotResult.REST:
		mood.groan = 1.0 if after < 60.0 or before < 200.0 else 0.0
	elif turn.putting:
		if before > 8.0 and after < 0.8:
			mood.clap = 0.5
		elif before < 6.0 and after < 1.5:
			mood.groan = 0.9
	elif before > 25.0:
		mood.clap = 1.0 if after < 3.0 else 0.6 if after < 8.0 else 0.0
		mood.cheer = 0.6 if after < 1.2 else 0.0
	elif after < 1.5:
		mood.clap = 0.7
	return mood


func apply(w: WeatherState) -> void:
	_outside = w.sun_elevation_deg > -5.0 and not w.thunder and not w.snow and w.rain_mm_h < 4.0
	_cold = smoothstep(14.0, 5.0, w.temp_c)
	_show()


## low, medium, high = 0, 1, 2
func set_level(level: int) -> void:
	_level = level
	_show()


func _show() -> void:
	visible = _outside and _level > 0 and not _rows.is_empty()
	if not visible:
		_sound.stop()
	_look_again()


## The ball or the people changed, so who may be seen is worked out again even if the camera stands still.
func _look_again() -> void:
	_seen_from.origin.x = INF


## How loud the crowd is from where the camera stands.
func _nearness() -> float:
	var camera := get_viewport().get_camera_3d()
	if not camera or _rows.is_empty():
		return 0.0
	return smoothstep(190.0, 25.0, camera.global_position.distance_to(_plan.people[0].at))


func _watch(at: Vector3) -> void:
	if _material:
		_material.set_shader_parameter(&"watching", at)


func _process(delta: float) -> void:
	if not visible:
		return
	var camera := get_viewport().get_camera_3d()
	if not camera:
		return
	var quiet := _over_ball or (_turn != null and _turn.putting and not _at_rest and not _stopped_at.is_finite())
	_clap.y -= delta
	_cheer.y -= delta
	_groan.y -= delta
	_fade(&"clapping", _clap.x if _clap.y > 0.0 else 0.0, delta * 2.0)
	_fade(&"cheering", _cheer.x if _cheer.y > 0.0 else 0.0, delta * 2.5)
	_fade(&"sorry", _groan.x if _groan.y > 0.0 else 0.0, delta * 3.0)
	_fade(&"still", float(quiet), delta * 1.5)
	_material.set_shader_parameter(&"chilly", _cold)
	if _replay:
		_watch(_replay_at)
	elif _turn and not _shot:
		_watch(_stopped_at if _stopped_at.is_finite() else _turn.ball)
	_sound.murmur = 0.0 if quiet else _nearness()
	var now := camera.global_transform
	# From far off the same groups do for longer.
	var step := maxf(1.4, 0.06 * now.origin.distance_to(_plan.people[0].at))
	if now.origin.distance_to(_seen_from.origin) > step or now.basis.z.dot(_seen_from.basis.z) < 0.985:
		_seen_from = now
		_regroup(camera)


func _fade(name: StringName, wanted: float, step: float) -> void:
	_shown[name] = move_toward(_shown[name], wanted, step)
	_material.set_shader_parameter(name, _shown[name])


## Shares the people out over the detail levels, leaving out those behind the camera or in the way of the player.
func _regroup(camera: Camera3D) -> void:
	var from := camera.global_position
	var ahead := Vector2(-camera.global_basis.z.x, -camera.global_basis.z.z)
	var narrow := ahead.length() > 0.5
	ahead = ahead.normalized()
	var limit := cos(minf(deg_to_rad(camera.fov) * 0.95 + 0.25, 2.6))
	var ball := _replay.points[0] if _replay else _ball
	var pin := _turn.pin if _turn and not _replay else Vector3.INF
	var target := _replay.end if _replay else _shot.end if _shot else _ball if _ball.is_finite() else from
	var gone: Array[bool] = []
	for i in _stands.size():
		gone.append(blocks(_plan.stands[i], from, target) or blocks(_plan.stands[i], from, _replay_at) or (ball.is_finite() and blocks(_plan.stands[i], ball, pin)))
		_stands[i].visible = not gone[i]
	var buffers: Array[PackedFloat32Array] = []
	buffers.resize(_groups.size())
	var close := 0
	var view := Vector2(from.x, from.z)
	for i in _rows.size():
		if _level == 1 and i % 5 > 2:
			continue
		var person: Dictionary = _plan.people[i]
		var at: Vector3 = person.at
		if person.stand >= 0 and gone[person.stand]:
			continue
		var p := Vector2(at.x, at.z)
		var away := view.distance_to(p)
		if away > FARTHEST or (narrow and away > 6.0 and (p - view).dot(ahead) < away * limit):
			continue
		if person.stand < 0 and (_in_line(at, from, target, 0.9) or (ball.is_finite() and (_in_line(at, ball, pin, 2.5) or Heading.dist(at, ball) < 5.0))):
			continue
		var level := 0
		while level < LEVELS - 1 and away > LEVEL_ENDS[level]:
			level += 1
		if level == 0:
			close += 1
			level = int(close > NEAREST)
		buffers[person.kind * LEVELS + level].append_array(_rows[i])
		if _level == 2 and away < SHADOW_END and not person.seat:
			buffers[KINDS * LEVELS + person.kind].append_array(_rows[i])
	for i in _groups.size():
		var mm := _groups[i].multimesh
		@warning_ignore("integer_division")
		var count := buffers[i].size() / Trees.FLOATS
		mm.visible_instance_count = 0
		if mm.instance_count < count:
			mm.instance_count = count + 16
		if count > 0:
			buffers[i].resize(mm.instance_count * Trees.FLOATS)
			mm.buffer = buffers[i]
		mm.visible_instance_count = count


## Whether someone standing at `at` hides the line between two points, or stands on it.
static func _in_line(at: Vector3, from: Vector3, to: Vector3, room: float) -> bool:
	if not to.is_finite():
		return false
	var a := Vector2(from.x, from.z)
	var b := Vector2(to.x, to.z)
	var near := Geometry2D.get_closest_point_to_segment(Vector2(at.x, at.z), a, b)
	if near.distance_to(Vector2(at.x, at.z)) > room:
		return false
	return lerpf(from.y, to.y, a.distance_to(near) / maxf(a.distance_to(b), 0.1)) < at.y + 2.1


## Whether a grandstand is in the way between two points, or one of them is inside it.
static func blocks(stand: Dictionary, from: Vector3, to: Vector3) -> bool:
	if not to.is_finite():
		return false
	var steps := maxi(ceili(from.distance_to(to)), 1)
	for i in steps + 1:
		var p := from.lerp(to, float(i) / steps)
		if CrowdPlan.in_stand(stand, Vector2(p.x, p.z), 1.5) and p.y < stand.at.y + 5.0:
			return true
	return false
