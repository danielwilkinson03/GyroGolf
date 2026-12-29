class_name HolesSheet
extends UiScreen
## Pick any holes to play. They are played in the order of their numbers.

var _count: int
var _picked := {}                      ## hole number -> true
var _done: Callable
var _button: Button


## picked: hole numbers, empty = all. done(PackedInt32Array) runs when the sheet closes.
func _init(count: int, picked: PackedInt32Array, done: Callable) -> void:
	super()
	_count = count
	_done = done
	for n in picked:
		if n <= count:
			_picked[n] = true


func build() -> void:
	backing()
	var grid := GridContainer.new()
	grid.columns = 9
	for n in range(1, _count + 1):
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
	_button.text = "Play all" if _picked.is_empty() or _picked.size() == _count else "Play %s" % Kit.plural(_picked.size(), "hole")


func back() -> void:
	var holes := PackedInt32Array(_picked.keys())
	holes.sort()
	if holes.size() == _count:
		holes.clear()
	super()
	_done.call(holes)
