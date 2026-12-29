class_name ScorecardPicture
## Draws a finished round as a picture to share: the card, the course, the day and its weather.

const WIDTH := 1920
## A tournament's whole field wouldn't be readable.
const MAX_ROWS := 8
const PATH := "user://share/GyroGolf scorecard.png"


## What is in the picture, WIDTH wide and as high as it needs.
static func layout(r: RoundRecord, units: StringName) -> Control:
	var card := r.card.duplicate()
	if card.rows.size() > MAX_ROWS:
		card.rows = card.rows.slice(0, MAX_ROWS)
		if not card.rows.any(func(row: Dictionary) -> bool: return row.id == r.me):
			card.rows[-1] = r.my_row()
	var logo := Kit.label("GyroGolf", "Heading")
	logo.add_theme_color_override("font_color", Kit.INK)
	var plate := Pennant.with(logo)
	plate.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var course := Kit.label(r.course_name, "Title", true)
	var under := Kit.label("%s  ·  %s  ·  %s, wind %s" % [ScoreWords.date(r.at), ScorecardSheet.format_name(card.format), Kit.temperature(r.temp_c, units), Kit.wind(r.wind_ms, units)], "Body", true)
	under.add_theme_color_override("font_color", Kit.MIST)
	var result := Kit.label(ScorecardSheet.result(card), "Heading", true)
	var margin := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 64)
	margin.add_child(Kit.column([Kit.row([Kit.grow(Kit.column([course, under], 4)), plate], 48), result, ScorecardSheet.table(card)], 32))
	var back := PanelContainer.new()
	var ink := StyleBoxFlat.new()
	ink.bg_color = Kit.INK
	back.add_theme_stylebox_override("panel", ink)
	back.theme = Kit.theme()
	back.custom_minimum_size.x = WIDTH
	back.add_child(margin)
	return back


## Awaitable. Saves it and returns the path, or "" if that failed.
static func save(under: Node, r: RoundRecord, units: StringName) -> String:
	var port := SubViewport.new()
	port.disable_3d = true
	port.size = Vector2i(WIDTH, 1080)
	port.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var picture := layout(r, units)
	port.add_child(picture)
	under.add_child(port)
	# Wrapped lines know their height only once they have been laid out.
	for i in 3:
		await under.get_tree().process_frame
	port.size.y = ceili(picture.get_combined_minimum_size().y)
	for i in 2:
		await under.get_tree().process_frame
	# A menu where nothing changes isn't redrawn by itself, so waiting for the next picture could take forever.
	RenderingServer.force_draw(false)
	var image := port.get_texture().get_image()
	port.queue_free()
	if not image:
		return ""
	DirAccess.make_dir_recursive_absolute(PATH.get_base_dir())
	return PATH if image.save_png(PATH) == OK else ""
