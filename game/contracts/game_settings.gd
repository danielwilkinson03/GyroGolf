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
## Bigger text and buttons on the phone: on or off.
var tv_layout: StringName = &"off"
## While a TV is there: true plays on the TV with the phone as the remote, false on the phone.
var play_on_tv := true

var caddie_voice := true
var commentary := true
var music := true
## Show the best shot of each hole again before the scorecard.
var best_replay := true
## Look for a newer version of the game when it starts.
var check_updates := true
