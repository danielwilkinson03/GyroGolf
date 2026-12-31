class_name SettingsSheet
extends UiScreen

## The licences of the data ask for these lines.
const CREDITS := "Weather data by Open-Meteo.com (CC BY 4.0). Course data © OpenStreetMap contributors (ODbL). Scorecards © OpenStreetMap contributors (ODbL 1.0) via OpenGolfAPI. Tree heights by Meta and World Resources Institute (CC BY 4.0). Ground heights from AWS Terrain Tiles. Barlow typeface (SIL Open Font License)."


func build() -> void:
	backing()
	var s := ui.settings
	var player := Kit.button("Edit %s" % s.player.name, func() -> void: ui.open(PlayerSheet.new(s.player, _reopen, _my_place())))
	var swing := Kit.button("Set up again" if s.profile.calibrated else "Set up now", func() -> void: ui.open(CalibrationSheet.new()))
	page("Settings", Kit.scroll(Kit.column([
		Kit.setting("You", _left(player)),
		Kit.setting("Your swing", _left(swing)),
		Kit.setting("Distances", Kit.choice({ &"yards": "Yards", &"metres": "Metres" }, s.units, _change.bind("units"))),
		Kit.setting("Text size", Kit.choice({ &"off": "Normal", &"on": "Bigger" }, &"on" if s.tv_layout == &"on" else &"off", _change.bind("tv_layout"))),
		Kit.setting("With a TV", Kit.choice({ true: "Play on the TV", false: "Play on the phone" }, s.play_on_tv, _change.bind("play_on_tv"))),
		Kit.setting("Picture", Kit.choice({ &"auto": "Automatic", &"low": "Fast", &"medium": "Balanced", &"high": "Best" }, s.quality, _change.bind("quality"))),
		Kit.setting("Game sounds", _volume("effects_volume")),
		Kit.setting("Course sounds", _volume("ambience_volume")),
		Kit.setting("Talking caddie", _switch("caddie_voice")),
		Kit.setting("Commentary", _switch("commentary")),
		Kit.setting("Music", _switch("music")),
		Kit.setting("Replays", Kit.choice({ true: "Best shot of each hole", false: "Only when I ask" }, s.best_replay, _change.bind("best_replay"))),
		Kit.setting("Vibration", _switch("haptics")),
		Kit.setting("Your saved game", _left(Kit.button("Back up or restore", func() -> void: ui.open(BackupSheet.new())))),
		Kit.setting("Your stats", _left(Kit.button("Reset stats and achievements", func() -> void: ui.open(HistoryScreen.reset_question(ui))))),
		Kit.setting("New versions", Kit.choice({ true: "Tell me", false: "Don't look" }, s.check_updates, _change.bind("check_updates"))),
		Kit.setting("Problems", Kit.column([
			Kit.choice_buttons([["Send logs", func() -> void: send(&"share_logs")], ["Record swings", func() -> void: ui.open(RecordSheet.new())]]),
			Kit.label("Logs say what the app did. They hold no names or places.", "Small", true)], 8)),
		Kit.setting("Credits", Kit.label(CREDITS, "Small", true)),
	])))


## The owner's place in the lobby or round, which dresses them until they design a golfer.
func _my_place() -> int:
	var ids := ui.lobby.map(func(d: Dictionary) -> String: return d.id) if ui.in_lobby else []
	return maxi(ids.find(ui.my_id), 0)


func _change(value: Variant, key: String) -> void:
	ui.settings.set(key, value)
	ui.save_settings()


func _switch(key: String) -> Control:
	return Kit.choice({ true: "On", false: "Off" }, ui.settings.get(key), _change.bind(key))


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
