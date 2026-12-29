class_name ShotReadout
extends Control
## What the swing and the ball did. The swing numbers come at impact; how far it went only once it
## has stopped, so the numbers never give away the shot.

const TOP := 300.0                     ## below the hole plate and the conditions

var _title := Kit.label("", "Heading")
var _advice := Kit.label("", "Body", true)
var _swing := GridContainer.new()
var _result := GridContainer.new()
var _shot: ShotResult
var _units: StringName
var _putt := false
var _fading: Tween


func _init() -> void:
	for g: GridContainer in [_swing, _result]:
		g.columns = 3
		g.add_theme_constant_override("h_separation", 20)
		g.add_theme_constant_override("v_separation", 6)
	_advice.custom_minimum_size.x = 540
	var plate := Kit.panel(Kit.column([_title, _advice, _swing, _result], 12))
	plate.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(plate)
	plate.set_anchors_and_offsets_preset(PRESET_TOP_LEFT)
	# Lying flat, nothing else is on the screen with it.
	resized.connect(func() -> void: plate.offset_top = 0.0 if Kit.is_wide(self) else TOP)
	visible = false


func show_swing(data: Dictionary, units: StringName, practice: bool) -> void:
	var s: SwingResult = SwingResult.new().from_dict(data.swing)
	_shot = ShotResult.new().from_dict(data.shot)
	_units = units
	_putt = s.putt
	_title.text = "Practice swing" if practice else Clubs.display_name(StringName(data.club_id))
	_advice.text = advice(s)
	Kit.clear(_swing)
	Kit.clear(_result)
	_result.visible = false
	_stat(_swing, "Power", "%d%%" % roundi((s.omega / SwingProfile.new().putt_omega if _putt else s.power) * 100.0))
	_stat(_swing, "Face", _side(s.face_deg, "open", "closed"))
	if not _putt:
		_stat(_swing, "Path", _side(s.path_deg, "out", "in"))
	if not _putt and not practice:
		_stat(_swing, "Ball speed", Kit.ball_speed(_shot.launch.speed, units))
		_stat(_swing, "Launch", "%.1f°" % _shot.launch.launch_deg)
		_stat(_swing, "Spin", "%d rpm" % roundi(_shot.launch.spin_rpm))
	_appear()
	if practice:
		show_result(true)
		fade(5.0)


## A practice swing shows less, because the shot controls are on screen with it.
func show_result(short := false) -> void:
	if not _shot:
		return
	Kit.clear(_result)
	if _putt:
		_stat(_result, "Rolled", Kit.short_distance(_shot.total_m, _units))
	else:
		_stat(_result, "Carry", Kit.distance(_shot.carry_m, _units))
		_stat(_result, "Total", Kit.distance(_shot.total_m, _units))
		if not short:
			_stat(_result, "Height", Kit.short_distance(_shot.apex_m, _units))
	_result.visible = true


func fade(after := 0.0) -> void:
	if _fading:
		_fading.kill()
	_fading = create_tween()
	_fading.tween_interval(after + 0.01)
	_fading.tween_property(self, "modulate:a", 0.0, 0.3)
	_fading.tween_callback(hide)


## One plain sentence about the biggest thing that shaped the shot. Directions are mirrored for
## left-handers already, so it speaks of the face and path, not left and right.
static func advice(s: SwingResult) -> String:
	var curve := s.face_deg - s.path_deg
	if s.strike < 0.6:
		return "Off-centre strike. Keep a steady rhythm."
	if s.putt:
		return "Straight putt." if absf(s.face_deg) < 1.0 else "The face was %s at impact." % ("open" if s.face_deg > 0.0 else "closed")
	if absf(curve) < 2.0 and absf(s.face_deg) < 2.0:
		return "Pure. Square face, straight path."
	if absf(curve) < 2.0:
		return "%s, but dead straight." % ("Pushed" if s.face_deg > 0.0 else "Pulled")
	return "Face %s to the path, so it %s." % ["open", "faded"] if curve > 0.0 else "Face closed to the path, so it drew."


func _appear() -> void:
	if _fading:
		_fading.kill()
	modulate.a = 1.0
	visible = true


func _side(deg: float, plus: String, minus: String) -> String:
	return "Square" if absf(deg) < 0.5 else "%.1f° %s" % [absf(deg), plus if deg > 0.0 else minus]


func _stat(grid: GridContainer, name: String, value: String) -> void:
	var figure := Kit.label(value, "Cell")
	var cell := Kit.column([Kit.label(name, "Small"), figure], -8)
	cell.custom_minimum_size.x = 160
	grid.add_child(cell)
