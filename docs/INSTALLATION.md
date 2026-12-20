# Installation Guide — Godot MCP Android (v0.4.0)

This plugin runs natively inside the **Godot 4.8.0 Android editor** (and desktop Godot 4.3–4.8) using pure GDScript. It preserves the existing HTTP (`8765`) and WebSocket (`8766`) JSON-RPC servers and GPT Mobile connection.

## 1. Install or Update the Plugin

1. Copy the folder `addons/godot_mcp_android/` into your Godot project's `addons/` directory:
   ```text
   <your-godot-project>/
   └── addons/
       └── godot_mcp_android/
           ├── plugin.cfg
           ├── plugin.gd
           └── scripts/
               ├── protocol/
               ├── runtime/
               ├── server/
               ├── tools/
               └── ui/
   ```
   > If you are updating from `v0.3.2`, replace the folder contents with the updated `addons/godot_mcp_android/`. Do **not** keep duplicate copies of the plugin inside the same project.
   > Internal `preload()` paths are now relative (so the plugin loads even under a custom folder name like `addons/Godot-MCP-plugin/`), though `addons/godot_mcp_android/` is still recommended for compatibility with the auto-updater and `project.godot`.

2. Open your project in **Godot 4.8.0** on Android.
3. Navigate to **Project → Project Settings → Plugins**.
4. Enable **Godot MCP Android** (`v0.4.0`).
5. Check the editor Output panel for:
   ```text
   Godot MCP Android HTTP JSON-RPC listening on 127.0.0.1:8765
   Godot MCP Android WebSocket JSON-RPC listening on ws://127.0.0.1:8766
   ```

## 2. Optional: Enable Runtime Probe (for Live Playtesting, Screenshots & Input Injection)

The following **16 probe-gated tools** inspect or control a running scene via Godot's `EditorDebuggerPlugin` `"godot_mcp"` channel:
- `get_game_scene_tree`, `capture_game_screenshot`, `get_game_output`, `get_performance_monitors`
- `simulate_key`, `simulate_mouse`, `simulate_action`, `play_input_sequence`
- `read_property`, `monitor_property`, `get_property_samples`, `find_ui_elements`
- `record_input`, `stop_recording`, `force_break`, `evaluate_expression`

To enable them:
1. Open **Project → Project Settings → Autoload** (or call the `register_autoload` MCP tool).
2. Add:
   - **Path**: `res://addons/godot_mcp_android/scripts/runtime/mcp_runtime_probe.gd`
   - **Node Name**: `MCPRuntimeProbe`
3. When a scene is launched via `play_scene` (or the editor Run button), the probe registers automatically when `EngineDebugger.is_active()` is true and becomes a no-op outside debug sessions.

> You can also register/remove it over MCP:
> ```json
> {"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"register_autoload","arguments":{"name":"MCPRuntimeProbe","path":"res://addons/godot_mcp_android/scripts/runtime/mcp_runtime_probe.gd"}}}
> ```

## 3. Server Settings & GPT Mobile Connection

Existing project settings and dock controls are preserved:
- `godot_mcp_android/bind_host` (default: `127.0.0.1`)
- `godot_mcp_android/http_port` (default: `8765`)
- `godot_mcp_android/ws_port` (default: `8766`)

### Verify HTTP Health Check
```bash
curl -s http://127.0.0.1:8765/health
```
Expected response:
```json
{"name":"godot-mcp-android","ok":true,"transport":"http-json-rpc"}
```

### Verify MCP Handshake
```bash
curl -s -X POST http://127.0.0.1:8765/rpc \
  -H "Content-Type: application/json" \
  -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}'
```

### List All Tools (or Filter by Category)
```bash
# All 163 tools (GPT Mobile default)
curl -s -X POST http://127.0.0.1:8765/rpc \
  -H "Content-Type: application/json" \
  -d '{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}'

# Optional category filter
curl -s -X POST http://127.0.0.1:8765/rpc \
  -H "Content-Type: application/json" \
  -d '{"jsonrpc":"2.0","id":3,"method":"tools/list","params":{"category":"animation"}}'
```

### Verify WebSocket JSON-RPC
Using `websocat` (Termux) or Python `websockets`:
```bash
echo '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"get_addon_info","arguments":{}}}' | websocat ws://127.0.0.1:8766
```

## 4. Safety Controls

- **Project containment**: All file/script/resource paths are validated with `MCPAndroidPaths` to remain inside `res://` (blocking `..`, backslashes, drive prefixes, and absolute paths).
- **Destructive action guards**: The following 8 tools require `"confirm": true`:
  `clear_input_action_events`, `delete_node`, `delete_resource_file`, `remove_audio_bus`, `remove_audio_bus_effect`, `remove_input_action`, `tilemap_clear`, `unregister_autoload`.
- **Undo/Redo integration**: Scene, node, script attachment, and animation edits route through `EditorUndoRedoManager` so they can be reverted with `undo` / `redo`.
