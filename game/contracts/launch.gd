class_name Launch
extends Dto
## Ball launch conditions at impact.

var speed := 0.0            ## m/s
var launch_deg := 0.0       ## above horizontal
var azimuth_deg := 0.0      ## relative to the aim, + = right
var spin_rpm := 0.0
var spin_axis_deg := 0.0    ## + = curves right
var club_speed := 0.0       ## m/s, for the readout
var loft_deg := 0.0         ## of the club; 0 = putter or unknown
