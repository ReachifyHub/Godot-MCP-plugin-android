@tool
class_name MCPWebSocketServer
extends RefCounted

const MCPDispatcher := preload("../protocol/mcp_dispatcher.gd")
const MCPAndroidDebuggerRef := preload("../runtime/mcp_android_debugger.gd")

const SETTING_BIND_HOST := "godot_mcp_android/bind_host"
const SETTING_WS_PORT := "godot_mcp_android/ws_port"
const WS_BUFFER_BYTES := 4 * 1024 * 1024
const WS_MAX_QUEUED_PACKETS := 4096

var bind_host := "127.0.0.1"
var port := 8766

var _editor_interface: EditorInterface
var _dispatcher: MCPDispatcher
var _server := TCPServer.new()
var _clients: Array[WebSocketPeer] = []


func _init(
	editor_interface: EditorInterface,
	debugger: MCPAndroidDebuggerRef = null,
	plugin: EditorPlugin = null,
	shared_dispatcher: MCPDispatcher = null,
) -> void:
	_editor_interface = editor_interface
	_dispatcher = shared_dispatcher if shared_dispatcher != null else MCPDispatcher.new(_editor_interface, debugger, plugin)


func start() -> Error:
	_apply_settings()
	return _server.listen(port, bind_host)


func is_listening() -> bool:
	return _server.is_listening()


func configure(host: String, p_port: int) -> void:
	bind_host = host
	port = p_port


func restart() -> Error:
	stop()
	return start()


func _apply_settings() -> void:
	bind_host = ProjectSettings.get_setting(SETTING_BIND_HOST, bind_host)
	port = ProjectSettings.get_setting(SETTING_WS_PORT, port)


func stop() -> void:
	for websocket in _clients:
		if websocket != null:
			websocket.close()
	_clients.clear()
	_server.stop()


func poll() -> void:
	while _server.is_connection_available():
		var stream := _server.take_connection()
		stream.set_no_delay(true)

		var websocket := WebSocketPeer.new()
		websocket.inbound_buffer_size = WS_BUFFER_BYTES
		websocket.outbound_buffer_size = WS_BUFFER_BYTES
		websocket.max_queued_packets = WS_MAX_QUEUED_PACKETS
		var error := websocket.accept_stream(stream)
		if error != OK:
			stream.disconnect_from_host()
			continue

		_clients.append(websocket)

	for index in range(_clients.size() - 1, -1, -1):
		var websocket := _clients[index]
		websocket.poll()

		var state := websocket.get_ready_state()
		if state == WebSocketPeer.STATE_CLOSED:
			_clients.remove_at(index)
			continue

		if state != WebSocketPeer.STATE_OPEN:
			continue

		while websocket.get_available_packet_count() > 0:
			var packet := websocket.get_packet()
			var request_text := packet.get_string_from_utf8()
			var response := _handle_message(request_text)
			var send_err := websocket.send_text(JSON.stringify(response))
			if send_err != OK:
				push_warning("Godot MCP Android WebSocket send_text failed: %s" % error_string(send_err))


func _handle_message(request_text: String) -> Dictionary:
	var parsed = JSON.parse_string(request_text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {
			"jsonrpc": "2.0",
			"id": null,
			"error": {
				"code": -32700,
				"message": "parse error: request message must be a JSON object",
			},
		}

	return _dispatcher.handle(parsed)
