@tool
class_name MCPGameplayExtTools
extends RefCounted
## Physics, Input Map, Audio, TileMap/TileSet, Theme/UI, Particles, Navigation,
## Shaders, Visual Shaders, and 3D scene tools ported from HybridIndie godot-mcp.

const GenericTool := preload("../../protocol/mcp_generic_tool.gd")
const MCPPathsRef := preload("../../protocol/mcp_paths.gd")
const Coerce := preload("../../protocol/mcp_type_coerce.gd")


static func create_tools(ei: EditorInterface) -> Array[MCPTool]:
	var p := MCPGameplayExtTools.new(ei)
	var t: Array[MCPTool] = []

	# -- Physics (4) --
	t.append(GenericTool.new(ei, "setup_physics_body", "Add a physics body node (2D or 3D) with optional properties.", {
		"type": "object",
		"properties": {
			"parent_path": {"type": "string"},
			"type": {"type": "string", "description": "e.g. CharacterBody2D, RigidBody2D, StaticBody2D, Area2D, CharacterBody3D."},
			"name": {"type": "string"},
			"collision_layer": {"type": "number"},
			"collision_mask": {"type": "number"},
		},
		"required": ["parent_path", "type", "name"],
		"additionalProperties": false,
	}, p._setup_physics_body, "physics"))

	t.append(GenericTool.new(ei, "setup_collision", "Add a CollisionShape2D/3D with a shape resource to a physics body.", {
		"type": "object",
		"properties": {
			"parent_path": {"type": "string"},
			"shape_type": {"type": "string", "description": "e.g. RectangleShape2D, CircleShape2D, BoxShape3D, SphereShape3D."},
			"name": {"type": "string"},
			"shape_properties": {"type": "object"},
		},
		"required": ["parent_path", "shape_type"],
		"additionalProperties": false,
	}, p._setup_collision, "physics"))

	t.append(GenericTool.new(ei, "set_physics_layers", "Set collision_layer and/or collision_mask bitmasks on a CollisionObject.", {
		"type": "object",
		"properties": {
			"node_path": {"type": "string"},
			"collision_layer": {"type": "number"},
			"collision_mask": {"type": "number"},
		},
		"required": ["node_path"],
		"additionalProperties": false,
	}, p._set_physics_layers, "physics"))

	t.append(GenericTool.new(ei, "add_raycast", "Add a RayCast2D or RayCast3D child node.", {
		"type": "object",
		"properties": {
			"parent_path": {"type": "string"},
			"dimension": {"type": "string", "description": "'2d' or '3d'."},
			"name": {"type": "string"},
			"target_position": {},
		},
		"required": ["parent_path"],
		"additionalProperties": false,
	}, p._add_raycast, "physics"))

	# -- Input Map (5) --
	t.append(GenericTool.new(ei, "add_input_action", "Add an InputMap action to project.godot.", {
		"type": "object",
		"properties": {"name": {"type": "string"}, "deadzone": {"type": "number"}},
		"required": ["name"],
		"additionalProperties": false,
	}, p._add_input_action, "input_map"))

	t.append(GenericTool.new(ei, "remove_input_action", "Remove an InputMap action (requires confirm=true).", {
		"type": "object",
		"properties": {"name": {"type": "string"}, "confirm": {"type": "boolean"}},
		"required": ["name", "confirm"],
		"additionalProperties": false,
	}, p._remove_input_action, "input_map"))

	t.append(GenericTool.new(ei, "add_input_event", "Bind a key, mouse, or joypad event to an InputMap action.", {
		"type": "object",
		"properties": {
			"action": {"type": "string"},
			"event_type": {"type": "string", "description": "key | mouse | joypad_button | joypad_motion"},
			"keycode": {"type": "string"},
			"button": {"type": "string"},
			"joy_button_index": {"type": "number"},
			"axis": {"type": "number"},
			"axis_value": {"type": "number"},
		},
		"required": ["action", "event_type"],
		"additionalProperties": false,
	}, p._add_input_event, "input_map"))

	t.append(GenericTool.new(ei, "get_input_action_events", "Inspect deadzone and bound events of an InputMap action.", {
		"type": "object",
		"properties": {"action": {"type": "string"}},
		"required": ["action"],
		"additionalProperties": false,
	}, p._get_input_action_events, "input_map"))

	t.append(GenericTool.new(ei, "clear_input_action_events", "Clear all events from an InputMap action (requires confirm=true).", {
		"type": "object",
		"properties": {"action": {"type": "string"}, "confirm": {"type": "boolean"}},
		"required": ["action", "confirm"],
		"additionalProperties": false,
	}, p._clear_input_action_events, "input_map"))

	# -- Audio (6) --
	t.append(GenericTool.new(ei, "get_audio_bus_layout", "List all audio buses, volumes, mute/solo, sends, and effects.", {
		"type": "object", "properties": {}, "additionalProperties": false,
	}, p._get_audio_bus_layout, "audio"))

	t.append(GenericTool.new(ei, "add_audio_bus", "Add a new audio bus to AudioServer.", {
		"type": "object",
		"properties": {"name": {"type": "string"}, "send": {"type": "string"}, "volume_db": {"type": "number"}},
		"required": ["name"],
		"additionalProperties": false,
	}, p._add_audio_bus, "audio"))

	t.append(GenericTool.new(ei, "remove_audio_bus", "Remove an audio bus by name (requires confirm=true).", {
		"type": "object",
		"properties": {"name": {"type": "string"}, "confirm": {"type": "boolean"}},
		"required": ["name", "confirm"],
		"additionalProperties": false,
	}, p._remove_audio_bus, "audio"))

	t.append(GenericTool.new(ei, "add_audio_bus_effect", "Add an AudioEffect instance to a named audio bus.", {
		"type": "object",
		"properties": {"bus_name": {"type": "string"}, "effect_type": {"type": "string"}},
		"required": ["bus_name", "effect_type"],
		"additionalProperties": false,
	}, p._add_audio_bus_effect, "audio"))

	t.append(GenericTool.new(ei, "remove_audio_bus_effect", "Remove an effect index from a named audio bus (requires confirm=true).", {
		"type": "object",
		"properties": {"bus_name": {"type": "string"}, "effect_index": {"type": "number"}, "confirm": {"type": "boolean"}},
		"required": ["bus_name", "effect_index", "confirm"],
		"additionalProperties": false,
	}, p._remove_audio_bus_effect, "audio"))

	t.append(GenericTool.new(ei, "add_audio_player", "Add an AudioStreamPlayer/2D/3D node with optional stream path.", {
		"type": "object",
		"properties": {
			"parent_path": {"type": "string"},
			"type": {"type": "string"},
			"name": {"type": "string"},
			"stream_path": {"type": "string"},
			"bus": {"type": "string"},
		},
		"required": ["parent_path"],
		"additionalProperties": false,
	}, p._add_audio_player, "audio"))

	# -- TileMap / TileSet (6 core) --
	t.append(GenericTool.new(ei, "tilemap_set_cell", "Set a cell on a TileMapLayer node.", {
		"type": "object",
		"properties": {
			"node_path": {"type": "string"},
			"coords": {},
			"source_id": {"type": "number"},
			"atlas_coords": {},
			"alternative_tile": {"type": "number"},
		},
		"required": ["node_path", "coords", "source_id", "atlas_coords"],
		"additionalProperties": false,
	}, p._tilemap_set_cell, "tilemap"))

	t.append(GenericTool.new(ei, "tilemap_get_cell", "Read cell data from a TileMapLayer node.", {
		"type": "object",
		"properties": {"node_path": {"type": "string"}, "coords": {}},
		"required": ["node_path", "coords"],
		"additionalProperties": false,
	}, p._tilemap_get_cell, "tilemap"))

	t.append(GenericTool.new(ei, "tilemap_fill_rect", "Fill a rectangular region of cells on a TileMapLayer.", {
		"type": "object",
		"properties": {
			"node_path": {"type": "string"},
			"origin": {},
			"size": {},
			"source_id": {"type": "number"},
			"atlas_coords": {},
		},
		"required": ["node_path", "origin", "size", "source_id", "atlas_coords"],
		"additionalProperties": false,
	}, p._tilemap_fill_rect, "tilemap"))

	t.append(GenericTool.new(ei, "tilemap_get_used_cells", "Return used cell coordinates on a TileMapLayer.", {
		"type": "object",
		"properties": {"node_path": {"type": "string"}},
		"required": ["node_path"],
		"additionalProperties": false,
	}, p._tilemap_get_used_cells, "tilemap"))

	t.append(GenericTool.new(ei, "tilemap_clear", "Clear all cells on a TileMapLayer (requires confirm=true).", {
		"type": "object",
		"properties": {"node_path": {"type": "string"}, "confirm": {"type": "boolean"}},
		"required": ["node_path", "confirm"],
		"additionalProperties": false,
	}, p._tilemap_clear, "tilemap"))

	t.append(GenericTool.new(ei, "create_tileset", "Create a new TileSet .tres resource.", {
		"type": "object",
		"properties": {"resource_path": {"type": "string"}, "tile_size": {}},
		"required": ["resource_path"],
		"additionalProperties": false,
	}, p._create_tileset, "tilemap"))

	# -- Theme / UI (5) --
	t.append(GenericTool.new(ei, "create_theme", "Create a new Theme .tres resource.", {
		"type": "object",
		"properties": {"resource_path": {"type": "string"}},
		"required": ["resource_path"],
		"additionalProperties": false,
	}, p._create_theme, "theme_ui"))

	t.append(GenericTool.new(ei, "set_theme_color", "Set a theme color override on a Control node or Theme resource.", {
		"type": "object",
		"properties": {
			"node_path": {"type": "string"},
			"name": {"type": "string"},
			"color": {},
		},
		"required": ["node_path", "name", "color"],
		"additionalProperties": false,
	}, p._set_theme_color, "theme_ui"))

	t.append(GenericTool.new(ei, "set_theme_font_size", "Set a theme font_size override on a Control node.", {
		"type": "object",
		"properties": {
			"node_path": {"type": "string"},
			"name": {"type": "string"},
			"font_size": {"type": "number"},
		},
		"required": ["node_path", "name", "font_size"],
		"additionalProperties": false,
	}, p._set_theme_font_size, "theme_ui"))

	t.append(GenericTool.new(ei, "set_theme_stylebox", "Assign a StyleBoxFlat override on a Control node.", {
		"type": "object",
		"properties": {
			"node_path": {"type": "string"},
			"name": {"type": "string"},
			"bg_color": {},
			"corner_radius": {"type": "number"},
		},
		"required": ["node_path", "name"],
		"additionalProperties": false,
	}, p._set_theme_stylebox, "theme_ui"))

	t.append(GenericTool.new(ei, "get_node_theme_overrides", "Inspect theme color and font_size overrides on a Control node.", {
		"type": "object",
		"properties": {"node_path": {"type": "string"}},
		"required": ["node_path"],
		"additionalProperties": false,
	}, p._get_node_theme_overrides, "theme_ui"))

	# -- Particles (3) --
	t.append(GenericTool.new(ei, "create_particles", "Create a GPUParticles2D/3D node with a ParticleProcessMaterial.", {
		"type": "object",
		"properties": {
			"parent_path": {"type": "string"},
			"dimension": {"type": "string"},
			"name": {"type": "string"},
			"amount": {"type": "number"},
		},
		"required": ["parent_path"],
		"additionalProperties": false,
	}, p._create_particles, "particles"))

	t.append(GenericTool.new(ei, "set_particle_material", "Set properties on a particle node's process_material.", {
		"type": "object",
		"properties": {"node_path": {"type": "string"}, "properties": {"type": "object"}},
		"required": ["node_path", "properties"],
		"additionalProperties": false,
	}, p._set_particle_material, "particles"))

	t.append(GenericTool.new(ei, "get_particle_material", "Read key properties from a particle node's process_material.", {
		"type": "object",
		"properties": {"node_path": {"type": "string"}},
		"required": ["node_path"],
		"additionalProperties": false,
	}, p._get_particle_material, "particles"))

	# -- Navigation (3) --
	t.append(GenericTool.new(ei, "setup_navigation_region", "Add a NavigationRegion2D or NavigationRegion3D node.", {
		"type": "object",
		"properties": {"parent_path": {"type": "string"}, "dimension": {"type": "string"}, "name": {"type": "string"}},
		"required": ["parent_path"],
		"additionalProperties": false,
	}, p._setup_navigation_region, "navigation"))

	t.append(GenericTool.new(ei, "setup_navigation_agent", "Add a NavigationAgent2D or NavigationAgent3D node.", {
		"type": "object",
		"properties": {"parent_path": {"type": "string"}, "dimension": {"type": "string"}, "name": {"type": "string"}},
		"required": ["parent_path"],
		"additionalProperties": false,
	}, p._setup_navigation_agent, "navigation"))

	t.append(GenericTool.new(ei, "set_navigation_layers", "Set navigation_layers bitmask on a NavigationRegion/Agent.", {
		"type": "object",
		"properties": {"node_path": {"type": "string"}, "layers": {"type": "number"}},
		"required": ["node_path", "layers"],
		"additionalProperties": false,
	}, p._set_navigation_layers, "navigation"))

	# -- Shaders (5) --
	t.append(GenericTool.new(ei, "create_shader", "Create a .gdshader file inside res://.", {
		"type": "object",
		"properties": {"shader_path": {"type": "string"}, "code": {"type": "string"}},
		"required": ["shader_path", "code"],
		"additionalProperties": false,
	}, p._create_shader, "shader"))

	t.append(GenericTool.new(ei, "read_shader", "Read a .gdshader file from res://.", {
		"type": "object",
		"properties": {"shader_path": {"type": "string"}},
		"required": ["shader_path"],
		"additionalProperties": false,
	}, p._read_shader, "shader"))

	t.append(GenericTool.new(ei, "assign_shader_material", "Assign a ShaderMaterial referencing shader_path to a CanvasItem or GeometryInstance3D.", {
		"type": "object",
		"properties": {"node_path": {"type": "string"}, "shader_path": {"type": "string"}},
		"required": ["node_path", "shader_path"],
		"additionalProperties": false,
	}, p._assign_shader_material, "shader"))

	t.append(GenericTool.new(ei, "set_shader_param", "Set a shader parameter on a node's ShaderMaterial.", {
		"type": "object",
		"properties": {"node_path": {"type": "string"}, "param": {"type": "string"}, "value": {}},
		"required": ["node_path", "param", "value"],
		"additionalProperties": false,
	}, p._set_shader_param, "shader"))

	t.append(GenericTool.new(ei, "get_shader_param", "Read a shader parameter from a node's ShaderMaterial.", {
		"type": "object",
		"properties": {"node_path": {"type": "string"}, "param": {"type": "string"}},
		"required": ["node_path", "param"],
		"additionalProperties": false,
	}, p._get_shader_param, "shader"))

	# -- 3D Scene (4) --
	t.append(GenericTool.new(ei, "add_mesh_instance", "Add a MeshInstance3D with an optional primitive mesh type.", {
		"type": "object",
		"properties": {
			"parent_path": {"type": "string"},
			"name": {"type": "string"},
			"mesh_type": {"type": "string", "description": "BoxMesh, SphereMesh, CylinderMesh, PlaneMesh, CapsuleMesh."},
		},
		"required": ["parent_path"],
		"additionalProperties": false,
	}, p._add_mesh_instance, "scene_3d"))

	t.append(GenericTool.new(ei, "setup_camera", "Add a Camera3D or Camera2D node with optional current=true.", {
		"type": "object",
		"properties": {
			"parent_path": {"type": "string"},
			"dimension": {"type": "string"},
			"name": {"type": "string"},
			"current": {"type": "boolean"},
		},
		"required": ["parent_path"],
		"additionalProperties": false,
	}, p._setup_camera, "scene_3d"))

	t.append(GenericTool.new(ei, "setup_lighting", "Add a DirectionalLight3D, OmniLight3D, or SpotLight3D.", {
		"type": "object",
		"properties": {
			"parent_path": {"type": "string"},
			"type": {"type": "string"},
			"name": {"type": "string"},
			"energy": {"type": "number"},
		},
		"required": ["parent_path"],
		"additionalProperties": false,
	}, p._setup_lighting, "scene_3d"))

	t.append(GenericTool.new(ei, "setup_environment", "Add a WorldEnvironment with a default Environment resource.", {
		"type": "object",
		"properties": {"parent_path": {"type": "string"}, "name": {"type": "string"}},
		"required": ["parent_path"],
		"additionalProperties": false,
	}, p._setup_environment, "scene_3d"))

	return t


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


func _add_child(parent: Node, child: Node, action: String) -> Dictionary:
	var root := _ei.get_edited_scene_root()
	var ur := _ei.get_editor_undo_redo()
	ur.create_action(action)
	ur.add_do_method(parent, "add_child", child, true)
	ur.add_do_method(child, "set_owner", root)
	ur.add_do_reference(child)
	ur.add_undo_method(parent, "remove_child", child)
	ur.commit_action()
	return {"ok": true, "path": str(root.get_path_to(child)), "type": child.get_class()}


func _setup_physics_body(args: Dictionary) -> Dictionary:
	var parent := _resolve(str(args.get("parent_path", ".")))
	var type_name := str(args.get("type", "CharacterBody2D"))
	if parent == null or not ClassDB.can_instantiate(type_name):
		return _err("Valid parent_path and physics body type are required.")
	var obj: Variant = ClassDB.instantiate(type_name)
	if not (obj is CollisionObject2D or obj is CollisionObject3D):
		if obj != null and not (obj is RefCounted):
			obj.free()
		return _err("'%s' is not a CollisionObject2D/3D." % type_name)
	var body := obj as Node
	body.name = str(args.get("name", type_name))
	if args.has("collision_layer"):
		body.set("collision_layer", int(args["collision_layer"]))
	if args.has("collision_mask"):
		body.set("collision_mask", int(args["collision_mask"]))
	return _add_child(parent, body, "Add physics body %s" % body.name)


func _setup_collision(args: Dictionary) -> Dictionary:
	var parent := _resolve(str(args.get("parent_path", ".")))
	var shape_type := str(args.get("shape_type", ""))
	if parent == null or not ClassDB.can_instantiate(shape_type):
		return _err("Valid parent_path and shape_type are required.")
	var shape: Variant = ClassDB.instantiate(shape_type)
	if not (shape is Shape2D or shape is Shape3D):
		if shape != null and not (shape is RefCounted):
			shape.free()
		return _err("'%s' is not a Shape2D/3D." % shape_type)
	var props: Variant = args.get("shape_properties", {})
	if props is Dictionary:
		_apply_coerced_props(shape, props)
	var col: Node = CollisionShape2D.new() if shape is Shape2D else CollisionShape3D.new()
	col.name = str(args.get("name", "CollisionShape"))
	col.set("shape", shape)
	return _add_child(parent, col, "Add collision shape %s" % col.name)


func _apply_coerced_props(obj: Object, props: Dictionary) -> void:
	for k in props:
		var pname := str(k)
		var ptype := -1
		for info in obj.get_property_list():
			if str(info.get("name", "")) == pname:
				ptype = int(info.get("type", TYPE_NIL))
				break
		if ptype == -1:
			continue
		if ptype == TYPE_OBJECT:
			var r := Coerce.object_from_json(props[k])
			if bool(r.get("ok", false)):
				obj.set(pname, r["value"])
		else:
			obj.set(pname, Coerce.from_json(props[k], ptype))


func _set_physics_layers(args: Dictionary) -> Dictionary:
	var node := _resolve(str(args.get("node_path", ".")))
	if not (node is CollisionObject2D or node is CollisionObject3D):
		return _err("Node is not a CollisionObject2D/3D.")
	if args.has("collision_layer"):
		node.set("collision_layer", int(args["collision_layer"]))
	if args.has("collision_mask"):
		node.set("collision_mask", int(args["collision_mask"]))
	return {"ok": true, "collision_layer": node.get("collision_layer"), "collision_mask": node.get("collision_mask")}


func _add_raycast(args: Dictionary) -> Dictionary:
	var parent := _resolve(str(args.get("parent_path", ".")))
	if parent == null:
		return _err("parent_path not found.")
	var is_3d := str(args.get("dimension", "2d")).to_lower() == "3d"
	var rc: Node = RayCast3D.new() if is_3d else RayCast2D.new()
	rc.name = str(args.get("name", "RayCast3D" if is_3d else "RayCast2D"))
	if args.has("target_position"):
		rc.set("target_position", Coerce.from_json(args["target_position"], TYPE_VECTOR3 if is_3d else TYPE_VECTOR2))
	return _add_child(parent, rc, "Add raycast %s" % rc.name)


func _add_input_action(args: Dictionary) -> Dictionary:
	var name := str(args.get("name", "")).strip_edges()
	if name.is_empty():
		return _err("name is required")
	var key := "input/" + name
	if ProjectSettings.has_setting(key):
		return _err("Input action already exists: %s" % name)
	ProjectSettings.set_setting(key, {"deadzone": float(args.get("deadzone", 0.5)), "events": []})
	ProjectSettings.save()
	return {"ok": true, "name": name, "added": true}


func _remove_input_action(args: Dictionary) -> Dictionary:
	if not bool(args.get("confirm", false)):
		return _err("remove_input_action requires confirm=true.")
	var name := str(args.get("name", "")).strip_edges()
	var key := "input/" + name
	if not ProjectSettings.has_setting(key):
		return _err("Input action not found: %s" % name)
	ProjectSettings.set_setting(key, null)
	ProjectSettings.save()
	return {"ok": true, "name": name, "removed": true}


func _add_input_event(args: Dictionary) -> Dictionary:
	var action := str(args.get("action", "")).strip_edges()
	var key := "input/" + action
	if not ProjectSettings.has_setting(key):
		return _err("Input action not found: %s" % action)
	var data: Dictionary = (ProjectSettings.get_setting(key) as Dictionary).duplicate(true)
	var events: Array = data.get("events", [])
	var ev_type := str(args.get("event_type", ""))
	var ev: InputEvent = null
	match ev_type:
		"key":
			var ke := InputEventKey.new()
			ke.keycode = OS.find_keycode_from_string(str(args.get("keycode", "")))
			ev = ke
		"mouse":
			var mb := InputEventMouseButton.new()
			match str(args.get("button", "left")):
				"left": mb.button_index = MOUSE_BUTTON_LEFT
				"right": mb.button_index = MOUSE_BUTTON_RIGHT
				"middle": mb.button_index = MOUSE_BUTTON_MIDDLE
				"wheel_up": mb.button_index = MOUSE_BUTTON_WHEEL_UP
				"wheel_down": mb.button_index = MOUSE_BUTTON_WHEEL_DOWN
				_: return _err("Unknown mouse button")
			ev = mb
		"joypad_button":
			var jb := InputEventJoypadButton.new()
			jb.button_index = int(args.get("joy_button_index", 0))
			ev = jb
		"joypad_motion":
			var jm := InputEventJoypadMotion.new()
			jm.axis = int(args.get("axis", 0))
			jm.axis_value = float(args.get("axis_value", 1.0))
			ev = jm
		_:
			return _err("Unknown event_type: %s" % ev_type)
	events.append(ev)
	data["events"] = events
	ProjectSettings.set_setting(key, data)
	ProjectSettings.save()
	return {"ok": true, "action": action, "event_index": events.size() - 1}


func _get_input_action_events(args: Dictionary) -> Dictionary:
	var action := str(args.get("action", "")).strip_edges()
	var key := "input/" + action
	if not ProjectSettings.has_setting(key):
		return _err("Input action not found: %s" % action)
	var raw_data: Variant = ProjectSettings.get_setting(key)
	if not (raw_data is Dictionary):
		return _err("Input action setting is malformed: %s" % action)
	var data: Dictionary = raw_data
	var out: Array = []
	for ev in data.get("events", []):
		out.append(str(ev.as_text()) if ev is InputEvent else str(ev))
	return {"ok": true, "action": action, "deadzone": float(data.get("deadzone", 0.5)), "events": out}


func _clear_input_action_events(args: Dictionary) -> Dictionary:
	if not bool(args.get("confirm", false)):
		return _err("clear_input_action_events requires confirm=true.")
	var action := str(args.get("action", "")).strip_edges()
	var key := "input/" + action
	if not ProjectSettings.has_setting(key):
		return _err("Input action not found: %s" % action)
	var data: Dictionary = (ProjectSettings.get_setting(key) as Dictionary).duplicate(true)
	data["events"] = []
	ProjectSettings.set_setting(key, data)
	ProjectSettings.save()
	return {"ok": true, "action": action, "cleared": true}


func _get_audio_bus_layout(_args: Dictionary) -> Dictionary:
	var buses: Array = []
	for i in range(AudioServer.bus_count):
		var effects: Array = []
		for e in range(AudioServer.get_bus_effect_count(i)):
			effects.append(AudioServer.get_bus_effect(i, e).get_class())
		buses.append({
			"index": i,
			"name": AudioServer.get_bus_name(i),
			"volume_db": AudioServer.get_bus_volume_db(i),
			"mute": AudioServer.is_bus_mute(i),
			"solo": AudioServer.is_bus_solo(i),
			"send": AudioServer.get_bus_send(i),
			"effects": effects,
		})
	return {"ok": true, "buses": buses}


func _add_audio_bus(args: Dictionary) -> Dictionary:
	var name := str(args.get("name", "")).strip_edges()
	if name.is_empty():
		return _err("name is required")
	var idx := AudioServer.bus_count
	AudioServer.add_bus(idx)
	AudioServer.set_bus_name(idx, name)
	AudioServer.set_bus_send(idx, str(args.get("send", "Master")))
	if args.has("volume_db"):
		AudioServer.set_bus_volume_db(idx, float(args["volume_db"]))
	return {"ok": true, "index": idx, "name": name}


func _remove_audio_bus(args: Dictionary) -> Dictionary:
	if not bool(args.get("confirm", false)):
		return _err("remove_audio_bus requires confirm=true.")
	var idx := AudioServer.get_bus_index(str(args.get("name", "")))
	if idx <= 0:
		return _err("Audio bus not found or cannot remove Master.")
	AudioServer.remove_bus(idx)
	return {"ok": true, "removed": true}


func _add_audio_bus_effect(args: Dictionary) -> Dictionary:
	var idx := AudioServer.get_bus_index(str(args.get("bus_name", "")))
	if idx < 0:
		return _err("Audio bus not found.")
	var eff_type := str(args.get("effect_type", ""))
	if not ClassDB.can_instantiate(eff_type):
		return _err("Cannot instantiate effect_type: %s" % eff_type)
	var eff: Variant = ClassDB.instantiate(eff_type)
	if not (eff is AudioEffect):
		if eff != null and not (eff is RefCounted):
			eff.free()
		return _err("'%s' is not an AudioEffect." % eff_type)
	AudioServer.add_bus_effect(idx, eff as AudioEffect)
	return {"ok": true, "bus_name": AudioServer.get_bus_name(idx), "effect_type": eff_type}


func _remove_audio_bus_effect(args: Dictionary) -> Dictionary:
	if not bool(args.get("confirm", false)):
		return _err("remove_audio_bus_effect requires confirm=true.")
	var idx := AudioServer.get_bus_index(str(args.get("bus_name", "")))
	var eff_idx := int(args.get("effect_index", -1))
	if idx < 0 or eff_idx < 0 or eff_idx >= AudioServer.get_bus_effect_count(idx):
		return _err("Invalid bus or effect index.")
	AudioServer.remove_bus_effect(idx, eff_idx)
	return {"ok": true, "removed": true}


func _add_audio_player(args: Dictionary) -> Dictionary:
	var parent := _resolve(str(args.get("parent_path", ".")))
	if parent == null:
		return _err("parent_path not found.")
	var type_name := str(args.get("type", "AudioStreamPlayer"))
	if type_name not in ["AudioStreamPlayer", "AudioStreamPlayer2D", "AudioStreamPlayer3D"]:
		return _err("type must be AudioStreamPlayer, AudioStreamPlayer2D, or AudioStreamPlayer3D")
	var player := ClassDB.instantiate(type_name) as Node
	player.name = str(args.get("name", type_name))
	player.set("bus", str(args.get("bus", "Master")))
	var sp := str(args.get("stream_path", ""))
	if not sp.is_empty() and ResourceLoader.exists(sp):
		player.set("stream", ResourceLoader.load(sp))
	return _add_child(parent, player, "Add %s" % player.name)


func _tilemap_set_cell(args: Dictionary) -> Dictionary:
	var node := _resolve(str(args.get("node_path", "")))
	if not (node is TileMapLayer):
		return _err("node_path must be a TileMapLayer.")
	var coords: Vector2i = Coerce.from_json(args.get("coords"), TYPE_VECTOR2I)
	var atlas: Vector2i = Coerce.from_json(args.get("atlas_coords"), TYPE_VECTOR2I)
	var layer := node as TileMapLayer
	layer.set_cell(coords, int(args.get("source_id", 0)), atlas, int(args.get("alternative_tile", 0)))
	layer.notify_runtime_tile_data_update()
	return {"ok": true, "coords": Coerce.to_json(coords)}


func _tilemap_get_cell(args: Dictionary) -> Dictionary:
	var node := _resolve(str(args.get("node_path", "")))
	if not (node is TileMapLayer):
		return _err("node_path must be a TileMapLayer.")
	var coords: Vector2i = Coerce.from_json(args.get("coords"), TYPE_VECTOR2I)
	var layer := node as TileMapLayer
	return {
		"ok": true,
		"source_id": layer.get_cell_source_id(coords),
		"atlas_coords": Coerce.to_json(layer.get_cell_atlas_coords(coords)),
	}


func _tilemap_fill_rect(args: Dictionary) -> Dictionary:
	var node := _resolve(str(args.get("node_path", "")))
	if not (node is TileMapLayer):
		return _err("node_path must be a TileMapLayer.")
	var layer := node as TileMapLayer
	var origin: Vector2i = Coerce.from_json(args.get("origin"), TYPE_VECTOR2I)
	var size: Vector2i = Coerce.from_json(args.get("size"), TYPE_VECTOR2I)
	var src := int(args.get("source_id", 0))
	var atlas: Vector2i = Coerce.from_json(args.get("atlas_coords"), TYPE_VECTOR2I)
	var count := 0
	for y in range(origin.y, origin.y + maxi(0, size.y)):
		for x in range(origin.x, origin.x + maxi(0, size.x)):
			layer.set_cell(Vector2i(x, y), src, atlas, 0)
			count += 1
	layer.notify_runtime_tile_data_update()
	return {"ok": true, "filled": count}


func _tilemap_get_used_cells(args: Dictionary) -> Dictionary:
	var node := _resolve(str(args.get("node_path", "")))
	if not (node is TileMapLayer):
		return _err("node_path must be a TileMapLayer.")
	return {"ok": true, "cells": Coerce.to_json((node as TileMapLayer).get_used_cells())}


func _tilemap_clear(args: Dictionary) -> Dictionary:
	if not bool(args.get("confirm", false)):
		return _err("tilemap_clear requires confirm=true.")
	var node := _resolve(str(args.get("node_path", "")))
	if not (node is TileMapLayer):
		return _err("node_path must be a TileMapLayer.")
	var layer := node as TileMapLayer
	layer.clear()
	layer.notify_runtime_tile_data_update()
	return {"ok": true, "cleared": true}


func _create_tileset(args: Dictionary) -> Dictionary:
	var path := MCPPathsRef.normalize_to_res(str(args.get("resource_path", "")))
	var path_err := MCPPathsRef.res_path_error(path)
	if not path_err.is_empty():
		return _err(path_err)
	var ts := TileSet.new()
	if args.has("tile_size"):
		var tile_sz: Vector2i = Coerce.from_json(args["tile_size"], TYPE_VECTOR2I)
		ts.tile_size = tile_sz
	var err := ResourceSaver.save(ts, path)
	if err != OK:
		return _err("Failed to save TileSet: %s" % error_string(err))
	_ei.get_resource_filesystem().update_file(path)
	return {"ok": true, "resource_path": path}


func _create_theme(args: Dictionary) -> Dictionary:
	var path := MCPPathsRef.normalize_to_res(str(args.get("resource_path", "")))
	var path_err := MCPPathsRef.res_path_error(path)
	if not path_err.is_empty():
		return _err(path_err)
	var theme := Theme.new()
	var err := ResourceSaver.save(theme, path)
	if err != OK:
		return _err("Failed to save Theme: %s" % error_string(err))
	_ei.get_resource_filesystem().update_file(path)
	return {"ok": true, "resource_path": path}


func _set_theme_color(args: Dictionary) -> Dictionary:
	var node := _resolve(str(args.get("node_path", "")))
	if not (node is Control):
		return _err("node_path must be a Control.")
	var col: Color = Coerce.from_json(args.get("color"), TYPE_COLOR)
	(node as Control).add_theme_color_override(str(args.get("name", "")), col)
	return {"ok": true, "name": str(args.get("name")), "color": Coerce.to_json(col)}


func _set_theme_font_size(args: Dictionary) -> Dictionary:
	var node := _resolve(str(args.get("node_path", "")))
	if not (node is Control):
		return _err("node_path must be a Control.")
	var sz := int(args.get("font_size", 16))
	(node as Control).add_theme_font_size_override(str(args.get("name", "")), sz)
	return {"ok": true, "name": str(args.get("name")), "font_size": sz}


func _set_theme_stylebox(args: Dictionary) -> Dictionary:
	var node := _resolve(str(args.get("node_path", "")))
	if not (node is Control):
		return _err("node_path must be a Control.")
	var sb := StyleBoxFlat.new()
	if args.has("bg_color"):
		var bg: Color = Coerce.from_json(args["bg_color"], TYPE_COLOR)
		sb.bg_color = bg
	if args.has("corner_radius"):
		sb.set_corner_radius_all(int(args["corner_radius"]))
	(node as Control).add_theme_stylebox_override(str(args.get("name", "")), sb)
	return {"ok": true, "name": str(args.get("name"))}


func _get_node_theme_overrides(args: Dictionary) -> Dictionary:
	var node := _resolve(str(args.get("node_path", "")))
	if not (node is Control):
		return _err("node_path must be a Control.")
	var ctrl := node as Control
	var colors: Dictionary = {}
	var sizes: Dictionary = {}
	for k in ["font_color", "font_hover_color", "font_pressed_color"]:
		if ctrl.has_theme_color_override(k):
			colors[k] = Coerce.to_json(ctrl.get_theme_color(k))
	for k in ["font_size"]:
		if ctrl.has_theme_font_size_override(k):
			sizes[k] = ctrl.get_theme_font_size(k)
	return {"ok": true, "colors": colors, "font_sizes": sizes}


func _create_particles(args: Dictionary) -> Dictionary:
	var parent := _resolve(str(args.get("parent_path", ".")))
	if parent == null:
		return _err("parent_path not found.")
	var is_3d := str(args.get("dimension", "2d")).to_lower() == "3d"
	var node: Node = GPUParticles3D.new() if is_3d else GPUParticles2D.new()
	node.name = str(args.get("name", "GPUParticles3D" if is_3d else "GPUParticles2D"))
	node.set("amount", maxi(1, int(args.get("amount", 16))))
	node.set("process_material", ParticleProcessMaterial.new())
	return _add_child(parent, node, "Create particles %s" % node.name)


func _set_particle_material(args: Dictionary) -> Dictionary:
	var node := _resolve(str(args.get("node_path", "")))
	if node == null or not (node.get("process_material") is ParticleProcessMaterial):
		return _err("Node has no ParticleProcessMaterial.")
	var mat := node.get("process_material") as ParticleProcessMaterial
	var props: Variant = args.get("properties", {})
	if props is Dictionary:
		_apply_coerced_props(mat, props)
	return {"ok": true}


func _get_particle_material(args: Dictionary) -> Dictionary:
	var node := _resolve(str(args.get("node_path", "")))
	if node == null or not (node.get("process_material") is ParticleProcessMaterial):
		return _err("Node has no ParticleProcessMaterial.")
	var mat := node.get("process_material") as ParticleProcessMaterial
	return {
		"ok": true,
		"gravity": Coerce.to_json(mat.gravity),
		"scale_min": mat.scale_min,
		"scale_max": mat.scale_max,
		"color": Coerce.to_json(mat.color),
	}


func _setup_navigation_region(args: Dictionary) -> Dictionary:
	var parent := _resolve(str(args.get("parent_path", ".")))
	if parent == null:
		return _err("parent_path not found.")
	var is_3d := str(args.get("dimension", "2d")).to_lower() == "3d"
	var node: Node = NavigationRegion3D.new() if is_3d else NavigationRegion2D.new()
	node.name = str(args.get("name", "NavigationRegion3D" if is_3d else "NavigationRegion2D"))
	return _add_child(parent, node, "Add navigation region %s" % node.name)


func _setup_navigation_agent(args: Dictionary) -> Dictionary:
	var parent := _resolve(str(args.get("parent_path", ".")))
	if parent == null:
		return _err("parent_path not found.")
	var is_3d := str(args.get("dimension", "2d")).to_lower() == "3d"
	var node: Node = NavigationAgent3D.new() if is_3d else NavigationAgent2D.new()
	node.name = str(args.get("name", "NavigationAgent3D" if is_3d else "NavigationAgent2D"))
	return _add_child(parent, node, "Add navigation agent %s" % node.name)


func _set_navigation_layers(args: Dictionary) -> Dictionary:
	var node := _resolve(str(args.get("node_path", "")))
	if node == null:
		return _err("node not found.")
	node.set("navigation_layers", int(args.get("layers", 1)))
	return {"ok": true, "navigation_layers": node.get("navigation_layers")}


func _create_shader(args: Dictionary) -> Dictionary:
	var path := MCPPathsRef.normalize_to_res(str(args.get("shader_path", "")))
	var path_err := MCPPathsRef.res_path_error(path)
	if not path_err.is_empty():
		return _err(path_err)
	if not path.ends_with(".gdshader"):
		return _err("shader_path must end with .gdshader")
	var base_abs := ProjectSettings.globalize_path(path.get_base_dir())
	if not DirAccess.dir_exists_absolute(base_abs):
		DirAccess.make_dir_recursive_absolute(base_abs)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return _err("Failed to write shader.")
	file.store_string(str(args.get("code", "")))
	file.close()
	_ei.get_resource_filesystem().update_file(path)
	return {"ok": true, "shader_path": path}


func _read_shader(args: Dictionary) -> Dictionary:
	var path := MCPPathsRef.normalize_to_res(str(args.get("shader_path", "")))
	var path_err := MCPPathsRef.res_path_error(path)
	if not path_err.is_empty() or not FileAccess.file_exists(path):
		return _err("Shader not found: %s" % path)
	return {"ok": true, "shader_path": path, "code": FileAccess.get_file_as_string(path)}


func _assign_shader_material(args: Dictionary) -> Dictionary:
	var node := _resolve(str(args.get("node_path", "")))
	var path := MCPPathsRef.normalize_to_res(str(args.get("shader_path", "")))
	if node == null or not ResourceLoader.exists(path):
		return _err("node_path or shader_path not found.")
	var shader: Variant = ResourceLoader.load(path)
	if not (shader is Shader):
		return _err("Resource is not a Shader.")
	var mat := ShaderMaterial.new()
	mat.shader = shader as Shader
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).material_override = mat
	elif node is CanvasItem:
		(node as CanvasItem).material = mat
	else:
		return _err("Node must be CanvasItem or GeometryInstance3D.")
	return {"ok": true, "shader_path": path}


func _get_shader_mat(node: Node) -> ShaderMaterial:
	if node is CanvasItem and (node as CanvasItem).material is ShaderMaterial:
		return (node as CanvasItem).material as ShaderMaterial
	if node is GeometryInstance3D and (node as GeometryInstance3D).material_override is ShaderMaterial:
		return (node as GeometryInstance3D).material_override as ShaderMaterial
	return null


func _coerce_shader_value(raw: Variant) -> Variant:
	if raw is Dictionary:
		var d := raw as Dictionary
		if d.has("r") and d.has("g") and d.has("b"):
			return Coerce.from_json(d, TYPE_COLOR)
		if d.has("x") and d.has("y") and d.has("z") and d.has("w"):
			return Coerce.from_json(d, TYPE_VECTOR4)
		if d.has("x") and d.has("y") and d.has("z"):
			return Coerce.from_json(d, TYPE_VECTOR3)
		if d.has("x") and d.has("y"):
			return Coerce.from_json(d, TYPE_VECTOR2)
	elif raw is String and (raw as String).is_valid_html_color():
		return Color.html(raw as String)
	return raw


func _set_shader_param(args: Dictionary) -> Dictionary:
	var mat := _get_shader_mat(_resolve(str(args.get("node_path", ""))))
	if mat == null:
		return _err("Node has no ShaderMaterial.")
	mat.set_shader_parameter(str(args.get("param", "")), _coerce_shader_value(args.get("value")))
	return {"ok": true, "param": str(args.get("param", ""))}


func _get_shader_param(args: Dictionary) -> Dictionary:
	var mat := _get_shader_mat(_resolve(str(args.get("node_path", ""))))
	if mat == null:
		return _err("Node has no ShaderMaterial.")
	var p := str(args.get("param", ""))
	return {"ok": true, "param": p, "value": Coerce.to_json(mat.get_shader_parameter(p))}


func _add_mesh_instance(args: Dictionary) -> Dictionary:
	var parent := _resolve(str(args.get("parent_path", ".")))
	if parent == null:
		return _err("parent_path not found.")
	var mi := MeshInstance3D.new()
	mi.name = str(args.get("name", "MeshInstance3D"))
	var mesh_type := str(args.get("mesh_type", "BoxMesh"))
	if ClassDB.can_instantiate(mesh_type):
		var m: Variant = ClassDB.instantiate(mesh_type)
		if m is Mesh:
			mi.mesh = m as Mesh
	return _add_child(parent, mi, "Add %s" % mi.name)


func _setup_camera(args: Dictionary) -> Dictionary:
	var parent := _resolve(str(args.get("parent_path", ".")))
	if parent == null:
		return _err("parent_path not found.")
	var is_3d := str(args.get("dimension", "3d")).to_lower() == "3d"
	var cam: Node = Camera3D.new() if is_3d else Camera2D.new()
	cam.name = str(args.get("name", "Camera3D" if is_3d else "Camera2D"))
	if bool(args.get("current", true)):
		cam.set("current" if is_3d else "enabled", true)
	return _add_child(parent, cam, "Add %s" % cam.name)


func _setup_lighting(args: Dictionary) -> Dictionary:
	var parent := _resolve(str(args.get("parent_path", ".")))
	if parent == null:
		return _err("parent_path not found.")
	var lt := str(args.get("type", "DirectionalLight3D"))
	if lt not in ["DirectionalLight3D", "OmniLight3D", "SpotLight3D"]:
		return _err("Unsupported light type: %s" % lt)
	var light := ClassDB.instantiate(lt) as Node
	light.name = str(args.get("name", lt))
	if args.has("energy"):
		light.set("light_energy", float(args["energy"]))
	return _add_child(parent, light, "Add %s" % light.name)


func _setup_environment(args: Dictionary) -> Dictionary:
	var parent := _resolve(str(args.get("parent_path", ".")))
	if parent == null:
		return _err("parent_path not found.")
	var we := WorldEnvironment.new()
	we.name = str(args.get("name", "WorldEnvironment"))
	we.environment = Environment.new()
	return _add_child(parent, we, "Add WorldEnvironment")
