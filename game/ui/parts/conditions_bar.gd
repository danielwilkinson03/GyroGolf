class_name ConditionsBar
extends Button
## The weather during play: wind against the way you are aiming, sky and temperature, how the ground
## plays, and whether it is live. Tap for what it does to your shots.

var _dial := WindDial.new()
var _wind := Kit.label("", "Strong")
var _gusts := Kit.label("", "Small")
var _icon := TextureRect.new()
var _sky := Kit.label("", "Strong")
var _ground := Kit.label("", "Small")
var _content: HBoxContainer


func _init() -> void:
	name = "Conditions"
	theme_type_variation = "Hud"
	_icon.custom_minimum_size = Vector2(76, 76)
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.mouse_filter = MOUSE_FILTER_IGNORE
	var wind := Kit.column([_wind, _gusts], 0)
	var sky := Kit.column([_sky, _ground], 0)
	for c: BoxContainer in [wind, sky]:
		c.alignment = BoxContainer.ALIGNMENT_CENTER
	_content = Kit.row([_dial, wind, Kit.row([_icon, sky], 16)], 20)
	add_child(_content)
	# A Button doesn't size itself to its children.
	_content.set_anchors_preset(PRESET_FULL_RECT)
	_content.offset_left = 28
	_content.offset_right = -28
	_content.minimum_size_changed.connect(_fit)


func show_weather(ui: GameUi, aim_deg: float) -> void:
	var w := ui.weather
	var units := ui.settings.units
	_dial.calm = roundi(w.wind_ms) == 0
	_dial.angle_deg = w.wind_from_deg + 180.0 - aim_deg
	_wind.text = "Calm" if _dial.calm else Kit.wind(w.wind_ms, units)
	_gusts.text = "gusts %s" % Kit.wind(w.gust_ms, units).get_slice(" ", 0) if w.gust_ms - w.wind_ms >= 2.0 else ""
	_gusts.visible = _gusts.text != ""
	var sky := Kit.sky(w)
	_icon.texture = load("res://ui/icons/%s.svg" % sky[1])
	_sky.text = "%s, %s" % [Kit.temperature(w.temp_c, units), sky[0].to_lower()]
	_ground.text = "%s ground" % Kit.ground(w)
	if ui.config.weather == &"live":
		_ground.text += "  ·  Live" if w.live else "  ·  Not live"
	_fit()


func _fit() -> void:
	custom_minimum_size = _content.get_combined_minimum_size() + Vector2(56, 40)
