class_name HeightMap
## Ground heights from the open "Terrain Tiles" data set (terrarium PNGs, zoom 15).

const _URL := "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/15/%d/%d.png"
const _STEP := 4        ## zoom-17 pixels per height pixel
const _MAX_TILES := 64

var frame: GeoFrame
var rect: Rect2i        ## in height pixels
var values := PackedFloat32Array()
## True where the source is a laser or fine survey, so small shapes on the ground are real.
var fine := false
var sources := {}
## Some surveys include the sea floor. By the sea, ground below sea level is cut off before
## smoothing, or every shore would get a cliff.
var lowest := -1000.0


static func area_pixels(frame: GeoFrame, area: Rect2) -> Rect2i:
	var r := frame.pixel_rect(area, 40)
	var a := Vector2i(floori(r.position.x / float(_STEP)), floori(r.position.y / float(_STEP)))
	return Rect2i(a, Vector2i(ceili(r.end.x / float(_STEP)), ceili(r.end.y / float(_STEP))) - a)


## Awaitable. Null if heights could not be downloaded.
static func download(fetcher: Fetcher, p_frame: GeoFrame, area: Rect2, by_sea: bool, on_progress: Callable) -> HeightMap:
	var m := HeightMap.new()
	m.lowest = 0.0 if by_sea else -1000.0
	m.frame = p_frame
	m.rect = area_pixels(p_frame, area)
	var requests: Array[Dictionary] = []
	var tiles: Array[Vector2i] = []
	for ty in range(m.rect.position.y / 256, (m.rect.end.y - 1) / 256 + 1):
		for tx in range(m.rect.position.x / 256, (m.rect.end.x - 1) / 256 + 1):
			tiles.append(Vector2i(tx, ty))
			requests.append({ url = _URL % [tx, ty] })
	if tiles.size() > _MAX_TILES:
		return null
	var answers := await fetcher.fetch_all(requests, 400000, on_progress)
	for a in answers:
		if a.code != 200:
			return null
	var ok := [false]
	var task := WorkerThreadPool.add_task(func() -> void: ok[0] = m._read(tiles, answers))
	while not WorkerThreadPool.is_task_completed(task):
		await fetcher.get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(task)
	return m if ok[0] else null


func _read(tiles: Array[Vector2i], answers: Array[Dictionary]) -> bool:
	var canvas := Image.create_empty(rect.size.x, rect.size.y, false, Image.FORMAT_RGB8)
	var blur_m := 0.0
	for i in tiles.size():
		var img := Image.new()
		if img.load_png_from_buffer(answers[i].body) != OK or img.get_size() != Vector2i(256, 256):
			return false
		img.convert(Image.FORMAT_RGB8)
		canvas.blit_rect(img, Rect2i(0, 0, 256, 256), tiles[i] * 256 - rect.position)
		var source := str(answers[i].headers.get("x-amz-meta-x-imagery-sources", ""))
		for s in source.split(","):
			sources[s.strip_edges().get_slice("/", 0)] = true
		blur_m += _blur_for(source) / tiles.size()
	fine = blur_m < 12.0
	var d := canvas.get_data()
	values.resize(rect.size.x * rect.size.y)
	for i in values.size():
		values[i] = maxf(d[i * 3] * 256.0 + d[i * 3 + 1] + d[i * 3 + 2] / 256.0 - 32768.0, lowest)
	_blur(maxi(1, roundi(blur_m / (frame.mx * _STEP))))
	return true


## Metres to smooth over. 3 m laser surveys only need their steps taken off, 10 m ones have bigger
## steps, and satellite heights carry metres of noise.
static func _blur_for(source: String) -> float:
	if source.contains("ned19") or source.contains("lidar"):
		return 4.0
	if source.contains("ned") or source.contains("3dep"):
		return 9.0
	return 16.0


## Three box blurs in each direction come very close to a smooth bell-shaped one.
func _blur(radius: int) -> void:
	var w := rect.size.x
	var h := rect.size.y
	for i in 3:
		values = _blur_rows(values, w, h, radius)
		values = _blur_rows(values, h, w, radius)


## Blurs along rows and returns the grid turned on its side, so calling it twice does both ways.
static func _blur_rows(src: PackedFloat32Array, w: int, h: int, radius: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(src.size())
	var scale := 1.0 / (2 * radius + 1)
	for y in h:
		var row := y * w
		var last := row + w - 1
		var sum := src[row] * radius
		for x in radius:
			sum += src[mini(row + x, last)]
		for x in w:
			sum += src[mini(row + x + radius, last)]
			out[x * h + y] = sum * scale
			sum -= src[maxi(row + x - radius, row)]
	return out


## Fills a course height grid.
func sample(origin: Vector2, cell: float, cols: int, rows: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(cols * rows)
	var w := rect.size.x
	var fx0 := (frame.px0 + origin.x / frame.mx) / _STEP - 0.5 - rect.position.x
	var fz0 := (frame.py0 + origin.y / frame.mz) / _STEP - 0.5 - rect.position.y
	var dx := cell / frame.mx / _STEP
	var dz := cell / frame.mz / _STEP
	for r in rows:
		var fz := fz0 + r * dz
		var z := int(fz)
		fz -= z
		for c in cols:
			var fx := fx0 + c * dx
			var x := int(fx)
			fx -= x
			var i := z * w + x
			var top := values[i] + (values[i + 1] - values[i]) * fx
			var bottom := values[i + w] + (values[i + w + 1] - values[i + w]) * fx
			out[r * cols + c] = top + (bottom - top) * fz
	return out
