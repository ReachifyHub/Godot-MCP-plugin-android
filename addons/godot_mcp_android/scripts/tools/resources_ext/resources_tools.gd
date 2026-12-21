@tool
class_name MCPResourcesExtTools
extends RefCounted
## Resources, autoloads, project settings, filesystem tree, search, UID lookup,
## dependency inspection, and project validation/scaffold tools.

const GenericTool := preload("../../protocol/mcp_generic_tool.gd")
const MCPPathsRef := preload("../../protocol/mcp_paths.gd")
const Coerce := preload("../../protocol/mcp_type_coerce.gd")


static func create_tools(ei: EditorInterface, plugin: EditorPlugin = null) -> Array[MCPTool]:
	var p := MCPResourcesExtTools.new(ei, plugin)
	var tools: Array[MCPTool] = []

	tools.append(GenericTool.new(ei, "create_resource", "Create a new .tres/.res resource of any instantiable Resource class.", {
		"type": "object",
		"properties": {
			"resource_path": {"type": "string"},
			"type": {"type": "string"},
			"properties": {"type": "object"},
		},
		"required": ["resource_path", "type"],
		"additionalProperties": false,
	}, p._create_resource, "resources_edit"))

	tools.append(GenericTool.new(ei, "read_resource", "Load a .tres/.res resource and return its class, script, and properties.", {
		"type": "object",
		"properties": {"resource_path": {"type": "string"}},
		"required": ["resource_path"],
		"additionalProperties": false,
	}, p._read_resource, "resources_edit"))

	tools.append(GenericTool.new(ei, "set_resource_property", "Set and save a property on a .tres/.res resource file.", {
		"type": "object",
		"properties": {
			"resource_path": {"type": "string"},
			"property": {"type": "string"},
			"value": {},
		},
		"required": ["resource_path", "property", "value"],
		"additionalProperties": false,
	}, p._set_resource_property, "resources_edit"))

	tools.append(GenericTool.new(ei, "register_autoload", "Register an autoload singleton in ProjectSettings.", {
		"type": "object",
		"properties": {"name": {"type": "string"}, "path": {"type": "string"}},
		"required": ["name", "path"],
		"additionalProperties": false,
	}, p._register_autoload, "resources_edit"))

	tools.append(GenericTool.new(ei, "unregister_autoload", "Remove an autoload singleton from ProjectSettings (requires confirm=true).", {
		"type": "object",
		"properties": {"name": {"type": "string"}, "confirm": {"type": "boolean"}},
		"required": ["name", "confirm"],
		"additionalProperties": false,
	}, p._unregister_autoload, "resources_edit"))

	tools.append(GenericTool.new(ei, "list_autoloads", "List all configured autoload singletons in ProjectSettings.", {
		"type": "object",
		"properties": {},
		"additionalProperties": false,
	}, p._list_autoloads, "project"))

	tools.append(GenericTool.new(ei, "get_setting", "Read a ProjectSettings key (e.g. application/config/name).", {
		"type": "object",
		"properties": {"key": {"type": "string"}},
		"required": ["key"],
		"additionalProperties": false,
	}, p._get_setting, "project"))

	tools.append(GenericTool.new(ei, "set_setting", "Write and persist a ProjectSettings key to project.godot.", {
		"type": "object",
		"properties": {"key": {"type": "string"}, "value": {}},
		"required": ["key", "value"],
		"additionalProperties": false,
	}, p._set_setting, "project"))

	tools.append(GenericTool.new(ei, "move_resource_file", "Move or rename a file inside res://.", {
		"type": "object",
		"properties": {"from_path": {"type": "string"}, "to_path": {"type": "string"}},
		"required": ["from_path", "to_path"],
		"additionalProperties": false,
	}, p._move_resource_file, "project"))

	tools.append(GenericTool.new(ei, "delete_resource_file", "Delete a file inside res:// (requires confirm=true).", {
		"type": "object",
		"properties": {"path": {"type": "string"}, "confirm": {"type": "boolean"}},
		"required": ["path", "confirm"],
		"additionalProperties": false,
	}, p._delete_resource_file, "project"))

	tools.append(GenericTool.new(ei, "path_to_uid", "Convert a res:// path to its uid:// text identifier.", {
		"type": "object",
		"properties": {"path": {"type": "string"}},
		"required": ["path"],
		"additionalProperties": false,
	}, p._path_to_uid, "project"))

	tools.append(GenericTool.new(ei, "uid_to_path", "Resolve a uid:// identifier back to its res:// resource path.", {
		"type": "object",
		"properties": {"uid": {"type": "string"}},
		"required": ["uid"],
		"additionalProperties": false,
	}, p._uid_to_path, "project"))

	tools.append(GenericTool.new(ei, "get_dependencies", "Return ResourceLoader dependencies for a scene or resource.", {
		"type": "object",
		"properties": {"path": {"type": "string"}},
		"required": ["path"],
		"additionalProperties": false,
	}, p._get_dependencies, "batch"))

	tools.append(GenericTool.new(ei, "get_filesystem_tree", "Return a nested directory tree of files under res://.", {
		"type": "object",
		"properties": {
			"path": {"type": "string"},
			"max_depth": {"type": "number"},
		},
		"additionalProperties": false,
	}, p._get_filesystem_tree, "project"))

	tools.append(GenericTool.new(ei, "search_files", "Search project filenames containing a substring or matching a glob.", {
		"type": "object",
		"properties": {
			"query": {"type": "string"},
			"path": {"type": "string"},
			"max_results": {"type": "number"},
		},
		"required": ["query"],
		"additionalProperties": false,
	}, p._search_files, "project"))

	tools.append(GenericTool.new(ei, "validate_project", "Validate project.godot main_scene, autoloads, and all .tscn/.tres references.", {
		"type": "object",
		"properties": {"max_files": {"type": "number"}},
		"additionalProperties": false,
	}, p._validate_project, "analysis"))

	tools.append(GenericTool.new(ei, "scaffold_project", "Create standard Godot folders (scenes, scripts, assets, resources, audio).", {
		"type": "object",
		"properties": {
			"directories": {"type": "array", "description": "Optional list of res:// subdirectories to create."},
		},
		"additionalProperties": false,
	}, p._scaffold_project, "project_scaffold"))

	return tools


var _ei: EditorInterface
var _plugin: EditorPlugin


func _init(p_ei: EditorInterface, p_plugin: EditorPlugin) -> void:
	_ei = p_ei
	_plugin = p_plugin


func _err(msg: String) -> Dictionary:
	return {"ok": false, "error": msg}


func _create_resource(args: Dictionary) -> Dictionary:
	var path := MCPPathsRef.normalize_to_res(str(args.get("resource_path", "")))
	var path_err := MCPPathsRef.res_path_error(path)
	if not path_err.is_empty():
		return _err(path_err)
	if not path.ends_with(".tres") and not path.ends_with(".res"):
		return _err("resource_path must end with .tres or .res")
	var res_type := str(args.get("type", ""))
	if res_type.is_empty() or not ClassDB.class_exists(res_type) or not ClassDB.can_instantiate(res_type):
		return _err("Unknown or non-instantiable Resource class: %s" % res_type)
	var inst: Variant = ClassDB.instantiate(res_type)
	if not (inst is Resource):
		if inst != null and not (inst is RefCounted):
			inst.free()
		return _err("'%s' is not a Resource." % res_type)
	var res := inst as Resource
	var props: Variant = args.get("properties", {})
	if props is Dictionary:
		for k in props:
			var ptype := -1
			for info in res.get_property_list():
				if str(info.get("name", "")) == str(k):
					ptype = int(info.get("type", TYPE_NIL))
					break
			if ptype != -1:
				if ptype == TYPE_OBJECT:
					var obj_r := Coerce.object_from_json(props[k])
					if bool(obj_r.get("ok", false)):
						res.set(str(k), obj_r["value"])
				else:
					res.set(str(k), Coerce.from_json(props[k], ptype))
	var base_abs := ProjectSettings.globalize_path(path.get_base_dir())
	if not DirAccess.dir_exists_absolute(base_abs):
		DirAccess.make_dir_recursive_absolute(base_abs)
	var err := ResourceSaver.save(res, path)
	if err != OK:
		return _err("Failed to save resource: %s" % error_string(err))
	_ei.get_resource_filesystem().update_file(path)
	return {"ok": true, "resource_path": path, "type": res.get_class(), "created": true}


func _read_resource(args: Dictionary) -> Dictionary:
	var path := MCPPathsRef.normalize_to_res(str(args.get("resource_path", "")))
	var path_err := MCPPathsRef.res_path_error(path)
	if not path_err.is_empty():
		return _err(path_err)
	if not ResourceLoader.exists(path):
		return _err("Resource not found: %s" % path)
	var res: Variant = ResourceLoader.load(path)
	if res == null:
		return _err("Failed to load resource: %s" % path)
	var props: Dictionary = {}
	for info in res.get_property_list():
		if (int(info.get("usage", 0)) & PROPERTY_USAGE_STORAGE) == 0:
			continue
		var pname := str(info.get("name", ""))
		if pname.is_empty():
			continue
		props[pname] = Coerce.to_json(res.get(pname))
	return {"ok": true, "resource_path": path, "type": res.get_class(), "properties": props}


func _set_resource_property(args: Dictionary) -> Dictionary:
	var path := MCPPathsRef.normalize_to_res(str(args.get("resource_path", "")))
	var path_err := MCPPathsRef.res_path_error(path)
	if not path_err.is_empty():
		return _err(path_err)
	if not ResourceLoader.exists(path):
		return _err("Resource not found: %s" % path)
	var res: Variant = ResourceLoader.load(path)
	if res == null:
		return _err("Failed to load resource: %s" % path)
	var prop := str(args.get("property", ""))
	var ptype := -1
	for info in res.get_property_list():
		if str(info.get("name", "")) == prop:
			ptype = int(info.get("type", TYPE_NIL))
			break
	if ptype == -1:
		return _err("Resource has no property '%s'" % prop)
	if ptype == TYPE_OBJECT:
		var obj_r := Coerce.object_from_json(args.get("value"))
		if not bool(obj_r.get("ok", false)):
			return _err(str(obj_r.get("error", "Invalid object property value")))
		res.set(prop, obj_r["value"])
	else:
		res.set(prop, Coerce.from_json(args.get("value"), ptype))
	var err := ResourceSaver.save(res, path)
	if err != OK:
		return _err("Failed to save resource: %s" % error_string(err))
	_ei.get_resource_filesystem().update_file(path)
	return {"ok": true, "resource_path": path, "property": prop, "value": Coerce.to_json(res.get(prop))}


func _register_autoload(args: Dictionary) -> Dictionary:
	var name := str(args.get("name", "")).strip_edges()
	var path := MCPPathsRef.normalize_to_res(str(args.get("path", "")))
	var path_err := MCPPathsRef.res_path_error(path)
	if name.is_empty():
		return _err("name is required")
	if not path_err.is_empty():
		return _err(path_err)
	if not FileAccess.file_exists(path):
		return _err("Autoload target file not found: %s" % path)
	if _plugin != null:
		_plugin.add_autoload_singleton(name, path)
	else:
		ProjectSettings.set_setting("autoload/" + name, "*" + path)
		ProjectSettings.save()
	return {"ok": true, "name": name, "path": path, "registered": true}


func _unregister_autoload(args: Dictionary) -> Dictionary:
	if not bool(args.get("confirm", false)):
		return _err("Unregistering an autoload requires confirm=true.")
	var name := str(args.get("name", "")).strip_edges()
	if name.is_empty():
		return _err("name is required")
	if not ProjectSettings.has_setting("autoload/" + name):
		return _err("Autoload not found: %s" % name)
	if _plugin != null:
		_plugin.remove_autoload_singleton(name)
	else:
		ProjectSettings.set_setting("autoload/" + name, null)
		ProjectSettings.save()
	return {"ok": true, "name": name, "removed": true}


func _list_autoloads(_args: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for entry in ProjectSettings.get_property_list():
		var k := str(entry.get("name", ""))
		if k.begins_with("autoload/"):
			out[k.trim_prefix("autoload/")] = str(ProjectSettings.get_setting(k, ""))
	return {"ok": true, "autoloads": out}


func _get_setting(args: Dictionary) -> Dictionary:
	var key := str(args.get("key", ""))
	if key.is_empty():
		return _err("key is required")
	if not ProjectSettings.has_setting(key):
		return _err("ProjectSettings key not found: %s" % key)
	return {"ok": true, "key": key, "value": Coerce.to_json(ProjectSettings.get_setting(key))}


func _set_setting(args: Dictionary) -> Dictionary:
	var key := str(args.get("key", ""))
	if key.is_empty():
		return _err("key is required")
	var val: Variant = args.get("value")
	ProjectSettings.set_setting(key, val)
	var err := ProjectSettings.save()
	if err != OK:
		return _err("Failed to save project.godot: %s" % error_string(err))
	return {"ok": true, "key": key, "value": Coerce.to_json(ProjectSettings.get_setting(key))}


func _move_resource_file(args: Dictionary) -> Dictionary:
	var from_p := MCPPathsRef.normalize_to_res(str(args.get("from_path", "")))
	var to_p := MCPPathsRef.normalize_to_res(str(args.get("to_path", "")))
	var e1 := MCPPathsRef.res_path_error(from_p)
	var e2 := MCPPathsRef.res_path_error(to_p)
	if not e1.is_empty():
		return _err(e1)
	if not e2.is_empty():
		return _err(e2)
	if not FileAccess.file_exists(from_p):
		return _err("Source file not found: %s" % from_p)
	var dest_dir := ProjectSettings.globalize_path(to_p.get_base_dir())
	if not DirAccess.dir_exists_absolute(dest_dir):
		DirAccess.make_dir_recursive_absolute(dest_dir)
	var err := DirAccess.rename_absolute(ProjectSettings.globalize_path(from_p), ProjectSettings.globalize_path(to_p))
	if err != OK:
		return _err("Failed to move file: %s" % error_string(err))
	_ei.get_resource_filesystem().scan()
	return {"ok": true, "from_path": from_p, "to_path": to_p, "moved": true}


func _delete_resource_file(args: Dictionary) -> Dictionary:
	if not bool(args.get("confirm", false)):
		return _err("Deleting a project file requires confirm=true.")
	var path := MCPPathsRef.normalize_to_res(str(args.get("path", "")))
	var path_err := MCPPathsRef.res_path_error(path)
	if not path_err.is_empty():
		return _err(path_err)
	if path == "res://project.godot":
		return _err("Refusing to delete project.godot.")
	if not FileAccess.file_exists(path):
		return _err("File not found: %s" % path)
	var err := DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	if err != OK:
		return _err("Failed to delete file: %s" % error_string(err))
	var uid_sidecar := ProjectSettings.globalize_path(path + ".uid")
	if FileAccess.file_exists(path + ".uid"):
		DirAccess.remove_absolute(uid_sidecar)
	_ei.get_resource_filesystem().scan()
	return {"ok": true, "path": path, "deleted": true}


func _path_to_uid(args: Dictionary) -> Dictionary:
	var path := MCPPathsRef.normalize_to_res(str(args.get("path", "")))
	var path_err := MCPPathsRef.res_path_error(path)
	if not path_err.is_empty():
		return _err(path_err)
	var uid := ResourceLoader.get_resource_uid(path)
	if uid == ResourceUID.INVALID_ID:
		return {"ok": false, "path": path, "uid": "", "error": "No UID registered for path."}
	return {"ok": true, "path": path, "uid": ResourceUID.id_to_text(uid)}


func _uid_to_path(args: Dictionary) -> Dictionary:
	var uid_text := str(args.get("uid", "")).strip_edges()
	if not uid_text.begins_with("uid://"):
		return _err("uid must start with uid://")
	var id := ResourceUID.text_to_id(uid_text)
	if id == ResourceUID.INVALID_ID or not ResourceUID.has_id(id):
		return _err("UID not found: %s" % uid_text)
	return {"ok": true, "uid": uid_text, "path": ResourceUID.get_id_path(id)}


func _get_dependencies(args: Dictionary) -> Dictionary:
	var path := MCPPathsRef.normalize_to_res(str(args.get("path", "")))
	var path_err := MCPPathsRef.res_path_error(path)
	if not path_err.is_empty():
		return _err(path_err)
	var deps := ResourceLoader.get_dependencies(path)
	var list: Array[String] = []
	for d in deps:
		list.append(str(d))
	return {"ok": true, "path": path, "dependencies": list, "count": list.size()}


func _get_filesystem_tree(args: Dictionary) -> Dictionary:
	var root_path := MCPPathsRef.normalize_to_res(str(args.get("path", "res://")))
	var path_err := MCPPathsRef.res_path_error(root_path)
	if not path_err.is_empty():
		return _err(path_err)
	var max_depth := maxi(1, int(args.get("max_depth", 6)))
	return {"ok": true, "tree": _build_tree(root_path, 0, max_depth)}


func _build_tree(path: String, depth: int, max_depth: int) -> Dictionary:
	var children: Array = []
	if depth < max_depth:
		var dir := DirAccess.open(path)
		if dir == null:
			var abs_path := ProjectSettings.globalize_path(path)
			if not abs_path.is_empty():
				dir = DirAccess.open(abs_path)
		if dir != null:
			dir.include_navigational = false
			dir.include_hidden = false
			if dir.list_dir_begin() == OK:
				var entry := dir.get_next()
				while entry != "":
					if entry != "." and entry != ".." and entry != ".godot" and entry != ".git" and entry != "__pycache__" and not entry.begins_with("."):
						var child_path := ("res://" + entry) if path == "res://" else (path.rstrip("/") + "/" + entry)
						if dir.current_is_dir():
							children.append(_build_tree(child_path, depth + 1, max_depth))
						else:
							children.append({"name": entry, "path": child_path, "type": "file"})
					entry = dir.get_next()
				dir.list_dir_end()
	return {"name": path.get_file() if path != "res://" else "res://", "path": path, "type": "directory", "children": children}


func _search_files(args: Dictionary) -> Dictionary:
	var query := str(args.get("query", "")).to_lower()
	if query.is_empty():
		return _err("query is required")
	var start := MCPPathsRef.normalize_to_res(str(args.get("path", "res://")))
	var path_err := MCPPathsRef.res_path_error(start)
	if not path_err.is_empty():
		return _err(path_err)
	var max_results := maxi(1, int(args.get("max_results", 100)))
	var hits: Array[String] = []
	_search_dir(start, query, max_results, hits)
	return {"ok": true, "query": query, "matches": hits, "truncated": hits.size() >= max_results}


func _search_dir(dir_path: String, query: String, max_results: int, out: Array[String]) -> void:
	if out.size() >= max_results:
		return
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "" and out.size() < max_results:
		if entry != "." and entry != ".." and entry != ".godot":
			var child := dir_path.path_join(entry)
			if dir.current_is_dir():
				_search_dir(child, query, max_results, out)
			elif entry.to_lower().contains(query) or entry.match(query):
				out.append(child)
		entry = dir.get_next()
	dir.list_dir_end()


func _validate_project(args: Dictionary) -> Dictionary:
	var issues: Array = []
	var main_scene := str(ProjectSettings.get_setting("application/run/main_scene", ""))
	if not main_scene.is_empty() and not FileAccess.file_exists(main_scene):
		issues.append({"severity": "error", "path": "project.godot", "message": "main_scene not found: %s" % main_scene})
	var max_files := maxi(1, int(args.get("max_files", 200)))
	var files: Array[String] = []
	_collect_by_ext("res://", [".tscn", ".tres"], max_files, files)
	var regex := RegEx.new()
	regex.compile("path=\"(res://[^\"]+)\"")
	for fp in files:
		var text := FileAccess.get_file_as_string(fp)
		for m in regex.search_all(text):
			var ref := m.get_string(1)
			if not ResourceLoader.exists(ref) and not FileAccess.file_exists(ref):
				issues.append({"severity": "error", "path": fp, "message": "Missing external resource: %s" % ref})
	return {"ok": issues.is_empty(), "checked_files": files.size(), "issues": issues}


func _collect_by_ext(dir_path: String, exts: Array, max_files: int, out: Array[String]) -> void:
	if out.size() >= max_files:
		return
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "" and out.size() < max_files:
		if entry != "." and entry != ".." and entry != ".godot":
			var child := dir_path.path_join(entry)
			if dir.current_is_dir():
				_collect_by_ext(child, exts, max_files, out)
			else:
				for e in exts:
					if entry.ends_with(str(e)):
						out.append(child)
						break
		entry = dir.get_next()
	dir.list_dir_end()


func _scaffold_project(args: Dictionary) -> Dictionary:
	var raw_dirs: Variant = args.get("directories", ["res://scenes", "res://scripts", "res://assets", "res://resources", "res://audio"])
	if typeof(raw_dirs) != TYPE_ARRAY:
		return _err("directories must be an array of res:// paths")
	var dirs: Array = raw_dirs
	var created: Array[String] = []
	for d in dirs:
		var res_dir := MCPPathsRef.normalize_to_res(str(d))
		if not MCPPathsRef.res_path_error(res_dir).is_empty():
			continue
		var abs_dir := ProjectSettings.globalize_path(res_dir)
		if not DirAccess.dir_exists_absolute(abs_dir):
			if DirAccess.make_dir_recursive_absolute(abs_dir) == OK:
				created.append(res_dir)
	_ei.get_resource_filesystem().scan()
	return {"ok": true, "created": created, "count": created.size()}
