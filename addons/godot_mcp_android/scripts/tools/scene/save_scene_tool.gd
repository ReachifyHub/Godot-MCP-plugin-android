@tool
extends MCPTool


func get_name() -> String:
	return "save_scene"


func get_description() -> String:
	return "Save the currently edited scene safely (blocks saving while the game is playing on Android to avoid editor crashes)."


func get_input_schema() -> Dictionary:
	return {
		"type": "object",
		"properties": {
			"scene_path": {
				"type": "string",
				"description": "Optional res:// path to save as when the active scene has not been saved yet.",
			},
		},
		"additionalProperties": false,
	}


func execute(arguments: Dictionary) -> Dictionary:
	if editor_interface == null:
		return tool_error("EditorInterface is unavailable")
	if editor_interface.is_playing_scene():
		return tool_error("Refused to save scene while game is playing (can crash Godot Android). Call stop_scene first.")

	var root := editor_interface.get_edited_scene_root()
	if root == null:
		return tool_error("No active scene is open to save.")

	var target_path := String(arguments.get("scene_path", "")).strip_edges()
	if target_path.is_empty():
		target_path = root.scene_file_path

	if target_path.is_empty():
		return tool_error("Active scene has no file path yet. Pass scene_path (res://*.tscn) or use create_scene first.")

	if not target_path.begins_with("res://") or (not target_path.ends_with(".tscn") and not target_path.ends_with(".scn")):
		return tool_error("Invalid scene path (expected res://*.tscn or res://*.scn): %s" % target_path)

	var parent_dir := target_path.get_base_dir()
	if not parent_dir.is_empty() and not DirAccess.dir_exists_absolute(parent_dir):
		var mk_err := DirAccess.make_dir_recursive_absolute(parent_dir)
		if mk_err != OK:
			return tool_error("Failed to create parent directory '%s': %s" % [parent_dir, error_string(mk_err)])

	# Ensure direct path matches root.scene_file_path before calling EditorInterface.save_scene().
	if target_path == root.scene_file_path:
		var error := editor_interface.save_scene()
		return {
			"ok": error == OK,
			"scene_path": target_path,
			"error": error_string(error),
		}

	var packed := PackedScene.new()
	var pack_err := packed.pack(root)
	if pack_err != OK:
		return tool_error("Failed to pack scene tree: %s" % error_string(pack_err))
	var save_err := ResourceSaver.save(packed, target_path)
	if save_err != OK:
		return tool_error("Failed to save scene '%s': %s" % [target_path, error_string(save_err)])
	root.scene_file_path = target_path
	return {
		"ok": true,
		"scene_path": target_path,
		"error": error_string(OK),
	}
