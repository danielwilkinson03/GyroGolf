class_name ConditionsSheet
extends UiScreen
## Today's weather in full, and what each part of it does to the ball.

var _list := Kit.column([], 16)
var _work := BackgroundWork.new()


func build() -> void:
	backing(Color(Kit.INK, 0.95))
	page("Conditions", Kit.scroll(_list))
	var w := ui.weather
	var player: PlayerInfo = ui.settings.player
	var play := ui.page() as PlayScreen
	if play and play.turn and ui.players.has(play.turn.player_id):
		player = ui.players[play.turn.player_id]
	var altitude := ui.course.altitude_m if ui.course else 0.0
	add_child(_work)
	var change: Array[Dictionary] = []
	await _work.run(func() -> void: change.append(Conditions.effects(w, altitude, player)))
	_show(w, change[0])


func _show(w: WeatherState, change: Dictionary) -> void:
	var units := ui.settings.units
	_list.add_child(Kit.label(_source(w), "Small", true))
	var wind := "Calm"
	var wind_effect := "No wind to allow for."
	if roundi(w.wind_ms) > 0:
		wind = "%s from the %s" % [Kit.wind(w.wind_ms, units), Kit.compass(w.wind_from_deg)]
		if w.gust_ms - w.wind_ms >= 2.0:
			wind += ", gusts %s" % Kit.wind(w.gust_ms, units)
		wind_effect = "Drives finish %s straight into it and %s straight downwind." % [_change(change.into), _change(change.with)]
	_add("Wind", wind, wind_effect)
	var air := "%s, %d%% humidity" % [Kit.temperature(w.temp_c, units), roundi(w.humidity)]
	_add("Air", air, "Drives carry %s compared with a mild day at sea level." % _change(change.air))
	if w.snow or w.rain_mm_h >= Conditions.RAIN_SEEN:
		_add("Sky", Kit.sky(w)[0], "Wet club face: drives carry %s, and wedges stop later." % _change(change.rain))
	elif w.fog >= 0.15:
		_add("Sky", Kit.sky(w)[0], "Harder to see far, but the ball flies the same.")
	else:
		_add("Sky", Kit.sky(w)[0], "Dry. The sky changes the light, not the ball.")
	var stimp := BallPhysics.green_speed(ui.course, w) if ui.course else 0.0
	_add("Ground", Kit.ground(w), "Drives roll %s compared with usual turf." % _change(change.ground))
	if stimp > 0.0:
		var usual := ui.course.stimp
		var than := "about their usual speed" if absf(stimp - usual) < 0.25 else "faster than usual here" if stimp > usual else "slower than usual here"
		_add("Greens", "%.1f on the Stimpmeter" % stimp, "That is %s." % than)


func _source(w: WeatherState) -> String:
	if ui.config.weather != &"live":
		return "You chose %s weather for this round." % String(Kit.WEATHERS.get(ui.config.weather, "this")).to_lower()
	if w.live:
		return "Live from Open-Meteo.com when the round started. Ground from the last week's rain and sun."
	return "Live weather can't be reached, so this is saved or typical weather."


func _add(name: String, value: String, effect: String) -> void:
	var title := Kit.label(name, "Small")
	title.custom_minimum_size.x = 190
	title.size_flags_vertical = SIZE_SHRINK_BEGIN
	_list.add_child(Kit.row([title, Kit.grow(Kit.column([Kit.label(value, "Strong", true), Kit.label(effect, "Body", true)], 2))]))


func _change(m: float) -> String:
	var text := Kit.distance(absf(m), ui.settings.units)
	return "about the same" if text.begins_with("0 ") else text + (" further" if m > 0.0 else " shorter")


func handle_event(name: StringName, _data: Dictionary) -> void:
	if name in [&"shot", &"hole"]:
		ui.close(self)
