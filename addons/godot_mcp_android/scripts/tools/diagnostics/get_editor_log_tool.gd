@tool
extends MCPTool

const DEFAULT_MAX_LINES := 120


func get_name() -> String:
	return "get_editor_log"


func get_description() -> String:
	return "Return recent lines from the Godot user log file when available."


func get_input_schema() -> Dictionary:
	return {
		"type": "object",
		"properties": {
			"max_lines": {"type": "number", "description": "Maximum number of recent lines to return."},
		},
		"additionalProperties": false,
	}


func execute(arguments: Dictionary) -> Dictionary:
	var max_lines := int(arguments.get("max_lines", DEFAULT_MAX_LINES))
	if max_lines <= 0:
		max_lines = DEFAULT_MAX_LINES

	var log_path := _find_latest_log_path()
	if log_path == "":
		var file_log_enabled := bool(ProjectSettings.get_setting("debug/file_logging/enable_file_logging", false))
		return {
			"ok": false,
			"error": "No Godot log file found. File logging is %s on this Android project. Enable Project Settings -> Debug -> File Logging -> Enable File Logging, or use get_game_output / validate_gdscript." % ("enabled (no file written yet)" if file_log_enabled else "disabled"),
			"file_logging_enabled": file_log_enabled,
			"user_data_dir": OS.get_user_data_dir(),
		}

	var file := FileAccess.open(log_path, FileAccess.READ)
	if file == null:
		return tool_error("failed to open log file: %s" % error_string(FileAccess.get_open_error()))

	var lines: Array[String] = []
	while not file.eof_reached():
		var line := file.get_line()
		lines.append(line)
		if lines.size() > max_lines:
			lines.pop_front()
	file.close()

	return {
		"ok": true,
		"path": log_path,
		"lines": lines,
	}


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
