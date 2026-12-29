extends TestCase
## An iPhone's browser gives about 60 motion samples a second, not the Android app's 200 or more.
## The real recordings, thinned to that rate, must still give every swing and no false ones.

const FOLDER := "../test/fixtures/swings"
const STEP_MS := 1000.0 / 60.0


func test_recordings_at_browser_rate() -> void:
	var folder := ProjectSettings.globalize_path("res://").path_join(FOLDER)
	for file in DirAccess.get_files_at(folder):
		if not file.ends_with(".json"):
			continue
		var rows: Array = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join(file)))
		var full := _swings(rows, 0.0, 0.0, file.begins_with("putt"))
		# The browser may start counting anywhere between two of the sensor's own samples.
		for phase in 4:
			var thin := _swings(rows, STEP_MS, phase * STEP_MS / 4.0, file.begins_with("putt"))
			check(thin.size() == int(file.split("-")[1]), "%s at 60 a second, start %d: %d swings" % [file, phase, thin.size()])
			for i in mini(thin.size(), full.size()):
				var a := full[i]
				var b := thin[i]
				check(absf(b.omega / a.omega - 1.0) < 0.1, "%s start %d swing %d: speed %.2f, was %.2f" % [file, phase, i, b.omega, a.omega])
				check(absf(b.face_deg - a.face_deg) < 3.0, "%s start %d swing %d: face %.1f, was %.1f" % [file, phase, i, b.face_deg, a.face_deg])
				check(absf(b.path_deg - a.path_deg) < 10.0, "%s start %d swing %d: path %.1f, was %.1f" % [file, phase, i, b.path_deg, a.path_deg])


func _swings(rows: Array, step: float, start: float, putting: bool) -> Array[SwingResult]:
	var found: Array[SwingResult] = []
	var d := SwingDetector.new()
	d.putting = putting
	d.swung.connect(func(s: SwingResult) -> void: found.append(s))
	var next: float = rows[0][0] + start
	for row: Array in rows:
		if row[0] < next:
			continue
		if step > 0.0:
			next += step
		if not d.armed:
			d.arm()
		var sample := PackedFloat64Array()
		for i in SwingDetector.STRIDE:
			sample.append(row[i] if i < row.size() else 0.0)
		d.feed(sample)
	return found
