@tool
class_name MCPGenericTool
extends MCPTool
## Lightweight callable-backed MCPTool used by domain tool packs.
## Keeps tool count high with minimal file overhead on Godot Android.

var _name: String
var _description: String
var _schema: Dictionary
var _category: String
var _handler: Callable
var _owner: RefCounted = null


func _init(
	p_editor_interface: EditorInterface,
	p_name: String,
	p_description: String,
	p_schema: Dictionary,
	p_handler: Callable,
	p_category: String = "core",
) -> void:
	super._init(p_editor_interface)
	_name = p_name
	_description = p_description
	_schema = p_schema
	_handler = p_handler
	if p_handler.is_valid():
		var obj := p_handler.get_object()
		if obj is RefCounted:
			_owner = obj as RefCounted
	_category = p_category


func get_name() -> String:
	return _name


func get_description() -> String:
	return _description


func get_category() -> String:
	return _category


func get_input_schema() -> Dictionary:
	return _schema


func execute(arguments: Dictionary) -> Dictionary:
	if not _handler.is_valid():
		return tool_error("tool handler is not bound: %s" % _name)
	var out: Variant = _handler.call(arguments)
	if typeof(out) != TYPE_DICTIONARY:
		return tool_error("tool returned non-object response: %s" % _name)
	return out
