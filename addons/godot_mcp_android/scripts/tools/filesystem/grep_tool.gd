@tool
extends MCPTool

const SKIP_DIRS := [".godot", ".git", "__pycache__"]
const BINARY_EXTS := [
	"png", "jpg", "jpeg", "webp", "bmp", "tga", "svgz",
	"wav", "ogg", "mp3", "glb", "gltf", "bin", "ctex",
	"res", "scn", "import", "uid", "ttf", "otf", "woff",
	"woff2", "zip", "pck", "apk", "so", "dll", "exe",
]


func get_name() -> String:
	return "grep"


func get_description() -> String:
	return "Search file contents in the project using a regex pattern. Accepts a directory OR a single file path."


func get_input_schema() -> Dictionary:
	return {
		"type": "object",
		"properties": {
			"pattern": {"type": "string", "description": "Regex pattern to search for."},
			"path": {"type": "string", "description": "Project-relative or res:// file or directory path. Defaults to res://."},
			"include": {"type": "string", "description": "Optional glob filter(s), comma/pipe separated, e.g. '*.gd' or '*.gd,*.tscn'."},
			"case_sensitive": {"type": "boolean", "description": "Case-sensitive regex match (defaults to true)."},
			"max_results": {"type": "number", "description": "Maximum number of matches to return."},
		},
		"required": ["pattern"],
		"additionalProperties": false,
	}


func execute(arguments: Dictionary) -> Dictionary:
	var pattern := String(arguments.get("pattern", ""))
	if pattern == "":
		return tool_error("pattern is required")

	var search_path := String(arguments.get("path", "")).strip_edges()
	if search_path != "" and not is_safe_project_path(search_path):
		return tool_error("path must stay inside res://")

	var include_raw := String(arguments.get("include", "")).strip_edges()
	var include_globs := _parse_globs(include_raw)
	var case_sensitive := bool(arguments.get("case_sensitive", true))
	var max_results := int(arguments.get("max_results", 200))
	if max_results <= 0:
		max_results = 200

	var compile_pattern := pattern if case_sensitive else ("(?i)" + pattern)
	var reg := RegEx.new()
	var error := reg.compile(compile_pattern)
	if error != OK:
		return tool_error("invalid regex pattern: %s" % pattern)

	var root := "res://"
	if search_path != "":
		var normalized := normalize_project_path(search_path)
		if normalized != "." and normalized != "":
			root = "res://%s" % normalized

	var matches: Array = []
	var stats := {"files_searched": 0}

	# Support passing a single file path directly (previously returned empty!).
	if root != "res://" and FileAccess.file_exists(root):
		_search_file(root, reg, max_results, matches, stats)
	else:
		_search_dir(root, reg, include_globs, max_results, matches, stats)

	return {
		"ok": true,
		"pattern": pattern,
		"path": root,
		"files_searched": stats["files_searched"],
		"matches": matches,
		"truncated": matches.size() >= max_results,
	}


func _parse_globs(raw: String) -> Array[String]:
	var globs: Array[String] = []
	if raw.is_empty():
		return globs
	var normalized := raw.replace("|", ",").replace(";", ",")
	for part in normalized.split(","):
		var g := String(part).strip_edges().to_lower()
		if not g.is_empty():
			globs.append(g)
	return globs


func _matches_globs(file_name: String, globs: Array[String]) -> bool:
	if globs.is_empty():
		return not BINARY_EXTS.has(file_name.get_extension().to_lower())
	var lower_name := file_name.to_lower()
	for g in globs:
		if lower_name.match(g):
			return true
	return false


func _search_dir(dir_path: String, regex: RegEx, include_globs: Array[String], max_results: int, matches: Array, stats: Dictionary) -> void:
	if matches.size() >= max_results:
		return

	var dir := DirAccess.open(dir_path)
	if dir == null:
		return

	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if matches.size() >= max_results:
			break
		if name == "." or name == "..":
			name = dir.get_next()
			continue

		var child_path := dir_path.path_join(name)
		if dir.current_is_dir():
			if not SKIP_DIRS.has(name):
				_search_dir(child_path, regex, include_globs, max_results, matches, stats)
		else:
			if _matches_globs(name, include_globs):
				_search_file(child_path, regex, max_results, matches, stats)

		name = dir.get_next()

	dir.list_dir_end()


func _search_file(file_path: String, regex: RegEx, max_results: int, matches: Array, stats: Dictionary) -> void:
	var file := FileAccess.open(file_path, FileAccess.READ)
	if file == null:
		return
	stats["files_searched"] = int(stats["files_searched"]) + 1
	var line_number := 1
	while not file.eof_reached():
		if matches.size() >= max_results:
			break
		var line := file.get_line().trim_suffix("\r")
		var result := regex.search(line)
		if result != null:
			matches.append({
				"path": file_path,
				"line": line_number,
				"text": line,
			})
		line_number += 1
	file.close()