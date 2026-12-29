class_name Company
extends Node3D
## Other people on the course: groups playing the holes next to this one, their carts, and the clubhouse.
## Scenery only. They stand well away from the hole being played.

const GROUP := 3
const GROUPS := 2
const CLEAR := 38.0           ## metres they keep from the line of play
const FARTHEST := 260.0
const SHIRTS: Array[Color] = [Color(0.75, 0.2, 0.16), Color(0.2, 0.35, 0.6), Color(0.88, 0.88, 0.84), Color(0.85, 0.62, 0.15), Color(0.25, 0.45, 0.3), Color(0.45, 0.3, 0.5)]

var course: CourseData
var _people: Array[Golfer] = []
var _players: Array[AnimationPlayer] = []
var _clubs: Array[Dictionary] = []
var _acts: Array[StringName] = []
var _next := PackedFloat32Array()
var _carts: Array[Node3D] = []
var _club_house: Node3D
var _level := 2
var _placed := 0
var _outside := true


func _ready() -> void:
	for i in GROUP * GROUPS:
		var golfer: Golfer = preload("res://assets/golfer/golfer.glb").instantiate()
		add_child(golfer)
		golfer.wear(i + 2, SHIRTS[i % SHIRTS.size()])
		golfer.hide()
		var player: AnimationPlayer = golfer.find_children("*", "AnimationPlayer", true, false)[0]
		for clip in player.get_animation_list():
			if clip == "idle" or clip.begins_with("address_"):
				player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
		var hand := BoneAttachment3D.new()
		hand.bone_name = "club"
		(golfer.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D).add_child(hand)
		var clubs := {}
		for id: String in ["putter", "driver"]:
			clubs[id] = load("res://assets/items/club_%s.glb" % id).instantiate()
			hand.add_child(clubs[id])
		_people.append(golfer)
		_players.append(player)
		_clubs.append(clubs)
		_acts.append(&"")
		_next.append(0.0)


## Safe on a worker thread. Where the clubhouse fits, or an empty dictionary.
static func plan(c: CourseData) -> Dictionary:
	var tee := c.holes[0].tees[0]
	var home := c.holes[-1].pin
	var best := {}
	var least := INF
	for from: Vector2 in [tee, home]:
		for ring in range(50, 150, 8):
			for k in 24:
				var at := from + Vector2.from_angle(k * TAU / 24.0) * ring
				var score := at.distance_to(tee) + 0.6 * at.distance_to(home)
				if score >= least or not Scatter.inside(c, at) or Scatter.from_play(c, at) < 48.0:
					continue
				var facing := (tee - at).normalized()
				var floor_at := _level_ground(c, at, facing)
				if is_finite(floor_at):
					least = score
					best = { at = Vector3(at.x, floor_at, at.y), facing = facing }
	return best


## The height to build at, or NAN where the ground is taken, wooded or too steep.
static func _level_ground(c: CourseData, at: Vector2, facing: Vector2) -> float:
	var low := INF
	var high := -INF
	for v in range(-10, 14, 4):
		for u in range(-14, 21, 4):
			var p := at + facing.orthogonal() * u - facing * v
			if c.surface_at(p.x, p.y) not in [Surface.ROUGH, Surface.OUT] or not c.trees_near(p.x, p.y).is_empty():
				return NAN
			var y := c.height_at(p.x, p.y)
			low = minf(low, y)
			high = maxf(high, y)
	return high - 0.15 if high - low < 0.7 else NAN


func show_plan(p_course: CourseData, house: Dictionary) -> void:
	course = p_course
	if _club_house:
		_club_house.queue_free()
		_club_house = null
	if not house.is_empty():
		_club_house = load("res://assets/items/clubhouse.glb").instantiate()
		_club_house.position = house.at
		_club_house.rotation.y = atan2(-house.facing.x, -house.facing.y)
		add_child(_club_house)


func show_hole(hole: HoleData) -> void:
	for cart in _carts:
		cart.queue_free()
	_carts.clear()
	_placed = 0
	var out := (hole.line[1] - hole.line[0]).normalized()
	_park(hole.tees[0], out, hole, 9.0, 2)
	var spots := []
	for other in course.holes:
		if other.number == hole.number:
			continue
		for on_green: bool in [true, false]:
			var at := other.pin if on_green else other.tees[0]
			var away := Scatter.from_line(hole, at)
			if away > CLEAR and away < FARTHEST:
				spots.append([away, on_green, other])
	spots.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var used: Array[Vector2] = []
	for spot: Array in spots:
		var other: HoleData = spot[2]
		var at := other.pin if spot[1] else other.tees[0]
		if _placed >= GROUP * GROUPS:
			break
		if used.any(func(p: Vector2) -> bool: return p.distance_to(at) < 60.0):
			continue
		used.append(at)
		if spot[1]:
			_putting(other)
		else:
			_teeing_off(other)
		_park(at, (other.line[1] - other.line[0]).normalized(), hole, 13.0, 1)
	_show()


## Where everybody and everything of this stands, as x, z and radius, so a crowd leaves it room.
func spots() -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in _placed:
		out.append(Vector3(_people[i].position.x, _people[i].position.z, 6.0))
	for cart in _carts:
		out.append(Vector3(cart.position.x, cart.position.z, 3.5))
	if _club_house:
		out.append(Vector3(_club_house.position.x, _club_house.position.z, 22.0))
	return out


func _putting(hole: HoleData) -> void:
	var from := hole.pin + Vector2.from_angle(hole.number * 1.7) * 3.6
	var aim := (hole.pin - from).normalized()
	_stand(from, aim, &"putt")
	_stand(hole.pin - aim.orthogonal() * 3.2, aim.orthogonal(), &"idle")
	_stand(hole.pin + aim * 3.0 + aim.orthogonal() * 1.8, -aim, &"idle")


func _teeing_off(hole: HoleData) -> void:
	var out := (hole.line[1] - hole.line[0]).normalized()
	_stand(hole.tees[0], out, &"driver")
	_stand(hole.tees[0] + out.orthogonal() * 4.2 - out * 1.5, out, &"idle")
	_stand(hole.tees[0] + out.orthogonal() * 5.0 - out * 2.8, out.rotated(-0.5), &"idle")


## The model stands beside its origin, where the ball is, and swings along -z.
func _stand(at: Vector2, aim: Vector2, act: StringName) -> void:
	var i := _placed
	_placed += 1
	_people[i].position = course.ground(at.x, at.y)
	_people[i].rotation.y = atan2(-aim.x, -aim.y)
	_acts[i] = act
	_clubs[i].putter.visible = act != &"driver"
	_clubs[i].driver.visible = act == &"driver"
	_players[i].play(&"idle" if act == &"idle" else StringName("address_" + act))
	_players[i].seek(fposmod(i * 1.37, 3.0), true)
	_next[i] = 4.0 + i * 2.3


func _process(delta: float) -> void:
	for i in _placed:
		if not _people[i].visible or _acts[i] == &"idle":
			continue
		_next[i] -= delta
		if _next[i] < 0.0:
			_players[i].play(StringName("swing_" + _acts[i]), 0.2)
			_players[i].queue(StringName("address_" + _acts[i]))
			_next[i] = 16.0 + i


func _park(near: Vector2, out: Vector2, hole: HoleData, first: float, count: int) -> void:
	for away in range(int(first), 32, 2):
		for turn: float in [1.6, -1.6, 2.1, -2.1, 2.7, -2.7]:
			var at := near + out.rotated(turn) * away
			if not _is_clear(at) or not _is_clear(at + out * 1.4) or not _is_clear(at - out * 1.4) or Scatter.from_line(hole, at) < 8.5:
				continue
			_cart(at, out)
			var beside := at - out * 3.6
			if count > 1 and _is_clear(beside) and _is_clear(beside - out * 1.4):
				_cart(beside, out)
			return


func _cart(at: Vector2, facing: Vector2) -> void:
	var cart: Node3D = load("res://assets/items/golf_cart.glb").instantiate()
	var y := course.normal_at(at.x, at.y)
	var ahead := Vector3(facing.x, 0, facing.y)
	ahead = (ahead - y * ahead.dot(y)).normalized()
	cart.transform = Transform3D(Basis(ahead.cross(y), y, -ahead), course.ground(at.x, at.y))
	add_child(cart)
	_carts.append(cart)


func _is_clear(p: Vector2) -> bool:
	if course.surface_at(p.x, p.y) not in [Surface.ROUGH, Surface.PATH] or course.normal_at(p.x, p.y).y < 0.97:
		return false
	for i in course.trees_near(p.x, p.y):
		var o := i * CourseData.TREE_STRIDE
		if Vector2(course.trees[o], course.trees[o + 1]).distance_to(p) < 2.2:
			return false
	return true


## Nobody plays at night, in a thunderstorm or in snow.
func apply(w: WeatherState) -> void:
	_outside = w.sun_elevation_deg > -7.0 and not w.thunder and not w.snow and w.rain_mm_h < 4.0
	_show()


func set_level(level: int) -> void:
	_level = level
	_show()


func _show() -> void:
	for i in _people.size():
		_people[i].visible = _outside and i < mini(_placed, GROUP * _level)
		_players[i].active = _people[i].visible              # no work for people nobody sees
