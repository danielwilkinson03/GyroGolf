class_name SwingReplay
extends Node3D
## Plays a measured swing with the golfer model, next to the player's best one.
##
## The phone measures how the club turns, not where the hands are. So the golfer's own swing clip
## supplies the hands and body, at the moment where its club has turned as far as the measured one,
## and the club in the hands follows the measurement. That makes the club head's path approximate.

const MODEL := preload("res://assets/golfer/golfer.glb")
const NOW := Color("ffc928")           ## Kit.FLAG
const BEST := Color("5cc8ff")
const CLIPS := { &"wood": "driver", &"iron": "iron", &"short": "chip", &"putt": "putt" }
## A longer backswing than this (degrees) doesn't fit in the chip's clip.
const CHIP_BACK := 80.0
const REST_S := 0.8                    ## stands still at the finish before starting again
const CLIP_STEP := 1.0 / 60.0

var playing := true
var slow := true
var time := 0.0                        ## seconds from impact

var _model: Golfer
var _player: AnimationPlayer
var _skeleton: Skeleton3D
var _kind := "iron"                    ## of clip
var _swings: Array[Drawn] = []         ## the swing itself, then the best one if there is one


## One swing, ready to draw.
class Drawn:
	var path: SwingPath
	## The clip's moment on its way back and on its way through, and how much of the second to use.
	var back_times := PackedFloat32Array()
	var through_times := PackedFloat32Array()
	var through := PackedFloat32Array()
	var heads := PackedVector3Array()
	var grips: Array[Transform3D] = []
	var club: Node3D
	var trail: Ribbon


func _init() -> void:
	_model = MODEL.instantiate()
	add_child(_model)
	_player = _model.find_children("*", "AnimationPlayer", true, false)[0]
	_skeleton = _model.find_children("*", "Skeleton3D", true, false)[0]
	# Drawn in a small window of its own, close up.
	for mesh: MeshInstance3D in _model.find_children("*_1", "MeshInstance3D", true, false) + _model.find_children("*_2", "MeshInstance3D", true, false):
		mesh.visible = false
	add_child(_ground())
	var ball: Node3D = (load("res://assets/items/ball.glb") as PackedScene).instantiate()
	add_child(ball)


## `best` may be null. Call when this is in the tree.
func show_swings(swing: SwingRecord, path: SwingPath, best: SwingPath, left_handed: bool, best_back_deg := 0.0) -> void:
	for old in _swings:
		old.club.queue_free()
		old.trail.queue_free()
	_swings.clear()
	scale.x = -1.0 if left_handed else 1.0
	_kind = CLIPS[swing.kind]
	if _kind == "chip" and maxf(swing.back_angle_deg, best_back_deg) > CHIP_BACK:
		_kind = "iron"
	var hands := _read_clip()
	_swings.append(_drawn(path, hands, swing.club, NOW))
	if best:
		_swings.append(_drawn(best, hands, swing.club, BEST))
	time = path.times[0]
	_pose()


func start_time() -> float:
	return _swings[0].path.times[0]


func end_time() -> float:
	return _swings[0].path.times[-1]


func jump(t: float) -> void:
	time = clampf(t, start_time(), end_time())
	_pose()


func _process(delta: float) -> void:
	if _swings.is_empty() or not playing:
		return
	time += delta * (0.25 if slow else 1.0)
	if time > end_time() + REST_S * (0.25 if slow else 1.0):
		time = start_time()
	_pose()


func _pose() -> void:
	for swing in _swings:
		var at := swing.path.at(time)
		var i := mini(int(at), swing.path.times.size() - 2)
		swing.club.transform = swing.grips[i].interpolate_with(swing.grips[i + 1], at - i)
		swing.trail.set_param(&"head", time)
	var main := _swings[0]
	var where := main.path.at(time)
	var j := mini(int(where), main.path.times.size() - 2)
	var part := where - j
	var through := lerpf(main.through[j], main.through[j + 1], part)
	_player.play("swing_" + _kind)
	_player.seek(lerpf(main.back_times[j], main.back_times[j + 1], part), true)
	if through > 0.0:
		var before: Array[Transform3D] = []
		for bone in _skeleton.get_bone_count():
			before.append(_skeleton.get_bone_pose(bone))
		_player.seek(lerpf(main.through_times[j], main.through_times[j + 1], part), true)
		for bone in _skeleton.get_bone_count():
			_skeleton.set_bone_pose(bone, before[bone].interpolate_with(_skeleton.get_bone_pose(bone), through))
	_player.pause()


## The clip's club: when, how far it has turned (rad, + = back), and the grip's place.
func _read_clip() -> Dictionary:
	var bone := _skeleton.find_bone("club")
	var to_model := _model.global_transform.affine_inverse() * _skeleton.global_transform
	var times := PackedFloat32Array()
	var grips: Array[Transform3D] = []
	var shafts := PackedVector3Array()
	_player.play("swing_" + _kind)
	var t := 0.0
	while t <= StageGolfer.FINISH:
		_player.seek(t, true)
		var grip := to_model * _skeleton.get_bone_global_pose(bone)
		times.append(t)
		grips.append(grip)
		shafts.append(grip.basis.y.normalized())
		t += CLIP_STEP
	return { times = times, grips = grips, shafts = shafts, turns = _turns(shafts, roundi(StageGolfer.TOP / CLIP_STEP)) }


## How far the shaft has turned in its swing plane since address, at every point.
static func _turns(shafts: PackedVector3Array, top: int) -> PackedFloat32Array:
	var from := shafts[0]
	# The plane that fits the backswing best: a single moment of it could be off to one side.
	var axis := Vector3.ZERO
	for i in range(1, top + 1):
		axis += shafts[i - 1].cross(shafts[i])
	axis = axis.normalized()
	var ahead := (from - axis * from.dot(axis)).normalized()
	var side := axis.cross(ahead)
	var out := PackedFloat32Array()
	var last := 0.0
	for shaft in shafts:
		var angle := atan2(shaft.dot(side), shaft.dot(ahead))
		last += wrapf(angle - last, -PI, PI)
		out.append(last)
	return out


func _drawn(path: SwingPath, clip: Dictionary, club: StringName, color: Color) -> Drawn:
	var d := Drawn.new()
	d.path = path
	var top := roundi(path.at(path.top_t))
	var impact := roundi(path.at(0.0))
	var turns := _turns(path.shafts, top)
	var clip_top := roundi(StageGolfer.TOP / CLIP_STEP)
	var clip_impact := roundi(StageGolfer.IMPACT / CLIP_STEP)
	# The club rarely comes back to exactly where it started, but in the clip impact is one moment.
	var shift: float = clip.turns[clip_impact] - turns[impact]
	for i in path.times.size():
		d.back_times.append(_clip_time(clip, turns[i], 0, clip_top))
		# Before the ball and after it are apart, because a measured club can pass its lowest turn early.
		d.through_times.append(_clip_time(clip, turns[i] + shift, clip_top, clip_impact) if i <= impact else _clip_time(clip, turns[i] + shift, clip_impact, clip.times.size() - 1))
		# A shorter backswing than the clip's turns round early, so the way down begins as the way
		# back and only becomes the clip's own downswing on the way to the ball.
		d.through.append(smoothstep(path.top_t, path.top_t * 0.25, path.times[i]))
	var length: float = StageGolfer.CLIP_LENGTHS[_kind]
	# The phone isn't held at quite the angle of the model's club, and comes back higher than it
	# started. Turn the measurement so the club rests at the ball and meets it again.
	var at_rest := Quaternion(path.shafts[0], clip.shafts[0])
	var at_ball := Quaternion(path.shafts[impact], clip.shafts[clip_impact])
	for i in path.times.size():
		var turn := at_rest.slerp(at_ball, smoothstep(path.top_t, 0.0, path.times[i]))
		var shaft := (turn * path.shafts[i]).normalized()
		var face := turn * path.faces[i]
		face = (face - shaft * face.dot(shaft)).normalized()
		var hands := _grip_at(clip, d.back_times[i]).origin.lerp(_grip_at(clip, d.through_times[i]).origin, d.through[i])
		# Club models: +y down the shaft, face toward -z.
		d.grips.append(Transform3D(Basis(shaft.cross(-face), shaft, -face), hands))
		d.heads.append(hands + shaft * length)
	d.club = _club_model(club, color)
	add_child(d.club)
	d.trail = Ribbon.new({ color = color, screen_width = 0.007, world_width = 0.012 })
	add_child(d.trail)
	d.trail.set_path(d.heads, path.times)
	return d


## When, between two frames of the clip, its club has turned as far as `turn`.
static func _clip_time(clip: Dictionary, turn: float, from: int, to: int) -> float:
	var rising: bool = clip.turns[to] > clip.turns[from]
	for i in range(from, to):
		var next: float = clip.turns[i + 1]
		if next >= turn if rising else next <= turn:
			var before: float = clip.turns[i]
			var part := 0.0 if is_equal_approx(before, next) else clampf((turn - before) / (next - before), 0.0, 1.0)
			return lerpf(clip.times[i], clip.times[i + 1], part)
	return clip.times[to]


static func _grip_at(clip: Dictionary, t: float) -> Transform3D:
	var at := t / CLIP_STEP
	var i := clampi(int(at), 0, clip.grips.size() - 2)
	return clip.grips[i].interpolate_with(clip.grips[i + 1], clampf(at - i, 0.0, 1.0))


func _club_model(club: StringName, color: Color) -> Node3D:
	var file := StageGolfer.club_file(club)
	var node := Node3D.new()
	var model: Node3D = (load(StageGolfer.CLUBS % file) as PackedScene).instantiate()
	model.position.y = StageGolfer.CLIP_LENGTHS[_kind] - StageGolfer.LENGTHS[file]
	node.add_child(model)
	if color == BEST:
		var ghost := StandardMaterial3D.new()
		ghost.albedo_color = Color(BEST, 0.45)
		ghost.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		ghost.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			mesh.material_override = ghost
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


## A round of turf with the target line on it.
func _ground() -> Node3D:
	var turf := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 2.4
	disc.bottom_radius = 2.4
	disc.height = 0.04
	disc.radial_segments = 96
	turf.mesh = disc
	turf.position.y = -0.02
	var green := StandardMaterial3D.new()
	green.albedo_color = Color("2f5a35")
	green.roughness = 1.0
	turf.material_override = green
	var line := Ribbon.new({ color = Color(1, 1, 1, 0.55), screen_width = 0.003, world_width = 0.015, dash = 0.2 })
	var points := PackedVector3Array([Vector3(0, 0.005, 1.6), Vector3(0, 0.005, -2.3)])
	line.set_path(points, Ribbon.lengths(points))
	turf.add_child(line)
	line.position.y = 0.02
	return turf
