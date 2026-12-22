# Godot MCP Android

**Godot MCP Android (`v0.6.6`)** is a pure-GDScript **Godot 4.8.0** editor plugin designed for Android (and desktop) that exposes **163 MCP tools** across **32 categories** over HTTP JSON-RPC, WebSocket JSON-RPC, and a built-in full-screen **AI Chat** Main Screen tab—with zero native extensions.

## Features

### Built-In AI Chat Tab
- **OpenAI-compatible streaming client** running on a background `Thread` (non-blocking DNS/TLS/HTTP/SSE on Android) with automatic transient-drop retry and JSON fallback.
- **Direct in-process MCP tool calls** across all 163 tools (no localhost socket overhead).
- **Thinking / Reasoning model support**: pick `Default`, `Off`, `Low`, `Medium`, `High`, or `Max` from the `Think` toolbar chip or Settings (supports `reasoning_effort`, OpenRouter `reasoning.effort`, auto-detection, and automatic retry if a model rejects the parameter).
- **Gemini API multi-turn tool compatibility**: preserves and echoes back `extra_content.google.thought_signature` verbatim across streaming and non-streaming tool calls, unwraps Gemini JSON-array HTTP error payloads, and includes a one-time compatibility fallback for older saved chats.
- **Token saver & automatic compaction**: deduplicates stale reads, compacts bulky old tool outputs while keeping recent tool calls verbatim, keeps only recent image turns as full vision payloads, and auto-compacts long chat histories cleanly.
- **Mobile-first composer & feed**:
  - Touch-scrollable message feed with momentum inertia.
  - **`Paste` chip** to bypass Android Gboard/Samsung Keyboard scrambling and IME races, strip hidden control/formatting characters, and fold medium/long prompts (`400+` chars or `4+` lines) into an inspectable chip with **Copy Clean**.
  - **`+ Img`** in-memory image attachments (never cached to disk).
  - **`@ File`** project file mention picker.
  - **`Fix Err`** quick-fix chip scanning `validate_project`, live editor logs, and game output.
  - **One-tap `Undo`** for the AI's last file edit.
  - **Live agent work timer** showing current elapsed time (`Working Xs • Total Ym Zs`), per-turn duration on assistant cards and status notices, and persisted total work time per chat in **Saved Chats**.
  - **Configurable Max Tool Steps** (`0` = unlimited, up to `500`).
  - **Exa Web Browser Tools** (`web_search`, `web_fetch`): add your own Exa API key in **Settings → Exa Web API Key** (with **Show/Hide** & **Test Exa**). Automatically enabled only when a key is saved (0 extra tokens otherwise) and runs off the main thread on Android.
  - **On-demand tool requests** (`request_tools`) and editable custom **Skills**.

### Local MCP Servers
- **HTTP JSON-RPC**: `http://127.0.0.1:8765`
  - `GET /health`
  - `POST /`
  - `POST /rpc`
- **WebSocket JSON-RPC**: `ws://127.0.0.1:8766`
- **MCP Methods**: `initialize`, `tools/list` (supports optional `{"category": "..."}` filter), `tools/call`
- Server start/stop/bind settings are available right inside the **Server** modal in the AI Chat tab.

### Live Log & Runtime Capture
- Thread-safe `MCPLiveLogger` (`OS.add_logger`) captures live editor errors, warnings, and prints for `get_editor_log`.
- `mcp_runtime_probe.gd` autoload captures runtime game logs, scene tree inspection, performance monitors, input simulation, and screenshots.

### Android Plugin Updates & Release Workflow
- Built-in updater controls (`Check Plugin Update` / `Install Latest Release`) check the GitHub latest release API for a zip asset containing `godot_mcp_android` with `addons/godot_mcp_android/`.
- Run **Actions → Build & Publish Plugin Release Zip → Run workflow** (`.github/workflows/release.yml`) to build `godot_mcp_android-<tag>.zip` and publish a GitHub Release ready for in-editor updating.
- Restart Godot after installing an update so scripts reload cleanly.

## Project Layout

```text
addons/godot_mcp_android/
  plugin.cfg
  plugin.gd
  scripts/
    ai/
      mcp_ai_chat_panel.gd    # Full-screen AI Chat Main Screen UI & agent loop
      mcp_ai_store.gd         # Settings, skills, chats, and in-memory image helpers
      mcp_openai_client.gd    # Threaded OpenAI-compatible HTTP/HTTPS SSE client
    protocol/
      mcp_dispatcher.gd       # JSON-RPC initialize / tools/list / tools/call
      mcp_generic_tool.gd
      mcp_paths.gd
      mcp_response.gd
      mcp_tool.gd
      mcp_tool_registry.gd    # Registers all 163 tools across 32 categories
      mcp_type_coerce.gd
    runtime/
      mcp_android_debugger.gd
      mcp_live_logger.gd      # Thread-safe Godot 4.5+ editor Logger capture
      mcp_runtime_probe.gd    # In-game autoload probe for runtime/debug tools
    server/
      mcp_http_server.gd      # HTTP JSON-RPC server (127.0.0.1:8765)
      mcp_websocket_server.gd # WebSocket JSON-RPC server (ws://127.0.0.1:8766)
    tools/                    # 18 original + 143 ported + 2 Exa web tools
      animation_ext/
      diagnostics/
      editor/
      filesystem/
      gameplay_ext/
      node_ext/
      resources_ext/
      runtime_ext/
      scene/
      scene_ext/
      scripts_ext/
      system/
      web/                    # Exa API web_search & web_fetch
    ui/
      mcp_updater_dock.gd     # GitHub release-based updater
.github/workflows/release.yml # Manual GitHub Release zip builder
docs/
  ANDROID_COMPATIBILITY.md
  INSTALLATION.md
  TEST_RESULTS.md
  TOOLS.md
  UNPORTED_TOOLS.md
public/index.html             # Companion web inspector UI
server.js                     # Zero-dependency Node.js companion server
```

## Tool Categories (163 Total Tools)

`analysis` (1), `animation` (8), `asset_import` (2), `audio` (6), `batch` (3), `composite` (4), `core` (4), `debugger` (10), `diagnostics` (4), `editor` (1), `export` (1), `filesystem` (5), `input` (7), `input_map` (5), `inspection` (11), `navigation` (3), `particles` (3), `physics` (4), `profiling` (2), `project` (9), `project_scaffold` (1), `resources_edit` (5), `runtime` (10), `scene` (6), `scene_3d` (4), `scene_edit` (17), `scripts` (7), `shader` (5), `system` (2), `theme_ui` (5), `tilemap` (6), `web` (2).

See [`docs/TOOLS.md`](docs/TOOLS.md) for the complete catalog and [`docs/ANDROID_COMPATIBILITY.md`](docs/ANDROID_COMPATIBILITY.md) for Android-specific notes.

## Quick Check

After copying `addons/godot_mcp_android/` into your project and enabling the plugin in **Project Settings → Plugins**, the HTTP and WebSocket servers start automatically.

```bash
# Health check
curl -s http://127.0.0.1:8765/health

# Initialize (returns serverInfo.version == "0.6.6")
curl -s http://127.0.0.1:8765/rpc \
  -H 'Content-Type: application/json' \
  -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}'

# List all 163 tools (or filter by category)
curl -s http://127.0.0.1:8765/rpc \
  -H 'Content-Type: application/json' \
  -d '{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{"category":"animation"}}'

# Call a tool
curl -s http://127.0.0.1:8765/rpc \
  -H 'Content-Type: application/json' \
  -d '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"ping","arguments":{}}}'
```

WebSocket:

```bash
websocat ws://127.0.0.1:8766
```

```json
{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{}}
```

## Companion Web Inspector

A zero-dependency Node.js companion app (`server.js` + `public/index.html`) lets you browse all 163 tools, docs, and installation notes in a browser:

```bash
npm start
```

## Documentation

- [`docs/INSTALLATION.md`](docs/INSTALLATION.md) — Android installation & runtime probe setup
- [`docs/TOOLS.md`](docs/TOOLS.md) — Full 163-tool reference
- [`docs/ANDROID_COMPATIBILITY.md`](docs/ANDROID_COMPATIBILITY.md) — Pure-GDScript Android compatibility notes
- [`docs/TEST_RESULTS.md`](docs/TEST_RESULTS.md) — Changelog and on-device test checklist
- [`docs/UNPORTED_TOOLS.md`](docs/UNPORTED_TOOLS.md) — Tools intentionally omitted on Android

## Security Note

- API keys for the built-in AI Chat are stored locally under `user://godot_mcp_ai/` inside Godot's user data directory.
- Keep the HTTP/WebSocket servers bound to `127.0.0.1` unless you add authentication/allowlisting in front of them.

## Author

- **Boostlyte**
