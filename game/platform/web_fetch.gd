class_name WebFetch
extends RefCounted
## Downloads in a browser with the page's own fetch, because Godot's HTTPClient there sometimes misses the
## status of an answer that arrives between two of its questions, and then loses the whole answer.


## Awaitable. {code: int (0 = no answer), body: PackedByteArray, headers: Dictionary}. `stopped` ends the wait early.
static func ask(url: String, max_bytes: int, timeout: float, headers := PackedStringArray(), post := "", stopped := Callable()) -> Dictionary:
	var tree: SceneTree = Engine.get_main_loop()
	var request: JavaScriptObject = JavaScriptBridge.get_interface("gyrogolf").download(url, max_bytes, timeout * 1000.0, "\n".join(headers), post)
	while not request.done:
		if stopped.is_valid() and stopped.call():
			request.stop()
			return { code = 0, body = PackedByteArray(), headers = {} }
		await tree.process_frame
	var retry: String = request.retry
	return {
		code = int(request.code),
		body = JavaScriptBridge.js_buffer_to_packed_byte_array(request.body),
		headers = {} if retry == "" else { "retry-after": retry },
	}
