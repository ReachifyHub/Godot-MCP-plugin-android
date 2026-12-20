# Unported & Unsupported Tools — HybridIndie `godot-mcp` Comparison

Out of **202** `@mcp.tool` definitions in HybridIndie `godot-mcp` (`mcp_server/tools/*.py`), **141** match exact tool names registered in `godot-mcp-android v0.4.0` (plus **12** original preserved tools and **10** Android-adapted/helper tools = **163** total registered tools).

The remaining **61** HybridIndie tools are not present by exact name and fall into four honest categories below.

## 1. Covered by Preserved Original Tools or Renamed Equivalents (6)

| HybridIndie Tool | Source File | Android Plugin Equivalent |
|---|---|---|
| `create_node` | `mutation.py` | `add_node` (original) and `compose_node` / `batch_create_nodes` |
| `rescan_filesystem` | `scene_session.py` | `scan_filesystem` (original) |
| `resolve_uid` | `project_fs.py` | `path_to_uid`, `uid_to_path`, and `get_resource_uid` (original) |
| `read_resource_file` | `resource_files.py` | `read_resource` / `read_file` |
| `get_parse_errors` | `scripts.py` | `validate_gdscript` (in-process `GDScript.reload()` — no desktop CLI) |
| `health_check` | `health.py` | HTTP `GET /health` on port `8765` and `ping` / `get_addon_info` |

## 2. Unsupported on Godot Android (Subprocess / CLI / VCS / Plugin Limits) (11)

| HybridIndie Tool | Source File | Reason / Dependency |
|---|---|---|
| `export_project` | `export.py` | Requires desktop `godot --headless --export-*` CLI & export templates (read-only preset listing provided via `get_export_info`). |
| `vcs_snapshot` | `vcs.py` | Requires `git` CLI subprocess on host OS. |
| `vcs_restore` | `vcs.py` | Requires `git` CLI subprocess on host OS. |
| `run_tests` | `testing.py` | Requires spawning headless Godot + GUT test runner subprocess. |
| `run_and_capture` | `runtime.py` | Requires desktop subprocess launch & stdout pipe capture. |
| `validate_shader` | `shader.py` | Relies on external/headless shader compiler validation loop in Python server. |
| `get_stack_frames` | `debugger.py` | Godot's `EditorDebuggerPlugin` API does not receive `stack_dump` frames in Godot 4.7/4.8 (same limitation upstream). |
| `get_frame_variables` | `debugger.py` | Godot's `EditorDebuggerPlugin` API does not receive paused-frame variables in Godot 4.7/4.8 (same limitation upstream). |
| `check_for_updates` | `updates.py` | Handled by existing `mcp_updater_dock.gd` UI instead of Python HTTP client. |
| `describe_tool` | `consent.py` | Python fastmcp consent/metadata helper; MCP clients receive full `inputSchema` from `tools/list`. |
| `project_scan_tools` | `project_tools.py` | Python-side dynamic tool scanner not applicable inside GDScript server. |

## 3. Multi-Step Python Server Orchestrators & State Tools (8)

These live purely in HybridIndie's Python MCP server (looping over multiple Godot commands, keeping disk snapshots/checkpoints, or running image diff libraries like Pillow):

| HybridIndie Tool | Source File | Reason |
|---|---|---|
| `checkpoint_create` | `checkpoints.py` | Python-side filesystem/git checkpoint state manager. |
| `checkpoint_restore` | `checkpoints.py` | Python-side filesystem/git restore manager. |
| `debug_workflow` | `debug_workflow.py` | Multi-step Python workflow orchestrator (composable via `run_commands`). |
| `diff_snapshots` | `inspection.py` | Python-side tree diffing helper (raw snapshots available via `snapshot_subtree`). |
| `assert_node_state` | `testing.py` | Python test assertion loop (use `read_property` + client-side assert). |
| `compare_screenshots` | `testing.py` | Requires Python image comparison (`Pillow`/pixel diff). |
| `run_stress_test` | `testing.py` | Multi-iteration Python runner loop. |
| `run_test_scenario` | `testing.py` | Multi-step Python test scenario orchestrator. |

## 4. Python-Side Static Analyzers (9)

Implemented in HybridIndie's Python server (`analysis.py`) using regex/graph parsing across project files; basic validation is provided by `validate_project` and `get_dependencies`:

- `analyze_dependencies`
- `analyze_signal_flow`
- `cross_scene_find_refs`
- `detect_circular_dependencies`
- `find_orphaned_resources`
- `find_unused_resources`
- `project_stats`
- `project_structure`
- `validate_scene_integrity`

## 5. Specialized / Lower-Priority Addon Tools Not Yet Ported (27)

These **can** theoretically be ported to pure GDScript in a future phase, and are deferred to keep v0.4.0 focused and maintainable:

- **Visual Shaders (11)** (`visual_shader.py`): `add_shader_group_node`, `add_shader_node`, `connect_shader_nodes`, `create_shader_group`, `create_visual_shader`, `list_shader_node_types`, `read_visual_shader`, `remove_shader_group`, `remove_shader_group_node`, `rename_shader_group`, `set_shader_node_param`
- **MeshLibrary & GridMap (4)** (`scene_3d.py`): `add_mesh_library_item`, `create_mesh_library`, `gridmap_get_cell`, `gridmap_set_cell`
- **TileSet Atlas & Layers (3)** (`tilemap.py`): `add_tileset_atlas_source`, `create_tile`, `tilemap_layers`
- **Navigation Baking (2)** (`navigation.py`): `bake_navigation_mesh`, `get_navigation_region`
- **Particle Helpers (2)** (`particles.py`): `apply_particle_preset`, `set_particle_color_gradient`
- **Physics Runtime Queries (2)** (`runtime_inspect.py`): `get_velocity_at_point`, `physics_space_query`
- **Batch / Export / Asset Helpers (3)**: `cross_scene_set_property` (`batch.py`), `list_export_presets` (`export.py` — covered inside `get_export_info`), `create_material_from_textures` (`import_asset.py`)
