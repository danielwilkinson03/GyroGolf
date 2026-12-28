class_name Backdrop
extends TextureRect
## The picture behind the menus, darker on the side the words are on.


func _init(shade := 1.0) -> void:
	set_anchors_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	var ramp := GradientTexture2D.new()
	ramp.gradient = Gradient.new()
	ramp.gradient.offsets = PackedFloat32Array([0.0, 0.42, 0.75])
	ramp.gradient.colors = PackedColorArray([Color(Kit.INK, 0.94 * shade), Color(Kit.INK, 0.72 * shade), Color(Kit.INK, 0.0)])
	var over := TextureRect.new()
	over.texture = ramp
	over.set_anchors_preset(PRESET_FULL_RECT)
	over.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(over)


func _ready() -> void:
	texture = preload("res://ui/backdrop/backdrop.jpg")
