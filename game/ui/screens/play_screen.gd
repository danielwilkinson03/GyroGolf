class_name PlayScreen
extends UiScreen
## Everything over the course during a hole: the introduction, the shot controls, the swing, and
## what the ball did. While a TV shows all that (GameUi.remote), only what there is to press.

const AIM_DEG_PER_UNIT := 0.045        ## dragging across the course turns the aim this much
const PUTT_AIM_DEG_PER_UNIT := 0.012

enum Mode { INTRO, AIM, WAIT, HANDOVER, SWING, FLIGHT }

var mode := Mode.INTRO
var hole: HoleData
var turn: TurnInfo

var _count := 1
var _index := 0
var _units: StringName:
	get:
		return ui.settings.units
var _last_local := ""                  ## who on this phone played last, to know when to pass it on
var _drag := 0.0
var _practice := false

var _drag_area := Control.new()
var _hud := Control.new()
var _intro := HoleIntro.new()
var _swing := SwingPanel.new()
var _readout := ShotReadout.new()
var _banner := Pennant.new()
var _banner_text := Kit.label("", "Title")
var _skip: Button

var _hole_line := Kit.label("", "Strong")
var _player_line := Kit.label("", "Small")
var _player_stripe := ColorRect.new()
var _conditions := ConditionsBar.new()
var _distance := Kit.label("", "Figure")
var _lie := Kit.label("", "Strong")
var _slope := Kit.label("", "Small")
var _club: Button
var _club_row: Control
var _carry := Kit.label("", "Small")
var _shape: Button
var _swing_button: Button
var _practice_button: Button
var _test_button: Button
var _map := HoleMap.new()
var _controls: Array[Control] = []     ## only for the player whose turn it is, on their phone
var _who := Kit.label("", "Heading")
var _who_detail := Kit.label("", "Body")
var _ready_button: Button
## Playing the last shot again: above the distance, or under the words while someone else is up.
var _mulligan: Button
var _mulligan_waiting: Button
var _wait_box: PanelContainer
var _replay_button: Button
var _to_watch: Array[Control] = []     ## left to the TV when there is one
var _pad := AimPad.new()
var _panel: PracticePanel              ## of a practice mode or contest, null in a round


func build() -> void:
	_drag_area.set_anchors_preset(PRESET_FULL_RECT)
	_drag_area.gui_input.connect(_on_drag)
	add_child(_drag_area)
	move_child(_drag_area, 0)
	_pad.mouse_filter = MOUSE_FILTER_IGNORE
	for c: Control in [_pad, _hud, _intro, _swing, _readout]:
		c.mouse_filter = MOUSE_FILTER_IGNORE
		body.add_child(c)
	_intro.skipped.connect(func() -> void: send(&"skip"))
	_swing.cancelled.connect(func() -> void: send(&"disarm"))
	_build_top()
	_build_middle()
	_build_map()
	_build_bottom()
	if ui.config.mode != Practice.ROUND:
		_panel = PracticePanel.new(ui)
		_panel.set_anchors_preset(PRESET_FULL_RECT)
		body.add_child(_panel)
		# The read-out of a swing takes the same place.
		_hud.visibility_changed.connect(_place_panel)
		_readout.visibility_changed.connect(_place_panel)
	_set_mode(Mode.INTRO)


# --- Layout ---

func _build_top() -> void:
	_player_stripe.custom_minimum_size.x = 12
	var where := Kit.panel(Kit.row([_player_stripe, Kit.column([_hole_line, _player_line], 0)], 20))
	_conditions.pressed.connect(func() -> void: ui.open(ConditionsSheet.new()))
	var pause := Kit.button("", back, "Hud", "pause")
	pause.name = "Pause"
	_replay_button = Kit.button("Replay", func() -> void: ui.open(ReplaySheet.new(&"last")), "Hud", "replay")
	_replay_button.name = "Replay"
	_replay_button.size_flags_horizontal = SIZE_SHRINK_BEGIN
	_conditions.size_flags_horizontal = SIZE_SHRINK_BEGIN
	where.size_flags_horizontal = SIZE_SHRINK_BEGIN
	pause.size_flags_vertical = SIZE_SHRINK_BEGIN
	_pin_to(Kit.column([Kit.row([where, Kit.gap(), pause]), _conditions, _replay_button], 16), PRESET_TOP_WIDE)
	_to_watch.append_array([where, _conditions])


func _build_bottom() -> void:
	_distance.add_theme_color_override("font_color", Kit.INK)
	_distance.add_theme_constant_override("line_spacing", 0)
	var plate := Pennant.with(_distance)
	plate.size_flags_horizontal = SIZE_SHRINK_BEGIN
	var lie := Kit.panel(Kit.row([_lie, _slope], 20))
	lie.size_flags_horizontal = SIZE_SHRINK_BEGIN
	_mulligan = _mulligan_button()
	_mulligan.size_flags_horizontal = SIZE_SHRINK_BEGIN

	var longer := Kit.button("", _step_club.bind(-1), "Hud", "left")
	var shorter := Kit.button("", _step_club.bind(1), "Hud", "right")
	longer.name = "LongerClub"
	shorter.name = "ShorterClub"
	_club = Kit.button("", func() -> void: ui.open(ClubSheet.new(turn, _pick_club)), "Hud")
	_club.name = "Club"
	Kit.grow(_club)
	_club.add_theme_font_override("font", Kit.NARROW)
	_club.add_theme_font_size_override("font_size", 56)
	_club_row = Kit.row([longer, _club, shorter], 4)
	_shape = Kit.button("Shape", func() -> void: ui.open(ShapeSheet.new(self)), "Hud")
	_shape.name = "Shape"
	var carry := Kit.panel(_carry)
	carry.size_flags_horizontal = SIZE_SHRINK_CENTER
	var club_line := Kit.row([Kit.grow(_club_row), _shape], 16)
	var clubs := Kit.column([carry, club_line], 12)

	_swing_button = Kit.button("Swing", _arm.bind(false), "Primary")
	_swing_button.name = "Swing"
	_swing_button.custom_minimum_size = Vector2(0, 150)
	_practice_button = Kit.button("Practice swing", _arm.bind(true), "Hud")
	_practice_button.name = "Practice"
	# Without motion sensors (an emulator or a computer) this is the only way to hit the ball.
	_test_button = Kit.button("Test swing", _test_swing, "Hud")
	_test_button.name = "Test swing (no sensor)"
	_pin_to(_test_button, PRESET_TOP_RIGHT)
	_test_button.offset_top = ShotReadout.TOP + _map.custom_minimum_size.y + Kit.GAP
	var strike := Kit.row([Kit.grow(_practice_button, 0.7), Kit.grow(_swing_button)], 16)
	var bottom := Kit.column([_mulligan, Kit.column([lie, plate], 0), _wait_box, clubs, strike], 16)
	_hud.add_child(bottom)
	Kit.pin_bottom(bottom)
	_to_watch.append_array([lie, plate])
	_controls = [clubs, _swing_button, _practice_button, _test_button]


func _build_map() -> void:
	_map.custom_minimum_size = Vector2(290, 330)
	_map.size_flags_horizontal = SIZE_SHRINK_END
	_map.picked.connect(func(_at: Vector2) -> void: ui.open(MapSheet.new(self)))
	_map.name = "Map"
	_pin_to(_map, PRESET_TOP_RIGHT)
	_map.offset_top = ShotReadout.TOP
	_map.offset_bottom = _map.offset_top + _map.custom_minimum_size.y
	_to_watch.append(_map)


func _build_middle() -> void:
	for l: Label in [_who, _who_detail]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ready_button = Kit.button("I'm ready", func() -> void: _set_mode(Mode.AIM), "Primary")
	_mulligan_waiting = _mulligan_button()
	_ready_button.visible = false         # so the box starts at its smaller size
	_wait_box = Kit.panel(Kit.column([_who, _who_detail, _ready_button, _mulligan_waiting], 12), "Sheet")
	_banner_text.add_theme_color_override("font_color", Kit.INK)
	_banner.add_child(_banner_text)
	_banner.set_anchors_and_offsets_preset(PRESET_CENTER_BOTTOM)
	_banner.grow_horizontal = GROW_DIRECTION_BOTH
	_banner.grow_vertical = GROW_DIRECTION_BEGIN
	_banner.offset_top -= PracticePanel.ABOVE_SKIP
	_banner.offset_bottom -= PracticePanel.ABOVE_SKIP
	var holder := Control.new()
	holder.mouse_filter = MOUSE_FILTER_IGNORE
	holder.add_child(_banner)
	body.add_child(holder)
	_skip = Kit.button("Skip", func() -> void: send(&"skip"), "Hud")
	_skip.name = "SkipShot"
	_skip.set_anchors_and_offsets_preset(PRESET_BOTTOM_RIGHT)
	_skip.grow_horizontal = GROW_DIRECTION_BEGIN
	_skip.grow_vertical = GROW_DIRECTION_BEGIN
	holder.add_child(_skip)


func _mulligan_button() -> Button:
	var b := Kit.button("", func() -> void: ui.open(ConfirmSheet.mulligan(self)), "Hud")
	b.name = "Mulligan"
	b.visible = false
	return b


func _pin_to(c: Control, preset: LayoutPreset) -> void:
	_hud.add_child(c)
	c.set_anchors_and_offsets_preset(preset)
	c.grow_horizontal = GROW_DIRECTION_BEGIN


func _set_mode(m: Mode) -> void:
	mode = m
	var remote := ui.remote
	for c in _to_watch:
		c.visible = not remote
	_pad.visible = remote
	_pad.show_mode(m == Mode.AIM)
	_swing.press_only(remote)
	_hud.visible = m in [Mode.AIM, Mode.WAIT, Mode.HANDOVER]
	_intro.visible = m == Mode.INTRO and not remote
	_swing.visible = m == Mode.SWING
	_skip.visible = m == Mode.FLIGHT or (m == Mode.INTRO and remote)
	_wait_box.visible = m in [Mode.WAIT, Mode.HANDOVER]
	_ready_button.visible = m == Mode.HANDOVER
	for c in _controls:
		c.visible = m == Mode.AIM
	# Practice and contests have their own panel there; the pause menu still offers it.
	_replay_button.visible = ui.replays.last and not remote and ui.config.mode in [Practice.ROUND, &"daily"]
	# On the practice ground every swing is one.
	_practice_button.visible = m == Mode.AIM and ui.config.mode not in Practice.GROUNDS
	_show_mulligan()
	_test_button.visible = m == Mode.AIM and not Platform.has_motion
	if m != Mode.FLIGHT:
		_banner.visible = false
	if m in [Mode.INTRO, Mode.SWING]:
		_readout.visible = false


func _place_panel() -> void:
	_panel.show_status(_hud.visible and not _readout.visible)


func _show_mulligan() -> void:
	var again := turn != null and turn.mulligan_for in ui.players and ui.is_local(turn.mulligan_for)
	_mulligan.visible = again and mode == Mode.AIM
	_mulligan_waiting.visible = again and mode in [Mode.WAIT, Mode.HANDOVER]


# --- Events ---

func handle_event(name: StringName, data: Dictionary) -> void:
	if _panel:
		_panel.handle_event(name, data)
	match name:
		&"hole":
			hole = HoleData.new().from_dict(data.hole)
			_index = data.index
			_count = data.count
			turn = null
			_map.set_hole(ui.course, hole, ui.players)
			_intro.show_hole(ui, hole, _index, _count)
			_set_mode(Mode.INTRO)
		&"turn":
			_on_turn(TurnInfo.new().from_dict(data))
		&"swing_state":
			_on_swing_state(data.player_id, StringName(data.state), data.get("text", ""))
		&"practice", &"shot":
			# The practice ball is a ghost; the turn stays where it is.
			if name == &"shot":
				_set_mode(Mode.FLIGHT)
			else:
				_set_mode(Mode.AIM if ui.is_local(data.player_id) else Mode.WAIT)
			if not ui.remote:
				_readout.show_swing(data, _units, name == &"practice")
		&"outcome":
			# A drop or pick-up comes without a shot. The controls wait for the next turn.
			_set_mode(Mode.FLIGHT)
			_skip.visible = false
			_banner_text.text = data.message
			Kit.wrap_at(_banner_text, _drag_area.size.x - GameUi.EDGE * 2.0 - 110.0)
			_banner.visible = data.message != "" and not ui.remote
			if not ui.remote:
				_readout.show_result()
		&"lobby":
			if turn and mode == Mode.WAIT:
				_show_waiting()


func _on_turn(t: TurnInfo) -> void:
	var new_shot := not turn or turn.player_id != t.player_id or turn.stroke != t.stroke or mode in [Mode.FLIGHT, Mode.INTRO]
	turn = t
	_update_hud()
	if not new_shot:
		return
	_readout.fade()
	if not ui.is_local(t.player_id):
		_show_waiting()
		_set_mode(Mode.WAIT)
		return
	var shared := ui.my_id == "" and ui.players.keys().filter(ui.is_local).size() > 1
	if shared and _last_local != t.player_id:
		_who.text = "%s, you're up" % t.player_name
		_who_detail.text = "Pass the phone over."
		_set_mode(Mode.HANDOVER)
	else:
		_set_mode(Mode.AIM)
	_last_local = t.player_id


## After a settings change, or when a TV comes or goes.
func refresh() -> void:
	if turn:
		_update_hud()
	if ui.remote:
		_readout.visible = false
	_set_mode(mode)


func _show_waiting(doing := "") -> void:
	_who.text = turn.player_name
	_who_detail.text = doing if doing != "" else "is lining up the shot"


func _on_swing_state(player_id: String, state: StringName, why: String) -> void:
	if not turn or player_id != turn.player_id or mode == Mode.FLIGHT:
		return
	if ui.is_local(player_id):
		if state == &"idle":
			if mode == Mode.SWING:
				_set_mode(Mode.AIM)
		else:
			_set_mode(Mode.SWING)
			_swing.set_state(state, turn, _practice, why)
	else:
		_show_waiting({ &"address": "is over the ball", &"back": "is swinging", &"down": "is swinging" }.get(state, ""))


func set_meter(progress: Dictionary) -> void:
	_swing.set_meter(progress)


func _update_hud() -> void:
	var p: PlayerInfo = ui.players.get(turn.player_id)
	var practising := ui.config.mode in Practice.GROUNDS
	_hole_line.text = PracticeMenu.MODES[ui.config.mode] if practising else hole_text(ui, turn, hole)
	_player_line.text = turn.player_name if practising else "%s, stroke %d" % [turn.player_name, turn.stroke]
	_player_stripe.color = p.color if p else Color.WHITE
	_conditions.show_weather(ui, turn.setup.aim_deg)
	_distance.text = distance_text(turn, _units)
	_lie.text = Surface.NAMES[turn.lie]
	_slope.text = slope_text(turn, _units)
	_club.text = turn.club_name
	_show_mulligan()
	var again: PlayerInfo = ui.players.get(turn.mulligan_for)
	if again:
		var whose := "Mulligan" if turn.mulligan_for == turn.player_id else "Mulligan for %s" % again.name if ui.my_id == "" else "Take a mulligan"
		for b in [_mulligan, _mulligan_waiting]:
			b.text = whose if turn.mulligans_left > 9 else "%s (%d left)" % [whose, turn.mulligans_left]
	_shape.visible = not turn.putting
	_shape.text = "Shape" if plain(turn.setup) else "Shaped"
	_carry.text = carry_text(turn, _units)
	_carry.get_parent().visible = not turn.preview.is_empty() and not ui.remote
	_map.set_turn(turn)


# --- The same words on the phone and the TV ---

static func distance_text(t: TurnInfo, units: StringName) -> String:
	return Kit.short_distance(t.distance_m, units) if t.putting else Kit.distance(t.distance_m, units)


static func slope_text(t: TurnInfo, units: StringName) -> String:
	if absf(t.elevation_m) < (0.05 if t.putting else 0.5):
		return "Level"
	return "%s %s" % [_height(absf(t.elevation_m), units), "uphill" if t.elevation_m > 0.0 else "downhill"]


static func carry_text(t: TurnInfo, units: StringName) -> String:
	return "Swing %d%% to reach the hole" % roundi(t.target_power * 100.0) if t.putting else "Carries %s with a full swing" % Kit.distance(t.preview_carry_m, units)


static func plain(s: ShotSetup) -> bool:
	return s.curve == 0.0 and s.height == 0.0 and s.spin == 0.0


## Small rises read better in inches than "0 ft".
static func _height(m: float, units: StringName) -> String:
	if units != &"metres" and m < 0.6:
		return "%d in" % roundi(m * 39.3701)
	return Kit.short_distance(m, units)


# --- What the player does ---

func back() -> void:
	if mode == Mode.SWING:
		send(&"disarm")
	else:
		ui.open(PauseSheet.new())


func _on_drag(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT and mode == Mode.AIM:
		_drag += event.relative.x * (PUTT_AIM_DEG_PER_UNIT if turn.putting else AIM_DEG_PER_UNIT)
	elif event is InputEventMouseButton and event.pressed and mode in [Mode.INTRO, Mode.FLIGHT] and ui.leads():
		send(&"skip")


## Aim changes go out once per frame, however many touch events arrived.
func _process(_delta: float) -> void:
	if _drag != 0.0 and mode == Mode.AIM:
		send(&"aim", { delta = _drag })
	_drag = 0.0


func _step_club(step: int) -> void:
	_pick_club(Clubs.next(turn.setup.club_id, step, Clubs.bag(ui.players[turn.player_id])))


func _pick_club(id: StringName) -> void:
	if id != turn.setup.club_id:
		send(&"club", { id = id })


func _arm(practice: bool) -> void:
	_practice = practice
	send(&"arm", { practice = practice, putting = turn.putting })


func _test_swing() -> void:
	var profile := ui.settings.profile
	var s := SwingResult.new()
	s.putt = turn.putting
	s.power = turn.target_power
	s.omega = turn.target_power * (SwingProfile.PUTT_OMEGA if s.putt else profile.full_omega)
	s.tempo = 3.0
	send(&"swing", { swing = s.to_dict(), practice = false })


## The hole's length on the scorecard, from the tee of the player whose turn it is.
static func hole_text(ui: GameUi, t: TurnInfo, h: HoleData) -> String:
	var p: PlayerInfo = ui.players.get(t.player_id)
	var length := "  ·  " + Kit.distance(h.length_from(h.tees[h.tee_for(p.tee_index)]), ui.settings.units) if h and p else ""
	return "Hole %d  ·  Par %d%s" % [t.hole, t.par, length]
