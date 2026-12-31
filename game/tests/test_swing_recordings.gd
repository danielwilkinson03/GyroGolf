extends TestCase
## Replays the real recordings from a Pixel 9 Pro. Never change a recording or its count to pass.

const FOLDER := "../test/fixtures/swings"
## Fastest rotation (rad/s) each kind of swing really reaches.
const SPEEDS := { full = [15.0, 30.0], half = [10.0, 22.0], chip = [5.0, 13.0], putt = [1.5, 6.5] }


func test_every_recording() -> void:
	var folder := ProjectSettings.globalize_path("res://").path_join(FOLDER)
	var seen := 0
	for file in DirAccess.get_files_at(folder):
		if not file.ends_with(".json"):
			continue
		seen += 1
		var kind := file.split("-")[0]
		var expected := int(file.split("-")[1])
		var samples := _load(folder.path_join(file))
		var swings := _replay(samples, kind == "putt")
		check(swings.size() == expected, "%s: %d swings" % [file, swings.size()])
		for s in swings:
			check(s.omega > SPEEDS[kind][0] and s.omega < SPEEDS[kind][1], "%s: speed %.1f" % [file, s.omega])
			check(s.tempo > 1.0 and s.tempo < 6.0, "%s: tempo %.1f" % [file, s.tempo])
	check(seen >= 6, "found the recordings")


## The same swings in a mirror are a left-handed player's: same speed, same face and path.
func test_left_handed() -> void:
	var folder := ProjectSettings.globalize_path("res://").path_join(FOLDER)
	var lefty := SwingProfile.new()
	lefty.left_handed = true
	for file in ["full-3-pixel9pro-b5.json", "chip-3-pixel9pro.json", "putt-5-pixel9pro.json"]:
		var samples := _load(folder.path_join(file))
		var right := _replay(samples, file.begins_with("putt"))
		for i in range(0, samples.size(), SwingDetector.STRIDE):
			samples[i + 2] *= -1.0
			samples[i + 3] *= -1.0
		var left := _replay(samples, file.begins_with("putt"), lefty)
		check(left.size() == int(file.split("-")[1]), file + " left-handed count")
		for i in mini(left.size(), right.size()):
			check_near(left[i].omega, right[i].omega, 0.01, file + " speed")
			check_near(left[i].face_deg, right[i].face_deg, 0.1, file + " face")
			check_near(left[i].path_deg, right[i].path_deg, 0.1, file + " path")


func test_waggles_are_not_putts_either() -> void:
	var path := ProjectSettings.globalize_path("res://").path_join(FOLDER).path_join("waggle-0-pixel9pro.json")
	check(_replay(_load(path), true).is_empty(), "waggles while putting")


## Players take the putter back until the meter reaches the flag, so it must not promise less than they get.
func test_the_putting_meter_foretells_the_stroke() -> void:
	var d := SwingDetector.new()
	d.putting = true
	var seen := { back = 0.0, putts = 0 }
	d.swung.connect(func(s: SwingResult) -> void:
		seen.putts += 1
		check_near(seen.back, s.power, 0.15, "putt %d: meter at the top" % seen.putts))
	var samples := _load(ProjectSettings.globalize_path("res://").path_join(FOLDER).path_join("putt-5-pixel9pro.json"))
	for i in range(0, samples.size(), SwingDetector.STRIDE):
		if not d.armed:
			d.arm()
		d.feed(samples.slice(i, i + SwingDetector.STRIDE))
		var now := d.progress()
		if now.phase == &"back":
			seen.back = now.value
	check(seen.putts == 5, "all five putts")


## Calibrating with the real full swings must make them straight, 100% shots.
func test_calibration_with_real_swings() -> void:
	var folder := ProjectSettings.globalize_path("res://").path_join(FOLDER)
	for file in ["full-3-pixel9pro-b5.json", "full-3-pixel9pro.json"]:
		var samples := _load(folder.path_join(file))
		var c := Calibration.new()
		var p := SwingProfile.new()
		c.start(p)
		c.feed(samples)
		await tree.process_frame
		check(p.calibrated, file + " calibrates")
		for s in _replay(samples, false, p):
			check_near(s.power, 1.0, 0.25, file + " power")
			check_near(s.face_deg, 0.0, 12.0, file + " face")
			check_near(s.path_deg, 0.0, 12.0, file + " path")


func _load(path: String) -> PackedFloat64Array:
	var samples := PackedFloat64Array()
	for row: Array in JSON.parse_string(FileAccess.get_file_as_string(path)):
		for i in SwingDetector.STRIDE:
			samples.append(row[i] if i < row.size() else 0.0)
	return samples


## Armed again after every swing, like calibration, which is harder than one swing at a time.
func _replay(samples: PackedFloat64Array, putting: bool, profile := SwingProfile.new()) -> Array[SwingResult]:
	var swings: Array[SwingResult] = []
	var d := SwingDetector.new()
	d.putting = putting
	d.profile = profile
	d.swung.connect(func(s: SwingResult) -> void: swings.append(s))
	d.arm()
	for i in range(0, samples.size(), SwingDetector.STRIDE):
		if not d.armed:
			d.arm()
		d.feed(samples.slice(i, i + SwingDetector.STRIDE))
	return swings
