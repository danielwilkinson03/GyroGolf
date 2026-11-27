## Loads the bundled textures at runtime (raw files shipped with the app), with mipmaps.
class_name Tex

static var cache := {}

static func load_tex(path: String, srgb := true) -> Texture2D:
	if cache.has(path):
		return cache[path]
	var bytes := FileAccess.get_file_as_bytes(path)
	var img := Image.new()
	var err := OK
	if path.ends_with(".png"):
		err = img.load_png_from_buffer(bytes)
	else:
		err = img.load_jpg_from_buffer(bytes)
	if err != OK:
		push_error("texture load failed: " + path)
		return null
	img.generate_mipmaps()
	var t := ImageTexture.create_from_image(img)
	cache[path] = t
	return t

static func noise_tex(size: int, freq: float, seed: int, normal := false) -> NoiseTexture2D:
	var n := FastNoiseLite.new()
	n.seed = seed
	n.frequency = freq
	n.fractal_octaves = 4
	var t := NoiseTexture2D.new()
	t.width = size
	t.height = size
	t.seamless = true
	t.noise = n
	t.generate_mipmaps = true
	t.as_normal_map = normal
	if normal:
		t.bump_strength = 4.0
	return t
