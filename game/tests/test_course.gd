extends TestCase
## Importer and course library, without the internet: a small made-up map in OpenStreetMap's own
## format, plus every course that comes with the game.

const LAT := 40.0
const LON := -90.0
const BOX := [39.99, -90.01, 40.01, -89.99]


## Slow, so holes are shared out over the processor cores. Without high priority Godot uses only one of four.
## `one_tee`: each hole from one of its tees, another one on the next hole.
func _play_all(c: CourseData, one_tee := false) -> Array:
	var stuck := []
	stuck.resize(c.holes.size())
	var work := func(i: int) -> void:
		var one: Array = []
		var tees := c.holes[i].tees.size()
		for tee in ([i % tees] if one_tee else range(tees)):
			var r := CoursePlayer.play_hole(c, c.holes[i], tee)
			if r.error != "":
				one.append("hole %d tee %d: %s" % [c.holes[i].number, tee, r.error])
		stuck[i] = one
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(work, stuck.size(), -1, true))
	return stuck.reduce(func(all: Array, one: Array) -> Array: return all + one, [])


# ---------- a made-up map ----------

## Metres east and south of the middle, as the map service would send them.
func _points(line: Array) -> Array:
	var frame := GeoFrame.new(LAT, LON)
	return line.map(func(p: Vector2) -> Dictionary:
		var x := (frame.px0 + p.x / frame.mx) / GeoFrame.WORLD_PX
		var y := (frame.py0 + p.y / frame.mz) / GeoFrame.WORLD_PX
		return { lat = rad_to_deg(atan(sinh(PI * (1.0 - 2.0 * y)))), lon = x * 360.0 - 180.0 })


func _way(id: int, tags: Dictionary, line: Array) -> Dictionary:
	return { type = "way", id = float(id), tags = tags, geometry = _points(line) }


func _box_way(id: int, tags: Dictionary, center: Vector2, half: Vector2) -> Dictionary:
	return _way(id, tags, [center - half, center + Vector2(half.x, -half.y), center + half, center + Vector2(-half.x, half.y), center - half])


func _map(extra: Array) -> OsmMap:
	var elements := [_box_way(1, { leisure = "golf_course", name = "Test Links" }, Vector2.ZERO, Vector2(600, 600))]
	elements.append_array(extra)
	return OsmMap.parse({ elements = elements }, "w1", BOX)


func _flat_ground(map: OsmMap, land: Rect2) -> HeightMap:
	var h := HeightMap.new()
	h.frame = map.frame
	h.rect = HeightMap.area_pixels(map.frame, land)
	h.values.resize(h.rect.size.x * h.rect.size.y)
	for i in h.values.size():
		h.values[i] = 100.0 + (i % h.rect.size.x) * 0.2 # 0.2 m up for each 3.6 m east: a steep hill
	return h


func _build(map: OsmMap) -> CourseData:
	var loops := HolePlan.build(map)
	if loops.is_empty():
		return null
	return CourseBuilder.build("w1", "Test Links", "Testville", map, loops[0], _flat_ground(map, CourseBuilder.area(map, loops)), null)


# ---------- reading the map ----------

func test_frame_is_true_to_scale() -> void:
	var f := GeoFrame.new(56.0, -3.0)
	check_near(f.to_local(56.01, -3.0).y, -1113.6, 1.0, "0.01 degrees north")
	check_near(f.to_local(56.0, -2.99).x, 623.9, 1.0, "0.01 degrees east")


func test_missing_parts_are_filled_in() -> void:
	# Only a line: no tee, fairway or green on the map.
	var c := _build(_map([_way(2, { golf = "hole", ref = "1" }, [Vector2(-200, 180), Vector2(-180, 0), Vector2(0, -130)])]))
	check(c != null and c.holes.size() == 1, "imports")
	var h := c.holes[0]
	check(h.par == 4, "par guessed from length: %d" % h.par)
	check(c.surface_at(h.pin.x, h.pin.y) == Surface.GREEN, "a green is made")
	check(c.surface_at(h.tees[0].x, h.tees[0].y) == Surface.TEE, "a tee is made")
	check(c.surface_at(-180, 0) == Surface.FAIRWAY, "a fairway is made")
	check(c.surface_at(-420, 400) == Surface.ROUGH, "the rest of the course is rough")
	check(c.tree_count() > 0, "trees are made up when none are mapped")
	check(CoursePlayer.play_hole(c, h, 0).error == "", "can be played")
	check(CourseData.from_dict(bytes_to_var(var_to_bytes(c.to_dict()))) != null, "passes the checks for saved courses")


func test_island_green_stays_dry() -> void:
	var c := _build(_map([
		_way(2, { golf = "hole", ref = "1", par = "3" }, [Vector2(0, 150), Vector2(0, 0)]),
		_box_way(3, { natural = "water" }, Vector2.ZERO, Vector2(60, 60)),
		_box_way(4, { golf = "green" }, Vector2.ZERO, Vector2(12, 10)),
		_box_way(5, { golf = "tee" }, Vector2(0, 40), Vector2(4, 4)),
		_box_way(6, { golf = "tee" }, Vector2(3, 43), Vector2(4, 4)),
	]))
	check(c.surface_at(0, 0) == Surface.GREEN, "green is not under water")
	check(c.surface_at(30, 0) == Surface.WATER, "water round it")
	check(c.surface_at(2, 41) == Surface.TEE, "overlapping tees stay dry too")
	check_near(c.height_at(30, 0), c.height_at(-40, 20), 0.01, "water is level")
	check(c.height_at(30, 0) < c.height_at(0, 0), "water is below the green")


func test_wild_land_between_mapped_rough() -> void:
	var hole := _way(2, { golf = "hole", ref = "1" }, [Vector2(-200, 0), Vector2(150, 0)])
	# Mown grass round the hole, drawn as one outline that almost closes round a patch of wild land.
	var rough := _way(3, { golf = "rough" }, [Vector2(-260, -60), Vector2(260, -60), Vector2(260, 300), Vector2(-260, 300), Vector2(-260, 62),
		Vector2(-200, 62), Vector2(-200, 240), Vector2(200, 240), Vector2(200, 60), Vector2(-260, 60), Vector2(-260, -60)])
	for mapped: bool in [true, false]:
		var map := _map([hole, rough] if mapped else [hole])
		var b := CourseBuilder.new()
		b._map = map
		b._drafts = HolePlan.build(map)[0].holes
		b._rect = Rect2(-600, -600, 1200, 1200)
		b._collect_shapes()
		b._add_unmown_land()
		var is_wild := func(p: Vector2) -> bool: return b._shapes[Surface.DEEP_ROUGH].any(func(rings: Array) -> bool: return Shapes.contains(rings, p))
		for spot: Array in [[Vector2(0, 150), mapped], [Vector2(0, -200), mapped], [Vector2(0, 0), false], [Vector2(0, 270), false]]:
			check(is_wild.call(spot[0]) == spot[1], "wild land at %s, rough mapped: %s" % [spot[0], mapped])
	# Two holes, and only the first has its rough mapped: the other keeps its grass.
	var second := _way(4, { golf = "hole", ref = "2" }, [Vector2(-200, -400), Vector2(150, -400)])
	var both := _map([hole, rough, second])
	var builder := CourseBuilder.new()
	builder._map = both
	builder._drafts = HolePlan.build(both)[0].holes
	builder._rect = Rect2(-600, -600, 1200, 1200)
	builder._collect_shapes()
	builder._add_unmown_land()
	var bare := func(p: Vector2) -> bool: return builder._shapes[Surface.DEEP_ROUGH].any(func(rings: Array) -> bool: return Shapes.contains(rings, p))
	check(bare.call(Vector2(0, -200)) and not bare.call(Vector2(0, -370)), "grass stays round the hole without mapped rough")


func test_only_wild_courses_get_wild_land() -> void:
	var hole := _way(2, { golf = "hole", ref = "1" }, [Vector2(-200, 0), Vector2(150, 0)])
	var mown := [Vector2(-260, -60), Vector2(260, -60), Vector2(260, 60), Vector2(-260, 60), Vector2(-260, -60)]
	for wild: bool in [true, false]:
		for tag: String in ["rough", "driving_range"]:
			var map := _map([hole, _way(3, { golf = tag }, mown)])
			map.course.wild = wild
			var deep := _build(map).surface_at(0, 100) == Surface.DEEP_ROUGH
			check(deep == (wild and tag == "rough"), "wild land beside a mapped %s, wild course: %s" % [tag, wild])


func test_cutting_keeps_ground_shut_in_by_a_hole() -> void:
	var square := func(a: Vector2, b: Vector2) -> PackedVector2Array: return PackedVector2Array([a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)])
	# A C-shaped cut closed by a hole that was already there, with another hole in the middle.
	var shape := [square.call(Vector2.ZERO, Vector2(100, 100)), square.call(Vector2(60, 20), Vector2(70, 80)), square.call(Vector2(45, 45), Vector2(50, 50))]
	var cut := PackedVector2Array([Vector2(30, 25), Vector2(65, 25), Vector2(65, 35), Vector2(40, 35), Vector2(40, 65), Vector2(65, 65), Vector2(65, 75), Vector2(30, 75)])
	var left := Shapes.subtract(shape, cut)
	for spot: Array in [[Vector2(55, 60), true], [Vector2(47, 47), false], [Vector2(35, 50), false], [Vector2(65, 50), false], [Vector2(10, 10), true]]:
		check(left.any(func(rings: Array) -> bool: return Shapes.contains(rings, spot[0])) == spot[1], "%s is left: %s" % spot)
	# The same with the holes in the other order: the small one must not end up as a hole in a hole.
	left = Shapes.subtract([shape[0], shape[2], shape[1]], cut)
	for rings in left:
		for i in range(1, rings.size()):
			for k in range(1, rings.size()):
				check(i == k or not Geometry2D.is_point_in_polygon(rings[i][0], rings[k]), "holes stay side by side")
	# A pocket that reaches past the edge of the shape is cut off there.
	left = Shapes.subtract([shape[0], square.call(Vector2(5, 20), Vector2(15, 80))], PackedVector2Array([Vector2(10, 25), Vector2(-20, 25), Vector2(-20, 75), Vector2(10, 75), Vector2(10, 65), Vector2(-10, 65), Vector2(-10, 35), Vector2(10, 35)]))
	check(left.all(func(rings: Array) -> bool: return not Shapes.contains(rings, Vector2(-5, 50))), "nothing outside the shape")
	check(left.any(func(rings: Array) -> bool: return Shapes.contains(rings, Vector2(2, 50))), "the strip inside it is kept")


func test_greens_and_tees_are_gentle() -> void:
	var c := _build(_map([
		_way(2, { golf = "hole", ref = "1" }, [Vector2(-200, 0), Vector2(150, 0)]),
		_box_way(3, { golf = "green" }, Vector2(150, 0), Vector2(16, 13)),
		_box_way(4, { golf = "bunker" }, Vector2(150, 24), Vector2(7, 5)),
	]))
	_check_slopes(c)
	check(c.height_at(150, 24) < c.height_at(150, 32) - 0.4, "bunker is sunk")


func test_several_courses_in_one_club() -> void:
	var elements := []
	for loop in 2:
		for i in 9:
			var x := -400.0 + i * 45.0
			var up := 1.0 if i % 2 == 0 else -1.0
			var mid := -250.0 + loop * 500.0
			elements.append(_way(10 + loop * 20 + i, { golf = "hole", ref = str(i + 1), par = "3" }, [Vector2(x, mid + 70 * up), Vector2(x, mid - 70 * up)]))
	var loops := HolePlan.build(_map(elements))
	check(loops.size() == 2 and loops[0].holes.size() == 9 and loops[1].holes.size() == 9, "two loops of nine")
	for loop: Dictionary in loops:
		var side: float = signf(loop.holes[0].pin.y)
		check(loop.holes.all(func(d: HolePlan.Draft) -> bool: return signf(d.pin.y) == side), "holes are not mixed up")


func test_holes_without_lines_are_worked_out() -> void:
	var elements := []
	for i in 4:
		var x := -300.0 + i * 150.0
		var up := 1.0 if i % 2 == 0 else -1.0
		elements.append(_box_way(10 + i, { golf = "tee" }, Vector2(x, 170 * up), Vector2(5, 5)))
		elements.append(_box_way(20 + i, { golf = "fairway" }, Vector2(x, 0), Vector2(18, 130)))
		elements.append(_box_way(30 + i, { golf = "green" }, Vector2(x, -170 * up), Vector2(12, 12)))
	var loops := HolePlan.build(_map(elements))
	check(loops.size() == 1 and loops[0].holes.size() == 4 and loops[0].guessed, "four holes found")
	check(loops[0].holes.all(func(d: HolePlan.Draft) -> bool: return absf(d.line[0].x - d.pin.x) < 5.0), "each tee goes with its own green")


func test_unmapped_course_is_refused() -> void:
	check(HolePlan.build(_map([])).is_empty(), "no holes")
	check(OsmMap.parse({ elements = [] }, "w1", BOX) == null, "no course")
	check(OsmMap.parse({ elements = [1, "x", { type = "way" }, { type = "node", lat = "a" }, { type = "relation", members = [3] }] }, "w1", BOX) == null, "nonsense is ignored")


func test_sea_is_on_the_right_of_the_coast() -> void:
	# Drawn west to east with land to the north, so the sea is south.
	var map := _map([_way(2, { natural = "coastline" }, [Vector2(-3000, 300), Vector2(0, 250), Vector2(3000, 300)])])
	var sea: Array = map.shapes.filter(func(s: Dictionary) -> bool: return s.surface == Surface.WATER)
	check(sea.size() == 1 and Shapes.contains(sea[0].rings, Vector2(0, 500)), "sea south of the line")
	check(sea.size() == 1 and not Shapes.contains(sea[0].rings, Vector2(0, 0)), "course is dry")


## The coast of an island closes on itself. The map box is about 1700 m wide and 2200 m high.
func test_islands_have_sea_round_them() -> void:
	for size: Vector2 in [Vector2(700, 800), Vector2(3000, 900)]: # all on the map; running off it
		for lagoon: bool in [false, true]:
			var coast := [size * Vector2(-1, -1), size * Vector2(-1, 1), size, size * Vector2(1, -1), size * Vector2(-1, -1)]
			if lagoon:
				coast.reverse()
			var map := _map([_way(2, { natural = "coastline" }, coast)])
			var wet := func(p: Vector2) -> bool: return map.shapes.any(func(s: Dictionary) -> bool: return s.surface == Surface.WATER and Shapes.contains(s.rings, p))
			check(map.by_sea, "has a sea")
			check(wet.call(Vector2(0, 1000)) != lagoon and wet.call(Vector2.ZERO) == lagoon, "sea on the right side, %s %s" % [size, lagoon])


func _lines(count: int, first_x: float, tags: Callable) -> Array:
	return range(count).map(func(i: int) -> Dictionary:
		var x := first_x + i * 22.0
		var line := [Vector2(x, 150), Vector2(x, -150)]
		if i % 2:
			line.reverse()
		return _way(100 + int(first_x) + 1000 + i, { golf = "hole", par = "4" }.merged(tags.call(i)), line))


func test_no_hole_is_lost_without_numbers() -> void:
	var loops := HolePlan.build(_map(_lines(36, -400, func(_i: int) -> Dictionary: return {})))
	check(loops.map(func(l: Dictionary) -> int: return l.holes.size()) == [18, 18], "36 holes make two courses")
	var mixed := _lines(18, -400, func(i: int) -> Dictionary: return { ref = str(i + 1) }) + _lines(9, 100, func(_i: int) -> Dictionary: return {})
	loops = HolePlan.build(_map(mixed))
	check(loops.map(func(l: Dictionary) -> int: return l.holes.size()) == [18, 9], "a short course without numbers is kept")


func test_every_course_starts_at_hole_one() -> void:
	var loops := HolePlan.build(_map(_lines(9, -200, func(i: int) -> Dictionary: return { ref = str(i + 10) })))
	check(loops[0].holes.map(func(d: HolePlan.Draft) -> int: return d.number) == range(1, 10), "10 to 18 becomes 1 to 9")


func test_shaping_leaves_neighbours_alone() -> void:
	var c := CourseData.new()
	c.cell = 1.0
	c.cols = 60
	c.rows = 60
	c.origin = Vector2.ZERO
	c.heights.resize(3600)
	for i in 3600:
		c.heights[i] = 11.0 if i % 60 < 30 else 10.0
	c.s_cell = 1.0
	c.s_cols = 60
	c.s_rows = 60
	c.surfaces.resize(3600)
	c.surfaces.fill(Surface.ROUGH)
	var box := func(x0: float, z0: float, x1: float, z1: float) -> PackedVector2Array: return PackedVector2Array([Vector2(x0, z0), Vector2(x1, z0), Vector2(x1, z1), Vector2(x0, z1)])
	var tees: Array[Array] = [[box.call(20, 5, 28, 15)], [box.call(32, 5, 40, 15)]]
	var owner := GroundShaper.owners(c, tees)
	for k in 2:
		GroundShaper.tee(c, tees[k], owner, k, true)
	check(absf(c.height_at(27.5, 10) - 11.0) < 0.15 and absf(c.height_at(32.5, 10) - 10.0) < 0.15, "stepped tees stay level: %.2f %.2f" % [c.height_at(27.5, 10), c.height_at(32.5, 10)])
	var before := c.height_at(30, 40)
	GroundShaper.bunker(c, [box.call(20, 30, 40, 50), box.call(26, 36, 34, 44)])
	check(absf(c.height_at(30, 40) - before) < 0.05 and c.height_at(23, 40) < 10.6, "a grass island stays up in its bunker")


func test_canopy_index_refuses_other_files() -> void:
	check(CanopyMap.read_index(PackedByteArray()).is_empty(), "empty")
	var junk := PackedByteArray([0x49, 0x49, 42, 0, 8, 0, 0, 0, 255, 255])
	junk.resize(200)
	check(CanopyMap.read_index(junk).is_empty(), "damaged")
	check(CanopyMap.quadkey(5, 3, 3) == "123" or CanopyMap.quadkey(3, 5, 3) == "213", "quadkey order")


# ---------- the library ----------

func _library() -> CourseLibrary:
	var l := CourseLibrary.new()
	l.folder = "user://test_courses"
	for file in DirAccess.get_files_at(l.folder) if DirAccess.dir_exists_absolute(l.folder) else PackedStringArray():
		DirAccess.remove_absolute(l.folder.path_join(file))
	add_child(l)
	return l


func test_saving_and_removing() -> void:
	var l := _library()
	var c := DemoCourse.build()
	check(not l.store(c), "the practice course can't be replaced")
	c.id = "w123"
	check(l.store(c), "stores a received course")
	check(l.list().any(func(x: Dictionary) -> bool: return x.id == "w123" and x.holes == 3 and not x.builtin), "listed")
	var back := await l.load_course("w123")
	check(back != null and absf(back.height_at(10, 20) - c.height_at(10, 20)) < 0.003 and back.trees == c.trees, "same course back")
	l.remove("w123")
	check(await l.load_course("w123") == null, "removed")


## Courses that players imported with earlier versions, and got from friends in a backup.
func test_older_files_still_open() -> void:
	var c := DemoCourse.build()
	for i in c.heights.size():
		c.heights[i] = roundf(c.heights[i] * 512.0) / 512.0 - 40.0
	var raw := var_to_bytes(c.to_dict())
	DirAccess.make_dir_recursive_absolute("user://test_old")
	var f := FileAccess.open("user://test_old/old.course", FileAccess.WRITE)
	f.store_var({ version = 1, id = c.id, name = c.name, place = c.place, holes = c.holes.size(), par = 12, bytes = raw.size() })
	f.store_buffer(raw.compress(FileAccess.COMPRESSION_ZSTD))
	f.close()
	var old := CourseLibrary.read_file("user://test_old/old.course")
	check(old != null and old.heights == c.heights, "version 1 opens")
	check(CourseLibrary.write_file(c, "user://test_old/new.course"), "saved")
	var new := CourseLibrary.read_file("user://test_old/new.course")
	check(new != null and new.heights == c.heights, "nothing is lost in the smaller form")
	check(FileAccess.get_file_as_bytes("user://test_old/new.course").size() < FileAccess.get_file_as_bytes("user://test_old/old.course").size(), "and it is smaller")


func test_bad_ids_and_files() -> void:
	var l := _library()
	var c := DemoCourse.build()
	for id: String in ["", "../settings", "a/b", "W1", "x".repeat(60), "a.b"]:
		c.id = id
		check(not l.store(c), "refuses id '%s'" % id)
	check(await l.load_course("../settings") == null, "no reading outside the folder")
	c.id = "w5"
	l.store(c)
	var bytes := FileAccess.get_file_as_bytes("user://test_courses/w5.course")
	var f := FileAccess.open("user://test_courses/w5.course", FileAccess.WRITE)
	f.store_buffer(bytes.slice(0, bytes.size() / 2))
	f.close()
	check(await l.load_course("w5") == null, "a cut-off file is refused")


func test_search_and_import_refuse_nonsense() -> void:
	var l := _library()
	check(not (await l.search("ab")).ok, "too short")
	for hit: Dictionary in [{}, { ref = "w1" }, { ref = "w1;out", box = BOX }, { ref = "w1", box = [0.0, 0.0, 5.0, 5.0] }, { ref = "w1", box = [1, 2, "x", 4] }]:
		check(not (await l.import_course(hit)).ok, "refuses %s" % hit)


# ---------- courses in the app ----------

func test_search_order() -> void:
	var words := CourseImporter._own_words("Old Course St Andrews")
	var hits := [{ name = "Old Mill Golf Club", place = "Selkirk, Canada", at = 0 }, { name = "New Course", place = "St Andrews, Scotland", at = 1 }, { name = "Old Course", place = "St Andrews, Scotland", at = 2 }]
	hits.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return CourseImporter._order(x, words, "Old Course St Andrews") > CourseImporter._order(y, words, "Old Course St Andrews"))
	check(hits[0].at == 2, "the name and the town together find the course: %s" % [hits])


func test_back_tees_go_to_their_own_hole() -> void:
	var pad := func(id: int, x: float, y: float) -> Dictionary:
		return _box_way(id, { golf = "tee" }, Vector2(x, y), Vector2(4, 4))
	# The line is drawn from the forward tee; two more tees run back behind it. Off to the side the
	# front tee of a short hole lies 78 m behind another hole's start.
	var loops := HolePlan.build(_map([
		_way(2, { golf = "hole", ref = "1", par = "4" }, [Vector2(-150, 100), Vector2(-150, -200)]),
		pad.call(10, -150, 100), pad.call(11, -150, 156), pad.call(12, -150, 210),
		_way(3, { golf = "hole", ref = "2", par = "3" }, [Vector2(150, 240), Vector2(150, 96)]),
		_way(4, { golf = "hole", ref = "3", par = "4" }, [Vector2(150, 100), Vector2(150, -200)]),
		pad.call(13, 150, 240), pad.call(14, 150, 178), pad.call(15, 150, 100)]))
	var tees: Array = loops[0].holes.map(func(d: HolePlan.Draft) -> int: return roundi(d.tees[0].y))
	check(tees == [210, 240, 100], "back tees: %s" % [tees])

	# The only tee is 70 m behind where the line starts.
	loops = HolePlan.build(_map([_way(2, { golf = "hole", ref = "1", par = "4" }, [Vector2(0, 100), Vector2(0, -200)]), pad.call(10, 0, 170)]))
	check(not loops[0].holes[0].made_tees and roundi(loops[0].holes[0].tees[0].y) == 170, "a tee well behind the line is used")

	# Eight tees in a row: the longest and the shortest both stay.
	var row := [_way(2, { golf = "hole", ref = "1", par = "5" }, [Vector2(0, 100), Vector2(0, -350)])]
	for i in 8:
		row.append(pad.call(10 + i, 0, 100 + i * 15))
	loops = HolePlan.build(_map(row))
	var kept: PackedVector2Array = loops[0].holes[0].tees
	check(kept.size() == 6 and roundi(kept[0].y) == 205 and roundi(kept[-1].y) == 100, "kept tees: %s" % [kept])


func test_every_hole_of_the_bundled_courses_can_be_played() -> void:
	var l := _library()
	var courses := l.list()
	check(courses.size() >= 4, "several courses come with the game")
	for about in courses:
		var c := await l.load_course(about.id)
		check(c != null, "%s loads" % about.name)
		if not c:
			continue
		check(about.id == "demo" or c.attribution.contains("OpenStreetMap"), "%s credits its sources" % about.name)
		# The season's 30 courses from every tee would take most of ten minutes.
		var stuck := _play_all(c, CourseScores.TOUR.has(about.id))
		check(stuck.is_empty(), "%s: %s" % [about.name, stuck])
		_check_slopes(c)


func _check_slopes(c: CourseData) -> void:
	for h in c.holes:
		var slopes := PackedFloat32Array()
		var near := 0.0
		for x in range(-14, 15):
			for z in range(-14, 15):
				var p := h.pin + Vector2(x, z)
				if c.surface_at(p.x, p.y) == Surface.GREEN and c.surface_at(p.x + 2, p.y) == Surface.GREEN and c.surface_at(p.x - 2, p.y) == Surface.GREEN and c.surface_at(p.x, p.y + 2) == Surface.GREEN and c.surface_at(p.x, p.y - 2) == Surface.GREEN:
					var slope := rad_to_deg(c.normal_at(p.x, p.y).angle_to(Vector3.UP))
					slopes.append(slope)
					if Vector2(x, z).length() <= 3.0:
						near = maxf(near, slope)
		slopes.sort()
		var name := "%s hole %d" % [c.name, h.number]
		check(slopes.size() > 20, name + " has a green")
		if slopes.is_empty():
			continue
		check(slopes[slopes.size() / 2] < 1.8, "%s green averages %.1f degrees" % [name, slopes[slopes.size() / 2]])
		check(slopes[-1] < 3.3, "%s green is %.1f degrees at its steepest" % [name, slopes[-1]])
		check(near < 2.2, "%s is %.1f degrees by the pin" % [name, near])
		for t in h.tees:
			var slope := rad_to_deg(c.normal_at(t.x, t.y).angle_to(Vector3.UP))
			check(slope < 1.2, "%s tee slopes %.1f degrees" % [name, slope])


## Answers one request with `reply`; "" stays silent.
func _fetch_from(reply: String, fetcher: Fetcher, seconds: float) -> Dictionary:
	var server := TCPServer.new()
	server.listen(0, "127.0.0.1")
	var ask := fetcher._run.bind(func() -> Dictionary: return fetcher._ask(HTTPClient.new(), "127.0.0.1", server.get_local_port(), null, "/", PackedStringArray(), "", 1000, seconds))
	var out := []
	(func() -> void: out.append(await ask.call())).call()
	var peer: StreamPeerTCP
	while out.is_empty():
		if server.is_connection_available():
			peer = server.take_connection()
		if peer and reply != "" and peer.get_available_bytes() > 0:
			peer.get_data(peer.get_available_bytes()) # unread, it would turn the goodbye into an error
			peer.put_data(reply.to_utf8_buffer())
			peer.disconnect_from_host()
			reply = ""
		await tree.process_frame
	return out[0]


func test_downloads() -> void:
	var f := Fetcher.new()
	add_child(f)
	var good := await _fetch_from("HTTP/1.1 200 OK\r\nContent-Length: 5\r\nX-Test: a:b\r\n\r\nhello", f, 5.0)
	check(good.code == 200 and good.body.get_string_from_utf8() == "hello" and good.headers.get("x-test") == "a:b", "a normal answer: %s" % good)
	var open_ended := await _fetch_from("HTTP/1.1 200 OK\r\nConnection: close\r\n\r\nhello", f, 5.0)
	check(open_ended.code == 200 and open_ended.body.size() == 5, "an answer without a length: %s" % open_ended)
	check((await _fetch_from("HTTP/1.1 200 OK\r\nContent-Length: 50\r\n\r\nhello", f, 5.0)).code == 0, "cut short")


func test_cancelling_a_silent_download_never_freezes() -> void:
	var f := Fetcher.new()
	add_child(f)
	var start := Time.get_ticks_msec()
	tree.create_timer(0.3).timeout.connect(func() -> void: f.cancelled = true)
	check((await _fetch_from("", f, 30.0)).code == 0 and Time.get_ticks_msec() - start < 1500, "over at once")
	f.cancelled = false
	start = Time.get_ticks_msec()
	check((await _fetch_from("", f, 0.4)).code == 0 and Time.get_ticks_msec() - start < 1500, "timed out")


func test_cancelling_an_import_that_waits() -> void:
	var l := _library()
	l._importing = true
	l._importer._fetcher = Fetcher.new()
	l._importer._fetcher.cancelled = true
	var out := []
	(func() -> void: out.append(await l.import_course({}))).call()
	l.cancel_import()
	await wait_until(func() -> bool: return not out.is_empty(), 1.0)
	check(out.size() == 1 and out[0].error == "Import cancelled.", "the second import is cancelled too: %s" % [out])
	l._importer._fetcher.free()


func test_course_fixes_follow_the_card_and_the_photo() -> void:
	var c := DemoCourse.build()
	var frame := GeoFrame.new(c.lat, c.lon)
	var h := c.holes[0]
	var back := (h.line[0] - h.line[1]).normalized()
	var tee := h.line[0] + back * 30.0
	var sand := h.pin + (h.line[1] - h.pin).normalized().rotated(PI / 2.0) * 32.0
	var step := frame.to_local(c.lat + 0.001, c.lon + 0.001) * 1000.0
	var lat_lon := func(p: Vector2) -> Array: return [c.lat + p.y / step.y, c.lon + p.x / step.x]
	var ring := func(at: Vector2, reach: float) -> Array:
		return range(8).map(func(k: int) -> Array:
			return lat_lon.call(at + Vector2.from_angle(k * TAU / 8.0) * reach))
	var length := h.length_m
	CourseFixes.apply(c, { add = [{ surface = float(Surface.TEE), ring = ring.call(tee, 6.0) }, { surface = float(Surface.BUNKER), ring = ring.call(sand, 6.0) }] })
	Scorecard.apply(c, [[5, 0, roundi((length + 30.0) / 0.9144)]])
	h = c.holes[0]
	check(h.par == 5, "par comes from the card")
	check_near(h.length_m, length + 30.0, 0.6, "the back tee moved to the new pad")
	check(c.surface_at(tee.x, tee.y) == Surface.TEE and c.surface_at(sand.x, sand.y) == Surface.BUNKER, "both are painted")
	var gone: Array = lat_lon.call(sand)
	CourseFixes.apply(c, { remove = [[float(Surface.BUNKER), gone[0], gone[1]]] })
	check(c.surface_at(sand.x, sand.y) != Surface.BUNKER, "a removed bunker is gone")
	var order := range(c.holes.size(), 0, -1).map(func(n: int) -> float: return float(n))
	var last := c.holes[-1].pin
	CourseFixes.apply(c, { order = order })
	check(c.holes[0].number == 1 and c.holes[0].pin == last, "holes are put in the tournament's order")


func test_a_scorecard_sets_every_tee_to_its_length() -> void:
	var c := DemoCourse.build()
	var had := c.holes[1].length_m
	var card := c.holes.map(func(o: HoleData) -> Array:
		var yards := roundi(o.length_m / 0.9144)
		return [o.par, 4 - o.number, yards + 20, yards - 10, roundi(yards * 0.8)])
	card[1] = []
	check(Scorecard.apply(c, card).is_empty(), "every tee found room")
	check(c.holes[1].length_m == had, "a hole without an entry is left alone")
	for i in [0, 2]:
		var h := c.holes[i]
		check(h.tees.size() == 3 and h.stroke_index == 4 - h.number, "three tees and the handicap")
		for k in 3:
			var t := h.tees[h.tee_for(k)]
			check_near(h.length_from(t) / 0.9144, card[i][2 + k], 0.6, "hole %d tee %d" % [h.number, k])
			check(c.surface_at(t.x, t.y) == Surface.TEE, "on a tee")
			check(rad_to_deg(c.normal_at(t.x, t.y).angle_to(Vector3.UP)) < 1.2, "level")
		check_near(h.length_m, h.length_from(h.tees[0]), 0.01, "the hole starts at the back tee")


func test_tees_without_room_stay_in_order_and_out_of_the_sand() -> void:
	var c := DemoCourse.build()
	var h := c.holes[0]
	var length := h.length_m
	h.tees = PackedVector2Array([h.tees[0]])
	# Sand everywhere the longest tee could go.
	var back := h.line[0] - (h.line[1] - h.line[0]).normalized() * 40.0
	var rings: Array[PackedVector2Array] = [Shapes.blob(back, (h.line[1] - h.line[0]).normalized().orthogonal(), 120.0, 14.0, 0)]
	c.areas.append({ surface = Surface.BUNKER, rings = rings })
	Scorecard.repaint(c, rings)
	Scorecard.apply(c, [[h.par, 0, roundi((length + 40.0) / 0.9144), roundi((length + 15.0) / 0.9144)]])
	check(h.length_from(h.tees[0]) >= h.length_from(h.tees[1]), "the back tee is the longest")
	check_near(h.length_m, h.length_from(h.tees[0]), 0.01, "and the hole starts there")
	for t in h.tees:
		check(c.surface_at(t.x, t.y) != Surface.BUNKER, "no tee in the sand")


func test_a_found_scorecard_must_belong_to_the_course() -> void:
	check(CardFinder._API.get_slice("/", 2) in Fetcher.HOSTS, "the scorecards may be downloaded")
	var c := DemoCourse.build()
	var answer := func(stretch: float) -> Dictionary:
		return { holes_data = c.holes.map(func(h: HoleData) -> Dictionary:
			var yards := h.length_m / 0.9144 * stretch
			return { number = float(h.number), par = float(h.par), handicap_index = 2.0, yardages = { white = roundf(yards * 0.9), black = roundf(yards), red = roundf(yards * 0.7), half = 0.0 } }) }
	var right := CardFinder.read(answer.call(1.03))
	check(right.size() == c.holes.size() and right[0].size() == 5 and right[0][2] > right[0][3] and right[0][3] > right[0][4], "longest, middle, shortest")
	var wrong := CardFinder.read(answer.call(1.2))
	var courses: Array[CourseData] = [c]
	var card := func(name: String, holes: Array) -> Dictionary: return { name = name, holes = holes }
	check(CardFinder.match_cards(courses, [card.call(c.name, wrong), card.call(c.name, right)] as Array[Dictionary]).get(0) == right, "the closest card is used")
	check(CardFinder.match_cards(courses, [card.call(c.name, wrong)] as Array[Dictionary]).is_empty(), "another course's card isn't")
	var near := CardFinder.read(answer.call(1.06))
	check(CardFinder.match_cards(courses, [card.call(c.name, near)] as Array[Dictionary]).size() == 1, "a fair fit with the same name is")
	check(CardFinder.match_cards(courses, [card.call("Elsewhere Golf Course", near)] as Array[Dictionary]).is_empty(), "with another name it isn't")
	courses.append(DemoCourse.build())
	check(CardFinder.match_cards(courses, [card.call(c.name, right)] as Array[Dictionary]).size() == 1, "two loops don't share a card")
	for bad: Variant in [null, [], { holes_data = "x" }, { holes_data = [1] }, { holes_data = [{ number = 1.0, par = 4.0, yardages = [] }] }, { holes_data = [{ number = 2.0, par = 4.0, yardages = { a = 300.0 } }] }]:
		check(CardFinder.read(bad).is_empty(), "damaged answers are ignored")


func test_the_same_tees_listed_twice_count_once() -> void:
	var holes := []
	for i in 9:
		holes.append({ number = i + 1.0, par = 4.0, handicap_index = i + 1.0, yardages = { web = 400.0, blue = 400.0, white = 350.0, red = 300.0 } })
	check(CardFinder.read({ holes_data = holes })[0] == [4, 1, 400, 350, 300], "back, middle and front: %s" % [CardFinder.read({ holes_data = holes })[0]])


## A front or middle tee of these holes has no dry ground at the right distance, so it uses the closest there is.
const NO_ROOM: Array[String] = ["r1783123 4", "r4091841 16", "w448674021 15"]


func test_every_built_in_course_matches_its_scorecard() -> void:
	var cards := ProjectSettings.globalize_path("res://").path_join("../art/courses/cards")
	for file in DirAccess.get_files_at(CourseLibrary.BUILTIN):
		if file.get_extension() != "course":
			continue
		var c := CourseLibrary.read_file(CourseLibrary.BUILTIN.path_join(file))
		var card: Array = JSON.parse_string(FileAccess.get_file_as_string(cards.path_join(file.get_basename() + ".json"))).holes
		check(card.size() == c.holes.size(), "%s has a card for every hole" % c.name)
		for h in c.holes:
			var row: Array = card[h.number - 1]
			check(h.par == int(row[0]), "%s hole %d: par" % [c.name, h.number])
			var lengths := Array(h.tees).map(func(t: Vector2) -> float: return h.length_from(t) / 0.9144)
			for yards: float in row.slice(2):
				var close: bool = lengths.any(func(y: float) -> bool: return absf(y - yards) <= 2.0)
				check(yards == 0.0 or close or "%s %d" % [file.get_basename(), h.number] in NO_ROOM, "%s hole %d: a tee at %d yards, has %s" % [c.name, h.number, yards, lengths])
