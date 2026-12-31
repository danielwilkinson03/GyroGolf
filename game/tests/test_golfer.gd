extends TestCase
## The golfer model keeps what the stage relies on: clips, timing, the club meeting the ball, weight.

## Club length, and from the shaft to the middle of the face, in metres.
const CLUBS := { driver = [1.14, 0.055], iron = [0.94, 0.040], chip = [0.90, 0.040], putt = [0.86, 0.030] }
const SWING_SECONDS := 3.0
const MOST_TRIANGLES := 35000

var _golfer: Golfer
var _player: AnimationPlayer
var _skeleton: Skeleton3D


func _ready() -> void:
	_golfer = Golfer.create(_body())
	add_child(_golfer)
	_player = _golfer.get_node("AnimationPlayer")
	_skeleton = _golfer.find_children("*", "Skeleton3D", true, false)[0]


## test_golfer_b.gd runs all of this again on the other model.
func _body() -> StringName:
	return &"a"


func _pose(clip: String, seconds: float) -> void:
	_player.play(clip)
	_player.seek(seconds, true)
	_player.pause()


func _bone(bone: String) -> Transform3D:
	return _skeleton.global_transform * _skeleton.get_bone_global_pose(_skeleton.find_bone(bone))


func _face(kind: String) -> Vector3:
	return _bone("club") * Vector3(-CLUBS[kind][1], CLUBS[kind][0], 0.0)


func test_clips() -> void:
	for clip: String in ["idle", "celebrate", "react_bad"]:
		check(_player.has_animation(clip), "missing clip " + clip)
	for kind: String in CLUBS:
		check(_player.has_animation("address_" + kind), "missing address for " + kind)
		check_near(_player.get_animation("swing_" + kind).length, SWING_SECONDS, 0.02, kind + " swing length")


## Players blink, smile and grimace: the export once kept the face shapes of one clip only.
func test_faces_move() -> void:
	for clip in _player.get_animation_list():
		var most := {}
		var animation := _player.get_animation(clip)
		for track in animation.get_track_count():
			if animation.track_get_type(track) == Animation.TYPE_BLEND_SHAPE:
				var shape := animation.track_get_path(track).get_subname(0)
				for key in animation.track_get_key_count(track):
					most[shape] = maxf(most.get(shape, 0.0), animation.track_get_key_value(track, key))
		var wanted: String = { celebrate = "smile", react_bad = "grimace" }.get(clip, "blink")
		check(most.get(wanted, 0.0) > 0.4, "no %s in %s: %s" % [wanted, clip, most])


func test_club_meets_the_ball() -> void:
	for kind: String in CLUBS:
		_pose("swing_" + kind, 1.25)
		var face := _face(kind)
		check(Vector2(face.x, face.z).length() < 0.05, "%s misses the ball at impact: %s" % [kind, face])
		check(face.y > -0.01 and face.y < 0.09, "%s is at the wrong height at impact: %.3f" % [kind, face.y])
		_pose("swing_" + kind, 1.23)
		var before := _face(kind)
		_pose("swing_" + kind, 1.27)
		check(_face(kind).z < before.z, kind + " swings away from the target")
		_pose("swing_" + kind, 1.0)
		var top := _face(kind)                      # a full swing ends its backswing above the shoulders
		check(top.y > 1.4 if kind in ["driver", "iron"] else top.z > 0.1, "%s is not taken back: %s" % [kind, top])


## A swing starts where the address ends, or the golfer would jump.
func test_swing_follows_address() -> void:
	for kind: String in CLUBS:
		_pose("address_" + kind, 0.0)
		var club := _face(kind)
		var head := _bone("head").origin
		_pose("swing_" + kind, 0.0)
		check(club.distance_to(_face(kind)) < 0.02, kind + ": the club jumps when the swing starts")
		check(head.distance_to(_bone("head").origin) < 0.02, "%s: the head jumps %.3f m when the swing starts" % [kind, head.distance_to(_bone("head").origin)])


func test_stands_on_the_ground() -> void:
	for clip in _player.get_animation_list():
		var animation := _player.get_animation(clip)
		var rest := INF
		var lowest := INF
		var t := 0.0
		while t <= animation.length:
			_pose(clip, t)
			var low := minf(_bone("toes_l").origin.y, _bone("toes_r").origin.y)
			lowest = minf(lowest, low)
			rest = maxf(low, rest) if rest != INF else low
			t += 0.1
		check(lowest > 0.0 and rest < 0.08, "%s: lower foot between %.3f and %.3f m" % [clip, lowest, rest])


## Even the longest club stays out of the ground while the golfer stands about.
func test_carried_club_clears_the_ground() -> void:
	for clip: String in ["idle", "celebrate", "react_bad"]:
		var lowest := INF
		var t := 0.0
		while t <= _player.get_animation(clip).length:
			_pose(clip, t)
			lowest = minf(lowest, (_bone("club") * Vector3(0.0, CLUBS.driver[0], 0.0)).y)
			t += 0.05
		check(lowest > 0.03, "%s: the driver's end gets to %.3f m" % [clip, lowest])


## Mirrored for a left-hander, a double-sided material is lit inside out.
func test_left_handers_are_lit_properly() -> void:
	for legs: StringName in Golfer.LEGS:
		for headwear: StringName in Golfer.HEADWEAR:
			_golfer.put_on(_look({ legs = legs, headwear = headwear }), Color.RED)
			for part: String in _worn():
				if part not in ["brows", "lashes"]:
					check(_part(part).cull_mode == BaseMaterial3D.CULL_BACK, part + " is double-sided")


func test_weight() -> void:
	for legs: StringName in Golfer.LEGS:
		for headwear: StringName in Golfer.HEADWEAR:
			for hair: StringName in Golfer.HAIRS:
				_golfer.put_on(_look({ legs = legs, headwear = headwear, hair = hair }), Color.RED)
				var triangles := {}
				for mesh: MeshInstance3D in _golfer.find_children("*", "MeshInstance3D", true, false):
					var level := mesh.name.right(1).to_int()
					if mesh.visible:
						triangles[level] = triangles.get(level, 0) + _triangles(mesh.mesh)
				var name := "%s, %s, %s: %s" % [legs, headwear, hair, triangles]
				check(triangles.size() == Golfer.DETAIL_ENDS.size(), "detail levels: " + name)
				check(triangles[0] < MOST_TRIANGLES, "too heavy: " + name)
				check(triangles[1] < triangles[0] / 2 and triangles[2] < triangles[1] / 2, "lighter models: " + name)


static func _triangles(mesh: ArrayMesh) -> int:
	var sum := 0
	for i in mesh.get_surface_count():
		sum += mesh.surface_get_array_index_len(i) / 3
	return sum


func test_every_ready_made_look() -> void:
	for look in Golfer.LOOKS.size() + 1:
		_golfer.wear(look, Color.RED)
		var shirt := _part("shirt").albedo_color
		check(shirt.r > 0.8 and shirt.g > 0.02, "shirt is not a cloth red in look %d" % look)
		_check_worn("look %d" % look)


## Every choice on its own: a picture for every part, one hairstyle at most, and never a bare gap.
func test_every_choice() -> void:
	var choices := { skin = Golfer.SKINS, shirt = Golfer.SHIRTS, legs = Golfer.LEGS, hair = Golfer.HAIRS, headwear = Golfer.HEADWEAR }
	for key: String in choices:
		for value: StringName in choices[key]:
			for headwear: StringName in Golfer.HEADWEAR:
				var picked := { headwear = headwear }
				picked[key] = value
				_golfer.put_on(_look(picked), Color.RED)
				_check_worn("%s %s with %s" % [key, value, headwear])
	_golfer.put_on(_look({ shirt_matches_ball = false, shirt_color = Color.BLUE }), Color.RED)
	check(_part("shirt").albedo_color.b > 0.8, "a shirt of its own colour")
	_golfer.put_on(_look({ hair = &"none", headwear = &"none" }), Color.RED)
	check(not _worn().any(func(p: String) -> bool: return p.begins_with("hair")), "a shaved head has no hair")


## Another phone may send anything.
func test_unknown_choices_are_harmless() -> void:
	var odd := _look({ body = &"../x", skin = &"../../x", hair = &"beehive", headwear = &"", shirt = &"tuxedo", legs = &"skirt", hair_color = Color(0, 0, 0, 0) })
	_golfer.put_on(odd, Color(1, 0, 0, 0))
	_check_worn("unknown choices")
	for part in _worn():
		check(_part(part).albedo_color.a == 1.0, part + " is see-through")
	var golfer := Golfer.create(odd.body)
	check(golfer != null, "an unknown body gives the usual one")
	golfer.free()


func _look(choices: Dictionary) -> GolferLook:
	return GolferLook.new().from_dict(choices)


func _worn() -> Array:
	return _golfer.find_children("*_0", "MeshInstance3D", true, false).filter(func(m: MeshInstance3D) -> bool: return m.visible) \
		.map(func(m: MeshInstance3D) -> String: return String(m.name).left(-2))


func _check_worn(what: String) -> void:
	var worn := _worn()
	for part: String in worn:
		check(_part(part) != null and _part(part).albedo_texture != null, "%s has no picture: %s" % [part, what])
	for part: String in ["skin", "eyes", "shirt", "glove", "belt", "shoes"]:
		check(part in worn, "%s is missing: %s" % [part, what])
	check(("trousers" in worn) != ("shorts" in worn and "legs" in worn and "socks" in worn), "trousers or shorts: %s" % what)
	check(not ("cap" in worn and "bucket" in worn), "one hat: %s" % what)
	var hat := "cap" in worn or "bucket" in worn
	var hair := worn.filter(func(p: String) -> bool: return p.begins_with("hair_") or p.begins_with("under_"))
	check(hair.size() <= 1 and hair.all(func(p: String) -> bool: return p.begins_with("under_") == hat), "hair fits under the hat: %s wears %s" % [what, hair])


func _part(part: String) -> StandardMaterial3D:
	return (_golfer.find_child(part + "_0", true, false) as MeshInstance3D).material_override
