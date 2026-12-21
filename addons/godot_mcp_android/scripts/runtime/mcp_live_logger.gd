@tool
class_name MCPLiveLogger
extends Logger
## Thread-safe Godot 4.5+ in-memory Logger for the editor process.
## Captures live prints, stderr, warnings, engine errors, GDScript errors,
## and shader errors even when Android File Logging is disabled.
##
## SAFETY: Never call print(), printerr(), push_error(), or push_warning()
## inside _log_message() or _log_error() to prevent infinite recursion.

const MAX_ENTRIES := 400
const MAX_MESSAGE_LEN := 1200
const MAX_BACKTRACE_LEN := 400

static var _mutex: Mutex = null
static var _entries: Array[Dictionary] = []
static var _seq: int = 0
static var _active: bool = false


static func _ensure_mutex() -> Mutex:
	if _mutex == null:
		_mutex = Mutex.new()
	return _mutex


static func mark_active(active: bool) -> void:
	var m := _ensure_mutex()
	m.lock()
	_active = active
	m.unlock()


static func is_active() -> bool:
	var m := _ensure_mutex()
	m.lock()
	var val := _active
	m.unlock()
	return val


static func _error_type_to_level(error_type: int) -> String:
	match error_type:
		Logger.ERROR_TYPE_WARNING:
			return "warning"
		Logger.ERROR_TYPE_SCRIPT:
			return "script_error"
		Logger.ERROR_TYPE_SHADER:
			return "shader_error"
		_:
			return "error"


static func _is_error_level(level: String) -> bool:
	return level == "error" or level == "script_error" or level == "shader_error" or level == "stderr"


static func _matches_filter(level: String, level_filter: String) -> bool:
	match level_filter:
		"", "all":
			return true
		"errors", "error":
			return _is_error_level(level)
		"warnings", "warning":
			return level == "warning"
		"errors_and_warnings", "problems", "issues":
			return _is_error_level(level) or level == "warning"
		"info", "print", "stdout":
			return level == "info"
		_:
			return true


static func _append_entry(entry: Dictionary) -> void:
	var m := _ensure_mutex()
	m.lock()
	_seq += 1
	entry["seq"] = _seq
	_entries.append(entry)
	while _entries.size() > MAX_ENTRIES:
		_entries.pop_front()
	m.unlock()


static func _now_hms() -> String:
	var t: Dictionary = Time.get_time_dict_from_system()
	return "%02d:%02d:%02d" % [int(t.get("hour", 0)), int(t.get("minute", 0)), int(t.get("second", 0))]


func _log_message(message: String, error: bool) -> void:
	var cleaned := message.strip_edges(false, true)
	if cleaned.is_empty():
		return
	var level := "stderr" if error else "info"
	var text := cleaned.left(MAX_MESSAGE_LEN)
	_append_entry({
		"time": _now_hms(),
		"level": level,
		"text": text,
	})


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
	var level := _error_type_to_level(error_type)
	var detail := rationale.strip_edges()
	if detail.is_empty():
		detail = code.strip_edges()
	elif not code.strip_edges().is_empty() and code.strip_edges() != detail:
		detail = detail + " (" + code.strip_edges() + ")"
	detail = detail.left(MAX_MESSAGE_LEN)

	var loc := ""
	if not file.is_empty():
		loc = file
		if line > 0:
			loc += ":%d" % line
	if not function.is_empty():
		if loc.is_empty():
			loc = function
		else:
			loc += " in " + function

	var text := detail if loc.is_empty() else ("%s — %s" % [loc, detail])

	var bt_text := ""
	for bt in script_backtraces:
		if bt != null and not bt.is_empty():
			bt_text = bt.format(0, 2).strip_edges().left(MAX_BACKTRACE_LEN)
			if not bt_text.is_empty():
				break

	var entry: Dictionary = {
		"time": _now_hms(),
		"level": level,
		"text": text,
		"file": file,
		"line": line,
		"function": function,
		"code": code.left(300),
		"rationale": rationale.left(600),
	}
	if not bt_text.is_empty():
		entry["backtrace"] = bt_text

	_append_entry(entry)


static func get_entries(max_lines: int = 120, level_filter: String = "all", since_seq: int = 0) -> Array[Dictionary]:
	var limit := maxi(1, mini(max_lines, MAX_ENTRIES))
	var filt := level_filter.strip_edges().to_lower()
	var m := _ensure_mutex()
	m.lock()
	var matched: Array[Dictionary] = []
	for raw in _entries:
		var seq := int(raw.get("seq", 0))
		if seq <= since_seq:
			continue
		var level := str(raw.get("level", "info"))
		if _matches_filter(level, filt):
			matched.append(raw.duplicate())
	m.unlock()
	if matched.size() > limit:
		matched = matched.slice(matched.size() - limit)
	return matched


static func get_stats() -> Dictionary:
	var m := _ensure_mutex()
	m.lock()
	var err_count := 0
	var warn_count := 0
	var total := _entries.size()
	var next_seq := _seq
	var active := _active
	for raw in _entries:
		var level := str(raw.get("level", "info"))
		if _is_error_level(level):
			err_count += 1
		elif level == "warning":
			warn_count += 1
	m.unlock()
	return {
		"active": active,
		"total_buffered": total,
		"next_seq": next_seq,
		"errors": err_count,
		"warnings": warn_count,
	}


static func format_entry(entry: Dictionary) -> String:
	var level := str(entry.get("level", "info")).to_upper()
	var t := str(entry.get("time", ""))
	var text := str(entry.get("text", ""))
	var prefix := ("[%s] [%s] " % [t, level]) if not t.is_empty() else ("[%s] " % level)
	var line := prefix + text
	var bt := str(entry.get("backtrace", "")).strip_edges()
	if not bt.is_empty():
		line += "\n  " + bt.replace("\n", "\n  ")
	return line


static func clear() -> int:
	var m := _ensure_mutex()
	m.lock()
	var cleared := _entries.size()
	_entries.clear()
	m.unlock()
	return cleared
