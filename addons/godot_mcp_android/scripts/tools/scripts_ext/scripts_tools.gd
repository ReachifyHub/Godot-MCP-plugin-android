@tool
class_name MCPScriptsExtTools
extends RefCounted
## GDScript authoring, patching, attaching, and in-process syntax validation
## (no desktop subprocess needed). Ported from HybridIndie handlers/scripts.gd.

const GenericTool := preload("../../protocol/mcp_generic_tool.gd")
const MCPPathsRef := preload("../../protocol/mcp_paths.gd")


static func create_tools(ei: EditorInterface) -> Array[MCPTool]:
	var p := MCPScriptsExtTools.new(ei)
	var tools: Array[MCPTool] = []

	tools.append(GenericTool.new(ei, "list_scripts", "List all GDScript (.gd) files inside a project directory.", {
		"type": "object",
		"properties": {
			"directory": {"type": "string", "description": "Defaults to res://."},
		},
		"additionalProperties": false,
	}, p._list_scripts, "scripts"))

	tools.append(GenericTool.new(ei, "read_script", "Read a GDScript (.gd) file from the project.", {
		"type": "object",
		"properties": {"script_path": {"type": "string"}},
		"required": ["script_path"],
		"additionalProperties": false,
	}, p._read_script, "scripts"))

	tools.append(GenericTool.new(ei, "write_script", "Create or overwrite a GDScript (.gd) file inside res:// and refresh filesystem.", {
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
	var scripts: Array[String] = []
	_collect(dir_path, ".gd", scripts)
	scripts.sort()
	return {"ok": true, "directory": dir_path, "language": "gd", "scripts": scripts, "count": scripts.size()}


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
	if not path.ends_with(".gd"):
		return _err("Only GDScript (.gd) is supported on Godot Android (C#/.NET is unavailable).")
	if not FileAccess.file_exists(path):
		return _err("Script not found: %s" % path)
	return {"ok": true, "script_path": path, "content": FileAccess.get_file_as_string(path)}


func _write_script(args: Dictionary) -> Dictionary:
	var path := MCPPathsRef.normalize_to_res(str(args.get("script_path", "")))
	var path_err := MCPPathsRef.res_path_error(path)
	if not path_err.is_empty():
		return _err(path_err)
	if not path.ends_with(".gd"):
		return _err("Only GDScript (.gd) is supported on Godot Android (C#/.NET is unavailable).")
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
	var se := _ei.get_script_editor()
	if se != null and se.has_method("reload_open_files"):
		se.call("reload_open_files")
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
	var replace_all := bool(args.get("replace_all", false))
	var patch_res := _smart_replace(content, old_text, new_text, replace_all)
	if not bool(patch_res.get("ok", false)):
		return patch_res
	var updated := str(patch_res["content"])
	var count := int(patch_res["count"])
	var match_mode := str(patch_res["match_mode"])
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return _err("Failed to save patched script.")
	file.store_string(updated)
	file.close()
	_ei.get_resource_filesystem().update_file(path)
	var se := _ei.get_script_editor()
	if se != null and se.has_method("reload_open_files"):
		se.call("reload_open_files")
	return {"ok": true, "script_path": path, "replacements": count, "match_mode": match_mode}


func _smart_replace(content: String, old_text: String, new_text: String, replace_all: bool) -> Dictionary:
	# 1. Exact match
	if replace_all:
		var parts := content.split(old_text)
		if parts.size() > 1:
			return {"ok": true, "content": new_text.join(parts), "count": parts.size() - 1, "match_mode": "exact"}
	else:
		var idx := content.find(old_text)
		if idx != -1:
			return {
				"ok": true,
				"content": content.substr(0, idx) + new_text + content.substr(idx + old_text.length()),
				"count": 1,
				"match_mode": "exact",
			}

	# 2. CRLF-normalized match
	var uses_crlf := content.contains("\r\n")
	var c_norm := content.replace("\r\n", "\n").replace("\r", "\n")
	var o_norm := old_text.replace("\r\n", "\n").replace("\r", "\n")
	var n_norm := new_text.replace("\r\n", "\n").replace("\r", "\n")
	if replace_all:
		var nparts := c_norm.split(o_norm)
		if nparts.size() > 1:
			var joined := n_norm.join(nparts)
			return {"ok": true, "content": joined.replace("\n", "\r\n") if uses_crlf else joined, "count": nparts.size() - 1, "match_mode": "crlf_normalized"}
	else:
		var nidx := c_norm.find(o_norm)
		if nidx != -1:
			var replaced := c_norm.substr(0, nidx) + n_norm + c_norm.substr(nidx + o_norm.length())
			return {"ok": true, "content": replaced.replace("\n", "\r\n") if uses_crlf else replaced, "count": 1, "match_mode": "crlf_normalized"}

	# 3. Line-by-line trimmed match (tolerates tab vs space indentation mismatches)
	var c_lines := c_norm.split("\n")
	var o_lines := o_norm.split("\n")
	while o_lines.size() > 1 and o_lines[o_lines.size() - 1].strip_edges().is_empty():
		o_lines.remove_at(o_lines.size() - 1)
	if not o_lines.is_empty():
		var hit_indices: Array[int] = []
		var span := o_lines.size()
		var i := 0
		while i <= c_lines.size() - span:
			var matched := true
			for j in range(span):
				if c_lines[i + j].strip_edges() != o_lines[j].strip_edges():
					matched = false
					break
			if matched:
				hit_indices.append(i)
				if not replace_all:
					break
				i += span
			else:
				i += 1
		if not hit_indices.is_empty():
			var n_lines := n_norm.split("\n")
			var rebuilt: PackedStringArray = PackedStringArray()
			var cursor := 0
			for h in hit_indices:
				for k in range(cursor, h):
					rebuilt.append(c_lines[k])
				for nl in n_lines:
					rebuilt.append(nl)
				cursor = h + span
			for k in range(cursor, c_lines.size()):
				rebuilt.append(c_lines[k])
			var out_text := "\n".join(rebuilt)
			if uses_crlf:
				out_text = out_text.replace("\n", "\r\n")
			return {"ok": true, "content": out_text, "count": hit_indices.size(), "match_mode": "whitespace_trimmed"}

	# Provide closest-line hint so the AI can see exact indentation/text.
	var anchor := ""
	for l in o_lines:
		var t := l.strip_edges()
		if not t.is_empty():
			anchor = t
			break
	var hints: PackedStringArray = PackedStringArray()
	if not anchor.is_empty():
		var key := anchor.left(24).to_lower()
		for idx_l in range(c_lines.size()):
			if c_lines[idx_l].to_lower().contains(key):
				hints.append("L%d: %s" % [idx_l + 1, c_lines[idx_l].left(120)])
				if hints.size() >= 3:
					break
	var msg := "old_text not found in script (tried exact, CRLF-normalized, and whitespace-trimmed match)."
	if not hints.is_empty():
		msg += " Similar lines:\n" + "\n".join(hints)
	return _err(msg)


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
