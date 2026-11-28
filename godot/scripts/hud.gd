## On-screen HUD and controls (landscape, thumb-reachable, readable when the screen is cast to a TV).
## Emits action(name, arg) for the game controller.
class_name Hud
extends CanvasLayer

signal action(name: String, arg: Variant)

var theme_: Theme
var root: Control
var hole_lbl: Label
var info_lbl: Label
var wind_lbl: Label
var wind_arrow: Control
var wind_rel := 0.0
var club_lbl: Label
var prompt_lbl: Label
var banner_lbl: Label
var stats_lbl: RichTextLabel
var controls: Control
var shape_btns := {}
var meter: PowerMeter
var minimap: Minimap
var perf_lbl: Label
var overlay: PanelContainer
var overlay_box: VBoxContainer
var ready_btn: Button
var game_panels: Array[Control] = []
var banner_t := 0.0
var stats_t := 0.0

func _ready() -> void:
	layer = 1
	theme_ = make_theme()
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = theme_
	add_child(root)
	# --- top left: hole card
	var card := panel(Vector2(28, 24), Vector2(430, 0))
	place(card, Vector2(0, 0), Vector2(28, 24))
	var v := VBoxContainer.new(); card.add_child(v)
	hole_lbl = label("", 40, true); v.add_child(hole_lbl)
	info_lbl = label("", 26); v.add_child(info_lbl)
	# --- top right: wind + menu
	var wcard := panel(Vector2(0, 24), Vector2(300, 0))
	place(wcard, Vector2(1, 0), Vector2(-440, 24))
	game_panels.append_array([card, wcard])
	var wh := HBoxContainer.new(); wcard.add_child(wh)
	wind_arrow = Control.new(); wind_arrow.custom_minimum_size = Vector2(64, 64)
	wind_arrow.draw.connect(_draw_wind)
	wh.add_child(wind_arrow)
	wind_lbl = label("", 26); wh.add_child(wind_lbl)
	var menu := button("☰", func(): action.emit("menu", null), Vector2(84, 84))
	root.add_child(menu)
	place(menu, Vector2(1, 0), Vector2(-112, 24))
	# --- right: mini-map
	minimap = Minimap.new()
	minimap.anchor_left = 1; minimap.anchor_right = 1
	minimap.offset_left = -318; minimap.offset_right = -28; minimap.offset_top = 132; minimap.offset_bottom = 552
	minimap.clip_contents = true
	game_panels.append(minimap)
	minimap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(minimap)
	# --- centre: prompt, banner, meter, stats
	prompt_lbl = label("", 46, true); centre(prompt_lbl, 0.30)
	banner_lbl = label("", 40, true); centre(banner_lbl, 0.16)
	meter = PowerMeter.new(); meter.size = Vector2(760, 54)
	meter.custom_minimum_size = Vector2(760, 54)
	place(meter, Vector2(0.5, 1), Vector2(-380, -300)); meter.visible = false
	meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(meter)
	stats_lbl = RichTextLabel.new(); stats_lbl.bbcode_enabled = true; stats_lbl.fit_content = true
	stats_lbl.custom_minimum_size = Vector2(900, 0)
	stats_lbl.add_theme_font_size_override("normal_font_size", 26)
	stats_lbl.add_theme_font_size_override("bold_font_size", 26)
	stats_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sp := StyleBoxFlat.new(); sp.bg_color = Color(0, 0, 0, 0.55); sp.set_corner_radius_all(14); sp.set_content_margin_all(14)
	stats_lbl.add_theme_stylebox_override("normal", sp)
	stats_lbl.visible = false
	root.add_child(stats_lbl)
	place(stats_lbl, Vector2(0.5, 1), Vector2(-450, -330))
	stats_lbl.grow_vertical = Control.GROW_DIRECTION_BEGIN
	# --- bottom controls
	controls = Control.new(); controls.set_anchors_preset(Control.PRESET_FULL_RECT); controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(controls)
	var aim := HBoxContainer.new(); aim.add_theme_constant_override("separation", 10)
	for d in [["«", -5.0], ["‹", -1.0], ["Aim", 0.0], ["›", 1.0], ["»", 5.0]]:
		var dd: float = d[1]
		aim.add_child(button(d[0], func(): action.emit("aimReset" if dd == 0.0 else "aim", dd), Vector2(96 if dd != 0.0 else 120, 96)))
	controls.add_child(aim)
	place(aim, Vector2(0, 1), Vector2(28, -124))
	var clubs := HBoxContainer.new(); clubs.add_theme_constant_override("separation", 10)
	clubs.add_child(button("‹", func(): action.emit("club", -1), Vector2(96, 96)))
	club_lbl = label("", 32, true); club_lbl.custom_minimum_size = Vector2(330, 96); club_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; club_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var cp := PanelContainer.new(); cp.add_child(club_lbl); clubs.add_child(cp)
	clubs.add_child(button("›", func(): action.emit("club", 1), Vector2(96, 96)))
	controls.add_child(clubs)
	place(clubs, Vector2(0.5, 1), Vector2(-270, -124))
	var shape := HBoxContainer.new(); shape.add_theme_constant_override("separation", 10)
	for key in ["curve", "height", "spin"]:
		var k: String = key
		var b := button("", func(): action.emit("shape", k), Vector2(176, 66))
		b.add_theme_font_size_override("font_size", 22)
		shape_btns[k] = b
		shape.add_child(b)
	controls.add_child(shape)
	place(shape, Vector2(0.5, 1), Vector2(-270, -204))
	var act := VBoxContainer.new(); act.add_theme_constant_override("separation", 12)
	act.add_child(button("Practice", func(): action.emit("practice", null), Vector2(300, 72)))
	ready_btn = button("READY", func(): action.emit("ready", null), Vector2(300, 120))
	ready_btn.add_theme_font_size_override("font_size", 44)
	var rs := StyleBoxFlat.new(); rs.bg_color = Color(0.95, 0.78, 0.2); rs.set_corner_radius_all(22)
	ready_btn.add_theme_stylebox_override("normal", rs); ready_btn.add_theme_color_override("font_color", Color(0.1, 0.12, 0.05))
	act.add_child(ready_btn)
	controls.add_child(act)
	place(act, Vector2(1, 1), Vector2(-328, -228))
	# --- perf
	perf_lbl = label("", 18)
	root.add_child(perf_lbl)
	place(perf_lbl, Vector2(0, 1), Vector2(30, -32))
	# --- overlay (menus, scorecard, calibration)
	overlay = PanelContainer.new()
	overlay.custom_minimum_size = Vector2(1100, 0)
	var ob := StyleBoxFlat.new(); ob.bg_color = Color(0.03, 0.12, 0.06, 0.92); ob.set_corner_radius_all(26); ob.set_content_margin_all(34)
	overlay.add_theme_stylebox_override("panel", ob)
	overlay_box = VBoxContainer.new(); overlay_box.add_theme_constant_override("separation", 16)
	overlay.add_child(overlay_box)
	overlay.visible = false
	root.add_child(overlay)
	# Centred whatever its size: anchored to the middle and growing both ways. (Build 11 set
	# position = -size/2, which is relative to the parent's corner: the menu sat off-screen.)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	overlay.grow_horizontal = Control.GROW_DIRECTION_BOTH
	overlay.grow_vertical = Control.GROW_DIRECTION_BOTH
	show_controls(false)

func _process(dt: float) -> void:
	if banner_t > 0.0:
		banner_t -= dt
		if banner_t <= 0.0: banner_lbl.text = ""
	if stats_t > 0.0:
		stats_t -= dt
		if stats_t <= 0.0: stats_lbl.visible = false

# ---------------- building blocks ----------------
func make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 28
	var n := StyleBoxFlat.new(); n.bg_color = Color(0.06, 0.16, 0.09, 0.82); n.set_corner_radius_all(18); n.set_content_margin_all(12)
	n.border_color = Color(1, 1, 1, 0.12); n.set_border_width_all(2)
	var h := n.duplicate(); h.bg_color = Color(0.12, 0.3, 0.16, 0.9)
	var p := n.duplicate(); p.bg_color = Color(0.2, 0.45, 0.24, 0.95)
	t.set_stylebox("normal", "Button", n); t.set_stylebox("hover", "Button", h); t.set_stylebox("pressed", "Button", p); t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_color", "Button", Color.WHITE)
	var pan := StyleBoxFlat.new(); pan.bg_color = Color(0.02, 0.1, 0.05, 0.72); pan.set_corner_radius_all(18); pan.set_content_margin_all(18)
	t.set_stylebox("panel", "PanelContainer", pan)
	t.set_color("font_outline_color", "Label", Color(0, 0, 0, 0.7))
	t.set_constant("outline_size", "Label", 4)
	return t

func panel(pos: Vector2, min_size: Vector2) -> PanelContainer:
	var p := PanelContainer.new(); p.position = pos; p.custom_minimum_size = min_size
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(p)
	return p

## Pin a control to an anchor point of the screen (0..1 each way) at a fixed offset from it. The
## control is as big as its minimum size and grows right/down, independent of when layout happens.
func place(c: Control, anchor: Vector2, offset: Vector2) -> void:
	c.anchor_left = anchor.x; c.anchor_right = anchor.x
	c.anchor_top = anchor.y; c.anchor_bottom = anchor.y
	c.offset_left = offset.x; c.offset_right = offset.x
	c.offset_top = offset.y; c.offset_bottom = offset.y
	c.grow_horizontal = Control.GROW_DIRECTION_END
	c.grow_vertical = Control.GROW_DIRECTION_END

## Smoke test: is this control entirely on screen? Returns its rect in screen pixels too.
func on_screen(c: Control) -> Dictionary:
	var r := c.get_global_rect()
	var xf := c.get_viewport().get_screen_transform() # canvas -> window pixels (includes the stretch)
	var a: Vector2 = xf * r.position
	var b: Vector2 = xf * r.end
	var vs: Vector2 = Vector2(DisplayServer.window_get_size())
	return {"ok": a.x >= -1 and a.y >= -1 and b.x <= vs.x + 1 and b.y <= vs.y + 1, "x": a.x, "y": a.y, "w": b.x - a.x, "h": b.y - a.y, "screenW": vs.x, "screenH": vs.y}

func label(text: String, size: int, bold := false) -> Label:
	var l := Label.new(); l.text = text
	l.add_theme_font_size_override("font_size", size)
	if bold: l.add_theme_constant_override("outline_size", 8)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

func centre(l: Label, y: float) -> void:
	l.anchor_left = 0; l.anchor_right = 1; l.anchor_top = y; l.anchor_bottom = y
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(l)

func button(text: String, cb: Callable, min_size := Vector2(200, 80)) -> Button:
	var b := Button.new(); b.text = text; b.custom_minimum_size = min_size
	b.pressed.connect(cb)
	return b

func _draw_wind() -> void:
	var c := wind_arrow.size / 2
	var a := deg_to_rad(wind_rel)
	var d := Vector2(sin(a), -cos(a)) # up = blowing away from the camera (helping)
	var pts := PackedVector2Array([c + d * 26, c - d * 18 + d.orthogonal() * 14, c - d * 8, c - d * 18 - d.orthogonal() * 14])
	draw_colored_polygon_safe(pts)

func draw_colored_polygon_safe(pts: PackedVector2Array) -> void:
	wind_arrow.draw_colored_polygon(pts, Color(1.0, 0.85, 0.3))

# ---------------- updates from the game ----------------
## Hole card, wind and mini-map only make sense during a round.
func show_game_panels(on: bool) -> void:
	for c in game_panels: c.visible = on

func show_controls(on: bool) -> void:
	controls.visible = on

func set_turn(e: Dictionary, units: String) -> void:
	hole_lbl.text = "HOLE %d   Par %d" % [int(e.hole), int(e.par)]
	var lie := lie_name(e.lie)
	info_lbl.text = "%s · %s to pin · Shot %d\n%s %s" % [lie, dist(e.dist, units), int(e.stroke), "Uphill" if e.elev > 1.0 else ("Downhill" if e.elev < -1.0 else "Level"), ("%+d ft" % roundi(e.elev * 3.281)) if units == "yd" else ("%+.1f m" % e.elev)]
	var hint := ""
	if e.get("powerHint") != null and float(e.powerHint) < 0.97: hint = " · %d%%" % roundi(float(e.powerHint) * 100)
	club_lbl.text = "%s%s%s" % [e.club, hint, "  ★" if e.clubId == e.suggested else ""]
	var sh: Dictionary = e.shape
	shape_btns.curve.text = ["Draw", "Straight", "Fade"][int(sh.curve) + 1]
	shape_btns.height.text = ["Low", "Normal ht", "High"][int(sh.height) + 1]
	shape_btns.spin.text = ["Less spin", "Normal spin", "More spin"][int(sh.spin) + 1]
	for k in shape_btns: shape_btns[k].visible = not e.putting
	set_wind(e.wind, units)

func set_wind(w: Dictionary, units: String) -> void:
	wind_rel = float(w.rel)
	var sp := float(w.speed)
	wind_lbl.text = ("%d mph" % roundi(sp * 2.237)) if units == "yd" else ("%d km/h" % roundi(sp * 3.6))
	wind_arrow.queue_redraw()

func say(text: String) -> void: prompt_lbl.text = text

func banner(text: String, secs := 3.0) -> void:
	banner_lbl.text = text
	banner_t = secs

func show_stats(bb: String, secs := 4.5) -> void:
	stats_lbl.text = bb
	stats_lbl.visible = true
	stats_t = secs

static func dist(m: float, units: String) -> String:
	return ("%d yd" % roundi(m * 1.0936)) if units == "yd" else ("%d m" % roundi(m))

static func lie_name(l: String) -> String:
	return {"tee": "Tee", "fairway": "Fairway", "rough": "Rough", "deep_rough": "Deep rough", "bunker": "Bunker", "green": "Green", "fringe": "Fringe", "woods": "Trees", "path": "Path", "out": "Out"}.get(l, l)

# ---------------- overlays ----------------
func open_overlay(title: String) -> VBoxContainer:
	for c in overlay_box.get_children(): c.queue_free()
	var t := label(title, 48, true); t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	overlay_box.add_child(t)
	overlay.visible = true
	return overlay_box

func close_overlay() -> void:
	overlay.visible = false

func row(parent: Control) -> HBoxContainer:
	var h := HBoxContainer.new(); h.add_theme_constant_override("separation", 14); h.alignment = BoxContainer.ALIGNMENT_CENTER
	parent.add_child(h)
	return h

## A button that cycles through options; on_change(value) is called with the new value.
func cycler(parent: Control, caption: String, options: Array, labels: Array, value, on_change: Callable) -> Button:
	var i: int = max(0, options.find(value))
	var b := button("%s: %s" % [caption, labels[i]], func(): pass, Vector2(330, 78))
	b.pressed.connect(func():
		i = (i + 1) % options.size()
		b.text = "%s: %s" % [caption, labels[i]]
		on_change.call(options[i]))
	parent.add_child(b)
	return b
