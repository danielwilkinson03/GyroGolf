class_name ScoreChart
extends Control
## Scores from round to round, oldest on the left, each worked out over 18 holes so short and long
## rounds compare. Lower on the chart is better, as on a scorecard.

const LEFT := 84.0
const RIGHT := 96.0
const TOP := 28.0
const BOTTOM := 28.0

var _values := PackedFloat32Array()    ## strokes over par


func _init(values: PackedFloat32Array) -> void:
	_values = values
	custom_minimum_size = Vector2(0, 340)
	mouse_filter = MOUSE_FILTER_IGNORE


## A whole-number scale around the values, always showing par if it is close.
static func scale_for(values: PackedFloat32Array) -> Dictionary:
	var low := INF
	var high := -INF
	for v in values:
		low = minf(low, v)
		high = maxf(high, v)
	if low > 0.0 and low < 12.0:
		low = 0.0
	var step := 1.0
	for s: float in [2.0, 5.0, 10.0, 20.0, 50.0, 100.0]:
		if (high - low) / step > 4.0:
			step = s
	low = floorf(low / step) * step
	high = ceilf(high / step) * step
	return { low = low, high = maxf(high, low + step), step = step }


func _draw() -> void:
	if _values.is_empty():
		return
	var s := scale_for(_values)
	var y_of := func(v: float) -> float: return remap(v, s.high, s.low, TOP, size.y - BOTTOM)
	var line: float = s.low
	while line <= s.high + 0.01:
		var y: float = y_of.call(line)
		draw_line(Vector2(LEFT, y), Vector2(size.x - RIGHT, y), Color(Kit.MIST, 0.45) if line == 0.0 else Kit.LINE, 2.0)
		draw_string(Kit.NARROW, Vector2(0, y + 11.0), Kit.to_par(roundi(line)), HORIZONTAL_ALIGNMENT_RIGHT, LEFT - 18.0, 32, Kit.MIST)
		line += s.step
	var points := PackedVector2Array()
	for i in _values.size():
		var x := remap(i, 0, maxi(_values.size() - 1, 1), LEFT + 14.0, size.x - RIGHT - 14.0)
		points.append(Vector2(x, y_of.call(_values[i])))
	if points.size() > 1:
		draw_polyline(points, Kit.CHALK, 4.0, true)
	for i in points.size():
		var last := i == points.size() - 1
		draw_circle(points[i], 13.0 if last else 10.0, Kit.INK)
		draw_circle(points[i], 9.0 if last else 6.0, Kit.CHALK, true, -1.0, true)
	draw_string(Kit.NARROW, points[-1] + Vector2(22, 14), Kit.to_par(roundi(_values[-1])), HORIZONTAL_ALIGNMENT_LEFT, -1, 42, Kit.CHALK)
