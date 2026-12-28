extends Node3D
## Close-up pictures of the models in assets/items/, drawn by the real engine.
## godot --path game res://tests/item_pictures.tscn -- <out-dir> [name[:view] ...]
## Views: front, back, side, top, low, close, far, lod1, lod2 (the simpler models, seen up close).

const DIR := "res://assets/items/"
const VIEWS := {
	"front": Vector3(0.45, 0.35, -1), "back": Vector3(-0.5, 0.45, 1), "side": Vector3(1, 0.2, 0.05),
	"top": Vector3(0.05, 1, 0.12), "low": Vector3(0.4, 0.08, -1),
}

var _camera := Camera3D.new()


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0]
	_studio()
	var wanted := Array(args.slice(1))
	if wanted.is_empty():
		for file in ResourceLoader.list_directory(DIR):
			if file.ends_with(".glb"):
				wanted.append(file.get_basename())
	for entry: String in wanted:
		var bits := entry.split(":")
		if not ResourceLoader.exists(DIR + bits[0] + ".glb"):
			push_error("No model called " + bits[0])
			get_tree().quit(1)
			return
		var views := bits.slice(1) if bits.size() > 1 else PackedStringArray(["front", "back"])
		var item := (load(DIR + bits[0] + ".glb") as PackedScene).instantiate() as Node3D
		add_child(item)
		if bits[0].begins_with("club_"):
			_stand_club(item, bits[0])
		if bits[0] == "ball":
			item.position.y = 0.0213
		if bits[0] == "cup":
			item.position.y = 0.14
		var ranges: Array[Vector2] = []
		for i in 3:
			var lod := item.find_child("lod%d" % i) as MeshInstance3D
			ranges.append(Vector2(lod.visibility_range_begin, lod.visibility_range_end))
		for view in views:
			_aim(item, bits[0], view, ranges)
			for i in 3:
				await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(out.path_join("%s-%s.png" % [bits[0], view]))
		item.free()
	get_tree().quit()


## Clubs hang from the hand in their file; lean them as at address, sole on the ground.
func _stand_club(item: Node3D, id: String) -> void:
	var lie: float = { "club_driver": 58.0, "club_wood": 58.0, "club_hybrid": 62.0, "club_iron": 62.0, "club_wedge": 64.0, "club_putter": 71.0 }[id]
	var length: float = { "club_driver": 1.14, "club_wood": 1.14, "club_hybrid": 0.94, "club_iron": 0.94, "club_wedge": 0.90, "club_putter": 0.86 }[id]
	var down := Vector3(cos(deg_to_rad(lie)), -sin(deg_to_rad(lie)), 0)
	item.basis = Basis(down.cross(Vector3.BACK), down, Vector3.BACK)
	item.position = -down * length


func _aim(item: Node3D, id: String, view: String, ranges: Array[Vector2]) -> void:
	var box := AABB()
	for mesh: MeshInstance3D in item.find_children("*", "MeshInstance3D", true, false):
		var b := mesh.global_transform * mesh.get_aabb()
		box = b if box.size == Vector3.ZERO else box.merge(b)
	var middle := box.get_center()
	var reach := box.size.length() * 0.5
	if id.begins_with("club_") and view != "far":
		middle = Vector3(0.045, 0.03, 0.03)
		reach = 0.06 if id == "club_putter" else 0.085
	var direction: Vector3 = VIEWS.get(view, VIEWS.front)
	if view == "close":
		reach *= 0.4
	if view == "far":
		reach *= 8.0
	for i in 3:
		var lod := item.find_child("lod%d" % i) as MeshInstance3D
		# Ignoring distance only for these views; the others show what the game would.
		var forced := view.begins_with("lod")
		lod.visible = not forced or view == lod.name
		lod.visibility_range_begin = 0.0 if forced else ranges[i].x
		lod.visibility_range_end = 0.0 if forced else ranges[i].y
	_camera.position = middle + direction.normalized() * reach / sin(deg_to_rad(_camera.fov * 0.5)) * 1.02
	_camera.position.y = maxf(_camera.position.y, 0.01)
	_camera.look_at(middle, Vector3.UP if absf(direction.normalized().y) < 0.95 else Vector3.FORWARD)
	_camera.near = reach * 0.05


func _studio() -> void:
	_camera.fov = 30.0
	add_child(_camera)
	var sky_look := ProceduralSkyMaterial.new()
	sky_look.sky_top_color = Color(0.22, 0.42, 0.75)
	sky_look.sky_horizon_color = Color(0.75, 0.82, 0.9)
	sky_look.ground_bottom_color = Color(0.10, 0.14, 0.06)
	sky_look.ground_horizon_color = Color(0.35, 0.42, 0.28)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.sky = Sky.new()
	world.environment.sky.sky_material = sky_look
	world.environment.background_mode = Environment.BG_SKY
	world.environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	world.environment.tonemap_exposure = 1.1
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, 155, 0)
	sun.light_color = Color(1, 0.95, 0.87)
	sun.light_energy = 1.6
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 120
	add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(400, 400)
	var grass := StandardMaterial3D.new()
	grass.albedo_texture = load("res://assets/textures/fairway_albedo.jpg")
	grass.normal_enabled = true
	grass.normal_texture = load("res://assets/textures/fairway_normal.jpg")
	grass.uv1_scale = Vector3(400, 400, 1)
	plane.material = grass
	ground.mesh = plane
	add_child(ground)
