class_name SwingProfile
extends Dto
## A player's calibration, saved on their own phone.

## Rotation speed (rad/s) that counts as a 100% putt. Easy, natural putting strokes measure 2.5 to 4.8.
const PUTT_OMEGA := 6.0

var calibrated := false
var left_handed := false
## Rotation speed (rad/s) that counts as a 100% full swing.
var full_omega := 22.0
## Subtracted from every measured full swing.
var face_bias_deg := 0.0
var path_bias_deg := 0.0
## How much higher than at address this player's shaft is at impact in a full swing. The strike is
## judged against it.
var lift_bias_deg := 14.0
