class_name Fetcher
extends Node
## Downloads over HTTPS from the fixed list of services the importer uses, several at a time.

const HOSTS: Array[String] = ["overpass.private.coffee", "overpass-api.de", "nominatim.openstreetmap.org", "s3.amazonaws.com", "dataforgood-fb-data.s3.amazonaws.com"]
## Map services ask every app to say what it is.
const USER_AGENT := "GyroGolf/1.0 (Android golf game; course import)"
const _PARALLEL := 8

var cancelled := false
var work := BackgroundWork.new()   ## for reading what was downloaded
var _threads: Array[Thread] = []


func _init() -> void:
	add_child(work)


## Awaitable. {code: int (0 = no answer), body: PackedByteArray, headers: Dictionary}
func fetch(url: String, max_bytes: int, timeout := 30.0, headers := PackedStringArray(), post := "") -> Dictionary:
	if cancelled or not url.begins_with("https://") or not url.get_slice("/", 2) in HOSTS:
		return _nothing()
	headers = headers.duplicate()
	# A browser fills these in itself, and may refuse the request when a page tries to.
	if not OS.has_feature("web"):
		headers.append("User-Agent: " + USER_AGENT)
		headers.append("Accept-Encoding: gzip")
	if post != "":
		headers.append("Content-Type: application/x-www-form-urlencoded")
	var http := HTTPClient.new()
	var tls := _use_test_proxy(http)
	return await _run(func() -> Dictionary: return _ask(http, url.get_slice("/", 2), 443, tls, url.substr(url.find("/", 8)), headers, post, max_bytes, timeout))


## Not an HTTPRequest: on its own thread it freezes the game when cancelled while a server is silent,
## and without one it reads only once per frame. A thread for each, because the shared ones are few.
func _run(ask: Callable) -> Dictionary:
	var thread := Thread.new()
	thread.start(ask)
	_threads.append(thread)
	while thread.is_alive():
		await get_tree().process_frame
	_threads.erase(thread)
	return thread.wait_to_finish()


## On its own thread. Never blocks for long, so it notices `cancelled` at once.
func _ask(http: HTTPClient, host: String, port: int, tls: TLSOptions, path: String, headers: PackedStringArray, post: String, max_bytes: int, timeout: float) -> Dictionary:
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0)
	var asked := false
	var code := 0
	var length := -1
	var fields := {}
	var body := PackedByteArray()
	http.connect_to_host(host, port, tls)
	while not cancelled and Time.get_ticks_msec() < deadline and body.size() <= max_bytes:
		http.poll()
		# Kept now, because a connection that closes forgets its answer.
		if code == 0 and http.has_response():
			code = http.get_response_code()
			# A browser unpacks what it receives but still tells the packed length.
			length = -1 if OS.has_feature("web") else http.get_response_body_length()
			for line in http.get_response_headers():
				fields[line.get_slice(":", 0).to_lower()] = line.substr(line.find(":") + 1).strip_edges()
		match http.get_status():
			HTTPClient.STATUS_CONNECTED when not asked:
				asked = true
				http.request(HTTPClient.METHOD_GET if post == "" else HTTPClient.METHOD_POST, path, headers, post)
			HTTPClient.STATUS_BODY:
				var chunk := http.read_response_body_chunk()
				body.append_array(chunk)
				if not chunk.is_empty():
					continue
			HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING, HTTPClient.STATUS_REQUESTING:
				pass
			_:
				# Finished or failed. With a known length only that counts: many servers hang up right after.
				var complete := body.size() == length if length >= 0 else http.get_status() in [HTTPClient.STATUS_CONNECTED, HTTPClient.STATUS_DISCONNECTED]
				if code == 0 or not complete:
					return _nothing()
				if fields.get("content-encoding") == "gzip" and not OS.has_feature("web"):
					body = body.decompress_dynamic(max_bytes, FileAccess.COMPRESSION_GZIP)
					if body.is_empty():
						return _nothing()
				return { code = code, body = body, headers = fields }
		OS.delay_msec(5)
	return _nothing()


static func _nothing() -> Dictionary:
	return { code = 0, body = PackedByteArray(), headers = {} }


## Godot crashes if the app closes while one of these is still running.
func _exit_tree() -> void:
	cancelled = true
	for thread in _threads:
		thread.wait_to_finish()
	_threads.clear()


## Awaitable. Answers in the order of `requests`, each {url, headers?}. Tries a failed one again once.
## `on_progress` gets the fraction done.
func fetch_all(requests: Array[Dictionary], max_bytes: int, on_progress: Callable) -> Array[Dictionary]:
	var answers: Array[Dictionary] = []
	answers.resize(requests.size())
	var state := { next = 0, done = 0 }
	var worker := func() -> void:
		while state.next < requests.size():
			var i: int = state.next
			state.next += 1
			var headers: PackedStringArray = requests[i].get("headers", PackedStringArray())
			var a := await fetch(requests[i].url, max_bytes, 20.0, headers)
			if a.code == 0 or a.code >= 500:
				a = await fetch(requests[i].url, max_bytes, 20.0, headers)
			answers[i] = a
			state.done += 1
			on_progress.call(float(state.done) / requests.size())
	for i in mini(_PARALLEL, requests.size()):
		worker.call()
	while state.done < requests.size():
		await get_tree().process_frame
	return answers


## Cloud test machines only reach the internet through a proxy. Never used in the app itself.
func _use_test_proxy(http: HTTPClient) -> TLSOptions:
	if OS.has_feature("editor"):
		var proxy := OS.get_environment("HTTPS_PROXY").trim_prefix("http://").trim_suffix("/")
		if proxy != "":
			http.set_https_proxy(proxy.get_slice(":", 0), proxy.get_slice(":", 1).to_int())
		var bundle := OS.get_environment("SSL_CERT_FILE")
		var cert := X509Certificate.new()
		if bundle != "" and cert.load(bundle) == OK:
			return TLSOptions.client(cert)
	return TLSOptions.client()
