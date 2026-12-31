class_name ConditionsSheet
extends UiScreen
## Today's weather in full, and what each part of it does to the ball.

var _list := Kit.column([], 16)
var _work := BackgroundWork.new()
var _player_id := ""                   ## whose drives these are


func build() -> void:
	backing(Color(Kit.INK, 0.95))
	page("Conditions", Kit.scroll(_list))
	var w := ui.weather
	var player: PlayerInfo = ui.settings.player
	var play := ui.page() as PlayScreen
	if play and play.turn and ui.players.has(play.turn.player_id):
		_player_id = play.turn.player_id
		player = ui.players[_player_id]
	var altitude := ui.course.altitude_m if ui.course else 0.0
	var wind := "Calm"
	if roundi(w.wind_ms) > 0:
		wind = "%s from the %s" % [Kit.wind(w.wind_ms, ui.settings.units), Kit.compass(w.wind_from_deg)]
	var gusty := w.gust_ms - w.wind_ms >= 2.0
	if gusty:
		wind += ", gusts %s" % Kit.wind(w.gust_ms, ui.settings.units)
	_list.add_child(Kit.label(_source(w), "Small", true))
	var wind_effect := _add("Wind", wind)
	var air_effect := _add("Air", "%s, %d%% humidity" % [Kit.temperature(w.temp_c, ui.settings.units), roundi(w.humidity)])
	var sky_effect := _add("Sky", Kit.sky(w)[0])
	var ground_effect := _add("Ground", Kit.ground(w))
	if ui.course:
		var stimp := BallPhysics.green_speed(ui.course, w)
		var usual := ui.course.stimp
		_add("Greens", "%.1f on the Stimpmeter" % stimp).text = "About their usual speed." if absf(stimp - usual) < 0.25 else "Faster than usual here." if stimp > usual else "Slower than usual here."

	add_child(_work)
	var found: Array[Dictionary] = []
	await _work.run(func() -> void: found.append(Conditions.effects(w, altitude, player)))
	var change := found[0]
	wind_effect.text = ("Gusts can still push the ball a little." if gusty else "No wind to allow for.") if roundi(w.wind_ms) == 0 else "Drives finish %s straight into it and %s straight downwind." % [_change(change.into), _change(change.with)]
	air_effect.text = "Drives carry %s compared with a mild day at sea level." % _change(change.air)
	ground_effect.text = "Drives roll %s compared with usual turf." % _change(change.ground)
	if w.rain_mm_h >= Conditions.RAIN_SEEN:
		sky_effect.text = "Wet club face: drives carry %s, and wedges stop later." % _change(change.rain)
	elif w.snow:
		sky_effect.text = "Too light to wet the club face. The snow on the ground is what changes your shots."
	elif w.fog >= 0.15 and not w.thunder:
		sky_effect.text = "Harder to see far, but the ball flies the same."
	else:
		sky_effect.text = "Dry. The sky changes the light, not the ball."


## True once every line is filled in, for the tests and pictures.
func ready_to_read() -> bool:
	return _list.find_children("*", "Label", true, false).all(func(l: Label) -> bool: return l.text != "")


func _source(w: WeatherState) -> String:
	if ui.config.weather != &"live":
		return "You chose %s weather for this round." % String(Kit.WEATHERS.get(ui.config.weather, "this")).to_lower()
	if w.live:
		return "Live from Open-Meteo.com, read again for every hole. Ground from the last week's rain and sun."
	return "Live weather can't be reached, so this is saved or typical weather."


## A row of the page. Returns the line that says what it does, empty until that is worked out.
func _add(name: String, value: String) -> Label:
	var title := Kit.label(name, "Small")
	title.custom_minimum_size.x = 190
	title.size_flags_vertical = SIZE_SHRINK_BEGIN
	var effect := Kit.label("", "Body", true)
	_list.add_child(Kit.row([title, Kit.grow(Kit.column([Kit.label(value, "Strong", true), effect], 2))]))
	return effect


func _change(m: float) -> String:
	var text := Kit.distance(absf(m), ui.settings.units)
	return "about the same" if text.begins_with("0 ") else text + (" further" if m > 0.0 else " shorter")


func handle_event(name: StringName, data: Dictionary) -> void:
	if name in [&"shot", &"hole", &"outcome"] or (name == &"turn" and data.player_id != _player_id):
		ui.close(self)
