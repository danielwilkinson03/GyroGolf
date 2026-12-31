@tool
extends EditorScenePostImport
## Makes an item switch between its three detail levels by distance, by itself.

## Distances in item sizes. At 8 sizes away an item fills about a sixth of the picture's height.
const NEAR := 8.0
const MIDDLE := 28.0


func _post_import(scene: Node) -> Object:
	var glass := scene.find_child("glass") as MeshInstance3D
	if glass:
		glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for mesh: MeshInstance3D in scene.find_children("*", "MeshInstance3D"):
		# Godot forgets this for the first material of a file. The vertices hold the corner shade.
		for i in mesh.mesh.get_surface_count():
			if mesh.mesh.surface_get_format(i) & Mesh.ARRAY_FORMAT_COLOR:
				(mesh.mesh.surface_get_material(i) as BaseMaterial3D).vertex_color_use_as_albedo = true
	var lods: Array[MeshInstance3D] = []
	for i in 3:
		var lod := scene.find_child("lod%d" % i) as MeshInstance3D
		if lod:
			lods.append(lod)
	if lods.size() < 3:
		return scene
	var box := lods[0].get_aabb()
	var size := maxf(box.get_longest_axis_size(), 0.1)
	# A club is long and thin, but its head is what you look at.
	if String(scene.name).begins_with("club_"):
		size = 0.4
	lods[0].visibility_range_end = size * NEAR
	lods[1].visibility_range_begin = size * NEAR
	lods[1].visibility_range_end = size * MIDDLE
	lods[2].visibility_range_begin = size * MIDDLE
	return scene
