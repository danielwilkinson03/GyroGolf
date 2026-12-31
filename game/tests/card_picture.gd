extends Node
## Saves the scorecard picture players share: xvfb-run -a "$GODOT" --path game res://tests/card_picture.tscn -- out-dir


func _ready() -> void:
	var gallery := UiGallery.new()
	add_child(gallery)
	load("res://tests/gallery_records.gd")._history(gallery, 8)
	for i: int in [0, 3]:
		OS.low_processor_usage_mode = true   # as in the menus of the real app
		var path := await ScorecardPicture.save(self, gallery.ui.records.rounds[i], &"yards")
		print("CARD PICTURE '%s'" % path)
		DirAccess.copy_absolute(path, "%s/card-%d.png" % [OS.get_cmdline_user_args()[0], i])
	get_tree().quit()
