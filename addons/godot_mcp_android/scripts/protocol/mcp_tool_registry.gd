@tool
class_name MCPToolRegistry
extends RefCounted

const PingTool := preload("res://addons/godot_mcp_android/scripts/tools/system/ping_tool.gd")
const ExecuteScriptTool := preload("res://addons/godot_mcp_android/scripts/tools/system/execute_script_tool.gd")
const GetSceneTreeTool := preload("res://addons/godot_mcp_android/scripts/tools/scene/get_scene_tree_tool.gd")
const AddNodeTool := preload("res://addons/godot_mcp_android/scripts/tools/scene/add_node_tool.gd")
const SetNodePropertyTool := preload("res://addons/godot_mcp_android/scripts/tools/scene/set_node_property_tool.gd")
const GetNodePropertyTool := preload("res://addons/godot_mcp_android/scripts/tools/scene/get_node_property_tool.gd")
const RemoveNodeTool := preload("res://addons/godot_mcp_android/scripts/tools/scene/remove_node_tool.gd")
const SaveSceneTool := preload("res://addons/godot_mcp_android/scripts/tools/scene/save_scene_tool.gd")
const GetProjectInfoTool := preload("res://addons/godot_mcp_android/scripts/tools/editor/get_project_info_tool.gd")
const ListFilesTool := preload("res://addons/godot_mcp_android/scripts/tools/filesystem/list_files_tool.gd")
const ReadFileTool := preload("res://addons/godot_mcp_android/scripts/tools/filesystem/read_file_tool.gd")
const WriteFileTool := preload("res://addons/godot_mcp_android/scripts/tools/filesystem/write_file_tool.gd")
const EditFileTool := preload("res://addons/godot_mcp_android/scripts/tools/filesystem/edit_file_tool.gd")
const GrepTool := preload("res://addons/godot_mcp_android/scripts/tools/filesystem/grep_tool.gd")
const ScanFilesystemTool := preload("res://addons/godot_mcp_android/scripts/tools/diagnostics/scan_filesystem_tool.gd")
const GetResourceUidTool := preload("res://addons/godot_mcp_android/scripts/tools/diagnostics/get_resource_uid_tool.gd")
const ValidateResourceTool := preload("res://addons/godot_mcp_android/scripts/tools/diagnostics/validate_resource_tool.gd")
const GetEditorLogTool := preload("res://addons/godot_mcp_android/scripts/tools/diagnostics/get_editor_log_tool.gd")

const MCPAndroidDebuggerRef := preload("res://addons/godot_mcp_android/scripts/runtime/mcp_android_debugger.gd")
const SceneExtTools := preload("res://addons/godot_mcp_android/scripts/tools/scene_ext/scene_ext_tools.gd")
const NodeExtTools := preload("res://addons/godot_mcp_android/scripts/tools/node_ext/node_ext_tools.gd")
const ScriptsExtTools := preload("res://addons/godot_mcp_android/scripts/tools/scripts_ext/scripts_tools.gd")
const ResourcesExtTools := preload("res://addons/godot_mcp_android/scripts/tools/resources_ext/resources_tools.gd")
const AnimationExtTools := preload("res://addons/godot_mcp_android/scripts/tools/animation_ext/animation_tools.gd")
const GameplayExtTools := preload("res://addons/godot_mcp_android/scripts/tools/gameplay_ext/gameplay_tools.gd")
const RuntimeExtTools := preload("res://addons/godot_mcp_android/scripts/tools/runtime_ext/runtime_tools.gd")

var _tools: Dictionary = {}


func _init(
	editor_interface: EditorInterface,
	debugger: MCPAndroidDebuggerRef = null,
	plugin: EditorPlugin = null,
) -> void:
	# Preserved original 18 tools (backwards-compatible names and behavior)
	register(PingTool.new(editor_interface))
	register(ExecuteScriptTool.new(editor_interface))
	register(GetSceneTreeTool.new(editor_interface))
	register(AddNodeTool.new(editor_interface))
	register(SetNodePropertyTool.new(editor_interface))
	register(GetNodePropertyTool.new(editor_interface))
	register(RemoveNodeTool.new(editor_interface))
	register(SaveSceneTool.new(editor_interface))
	register(GetProjectInfoTool.new(editor_interface))
	register(ListFilesTool.new(editor_interface))
	register(ReadFileTool.new(editor_interface))
	register(WriteFileTool.new(editor_interface))
	register(EditFileTool.new(editor_interface))
	register(GrepTool.new(editor_interface))
	register(ScanFilesystemTool.new(editor_interface))
	register(GetResourceUidTool.new(editor_interface))
	register(ValidateResourceTool.new(editor_interface))
	register(GetEditorLogTool.new(editor_interface))

	# Ported HybridIndie godot-mcp tool packs (Android-compatible pure GDScript)
	_register_many(SceneExtTools.create_tools(editor_interface))
	_register_many(NodeExtTools.create_tools(editor_interface))
	_register_many(ScriptsExtTools.create_tools(editor_interface))
	_register_many(ResourcesExtTools.create_tools(editor_interface, plugin))
	_register_many(AnimationExtTools.create_tools(editor_interface))
	_register_many(GameplayExtTools.create_tools(editor_interface))
	_register_many(RuntimeExtTools.create_tools(editor_interface, debugger, self))


func _register_many(tools: Array[MCPTool]) -> void:
	for tool in tools:
		register(tool)


func register(tool: MCPTool) -> void:
	var tool_name := tool.get_name()
	if _tools.has(tool_name):
		push_warning("Godot MCP Android: skipping duplicate tool registration for '%s' to preserve existing tool." % tool_name)
		return
	_tools[tool_name] = tool


func has_tool(name: String) -> bool:
	return _tools.has(name)


func get_tool(name: String) -> MCPTool:
	return _tools.get(name)


func get_tool_count() -> int:
	return _tools.size()


func list_categories() -> Array[String]:
	var seen: Dictionary = {}
	var categories: Array[String] = []
	for tool in _tools.values():
		var cat := str(tool.get_category())
		if not cat.is_empty() and not seen.has(cat):
			seen[cat] = true
			categories.append(cat)
	categories.sort()
	return categories


func list_tool_definitions(category: String = "") -> Array:
	var filter := category.strip_edges()
	var definitions: Array = []
	for tool in _tools.values():
		if not filter.is_empty() and str(tool.get_category()) != filter:
			continue
		definitions.append(tool.get_definition())
	return definitions
