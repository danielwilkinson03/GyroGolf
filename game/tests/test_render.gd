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
