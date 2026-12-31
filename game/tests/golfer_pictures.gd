extends Node3D
## Pictures of the golfer in the game engine: tools/golfer_pictures.sh. Look at them.

const STAND_IN_CLUB := { driver = 1.14, iron = 0.94, chip = 0.90, putt = 0.86 }

var _golfer: Golfer
var _everyone: Array[Golfer] = []
var _player: AnimationPlayer
var _camera := Camera3D.new()
var _club := MeshInstance3D.new()


func _ready() -> void:
	_build_studio()
	_golfer = _add_golfer(Vector3.ZERO)
	_player = _golfer.get_node("AnimationPlayer")
	var hand := BoneAttachment3D.new()
	hand.bone_name = "club"
	(_golfer.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D).add_child(hand)
	hand.add_child(_club)
	var args := OS.get_cmdline_user_args()
	if args.size() > 1 and args[1] == "clip":
		await _film()
	else:
		await _pictures(args[0])
	print("GOLFER PICTURES OK")
	get_tree().quit()


func _pictures(out: String) -> void:
	for shot: Array in [
		["address_iron", 0.0, Vector3(3.4, 1.3, 0.6), 34], ["swing_iron", 1.0, Vector3(3.4, 1.3, 0.6), 34],
		["swing_iron", 1.25, Vector3(3.4, 1.3, 0.6), 34], ["swing_driver", 2.2, Vector3(3.4, 1.3, -1.2), 34],
		["swing_driver", 1.0, Vector3(-0.4, 1.5, 4.2), 34], ["swing_putt", 1.0, Vector3(3.0, 1.3, -1.0), 34],
		["idle", 3.6, Vector3(0.1, 1.7, -0.9), 24], ["celebrate", 0.85, Vector3(2.4, 1.5, -2.2), 34],
		["celebrate", 1.2, Vector3(0.0, 1.75, -0.9), 24], ["react_bad", 0.5, Vector3(0.0, 1.75, -0.9), 24],
		["address_iron", 0.0, Vector3(0.45, 1.05, -0.5), 24],
	]:
		_pose(shot[0], shot[1])
		var at := Vector3(-0.6, 0.93, 0.0)
		if shot[2].y > 1.6:                                 # a close-up of the face
			var skeleton: Skeleton3D = _golfer.find_children("*", "Skeleton3D", true, false)[0]
			at = skeleton.get_bone_global_pose(skeleton.find_bone("head")).origin + Vector3(0.0, 0.05, 0.0)
		elif shot[2].length() < 1.3:
			at = Vector3(-0.45, 0.75, 0.0)
		_camera.look_at_from_position(shot[2], at)
		_camera.fov = shot[3]
		await _save(out, "%s_%.2f_%d" % [shot[0], shot[1], int(shot[2].z * 10.0)])
	# Left-handers are the same model mirrored, as the stage does it.
	_golfer.scale.x = -1.0
	_camera.fov = 26
	for clip: Array in [["swing_iron", 1.0, 0.6], ["celebrate", 0.6, -2.0]]:
		_pose(clip[0], clip[1])
		_camera.look_at_from_position(Vector3(-2.6, 1.4, clip[2]), Vector3(0.8, 1.1, 0.0))
		await _save(out, "left_handed_" + clip[0])
	_golfer.scale.x = 1.0
	# Everybody in the clothes list, standing in a row.
	for i in range(1, Golfer.LOOKS.size()):
		var other := _add_golfer(Vector3(0.0, 0.0, i * 0.95))
		other.wear(i, [Color("ffffff"), Color("ff8a3d"), Color("5cc8ff"), Color("ff7ac8"), Color("b6e34b"), Color("c39bff")][i % 6])
		var player: AnimationPlayer = other.get_node("AnimationPlayer")
		player.play("idle")
		player.seek(0.7 * i, true)
	_pose("idle", 4.0)
	_camera.look_at_from_position(Vector3(8.0, 1.6, 3.3), Vector3(-0.9, 0.95, 3.3))
	_camera.fov = 27
	await _save(out, "looks")
	for clip: Array in [["swing_driver", 1.0], ["celebrate", 0.6]]:
		for golfer in _everyone:
			var player: AnimationPlayer = golfer.get_node("AnimationPlayer")
			player.play(clip[0])
			player.seek(clip[1], true)
			player.pause()
		await _save(out, "looks_" + clip[0])
	await _choices(out)
	# The lighter models, from where the game first shows them.
	for level: int in [1, 2]:
		_camera.look_at_from_position(Vector3(Golfer.DETAIL_ENDS[level - 1] + 1.0, 1.6, 3.3), Vector3(-0.9, 0.95, 3.3))
		_camera.fov = [0.0, 10.0, 3.8][level]
		await _save(out, "lighter_%d" % level)


## Every hairstyle bare-headed and in both hats, then every shirt, skin and pair of legs, on both bodies.
func _choices(out: String) -> void:
	for golfer in _everyone.slice(1):
		golfer.hide()
	_golfer.hide()
	var hairs := Golfer.HAIRS.keys()
	for body: StringName in Golfer.BODIES:
		var row: Array[Golfer] = []
		for i in hairs.size():
			row.append(_add_golfer(Vector3(0.0, 0.0, i * 0.6), body))
		for headwear: StringName in Golfer.HEADWEAR:
			for i in row.size():
				_dress(row[i], { hair = hairs[i], headwear = headwear, skin = Golfer.SKINS.keys()[i % Golfer.SKINS.size()] }, i)
			for view: Array in [["front", 7.0], ["back", -7.0]]:
				_camera.look_at_from_position(Vector3(view[1], 1.8, 2.7), Vector3(-0.9, 1.6, 2.7))
				_camera.fov = 12
				await _save(out, "hair_%s_%s_%s" % [body, headwear, view[0]])
		for i in row.size():
			_dress(row[i], { hair = hairs[i], shirt = Golfer.SHIRTS.keys()[i % Golfer.SHIRTS.size()], legs = Golfer.LEGS.keys()[i % 2],
				headwear = Golfer.HEADWEAR.keys()[i % 3], legs_color = [Color("d9ccb6"), Color("26365a"), Color("f5f5f2"), Color("1d2026")][i / 2 % 4],
				shoes_color = Color.WHITE if i % 3 else Color("3a3c40"), skin = Golfer.SKINS.keys()[i % Golfer.SKINS.size()] }, i)
		for clip: Array in [["idle", 0.7], ["address_iron", 0.0], ["swing_driver", 1.0], ["swing_driver", 2.2]]:
			for golfer in row:
				var player: AnimationPlayer = golfer.get_node("AnimationPlayer")
				player.play(clip[0])
				player.seek(clip[1], true)
				player.pause()
			_camera.look_at_from_position(Vector3(8.0, 1.6, 2.7), Vector3(-0.9, 0.95, 2.7))
			_camera.fov = 24
			await _save(out, "clothes_%s_%s_%.0f" % [body, clip[0], clip[1]])
		for golfer in row:
			golfer.hide()
	for golfer in _everyone.slice(0, Golfer.LOOKS.size()):
		golfer.show()


func _dress(golfer: Golfer, choices: Dictionary, i: int) -> void:
	golfer.put_on(GolferLook.new().from_dict(choices.merged({ hair_color = [Color("0c0a08"), Color("5a3a22"), Color("a87b45"), Color("8f8b86")][i % 4] })),
		[Color("ffffff"), Color("ff8a3d"), Color("5cc8ff"), Color("ff7ac8"), Color("b6e34b"), Color("c39bff")][i % 6])


## Every clip in turn, for --write-movie.
func _film() -> void:
	_camera.fov = 26
	for kind: String in ["driver", "iron", "chip", "putt"]:
		for angle: Vector3 in ([Vector3(4.4, 1.4, 0.3), Vector3(-0.3, 1.5, 5.0)] if kind != "chip" else [Vector3(4.4, 1.4, -1.5)]):
			_camera.look_at_from_position(angle, Vector3(-0.45, 1.0, 0.0))
			_show_club(kind)
			_player.play("address_" + kind)
			await get_tree().create_timer(1.6).timeout
			_player.play("swing_" + kind, 0.15)
			await _player.animation_finished
	for clip: String in ["celebrate", "react_bad", "idle"]:
		_camera.look_at_from_position(Vector3(3.0, 1.5, -2.6), Vector3(-0.9, 1.0, 0.1))
		_player.play(clip, 0.2)
		await get_tree().create_timer(3.6).timeout


func _pose(clip: String, seconds: float) -> void:
	_show_club(clip.get_slice("_", 1) if "_" in clip else "iron")
	_player.play(clip)
	_player.seek(seconds, true)
	_player.pause()


func _show_club(kind: String) -> void:
	var length: float = STAND_IN_CLUB.get(kind, 0.94)
	var shaft := CylinderMesh.new()
	shaft.top_radius = 0.006
	shaft.bottom_radius = 0.0115
	shaft.height = length
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.25, 0.25, 0.27)
	steel.metallic = 0.8
	steel.roughness = 0.35
	shaft.material = steel
	_club.mesh = shaft
	_club.position = Vector3(0.0, length * 0.5, 0.0)


func _add_golfer(at: Vector3, body: StringName = &"a") -> Golfer:
	var golfer: Golfer = Golfer.create(body)
	golfer.position = at
	add_child(golfer)
	_everyone.append(golfer)
	return golfer


func _build_studio() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, 60.0, 0.0)
	sun.light_energy = 1.5
	sun.light_color = Color(1.0, 0.95, 0.87)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 30.0
	add_child(sun)
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = ProceduralSkyMaterial.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(200.0, 200.0)
	var grass := StandardMaterial3D.new()
	grass.albedo_color = Color(0.28, 0.42, 0.16)
	plane.material = grass
	ground.mesh = plane
	add_child(ground)
	add_child(_camera)


func _save(out: String, file: String) -> void:
	for i in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join(file + ".png"))
