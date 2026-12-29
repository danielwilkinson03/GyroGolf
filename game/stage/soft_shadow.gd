class_name SoftShadow
extends MeshInstance3D
## A soft dark patch on the ground, for browsers, where the sun casts no real shadows (see CourseView.in_browser).

const SHADER := preload("res://stage/soft_shadow.gdshader")

static var needed := CourseView.in_browser

var _paint := ShaderMaterial.new()


func _init(size: Vector2, dark: float) -> void:
	var quad := PlaneMesh.new()
	quad.size = size
	mesh = quad
	_paint.shader = SHADER
	material_override = _paint
	cast_shadow = SHADOW_CASTING_SETTING_OFF
	set_dark(dark)


func set_dark(dark: float) -> void:
	_paint.set_shader_parameter(&"dark", dark)
