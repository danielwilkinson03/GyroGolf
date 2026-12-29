class_name GameSettings
extends Dto
## Everything remembered on this phone. App saves it to user://settings.dat.

var player := PlayerInfo.new()
var profile := SwingProfile.new()
var last_round := RoundConfig.new()
var units: StringName = &"yards"      ## yards or metres
var quality: StringName = &"auto"     ## auto, low, medium, high
var effects_volume := 0.8
var ambience_volume := 0.6
var haptics := true
## Bigger text for watching on a TV: auto (on while casting), on, off.
var tv_layout: StringName = &"auto"
## Turn the picture wide while a TV shows it and there is nothing to press.
var tv_fill := true

var caddie_voice := true
var commentary := true
var music := true
## Show the best shot of each hole again before the scorecard.
var best_replay := true
## Look for a newer version of the game when it starts.
var check_updates := true
