class_name ShotSetup
extends Dto
## What the player chose before swinging.

var club_id: StringName = &"DR"
## Compass heading, degrees.
var aim_deg := 0.0
## Shot shaping, each -1..1. curve: - draw, + fade. height: - low, + high. spin: - less, + more.
var curve := 0.0
var height := 0.0
var spin := 0.0
