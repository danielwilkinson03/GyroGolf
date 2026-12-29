extends TestCase

var _phones := 0


func _exit_tree() -> void:
	for c in get_children():
		if c is Session:
			c.leave()


func _phone() -> Session:
	var s := Session.new()
	_phones += 1
	s.key_path = "user://test_phone_%d.key" % _phones
	add_child(s)
	return s


func _player(name: String) -> PlayerInfo:
	var p := PlayerInfo.new()
	p.name = name
	return p


## Collects everything a signal sends, one Array of arguments per emission.
func _record(sig: Signal, arguments: int) -> Array:
	var got := []
	match arguments:
		1: sig.connect(func(a: Variant) -> void: got.append([a]))
		2: sig.connect(func(a: Variant, b: Variant) -> void: got.append([a, b]))
		3: sig.connect(func(a: Variant, b: Variant, c: Variant) -> void: got.append([a, b, c]))
	return got


func _load_courses(guest: Session) -> void:
	guest.course_received.connect(func(c: CourseData) -> void: guest.course_ready(c))


## Joins by hand, to misbehave afterwards.
func _raw_link(code: String, hello: Array) -> NetLink:
	var target := JoinCode.read(code, ["127.0.0.1"])
	var link := NetLink.connect_to("127.0.0.1", target.port)
	await wait_until(func() -> bool:
		link.poll(0.0)
		return link.is_open(), 3.0)
	link.send(hello)
	return link


## A hello as a real phone sends it, from a phone nobody knows.
func _hello(secret: int) -> Array:
	return ["hello", Session.VERSION, secret, Crypto.new().generate_random_bytes(32), {}]


func _refusal(link: NetLink) -> String:
	var got := []
	await wait_until(func() -> bool:
		got.append_array(link.poll(0.0).filter(func(m: Array) -> bool: return m[0] != "host"))
		return not got.is_empty() or link.closed, 3.0)
	return "" if got.is_empty() or got[0][0] != "refused" else got[0][1]


## `phones`: the sessions playing.
func _round_events(phones: Array = []) -> Dictionary:
	var course := DemoCourse.build()
	var h := course.holes[0]
	var turn := TurnInfo.new()
	turn.player_id = "someone"
	return {
		round = { course_id = "demo", course_name = "Demo", config = RoundConfig.new().to_dict(), weather = WeatherState.new().to_dict(), players = phones.map(func(s: Session) -> Dictionary: return { id = s.my_id }) },
		hole = { hole = h.to_dict(), index = 0, count = 3 },
		turn = turn.to_dict(),
	}


func test_codes_and_links() -> void:
	for address: String in ["192.168.1.20", "192.168.255.254", "10.0.0.1"]:
		for port in [JoinCode.FIRST_PORT, JoinCode.FIRST_PORT + 3]:
			for secret in [0, 1234, JoinCode.SECRETS - 1]:
				var code := JoinCode.encode(address, port, secret)
				var near := address.get_slice(".", 0) + "." + address.get_slice(".", 1) + ".7.7"
				var r := JoinCode.read(code, [near])
				check(r.addresses == PackedStringArray([address]) and r.port == port and r.secret == secret, "%s survives as %s: %s" % [address, code, r])
	var code := JoinCode.encode("192.168.1.20", JoinCode.FIRST_PORT, 1234)
	var link := JoinCode.link(code, ["192.168.1.20", "10.1.2.3", "172.20.0.5"])
	check(link.length() < 120, "link is short enough")
	check(JoinCode.read(link, []).addresses.size() == 3, "link works without a guess")
	check(JoinCode.read(" %s-%s " % [code.left(3).to_lower(), code.right(3)], ["192.168.9.9"]).get("code") == code, "typed loosely")
	for bad: String in ["", "ABC", "ABCDEFG", "ABC!EF", "https://example.com", "gyrogolf://join?", "gyrogolf://join?code=&host=", "x".repeat(100000)]:
		check(JoinCode.read(bad, ["192.168.1.5"]).is_empty(), "refused: " + bad.left(40))
	var hostile := JoinCode.read("gyrogolf://join?code=%s&host=8.8.8.8,example.com,127.1" % code, [])
	check(hostile.addresses.is_empty(), "never contacts the internet")


func test_join_play_and_leave() -> void:
	var host := _phone()
	var guest := _phone()
	_load_courses(guest)
	var commands := _record(host.command_received, 3)
	var events := _record(guest.event_received, 2)
	var left := _record(host.player_left, 1)
	var courses := _record(guest.course_received, 1)
	var opened: Dictionary = await host.host(_player("Sam"))
	check(opened.ok and opened.code.length() == 6 and opened.link.begins_with("gyrogolf://join?"), "hosting: %s" % opened)
	var lobbies := _record(guest.lobby_changed, 1)
	var joined: Dictionary = await guest.join(opened.code, _player("Sam"))
	check(joined.ok and guest.connected and guest.my_id != "" and guest.my_id != host.my_id, "joined: %s" % joined)
	check(await wait_until(func() -> bool: return not lobbies.is_empty(), 2.0), "guest sees the lobby")
	check(lobbies[-1][0].map(func(p: Dictionary) -> String: return p.name) == ["Sam", "Sam 2"], "two different names")
	var e := _round_events([host, guest])
	host.send_course(DemoCourse.build())
	host.send_event(&"round", e.round)
	host.send_event(&"hole", e.hole)
	host.send_event(&"turn", e.turn)
	check(await wait_until(func() -> bool: return events.size() == 3, 5.0), "guest got the round: %d events" % events.size())
	check(events.map(func(x: Array) -> StringName: return x[0]) == [&"round", &"hole", &"turn"], "in order")
	check(courses.size() == 1 and courses[0][0].holes.size() == 3, "guest got the course")
	guest.send_command(&"aim", { delta = 2.0 })
	guest.send_command(&"next", {})
	guest.send_command(&"remove_player", { id = host.my_id })
	check(await wait_until(func() -> bool: return not commands.is_empty(), 2.0), "command arrived")
	await tree.create_timer(0.2).timeout
	check(commands == [[guest.my_id, &"aim", { delta = 2.0 }]], "only the player's own command: %s" % [commands])
	var id := guest.my_id
	guest.leave()
	check(await wait_until(func() -> bool: return left == [[id]], 2.0), "host knows the guest left")


func test_wrong_code_full_game_and_late_join() -> void:
	var host := _phone()
	var opened: Dictionary = await host.host(_player("Host"))
	var target := JoinCode.read(opened.code, ["127.0.0.1"])
	var wrong := JoinCode.encode("127.0.0.1", target.port, target.secret ^ 1)
	var r: Dictionary = await _phone().join(wrong, _player("Wrong"))
	check(not r.ok and r.error == Session.NO_GAME, "wrong code: %s" % r)
	for i in 3:
		r = await _phone().join(opened.code, _player("P%d" % i))
		check(r.ok, "player %d joins" % i)
	r = await _phone().join(opened.code, _player("Fifth"))
	check(not r.ok and r.error.contains("full"), "a fifth phone is refused: %s" % r)
	host.remove_player(host._seats.keys()[-1])
	host.send_course(DemoCourse.build())
	r = await _phone().join(opened.code, _player("Late"))
	check(not r.ok and r.error.contains("started"), "no joining mid-round: %s" % r)
	for i in Session.MAX_WRONG_CODES:
		await _refusal(await _raw_link(opened.code, ["hello", Session.VERSION, target.secret ^ 1, PackedByteArray(), {}]))
	var text := await _refusal(await _raw_link(opened.code, _hello(target.secret)))
	check(text.contains("Too many"), "guessing codes is stopped: " + text)
	text = await _refusal(await _raw_link(opened.code, ["hello", 999, 0, PackedByteArray(), {}]))
	check(text.contains("Update"), "other app version is told to update: " + text)


func test_removed_player_and_host_leaving() -> void:
	var host := _phone()
	var a := _phone()
	var b := _phone()
	var opened: Dictionary = await host.host(_player("Host"))
	await a.join(opened.code, _player("A"))
	await b.join(opened.code, _player("B"))
	var a_out := _record(a.disconnected, 1)
	var b_out := _record(b.disconnected, 1)
	host.remove_player(a.my_id)
	check(await wait_until(func() -> bool: return a_out.size() == 1, 2.0) and a_out[0][0].contains("removed"), "A is told: %s" % [a_out])
	check(not (await a.join(opened.code, _player("A"))).ok, "A can't come straight back")
	host.leave()
	check(await wait_until(func() -> bool: return b_out.size() == 1, 2.0) and b_out[0][0].contains("ended"), "B is told: %s" % [b_out])
	check(a_out.size() == 1 and not b.connected and b.my_id == "", "said once")


func test_connection_lost_and_back() -> void:
	var host := _phone()
	var guest := _phone()
	_load_courses(guest)
	var courses := _record(guest.course_received, 1)
	var events := _record(guest.event_received, 2)
	var returned := _record(host.player_returned, 1)
	var left := _record(host.player_left, 1)
	var opened: Dictionary = await host.host(_player("Host"))
	await guest.join(opened.code, _player("Guest"))
	var id := guest.my_id
	var e := _round_events([host, guest])
	host.send_course(DemoCourse.build())
	host.send_event(&"round", e.round)
	host.send_event(&"hole", e.hole)
	await wait_until(func() -> bool: return events.size() == 2, 5.0)
	guest._link.close()
	check(await wait_until(func() -> bool: return host._seats[id].link == null, 2.0), "host notices")
	host.send_event(&"turn", e.turn)
	check(await wait_until(func() -> bool: return events.size() == 5, 5.0), "guest catches up: %d" % events.size())
	check(events[-1][0] == &"turn" and returned == [[id]] and guest.my_id == id, "same seat, latest turn")
	check(courses.size() == 1, "the course is not sent twice")
	host.keep_seat_in_round = 0.3
	guest.set_process(false)
	guest._link.close()
	check(await wait_until(func() -> bool: return left == [[id]], 3.0), "gone for good after the wait")


## A round saved on the host, with a phone that hasn't joined yet.
func test_resumed_round_keeps_places() -> void:
	var host := _phone()
	var guest := _phone()
	_load_courses(guest)
	var events := _record(guest.event_received, 2)
	var opened: Dictionary = await host.host(_player("Host"))
	await guest.join(opened.code, _player("Guest"))
	var id := guest.my_id
	var saved := host._seats.values().map(func(s: Session.Seat) -> Dictionary: return s.player.to_dict())
	host.leave()
	opened = await host.host(_player("Host"))
	var e := _round_events()
	e.round.players = saved
	host.send_course(DemoCourse.build())
	host.send_event(&"round", e.round)
	check(saved[0].id == host.my_id, "the host has the same id again")
	var r: Dictionary = await guest.join(opened.code, _player("Guest"))
	check(r.ok and guest.my_id == id, "guest finds its place in a running round: %s" % r)
	check(await wait_until(func() -> bool: return not events.is_empty(), 5.0), "and gets the round")


## Players are chosen before the course loads, so someone can leave in between.
func test_leaving_while_the_course_loads() -> void:
	var host := _phone()
	var quitter := _phone()
	var stranger := _phone()
	var opened: Dictionary = await host.host(_player("Host"))
	await quitter.join(opened.code, _player("Quitter"))
	await stranger.join(opened.code, _player("Stranger"))
	var out := _record(stranger.disconnected, 1)
	var e := _round_events([host, quitter])
	var id := quitter.my_id
	host.send_course(DemoCourse.build())
	quitter.leave()
	check(await wait_until(func() -> bool: return not host._seats.has(id), 2.0), "the quitter has left")
	var left := _record(host.player_left, 1)
	host.send_event(&"round", e.round)
	check(await wait_until(func() -> bool: return left == [[id]], 1.0), "and is taken out of the round at once")
	check(await wait_until(func() -> bool: return out.size() == 1, 2.0), "a phone that isn't in the round is told")
	check(host._seats.size() == 1, "only the host is left")


func _final_card() -> Dictionary:
	return { format = &"stroke", holes = [{ number = 1, par = 4, winner = "" }], leader = "", summary = "", finished = true,
		rows = [{ id = "a", name = "Host", color = Color.WHITE, scores = { 1: 4 }, picked_up = [], total = 4, to_par = 0, points = 0, position = 1 }] }


func test_second_round_reconnects() -> void:
	var host := _phone()
	var guest := _phone()
	_load_courses(guest)
	var events := _record(guest.event_received, 2)
	var out := _record(guest.disconnected, 1)
	var opened: Dictionary = await host.host(_player("Host"))
	await guest.join(opened.code, _player("Guest"))
	var e := _round_events([host, guest])
	host.send_course(DemoCourse.build())
	host.send_event(&"round", e.round)
	host.send_event(&"round_over", _final_card())
	check(await wait_until(func() -> bool: return events.size() == 2, 5.0), "first round over")
	guest._link.close()
	host.send_course(DemoCourse.build())
	host.send_event(&"round", e.round)
	check(await wait_until(func() -> bool: return events.size() == 3, 5.0), "back for the next round")
	host.send_event(&"round_over", _final_card())
	await wait_until(func() -> bool: return events.size() == 4, 5.0)
	host.leave()
	check(await wait_until(func() -> bool: return not guest.connected, 2.0) and out.is_empty(), "the final scorecard stays up")


## Without knowing the code: hold every connection open. Then as a player: flood the host with swings.
func test_flooding() -> void:
	var host := _phone()
	var opened: Dictionary = await host.host(_player("Host"))
	var idle := []
	for i in 12:
		idle.append(NetLink.connect_to("127.0.0.1", JoinCode.read(opened.code, ["127.0.0.1"]).port))
	await wait_until(func() -> bool:
		for l: NetLink in idle:
			l.poll(0.0)
		return host._newcomers.size() > 0, 2.0)
	await tree.create_timer(0.2).timeout
	check(host._newcomers.size() <= Session.MAX_NEWCOMERS_PER_ADDRESS, "one address can't take every place: %d" % host._newcomers.size())
	for l: NetLink in idle:
		l.close()
	await wait_until(func() -> bool: return host._newcomers.is_empty(), 2.0)
	var guest := _phone()
	_load_courses(guest)
	var events := _record(guest.event_received, 2)
	var commands := _record(host.command_received, 3)
	var r: Dictionary = await guest.join(opened.code, _player("Guest"))
	check(r.ok, "a real guest gets in: %s" % r)
	host.send_course(DemoCourse.build())
	host.send_event(&"round", _round_events([host, guest]).round)
	await wait_until(func() -> bool: return events.size() == 1, 5.0)
	guest.send_command(&"drop", {})
	for i in 200:
		guest.send_command(&"swing", { swing = SwingResult.new().to_dict(), practice = true })
	await tree.create_timer(1.0).timeout
	check(commands[0][1] == &"drop" and commands.size() >= 2 and commands.size() <= 6, "swings are limited: %d" % commands.size())


func test_phone_that_cannot_save_its_key() -> void:
	var host := _phone()
	var guest := _phone()
	guest.key_path = "user://no/such/folder/phone.key"
	var opened: Dictionary = await host.host(_player("Host"))
	await guest.join(opened.code, _player("Guest"))
	var id := guest.my_id
	host.send_course(DemoCourse.build())
	guest._link.close()
	await wait_until(func() -> bool: return not guest.connected, 2.0)
	check(await wait_until(func() -> bool: return guest.connected and guest.my_id == id, 5.0), "still gets its place back")
	check(guest._proof("a") != guest._proof("b"), "each host is told something different")


func test_hostile_guest() -> void:
	var host := _phone()
	var friend := _phone()
	_load_courses(friend)
	var commands := _record(host.command_received, 3)
	var opened: Dictionary = await host.host(_player("Host"))
	await friend.join(opened.code, _player("Friend"))
	var secret: int = JoinCode.read(opened.code, ["127.0.0.1"]).secret
	host.send_course(DemoCourse.build())
	await wait_until(func() -> bool: return friend._loaded_hash != "", 5.0)
	# Strangers: rubbish instead of a greeting.
	for body: Array in [["hello"], ["command", &"swing", {}], ["hello", "1", "2", "3", "4"], [1], ["hello", 1, secret, PackedByteArray(), {}]]:
		await _raw_link(opened.code, body)
	for raw: PackedByteArray in [PackedByteArray([255, 255, 255, 255, 1, 2]), PackedByteArray([0, 0, 0, 0]), "GET / HTTP/1.1\r\n\r\n".to_ascii_buffer(), PackedByteArray([8, 0, 0, 0, 28, 0, 0, 0, 255, 255, 255, 127])]:
		var tcp := StreamPeerTCP.new()
		tcp.connect_to_host("127.0.0.1", JoinCode.read(opened.code, ["127.0.0.1"]).port)
		await wait_until(func() -> bool:
			tcp.poll()
			return tcp.get_status() == StreamPeerTCP.STATUS_CONNECTED, 2.0)
		tcp.put_data(raw)
		check(await wait_until(func() -> bool:
			tcp.poll()
			return tcp.get_status() != StreamPeerTCP.STATUS_CONNECTED, 7.0), "rubbish is hung up on")
	# A player who joined properly, then sends nonsense.
	var id := friend.my_id
	var link := friend._link
	var bad_swing := SwingResult.new().to_dict()
	bad_swing.power = NAN
	for m: Array in [
		["command"], ["command", 5, {}], ["command", "swing", []], ["command", "swing", {}], ["command", "swing", { swing = bad_swing }],
		["command", "aim", { delta = INF }], ["command", "aim", { deg = "north" }], ["command", "club", { id = "BAZOOKA" }], ["command", "shape", { key = "curve", value = NAN }],
		["command", "swing_state", { state = "x".repeat(5000) }], ["command", "remove_player", { id = id }], ["command", "intro_done", {}], ["ready", 7], ["welcome", "x"], ["nonsense", 1, 2],
	]:
		link.send(m)
	link.send(["command", "swing", { swing = { power = 1e30, omega = 1e30, putt = true } }])
	check(await wait_until(func() -> bool: return not commands.is_empty(), 3.0), "still listening")
	check(commands.size() == 1 and commands[0][2].swing.power <= 2.0 and commands[0][2].swing.omega <= 60.0, "only the swing, cut to size: %s" % [commands])
	check(friend.connected and host.hosting, "nobody was thrown out")


func test_hostile_host_events() -> void:
	var e := _round_events()
	for name: String in e:
		check(not NetGuard.event(name, e[name]).is_empty(), "a good %s is fine" % name)
		for key: String in NetGuard.EVENTS[StringName(name)]:
			var broken: Dictionary = e[name].duplicate(true)
			broken.erase(key)
			check(NetGuard.event(name, broken).is_empty(), "%s without %s" % [name, key])
	e.turn.lie = 99
	check(NetGuard.event(&"turn", e.turn).is_empty(), "unknown surface")
	var bare := { hole = { tees = e.hole.hole.tees, line = e.hole.hole.line }, index = 0, count = 1 }
	check(NetGuard.event(&"hole", bare).hole.has("number"), "missing hole details are filled in")
	e.hole.hole.line = PackedVector2Array()
	check(NetGuard.event(&"hole", e.hole).is_empty(), "hole without a line")
	check(NetGuard.event(&"menu", {}).is_empty(), "the host can't open menus on a guest")
	var deep := {}
	for i in 50:
		deep = { a = deep }
	e.round.config = deep
	check(NetGuard.event(&"round", e.round).is_empty(), "endless nesting")
	var p := NetGuard.player({ name = "  A\u202E\nvery long name indeed, really  ", level = &"god", tee_index = 900, color = Color(9, 0, 0, 0) }, "id")
	check(p.name.length() <= 16 and not p.name.contains("\u202E") and not p.name.contains("\n") and p.level == &"amateur" and p.tee_index == 2 and p.color == Color(1, 0, 0, 1), "player cleaned: %s" % p.to_dict())


func test_damaged_courses_are_refused() -> void:
	var good := NetGuard.pack_course(DemoCourse.build())
	check(NetGuard.unpack_course(good.size, good.bytes) != null, "good course opens")
	check(NetGuard.unpack_course(good.size + 1, good.bytes) == null, "wrong size")
	check(NetGuard.unpack_course(1 << 40, good.bytes) == null, "claims to be huge")
	check(NetGuard.unpack_course(good.size, good.bytes.slice(0, 1000)) == null, "cut short")
	for change: Callable in [
		func(c: CourseData) -> void: c.heights[5] = NAN,
		func(c: CourseData) -> void: c.surfaces[5] = 200,
		func(c: CourseData) -> void: c.trees[0] = INF,
		func(c: CourseData) -> void: c.holes[0].pin = Vector2(NAN, 0),
		func(c: CourseData) -> void: c.areas[0] = { surface = 77, rings = c.areas[0].rings },
	]:
		var c := DemoCourse.build()
		change.call(c)
		var packed := NetGuard.pack_course(c)
		check(NetGuard.unpack_course(packed.size, packed.bytes) == null, "damaged course refused")


## Plays a round and checks that guests would accept every event Game sends. If this fails after a
## change to Game or the rules, update NetGuard.EVENTS.
func test_guard_accepts_every_game_event() -> void:
	var g := Game.new()
	add_child(g)
	Engine.time_scale = 50.0
	var seen := {}
	var refused := {}
	g.event.connect(func(name: StringName, data: Dictionary) -> void:
		data = bytes_to_var(var_to_bytes(data))
		seen[name] = true
		if NetGuard.event(name, data).is_empty():
			refused[name] = data
		match name:
			&"hole":
				g.command.call_deferred("", &"intro_done", {})
			&"turn":
				if data.preview.is_empty():
					return
				var s := SwingResult.new()
				s.putt = data.putting
				s.power = data.target_power
				s.omega = data.target_power * SwingProfile.new().putt_omega
				if not seen.has(&"practice"):
					g.command.call_deferred(data.player_id, &"swing_state", { state = &"address" })
					g.command.call_deferred(data.player_id, &"swing", { swing = s.to_dict(), practice = true })
				g.command.call_deferred(data.player_id, &"swing", { swing = s.to_dict() })
			&"shot":
				g.command.call_deferred("", &"shot_shown", {})
			&"scorecard":
				g.command.call_deferred("", &"next", {})
	)
	var a := _player("A")
	a.id = "a"
	var b := _player("B")
	b.id = "b"
	g.start(DemoCourse.build(), [a, b], RoundConfig.new(), WeatherState.new())
	await wait_until(func() -> bool: return seen.has(&"round_over"), 60.0)
	Engine.time_scale = 1.0
	check(refused.is_empty(), "refused: %s" % str(refused).left(600))
	for name: StringName in NetGuard.EVENTS:
		check(seen.has(name), "%s was seen" % name)


## The real app four times over, as separate programs: one is killed and started again, another is
## frozen the way Android freezes an app in the background. All must end with the same scorecard.
func test_four_phones_finish_a_round() -> void:
	var folder := OS.get_cache_dir().path_join("gyrogolf-net-%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(folder)
	var pids := {}
	pids.ann = _start(folder, "ann", "host")
	check(await wait_until(func() -> bool: return FileAccess.file_exists(folder + "/code.txt"), 30.0), "host shows a code")
	for name: String in ["bob", "cat", "dan"]:
		pids[name] = _start(folder, name, "join")
	check(await wait_until(func() -> bool: return _read(folder, "dan").count("turn") >= 2, 60.0), "the round is under way: " + _read(folder, "dan"))
	OS.kill(pids.dan)
	OS.execute("kill", ["-STOP", str(pids.bob)])
	check(await wait_until(func() -> bool: return _read(folder, "ann").contains("dan lost connection"), 20.0), "host notices the closed app")
	check(await wait_until(func() -> bool: return _read(folder, "ann").contains("bob lost connection"), 20.0), "host notices the frozen app")
	check(not FileAccess.file_exists(folder + "/ann.score"), "the round waits")
	OS.execute("kill", ["-CONT", str(pids.bob)])
	pids.dan = _start(folder, "dan", "join")
	var names: Array[String] = ["ann", "bob", "cat", "dan"]
	var done := await wait_until(func() -> bool: return names.all(func(n: String) -> bool: return FileAccess.file_exists(folder + "/" + n + ".score")), 180.0)
	for name in names:
		if not done:
			print("--- %s\n%s" % [name, _read(folder, name)])
	check(done, "all four finished")
	var score := FileAccess.get_file_as_string(folder + "/ann.score")
	print("     final score on every phone: ", score)
	for name in names:
		check(FileAccess.get_file_as_string(folder + "/" + name + ".score") == score, name + " has the same scorecard")
		check(score.contains(name), name + " is on the scorecard")
	check(_read(folder, "ann").contains("dan is back") and _read(folder, "ann").contains("bob is back"), "both came back")
	for pid: int in pids.values():
		OS.kill(pid)
	OS.execute("rm", ["-r", folder])


## Each gets its own saved data, like a separate phone.
func _start(folder: String, name: String, role: String) -> int:
	var before := OS.get_environment("XDG_DATA_HOME")
	OS.set_environment("XDG_DATA_HOME", folder + "/data-" + name)
	var pid := OS.create_process(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--log-file", folder + "/" + name + ".out", "res://tests/net_phone.tscn", "--", folder, name, role])
	if before == "":
		OS.unset_environment("XDG_DATA_HOME")
	else:
		OS.set_environment("XDG_DATA_HOME", before)
	return pid


func _read(folder: String, name: String) -> String:
	var path := folder + "/" + name + ".log"
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
