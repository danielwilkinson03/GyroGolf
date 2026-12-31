class_name Heading
## World space is Godot space in metres: +x east, +y up, -z north. Headings are compass degrees:
## 0 = north (-z), 90 = east (+x).


static func to_dir(deg: float) -> Vector3:
	var r := deg_to_rad(deg)
	return Vector3(sin(r), 0.0, -cos(r))


static func of(dir: Vector3) -> float:
	return fposmod(rad_to_deg(atan2(dir.x, -dir.z)), 360.0)


static func between(from: Vector3, to: Vector3) -> float:
	return of(to - from)


## Horizontal distance in metres.
static func dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z))
