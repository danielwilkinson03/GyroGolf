class_name Fetcher
extends Node
## Downloads over HTTPS from the fixed list of services the importer uses, several at a time.

const HOSTS: Array[String] = ["overpass.private.coffee", "overpass-api.de", "nominatim.openstreetmap.org", "s3.amazonaws.com", "dataforgood-fb-data.s3.amazonaws.com"]
## Map services ask every app to say what it is.
const USER_AGENT := "GyroGolf/1.0 (Android golf game; course import)"
const _PARALLEL := 8

var cancelled := false


## Awaitable. {code: int (0 = no answer), body: PackedByteArray, headers: Dictionary}
func fetch(url: String, max_bytes: int, timeout := 30.0, headers := PackedStringArray(), post := "") -> Dictionary:
	var nothing := { code = 0, body = PackedByteArray(), headers = {} }
	if cancelled or not url.begins_with("https://") or not url.get_slice("/", 2) in HOSTS:
		return nothing
	var http := HTTPRequest.new()
	http.use_threads = true
	http.timeout = timeout
	http.body_size_limit = max_bytes
	http.max_redirects = 0
	_use_test_proxy(http)
	add_child(http)
	var answer := {}
	http.request_completed.connect(func(result: int, code: int, head: PackedStringArray, body: PackedByteArray) -> void:
		var fields := {}
		for line in head:
			fields[line.get_slice(":", 0).to_lower()] = line.substr(line.find(":") + 1).strip_edges()
		answer.merge({ code = code if result == HTTPRequest.RESULT_SUCCESS else 0, body = body, headers = fields }))
	headers = headers.duplicate()
	headers.append("User-Agent: " + USER_AGENT)
	var method := HTTPClient.METHOD_GET if post == "" else HTTPClient.METHOD_POST
	if post != "":
		headers.append("Content-Type: application/x-www-form-urlencoded")
	if http.request(url, headers, method, post) != OK:
		http.queue_free()
		return nothing
	while answer.is_empty() and not cancelled:
		await get_tree().process_frame
	http.cancel_request()
	http.queue_free()
	return nothing if answer.is_empty() else answer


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
func _use_test_proxy(http: HTTPRequest) -> void:
	if not OS.has_feature("editor"):
		return
	var proxy := OS.get_environment("HTTPS_PROXY").trim_prefix("http://").trim_suffix("/")
	if proxy != "":
		http.set_https_proxy(proxy.get_slice(":", 0), proxy.get_slice(":", 1).to_int())
	var bundle := OS.get_environment("SSL_CERT_FILE")
	if bundle != "":
		var cert := X509Certificate.new()
		if cert.load(bundle) == OK:
			http.set_tls_options(TLSOptions.client(cert))
