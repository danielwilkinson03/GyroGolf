class_name CardFinder
## Looks up the scorecard of an imported course in OpenGolfAPI, an open database that mostly covers the
## United States. Without a card that clearly belongs to the course, the lengths stay as the map has them.

const CREDIT := " Scorecard: OpenGolfAPI (ODbL)."
const _API := "https://api.opengolfapi.org/api/v1/courses/"
const _MOST_ASKED := 8
const _FAR_OFF := 0.25            ## a hole this far from the map's length is a different hole


## Awaitable. Corrects each course whose card is found.
static func fit(courses: Array[CourseData], fetcher: Fetcher, work: BackgroundWork) -> void:
	var near: Variant = await _ask(fetcher, "search?lat=%f&lng=%f&radius_mi=3" % [courses[0].lat, courses[0].lon])
	if not near is Dictionary or not near.get("courses") is Array:
		return
	var cards: Array[Array] = []
	# Resorts also list putting and par 3 courses, which would use up the few that are read.
	var hits: Array = near.courses.filter(func(hit: Variant) -> bool:
		return hit is Dictionary and courses.any(func(c: CourseData) -> bool: return c.holes.size() == _number(hit.get("holes"))))
	for hit: Dictionary in hits.slice(0, _MOST_ASKED):
		var id := str(hit.get("id", ""))
		if RegEx.create_from_string("^[0-9a-f-]{36}$").search(id):
			var card := read(await _ask(fetcher, id))
			if card.size():
				cards.append(card)
	for c in courses:
		var card := best(c, cards)
		if card.size() and not fetcher.cancelled:
			await work.run(func() -> void: Scorecard.apply(c, card))
			c.attribution += CREDIT


static func _ask(fetcher: Fetcher, what: String) -> Variant:
	if fetcher.cancelled:
		return null
	var a := await fetcher.fetch(_API + what, 2000000, 10.0)
	return JSON.parse_string(a.body.get_string_from_utf8()) if a.code == 200 else null


## Turns an answer into a Scorecard card with its longest, middle and shortest tees. Empty if incomplete.
static func read(answer: Variant) -> Array:
	if not answer is Dictionary or not answer.get("holes_data") is Array:
		return []
	var holes: Array = answer.holes_data
	if holes.is_empty() or holes.size() > 36:
		return []
	var totals := {}
	for i in holes.size():
		var h: Variant = holes[i]
		if not h is Dictionary or _number(h.get("number")) != i + 1 or _number(h.get("par")) < 3 or _number(h.get("par")) > 6 or not h.get("yardages") is Dictionary:
			return []
		for tee: Variant in h.yardages:
			var yards := _number(h.yardages[tee])
			if yards >= 40 and yards <= 750:
				totals.get_or_add(tee, []).append(yards)
	var sets := []
	for t: Array in totals.values():
		if t.size() == holes.size() and not t in sets: # the same tees are often there twice, by colour and as "web"
			sets.append(t)
	if sets.is_empty():
		return []
	var total := func(t: Array) -> int: return t.reduce(func(sum: int, y: int) -> int: return sum + y, 0)
	sets.sort_custom(func(a: Array, b: Array) -> bool: return total.call(a) > total.call(b))
	var picked := [sets[0]]
	if sets.size() > 2:
		picked.append(sets[sets.size() / 2])
	if sets.size() > 1:
		picked.append(sets[-1])
	return range(holes.size()).map(func(i: int) -> Array:
		return [_number(holes[i].par), clampi(_number(holes[i].get("handicap_index")), 0, 18)] + picked.map(func(t: Array) -> int: return t[i]))


static func _number(v: Variant) -> int:
	return int(v) if (v is float or v is int) and absf(v) < 10000.0 else 0


## The card that fits this course, without the holes that clearly aren't the same. Empty if none does.
static func best(c: CourseData, cards: Array[Array]) -> Array:
	var closest := 0.08
	var out := []
	for card in cards:
		var off: Array[float] = []
		var same_par := 0
		for h in c.holes:
			if h.number > card.size():
				off.append(1.0)
				continue
			var row: Array = card[h.number - 1]
			off.append(absf(row[2] * Scorecard.YARD / h.length_m - 1.0))
			same_par += 1 if row[0] == h.par else 0
		off.sort()
		if card.size() == c.holes.size() and same_par >= c.holes.size() * 0.7 and off[off.size() / 2] < closest:
			closest = off[off.size() / 2]
			out = card
	return range(out.size()).map(func(i: int) -> Array:
		var h := c.hole(i + 1)
		return out[i] if h and absf(out[i][2] * Scorecard.YARD / h.length_m - 1.0) < _FAR_OFF else [])
