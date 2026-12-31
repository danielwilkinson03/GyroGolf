class_name Scatter
extends RefCounted
## What everything that is strewn over a course needs: drawing many copies at once, and where play goes.


static func mesh_of(id: String) -> Mesh:
	var scene: Node = load("res://assets/nature/%s.glb" % id).instantiate()
	var mesh: Mesh = (scene.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh
	scene.free()
	return mesh


## Draws `mesh` once for every 20 numbers in `buffer`: transform, colour (white) and custom data.
static func node(mesh: Mesh, material: Material, buffer: PackedFloat32Array, bounds: AABB) -> MultiMeshInstance3D:
	var out := MultiMeshInstance3D.new()
	out.multimesh = Trees._multimesh(mesh)
	@warning_ignore("integer_division")
	out.multimesh.instance_count = buffer.size() / Trees.FLOATS
	if not buffer.is_empty():
		out.multimesh.buffer = buffer
	out.material_override = material
	out.custom_aabb = bounds
	out.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return out


static func row(at: Vector3, turn: float, size: float, custom: Color) -> PackedFloat32Array:
	var c := cos(turn) * size
	var s := sin(turn) * size
	return PackedFloat32Array([c, 0, s, at.x, 0, size, 0, at.y, -s, 0, c, at.z, 1, 1, 1, 1, custom.r, custom.g, custom.b, custom.a])


## Metres from the line of play of the nearest hole. Nothing that is only decoration may stand in the way.
static func from_play(course: CourseData, p: Vector2) -> float:
	var best := INF
	for hole in course.holes:
		best = minf(best, from_line(hole, p))
	return best


static func from_line(hole: HoleData, p: Vector2) -> float:
	var best := INF
	for i in hole.line.size() - 1:
		best = minf(best, Geometry2D.get_closest_point_to_segment(p, hole.line[i], hole.line[i + 1]).distance_to(p))
	return best


static func area_of(ring: PackedVector2Array) -> float:
	var sum := 0.0
	for i in ring.size():
		sum += ring[i].cross(ring[(i + 1) % ring.size()])
	return absf(sum) * 0.5


## The sea and wide rivers run off the map; ponds do not. Reeds and ducks are for ponds.
static func is_pond(course: CourseData, ring: PackedVector2Array) -> bool:
	return ring.size() > 2 and area_of(ring) < 40000.0


static func inside(course: CourseData, p: Vector2) -> bool:
	return Rect2(course.origin, course.size_m()).grow(-4.0).has_point(p)
