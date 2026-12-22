@tool
class_name MCPOpenAIClient
extends Node
## Pure GDScript OpenAI-compatible HTTP/HTTPS client running on a background Thread
## so DNS resolution, TLS handshakes, and large payloads never freeze the Godot 4.8
## Android editor UI. Supports SSE token streaming, reasoning_content, streaming
## tool_calls assembly, automatic JSON fallback, transient-drop retry, and GET /models.

signal stream_delta(content_chunk: String, reasoning_chunk: String)
signal stream_status(text: String)
signal chat_completed(message: Dictionary, usage: Dictionary)
signal models_loaded(models: Array[String])
signal request_failed(error_message: String, status_code: int)

const CONNECT_TIMEOUT_MS := 45000
const IDLE_TIMEOUT_MS := 120000
const MAX_CONNECT_RETRIES := 1
const RETRY_DELAY_MS := 600
const POLL_SLEEP_MSEC := 8

enum Mode {
	NONE,
	CHAT,
	MODELS,
}

var _mutex := Mutex.new()
var _event_queue: Array[Dictionary] = []
var _active: bool = false
var _active_req_id: int = 0
var _cancel_flags: Dictionary = {}
var _threads: Array[Thread] = []


func _exit_tree() -> void:
	cancel()
	for t in _threads:
		if t != null and t.is_started():
			t.wait_to_finish()
	_threads.clear()


func is_busy() -> bool:
	return _active


func cancel() -> void:
	var was_active := _active
	_active = false
	_mutex.lock()
	if _active_req_id > 0:
		_cancel_flags[_active_req_id] = true
	_event_queue.clear()
	_mutex.unlock()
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
	thinking_level: String = "default",
	reasoning_param_mode: String = "auto",
) -> void:
	if _active:
		cancel()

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

	var applied_reasoning := _apply_thinking_level(payload, str(url_info.get("host", "")), thinking_level, reasoning_param_mode)

	_launch_worker(Mode.CHAT, url_info, api_key, HTTPClient.METHOD_POST, payload, use_stream, applied_reasoning)


static func _apply_thinking_level(payload: Dictionary, host: String, thinking_level: String, mode: String) -> bool:
	var lvl := thinking_level.strip_edges().to_lower()
	if lvl.is_empty() or lvl == "default" or lvl == "auto":
		return false
	var effort := lvl
	match lvl:
		"off", "none":
			effort = "none"
		"minimal", "low", "medium", "high", "xhigh", "max":
			effort = lvl
		_:
			return false

	var fmt := mode.strip_edges().to_lower()
	if fmt == "none":
		return false
	if fmt.is_empty() or fmt == "auto":
		var h := host.to_lower()
		if h.contains("openrouter.ai"):
			fmt = "openrouter"
		else:
			fmt = "openai"

	if fmt == "openrouter":
		payload["reasoning"] = {"effort": effort}
	else:
		payload["reasoning_effort"] = effort
	return true


static func _is_unsupported_reasoning_error(error_text: String) -> bool:
	var low := error_text.to_lower()
	if not (low.contains("reasoning") or low.contains("thinking") or low.contains("effort")):
		return false
	return (
		low.contains("unknown")
		or low.contains("unsupported")
		or low.contains("invalid")
		or low.contains("not allowed")
		or low.contains("not supported")
		or low.contains("extra")
		or low.contains("unrecognized")
		or low.contains("additional")
	)


static func _is_missing_thought_signature_error(error_text: String) -> bool:
	var low := error_text.to_lower()
	return low.contains("thought_signature") or low.contains("thoughtsignature")


static func _inject_missing_thought_signatures(payload: Dictionary) -> int:
	var msgs_var: Variant = payload.get("messages", null)
	if typeof(msgs_var) != TYPE_ARRAY:
		return 0
	var fixed := 0
	var msgs: Array = msgs_var
	for i in range(msgs.size()):
		var mv: Variant = msgs[i]
		if typeof(mv) != TYPE_DICTIONARY:
			continue
		var m: Dictionary = mv
		if str(m.get("role", "")) != "assistant":
			continue
		var tcs_var: Variant = m.get("tool_calls", null)
		if typeof(tcs_var) != TYPE_ARRAY:
			continue
		var tcs: Array = tcs_var
		if tcs.is_empty():
			continue
		var turn_has_sig := false
		for tc_v in tcs:
			if typeof(tc_v) != TYPE_DICTIONARY:
				continue
			var tc_d: Dictionary = tc_v
			var ec_v: Variant = tc_d.get("extra_content", null)
			if typeof(ec_v) == TYPE_DICTIONARY:
				var g_v: Variant = (ec_v as Dictionary).get("google", null)
				if typeof(g_v) == TYPE_DICTIONARY and not str((g_v as Dictionary).get("thought_signature", "")).is_empty():
					turn_has_sig = true
					break
			if not str(tc_d.get("thought_signature", "")).is_empty():
				turn_has_sig = true
				break
		if not turn_has_sig and typeof(tcs[0]) == TYPE_DICTIONARY:
			var first_tc: Dictionary = (tcs[0] as Dictionary).duplicate(true)
			var ec: Dictionary = {}
			if typeof(first_tc.get("extra_content", null)) == TYPE_DICTIONARY:
				ec = (first_tc["extra_content"] as Dictionary).duplicate(true)
			var google_d: Dictionary = {}
			if typeof(ec.get("google", null)) == TYPE_DICTIONARY:
				google_d = (ec["google"] as Dictionary).duplicate(true)
			google_d["thought_signature"] = "skip_thought_signature_validator"
			ec["google"] = google_d
			first_tc["extra_content"] = ec
			tcs[0] = first_tc
			fixed += 1
	return fixed


static func _merge_dict_deep(dst: Dictionary, src: Dictionary) -> Dictionary:
	var out: Dictionary = dst.duplicate(true)
	for k in src.keys():
		var sv: Variant = src[k]
		if typeof(sv) == TYPE_DICTIONARY and out.has(k) and typeof(out[k]) == TYPE_DICTIONARY:
			out[k] = _merge_dict_deep(out[k] as Dictionary, sv as Dictionary)
		elif typeof(sv) == TYPE_DICTIONARY:
			out[k] = (sv as Dictionary).duplicate(true)
		elif typeof(sv) == TYPE_ARRAY:
			out[k] = (sv as Array).duplicate(true)
		elif typeof(sv) == TYPE_STRING and (sv as String).is_empty() and out.has(k) and typeof(out[k]) == TYPE_STRING and not (out[k] as String).is_empty():
			continue
		elif sv == null and out.has(k):
			continue
		else:
			out[k] = sv
	return out


func fetch_models(base_url: String, api_key: String) -> void:
	if _active:
		cancel()

	var url_info := parse_endpoint_url(base_url, "/models")
	if not bool(url_info.get("ok", false)):
		request_failed.emit(str(url_info.get("error", "Invalid base URL")), 0)
		return

	_launch_worker(Mode.MODELS, url_info, api_key, HTTPClient.METHOD_GET, {}, false, false)


func _launch_worker(
	mode: int,
	url_info: Dictionary,
	api_key: String,
	method: int,
	payload: Dictionary,
	accept_sse: bool,
	has_reasoning_param: bool = false,
) -> void:
	_reap_finished_threads()

	_active_req_id += 1
	var req_id := _active_req_id
	_active = true

	_mutex.lock()
	_cancel_flags[req_id] = false
	_mutex.unlock()

	var headers := PackedStringArray()
	# Godot 4 HTTPClient adds the Host header automatically; duplicating it breaks strict proxies/CDNs.
	headers.append("User-Agent: Godot-MCP-Android/0.6.5")
	headers.append("Accept: %s" % ("text/event-stream, application/json" if accept_sse else "application/json"))
	headers.append("Accept-Encoding: identity")
	headers.append("Connection: close")
	if not api_key.strip_edges().is_empty():
		headers.append("Authorization: Bearer %s" % api_key.strip_edges())
	if method == HTTPClient.METHOD_POST:
		headers.append("Content-Type: application/json; charset=utf-8")

	var job := {
		"req_id": req_id,
		"mode": mode,
		"host": str(url_info["host"]),
		"port": int(url_info["port"]),
		"path": str(url_info["path"]),
		"tls": bool(url_info["tls"]),
		"method": method,
		"headers": headers,
		"payload": payload.duplicate(true),
		"use_stream": accept_sse,
		"has_reasoning_param": has_reasoning_param,
	}

	var thread := Thread.new()
	var err := thread.start(_worker_entry.bind(job))
	if err != OK:
		_active = false
		request_failed.emit("Failed to start network thread (%s)" % error_string(err), 0)
		return
	_threads.append(thread)
	set_process(true)
	_push_event(req_id, {"type": "status", "text": "Connecting to %s..." % str(url_info["host"])})


func _reap_finished_threads() -> void:
	var kept: Array[Thread] = []
	for t in _threads:
		if t == null:
			continue
		if not t.is_started():
			continue
		if not t.is_alive():
			t.wait_to_finish()
		else:
			kept.append(t)
	_threads = kept


func _process(_delta: float) -> void:
	_reap_finished_threads()

	var drained: Array[Dictionary] = []
	_mutex.lock()
	if not _event_queue.is_empty():
		drained = _event_queue.duplicate()
		_event_queue.clear()
	_mutex.unlock()

	for ev in drained:
		var ev_req_id := int(ev.get("req_id", 0))
		if ev_req_id != _active_req_id:
			continue
		var ev_type := str(ev.get("type", ""))
		match ev_type:
			"status":
				stream_status.emit(str(ev.get("text", "")))
			"delta":
				stream_delta.emit(str(ev.get("content", "")), str(ev.get("reasoning", "")))
			"done":
				_active = false
				chat_completed.emit(ev.get("message", {}), ev.get("usage", {}))
			"models":
				_active = false
				var out_models: Array[String] = []
				for m in ev.get("models", []):
					out_models.append(str(m))
				models_loaded.emit(out_models)
			"error":
				_active = false
				request_failed.emit(str(ev.get("message", "Unknown network error")), int(ev.get("code", 0)))

	if not _active and _threads.is_empty():
		set_process(false)


func _is_cancelled(req_id: int) -> bool:
	_mutex.lock()
	var cancelled := bool(_cancel_flags.get(req_id, false))
	_mutex.unlock()
	return cancelled


func _push_event(req_id: int, ev: Dictionary) -> void:
	if _is_cancelled(req_id):
		return
	ev["req_id"] = req_id
	_mutex.lock()
	_event_queue.append(ev)
	_mutex.unlock()


func _clear_cancel_flag(req_id: int) -> void:
	_mutex.lock()
	_cancel_flags.erase(req_id)
	_mutex.unlock()


func _status_name(status: int) -> String:
	match status:
		HTTPClient.STATUS_DISCONNECTED: return "DISCONNECTED"
		HTTPClient.STATUS_RESOLVING: return "RESOLVING"
		HTTPClient.STATUS_CANT_RESOLVE: return "CANT_RESOLVE"
		HTTPClient.STATUS_CONNECTING: return "CONNECTING"
		HTTPClient.STATUS_CANT_CONNECT: return "CANT_CONNECT"
		HTTPClient.STATUS_CONNECTED: return "CONNECTED"
		HTTPClient.STATUS_REQUESTING: return "REQUESTING"
		HTTPClient.STATUS_BODY: return "BODY"
		HTTPClient.STATUS_CONNECTION_ERROR: return "CONNECTION_ERROR"
		HTTPClient.STATUS_TLS_HANDSHAKE_ERROR: return "TLS_HANDSHAKE_ERROR"
		_: return "STATUS_%d" % status


# --- Background Thread Execution (zero SceneTree access) ---

func _worker_entry(job: Dictionary) -> void:
	var req_id := int(job["req_id"])
	var mode := int(job["mode"])
	var host := str(job["host"])
	var port := int(job["port"])
	var path := str(job["path"])
	var use_tls := bool(job["tls"])
	var method := int(job["method"])
	var headers: PackedStringArray = job["headers"]
	var use_stream := bool(job["use_stream"])
	var payload: Dictionary = job["payload"]
	var has_reasoning := bool(job.get("has_reasoning_param", false))
	var stripped_reasoning := false
	var injected_signatures := false

	var body_bytes := PackedByteArray()
	if method == HTTPClient.METHOD_POST:
		body_bytes = JSON.stringify(payload).to_utf8_buffer()
	var body_kb := float(body_bytes.size()) / 1024.0

	var last_error := ""
	var last_code := 0
	var connect_retries := 0
	for _attempt in range(MAX_CONNECT_RETRIES + 3):
		if _is_cancelled(req_id):
			_clear_cancel_flag(req_id)
			return

		var outcome := _execute_single_attempt(
			req_id, mode, host, port, path, use_tls, method, headers, body_bytes, body_kb, use_stream
		)
		if bool(outcome.get("ok", false)) or bool(outcome.get("cancelled", false)):
			_clear_cancel_flag(req_id)
			return
		last_error = str(outcome.get("error", "Connection error"))
		last_code = int(outcome.get("code", 0))
		# If a provider rejects reasoning/thinking fields (e.g. non-reasoning model), retry once without them.
		if has_reasoning and not stripped_reasoning and (last_code == 400 or last_code == 422) and _is_unsupported_reasoning_error(last_error):
			stripped_reasoning = true
			has_reasoning = false
			payload.erase("reasoning_effort")
			payload.erase("reasoning")
			body_bytes = JSON.stringify(payload).to_utf8_buffer()
			body_kb = float(body_bytes.size()) / 1024.0
			_push_event(req_id, {"type": "status", "text": "Model rejected thinking level — retrying without it..."})
			continue
		# If Gemini rejects an older/migrated tool_call turn missing thought_signature, retry once
		# with Google's official sentinel (new turns always preserve real signatures verbatim).
		if not injected_signatures and last_code == 400 and _is_missing_thought_signature_error(last_error):
			var patched := _inject_missing_thought_signatures(payload)
			if patched > 0:
				injected_signatures = true
				body_bytes = JSON.stringify(payload).to_utf8_buffer()
				body_kb = float(body_bytes.size()) / 1024.0
				_push_event(req_id, {"type": "status", "text": "Older tool turn missing thought_signature — retrying with Gemini compatibility..."})
				continue
		if not bool(outcome.get("retryable", false)) or connect_retries >= MAX_CONNECT_RETRIES:
			break
		connect_retries += 1
		_push_event(req_id, {"type": "status", "text": "Connection dropped — retrying %s..." % host})
		var wait_until := Time.get_ticks_msec() + RETRY_DELAY_MS
		while Time.get_ticks_msec() < wait_until:
			if _is_cancelled(req_id):
				_clear_cancel_flag(req_id)
				return
			OS.delay_msec(25)

	if not _is_cancelled(req_id):
		_push_event(req_id, {"type": "error", "message": last_error, "code": last_code})
	_clear_cancel_flag(req_id)


func _execute_single_attempt(
	req_id: int,
	mode: int,
	host: String,
	port: int,
	path: String,
	use_tls: bool,
	method: int,
	headers: PackedStringArray,
	body_bytes: PackedByteArray,
	body_kb: float,
	use_stream: bool,
) -> Dictionary:
	var http := HTTPClient.new()
	var tls_opts: TLSOptions = TLSOptions.client() if use_tls else null
	var err := http.connect_to_host(host, port, tls_opts)
	if err != OK:
		return {
			"ok": false,
			"retryable": true,
			"code": 0,
			"error": "Failed to connect to %s:%d (%s)" % [host, port, error_string(err)],
		}

	var start_ms := Time.get_ticks_msec()
	var last_activity_ms := start_ms
	var request_sent := false
	var headers_checked := false
	var is_sse_response := false
	var response_code := 0
	var phase := "connecting"
	var byte_buffer := PackedByteArray()
	var raw_body_bytes := PackedByteArray()
	var state := {
		"accum_content": "",
		"accum_reasoning": "",
		"tool_calls_by_index": {},
		"usage": {},
		"done_emitted": false,
		"failed_msg": "",
	}

	while true:
		if _is_cancelled(req_id):
			http.close()
			return {"ok": false, "cancelled": true}

		var now := Time.get_ticks_msec()
		if not headers_checked and now - start_ms > CONNECT_TIMEOUT_MS:
			http.close()
			return {
				"ok": false,
				"retryable": false,
				"code": response_code,
				"error": "Timed out %s to %s:%d (%.0f KB)" % [phase, host, port, body_kb],
			}
		if now - last_activity_ms > IDLE_TIMEOUT_MS:
			http.close()
			return {
				"ok": false,
				"retryable": false,
				"code": response_code,
				"error": "Timed out waiting for response from %s:%d during %s" % [host, port, phase],
			}

		var poll_err := http.poll()
		var status := http.get_status()
		if poll_err != OK:
			# Servers with Connection: close can close cleanly right at EOF during STATUS_BODY.
			if headers_checked and (raw_body_bytes.size() > 0 or byte_buffer.size() > 0 or not str(state["accum_content"]).is_empty() or not (state["tool_calls_by_index"] as Dictionary).is_empty()):
				break
			http.close()
			var size_hint := (", %.0f KB" % body_kb) if body_kb >= 1.0 else ""
			return {
				"ok": false,
				"retryable": (not headers_checked and not bool(state["done_emitted"])),
				"code": response_code,
				"error": "Connection error talking to %s:%d while %s (%s%s, status=%s)" % [
					host, port, phase, error_string(poll_err), size_hint, _status_name(status)
				],
			}

		match status:
			HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING:
				phase = "connecting/TLS"
				OS.delay_msec(POLL_SLEEP_MSEC)
			HTTPClient.STATUS_CONNECTED:
				if not request_sent:
					phase = "sending request"
					var req_err: Error = http.request_raw(method, path, headers, body_bytes)
					if req_err != OK:
						http.close()
						return {
							"ok": false,
							"retryable": true,
							"code": 0,
							"error": "Failed to send request to %s:%d (%s, %.0f KB)" % [host, port, error_string(req_err), body_kb],
						}
					request_sent = true
					last_activity_ms = Time.get_ticks_msec()
					_push_event(req_id, {"type": "status", "text": "Waiting for model..." if mode == Mode.CHAT else "Loading models..."})
				else:
					break
			HTTPClient.STATUS_REQUESTING:
				phase = "waiting for headers"
				OS.delay_msec(POLL_SLEEP_MSEC)
			HTTPClient.STATUS_BODY:
				if not headers_checked:
					headers_checked = true
					response_code = http.get_response_code()
					var hdrs := http.get_response_headers_as_dictionary()
					var content_type := ""
					for k in hdrs.keys():
						if str(k).to_lower() == "content-type":
							content_type = str(hdrs[k]).to_lower()
							break
					is_sse_response = use_stream and response_code >= 200 and response_code < 300 and content_type.contains("text/event-stream")
					last_activity_ms = Time.get_ticks_msec()
					if mode == Mode.CHAT and response_code >= 200 and response_code < 300:
						_push_event(req_id, {"type": "status", "text": "Streaming..." if is_sse_response else "Receiving response..."})
				phase = "reading body"
				var chunk := http.read_response_body_chunk()
				if chunk.is_empty():
					OS.delay_msec(POLL_SLEEP_MSEC)
				else:
					last_activity_ms = Time.get_ticks_msec()
					if is_sse_response:
						byte_buffer.append_array(chunk)
						byte_buffer = _process_sse_buffer(req_id, byte_buffer, false, response_code, state)
						if not str(state["failed_msg"]).is_empty():
							http.close()
							return {"ok": false, "retryable": false, "code": response_code, "error": str(state["failed_msg"])}
						if bool(state["done_emitted"]):
							http.close()
							return {"ok": true}
					else:
						raw_body_bytes.append_array(chunk)
			HTTPClient.STATUS_DISCONNECTED:
				if headers_checked or raw_body_bytes.size() > 0 or byte_buffer.size() > 0:
					break
				http.close()
				return {
					"ok": false,
					"retryable": true,
					"code": response_code,
					"error": "Connection closed by %s:%d before responding (while %s)." % [host, port, phase],
				}
			HTTPClient.STATUS_CANT_RESOLVE:
				http.close()
				return {"ok": false, "retryable": false, "code": 0, "error": "Cannot resolve host: %s (check internet / base URL)" % host}
			HTTPClient.STATUS_CANT_CONNECT:
				http.close()
				return {"ok": false, "retryable": true, "code": 0, "error": "Cannot connect to %s:%d" % [host, port]}
			HTTPClient.STATUS_CONNECTION_ERROR:
				if headers_checked and (raw_body_bytes.size() > 0 or byte_buffer.size() > 0 or not str(state["accum_content"]).is_empty()):
					break
				http.close()
				return {
					"ok": false,
					"retryable": not headers_checked,
					"code": response_code,
					"error": "Network/TLS error talking to %s:%d while %s (%.0f KB)" % [host, port, phase, body_kb],
				}
			HTTPClient.STATUS_TLS_HANDSHAKE_ERROR:
				http.close()
				return {"ok": false, "retryable": true, "code": 0, "error": "TLS handshake failed for %s:%d" % [host, port]}
			_:
				OS.delay_msec(POLL_SLEEP_MSEC)

	if not headers_checked:
		response_code = http.get_response_code()
	http.close()

	if is_sse_response:
		_process_sse_buffer(req_id, byte_buffer, true, response_code, state)
		if not str(state["failed_msg"]).is_empty():
			return {"ok": false, "retryable": false, "code": response_code, "error": str(state["failed_msg"])}
		if not bool(state["done_emitted"]):
			state["done_emitted"] = true
			_push_chat_complete(req_id, state)
		return {"ok": true}

	var body_text := raw_body_bytes.get_string_from_utf8()
	if response_code < 200 or response_code >= 300:
		var err_msg := "HTTP %d" % response_code
		var err_json: Variant = JSON.parse_string(body_text)
		if typeof(err_json) == TYPE_DICTIONARY:
			err_msg = _extract_error_message(err_json as Dictionary, response_code)
		elif typeof(err_json) == TYPE_ARRAY and not (err_json as Array).is_empty() and typeof((err_json as Array)[0]) == TYPE_DICTIONARY:
			# Gemini OpenAI-compat API wraps HTTP 4xx/5xx errors in a JSON array: [{"error": {...}}]
			err_msg = _extract_error_message((err_json as Array)[0] as Dictionary, response_code)
		elif not body_text.strip_edges().is_empty():
			err_msg += ": " + body_text.strip_edges().left(300)
		return {"ok": false, "retryable": false, "code": response_code, "error": err_msg}

	# Some providers ignore Content-Type and still send SSE lines.
	if mode == Mode.CHAT and body_text.lstrip(" \t\r\n").begins_with("data:"):
		_process_sse_buffer(req_id, raw_body_bytes, true, response_code, state)
		if not str(state["failed_msg"]).is_empty():
			return {"ok": false, "retryable": false, "code": response_code, "error": str(state["failed_msg"])}
		if not bool(state["done_emitted"]):
			state["done_emitted"] = true
			_push_chat_complete(req_id, state)
		return {"ok": true}

	var parsed: Variant = JSON.parse_string(body_text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {
			"ok": false,
			"retryable": false,
			"code": response_code,
			"error": "Invalid JSON response: %s" % body_text.strip_edges().left(240),
		}
	var data: Dictionary = parsed

	if mode == Mode.MODELS:
		var models: Array = []
		var arr_var: Variant = data.get("data", [])
		if typeof(arr_var) == TYPE_ARRAY:
			for item in (arr_var as Array):
				if typeof(item) == TYPE_DICTIONARY:
					var mid := str((item as Dictionary).get("id", "")).strip_edges()
					if not mid.is_empty():
						models.append(mid)
		models.sort()
		_push_event(req_id, {"type": "models", "models": models})
		return {"ok": true}

	if data.has("error"):
		return {"ok": false, "retryable": false, "code": response_code, "error": _extract_error_message(data, response_code)}

	if data.has("usage") and typeof(data["usage"]) == TYPE_DICTIONARY:
		state["usage"] = data["usage"]

	var choices: Variant = data.get("choices", [])
	if typeof(choices) != TYPE_ARRAY or (choices as Array).is_empty():
		return {"ok": false, "retryable": false, "code": response_code, "error": "Response contained no choices."}
	var c0: Variant = (choices as Array)[0]
	if typeof(c0) != TYPE_DICTIONARY:
		return {"ok": false, "retryable": false, "code": response_code, "error": "Malformed choice object in response."}
	var msg_var: Variant = (c0 as Dictionary).get("message", {})
	if typeof(msg_var) != TYPE_DICTIONARY:
		return {"ok": false, "retryable": false, "code": response_code, "error": "Malformed message object in response."}
	var msg: Dictionary = msg_var

	var content_val: Variant = msg.get("content", "")
	if typeof(content_val) == TYPE_STRING:
		state["accum_content"] = content_val
	var reasoning_val: Variant = msg.get("reasoning_content", msg.get("reasoning", ""))
	if typeof(reasoning_val) == TYPE_STRING:
		state["accum_reasoning"] = reasoning_val
	var tc_val: Variant = msg.get("tool_calls", [])
	if typeof(tc_val) == TYPE_ARRAY:
		var tc_map: Dictionary = state["tool_calls_by_index"]
		var idx := 0
		for raw_tc in (tc_val as Array):
			if typeof(raw_tc) == TYPE_DICTIONARY:
				var tc_d: Dictionary = (raw_tc as Dictionary).duplicate(true)
				if not tc_d.has("id") or str(tc_d.get("id", "")).is_empty():
					tc_d["id"] = "call_%d_%d" % [Time.get_ticks_msec(), idx]
				tc_map[idx] = tc_d
				idx += 1
		state["tool_calls_by_index"] = tc_map

	var c_out := str(state["accum_content"])
	var r_out := str(state["accum_reasoning"])
	if not c_out.is_empty() or not r_out.is_empty():
		_push_event(req_id, {"type": "delta", "content": c_out, "reasoning": r_out})

	state["done_emitted"] = true
	_push_chat_complete(req_id, state)
	return {"ok": true}


func _process_sse_buffer(
	req_id: int,
	byte_buffer: PackedByteArray,
	flush_tail: bool,
	response_code: int,
	state: Dictionary,
) -> PackedByteArray:
	var buf := byte_buffer
	while true:
		var nl := buf.find(10) # '\n'
		if nl == -1:
			break
		var end_idx := nl
		if end_idx > 0 and buf[end_idx - 1] == 13: # '\r'
			end_idx -= 1
		var line_bytes := buf.slice(0, end_idx)
		buf = buf.slice(nl + 1)
		_handle_sse_line(req_id, line_bytes.get_string_from_utf8(), response_code, state)
		if bool(state["done_emitted"]) or not str(state["failed_msg"]).is_empty():
			return buf

	if flush_tail and not buf.is_empty():
		var tail := buf.get_string_from_utf8().strip_edges()
		buf = PackedByteArray()
		if not tail.is_empty():
			_handle_sse_line(req_id, tail, response_code, state)
	return buf


func _handle_sse_line(req_id: int, raw_line: String, response_code: int, state: Dictionary) -> void:
	var line := raw_line.strip_edges()
	if line.is_empty() or line.begins_with(":"):
		return
	if not line.begins_with("data:"):
		return
	var data_str := line.substr(5).strip_edges()
	if data_str == "[DONE]":
		state["done_emitted"] = true
		_push_chat_complete(req_id, state)
		return
	if data_str.is_empty():
		return

	var parsed: Variant = JSON.parse_string(data_str)
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var dict: Dictionary = parsed

	if dict.has("error"):
		state["failed_msg"] = _extract_error_message(dict, response_code)
		return

	if dict.has("usage") and typeof(dict["usage"]) == TYPE_DICTIONARY:
		state["usage"] = dict["usage"]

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
		state["accum_content"] = str(state["accum_content"]) + content_chunk

	var reasoning_chunk := ""
	var r_var: Variant = delta.get("reasoning_content", delta.get("reasoning", null))
	if typeof(r_var) == TYPE_STRING:
		reasoning_chunk = r_var
	elif typeof(delta.get("reasoning_details", null)) == TYPE_ARRAY:
		var r_parts: Array[String] = []
		for rd in (delta["reasoning_details"] as Array):
			if typeof(rd) == TYPE_DICTIONARY:
				var rt := str((rd as Dictionary).get("text", ""))
				if not rt.is_empty():
					r_parts.append(rt)
		reasoning_chunk = "".join(r_parts)
	if not reasoning_chunk.is_empty():
		state["accum_reasoning"] = str(state["accum_reasoning"]) + reasoning_chunk

	if not content_chunk.is_empty() or not reasoning_chunk.is_empty():
		_push_event(req_id, {"type": "delta", "content": content_chunk, "reasoning": reasoning_chunk})

	var tc_var: Variant = delta.get("tool_calls", null)
	if typeof(tc_var) == TYPE_ARRAY:
		_merge_tool_call_deltas(state["tool_calls_by_index"], tc_var as Array)


static func _merge_tool_call_deltas(tc_map: Dictionary, tc_array: Array) -> void:
	for raw_tc in tc_array:
		if typeof(raw_tc) != TYPE_DICTIONARY:
			continue
		var tc: Dictionary = raw_tc
		var idx := int(tc.get("index", tc_map.size()))
		var entry: Dictionary = tc_map.get(idx, {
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
		# Preserve provider-specific extension metadata verbatim (critical for Gemini
		# extra_content.google.thought_signature on multi-turn tool/function calls).
		var extra_var: Variant = tc.get("extra_content", null)
		if typeof(extra_var) == TYPE_DICTIONARY:
			var existing_extra: Dictionary = entry["extra_content"] if typeof(entry.get("extra_content", null)) == TYPE_DICTIONARY else {}
			entry["extra_content"] = _merge_dict_deep(existing_extra, extra_var as Dictionary)
		var sig_var: Variant = tc.get("thought_signature", null)
		if typeof(sig_var) == TYPE_STRING and not (sig_var as String).is_empty():
			entry["thought_signature"] = sig_var
		tc_map[idx] = entry


func _push_chat_complete(req_id: int, state: Dictionary) -> void:
	var tc_map: Dictionary = state["tool_calls_by_index"]
	var ordered_keys: Array = tc_map.keys()
	ordered_keys.sort()
	var tool_calls: Array = []
	for i in range(ordered_keys.size()):
		var tc: Dictionary = tc_map[ordered_keys[i]]
		var base_id := str(tc.get("id", "")).strip_edges()
		if base_id.is_empty():
			base_id = "call_%d_%d" % [Time.get_ticks_msec(), i]
		var fn_d: Dictionary = tc.get("function", {})
		var raw_name := str(fn_d.get("name", ""))
		if raw_name.strip_edges().is_empty():
			continue
		var raw_args := str(fn_d.get("arguments", "{}"))
		var extra_content: Dictionary = {}
		if typeof(tc.get("extra_content", null)) == TYPE_DICTIONARY:
			extra_content = (tc["extra_content"] as Dictionary).duplicate(true)
		var thought_sig := str(tc.get("thought_signature", ""))
		var cleaned := _sanitize_tool_call(base_id, raw_name, raw_args, extra_content, thought_sig)
		for c_tc in cleaned:
			tool_calls.append(c_tc)

	var clean_content := _strip_leaked_dsml(str(state["accum_content"]))
	var result := {
		"role": "assistant",
		"content": clean_content,
		"reasoning": str(state["accum_reasoning"]),
		"tool_calls": tool_calls,
	}
	var usage_copy: Dictionary = (state["usage"] as Dictionary).duplicate(true)
	_push_event(req_id, {"type": "done", "message": result, "usage": usage_copy})


static func _sanitize_tool_call(
	base_id: String,
	raw_name: String,
	raw_args: String,
	extra_content: Dictionary = {},
	thought_sig: String = "",
) -> Array:
	var trimmed := raw_name.strip_edges()
	# Normal clean tool name (fast path)
	if _is_clean_tool_name(trimmed):
		var clean_tc: Dictionary = {
			"id": base_id,
			"type": "function",
			"function": {"name": trimmed, "arguments": raw_args},
		}
		if not extra_content.is_empty():
			clean_tc["extra_content"] = extra_content.duplicate(true)
		if not thought_sig.is_empty():
			clean_tc["thought_signature"] = thought_sig
		return [clean_tc]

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
		var first_tc: Dictionary = {
			"id": base_id,
			"type": "function",
			"function": {"name": first_name, "arguments": safe_args},
		}
		if not extra_content.is_empty():
			first_tc["extra_content"] = extra_content.duplicate(true)
		if not thought_sig.is_empty():
			first_tc["thought_signature"] = thought_sig
		out.append(first_tc)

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


func _extract_error_message(dict: Dictionary, response_code: int) -> String:
	var err_var: Variant = dict.get("error", null)
	if typeof(err_var) == TYPE_DICTIONARY:
		var ed: Dictionary = err_var
		var msg := str(ed.get("message", "")).strip_edges()
		if not msg.is_empty():
			return "HTTP %d: %s" % [response_code, msg] if response_code > 0 else msg
	if typeof(err_var) == TYPE_STRING and not (err_var as String).is_empty():
		return err_var
	var top_msg := str(dict.get("message", dict.get("detail", ""))).strip_edges()
	if not top_msg.is_empty():
		return top_msg
	return "API error (HTTP %d)" % response_code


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
