class_name HolePlan
## Works out the holes of a course from the map: which lines belong to it, which loop they are in,
## and where the tees, green and pin of each are. Fills in what mappers left out.


class Draft:
	var number := 0
	var par := 0
	var stroke_index := 0
	var name := ""
	var loop := ""                    ## name of the course within a club, if tagged
	var line := PackedVector2Array()  ## tee to green
	var green: Array = []             ## rings; empty = none mapped
	var pin := Vector2.ZERO
	var tees := PackedVector2Array()
	var made_tees := false            ## the map had no tee, so one must be shaped

	func start() -> Vector2:
		return line[0]

	## Which way the hole sets off.
	func ahead() -> Vector2:
		return (Shapes.point_along(line, 40.0) - start()).normalized()


const _MAX_LOOPS := 6


## The loops of holes on this course, main one first: [{name, holes: Array[Draft], guessed: bool}].
static func build(map: OsmMap) -> Array[Dictionary]:
	var greens := _of(map, Surface.GREEN)
	var tees := _of(map, Surface.TEE)
	var drafts := _drafts(map)
	for d in drafts:
		_orient(d, greens, tees)
		_find_green(d, greens, map.pins)
	var guessed := false
	if drafts.is_empty():
		drafts = _guess_holes(map, greens, tees)
		guessed = true
	if drafts.is_empty():
		return []
	var loops := _split_loops(drafts)
	var used: Array[Draft] = []
	for loop: Dictionary in loops:
		used.append_array(loop.holes)
	_give_tees(used, tees, map.tee_spots)
	for loop: Dictionary in loops:
		loop.guessed = guessed
		for d: Draft in loop.holes:
			_finish(d)
	return loops


static func _of(map: OsmMap, surface: int) -> Array[Dictionary]:
	return map.shapes.filter(func(s: Dictionary) -> bool: return s.surface == surface)


# ---------- which lines ----------

static func _drafts(map: OsmMap) -> Array[Draft]:
	var ours: Array[Draft] = []
	var stray: Array[Draft] = []
	var course_name := _loop_name(map.course.name).to_lower()
	var stems := map.hole_lines.map(func(h: Dictionary) -> String: return _name_stem(str(h.tags.get("name:en", h.tags.get("name", "")))))
	for h in map.hole_lines:
		var t: Dictionary = h.tags
		var d := Draft.new()
		d.line = h.line
		var ref := str(t.get("ref", ""))
		d.number = _first_number(ref)
		d.par = clampi(_first_number(str(t.get("par", ""))), 0, 6)
		if d.par < 3:
			d.par = 0
		d.stroke_index = clampi(_first_number(str(t.get("handicap", t.get("handicap:men", "")))), 0, 18)
		d.name = str(t.get("name:en", t.get("name", ""))).left(40)
		var stem := _name_stem(d.name)
		d.loop = _loop_name(str(t.get("golf:course:name", t.get("course:name", ""))).left(60))
		if d.loop == "" and stem != d.name and stems.count(stem) >= 3:
			d.loop = _loop_name(stem) # "Valley 10", "Valley 11": this is the Valley course
		if d.loop == "" and ref.length() > 1 and not ref[0].is_valid_int() and d.number > 0:
			d.loop = ref.rstrip("0123456789 -#")
		if stem != d.name:
			d.name = "" # just a number
		if Shapes.line_length(d.line) < 25.0:
			continue
		match _owner(map, d, course_name):
			1: ours.append(d)
			0: stray.append(d)
	# Lines outside every outline only fill numbers this course is missing.
	for d in stray:
		if d.number > 0 and ours.size() and not ours.any(func(o: Draft) -> bool: return o.number == d.number):
			ours.append(d)
	return ours


## 1 = this course's, 0 = nobody's but close by, -1 = another course's.
static func _owner(map: OsmMap, d: Draft, course_name: String) -> int:
	var loop := d.loop.to_lower()
	if loop != "" and loop == course_name:
		return 1
	var inside := _share_inside(map.course, d.line)
	var smallest := INF
	var other := {}
	for o in map.others:
		if loop != "" and _loop_name(o.name).to_lower() == loop:
			other = o
			break
		if (o.area < map.course.area or inside < 0.5) and o.area < smallest and _share_inside(o, d.line) > maxf(0.5, inside - 0.2):
			other = o
			smallest = o.area
	if not other.is_empty():
		# A club's outline can hold the outlines of its courses. Those are loops of this course.
		if other.area > map.course.area or _share_inside(map.course, other.pieces[0][0]) < 0.6:
			return -1
		if d.loop == "":
			d.loop = _loop_name(other.name)
		return 1
	if inside >= 0.5:
		return 1
	for rings: Array in map.course.pieces:
		if Shapes.edge_distance(rings[0], Shapes.point_along(d.line, Shapes.line_length(d.line) * 0.5)) < 80.0:
			return 0
	return -1


## "Faldo 14th" and "Hole 2, Par 4" are numbers, not names. Returns what is left without them.
static func _name_stem(name: String) -> String:
	return RegEx.create_from_string("(?i)[\\s,#-]*(hole)?[\\s#-]*\\d+(st|nd|rd|th)?([\\s,-]*par\\s*\\d)?$").sub(name, "").strip_edges()


## "The Majlis Course" and "Majlis" are the same loop.
static func _loop_name(name: String) -> String:
	return RegEx.create_from_string("(?i)^the\\s+|\\s+(course|holes?|nine)$").sub(name.strip_edges(), "", true)


static func _share_inside(c: Dictionary, line: PackedVector2Array) -> float:
	var length := Shapes.line_length(line)
	var hits := 0
	for i in 9:
		var p := Shapes.point_along(line, length * (i + 0.5) / 9.0)
		for rings: Array in c.pieces:
			if Shapes.contains(rings, p):
				hits += 1
				break
	return hits / 9.0


static func _first_number(text: String) -> int:
	var digits := ""
	for ch in text:
		if ch.is_valid_int():
			digits += ch
		elif digits != "":
			break
	return digits.left(3).to_int()


# ---------- greens and tees ----------

## Most lines run tee to green; turn round the ones drawn backwards.
static func _orient(d: Draft, greens: Array[Dictionary], tees: Array[Dictionary]) -> void:
	var a := d.line[0]
	var b := d.line[-1]
	var forward := _nearest(greens, b) + _nearest(tees, a)
	var backward := _nearest(greens, a) + _nearest(tees, b)
	if backward + 20.0 < forward:
		d.line.reverse()


static func _nearest(shapes: Array[Dictionary], p: Vector2) -> float:
	var best := 60.0
	for s in shapes:
		if Shapes.contains(s.rings, p):
			return 0.0
		if Shapes.bounds(s.rings[0]).grow(best).has_point(p):
			best = minf(best, Shapes.edge_distance(s.rings[0], p))
	return best


static func _find_green(d: Draft, greens: Array[Dictionary], pins: PackedVector2Array) -> void:
	var end := d.line[-1]
	var best := 35.0
	for g in greens:
		if not Shapes.bounds(g.rings[0]).grow(best).has_point(end):
			continue
		var dist := 0.0 if Shapes.contains(g.rings, end) else Shapes.edge_distance(g.rings[0], end)
		if dist < best:
			best = dist
			d.green = g.rings
	d.pin = end
	if d.green.is_empty():
		return
	var found := 30.0
	for p in pins: # shared greens have several pins
		if p.distance_to(end) < found and _is_deep(d.green, p):
			found = p.distance_to(end)
			d.pin = p
	if found == 30.0 and not _is_deep(d.green, end):
		d.pin = Shapes.deepest_point(d.green)


## Far enough from the edge that the cup is fairly on the green.
static func _is_deep(rings: Array, p: Vector2) -> bool:
	return Shapes.contains(rings, p) and Shapes.edge_distance(rings[0], p) > 2.5


## Gives every mapped tee to the one hole it fits best.
static func _give_tees(drafts: Array[Draft], tees: Array[Dictionary], spots: PackedVector2Array) -> void:
	var found := spots.duplicate()
	for t in tees:
		var ring: PackedVector2Array = t.rings[0]
		if Shapes.area(ring) < 9.0:
			continue
		var box := Shapes.bounds(ring)
		if maxf(box.size.x, box.size.y) > 34.0:
			# A long runway tee has room for markers at both ends.
			var far := _far_points(ring)
			for k: float in [0.18, 0.75]:
				var p := far[0].lerp(far[1], k)
				if Shapes.contains(t.rings, p) and Shapes.edge_distance(ring, p) > 1.5:
					found.append(p)
				else:
					found.append(Shapes.deepest_point(t.rings))
		else:
			found.append(Shapes.deepest_point(t.rings))
	var left := PackedVector2Array()
	for p in found:
		var best := 1.0
		var owner: Draft = null
		for d in drafts:
			var fit := _tee_fit(d, p)
			if fit < best:
				best = fit
				owner = d
		if owner:
			var close := false
			for q in owner.tees:
				close = close or q.distance_to(p) < 6.0
			if not close:
				owner.tees.append(p)
		else:
			left.append(p)
	_give_back_tees(drafts, left)


## Some lines are drawn from a forward tee, with a row of tees running back behind it. Steps back
## from tee to tee, so that a lone tee of the hole before isn't taken for one of them.
static func _give_back_tees(drafts: Array[Draft], left: PackedVector2Array) -> void:
	while true:
		var best := 65.0
		var owner: Draft = null
		var at := -1
		for i in left.size():
			for d in drafts:
				var off := left[i] - d.start()
				var ahead := d.ahead()
				var aside := maxf(35.0, -off.dot(ahead) * 0.4) if off.length() < 180.0 else 40.0
				if off.dot(ahead) > 0.0 or off.length() > 230.0 or absf(off.cross(ahead)) > aside or left[i].distance_to(d.pin) < 45.0:
					continue
				var step := off.length()
				for q in d.tees:
					step = minf(step, left[i].distance_to(q))
				if d.tees.is_empty():
					step *= 0.8 # its only tee may be a little farther off than one of a row
				if step < best:
					best = step
					owner = d
					at = i
		if not owner:
			return
		if owner.tees.is_empty() or best >= 6.0:
			owner.tees.append(left[at])
		left.remove_at(at)


## 0 = right on the start of the hole, 1 = too far off to be its tee.
static func _tee_fit(d: Draft, p: Vector2) -> float:
	var length := Shapes.line_length(d.line)
	if p.distance_to(d.pin) < length * 0.5 or p.distance_to(d.pin) < 45.0:
		return INF
	var ahead := d.ahead()
	var off := p - d.start()
	var forward := off.dot(ahead)
	var side := absf(off.cross(ahead))
	if forward < 0.0:
		return maxf(-forward / 50.0, side / 40.0)
	return maxf(forward / maxf(length * 0.42, 40.0), Shapes.line_distance(d.line, p) / 40.0)


static func _far_points(ring: PackedVector2Array) -> PackedVector2Array:
	var best := PackedVector2Array([ring[0], ring[1]])
	for i in ring.size():
		for k in range(i + 1, ring.size()):
			if ring[i].distance_squared_to(ring[k]) > best[0].distance_squared_to(best[1]):
				best = PackedVector2Array([ring[i], ring[k]])
	return best


static func _finish(d: Draft) -> void:
	if d.tees.is_empty():
		d.made_tees = true
		d.tees.append(d.start())
		if d.pin.distance_to(d.start()) > 160.0:
			d.tees.append(Shapes.point_along(d.line, 22.0))
	var sorted := Array(d.tees)
	sorted.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.distance_to(d.pin) > b.distance_to(d.pin))
	while sorted.size() > 6: # keep the longest and the shortest, and drop the one closest to its neighbour
		var drop := 1
		for i in range(1, sorted.size() - 1):
			if sorted[i].distance_to(sorted[i - 1]) < sorted[drop].distance_to(sorted[drop - 1]):
				drop = i
		sorted.remove_at(drop)
	d.tees = PackedVector2Array(sorted)
	var line := PackedVector2Array([d.tees[0]])
	var direct := d.tees[0].distance_to(d.pin)
	for i in range(1, d.line.size() - 1):
		var p := d.line[i]
		if p.distance_to(d.tees[0]) > 40.0 and p.distance_to(d.pin) > 30.0 and p.distance_to(d.pin) < direct + 60.0:
			line.append(p)
	line.append(d.pin)
	d.line = line
	if d.par == 0:
		d.par = par_for(Shapes.line_length(line))


static func par_for(length: float) -> int:
	return 3 if length < 225.0 else (4 if length < 435.0 else 5)


# ---------- loops ----------

## Clubs often map 27 or 36 holes together. Follows each loop from green to next tee.
static func _split_loops(drafts: Array[Draft]) -> Array[Dictionary]:
	var chains := _chains(drafts.filter(func(d: Draft) -> bool: return d.number > 0))
	chains.sort_custom(func(a: Array, b: Array) -> bool: return a.size() > b.size())
	var loose := {}
	for d in drafts:
		if d.number <= 0:
			loose.get_or_add(d.loop, []).append(d)
	for loop: String in loose:
		var home := chains.filter(func(c: Array) -> bool: return _same_loop(c, loose[loop]))
		if home.is_empty():
			chains.append_array(_walk_order(loose[loop]))
		else:
			var spare: Array = loose[loop].filter(func(d: Draft) -> bool: return not _fill_gap(home[0], d))
			chains.append_array(_walk_order(spare))
	var out: Array[Dictionary] = []
	for chain in chains:
		var name := ""
		for d: Draft in chain:
			if d.loop != "":
				name = d.loop
		out.append({ name = name, holes = chain })
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.holes.size() > b.holes.size())
	out = out.filter(func(l: Dictionary) -> bool: return is_same(l, out[0]) or l.holes.size() >= 6)
	for l in out:
		l.holes.sort_custom(func(a: Draft, b: Draft) -> bool: return a.number < b.number)
		# A nine saved as its own course starts at 1, even if the club calls its holes 10 to 18.
		var before: int = (l.holes[0].number - 1) / 9 * 9
		for d: Draft in l.holes:
			d.number -= before
	return out.slice(0, _MAX_LOOPS)


static func _chains(numbered: Array) -> Array[Array]:
	var links: Array[Dictionary] = []
	for a: Draft in numbered:
		for b: Draft in numbered:
			if b.number == a.number + 1 and _same_loop([a], [b]):
				links.append({ a = a, b = b, d = a.pin.distance_to(b.start()) })
	links.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return x.d < y.d)
	var chain_of := {}
	for d: Draft in numbered:
		chain_of[d] = [d]
	var has_next := {}
	var has_previous := {}
	for l in links:
		if has_next.has(l.a) or has_previous.has(l.b) or not _same_loop(chain_of[l.a], chain_of[l.b]):
			continue
		has_next[l.a] = true
		has_previous[l.b] = true
		_merge(chain_of, chain_of[l.a], chain_of[l.b])
	# Join pieces left over where a hole is missing, nearest first.
	while true:
		var best := INF
		var pair := []
		var chains := _unique(chain_of)
		for i in chains.size():
			for k in range(i + 1, chains.size()):
				if _same_loop(chains[i], chains[k]) and _no_shared_number(chains[i], chains[k]):
					var gap := _gap(chains[i], chains[k])
					if gap < best:
						best = gap
						pair = [chains[i], chains[k]]
		if pair.is_empty():
			return chains
		_merge(chain_of, pair[0], pair[1])
	return []


static func _merge(chain_of: Dictionary, a: Array, b: Array) -> void:
	a.append_array(b)
	for d: Draft in b:
		chain_of[d] = a


static func _unique(chain_of: Dictionary) -> Array[Array]:
	var out: Array[Array] = []
	for c: Array in chain_of.values():
		if not out.any(func(o: Array) -> bool: return is_same(o, c)):
			out.append(c)
	return out


static func _same_loop(a: Array, b: Array) -> bool:
	for x: Draft in a:
		for y: Draft in b:
			if x.loop != "" and y.loop != "" and x.loop != y.loop:
				return false
	return true


static func _no_shared_number(a: Array, b: Array) -> bool:
	return not a.any(func(x: Draft) -> bool: return b.any(func(y: Draft) -> bool: return x.number == y.number))


static func _gap(a: Array, b: Array) -> float:
	var best := INF
	for x: Draft in a:
		for y: Draft in b:
			best = minf(best, minf(x.pin.distance_to(y.start()), y.pin.distance_to(x.start())) + 40.0 * absi(x.number - y.number))
	return best


## Order for holes without numbers: always on to the nearest next tee, from the best starting hole.
## More than 18 make several courses.
static func _walk_order(holes: Array) -> Array[Array]:
	var out: Array[Array] = []
	var left := holes
	while left.size():
		var course := _walk(left).slice(0, 18)
		for i in course.size():
			course[i].number = i + 1
		out.append(course)
		left = left.filter(func(d: Draft) -> bool: return not course.has(d))
	return out


static func _walk(holes: Array) -> Array:
	var best: Array = []
	var best_walk := INF
	for first: Draft in holes:
		var left := holes.duplicate()
		left.erase(first)
		var order := [first]
		var walk := 0.0
		while left.size():
			var here: Vector2 = order[-1].pin
			var next: Draft = left[0]
			for d: Draft in left:
				if d.start().distance_to(here) < next.start().distance_to(here):
					next = d
			walk += next.start().distance_to(here)
			left.erase(next)
			order.append(next)
		if walk < best_walk:
			best_walk = walk
			best = order
	return best


## Gives an unnumbered hole the missing number whose neighbours are closest. False if none is missing.
static func _fill_gap(holes: Array, d: Draft) -> bool:
	var by_number := {}
	for h: Draft in holes:
		by_number[h.number] = h
	var top := 9 if by_number.keys().max() <= 9 else 18
	var best := INF
	var number := 0
	for n in range(1, top + 1):
		if by_number.has(n):
			continue
		var cost := 0.0
		cost += by_number[n - 1].pin.distance_to(d.start()) if by_number.has(n - 1) else 150.0
		cost += by_number[n + 1].start().distance_to(d.pin) if by_number.has(n + 1) else 150.0
		if cost < best:
			best = cost
			number = n
	if number > 0:
		d.number = number
		holes.append(d)
	return number > 0


# ---------- no hole lines at all ----------

## Pairs each green with the tee and fairway that lead to it.
static func _guess_holes(map: OsmMap, greens: Array[Dictionary], tees: Array[Dictionary]) -> Array[Draft]:
	var fairways := _of(map, Surface.FAIRWAY)
	var tee_points: Array[Vector2] = []
	for t in tees:
		tee_points.append(Shapes.deepest_point(t.rings))
	for p in map.tee_spots:
		tee_points.append(p)
	var pairs: Array[Dictionary] = []
	for g in greens:
		var pin := Shapes.deepest_point(g.rings)
		if Shapes.area(g.rings[0]) < 60.0 or _share_inside(map.course, PackedVector2Array([pin, pin + Vector2.RIGHT])) < 0.5:
			continue
		for i in tee_points.size():
			var tee := tee_points[i]
			var direct := tee.distance_to(pin)
			if direct < 70.0 or direct > 560.0:
				continue
			var line := _route(tee, pin, fairways)
			var on := _fairway_share(line, fairways)
			if direct > 215.0 and on < 0.3:
				continue
			var cost := (1.0 - on) * 260.0 if direct > 215.0 else 90.0
			for other in greens:
				if other != g and Shapes.line_distance(line, Shapes.bounds(other.rings[0]).get_center()) < 22.0:
					cost += 300.0
			var next_green := INF
			for other in greens:
				next_green = minf(next_green, tee.distance_to(Shapes.bounds(other.rings[0]).get_center()))
			pairs.append({ green = g, tee = i, line = line, cost = cost + minf(next_green, 200.0) * 0.4 })
	pairs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.cost < b.cost)
	var out: Array[Draft] = []
	var done := []
	for p in pairs:
		var tee: Vector2 = tee_points[p.tee]
		if p.cost > 330.0 or done.has(p.green):
			continue
		if out.any(func(d: Draft) -> bool: return d.start().distance_to(tee) < 45.0 or _tee_fit(d, tee) < 0.6):
			continue
		var d := Draft.new()
		d.line = p.line
		_find_green(d, greens, map.pins)
		out.append(d)
		done.append(p.green)
	return out if out.size() >= 3 else ([] as Array[Draft])


## Straight, or bent once through the middle of a fairway if that keeps to the short grass.
static func _route(tee: Vector2, pin: Vector2, fairways: Array[Dictionary]) -> PackedVector2Array:
	var best := PackedVector2Array([tee, pin])
	var best_on := _fairway_share(best, fairways) + 0.1
	var mid := (tee + pin) * 0.5
	var side := (pin - tee).orthogonal() * 0.5
	for k: float in [-0.45, -0.3, -0.15, 0.15, 0.3, 0.45]:
		var line := PackedVector2Array([tee, mid + side * k, pin])
		var on := _fairway_share(line, fairways) - absf(k) * 0.2
		if on > best_on:
			best_on = on
			best = line
	return best


static func _fairway_share(line: PackedVector2Array, fairways: Array[Dictionary]) -> float:
	var length := Shapes.line_length(line)
	var hits := 0
	var n := 0
	var d := length * 0.3
	while d < length - 20.0:
		n += 1
		var p := Shapes.point_along(line, d)
		for f in fairways:
			if f.bounds.has_point(p) and Shapes.contains(f.rings, p):
				hits += 1
				break
		d += 15.0
	return float(hits) / maxi(n, 1)
