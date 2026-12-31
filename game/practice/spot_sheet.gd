class_name SpotSheet
extends UiScreen
## Chooses the next practice shot. Leaves the course showing, so the ball moves as you choose.

const FEET := 0.3048
## Lengths people know in their own units, in metres.
const PUTTS := { &"yards": [3, 6, 10, 15, 20, 30, 40], &"metres": [1, 2, 3, 5, 7, 10, 12] }
const CHIPS := { &"yards": [16, 20, 30, 40, 60], &"metres": [15, 20, 30, 40, 55] }
const SAND := { &"yards": [20, 25, 30], &"metres": [18, 23, 28] }

## Kept until the player leaves the practice ground.
static var _target := 2
static var _kind := &"putt"
static var _putt := 2                  ## places in the lists above
static var _chip := 1
static var _slope := &"flat"
static var _way := &"uphill"
static var _lie := &"fairway"

var _changed: Callable
var _options := Kit.column([], 12)
var _scroll: ScrollContainer
var _kinds := Kit.row()               ## beside the Done button, so that the sheet stays low


## Back to what PracticeRules starts with.
static func reset() -> void:
	_target = 2
	_kind = &"putt"
	_putt = 2
	_chip = 1
	_slope = &"flat"
	_way = &"uphill"
	_lie = &"fairway"


func _init(changed: Callable) -> void:
	super()
	_changed = changed
	covers = false


func build() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	_scroll = Kit.scroll(_options)
	var col := Kit.column([Kit.row([_kinds, Kit.button("Done", back)]), _scroll], 12)
	_options.minimum_size_changed.connect(_fit)
	get_viewport().size_changed.connect(_fit)
	var box := Kit.panel(col, "Sheet")
	body.add_child(box)
	box.size_flags_vertical = SIZE_SHRINK_END
	_show()


## Low enough to leave the ball in sight above it.
func _fit() -> void:
	_scroll.custom_minimum_size.y = minf(_options.get_combined_minimum_size().y, get_viewport_rect().size.y * 0.4 - 190.0)


func handle_event(name: StringName, data: Dictionary) -> void:
	# The controls beside this stay live, so a swing can start while it is open.
	if name == &"shot" or (name == &"swing_state" and StringName(data.state) != &"idle"):
		ui.close(self)


func _show() -> void:
	Kit.clear(_options)
	Kit.clear(_kinds)
	Kit.grow(_kinds)
	var units := ui.settings.units
	if ui.config.mode == &"range":
		_kinds.add_child(Kit.label("Next shot", "Heading"))
		var targets := {}
		for i in PracticeGround.RANGE_TARGETS.size():
			targets[i] = Kit.distance(PracticeGround.RANGE_TARGETS[i].x, units)
		_add("Target", targets, _target, func(v: int) -> void: _target = v)
		return
	_kinds.add_child(_choice({ &"putt": "Putt", &"chip": "Chip" }, _kind, func(v: StringName) -> void: _kind = v))
	if _kind == &"putt":
		_add("Length", _lengths(PUTTS[units], "m" if units == &"metres" else "ft"), _putt, func(v: int) -> void: _putt = v)
		_add("Green", { &"flat": "Flat", &"gentle": "Gentle slope", &"steep": "Steep slope" }, _slope, func(v: StringName) -> void: _slope = v)
		if _slope != &"flat":
			_add("Putt goes", { &"uphill": "Uphill", &"downhill": "Downhill", &"left": "Breaks left", &"right": "Breaks right" }, _way, func(v: StringName) -> void: _way = v)
	else:
		_add("From", { &"fairway": "Fairway", &"rough": "Rough", &"sand": "Sand" }, _lie, func(v: StringName) -> void:
			_lie = v
			_chip = mini(_chip, _chips().size() - 1))
		_add("Length", _lengths(_chips(), "m" if units == &"metres" else "yd"), _chip, func(v: int) -> void: _chip = v)


func _chips() -> Array:
	return (SAND if _lie == &"sand" else CHIPS)[ui.settings.units]


func _lengths(list: Array, unit: String) -> Dictionary:
	var out := {}
	for i in list.size():
		out[i] = "%d %s" % [list[i], unit]
	return out


func _add(name: String, options: Dictionary, current: Variant, set_value: Callable) -> void:
	_options.add_child(Kit.setting(name, _choice(options, current, set_value)))


func _choice(options: Dictionary, current: Variant, set_value: Callable) -> Control:
	return Kit.choice(options, current, func(v: Variant) -> void:
		set_value.call(v)
		_changed.call()
		send(&"practice_spot", spot(ui.config.mode, ui.settings.units))
		_show.call_deferred())


## The choices as PracticeRules.set_spot() wants them.
static func spot(mode: StringName, units: StringName) -> Dictionary:
	if mode == &"range":
		return { kind = &"range", target = _target }
	var metric := units == &"metres"
	if _kind == &"putt":
		return { kind = &"putt", distance_m = PUTTS[units][_putt] * (1.0 if metric else FEET), slope = _slope, way = _way }
	return { kind = &"chip", distance_m = (SAND if _lie == &"sand" else CHIPS)[units][_chip] * (1.0 if metric else PracticeGround.YARD), lie = _lie }
