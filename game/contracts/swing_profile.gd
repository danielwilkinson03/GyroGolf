class_name SwingProfile
extends Dto
## A player's calibration, saved on their own phone.

var calibrated := false
var left_handed := false
## Rotation speed (rad/s) that counts as a 100% full swing.
var full_omega := 22.0
var putt_omega := 2.2
## Subtracted from every measured full swing.
var face_bias_deg := 0.0
var path_bias_deg := 0.0
