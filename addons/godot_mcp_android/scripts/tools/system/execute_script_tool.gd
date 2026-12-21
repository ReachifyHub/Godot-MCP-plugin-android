@tool
extends MCPTool


func get_name() -> String:
	return "execute_script"


func get_description() -> String:
	return "Execute a GDScript expression OR multi-line GDScript statements (var, for, while, if, return) with editor_interface and scene_root in scope."


func get_input_schema() -> Dictionary:
	return {
		"type": "object",
		"properties": {
			"script": {"type": "string", "description": "GDScript expression or multi-line statements. Variables editor_interface and scene_root are provided. Use return to send a value back."},
		},
		"required": ["script"],
		"additionalProperties": false,
	}


func execute(arguments: Dictionary) -> Dictionary:
	var source := String(arguments.get("script", ""))
	if source.strip_edges().is_empty():
		return tool_error("script is required")

	var scene_root: Node = null
	if editor_interface != null:
		scene_root = editor_interface.get_edited_scene_root()

	if _needs_gdscript_mode(source):
		return _execute_as_gdscript(source, scene_root)

	var expression := Expression.new()
	var error := expression.parse(source, ["editor_interface", "get_edited_scene_root", "print", "push_error", "push_warning"])
	if error != OK:
		# Fall back to full GDScript if Expression couldn't parse (e.g. typed syntax or keywords).
		return _execute_as_gdscript(source, scene_root)

	var base_instance: Object = editor_interface if editor_interface != null else self
	var result: Variant = expression.execute([
		editor_interface,
		scene_root,
		func(x): print(x),
		func(x): push_error(x),
		func(x): push_warning(x),
	], base_instance, true)

	if expression.has_execute_failed():
		return tool_error("runtime error: %s" % expression.get_error_text())

	return {
		"ok": true,
		"mode": "expression",
		"result": result,
	}


func _needs_gdscript_mode(source: String) -> bool:
	var s := source.strip_edges()
	if s.contains("\n") or s.contains(";"):
		return true
	for kw in ["var ", "const ", "for ", "while ", "if ", "elif ", "match ", "return ", "func ", "extends ", "pass"]:
		if s.begins_with(kw):
			return true
	return false


func _execute_as_gdscript(source: String, scene_root: Node) -> Dictionary:
	var normalized := source.replace("\r\n", "\n").replace("\r", "\n")
	var trimmed := normalized.strip_edges()
	var indent := "\t"
	var uses_tabs := false
	var uses_spaces := false
	for raw_line in normalized.split("\n"):
		if raw_line.begins_with("\t"):
			uses_tabs = true
		elif raw_line.begins_with(" "):
			uses_spaces = true
	if uses_spaces and not uses_tabs:
		indent = "    "

	var script_src := ""
	if trimmed.begins_with("extends ") or trimmed.begins_with("@tool"):
		script_src = normalized
	else:
		var lines := normalized.split("\n")
		var body_lines: PackedStringArray = PackedStringArray()
		for line in lines:
			if line.strip_edges().is_empty():
				body_lines.append("")
			else:
				body_lines.append(indent + line)
		if body_lines.is_empty():
			body_lines.append(indent + "pass")
		script_src = (
			"@tool\n" +
			"extends RefCounted\n\n" +
			"func _run(editor_interface: EditorInterface, scene_root: Node, get_edited_scene_root: Node) -> Variant:\n" +
			"\n".join(body_lines) + "\n"
		)

	var gd := GDScript.new()
	gd.source_code = script_src
	var err := gd.reload(false)
	if err != OK:
		return tool_error("GDScript compile error (%s). Make sure indentation is consistent (tabs or spaces, not mixed)." % error_string(err))

	var inst: Variant = gd.new()
	if inst == null:
		return tool_error("Failed to instantiate temporary GDScript.")

	var out: Variant = null
	if inst.has_method("_run"):
		out = inst.call("_run", editor_interface, scene_root, scene_root)
	elif inst.has_method("run"):
		out = inst.call("run")
	else:
		return tool_error("Custom script must define func _run(editor_interface, scene_root, get_edited_scene_root) or func run().")

	return {
		"ok": true,
		"mode": "gdscript",
		"result": out,
	}