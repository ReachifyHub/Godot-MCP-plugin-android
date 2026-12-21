@tool
extends MCPTool

const DEFAULT_MAX_RESULTS := 200
const SKIP_DIRS := [".godot", ".git", "__pycache__"]


func get_name() -> String:
	return "list_files"


func get_description() -> String:
	return "List files and directories under a project-relative or res:// path. Skips .godot/.git caches by default and gracefully skips unreadable subdirectories on Android."


func get_input_schema() -> Dictionary:
	return {
		"type": "object",
		"properties": {
			"path": {"type": "string", "description": "Project-relative path or res:// path. Defaults to project root (res://)."},
			"recursive": {"type": "boolean", "description": "Whether to recurse into subdirectories (default false)."},
			"max_results": {"type": "number", "description": "Maximum number of entries to return (default 200, max 2000)."},
			"include": {"type": "string", "description": "Optional glob filter(s), comma/pipe separated, e.g. '*.gd' or '*.gd,*.tscn'."},
			"include_hidden": {"type": "boolean", "description": "Include hidden files/directories such as .godot (default false)."},
			"skip_addons": {"type": "boolean", "description": "Skip the res://addons/ directory when listing recursively (default false)."},
		},
		"additionalProperties": false,
	}


func execute(arguments: Dictionary) -> Dictionary:
	var raw_path := ""
	for k in ["path", "dir", "directory", "folder"]:
		if arguments.has(k) and not str(arguments.get(k, "")).strip_edges().is_empty():
			raw_path = str(arguments.get(k, "")).strip_edges()
			break
	if raw_path.is_empty():
		raw_path = "."

	# Normalize common root aliases AI models emit ("/", "res:///", "./").
	if raw_path == "/" or raw_path == "./" or raw_path == "res:///":
		raw_path = "res://"

	if not is_safe_project_path(raw_path):
		return tool_error("path must stay inside res://")

	var max_results := int(arguments.get("max_results", DEFAULT_MAX_RESULTS))
	if max_results <= 0:
		max_results = DEFAULT_MAX_RESULTS
	max_results = mini(max_results, 2000)

	var recursive := bool(arguments.get("recursive", false))
	var include_hidden := bool(arguments.get("include_hidden", false))
	var skip_addons := bool(arguments.get("skip_addons", false))
	var include_globs := _parse_globs(str(arguments.get("include", "")))

	var normalized := normalize_project_path(raw_path)
	var root := "res://" if normalized == "." or normalized == "" else "res://%s" % normalized

	# If caller passed a single file path directly, return it cleanly instead of ERR_CANT_OPEN.
	if root != "res://" and FileAccess.file_exists(root):
		return {
			"ok": true,
			"path": root,
			"count": 1,
			"entries": [{
				"path": root,
				"name": root.get_file(),
				"type": "file",
			}],
			"truncated": false,
		}

	var entries: Array = []
	var skipped_dirs: Array[String] = []
	var visited: Dictionary = {}
	var error := _list_dir(root, recursive, include_hidden, skip_addons, include_globs, max_results, entries, skipped_dirs, visited)
	if error != OK and entries.is_empty():
		# Last-resort fallback: enumerate via EditorFileSystem if DirAccess failed on root on Android.
		if editor_interface != null:
			var efs := editor_interface.get_resource_filesystem()
			if efs != null and efs.get_filesystem() != null:
				_collect_from_efs(efs.get_filesystem(), root, recursive, skip_addons, include_globs, max_results, entries)
				if not entries.is_empty():
					return {
						"ok": true,
						"path": root,
						"source": "editor_filesystem",
						"count": entries.size(),
						"entries": entries,
						"truncated": entries.size() >= max_results,
					}
		return tool_error("failed to list files in '%s': %s" % [root, error_string(error)])

	var out: Dictionary = {
		"ok": true,
		"path": root,
		"source": "dir_access",
		"count": entries.size(),
		"entries": entries,
		"truncated": entries.size() >= max_results,
	}
	if not skipped_dirs.is_empty():
		out["skipped_dirs"] = skipped_dirs
	if entries.is_empty():
		out["note"] = "Directory is empty or no entries matched the filter."
	return out


func _list_dir(
	path: String,
	recursive: bool,
	include_hidden: bool,
	skip_addons: bool,
	include_globs: Array[String],
	max_results: int,
	entries: Array,
	skipped_dirs: Array[String],
	visited: Dictionary,
) -> Error:
	if entries.size() >= max_results:
		return OK

	var key := path.rstrip("/")
	if key.is_empty():
		key = "res://"
	if visited.has(key):
		return OK
	visited[key] = true

	var dir := DirAccess.open(path)
	var open_err := DirAccess.get_open_error() if dir == null else OK
	if dir == null:
		# Fallback to globalized OS path in case Android DirAccess quirks on res://.
		var abs_path := ProjectSettings.globalize_path(path)
		if not abs_path.is_empty():
			dir = DirAccess.open(abs_path)
			open_err = DirAccess.get_open_error() if dir == null else OK
	if dir == null:
		return open_err if open_err != OK else ERR_CANT_OPEN

	dir.include_navigational = false
	dir.include_hidden = include_hidden

	var list_err := dir.list_dir_begin()
	if list_err != OK:
		return list_err

	var dir_names: Array[String] = []
	var file_names: Array[String] = []
	var name := dir.get_next()
	while name != "":
		if name == "." or name == "..":
			name = dir.get_next()
			continue
		var is_directory := dir.current_is_dir()
		if is_directory:
			if not include_hidden and (SKIP_DIRS.has(name) or name.begins_with(".")):
				name = dir.get_next()
				continue
			if skip_addons and path == "res://" and name == "addons":
				name = dir.get_next()
				continue
			dir_names.append(name)
		else:
			if not include_hidden and name.begins_with("."):
				name = dir.get_next()
				continue
			file_names.append(name)
		name = dir.get_next()
	dir.list_dir_end()

	dir_names.sort()
	file_names.sort()

	for dname in dir_names:
		if entries.size() >= max_results:
			break
		var child_path := _join_res(path, dname)
		if include_globs.is_empty():
			entries.append({
				"path": child_path,
				"name": dname,
				"type": "directory",
			})
		if recursive:
			var sub_err := _list_dir(child_path, true, include_hidden, skip_addons, include_globs, max_results, entries, skipped_dirs, visited)
			if sub_err != OK:
				skipped_dirs.append("%s (%s)" % [child_path, error_string(sub_err)])

	for fname in file_names:
		if entries.size() >= max_results:
			break
		if not _matches_globs(fname, include_globs):
			continue
		entries.append({
			"path": _join_res(path, fname),
			"name": fname,
			"type": "file",
		})

	return OK


func _collect_from_efs(
	efs_dir: EditorFileSystemDirectory,
	root_prefix: String,
	recursive: bool,
	skip_addons: bool,
	include_globs: Array[String],
	max_results: int,
	entries: Array,
) -> void:
	if efs_dir == null or entries.size() >= max_results:
		return
	var dir_path := efs_dir.get_path()
	if skip_addons and dir_path.begins_with("res://addons"):
		return
	var norm_root := root_prefix.rstrip("/")
	if norm_root.is_empty():
		norm_root = "res://"
	var in_target := (norm_root == "res://") or (dir_path.rstrip("/") == norm_root) or dir_path.begins_with(norm_root + "/")
	if in_target:
		for i in range(efs_dir.get_subdir_count()):
			if entries.size() >= max_results:
				break
			var sub := efs_dir.get_subdir(i)
			if sub == null:
				continue
			var sname := sub.get_name()
			if SKIP_DIRS.has(sname) or sname.begins_with("."):
				continue
			if skip_addons and dir_path == "res://" and sname == "addons":
				continue
			var spath := sub.get_path().rstrip("/")
			if include_globs.is_empty() and (recursive or dir_path.rstrip("/") == norm_root):
				entries.append({"path": spath, "name": sname, "type": "directory"})
		if recursive or dir_path.rstrip("/") == norm_root:
			for i in range(efs_dir.get_file_count()):
				if entries.size() >= max_results:
					break
				var fname := efs_dir.get_file(i)
				if not _matches_globs(fname, include_globs):
					continue
				entries.append({
					"path": efs_dir.get_file_path(i),
					"name": fname,
					"type": "file",
				})
	if recursive or not in_target:
		for i in range(efs_dir.get_subdir_count()):
			if entries.size() >= max_results:
				break
			var sub := efs_dir.get_subdir(i)
			if sub != null and not SKIP_DIRS.has(sub.get_name()):
				_collect_from_efs(sub, root_prefix, recursive, skip_addons, include_globs, max_results, entries)


func _join_res(base: String, child: String) -> String:
	if base == "res://" or base == "res:///":
		return "res://" + child
	return base.rstrip("/") + "/" + child


func _parse_globs(raw: String) -> Array[String]:
	var globs: Array[String] = []
	var trimmed := raw.strip_edges()
	if trimmed.is_empty():
		return globs
	var normalized := trimmed.replace("|", ",").replace(";", ",")
	for part in normalized.split(","):
		var g := String(part).strip_edges().to_lower()
		if not g.is_empty():
			globs.append(g)
	return globs


func _matches_globs(file_name: String, globs: Array[String]) -> bool:
	if globs.is_empty():
		return true
	var lower_name := file_name.to_lower()
	for g in globs:
		if lower_name.match(g):
			return true
	return false
