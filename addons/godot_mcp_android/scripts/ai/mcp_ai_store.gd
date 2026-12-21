@tool
class_name MCPAIStore
extends RefCounted
## Persistent local storage under user://godot_mcp_ai/ for AI Chat settings
## (API keys stay OUT of res:// and project.godot), provider/tool presets,
## editable markdown skills, and saved chat transcripts.

const ROOT_DIR := "user://godot_mcp_ai"
const SETTINGS_PATH := "user://godot_mcp_ai/settings.json"
const SKILLS_DIR := "user://godot_mcp_ai/skills"
const PROJECT_SKILLS_DIR := "res://.mcp_skills"
const CHATS_DIR := "user://godot_mcp_ai/chats"

const PROVIDER_PRESETS := [
	{"label": "NanoGPT", "base_url": "https://nano-gpt.com/api/v1", "model": "zai-org/GLM-4.5-Flash"},
	{"label": "OpenRouter", "base_url": "https://openrouter.ai/api/v1", "model": "google/gemini-2.5-flash"},
	{"label": "OpenAI", "base_url": "https://api.openai.com/v1", "model": "gpt-4.1-mini"},
	{"label": "DeepSeek", "base_url": "https://api.deepseek.com/v1", "model": "deepseek-chat"},
	{"label": "Groq", "base_url": "https://api.groq.com/openai/v1", "model": "llama-3.3-70b-versatile"},
	{"label": "Gemini (OpenAI-compat)", "base_url": "https://generativelanguage.googleapis.com/v1beta/openai", "model": "gemini-2.5-flash"},
	{"label": "Local Ollama", "base_url": "http://127.0.0.1:11434/v1", "model": "qwen2.5-coder:7b"},
	{"label": "Custom", "base_url": "", "model": ""},
]

const TOOL_PRESETS := {
	"smart_core": {
		"label": "Smart Core (fast)",
		"categories": ["core", "system", "scene", "scene_edit", "filesystem", "scripts", "diagnostics", "editor", "project"],
	},
	"scene_nodes": {
		"label": "Scene & Nodes",
		"categories": ["core", "scene", "scene_edit", "scene_3d", "inspection", "tilemap", "resources_edit"],
	},
	"gameplay_audio": {
		"label": "Gameplay & Audio",
		"categories": ["core", "scene", "scene_edit", "physics", "audio", "particles", "navigation", "animation", "shader", "theme_ui"],
	},
	"runtime_debug": {
		"label": "Runtime & Debug",
		"categories": ["core", "runtime", "input", "input_map", "profiling", "debugger", "diagnostics"],
	},
	"all": {
		"label": "All 161 Tools",
		"categories": ["*"],
	},
	"chat_only": {
		"label": "Chat Only (0 Tools)",
		"categories": [],
	},
}

const DEFAULT_SKILLS := {
	"godot_48_gdscript": {
		"title": "Godot 4.8 GDScript",
		"body": "Always write clean Godot 4.8 GDScript:\n- Declare every signal explicitly (`signal foo(arg)`) before calling `.emit()`.\n- Avoid `:=` on Variant return values (`ClassDB.instantiate()`, `ResourceLoader.load()`, `Dictionary.get()`); use explicit types (`var x: Node = ...` or `var x: Variant = ...`).\n- Prefer `@export` variables, typed arrays (`Array[Node]`), and safe `is` checks.\n- After creating or editing scripts, run `validate_gdscript` or `validate_project` to catch parse errors before moving on.",
	},
	"android_scene_safety": {
		"title": "Android Scene Safety",
		"body": "When working inside Godot 4.8 on Android:\n- Never call `save_scene`, `save_all_scenes`, or `reload_scene` while a game is actively playing — call `stop_scene` first to avoid Android editor crashes.\n- Set Game Embed Mode to Disabled in Editor Settings when playtesting on Android.\n- Keep scenes modular and small to avoid Android Low-Memory Killer spikes during saves.\n- Verify scene mutations with `get_scene_tree` after saving, and keep `owner` set on every added node.\n- Do not overwrite `.tscn` files with `write_file` while the same scene is actively open unless you reload it carefully.",
	},
	"mobile_performance": {
		"title": "Mobile Compatibility Perf",
		"body": "Target Android mobile hardware:\n- Prefer the `gl_compatibility` renderer unless the user requests Vulkan mobile features.\n- Keep shaders lightweight, reuse materials/meshes, and avoid unnecessary per-frame allocations or heavy post-processing.\n- Set up sensible touch/virtual controls when building mobile gameplay.",
	},
	"concise_builder": {
		"title": "Concise Builder Mode",
		"body": "Work efficiently in small verified steps:\n- Inspect before modifying.\n- Group independent edits and verify after each milestone.\n- Report exact errors honestly — never claim a tool succeeded if it returned `ok: false`.\n- Keep replies crisp and easy to read on a phone screen.",
	},
}


static func ensure_dirs() -> void:
	for dir_path in [ROOT_DIR, SKILLS_DIR, CHATS_DIR]:
		if not DirAccess.dir_exists_absolute(dir_path):
			DirAccess.make_dir_recursive_absolute(dir_path)
	seed_default_skills()


static func default_settings() -> Dictionary:
	return {
		"provider_label": "NanoGPT",
		"base_url": "https://nano-gpt.com/api/v1",
		"api_key": "",
		"model": "zai-org/GLM-4.5-Flash",
		"temperature": 0.3,
		"max_tokens": 4096,
		"max_steps": 25,
		"stream": true,
		"tool_preset": "smart_core",
		"enabled_categories": TOOL_PRESETS["smart_core"]["categories"].duplicate(),
		"allow_tool_requests": true,
		"saved_extra_tools": [],
		"smart_token_saver": true,
		"keep_recent_tool_results": 4,
		"enabled_skills": ["godot_48_gdscript", "android_scene_safety", "concise_builder"],
		"active_chat_id": "",
		"saved_models": [],
	}


static func load_settings() -> Dictionary:
	ensure_dirs()
	var defaults := default_settings()
	if not FileAccess.file_exists(SETTINGS_PATH):
		return defaults
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.READ)
	if f == null:
		return defaults
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return defaults
	var merged := defaults.duplicate(true)
	for k in (parsed as Dictionary).keys():
		merged[k] = parsed[k]
	return merged


static func save_settings(settings: Dictionary) -> Error:
	ensure_dirs()
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(settings, "\t"))
	f.close()
	return OK


static func seed_default_skills() -> void:
	for skill_id in DEFAULT_SKILLS.keys():
		var path := SKILLS_DIR.path_join("%s.md" % skill_id)
		if FileAccess.file_exists(path):
			continue
		var info: Dictionary = DEFAULT_SKILLS[skill_id]
		var content := "# %s\n\n%s\n" % [str(info["title"]), str(info["body"])]
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f != null:
			f.store_string(content)
			f.close()


static func list_skills() -> Array[Dictionary]:
	ensure_dirs()
	var out: Array[Dictionary] = []
	var seen: Dictionary = {}
	_scan_skills_dir(SKILLS_DIR, "user", out, seen)
	if DirAccess.dir_exists_absolute(PROJECT_SKILLS_DIR):
		_scan_skills_dir(PROJECT_SKILLS_DIR, "project", out, seen)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a.get("title", "")).to_lower() < str(b.get("title", "")).to_lower()
	)
	return out


static func _scan_skills_dir(dir_path: String, source: String, out: Array[Dictionary], seen: Dictionary) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var fname := dir.get_next()
	while not fname.is_empty():
		if not dir.current_is_dir() and fname.ends_with(".md"):
			var skill_id := fname.get_basename()
			var key := skill_id if source == "user" else "project:" + skill_id
			if not seen.has(key):
				seen[key] = true
				var full := dir_path.path_join(fname)
				var f := FileAccess.open(full, FileAccess.READ)
				var content := f.get_as_text() if f != null else ""
				if f != null:
					f.close()
				var title := skill_id.replace("_", " ").capitalize()
				for line in content.split("\n"):
					var trimmed := line.strip_edges()
					if trimmed.begins_with("# "):
						title = trimmed.substr(2).strip_edges()
						break
				out.append({
					"id": key,
					"title": title,
					"path": full,
					"source": source,
					"content": content,
				})
		fname = dir.get_next()
	dir.list_dir_end()


static func save_skill(skill_id: String, title: String, body: String) -> String:
	ensure_dirs()
	var clean_id := skill_id.strip_edges().to_lower().replace(" ", "_")
	var safe := ""
	for i in range(clean_id.length()):
		var ch := clean_id[i]
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "_" or ch == "-":
			safe += ch
	if safe.is_empty():
		safe = "skill_%d" % Time.get_unix_time_from_system()
	var path := SKILLS_DIR.path_join("%s.md" % safe)
	var clean_body := body.strip_edges()
	var text := clean_body
	if not clean_body.begins_with("# "):
		text = "# %s\n\n%s\n" % [title.strip_edges() if not title.strip_edges().is_empty() else safe, clean_body]
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(text)
		f.close()
	return safe


static func delete_skill(skill_id: String) -> bool:
	if skill_id.begins_with("project:"):
		return false
	var path := SKILLS_DIR.path_join("%s.md" % skill_id)
	if FileAccess.file_exists(path):
		return DirAccess.remove_absolute(path) == OK
	return false


static func new_chat_id() -> String:
	return "chat_%d_%d" % [int(Time.get_unix_time_from_system()), Time.get_ticks_msec() % 10000]


static func save_chat(chat_id: String, title: String, display_entries: Array, api_messages: Array) -> Error:
	ensure_dirs()
	var payload := {
		"id": chat_id,
		"title": title,
		"updated_at": int(Time.get_unix_time_from_system()),
		"display_entries": display_entries,
		"api_messages": api_messages,
	}
	var path := CHATS_DIR.path_join("%s.json" % chat_id)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(payload))
	f.close()
	return OK


static func load_chat(chat_id: String) -> Dictionary:
	if chat_id.is_empty():
		return {}
	var path := CHATS_DIR.path_join("%s.json" % chat_id)
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return parsed as Dictionary


static func list_chats() -> Array[Dictionary]:
	ensure_dirs()
	var out: Array[Dictionary] = []
	var dir := DirAccess.open(CHATS_DIR)
	if dir == null:
		return out
	dir.list_dir_begin()
	var fname := dir.get_next()
	while not fname.is_empty():
		if not dir.current_is_dir() and fname.ends_with(".json"):
			var f := FileAccess.open(CHATS_DIR.path_join(fname), FileAccess.READ)
			if f != null:
				var parsed: Variant = JSON.parse_string(f.get_as_text())
				f.close()
				if typeof(parsed) == TYPE_DICTIONARY:
					var d: Dictionary = parsed
					out.append({
						"id": str(d.get("id", fname.get_basename())),
						"title": str(d.get("title", "Untitled chat")),
						"updated_at": int(d.get("updated_at", 0)),
						"count": (d.get("display_entries", []) as Array).size(),
					})
		fname = dir.get_next()
	dir.list_dir_end()
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("updated_at", 0)) > int(b.get("updated_at", 0))
	)
	return out


static func delete_chat(chat_id: String) -> bool:
	var path := CHATS_DIR.path_join("%s.json" % chat_id)
	if FileAccess.file_exists(path):
		return DirAccess.remove_absolute(path) == OK
	return false
