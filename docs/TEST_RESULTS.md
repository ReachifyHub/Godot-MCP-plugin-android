# Test Results — Godot MCP Android (v0.5.2)

> **Important honesty notice**: This build container does **not** have a Godot binary (`which godot` / `which godot4` → `NOT FOUND`) and does not run the Android OS. Therefore, **no live Godot 4.8.0 Android editor runtime execution or live HTTP/WS calls against Godot were executed in this environment**. All automated checks below are static/structural checks run directly against the source files. Live device verification checklist is included at the bottom.

## 1. Automated Static Verification (Executed)

| Check | Result | Details |
|---|---|---|
| Godot binary availability | `NOT FOUND` | Linux container lacks `godot` / `godot4`; live runtime tests require an Android device with Godot 4.8.0 |
| GDScript file inventory | **PASS** | `38` `.gd` files scanned under `addons/godot_mcp_android/` |
| Balanced delimiters & string literals | **PASS** | `0` unmatched/mismatched `()`, `[]`, `{}` or unclosed strings across all 38 files |
| `preload("res://...")` path integrity | **PASS** | `59` preload targets verified to exist on disk |
| Duplicate `class_name` check (internal) | **PASS** | `18` unique `class_name` declarations, `0` internal collisions |
| Duplicate `class_name` check (vs HybridIndie) | **PASS** | `0` overlaps after renaming `MCPPaths` → `MCPAndroidPaths` and `MCPTypeCoerce` → `MCPAndroidTypeCoerce` |
| Forbidden desktop/broken API scan | **PASS** | `0` occurrences of `OS.execute`, `OS.create_process`, `OS.shell_open`, `EditorExportPlatform`, or invalid `EditorDebuggerSession.debug_*` methods |
| Strict declaration ordering (`const` before `var`) | **PASS** | `0` warnings after moving `MCPAndroidDebuggerRef` preload above `var` fields in HTTP/WS servers |
| Duplicate tool name check | **PASS** | `163` unique tool names (`18` original + `145` ported), `0` duplicates |
| Handler function binding check | **PASS** | Every `GenericTool.new(..., handler, ...)` target exists as a `func` in its pack file |
| Preserved server contract check | **PASS** | HTTP port `8765`, WS port `8766`, `GET /health`, `POST /`, `POST /rpc`, CORS headers preserved |
| Destructive confirmation guards | **PASS** | `8` destructive tools explicitly enforce `confirm=true` |
| Cross-check vs HybridIndie `@mcp.tool` | **DONE** | `202` HybridIndie tools inventoried; `141` match exact names, `61` documented in [UNPORTED_TOOLS.md](UNPORTED_TOOLS.md) |

## 2. Bugs Found & Fixed During Audit

1. **Invalid debugger step/continue methods (`runtime_tools.gd`)**: Fixed `debug_continue()`, `debug_next()`, `debug_step()`, and `debug_out()` (which do not exist on `EditorDebuggerSession`) to check `session.is_breaked()` and call `session.send_message("continue"|"next"|"step"|"out", [])`, matching HybridIndie `handlers/debugger.gd`.
2. **Missing breakpoint path validation (`runtime_tools.gd`)**: Added `MCPPathsRef.res_path_error(path)` checks in `_set_breakpoint` and `_remove_breakpoint`.
3. **Un-owned descendants on `duplicate_node` (`node_ext_tools.gd`)**: Added recursive `_own_tree(dup, root)` do-action so duplicated subtrees persist when saved.
4. **Property coercion & leak safety (`gameplay_tools.gd`)**: Added `_apply_coerced_props()` for `setup_collision` and `set_particle_material`, explicit `is TileMapLayer` guards (avoiding wrong-arg-count calls on legacy `TileMap`), and `eff.free()` guard for non-`RefCounted` invalid classes in `add_audio_bus_effect`.
5. **Resource reference coercion (`resources_tools.gd`)**: Added `TYPE_OBJECT` handling via `Coerce.object_from_json()` in `create_resource` and `set_resource_property`.
6. **Subdir creation & String serialization (`scene_ext_tools.gd`)**: Ensured parent directories exist before `ResourceSaver.save()` in `extract_scene`, and converted `StringName` groups to `Array[String]` in `snapshot_subtree`.
7. **`class_name` collision risk (`mcp_paths.gd`, `mcp_type_coerce.gd`)**: Renamed to `MCPAndroidPaths` and `MCPAndroidTypeCoerce`.
8. **Declaration order (`mcp_http_server.gd`, `mcp_websocket_server.gd`)**: Moved `const MCPAndroidDebuggerRef` above `var` declarations.
9. **Circular `RefCounted` memory leak (`runtime_tools.gd`)**: Switched `_registry` to `weakref(registry_ref)` so `MCPToolRegistry` can be freed cleanly when the plugin is disabled or reloaded.
10. **Strict GDScript 4.x typing (`animation_tools.gd`, `gameplay_tools.gd`, `node_ext_tools.gd`, `resources_tools.gd`, `scene_ext_tools.gd`, `scripts_tools.gd`, `mcp_tool.gd`, `mcp_dispatcher.gd`)**: Replaced `:=` on `Variant` expressions (`ClassDB.instantiate`, `ResourceLoader.load`, `dict.get`) with explicit `: Variant =`, replaced `as Vector2`/`Vector2i`/`Color` value casts with explicit typed assignments, and renamed duplicate `out` variables inside `to_json()` match branches.
11. **Input/setting & shader coercion guards (`gameplay_tools.gd`, `resources_tools.gd`)**: Guarded `ProjectSettings.get_setting(key)` in `get_input_action_events`, validated `directories` is an `Array` in `scaffold_project`, checked `ProjectSettings.has_setting("autoload/" + name)` before unregistering, and added `_coerce_shader_value()` so JSON `{x,y}`, `{x,y,z}`, `{r,g,b,a}`, and hex colors convert cleanly for `set_shader_param`.
12. **`"tool handler is not bound"` on all 145 ported tools (`mcp_generic_tool.gd`, found on Godot 4.8.0 Android)**: In Godot 4.x, a `Callable` does not retain a strong reference to its bound `RefCounted` object. Every `create_tools()` pack created a local `RefCounted` instance that was freed as soon as `create_tools()` returned, causing `_handler.is_valid()` to return `false` while the original 18 tools still worked. Fixed by storing `var _owner: RefCounted = null` inside `MCPGenericTool` from `p_handler.get_object()` (zero cycles because `MCPRuntimeExtTools` already uses `WeakRef` for `_registry_ref`).
13. **Duplicate server startup on enable (`plugin.gd`, found on Godot 4.8.0 Android)**: Guarded `_on_focus_restored()` with a `_started` flag so an early `NOTIFICATION_APPLICATION_FOCUS_IN` during `_enter_tree()` (or teardown) cannot trigger a second `_start_servers()` call, and ensured `_start_servers()` calls `.stop()` on existing servers before replacing them.
14. **Android scene-save crash hardening (`save_scene_tool.gd`, `scene_ext_tools.gd`)**: Blocked `save_scene`, `save_all_scenes`, and `reload_scene` while `editor_interface.is_playing_scene()` is true (known Android crash vector), validated active root & path, ensured parent directories exist, and added optional `scene_path` saving via `PackedScene.pack()` + `ResourceSaver.save()`.
15. **Shared in-process `MCPDispatcher` (`plugin.gd`, `mcp_http_server.gd`, `mcp_websocket_server.gd`, `mcp_dispatcher.gd`)**: Instantiated a single `MCPDispatcher` shared across HTTP (`8765`), WebSocket (`8766`), and the new **AI Chat** tab to reduce Android editor RAM usage and eliminate localhost round-trips for built-in chat.
16. **Built-in OpenAI-compatible AI Chat (`scripts/ai/mcp_openai_client.gd`, `mcp_ai_store.gd`, `mcp_ai_chat_panel.gd`)**: Pure GDScript `HTTPClient` + `TLSOptions.client()` SSE token streaming (plus automatic JSON fallback, `reasoning_content` support, streaming `tool_calls` assembly, and `GET /models`), full-screen Main Screen `AI Chat` tab with `DisplayServer.virtual_keyboard_get_height()` padding, smart tool-category presets, editable markdown skills (`user://godot_mcp_ai/skills/` and `res://.mcp_skills/`), persistent chats, and API keys isolated in `user://`.
17. **Static check (v0.5.0)**: `41` `.gd` files scanned — `0` broken relative preloads, `0` hardcoded `res://addons/godot_mcp_android/` preloads, `0` duplicate `class_name`s, `0` delimiter/string issues, `0` suspicious `Variant :=` inferences, `0` invalid/outdated API calls, `0` undefined local calls.
18. **Android reliability fixes (v0.5.1)**: Rewrote `grep_tool.gd` (single-file `path`, multi-glob `include`, binary/dir skipping, CRLF trimming, `files_searched`); passed non-null `base_instance` to `Expression.execute()` in `execute_script_tool.gd`; added `modified_time` to `read_file_tool.gd`; checked `debug/file_logging/log_path` + user logs dir in `get_editor_log_tool.gd`; added `_pending_since_ms` + `is_request_stale()` + `_pending_read_key` in `mcp_android_debugger.gd` & `runtime_tools.gd` plus 1.5s frame-poll in AI Chat; removed duplicate manual `Host:` header in `mcp_openai_client.gd`.
19. **Non-working Android tool removals & final fixes (v0.5.2)**: Removed `close_scene` (`EditorInterface.close_scene()` unavailable on Android) and `capture_editor_screenshot` (unsafe synchronous editor viewport readback on Android Vulkan), removed unsupported C# (`.cs`) handling from `scripts_tools.gd`, added `reload_open_files()` after `_write_script` / `_patch_script`, added `notify_runtime_tile_data_update()` after `TileMapLayer` mutations, added `await RenderingServer.frame_post_draw` + `_frame_capture_busy` guard to `mcp_runtime_probe.gd`, and added Game Embed Mode = Disabled guidance to `android_scene_safety`. Total registered tools: **`161`** (`18` original + `143` ported).
20. **AI Chat `Tools (0)` fix, DSML sanitizer & unified Server UI (v0.5.3)**:
    - Fixed `Tools (0)` in AI Chat (`mcp_tool_registry.gd` + `mcp_ai_chat_panel.gd`): `MCPTool.get_definition()` omits `"category"` to stay MCP-spec compliant, so `_get_active_openai_tools()` was filtering out all tools unless `"*"` was selected. Added `list_tool_definitions_for_categories(categories)` using `tool.get_category()` directly.
    - Added DSML/XML tool-call name sanitizer & leaked-tag stripper in `mcp_openai_client.gd` (recovers clean tool names when OpenAI-compatible proxies like NanoGPT/Qwen leak `< | DSML | invoke name="...">` into `function.name`), plus single-line tool card titles in `mcp_ai_chat_panel.gd`.
    - Merged server controls (`Start`, `Stop`, `Restart`, live HTTP/WS status, Host/Port settings) and plugin updater into a single **Server & Updates** modal inside the **AI Chat** header bar, and removed the separate left-bottom editor dock (`plugin.gd` now exposes `start_servers()`, `stop_servers()`, `restart_servers()`, `get_server_status()`, and respects manual stop on focus-in).
21. **Multi-line `execute_script`, smarter `patch_script`/`edit_file` & on-demand tool approval (v0.5.4)**:
    - Upgraded `execute_script_tool.gd`: routes multi-line GDScript (`var`, `for`, `while`, `if`, `return`, loops) through a temporary in-memory `GDScript` instead of `Expression.execute()`, eliminating `Invalid named index 'var' for base type Object`. Single expressions still use `Expression` with automatic GDScript fallback.
    - Upgraded `patch_script` (`scripts_tools.gd`) and `edit_file` (`edit_file_tool.gd`) with 3-tier matching (`exact` → `crlf_normalized` → `whitespace_trimmed` line match) plus closest-line hints on mismatch.
    - Added on-demand tool approval to built-in **AI Chat**: keeps fast core preset tools active by default, injects a compact locked-tool directory + AI-Chat-only `request_tools` meta-tool, and renders an inline **Approve / Approve & Save / Deny** card when the AI needs extra tools or categories (external HTTP/WS `tools/list` stays exact at `161` tools).
22. **Lossless Token Saver & Prompt Caching (v0.5.5)**:
    - Added **stale-read deduplication**: when the same file or active scene is read or modified again later, earlier copies are replaced in the API request (UI transcript untouched) so tokens aren't wasted and the AI never acts on stale file contents.
    - Added **older tool-output pruning**: keeps the last 4 tool results 100% verbatim and compacts older bulky (>450 char) outputs into factual summaries while preserving `ok`, `error` messages, paths, counts, and match modes.
    - Reordered system prompt **static prefix first, dynamic scene state last** so provider prefix caching (OpenAI, DeepSeek, Gemini, OpenRouter) hits reliably.
    - Added a **Compact** header button (flattens history to plain text for strict APIs, saves a lossless technical handoff summary + last 4 messages), live estimated/actual token + savings readout, and **Smart Token Saver** toggle in Settings.
23. **Multimodal Image Attachments (v0.5.6)**:
    - Added `+ Img` composer button, removable thumbnail strip, tappable chat thumbnails, and full-size image preview modal in AI Chat.
    - Supports picking up to 4 images per message from Device/Downloads, Project (`res://`), or Clipboard (`PNG`, `JPG`, `WEBP`, `BMP`).
    - Auto-resizes (configurable `Max Image px`, default `1280px`) and compresses to `user://godot_mcp_ai/images/`, encoding OpenAI-compatible `image_url` data URLs only at send time while pruning older images (beyond the 2 most recent image turns) when Smart Token Saver is on.
24. **No-Cache Images, `@file`, `Fix Err`, One-Tap `Undo`, Auto-Compact, Touch Scroll & Android Window Helper (v0.5.7)**:
    - **Removed disk image caching**: images now stay strictly in memory (`encode_image_from_path` / `encode_image_memory`) and are stripped before saving chat JSONs so zero image files are written to phone storage.
    - Added **`@ File` mentions** (button + typing `@` after whitespace) with searchable `res://` file picker.
    - Added **`Fix Err` quick-fix chip**: runs `validate_project`, `get_game_output`, and `validate_gdscript` on the active script in-process and sends real errors straight to the AI (zero tokens spent if clean).
    - Added **one-tap `Undo`**: snapshots previous file bytes before `write_file`, `edit_file`, `write_script`, `patch_script`, `save_scene`, and `create_scene` with inline card `Undo` buttons and a toolbar `Undo (N)` chip.
    - Added **lossless always-on `auto_compact`** (`true` by default): safely compacts only older history before new user turns while keeping the last 8 messages verbatim (never mid-tool-loop, auto-fallback on error).
    - Added **kinetic mobile touch scrolling** (`InputEventScreenTouch`/`InputEventScreenDrag` + momentum + `MOUSE_FILTER_PASS` across feed cards) so swiping anywhere in the chat feed scrolls smoothly without touching the scrollbar.
    - Added **Android Play Window / Embed Mode** inspector & one-tap apply button in **Server & Updates** (`run/window_placement/android_window` & `run/window_placement/game_embed_mode`).
25. **Live Godot 4.5+ `Logger` Capture for Editor & Game Logs (v0.5.8)**:
    - Added thread-safe **`MCPLiveLogger`** (`scripts/runtime/mcp_live_logger.gd`, registered in `plugin.gd` via `OS.add_logger()` / `OS.remove_logger()`) capturing live prints, stderr, warnings, engine errors, script errors, and shader errors (with compact script backtraces) in a `Mutex`-protected 400-entry ring buffer — zero recursion (`print`/`push_error`/`push_warning` never called inside callbacks).
    - Upgraded **`get_editor_log`**: reads `MCPLiveLogger` first so it always works on Android even when File Logging is disabled; adds `level` (`all`/`errors`/`warnings`/`errors_and_warnings`/`info`), `since_seq`, and `clear` parameters; supplements/falls back to `user://logs/*.log` when present.
    - Added standalone **`ProbeLogger`** inside `mcp_runtime_probe.gd` (`OS.add_logger()` / `OS.remove_logger()`) that automatically captures all running-game logs/errors/warnings into a `Mutex`-protected ring buffer and pushes updates throttled every `0.25s`. Preserves the last run's cached logs on stop/crash (clears only when a new run starts).
    - Upgraded **`get_game_output`** (`runtime_tools.gd`) with `level` filter, `max_lines`, formatted `lines`, error/warning counts, and post-crash fallback to cached last-run logs.
    - Upgraded **`Fix Err`** chip (`mcp_ai_chat_panel.gd`) to query `get_editor_log` (`errors_and_warnings`) and fixed `get_game_output` parsing (previously checked nonexistent `output` key instead of `lines`/`entries`).
26. **Non-Blocking Threaded AI HTTP Client, Transient-Drop Retry & Unlimited Tool Steps (v0.5.9)**:
    - Moved `MCPOpenAIClient` networking (`JSON.stringify`, `connect_to_host`, TLS handshake, `request_raw`, `poll`, SSE parsing) onto a background **`Thread`** with a `Mutex`-protected event queue so slow/failed API connections never hang the Godot 4.8 Android editor UI.
    - Added automatic 1-time transient retry before headers (`600ms` backoff), safe EOF completion on `Connection: close` responses during `STATUS_BODY`, and descriptive error messages showing `host:port`, phase, payload size in KB, and `HTTPClient` status.
    - Capped auto-compact transcript input at `48000` chars and stopped cleanly on auto-compact network failures (`status_code == 0`) instead of double-hammering a dead connection with a larger uncompacted payload.
    - Raised **Max Tool Steps** in Settings from `1–50` to **`0–500`** (`0` = unlimited, use **Stop** anytime).
27. **Thinking Model Levels & Android-Safe Long-Prompt Pasting (v0.6.0)**:
    - Added universal **Thinking / Reasoning Level** support (`Default`, `Off`, `Low`, `Medium`, `High`, `Max`) via a one-tap **`Think`** toolbar chip and **Settings** dropdowns (`Thinking Level` + `Reasoning Param`: `auto` / `reasoning_effort` / `reasoning.effort` / `none`).
    - Auto-maps OpenRouter hosts to `reasoning: { effort }` and OpenAI/NanoGPT/Gemini-compatible hosts to `reasoning_effort`, omits the param on `Default`, auto-retries once without it on HTTP 400/422 rejection, and extracts `reasoning_details` text alongside `reasoning_content`.
    - Added safe **long-prompt pasting** for Android: **`Paste`** toolbar chip, CRLF/null-byte sanitization, dynamic `wrap_mode` switch (`LINE_WRAPPING_NONE` above 4000 chars or 600-char lines to avoid TextServer ANRs), automatic folding of huge pastes into inspectable composer chips (sending 100% verbatim text on **Send**), and collapsible long user message cards in the feed.
28. **Android `list_files` & `get_filesystem_tree` Reliability Fixes (v0.6.1)**:
    - Hardened `list_files_tool.gd`: skips `.godot`/`.git`/`__pycache__`/hidden dirs by default, stops aborting on unreadable subdirectories (`skipped_dirs`), normalizes root aliases (`/`/`./`/`res:///`), handles single-file paths, accepts `dir`/`directory`/`folder` aliases, adds `include`/`include_hidden`/`skip_addons` filters, sorts output, sets `include_navigational = false`, guards against symlink loops, and falls back to `ProjectSettings.globalize_path()` and `EditorFileSystem`.
    - Hardened `_build_tree()` in `resources_tools.gd` with the same hidden/cache skip list, `include_navigational = false`, and `globalize_path()` fallback.
29. **Fixed Godot 4.8 `char(0)` Parse Error (v0.6.2)**:
    - Replaced all `char(0)` calls in `mcp_ai_chat_panel.gd` (`_sanitize_prompt_text` and `_on_input_text_changed`) with `PackedByteArray` zero-byte filtering (`to_utf8_buffer().has(0)`), fixing the parse error reported by Godot 4.8 on Android.
30. **Android Clipboard Paste & IME Garbling Fix (v0.6.3)**:
    - Expanded `_sanitize_prompt_text()` to strip ASCII control bytes (`< 32` except `\t`/`\n`, plus `127`) and invisible formatting/Spannable characters (`\ufeff`, `\u200b`–`\u200d`, `\u2060`, `\ufffc`) and normalize NBSP (`\u00a0` → `" "`) without using `char(0)`.
    - Lowered Android-safe chip auto-fold thresholds (`Paste`: `400` chars or `4` lines; direct paste: `350` insert delta or `1200` total chars), disabled `scroll_smooth` on `_input_edit`, cleared IME/focus via `cancel_ime()` + `release_focus()` + `clear()` before programmatic replacements, avoided mutating `_input_edit.text` while `has_ime_text()` is true, and avoided auto-refocusing the Android virtual keyboard right after tapping **`Paste`**.
    - Added readable snippet previews on pasted chips & status messages, warned when clipboard contains repeated `\ufffd` replacement characters, and upgraded `_open_pasted_preview_modal()` to a `ScrollContainer` + wrapped `Label` with a **Copy Clean** button.
31. **Gemini API `thought_signature` Preservation for Multi-Turn Tool Calls (v0.6.4)**:
    - Fixed `mcp_openai_client.gd` dropping `extra_content.google.thought_signature` (and top-level `thought_signature`) during SSE tool-call delta merging (`_merge_tool_call_deltas`) and tool-call assembly (`_push_chat_complete` / `_sanitize_tool_call`).
    - Added deep-merging that ignores trailing empty strings/nulls so real signatures are echoed back verbatim on every subsequent turn (both streaming and non-streaming).
    - Unwrapped Gemini's JSON-array HTTP error responses (`[{"error": {...}}]`) for cleaner error display.
    - Added a one-time fallback retry using Google's official `skip_thought_signature_validator` sentinel only when Gemini returns HTTP 400 for an older/migrated chat whose saved tool turn lacks a signature.
32. **Agent Work Timer & Total Chat Time Tracking (v0.6.5)**:
    - Added a live elapsed work timer (`Working Xs • Total Ym Zs`) in the AI Chat status strip that ticks cleanly every 250ms while the agent runs, plus live elapsed time on the streaming AI message card header (`AI • Xs`).
    - Displays per-run worked duration on **Done**, **Stopped**, **Paused**, **Error** notices and saves `worked_ms` on finished assistant cards.
    - Persists `total_worked_ms` per chat in `mcp_ai_store.gd` (`save_chat` / `list_chats`) so total agent work time survives reloads and appears in the **Saved Chats** list.
33. **Exa Web Browser Tools & Manual Release Zip Workflow (v0.6.6)**:
    - Added `addons/godot_mcp_android/scripts/tools/web/exa_web_tools.gd` registering `web_search` and `web_fetch` (category `web`, total tools `161` → `163` across `32` categories).
    - Added user-provided **Exa Web API Key** setting (with **Show/Hide** and **Test Exa**) in AI Chat Settings, stored locally in `user://godot_mcp_ai/settings.json`; tools are automatically omitted when no Exa key is configured (0 extra tokens) and run on a background `Thread` inside AI Chat so Android UI never freezes.
    - Added manual GitHub Actions workflow `.github/workflows/release.yml` (`workflow_dispatch`) to package `addons/godot_mcp_android/` into `godot_mcp_android-<tag>.zip`, upload it as an artifact, and publish/update the GitHub Release for Godot's in-editor updater.

## 3. On-Device Live Test Checklist (Godot 4.8.0 Android — RE-TEST AFTER v0.6.6)

Run these steps on your Android device after replacing the entire `addons/godot_mcp_android/` folder (or installing the release zip via the in-editor updater) and enabling the plugin:

1. **Plugin Load**: Enable plugin in Project Settings → verify 0 script parse errors in Output panel and both `8765` / `8766` listening messages appear.
2. **HTTP Health**: `curl -s http://127.0.0.1:8765/health` → `{"ok":true,...}`.
3. **MCP Initialize**: `POST /rpc` with `{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}` → `serverInfo.version == "0.6.6"`.
4. **Tool Count & Filter**: `tools/list` returns `163` tools; `tools/list` with `{"category":"web"}` returns `2` tools (`web_search`, `web_fetch`).
5. **Original 18 Smoke Test**: Call `ping`, `get_project_info`, `list_files`, `get_scene_tree`, `scan_filesystem`.
6. **Priority Ported Smoke Test**:
   - Scene/Node: `create_scene`, `compose_node`, `duplicate_node`, `connect_signal`, `undo`, `redo`, `delete_node` (verify rejected without `confirm: true`, accepted with `confirm: true`).
   - Scripts/Resources: `write_script`, `validate_gdscript` (valid + syntax error), `create_resource`, `validate_project`.
   - Animation/Gameplay: `create_animation`, `add_animation_track`, `insert_keyframe`, `setup_physics_body`, `setup_collision`, `get_audio_bus_layout`.
   - Runtime (with `mcp_runtime_probe.gd` autoload): `play_scene`, `is_playing`, `get_game_scene_tree`, `get_performance_monitors`, `capture_game_screenshot`, `simulate_action`, `set_breakpoint`, `force_break`, `step_over`, `continue_execution`, `stop_scene`.
7. **WebSocket Test**: Connect to `ws://127.0.0.1:8766` and invoke `get_addon_info` and `ping`.
8. **GPT Mobile Test**: Reconnect existing GPT Mobile client and confirm existing 18 workflows continue working unchanged.
