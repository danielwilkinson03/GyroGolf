class_name AimGuide
extends Node3D
## Shows where the shot is going before it is played: flight line and landing marker, or for a putt
## the line and a slope grid. Pro players get the direction only, never the break.

const GRID := 0.75            ## metres between slope lines
const LIFT := 0.025

var _line := Ribbon.new({ color = Color(1, 1, 1, 0.75), screen_width = 0.0045, toward_camera = 0.01, near_fade = 9.0 })
var _ring := Ribbon.new({ color = Color(1, 0.82, 0.2, 0.95), screen_width = 0.007, world_width = 0.25, toward_camera = 0.03 })
var _beam := Ribbon.new({ color = Color(1, 0.82, 0.2, 0.8), screen_width = 0.006, toward_camera = 0.03 })
var _putt := Ribbon.new({ color = Color(1, 1, 1, 0.8), screen_width = 0.004, world_width = 0.035, toward_camera = 0.006 })
var _grid := MeshInstance3D.new()
var _aim_deg := 0.0
var _club: StringName
var _grid_for := Vector3.INF


func _ready() -> void:
	for node: Node3D in [_line, _ring, _beam, _putt, _grid]:
		add_child(node)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://stage/slope_grid.gdshader")
	_grid.material_override = mat
	_grid.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The grid's points are already in world positions.
	_grid.top_level = true


func show_turn(course: CourseData, turn: TurnInfo, honest: bool) -> void:
	visible = true
	if turn.preview.size() < 2:
		# The prediction follows in a moment. Until then turn the old one with the aim.
		if position.is_equal_approx(turn.ball) and _club == turn.setup.club_id:
			rotation.y = -deg_to_rad(turn.setup.aim_deg - _aim_deg)
		else:
			_clear()
		return
	position = turn.ball
	rotation.y = 0.0
	_aim_deg = turn.setup.aim_deg
	_club = turn.setup.club_id
	if turn.putting:
		_show_putt(course, turn, honest)
	else:
		_show_flight(course, turn)


func hide_all() -> void:
	visible = false
	_grid_for = Vector3.INF
	_grid.visible = false


func _clear() -> void:
	for ribbon: Ribbon in [_line, _ring, _beam, _putt]:
		ribbon.mesh = null
	_grid.visible = false


func _show_flight(course: CourseData, turn: TurnInfo) -> void:
	_putt.mesh = null
	_grid.visible = false
	var land := _landing_index(course, turn)
	var points := PackedVector3Array()
	for i in range(0, land + 1, maxi(1, land / 60)):
		points.append(turn.preview[i] - position)
	points.append(turn.preview[land] - position)
	_line.set_path(points, Ribbon.lengths(points))
	var spot := turn.preview[land]
	var reach := Heading.dist(turn.ball, spot)
	_line.set_param(&"dash", maxf(reach / 24.0, 1.0))
	var radius := clampf(reach * 0.03, 0.8, 7.0)
	var ring := PackedVector3Array()
	for i in 49:
		var a := TAU * i / 48.0
		ring.append(course.ground(spot.x + cos(a) * radius, spot.z + sin(a) * radius) + Vector3.UP * 0.08 - position)
	_ring.set_path(ring, Ribbon.lengths(ring))
	var foot := course.ground(spot.x, spot.z) - position
	var beam := PackedVector3Array([foot, foot + Vector3.UP * clampf(reach * 0.06, 2.0, 12.0)])
	_beam.set_path(beam, Ribbon.lengths(beam))


## Where the predicted ball first comes back to the ground.
static func _landing_index(course: CourseData, turn: TurnInfo) -> int:
	var risen := false
	for i in turn.preview.size():
		var p := turn.preview[i]
		var above := p.y - course.height_at(p.x, p.z)
		if above > 0.3:
			risen = true
		elif risen and above < 0.1:
			return i
	return turn.preview.size() - 1


func _show_putt(course: CourseData, turn: TurnInfo, honest: bool) -> void:
	for ribbon: Ribbon in [_line, _ring, _beam]:
		ribbon.mesh = null
	var points := PackedVector3Array()
	if honest:
		var ahead := Heading.to_dir(turn.setup.aim_deg)
		var steps := clampi(ceili(turn.distance_m * 4.0), 2, 120)
		for i in steps + 1:
			var p := turn.ball + ahead * turn.distance_m * i / steps
			points.append(course.ground(p.x, p.z) + Vector3.UP * LIFT - position)
	else:
		for i in range(0, turn.preview.size(), maxi(1, turn.preview.size() / 120)):
			var p := turn.preview[i]
			points.append(course.ground(p.x, p.z) + Vector3.UP * LIFT - position)
	_putt.set_path(points, Ribbon.lengths(points))
	_putt.set_param(&"dash", 0.3 if honest else 0.0)
	_grid.visible = not honest
	if not honest and _grid_for != turn.ball:
		_grid_for = turn.ball
		_grid.mesh = _slope_mesh(course, turn.ball, turn.pin)


## Lines on a square grid around the putt, each piece carrying its own slope.
static func _slope_mesh(course: CourseData, ball: Vector3, pin: Vector3) -> ArrayMesh:
	var ahead := Vector2(pin.x - ball.x, pin.z - ball.z)
	var reach := ahead.length()
	ahead = ahead / reach if reach > 0.05 else Vector2(0, -1)
	var right := ahead.orthogonal()
	var size := maxf(GRID, (reach + 3.0) / 32.0)
	var rows := ceili((reach + 3.0) / size)
	var half := clampi(ceili((1.5 + reach * 0.2) / size), 2, 5)
	var start := Vector2(ball.x, ball.z) - ahead * 1.0
	var spots := PackedVector3Array()
	var fades := PackedFloat32Array()
	for r in rows + 1:
		for c in range(-half, half + 1):
			var p := start + ahead * r * size + right * c * size
			spots.append(course.ground(p.x, p.y) + Vector3.UP * LIFT)
			var on := course.surface_at(p.x, p.y) in [Surface.GREEN, Surface.FRINGE]
			var edge := minf((half + 0.6 - absi(c)) / 1.6, minf(r + 0.5, rows - r + 0.5) / 1.5)
			fades.append(clampf(edge, 0.0, 1.0) * 0.85 if on else 0.0)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wide := 2 * half + 1
	for r in rows + 1:
		for c in wide:
			var i := r * wide + c
			if c + 1 < wide:
				_slope_piece(st, spots[i], spots[i + 1], fades[i], fades[i + 1])
			if r < rows:
				_slope_piece(st, spots[i], spots[i + wide], fades[i], fades[i + wide])
	return st.commit()


static func _slope_piece(st: SurfaceTool, a: Vector3, b: Vector3, fade_a: float, fade_b: float) -> void:
	if fade_a + fade_b <= 0.0:
		return
	var along := b - a
	var slope := -along.y / maxf(Vector2(along.x, along.z).length(), 0.01)
	var info := Vector2(clampf(slope * 18.0, -1.6, 1.6), clampf(absf(slope) / 0.05, 0.0, 1.0))
	var side := along.cross(Vector3.UP).normalized() * 0.035
	for corner: Array in [[a, 0.0, -1.0], [b, 1.0, -1.0], [a, 0.0, 1.0], [b, 1.0, -1.0], [b, 1.0, 1.0], [a, 0.0, 1.0]]:
		st.set_color(Color(1, 1, 1, fade_b if corner[1] > 0.5 else fade_a))
		st.set_uv(Vector2(corner[1], corner[2]))
		st.set_uv2(info)
		st.add_vertex(corner[0] + side * corner[2])
