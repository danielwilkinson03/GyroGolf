extends Node
## Autoload `Platform`: everything that needs the phone itself. On a computer it does nothing.
## STUB: no sensors yet. Owned by the phone piece, together with android/ (the native plugin).

## SwingDetector.STRIDE numbers per sample, in time order, never dropped while the game draws.
signal motion(samples: PackedFloat64Array)
signal cast_changed(casting: bool)
## {thermal: 0..6, battery: 0..100, charging: bool, power_saver: bool}
signal device_changed(info: Dictionary)
## A QR code or link opened the app with this join text.
signal join_link(text: String)

var casting := false
var has_motion := false
var haptics_on := true


func start_motion() -> void:
	pass


func stop_motion() -> void:
	pass


## kind: tick, address, strike, error.
func haptic(_kind: StringName) -> void:
	pass


## Opens a QR scanner; the answer arrives as `join_link`.
func scan_join_code() -> void:
	pass


## Opens Android's "Cast screen" picker. False if there is none.
func open_cast_picker() -> bool:
	return false


## Adds a line to the app's own log file. No names, places or network details.
func log_line(tag: String, text: String) -> void:
	print("[%s] %s" % [tag, text])


## Opens the share sheet with the log files, or a swing recording.
func share_logs() -> void:
	pass


func share_file(_path: String) -> void:
	pass


## Keeps raw samples between start and stop; stop returns the saved file's path.
func start_recording() -> void:
	pass


func stop_recording(_label: String) -> String:
	return ""
