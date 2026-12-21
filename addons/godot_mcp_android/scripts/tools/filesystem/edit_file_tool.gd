@tool
extends MCPTool


func get_name() -> String:
	return "edit_file"


func get_description() -> String:
	return "Find and replace text in a project file by exact string match."


func get_input_schema() -> Dictionary:
	return {
		"type": "object",
		"properties": {
			"path": {"type": "string", "description": "Project-relative path or res:// path to the file."},
			"old_string": {"type": "string", "description": "Exact string to find and replace."},
			"new_string": {"type": "string", "description": "Replacement string."},
			"replace_all": {"type": "boolean", "description": "Replace all occurrences. Defaults to replacing only the first."},
		},
		"required": ["path", "old_string", "new_string"],
		"additionalProperties": false,
	}


func execute(arguments: Dictionary) -> Dictionary:
	var path := String(arguments.get("path", ""))
	if path == "":
		return tool_error("path is required")
	if not is_safe_project_path(path):
		return tool_error("path must stay inside res://")

	var resource_path := "res://%s" % normalize_project_path(path)
	if not FileAccess.file_exists(resource_path):
		return tool_error("file not found: %s" % resource_path)

	var file := FileAccess.open(resource_path, FileAccess.READ)
	if file == null:
		return tool_error("failed to open file: %s" % error_string(FileAccess.get_open_error()))

	var content := file.get_as_text()
	file.close()

	var old_string := String(arguments.get("old_string", ""))
	var new_string := String(arguments.get("new_string", ""))
	var replace_all := bool(arguments.get("replace_all", false))

	if old_string == "":
		return tool_error("old_string is required")

	var patch_res := _smart_replace(content, old_string, new_string, replace_all)
	if not bool(patch_res.get("ok", false)):
		return patch_res
	var updated := str(patch_res["content"])
	var count := int(patch_res["count"])
	var match_mode := str(patch_res["match_mode"])

	var write_file := FileAccess.open(resource_path, FileAccess.WRITE)
	if write_file == null:
		return tool_error("failed to write file: %s" % error_string(FileAccess.get_open_error()))

	write_file.store_string(updated)
	write_file.close()

	if editor_interface != null:
		editor_interface.get_resource_filesystem().update_file(resource_path)
		if resource_path.ends_with(".gd"):
			var se := editor_interface.get_script_editor()
			if se != null and se.has_method("reload_open_files"):
				se.call("reload_open_files")

	return {
		"ok": true,
		"path": resource_path,
		"replacements": count,
		"match_mode": match_mode,
	}


func _smart_replace(content: String, old_text: String, new_text: String, replace_all: bool) -> Dictionary:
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
	var msg := "old_string not found in file (tried exact, CRLF-normalized, and whitespace-trimmed match)."
	if not hints.is_empty():
		msg += " Similar lines:\n" + "\n".join(hints)
	return tool_error(msg)