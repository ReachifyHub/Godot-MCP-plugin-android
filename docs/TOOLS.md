# Godot MCP Android — Complete Tool Catalog (v0.6.6)

Total registered tools: **163** across **32** categories (**18** preserved original tools + **143** ported HybridIndie tools + **2** Exa web tools).

All tools are exposed over both transports:
- **HTTP JSON-RPC**: `http://127.0.0.1:8765/` and `http://127.0.0.1:8765/rpc` (`GET /health` for liveness)
- **WebSocket JSON-RPC**: `ws://127.0.0.1:8766`

`tools/list` returns all tools by default for full GPT Mobile backwards compatibility. You may also pass `{"category": "<name>"}` to filter by category.

## Legend
- **Original**: Preserved from `godot-mcp-android v0.3.2` with unchanged name and behavior.
- **Ported**: Adapted from `hybridindie/godot-mcp` into pure GDScript.
- **Direct Android**: Runs directly inside the Godot 4.8 Android editor.
- **Adapted**: Pure GDScript replacement for a desktop/CLI tool (see [ANDROID_COMPATIBILITY.md](ANDROID_COMPATIBILITY.md)).
- **Probe-Gated**: Requires `res://addons/godot_mcp_android/scripts/runtime/mcp_runtime_probe.gd` added as an autoload while running a scene.
- **Confirm**: Destructive operation — requires `"confirm": true`.

## Summary by Category

| Category | Count |
|---|---|
| `analysis` | 1 |
| `animation` | 8 |
| `asset_import` | 2 |
| `audio` | 6 |
| `batch` | 3 |
| `composite` | 4 |
| `core` | 4 |
| `debugger` | 10 |
| `diagnostics` | 4 |
| `editor` | 1 |
| `export` | 1 |
| `filesystem` | 5 |
| `input` | 7 |
| `input_map` | 5 |
| `inspection` | 11 |
| `navigation` | 3 |
| `particles` | 3 |
| `physics` | 4 |
| `profiling` | 2 |
| `project` | 9 |
| `project_scaffold` | 1 |
| `resources_edit` | 5 |
| `runtime` | 10 |
| `scene` | 6 |
| `scene_3d` | 4 |
| `scene_edit` | 17 |
| `scripts` | 7 |
| `shader` | 5 |
| `system` | 2 |
| `theme_ui` | 5 |
| `tilemap` | 6 |
| `web` | 2 |

## Category: `analysis` (1)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `validate_project` | Ported | Direct Android | — | — | Validate project.godot main_scene, autoloads, and all .tscn/.tres references. |

## Category: `animation` (8)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `add_animation_track` | Ported | Direct Android | `node_path`, `animation`, `track_path` | — | Add a track to an existing animation. |
| `add_state_machine_state` | Ported | Direct Android | `tree_path`, `state_name`, `animation` | — | Add an animation state to an AnimationNodeStateMachine. |
| `create_animation` | Ported | Direct Android | `node_path`, `name` | — | Create a new Animation on an AnimationPlayer node. |
| `create_animation_tree` | Ported | Direct Android | `parent_path` | — | Create an AnimationTree node under parent_path. |
| `get_animation` | Ported | Direct Android | `node_path`, `animation` | — | Inspect tracks and keyframes of an animation on an AnimationPlayer. |
| `insert_keyframe` | Ported | Direct Android | `node_path`, `animation`, `track`, `time`, `value` | — | Insert a keyframe on an animation track. |
| `list_animations` | Ported | Direct Android | `node_path` | — | List all animations in an AnimationPlayer. |
| `set_blend_tree_node` | Ported | Direct Android | `tree_path`, `node_name`, `node_type` | — | Add or replace a node inside an AnimationNodeBlendTree. |

## Category: `asset_import` (2)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `get_import_status` | Ported | Adapted | `path` | — | Check whether a project asset exists and has a .import sidecar. |
| `import_asset` | Ported | Adapted | `dest_path`, `base64_data` | — | Write a base64-encoded asset into res:// and trigger reimport. |

## Category: `audio` (6)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `add_audio_bus` | Ported | Direct Android | `name` | — | Add a new audio bus to AudioServer. |
| `add_audio_bus_effect` | Ported | Direct Android | `bus_name`, `effect_type` | — | Add an AudioEffect instance to a named audio bus. |
| `add_audio_player` | Ported | Direct Android | `parent_path` | — | Add an AudioStreamPlayer/2D/3D node with optional stream path. |
| `get_audio_bus_layout` | Ported | Direct Android | — | — | List all audio buses, volumes, mute/solo, sends, and effects. |
| `remove_audio_bus` | Ported | Direct Android | `name`, `confirm` | `confirm: true` | Remove an audio bus by name (requires confirm=true). |
| `remove_audio_bus_effect` | Ported | Direct Android | `bus_name`, `effect_index`, `confirm` | `confirm: true` | Remove an effect index from a named audio bus (requires confirm=true). |

## Category: `batch` (3)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `batch_set_property` | Ported | Direct Android | `node_paths`, `property`, `value` | — | Set one property across multiple node paths in one call. |
| `find_nodes_by_type` | Ported | Direct Android | `type` | — | Find all nodes in the edited scene inheriting a Godot class. |
| `get_dependencies` | Ported | Direct Android | `path` | — | Return ResourceLoader dependencies for a scene or resource. |

## Category: `composite` (4)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `apply_node_edits` | Ported | Direct Android | `node_path`, `properties` | — | Apply a dictionary of properties to a single node in one call. |
| `batch_create_nodes` | Ported | Direct Android | `nodes` | — | Create multiple nodes in a single RPC call. |
| `compose_node` | Ported | Direct Android | `parent_path`, `type`, `name` | — | Create a node, set its properties, groups, and optional script in one call. |
| `run_commands` | Ported | Direct Android | `commands` | — | Execute multiple MCP tool calls sequentially in one JSON-RPC round-trip. |

## Category: `core` (4)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `get_addon_info` | Ported | Direct Android | — | — | Return plugin version, Godot version, platform, and registered tool count. |
| `list_history` | Ported | Direct Android | — | — | Inspect the active scene UndoRedo history state and recent action names. |
| `redo` | Ported | Direct Android | — | — | Redo the last N undone actions in the active scene undo history. |
| `undo` | Ported | Direct Android | — | — | Undo the last N actions in the active scene undo history. |

## Category: `debugger` (10)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `clear_breakpoints` | Ported | Direct Android | — | — | Clear all breakpoints tracked by the MCP debugger plugin. |
| `continue_execution` | Ported | Direct Android | — | — | Resume a paused debugger session. |
| `evaluate_expression` | Ported | Probe-Gated | `expression` | — | Evaluate a GDScript expression inside the running game probe. |
| `force_break` | Ported | Probe-Gated | — | — | Ask the running game probe to trigger a breakpoint on the next frame. |
| `get_debug_break_state` | Ported | Direct Android | — | — | Report whether the active debug session is breaked and breakpoint count. |
| `remove_breakpoint` | Ported | Direct Android | `path`, `line` | — | Remove a script breakpoint from the editor debugger. |
| `set_breakpoint` | Ported | Direct Android | `path`, `line` | — | Set a script breakpoint in the editor debugger. |
| `step_into` | Ported | Direct Android | — | — | Step into the current call in a paused debugger session. |
| `step_out` | Ported | Direct Android | — | — | Step out of the current frame in a paused debugger session. |
| `step_over` | Ported | Direct Android | — | — | Step over the current line in a paused debugger session. |

## Category: `diagnostics` (4)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `get_editor_log` | Original | Direct Android | — | — | Return live Godot editor logs, prints, warnings, errors, script errors, and shader errors (with optional file log fallback). |
| `get_resource_uid` | Original | Direct Android | `path` | — | Return the Godot ResourceUID for a project resource path. |
| `scan_filesystem` | Original | Direct Android | — | — | Ask the Godot editor resource filesystem to rescan project files. |
| `validate_resource` | Original | Direct Android | `path` | — | Validate that a project resource exists, loads, and has valid external resource references. |

## Category: `editor` (1)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `get_project_info` | Original | Direct Android | — | — | Return basic information about the current Godot project and editor context. |

## Category: `export` (1)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `get_export_info` | Ported | Adapted | — | — | Read export preset summary from export_presets.cfg without running desktop export CLI. |

## Category: `filesystem` (5)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `edit_file` | Original | Direct Android | `path`, `old_string`, `new_string` | — | Find and replace text in a project file by exact string match. |
| `grep` | Original | Direct Android | `pattern` | — | Search file contents in the project using a regex pattern. |
| `list_files` | Original | Direct Android | — | — | List files and directories under a project-relative path. |
| `read_file` | Original | Direct Android | `path` | — | Read a UTF-8 text file from the current project. |
| `write_file` | Original | Direct Android | `path`, `text` | — | Write a UTF-8 text file inside the current project. |

## Category: `input` (7)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `get_input_stats` | Ported | Direct Android | — | — | Return injected input acknowledgement count for the active game session. |
| `play_input_sequence` | Ported | Probe-Gated | `events` | — | Send a sequence of key/mouse/action events to the running game probe. |
| `record_input` | Ported | Probe-Gated | — | — | Begin recording live user input inside the running game probe. |
| `simulate_action` | Ported | Probe-Gated | `action` | — | Send a synthesized InputMap action event to the running game probe. |
| `simulate_key` | Ported | Probe-Gated | `key` | — | Send a synthesized key press/release to the running game probe. |
| `simulate_mouse` | Ported | Probe-Gated | `x`, `y` | — | Send a synthesized mouse move or button event to the running game probe. |
| `stop_recording` | Ported | Probe-Gated | — | — | Stop recording live user input and return recorded events. |

## Category: `input_map` (5)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `add_input_action` | Ported | Direct Android | `name` | — | Add an InputMap action to project.godot. |
| `add_input_event` | Ported | Direct Android | `action`, `event_type` | — | Bind a key, mouse, or joypad event to an InputMap action. |
| `clear_input_action_events` | Ported | Direct Android | `action`, `confirm` | `confirm: true` | Clear all events from an InputMap action (requires confirm=true). |
| `get_input_action_events` | Ported | Direct Android | `action` | — | Inspect deadzone and bound events of an InputMap action. |
| `remove_input_action` | Ported | Direct Android | `name`, `confirm` | `confirm: true` | Remove an InputMap action (requires confirm=true). |

## Category: `inspection` (11)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `describe_class` | Ported | Direct Android | `class_name` | — | Inspect ClassDB metadata (inheritance, properties, signals, methods) for any Godot class. |
| `get_active_scene` | Ported | Direct Android | — | — | Return metadata for the currently edited scene root. |
| `get_node_groups` | Ported | Direct Android | `node_path` | — | List all groups a scene node belongs to. |
| `get_node_properties` | Ported | Direct Android | `node_path` | — | Return all stored/editor properties on a scene node as JSON. |
| `get_node_property_list` | Ported | Direct Android | `node_path` | — | Return metadata (name, type, usage) for properties on a scene node. |
| `get_selected_node` | Ported | Direct Android | — | — | Return the currently selected node(s) in the Godot editor. |
| `list_open_scenes` | Ported | Direct Android | — | — | List all scene paths currently open in editor tabs. |
| `list_scenes` | Ported | Direct Android | — | — | Recursively list .tscn and .scn scene files in the project. |
| `list_signal_connections` | Ported | Direct Android | `node_path` | — | List signals and outgoing connections on a scene node. |
| `node_exists` | Ported | Direct Android | `node_path` | — | Check whether a node path exists in the edited scene. |
| `snapshot_subtree` | Ported | Direct Android | — | — | Serialize a node subtree including key properties for inspection/diffing. |

## Category: `navigation` (3)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `set_navigation_layers` | Ported | Direct Android | `node_path`, `layers` | — | Set navigation_layers bitmask on a NavigationRegion/Agent. |
| `setup_navigation_agent` | Ported | Direct Android | `parent_path` | — | Add a NavigationAgent2D or NavigationAgent3D node. |
| `setup_navigation_region` | Ported | Direct Android | `parent_path` | — | Add a NavigationRegion2D or NavigationRegion3D node. |

## Category: `particles` (3)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `create_particles` | Ported | Direct Android | `parent_path` | — | Create a GPUParticles2D/3D node with a ParticleProcessMaterial. |
| `get_particle_material` | Ported | Direct Android | `node_path` | — | Read key properties from a particle node's process_material. |
| `set_particle_material` | Ported | Direct Android | `node_path`, `properties` | — | Set properties on a particle node's process_material. |

## Category: `physics` (4)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `add_raycast` | Ported | Direct Android | `parent_path` | — | Add a RayCast2D or RayCast3D child node. |
| `set_physics_layers` | Ported | Direct Android | `node_path` | — | Set collision_layer and/or collision_mask bitmasks on a CollisionObject. |
| `setup_collision` | Ported | Direct Android | `parent_path`, `shape_type` | — | Add a CollisionShape2D/3D with a shape resource to a physics body. |
| `setup_physics_body` | Ported | Direct Android | `parent_path`, `type`, `name` | — | Add a physics body node (2D or 3D) with optional properties. |

## Category: `profiling` (2)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `get_editor_performance` | Ported | Direct Android | — | — | Read Godot editor Performance monitors (FPS, memory, draw calls, nodes). |
| `get_performance_monitors` | Ported | Probe-Gated | — | — | Read live performance monitors from the running game probe. |

## Category: `project` (9)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `delete_resource_file` | Ported | Direct Android | `path`, `confirm` | `confirm: true` | Delete a file inside res:// (requires confirm=true). |
| `get_filesystem_tree` | Ported | Direct Android | — | — | Return a nested directory tree of files under res://. |
| `get_setting` | Ported | Direct Android | `key` | — | Read a ProjectSettings key (e.g. application/config/name). |
| `list_autoloads` | Ported | Direct Android | — | — | List all configured autoload singletons in ProjectSettings. |
| `move_resource_file` | Ported | Direct Android | `from_path`, `to_path` | — | Move or rename a file inside res://. |
| `path_to_uid` | Ported | Direct Android | `path` | — | Convert a res:// path to its uid:// text identifier. |
| `search_files` | Ported | Direct Android | `query` | — | Search project filenames containing a substring or matching a glob. |
| `set_setting` | Ported | Direct Android | `key`, `value` | — | Write and persist a ProjectSettings key to project.godot. |
| `uid_to_path` | Ported | Direct Android | `uid` | — | Resolve a uid:// identifier back to its res:// resource path. |

## Category: `project_scaffold` (1)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `scaffold_project` | Ported | Direct Android | — | — | Create standard Godot folders (scenes, scripts, assets, resources, audio). |

## Category: `resources_edit` (5)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `create_resource` | Ported | Direct Android | `resource_path`, `type` | — | Create a new .tres/.res resource of any instantiable Resource class. |
| `read_resource` | Ported | Direct Android | `resource_path` | — | Load a .tres/.res resource and return its class, script, and properties. |
| `register_autoload` | Ported | Direct Android | `name`, `path` | — | Register an autoload singleton in ProjectSettings. |
| `set_resource_property` | Ported | Direct Android | `resource_path`, `property`, `value` | — | Set and save a property on a .tres/.res resource file. |
| `unregister_autoload` | Ported | Direct Android | `name`, `confirm` | `confirm: true` | Remove an autoload singleton from ProjectSettings (requires confirm=true). |

## Category: `runtime` (10)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `capture_game_screenshot` | Ported | Probe-Gated | — | — | Capture a PNG screenshot from the running game via mcp_runtime_probe. |
| `find_ui_elements` | Ported | Probe-Gated | — | — | Scan visible Control nodes and rects in the running game. |
| `get_game_output` | Ported | Probe-Gated | — | — | Read buffered output entries from the running game probe. |
| `get_game_scene_tree` | Ported | Probe-Gated | — | — | Poll the live running game's scene tree via mcp_runtime_probe. |
| `get_property_samples` | Ported | Probe-Gated | — | — | Read collected samples from the running game's property monitor. |
| `is_playing` | Ported | Direct Android | — | — | Report whether a scene is running and whether it is paused at a break. |
| `monitor_property` | Ported | Probe-Gated | `node_path`, `property` | — | Start sampling a live property in the running game. |
| `play_scene` | Ported | Direct Android | — | — | Launch the main scene or a custom res:// scene from the Godot editor. |
| `read_property` | Ported | Probe-Gated | `node_path`, `property` | — | Read a live property from a node in the running game via mcp_runtime_probe. |
| `stop_scene` | Ported | Direct Android | — | — | Stop the currently playing scene. |

## Category: `scene` (6)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `add_node` | Original | Direct Android | `parent_path`, `type`, `name` | — | Add a node to the edited scene. |
| `get_node_property` | Original | Direct Android | `node_path`, `property` | — | Get one property from a node in the edited scene. |
| `get_scene_tree` | Original | Direct Android | — | — | Return the edited scene root and its descendants. |
| `remove_node` | Original | Direct Android | `node_path` | — | Remove a node from the edited scene. |
| `save_scene` | Original | Direct Android | — | — | Save the currently edited scene. |
| `set_node_property` | Original | Direct Android | `node_path`, `property`, `value` | — | Set one property on a node in the edited scene. |

## Category: `scene_3d` (4)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `add_mesh_instance` | Ported | Direct Android | `parent_path` | — | Add a MeshInstance3D with an optional primitive mesh type. |
| `setup_camera` | Ported | Direct Android | `parent_path` | — | Add a Camera3D or Camera2D node with optional current=true. |
| `setup_environment` | Ported | Direct Android | `parent_path` | — | Add a WorldEnvironment with a default Environment resource. |
| `setup_lighting` | Ported | Direct Android | `parent_path` | — | Add a DirectionalLight3D, OmniLight3D, or SpotLight3D. |

## Category: `scene_edit` (17)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `add_to_group` | Ported | Direct Android | `node_path`, `group` | — | Add a node to a persistent scene group. |
| `attach_script` | Ported | Direct Android | `node_path`, `script_path` | — | Attach a script resource to a node in the edited scene. |
| `connect_signal` | Ported | Direct Android | `source_path`, `signal_name`, `target_path`, `method_name` | — | Persistently connect a signal from source_path to target_path.method_name. |
| `create_scene` | Ported | Direct Android | `scene_path`, `root_type` | — | Create a new .tscn/.scn scene file with the given root node type and open it. |
| `delete_node` | Ported | Direct Android | `node_path`, `confirm` | `confirm: true` | Delete a non-root node from the edited scene (requires confirm=true). |
| `disconnect_signal` | Ported | Direct Android | `source_path`, `signal_name`, `target_path`, `method_name` | — | Disconnect a signal connection between two scene nodes. |
| `duplicate_node` | Ported | Direct Android | `node_path` | — | Duplicate a non-root node under the same parent. |
| `extract_scene` | Ported | Direct Android | `node_path`, `scene_path` | — | Save a node subtree into a new standalone .tscn scene file. |
| `instance_scene` | Ported | Direct Android | `scene_path` | — | Instance a PackedScene as a child of parent_path in the edited scene. |
| `move_node` | Ported | Direct Android | `node_path`, `new_parent_path` | — | Reparent or reorder a non-root node in the edited scene. |
| `open_scene` | Ported | Direct Android | `scene_path` | — | Open an existing project scene in the Godot editor. |
| `reload_scene` | Ported | Direct Android | — | — | Reload the specified (or currently active) scene from disk. |
| `remove_from_group` | Ported | Direct Android | `node_path`, `group` | — | Remove a node from a scene group. |
| `rename_node` | Ported | Direct Android | `node_path`, `new_name` | — | Rename a node in the edited scene with UndoRedo support. |
| `save_all_scenes` | Ported | Direct Android | — | — | Save all open scenes in the editor. |
| `select_nodes` | Ported | Direct Android | `node_paths` | — | Replace the editor selection with the specified scene node paths. |
| `set_editable_children` | Ported | Direct Android | `node_path` | — | Toggle Editable Children on an instanced child scene node. |

## Category: `scripts` (7)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `get_scan_state` | Ported | Direct Android | — | — | Check whether the Godot editor resource filesystem is currently scanning. |
| `get_script_for_node` | Ported | Direct Android | — | — | Read the script path and content attached to a scene node. |
| `list_scripts` | Ported | Direct Android | — | — | List all .gd scripts inside a project directory. |
| `patch_script` | Ported | Direct Android | `script_path`, `old_text`, `new_text` | — | Find and replace exact text inside a .gd script and reload open tabs. |
| `read_script` | Ported | Direct Android | `script_path` | — | Read a .gd script file from the project. |
| `validate_gdscript` | Ported | Adapted | — | — | Parse/compile-check GDScript source or file in-process without running a subprocess. |
| `write_script` | Ported | Direct Android | `script_path`, `content` | — | Create or overwrite a .gd script inside res://, refresh filesystem, and reload open tabs. |

## Category: `shader` (5)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `assign_shader_material` | Ported | Direct Android | `node_path`, `shader_path` | — | Assign a ShaderMaterial referencing shader_path to a CanvasItem or GeometryInstance3D. |
| `create_shader` | Ported | Direct Android | `shader_path`, `code` | — | Create a .gdshader file inside res://. |
| `get_shader_param` | Ported | Direct Android | `node_path`, `param` | — | Read a shader parameter from a node's ShaderMaterial. |
| `read_shader` | Ported | Direct Android | `shader_path` | — | Read a .gdshader file from res://. |
| `set_shader_param` | Ported | Direct Android | `node_path`, `param`, `value` | — | Set a shader parameter on a node's ShaderMaterial. |

## Category: `system` (2)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `execute_script` | Original | Direct Android | `script` | — | Execute a GDScript expression and return the result. |
| `ping` | Original | Direct Android | — | — | Check that the Godot editor plugin is reachable. |

## Category: `theme_ui` (5)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `create_theme` | Ported | Direct Android | `resource_path` | — | Create a new Theme .tres resource. |
| `get_node_theme_overrides` | Ported | Direct Android | `node_path` | — | Inspect theme color and font_size overrides on a Control node. |
| `set_theme_color` | Ported | Direct Android | `node_path`, `name`, `color` | — | Set a theme color override on a Control node or Theme resource. |
| `set_theme_font_size` | Ported | Direct Android | `node_path`, `name`, `font_size` | — | Set a theme font_size override on a Control node. |
| `set_theme_stylebox` | Ported | Direct Android | `node_path`, `name` | — | Assign a StyleBoxFlat override on a Control node. |

## Category: `tilemap` (6)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `create_tileset` | Ported | Direct Android | `resource_path` | — | Create a new TileSet .tres resource. |
| `tilemap_clear` | Ported | Direct Android | `node_path`, `confirm` | `confirm: true` | Clear all cells on a TileMapLayer (requires confirm=true). |
| `tilemap_fill_rect` | Ported | Direct Android | `node_path`, `origin`, `size`, `source_id`, `atlas_coords` | — | Fill a rectangular region of cells on a TileMapLayer. |
| `tilemap_get_cell` | Ported | Direct Android | `node_path`, `coords` | — | Read cell data from a TileMapLayer node. |
| `tilemap_get_used_cells` | Ported | Direct Android | `node_path` | — | Return used cell coordinates on a TileMapLayer. |
| `tilemap_set_cell` | Ported | Direct Android | `node_path`, `coords`, `source_id`, `atlas_coords` | — | Set a cell on a TileMapLayer node. |

## Category: `web` (2)

| Tool | Origin | Mode | Required Args | Safety | Description |
|---|---|---|---|---|---|
| `web_fetch` | Added | Direct Android | `url` or `urls` | User Exa API Key | Fetch and extract clean readable text, highlights, or summaries from URLs via Exa `/contents`. |
| `web_search` | Added | Direct Android | `query` | User Exa API Key | Search the live web via Exa `/search` and return titles, URLs, highlights, and optional text. |
