class_name Calibration
extends RefCounted
## Learns a player's full swing from three swings. STUB, owned by the swing piece.

signal updated(swings_done: int, message: String)
signal finished(profile: SwingProfile)

const SWINGS := 3


func start(profile: SwingProfile) -> void:
	profile.calibrated = true
	finished.emit.call_deferred(profile)


func cancel() -> void:
	pass


func feed(_samples: PackedFloat64Array) -> void:
	pass
