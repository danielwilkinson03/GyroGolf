class_name SwingResult
extends Dto
## One measured swing (SwingDetector -> game). Signs are already mirrored for left-handers.

var putt := false
## 1.0 = the player's calibrated full swing. For putts use `omega`.
var power := 0.0
## Peak rotation speed from the top through impact, rad/s.
var omega := 0.0
## Degrees, + = open (ball starts right for a right-hander).
var face_deg := 0.0
## Degrees, + = in-to-out.
var path_deg := 0.0
## Backswing time / downswing time.
var tempo := 0.0
## 0..1, how centred the strike was.
var strike := 1.0
var back_angle_deg := 0.0
