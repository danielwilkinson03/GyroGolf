class_name ReplaySheet
extends UiScreen
## Shows a shot again on this phone, from other angles or slowly, and saves it as a video.
## STUB: group 4.

var _shot: StringName                  ## last, or best (of this hole)


func _init(shot: StringName) -> void:
	super()
	_shot = shot


func build() -> void:
	backing()
	page("Replay", Kit.gap())
