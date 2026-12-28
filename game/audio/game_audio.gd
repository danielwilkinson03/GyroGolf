class_name GameAudio
extends Node
## Sound effects and course atmosphere, driven only by game events. STUB, owned by the sound piece.


func handle_event(_name: StringName, _data: Dictionary) -> void:
	pass


## Called every frame while a shot is drawn: seconds since the strike. Play ShotResult.hit_* on time.
func shot_time(_t: float) -> void:
	pass


func set_volume(_effects: float, _ambience: float) -> void:
	pass
