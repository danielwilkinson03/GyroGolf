class_name OwnWeatherSheet
extends UiScreen
## The player's own wind, temperature and rain. Changes apply as they are made.

const FROM := { 0: "N", 45: "NE", 90: "E", 135: "SE", 180: "S", 225: "SW", 270: "W", 315: "NW" }
## mm an hour -> words.
const RAIN := { 0.0: "Dry", 1.5: "Light", 4.0: "Steady", 9.0: "Heavy" }

var _config: RoundConfig
var _changed: Callable
var _wind := Kit.label("", "Stat")
var _temp := Kit.label("", "Stat")
var _hint := Kit.label("", "Small", true)


func _init(config: RoundConfig, changed: Callable) -> void:
	super()
	_config = config
	_changed = changed


func build() -> void:
	backing()
	var from := posmod(roundi(_config.own_wind_from_deg / 45.0), 8) * 45
	page("Your own weather", Kit.scroll(Kit.column([
		Kit.setting("Wind", _with_figure(Kit.slider(_config.own_wind_ms, 0.0, WeatherService.MAX_OWN_WIND_MS, 0.5, func(v: float) -> void:
			_config.own_wind_ms = v
			_update()), _wind)),
		Kit.setting("Blows from", Kit.choice(FROM, from, func(v: int) -> void: _config.own_wind_from_deg = v)),
		Kit.setting("Temperature", _with_figure(Kit.slider(_config.own_temp_c, -5.0, 40.0, 1.0, func(v: float) -> void:
			_config.own_temp_c = v
			_update()), _temp)),
		Kit.setting("Rain", Kit.choice(RAIN, _config.own_rain_mm_h, func(v: float) -> void:
			_config.own_rain_mm_h = v
			_update())),
		_hint,
	])), [Kit.button("Done", back, "Primary")])
	_update()


func back() -> void:
	super()
	_changed.call()


func _with_figure(slider: HSlider, figure: Label) -> Control:
	figure.custom_minimum_size.x = 210
	figure.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return Kit.row([Kit.grow(slider), figure])


func _update() -> void:
	_wind.text = "Calm" if _config.own_wind_ms < 0.25 else Kit.wind(_config.own_wind_ms, ui.settings.units)
	_temp.text = Kit.temperature(_config.own_temp_c, ui.settings.units)
	var w := WeatherService.own(_config)
	_hint.text = "It snows at this temperature." if w.snow else "Rain softens the ground, so the ball rolls less." if w.rain_mm_h > 0.0 else "Warm air lets the ball fly a little farther, cold air a little less."


## One line for the setup screen.
static func describe(config: RoundConfig, units: StringName) -> String:
	var w := WeatherService.own(config)
	var wind := "no wind" if w.wind_ms < 0.25 else "%s from the %s" % [Kit.wind(w.wind_ms, units), Kit.compass(w.wind_from_deg)]
	return "%s, %s, %s" % [Kit.temperature(w.temp_c, units), wind, "snow" if w.snow else "rain" if w.rain_mm_h > 0.0 else "dry"]
