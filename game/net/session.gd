class_name Session
extends Node
## Playing together from several phones on one Wi-Fi or hotspot. The host phone runs the only Game;
## guests see the host's events and send commands back.
##
## Messages between phones (see NetLink):
##   guest: hello [version, secret, proof, player], want_course, ready [course hash], command [name, args], bye
##   host:  host [its id], welcome [your id], refused [reason], lobby [players], course_info [hash], course [hash, size, bytes],
##          event [name, data], notice [text], closed [reason]
## A guest gets no events until its course is loaded; then the host sends what it needs to catch up.
## That one path serves the start of a round, a slow phone and a phone that comes back.

signal lobby_changed(players: Array)                                ## PlayerInfo dictionaries plus `online`; can also come during a round
signal command_received(player_id: String, name: StringName, args: Dictionary) ## on the host
signal event_received(name: StringName, data: Dictionary)           ## on a guest
signal course_received(course: CourseData)                          ## on a guest, before the round; answer with course_ready()
signal player_left(player_id: String)                               ## on the host, gone for good
signal player_returned(player_id: String)                           ## on the host
signal disconnected(reason: String)                                 ## on a guest, for good
signal notice(text: String)                                         ## something players should know, such as who dropped out

const VERSION := 1             ## raise when phones with different app versions could no longer play together
const MAX_PLAYERS := 4
const ID_LENGTH := 16
const KEY_LENGTH := 32
const MAX_NEWCOMERS := 8
const MAX_NEWCOMERS_PER_ADDRESS := 2
const MAX_WRONG_CODES := 5     ## per phone and minute
const COMMANDS_PER_SECOND := 60.0
const SWING_COST := 30.0       ## one swing counts as this many commands: working it out takes a while
const SILENCE_LIMIT := 10.0
const HELLO_LIMIT := 5.0
const JOIN_LIMIT := 10.0
const NO_GAME := "No game found with that code. Check that both phones are on the same Wi-Fi or hotspot, and that the host is still showing the code."

var hosting := false
var connected := false
## This phone's player, "" when not in a session. The same phone always gets the same id from the same host, so a saved
## round can be hosted again later and everyone finds their own ball.
var my_id := ""

## Only the tests change these.
var key_path := "user://phone.key"
var keep_seat_in_round := 180.0
var keep_seat_in_lobby := 20.0

var _clock := 0
var _tasks: Array[int] = []
var _saved_key := PackedByteArray()
var _serial := 0               ## goes up on leave(), so unfinished waits know they are stale
var _ending: Array = []        ## [NetLink, seconds]: said goodbye, waiting for it to arrive

# Host
var _server := TCPServer.new()
var _secret := 0
var _seats := {}               ## id -> Seat, in joining order, the host first
var _newcomers: Array = []     ## [NetLink, seconds]: connected but no valid hello yet
var _wrong := {}               ## address -> wrong codes this minute
var _wrong_age := 0.0
var _removed := {}             ## ids the host sent away
var _gone := {}                ## ids that left since the last round, maybe while the course was loading
var _in_round := false
var _course_serial := 0
var _course_hash := ""
var _course_message := PackedByteArray()
var _catch_up := {}            ## round, hole, turn, latest -> encoded event

# Guest
var _me: PlayerInfo
var _target := {}              ## from JoinCode.read
var _tries: Array[NetLink] = []
var _link: NetLink
var _attempt_age := 0.0
var _away := -1.0              ## seconds since the connection was lost, -1 = not lost
var _refusal := ""
var _round_finished := false
var _wanted_hash := ""         ## the course asked for or being loaded
var _loading: CourseData
var _loaded_hash := ""


class Seat:
	var player: PlayerInfo
	var link: NetLink          ## null for the host and for a phone that dropped out
	var ready := false
	var course_sent := false
	var away := 0.0
	var allowance := COMMANDS_PER_SECOND ## commands it may send right now


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_clock = Time.get_ticks_usec()


## Awaitable. {ok, error, code, link}: the code guests type and the link for the QR picture.
func host(me: PlayerInfo) -> Dictionary:
	leave()
	await get_tree().process_frame
	var fail := { ok = false, error = "", code = "", link = "" }
	var addresses := JoinCode.local_addresses()
	if addresses.is_empty():
		fail.error = "Connect this phone to Wi-Fi, or turn on its hotspot, then try again."
		return fail
	var port := 0
	for i in JoinCode.PORTS:
		if _server.listen(JoinCode.FIRST_PORT + i) == OK:
			port = JoinCode.FIRST_PORT + i
			break
	if port == 0:
		fail.error = "This phone could not open a game for others. Restart the app and try again."
		return fail
	_secret = Crypto.new().generate_random_bytes(2).decode_u16(0) % JoinCode.SECRETS
	hosting = true
	connected = true
	my_id = _id_of(_key())
	var seat := Seat.new()
	seat.player = NetGuard.player(me.to_dict(), my_id)
	_seats[my_id] = seat
	_send_lobby()
	var code := JoinCode.encode(addresses[0], port, _secret)
	return { ok = true, error = "", code = code, link = JoinCode.link(code, addresses) }


## Awaitable; accepts a typed code or a scanned link. {ok, error}
func join(code_or_link: String, me: PlayerInfo) -> Dictionary:
	leave()
	_target = JoinCode.read(code_or_link, JoinCode.local_addresses())
	await get_tree().process_frame
	if _target.is_empty():
		return { ok = false, error = "That code isn't right. It has %d letters and numbers." % JoinCode.LENGTH }
	if _target.addresses.is_empty():
		return { ok = false, error = "Connect this phone to the same Wi-Fi or hotspot as the host, then try again." }
	_me = me
	_connect()
	var serial := _serial
	var waited := 0.0
	var last := Time.get_ticks_usec()
	while serial == _serial and not connected and _refusal == "" and waited < JOIN_LIMIT:
		await get_tree().process_frame
		waited += _step(last)
		last = Time.get_ticks_usec()
	if serial != _serial:
		return { ok = false, error = "" }
	if connected:
		return { ok = true, error = "" }
	var error := _refusal if _refusal != "" else NO_GAME
	leave()
	return { ok = false, error = error }


func leave() -> void:
	_serial += 1
	for id: String in _seats:
		if _seats[id].link:
			_finish(_seats[id].link, ["closed", "The host ended the game."])
	for n: Array in _newcomers:
		n[0].close()
	if _link:
		_finish(_link, ["bye"])
	for link in _tries:
		link.close()
	_server.stop()
	_seats.clear()
	_newcomers.clear()
	_wrong.clear()
	_removed.clear()
	_gone.clear()
	_forget_course()
	_in_round = false
	_target = {}
	_tries.clear()
	_link = null
	_away = -1.0
	_refusal = ""
	_round_finished = false
	_wanted_hash = ""
	_loading = null
	_loaded_hash = ""
	hosting = false
	connected = false
	if my_id != "":
		my_id = ""
		lobby_changed.emit([])


## Host: to every guest. Late or returning guests get what they missed.
func send_event(name: StringName, data: Dictionary) -> void:
	if not hosting:
		return
	var bytes := var_to_bytes(["event", name, data])
	match name:
		&"round":
			_in_round = true
			_catch_up = { round = bytes }
			_expect_players(data.players)
		&"hole":
			_catch_up = { round = _catch_up.get("round"), hole = bytes }
		&"turn":
			_catch_up.turn = bytes
			_catch_up.erase("latest")
		&"swing_state", &"practice":
			pass
		_:
			_catch_up.latest = bytes
	if name == &"round_over":
		_in_round = false
		_gone.clear()
	for seat: Seat in _seats.values():
		if seat.link and seat.ready:
			seat.link.send_bytes(bytes)


## Host: before the round's events. The round may start at once; phones still loading catch up.
func send_course(course: CourseData) -> void:
	if not hosting:
		return
	_forget_course()
	_in_round = true
	_course_serial += 1
	var serial := _course_serial
	var out := []
	await _in_background(func() -> void:
		var packed := NetGuard.pack_course(course)
		var course_hash := _hash(packed.bytes)
		out.append(course_hash)
		out.append(var_to_bytes(["course", course_hash, packed.size, packed.bytes]))
		out.append(packed.size <= NetGuard.MAX_COURSE_UNPACKED and out[1].size() <= NetGuard.MAX_COURSE))
	if serial != _course_serial or not hosting:
		return
	if not out[2]:
		for id: String in _seats.keys():
			if id != my_id and _seats.has(id):
				_send_away(id, "This course is too big to send to other phones.")
		notice.emit("This course is too big to play with other phones.")
		return
	_course_hash = out[0]
	_course_message = out[1]
	for seat: Seat in _seats.values():
		if seat.link:
			seat.link.send(["course_info", _course_hash])


## Guest: the course from course_received can now be shown.
func course_ready(course: CourseData) -> void:
	if course != _loading or course == null:
		return
	_loading = null
	_loaded_hash = _wanted_hash
	if connected:
		_link.send(["ready", _loaded_hash])


## Guest: the connection was lost and may come back.
func reconnecting() -> bool:
	return _away >= 0.0


## Guest: to the host. Commands only the host may give are not sent.
func send_command(name: StringName, args: Dictionary) -> void:
	if connected and not hosting and name in NetGuard.COMMANDS:
		_link.send(["command", name, args])


## Host: sends a player away for good, in the lobby or during a round.
func remove_player(id: String) -> void:
	if not hosting or id == my_id or not _seats.has(id):
		return
	_removed[id] = true
	_send_away(id, "The host removed you from the game.")


func _process(_delta: float) -> void:
	var delta := _step(_clock)
	_clock = Time.get_ticks_usec()
	for e: Array in _ending.duplicate():
		e[0].poll(delta)
		e[1] += delta
		if e[0].closed or e[1] > 2.0:
			e[0].close()
			_ending.erase(e)
	if hosting:
		_run_host(delta)
	elif not _target.is_empty():
		_run_guest(delta)


# --- Host -------------------------------------------------------------------------------------

func _run_host(delta: float) -> void:
	_wrong_age += delta
	if _wrong_age > 60.0:
		_wrong_age = 0.0
		_wrong.clear()
	while _server.is_connection_available():
		var tcp := _server.take_connection()
		var link := NetLink.new(tcp)
		link.address = tcp.get_connected_host()
		var same := _newcomers.filter(func(n: Array) -> bool: return n[0].address == link.address)
		if same.size() >= MAX_NEWCOMERS_PER_ADDRESS or not JoinCode.is_private(link.address):
			link.close()
			continue
		if _newcomers.size() >= MAX_NEWCOMERS:
			_newcomers.pop_front()[0].close()
		link.send(["host", my_id])
		_newcomers.append([link, 0.0])
	for n: Array in _newcomers.duplicate():
		var link: NetLink = n[0]
		n[1] += delta
		var messages := link.poll(delta)
		if not messages.is_empty():
			_newcomers.erase(n)
			_greet(link, messages)
		elif link.closed or n[1] > HELLO_LIMIT:
			link.close()
			_newcomers.erase(n)
	for id: String in _seats.keys():
		if not _seats.has(id) or id == my_id:
			continue
		var seat: Seat = _seats[id]
		if seat.link:
			seat.allowance = minf(seat.allowance + COMMANDS_PER_SECOND * delta, COMMANDS_PER_SECOND)
			_hear_guest(id, seat, seat.link.poll(delta))
		else:
			seat.away += delta
			if seat.away > (keep_seat_in_round if _in_round else keep_seat_in_lobby):
				_give_up_seat(id)


func _greet(link: NetLink, messages: Array[Array]) -> void:
	var m := messages[0]
	if m.size() != 5 or m[0] != "hello" or not (m[1] is int and m[2] is int and m[3] is PackedByteArray and m[4] is Dictionary):
		return link.close()
	if m[1] != VERSION:
		return _finish(link, ["refused", "The phones have different versions of GyroGolf. Update the app on both."])
	if _wrong.get(link.address, 0) >= MAX_WRONG_CODES:
		return _finish(link, ["refused", "Too many wrong codes. Wait a minute, then try again."])
	if m[2] != _secret or m[3].size() != KEY_LENGTH:
		_wrong[link.address] = _wrong.get(link.address, 0) + 1
		return _finish(link, ["refused", NO_GAME])
	var id := _id_of(m[3])
	if _removed.has(id):
		return _finish(link, ["refused", "The host removed you from the game."])
	var added := not _seats.has(id)
	if added:
		if _in_round:
			return _finish(link, ["refused", "That round has already started."])
		if _seats.size() >= MAX_PLAYERS:
			return _finish(link, ["refused", "That game is full. Up to %d can play." % MAX_PLAYERS])
		var new_seat := Seat.new()
		new_seat.player = NetGuard.player(m[4], id)
		new_seat.player.name = _unused_name(new_seat.player.name)
		_seats[id] = new_seat
		_gone.erase(id)
	var seat: Seat = _seats[id]
	var returned := seat.link == null and seat.away > 0.0
	if seat.link:
		seat.link.close()
	seat.link = link
	seat.ready = false
	seat.course_sent = false
	seat.away = 0.0
	link.send(["welcome", id])
	_send_lobby()
	# Someone new between rounds has no use for the last round's course.
	if _course_hash != "" and not added:
		link.send(["course_info", _course_hash])
	if returned:
		_tell_everyone("%s is back." % seat.player.name, id)
		player_returned.emit(id)
	_hear_guest(id, seat, messages.slice(1))


func _hear_guest(id: String, seat: Seat, messages: Array) -> void:
	var link := seat.link
	for m: Array in messages:
		if seat.link != link or not _seats.has(id):
			return
		match m[0]:
			"command":
				if m.size() == 3 and (m[1] is String or m[1] is StringName) and m[2] is Dictionary and seat.ready and _in_round:
					var args: Variant = NetGuard.command(StringName(m[1]), m[2])
					var cost := SWING_COST if m[1] == "swing" else 1.0
					if args != null and seat.allowance >= cost:
						seat.allowance -= cost
						command_received.emit(id, StringName(m[1]), args)
			"want_course":
				if not seat.course_sent and _course_hash != "":
					seat.course_sent = true
					link.send_bytes(_course_message, true)
			"ready":
				if m.size() == 2 and m[1] is String and m[1] == _course_hash and _course_hash != "" and not seat.ready:
					seat.ready = true
					for key: String in ["round", "hole", "turn", "latest"]:
						if _catch_up.get(key) != null:
							link.send_bytes(_catch_up[key])
			"bye":
				link.close()
				_give_up_seat(id)
				return
	if _seats.has(id) and seat.link == link and (link.closed or link.silence > SILENCE_LIMIT):
		link.close()
		seat.link = null
		seat.ready = false
		seat.away = 0.0
		_tell_everyone("%s lost connection. %s" % [seat.player.name, "Their place is kept for %d minutes." % roundi(keep_seat_in_round / 60.0) if _in_round else "Waiting for them to come back."])
		_send_lobby()


func _give_up_seat(id: String) -> void:
	var player_name: String = _seats[id].player.name
	_seats.erase(id)
	_gone[id] = true
	_tell_everyone("%s left the game." % player_name)
	_send_lobby()
	player_left.emit(id)


func _send_away(id: String, reason: String) -> void:
	if _seats[id].link:
		_finish(_seats[id].link, ["closed", reason])
	_give_up_seat(id)


## Makes the seats match a round that is starting. Its players were chosen before the course loaded,
## and a saved round has its own: some may have left by now, and some may not have joined yet.
func _expect_players(players: Array) -> void:
	var ids := players.map(func(p: Dictionary) -> String: return p.id)
	for id: String in _seats.keys():
		if id != my_id and not id in ids:
			if _seats[id].link:
				_finish(_seats[id].link, ["closed", "The host started a round without you."])
			_seats.erase(id)
	for p: Dictionary in players:
		if p.id.length() != ID_LENGTH or _seats.has(p.id):
			continue
		if _gone.has(p.id) or _removed.has(p.id):
			# Deferred, because Game is still busy announcing the round.
			player_left.emit.call_deferred(p.id)
			continue
		var seat := Seat.new()
		seat.player = NetGuard.player(p, p.id)
		_seats[p.id] = seat
	_send_lobby()


func _send_lobby() -> void:
	var players := []
	for id: String in _seats:
		var d: Dictionary = _seats[id].player.to_dict()
		d.online = id == my_id or _seats[id].link != null
		players.append(d)
	for seat: Seat in _seats.values():
		if seat.link:
			seat.link.send(["lobby", players])
	lobby_changed.emit(players)


func _tell_everyone(text: String, except := "") -> void:
	for id: String in _seats:
		if _seats[id].link and id != except:
			_seats[id].link.send(["notice", text])
	notice.emit(text)


func _unused_name(wanted: String) -> String:
	var names := _seats.values().map(func(s: Seat) -> String: return s.player.name)
	var n := 2
	var out := wanted
	while out in names:
		out = "%s %d" % [wanted.left(NetGuard.NAME_LENGTH - 2), n]
		n += 1
	return out


func _forget_course() -> void:
	_course_serial += 1
	_course_hash = ""
	_course_message = PackedByteArray()
	_catch_up = {}
	for seat: Seat in _seats.values():
		seat.ready = false
		seat.course_sent = false


# --- Guest ------------------------------------------------------------------------------------

## Tries every address at once; the first phone that answers wins.
func _connect() -> void:
	_attempt_age = 0.0
	for address: String in _target.addresses:
		_tries.append(NetLink.connect_to(address, _target.port))


func _run_guest(delta: float) -> void:
	if _away >= 0.0:
		_away += delta
		if _away > keep_seat_in_round:
			if _round_finished:
				return leave() # the final scorecard stays up
			return _end("The connection to the host's phone was lost.")
	if connected:
		var link := _link
		for m in link.poll(delta):
			_hear_host(m)
			if _link != link:
				return
		if link.closed or link.silence > SILENCE_LIMIT:
			link.close()
			_link = null
			connected = false
			_away = 0.0
			_attempt_age = 0.0
			notice.emit("Connection lost. Reconnecting…")
		return
	_attempt_age += delta
	if _link:
		for m in _link.poll(delta):
			_hear_host(m)
			if not _link or _target.is_empty():
				return
		if connected:
			return
	for link in _tries:
		var messages := link.poll(delta)
		if link.is_open() and not _link:
			_link = link
			for m in messages:
				_hear_host(m)
	if _link and not _tries.is_empty():
		for link in _tries:
			if link != _link:
				link.close()
		_tries.clear()
	var failed := _link.closed if _link else _tries.all(func(l: NetLink) -> bool: return l.closed)
	if (failed and _attempt_age > 1.0) or _attempt_age > HELLO_LIMIT:
		for link in _tries:
			link.close()
		_tries.clear()
		if _link:
			_link.close()
			_link = null
		_connect()


func _hear_host(m: Array) -> void:
	match m[0]:
		"host":
			if not connected and m.size() == 2 and m[1] is String and m[1].length() == ID_LENGTH:
				_link.send(["hello", VERSION, _target.secret, _proof(m[1]), _me.to_dict()])
		"welcome":
			if connected or m.size() != 2 or not (m[1] is String and m[1].length() == ID_LENGTH):
				return
			my_id = m[1]
			connected = true
			_link.limit = NetLink.LARGE
			if _away >= 0.0:
				_away = -1.0
				notice.emit("You are back in the game.")
		"refused", "closed":
			var reason := NetGuard.text(m[1], 200) if m.size() == 2 and m[1] is String else ""
			_link.close()
			if m[0] == "refused" and _away < 0.0 and not connected:
				_refusal = reason if reason != "" else NO_GAME
				_target = {}
			elif _round_finished:
				# The final scorecard stays up.
				leave()
			elif reason == "" or reason == NO_GAME:
				_end("The host's game is no longer open.")
			else:
				_end(reason)
		"lobby":
			if connected and m.size() == 2 and m[1] is Array and m[1].size() <= MAX_PLAYERS:
				var players := []
				for p: Variant in m[1]:
					if p is Dictionary and p.get("id") is String:
						var d := NetGuard.player(p, p.id).to_dict()
						d.online = p.get("online") is bool and p.online
						players.append(d)
				lobby_changed.emit(players)
		"notice":
			if connected and m.size() == 2 and m[1] is String:
				notice.emit(NetGuard.text(m[1], 200))
		"course_info":
			if connected and m.size() == 2 and m[1] is String:
				_offer_course(m[1])
		"course":
			if connected and m.size() == 4 and m[1] is String and m[2] is int and m[3] is PackedByteArray:
				_receive_course(m[1], m[2], m[3])
		"event":
			if connected and m.size() == 3 and (m[1] is String or m[1] is StringName) and m[2] is Dictionary and _loaded_hash != "":
				var name := StringName(m[1])
				var data := NetGuard.event(name, m[2])
				if not data.is_empty():
					_round_finished = name == &"round_over"
					event_received.emit(name, data)
				else:
					push_warning("Ignored a bad '%s' event from the host" % NetGuard.text(m[1], 32))


func _offer_course(course_hash: String) -> void:
	_round_finished = false
	if course_hash == _loaded_hash:
		_link.send(["ready", course_hash])
	elif course_hash != _wanted_hash or not _loading:
		_wanted_hash = course_hash
		_loading = null
		_loaded_hash = ""
		_link.limit = NetGuard.MAX_COURSE
		_link.send(["want_course"])


func _receive_course(course_hash: String, size: int, bytes: PackedByteArray) -> void:
	if course_hash != _wanted_hash or _loading:
		return
	_link.limit = NetLink.LARGE
	var serial := _serial
	var out := []
	await _in_background(func() -> void: out.append(NetGuard.unpack_course(size, bytes)))
	if serial != _serial or course_hash != _wanted_hash or _loading or _loaded_hash == course_hash:
		return
	if not out[0]:
		return _end("The course from the host's phone could not be opened.")
	var course: CourseData = out[0]
	_loading = course
	course_received.emit(course)


func _end(reason: String) -> void:
	leave()
	disconnected.emit(reason)


# --- Shared -----------------------------------------------------------------------------------

## Says one last thing and closes once it has had time to arrive.
func _finish(link: NetLink, message: Array) -> void:
	link.send(message)
	link.poll(0.0)
	_ending.append([link, 0.0])


## Seconds since `last`, but never much: Android stops the whole game while another app is in front,
## and that pause must not look like the other phones going silent.
static func _step(last: int) -> float:
	return minf((Time.get_ticks_usec() - last) / 1e6, 0.25)


## This phone's secret. Never shown, logged or sent.
func _key() -> PackedByteArray:
	if _saved_key.is_empty():
		_saved_key = FileAccess.get_file_as_bytes(key_path) if FileAccess.file_exists(key_path) else PackedByteArray()
	if _saved_key.size() != KEY_LENGTH:
		_saved_key = Crypto.new().generate_random_bytes(KEY_LENGTH)
		var f := FileAccess.open(key_path, FileAccess.WRITE)
		if not f or not f.store_buffer(_saved_key):
			Platform.log_line("net", "Could not save this phone's key")
	return _saved_key


## Tells a host that this is the same phone as last time. Different for every host, so one host can't
## use it to pose as this player in another's game.
func _proof(host_id: String) -> PackedByteArray:
	return (_key() + host_id.to_ascii_buffer()).hex_encode().sha256_buffer()


static func _id_of(key: PackedByteArray) -> String:
	return _hash(key).left(ID_LENGTH)


static func _hash(bytes: PackedByteArray) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(bytes)
	return h.finish().hex_encode()


func _in_background(work: Callable) -> void:
	var id := WorkerThreadPool.add_task(work)
	_tasks.append(id)
	while not WorkerThreadPool.is_task_completed(id):
		await get_tree().process_frame
	_tasks.erase(id)
	WorkerThreadPool.wait_for_task_completion(id)


## Godot crashes if the app closes while one of these is still running.
func _exit_tree() -> void:
	for id in _tasks:
		WorkerThreadPool.wait_for_task_completion(id)
	_tasks.clear()
