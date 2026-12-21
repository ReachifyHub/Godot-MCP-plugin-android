@tool
class_name MCPOpenAIClient
extends Node
## Pure GDScript OpenAI-compatible HTTP/HTTPS client with real SSE token streaming,
## reasoning_content support (GLM / DeepSeek / Qwen), streaming tool_calls assembly,
## automatic JSON fallback, and GET /models listing. Built on Godot 4 HTTPClient +
## TLSOptions.client() for zero-dependency Android compatibility.

signal stream_delta(content_chunk: String, reasoning_chunk: String)
signal stream_status(text: String)
signal chat_completed(message: Dictionary, usage: Dictionary)
signal models_loaded(models: Array[String])
signal request_failed(error_message: String, status_code: int)

const CONNECT_TIMEOUT_MS := 45000
const IDLE_TIMEOUT_MS := 120000

enum Mode {
	NONE,
	CHAT,
	MODELS,
}

var _http: HTTPClient = null
var _mode: int = Mode.NONE
var _active: bool = false
var _request_sent: bool = false
var _use_stream: bool = true
var _is_sse_response: bool = false
var _headers_checked: bool = false
var _response_code: int = 0
var _host: String = ""
var _port: int = 443
var _path: String = "/v1/chat/completions"
var _use_tls: bool = true
var _req_headers: PackedStringArray = PackedStringArray()
var _req_method: int = HTTPClient.METHOD_POST
var _req_body: String = ""

var _byte_buffer: PackedByteArray = PackedByteArray()
var _raw_body_bytes: PackedByteArray = PackedByteArray()
var _accum_content: String = ""
var _accum_reasoning: String = ""
var _tool_calls_by_index: Dictionary = {}
var _usage: Dictionary = {}

var _start_ms: int = 0
var _last_activity_ms: int = 0
var _done_emitted: bool = false


func is_busy() -> bool:
	return _active


func cancel() -> void:
	var was_active := _active
	_cleanup()
	if was_active:
		stream_status.emit("Cancelled.")


func send_chat(
	base_url: String,
	api_key: String,
	model: String,
	messages: Array,
	tools: Array,
	temperature: float = 0.3,
	max_tokens: int = 4096,
	use_stream: bool = true,
) -> void:
	if _active:
		_cleanup()

	var url_info := parse_endpoint_url(base_url, "/chat/completions")
	if not bool(url_info.get("ok", false)):
		request_failed.emit(str(url_info.get("error", "Invalid base URL")), 0)
		return

	var payload: Dictionary = {
		"model": model.strip_edges(),
		"messages": messages,
		"stream": use_stream,
	}
	if max_tokens > 0:
		payload["max_tokens"] = max_tokens
	if temperature >= 0.0:
		payload["temperature"] = temperature
	if not tools.is_empty():
		payload["tools"] = tools
		payload["tool_choice"] = "auto"

	_mode = Mode.CHAT
	_use_stream = use_stream
	_start_request(url_info, api_key, HTTPClient.METHOD_POST, JSON.stringify(payload), use_stream)


func fetch_models(base_url: String, api_key: String) -> void:
	if _active:
		_cleanup()

	var url_info := parse_endpoint_url(base_url, "/models")
	if not bool(url_info.get("ok", false)):
		request_failed.emit(str(url_info.get("error", "Invalid base URL")), 0)
		return

	_mode = Mode.MODELS
	_use_stream = false
	_start_request(url_info, api_key, HTTPClient.METHOD_GET, "", false)


func _start_request(
	url_info: Dictionary,
	api_key: String,
	method: int,
	body: String,
	accept_sse: bool,
) -> void:
	_host = str(url_info["host"])
	_port = int(url_info["port"])
	_path = str(url_info["path"])
	_use_tls = bool(url_info["tls"])
	_req_method = method
	_req_body = body

	var headers := PackedStringArray()
	# Note: Godot 4 HTTPClient.request() adds the Host header automatically; duplicating it breaks strict CDNs/proxies.
	headers.append("User-Agent: Godot-MCP-Android/0.5.8")
	headers.append("Accept: %s" % ("text/event-stream, application/json" if accept_sse else "application/json"))
	headers.append("Accept-Encoding: identity")
	headers.append("Connection: close")
	if not api_key.strip_edges().is_empty():
		headers.append("Authorization: Bearer %s" % api_key.strip_edges())
	if method == HTTPClient.METHOD_POST:
		headers.append("Content-Type: application/json; charset=utf-8")
	_req_headers = headers

	_byte_buffer = PackedByteArray()
	_raw_body_bytes = PackedByteArray()
	_accum_content = ""
	_accum_reasoning = ""
	_tool_calls_by_index = {}
	_usage = {}
	_headers_checked = false
	_is_sse_response = false
	_response_code = 0
	_request_sent = false
	_done_emitted = false

	_http = HTTPClient.new()
	var tls_opts: TLSOptions = TLSOptions.client() if _use_tls else null
	var err := _http.connect_to_host(_host, _port, tls_opts)
	if err != OK:
		_cleanup()
		request_failed.emit("Failed to connect to %s:%d (%s)" % [_host, _port, error_string(err)], 0)
		return

	_active = true
	_start_ms = Time.get_ticks_msec()
	_last_activity_ms = _start_ms
	set_process(true)
	stream_status.emit("Connecting to %s..." % _host)


func _process(_delta: float) -> void:
	if not _active or _http == null:
		set_process(false)
		return

	var now := Time.get_ticks_msec()
	if not _headers_checked and now - _start_ms > CONNECT_TIMEOUT_MS:
		_fail_and_cleanup("Timed out connecting to %s" % _host, 0)
		return
	if now - _last_activity_ms > IDLE_TIMEOUT_MS:
		_fail_and_cleanup("Timed out waiting for AI response from %s" % _host, _response_code)
		return

	var poll_err := _http.poll()
	if poll_err != OK:
		_fail_and_cleanup("HTTP poll error: %s" % error_string(poll_err), _response_code)
		return

	var status := _http.get_status()
	match status:
		HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING:
			return
		HTTPClient.STATUS_CONNECTED:
			if not _request_sent:
				var req_err: Error = _http.request(_req_method, _path, _req_headers, _req_body)
				if req_err != OK:
					_fail_and_cleanup("Failed to send request: %s" % error_string(req_err), 0)
					return
				_request_sent = true
				_last_activity_ms = now
				stream_status.emit("Waiting for model..." if _mode == Mode.CHAT else "Loading models...")
			else:
				# Request finished and connection returned to idle/connected.
				_finish_response()
		HTTPClient.STATUS_REQUESTING:
			return
		HTTPClient.STATUS_BODY:
			if not _headers_checked:
				_inspect_response_headers()
			_drain_body_chunks()
		HTTPClient.STATUS_DISCONNECTED:
			if _headers_checked or _raw_body_bytes.size() > 0 or _byte_buffer.size() > 0:
				_finish_response()
			else:
				_fail_and_cleanup("Connection closed by %s before responding." % _host, _response_code)
		HTTPClient.STATUS_CANT_RESOLVE:
			_fail_and_cleanup("Cannot resolve host: %s (check internet / base URL)" % _host, 0)
		HTTPClient.STATUS_CANT_CONNECT:
			_fail_and_cleanup("Cannot connect to %s:%d" % [_host, _port], 0)
		HTTPClient.STATUS_CONNECTION_ERROR:
			_fail_and_cleanup("Network/TLS error talking to %s" % _host, _response_code)
		HTTPClient.STATUS_TLS_HANDSHAKE_ERROR:
			_fail_and_cleanup("TLS handshake failed for %s" % _host, 0)
		_:
			return


func _inspect_response_headers() -> void:
	_headers_checked = true
	_response_code = _http.get_response_code()
	var hdrs := _http.get_response_headers_as_dictionary()
	var content_type := ""
	for k in hdrs.keys():
		if str(k).to_lower() == "content-type":
			content_type = str(hdrs[k]).to_lower()
			break
	_is_sse_response = _use_stream and _response_code >= 200 and _response_code < 300 and content_type.contains("text/event-stream")
	_last_activity_ms = Time.get_ticks_msec()
	if _mode == Mode.CHAT and _response_code >= 200 and _response_code < 300:
		stream_status.emit("Streaming..." if _is_sse_response else "Receiving response...")


func _drain_body_chunks() -> void:
	var iterations := 0
	while _active and _http != null and _http.get_status() == HTTPClient.STATUS_BODY and iterations < 16:
		iterations += 1
		var chunk := _http.read_response_body_chunk()
		if chunk.is_empty():
			break
		_last_activity_ms = Time.get_ticks_msec()
		if _is_sse_response:
			_byte_buffer.append_array(chunk)
			_process_sse_lines(false)
			if _done_emitted:
				return
		else:
			_raw_body_bytes.append_array(chunk)
		var poll_err := _http.poll()
		if poll_err != OK:
			break

	if _active and _http != null and _http.get_status() != HTTPClient.STATUS_BODY:
		_finish_response()


func _process_sse_lines(flush_tail: bool) -> void:
	while true:
		var nl := -1
		var size := _byte_buffer.size()
		for i in range(size):
			if _byte_buffer[i] == 10: # '\n'
				nl = i
				break
		if nl == -1:
			break
		var end_idx := nl
		if end_idx > 0 and _byte_buffer[end_idx - 1] == 13: # '\r'
			end_idx -= 1
		var line_bytes := _byte_buffer.slice(0, end_idx)
		_byte_buffer = _byte_buffer.slice(nl + 1)
		_handle_sse_line(line_bytes.get_string_from_utf8())
		if _done_emitted:
			return

	if flush_tail and not _byte_buffer.is_empty():
		var tail := _byte_buffer.get_string_from_utf8().strip_edges()
		_byte_buffer = PackedByteArray()
		if not tail.is_empty():
			_handle_sse_line(tail)


func _handle_sse_line(raw_line: String) -> void:
	var line := raw_line.strip_edges()
	if line.is_empty() or line.begins_with(":"):
		return
	if not line.begins_with("data:"):
		return
	var data_str := line.substr(5).strip_edges()
	if data_str == "[DONE]":
		_done_emitted = true
		_emit_chat_complete()
		return
	if data_str.is_empty():
		return

	var parsed: Variant = JSON.parse_string(data_str)
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var dict: Dictionary = parsed

	if dict.has("error"):
		var err_msg := _extract_error_message(dict)
		_fail_and_cleanup(err_msg, _response_code)
		return

	if dict.has("usage") and typeof(dict["usage"]) == TYPE_DICTIONARY:
		_usage = dict["usage"]

	var choices: Variant = dict.get("choices", [])
	if typeof(choices) != TYPE_ARRAY or (choices as Array).is_empty():
		return
	var first_choice: Variant = (choices as Array)[0]
	if typeof(first_choice) != TYPE_DICTIONARY:
		return
	var choice_dict: Dictionary = first_choice

	var delta_var: Variant = choice_dict.get("delta", choice_dict.get("message", {}))
	if typeof(delta_var) != TYPE_DICTIONARY:
		return
	var delta: Dictionary = delta_var

	var content_chunk := ""
	var c_var: Variant = delta.get("content", null)
	if typeof(c_var) == TYPE_STRING:
		content_chunk = c_var
		_accum_content += content_chunk

	var reasoning_chunk := ""
	var r_var: Variant = delta.get("reasoning_content", delta.get("reasoning", null))
	if typeof(r_var) == TYPE_STRING:
		reasoning_chunk = r_var
		_accum_reasoning += reasoning_chunk

	if not content_chunk.is_empty() or not reasoning_chunk.is_empty():
		stream_delta.emit(content_chunk, reasoning_chunk)

	var tc_var: Variant = delta.get("tool_calls", null)
	if typeof(tc_var) == TYPE_ARRAY:
		_merge_tool_call_deltas(tc_var as Array)


func _merge_tool_call_deltas(tc_array: Array) -> void:
	for raw_tc in tc_array:
		if typeof(raw_tc) != TYPE_DICTIONARY:
			continue
		var tc: Dictionary = raw_tc
		var idx := int(tc.get("index", _tool_calls_by_index.size()))
		var entry: Dictionary = _tool_calls_by_index.get(idx, {
			"id": "",
			"type": "function",
			"function": {"name": "", "arguments": ""},
		})
		var tc_id: Variant = tc.get("id", null)
		if typeof(tc_id) == TYPE_STRING and not (tc_id as String).is_empty():
			entry["id"] = tc_id
		var tc_type: Variant = tc.get("type", null)
		if typeof(tc_type) == TYPE_STRING and not (tc_type as String).is_empty():
			entry["type"] = tc_type
		var fn_var: Variant = tc.get("function", null)
		if typeof(fn_var) == TYPE_DICTIONARY:
			var fn_delta: Dictionary = fn_var
			var fn_entry: Dictionary = entry["function"]
			var fn_name: Variant = fn_delta.get("name", null)
			if typeof(fn_name) == TYPE_STRING and not (fn_name as String).is_empty():
				fn_entry["name"] = str(fn_entry["name"]) + str(fn_name)
			var fn_args: Variant = fn_delta.get("arguments", null)
			if typeof(fn_args) == TYPE_STRING:
				fn_entry["arguments"] = str(fn_entry["arguments"]) + str(fn_args)
			elif typeof(fn_args) == TYPE_DICTIONARY:
				fn_entry["arguments"] = JSON.stringify(fn_args)
			entry["function"] = fn_entry
		_tool_calls_by_index[idx] = entry


func _finish_response() -> void:
	if not _active or _done_emitted:
		return

	if not _headers_checked and _http != null:
		_inspect_response_headers()

	if _is_sse_response:
		_process_sse_lines(true)
		if not _done_emitted:
			_done_emitted = true
			_emit_chat_complete()
		return

	var body_text := _raw_body_bytes.get_string_from_utf8()
	if _response_code < 200 or _response_code >= 300:
		var err_msg := "HTTP %d" % _response_code
		var err_json: Variant = JSON.parse_string(body_text)
		if typeof(err_json) == TYPE_DICTIONARY:
			err_msg = _extract_error_message(err_json as Dictionary)
		elif not body_text.strip_edges().is_empty():
			err_msg += ": " + body_text.strip_edges().left(300)
		_fail_and_cleanup(err_msg, _response_code)
		return

	# Some providers ignore Content-Type and still send SSE lines.
	if _mode == Mode.CHAT and body_text.lstrip(" \t\r\n").begins_with("data:"):
		_byte_buffer = _raw_body_bytes
		_process_sse_lines(true)
		if not _done_emitted:
			_done_emitted = true
			_emit_chat_complete()
		return

	var parsed: Variant = JSON.parse_string(body_text)
	if typeof(parsed) != TYPE_DICTIONARY:
		_fail_and_cleanup("Invalid JSON response: %s" % body_text.strip_edges().left(240), _response_code)
		return
	var data: Dictionary = parsed

	if _mode == Mode.MODELS:
		var models: Array[String] = []
		var arr_var: Variant = data.get("data", [])
		if typeof(arr_var) == TYPE_ARRAY:
			for item in (arr_var as Array):
				if typeof(item) == TYPE_DICTIONARY:
					var mid := str((item as Dictionary).get("id", "")).strip_edges()
					if not mid.is_empty():
						models.append(mid)
		models.sort()
		_cleanup()
		models_loaded.emit(models)
		return

	if data.has("error"):
		_fail_and_cleanup(_extract_error_message(data), _response_code)
		return

	if data.has("usage") and typeof(data["usage"]) == TYPE_DICTIONARY:
		_usage = data["usage"]

	var choices: Variant = data.get("choices", [])
	if typeof(choices) != TYPE_ARRAY or (choices as Array).is_empty():
		_fail_and_cleanup("Response contained no choices.", _response_code)
		return
	var c0: Variant = (choices as Array)[0]
	if typeof(c0) != TYPE_DICTIONARY:
		_fail_and_cleanup("Malformed choice object in response.", _response_code)
		return
	var msg_var: Variant = (c0 as Dictionary).get("message", {})
	if typeof(msg_var) != TYPE_DICTIONARY:
		_fail_and_cleanup("Malformed message object in response.", _response_code)
		return
	var msg: Dictionary = msg_var

	var content_val: Variant = msg.get("content", "")
	if typeof(content_val) == TYPE_STRING:
		_accum_content = content_val
	var reasoning_val: Variant = msg.get("reasoning_content", msg.get("reasoning", ""))
	if typeof(reasoning_val) == TYPE_STRING:
		_accum_reasoning = reasoning_val
	var tc_val: Variant = msg.get("tool_calls", [])
	if typeof(tc_val) == TYPE_ARRAY:
		var idx := 0
		for raw_tc in (tc_val as Array):
			if typeof(raw_tc) == TYPE_DICTIONARY:
				var tc_d: Dictionary = (raw_tc as Dictionary).duplicate(true)
				if not tc_d.has("id") or str(tc_d.get("id", "")).is_empty():
					tc_d["id"] = "call_%d_%d" % [Time.get_ticks_msec(), idx]
				_tool_calls_by_index[idx] = tc_d
				idx += 1

	if not _accum_content.is_empty() or not _accum_reasoning.is_empty():
		stream_delta.emit(_accum_content, _accum_reasoning)

	_done_emitted = true
	_emit_chat_complete()


func _emit_chat_complete() -> void:
	var ordered_keys: Array = _tool_calls_by_index.keys()
	ordered_keys.sort()
	var tool_calls: Array = []
	for i in range(ordered_keys.size()):
		var tc: Dictionary = _tool_calls_by_index[ordered_keys[i]]
		var base_id := str(tc.get("id", "")).strip_edges()
		if base_id.is_empty():
			base_id = "call_%d_%d" % [Time.get_ticks_msec(), i]
		var fn_d: Dictionary = tc.get("function", {})
		var raw_name := str(fn_d.get("name", ""))
		if raw_name.strip_edges().is_empty():
			continue
		var raw_args := str(fn_d.get("arguments", "{}"))
		var cleaned := _sanitize_tool_call(base_id, raw_name, raw_args)
		for c_tc in cleaned:
			tool_calls.append(c_tc)

	var clean_content := _strip_leaked_dsml(_accum_content)
	var result := {
		"role": "assistant",
		"content": clean_content,
		"reasoning": _accum_reasoning,
		"tool_calls": tool_calls,
	}
	var usage_copy := _usage.duplicate(true)
	_cleanup()
	chat_completed.emit(result, usage_copy)


static func _sanitize_tool_call(base_id: String, raw_name: String, raw_args: String) -> Array:
	var trimmed := raw_name.strip_edges()
	# Normal clean tool name (fast path)
	if _is_clean_tool_name(trimmed):
		return [{
			"id": base_id,
			"type": "function",
			"function": {"name": trimmed, "arguments": raw_args},
		}]

	# Some OpenAI-compatible proxies (e.g. Qwen/DeepSeek via NanoGPT) leak DSML/XML
	# tags directly into function.name, such as:
	#   get_project_info"/>\n< | DSML | invoke name="get_scene_tree"/>\n</ | DSML | tool_calls>
	var out: Array = []
	var seen_names: Dictionary = {}

	# Extract the leading identifier before quotes, tags, slashes, or whitespace.
	var first_name := ""
	for i in range(trimmed.length()):
		var ch := trimmed[i]
		if (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") or ch == "_":
			first_name += ch
		else:
			break
	if not first_name.is_empty():
		seen_names[first_name] = true
		var safe_args := raw_args.strip_edges()
		if safe_args.is_empty() or not safe_args.begins_with("{"):
			safe_args = "{}"
		out.append({
			"id": base_id,
			"type": "function",
			"function": {"name": first_name, "arguments": safe_args},
		})

	# Recover any additional `invoke name="..."` calls appended in the corrupted name.
	var re := RegEx.new()
	if re.compile("invoke\\s+name\\s*=\\s*[\"']([A-Za-z0-9_]+)[\"']") == OK:
		var matches := re.search_all(trimmed)
		var extra_idx := 1
		for m in matches:
			var extra_name := m.get_string(1).strip_edges()
			if extra_name.is_empty() or seen_names.has(extra_name):
				continue
			seen_names[extra_name] = true
			out.append({
				"id": "%s_%d" % [base_id, extra_idx],
				"type": "function",
				"function": {"name": extra_name, "arguments": "{}"},
			})
			extra_idx += 1

	if out.is_empty():
		# Fall back to single-line trimmed name so the error card stays readable.
		out.append({
			"id": base_id,
			"type": "function",
			"function": {"name": trimmed.split("\n")[0].left(64), "arguments": raw_args},
		})
	return out


static func _is_clean_tool_name(name: String) -> bool:
	if name.is_empty():
		return false
	for i in range(name.length()):
		var ch := name[i]
		var ok := (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") or ch == "_" or ch == "-"
		if not ok:
			return false
	return true


static func _strip_leaked_dsml(text: String) -> String:
	if text.is_empty() or (not text.contains("DSML") and not text.contains("<tool_call>")):
		return text
	var re := RegEx.new()
	var cleaned := text
	if re.compile("(?s)<\\s*\\|\\s*DSML\\s*\\|[^>]*>.*?</\\s*\\|\\s*DSML\\s*\\|\\s*tool_calls\\s*>") == OK:
		cleaned = re.sub(cleaned, "", true)
	if re.compile("(?s)</?\\s*\\|\\s*DSML\\s*\\|[^>]*>") == OK:
		cleaned = re.sub(cleaned, "", true)
	return cleaned.strip_edges()


func _extract_error_message(dict: Dictionary) -> String:
	var err_var: Variant = dict.get("error", null)
	if typeof(err_var) == TYPE_DICTIONARY:
		var ed: Dictionary = err_var
		var msg := str(ed.get("message", "")).strip_edges()
		if not msg.is_empty():
			return "HTTP %d: %s" % [_response_code, msg] if _response_code > 0 else msg
	if typeof(err_var) == TYPE_STRING and not (err_var as String).is_empty():
		return err_var
	var top_msg := str(dict.get("message", dict.get("detail", ""))).strip_edges()
	if not top_msg.is_empty():
		return top_msg
	return "API error (HTTP %d)" % _response_code


func _fail_and_cleanup(message: String, code: int) -> void:
	_cleanup()
	request_failed.emit(message, code)


func _cleanup() -> void:
	_active = false
	set_process(false)
	if _http != null:
		_http.close()
		_http = null
	_byte_buffer.clear()
	_raw_body_bytes.clear()


static func parse_endpoint_url(raw_base: String, endpoint_suffix: String) -> Dictionary:
	var url := raw_base.strip_edges()
	if url.is_empty():
		return {"ok": false, "error": "Base URL is empty. Open Settings to configure your provider."}

	var use_tls := true
	var rest := url
	if url.begins_with("https://"):
		use_tls = true
		rest = url.substr(8)
	elif url.begins_with("http://"):
		use_tls = false
		rest = url.substr(7)
	else:
		return {"ok": false, "error": "Base URL must start with https:// or http://"}

	var slash_idx := rest.find("/")
	var authority := rest if slash_idx == -1 else rest.substr(0, slash_idx)
	var path := "" if slash_idx == -1 else rest.substr(slash_idx)

	# Strip query string / fragment from base path.
	var q_idx := path.find("?")
	if q_idx != -1:
		path = path.substr(0, q_idx)
	while path.ends_with("/"):
		path = path.left(path.length() - 1)

	# Handle users pasting full .../chat/completions URL directly.
	if endpoint_suffix == "/models" and path.ends_with("/chat/completions"):
		path = path.trim_suffix("/chat/completions") + "/models"
	elif path.ends_with(endpoint_suffix):
		pass
	elif path.is_empty():
		path = "/v1" + endpoint_suffix
	else:
		path = path + endpoint_suffix

	var host := authority
	var port := 443 if use_tls else 80
	var colon_idx := authority.rfind(":")
	if colon_idx != -1 and not authority.ends_with("]"):
		var port_str := authority.substr(colon_idx + 1)
		if port_str.is_valid_int():
			host = authority.substr(0, colon_idx)
			port = port_str.to_int()

	if host.is_empty():
		return {"ok": false, "error": "Base URL has no hostname."}

	return {
		"ok": true,
		"tls": use_tls,
		"host": host,
		"port": port,
		"path": path,
	}
