@tool
extends EditorPlugin

const MCPHttpServer := preload("scripts/server/mcp_http_server.gd")
const MCPWebSocketServer := preload("scripts/server/mcp_websocket_server.gd")
const MCPAndroidDebuggerRef := preload("scripts/runtime/mcp_android_debugger.gd")
const MCPLiveLoggerRef := preload("scripts/runtime/mcp_live_logger.gd")
const MCPDispatcherRef := preload("scripts/protocol/mcp_dispatcher.gd")
const MCPAIChatPanelRef := preload("scripts/ai/mcp_ai_chat_panel.gd")

var _http_server: MCPHttpServer
var _websocket_server: MCPWebSocketServer
var _debugger: MCPAndroidDebuggerRef
var _live_logger: MCPLiveLoggerRef
var _dispatcher: MCPDispatcherRef
var _ai_chat_panel: MCPAIChatPanelRef
var _started := false
var _user_stopped := false
var _last_http_error := ""
var _last_ws_error := ""


func _enter_tree() -> void:
	_live_logger = MCPLiveLoggerRef.new()
	OS.add_logger(_live_logger)
	MCPLiveLoggerRef.mark_active(true)

	_debugger = MCPAndroidDebuggerRef.new()
	add_debugger_plugin(_debugger)

	# Share a single MCPDispatcher across HTTP, WebSocket, and AI Chat to cut RAM usage on Android.
	_dispatcher = MCPDispatcherRef.new(get_editor_interface(), _debugger, self)

	_ai_chat_panel = MCPAIChatPanelRef.new()
	_ai_chat_panel.setup(get_editor_interface(), _dispatcher, self)
	get_editor_interface().get_editor_main_screen().add_child(_ai_chat_panel)
	_make_visible(false)

	start_servers()
	_started = true
	set_process(true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_on_focus_restored()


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


func start_servers() -> Dictionary:
	_user_stopped = false
	_last_http_error = ""
	_last_ws_error = ""

	if _http_server != null:
		_http_server.stop()
		_http_server = null
	if _websocket_server != null:
		_websocket_server.stop()
		_websocket_server = null

	_http_server = MCPHttpServer.new(get_editor_interface(), _debugger, self, _dispatcher)
	var error := _http_server.start()
	if error != OK:
		_last_http_error = error_string(error)
		push_error("Godot MCP Android failed to start HTTP JSON-RPC server: %s" % _last_http_error)
	else:
		print("Godot MCP Android HTTP JSON-RPC listening on %s:%d" % [_http_server.bind_host, _http_server.port])

	_websocket_server = MCPWebSocketServer.new(get_editor_interface(), _debugger, self, _dispatcher)
	error = _websocket_server.start()
	if error != OK:
		_last_ws_error = error_string(error)
		push_error("Godot MCP Android failed to start WebSocket JSON-RPC server: %s" % _last_ws_error)
	else:
		print("Godot MCP Android WebSocket JSON-RPC listening on ws://%s:%d" % [_websocket_server.bind_host, _websocket_server.port])

	return get_server_status()


func stop_servers(manual: bool = true) -> Dictionary:
	if manual:
		_user_stopped = true
	if _websocket_server != null:
		_websocket_server.stop()
		_websocket_server = null
	if _http_server != null:
		_http_server.stop()
		_http_server = null
	_last_http_error = ""
	_last_ws_error = ""
	return get_server_status()


func restart_servers() -> Dictionary:
	stop_servers(false)
	return start_servers()


func get_server_status() -> Dictionary:
	var host := str(ProjectSettings.get_setting(MCPHttpServer.SETTING_BIND_HOST, "127.0.0.1"))
	var http_port := int(ProjectSettings.get_setting(MCPHttpServer.SETTING_HTTP_PORT, 8765))
	var ws_port := int(ProjectSettings.get_setting(MCPWebSocketServer.SETTING_WS_PORT, 8766))
	var http_up := _http_server != null and _http_server.is_listening()
	var ws_up := _websocket_server != null and _websocket_server.is_listening()
	if _http_server != null:
		host = _http_server.bind_host
		http_port = _http_server.port
	if _websocket_server != null:
		ws_port = _websocket_server.port
	return {
		"http_listening": http_up,
		"ws_listening": ws_up,
		"host": host,
		"http_port": http_port,
		"ws_port": ws_port,
		"http_error": _last_http_error,
		"ws_error": _last_ws_error,
	}


func _on_focus_restored() -> void:
	if not _started or _user_stopped:
		return
	var http_ok := _http_server != null and _http_server.is_listening()
	var ws_ok := _websocket_server != null and _websocket_server.is_listening()
	if not http_ok or not ws_ok:
		restart_servers()


func _exit_tree() -> void:
	_started = false
	set_process(false)
	if _ai_chat_panel != null:
		_ai_chat_panel.queue_free()
		_ai_chat_panel = null

	stop_servers()
	_dispatcher = null

	if _debugger != null:
		remove_debugger_plugin(_debugger)
		_debugger.dispose()
		_debugger = null

	if _live_logger != null:
		OS.remove_logger(_live_logger)
		_live_logger = null
	MCPLiveLoggerRef.mark_active(false)


func _process(_delta: float) -> void:
	if _http_server != null:
		_http_server.poll()
	if _websocket_server != null:
		_websocket_server.poll()
