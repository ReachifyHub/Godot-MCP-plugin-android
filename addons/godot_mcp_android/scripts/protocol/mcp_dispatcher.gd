@tool
class_name MCPDispatcher
extends RefCounted

const MCPResponse := preload("mcp_response.gd")
const MCPToolRegistry := preload("mcp_tool_registry.gd")

const MCPAndroidDebuggerRef := preload("../runtime/mcp_android_debugger.gd")

var _registry: MCPToolRegistry


func _init(
	editor_interface: EditorInterface,
	debugger: MCPAndroidDebuggerRef = null,
	plugin: EditorPlugin = null,
) -> void:
	_registry = MCPToolRegistry.new(editor_interface, debugger, plugin)


func get_registry() -> MCPToolRegistry:
	return _registry


func call_tool_direct(tool_name: String, arguments: Dictionary) -> Dictionary:
	if not _registry.has_tool(tool_name):
		return {"ok": false, "error": "unknown tool: %s" % tool_name}
	var tool := _registry.get_tool(tool_name)
	var res: Variant = tool.execute(arguments)
	if typeof(res) != TYPE_DICTIONARY:
		return {"ok": false, "error": "tool returned non-object response: %s" % tool_name}
	return res


func handle(request: Dictionary) -> Dictionary:
	var id = request.get("id", null)
	var method := String(request.get("method", ""))
	var params: Variant = request.get("params", {})

	match method:
		"initialize":
			return MCPResponse.result(id, {
				"protocolVersion": "2024-11-05",
				"serverInfo": {
					"name": "godot-mcp-android",
					"version": "0.5.9",
				},
				"capabilities": {
					"tools": {},
				},
			})
		"tools/list":
			var category := ""
			if typeof(params) == TYPE_DICTIONARY:
				category = str(params.get("category", ""))
			return MCPResponse.result(id, {
				"tools": _registry.list_tool_definitions(category),
			})
		"tools/call":
			if typeof(params) != TYPE_DICTIONARY:
				return MCPResponse.error(id, -32602, "tools/call params must be an object")
			return _call_tool(id, params)
		_:
			return MCPResponse.error(id, -32601, "method not found: %s" % method)


func _call_tool(id, params: Dictionary) -> Dictionary:
	var name := String(params.get("name", ""))
	var arguments: Variant = params.get("arguments", {})
	if not _registry.has_tool(name):
		return MCPResponse.error(id, -32602, "unknown tool: %s" % name)
	if typeof(arguments) != TYPE_DICTIONARY:
		return MCPResponse.error(id, -32602, "tool arguments must be an object")

	var tool := _registry.get_tool(name)
	return MCPResponse.tool_result(id, tool.execute(arguments))
