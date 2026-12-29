class_name UpdateSheet
extends ConfirmSheet
## Says what happens next, because the browser takes over after "Download".


func _init(version: String) -> void:
	super("Version %s is ready" % version, "Your browser will download it. When it's done, open the file and tap Update. Your settings, courses and saved round stay as they are.",
		"Download", func() -> void: send(&"get_update"))
	_kind = "Primary"
