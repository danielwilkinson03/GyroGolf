class_name Kit
## The look of every screen: colours, type, control styles, number formats, and short ways to build
## common pieces. Sizes are for a canvas 1080 across on the upright phone. That is about 2.6 units per dp, so
## anything to tap is at least TAP high.

const INK := Color("0b1a26")
const PLATE := Color(0.043, 0.102, 0.149, 0.9)
const RAISED := Color("1c3342")
const RAISED_DOWN := Color("2a4a5d")
const LINE := Color(1, 1, 1, 0.14)
const CHALK := Color("f5f8f6")
const MIST := Color("b3c4cc")
const FLAG := Color("ffc928")          ## the pin flag: the main action, and anything you aim at
const FLAG_DOWN := Color("e6ad00")
const UNDER := Color("ff7d6e")         ## under par, as on a leaderboard
const GOOD := Color("7fd68a")
const PLAYER_COLORS: Array[Color] = [Color("ffffff"), Color("ff8a3d"), Color("5cc8ff"), Color("ff7ac8"), Color("b6e34b"), Color("c39bff")]

const TAP := 112.0
const GAP := 24

const TEXT := preload("fonts/barlow_medium.ttf")
const TEXT_BOLD := preload("fonts/barlow_semibold.ttf")
const NARROW := preload("fonts/condensed_semibold.ttf")
const NARROW_BOLD := preload("fonts/condensed_bold.ttf")

const FORMATS := { &"stroke": "Stroke play", &"match": "Match play", &"skins": "Skins", &"stableford": "Stableford", &"scramble": "Scramble", &"best_ball": "Best ball" }
const TEAM_FORMATS: Array[StringName] = [&"scramble", &"best_ball"]
const WEATHERS := { &"live": "Live", &"calm": "Calm", &"windy": "Windy", &"wet": "Wet", &"own": "Your own" }


static func theme() -> Theme:
	var t := Theme.new()
	t.default_font = TEXT
	t.default_font_size = 38
	t.set_color("font_color", "Label", CHALK)
	_label(t, "Body", TEXT, 38, CHALK)
	_label(t, "Small", TEXT, 32, MIST)
	_label(t, "Strong", TEXT_BOLD, 40, CHALK)
	_label(t, "Heading", NARROW, 56, CHALK)
	_label(t, "Title", NARROW_BOLD, 84, CHALK)
	_label(t, "Figure", NARROW_BOLD, 132, CHALK)
	_label(t, "Stat", NARROW, 60, CHALK)
	_label(t, "Cell", NARROW, 46, CHALK)

	_button(t, "Button", box(RAISED), box(RAISED_DOWN), CHALK, TEXT_BOLD, 38)
	_button(t, "Primary", box(FLAG), box(FLAG_DOWN), INK, NARROW_BOLD, 56)
	_button(t, "Quiet", box(Color.TRANSPARENT), box(Color(1, 1, 1, 0.14)), CHALK, TEXT_BOLD, 38)
	_button(t, "Hud", box(PLATE), box(RAISED_DOWN), CHALK, TEXT_BOLD, 38)
	_button(t, "Menu", box(Color.TRANSPARENT, 0), box(Color(1, 1, 1, 0.14), 24), CHALK, NARROW_BOLD, 76)
	_button(t, "Danger", box(Color(1, 0.49, 0.43, 0.16)), box(Color(1, 0.49, 0.43, 0.34)), UNDER, TEXT_BOLD, 38)
	_button(t, "Choice", box(RAISED, 20), box(CHALK, 20), CHALK, TEXT_BOLD, 36)
	for state in ["font_pressed_color", "font_hover_pressed_color"]:
		t.set_color(state, "Choice", INK)
	t.set_stylebox("hover_pressed", "Choice", box(CHALK, 20))

	t.set_stylebox("panel", "PanelContainer", box(PLATE, 32, 24))
	_panel(t, "Sheet", box(INK, 48, 40))
	_panel(t, "Row", box(RAISED, 32, 16))
	_panel(t, "Notice", box(CHALK, 40, 22))

	var field := box(Color("06121b"), 32, 20)
	field.border_color = MIST
	field.set_border_width_all(3)
	var focused := field.duplicate()
	focused.border_color = FLAG
	t.set_stylebox("normal", "LineEdit", field)
	t.set_stylebox("focus", "LineEdit", focused)
	t.set_font_size("font_size", "LineEdit", 42)
	t.set_color("font_color", "LineEdit", CHALK)
	t.set_color("font_placeholder_color", "LineEdit", MIST)
	t.set_color("caret_color", "LineEdit", FLAG)

	var track := box(Color(1, 1, 1, 0.2), 0, 6)
	var filled := box(FLAG, 0, 6)
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", filled)
	t.set_stylebox("grabber_area_highlight", "HSlider", filled)
	for icon in ["grabber", "grabber_highlight", "grabber_disabled"]:
		t.set_icon(icon, "HSlider", _dot(64, CHALK))
	t.set_stylebox("background", "ProgressBar", track)
	t.set_stylebox("fill", "ProgressBar", filled)
	t.set_font_size("font_size", "ProgressBar", 1)

	# Lists are dragged with a finger, so the bar only shows where you are.
	t.set_stylebox("scroll", "VScrollBar", box(Color.TRANSPARENT, 5, 0))
	for grab in ["grabber", "grabber_highlight", "grabber_pressed"]:
		t.set_stylebox(grab, "VScrollBar", box(Color(1, 1, 1, 0.35), 5, 0))
	t.set_constant("separation", "HBoxContainer", GAP)
	t.set_constant("separation", "VBoxContainer", GAP)
	for flow in ["h_separation", "v_separation"]:
		t.set_constant(flow, "HFlowContainer", 16)
		t.set_constant(flow, "GridContainer", 16)
	return t


## Buttons over the course are see-through plates. On the plain dark remote they need an edge.
static func dress_remote(t: Theme, on: bool) -> void:
	for state in ["normal", "hover"]:
		t.set_stylebox(state, "Hud", box(RAISED if on else PLATE))


static func box(color: Color, side := 32, top := 18) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(8)
	s.content_margin_left = side
	s.content_margin_right = side
	s.content_margin_top = top
	s.content_margin_bottom = top
	return s


static func _label(t: Theme, name: String, font: Font, size: int, color: Color) -> void:
	t.set_type_variation(name, "Label")
	t.set_font("font", name, font)
	t.set_font_size("font_size", name, size)
	t.set_color("font_color", name, color)


static func _panel(t: Theme, name: String, style: StyleBox) -> void:
	t.set_type_variation(name, "PanelContainer")
	t.set_stylebox("panel", name, style)


static func _button(t: Theme, name: String, normal: StyleBox, pressed: StyleBox, color: Color, font: Font, size: int) -> void:
	if name != "Button":
		t.set_type_variation(name, "Button")
	var off: StyleBoxFlat = normal.duplicate()
	off.bg_color.a *= 0.45
	t.set_stylebox("normal", name, normal)
	t.set_stylebox("hover", name, normal)
	t.set_stylebox("pressed", name, pressed)
	t.set_stylebox("disabled", name, off)
	t.set_stylebox("focus", name, StyleBoxEmpty.new())
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color", "icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color"]:
		t.set_color(state, name, color)
	t.set_color("font_disabled_color", name, Color(color, 0.5))
	t.set_color("icon_disabled_color", name, Color(color, 0.5))
	t.set_font("font", name, font)
	t.set_font_size("font_size", name, size)
	t.set_constant("icon_max_width", name, 48)
	t.set_constant("h_separation", name, 20)


static func _dot(size: int, color: Color) -> Texture2D:
	var g := GradientTexture2D.new()
	g.width = size
	g.height = size
	g.fill = GradientTexture2D.FILL_RADIAL
	g.fill_from = Vector2(0.5, 0.5)
	g.fill_to = Vector2(1.0, 0.5)
	g.gradient = Gradient.new()
	g.gradient.offsets = PackedFloat32Array([0.0, 0.92, 1.0])
	g.gradient.colors = PackedColorArray([color, color, Color(color, 0.0)])
	return g


# --- Building blocks ---

static func label(text: String, kind := "Body", wrap := false) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = kind
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


static func button(text: String, action: Callable, kind := "", icon := "") -> Button:
	var b := Button.new()
	b.text = text
	b.theme_type_variation = kind
	b.custom_minimum_size = Vector2(TAP, TAP)
	if icon != "":
		b.icon = load("res://ui/icons/%s.svg" % icon)
		if text == "":
			b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			b.expand_icon = true
	b.pressed.connect(action)
	return b


static func row(children: Array = [], gap := GAP) -> HBoxContainer:
	return _fill(HBoxContainer.new(), children, gap)


static func column(children: Array = [], gap := GAP) -> VBoxContainer:
	return _fill(VBoxContainer.new(), children, gap)


static func _fill(c: BoxContainer, children: Array, gap: int) -> BoxContainer:
	c.add_theme_constant_override("separation", gap)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child: Control in children:
		c.add_child(child)
	return c


static func grow(c: Control, ratio := 1.0) -> Control:
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.size_flags_stretch_ratio = ratio
	return c


static func fill(c: Control) -> Control:
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return grow(c)


static func gap() -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return grow(c)


static func panel(child: Control, kind := "") -> PanelContainer:
	var p := PanelContainer.new()
	p.theme_type_variation = kind
	p.add_child(child)
	return p


static func scroll(child: Control) -> ScrollContainer:
	var s := ScrollContainer.new()
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	s.scroll_deadzone = 16
	grow(child)
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_right", 24)
	grow(m)
	m.add_child(child)
	s.add_child(m)
	return fill(s)


## One pick out of a few. options: value -> text. changed(value).
static func choice(options: Dictionary, current: Variant, changed: Callable) -> HFlowContainer:
	var flow := HFlowContainer.new()
	var group := ButtonGroup.new()
	for value: Variant in options:
		var b := button(options[value], changed.bind(value), "Choice")
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = value == current
		flow.add_child(b)
	grow(flow)
	return flow


## One colour out of a few. options: value -> Color. changed(value).
static func swatches(options: Dictionary, current: Variant, changed: Callable) -> HFlowContainer:
	var flow := HFlowContainer.new()
	var group := ButtonGroup.new()
	var check := preload("res://ui/icons/check.svg")
	for value: Variant in options:
		var color: Color = options[value]
		var b := button("", changed.bind(value))
		b.toggle_mode = true
		b.button_group = group
		var off := box(color)
		off.border_color = LINE               # so a dark colour shows against the backing
		off.set_border_width_all(3)
		var on := off.duplicate()
		on.border_color = CHALK
		on.set_border_width_all(6)
		for state in ["normal", "hover"]:
			b.add_theme_stylebox_override(state, off)
		for state in ["pressed", "hover_pressed"]:
			b.add_theme_stylebox_override(state, on)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		for state in ["icon_normal_color", "icon_pressed_color", "icon_hover_color", "icon_hover_pressed_color"]:
			b.add_theme_color_override(state, INK if color.get_luminance() > 0.35 else CHALK)
		b.toggled.connect(func(pressed: bool) -> void: b.icon = check if pressed else null)
		b.button_pressed = value == current
		flow.add_child(b)
	grow(flow)
	return flow


## Plain buttons side by side: [[text, action], ...].
static func choice_buttons(items: Array) -> HFlowContainer:
	var flow := HFlowContainer.new()
	for item: Array in items:
		flow.add_child(button(item[0], item[1]))
	return flow


## A named setting: words above, control below.
static func setting(name: String, control: Control) -> VBoxContainer:
	if control.size_flags_horizontal == Control.SIZE_FILL:
		grow(control)
	return column([label(name, "Strong"), control] if name != "" else [control], 8)


## Buttons along the bottom of a page, sharing its width. They take a second line if they must.
static func actions(items: Array) -> HFlowContainer:
	var flow := HFlowContainer.new()
	for c: Control in items:
		if c is Label:
			c.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		flow.add_child(grow(c))
	return flow


## A page's name. Long ones take two lines.
static func title(text: String) -> Label:
	var l := label(text, "Title", true)
	l.max_lines_visible = 2
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.add_theme_constant_override("line_spacing", -12)
	return l


## Along the bottom of its parent, only as tall as it needs to be. Without this a strip whose words
## once wrapped onto more lines would stay that tall.
static func pin_bottom(c: Control) -> void:
	c.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	c.grow_vertical = Control.GROW_DIRECTION_BEGIN
	c.minimum_size_changed.connect(func() -> void: c.offset_top = c.offset_bottom)


## Keeps a label on one line if it fits in `width`, and wraps it there if not.
static func wrap_at(l: Label, width: float) -> void:
	var needed := l.get_theme_font("font").get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.get_theme_font_size("font_size")).x
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if needed > width else TextServer.AUTOWRAP_OFF
	l.custom_minimum_size.x = width if needed > width else 0.0


## Is this drawn on the TV (see TvScreen), not on the upright phone?
static func is_wide(c: CanvasItem) -> bool:
	var size := c.get_viewport_rect().size
	return size.x > size.y


static func slider(value: float, from: float, to: float, step: float, changed: Callable) -> HSlider:
	var s := HSlider.new()
	s.min_value = from
	s.max_value = to
	s.step = step
	s.value = value
	s.custom_minimum_size = Vector2(280, TAP)
	s.value_changed.connect(changed)
	return s


static func clear(c: Node) -> void:
	for child in c.get_children():
		c.remove_child(child)
		child.queue_free()


# --- Numbers. `units` is GameSettings.units ---

static func distance(m: float, units: StringName) -> String:
	return "%d %s" % [roundi(m if units == &"metres" else m * 1.09361), "m" if units == &"metres" else "yd"]


## Putts and short heights: feet, or metres with a decimal.
static func short_distance(m: float, units: StringName) -> String:
	return "%.1f m" % m if units == &"metres" else "%d ft" % roundi(m * 3.28084)


static func wind(ms: float, units: StringName) -> String:
	return "%d m/s" % roundi(ms) if units == &"metres" else "%d mph" % roundi(ms * 2.23694)


static func ball_speed(ms: float, units: StringName) -> String:
	return "%d km/h" % roundi(ms * 3.6) if units == &"metres" else "%d mph" % roundi(ms * 2.23694)


static func temperature(c: float, units: StringName) -> String:
	return "%d°C" % roundi(c) if units == &"metres" else "%d°F" % roundi(c * 1.8 + 32.0)


## What the sky is doing: [words, icon].
static func sky(w: WeatherState) -> Array:
	var night := w.sun_elevation_deg < 0.0
	if w.thunder:
		return ["Thunderstorm", "sky_thunder"]
	if w.snow:
		return ["Light snow" if w.rain_mm_h < 1.0 else "Snow", "sky_snow"]
	if w.rain_mm_h >= Conditions.RAIN_SEEN:
		return ["Light rain" if w.rain_mm_h < 2.5 else "Rain" if w.rain_mm_h < 7.6 else "Heavy rain", "sky_rain"]
	if w.fog >= 0.15:
		return ["Fog" if w.fog >= 0.4 else "Mist", "sky_fog"]
	if w.cloud >= 0.6:
		return ["Overcast" if w.cloud >= 0.85 else "Mostly cloudy", "sky_cloudy"]
	if w.cloud >= 0.25:
		return ["Partly cloudy", "sky_partly_night" if night else "sky_partly"]
	return ["Clear", "sky_night"] if night else ["Sunny", "sky_clear"]


## How the turf plays, as the ball feels it.
static func ground(w: WeatherState) -> String:
	if w.snow:
		return "Snow-covered"
	var firm := BallPhysics.turf_firmness(w)
	return "Soaked" if firm < 0.25 else "Soft" if firm < 0.45 else "Medium" if firm < 0.65 else "Firm" if firm < 0.8 else "Baked"


static func compass(deg: float) -> String:
	return ["north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west"][posmod(roundi(deg / 45.0), 8)]


static func to_par(n: int) -> String:
	return "E" if n == 0 else "%+d" % n


static func par_color(n: int) -> Color:
	return UNDER if n < 0 else CHALK


static func plural(n: int, one: String) -> String:
	return "%d %s%s" % [n, one, "" if n == 1 else "s"]
