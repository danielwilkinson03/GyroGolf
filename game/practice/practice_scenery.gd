class_name PracticeScenery
extends Node3D
## What a driving range has that a course doesn't: a distance board and a coloured flag at every
## target, and balls stacked beside the tee. Only there on the practice ground.

const FLAGS: Array[Color] = [Color(0.9, 0.12, 0.1), Color(0.95, 0.95, 0.92), Color(0.1, 0.3, 0.9), Color(1.0, 0.72, 0.05), Color(0.95, 0.4, 0.05)]
const BOARD_M := 1.45                  ## the middle of the board above the ground
const FACE_M := 0.018                  ## and its face in front of the middle

var units: StringName = &"yards":
	set(value):
		units = value
		for i in _numbers.size():
			_numbers[i].text = _distance(i)

var _numbers: Array[Label3D] = []
var _flags: Array[Node3D] = []


func set_course(course: CourseData) -> void:
	for child in get_children():
		child.queue_free()
	_numbers.clear()
	_flags.clear()
	if course.id != PracticeGround.ID:
		return
	for i in PracticeGround.RANGE_TARGETS.size():
		_board(course, i)
		_flag(course, i)
	for side: float in [-1.0, 1.0]:
		var at := PracticeGround.RANGE_TEE + Vector2(side * 1.5, 0.35)
		_item("ball_pyramid", course.ground(at.x, at.y))


func handle_event(name: StringName, data: Dictionary) -> void:
	match name:
		&"hole":
			# The target being played has the real flag in its hole.
			for i in _flags.size():
				_flags[i].visible = PracticeGround.RANGE_HOLES[i] != data.hole.number
		&"round":
			turn_flags(WeatherState.new().from_dict(data.weather))


func turn_flags(weather: WeatherState) -> void:
	var wind := weather.wind_vector()
	if wind.length() > 0.1:
		for flag in _flags:
			flag.rotation.y = atan2(-wind.z, wind.x)


## Beside the target, turned to the tee, on the side with no bunker.
func _board(course: CourseData, i: int) -> void:
	var target := PracticeGround.target(i)
	var side := signf(PracticeGround.RANGE_TARGETS[i].y)
	var at := target + Vector2((side if side != 0.0 else 1.0) * (14.0 + i * 1.5), 1.0)
	var board := _item("range_sign", course.ground(at.x, at.y))
	board.look_at_from_position(board.position, Vector3(PracticeGround.RANGE_TEE.x, board.position.y, PracticeGround.RANGE_TEE.y))
	# Far boards are drawn larger, as real ranges do, or nobody could read them.
	board.scale = Vector3.ONE * (1.0 + i * 0.35)
	var text := Label3D.new()
	text.text = _distance(i)
	text.font = Kit.NARROW_BOLD
	text.font_size = 256
	text.pixel_size = 0.0038
	text.modulate = Color(0.03, 0.05, 0.06)
	text.outline_size = 0
	text.shaded = true
	text.double_sided = false
	text.position = Vector3(0, BOARD_M, -FACE_M)
	text.rotation.y = PI
	board.add_child(text)
	_numbers.append(text)


func _flag(course: CourseData, i: int) -> void:
	var pin := PracticeGround.target(i)
	var flag := _item("flagstick", course.ground(pin.x, pin.y))
	var cloth := flag.find_child("flag") as MeshInstance3D
	var dye := Image.create(1, 1, false, Image.FORMAT_RGB8)
	dye.fill(FLAGS[i])
	var material := ShaderMaterial.new()
	material.shader = preload("res://render/shaders/flag.gdshader")
	material.set_shader_parameter(&"albedo", ImageTexture.create_from_image(dye))
	cloth.material_override = material
	flag.scale = Vector3.ONE * (1.4 + i * 0.4)
	_flags.append(flag)


func _item(id: String, at: Vector3) -> Node3D:
	var node: Node3D = load("res://assets/items/%s.glb" % id).instantiate()
	node.position = at
	add_child(node)
	return node


func _distance(i: int) -> String:
	var metres := PracticeGround.RANGE_TARGETS[i].x
	return str(roundi(metres if units == &"metres" else metres / PracticeGround.YARD))
