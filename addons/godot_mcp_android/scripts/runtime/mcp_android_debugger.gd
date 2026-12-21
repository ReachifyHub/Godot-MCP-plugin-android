@tool
class_name MCPAndroidDebugger
extends EditorDebuggerPlugin
## Android-compatible EditorDebuggerPlugin for Godot MCP Android (adapted from
## HybridIndie godot-mcp mcp_debugger.gd). Captures the "godot_mcp" channel from
## a running game when mcp_runtime_probe.gd is registered as an autoload.

const CAPTURE_PREFIX := "godot_mcp"

var _session_id: int = -1
var _probe_ready: bool = false
var _breakpoints: Array[Dictionary] = []
var _scene_tree: Variant = null
var _input_acks: int = 0
var _property_samples: Variant = null
var _read_property: Variant = null
var _ui_elements: Variant = null
var _recorded_input: Variant = null
var _performance: Variant = null
var _game_frame: Variant = null
var _game_output: Variant = null
var _evaluation_result: Variant = null
var _velocity_at_point: Variant = null
var _space_query: Variant = null
var _pending_frame_request := ""
var _pending_scene_tree_request := ""
var _pending_perf_request := ""
var _pending_read_request := ""
var _pending_ui_request := ""
var _pending_eval_request := ""
var _pending_read_key := ""
var _pending_since_ms: Dictionary = {}
var _last_stack_frames: Array = []
var _last_frame_vars: Dictionary = {}
var _is_breaked := false
var _break_reason := ""
var _owned_connections: Array = []


func _has_capture(capture: String) -> bool:
	return capture == CAPTURE_PREFIX


func _capture(message: String, data: Array, session_id: int) -> bool:
	var payload: Variant = data[0] if not data.is_empty() else null
	match message:
		"godot_mcp:ready":
			_probe_ready = true
			_session_id = session_id
			return true
		"godot_mcp:pong":
			return true
		"godot_mcp:scene_tree":
			_scene_tree = payload
			return true
		"godot_mcp:input_ack":
			_input_acks += 1
			return true
		"godot_mcp:property_samples":
			_property_samples = payload
			return true
		"godot_mcp:read_property":
			_read_property = payload
			return true
		"godot_mcp:ui_elements":
			_ui_elements = payload
			return true
		"godot_mcp:recorded_input":
			_recorded_input = payload
			return true
		"godot_mcp:performance":
			_performance = payload
			return true
		"godot_mcp:game_frame":
			_game_frame = payload
			return true
		"godot_mcp:game_output":
			_game_output = payload
			return true
		"godot_mcp:evaluation":
			_evaluation_result = payload
			return true
		"godot_mcp:velocity_at_point":
			_velocity_at_point = payload
			return true
		"godot_mcp:physics_space_query":
			_space_query = payload
			return true
	return false


func _setup_session(session_id: int) -> void:
	_disconnect_owned()
	_session_id = session_id
	_probe_ready = false
	_is_breaked = false
	_break_reason = ""
	var session := get_session(session_id)
	if session == null:
		return
	var on_started := func() -> void:
		_session_id = session_id
		_is_breaked = false
		_game_output = null
	var on_stopped := func() -> void:
		_probe_ready = false
		_is_breaked = false
		_break_reason = ""
		_session_id = -1
	var on_breaked := func(can_debug: bool) -> void:
		_is_breaked = true
		_break_reason = "can_debug=%s" % str(can_debug)
	var on_continued := func() -> void:
		_is_breaked = false
		_break_reason = ""
	session.started.connect(on_started)
	session.stopped.connect(on_stopped)
	session.breaked.connect(on_breaked)
	session.continued.connect(on_continued)
	_owned_connections = [
		[session, "started", on_started],
		[session, "stopped", on_stopped],
		[session, "breaked", on_breaked],
		[session, "continued", on_continued],
	]


func _disconnect_owned() -> void:
	for entry in _owned_connections:
		var obj: Object = entry[0]
		var sig: String = entry[1]
		var cb: Callable = entry[2]
		if is_instance_valid(obj) and obj.is_connected(sig, cb):
			obj.disconnect(sig, cb)
	_owned_connections.clear()


func dispose() -> void:
	_disconnect_owned()
	_probe_ready = false
	_session_id = -1


func get_session_id() -> int:
	return _session_id


func is_connected_to_probe() -> bool:
	return _probe_ready and _session_id >= 0


func is_breaked() -> bool:
	var session := get_active_session()
	if session != null:
		return session.is_breaked()
	return _is_breaked


func get_active_session() -> EditorDebuggerSession:
	if _session_id < 0:
		return null
	return get_session(_session_id)


func send_to_probe(message: String, data: Array = []) -> bool:
	var session := get_active_session()
	if session == null or not _probe_ready:
		return false
	session.send_message(message, data)
	return true


func is_request_stale(kind: String, max_age_ms: int = 1500) -> bool:
	if not _pending_since_ms.has(kind):
		return true
	return (Time.get_ticks_msec() - int(_pending_since_ms[kind])) >= max_age_ms


func request_scene_tree(request_id: String) -> bool:
	_pending_scene_tree_request = request_id
	_pending_since_ms["scene_tree"] = Time.get_ticks_msec()
	_scene_tree = null
	return send_to_probe("godot_mcp:get_scene_tree", [{"request_id": request_id}])


func get_cached_scene_tree() -> Variant:
	return _scene_tree


func get_pending_scene_tree_request() -> String:
	return _pending_scene_tree_request


func begin_frame_request(request_id: String) -> void:
	_pending_frame_request = request_id
	_pending_since_ms["frame"] = Time.get_ticks_msec()
	_game_frame = null


func get_pending_frame_request() -> String:
	return _pending_frame_request


func get_game_frame() -> Variant:
	return _game_frame


func request_performance(request_id: String) -> bool:
	_pending_perf_request = request_id
	_pending_since_ms["perf"] = Time.get_ticks_msec()
	_performance = null
	return send_to_probe("godot_mcp:get_performance", [{"request_id": request_id}])


func get_performance() -> Variant:
	return _performance


func get_pending_perf_request() -> String:
	return _pending_perf_request


func request_read_property(request_id: String, node_path: String, property_name: String) -> bool:
	_pending_read_request = request_id
	_pending_read_key = node_path + "|" + property_name
	_pending_since_ms["read"] = Time.get_ticks_msec()
	_read_property = null
	return send_to_probe("godot_mcp:read_property", [{
		"request_id": request_id,
		"node_path": node_path,
		"property": property_name,
	}])


func get_pending_read_key() -> String:
	return _pending_read_key


func get_read_property() -> Variant:
	return _read_property


func get_pending_read_request() -> String:
	return _pending_read_request


func get_property_samples() -> Variant:
	return _property_samples


func request_ui_elements(request_id: String) -> bool:
	_pending_ui_request = request_id
	_pending_since_ms["ui"] = Time.get_ticks_msec()
	_ui_elements = null
	return send_to_probe("godot_mcp:find_ui", [{"request_id": request_id}])


func get_ui_elements() -> Variant:
	return _ui_elements


func get_pending_ui_request() -> String:
	return _pending_ui_request


func get_game_output() -> Variant:
	return _game_output


func clear_game_output_cache() -> void:
	_game_output = null


func get_input_acks() -> int:
	return _input_acks


func get_recorded_input() -> Variant:
	return _recorded_input


func request_evaluation(request_id: String, expression: String) -> bool:
	_pending_eval_request = request_id
	_evaluation_result = null
	return send_to_probe("godot_mcp:evaluate_expression", [{
		"request_id": request_id,
		"expression": expression,
	}])


func get_evaluation_result() -> Variant:
	return _evaluation_result


func get_pending_eval_request() -> String:
	return _pending_eval_request


func get_velocity_at_point() -> Variant:
	return _velocity_at_point


func get_space_query() -> Variant:
	return _space_query


func add_breakpoint(path: String, line: int) -> void:
	for bp in _breakpoints:
		if bp.get("path") == path and int(bp.get("line", -1)) == line:
			return
	_breakpoints.append({"path": path, "line": line})
	var session := get_active_session()
	if session != null:
		session.set_breakpoint(path, line, true)


func remove_breakpoint(path: String, line: int) -> void:
	for i in range(_breakpoints.size() - 1, -1, -1):
		if _breakpoints[i].get("path") == path and int(_breakpoints[i].get("line", -1)) == line:
			_breakpoints.remove_at(i)
	var session := get_active_session()
	if session != null:
		session.set_breakpoint(path, line, false)


func clear_breakpoints() -> void:
	var session := get_active_session()
	if session != null:
		for bp in _breakpoints:
			session.set_breakpoint(str(bp.get("path", "")), int(bp.get("line", 0)), false)
	_breakpoints.clear()


func get_breakpoints() -> Array[Dictionary]:
	return _breakpoints


func get_break_state() -> Dictionary:
	return {
		"session_active": _session_id >= 0,
		"probe_connected": _probe_ready,
		"breaked": is_breaked(),
		"reason": _break_reason,
		"breakpoint_count": _breakpoints.size(),
	}


func get_stack_frames() -> Array:
	return _last_stack_frames


func get_frame_variables() -> Dictionary:
	return _last_frame_vars
