@tool
class_name MCPRuntimeExtTools
extends RefCounted
## Editor profiling, screenshots, asset import, runtime execution, input simulation,
## runtime inspection, debugger controls, and batch run_commands tool.
## Uses pure Godot APIs (Android-safe); runtime probe tools gracefully report when
## mcp_runtime_probe.gd is not registered as an autoload.

const GenericTool := preload("../../protocol/mcp_generic_tool.gd")
const MCPPathsRef := preload("../../protocol/mcp_paths.gd")
const MCPAndroidDebuggerRef := preload("../../runtime/mcp_android_debugger.gd")

const _PERF_MONITORS := {
	"fps": Performance.TIME_FPS,
	"process_time": Performance.TIME_PROCESS,
	"physics_process_time": Performance.TIME_PHYSICS_PROCESS,
	"memory_static": Performance.MEMORY_STATIC,
	"memory_static_max": Performance.MEMORY_STATIC_MAX,
	"object_count": Performance.OBJECT_COUNT,
	"node_count": Performance.OBJECT_NODE_COUNT,
	"resource_count": Performance.OBJECT_RESOURCE_COUNT,
	"orphan_node_count": Performance.OBJECT_ORPHAN_NODE_COUNT,
	"objects_drawn": Performance.RENDER_TOTAL_OBJECTS_IN_FRAME,
	"primitives_drawn": Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME,
	"draw_calls": Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME,
	"video_mem_used": Performance.RENDER_VIDEO_MEM_USED,
	"texture_mem_used": Performance.RENDER_TEXTURE_MEM_USED,
	"buffer_mem_used": Performance.RENDER_BUFFER_MEM_USED,
	"physics_2d_active": Performance.PHYSICS_2D_ACTIVE_OBJECTS,
	"physics_3d_active": Performance.PHYSICS_3D_ACTIVE_OBJECTS,
}


static func create_tools(
	ei: EditorInterface,
	debugger: MCPAndroidDebuggerRef,
	registry_ref: RefCounted,
) -> Array[MCPTool]:
	var p := MCPRuntimeExtTools.new(ei, debugger, registry_ref)
	var t: Array[MCPTool] = []

	t.append(GenericTool.new(ei, "get_addon_info", "Return plugin version, Godot version, platform, and registered tool count.", {
		"type": "object", "properties": {}, "additionalProperties": false,
	}, p._get_addon_info, "core"))

	t.append(GenericTool.new(ei, "get_editor_performance", "Read Godot editor Performance monitors (FPS, memory, draw calls, nodes).", {
		"type": "object", "properties": {}, "additionalProperties": false,
	}, p._get_editor_performance, "profiling"))

	t.append(GenericTool.new(ei, "get_export_info", "Read export preset summary from export_presets.cfg without running desktop export CLI.", {
		"type": "object", "properties": {}, "additionalProperties": false,
	}, p._get_export_info, "export"))

	t.append(GenericTool.new(ei, "import_asset", "Write a base64-encoded asset into res:// and trigger reimport.", {
		"type": "object",
		"properties": {
			"dest_path": {"type": "string"},
			"base64_data": {"type": "string"},
		},
		"required": ["dest_path", "base64_data"],
		"additionalProperties": false,
	}, p._import_asset, "asset_import"))

	t.append(GenericTool.new(ei, "get_import_status", "Check whether a project asset exists and has a .import sidecar.", {
		"type": "object",
		"properties": {"path": {"type": "string"}},
		"required": ["path"],
		"additionalProperties": false,
	}, p._get_import_status, "asset_import"))

	# -- Runtime Session --
	t.append(GenericTool.new(ei, "play_scene", "Launch the main scene or a custom res:// scene from the Godot editor.", {
		"type": "object",
		"properties": {"scene_path": {"type": "string"}},
		"additionalProperties": false,
	}, p._play_scene, "runtime"))

	t.append(GenericTool.new(ei, "stop_scene", "Stop the currently playing scene.", {
		"type": "object", "properties": {}, "additionalProperties": false,
	}, p._stop_scene, "runtime"))

	t.append(GenericTool.new(ei, "is_playing", "Report whether a scene is running and whether it is paused at a break.", {
		"type": "object", "properties": {}, "additionalProperties": false,
	}, p._is_playing, "runtime"))

	t.append(GenericTool.new(ei, "get_game_scene_tree", "Poll the live running game's scene tree via mcp_runtime_probe.", {
		"type": "object", "properties": {"request_id": {"type": "string"}}, "additionalProperties": false,
	}, p._get_game_scene_tree, "runtime"))

	t.append(GenericTool.new(ei, "capture_game_screenshot", "Capture a PNG screenshot from the running game via mcp_runtime_probe.", {
		"type": "object", "properties": {"request_id": {"type": "string"}}, "additionalProperties": false,
	}, p._capture_game_screenshot, "runtime"))

	t.append(GenericTool.new(ei, "get_game_output", "Read live prints, stderr, warnings, script errors, and shader errors captured from the running game probe (and preserves the last run's cached logs after a stop/crash).", {
		"type": "object",
		"properties": {
			"since_seq": {"type": "number", "description": "Return only entries with seq greater than this value."},
			"level": {"type": "string", "enum": ["all", "errors", "warnings", "errors_and_warnings", "info"], "description": "Filter output entries by severity level."},
			"max_lines": {"type": "number", "description": "Maximum number of recent entries to return (default 120)."},
		},
		"additionalProperties": false,
	}, p._get_game_output, "runtime"))

	t.append(GenericTool.new(ei, "get_performance_monitors", "Read live performance monitors from the running game probe.", {
		"type": "object", "properties": {"request_id": {"type": "string"}}, "additionalProperties": false,
	}, p._get_performance_monitors, "profiling"))

	# -- Input Simulation --
	t.append(GenericTool.new(ei, "simulate_key", "Send a synthesized key press/release to the running game probe.", {
		"type": "object",
		"properties": {
			"key": {"type": "string"},
			"pressed": {"type": "boolean"},
			"shift": {"type": "boolean"},
			"ctrl": {"type": "boolean"},
			"alt": {"type": "boolean"},
		},
		"required": ["key"],
		"additionalProperties": false,
	}, p._simulate_key, "input"))

	t.append(GenericTool.new(ei, "simulate_mouse", "Send a synthesized mouse move or button event to the running game probe.", {
		"type": "object",
		"properties": {
			"x": {"type": "number"},
			"y": {"type": "number"},
			"button": {"type": "string"},
			"pressed": {"type": "boolean"},
		},
		"required": ["x", "y"],
		"additionalProperties": false,
	}, p._simulate_mouse, "input"))

	t.append(GenericTool.new(ei, "simulate_action", "Send a synthesized InputMap action event to the running game probe.", {
		"type": "object",
		"properties": {
			"action": {"type": "string"},
			"pressed": {"type": "boolean"},
			"strength": {"type": "number"},
		},
		"required": ["action"],
		"additionalProperties": false,
	}, p._simulate_action, "input"))

	t.append(GenericTool.new(ei, "play_input_sequence", "Send a sequence of key/mouse/action events to the running game probe.", {
		"type": "object",
		"properties": {"events": {"type": "array"}},
		"required": ["events"],
		"additionalProperties": false,
	}, p._play_input_sequence, "input"))

	t.append(GenericTool.new(ei, "get_input_stats", "Return injected input acknowledgement count for the active game session.", {
		"type": "object", "properties": {}, "additionalProperties": false,
	}, p._get_input_stats, "input"))

	# -- Runtime Inspection --
	t.append(GenericTool.new(ei, "read_property", "Read a live property from a node in the running game via mcp_runtime_probe.", {
		"type": "object",
		"properties": {
			"node_path": {"type": "string"},
			"property": {"type": "string"},
			"request_id": {"type": "string"},
		},
		"required": ["node_path", "property"],
		"additionalProperties": false,
	}, p._read_property, "runtime"))

	t.append(GenericTool.new(ei, "monitor_property", "Start sampling a live property in the running game.", {
		"type": "object",
		"properties": {
			"node_path": {"type": "string"},
			"property": {"type": "string"},
			"max_samples": {"type": "number"},
		},
		"required": ["node_path", "property"],
		"additionalProperties": false,
	}, p._monitor_property, "runtime"))

	t.append(GenericTool.new(ei, "get_property_samples", "Read collected samples from the running game's property monitor.", {
		"type": "object", "properties": {}, "additionalProperties": false,
	}, p._get_property_samples, "runtime"))

	t.append(GenericTool.new(ei, "find_ui_elements", "Scan visible Control nodes and rects in the running game.", {
		"type": "object", "properties": {"request_id": {"type": "string"}}, "additionalProperties": false,
	}, p._find_ui_elements, "runtime"))

	t.append(GenericTool.new(ei, "record_input", "Begin recording live user input inside the running game probe.", {
		"type": "object", "properties": {}, "additionalProperties": false,
	}, p._record_input, "input"))

	t.append(GenericTool.new(ei, "stop_recording", "Stop recording live user input and return recorded events.", {
		"type": "object", "properties": {}, "additionalProperties": false,
	}, p._stop_recording, "input"))

	# -- Debugger --
	t.append(GenericTool.new(ei, "set_breakpoint", "Set a script breakpoint in the editor debugger.", {
		"type": "object",
		"properties": {"path": {"type": "string"}, "line": {"type": "number"}},
		"required": ["path", "line"],
		"additionalProperties": false,
	}, p._set_breakpoint, "debugger"))

	t.append(GenericTool.new(ei, "remove_breakpoint", "Remove a script breakpoint from the editor debugger.", {
		"type": "object",
		"properties": {"path": {"type": "string"}, "line": {"type": "number"}},
		"required": ["path", "line"],
		"additionalProperties": false,
	}, p._remove_breakpoint, "debugger"))

	t.append(GenericTool.new(ei, "clear_breakpoints", "Clear all breakpoints tracked by the MCP debugger plugin.", {
		"type": "object", "properties": {}, "additionalProperties": false,
	}, p._clear_breakpoints, "debugger"))

	t.append(GenericTool.new(ei, "get_debug_break_state", "Report whether the active debug session is breaked and breakpoint count.", {
		"type": "object", "properties": {}, "additionalProperties": false,
	}, p._get_debug_break_state, "debugger"))

	t.append(GenericTool.new(ei, "continue_execution", "Resume a paused debugger session.", {
		"type": "object", "properties": {}, "additionalProperties": false,
	}, p._continue_execution, "debugger"))

	t.append(GenericTool.new(ei, "step_over", "Step over the current line in a paused debugger session.", {
		"type": "object", "properties": {}, "additionalProperties": false,
	}, p._step_over, "debugger"))

	t.append(GenericTool.new(ei, "step_into", "Step into the current call in a paused debugger session.", {
		"type": "object", "properties": {}, "additionalProperties": false,
	}, p._step_into, "debugger"))

	t.append(GenericTool.new(ei, "step_out", "Step out of the current frame in a paused debugger session.", {
		"type": "object", "properties": {}, "additionalProperties": false,
	}, p._step_out, "debugger"))

	t.append(GenericTool.new(ei, "force_break", "Ask the running game probe to trigger a breakpoint on the next frame.", {
		"type": "object", "properties": {}, "additionalProperties": false,
	}, p._force_break, "debugger"))

	t.append(GenericTool.new(ei, "evaluate_expression", "Evaluate a GDScript expression inside the running game probe.", {
		"type": "object",
		"properties": {"expression": {"type": "string"}, "request_id": {"type": "string"}},
		"required": ["expression"],
		"additionalProperties": false,
	}, p._evaluate_expression, "debugger"))

	# -- Batch composite --
	t.append(GenericTool.new(ei, "run_commands", "Execute multiple MCP tool calls sequentially in one JSON-RPC round-trip.", {
		"type": "object",
		"properties": {
			"commands": {"type": "array", "description": "Array of {name, arguments} objects."},
			"stop_on_error": {"type": "boolean"},
		},
		"required": ["commands"],
		"additionalProperties": false,
	}, p._run_commands, "composite"))

	return t


var _ei: EditorInterface
var _dbg: MCPAndroidDebuggerRef
var _registry_ref: WeakRef


func _init(p_ei: EditorInterface, p_dbg: MCPAndroidDebuggerRef, p_registry: RefCounted) -> void:
	_ei = p_ei
	_dbg = p_dbg
	_registry_ref = weakref(p_registry) if p_registry != null else null


func _get_registry() -> RefCounted:
	if _registry_ref == null:
		return null
	return _registry_ref.get_ref() as RefCounted


func _err(msg: String) -> Dictionary:
	return {"ok": false, "error": msg}


func _plugin_root() -> String:
	var script_obj: Script = get_script()
	if script_obj != null and not script_obj.resource_path.is_empty():
		return script_obj.resource_path.get_base_dir().path_join("../../..").simplify_path()
	return "res://addons/godot_mcp_android"


func _require_probe() -> Dictionary:
	if not _ei.is_playing_scene():
		return _err("No play session is running. Call play_scene first.")
	if _dbg == null or not _dbg.is_connected_to_probe():
		var probe_path := _plugin_root().path_join("scripts/runtime/mcp_runtime_probe.gd")
		return _err("Runtime probe not connected. Register %s as an autoload." % probe_path)
	return {"ok": true}


func _get_addon_info(_args: Dictionary) -> Dictionary:
	var cfg := ConfigFile.new()
	var version := "unknown"
	var cfg_path := _plugin_root().path_join("plugin.cfg")
	if cfg.load(cfg_path) == OK:
		version = str(cfg.get_value("plugin", "version", "unknown"))
	var tool_count := 0
	var reg := _get_registry()
	if reg != null and reg.has_method("list_tool_definitions"):
		tool_count = (reg.call("list_tool_definitions") as Array).size()
	return {
		"ok": true,
		"name": "godot-mcp-android",
		"version": version,
		"godot_version": Engine.get_version_info().get("string", ""),
		"platform": OS.get_name(),
		"android": OS.get_name() == "Android",
		"http_port": int(ProjectSettings.get_setting("godot_mcp_android/http_port", 8765)),
		"ws_port": int(ProjectSettings.get_setting("godot_mcp_android/ws_port", 8766)),
		"tool_count": tool_count,
		"probe_connected": _dbg != null and _dbg.is_connected_to_probe(),
	}


func _get_editor_performance(_args: Dictionary) -> Dictionary:
	var monitors: Dictionary = {}
	for key in _PERF_MONITORS:
		monitors[key] = Performance.get_monitor(_PERF_MONITORS[key])
	return {"ok": true, "monitors": monitors}


func _get_export_info(_args: Dictionary) -> Dictionary:
	var presets: Array = []
	if FileAccess.file_exists("res://export_presets.cfg"):
		var cfg := ConfigFile.new()
		if cfg.load("res://export_presets.cfg") == OK:
			for section in cfg.get_sections():
				if section.begins_with("preset.") and not section.ends_with(".options"):
					presets.append({
						"name": str(cfg.get_value(section, "name", "")),
						"platform": str(cfg.get_value(section, "platform", "")),
						"export_path": str(cfg.get_value(section, "export_path", "")),
					})
	return {
		"ok": true,
		"presets": presets,
		"note": "Export CLI execution (export_project) is unsupported inside Godot Android.",
	}


func _import_asset(args: Dictionary) -> Dictionary:
	var dest := MCPPathsRef.normalize_to_res(str(args.get("dest_path", "")))
	var path_err := MCPPathsRef.res_path_error(dest)
	if not path_err.is_empty():
		return _err(path_err)
	var b64 := str(args.get("base64_data", ""))
	if b64.is_empty():
		return _err("base64_data is required")
	var bytes := Marshalls.base64_to_raw(b64)
	var base_abs := ProjectSettings.globalize_path(dest.get_base_dir())
	if not DirAccess.dir_exists_absolute(base_abs):
		DirAccess.make_dir_recursive_absolute(base_abs)
	var f := FileAccess.open(dest, FileAccess.WRITE)
	if f == null:
		return _err("Failed to write asset: %s" % error_string(FileAccess.get_open_error()))
	f.store_buffer(bytes)
	f.close()
	_ei.get_resource_filesystem().update_file(dest)
	return {"ok": true, "path": dest, "bytes_written": bytes.size()}


func _get_import_status(args: Dictionary) -> Dictionary:
	var path := MCPPathsRef.normalize_to_res(str(args.get("path", "")))
	var path_err := MCPPathsRef.res_path_error(path)
	if not path_err.is_empty():
		return _err(path_err)
	return {
		"ok": true,
		"path": path,
		"exists": FileAccess.file_exists(path),
		"has_import_file": FileAccess.file_exists(path + ".import"),
		"scanning": _ei.get_resource_filesystem().is_scanning(),
	}


func _play_scene(args: Dictionary) -> Dictionary:
	var scene_path := str(args.get("scene_path", ""))
	if scene_path.is_empty():
		_ei.play_main_scene()
	else:
		scene_path = MCPPathsRef.normalize_to_res(scene_path)
		var path_err := MCPPathsRef.res_path_error(scene_path)
		if not path_err.is_empty():
			return _err(path_err)
		if not FileAccess.file_exists(scene_path):
			return _err("Scene not found: %s" % scene_path)
		_ei.play_custom_scene(scene_path)
	return {"ok": true, "playing": _ei.is_playing_scene(), "scene": _ei.get_playing_scene()}


func _stop_scene(_args: Dictionary) -> Dictionary:
	_ei.stop_playing_scene()
	return {"ok": true, "playing": _ei.is_playing_scene()}


func _is_playing(_args: Dictionary) -> Dictionary:
	return {
		"ok": true,
		"playing": _ei.is_playing_scene(),
		"scene": _ei.get_playing_scene(),
		"paused": _dbg != null and _dbg.is_breaked(),
		"probe_connected": _dbg != null and _dbg.is_connected_to_probe(),
	}


func _get_game_scene_tree(args: Dictionary) -> Dictionary:
	var g := _require_probe()
	if not bool(g.get("ok", false)):
		return g
	var req_id := str(args.get("request_id", "tree"))
	var cached: Variant = _dbg.get_cached_scene_tree()
	if cached is Dictionary and str((cached as Dictionary).get("request_id", "")) == req_id:
		return {"ok": true, "ready": true, "tree": (cached as Dictionary).get("tree")}
	if _dbg.get_pending_scene_tree_request() != req_id or _dbg.is_request_stale("scene_tree"):
		_dbg.request_scene_tree(req_id)
	return {"ok": true, "ready": false, "reason": "scene_tree_pending", "hint": "Probe request sent; call again in a moment."}


func _capture_game_screenshot(args: Dictionary) -> Dictionary:
	var g := _require_probe()
	if not bool(g.get("ok", false)):
		return g
	var req_id := str(args.get("request_id", "frame"))
	var cached: Variant = _dbg.get_game_frame()
	if cached is Dictionary and str((cached as Dictionary).get("request_id", "")) == req_id:
		var out := (cached as Dictionary).duplicate()
		out["ok"] = not out.has("error")
		out["ready"] = true
		return out
	if _dbg.get_pending_frame_request() != req_id or _dbg.is_request_stale("frame"):
		_dbg.begin_frame_request(req_id)
		_dbg.send_to_probe("godot_mcp:capture_frame", [{"request_id": req_id}])
	return {"ok": true, "ready": false, "reason": "capture_pending", "hint": "Frame capture requested; call again in a moment."}


func _get_game_output(args: Dictionary) -> Dictionary:
	var live_probe := _dbg != null and _dbg.is_connected_to_probe()
	if live_probe:
		_dbg.send_to_probe("godot_mcp:get_output", [])
	var cached: Variant = _dbg.get_game_output() if _dbg != null else null
	if not (cached is Dictionary):
		if not live_probe:
			return _require_probe()
		return {"ok": true, "ready": false, "entries": [], "lines": [], "errors": 0, "warnings": 0}
	var since_seq := int(args.get("since_seq", 0))
	var level_filter := str(args.get("level", "all")).strip_edges().to_lower()
	if level_filter.is_empty():
		level_filter = "all"
	var max_lines := int(args.get("max_lines", 120))
	if max_lines <= 0:
		max_lines = 120
	var fresh: Array = []
	var lines: Array[String] = []
	var err_count := 0
	var warn_count := 0
	for raw in (cached as Dictionary).get("entries", []):
		if not (raw is Dictionary):
			continue
		var entry := raw as Dictionary
		if int(entry.get("seq", 0)) <= since_seq:
			continue
		var lvl := str(entry.get("level", "info")).to_lower()
		var is_err := (lvl == "error" or lvl == "script_error" or lvl == "shader_error" or lvl == "stderr")
		var match_ok := true
		match level_filter:
			"errors", "error":
				match_ok = is_err
			"warnings", "warning":
				match_ok = (lvl == "warning")
			"errors_and_warnings", "problems", "issues":
				match_ok = (is_err or lvl == "warning")
			"info", "print", "stdout":
				match_ok = (lvl == "info")
		if not match_ok:
			continue
		if is_err:
			err_count += 1
		elif lvl == "warning":
			warn_count += 1
		fresh.append(entry)
		var t_str := str(entry.get("time", ""))
		var prefix := ("[%s] [%s] " % [t_str, lvl.to_upper()]) if not t_str.is_empty() else ("[%s] " % lvl.to_upper())
		var line := prefix + str(entry.get("text", ""))
		var bt := str(entry.get("backtrace", "")).strip_edges()
		if not bt.is_empty():
			line += "\n  " + bt.replace("\n", "\n  ")
		lines.append(line)
	if fresh.size() > max_lines:
		fresh = fresh.slice(fresh.size() - max_lines)
		lines = lines.slice(lines.size() - max_lines)
	return {
		"ok": true,
		"ready": true,
		"from_last_run": not live_probe,
		"count": fresh.size(),
		"errors": err_count,
		"warnings": warn_count,
		"lines": lines,
		"entries": fresh,
		"next_seq": (cached as Dictionary).get("next_seq", 0),
	}


func _get_performance_monitors(args: Dictionary) -> Dictionary:
	var g := _require_probe()
	if not bool(g.get("ok", false)):
		return g
	var req_id := str(args.get("request_id", "perf"))
	var cached: Variant = _dbg.get_performance()
	if cached is Dictionary and str((cached as Dictionary).get("request_id", "")) == req_id:
		return {"ok": true, "ready": true, "monitors": (cached as Dictionary).get("monitors", {})}
	if _dbg.get_pending_perf_request() != req_id or _dbg.is_request_stale("perf"):
		_dbg.request_performance(req_id)
	return {"ok": true, "ready": false, "reason": "probe_pending", "hint": "Performance request sent; call again in a moment."}


func _simulate_key(args: Dictionary) -> Dictionary:
	var g := _require_probe()
	if not bool(g.get("ok", false)):
		return g
	if _dbg.is_breaked():
		return _err("Game is paused at a debugger break.")
	_dbg.send_to_probe("godot_mcp:simulate_key", [args])
	return {"ok": true, "sent": true}


func _simulate_mouse(args: Dictionary) -> Dictionary:
	var g := _require_probe()
	if not bool(g.get("ok", false)):
		return g
	if _dbg.is_breaked():
		return _err("Game is paused at a debugger break.")
	_dbg.send_to_probe("godot_mcp:simulate_mouse", [args])
	return {"ok": true, "sent": true}


func _simulate_action(args: Dictionary) -> Dictionary:
	var g := _require_probe()
	if not bool(g.get("ok", false)):
		return g
	if _dbg.is_breaked():
		return _err("Game is paused at a debugger break.")
	_dbg.send_to_probe("godot_mcp:simulate_action", [args])
	return {"ok": true, "sent": true}


func _play_input_sequence(args: Dictionary) -> Dictionary:
	var g := _require_probe()
	if not bool(g.get("ok", false)):
		return g
	var events: Variant = args.get("events", [])
	if typeof(events) != TYPE_ARRAY or (events as Array).is_empty():
		return _err("events must be a non-empty array")
	_dbg.send_to_probe("godot_mcp:play_input_sequence", [args])
	return {"ok": true, "sent": true, "count": (events as Array).size()}


func _get_input_stats(_args: Dictionary) -> Dictionary:
	return {
		"ok": true,
		"playing": _ei.is_playing_scene(),
		"connected": _dbg != null and _dbg.is_connected_to_probe(),
		"injected": 0 if _dbg == null else _dbg.get_input_acks(),
	}


func _read_property(args: Dictionary) -> Dictionary:
	var g := _require_probe()
	if not bool(g.get("ok", false)):
		return g
	var node_path := str(args.get("node_path", "."))
	var prop_name := str(args.get("property", ""))
	var req_key := node_path + "|" + prop_name
	var req_id := str(args.get("request_id", "read_prop"))
	var cached: Variant = _dbg.get_read_property()
	if _dbg.get_pending_read_key() == req_key and cached is Dictionary and str((cached as Dictionary).get("request_id", "")) == req_id:
		return {"ok": true, "ready": true, "reply": cached}
	if _dbg.get_pending_read_request() != req_id or _dbg.get_pending_read_key() != req_key or _dbg.is_request_stale("read"):
		_dbg.request_read_property(req_id, node_path, prop_name)
	return {"ok": true, "ready": false, "reason": "read_pending", "hint": "Property read sent; call again in a moment."}


func _monitor_property(args: Dictionary) -> Dictionary:
	var g := _require_probe()
	if not bool(g.get("ok", false)):
		return g
	_dbg.send_to_probe("godot_mcp:monitor_property", [args])
	return {"ok": true, "monitoring": true}


func _get_property_samples(_args: Dictionary) -> Dictionary:
	var g := _require_probe()
	if not bool(g.get("ok", false)):
		return g
	return {"ok": true, "samples": _dbg.get_property_samples()}


func _find_ui_elements(args: Dictionary) -> Dictionary:
	var g := _require_probe()
	if not bool(g.get("ok", false)):
		return g
	var req_id := str(args.get("request_id", "ui"))
	var cached: Variant = _dbg.get_ui_elements()
	if cached is Dictionary and str((cached as Dictionary).get("request_id", "")) == req_id:
		return {"ok": true, "ready": true, "elements": (cached as Dictionary).get("elements", [])}
	if _dbg.get_pending_ui_request() != req_id or _dbg.is_request_stale("ui"):
		_dbg.request_ui_elements(req_id)
	return {"ok": true, "ready": false, "reason": "ui_pending", "hint": "UI scan sent; call again in a moment."}


func _record_input(_args: Dictionary) -> Dictionary:
	var g := _require_probe()
	if not bool(g.get("ok", false)):
		return g
	_dbg.send_to_probe("godot_mcp:record_start", [])
	return {"ok": true, "recording": true}


func _stop_recording(_args: Dictionary) -> Dictionary:
	var g := _require_probe()
	if not bool(g.get("ok", false)):
		return g
	_dbg.send_to_probe("godot_mcp:record_stop", [])
	return {"ok": true, "recording": false, "recorded": _dbg.get_recorded_input()}


func _set_breakpoint(args: Dictionary) -> Dictionary:
	if _dbg == null:
		return _err("Debugger plugin unavailable.")
	var path := MCPPathsRef.normalize_to_res(str(args.get("path", "")))
	var path_err := MCPPathsRef.res_path_error(path)
	if not path_err.is_empty():
		return _err(path_err)
	var line := maxi(1, int(args.get("line", 1)))
	_dbg.add_breakpoint(path, line)
	return {"ok": true, "path": path, "line": line}


func _remove_breakpoint(args: Dictionary) -> Dictionary:
	if _dbg == null:
		return _err("Debugger plugin unavailable.")
	var path := MCPPathsRef.normalize_to_res(str(args.get("path", "")))
	var path_err := MCPPathsRef.res_path_error(path)
	if not path_err.is_empty():
		return _err(path_err)
	var line := maxi(1, int(args.get("line", 1)))
	_dbg.remove_breakpoint(path, line)
	return {"ok": true, "path": path, "line": line}


func _clear_breakpoints(_args: Dictionary) -> Dictionary:
	if _dbg == null:
		return _err("Debugger plugin unavailable.")
	_dbg.clear_breakpoints()
	return {"ok": true, "cleared": true}


func _get_debug_break_state(_args: Dictionary) -> Dictionary:
	if _dbg == null:
		return _err("Debugger plugin unavailable.")
	var state := _dbg.get_break_state()
	state["ok"] = true
	return state


func _send_debug_control(msg: String, response_key: String) -> Dictionary:
	if _dbg == null or _dbg.get_active_session() == null:
		return _err("No active debug session.")
	var session := _dbg.get_active_session()
	if not session.is_breaked():
		return _err("The game is not paused. Set a breakpoint or call force_break first.")
	session.send_message(msg, [])
	return {"ok": true, response_key: true}


func _continue_execution(_args: Dictionary) -> Dictionary:
	return _send_debug_control("continue", "running")


func _step_over(_args: Dictionary) -> Dictionary:
	return _send_debug_control("next", "stepped")


func _step_into(_args: Dictionary) -> Dictionary:
	return _send_debug_control("step", "stepped")


func _step_out(_args: Dictionary) -> Dictionary:
	return _send_debug_control("out", "stepped")


func _force_break(_args: Dictionary) -> Dictionary:
	var g := _require_probe()
	if not bool(g.get("ok", false)):
		return g
	_dbg.send_to_probe("godot_mcp:force_break", [])
	return {"ok": true, "requested": true}


func _evaluate_expression(args: Dictionary) -> Dictionary:
	var g := _require_probe()
	if not bool(g.get("ok", false)):
		return g
	var req_id := str(args.get("request_id", "eval"))
	var cached: Variant = _dbg.get_evaluation_result()
	if cached is Dictionary and str((cached as Dictionary).get("request_id", "")) == req_id:
		return {"ok": true, "ready": true, "evaluation": cached}
	if _dbg.get_pending_eval_request() != req_id:
		_dbg.request_evaluation(req_id, str(args.get("expression", "")))
	return {"ok": true, "ready": false, "reason": "eval_pending"}


func _run_commands(args: Dictionary) -> Dictionary:
	var cmds: Variant = args.get("commands", [])
	if typeof(cmds) != TYPE_ARRAY:
		return _err("commands must be an array")
	var stop_on_error := bool(args.get("stop_on_error", true))
	var results: Array = []
	var ok_all := true
	for entry in cmds:
		if typeof(entry) != TYPE_DICTIONARY:
			results.append({"ok": false, "error": "each entry must be {name, arguments}"})
			ok_all = false
			if stop_on_error:
				break
			continue
		var tname := str(entry.get("name", ""))
		if tname == "run_commands":
			results.append({"ok": false, "name": tname, "error": "run_commands cannot be nested"})
			ok_all = false
			if stop_on_error:
				break
			continue
		var reg := _get_registry()
		if reg == null or not bool(reg.call("has_tool", tname)):
			results.append({"ok": false, "name": tname, "error": "unknown tool: %s" % tname})
			ok_all = false
			if stop_on_error:
				break
			continue
		var tool: MCPTool = reg.call("get_tool", tname)
		var r: Dictionary = tool.execute(entry.get("arguments", {}))
		r["name"] = tname
		results.append(r)
		if not bool(r.get("ok", false)):
			ok_all = false
			if stop_on_error:
				break
	return {"ok": true, "ok_all": ok_all, "count": results.size(), "results": results}
