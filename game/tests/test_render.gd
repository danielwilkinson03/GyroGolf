extends TestCase
## The drawn course must agree with the course the ball plays on, and always be light enough to play.

var course := DemoCourse.build()


func _ground() -> GroundData:
	var ground := GroundData.new(course)
	ground.build(func(_f: float) -> void: pass)
	return ground


func test_edges_on_screen_match_the_surface_the_ball_meets() -> void:
	var ground := _ground()
	var tested := 0
	for i in range(0, course.surfaces.size(), 397):
		var at: Vector2i = GroundData.CHANNELS.get(course.surfaces[i], Vector2i(-1, -1))
		if at.x < 0:
			continue
		@warning_ignore("integer_division")
		var texel := ground._zones[at.x].get_pixel(i % course.s_cols, i / course.s_cols)
		tested += 1
		check(texel[at.y] > 0.49, "surface %d is drawn at cell %d" % [course.surfaces[i], i])
	check(tested > 50, "enough cells tested: %d" % tested)


func test_nothing_mown_is_drawn_in_the_rough() -> void:
	var ground := _ground()
	for i in range(0, course.surfaces.size(), 397):
		if course.surfaces[i] == Surface.ROUGH:
			@warning_ignore("integer_division")
			var texel := ground._zones[0].get_pixel(i % course.s_cols, i / course.s_cols)
			check(maxf(maxf(texel.r, texel.g), maxf(texel.b, texel.a)) < 0.51, "only rough at cell %d" % i)


func test_hills_beyond_the_map_never_change_the_course() -> void:
	var end := course.origin + course.size_m()
	for p: Vector2 in [course.origin, end, (course.origin + end) * 0.5]:
		check(Trees.far_hills(course, p.x, p.y) == 0.0, "flat at %s" % p)
	check(absf(Trees.far_hills(course, end.x + 1.0, end.y)) < 0.01, "no step at the edge")


func test_trees_are_drawn_as_big_as_the_ones_the_ball_hits() -> void:
	var trees := Trees.new()
	trees.plan(course)
	for i in course.tree_count():
		var o := i * CourseData.TREE_STRIDE
		var d := i * Trees.FLOATS
		var model: Array = Trees.SPECIES.values()[trees._species[i]]
		var wide := Vector2(trees._data[d], trees._data[d + 2]).length()
		check_near(trees._data[d + 5] * model[0], course.trees[o + 2], 0.01, "height of tree %d" % i)
		check_near(wide * model[1], course.trees[o + 3], 0.01, "crown of tree %d" % i)
		check(trees._species[i] in Trees.KINDS[int(course.trees[o + 4])], "kind of tree %d" % i)
	trees.free()


func test_every_hour_and_weather_has_a_sky_and_enough_light() -> void:
	var light := SkyLight.new()
	add_child(light)
	for height in [-73.0, -5.0, 3.0, 15.0, 45.0, 88.0]:
		for cloud in [0.0, 0.5, 1.0]:
			for rain in [0.0, 1.0, 9.0]:
				var w := WeatherState.new()
				w.sun_elevation_deg = height
				w.cloud = cloud
				w.rain_mm_h = rain
				var id := SkyLight.look_for(w)
				check(ResourceLoader.exists("res://assets/nature/sky/%s.jpg" % id), "picture for %s" % id)
				light.apply(w)
				check(light.sun.light_energy >= 0.9, "light at sun %d, rain %d" % [height, rain])
				check(light.to_sun.y > 0.1, "light comes from above at sun %d" % height)
	light.queue_free()


func test_loads_a_course_twice() -> void:
	var view := CourseView.new()
	add_child(view)
	await view.load_course(course)
	await view.load_course(course)
	view.show_hole(course.holes[0])
	check(view.find_children("*", "Terrain", true, false).size() == 1, "the old ground is gone")
	view.queue_free()


func test_hole_items_stand_where_the_ball_is_played() -> void:
	var view := CourseView.new()
	add_child(view)
	await view.load_course(course)
	for hole in course.holes:
		view.show_hole(hole)
		var pin := course.pin_position(hole)
		check(view._items._flag.position.distance_to(pin) < 0.001, "flag in the hole on %d" % hole.number)
		await tree.process_frame
		for item: Node3D in view._items.get_children():
			var p := item.position
			check_near(p.y, course.height_at(p.x, p.z), 0.01, "%s on the ground" % item.name)
			check(course.surface_at(p.x, p.z) != Surface.WATER, "%s is not in the water" % item.name)
	view.queue_free()


## A flat square course with nothing on it but these areas.
func _with(areas: Array[Dictionary]) -> GroundData:
	var c := CourseData.new()
	c.cell = 4.0
	c.cols = 26
	c.rows = 26
	c.heights.resize(26 * 26)
	c.s_cell = 1.0
	c.s_cols = 100
	c.s_rows = 100
	c.surfaces.resize(100 * 100)
	c.surfaces.fill(Surface.ROUGH)
	c.areas = areas
	var ground := GroundData.new(c)
	ground._build_zones(func(_f: float) -> void: pass)
	return ground


func test_desert_goes_on_past_the_course_boundary() -> void:
	var c := _with([{ surface = Surface.DEEP_ROUGH, rings = [PackedVector2Array([Vector2(30, 0), Vector2(60, 0), Vector2(60, 100), Vector2(30, 100)])] }]).course
	for i in c.surfaces.size():
		c.surfaces[i] = Surface.ROUGH if i % 100 < 30 else Surface.DEEP_ROUGH if i % 100 < 60 else Surface.OUT
	for climate: String in ["desert", "temperate"]:
		c.climate = climate
		var ground := GroundData.new(c)
		ground._build_zones(func(_f: float) -> void: pass)
		var deep := func(x: int) -> float: return ground._zones[1].get_pixel(x, 50).b
		check(deep.call(10) < 0.05 and absf(deep.call(30) - 0.5) < 0.1, "grass and its edge stay")
		if climate == "desert":
			for x in range(40, 100):
				check(deep.call(x) > 0.95, "desert at %d" % x)
		else:
			check(deep.call(80) < 0.05, "grass beyond other courses")


func test_overlapping_ponds_have_no_line_between_them() -> void:
	var ground := _with([
		{ surface = Surface.WATER, rings = [PackedVector2Array([Vector2(10, 10), Vector2(60, 10), Vector2(60, 60), Vector2(10, 60)])] },
		{ surface = Surface.WATER, rings = [PackedVector2Array([Vector2(40, 20), Vector2(90, 20), Vector2(90, 50), Vector2(40, 50)])] },
	])
	for x in range(16, 84):
		check(ground._zones[1].get_pixel(x, 35).r > 0.95, "deep water at %d" % x)
	check_near(ground._zones[1].get_pixel(10, 35).r, 0.56, 0.03, "the real edge is still there")


func test_trees_and_ground_are_there_in_the_first_picture_after_a_cut() -> void:
	var trees := Trees.new()
	var camera := Camera3D.new()
	add_child(camera)
	add_child(trees)
	camera.make_current()
	trees.show_plan(course, trees.plan(course))
	for spot: Vector2 in [Vector2(0, 0), Vector2(-200, 200), Vector2(200, -200)]:
		camera.look_at_from_position(course.ground(spot.x, spot.y) + Vector3.UP * 2.0, course.ground(0, 30) + Vector3.UP)
		trees._process(0.0)
		check(trees._last == camera.global_position and trees._task < 0, "trees chosen at once at %s" % spot)
	check(trees.process_priority > 0, "the camera moves first")
	trees.queue_free()
	camera.queue_free()


func test_a_bare_course_in_bad_weather_still_loads() -> void:
	var bare := _with([]).course
	var hole := HoleData.new()
	hole.tees = PackedVector2Array([Vector2(50, 90)])
	hole.pin = Vector2(50, 10)
	hole.line = PackedVector2Array([Vector2(50, 90), Vector2(50, 10)])
	hole.length_m = 80.0
	bare.holes = [hole]
	var w := WeatherState.new()
	w.snow = true
	w.rain_mm_h = 20.0
	w.wind_ms = 40.0
	w.sun_elevation_deg = -80.0
	var view := CourseView.new()
	add_child(view)
	await view.set_weather(w)
	await view.load_course(bare)
	view.show_hole(hole)
	for level: StringName in [&"low", &"medium", &"high"]:
		view.set_quality(level)
		await view.set_weather(WeatherState.new())
	check(view._items._flag != null, "the flag is there")
	view.queue_free()


func test_ponds_can_mirror_every_tree() -> void:
	var ground := _ground()
	var image := ground.shade_image(Vector3(0.4, 0.7, 0.4).normalized())
	for i in range(0, course.tree_count(), 7):
		var o := i * CourseData.TREE_STRIDE
		var at := Vector2i(((Vector2(course.trees[o], course.trees[o + 1]) - course.origin) / ground._shade_cell).floor())
		var top := image.get_pixelv(at).b * 255.0 * GroundData.TOP_UNIT
		check(top > course.trees[o + 2] * 0.5, "treetop %d is %.1f of %.1f m" % [i, top, course.trees[o + 2]])


func test_decoration_stays_out_of_play() -> void:
	var c := CourseLibrary.read_file("res://course/builtin/w51990955.course")
	var plants := Undergrowth.plan(c)
	check(plants.size() > 20, "plants on the course: %d patches" % plants.size())
	for key: String in plants:
		var rows: PackedFloat32Array = plants[key]
		var p := Vector2(rows[3], rows[11])
		check(Scatter.from_play(c, p) >= 16.0, "%s is %.0f m from play" % [key, Scatter.from_play(c, p)])
		check(c.surface_at(p.x, p.y) not in [Surface.FAIRWAY, Surface.TEE, Surface.FRINGE, Surface.GREEN, Surface.BUNKER], "%s is not on mown turf" % key)
	var animals := Wildlife.plan(c)
	check(not animals.is_empty(), "animals at the ponds")
	for group in animals:
		var at := Vector2(group.at.x, group.at.z)
		if group.id == "duck":
			check(c.surface_at(at.x, at.y) == Surface.WATER, "ducks swim")
		else:
			check(Scatter.from_play(c, at) >= 22.0, "geese keep out of play")
	var house := Company.plan(c)
	check(house.is_empty() or Scatter.from_play(c, Vector2(house.at.x, house.at.z)) >= 48.0, "the clubhouse is out of play")


func test_other_groups_keep_their_distance() -> void:
	var c := CourseLibrary.read_file("res://course/builtin/w51990955.course")
	var company := Company.new()
	add_child(company)
	company.show_plan(c, {})
	var met := 0
	for hole in c.holes:
		company.show_hole(hole)
		met += company._placed
		for i in company._placed:
			var p := Vector2(company._people[i].position.x, company._people[i].position.z)
			check(Scatter.from_line(hole, p) > Company.CLEAR - 8.0, "person %d on hole %d" % [i, hole.number])
		for cart in company._carts:
			check(Scatter.from_line(hole, Vector2(cart.position.x, cart.position.z)) >= 8.0, "cart on hole %d" % hole.number)
	check(met > 0, "there are other people about")
	var night := WeatherState.new()
	night.sun_elevation_deg = -30.0
	company.apply(night)
	check(company._people.all(func(g: Golfer) -> bool: return not g.visible), "nobody plays at night")
	company.queue_free()


func test_weather_can_change_again_and_again() -> void:
	var view := CourseView.new()
	add_child(view)
	await view.load_course(course)
	view.show_hole(course.holes[0])
	await get_tree().process_frame
	var nodes := view.find_children("*", "", true, false).size()
	for i in 6:
		var w := WeatherState.new()
		w.sun_elevation_deg = [45.0, 5.0, -30.0][i % 3]
		w.cloud = i / 5.0
		w.rain_mm_h = 3.0 * (i % 2)
		await view.set_weather(w)
	check(view.find_children("*", "", true, false).size() == nodes, "nothing is left behind")
	view.queue_free()
	await get_tree().process_frame
