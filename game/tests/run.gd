extends SceneTree
## Runs every tests/test_*.gd: each `test_*` method, awaited, on a fresh object.
##   godot --headless --path game -s res://tests/run.gd [-- name-filter]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var filter := "" if OS.get_cmdline_user_args().is_empty() else OS.get_cmdline_user_args()[0]
	var ran := 0
	var failed := 0
	for file in DirAccess.get_files_at("res://tests"):
		if not (file.begins_with("test_") and file.ends_with(".gd")) or (filter != "" and not file.contains(filter)):
			continue
		var script: GDScript = load("res://tests/" + file)
		if not script or not script.can_instantiate():
			print("FAIL %s does not load" % file)
			failed += 1
			continue
		for m in script.get_script_method_list():
			if not m.name.begins_with("test_"):
				continue
			var t: TestCase = script.new()
			t.tree = self
			root.add_child(t)
			await t.call(m.name)
			ran += 1
			if not t.failures.is_empty() or t.checks == 0:
				failed += 1
				print("FAIL %s %s: %s" % [file, m.name, "; ".join(t.failures) if t.checks else "made no checks (crashed?)"])
			else:
				print("ok   %s %s" % [file, m.name])
			t.queue_free()
	print("%d tests, %d failed" % [ran, failed])
	quit(1 if failed or ran == 0 else 0)
