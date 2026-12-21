@tool
extends MCPTool

const MCPLiveLoggerRef := preload("../../runtime/mcp_live_logger.gd")
const DEFAULT_MAX_LINES := 120


func get_name() -> String:
	return "get_editor_log"


func get_description() -> String:
	return "Return live Godot editor logs, prints, warnings, errors, script errors, and shader errors (works on Android even with File Logging disabled). Falls back to or supplements with user://logs/*.log when present."


func get_input_schema() -> Dictionary:
	return {
		"type": "object",
		"properties": {
			"max_lines": {"type": "number", "description": "Maximum number of recent entries to return (default 120, max 400)."},
			"level": {
				"type": "string",
				"enum": ["all", "errors", "warnings", "errors_and_warnings", "info"],
				"description": "Filter entries by severity level (default: all).",
			},
			"since_seq": {"type": "number", "description": "Return only live entries with seq greater than this value."},
			"clear": {"type": "boolean", "description": "Clear the live in-memory editor log buffer."},
		},
		"additionalProperties": false,
	}


func execute(arguments: Dictionary) -> Dictionary:
	if bool(arguments.get("clear", false)):
		var cleared := MCPLiveLoggerRef.clear()
		var after_stats := MCPLiveLoggerRef.get_stats()
		return {
			"ok": true,
			"cleared": cleared,
			"source": "live_logger",
			"live_logger_active": bool(after_stats.get("active", false)),
			"next_seq": int(after_stats.get("next_seq", 0)),
			"count": 0,
			"errors": 0,
			"warnings": 0,
			"lines": [],
			"entries": [],
		}

	var max_lines := int(arguments.get("max_lines", DEFAULT_MAX_LINES))
	if max_lines <= 0:
		max_lines = DEFAULT_MAX_LINES
	max_lines = mini(max_lines, MCPLiveLoggerRef.MAX_ENTRIES)

	var level_filter := str(arguments.get("level", "all")).strip_edges().to_lower()
	if level_filter.is_empty():
		level_filter = "all"
	var since_seq := maxi(0, int(arguments.get("since_seq", 0)))

	var stats := MCPLiveLoggerRef.get_stats()
	var live_entries: Array[Dictionary] = MCPLiveLoggerRef.get_entries(max_lines, level_filter, since_seq)
	var lines: Array[String] = []
	var err_count := 0
	var warn_count := 0
	for entry in live_entries:
		lines.append(MCPLiveLoggerRef.format_entry(entry))
		var lvl := str(entry.get("level", "info"))
		if lvl == "error" or lvl == "script_error" or lvl == "shader_error" or lvl == "stderr":
			err_count += 1
		elif lvl == "warning":
			warn_count += 1

	var file_log_enabled := bool(ProjectSettings.get_setting("debug/file_logging/enable_file_logging", false))
	var log_path := ""
	var source := "live_logger"

	# Supplement with disk log file when available and caller is not polling since_seq.
	if since_seq == 0 and lines.size() < max_lines:
		log_path = _find_latest_log_path()
		if not log_path.is_empty():
			var file_lines := _read_file_tail(log_path, max_lines - lines.size(), level_filter)
			if not file_lines.is_empty():
				if lines.is_empty():
					lines = file_lines
					source = "file"
				else:
					var combined: Array[String] = []
					combined.append_array(file_lines)
					combined.append_array(lines)
					if combined.size() > max_lines:
						combined = combined.slice(combined.size() - max_lines)
					lines = combined
					source = "live_logger+file"

	var result: Dictionary = {
		"ok": true,
		"source": source,
		"live_logger_active": bool(stats.get("active", false)),
		"level": level_filter,
		"count": lines.size(),
		"total_buffered": int(stats.get("total_buffered", 0)),
		"next_seq": int(stats.get("next_seq", 0)),
		"errors": err_count,
		"warnings": warn_count,
		"total_errors_buffered": int(stats.get("errors", 0)),
		"total_warnings_buffered": int(stats.get("warnings", 0)),
		"file_logging_enabled": file_log_enabled,
		"lines": lines,
		"entries": live_entries,
	}
	if not log_path.is_empty():
		result["path"] = log_path
	if lines.is_empty():
		result["note"] = "Live logger is active; no matching messages recorded since plugin load." if bool(stats.get("active", false)) else "No log messages available."
	return result


func _read_file_tail(log_path: String, max_lines: int, level_filter: String) -> Array[String]:
	var file := FileAccess.open(log_path, FileAccess.READ)
	if file == null:
		return []
	var out: Array[String] = []
	while not file.eof_reached():
		var line := file.get_line().strip_edges(false, true)
		if line.is_empty():
			continue
		if not _file_line_matches(line, level_filter):
			continue
		out.append(line)
		if out.size() > max_lines:
			out.pop_front()
	file.close()
	return out


func _file_line_matches(line: String, level_filter: String) -> bool:
	var low := line.to_lower()
	match level_filter:
		"", "all":
			return true
		"errors", "error":
			return low.contains("error") or low.contains("script error") or low.contains("shader error")
		"warnings", "warning":
			return low.contains("warning") or low.begins_with("warn")
		"errors_and_warnings", "problems", "issues":
			return low.contains("error") or low.contains("warning") or low.begins_with("warn")
		"info", "print", "stdout":
			return not low.contains("error") and not low.contains("warning")
		_:
			return true


func _find_latest_log_path() -> String:
	var configured := String(ProjectSettings.get_setting("debug/file_logging/log_path", "")).strip_edges()
	if not configured.is_empty() and FileAccess.file_exists(configured):
		return configured

	var candidates: Array[String] = ["user://logs"]
	var abs_logs := OS.get_user_data_dir().path_join("logs")
	if not abs_logs.is_empty():
		candidates.append(abs_logs)

	var latest_path := ""
	var latest_modified := 0
	for logs_dir in candidates:
		var dir := DirAccess.open(logs_dir)
		if dir == null:
			continue
		dir.list_dir_begin()
		var name := dir.get_next()
		while name != "":
			if not dir.current_is_dir() and name.get_extension().to_lower() == "log":
				var path := logs_dir.path_join(name)
				var modified := FileAccess.get_modified_time(path)
				if modified >= latest_modified:
					latest_modified = modified
					latest_path = path
			name = dir.get_next()
		dir.list_dir_end()
	return latest_path
