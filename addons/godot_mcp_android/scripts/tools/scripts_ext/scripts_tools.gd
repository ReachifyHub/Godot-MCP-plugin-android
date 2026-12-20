@tool
class_name MCPScriptsExtTools
extends RefCounted
## GDScript authoring, patching, attaching, and in-process syntax validation
## (no desktop subprocess needed). Ported from HybridIndie handlers/scripts.gd.

const GenericTool := preload("res://addons/godot_mcp_android/scripts/protocol/mcp_generic_tool.gd")
const MCPPathsRef := preload("res://addons/godot_mcp_android/scripts/protocol/mcp_paths.gd")


static func create_tools(ei: EditorInterface) -> Array[MCPTool]:
	var p := MCPScriptsExtTools.new(ei)
	var tools: Array[MCPTool] = []

	tools.append(GenericTool.new(ei, "list_scripts", "List all .gd (or .cs) scripts inside a project directory.", {
		"type": "object",
		"properties": {
			"directory": {"type": "string", "description": "Defaults to res://."},
			"language": {"type": "string", "description": "'gd' or 'cs'. Defaults to 'gd'."},
		},
		"additionalProperties": false,
	}, p._list_scripts, "scripts"))

	tools.append(GenericTool.new(ei, "read_script", "Read a .gd or .cs script file from the project.", {
		"type": "object",
		"properties": {"script_path": {"type": "string"}},
		"required": ["script_path"],
		"additionalProperties": false,
	}, p._read_script, "scripts"))

	tools.append(GenericTool.new(ei, "write_script", "Create or overwrite a .gd or .cs script inside res:// and refresh filesystem.", {
		"type": "object",
		"properties": {
			"script_path": {"type": "string"},
			"content": {"type": "string"},
		},
		"required": ["script_path", "content"],
		"additionalProperties": false,
	}, p._write_script, "scripts"))

	tools.append(GenericTool.new(ei, "patch_script", "Find and replace exact text inside a .gd script.", {
		"type": "object",
		"properties": {
			"script_path": {"type": "string"},
			"old_text": {"type": "string"},
			"new_text": {"type": "string"},
			"replace_all": {"type": "boolean"},
		},
		"required": ["script_path", "old_text", "new_text"],
		"additionalProperties": false,
	}, p._patch_script, "scripts"))

	tools.append(GenericTool.new(ei, "attach_script", "Attach a script resource to a node in the edited scene.", {
		"type": "object",
		"properties": {
			"node_path": {"type": "string"},
			"script_path": {"type": "string"},
		},
		"required": ["node_path", "script_path"],
		"additionalProperties": false,
	}, p._attach_script, "scene_edit"))

	tools.append(GenericTool.new(ei, "get_script_for_node", "Read the script path and content attached to a scene node.", {
		"type": "object",
		"properties": {"node_path": {"type": "string"}},
		"additionalProperties": false,
	}, p._get_script_for_node, "scripts"))

	tools.append(GenericTool.new(ei, "validate_gdscript", "Parse/compile-check GDScript source or file in-process without running a subprocess.", {
		"type": "object",
		"properties": {
			"script_path": {"type": "string", "description": "Optional res:// .gd path to validate."},
			"source": {"type": "string", "description": "Optional raw GDScript source to validate."},
		},
		"additionalProperties": false,
	}, p._validate_gdscript, "scripts"))

	tools.append(GenericTool.new(ei, "get_scan_state", "Check whether the Godot editor resource filesystem is currently scanning.", {
		"type": "object",
		"properties": {},
		"additionalProperties": false,
	}, p._get_scan_state, "scripts"))

	return tools


var _ei: EditorInterface


func _init(p_ei: EditorInterface) -> void:
	_ei = p_ei


func _err(msg: String) -> Dictionary:
	return {"ok": false, "error": msg}


func _list_scripts(args: Dictionary) -> Dictionary:
	var dir_path := MCPPathsRef.normalize_to_res(str(args.get("directory", "res://")))
	var path_err := MCPPathsRef.res_path_error(dir_path)
	if not path_err.is_empty():
		return _err(path_err)
	var lang := str(args.get("language", "gd"))
	if lang != "gd" and lang != "cs":
		return _err("language must be 'gd' or 'cs'.")
	var ext := ".%s" % lang
	var scripts: Array[String] = []
	_collect(dir_path, ext, scripts)
	scripts.sort()
	return {"ok": true, "directory": dir_path, "language": lang, "scripts": scripts, "count": scripts.size()}


func _collect(dir_path: String, ext: String, out: Array[String]) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if entry != "." and entry != ".." and entry != ".godot":
			var child := dir_path.path_join(entry)
			if dir.current_is_dir():
				_collect(child, ext, out)
			elif entry.ends_with(ext):
				out.append(child)
		entry = dir.get_next()
	dir.list_dir_end()


func _read_script(args: Dictionary) -> Dictionary:
	var path := MCPPathsRef.normalize_to_res(str(args.get("script_path", "")))
	var path_err := MCPPathsRef.res_path_error(path)
	if not path_err.is_empty():
		return _err(path_err)
	if not path.ends_with(".gd") and not path.ends_with(".cs"):
		return _err("script_path must end with .gd or .cs")
	if not FileAccess.file_exists(path):
		return _err("Script not found: %s" % path)
	return {"ok": true, "script_path": path, "content": FileAccess.get_file_as_string(path)}


func _write_script(args: Dictionary) -> Dictionary:
	var path := MCPPathsRef.normalize_to_res(str(args.get("script_path", "")))
	var path_err := MCPPathsRef.res_path_error(path)
	if not path_err.is_empty():
		return _err(path_err)
	if not path.ends_with(".gd") and not path.ends_with(".cs"):
		return _err("script_path must end with .gd or .cs")
	var content := str(args.get("content", ""))
	var existed := FileAccess.file_exists(path)
	var parent_abs := ProjectSettings.globalize_path(path.get_base_dir())
	if not DirAccess.dir_exists_absolute(parent_abs):
		var mk_err := DirAccess.make_dir_recursive_absolute(parent_abs)
		if mk_err != OK:
			return _err("Failed to create parent directory: %s" % error_string(mk_err))
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return _err("Failed to write script: %s" % error_string(FileAccess.get_open_error()))
	file.store_string(content)
	file.close()
	_ei.get_resource_filesystem().update_file(path)
	return {"ok": true, "script_path": path, "created": not existed, "overwrote": existed}


func _patch_script(args: Dictionary) -> Dictionary:
	var path := MCPPathsRef.normalize_to_res(str(args.get("script_path", "")))
	var path_err := MCPPathsRef.res_path_error(path)
	if not path_err.is_empty():
		return _err(path_err)
	if not path.ends_with(".gd"):
		return _err("patch_script supports .gd files only.")
	if not FileAccess.file_exists(path):
		return _err("Script not found: %s" % path)
	var old_text := str(args.get("old_text", ""))
	var new_text := str(args.get("new_text", ""))
	if old_text.is_empty():
		return _err("old_text is required")
	var content := FileAccess.get_file_as_string(path)
	var count := 0
	if bool(args.get("replace_all", false)):
		var parts := content.split(old_text)
		count = parts.size() - 1
		if count <= 0:
			return _err("old_text not found in script.")
		content = new_text.join(parts)
	else:
		var idx := content.find(old_text)
		if idx == -1:
			return _err("old_text not found in script.")
		content = content.substr(0, idx) + new_text + content.substr(idx + old_text.length())
		count = 1
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return _err("Failed to save patched script.")
	file.store_string(content)
	file.close()
	_ei.get_resource_filesystem().update_file(path)
	return {"ok": true, "script_path": path, "replacements": count}


func _attach_script(args: Dictionary) -> Dictionary:
	var root := _ei.get_edited_scene_root()
	if root == null:
		return _err("No scene is open.")
	var node_path := str(args.get("node_path", "."))
	var node := root if node_path == "." else root.get_node_or_null(NodePath(node_path))
	if node == null:
		return _err("Node not found: %s" % node_path)
	var script_path := MCPPathsRef.normalize_to_res(str(args.get("script_path", "")))
	var path_err := MCPPathsRef.res_path_error(script_path)
	if not path_err.is_empty():
		return _err(path_err)
	if not ResourceLoader.exists(script_path):
		return _err("Script not found: %s" % script_path)
	var script: Variant = ResourceLoader.load(script_path)
	if not (script is Script):
		return _err("Resource is not a Script: %s" % script_path)
	var old_script: Variant = node.get_script()
	var ur := _ei.get_editor_undo_redo()
	ur.create_action("Attach script to %s" % node.name)
	ur.add_do_method(node, "set_script", script)
	ur.add_undo_method(node, "set_script", old_script)
	ur.commit_action()
	return {"ok": true, "node_path": "." if node == root else str(root.get_path_to(node)), "script_path": script_path}


func _get_script_for_node(args: Dictionary) -> Dictionary:
	var root := _ei.get_edited_scene_root()
	var raw := str(args.get("node_path", ""))
	var node: Node = null
	if raw.is_empty():
		var sel := _ei.get_selection().get_selected_nodes()
		if sel.is_empty():
			return _err("No node_path provided and nothing selected.")
		node = sel[0]
	elif root != null:
		node = root if raw == "." else root.get_node_or_null(NodePath(raw))
	if node == null:
		return _err("Node not found.")
	var script: Variant = node.get_script()
	if not (script is Script) or str(script.resource_path).is_empty():
		return {"ok": true, "node_path": "." if (root == null or node == root) else str(root.get_path_to(node)), "script_path": null, "content": null}
	var sp := str(script.resource_path)
	return {
		"ok": true,
		"node_path": "." if (root == null or node == root) else str(root.get_path_to(node)),
		"script_path": sp,
		"content": FileAccess.get_file_as_string(sp),
	}


func _validate_gdscript(args: Dictionary) -> Dictionary:
	var source := str(args.get("source", ""))
	var script_path := str(args.get("script_path", ""))
	if source.is_empty() and script_path.is_empty():
		return _err("Provide either script_path or source.")
	if not script_path.is_empty():
		script_path = MCPPathsRef.normalize_to_res(script_path)
		var path_err := MCPPathsRef.res_path_error(script_path)
		if not path_err.is_empty():
			return _err(path_err)
		if not FileAccess.file_exists(script_path):
			return _err("Script not found: %s" % script_path)
		source = FileAccess.get_file_as_string(script_path)
	var gd := GDScript.new()
	gd.source_code = source
	var err := gd.reload(false)
	return {
		"ok": err == OK,
		"valid": err == OK,
		"error_code": err,
		"error": error_string(err),
		"script_path": script_path,
		"note": "In-process GDScript.reload() check (no desktop subprocess). Check editor log for exact line diagnostics on parse failure.",
	}


func _get_scan_state(_args: Dictionary) -> Dictionary:
	return {"ok": true, "scanning": _ei.get_resource_filesystem().is_scanning()}
