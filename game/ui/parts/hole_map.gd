class_name HoleMap
extends Control
## Mini-map of one hole, tee at the bottom. On and near the green it shows just the green.

signal picked(world: Vector2)          ## tapped, as (x, z)

const COLORS: Array[Color] = [Color("31483a"), Color("3f6b41"), Color("2b4c33"), Color("6fae57"), Color("8cc870"), Color("83c06a"), Color("a9e08c"), Color("ead9a4"), Color("3f7fa8"), Color("a9a89d"), Color("37593a")]
const PADDING := 26.0
const FLAG_ROOM := 34.0                ## more at the top, for the flag
const TREE_SIDES := 14
const GREEN_VIEW_M := 45.0             ## closer to the pin than this, show the green

var _hole: HoleData
var _turn: TurnInfo
var _players := {}
var _mat := ShaderMaterial.new()
var _ground := ColorRect.new()
var _trees := Control.new()              ## apart from the marks, which change with every aim
var _marks := Control.new()
var _centre := Vector2.ZERO
var _forward := Vector2(0, -1)
var _scale := 1.0
var _shown := []                       ## the view the trees were last drawn for
var _near_trees := PackedVector3Array() ## x, z, crown radius
var _pick := Vector2.INF


func _init() -> void:
	_mat.shader = preload("hole_map.gdshader")
	_mat.set_shader_parameter("colors", PackedColorArray(COLORS))
	_ground.material = _mat
	for c: Control in [_ground, _trees, _marks]:
		c.set_anchors_preset(PRESET_FULL_RECT)
		c.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(c)
	_trees.clip_contents = true
	_trees.draw.connect(_draw_trees)
	_marks.clip_contents = true
	_marks.draw.connect(_draw_marks)
	resized.connect(_fit)


## players: id -> PlayerInfo, for the colours of the balls.
func set_hole(course: CourseData, hole: HoleData, players: Dictionary) -> void:
	_hole = hole
	_players = players
	_turn = null
	_pick = Vector2.INF
	# Only the part of the course around this hole goes to the graphics chip.
	var box := Rect2(hole.pin, Vector2.ZERO)
	for p in hole.line + hole.tees:
		box = box.expand(p)
	box = box.grow(maxf(box.size.length() * 0.35, 80.0))
	_near_trees.clear()
	for i in course.tree_count():
		var o := i * CourseData.TREE_STRIDE
		if box.has_point(Vector2(course.trees[o], course.trees[o + 1])):
			_near_trees.append(Vector3(course.trees[o], course.trees[o + 1], course.trees[o + 3]))
	_shown = []
	var from := Vector2i(((box.position - course.origin) / course.s_cell).floor()).clamp(Vector2i.ZERO, Vector2i(course.s_cols - 1, course.s_rows - 1))
	var to := Vector2i(((box.end - course.origin) / course.s_cell).ceil()).clamp(from + Vector2i.ONE, Vector2i(course.s_cols, course.s_rows))
	var bytes := PackedByteArray()
	for r in range(from.y, to.y):
		bytes.append_array(course.surfaces.slice(r * course.s_cols + from.x, r * course.s_cols + to.x))
	var img := Image.create_from_data(to.x - from.x, to.y - from.y, false, Image.FORMAT_R8, bytes)
	_mat.set_shader_parameter("grid", ImageTexture.create_from_image(img))
	_mat.set_shader_parameter("grid_origin", course.origin + Vector2(from) * course.s_cell)
	_mat.set_shader_parameter("grid_cell", course.s_cell)
	_fit()


func set_turn(turn: TurnInfo) -> void:
	_turn = turn
	_fit()


func _fit() -> void:
	if not _hole or size.x < 1.0:
		return
	var points := PackedVector2Array([_hole.pin])
	if _turn and _turn.distance_m < GREEN_VIEW_M:
		var ball := _flat(_turn.ball)
		_forward = (_hole.pin - ball).normalized() if ball.distance_to(_hole.pin) > 0.5 else _forward
		_centre = (_hole.pin + ball) * 0.5
		var reach := maxf(_turn.distance_m * 0.5 + 5.0, 14.0)
		_scale = minf(size.x, size.y) * 0.5 / reach
	else:
		points.append_array(_hole.line)
		points.append_array(_hole.tees)
		if _turn:
			points.append(_flat(_turn.ball))
		var way := _hole.pin - _hole.tees[0]
		_forward = way.normalized() if way.length() > 1.0 else Vector2(0, -1)
		var right := Vector2(-_forward.y, _forward.x)
		var box := Rect2(Vector2(points[0].dot(right), points[0].dot(_forward)), Vector2.ZERO)
		for p in points:
			box = box.expand(Vector2(p.dot(right), p.dot(_forward)))
		var middle := box.get_center()
		_centre = right * middle.x + _forward * middle.y
		var room := (size - Vector2(PADDING * 2.0, PADDING * 2.0 + FLAG_ROOM)).max(Vector2.ONE)
		_scale = minf(room.x / maxf(box.size.x, 40.0), room.y / maxf(box.size.y, 40.0))
		_centre += _forward * FLAG_ROOM * 0.5 / _scale
	_mat.set_shader_parameter("centre", _centre)
	_mat.set_shader_parameter("forward", _forward)
	_mat.set_shader_parameter("px_per_m", _scale)
	_mat.set_shader_parameter("size", size)
	var view := [_centre, _forward, _scale, size]
	if view != _shown:
		_shown = view
		_trees.queue_redraw()
	_marks.queue_redraw()


func to_map(world: Vector2) -> Vector2:
	var d := world - _centre
	return size * 0.5 + Vector2(d.dot(Vector2(-_forward.y, _forward.x)), -d.dot(_forward)) * _scale


func to_world(at: Vector2) -> Vector2:
	var d := (at - size * 0.5) / _scale
	return _centre + Vector2(-_forward.y, _forward.x) * d.x - _forward * d.y


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and _hole:
		_pick = to_world(event.position)
		_marks.queue_redraw()
		picked.emit(_pick)
		accept_event()


## All in one mesh: a circle each would cost the phone well over a thousand draw calls on every frame.
func _draw_trees() -> void:
	var points := PackedVector2Array()
	var corners := PackedInt32Array()
	var rim: Array[Vector2] = []
	for i in TREE_SIDES:
		rim.append(Vector2.from_angle(TAU * i / TREE_SIDES))
	var seen := Rect2(Vector2.ZERO, size)
	for t in _near_trees:
		var at := to_map(Vector2(t.x, t.y))
		var radius := maxf(t.z * _scale, 1.5)
		if not seen.grow(radius).has_point(at):
			continue
		var first := points.size()
		for way in rim:
			points.append(at + way * radius)
		for i in range(1, TREE_SIDES - 1):
			corners.append_array([first, first + i, first + i + 1])
	if not points.is_empty():
		RenderingServer.canvas_item_add_triangle_array(_trees.get_canvas_item(), corners, points, PackedColorArray([Color("213d2a")]))


func _draw_marks() -> void:
	if not _hole:
		return
	if _turn:
		var ball := _flat(_turn.ball)
		var line := PackedVector2Array()
		for p in _turn.preview:
			line.append(to_map(_flat(p)))
		if line.size() > 1:
			_marks.draw_polyline(line, Color(Kit.INK, 0.6), 9.0, true)
			_marks.draw_polyline(line, Kit.FLAG, 5.0, true)
			_marks.draw_circle(line[-1], 9.0, Kit.FLAG)
		for id: String in _turn.balls:
			_ball(to_map(_flat(_turn.balls[id])), _color(id), 8.0)
		_ball(to_map(ball), _color(_turn.player_id), 11.0)
	else:
		_ball(to_map(_hole.tees[0]), Color.WHITE, 9.0)
	if _pick != Vector2.INF:
		_marks.draw_arc(to_map(_pick), 24.0, 0.0, TAU, 32, Kit.FLAG, 5.0, true)
	var pin := to_map(_hole.pin)
	_marks.draw_line(pin, pin + Vector2(0, -44), Kit.INK, 8.0)
	_marks.draw_line(pin, pin + Vector2(0, -44), Color.WHITE, 4.0)
	_marks.draw_colored_polygon(PackedVector2Array([pin + Vector2(2, -46), pin + Vector2(32, -35), pin + Vector2(2, -24)]), Kit.FLAG)


func _ball(at: Vector2, color: Color, r: float) -> void:
	_marks.draw_circle(at, r + 4.0, Kit.INK, true, -1.0, true)
	_marks.draw_circle(at, r, color, true, -1.0, true)


func _color(id: String) -> Color:
	return _players[id].color if _players.has(id) else Color.WHITE


static func _flat(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)
