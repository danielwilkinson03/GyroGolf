class_name CanopyMap
## Tree heights at about 1 m, from Meta and WRI's global canopy height map. It is stored as large
## GeoTIFF files that can be read in parts: first the index at the start of a file, then only the
## 512-pixel tiles over the course.

const _URL := "https://dataforgood-fb-data.s3.amazonaws.com/forests/v2/global/dinov3_global_chm_v2_ml3/chm/%s.tif"
const _FILE_PX := 32768
const _TILE_PX := 512
const _INDEX_BYTES := 40000

var frame: GeoFrame
var rect: Rect2i                     ## zoom-17 pixels
var metres := PackedByteArray()      ## height of the canopy, whole metres
var failed := false                  ## the download broke off, so trying again may help


## Awaitable. Null if there is no map here. Check `failed` before using it.
static func download(fetcher: Fetcher, p_frame: GeoFrame, area: Rect2, on_progress: Callable) -> CanopyMap:
	var m := CanopyMap.new()
	m.frame = p_frame
	m.rect = p_frame.pixel_rect(area, 2)
	var files: Array[Vector2i] = []
	var requests: Array[Dictionary] = []
	for fy in range(m.rect.position.y / _FILE_PX, (m.rect.end.y - 1) / _FILE_PX + 1):
		for fx in range(m.rect.position.x / _FILE_PX, (m.rect.end.x - 1) / _FILE_PX + 1):
			files.append(Vector2i(fx, fy))
			requests.append({ url = _URL % quadkey(fx, fy, 10), headers = PackedStringArray(["Range: bytes=0-%d" % (_INDEX_BYTES - 1)]) })
	var indexes := await fetcher.fetch_all(requests, _INDEX_BYTES * 2, func(_f: float) -> void: pass)
	requests.clear()
	var places: Array[Vector2i] = []
	for i in files.size():
		if not indexes[i].code in [206, 403, 404]: # the last two: no such file
			m.failed = true
			return m
		var tiles := read_index(indexes[i].body) if indexes[i].code == 206 else []
		if tiles.is_empty():
			continue
		var file_at := files[i] * _FILE_PX
		var part := Rect2i(file_at, Vector2i(_FILE_PX, _FILE_PX)).intersection(m.rect)
		for ty in range((part.position.y - file_at.y) / _TILE_PX, (part.end.y - 1 - file_at.y) / _TILE_PX + 1):
			for tx in range((part.position.x - file_at.x) / _TILE_PX, (part.end.x - 1 - file_at.x) / _TILE_PX + 1):
				var t: Vector2i = tiles[ty * (_FILE_PX / _TILE_PX) + tx]
				if t.y > 0 and t.y < 600000:
					places.append(file_at + Vector2i(tx, ty) * _TILE_PX)
					requests.append({ url = _URL % quadkey(files[i].x, files[i].y, 10), headers = PackedStringArray(["Range: bytes=%d-%d" % [t.x, t.x + t.y - 1]]) })
	if places.is_empty():
		return null
	var answers := await fetcher.fetch_all(requests, 700000, on_progress)
	var canvas := Image.create_empty(m.rect.size.x, m.rect.size.y, false, Image.FORMAT_L8)
	for i in places.size():
		if answers[i].code != 206:
			m.failed = true
			return m
		var data: PackedByteArray = answers[i].body.decompress(_TILE_PX * _TILE_PX, FileAccess.COMPRESSION_DEFLATE)
		if data.size() != _TILE_PX * _TILE_PX:
			return null
		var img := Image.create_from_data(_TILE_PX, _TILE_PX, false, Image.FORMAT_L8, data)
		canvas.blit_rect(img, Rect2i(0, 0, _TILE_PX, _TILE_PX), places[i] - m.rect.position)
	m.metres = canvas.get_data()
	return m


static func quadkey(x: int, y: int, zoom: int) -> String:
	var out := ""
	for i in range(zoom - 1, -1, -1):
		out += str(((x >> i) & 1) + 2 * ((y >> i) & 1))
	return out


## Where each tile sits in the file, as Vector2i(offset, bytes); empty if it isn't the format expected.
static func read_index(b: PackedByteArray) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if b.size() < 16 or b.decode_u16(0) != 0x4949 or b.decode_u16(2) != 42:
		return out
	var ifd := b.decode_u32(4)
	if ifd + 2 > b.size():
		return out
	var tags := {}
	for i in b.decode_u16(ifd):
		var at := ifd + 2 + i * 12
		if at + 12 > b.size():
			return out
		tags[b.decode_u16(at)] = [b.decode_u16(at + 2), b.decode_u32(at + 4), at + 8]
	var expected := { 256: _FILE_PX, 257: _FILE_PX, 258: 8, 259: 8, 317: 1, 322: _TILE_PX, 323: _TILE_PX }
	for tag: int in expected:
		if not tags.has(tag) or b.decode_u16(tags[tag][2]) != expected[tag]:
			return out
	var count := (_FILE_PX / _TILE_PX) ** 2
	for tag: int in [324, 325]:
		if not tags.has(tag) or tags[tag][0] != 4 or tags[tag][1] != count or b.decode_u32(tags[tag][2]) + count * 4 > b.size():
			return out
	var offsets := b.decode_u32(tags[324][2])
	var sizes := b.decode_u32(tags[325][2])
	for i in count:
		out.append(Vector2i(b.decode_u32(offsets + i * 4), b.decode_u32(sizes + i * 4)))
	return out


## Canopy height at a local position.
func at(p: Vector2) -> int:
	var x := floori(frame.px0 + p.x / frame.mx) - rect.position.x
	var y := floori(frame.py0 + p.y / frame.mz) - rect.position.y
	if x < 0 or y < 0 or x >= rect.size.x or y >= rect.size.y:
		return 0
	return metres[y * rect.size.x + x]


## The top of every tree crown at least `min_height` tall: Vector3(x, height, z).
func tree_tops(min_height: int) -> PackedVector3Array:
	const B := 4
	var w := rect.size.x
	var bw := rect.size.x / B
	var bh := rect.size.y / B
	var top := PackedByteArray()
	var where := PackedInt32Array()
	top.resize(bw * bh)
	where.resize(bw * bh)
	for by in bh:
		for bx in bw:
			var best := 0
			var best_i := 0
			for y in B:
				var i := (by * B + y) * w + bx * B
				for x in B:
					if metres[i + x] > best and metres[i + x] < 90:
						best = metres[i + x]
						best_i = i + x
			top[by * bw + bx] = best
			where[by * bw + bx] = best_i
	var out := PackedVector3Array()
	for by in range(1, bh - 1):
		for bx in range(1, bw - 1):
			var i := by * bw + bx
			var t := top[i]
			if t < min_height:
				continue
			# Highest of its neighbours; on a tie the first one wins.
			if top[i - 1] >= t or top[i - bw] >= t or top[i - bw - 1] >= t or top[i - bw + 1] >= t:
				continue
			if top[i + 1] > t or top[i + bw] > t or top[i + bw - 1] > t or top[i + bw + 1] > t:
				continue
			var px := where[i]
			out.append(Vector3(
				(rect.position.x + px % w + 0.5 - frame.px0) * frame.mx, t,
				(rect.position.y + px / w + 0.5 - frame.py0) * frame.mz))
	return out
