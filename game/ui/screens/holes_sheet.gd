class_name HolesSheet
extends UiScreen
## Pick any holes to play. They are played in the order of their numbers.

var _numbers: PackedInt32Array
var _picked := {}                      ## hole number -> true
var _done: Callable
var _button: Button


## numbers: the holes there are. picked: some of them, empty = all. done(PackedInt32Array) runs when the sheet closes.
func _init(numbers: PackedInt32Array, picked: PackedInt32Array, done: Callable) -> void:
	super()
	_numbers = numbers
	_done = done
	for n in picked:
		if n in numbers:
			_picked[n] = true


func build() -> void:
	backing()
	var grid := GridContainer.new()
	grid.columns = 6
	for n in _numbers:
		var b := Kit.button(str(n), func() -> void: pass, "Choice")
		b.name = "Hole%d" % n
		b.toggle_mode = true
		b.button_pressed = _picked.has(n)
		b.toggled.connect(func(on: bool) -> void:
			if on:
				_picked[n] = true
			else:
				_picked.erase(n)
			_update())
		grid.add_child(Kit.grow(b))
	_button = Kit.button("", back, "Primary")
	page("Choose holes", Kit.scroll(Kit.column([Kit.label("Tap the holes you want to play.", "Body", true), grid])), [_button])
	_update()


func _update() -> void:
	_button.text = "Play all" if _picked.is_empty() or _picked.size() == _numbers.size() else "Play %s" % Kit.plural(_picked.size(), "hole")


func back() -> void:
	var holes := PackedInt32Array(_picked.keys())
	holes.sort()
	if holes.size() == _numbers.size():
		holes.clear()
	super()
	_done.call(holes)
