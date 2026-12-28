class_name Qr
## Turns short text into a QR code picture: byte mode, error correction M, versions 1 to 10 (213 bytes).

const _ECC: Array[int] = [10, 16, 26, 18, 24, 16, 18, 22, 22, 26]       ## check bytes per block
const _BLOCKS: Array[int] = [1, 1, 1, 2, 2, 4, 4, 4, 5, 5]
const _TOTAL: Array[int] = [26, 44, 70, 100, 134, 172, 196, 242, 292, 346]
const _ALIGN: Array[Array] = [[], [6, 18], [6, 22], [6, 26], [6, 30], [6, 34], [6, 22, 38], [6, 24, 42], [6, 26, 46], [6, 28, 50]]


## One pixel per module, with the white border a camera needs. Null if the text is too long.
static func image(text: String) -> Image:
	var bytes := text.to_utf8_buffer()
	var version := 1
	while version <= 10 and _capacity(version) < bytes.size():
		version += 1
	if version > 10:
		return null
	var size := 17 + 4 * version
	var dark := PackedByteArray()
	dark.resize(size * size)
	var fixed := dark.duplicate()
	_draw_patterns(dark, fixed, size, version)
	_draw_data(dark, fixed, size, _codewords(bytes, version))
	var img := Image.create(size + 8, size + 8, false, Image.FORMAT_L8)
	img.fill(Color.WHITE)
	for y in size:
		for x in size:
			if dark[y * size + x]:
				img.set_pixel(x + 4, y + 4, Color.BLACK)
	return img


static func _data_bytes(version: int) -> int:
	return _TOTAL[version - 1] - _ECC[version - 1] * _BLOCKS[version - 1]


static func _capacity(version: int) -> int:
	return _data_bytes(version) - (3 if version == 10 else 2)


static func _codewords(bytes: PackedByteArray, version: int) -> PackedByteArray:
	var bits: Array[int] = []
	_push(bits, 4, 4)
	_push(bits, bytes.size(), 16 if version == 10 else 8)
	for b in bytes:
		_push(bits, b, 8)
	var room := _data_bytes(version) * 8
	_push(bits, 0, mini(4, room - bits.size()))
	while bits.size() % 8:
		bits.append(0)
	var data := PackedByteArray()
	for i in range(0, bits.size(), 8):
		var b := 0
		for k in 8:
			b = b << 1 | bits[i + k]
		data.append(b)
	var pad := 0xEC
	while data.size() < _data_bytes(version):
		data.append(pad)
		pad ^= 0xEC ^ 0x11

	# Split into blocks (the later ones are a byte longer), add check bytes, then interleave.
	var count := _BLOCKS[version - 1]
	var short := floori(data.size() / float(count))
	var long_from := count - data.size() % count
	var generator := _generator(_ECC[version - 1])
	var blocks: Array[PackedByteArray] = []
	var checks: Array[PackedByteArray] = []
	var at := 0
	for i in count:
		var n := short + (1 if i >= long_from else 0)
		blocks.append(data.slice(at, at + n))
		checks.append(_remainder(blocks[i], generator))
		at += n
	var out := PackedByteArray()
	for i in short + 1:
		for b in blocks:
			if i < b.size():
				out.append(b[i])
	for i in _ECC[version - 1]:
		for c in checks:
			out.append(c[i])
	return out


static func _push(bits: Array[int], value: int, count: int) -> void:
	for i in range(count - 1, -1, -1):
		bits.append(value >> i & 1)


static func _mul(a: int, b: int) -> int:
	var r := 0
	for i in range(7, -1, -1):
		r = (r << 1) ^ ((r >> 7) * 0x11D)
		r ^= (b >> i & 1) * a
	return r


static func _generator(degree: int) -> PackedByteArray:
	var g := PackedByteArray()
	g.resize(degree)
	g[degree - 1] = 1
	var root := 1
	for i in degree:
		for j in degree:
			g[j] = _mul(g[j], root) ^ (g[j + 1] if j + 1 < degree else 0)
		root = _mul(root, 2)
	return g


static func _remainder(data: PackedByteArray, generator: PackedByteArray) -> PackedByteArray:
	var r := PackedByteArray()
	r.resize(generator.size())
	for b in data:
		var factor := b ^ r[0]
		r.remove_at(0)
		r.append(0)
		for i in r.size():
			r[i] ^= _mul(generator[i], factor)
	return r


static func _draw_patterns(dark: PackedByteArray, fixed: PackedByteArray, size: int, version: int) -> void:
	var put := func(x: int, y: int, on: bool) -> void:
		if x >= 0 and y >= 0 and x < size and y < size:
			dark[y * size + x] = int(on)
			fixed[y * size + x] = 1
	for i in size:
		put.call(6, i, i % 2 == 0)
		put.call(i, 6, i % 2 == 0)
	for corner: Vector2i in [Vector2i(3, 3), Vector2i(size - 4, 3), Vector2i(3, size - 4)]:
		for dy in range(-4, 5):
			for dx in range(-4, 5):
				var ring := maxi(absi(dx), absi(dy))
				put.call(corner.x + dx, corner.y + dy, ring != 2 and ring != 4)
	var spots: Array = _ALIGN[version - 1]
	for ay: int in spots:
		for ax: int in spots:
			if (ax == 6 and ay == 6) or (ax == 6 and ay == size - 7) or (ax == size - 7 and ay == 6):
				continue
			for dy in range(-2, 3):
				for dx in range(-2, 3):
					put.call(ax + dx, ay + dy, maxi(absi(dx), absi(dy)) != 1)
	# Format: level M (00) with mask 0, already protected and masked by the standard's constants.
	var format := 0x5412
	for i in 15:
		var on := bool(format >> i & 1)
		if i < 6:
			put.call(8, i, on)
		elif i < 8:
			put.call(8, i + 1, on)
		elif i == 8:
			put.call(7, 8, on)
		else:
			put.call(14 - i, 8, on)
		if i < 8:
			put.call(size - 1 - i, 8, on)
		else:
			put.call(8, size - 15 + i, on)
	put.call(8, size - 8, true)
	if version >= 7:
		var rem := version
		for i in 12:
			rem = (rem << 1) ^ ((rem >> 11) * 0x1F25)
		var info := version << 12 | rem
		for i in 18:
			var on := bool(info >> i & 1)
			var a := size - 11 + i % 3
			var b := floori(i / 3.0)
			put.call(a, b, on)
			put.call(b, a, on)


static func _draw_data(dark: PackedByteArray, fixed: PackedByteArray, size: int, data: PackedByteArray) -> void:
	var i := 0
	var right := size - 1
	var up := true
	while right >= 1:
		if right == 6:
			right = 5
		for step in size:
			var y := size - 1 - step if up else step
			for x: int in [right, right - 1]:
				if fixed[y * size + x]:
					continue
				var on := i < data.size() * 8 and bool(data[i >> 3] >> (7 - (i & 7)) & 1)
				i += 1
				dark[y * size + x] = int(on != ((x + y) % 2 == 0))
		up = not up
		right -= 2
