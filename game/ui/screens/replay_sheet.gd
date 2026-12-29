class_name ReplaySheet
extends UiScreen
## Shows a shot again on this phone, from other angles or slowly, and saves it as a video.

## The best shot of a hole plays by itself and then makes way for the scorecard.
var _by_itself := false
var _shot: StringName                  ## last, or best (of this hole)
var _angle := ReplayDirector.HIGHLIGHT
var _slow := false
var _saving := false

var _title := Kit.label("", "Heading")
var _caption: ReplayCaption
var _caption_place := Control.new()
var _top: Control
var _controls: Control
var _views := MarginContainer.new()
var _again: Button
var _save: Button
var _share: Button
var _progress := ProgressBar.new()
var _saving_box: Control


func _init(shot: StringName, by_itself := false) -> void:
	super()
	_shot = shot
	_by_itself = by_itself
	to_watch = by_itself


func build() -> void:
	_title.text = "Shot of the hole" if _shot == &"best" else "Replay"
	var close := Kit.button("Continue" if _by_itself else "", back, "Hud", "" if _by_itself else "close")
	close.name = "Close"
	_top = Kit.row([Kit.panel(_title), Kit.gap(), close])
	_again = Kit.button("", _play, "Hud", "replay")
	_again.name = "Watch again"
	_save = Kit.button("Save video", _save_video, "Primary")
	_share = Kit.button("Share video", func() -> void: send(&"share_video"), "Primary")
	_share.visible = false
	_caption_place.mouse_filter = MOUSE_FILTER_IGNORE
	# The picture is the point, so the controls stay low at the bottom, and a replay that
	# plays by itself has none: the scorecard's "Best shot" opens them.
	var slow := Kit.button("Slow", func() -> void: pass, "Choice")
	slow.toggle_mode = true
	slow.toggled.connect(func(on: bool) -> void:
		_slow = on
		_play())
	_controls = Kit.column([_views, Kit.row([slow, _again, Kit.grow(_save), Kit.grow(_share)], 16)], 16)
	_controls.visible = not _by_itself
	body.add_child(Kit.column([_top, Kit.fill(_caption_place), _controls]))
	_saving_box = _build_saving()
	body.add_child(_saving_box)
	_play()


func _build_saving() -> Control:
	_progress.custom_minimum_size = Vector2(620, 16)
	_progress.show_percentage = false
	_progress.max_value = 1.0
	var box := Kit.panel(Kit.column([Kit.label("Saving the video", "Heading"), _progress, Kit.button("Cancel", func() -> void: send(&"cancel_video"))], 20), "Sheet")
	box.size_flags_horizontal = SIZE_SHRINK_CENTER
	box.size_flags_vertical = SIZE_SHRINK_CENTER
	box.visible = false
	return box


func _show_controls(angles: Array) -> void:
	Kit.clear(_views)
	var options := {}
	for id: StringName in angles:
		options[id] = ReplayDirector.NAMES[id]
	_views.add_child(Kit.choice(options, _angle, func(id: StringName) -> void:
		_angle = id
		_play()))


func _args() -> Dictionary:
	return { shot = _shot, angle = _angle, slow = _slow, units = ui.settings.units }


func _play() -> void:
	_share.visible = false
	_save.visible = true
	send(&"replay", _args())


func _save_video() -> void:
	_saving = true
	_progress.value = 0.0
	_show_saving(true)
	send(&"save_video", _args())


func _show_saving(on: bool) -> void:
	_saving_box.visible = on
	_controls.visible = not on
	_caption_place.visible = not on
	_top.visible = not on


func handle_event(name: StringName, data: Dictionary) -> void:
	match name:
		&"replay":
			_on_replay(data)
		&"video" when _saving and data.done:
			_saving = false
			_show_saving(false)
			if data.ok:
				_share.visible = true
				_save.visible = false
				ui.notice("Saved to your gallery, in Movies / GyroGolf")
			else:
				ui.notice(data.error)
		&"video" when _saving:
			_progress.value = data.fraction


func _on_replay(data: Dictionary) -> void:
	if data.playing:
		if _caption:
			_caption.queue_free()
		_caption = ReplayCaption.new(data.caption, false)
		_caption_place.add_child(_caption)
		var t := _caption.create_tween()
		t.tween_interval(data.rests_at)
		t.tween_method(_caption.show_result, 0.0, 1.0, 0.3)
		_show_controls(data.angles)
	elif data.interrupted:
		ui.close.call_deferred(self)
	elif _by_itself:
		ui.close(self)


func closed() -> void:
	send(&"stop_replay")


func back() -> void:
	if _saving:
		send(&"cancel_video")
	else:
		super()
