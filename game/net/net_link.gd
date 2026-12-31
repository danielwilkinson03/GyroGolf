class_name NetLink
extends RefCounted
## One connection to another phone, carrying whole messages: Arrays starting with the message name.
## On the wire each is a 4-byte length and Godot's own encoding with objects switched off.
## Call poll() every frame; it never blocks.

const SMALL := 64 * 1024               ## most a guest may send at once
const LARGE := 2 * 1024 * 1024         ## most a host may send at once, apart from a course
const MAX_WAITING := 4 * 1024 * 1024   ## unsent bytes before a phone counts as gone (a course is extra)
const MAX_PER_POLL := 10               ## far above real play; the rest waits for the next frame
const CHUNK := 64 * 1024
const PING_EVERY := 1.0

## Seconds without hearing anything. Time this phone itself was paused does not count.
var silence := 0.0
var address := ""
var closed := false
## Largest message accepted now. A guest raises it only while it waits for a course.
var limit := SMALL

var _tcp: StreamPeerTCP
var _parts: Array[PackedByteArray] = []
var _need := 4
var _in_header := true
var _out: Array[PackedByteArray] = []
var _out_at := 0
var _waiting := 0
var _since_ping := 0.0
var _was_connected := false


func _init(tcp: StreamPeerTCP) -> void:
	_tcp = tcp


static func connect_to(host: String, port: int) -> NetLink:
	var tcp := StreamPeerTCP.new()
	var link := NetLink.new(tcp)
	link.address = host
	link.closed = tcp.connect_to_host(host, port) != OK
	return link


func is_open() -> bool:
	return not closed and _was_connected


func send(message: Array) -> void:
	send_bytes(var_to_bytes(message))


## For a message encoded earlier. `extra` = don't count it towards MAX_WAITING.
func send_bytes(body: PackedByteArray, extra := false) -> void:
	if closed:
		return
	var framed := PackedByteArray()
	framed.resize(4)
	framed.encode_u32(0, body.size())
	framed.append_array(body)
	_out.append(framed)
	if not extra:
		_waiting += framed.size()
	if _waiting > MAX_WAITING:
		close()


## Sends and receives. Returns the messages that arrived. A broken one closes the connection.
func poll(delta: float) -> Array[Array]:
	var got: Array[Array] = []
	if closed:
		return got
	_tcp.poll()
	silence += delta
	match _tcp.get_status():
		StreamPeerTCP.STATUS_CONNECTING:
			return got
		StreamPeerTCP.STATUS_CONNECTED:
			if not _was_connected:
				_was_connected = true
				_tcp.set_no_delay(true)
		_:
			closed = true
			return got
	_since_ping += delta
	if _since_ping >= PING_EVERY:
		_since_ping = 0.0
		send(["ping"])
	_receive(got)
	_flush()
	return got


func close() -> void:
	closed = true
	_tcp.disconnect_from_host()


func _receive(got: Array[Array]) -> void:
	var read := 0
	while read < MAX_PER_POLL:
		while _need > 0:
			var available := mini(_tcp.get_available_bytes(), _need)
			if available <= 0:
				return
			var r := _tcp.get_partial_data(mini(available, CHUNK))
			if r[0] != OK or r[1].is_empty():
				return
			silence = 0.0
			_parts.append(r[1])
			_need -= r[1].size()
		var whole := PackedByteArray()
		for p in _parts:
			whole.append_array(p)
		_parts.clear()
		if _in_header:
			_need = whole.decode_u32(0)
			_in_header = false
			if _need == 0 or _need > limit:
				return close()
			continue
		_need = 4
		_in_header = true
		read += 1
		var message: Variant = bytes_to_var(whole)
		if not (message is Array and not message.is_empty() and message[0] is String):
			return close()
		if message[0] != "ping":
			got.append(message)


func _flush() -> void:
	while not closed and not _out.is_empty():
		var chunk := _out[0].slice(_out_at, _out_at + CHUNK)
		var r := _tcp.put_partial_data(chunk)
		if r[0] != OK:
			return close()
		_out_at += r[1]
		if _out_at >= _out[0].size():
			_waiting = maxi(0, _waiting - _out.pop_front().size())
			_out_at = 0
		if r[1] < chunk.size():
			return
