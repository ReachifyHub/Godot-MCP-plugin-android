# Android Compatibility Report — Godot MCP Android (v0.5.2)

Target runtime: **Godot 4.8.0 (Android editor)** — pure GDScript, zero external Python server, zero subprocess calls (`OS.execute`, `OS.create_process`, `OS.shell_open` are absent across all 41 `.gd` files).

## Architecture Comparison

| Aspect | HybridIndie `godot-mcp` | Godot MCP Android v0.5.2 |
|---|---|---|
| Transport | Godot WS client → external Python `fastmcp` server | Embedded HTTP (`:8765`) + WebSocket (`:8766`) JSON-RPC server + built-in AI Chat tab inside Godot |
| Runtime Dependencies | Python 3.11+, `fastmcp`, optional Godot CLI / git | Pure GDScript inside Godot 4.8 Android editor |
| Tool Count | 202 `@mcp.tool` Python tools (+ 189 addon commands) | 161 registered native MCP tools (18 original + 143 ported) |
| Live Game Inspection | `EditorDebuggerPlugin` + `mcp_runtime_probe.gd` | Same pattern: `MCPAndroidDebugger` + optional `mcp_runtime_probe.gd` |
| Desktop Subprocess Tools | Present in Python (`export.py`, `testing.py`, `vcs.py`, `scripts.py`, `shader.py`) | Excluded or replaced with in-process GDScript alternatives |

## Compatibility Matrix by Category

| Category | Tools | Android Status | Key Godot APIs / Notes |
|---|---|---|---|
| `system` (original) | 2 | Direct Android | `ping`, `execute_script` (preserved) |
| `scene` (original) | 6 | Direct Android | `EditorInterface`, `Node`, `ResourceSaver` (preserved) |
| `editor` (original) | 1 | Direct Android | `get_project_info` (direct). `capture_editor_screenshot` was removed in v0.5.2 due to Android Vulkan readback crash/black-frame risk |
| `filesystem` (original) | 5 | Direct Android | `DirAccess`, `FileAccess` inside `res://` (preserved); `grep` rewritten for reliable single-file, multi-glob, CRLF-safe matching |
| `diagnostics` (original) | 4 | Direct Android | `EditorFileSystem`, `ResourceUID`, `ResourceLoader` (preserved); `get_editor_log` reads live Godot 4.5+ `OS.add_logger` (`MCPLiveLogger`) captures (errors, warnings, script/shader errors, prints, stderr) even when Android file logging is disabled, with optional disk log fallback |
| `core` | 4 | Direct Android | `get_addon_info`, `undo`, `redo`, `list_history` via `EditorUndoRedoManager` |
| `scene_edit` | 17 | Direct Android | Scene open/create/reload/save/instance/extract, node rename/duplicate/move/delete, groups, signals, `attach_script`, `set_editable_children` (`save_all_scenes`/`reload_scene` guarded while playing; `close_scene` removed in v0.5.2 because `EditorInterface.close_scene()` is unavailable on Android) |
| `inspection` | 11 | Direct Android | Property dumps, metadata, `ClassDB` reflection, open/project scene listing, `snapshot_subtree`, `list_signal_connections` |
| `batch` & `composite` | 7 | Direct Android | `find_nodes_by_type`, `batch_set_property`, `batch_create_nodes`, `apply_node_edits`, `compose_node`, `get_dependencies`, `run_commands` |
| `scripts` | 7 | Direct / Adapted | Pure `DirAccess`/`FileAccess` GDScript (`.gd`) authoring (C# `.cs` support removed in v0.5.2 — no Mono on Android) + `reload_open_files()` after writes/patches + in-process `validate_gdscript` |
| `resources_edit` | 5 | Direct Android | `create_resource`, `read_resource`, `set_resource_property`, `register_autoload`, `unregister_autoload` |
| `project` & `project_scaffold` | 10 | Direct Android | `ProjectSettings`, `ResourceUID`, `DirAccess`, `move_resource_file`, `delete_resource_file` (`confirm=true`) |
| `analysis` | 1 | Direct Android | `validate_project` scans `project.godot` + `.tscn`/`.tres` `res://` references in-process |
| `animation` | 8 | Direct Android | `AnimationPlayer`, `AnimationLibrary`, `Animation`, `AnimationTree`, `AnimationNodeStateMachine`, `AnimationNodeBlendTree` |
| `physics` | 4 | Direct Android | `CollisionObject2D/3D`, `CollisionShape2D/3D`, `Shape2D/3D`, `RayCast2D/3D` |
| `input_map` | 5 | Direct Android | `ProjectSettings` `input/*` entries with `InputEventKey`/`MouseButton`/`Joypad*` |
| `audio` | 6 | Direct Android | `AudioServer`, `AudioEffect`, `AudioStreamPlayer/2D/3D` |
| `tilemap` | 6 | Direct Android | `TileMapLayer` (Godot 4.3–4.8) with `notify_runtime_tile_data_update()` after mutations and `TileSet` creation |
| `theme_ui` | 5 | Direct Android | `Theme`, `StyleBoxFlat`, `Control` theme overrides |
| `particles` | 3 | Direct Android | `GPUParticles2D/3D`, `ParticleProcessMaterial` |
| `navigation` | 3 | Direct Android | `NavigationRegion2D/3D`, `NavigationAgent2D/3D` |
| `shader` | 5 | Direct Android | `.gdshader` file authoring & `ShaderMaterial` parameter access (no external shader CLI validator) |
| `scene_3d` | 4 | Direct Android | `MeshInstance3D`, `Camera2D/3D`, `Directional/Omni/SpotLight3D`, `WorldEnvironment` |
| `asset_import` | 2 | Adapted | `import_asset` writes base64 bytes into `res://` & calls `update_file()`; `get_import_status` checks `.import` sidecar |
| `export` | 1 | Adapted (Read-Only) | `get_export_info` reads `export_presets.cfg`; actual APK/binary export execution (`export_project`) is unsupported inside Godot Android |
| `profiling` | 2 | Direct / Probe-Gated | `get_editor_performance` (direct); `get_performance_monitors` (requires runtime probe) |
| `runtime` | 10 | Direct / Probe-Gated | `play_scene`, `stop_scene`, `is_playing` (direct via `EditorInterface`); tree, screenshots, output, property reads, UI scan require runtime probe autoload |
| `input` | 7 | Probe-Gated | All input injection & recording tools require `mcp_runtime_probe.gd` autoload (`get_input_stats` reports ack count safely even when disconnected) |
| `debugger` | 10 | Direct / Probe-Gated | Breakpoint tracking & `send_message("continue"|"next"|"step"|"out")` use `EditorDebuggerSession` (must be paused first); `force_break` & `evaluate_expression` require probe. `get_stack_frames` & `get_frame_variables` are not exposed to debugger plugins in Godot 4.7/4.8 |

## Known Godot 4.8 Android Constraints

1. **No headless subprocesses / CLI**: Android cannot spawn `godot --headless`, `gut` CLI runners, or `git` binaries from inside the editor plugin.
2. **Debugger plugin limits**: Godot's `EditorDebuggerPlugin` does not receive paused-frame call stacks (`stack_dump`) or local frame variables (`frame_variables`), so `get_stack_frames` and `get_frame_variables` remain unported (matching HybridIndie's own limitation note).
3. **Runtime probe log capture**: `mcp_runtime_probe.gd` registers a thread-safe `ProbeLogger` (`OS.add_logger`) automatically in `_ready()` and pushes live game prints, stderr, warnings, script errors, and shader errors to the editor every `0.25s` (plus keeps the last run's cached logs readable after a stop/crash). `record_log(text, level)` remains available for manual entries.
4. **Mobile viewport readback**: `capture_editor_screenshot` was removed in v0.5.2. `capture_game_screenshot` awaits `RenderingServer.frame_post_draw` with a busy guard inside `mcp_runtime_probe.gd` before calling `ViewportTexture.get_image()`, though readback still depends on the Android GPU driver.
5. **Android editor playtest settings**: Set **Game Embed Mode** to **Disabled** in Editor Settings and use the **`gl_compatibility`** renderer on mobile to avoid native crashes during playtesting.
6. **File logging disabled by default**: Godot Android disables `debug/file_logging/enable_file_logging` by default, so `get_editor_log` uses the live in-memory `MCPLiveLogger` (`OS.add_logger`) first and only merges/falls back to `user://logs/*.log` when present. Enable file logging only if you also want pre-plugin startup logs from disk.
7. **Coexistence safety**: `MCPPaths` and `MCPTypeCoerce` were renamed to `MCPAndroidPaths` and `MCPAndroidTypeCoerce` to eliminate `class_name` collisions if both plugins exist in a workspace.
