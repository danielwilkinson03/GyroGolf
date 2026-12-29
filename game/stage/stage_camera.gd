class_name StageCamera
extends Camera3D
## The camera of the game. Views are planned for a wide screen; an upright phone gets a taller picture,
## so that it still shows most of what is at the sides.

const UPRIGHT := 1.55                  ## how much taller, on a screen at least twice as tall as wide

var view_fov := 46.0:                  ## as planned
	set(value):
		view_fov = value
		_fit()


func _enter_tree() -> void:
	get_viewport().size_changed.connect(_fit)
	_fit()


func _exit_tree() -> void:
	get_viewport().size_changed.disconnect(_fit)


## view: {pos, dir, fov}
func show_view(view: Dictionary) -> void:
	view_fov = view.fov
	look_at_from_position(view.pos, view.pos + view.dir)


func now() -> Dictionary:
	return { pos = global_position, dir = -global_basis.z, fov = view_fov }


## How many times as wide as tall the screen is.
func aspect() -> float:
	return get_viewport().get_visible_rect().size.aspect()


func _fit() -> void:
	if is_inside_tree():
		fov = tall_fov(view_fov, aspect())


static func tall_fov(planned: float, on: float) -> float:
	var taller := lerpf(1.0, UPRIGHT, clampf(1.0 / on - 1.0, 0.0, 1.0))
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(planned) * 0.5) * taller))
