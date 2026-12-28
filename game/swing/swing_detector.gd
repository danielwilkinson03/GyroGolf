class_name SwingDetector
extends RefCounted
## Finds real swings in the phone's motion samples. STUB: detects nothing. Owned by the swing piece.
## Grip: phone held like a club, top edge toward the ball; x = right edge, y = top edge, z = out of screen.

signal address_set                      ## held still: ready to swing
signal backswing_started
signal top_reached
signal swung(result: SwingResult)       ## ball struck; the detector stops until armed again
signal missed(reason: String)           ## a swing too weak or broken off; still armed

## Numbers per sample: t_ms, gyro x y z (rad/s), acceleration x y z (m/s², incl. gravity).
## Acceleration is 0,0,0 when unavailable (old recordings), and detection must still work.
const STRIDE := 7

var profile := SwingProfile.new()
var putting := false
var armed := false


## Start looking for an address, then a swing.
func arm() -> void:
	armed = true


func disarm() -> void:
	armed = false


func feed(_samples: PackedFloat64Array) -> void:
	pass


## For the power meter: phase is idle, settling, address, back or down; value is a fraction of full.
func progress() -> Dictionary:
	return { phase = &"settling" if armed else &"idle", value = 0.0 }
