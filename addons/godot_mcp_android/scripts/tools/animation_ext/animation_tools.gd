@tool
class_name MCPAnimationExtTools
extends RefCounted
## Animation authoring tools ported from HybridIndie handlers/animation.gd.

const GenericTool := preload("res://addons/godot_mcp_android/scripts/protocol/mcp_generic_tool.gd")
const Coerce := preload("res://addons/godot_mcp_android/scripts/protocol/mcp_type_coerce.gd")

const _TRACK_TYPES := {
	"value": Animation.TYPE_VALUE,
	"position_3d": Animation.TYPE_POSITION_3D,
	"rotation_3d": Animation.TYPE_ROTATION_3D,
	"scale_3d": Animation.TYPE_SCALE_3D,
	"method": Animation.TYPE_METHOD,
	"bezier": Animation.TYPE_BEZIER,
	"audio": Animation.TYPE_AUDIO,
	"animation": Animation.TYPE_ANIMATION,
}


static func create_tools(ei: EditorInterface) -> Array[MCPTool]:
	var p := MCPAnimationExtTools.new(ei)
	var tools: Array[MCPTool] = []

	tools.append(GenericTool.new(ei, "create_animation", "Create a new Animation on an AnimationPlayer node.", {
		"type": "object",
		"properties": {
			"node_path": {"type": "string"},
			"name": {"type": "string"},
			"length": {"type": "number"},
			"loop_mode": {"type": "string", "description": "'none', 'linear', or 'pingpong'."},
		},
		"required": ["node_path", "name"],
		"additionalProperties": false,
	}, p._create_animation, "animation"))

	tools.append(GenericTool.new(ei, "list_animations", "List all animations in an AnimationPlayer.", {
		"type": "object",
		"properties": {"node_path": {"type": "string"}},
		"required": ["node_path"],
		"additionalProperties": false,
	}, p._list_animations, "animation"))

	tools.append(GenericTool.new(ei, "get_animation", "Inspect tracks and keyframes of an animation on an AnimationPlayer.", {
		"type": "object",
		"properties": {
			"node_path": {"type": "string"},
			"animation": {"type": "string"},
		},
		"required": ["node_path", "animation"],
		"additionalProperties": false,
	}, p._get_animation, "animation"))

	tools.append(GenericTool.new(ei, "add_animation_track", "Add a track to an existing animation.", {
		"type": "object",
		"properties": {
			"node_path": {"type": "string"},
			"animation": {"type": "string"},
			"track_type": {"type": "string"},
			"track_path": {"type": "string"},
		},
		"required": ["node_path", "animation", "track_path"],
		"additionalProperties": false,
	}, p._add_animation_track, "animation"))

	tools.append(GenericTool.new(ei, "insert_keyframe", "Insert a keyframe on an animation track.", {
		"type": "object",
		"properties": {
			"node_path": {"type": "string"},
			"animation": {"type": "string"},
			"track": {"type": "number"},
			"time": {"type": "number"},
			"value": {},
			"easing": {"type": "number"},
		},
		"required": ["node_path", "animation", "track", "time", "value"],
		"additionalProperties": false,
	}, p._insert_keyframe, "animation"))

	tools.append(GenericTool.new(ei, "create_animation_tree", "Create an AnimationTree node under parent_path.", {
		"type": "object",
		"properties": {
			"parent_path": {"type": "string"},
			"name": {"type": "string"},
			"root_type": {"type": "string"},
			"anim_player": {"type": "string"},
		},
		"required": ["parent_path"],
		"additionalProperties": false,
	}, p._create_animation_tree, "animation"))

	tools.append(GenericTool.new(ei, "add_state_machine_state", "Add an animation state to an AnimationNodeStateMachine.", {
		"type": "object",
		"properties": {
			"tree_path": {"type": "string"},
			"state_name": {"type": "string"},
			"animation": {"type": "string"},
			"position": {"type": "object"},
		},
		"required": ["tree_path", "state_name", "animation"],
		"additionalProperties": false,
	}, p._add_state_machine_state, "animation"))

	tools.append(GenericTool.new(ei, "set_blend_tree_node", "Add or replace a node inside an AnimationNodeBlendTree.", {
		"type": "object",
		"properties": {
			"tree_path": {"type": "string"},
			"node_name": {"type": "string"},
			"node_type": {"type": "string"},
			"position": {"type": "object"},
		},
		"required": ["tree_path", "node_name", "node_type"],
		"additionalProperties": false,
	}, p._set_blend_tree_node, "animation"))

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
	if path.is_empty() or path == ".":
		return root
	return root.get_node_or_null(NodePath(path))


func _resolve_anim(args: Dictionary) -> Dictionary:
	var player := _resolve(str(args.get("node_path", "")))
	if not (player is AnimationPlayer):
		return _err("node_path must point to an AnimationPlayer.")
	var anim_name := str(args.get("animation", ""))
	if not (player as AnimationPlayer).has_animation(anim_name):
		return _err("Animation not found: %s" % anim_name)
	return {"ok": true, "player": player, "animation": (player as AnimationPlayer).get_animation(anim_name)}


func _create_animation(args: Dictionary) -> Dictionary:
	var player := _resolve(str(args.get("node_path", "")))
	if not (player is AnimationPlayer):
		return _err("node_path must point to an AnimationPlayer.")
	var anim_name := str(args.get("name", ""))
	if anim_name.is_empty():
		return _err("name is required")
	var ap := player as AnimationPlayer
	var lib: AnimationLibrary
	var created_lib := false
	if ap.has_animation_library(""):
		lib = ap.get_animation_library("")
	else:
		lib = AnimationLibrary.new()
		created_lib = true
	if lib.has_animation(anim_name):
		return _err("Animation already exists: %s" % anim_name)
	var anim := Animation.new()
	anim.length = maxf(0.01, float(args.get("length", 1.0)))
	match str(args.get("loop_mode", "none")):
		"linear": anim.loop_mode = Animation.LOOP_LINEAR
		"pingpong": anim.loop_mode = Animation.LOOP_PINGPONG
		_: anim.loop_mode = Animation.LOOP_NONE
	var ur := _ei.get_editor_undo_redo()
	ur.create_action("Create animation %s" % anim_name)
	if created_lib:
		ur.add_do_method(ap, "add_animation_library", "", lib)
		ur.add_do_reference(lib)
	ur.add_do_method(lib, "add_animation", anim_name, anim)
	ur.add_do_reference(anim)
	ur.add_undo_method(lib, "remove_animation", anim_name)
	if created_lib:
		ur.add_undo_method(ap, "remove_animation_library", "")
	ur.commit_action()
	return {"ok": true, "animation": anim_name, "length": anim.length}


func _list_animations(args: Dictionary) -> Dictionary:
	var player := _resolve(str(args.get("node_path", "")))
	if not (player is AnimationPlayer):
		return _err("node_path must point to an AnimationPlayer.")
	var list: Array[String] = []
	for name in (player as AnimationPlayer).get_animation_list():
		list.append(str(name))
	return {"ok": true, "animations": list, "count": list.size()}


func _get_animation(args: Dictionary) -> Dictionary:
	var found := _resolve_anim(args)
	if not bool(found.get("ok", false)):
		return found
	var anim: Animation = found["animation"]
	var tracks: Array = []
	for i in range(anim.get_track_count()):
		var keys: Array = []
		for k in range(anim.track_get_key_count(i)):
			keys.append({
				"time": anim.track_get_key_time(i, k),
				"value": Coerce.to_json(anim.track_get_key_value(i, k)),
			})
		tracks.append({
			"index": i,
			"type": anim.track_get_type(i),
			"path": str(anim.track_get_path(i)),
			"keys": keys,
		})
	return {"ok": true, "name": str(args.get("animation")), "length": anim.length, "loop_mode": anim.loop_mode, "tracks": tracks}


func _add_animation_track(args: Dictionary) -> Dictionary:
	var found := _resolve_anim(args)
	if not bool(found.get("ok", false)):
		return found
	var anim: Animation = found["animation"]
	var tkey := str(args.get("track_type", "value"))
	if not _TRACK_TYPES.has(tkey):
		return _err("Unknown track_type: %s" % tkey)
	var track_path := str(args.get("track_path", ""))
	if track_path.is_empty():
		return _err("track_path is required")
	var idx := anim.get_track_count()
	var ur := _ei.get_editor_undo_redo()
	ur.create_action("Add animation track")
	ur.add_do_method(anim, "add_track", _TRACK_TYPES[tkey], -1)
	ur.add_do_method(anim, "track_set_path", idx, NodePath(track_path))
	ur.add_undo_method(anim, "remove_track", idx)
	ur.commit_action()
	return {"ok": true, "track": idx, "track_path": track_path, "track_type": tkey}


func _insert_keyframe(args: Dictionary) -> Dictionary:
	var found := _resolve_anim(args)
	if not bool(found.get("ok", false)):
		return found
	var anim: Animation = found["animation"]
	var track := int(args.get("track", -1))
	if track < 0 or track >= anim.get_track_count():
		return _err("Track index out of range: %d" % track)
	var time := float(args.get("time", 0.0))
	var easing := float(args.get("easing", 1.0))
	var val: Variant = args.get("value")
	if val is String:
		var parsed: Variant = str_to_var(val)
		if parsed != null:
			val = parsed
	var ur := _ei.get_editor_undo_redo()
	ur.create_action("Insert keyframe")
	ur.add_do_method(anim, "track_insert_key", track, time, val, easing)
	ur.add_undo_method(anim, "track_remove_key_at_time", track, time)
	ur.commit_action()
	return {"ok": true, "track": track, "time": time}


func _create_animation_tree(args: Dictionary) -> Dictionary:
	var root := _ei.get_edited_scene_root()
	var parent := _resolve(str(args.get("parent_path", ".")))
	if root == null or parent == null:
		return _err("parent_path not found.")
	var root_type := str(args.get("root_type", "AnimationNodeStateMachine"))
	if not ClassDB.can_instantiate(root_type):
		return _err("Cannot instantiate root_type: %s" % root_type)
	var obj: Variant = ClassDB.instantiate(root_type)
	if not (obj is AnimationRootNode):
		if obj != null and not (obj is RefCounted):
			obj.free()
		return _err("'%s' is not an AnimationRootNode." % root_type)
	var tree := AnimationTree.new()
	tree.name = str(args.get("name", "AnimationTree"))
	tree.tree_root = obj as AnimationRootNode
	var ap_path := str(args.get("anim_player", ""))
	if not ap_path.is_empty():
		tree.anim_player = NodePath(ap_path)
	var ur := _ei.get_editor_undo_redo()
	ur.create_action("Create AnimationTree %s" % tree.name)
	ur.add_do_method(parent, "add_child", tree, true)
	ur.add_do_method(tree, "set_owner", root)
	ur.add_do_reference(tree)
	ur.add_undo_method(parent, "remove_child", tree)
	ur.commit_action()
	return {"ok": true, "path": str(root.get_path_to(tree)), "root_type": root_type}


func _add_state_machine_state(args: Dictionary) -> Dictionary:
	var tree := _resolve(str(args.get("tree_path", "")))
	if not (tree is AnimationTree):
		return _err("tree_path must point to an AnimationTree.")
	var sm := (tree as AnimationTree).tree_root
	if not (sm is AnimationNodeStateMachine):
		return _err("AnimationTree root is not an AnimationNodeStateMachine.")
	var state_name := str(args.get("state_name", ""))
	var anim_name := str(args.get("animation", ""))
	if state_name.is_empty() or anim_name.is_empty():
		return _err("state_name and animation are required.")
	var node := AnimationNodeAnimation.new()
	node.animation = anim_name
	var pos: Vector2 = Coerce.from_json(args.get("position", {"x": 100, "y": 100}), TYPE_VECTOR2)
	(sm as AnimationNodeStateMachine).add_node(state_name, node, pos)
	return {"ok": true, "state_name": state_name, "animation": anim_name}


func _set_blend_tree_node(args: Dictionary) -> Dictionary:
	var tree := _resolve(str(args.get("tree_path", "")))
	if not (tree is AnimationTree):
		return _err("tree_path must point to an AnimationTree.")
	var bt := (tree as AnimationTree).tree_root
	if not (bt is AnimationNodeBlendTree):
		return _err("AnimationTree root is not an AnimationNodeBlendTree.")
	var node_name := str(args.get("node_name", ""))
	var node_type := str(args.get("node_type", ""))
	if node_name.is_empty() or not ClassDB.can_instantiate(node_type):
		return _err("Valid node_name and instantiable node_type are required.")
	var obj: Variant = ClassDB.instantiate(node_type)
	if not (obj is AnimationNode):
		if obj != null and not (obj is RefCounted):
			obj.free()
		return _err("'%s' is not an AnimationNode." % node_type)
	var pos: Vector2 = Coerce.from_json(args.get("position", {"x": 100, "y": 100}), TYPE_VECTOR2)
	var blend_tree := bt as AnimationNodeBlendTree
	if blend_tree.has_node(node_name):
		blend_tree.remove_node(node_name)
	blend_tree.add_node(node_name, obj as AnimationNode, pos)
	return {"ok": true, "node_name": node_name, "node_type": node_type}
