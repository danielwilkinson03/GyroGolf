extends SceneTree
## Applies art/courses/fixes/<id>.json to a course file and has the automated golfer play it.
##   godot --headless --path game -s res://tests/fix_course.gd -- <from-dir> <to-dir> <id> ...

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for id in args.slice(2):
		var c := CourseLibrary.read_file(args[0].path_join(id + ".course"))
		print(id, " ", c.name)
		CourseFixes.apply(c, JSON.parse_string(FileAccess.get_file_as_string("res://../art/courses/fixes/%s.json" % id)))
		var played := CoursePlayer.play_course(c)
		print("  PLAYED: %d strokes for par %d %s" % [played.strokes, played.par, played.stuck])
		CourseLibrary.write_file(c, args[1].path_join(id + ".course"))
	quit()
