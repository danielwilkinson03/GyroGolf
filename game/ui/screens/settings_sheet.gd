class_name SettingsSheet
extends UiScreen

## The licences of the data ask for these lines.
const CREDITS := "Weather data by Open-Meteo.com (CC BY 4.0). Course data © OpenStreetMap contributors (ODbL). Tree heights by Meta and World Resources Institute (CC BY 4.0). Ground heights from AWS Terrain Tiles. Barlow typeface (SIL Open Font License)."


func build() -> void:
	backing()
	var s := ui.settings
	var player := Kit.button("Edit %s" % s.player.name, func() -> void: ui.open(PlayerSheet.new(s.player, _reopen)))
	var swing := Kit.button("Set up again" if s.profile.calibrated else "Set up now", func() -> void: ui.open(CalibrationSheet.new()))
	page("Settings", Kit.scroll(Kit.column([
		Kit.setting("You", _left(player)),
		Kit.setting("Your swing", _left(swing)),
		Kit.setting("Distances", Kit.choice({ &"yards": "Yards", &"metres": "Metres" }, s.units, _change.bind("units"))),
		Kit.setting("Text size", Kit.choice({ &"auto": "Bigger when casting", &"on": "Always bigger", &"off": "Normal" }, s.tv_layout, _change.bind("tv_layout"))),
		Kit.setting("Picture", Kit.choice({ &"auto": "Automatic", &"low": "Fast", &"medium": "Balanced", &"high": "Best" }, s.quality, _change.bind("quality"))),
		Kit.setting("Game sounds", _volume("effects_volume")),
		Kit.setting("Course sounds", _volume("ambience_volume")),
		Kit.setting("Vibration", Kit.choice({ true: "On", false: "Off" }, s.haptics, _change.bind("haptics"))),
		Kit.setting("Backup", _left(Kit.button("Back up and restore", func() -> void: ui.open(BackupSheet.new())))),
		Kit.setting("Problems", Kit.column([
			Kit.choice_buttons([["Send logs", func() -> void: send(&"share_logs")], ["Record swings", func() -> void: ui.open(RecordSheet.new())]]),
			Kit.label("Logs say what the app did. They hold no names or places.", "Small", true)], 8)),
		Kit.setting("Credits", Kit.label(CREDITS, "Small", true)),
	])))


func _change(value: Variant, key: String) -> void:
	ui.settings.set(key, value)
	ui.save_settings()


## Saved when the finger lifts, not on every step.
func _volume(key: String) -> Control:
	var s := Kit.slider(ui.settings.get(key), 0.0, 1.0, 0.05, func(v: float) -> void: ui.settings.set(key, v))
	s.drag_ended.connect(func(_changed: bool) -> void: ui.save_settings())
	return s


func _left(b: Button) -> Button:
	b.size_flags_horizontal = SIZE_SHRINK_BEGIN
	return b


func _reopen() -> void:
	ui.save_settings()
	ui.close(self)
	ui.open(SettingsSheet.new())
