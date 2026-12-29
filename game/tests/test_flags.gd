extends TestCase
## New flag positions, on every course that comes with the game.


func test_flags_on_every_bundled_course() -> void:
	var library := CourseLibrary.new()
	add_child(library)
	var kept := 0
	var total := 0
	for entry: Dictionary in library.list():
		var course := await library.load_course(entry.id)
		var stuck: Array[int] = []
		var far := 0.0
		var from := Time.get_ticks_usec()
		for h in course.holes:
			var places := {}
			for day in range(1, 11):
				var p := FlagPicker.pick(course, h, day)
				places[p] = true
				far += p.distance_to(h.pin) / 10.0 / course.holes.size()
				if p != h.pin:
					check(FlagPicker.suits(course, p), "%s hole %d: flag by the edge or on a slope" % [entry.name, h.number])
			total += 1
			if places.size() == 1:
				kept += 1
				stuck.append(h.number)
			else:
				check(places.size() > 4, "%s hole %d: the flag moves between rounds" % [entry.name, h.number])
		print("     %s: %.1f m from the course's own flag, %.2f ms each, nowhere else suits on %s" % [entry.name, far, (Time.get_ticks_usec() - from) / 10000.0 / course.holes.size(), stuck])
	print("     %d of %d holes keep their own flag" % [kept, total])
	check(kept * 10 <= total, "at least 9 holes in 10 get new flags: %d of %d don't" % [kept, total])


func test_same_seed_same_flag() -> void:
	var a := DemoCourse.build()
	var b := DemoCourse.build()
	for i in a.holes.size():
		check(FlagPicker.pick(a, a.holes[i], 5) == FlagPicker.pick(b, b.holes[i], 5), "repeatable on hole %d" % (i + 1))
	check(FlagPicker.pick(a, a.holes[0], 5) != FlagPicker.pick(a, a.holes[0], 6), "another number, another flag")
