@tool
extends RefCounted
## Pure-GDScript Exa API web search & page fetch tools (category: "web").
## Uses the user's own Exa API key stored locally in user://godot_mcp_ai/settings.json
## so external MCP clients and the built-in AI Chat can access the web when needed.

const MCPGenericToolRef := preload("../../protocol/mcp_generic_tool.gd")
const MCPAIStoreRef := preload("../../ai/mcp_ai_store.gd")

const EXA_HOST := "api.exa.ai"
const EXA_PORT := 443
const CONNECT_TIMEOUT_MS := 15000
const IDLE_TIMEOUT_MS := 25000
const MAX_BODY_BYTES := 2 * 1024 * 1024
const POLL_SLEEP_MSEC := 10


static func create_tools(editor_interface: EditorInterface) -> Array[MCPTool]:
	var handler := _WebToolHandler.new()
	var tools: Array[MCPTool] = [
		MCPGenericToolRef.new(
			editor_interface,
			"web_search",
			"Search the live web using the Exa API (requires user's Exa API key in AI Chat Settings). Returns titles, URLs, highlights, and optional text.",
			{
				"type": "object",
				"properties": {
					"query": {"type": "string", "description": "Natural language web search query."},
					"num_results": {"type": "integer", "description": "Number of results (1-10, default 5)."},
					"search_type": {"type": "string", "description": "Exa search mode: auto, fast, or deep (default auto)."},
					"include_domains": {"type": "array", "items": {"type": "string"}, "description": "Optional allowlist of domains (e.g. ['docs.godotengine.org'])."},
					"exclude_domains": {"type": "array", "items": {"type": "string"}, "description": "Optional blocklist of domains."},
					"include_text": {"type": "boolean", "description": "Include truncated page text in addition to highlights (default false)."},
					"max_chars": {"type": "integer", "description": "Max characters per result highlight/text (default 1200)."},
				},
				"required": ["query"],
				"additionalProperties": false,
			},
			Callable(handler, "web_search"),
			"web",
		),
		MCPGenericToolRef.new(
			editor_interface,
			"web_fetch",
			"Fetch and extract clean readable text, highlights, or summaries from one or more URLs using the Exa API (requires user's Exa API key in AI Chat Settings).",
			{
				"type": "object",
				"properties": {
					"url": {"type": "string", "description": "Single URL to fetch."},
					"urls": {"type": "array", "items": {"type": "string"}, "description": "Array of URLs to fetch (up to 5)."},
					"max_chars": {"type": "integer", "description": "Max characters of extracted text per URL (default 6000)."},
					"summary": {"type": "boolean", "description": "Request an Exa summary per URL (default false)."},
					"highlights_query": {"type": "string", "description": "Optional query to pull targeted highlights from each page."},
				},
				"additionalProperties": false,
			},
			Callable(handler, "web_fetch"),
			"web",
		),
	]
	return tools


static func is_web_tool(tool_name: String) -> bool:
	return tool_name == "web_search" or tool_name == "web_fetch"


static func get_saved_api_key() -> String:
	var settings := MCPAIStoreRef.load_settings()
	return str(settings.get("exa_api_key", "")).strip_edges()


static func execute_tool_with_key(tool_name: String, arguments: Dictionary, api_key: String) -> Dictionary:
	var clean_key := api_key.strip_edges()
	if clean_key.is_empty():
		return {
			"ok": false,
			"error": "Exa API key is not set. Open AI Chat → Settings → Exa Web API Key and save your own key from dashboard.exa.ai.",
		}
	if tool_name == "web_search":
		return _run_exa_search(arguments, clean_key)
	if tool_name == "web_fetch":
		return _run_exa_fetch(arguments, clean_key)
	return {"ok": false, "error": "Unknown web tool: %s" % tool_name}


static func test_api_key(api_key: String) -> Dictionary:
	var clean_key := api_key.strip_edges()
	if clean_key.is_empty():
		return {"ok": false, "error": "Enter an Exa API key first."}
	var res := _run_exa_search({"query": "Godot Engine", "num_results": 1, "max_chars": 200}, clean_key)
	if bool(res.get("ok", false)):
		return {"ok": true, "message": "Exa API key OK! (%d result returned)" % int(res.get("result_count", 0))}
	return res


static func _run_exa_search(arguments: Dictionary, api_key: String) -> Dictionary:
	var query := str(arguments.get("query", "")).strip_edges()
	if query.is_empty():
		return {"ok": false, "error": "Missing required argument: query"}

	var num_results := clampi(int(arguments.get("num_results", 5)), 1, 10)
	var search_type := str(arguments.get("search_type", "auto")).strip_edges().to_lower()
	if not (search_type in ["auto", "fast", "deep"]):
		search_type = "auto"
	var include_text := bool(arguments.get("include_text", false))
	var max_chars := clampi(int(arguments.get("max_chars", 1200)), 200, 8000)

	var contents: Dictionary = {
		"highlights": {"maxCharacters": max_chars},
	}
	if include_text:
		contents["text"] = {"maxCharacters": max_chars}

	var body: Dictionary = {
		"query": query,
		"type": search_type,
		"numResults": num_results,
		"contents": contents,
	}

	var inc_domains := _to_string_array(arguments.get("include_domains", null))
	if not inc_domains.is_empty():
		body["includeDomains"] = inc_domains
	var exc_domains := _to_string_array(arguments.get("exclude_domains", null))
	if not exc_domains.is_empty():
		body["excludeDomains"] = exc_domains

	var resp := _post_exa_json("/search", body, api_key)
	if not bool(resp.get("ok", false)):
		return resp

	var data: Dictionary = resp.get("data", {})
	var raw_results: Variant = data.get("results", [])
	var formatted: Array = []
	if typeof(raw_results) == TYPE_ARRAY:
		for item_v in (raw_results as Array):
			if typeof(item_v) != TYPE_DICTIONARY:
				continue
			var item: Dictionary = item_v
			var rec: Dictionary = {
				"title": str(item.get("title", "")),
				"url": str(item.get("url", "")),
			}
			var pub := str(item.get("publishedDate", ""))
			if not pub.is_empty():
				rec["published_date"] = pub
			var author := str(item.get("author", ""))
			if not author.is_empty():
				rec["author"] = author
			var hl_v: Variant = item.get("highlights", null)
			if typeof(hl_v) == TYPE_ARRAY and not (hl_v as Array).is_empty():
				rec["highlights"] = hl_v
			var txt := str(item.get("text", ""))
			if not txt.is_empty():
				rec["text"] = txt.left(max_chars)
			formatted.append(rec)

	return {
		"ok": true,
		"query": query,
		"result_count": formatted.size(),
		"results": formatted,
	}


static func _run_exa_fetch(arguments: Dictionary, api_key: String) -> Dictionary:
	var urls: Array[String] = []
	var single_url := str(arguments.get("url", "")).strip_edges()
	if not single_url.is_empty():
		urls.append(single_url)
	for u in _to_string_array(arguments.get("urls", null)):
		if not urls.has(u):
			urls.append(u)
	if urls.is_empty():
		return {"ok": false, "error": "Provide 'url' or 'urls' (array of http/https URLs)."}
	if urls.size() > 5:
		urls.resize(5)

	for u in urls:
		if not (u.begins_with("https://") or u.begins_with("http://")):
			return {"ok": false, "error": "Invalid URL (must start with http:// or https://): %s" % u}

	var max_chars := clampi(int(arguments.get("max_chars", 6000)), 300, 16000)
	var want_summary := bool(arguments.get("summary", false))
	var hl_query := str(arguments.get("highlights_query", "")).strip_edges()

	var body: Dictionary = {
		"urls": urls,
		"text": {"maxCharacters": max_chars},
	}
	if want_summary:
		body["summary"] = true
	if not hl_query.is_empty():
		body["highlights"] = {"query": hl_query, "maxCharacters": mini(max_chars, 2000)}

	var resp := _post_exa_json("/contents", body, api_key)
	if not bool(resp.get("ok", false)):
		return resp

	var data: Dictionary = resp.get("data", {})
	var raw_results: Variant = data.get("results", [])
	var formatted: Array = []
	if typeof(raw_results) == TYPE_ARRAY:
		for item_v in (raw_results as Array):
			if typeof(item_v) != TYPE_DICTIONARY:
				continue
			var item: Dictionary = item_v
			var rec: Dictionary = {
				"url": str(item.get("url", "")),
				"title": str(item.get("title", "")),
			}
			var pub := str(item.get("publishedDate", ""))
			if not pub.is_empty():
				rec["published_date"] = pub
			var author := str(item.get("author", ""))
			if not author.is_empty():
				rec["author"] = author
			var summary := str(item.get("summary", ""))
			if not summary.is_empty():
				rec["summary"] = summary
			var hl_v: Variant = item.get("highlights", null)
			if typeof(hl_v) == TYPE_ARRAY and not (hl_v as Array).is_empty():
				rec["highlights"] = hl_v
			var txt := str(item.get("text", ""))
			if not txt.is_empty():
				rec["text"] = txt.left(max_chars)
			formatted.append(rec)

	return {
		"ok": true,
		"result_count": formatted.size(),
		"results": formatted,
	}


static func _to_string_array(raw: Variant) -> Array[String]:
	var out: Array[String] = []
	if typeof(raw) != TYPE_ARRAY:
		return out
	for item in (raw as Array):
		var s := str(item).strip_edges()
		if not s.is_empty():
			out.append(s)
	return out


static func _post_exa_json(path: String, payload: Dictionary, api_key: String) -> Dictionary:
	var http := HTTPClient.new()
	var err := http.connect_to_host(EXA_HOST, EXA_PORT, TLSOptions.client())
	if err != OK:
		return {"ok": false, "error": "Failed to connect to %s (%s)" % [EXA_HOST, error_string(err)]}

	var headers := PackedStringArray([
		"Content-Type: application/json",
		"Accept: application/json",
		"Accept-Encoding: identity",
		"Connection: close",
		"User-Agent: Godot-MCP-Android/0.6.6",
		"x-api-key: %s" % api_key,
	])
	var req_bytes := JSON.stringify(payload).to_utf8_buffer()

	var start_ms := Time.get_ticks_msec()
	var last_activity_ms := start_ms
	var request_sent := false
	var headers_checked := false
	var response_code := 0
	var raw_bytes := PackedByteArray()

	while true:
		var now_ms := Time.get_ticks_msec()
		if not request_sent and (now_ms - start_ms) > CONNECT_TIMEOUT_MS:
			http.close()
			return {"ok": false, "error": "Timed out connecting to Exa API (%s)." % EXA_HOST}
		if (now_ms - last_activity_ms) > IDLE_TIMEOUT_MS:
			http.close()
			return {"ok": false, "error": "Exa API request timed out waiting for response."}

		var poll_err := http.poll()
		if poll_err != OK:
			if headers_checked and raw_bytes.size() > 0:
				break
			http.close()
			return {"ok": false, "error": "Exa HTTP poll error: %s" % error_string(poll_err)}

		var st := http.get_status()
		match st:
			HTTPClient.STATUS_CONNECTED:
				if not request_sent:
					var req_err := http.request_raw(HTTPClient.METHOD_POST, path, headers, req_bytes)
					if req_err != OK:
						http.close()
						return {"ok": false, "error": "Failed to send Exa request: %s" % error_string(req_err)}
					request_sent = true
					last_activity_ms = now_ms
				else:
					if headers_checked:
						break
					OS.delay_msec(POLL_SLEEP_MSEC)
			HTTPClient.STATUS_BODY:
				if not headers_checked:
					headers_checked = true
					response_code = http.get_response_code()
					last_activity_ms = now_ms
				var chunk := http.read_response_body_chunk()
				if chunk.size() > 0:
					last_activity_ms = now_ms
					var remaining := MAX_BODY_BYTES - raw_bytes.size()
					if remaining > 0:
						raw_bytes.append_array(chunk if chunk.size() <= remaining else chunk.slice(0, remaining))
					else:
						break
				else:
					OS.delay_msec(POLL_SLEEP_MSEC)
			HTTPClient.STATUS_DISCONNECTED:
				if headers_checked or raw_bytes.size() > 0:
					break
				http.close()
				return {"ok": false, "error": "Connection closed by %s before responding." % EXA_HOST}
			HTTPClient.STATUS_CANT_RESOLVE:
				http.close()
				return {"ok": false, "error": "Cannot resolve %s (check internet connection)." % EXA_HOST}
			HTTPClient.STATUS_CANT_CONNECT:
				http.close()
				return {"ok": false, "error": "Cannot connect to %s:%d." % [EXA_HOST, EXA_PORT]}
			HTTPClient.STATUS_CONNECTION_ERROR:
				if headers_checked and raw_bytes.size() > 0:
					break
				http.close()
				return {"ok": false, "error": "Network error talking to %s." % EXA_HOST}
			HTTPClient.STATUS_TLS_HANDSHAKE_ERROR:
				http.close()
				return {"ok": false, "error": "TLS handshake failed for %s." % EXA_HOST}
			_:
				OS.delay_msec(POLL_SLEEP_MSEC)

	if not headers_checked:
		response_code = http.get_response_code()
	http.close()

	var body_text := raw_bytes.get_string_from_utf8()
	if response_code < 200 or response_code >= 300:
		var msg := "Exa API returned HTTP %d" % response_code
		var parsed_err: Variant = JSON.parse_string(body_text)
		if typeof(parsed_err) == TYPE_DICTIONARY:
			var ed: Dictionary = parsed_err
			var detail := str(ed.get("error", ed.get("message", ""))).strip_edges()
			if not detail.is_empty():
				msg += ": " + detail.left(300)
		elif not body_text.strip_edges().is_empty():
			msg += ": " + body_text.strip_edges().left(240)
		if response_code == 401:
			msg += " (check your Exa API key in AI Chat Settings)"
		elif response_code == 402 or response_code == 429:
			msg += " (Exa quota or rate limit reached)"
		return {"ok": false, "error": msg}

	var parsed: Variant = JSON.parse_string(body_text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"ok": false, "error": "Exa API returned invalid JSON: %s" % body_text.strip_edges().left(200)}
	return {"ok": true, "data": parsed as Dictionary}


class _WebToolHandler:
	extends RefCounted

	func web_search(arguments: Dictionary) -> Dictionary:
		var api_key: String = str(MCPAIStoreRef.load_settings().get("exa_api_key", ""))
		return execute_tool_with_key("web_search", arguments, api_key)

	func web_fetch(arguments: Dictionary) -> Dictionary:
		var api_key: String = str(MCPAIStoreRef.load_settings().get("exa_api_key", ""))
		return execute_tool_with_key("web_fetch", arguments, api_key)
