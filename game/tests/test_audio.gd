extends TestCase

var audio: GameAudio
var heard: Array[StringName] = []


func _start() -> void:
	audio = GameAudio.new()
	add_child(audio)
	audio.played.connect(func(sound: StringName) -> void:
		if sound != &"bird" and sound != &"thunder":
			heard.append(sound))


## What was heard since the last call.
func _take() -> Array[StringName]:
	var out := heard.duplicate()
	heard.clear()
	return out


func _turn(lie := Surface.FAIRWAY, club := &"7I", stroke := 2) -> TurnInfo:
	var t := TurnInfo.new()
	t.player_id = "a"
	t.lie = lie
	t.stroke = stroke
	t.distance_m = 140.0
	t.pin = Vector3(0, 0, -140)
	t.setup.club_id = club
	t.putting = club == &"PT"
	return t


## A 4 second shot that lands at 3.0 s, bounces at 3.5 s and ends `short` metres from the pin.
func _shot(outcome := ShotResult.REST, short := 20.0) -> ShotResult:
	var r := ShotResult.new()
	r.points = PackedVector3Array([Vector3.ZERO, Vector3(0, 28, -70), Vector3(0, 0, -115), Vector3(0, 1, -118), Vector3(0, 0, -119), Vector3(0, 0, -140 + short)])
	r.times = PackedFloat32Array([0.0, 1.5, 3.0, 3.25, 3.5, 4.0])
	r.hit_times = PackedFloat32Array([3.0, 3.5])
	r.hit_kinds = PackedStringArray(["bounce", "bounce"])
	r.outcome = outcome
	r.end = r.points[-1]
	r.launch.speed = 50.0
	return r


func _shot_event(club: StringName, shot: ShotResult, strike := 1.0) -> Dictionary:
	var s := SwingResult.new()
	s.power = 1.0
	s.strike = strike
	return { player_id = "a", club_id = club, aim_deg = 0.0, swing = s.to_dict(), shot = shot.to_dict() }


func _weather(changes := {}) -> WeatherState:
	return WeatherState.new().from_dict(changes)


func test_every_event_has_its_sound() -> void:
	_start()
	var turn := _turn()
	var expected := [
		[&"hole", {}, &"ui_hole"], [&"turn", turn.to_dict(), &"ui_turn"],
		[&"swing_state", { state = "arming" }, &"ui_ready"], [&"swing_state", { state = "address" }, &"ui_address"],
		[&"swing_state", { state = "back" }, &"whoosh"], [&"swing_state", { state = "down" }, &"whoosh"],
		[&"swing_state", { state = "missed" }, &"ui_missed"], [&"practice", _shot_event(&"7I", _shot()), &"lie_turf"],
		[&"shot", _shot_event(&"7I", _shot()), &"strike_iron"], [&"outcome", { penalty = 1 }, &"ui_penalty"],
		[&"scorecard", {}, &"ui_scorecard"], [&"round_over", {}, &"ui_round_over"], [&"notice", {}, &"ui_notice"],
		[&"calibration", { done = 0, state = "address" }, &"ui_address"], [&"calibration", { done = 1, state = "missed" }, &"ui_missed"],
		[&"calibration", { done = 5, finished = true }, &"ui_done"],
		[&"import_done", { ok = true }, &"ui_done"], [&"joined", { ok = false }, &"ui_missed"], [&"cast", { on = true }, &"ui_done"],
	]
	for e: Array in expected:
		audio.handle_event(e[0], e[1])
		if e[0] == &"shot":
			audio.shot_time(4.0)
		var got := _take()
		check(e[2] in got, "%s plays %s, got %s" % [e[0], e[2], got])
	audio.handle_event(&"swing_state", { state = "idle" })
	check(_take().is_empty(), "idle is silent")


func test_strike_follows_club_and_lie() -> void:
	_start()
	for c: Array in [[&"DR", Surface.TEE, [&"strike_driver"]], [&"5W", Surface.FAIRWAY, [&"strike_wood", &"lie_turf"]],
			[&"7I", Surface.ROUGH, [&"strike_iron", &"lie_rough"]], [&"SW", Surface.BUNKER, [&"strike_wedge", &"lie_sand"]],
			[&"9I", Surface.PATH, [&"strike_iron", &"lie_path"]], [&"PT", Surface.GREEN, [&"strike_putter"]]]:
		audio.handle_event(&"turn", _turn(c[1], c[0]).to_dict())
		_take()
		audio.handle_event(&"shot", _shot_event(c[0], _shot()))
		var got := _take()
		check(got == Array(c[2], TYPE_STRING_NAME, &"", null), "%s from %s: %s" % [c[0], Surface.NAMES[c[1]], got])
	audio.handle_event(&"shot", _shot_event(&"7I", _shot(), 0.2))
	check(&"strike_mishit" in _take(), "an off-centre hit clanks")


func test_turn_updates() -> void:
	_start()
	var t := _turn()
	audio.handle_event(&"turn", t.to_dict())
	_take()
	t.preview = PackedVector3Array([Vector3.ZERO])
	audio.handle_event(&"turn", t.to_dict())
	check(_take().is_empty(), "the preview arriving is silent")
	t.setup.club_id = &"8I"
	audio.handle_event(&"turn", t.to_dict())
	check(_take() == [&"ui_club"], "changing club")
	for i in 20:
		t.setup.aim_deg += 1.0
		audio.handle_event(&"turn", t.to_dict())
	check(_take() == [&"ui_tick"], "fast aiming does not buzz")


func test_landings_on_time() -> void:
	_start()
	audio.handle_event(&"turn", _turn().to_dict())
	audio.handle_event(&"shot", _shot_event(&"7I", _shot(ShotResult.WATER)))
	_take()
	var at := {}
	for frame in 260:
		var t := frame / 60.0
		audio.shot_time(t)
		for sound in _take():
			at[sound] = at.get(sound, []) + [t]
	check(at.get(&"land_turf", []).size() == 2, "two bounces: %s" % at)
	check_near(at[&"land_turf"][0], 3.0, 0.02, "first bounce")
	check_near(at[&"land_turf"][1], 3.5, 0.02, "second bounce")
	check_near(at.get(&"land_water", [0.0])[0], 4.0, 0.02, "splash")


func test_skip_plays_only_the_ending() -> void:
	_start()
	audio.handle_event(&"turn", _turn().to_dict())
	audio.handle_event(&"shot", _shot_event(&"7I", _shot(ShotResult.HOLED, 0.0)))
	_take()
	audio.shot_time(0.5)
	audio.shot_time(4.0)
	check(_take() == [&"cup"], "skipping leaves out the bounces but not the cup")
	audio.handle_event(&"outcome", { strokes = 2, penalty = 0, done = true })
	check(_take() == [&"clap_big"], "an eagle gets a big hand")


## On a guest's phone the host's outcome can arrive before the ball has landed.
func test_early_outcome_waits_for_the_ball() -> void:
	_start()
	audio.handle_event(&"turn", _turn().to_dict())
	audio.handle_event(&"shot", _shot_event(&"7I", _shot(ShotResult.HOLED, 0.0)))
	_take()
	audio.shot_time(2.9)
	audio.handle_event(&"outcome", { strokes = 2, penalty = 0, done = true })
	check(_take().is_empty(), "no applause while the ball is in the air")
	audio.shot_time(3.0)
	audio.shot_time(3.5)
	audio.shot_time(4.0)
	check(_take() == [&"land_turf", &"land_turf", &"cup", &"clap_big"], "then every landing, the cup and the applause")
	audio.shot_time(4.1)
	check(_take().is_empty(), "applause comes once")


func test_new_turn_forgets_the_last_shot() -> void:
	_start()
	audio.handle_event(&"turn", _turn().to_dict())
	audio.handle_event(&"shot", _shot_event(&"7I", _shot(ShotResult.HOLED, 0.0)))
	audio.handle_event(&"turn", _turn(Surface.FAIRWAY, &"7I", 3).to_dict())
	_take()
	audio.shot_time(4.0)
	audio.handle_event(&"outcome", { strokes = 2, penalty = 0, done = true })
	check(_take().is_empty(), "nothing left of a shot that was cut short")


func test_every_kind_of_hit_has_its_sound() -> void:
	_start()
	for kind: String in ["bounce", "tree", "sand", "splash", "cup", "flag"]:
		audio.handle_event(&"turn", _turn().to_dict())
		var shot := _shot()
		shot.hit_kinds = PackedStringArray([kind])
		shot.hit_times = PackedFloat32Array([3.0])
		audio.handle_event(&"shot", _shot_event(&"7I", shot))
		_take()
		audio.shot_time(3.0)
		check(_take() == [GameAudio.HIT_SOUNDS.get(kind)], "%s is heard" % kind)


func test_atmosphere_follows_weather() -> void:
	_start()
	check(audio._atmosphere().is_empty(), "nothing before a round")
	var set_weather := func(changes: Dictionary) -> Dictionary:
		audio.handle_event(&"round", { weather = _weather(changes).to_dict() })
		return audio._atmosphere()
	var calm: Dictionary = set_weather.call({ wind_ms = 1.0, gust_ms = 1.0 })
	var storm: Dictionary = set_weather.call({ wind_ms = 15.0, gust_ms = 22.0, rain_mm_h = 12.0, thunder = true })
	check(calm.gale == 0.0 and calm.rain == 0.0 and calm.crickets == 0.0, "calm day: %s" % calm)
	check(storm.gale > 0.1 and storm.downpour > 0.1 and storm.birds == 0.0 and storm.breeze > calm.breeze, "storm: %s" % storm)
	check(audio._bird_activity() == 0.0, "no birds in thunder")
	check(set_weather.call({ sun_elevation_deg = -20.0 }).crickets > 0.0, "crickets at night")
	set_weather.call({})
	check(audio._bird_activity() > 0.5, "birds by day")
	audio.handle_event(&"menu", {})
	check(audio._atmosphere().is_empty(), "leaving the round ends it")


func test_buttons_click() -> void:
	_start()
	var b := Button.new()
	add_child(b)
	b.pressed.emit()
	check(_take() == [&"ui_tap"], "a button clicks")


## Listens to the real mix, at full volume: first a full drive on a pleasant day, then a storm, more
## strikes than could ever happen, and a crowd, all at once.
func test_no_clipping() -> void:
	_start()
	seed(1)
	audio.set_volume(1.0, 1.0)
	var before_limiter := AudioEffectCapture.new()
	var after := AudioEffectCapture.new()
	before_limiter.buffer_length = 4.0
	after.buffer_length = 4.0
	AudioServer.add_bus_effect(0, before_limiter, 0)
	AudioServer.add_bus_effect(0, after)
	_full_atmosphere({})
	await tree.create_timer(0.3).timeout
	_peak(before_limiter) # Throw away the tail of the tests before this one.
	audio.handle_event(&"turn", _turn(Surface.TEE, &"DR").to_dict())
	audio.handle_event(&"swing_state", { state = "down" })
	await tree.create_timer(0.25).timeout
	audio.handle_event(&"shot", _shot_event(&"DR", _shot()))
	await tree.create_timer(0.6).timeout
	var drive := _peak(before_limiter)
	check(drive > 0.3 and drive < 1.0, "a drive is loud but fits without the limiter (%.2f)" % drive)
	_peak(after)
	_full_atmosphere({ wind_ms = 18.0, gust_ms = 25.0, rain_mm_h = 20.0, thunder = true })
	for i in 6:
		audio.handle_event(&"shot", _shot_event(&"7I", _shot()))
		audio.handle_event(&"round_over", {})
	await tree.create_timer(1.0).timeout
	var pile := _peak(before_limiter)
	var out := _peak(after)
	check(pile > 1.0, "the pile-up is a real test (%.2f)" % pile)
	check(out > 0.3 and out <= 0.95, "everything at once never clips (%.2f)" % out)
	AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)
	AudioServer.remove_bus_effect(0, 0)


## Starts a round with its background sounds already faded in.
func _full_atmosphere(changes: Dictionary) -> void:
	audio.handle_event(&"round", { weather = _weather(changes).to_dict() })
	for layer in GameAudio.LOOPS:
		audio._levels[layer] = audio._atmosphere().get(layer, 0.0)


func _peak(capture: AudioEffectCapture) -> float:
	var peak := 0.0
	for frame in capture.get_buffer(capture.get_frames_available()):
		peak = maxf(peak, maxf(absf(frame.x), absf(frame.y)))
	return peak
