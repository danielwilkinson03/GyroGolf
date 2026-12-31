class_name TvHud
extends CanvasLayer
## The words over the course on the TV while the phone is the remote. There is nothing to press here:
## it only follows the same events as the phone's own screens. What those already keep, such as the
## players and the weather, it reads from `ui`.

enum Show { TITLE, LOADING, INTRO, AIM, SWING, FLIGHT, CARD, REPLAY }

const EDGE := 48.0
## The events that say where a round stands: enough to join in halfway.
const KEPT: Array[StringName] = [&"menu", &"loading", &"hole", &"turn", &"scorecard", &"round_over"]

var ui: GameUi
var show_now := Show.TITLE
var practice := false                  ## is the swing being made a practice swing?

var _awake := false
var _story: Array = []                 ## [name, data] of the kept events since the last menu
var _turn: TurnInfo
var _before_replay := Show.AIM
var _ghosts := 0                       ## goes up with every ball, so an old practice ball ends nothing
var _ghost := false                    ## the ball in the air is a practice ball

var _root := Control.new()
var _back := Backdrop.new()
var _title: Control
var _loading: Control
var _loading_text := Kit.label("", "Heading")
var _bar := ProgressBar.new()
var _intro := HoleIntro.new()
var _aim := Control.new()
var _hole: HoleData
var _hole_line := Kit.label("", "Strong")
var _player_line := Kit.label("", "Small")
var _stripe := ColorRect.new()
var _conditions := ConditionsBar.new()
var _map := HoleMap.new()
var _distance := Kit.label("", "Figure")
var _lie := Kit.label("", "Strong")
var _slope := Kit.label("", "Small")
var _club := Kit.label("", "Heading")
var _carry := Kit.label("", "Small")
var _swing := SwingPanel.new()
var _readout := ShotReadout.new()
var _banner := Pennant.new()
var _banner_text := Kit.label("", "Title")
var _card := Control.new()
var _replay := Control.new()
var _panel: PracticePanel              ## of a practice mode or contest, null in a round


func _init(p_ui: GameUi) -> void:
	ui = p_ui
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.theme = Kit.theme()
	add_child(_root)
	_root.add_child(_back)
	_build_title()
	_build_loading()
	_build_aim()
	_swing.watch_only()
	_intro.watch_only()
	for c: Control in [_intro, _aim, _swing, _readout, _card, _replay]:
		_place(c)
	_banner_text.add_theme_color_override("font_color", Kit.INK)
	_banner.add_child(_banner_text)
	var holder := Control.new()
	holder.add_child(_banner)
	_place(holder)
	_banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_show(Show.TITLE)


## A TV has come: tells the round so far, then follows it.
func wake() -> void:
	_awake = true
	_show(Show.TITLE)
	for event: Array in _story:
		_follow(event[0], event[1])


func rest() -> void:
	_awake = false


## Nothing of the course can be seen, so it need not be drawn.
func hides_course() -> bool:
	return show_now in [Show.TITLE, Show.LOADING]


## After GameUi, which keeps what this reads.
func handle_event(name: StringName, data: Dictionary) -> void:
	if name in KEPT:
		if name in [&"menu", &"loading", &"hole"]:
			_story.clear()
		_story = _story.filter(func(event: Array) -> bool: return event[0] != name)
		_story.append([name, data])
	if _awake:
		_follow(name, data)


func set_meter(progress: Dictionary) -> void:
	_swing.set_meter(progress)


func _follow(name: StringName, data: Dictionary) -> void:
	if _panel and name != &"hole":
		_panel.handle_event(name, data)
	match name:
		&"menu":
			_show(Show.TITLE)
		&"loading":
			_loading_text.text = data.text
			_bar.value = data.fraction
			_show(Show.LOADING)
		&"hole":
			_start_hole(HoleData.new().from_dict(data.hole), data.index, data.count)
		&"turn":
			_on_turn(TurnInfo.new().from_dict(data))
		&"swing_state":
			_on_swing_state(StringName(str(data.state)), data)
		&"practice", &"shot":
			_show(Show.FLIGHT)
			_ghosts += 1
			_ghost = name == &"practice"
			if _ghost:
				_root.get_tree().create_timer(ShotResult.new().from_dict(data.shot).duration() + 0.6).timeout.connect(_end_ghost.bind(_ghosts))
			_readout.show_swing(data, ui.settings.units, name == &"practice")
		&"outcome":
			_show(Show.FLIGHT)
			_banner_text.text = data.message
			Kit.wrap_at(_banner_text, 1200.0)
			_banner.visible = data.message != ""
			_readout.show_result()
		&"scorecard", &"round_over":
			_show_card(data, name == &"round_over")
		&"replay":
			_on_replay(data)


func _start_hole(hole: HoleData, index: int, count: int) -> void:
	_turn = null
	_hole = hole
	if _panel:
		_panel.queue_free()
		_panel = null
	if ui.config.mode != Practice.ROUND:
		_panel = PracticePanel.new(ui, true)
		_place(_panel)
	_map.set_hole(ui.course, hole, ui.players)
	_intro.show_hole(ui, hole, index, count)
	_show(Show.INTRO)


func _on_turn(t: TurnInfo) -> void:
	var new_shot := not _turn or _turn.player_id != t.player_id or _turn.stroke != t.stroke or show_now in [Show.INTRO, Show.FLIGHT, Show.CARD]
	_turn = t
	var p: PlayerInfo = ui.players.get(t.player_id)
	var units := ui.settings.units
	var practising := ui.config.mode in Practice.GROUNDS
	_hole_line.text = PracticeMenu.MODES[ui.config.mode] if practising else PlayScreen.hole_text(ui, t, _hole)
	_player_line.text = t.player_name if practising else "%s, stroke %d" % [t.player_name, t.stroke]
	# A long name must leave room for the weather beside it.
	_player_line.custom_minimum_size.x = minf(Kit.TEXT.get_string_size(_player_line.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 32).x + 1.0, 420.0)
	_stripe.color = p.color if p else Color.WHITE
	_conditions.show_weather(ui, t.setup.aim_deg)
	_distance.text = PlayScreen.distance_text(t, units)
	_lie.text = Surface.NAMES[t.lie]
	_slope.text = PlayScreen.slope_text(t, units)
	_club.text = t.club_name + ("" if PlayScreen.plain(t.setup) else ", shaped")
	_carry.text = PlayScreen.carry_text(t, units)
	_carry.visible = not t.preview.is_empty()
	_map.set_turn(t)
	if show_now == Show.REPLAY:
		_before_replay = Show.AIM
	elif new_shot:
		_readout.fade()
		_show(Show.AIM)


func _end_ghost(which: int) -> void:
	if which == _ghosts and show_now == Show.FLIGHT:
		_show(Show.AIM)


func _on_swing_state(state: StringName, data: Dictionary) -> void:
	if not _turn or data.player_id != _turn.player_id or not (show_now in [Show.AIM, Show.SWING] or (show_now == Show.FLIGHT and _ghost)):
		return
	# Someone else's swing has no meter here, only the golfer.
	if state == &"idle" or not ui.is_local(data.player_id):
		_show(Show.AIM)
	else:
		_show(Show.SWING)
		_swing.set_state(state, _turn, practice, data.get("text", ""))


func _on_replay(data: Dictionary) -> void:
	if data.playing:
		if show_now != Show.REPLAY:
			_before_replay = show_now
		_show(Show.REPLAY)
		Kit.clear(_replay)
		var caption := ReplayCaption.new(data.caption, false)
		_replay.add_child(caption)
		var t := caption.create_tween()
		t.tween_interval(data.rests_at)
		t.tween_method(caption.show_result, 0.0, 1.0, 0.3)
	elif data.interrupted and show_now == Show.REPLAY:
		_show(_before_replay)


func _show_card(card: Dictionary, over: bool) -> void:
	Kit.clear(_card)
	var contest: bool = ui.config.mode in Practice.CONTESTS
	var under := "%s, %s%s" % [ui.course_name, ScorecardSheet.format_name(StringName(card.format)), "" if card.summary == "" or over else ". " + card.summary]
	var table := _marks(card) if contest else ScorecardSheet.table(card)
	var words := Kit.column([Kit.label(ScorecardSheet.result(card) if over else "Scorecard", "Title"), Kit.label(ui.course_name if contest else under, "Small"), table], 24)
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	_card.add_child(words)
	# Teams with everyone's own scores can need more room than there is.
	var needed := words.get_combined_minimum_size()
	var fits := minf(1.0, minf(_card.size.x / needed.x, _card.size.y / needed.y))
	words.scale = Vector2(fits, fits)
	words.size = _card.size / fits
	if show_now == Show.REPLAY:
		_before_replay = Show.CARD
	else:
		_show(Show.CARD)


func _marks(card: Dictionary) -> Control:
	var rows := Kit.column([], 12)
	for row: Dictionary in card.rows:
		var p := PlayerInfo.new()
		p.name = row.name
		p.color = row.color
		rows.add_child(PlayerRow.new(p, "", [Kit.label(PracticePanel.mark_text(ui.config.mode, row.get("best_m", ContestRules.NO_MARK), ui.settings.units), "Stat")]))
	return rows


func _show(what: Show) -> void:
	show_now = what
	_back.visible = hides_course() or what == Show.CARD
	_back.modulate = Color(0.35, 0.35, 0.35) if what == Show.CARD else Color.WHITE
	_title.visible = what == Show.TITLE
	_loading.visible = what == Show.LOADING
	_intro.visible = what == Show.INTRO
	_aim.visible = what == Show.AIM
	_swing.visible = what == Show.SWING
	_card.visible = what == Show.CARD
	_replay.visible = what == Show.REPLAY
	_banner.visible = false
	if what not in [Show.AIM, Show.FLIGHT]:
		_readout.visible = false
	if _panel:
		_panel.visible = what in [Show.AIM, Show.FLIGHT]
		_panel.show_status(what == Show.AIM)


# --- Layout ---

## Televisions can cut off the very edge of a picture.
func _place(c: Control) -> void:
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, int(EDGE))
	_root.add_child(c)


func _logo() -> Control:
	var logo := Kit.label("GyroGolf", "Title")
	logo.add_theme_color_override("font_color", Kit.INK)
	var plate := Pennant.with(logo)
	plate.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	return plate


func _build_title() -> void:
	_title = Kit.column([Kit.gap(), _logo(), Kit.label("Your phone is the remote. Choose a round there.", "Heading")], 32)
	_place(_title)


func _build_loading() -> void:
	_bar.max_value = 1.0
	_bar.step = 0.001
	_bar.custom_minimum_size = Vector2(0, 14)
	_bar.show_percentage = false
	_loading = Kit.column([Kit.gap(), _loading_text, _bar], 28)
	_place(_loading)


func _build_aim() -> void:
	_stripe.custom_minimum_size.x = 12
	_player_line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var where := Kit.panel(Kit.row([_stripe, Kit.column([_hole_line, _player_line], 0)], 20))
	for c: Control in [where, _conditions]:
		c.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_conditions.focus_mode = Control.FOCUS_NONE
	# Side by side: under each other they would cover the golfer.
	_corner(Kit.row([where, _conditions], 16), Control.PRESET_TOP_LEFT)

	_map.custom_minimum_size = Vector2(300, 380)
	_corner(_map, Control.PRESET_TOP_RIGHT)

	_distance.add_theme_color_override("font_color", Kit.INK)
	var plate := Pennant.with(_distance)
	plate.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var lie := Kit.panel(Kit.row([_lie, _slope], 20))
	lie.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_corner(Kit.column([lie, plate], 0), Control.PRESET_BOTTOM_LEFT)

	for l: Label in [_club, _carry]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_corner(Kit.panel(Kit.column([_club, _carry], 0)), Control.PRESET_BOTTOM_RIGHT)


func _corner(c: Control, corner: Control.LayoutPreset) -> void:
	_aim.add_child(c)
	c.set_anchors_and_offsets_preset(corner)
	c.grow_horizontal = Control.GROW_DIRECTION_BEGIN if corner in [Control.PRESET_TOP_RIGHT, Control.PRESET_BOTTOM_RIGHT] else Control.GROW_DIRECTION_END
	c.grow_vertical = Control.GROW_DIRECTION_BEGIN if corner in [Control.PRESET_BOTTOM_LEFT, Control.PRESET_BOTTOM_RIGHT] else Control.GROW_DIRECTION_END
