@tool
class_name MCPHttpServer
extends RefCounted

const MCPDispatcher := preload("../protocol/mcp_dispatcher.gd")
const MCPAndroidDebuggerRef := preload("../runtime/mcp_android_debugger.gd")

const SETTING_BIND_HOST := "godot_mcp_android/bind_host"
const SETTING_HTTP_PORT := "godot_mcp_android/http_port"
const CLIENT_IDLE_TIMEOUT_MS := 30000

var bind_host := "127.0.0.1"
var port := 8765

var _editor_interface: EditorInterface
var _dispatcher: MCPDispatcher
var _server := TCPServer.new()
var _clients: Array[Dictionary] = []


func _init(
	editor_interface: EditorInterface,
	debugger: MCPAndroidDebuggerRef = null,
	plugin: EditorPlugin = null,
	shared_dispatcher: MCPDispatcher = null,
) -> void:
	_editor_interface = editor_interface
	_dispatcher = shared_dispatcher if shared_dispatcher != null else MCPDispatcher.new(_editor_interface, debugger, plugin)


func start() -> Error:
	_apply_settings()
	return _server.listen(port, bind_host)


func is_listening() -> bool:
	return _server.is_listening()


func configure(host: String, p_port: int) -> void:
	bind_host = host
	port = p_port


func restart() -> Error:
	stop()
	return start()


func _apply_settings() -> void:
	bind_host = ProjectSettings.get_setting(SETTING_BIND_HOST, bind_host)
	port = ProjectSettings.get_setting(SETTING_HTTP_PORT, port)


func stop() -> void:
	for client in _clients:
		var peer: StreamPeerTCP = client.get("peer")
		if peer != null:
			peer.disconnect_from_host()
	_clients.clear()
	_server.stop()


func poll() -> void:
	while _server.is_connection_available():
		var peer := _server.take_connection()
		if peer == null:
			continue
		peer.set_no_delay(true)
		_clients.append({
			"peer": peer,
			"buffer": PackedByteArray(),
			"write_buffer": PackedByteArray(),
			"write_offset": 0,
			"last_activity_ms": Time.get_ticks_msec(),
		})

	var now_ms := Time.get_ticks_msec()
	for index in range(_clients.size() - 1, -1, -1):
		var client := _clients[index]
		var peer: StreamPeerTCP = client["peer"]
		if peer == null:
			_clients.remove_at(index)
			continue

		peer.poll()
		var status := peer.get_status()
		if status == StreamPeerTCP.STATUS_NONE or status == StreamPeerTCP.STATUS_ERROR:
			_clients.remove_at(index)
			continue

		# Flush pending outgoing response bytes before closing (prevents truncating large JSON on Android).
		var write_buf: PackedByteArray = client["write_buffer"]
		if not write_buf.is_empty():
			var write_offset := int(client["write_offset"])
			var remaining := write_buf.slice(write_offset)
			var res := peer.put_partial_data(remaining)
			if res[0] != OK:
				peer.disconnect_from_host()
				_clients.remove_at(index)
				continue
			write_offset += int(res[1])
			if int(res[1]) > 0:
				client["last_activity_ms"] = now_ms
			client["write_offset"] = write_offset
			if write_offset >= write_buf.size():
				peer.disconnect_from_host()
				_clients.remove_at(index)
				continue
			if now_ms - int(client["last_activity_ms"]) > CLIENT_IDLE_TIMEOUT_MS:
				peer.disconnect_from_host()
				_clients.remove_at(index)
				continue
			_clients[index] = client
			continue

		var available := peer.get_available_bytes()
		if available > 0:
			var chunk := peer.get_data(available)
			if chunk[0] != OK:
				_queue_response(client, 500, {"error": "failed to read request"})
				_clients[index] = client
				continue
			var buffer: PackedByteArray = client["buffer"]
			buffer.append_array(chunk[1])
			client["buffer"] = buffer
			client["last_activity_ms"] = now_ms
		elif now_ms - int(client["last_activity_ms"]) > CLIENT_IDLE_TIMEOUT_MS:
			peer.disconnect_from_host()
			_clients.remove_at(index)
			continue

		var req_buffer: PackedByteArray = client["buffer"]
		if req_buffer.is_empty():
			_clients[index] = client
			continue

		var header_end := _find_header_end(req_buffer)
		if header_end == -1:
			_clients[index] = client
			continue

		var header_text := req_buffer.slice(0, header_end).get_string_from_utf8()
		var body_start := header_end + 4
		var is_chunked := _is_chunked_encoding(header_text)
		var body_bytes := PackedByteArray()

		if is_chunked:
			var decoded := _try_decode_chunked(req_buffer.slice(body_start))
			if not bool(decoded.get("complete", false)):
				if bool(decoded.get("error", false)):
					_queue_response(client, 400, {"error": "malformed chunked HTTP body"})
				_clients[index] = client
				continue
			body_bytes = decoded["body"]
		else:
			var content_length := _get_content_length(header_text)
			if req_buffer.size() < body_start + content_length:
				_clients[index] = client
				continue
			body_bytes = req_buffer.slice(body_start, body_start + content_length)

		var response := _handle_http_request(header_text, body_bytes.get_string_from_utf8())
		_queue_response(client, int(response["status"]), response["body"])
		client["buffer"] = PackedByteArray()
		client["last_activity_ms"] = now_ms

		# Attempt an immediate first write right away for low latency.
		var out_buf: PackedByteArray = client["write_buffer"]
		var first := peer.put_partial_data(out_buf)
		if first[0] != OK:
			peer.disconnect_from_host()
			_clients.remove_at(index)
			continue
		var sent := int(first[1])
		client["write_offset"] = sent
		if sent >= out_buf.size():
			peer.disconnect_from_host()
			_clients.remove_at(index)
			continue
		_clients[index] = client


func _find_header_end(buffer: PackedByteArray) -> int:
	var limit := buffer.size() - 3
	for i in range(limit):
		if buffer[i] == 13 and buffer[i + 1] == 10 and buffer[i + 2] == 13 and buffer[i + 3] == 10:
			return i
	return -1


func _is_chunked_encoding(header_text: String) -> bool:
	for line in header_text.split("\r\n"):
		var separator := String(line).find(":")
		if separator == -1:
			continue
		var key := String(line).substr(0, separator).strip_edges().to_lower()
		if key == "transfer-encoding":
			return String(line).substr(separator + 1).to_lower().contains("chunked")
	return false


func _try_decode_chunked(data: PackedByteArray) -> Dictionary:
	var out := PackedByteArray()
	var pos := 0
	var total := data.size()
	while true:
		var line_end := -1
		for i in range(pos, total - 1):
			if data[i] == 13 and data[i + 1] == 10:
				line_end = i
				break
		if line_end == -1:
			return {"complete": false, "error": false}
		var size_str := data.slice(pos, line_end).get_string_from_ascii().strip_edges()
		var semi := size_str.find(";")
		if semi != -1:
			size_str = size_str.substr(0, semi).strip_edges()
		if not size_str.is_valid_hex_number(false):
			return {"complete": false, "error": true}
		var chunk_size := ("0x" + size_str).hex_to_int()
		if chunk_size < 0:
			return {"complete": false, "error": true}
		pos = line_end + 2
		if chunk_size == 0:
			if total < pos + 2:
				return {"complete": false, "error": false}
			return {"complete": true, "error": false, "body": out}
		if total < pos + chunk_size + 2:
			return {"complete": false, "error": false}
		out.append_array(data.slice(pos, pos + chunk_size))
		pos += chunk_size + 2
	return {"complete": false, "error": false}


func _handle_http_request(header_text: String, body: String) -> Dictionary:
	var header_lines := header_text.split("\r\n")
	if header_lines.is_empty():
		return _http_result(400, {"error": "missing request line"})

	var request_line := String(header_lines[0]).split(" ")
	if request_line.size() < 2:
		return _http_result(400, {"error": "malformed request line"})

	var method := String(request_line[0])
	var path := String(request_line[1])
	if method == "OPTIONS":
		return _http_result(204, null)

	if method == "GET" and path == "/health":
		return _http_result(200, {
			"ok": true,
			"name": "godot-mcp-android",
			"transport": "http-json-rpc",
		})

	if method != "POST" or (path != "/rpc" and path != "/"):
		return _http_result(404, {"error": "use POST /, POST /rpc, or GET /health"})

	var parsed: Variant = JSON.parse_string(body)
	if typeof(parsed) != TYPE_DICTIONARY:
		return _http_result(400, {"error": "request body must be a JSON object"})

	var result := _dispatcher.handle(parsed)
	return _http_result(200, result)


func _get_content_length(header_text: String) -> int:
	for line in header_text.split("\r\n"):
		var separator := String(line).find(":")
		if separator == -1:
			continue

		var key := String(line).substr(0, separator).strip_edges().to_lower()
		if key == "content-length":
			return maxi(0, String(line).substr(separator + 1).strip_edges().to_int())

	return 0


func _queue_response(client: Dictionary, status: int, body: Variant) -> void:
	var status_text := "No Content" if status == 204 else ("OK" if status < 400 else "Error")
	var body_text := "" if status == 204 else JSON.stringify(body)
	var body_bytes := body_text.to_utf8_buffer()
	var response := "HTTP/1.1 %d %s\r\n" % [status, status_text]
	response += "Content-Type: application/json; charset=utf-8\r\n"
	response += "Access-Control-Allow-Origin: *\r\n"
	response += "Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n"
	response += "Access-Control-Allow-Headers: Content-Type, Authorization\r\n"
	response += "Connection: close\r\n"
	response += "Content-Length: %d\r\n\r\n" % body_bytes.size()
	var full_buf := response.to_utf8_buffer()
	full_buf.append_array(body_bytes)
	client["write_buffer"] = full_buf
	client["write_offset"] = 0


func _http_result(status: int, body: Variant) -> Dictionary:
	return {
		"status": status,
		"body": body,
	}
