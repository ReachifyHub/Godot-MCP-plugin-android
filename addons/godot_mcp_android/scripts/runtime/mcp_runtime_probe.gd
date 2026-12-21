extends Node
## Optional Godot MCP Android runtime probe autoload.
## Add this script as an autoload in your project settings to enable live game
## scene inspection, screenshots, performance monitors, input simulation, and
## output capture while running a scene from the Godot Android editor.
## No-ops outside an active debug session.

const Coerce := preload("../protocol/mcp_type_coerce.gd")
const MAX_DEPTH := 24
const OUTPUT_RING_MAX := 500
const OUTPUT_FLUSH_INTERVAL := 0.25


class ProbeLogger extends Logger:
	var _mutex := Mutex.new()
	var _ring: Array[Dictionary] = []
	var _seq: int = 0

	func _log_message(message: String, error: bool) -> void:
		var cleaned := message.strip_edges(false, true)
		if cleaned.is_empty():
			return
		add_entry("stderr" if error else "info", cleaned.left(1200))

	func _log_error(
		function: String,
		file: String,
		line: int,
		code: String,
		rationale: String,
		_editor_notify: bool,
		error_type: int,
		script_backtraces: Array[ScriptBacktrace]
	) -> void:
		var level := "error"
		match error_type:
			Logger.ERROR_TYPE_WARNING:
				level = "warning"
			Logger.ERROR_TYPE_SCRIPT:
				level = "script_error"
			Logger.ERROR_TYPE_SHADER:
				level = "shader_error"
		var detail := rationale.strip_edges()
		if detail.is_empty():
			detail = code.strip_edges()
		elif not code.strip_edges().is_empty() and code.strip_edges() != detail:
			detail = detail + " (" + code.strip_edges() + ")"
		var loc := ""
		if not file.is_empty():
			loc = file if line <= 0 else ("%s:%d" % [file, line])
		if not function.is_empty():
			loc = function if loc.is_empty() else ("%s in %s" % [loc, function])
		var text := detail if loc.is_empty() else ("%s — %s" % [loc, detail])
		var bt_text := ""
		for bt in script_backtraces:
			if bt != null and not bt.is_empty():
				bt_text = bt.format(0, 2).strip_edges().left(400)
				if not bt_text.is_empty():
					break
		var extra: Dictionary = {"file": file, "line": line, "function": function}
		if not bt_text.is_empty():
			extra["backtrace"] = bt_text
		add_entry(level, text.left(1200), extra)

	func add_entry(level: String, text: String, extra: Dictionary = {}) -> void:
		var t: Dictionary = Time.get_time_dict_from_system()
		var hms := "%02d:%02d:%02d" % [int(t.get("hour", 0)), int(t.get("minute", 0)), int(t.get("second", 0))]
		_mutex.lock()
		_seq += 1
		var entry: Dictionary = {
			"seq": _seq,
			"time": hms,
			"level": level,
			"text": text,
		}
		for k in extra.keys():
			entry[k] = extra[k]
		_ring.append(entry)
		while _ring.size() > OUTPUT_RING_MAX:
			_ring.pop_front()
		_mutex.unlock()

	func get_seq() -> int:
		_mutex.lock()
		var s := _seq
		_mutex.unlock()
		return s

	func snapshot() -> Dictionary:
		_mutex.lock()
		var copy: Array[Dictionary] = []
		for item in _ring:
			copy.append(item.duplicate())
		var next_seq := _seq
		_mutex.unlock()
		return {
			"entries": copy,
			"next_seq": next_seq,
			"total": copy.size(),
		}


var _monitor_node_path := ""
var _monitor_property := ""
var _monitor_samples: Array[Dictionary] = []
var _monitor_active := false
var _monitor_max_samples := 120
var _recording := false
var _recorded_events: Array[Dictionary] = []
var _probe_logger: ProbeLogger = null
var _last_pushed_output_seq := 0
var _output_flush_timer := 0.0
var _frame_request_id := ""
var _frame_capture_busy := false
var _force_break_pending := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_probe_logger = ProbeLogger.new()
	OS.add_logger(_probe_logger)
	if EngineDebugger.is_active():
		EngineDebugger.register_message_capture("godot_mcp", _capture)
		EngineDebugger.send_message("godot_mcp:ready", [])


func _exit_tree() -> void:
	if _probe_logger != null:
		OS.remove_logger(_probe_logger)
		_probe_logger = null


func _process(delta: float) -> void:
	if _force_break_pending:
		_force_break_pending = false
		breakpoint
	if EngineDebugger.is_active() and _probe_logger != null:
		_output_flush_timer += delta
		if _output_flush_timer >= OUTPUT_FLUSH_INTERVAL:
			_output_flush_timer = 0.0
			var cur_seq := _probe_logger.get_seq()
			if cur_seq != _last_pushed_output_seq:
				_last_pushed_output_seq = cur_seq
				EngineDebugger.send_message("godot_mcp:game_output", [_probe_logger.snapshot()])
	if _monitor_active and not _monitor_node_path.is_empty():
		var target := _resolve_node(_monitor_node_path)
		if target != null:
			_monitor_samples.append({
				"t": Time.get_ticks_msec(),
				"value": Coerce.to_json(target.get(_monitor_property)),
			})
			if _monitor_samples.size() > _monitor_max_samples:
				_monitor_samples.pop_front()
			EngineDebugger.send_message("godot_mcp:property_samples", [{
				"node_path": _monitor_node_path,
				"property": _monitor_property,
				"samples": _monitor_samples,
			}])
	if not _frame_request_id.is_empty() and not _frame_capture_busy:
		var req_id := _frame_request_id
		_frame_request_id = ""
		_send_viewport_frame(req_id)


func _input(event: InputEvent) -> void:
	if not _recording:
		return
	var entry: Dictionary = {"t": Time.get_ticks_msec(), "class": event.get_class()}
	if event is InputEventKey:
		entry["type"] = "key"
		entry["key"] = OS.get_keycode_string(event.keycode if event.keycode != 0 else event.physical_keycode)
		entry["pressed"] = event.pressed
	elif event is InputEventMouseButton:
		entry["type"] = "mouse_button"
		entry["button_index"] = event.button_index
		entry["pressed"] = event.pressed
		entry["position"] = Coerce.to_json(event.position)
	elif event is InputEventScreenTouch:
		entry["type"] = "screen_touch"
		entry["index"] = event.index
		entry["pressed"] = event.pressed
		entry["position"] = Coerce.to_json(event.position)
	else:
		return
	_recorded_events.append(entry)


func _capture(message: String, data: Array) -> bool:
	var payload: Dictionary = data[0] if (not data.is_empty() and data[0] is Dictionary) else {}
	match message:
		"ping":
			EngineDebugger.send_message("godot_mcp:pong", [])
			return true
		"get_scene_tree":
			EngineDebugger.send_message("godot_mcp:scene_tree", [{
				"request_id": str(payload.get("request_id", "")),
				"tree": _serialize_node(get_tree().root, 0),
			}])
			return true
		"get_performance":
			EngineDebugger.send_message("godot_mcp:performance", [{
				"request_id": str(payload.get("request_id", "")),
				"monitors": _collect_perf_monitors(),
			}])
			return true
		"get_output":
			if _probe_logger != null:
				var snap := _probe_logger.snapshot()
				_last_pushed_output_seq = int(snap.get("next_seq", 0))
				EngineDebugger.send_message("godot_mcp:game_output", [snap])
			else:
				EngineDebugger.send_message("godot_mcp:game_output", [{"entries": [], "next_seq": 0, "total": 0}])
			return true
		"read_property":
			var target := _resolve_node(str(payload.get("node_path", "")))
			var prop := str(payload.get("property", ""))
			EngineDebugger.send_message("godot_mcp:read_property", [{
				"request_id": str(payload.get("request_id", "")),
				"ok": target != null,
				"value": Coerce.to_json(target.get(prop)) if target != null else null,
				"error": "" if target != null else "node not found",
			}])
			return true
		"monitor_property":
			_monitor_node_path = str(payload.get("node_path", ""))
			_monitor_property = str(payload.get("property", ""))
			_monitor_max_samples = maxi(1, int(payload.get("max_samples", 120)))
			_monitor_samples.clear()
			_monitor_active = not _monitor_node_path.is_empty() and not _monitor_property.is_empty()
			return true
		"find_ui":
			var elements: Array = []
			_collect_ui(get_tree().root, elements)
			EngineDebugger.send_message("godot_mcp:ui_elements", [{
				"request_id": str(payload.get("request_id", "")),
				"elements": elements,
			}])
			return true
		"simulate_key":
			_inject_key(payload)
			return true
		"simulate_mouse":
			_inject_mouse(payload)
			return true
		"simulate_action":
			_inject_action(payload)
			return true
		"play_input_sequence":
			_play_sequence(payload.get("events", []))
			return true
		"capture_frame":
			_frame_request_id = str(payload.get("request_id", ""))
			return true
		"record_start":
			_recorded_events.clear()
			_recording = true
			return true
		"record_stop":
			_recording = false
			EngineDebugger.send_message("godot_mcp:recorded_input", [{
				"events": _recorded_events,
				"count": _recorded_events.size(),
			}])
			return true
		"force_break":
			_force_break_pending = true
			return true
		"evaluate_expression":
			_evaluate_expression(payload)
			return true
	return false


func record_log(text: String, level: String = "info") -> void:
	if _probe_logger == null:
		_probe_logger = ProbeLogger.new()
	_probe_logger.add_entry(level, text)


func _resolve_node(path: String) -> Node:
	var scene := get_tree().current_scene
	if scene == null:
		return get_tree().root.get_node_or_null(NodePath(path))
	if path.is_empty() or path == ".":
		return scene
	return scene.get_node_or_null(NodePath(path))


func _serialize_node(node: Node, depth: int) -> Dictionary:
	var children: Array = []
	if depth < MAX_DEPTH:
		for child in node.get_children():
			children.append(_serialize_node(child, depth + 1))
	return {
		"name": String(node.name),
		"type": node.get_class(),
		"path": str(node.get_path()),
		"children": children,
	}


func _collect_ui(node: Node, out: Array) -> void:
	if node is Control and (node as Control).is_visible_in_tree():
		var ctrl := node as Control
		out.append({
			"name": String(ctrl.name),
			"type": ctrl.get_class(),
			"path": str(ctrl.get_path()),
			"text": str(ctrl.get("text")) if ctrl.get("text") != null else "",
			"rect": Coerce.to_json(ctrl.get_global_rect()),
		})
	for child in node.get_children():
		_collect_ui(child, out)


func _collect_perf_monitors() -> Dictionary:
	return {
		"fps": Performance.get_monitor(Performance.TIME_FPS),
		"process_time": Performance.get_monitor(Performance.TIME_PROCESS),
		"physics_process_time": Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS),
		"memory_static": Performance.get_monitor(Performance.MEMORY_STATIC),
		"object_count": Performance.get_monitor(Performance.OBJECT_COUNT),
		"node_count": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		"resource_count": Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT),
		"draw_calls": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"objects_drawn": Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
		"video_mem_used": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED),
	}


func _send_viewport_frame(request_id: String) -> void:
	_frame_capture_busy = true
	await RenderingServer.frame_post_draw
	var vp := get_viewport()
	if vp == null or vp.get_texture() == null:
		_frame_capture_busy = false
		EngineDebugger.send_message("godot_mcp:game_frame", [{
			"request_id": request_id,
			"error": "viewport texture unavailable",
		}])
		return
	var img := vp.get_texture().get_image()
	_frame_capture_busy = false
	if img == null or img.is_empty():
		EngineDebugger.send_message("godot_mcp:game_frame", [{
			"request_id": request_id,
			"error": "failed to capture frame image",
		}])
		return
	EngineDebugger.send_message("godot_mcp:game_frame", [{
		"request_id": request_id,
		"format": "png",
		"width": img.get_width(),
		"height": img.get_height(),
		"base64": Marshalls.raw_to_base64(img.save_png_to_buffer()),
	}])


func _inject_key(params: Dictionary) -> void:
	var ev := InputEventKey.new()
	ev.keycode = OS.find_keycode_from_string(str(params.get("key", "")))
	ev.pressed = bool(params.get("pressed", true))
	ev.shift_pressed = bool(params.get("shift", false))
	ev.ctrl_pressed = bool(params.get("ctrl", false))
	ev.alt_pressed = bool(params.get("alt", false))
	Input.parse_input_event(ev)
	EngineDebugger.send_message("godot_mcp:input_ack", [])


func _inject_mouse(params: Dictionary) -> void:
	var pos := Vector2(float(params.get("x", 0.0)), float(params.get("y", 0.0)))
	var button := str(params.get("button", ""))
	if button.is_empty():
		var motion := InputEventMouseMotion.new()
		motion.position = pos
		Input.parse_input_event(motion)
	else:
		var ev := InputEventMouseButton.new()
		ev.position = pos
		ev.pressed = bool(params.get("pressed", true))
		match button:
			"left": ev.button_index = MOUSE_BUTTON_LEFT
			"right": ev.button_index = MOUSE_BUTTON_RIGHT
			"middle": ev.button_index = MOUSE_BUTTON_MIDDLE
			"wheel_up": ev.button_index = MOUSE_BUTTON_WHEEL_UP
			"wheel_down": ev.button_index = MOUSE_BUTTON_WHEEL_DOWN
		Input.parse_input_event(ev)
	EngineDebugger.send_message("godot_mcp:input_ack", [])


func _inject_action(params: Dictionary) -> void:
	var action := str(params.get("action", ""))
	if action.is_empty():
		return
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = bool(params.get("pressed", true))
	ev.strength = float(params.get("strength", 1.0))
	Input.parse_input_event(ev)
	EngineDebugger.send_message("godot_mcp:input_ack", [])


func _play_sequence(events: Array) -> void:
	for raw in events:
		if not (raw is Dictionary):
			continue
		var ev := raw as Dictionary
		var kind := str(ev.get("type", ev.get("kind", "")))
		match kind:
			"key": _inject_key(ev)
			"mouse": _inject_mouse(ev)
			"action": _inject_action(ev)


func _evaluate_expression(params: Dictionary) -> void:
	var expr_text := str(params.get("expression", ""))
	var req_id := str(params.get("request_id", ""))
	var expr := Expression.new()
	var err := expr.parse(expr_text, ["scene", "tree"])
	if err != OK:
		EngineDebugger.send_message("godot_mcp:evaluation", [{
			"request_id": req_id,
			"ok": false,
			"error": expr.get_error_text(),
		}])
		return
	var result: Variant = expr.execute([get_tree().current_scene, get_tree()], self, true)
	if expr.has_execute_failed():
		EngineDebugger.send_message("godot_mcp:evaluation", [{
			"request_id": req_id,
			"ok": false,
			"error": expr.get_error_text(),
		}])
		return
	EngineDebugger.send_message("godot_mcp:evaluation", [{
		"request_id": req_id,
		"ok": true,
		"value": Coerce.to_json(result),
	}])
