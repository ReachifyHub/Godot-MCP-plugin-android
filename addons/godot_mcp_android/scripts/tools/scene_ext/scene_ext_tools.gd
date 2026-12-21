@tool
class_name MCPSceneExtTools
extends RefCounted
## Scene creation, editing, session management, and inspection tools
## ported from HybridIndie godot-mcp (scene_session.gd, scene_inspect.gd, mutation.gd).

const GenericTool := preload("../../protocol/mcp_generic_tool.gd")
const MCPPathsRef := preload("../../protocol/mcp_paths.gd")
const Coerce := preload("../../protocol/mcp_type_coerce.gd")


static func create_tools(ei: EditorInterface) -> Array[MCPTool]:
	var pack := MCPSceneExtTools.new(ei)
	var tools: Array[MCPTool] = []
	tools.append(GenericTool.new(ei, "create_scene", "Create a new .tscn/.scn scene file with the given root node type and open it.", {
		"type": "object",
		"properties": {
			"scene_path": {"type": "string", "description": "Target res:// path ending with .tscn or .scn."},
			"root_type": {"type": "string", "description": "Root node class name, e.g. Node2D, Control, Node3D."},
			"root_name": {"type": "string", "description": "Optional root node name (defaults to file basename)."},
		},
		"required": ["scene_path", "root_type"],
		"additionalProperties": false,
	}, pack._create_scene, "scene_edit"))

	tools.append(GenericTool.new(ei, "open_scene", "Open an existing project scene in the Godot editor.", {
		"type": "object",
		"properties": {"scene_path": {"type": "string", "description": "Project scene path (res://*.tscn)."}},
		"required": ["scene_path"],
		"additionalProperties": false,
	}, pack._open_scene, "scene_edit"))

	tools.append(GenericTool.new(ei, "close_scene", "Close the currently active scene tab.", {
		"type": "object",
		"properties": {},
		"additionalProperties": false,
	}, pack._close_scene, "scene_edit"))

	tools.append(GenericTool.new(ei, "reload_scene", "Reload the specified (or currently active) scene from disk.", {
		"type": "object",
		"properties": {"scene_path": {"type": "string", "description": "Optional scene path; defaults to active scene."}},
		"additionalProperties": false,
	}, pack._reload_scene, "scene_edit"))

	tools.append(GenericTool.new(ei, "save_all_scenes", "Save all open scenes in the editor.", {
		"type": "object",
		"properties": {},
		"additionalProperties": false,
	}, pack._save_all_scenes, "scene_edit"))

	tools.append(GenericTool.new(ei, "list_open_scenes", "List all scene paths currently open in editor tabs.", {
		"type": "object",
		"properties": {},
		"additionalProperties": false,
	}, pack._list_open_scenes, "inspection"))

	tools.append(GenericTool.new(ei, "list_scenes", "Recursively list .tscn and .scn scene files in the project.", {
		"type": "object",
		"properties": {"directory": {"type": "string", "description": "Directory to search. Defaults to res://."}},
		"additionalProperties": false,
	}, pack._list_scenes, "inspection"))

	tools.append(GenericTool.new(ei, "get_active_scene", "Return metadata for the currently edited scene root.", {
		"type": "object",
		"properties": {},
		"additionalProperties": false,
	}, pack._get_active_scene, "inspection"))

	tools.append(GenericTool.new(ei, "instance_scene", "Instance a PackedScene as a child of parent_path in the edited scene.", {
		"type": "object",
		"properties": {
			"scene_path": {"type": "string", "description": "res:// path to the .tscn/.scn to instance."},
			"parent_path": {"type": "string", "description": "Parent NodePath from scene root. Use . for root."},
			"name": {"type": "string", "description": "Optional instance node name."},
		},
		"required": ["scene_path"],
		"additionalProperties": false,
	}, pack._instance_scene, "scene_edit"))

	tools.append(GenericTool.new(ei, "extract_scene", "Save a node subtree into a new standalone .tscn scene file.", {
		"type": "object",
		"properties": {
			"node_path": {"type": "string", "description": "NodePath of the subtree root to extract."},
			"scene_path": {"type": "string", "description": "Destination res:// path ending in .tscn or .scn."},
		},
		"required": ["node_path", "scene_path"],
		"additionalProperties": false,
	}, pack._extract_scene, "scene_edit"))

	tools.append(GenericTool.new(ei, "select_nodes", "Replace the editor selection with the specified scene node paths.", {
		"type": "object",
		"properties": {"node_paths": {"type": "array", "description": "Array of NodePaths relative to edited scene root."}},
		"required": ["node_paths"],
		"additionalProperties": false,
	}, pack._select_nodes, "scene_edit"))

	tools.append(GenericTool.new(ei, "get_selected_node", "Return the currently selected node(s) in the Godot editor.", {
		"type": "object",
		"properties": {},
		"additionalProperties": false,
	}, pack._get_selected_node, "inspection"))

	tools.append(GenericTool.new(ei, "set_editable_children", "Toggle Editable Children on an instanced child scene node.", {
		"type": "object",
		"properties": {
			"node_path": {"type": "string", "description": "NodePath of the instanced scene node."},
			"editable": {"type": "boolean", "description": "Whether children should be editable."},
		},
		"required": ["node_path"],
		"additionalProperties": false,
	}, pack._set_editable_children, "scene_edit"))

	tools.append(GenericTool.new(ei, "snapshot_subtree", "Serialize a node subtree including key properties for inspection/diffing.", {
		"type": "object",
		"properties": {
			"node_path": {"type": "string", "description": "Subtree root path (defaults to .)."},
			"max_depth": {"type": "number", "description": "Maximum recursion depth (defaults to 8)."},
		},
		"additionalProperties": false,
	}, pack._snapshot_subtree, "inspection"))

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


func _create_scene(args: Dictionary) -> Dictionary:
	var scene_path := MCPPathsRef.normalize_to_res(str(args.get("scene_path", "")))
	var path_err := MCPPathsRef.res_path_error(scene_path)
	if not path_err.is_empty():
		return _err(path_err)
	if not scene_path.ends_with(".tscn") and not scene_path.ends_with(".scn"):
		return _err("scene_path must end with .tscn or .scn")
	var root_type := str(args.get("root_type", ""))
	if root_type.is_empty() or not ClassDB.class_exists(root_type) or not ClassDB.can_instantiate(root_type):
		return _err("Unknown or non-instantiable root_type: %s" % root_type)
	var inst: Variant = ClassDB.instantiate(root_type)
	if not (inst is Node):
		if inst != null and not (inst is RefCounted):
			inst.free()
		return _err("root_type '%s' is not a Node" % root_type)
	var root := inst as Node
	root.name = str(args.get("root_name", scene_path.get_file().get_basename()))
	var packed := PackedScene.new()
	var pack_err := packed.pack(root)
	root.free()
	if pack_err != OK:
		return _err("Failed to pack scene: %s" % error_string(pack_err))
	var base_dir := ProjectSettings.globalize_path(scene_path.get_base_dir())
	if not DirAccess.dir_exists_absolute(base_dir):
		var mk_err := DirAccess.make_dir_recursive_absolute(base_dir)
		if mk_err != OK:
			return _err("Failed to create parent directory: %s" % error_string(mk_err))
	var save_err := ResourceSaver.save(packed, scene_path)
	if save_err != OK:
		return _err("Failed to save scene: %s" % error_string(save_err))
	_ei.get_resource_filesystem().update_file(scene_path)
	_ei.open_scene_from_path(scene_path)
	return {"ok": true, "scene_path": scene_path, "root_type": root_type, "created": true}


func _open_scene(args: Dictionary) -> Dictionary:
	var scene_path := MCPPathsRef.normalize_to_res(str(args.get("scene_path", "")))
	var path_err := MCPPathsRef.res_path_error(scene_path)
	if not path_err.is_empty():
		return _err(path_err)
	if not FileAccess.file_exists(scene_path):
		return _err("Scene not found: %s" % scene_path)
	_ei.open_scene_from_path(scene_path)
	return {"ok": true, "scene_path": scene_path}


func _close_scene(_args: Dictionary) -> Dictionary:
	if _ei.has_method("close_scene"):
		var err: int = int(_ei.call("close_scene"))
		return {"ok": err == OK, "error": error_string(err)}
	return _err("EditorInterface.close_scene() is unavailable in this Godot version.")


func _reload_scene(args: Dictionary) -> Dictionary:
	if _ei.is_playing_scene():
		return _err("Refused to reload scene while game is playing on Android. Call stop_scene first.")
	var scene_path := str(args.get("scene_path", ""))
	if scene_path.is_empty():
		var root := _ei.get_edited_scene_root()
		if root == null or root.scene_file_path.is_empty():
			return _err("No saved active scene to reload.")
		scene_path = root.scene_file_path
	else:
		scene_path = MCPPathsRef.normalize_to_res(scene_path)
		var path_err := MCPPathsRef.res_path_error(scene_path)
		if not path_err.is_empty():
			return _err(path_err)
	_ei.reload_scene_from_path(scene_path)
	return {"ok": true, "scene_path": scene_path, "reloaded": true}


func _save_all_scenes(_args: Dictionary) -> Dictionary:
	if _ei.is_playing_scene():
		return _err("Refused to save all scenes while game is playing on Android. Call stop_scene first.")
	_ei.save_all_scenes()
	return {"ok": true, "saved": true}


func _list_open_scenes(_args: Dictionary) -> Dictionary:
	var scenes := _ei.get_open_scenes()
	var list: Array = []
	for s in scenes:
		list.append(str(s))
	return {"ok": true, "scenes": list, "count": list.size()}


func _list_scenes(args: Dictionary) -> Dictionary:
	var dir_path := MCPPathsRef.normalize_to_res(str(args.get("directory", "res://")))
	var path_err := MCPPathsRef.res_path_error(dir_path)
	if not path_err.is_empty():
		return _err(path_err)
	var found: Array[String] = []
	_collect_scenes(dir_path, found)
	found.sort()
	return {"ok": true, "directory": dir_path, "scenes": found, "count": found.size()}


func _collect_scenes(path: String, out: Array[String]) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if entry != "." and entry != ".." and entry != ".godot":
			var child := path.path_join(entry)
			if dir.current_is_dir():
				_collect_scenes(child, out)
			elif entry.ends_with(".tscn") or entry.ends_with(".scn"):
				out.append(child)
		entry = dir.get_next()
	dir.list_dir_end()


func _get_active_scene(_args: Dictionary) -> Dictionary:
	var root := _ei.get_edited_scene_root()
	if root == null:
		return {"ok": true, "active": false, "scene_path": "", "root": null}
	return {
		"ok": true,
		"active": true,
		"scene_path": root.scene_file_path,
		"root": {"name": String(root.name), "type": root.get_class(), "child_count": root.get_child_count()},
	}


func _instance_scene(args: Dictionary) -> Dictionary:
	var root := _ei.get_edited_scene_root()
	if root == null:
		return _err("No scene is open.")
	var scene_path := MCPPathsRef.normalize_to_res(str(args.get("scene_path", "")))
	var path_err := MCPPathsRef.res_path_error(scene_path)
	if not path_err.is_empty():
		return _err(path_err)
	if not ResourceLoader.exists(scene_path):
		return _err("Scene not found: %s" % scene_path)
	var packed: Variant = ResourceLoader.load(scene_path)
	if not (packed is PackedScene):
		return _err("Resource is not a PackedScene: %s" % scene_path)
	var parent := _resolve(str(args.get("parent_path", ".")))
	if parent == null:
		return _err("parent_path not found.")
	var instance := (packed as PackedScene).instantiate()
	if instance == null:
		return _err("Failed to instantiate PackedScene: %s" % scene_path)
	var desired_name := str(args.get("name", ""))
	if not desired_name.is_empty():
		instance.name = desired_name
	var ur := _ei.get_editor_undo_redo()
	ur.create_action("Instance %s" % instance.name)
	ur.add_do_method(parent, "add_child", instance, true)
	ur.add_do_method(instance, "set_owner", root)
	ur.add_do_reference(instance)
	ur.add_undo_method(parent, "remove_child", instance)
	ur.commit_action()
	return {"ok": true, "path": str(root.get_path_to(instance)), "scene_path": scene_path}


func _extract_scene(args: Dictionary) -> Dictionary:
	var node := _resolve(str(args.get("node_path", "")))
	if node == null:
		return _err("node_path not found.")
	var scene_path := MCPPathsRef.normalize_to_res(str(args.get("scene_path", "")))
	var path_err := MCPPathsRef.res_path_error(scene_path)
	if not path_err.is_empty():
		return _err(path_err)
	if not scene_path.ends_with(".tscn") and not scene_path.ends_with(".scn"):
		return _err("scene_path must end with .tscn or .scn")
	var copy := node.duplicate()
	_own_tree(copy, copy)
	var packed := PackedScene.new()
	var pack_err := packed.pack(copy)
	copy.free()
	if pack_err != OK:
		return _err("Failed to pack subtree: %s" % error_string(pack_err))
	var base_dir := ProjectSettings.globalize_path(scene_path.get_base_dir())
	if not DirAccess.dir_exists_absolute(base_dir):
		var mk_err := DirAccess.make_dir_recursive_absolute(base_dir)
		if mk_err != OK:
			return _err("Failed to create parent directory: %s" % error_string(mk_err))
	var save_err := ResourceSaver.save(packed, scene_path)
	if save_err != OK:
		return _err("Failed to save extracted scene: %s" % error_string(save_err))
	_ei.get_resource_filesystem().update_file(scene_path)
	return {"ok": true, "scene_path": scene_path, "extracted": true}


func _own_tree(node: Node, owner: Node) -> void:
	if node != owner:
		node.owner = owner
	for child in node.get_children():
		if child is Node:
			_own_tree(child, owner)


func _select_nodes(args: Dictionary) -> Dictionary:
	var raw: Variant = args.get("node_paths", [])
	if typeof(raw) != TYPE_ARRAY:
		return _err("node_paths must be an array")
	var sel := _ei.get_selection()
	sel.clear()
	var selected_paths: Array[String] = []
	var root := _ei.get_edited_scene_root()
	for entry in raw:
		var node := _resolve(str(entry))
		if node != null:
			sel.add_node(node)
			selected_paths.append("." if node == root else str(root.get_path_to(node)))
	return {"ok": true, "selected": selected_paths, "count": selected_paths.size()}


func _get_selected_node(_args: Dictionary) -> Dictionary:
	var root := _ei.get_edited_scene_root()
	var sel := _ei.get_selection().get_selected_nodes()
	var out: Array = []
	for node in sel:
		out.append({
			"name": String(node.name),
			"type": node.get_class(),
			"path": "." if (root == null or node == root) else str(root.get_path_to(node)),
		})
	return {"ok": true, "selected": out, "count": out.size()}


func _set_editable_children(args: Dictionary) -> Dictionary:
	var root := _ei.get_edited_scene_root()
	if root == null:
		return _err("No scene is open.")
	var instance := _resolve(str(args.get("node_path", "")))
	if instance == null or instance == root:
		return _err("node_path must refer to an instanced child node.")
	if instance.scene_file_path.is_empty():
		return _err("Node is not an instanced scene.")
	var editable := bool(args.get("editable", true))
	var parent := instance.get_parent()
	parent.set_editable_instance(instance, editable)
	return {"ok": true, "node_path": str(root.get_path_to(instance)), "editable": editable}


func _snapshot_subtree(args: Dictionary) -> Dictionary:
	var root := _ei.get_edited_scene_root()
	var start := _resolve(str(args.get("node_path", ".")))
	if start == null:
		return _err("node_path not found.")
	var max_depth := maxi(1, int(args.get("max_depth", 8)))
	return {"ok": true, "snapshot": _snap_node(start, root, 0, max_depth)}


func _snap_node(node: Node, root: Node, depth: int, max_depth: int) -> Dictionary:
	var props: Dictionary = {}
	for prop_name in ["position", "rotation", "scale", "visible", "text", "modulate"]:
		if node.get(prop_name) != null:
			props[prop_name] = Coerce.to_json(node.get(prop_name))
	var children: Array = []
	if depth < max_depth:
		for child in node.get_children():
			if child is Node:
				children.append(_snap_node(child, root, depth + 1, max_depth))
	var groups: Array[String] = []
	for g in node.get_groups():
		groups.append(str(g))
	return {
		"name": String(node.name),
		"type": node.get_class(),
		"path": "." if (root == null or node == root) else str(root.get_path_to(node)),
		"properties": props,
		"groups": groups,
		"children": children,
	}
