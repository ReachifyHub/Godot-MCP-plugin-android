@tool
extends EditorPlugin

const MCPHttpServer := preload("scripts/server/mcp_http_server.gd")
const MCPWebSocketServer := preload("scripts/server/mcp_websocket_server.gd")
const MCPUpdaterDock := preload("scripts/ui/mcp_updater_dock.gd")
const MCPAndroidDebuggerRef := preload("scripts/runtime/mcp_android_debugger.gd")
const MCPDispatcherRef := preload("scripts/protocol/mcp_dispatcher.gd")
const MCPAIChatPanelRef := preload("scripts/ai/mcp_ai_chat_panel.gd")

var _http_server: MCPHttpServer
var _websocket_server: MCPWebSocketServer
var _updater_dock: MCPUpdaterDock
var _debugger: MCPAndroidDebuggerRef
var _dispatcher: MCPDispatcherRef
var _ai_chat_panel: MCPAIChatPanelRef
var _started := false


func _enter_tree() -> void:
	_debugger = MCPAndroidDebuggerRef.new()
	add_debugger_plugin(_debugger)

	# Share a single MCPDispatcher across HTTP, WebSocket, and AI Chat to cut RAM usage on Android.
	_dispatcher = MCPDispatcherRef.new(get_editor_interface(), _debugger, self)

	_ai_chat_panel = MCPAIChatPanelRef.new()
	_ai_chat_panel.setup(get_editor_interface(), _dispatcher)
	get_editor_interface().get_editor_main_screen().add_child(_ai_chat_panel)
	_make_visible(false)

	_updater_dock = MCPUpdaterDock.new()
	_updater_dock.settings_changed.connect(_on_settings_changed)
	_updater_dock.focus_restored.connect(_on_focus_restored)
	add_control_to_dock(DOCK_SLOT_LEFT_BL, _updater_dock)

	_start_servers()
	_started = true
	set_process(true)


func _has_main_screen() -> bool:
	return true


func _make_visible(visible: bool) -> void:
	if _ai_chat_panel != null:
		_ai_chat_panel.visible = visible


func _get_plugin_name() -> String:
	return "AI Chat"


func _get_plugin_icon() -> Texture2D:
	var theme := get_editor_interface().get_editor_theme()
	if theme != null:
		for icon_name in ["Comment", "TextEdit", "Script", "Node"]:
			if theme.has_icon(icon_name, "EditorIcons"):
				return theme.get_icon(icon_name, "EditorIcons")
	return null


func _start_servers() -> void:
	if _http_server != null:
		_http_server.stop()
		_http_server = null
	if _websocket_server != null:
		_websocket_server.stop()
		_websocket_server = null

	_http_server = MCPHttpServer.new(get_editor_interface(), _debugger, self, _dispatcher)
	var error := _http_server.start()
	if error != OK:
		push_error("Godot MCP Android failed to start HTTP JSON-RPC server: %s" % error_string(error))
	else:
		print("Godot MCP Android HTTP JSON-RPC listening on %s:%d" % [_http_server.bind_host, _http_server.port])

	_websocket_server = MCPWebSocketServer.new(get_editor_interface(), _debugger, self, _dispatcher)
	error = _websocket_server.start()
	if error != OK:
		push_error("Godot MCP Android failed to start WebSocket JSON-RPC server: %s" % error_string(error))
	else:
		print("Godot MCP Android WebSocket JSON-RPC listening on ws://%s:%d" % [_websocket_server.bind_host, _websocket_server.port])


func _on_settings_changed(_host: String, _http_port: int, _ws_port: int) -> void:
	_restart_servers()


func _on_focus_restored() -> void:
	if not _started:
		return
	var http_ok := _http_server != null and _http_server.is_listening()
	var ws_ok := _websocket_server != null and _websocket_server.is_listening()
	if not http_ok or not ws_ok:
		_restart_servers()


func _restart_servers() -> void:
	if _http_server != null:
		_http_server.stop()
	if _websocket_server != null:
		_websocket_server.stop()
	_http_server = null
	_websocket_server = null
	_start_servers()


func _exit_tree() -> void:
	_started = false
	set_process(false)
	if _ai_chat_panel != null:
		_ai_chat_panel.queue_free()
		_ai_chat_panel = null

	if _updater_dock != null:
		remove_control_from_docks(_updater_dock)
		_updater_dock.queue_free()
		_updater_dock = null

	if _websocket_server != null:
		_websocket_server.stop()
		_websocket_server = null
	if _http_server != null:
		_http_server.stop()
		_http_server = null

	_dispatcher = null

	if _debugger != null:
		remove_debugger_plugin(_debugger)
		_debugger.dispose()
		_debugger = null


func _process(_delta: float) -> void:
	if _http_server != null:
		_http_server.poll()
	if _websocket_server != null:
		_websocket_server.poll()
