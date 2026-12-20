@tool
class_name MCPNodeExtTools
extends RefCounted
## Node manipulation, inspection, signals, groups, batch edits, undo/redo,
## and class introspection tools ported from HybridIndie godot-mcp.

const GenericTool := preload("res://addons/godot_mcp_android/scripts/protocol/mcp_generic_tool.gd")
const Coerce := preload("res://addons/godot_mcp_android/scripts/protocol/mcp_type_coerce.gd")


static func create_tools(ei: EditorInterface) -> Array[MCPTool]:
	var p := MCPNodeExtTools.new(ei)
	var tools: Array[MCPTool] = []

	tools.append(GenericTool.new(ei, "get_node_properties", "Return all stored/editor properties on a scene node as JSON.", {
		"type": "object",
		"properties": {
			"node_path": {"type": "string", "description": "NodePath from edited scene root. Use . for root."},
			"include_defaults": {"type": "boolean", "description": "Include properties at default values."},
		},
		"required": ["node_path"],
		"additionalProperties": false,
	}, p._get_node_properties, "inspection"))

	tools.append(GenericTool.new(ei, "get_node_property_list", "Return metadata (name, type, usage) for properties on a scene node.", {
		"type": "object",
		"properties": {"node_path": {"type": "string"}},
		"required": ["node_path"],
		"additionalProperties": false,
	}, p._get_node_property_list, "inspection"))

	tools.append(GenericTool.new(ei, "node_exists", "Check whether a node path exists in the edited scene.", {
		"type": "object",
		"properties": {"node_path": {"type": "string"}},
		"required": ["node_path"],
		"additionalProperties": false,
	}, p._node_exists, "inspection"))

	tools.append(GenericTool.new(ei, "rename_node", "Rename a node in the edited scene with UndoRedo support.", {
		"type": "object",
		"properties": {
			"node_path": {"type": "string"},
			"new_name": {"type": "string"},
		},
		"required": ["node_path", "new_name"],
		"additionalProperties": false,
	}, p._rename_node, "scene_edit"))

	tools.append(GenericTool.new(ei, "duplicate_node", "Duplicate a non-root node under the same parent.", {
		"type": "object",
		"properties": {"node_path": {"type": "string"}},
		"required": ["node_path"],
		"additionalProperties": false,
	}, p._duplicate_node, "scene_edit"))

	tools.append(GenericTool.new(ei, "move_node", "Reparent or reorder a non-root node in the edited scene.", {
		"type": "object",
		"properties": {
			"node_path": {"type": "string"},
			"new_parent_path": {"type": "string"},
			"index": {"type": "number", "description": "Optional sibling index."},
		},
		"required": ["node_path", "new_parent_path"],
		"additionalProperties": false,
	}, p._move_node, "scene_edit"))

	tools.append(GenericTool.new(ei, "delete_node", "Delete a non-root node from the edited scene (requires confirm=true).", {
		"type": "object",
		"properties": {
			"node_path": {"type": "string"},
			"confirm": {"type": "boolean"},
		},
		"required": ["node_path", "confirm"],
		"additionalProperties": false,
	}, p._delete_node, "scene_edit"))

	tools.append(GenericTool.new(ei, "add_to_group", "Add a node to a persistent scene group.", {
		"type": "object",
		"properties": {"node_path": {"type": "string"}, "group": {"type": "string"}},
		"required": ["node_path", "group"],
		"additionalProperties": false,
	}, p._add_to_group, "scene_edit"))

	tools.append(GenericTool.new(ei, "remove_from_group", "Remove a node from a scene group.", {
		"type": "object",
		"properties": {"node_path": {"type": "string"}, "group": {"type": "string"}},
		"required": ["node_path", "group"],
		"additionalProperties": false,
	}, p._remove_from_group, "scene_edit"))

	tools.append(GenericTool.new(ei, "get_node_groups", "List all groups a scene node belongs to.", {
		"type": "object",
		"properties": {"node_path": {"type": "string"}},
		"required": ["node_path"],
		"additionalProperties": false,
	}, p._get_node_groups, "inspection"))

	tools.append(GenericTool.new(ei, "connect_signal", "Persistently connect a signal from source_path to target_path.method_name.", {
		"type": "object",
		"properties": {
			"source_path": {"type": "string"},
			"signal_name": {"type": "string"},
			"target_path": {"type": "string"},
			"method_name": {"type": "string"},
		},
		"required": ["source_path", "signal_name", "target_path", "method_name"],
		"additionalProperties": false,
	}, p._connect_signal, "scene_edit"))

	tools.append(GenericTool.new(ei, "disconnect_signal", "Disconnect a signal connection between two scene nodes.", {
		"type": "object",
		"properties": {
			"source_path": {"type": "string"},
			"signal_name": {"type": "string"},
			"target_path": {"type": "string"},
			"method_name": {"type": "string"},
		},
		"required": ["source_path", "signal_name", "target_path", "method_name"],
		"additionalProperties": false,
	}, p._disconnect_signal, "scene_edit"))

	tools.append(GenericTool.new(ei, "list_signal_connections", "List signals and outgoing connections on a scene node.", {
		"type": "object",
		"properties": {"node_path": {"type": "string"}},
		"required": ["node_path"],
		"additionalProperties": false,
	}, p._list_signal_connections, "inspection"))

	tools.append(GenericTool.new(ei, "find_nodes_by_type", "Find all nodes in the edited scene inheriting a Godot class.", {
		"type": "object",
		"properties": {
			"type": {"type": "string"},
			"include_subclasses": {"type": "boolean"},
		},
		"required": ["type"],
		"additionalProperties": false,
	}, p._find_nodes_by_type, "batch"))

	tools.append(GenericTool.new(ei, "batch_set_property", "Set one property across multiple node paths in one call.", {
		"type": "object",
		"properties": {
			"node_paths": {"type": "array"},
			"property": {"type": "string"},
			"value": {},
		},
		"required": ["node_paths", "property", "value"],
		"additionalProperties": false,
	}, p._batch_set_property, "batch"))

	tools.append(GenericTool.new(ei, "batch_create_nodes", "Create multiple nodes in a single RPC call.", {
		"type": "object",
		"properties": {
			"nodes": {"type": "array", "description": "Array of {parent_path, type, name, properties?} objects."},
		},
		"required": ["nodes"],
		"additionalProperties": false,
	}, p._batch_create_nodes, "composite"))

	tools.append(GenericTool.new(ei, "apply_node_edits", "Apply a dictionary of properties to a single node in one call.", {
		"type": "object",
		"properties": {
			"node_path": {"type": "string"},
			"properties": {"type": "object"},
		},
		"required": ["node_path", "properties"],
		"additionalProperties": false,
	}, p._apply_node_edits, "composite"))

	tools.append(GenericTool.new(ei, "compose_node", "Create a node, set its properties, groups, and optional script in one call.", {
		"type": "object",
		"properties": {
			"parent_path": {"type": "string"},
			"type": {"type": "string"},
			"name": {"type": "string"},
			"properties": {"type": "object"},
			"groups": {"type": "array"},
			"script_path": {"type": "string"},
		},
		"required": ["parent_path", "type", "name"],
		"additionalProperties": false,
	}, p._compose_node, "composite"))

	tools.append(GenericTool.new(ei, "undo", "Undo the last N actions in the active scene undo history.", {
		"type": "object",
		"properties": {"count": {"type": "number"}},
		"additionalProperties": false,
	}, p._undo, "core"))

	tools.append(GenericTool.new(ei, "redo", "Redo the last N undone actions in the active scene undo history.", {
		"type": "object",
		"properties": {"count": {"type": "number"}},
		"additionalProperties": false,
	}, p._redo, "core"))

	tools.append(GenericTool.new(ei, "list_history", "Inspect the active scene UndoRedo history state and recent action names.", {
		"type": "object",
		"properties": {},
		"additionalProperties": false,
	}, p._list_history, "core"))

	tools.append(GenericTool.new(ei, "describe_class", "Inspect ClassDB metadata (inheritance, properties, signals, methods) for any Godot class.", {
		"type": "object",
		"properties": {"class_name": {"type": "string"}},
		"required": ["class_name"],
		"additionalProperties": false,
	}, p._describe_class, "inspection"))

	return tools


var _ei: EditorInterface


func _init(p_ei: EditorInterface) -> void:
	_ei = p_ei


func _err(msg: String) -> Dictionary:
	return {"ok": false, "error": msg}


func _resolve(path: String) -> Node:
	var root := _ei.get_edited_scene_root()
	if root == null:
		return null
	var cleaned := path.strip_edges()
	if cleaned.begins_with("/"):
		cleaned = cleaned.substr(1)
	if cleaned.is_empty() or cleaned == "." or cleaned == str(root.name):
		return root
	return root.get_node_or_null(NodePath(cleaned))


func _rel(node: Node) -> String:
	var root := _ei.get_edited_scene_root()
	if root == null or node == root:
		return "."
	return str(root.get_path_to(node))


func _scene_ur() -> UndoRedo:
	var mgr := _ei.get_editor_undo_redo()
	var root := _ei.get_edited_scene_root()
	var hist_id := mgr.get_object_history_id(root) if root != null else EditorUndoRedoManager.GLOBAL_HISTORY
	return mgr.get_history_undo_redo(hist_id)


func _set_prop(node: Node, prop: String, raw_value: Variant) -> Dictionary:
	var ptype := -1
	for info in node.get_property_list():
		if str(info.get("name", "")) == prop:
			ptype = int(info.get("type", TYPE_NIL))
			break
	if ptype == -1:
		return _err("Node has no property '%s'" % prop)
	var val: Variant
	if ptype == TYPE_OBJECT:
		var res := Coerce.object_from_json(raw_value)
		if not bool(res.get("ok", false)):
			return _err(str(res.get("error", "Invalid object property value")))
		val = res["value"]
	else:
		val = Coerce.from_json(raw_value, ptype)
	var old_val: Variant = node.get(prop)
	var ur := _ei.get_editor_undo_redo()
	ur.create_action("Set %s.%s" % [node.name, prop])
	ur.add_do_property(node, prop, val)
	ur.add_undo_property(node, prop, old_val)
	ur.commit_action()
	return {"ok": true, "value": Coerce.to_json(node.get(prop))}


func _get_node_properties(args: Dictionary) -> Dictionary:
	var node := _resolve(str(args.get("node_path", ".")))
	if node == null:
		return _err("node not found")
	var include_defaults := bool(args.get("include_defaults", false))
	var props: Dictionary = {}
	for info in node.get_property_list():
		var usage := int(info.get("usage", 0))
		if (usage & PROPERTY_USAGE_STORAGE) == 0 and not include_defaults:
			continue
		var prop_name := str(info.get("name", ""))
		if prop_name.is_empty() or prop_name.begins_with("metadata/"):
			continue
		props[prop_name] = Coerce.to_json(node.get(prop_name))
	return {"ok": true, "path": _rel(node), "type": node.get_class(), "properties": props}


func _get_node_property_list(args: Dictionary) -> Dictionary:
	var node := _resolve(str(args.get("node_path", ".")))
	if node == null:
		return _err("node not found")
	var list: Array = []
	for info in node.get_property_list():
		var usage := int(info.get("usage", 0))
		if (usage & PROPERTY_USAGE_EDITOR) == 0:
			continue
		list.append({
			"name": str(info.get("name", "")),
			"type": Coerce.variant_type_name(int(info.get("type", TYPE_NIL))),
			"hint": int(info.get("hint", 0)),
		})
	return {"ok": true, "path": _rel(node), "properties": list, "count": list.size()}


func _node_exists(args: Dictionary) -> Dictionary:
	var node := _resolve(str(args.get("node_path", "")))
	return {"ok": true, "exists": node != null, "type": "" if node == null else node.get_class()}


func _rename_node(args: Dictionary) -> Dictionary:
	var node := _resolve(str(args.get("node_path", "")))
	if node == null:
		return _err("node not found")
	var new_name := str(args.get("new_name", "")).strip_edges()
	if new_name.is_empty():
		return _err("new_name is required")
	var old_name := String(node.name)
	var ur := _ei.get_editor_undo_redo()
	ur.create_action("Rename %s" % old_name)
	ur.add_do_property(node, "name", new_name)
	ur.add_undo_property(node, "name", old_name)
	ur.commit_action()
	return {"ok": true, "old_name": old_name, "new_name": String(node.name), "node_path": _rel(node)}


func _duplicate_node(args: Dictionary) -> Dictionary:
	var root := _ei.get_edited_scene_root()
	var node := _resolve(str(args.get("node_path", "")))
	if node == null or node == root or node.get_parent() == null:
		return _err("Cannot duplicate missing node or scene root.")
	var parent := node.get_parent()
	var dup := node.duplicate()
	var ur := _ei.get_editor_undo_redo()
	ur.create_action("Duplicate %s" % node.name)
	ur.add_do_method(parent, "add_child", dup, true)
	ur.add_do_method(self, "_own_tree", dup, root)
	ur.add_do_reference(dup)
	ur.add_undo_method(parent, "remove_child", dup)
	ur.commit_action()
	return {"ok": true, "node_path": _rel(dup), "source_path": _rel(node)}


func _own_tree(node: Node, owner_root: Node) -> void:
	if node != owner_root:
		node.owner = owner_root
	for child in node.get_children():
		if child is Node:
			_own_tree(child, owner_root)


func _move_node(args: Dictionary) -> Dictionary:
	var root := _ei.get_edited_scene_root()
	var node := _resolve(str(args.get("node_path", "")))
	var dest := _resolve(str(args.get("new_parent_path", "")))
	if node == null or root == null or node == root:
		return _err("Cannot move missing node or scene root.")
	if dest == null:
		return _err("new_parent_path not found.")
	if dest == node or node.is_ancestor_of(dest):
		return _err("Cannot move a node into itself or its descendant.")
	var old_parent := node.get_parent()
	var old_index := node.get_index()
	var target_index := int(args.get("index", -1))
	var ur := _ei.get_editor_undo_redo()
	ur.create_action("Move %s" % node.name)
	ur.add_do_method(old_parent, "remove_child", node)
	ur.add_do_method(dest, "add_child", node)
	ur.add_do_method(node, "set_owner", root)
	if target_index >= 0:
		ur.add_do_method(dest, "move_child", node, target_index)
	ur.add_undo_method(dest, "remove_child", node)
	ur.add_undo_method(old_parent, "add_child", node)
	ur.add_undo_method(node, "set_owner", root)
	ur.add_undo_method(old_parent, "move_child", node, old_index)
	ur.commit_action()
	return {"ok": true, "node_path": _rel(node), "moved": true}


func _delete_node(args: Dictionary) -> Dictionary:
	if not bool(args.get("confirm", false)):
		return _err("Deleting a node requires confirm=true.")
	var root := _ei.get_edited_scene_root()
	var node := _resolve(str(args.get("node_path", "")))
	if node == null:
		return _err("node not found")
	if node == root:
		return _err("Cannot delete the scene root.")
	var parent := node.get_parent()
	var idx := node.get_index()
	var old_path := _rel(node)
	var ur := _ei.get_editor_undo_redo()
	ur.create_action("Delete %s" % node.name)
	ur.add_do_method(parent, "remove_child", node)
	ur.add_undo_method(parent, "add_child", node)
	ur.add_undo_method(parent, "move_child", node, idx)
	ur.add_undo_method(node, "set_owner", root)
	ur.add_undo_reference(node)
	ur.commit_action()
	return {"ok": true, "deleted": true, "node_path": old_path}


func _add_to_group(args: Dictionary) -> Dictionary:
	var node := _resolve(str(args.get("node_path", "")))
	var group := str(args.get("group", "")).strip_edges()
	if node == null or group.is_empty():
		return _err("Valid node_path and non-empty group are required.")
	var ur := _ei.get_editor_undo_redo()
	ur.create_action("Add %s to group %s" % [node.name, group])
	ur.add_do_method(node, "add_to_group", group, true)
	ur.add_undo_method(node, "remove_from_group", group)
	ur.commit_action()
	return {"ok": true, "node_path": _rel(node), "group": group}


func _remove_from_group(args: Dictionary) -> Dictionary:
	var node := _resolve(str(args.get("node_path", "")))
	var group := str(args.get("group", "")).strip_edges()
	if node == null or group.is_empty():
		return _err("Valid node_path and non-empty group are required.")
	var ur := _ei.get_editor_undo_redo()
	ur.create_action("Remove %s from group %s" % [node.name, group])
	ur.add_do_method(node, "remove_from_group", group)
	ur.add_undo_method(node, "add_to_group", group, true)
	ur.commit_action()
	return {"ok": true, "node_path": _rel(node), "group": group}


func _get_node_groups(args: Dictionary) -> Dictionary:
	var node := _resolve(str(args.get("node_path", ".")))
	if node == null:
		return _err("node not found")
	var groups: Array[String] = []
	for g in node.get_groups():
		groups.append(str(g))
	return {"ok": true, "node_path": _rel(node), "groups": groups}


func _connect_signal(args: Dictionary) -> Dictionary:
	var src := _resolve(str(args.get("source_path", "")))
	var dst := _resolve(str(args.get("target_path", "")))
	var sig := str(args.get("signal_name", ""))
	var method := str(args.get("method_name", ""))
	if src == null or dst == null:
		return _err("source_path or target_path not found.")
	if not src.has_signal(sig):
		return _err("Source node has no signal '%s'." % sig)
	var cb := Callable(dst, method)
	if src.is_connected(sig, cb):
		return {"ok": true, "connected": true, "already_connected": true}
	var ur := _ei.get_editor_undo_redo()
	ur.create_action("Connect %s" % sig)
	ur.add_do_method(src, "connect", sig, cb, Object.CONNECT_PERSIST)
	ur.add_undo_method(src, "disconnect", sig, cb)
	ur.commit_action()
	return {"ok": true, "connected": src.is_connected(sig, cb), "already_connected": false}


func _disconnect_signal(args: Dictionary) -> Dictionary:
	var src := _resolve(str(args.get("source_path", "")))
	var dst := _resolve(str(args.get("target_path", "")))
	var sig := str(args.get("signal_name", ""))
	var method := str(args.get("method_name", ""))
	if src == null or dst == null:
		return _err("source_path or target_path not found.")
	var cb := Callable(dst, method)
	if not src.is_connected(sig, cb):
		return {"ok": true, "disconnected": false, "reason": "not_connected"}
	var ur := _ei.get_editor_undo_redo()
	ur.create_action("Disconnect %s" % sig)
	ur.add_do_method(src, "disconnect", sig, cb)
	ur.add_undo_method(src, "connect", sig, cb, Object.CONNECT_PERSIST)
	ur.commit_action()
	return {"ok": true, "disconnected": true}


func _list_signal_connections(args: Dictionary) -> Dictionary:
	var node := _resolve(str(args.get("node_path", ".")))
	if node == null:
		return _err("node not found")
	var out: Array = []
	for s in node.get_signal_list():
		var sig_name := str(s.get("name", ""))
		var conns: Array = []
		for c in node.get_signal_connection_list(sig_name):
			var cb: Callable = c.get("callable")
			var target_obj := cb.get_object()
			conns.append({
				"target": _rel(target_obj) if target_obj is Node else str(target_obj),
				"method": str(cb.get_method()),
				"flags": int(c.get("flags", 0)),
			})
		if not conns.is_empty():
			out.append({"signal": sig_name, "connections": conns})
	return {"ok": true, "node_path": _rel(node), "signals_with_connections": out}


func _find_nodes_by_type(args: Dictionary) -> Dictionary:
	var root := _ei.get_edited_scene_root()
	if root == null:
		return _err("No scene is open.")
	var type_name := str(args.get("type", ""))
	var inc_sub := bool(args.get("include_subclasses", true))
	var matches: Array = []
	_collect_by_type(root, root, type_name, inc_sub, matches)
	return {"ok": true, "type": type_name, "nodes": matches, "count": matches.size()}


func _collect_by_type(node: Node, root: Node, type_name: String, inc_sub: bool, out: Array) -> void:
	var hit := node.is_class(type_name) if inc_sub else node.get_class() == type_name
	if hit:
		out.append({"name": String(node.name), "type": node.get_class(), "path": _rel(node)})
	for child in node.get_children():
		if child is Node:
			_collect_by_type(child, root, type_name, inc_sub, out)


func _batch_set_property(args: Dictionary) -> Dictionary:
	var paths: Variant = args.get("node_paths", [])
	if typeof(paths) != TYPE_ARRAY:
		return _err("node_paths must be an array")
	var prop := str(args.get("property", ""))
	var raw_val: Variant = args.get("value")
	var results: Array = []
	for p in paths:
		var node := _resolve(str(p))
		if node == null:
			results.append({"node_path": str(p), "ok": false, "error": "node not found"})
			continue
		var r := _set_prop(node, prop, raw_val)
		r["node_path"] = _rel(node)
		results.append(r)
	return {"ok": true, "results": results, "count": results.size()}


func _batch_create_nodes(args: Dictionary) -> Dictionary:
	var root := _ei.get_edited_scene_root()
	if root == null:
		return _err("No scene is open.")
	var entries: Variant = args.get("nodes", [])
	if typeof(entries) != TYPE_ARRAY:
		return _err("nodes must be an array")
	var created: Array = []
	for entry in entries:
		if typeof(entry) != TYPE_DICTIONARY:
			created.append({"ok": false, "error": "entry must be an object"})
			continue
		created.append(_compose_node(entry))
	return {"ok": true, "results": created, "count": created.size()}


func _apply_node_edits(args: Dictionary) -> Dictionary:
	var node := _resolve(str(args.get("node_path", ".")))
	if node == null:
		return _err("node not found")
	var props: Variant = args.get("properties", {})
	if typeof(props) != TYPE_DICTIONARY:
		return _err("properties must be an object")
	var applied: Dictionary = {}
	var errors: Array = []
	for k in props:
		var r := _set_prop(node, str(k), props[k])
		if bool(r.get("ok", false)):
			applied[str(k)] = r.get("value")
		else:
			errors.append({"property": str(k), "error": r.get("error")})
	return {"ok": errors.is_empty(), "node_path": _rel(node), "applied": applied, "errors": errors}


func _compose_node(args: Dictionary) -> Dictionary:
	var root := _ei.get_edited_scene_root()
	if root == null:
		return _err("No scene is open.")
	var parent := _resolve(str(args.get("parent_path", ".")))
	if parent == null:
		return _err("parent_path not found.")
	var type_name := str(args.get("type", "Node"))
	if not ClassDB.class_exists(type_name) or not ClassDB.can_instantiate(type_name):
		return _err("Unknown or non-instantiable node type: %s" % type_name)
	var inst: Variant = ClassDB.instantiate(type_name)
	if not (inst is Node):
		if inst != null and not (inst is RefCounted):
			inst.free()
		return _err("'%s' is not a Node" % type_name)
	var node := inst as Node
	node.name = str(args.get("name", type_name))
	var props: Variant = args.get("properties", {})
	if props is Dictionary:
		for k in props:
			var ptype := -1
			for info in node.get_property_list():
				if str(info.get("name", "")) == str(k):
					ptype = int(info.get("type", TYPE_NIL))
					break
			if ptype != -1:
				if ptype == TYPE_OBJECT:
					var obj_r := Coerce.object_from_json(props[k])
					if bool(obj_r.get("ok", false)):
						node.set(str(k), obj_r["value"])
				else:
					node.set(str(k), Coerce.from_json(props[k], ptype))
	var groups: Variant = args.get("groups", [])
	if groups is Array:
		for g in groups:
			node.add_to_group(str(g), true)
	var script_path := str(args.get("script_path", ""))
	if not script_path.is_empty() and ResourceLoader.exists(script_path):
		var s: Variant = ResourceLoader.load(script_path)
		if s is Script:
			node.set_script(s)
	var ur := _ei.get_editor_undo_redo()
	ur.create_action("Compose %s" % node.name)
	ur.add_do_method(parent, "add_child", node, true)
	ur.add_do_method(node, "set_owner", root)
	ur.add_do_reference(node)
	ur.add_undo_method(parent, "remove_child", node)
	ur.commit_action()
	return {"ok": true, "path": _rel(node), "type": node.get_class()}


func _undo(args: Dictionary) -> Dictionary:
	var count := maxi(1, int(args.get("count", 1)))
	var ur := _scene_ur()
	var undone := 0
	var last := ""
	while undone < count and ur != null and ur.has_undo():
		last = ur.get_current_action_name()
		ur.undo()
		undone += 1
	return {"ok": true, "undone": undone, "last_action": last}


func _redo(args: Dictionary) -> Dictionary:
	var count := maxi(1, int(args.get("count", 1)))
	var ur := _scene_ur()
	var redone := 0
	var last := ""
	while redone < count and ur != null and ur.has_redo():
		last = str(ur.get_action_name(ur.get_current_action() + 1))
		ur.redo()
		redone += 1
	return {"ok": true, "redone": redone, "last_action": last}


func _list_history(_args: Dictionary) -> Dictionary:
	var ur := _scene_ur()
	if ur == null:
		return {"ok": true, "available": false, "recent": []}
	var depth := ur.get_history_count()
	var recent: Array[String] = []
	for i in range(mini(depth, 20)):
		recent.append(str(ur.get_action_name(i)))
	return {
		"ok": true,
		"available": true,
		"has_undo": ur.has_undo(),
		"has_redo": ur.has_redo(),
		"depth": depth,
		"current_action": ur.get_current_action_name(),
		"recent": recent,
	}


func _describe_class(args: Dictionary) -> Dictionary:
	var cls := str(args.get("class_name", ""))
	if cls.is_empty() or not ClassDB.class_exists(cls):
		return _err("Unknown class: %s" % cls)
	var props: Array = []
	for p in ClassDB.class_get_property_list(cls, true):
		props.append({
			"name": str(p.get("name", "")),
			"type": Coerce.variant_type_name(int(p.get("type", TYPE_NIL))),
		})
	var signals: Array[String] = []
	for s in ClassDB.class_get_signal_list(cls, true):
		signals.append(str(s.get("name", "")))
	var methods: Array[String] = []
	for m in ClassDB.class_get_method_list(cls, true):
		methods.append(str(m.get("name", "")))
	return {
		"ok": true,
		"class_name": cls,
		"parent_class": ClassDB.get_parent_class(cls),
		"can_instantiate": ClassDB.can_instantiate(cls),
		"properties": props,
		"signals": signals,
		"methods": methods,
	}
