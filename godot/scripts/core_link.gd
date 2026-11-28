## Connection to the game core: the native plugin on Android (core runs in a hidden WebView), or the
## Node core server on desktop (scripts/core-server.mjs) for development and screenshots.
class_name CoreLink
extends Node

signal event(e: Dictionary)
signal device(e: Dictionary)

var plugin: Object = null
var ws: WebSocketPeer = null
var is_ready := false
var queue: Array[String] = []

func _ready() -> void:
	if Engine.has_singleton("GyroGolf"):
		plugin = Engine.get_singleton("GyroGolf")
		plugin.connect("core_event", _on_core)
		plugin.connect("device_event", func(j): device.emit(JSON.parse_string(j)))
	else:
		ws = WebSocketPeer.new()
		ws.inbound_buffer_size = 64 * 1024 * 1024
		ws.max_queued_packets = 4096
		ws.connect_to_url("ws://127.0.0.1:%d" % int(OS.get_environment("GG_CORE_PORT") if OS.get_environment("GG_CORE_PORT") != "" else "8790"))

func _process(_dt: float) -> void:
	if ws:
		ws.poll()
		if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
			while ws.get_available_packet_count() > 0:
				_on_core(ws.get_packet().get_string_from_utf8())

func _on_core(json: String) -> void:
	var e = JSON.parse_string(json)
	if typeof(e) != TYPE_DICTIONARY:
		return
	if e.t == "coreReady":
		is_ready = true
		for q in queue:
			_send(q)
		queue.clear()
	event.emit(e)

func cmd(c: Dictionary) -> void:
	var j := JSON.stringify(c)
	if is_ready: _send(j)
	else: queue.append(j)

func _send(j: String) -> void:
	if plugin: plugin.cmd(j)
	elif ws: ws.send_text(j)

## Desktop/testing only: feed gyro samples through the socket (on the phone they never pass Godot).
func gyro(flat: Array) -> void:
	if ws: ws.send_text(JSON.stringify({"t": "gyro", "flat": flat}))

func open_cast() -> bool: return plugin.openCast() if plugin else false
func vibrate(ms: int) -> void: if plugin: plugin.vibrate(ms)
func log_perf(d: Dictionary) -> void:
	if plugin: plugin.logPerf(JSON.stringify(d))
	else: print("GyroGolfPerf ", JSON.stringify(d))
