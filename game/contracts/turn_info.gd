class_name TurnInfo
extends Dto
## Everything the screen needs for the shot about to be played.

var player_id := ""
var player_name := ""
var hole := 1
var par := 4
var stroke := 1
var ball := Vector3.ZERO
var pin := Vector3.ZERO
var distance_m := 0.0
var elevation_m := 0.0                   ## pin above ball
var lie := Surface.TEE
var putting := false
var setup := ShotSetup.new()
var suggested_club: StringName = &"DR"
var club_name := "Driver"
## Predicted ball positions for the current club, aim and shape, without wind.
var preview := PackedVector3Array()
var preview_carry_m := 0.0
## Swing strength that reaches the target: a SwingResult.power, or for putts omega / SwingProfile.PUTT_OMEGA.
var target_power := 1.0
## Other players' balls: id -> Vector3 (holed balls left out).
var balls := {}
## Who may take the last shot again now, "" for nobody, and how many mulligans they have left.
var mulligan_for := ""
var mulligans_left := 0
## Contests only: player id -> [metres, or ContestRules.NO_MARK], one for each try so far.
var marks := {}
