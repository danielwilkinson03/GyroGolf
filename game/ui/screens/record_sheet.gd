class_name RecordSheet
extends UiScreen
## Saves raw motion so a swing the game got wrong can be studied and fixed.

const KINDS := { "full": "Full swings", "half": "Half swings", "chip": "Chips", "putt": "Putts", "waggle": "Only waggles" }

var _kind := "full"
var _count := 3
var _recording := false
var _content := MarginContainer.new()


func build() -> void:
	backing()
	page("Record swings", _content)
	_show()


func back() -> void:
	if _recording:
		_stop()
	else:
		super()


func closed() -> void:
	if _recording:
		_recording = false
		send(&"stop_recording", { label = _label() })


func _show() -> void:
	Kit.clear(_content)
	if _recording:
		_content.add_child(Kit.column([
			Kit.label("Recording", "Title"),
			Kit.label("Stand still for a second before each one. Stop when you've done them all.", "Body", true),
			Kit.gap(), Kit.row([Kit.button("Stop and share", _stop, "Primary")])]))
		return
	_content.add_child(Kit.column([
		Kit.label("If the game misses or misreads your swings, record a few and share the file.", "Body", true),
		Kit.setting("What", Kit.choice(KINDS, _kind, func(v: String) -> void: _kind = v)),
		Kit.setting("How many", Kit.choice({ 1: "1", 3: "3", 5: "5", 10: "10" }, _count, func(v: int) -> void: _count = v)),
		Kit.gap(), Kit.row([Kit.button("Start recording", _start, "Primary")])]))


func _start() -> void:
	_recording = true
	send(&"start_recording")
	_show()


func _stop() -> void:
	closed()
	_show()


## The file name format the swing tests read: kind and how many swings must register.
func _label() -> String:
	return "%s-%d" % [_kind, 0 if _kind == "waggle" else _count]
