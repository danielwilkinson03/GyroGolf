class_name CardFinder
## Looks up the scorecard of an imported course in OpenGolfAPI, an open database that mostly covers the
## United States. Without a card that clearly belongs to the course, the lengths stay as the map has them.

const CREDIT := " Scorecard: OpenGolfAPI (ODbL)."
const _API := "https://api.opengolfapi.org/api/v1/courses/"
const _MOST_ASKED := 8
const _PATIENCE := 10.0            ## seconds for each of the two steps
const _CLOSE := 0.08              ## share by which the lengths may differ from the map's
const _CLOSE_OTHER_NAME := 0.04   ## the map and the list don't always use the same name
const _PLAIN_WORDS: Array[String] = ["the", "golf", "course", "courses", "club", "country", "links", "resort", "municipal", "park", "public", "north", "south", "east", "west", "old", "new"]
const _FAR_OFF := 0.25            ## a hole this far from the map's length is a different hole


## Awaitable, at most twice _PATIENCE. Corrects each course whose card is found.
static func fit(courses: Array[CourseData], fetcher: Fetcher, work: BackgroundWork) -> void:
	var near: Variant = await _ask(fetcher, "search?lat=%f&lng=%f&radius_mi=3" % [courses[0].lat, courses[0].lon])
	if not near is Dictionary or not near.get("courses") is Array:
		return
	# Resorts also list putting and par 3 courses, which would use up the few that are read.
	var hits: Array = near.courses.filter(func(hit: Variant) -> bool:
		return hit is Dictionary and RegEx.create_from_string("^[0-9a-f-]{36}$").search(str(hit.get("id", ""))) != null and courses.any(func(c: CourseData) -> bool: return c.holes.size() == _number(hit.get("holes"))))
	hits = hits.slice(0, _MOST_ASKED)
	var answers := {}
	for hit: Dictionary in hits: # all at once: the course is ready, so the player shouldn't wait long for its card
		_keep_answer(answers, str(hit.id), fetcher)
	while answers.size() < hits.size():
		await work.get_tree().process_frame
	var cards: Array[Dictionary] = []
	for hit: Dictionary in hits:
		var card := read(answers.get(str(hit.id)))
		if card.size():
			cards.append({ name = str(hit.get("course_name", "")), holes = card })
	var found := match_cards(courses, cards)
	for i: int in found:
		if not fetcher.cancelled:
			await work.run(func() -> void: Scorecard.apply(courses[i], found[i]))
			courses[i].attribution += CREDIT


static func _keep_answer(answers: Dictionary, id: String, fetcher: Fetcher) -> void:
	answers[id] = await _ask(fetcher, id)


static func _ask(fetcher: Fetcher, what: String) -> Variant:
	if fetcher.cancelled:
		return null
	var a := await fetcher.fetch(_API + what, 2000000, _PATIENCE)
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


## Course index -> its card, without the holes that clearly aren't the same. The best fits go first and a
## card is used once, or the loops of one resort could share one. `cards` are {name, holes}.
static func match_cards(courses: Array[CourseData], cards: Array[Dictionary]) -> Dictionary:
	var fits := []
	for i in courses.size():
		for card in cards:
			var off := _difference(courses[i], card.holes)
			if off < (_CLOSE if _same_name(courses[i].name, card.name) else _CLOSE_OTHER_NAME):
				fits.append([off, i, card.holes])
	fits.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var out := {}
	var used := []
	for fit: Array in fits:
		if out.has(fit[1]) or fit[2] in used:
			continue
		used.append(fit[2])
		var c := courses[fit[1]]
		out[fit[1]] = range(fit[2].size()).map(func(n: int) -> Array:
			var h := c.hole(n + 1)
			return fit[2][n] if h and absf(fit[2][n][2] * Scorecard.YARD / h.length_m - 1.0) < _FAR_OFF else [])
	return out


## The usual share by which the holes' lengths differ. INF if the holes or pars are another course's.
static func _difference(c: CourseData, card: Array) -> float:
	var off: Array[float] = []
	var same_par := 0
	if card.size() != c.holes.size():
		return INF
	for h in c.holes:
		if h.number > card.size():
			off.append(1.0)
			continue
		var row: Array = card[h.number - 1]
		off.append(absf(row[2] * Scorecard.YARD / h.length_m - 1.0))
		same_par += 1 if row[0] == h.par else 0
	off.sort()
	return off[off.size() / 2] if same_par >= c.holes.size() * 0.7 else INF


## Whether the names share a word that says which course it is.
static func _same_name(a: String, b: String) -> bool:
	var theirs := _words(b)
	return _words(a).any(func(w: String) -> bool: return w in theirs)


static func _words(name: String) -> Array:
	var words := Array(RegEx.create_from_string("[^\\p{L}\\p{N}]+").sub(name.to_lower(), " ", true).split(" ", false))
	return words.filter(func(w: String) -> bool: return w.length() > 2 and not w in _PLAIN_WORDS)
