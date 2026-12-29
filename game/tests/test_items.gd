extends TestCase
## The models in assets/items/: right size, right way round, and cheap enough from afar.

const DIR := "res://assets/items/"
## Name: [size in metres (x, y, z), most triangles up close].
const ITEMS := {
	"ball": [Vector3(0.0427, 0.0427, 0.0427), 4000],
	"tee_peg": [Vector3(0.012, 0.072, 0.012), 1000],
	"flagstick": [Vector3(0.019, 2.23, 0.019), 1000],
	"cup": [Vector3(0.108, 0.135, 0.108), 1500],
	"tee_marker": [Vector3(0.124, 0.181, 0.124), 2000],
	"oob_stake": [Vector3(0.05, 1.1, 0.05), 200],
	"yardage_post": [Vector3(0.13, 1.1, 0.13), 200],
	"yardage_post_100": [Vector3(0.13, 1.1, 0.13), 200],
	"yardage_post_200": [Vector3(0.13, 1.1, 0.13), 200],
	"bunker_rake": [Vector3(0.6, 0.1, 1.64), 2000],
	"bench": [Vector3(1.56, 0.9, 0.67), 8000],
	"ball_washer": [Vector3(0.3, 1.22, 0.25), 5000],
	"bin": [Vector3(0.5, 0.99, 0.5), 5000],
	"bridge": [Vector3(2.0, 2.1, 6.1), 10000],
	"golf_cart": [Vector3(1.27, 1.87, 2.53), 25000],
	"clubhouse": [Vector3(30.0, 12.8, 18.0), 30000],
	"range_sign": [Vector3(2.37, 2.4, 0.15), 1000],
	"ball_pyramid": [Vector3(0.27, 0.177, 0.27), 12000],
}
## Name: length from the butt of the grip to the sole, along the shaft.
const CLUBS := { "club_driver": 1.14, "club_wood": 1.14, "club_hybrid": 0.94, "club_iron": 0.94, "club_wedge": 0.90, "club_putter": 0.86 }


func _open(id: String) -> Node3D:
	var scene := load(DIR + id + ".glb") as PackedScene
	check(scene != null, id + " loads")
	return scene.instantiate() as Node3D if scene else null


func _lods(item: Node3D) -> Array[MeshInstance3D]:
	var found: Array[MeshInstance3D] = []
	for i in 3:
		found.append(item.find_child("lod%d" % i) as MeshInstance3D)
	return found


func _triangles(mesh: Mesh) -> int:
	@warning_ignore("integer_division")
	return mesh.get_faces().size() / 3


func test_sizes_and_detail() -> void:
	for id: String in ITEMS.keys() + CLUBS.keys():
		var item := _open(id)
		if item == null:
			continue
		var lods := _lods(item)
		check(not lods.has(null), id + " has three detail levels")
		if not lods.has(null):
			var counts := lods.map(func(l: MeshInstance3D) -> int: return _triangles(l.mesh))
			check(counts[0] > counts[1] and counts[1] > counts[2], "%s gets simpler: %s" % [id, counts])
			check(counts[0] <= (ITEMS[id][1] if ITEMS.has(id) else 8000), "%s is within its triangle budget: %d" % [id, counts[0]])
			check(lods[0].visibility_range_end > 0.0 and lods[0].visibility_range_end == lods[1].visibility_range_begin
				and lods[1].visibility_range_end == lods[2].visibility_range_begin and lods[2].visibility_range_end == 0.0, id + " switches by distance")
			if ITEMS.has(id):
				var size := lods[0].get_aabb().size
				var expected: Vector3 = ITEMS[id][0]
				for axis in 3:
					check_near(size[axis], expected[axis], maxf(expected[axis] * 0.08, 0.001), "%s size %s" % [id, "xyz"[axis]])
		item.free()


func test_clubs_hang_from_the_hand() -> void:
	for id: String in CLUBS:
		var item := _open(id)
		if item == null:
			continue
		var box := _lods(item)[0].get_aabb()
		check_near(box.position.y, 0.0, 0.001, id + " starts at the butt")
		check_near(box.end.y, CLUBS[id], 0.09, id + " length")
		check(-box.position.x > box.end.x + 0.005, "%s toe points to -x" % id)
		# The face is in front of the shaft and the body of the head is behind it.
		check(box.position.z < 0.0 and box.end.z > -box.position.z, "%s face looks to -z" % id)
		item.free()


func test_big_items_show_their_corner_shade() -> void:
	for id: String in ["bridge", "clubhouse"]:
		var item := _open(id)
		for lod in _lods(item):
			for i in lod.mesh.get_surface_count():
				var material := lod.mesh.surface_get_material(i) as BaseMaterial3D
				check(material.vertex_color_use_as_albedo, "%s %s uses its shade" % [id, material.resource_name])
		item.free()


func test_flag_and_cup_fit_the_hole() -> void:
	var stick := _open("flagstick")
	check_near(_lods(stick)[0].get_aabb().end.y, 2.13, 0.001, "pole height above the green")
	var flag := stick.find_child("flag") as MeshInstance3D
	check(flag != null, "the cloth is its own node")
	if flag:
		check(_triangles(flag.mesh) >= 12 * 8 * 2, "cloth has enough folds to wave")
		check(flag.get_aabb().position.x >= 0.0, "cloth hangs to +x")
	stick.free()
	var cup := _open("cup")
	check_near(_lods(cup)[0].get_aabb().end.y, 0.0, 0.0005, "cup rim is level with the green")
	cup.free()
	var marker := _open("tee_marker")
	var names: Array[String] = []
	for i in _lods(marker)[0].mesh.get_surface_count():
		names.append(_lods(marker)[0].mesh.surface_get_material(i).resource_name)
	check(names.has("tee_marker_paint"), "tee marker paint can be tinted: %s" % [names])
	marker.free()
