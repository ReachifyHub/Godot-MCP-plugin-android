@tool
class_name MCPAndroidPaths
extends RefCounted
## Strict res:// project containment guard (ported from HybridIndie godot-mcp).
## Dependency-free leaf script safe on Godot 4.3–4.8 Android & desktop.

const SCHEME := "res://"
const _DRIVE_LETTERS := "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"


static func res_path_error(path: String) -> String:
	if not path.begins_with(SCHEME):
		return "'%s' must be a res:// path inside the project." % path
	if path.contains("\\"):
		return "'%s' escapes the project root (res://): use '/' separators, not backslashes." % path
	var rest := path.substr(SCHEME.length())
	if rest.length() >= 2 and rest[1] == ":" and _DRIVE_LETTERS.contains(rest[0]):
		return "'%s' escapes the project root (res://): Windows drive letters are not allowed." % path
	if rest.begins_with("/"):
		return "'%s' escapes the project root (res://): path after res:// must be relative." % path
	var depth := 0
	for part: String in rest.split("/"):
		if part.is_empty() or part == ".":
			continue
		if part == "..":
			if depth == 0:
				return "'%s' escapes the project root (res://)." % path
			depth -= 1
		else:
			depth += 1
	return ""


static func optional_res_path_error(path: String) -> String:
	if path.is_empty() or path.begins_with("uid://"):
		return ""
	return res_path_error(path)


static func normalize_to_res(raw_path: String) -> String:
	var cleaned := raw_path.strip_edges().replace("\\", "/")
	if cleaned.begins_with("uid://"):
		return cleaned
	if cleaned.begins_with(SCHEME):
		return cleaned
	while cleaned.begins_with("/"):
		cleaned = cleaned.substr(1)
	if cleaned.is_empty() or cleaned == ".":
		return SCHEME
	return SCHEME + cleaned
