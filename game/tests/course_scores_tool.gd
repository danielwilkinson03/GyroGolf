extends SceneTree
## Writes game/rivals/course_scores.gd from what tests/rival_scores.gd printed for the tour level.
##   godot --headless --path game -s res://tests/course_scores_tool.gd -- <file with its output> ...

## A few rounds say little about one hole. Each measured average counts as this many rounds against
## what a hole of that par and length usually costs.
const USUAL_WEIGHT := 5.0


func _initialize() -> void:
	var sums := {}
	for path in OS.get_cmdline_user_args():
		for line in FileAccess.get_file_as_string(path).split("\n"):
			if not line.begins_with("SCORES "):
				continue
			var d: Dictionary = JSON.parse_string(line.trim_prefix("SCORES "))
			if d.level != "tour":
				continue
			var s: Dictionary = sums.get_or_add(d.course, { rounds = 0, holes = [] })
			for i: int in d.holes.size():
				if s.holes.size() == i:
					s.holes.append(0.0)
				s.holes[i] += d.holes[i] * d.rounds
			s.rounds += int(d.rounds)
	var out := "class_name CourseScores\n## A tour pro's average over par on each hole of the season's courses, in a light wind: course id ->\n## [[par, average], ...]. Made by tests/course_scores_tool.gd; don't edit by hand.\n\nconst TOUR := {\n"
	for id: String in sums:
		var course := CourseLibrary.read_file(CourseLibrary.BUILTIN.path_join(id + ".course"))
		out += "\t# %s, from %d rounds\n\t\"%s\": [" % [course.name, sums[id].rounds, id]
		var parts := PackedStringArray()
		for i in course.holes.size():
			var usual := FieldScores.usual(course.holes[i])
			parts.append("[%d, %.2f]" % [course.holes[i].par, (sums[id].holes[i] + usual * USUAL_WEIGHT) / (sums[id].rounds + USUAL_WEIGHT)])
		out += ", ".join(parts) + "],\n"
	FileAccess.open("res://rivals/course_scores.gd", FileAccess.WRITE).store_string(out + "}\n")
	print("%d courses" % sums.size())
	quit()
