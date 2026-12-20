@tool
class_name MCPTool
extends RefCounted

const MCPPathsRef := preload("res://addons/godot_mcp_android/scripts/protocol/mcp_paths.gd")
const MCPTypeCoerceRef := preload("res://addons/godot_mcp_android/scripts/protocol/mcp_type_coerce.gd")

var editor_interface: EditorInterface


func _init(p_editor_interface: EditorInterface) -> void:
	editor_interface = p_editor_interface


func get_name() -> String:
	return ""


func get_description() -> String:
	return ""


func get_category() -> String:
	return "core"


func get_input_schema() -> Dictionary:
	return {
		"type": "object",
		"properties": {},
		"additionalProperties": false,
	}


func get_definition() -> Dictionary:
	return {
		"name": get_name(),
		"description": get_description(),
		"inputSchema": get_input_schema(),
	}


func execute(_arguments: Dictionary) -> Dictionary:
	return {
		"ok": false,
		"error": "tool not implemented: %s" % get_name(),
	}


func get_edited_scene_root() -> Node:
	if editor_interface == null:
		return null
	return editor_interface.get_edited_scene_root()


func resolve_scene_node(path: String) -> Node:
	var root := get_edited_scene_root()
	if root == null:
		return null
	var cleaned := path.strip_edges()
	if cleaned.begins_with("/"):
		cleaned = cleaned.substr(1)
	if cleaned == "." or cleaned == "" or cleaned == str(root.name):
		return root
	return root.get_node_or_null(NodePath(cleaned))


func relative_scene_path(node: Node) -> String:
	var root := get_edited_scene_root()
	if root == null or node == root:
		return "."
	return str(root.get_path_to(node))


func tool_ok(payload: Dictionary = {}) -> Dictionary:
	var out := payload.duplicate()
	out["ok"] = true
	return out


func tool_error(message: String) -> Dictionary:
	return {
		"ok": false,
		"error": message,
	}


func require_confirm(arguments: Dictionary, action_desc: String) -> Dictionary:
	if not bool(arguments.get("confirm", false)):
		return tool_error("Destructive operation requires confirm=true: %s" % action_desc)
	return {"ok": true}


func get_undo_redo() -> EditorUndoRedoManager:
	if editor_interface == null:
		return null
	return editor_interface.get_editor_undo_redo()


func own_recursive(node: Node, root: Node) -> void:
	if node == null or root == null:
		return
	if node != root:
		node.owner = root
	for child in node.get_children():
		if child is Node:
			own_recursive(child, root)


func get_property_type(obj: Object, property_name: String) -> int:
	if obj == null or property_name.is_empty():
		return -1
	for prop in obj.get_property_list():
		if str(prop.get("name", "")) == property_name:
			return int(prop.get("type", TYPE_NIL))
	return -1


func apply_coerced_property(obj: Object, property_name: String, raw_value: Variant) -> Dictionary:
	var prop_type := get_property_type(obj, property_name)
	if prop_type == -1:
		return tool_error("Object '%s' has no property '%s'." % [obj.get_class(), property_name])
	var coerced_value: Variant
	if prop_type == TYPE_OBJECT:
		var res := MCPTypeCoerceRef.object_from_json(raw_value)
		if not bool(res.get("ok", false)):
			return tool_error(str(res.get("error", "Invalid object property value")))
		coerced_value = res["value"]
	else:
		coerced_value = MCPTypeCoerceRef.from_json(raw_value, prop_type)
	obj.set(property_name, coerced_value)
	return {"ok": true, "value": coerced_value, "type": prop_type}


func instantiate_validated(type_name: String, expected_base: String = "") -> Dictionary:
	if type_name.is_empty() or not ClassDB.class_exists(type_name) or not ClassDB.can_instantiate(type_name):
		return tool_error("Unknown or non-instantiable class: %s" % type_name)
	var obj: Variant = ClassDB.instantiate(type_name)
	if obj == null:
		return tool_error("ClassDB.instantiate returned null for: %s" % type_name)
	if not expected_base.is_empty() and not obj.is_class(expected_base):
		if not (obj is RefCounted):
			obj.free()
		return tool_error("'%s' is not a '%s'." % [type_name, expected_base])
	return {"ok": true, "object": obj}


func normalize_project_path(path: String) -> String:
	var cleaned := path.strip_edges().replace("\\", "/")
	if cleaned.begins_with("res://"):
		cleaned = cleaned.trim_prefix("res://")
	while cleaned.begins_with("/"):
		cleaned = cleaned.substr(1)
	var parts := cleaned.split("/")
	var stack: Array[String] = []
	for part in parts:
		if part.is_empty() or part == ".":
			continue
		if part == "..":
			if not stack.is_empty() and stack[stack.size() - 1] != "..":
				stack.pop_back()
			else:
				stack.append("..")
		else:
			stack.append(part)
	return "/".join(stack)


func to_res_path(path: String) -> String:
	var trimmed := path.strip_edges()
	if trimmed.begins_with("uid://"):
		return trimmed
	var normalized := normalize_project_path(trimmed)
	if normalized.is_empty() or normalized == ".":
		return "res://"
	return "res://%s" % normalized


func globalize_project_path(path: String) -> String:
	return ProjectSettings.globalize_path(to_res_path(path))


func is_safe_project_path(path: String) -> bool:
	var trimmed := path.strip_edges()
	if trimmed.is_empty() or trimmed == ".":
		return true
	if trimmed.begins_with("uid://"):
		return true
	if trimmed.contains("\\"):
		return false
	if trimmed.length() >= 2 and trimmed[1] == ":" and trimmed[0].is_valid_identifier():
		return false
	if trimmed.begins_with("/") and not trimmed.begins_with("res://"):
		return false
	var as_res := trimmed if trimmed.begins_with("res://") else "res://%s" % trimmed
	return MCPPathsRef.res_path_error(as_res).is_empty()
