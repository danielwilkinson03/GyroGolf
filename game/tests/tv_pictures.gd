extends "res://tests/screenshots.gd"
## The real app played on a TV: saves what the phone shows, and what the TV shows after unpacking the
## very bytes the phone plugin gets, as TvPicture.kt does.
##   res://tests/tv_pictures.tscn -- <out-dir>


class Phone extends Object:
	var size: Vector2i
	var frame: PackedByteArray

	func startTv(width: int, height: int) -> void:
		size = Vector2i(width, height)

	func stopTv() -> void:
		pass

	func addTvFrame(bytes: PackedByteArray) -> void:
		frame = bytes

	func tvBacklog() -> int:
		return 0

	func hasMotion() -> bool:
		return false

	func stopMotion() -> void:
		pass

	func picture() -> Image:
		var small := size / 2
		var light := Image.create_from_data(size.x, size.y, false, Image.FORMAT_R8, frame.slice(0, size.x * size.y))
		var colour := Image.create_from_data(small.x, small.y, false, Image.FORMAT_RG8, frame.slice(size.x * size.y))
		var out := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGB8)
		for y in size.y:
			for x in size.x:
				var l := light.get_pixel(x, y).r
				var c := colour.get_pixel(x / 2, y / 2)
				var u := c.r - 128.0 / 255.0
				var v := c.g - 128.0 / 255.0
				out.set_pixel(x, y, Color(l + 1.5748 * v, l - 0.1873 * u - 0.4681 * v, l + 1.8556 * u))
		return out


var _phone := Phone.new()


func _run() -> void:
	Platform._phone = _phone
	Platform.has_tv = true
	super()


func _shoot(path: String) -> void:
	# The bytes arrive a few frames after the picture they hold.
	for i in 8:
		await get_tree().process_frame
	await super(path)
	if _phone.frame.is_empty():
		return _fail("no picture reached the TV")
	var got := _phone.picture()
	got.save_png(path.replace(".png", "-tv.png"))
	var app: App = get_child(0)
	var drawn := app.tv.screen.get_texture().get_image()
	drawn.convert(Image.FORMAT_RGB8)
	# The course moves between the two, so this compares the look, not each pixel.
	got.resize(32, 18, Image.INTERPOLATE_LANCZOS)
	drawn.resize(32, 18, Image.INTERPOLATE_LANCZOS)
	var off := got.compute_image_metrics(drawn, false)
	print("%s: the TV's colours are off by %.1f of 255" % [path.get_file(), off.mean])
	if off.mean > 6.0:
		_fail("wrong colours on the TV")
