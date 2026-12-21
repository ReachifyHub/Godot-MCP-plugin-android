@tool
class_name MCPAIChatPanel
extends Control
## Full-screen mobile-first AI Chat workspace living in Godot's Main Screen tab
## ("AI Chat" alongside 2D / 3D / Script / AssetLib). Connects directly to ANY
## OpenAI-compatible API with real SSE token streaming and calls all 161 MCP tools
## in-process through the shared MCPDispatcher (zero localhost socket overhead).

const MCPAIStoreRef := preload("mcp_ai_store.gd")
const MCPOpenAIClientRef := preload("mcp_openai_client.gd")
const MCPDispatcherRef := preload("../protocol/mcp_dispatcher.gd")
const MCPToolRegistryRef := preload("../protocol/mcp_tool_registry.gd")
const MCPUpdaterDockRef := preload("../ui/mcp_updater_dock.gd")

const SETTING_BIND_HOST := "godot_mcp_android/bind_host"
const SETTING_HTTP_PORT := "godot_mcp_android/http_port"
const SETTING_WS_PORT := "godot_mcp_android/ws_port"
const MAX_TOOL_OUTPUT_CHARS := 8000
const MAX_API_HISTORY_MESSAGES := 48
const REQUEST_TOOLS_NAME := "request_tools"

signal _tool_approval_decided(decision: String)

const COL_BG := Color(0.075, 0.098, 0.125)
const COL_BAR := Color(0.102, 0.133, 0.173)
const COL_SURFACE := Color(0.114, 0.149, 0.192)
const COL_SURFACE_ALT := Color(0.145, 0.188, 0.239)
const COL_USER_BG := Color(0.118, 0.255, 0.376)
const COL_USER_BORDER := Color(0.220, 0.447, 0.631)
const COL_BORDER := Color(0.176, 0.235, 0.298)
const COL_TEXT := Color(0.902, 0.929, 0.953)
const COL_MUTED := Color(0.557, 0.631, 0.698)
const COL_ACCENT := Color(0.278, 0.549, 0.749)
const COL_OK := Color(0.247, 0.725, 0.314)
const COL_WARN := Color(0.824, 0.600, 0.133)
const COL_ERR := Color(0.910, 0.318, 0.318)

var _ei: EditorInterface
var _dispatcher: MCPDispatcherRef
var _plugin: EditorPlugin = null
var _client: MCPOpenAIClientRef

var _settings: Dictionary = {}
var _chat_id: String = ""
var _chat_title: String = "New Chat"
var _display_entries: Array = []
var _api_messages: Array = []

var _running_loop: bool = false
var _cancel_requested: bool = false
var _step_count: int = 0
var _active_stream_label: Label = null
var _active_thinking_label: Label = null
var _active_thinking_toggle: Button = null
var _active_assistant_entry: Dictionary = {}
var _last_kb_px: int = -1
var _auto_scroll_pending: bool = false
var _user_scrolled_up: bool = false
var _testing_connection: bool = false
var _session_unlocked_tools: Array[String] = []
var _waiting_tool_approval: bool = false
var _compacting_chat: bool = false
var _last_saved_tokens: int = 0
var _last_prompt_tokens: int = 0
var _total_session_tokens: int = 0

# UI refs
var _root_vbox: VBoxContainer
var _status_dot: ColorRect
var _model_btn: Button
var _tools_btn: Button
var _skills_btn: Button
var _server_btn: Button
var _status_label: Label
var _scroll: ScrollContainer
var _messages_vbox: VBoxContainer
var _empty_state: VBoxContainer
var _input_edit: TextEdit
var _send_btn: Button
var _stop_btn: Button
var _kb_spacer: Control
var _modal_backdrop: ColorRect
var _modal_host: PanelContainer

# Dynamic modal state
var _settings_status_label: Label = null
var _settings_models_opt: OptionButton = null
var _settings_model_input: LineEdit = null
var _settings_base_url_input: LineEdit = null
var _settings_api_key_input: LineEdit = null
var _settings_temp_spin: SpinBox = null
var _settings_max_tok_spin: SpinBox = null
var _settings_max_steps_spin: SpinBox = null
var _settings_stream_check: CheckButton = null
var _settings_token_saver_check: CheckButton = null
var _tools_summary_label: Label = null
var _skill_id_edit: LineEdit = null
var _skill_title_edit: LineEdit = null
var _skill_body_edit: TextEdit = null
var _server_http_status_lbl: Label = null
var _server_ws_status_lbl: Label = null
var _server_host_input: LineEdit = null
var _server_http_port_spin: SpinBox = null
var _server_ws_port_spin: SpinBox = null
var _server_notice_lbl: Label = null
var _last_server_poll_ms: int = 0


func setup(editor_interface: EditorInterface, dispatcher: MCPDispatcherRef, plugin: EditorPlugin = null) -> void:
	_ei = editor_interface
	_dispatcher = dispatcher
	_plugin = plugin


func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	set_anchors_preset(Control.PRESET_FULL_RECT)

	_settings = MCPAIStoreRef.load_settings()
	_client = MCPOpenAIClientRef.new()
	add_child(_client)
	_client.stream_delta.connect(_on_stream_delta)
	_client.stream_status.connect(_on_stream_status)
	_client.chat_completed.connect(_on_chat_completed)
	_client.models_loaded.connect(_on_models_loaded)
	_client.request_failed.connect(_on_request_failed)

	_build_ui()
	_load_initial_chat()
	_refresh_header_badges()
	set_process(true)


func _process(_delta: float) -> void:
	if _auto_scroll_pending and _scroll != null:
		_auto_scroll_pending = false
		if not _user_scrolled_up:
			var vbar := _scroll.get_v_scroll_bar()
			if vbar != null:
				_scroll.scroll_vertical = int(vbar.max_value)

	if _kb_spacer != null and DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		var kb_px := DisplayServer.virtual_keyboard_get_height()
		if kb_px != _last_kb_px:
			_last_kb_px = kb_px
			var win_size := DisplayServer.window_get_size()
			var local_h := 0.0
			if kb_px > 0 and win_size.y > 0 and size.y > 0.0:
				local_h = float(kb_px) * (size.y / float(win_size.y))
			_kb_spacer.custom_minimum_size = Vector2(0, maxf(0.0, local_h))
			if local_h > 0.0:
				_auto_scroll_pending = true

	var now_ms := Time.get_ticks_msec()
	if now_ms - _last_server_poll_ms >= 1000:
		_last_server_poll_ms = now_ms
		_refresh_server_badge()


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = COL_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	_root_vbox = VBoxContainer.new()
	_root_vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root_vbox.add_theme_constant_override("separation", 0)
	add_child(_root_vbox)

	# -- Top Header Bar (wraps cleanly on narrow Android portrait screens) --
	var header := PanelContainer.new()
	header.add_theme_stylebox_override("panel", _style_box(COL_BAR, COL_BORDER, 0, 12, 8, 1))
	_root_vbox.add_child(header)

	var header_flow := HFlowContainer.new()
	header_flow.add_theme_constant_override("h_separation", 8)
	header_flow.add_theme_constant_override("v_separation", 6)
	header.add_child(header_flow)

	var title_box := HBoxContainer.new()
	title_box.add_theme_constant_override("separation", 7)
	header_flow.add_child(title_box)

	_status_dot = ColorRect.new()
	_status_dot.custom_minimum_size = Vector2(9, 9)
	_status_dot.color = COL_MUTED
	_status_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_box.add_child(_status_dot)

	var title_lbl := Label.new()
	title_lbl.text = "MCP AI"
	title_lbl.add_theme_font_size_override("font_size", 15)
	title_lbl.add_theme_color_override("font_color", COL_TEXT)
	title_box.add_child(title_lbl)

	_model_btn = _make_chip_button("Configure Model", COL_SURFACE_ALT)
	_model_btn.pressed.connect(_open_settings_modal)
	header_flow.add_child(_model_btn)

	_tools_btn = _make_chip_button("Tools", COL_SURFACE)
	_tools_btn.pressed.connect(_open_tools_modal)
	header_flow.add_child(_tools_btn)

	_skills_btn = _make_chip_button("Skills", COL_SURFACE)
	_skills_btn.pressed.connect(_open_skills_modal)
	header_flow.add_child(_skills_btn)

	var chats_btn := _make_chip_button("Chats", COL_SURFACE)
	chats_btn.pressed.connect(_open_chats_modal)
	header_flow.add_child(chats_btn)

	var new_btn := _make_chip_button("+ New", COL_SURFACE)
	new_btn.pressed.connect(_start_new_chat)
	header_flow.add_child(new_btn)

	var compact_btn := _make_chip_button("Compact", COL_SURFACE)
	compact_btn.pressed.connect(_on_compact_chat_pressed)
	header_flow.add_child(compact_btn)

	_server_btn = _make_chip_button("Server", COL_SURFACE)
	_server_btn.pressed.connect(_open_server_modal)
	header_flow.add_child(_server_btn)

	var settings_btn := _make_chip_button("Settings", COL_SURFACE)
	settings_btn.pressed.connect(_open_settings_modal)
	header_flow.add_child(settings_btn)

	# -- Status Strip --
	var status_bar := PanelContainer.new()
	status_bar.add_theme_stylebox_override("panel", _style_box(Color(0.086, 0.114, 0.145), COL_BORDER, 0, 12, 4, 0))
	_root_vbox.add_child(status_bar)

	_status_label = Label.new()
	_status_label.text = "Ready — direct in-process MCP tool access (no localhost lag)."
	_status_label.add_theme_font_size_override("font_size", 11)
	_status_label.add_theme_color_override("font_color", COL_MUTED)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_bar.add_child(_status_label)

	# -- Scrollable Message Feed --
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	_root_vbox.add_child(_scroll)

	var vbar := _scroll.get_v_scroll_bar()
	if vbar != null:
		vbar.value_changed.connect(_on_scroll_changed)

	var feed_margin := MarginContainer.new()
	feed_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	feed_margin.add_theme_constant_override("margin_left", 10)
	feed_margin.add_theme_constant_override("margin_right", 10)
	feed_margin.add_theme_constant_override("margin_top", 10)
	feed_margin.add_theme_constant_override("margin_bottom", 10)
	_scroll.add_child(feed_margin)

	_messages_vbox = VBoxContainer.new()
	_messages_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_messages_vbox.add_theme_constant_override("separation", 10)
	feed_margin.add_child(_messages_vbox)

	# -- Empty State --
	_empty_state = VBoxContainer.new()
	_empty_state.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_empty_state.add_theme_constant_override("separation", 10)
	_messages_vbox.add_child(_empty_state)

	var welcome_card := PanelContainer.new()
	welcome_card.add_theme_stylebox_override("panel", _style_box(COL_SURFACE, COL_BORDER, 10, 14, 14, 1))
	_empty_state.add_child(welcome_card)

	var wc_v := VBoxContainer.new()
	wc_v.add_theme_constant_override("separation", 6)
	welcome_card.add_child(wc_v)

	var wt := Label.new()
	wt.text = "Built-in Godot MCP AI Assistant"
	wt.add_theme_font_size_override("font_size", 16)
	wt.add_theme_color_override("font_color", COL_TEXT)
	wt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	wc_v.add_child(wt)

	var wd := Label.new()
	wd.text = "Chat with any OpenAI-compatible model (NanoGPT, OpenRouter, OpenAI, DeepSeek, Groq, Gemini, Ollama) directly inside Godot. Calls MCP tools in-process so Android won't kill a second app."
	wd.add_theme_font_size_override("font_size", 12)
	wd.add_theme_color_override("font_color", COL_MUTED)
	wd.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	wc_v.add_child(wd)

	var starters := HFlowContainer.new()
	starters.add_theme_constant_override("h_separation", 8)
	starters.add_theme_constant_override("v_separation", 8)
	wc_v.add_child(starters)

	for prompt_info in [
		{"label": "Inspect project", "text": "Inspect this Godot project (renderer, settings, main scene, and folder structure) and summarize what's here."},
		{"label": "Check scene tree", "text": "Inspect the active edited scene tree and check if anything looks misconfigured."},
		{"label": "Validate project", "text": "Run validate_project and list any broken references, missing autoloads, or errors."},
		{"label": "List scripts", "text": "List the GDScript files in this project and check them for parse errors."},
	]:
		var chip := _make_chip_button(str(prompt_info["label"]), COL_SURFACE_ALT)
		var ptext := str(prompt_info["text"])
		chip.pressed.connect(func() -> void:
			_input_edit.text = ptext
			_on_send_pressed()
		)
		starters.add_child(chip)

	# -- Composer Bar --
	var composer := PanelContainer.new()
	composer.add_theme_stylebox_override("panel", _style_box(COL_BAR, COL_BORDER, 0, 10, 8, 1))
	_root_vbox.add_child(composer)

	var comp_h := HBoxContainer.new()
	comp_h.add_theme_constant_override("separation", 8)
	composer.add_child(comp_h)

	_input_edit = TextEdit.new()
	_input_edit.placeholder_text = "Ask AI to build, inspect, or fix your Godot project..."
	_input_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_input_edit.custom_minimum_size = Vector2(0, 56)
	_input_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_input_edit.scroll_fit_content_height = false
	_input_edit.add_theme_stylebox_override("normal", _style_box(COL_SURFACE, COL_BORDER, 8, 10, 8, 1))
	_input_edit.add_theme_stylebox_override("focus", _style_box(COL_SURFACE, COL_ACCENT, 8, 10, 8, 1))
	_input_edit.add_theme_color_override("font_color", COL_TEXT)
	_input_edit.add_theme_color_override("font_placeholder_color", COL_MUTED)
	_input_edit.gui_input.connect(_on_input_gui_input)
	comp_h.add_child(_input_edit)

	var btn_col := VBoxContainer.new()
	btn_col.add_theme_constant_override("separation", 6)
	comp_h.add_child(btn_col)

	_send_btn = Button.new()
	_send_btn.text = "Send"
	_send_btn.custom_minimum_size = Vector2(72, 42)
	_send_btn.add_theme_stylebox_override("normal", _style_box(COL_ACCENT, COL_ACCENT, 8, 12, 8, 0))
	_send_btn.add_theme_stylebox_override("hover", _style_box(COL_ACCENT.lightened(0.1), COL_ACCENT, 8, 12, 8, 0))
	_send_btn.add_theme_stylebox_override("pressed", _style_box(COL_ACCENT.darkened(0.12), COL_ACCENT, 8, 12, 8, 0))
	_send_btn.add_theme_color_override("font_color", Color.WHITE)
	_send_btn.pressed.connect(_on_send_pressed)
	btn_col.add_child(_send_btn)

	_stop_btn = Button.new()
	_stop_btn.text = "Stop"
	_stop_btn.visible = false
	_stop_btn.custom_minimum_size = Vector2(72, 42)
	_stop_btn.add_theme_stylebox_override("normal", _style_box(COL_ERR.darkened(0.25), COL_ERR, 8, 12, 8, 1))
	_stop_btn.add_theme_color_override("font_color", Color.WHITE)
	_stop_btn.pressed.connect(_on_stop_pressed)
	btn_col.add_child(_stop_btn)

	# Soft-keyboard dynamic bottom spacer for Android.
	_kb_spacer = Control.new()
	_kb_spacer.custom_minimum_size = Vector2.ZERO
	_root_vbox.add_child(_kb_spacer)

	# -- Modal Overlay --
	_modal_backdrop = ColorRect.new()
	_modal_backdrop.color = Color(0, 0, 0, 0.62)
	_modal_backdrop.visible = false
	_modal_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal_backdrop.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed:
			_close_modal()
	)
	add_child(_modal_backdrop)

	var center_margin := MarginContainer.new()
	center_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	center_margin.add_theme_constant_override("margin_left", 16)
	center_margin.add_theme_constant_override("margin_right", 16)
	center_margin.add_theme_constant_override("margin_top", 24)
	center_margin.add_theme_constant_override("margin_bottom", 24)
	center_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_modal_backdrop.add_child(center_margin)

	_modal_host = PanelContainer.new()
	_modal_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_modal_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_modal_host.mouse_filter = Control.MOUSE_FILTER_STOP
	_modal_host.add_theme_stylebox_override("panel", _style_box(COL_BAR, COL_BORDER, 12, 14, 14, 1))
	center_margin.add_child(_modal_host)


func _on_input_gui_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var kev := event as InputEventKey
		if kev.pressed and not kev.echo and (kev.keycode == KEY_ENTER or kev.keycode == KEY_KP_ENTER):
			if kev.ctrl_pressed or (not kev.shift_pressed and not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD)):
				accept_event()
				_on_send_pressed()


func _on_scroll_changed(_val: float) -> void:
	if _scroll == null:
		return
	var vbar := _scroll.get_v_scroll_bar()
	if vbar == null:
		return
	var dist_bottom := vbar.max_value - (vbar.value + vbar.page)
	_user_scrolled_up = dist_bottom > 90.0


func _request_scroll_bottom() -> void:
	_auto_scroll_pending = true


func _refresh_header_badges() -> void:
	var model := str(_settings.get("model", "")).strip_edges()
	var short_model := model if model.length() <= 24 else model.left(21) + "..."
	var key_missing := str(_settings.get("api_key", "")).strip_edges().is_empty() and not str(_settings.get("base_url", "")).begins_with("http://127.0.0.1") and not str(_settings.get("base_url", "")).begins_with("http://localhost")
	_model_btn.text = ("Set API Key" if key_missing else (short_model if not short_model.is_empty() else "Set Model"))
	_status_dot.color = COL_WARN if key_missing else (COL_ACCENT if _running_loop else COL_OK)

	var active_tools := _get_active_mcp_tool_count()
	_tools_btn.text = "Tools (%d)" % active_tools

	var enabled_skills: Array = _settings.get("enabled_skills", [])
	_skills_btn.text = "Skills (%d)" % enabled_skills.size()
	_refresh_server_badge()


func _get_plugin_server_status() -> Dictionary:
	if _plugin != null and _plugin.has_method("get_server_status"):
		var s: Variant = _plugin.call("get_server_status")
		if typeof(s) == TYPE_DICTIONARY:
			return s as Dictionary
	return {
		"http_listening": false,
		"ws_listening": false,
		"host": str(ProjectSettings.get_setting(SETTING_BIND_HOST, "127.0.0.1")),
		"http_port": int(ProjectSettings.get_setting(SETTING_HTTP_PORT, 8765)),
		"ws_port": int(ProjectSettings.get_setting(SETTING_WS_PORT, 8766)),
		"http_error": "",
		"ws_error": "",
	}


func _refresh_server_badge() -> void:
	if _server_btn == null or not is_instance_valid(_server_btn):
		return
	var st := _get_plugin_server_status()
	var http_up := bool(st.get("http_listening", false))
	var ws_up := bool(st.get("ws_listening", false))
	if http_up and ws_up:
		_server_btn.text = "Server: ON"
		_server_btn.add_theme_color_override("font_color", COL_OK.lightened(0.2))
	elif http_up or ws_up:
		_server_btn.text = "Server: PART"
		_server_btn.add_theme_color_override("font_color", COL_WARN.lightened(0.2))
	else:
		_server_btn.text = "Server: OFF"
		_server_btn.add_theme_color_override("font_color", COL_ERR.lightened(0.2))

	if _server_http_status_lbl != null and is_instance_valid(_server_http_status_lbl):
		var host := str(st.get("host", "127.0.0.1"))
		var hp := int(st.get("http_port", 8765))
		var herr := str(st.get("http_error", ""))
		_server_http_status_lbl.text = "HTTP  http://%s:%d  —  %s%s" % [
			host,
			hp,
			"Listening" if http_up else "Stopped",
			(" (%s)" % herr) if not herr.is_empty() else "",
		]
		_server_http_status_lbl.add_theme_color_override("font_color", COL_OK.lightened(0.15) if http_up else COL_ERR.lightened(0.15))

	if _server_ws_status_lbl != null and is_instance_valid(_server_ws_status_lbl):
		var host_ws := str(st.get("host", "127.0.0.1"))
		var wp := int(st.get("ws_port", 8766))
		var werr := str(st.get("ws_error", ""))
		_server_ws_status_lbl.text = "WS    ws://%s:%d  —  %s%s" % [
			host_ws,
			wp,
			"Listening" if ws_up else "Stopped",
			(" (%s)" % werr) if not werr.is_empty() else "",
		]
		_server_ws_status_lbl.add_theme_color_override("font_color", COL_OK.lightened(0.15) if ws_up else COL_ERR.lightened(0.15))


func _set_status(text: String, color: Color = COL_MUTED) -> void:
	if _status_label != null:
		_status_label.text = text
		_status_label.add_theme_color_override("font_color", color)


func _set_busy(busy: bool) -> void:
	_running_loop = busy
	_send_btn.visible = not busy
	_stop_btn.visible = busy
	_status_dot.color = COL_ACCENT if busy else COL_OK


# --- Chat Persistence ---

func _load_initial_chat() -> void:
	var saved_id := str(_settings.get("active_chat_id", ""))
	if not saved_id.is_empty():
		var data := MCPAIStoreRef.load_chat(saved_id)
		if not data.is_empty():
			_chat_id = saved_id
			_chat_title = str(data.get("title", "Chat"))
			_display_entries = (data.get("display_entries", []) as Array).duplicate(true)
			_api_messages = (data.get("api_messages", []) as Array).duplicate(true)
			_rebuild_feed()
			return
	_start_new_chat()


func _start_new_chat() -> void:
	if _running_loop:
		_on_stop_pressed()
	_chat_id = MCPAIStoreRef.new_chat_id()
	_chat_title = "New Chat"
	_display_entries.clear()
	_api_messages.clear()
	_session_unlocked_tools.clear()
	_last_saved_tokens = 0
	_last_prompt_tokens = 0
	_total_session_tokens = 0
	_settings["active_chat_id"] = _chat_id
	MCPAIStoreRef.save_settings(_settings)
	_rebuild_feed()
	_set_status("Started a new chat.")


func _persist_chat() -> void:
	if _chat_id.is_empty():
		_chat_id = MCPAIStoreRef.new_chat_id()
	MCPAIStoreRef.save_chat(_chat_id, _chat_title, _display_entries, _api_messages)
	_settings["active_chat_id"] = _chat_id
	MCPAIStoreRef.save_settings(_settings)


# --- Sending & Agent Loop ---

func _on_send_pressed() -> void:
	if _running_loop:
		return
	var text := _input_edit.text.strip_edges()
	if text.is_empty():
		return

	var base_url := str(_settings.get("base_url", "")).strip_edges()
	var api_key := str(_settings.get("api_key", "")).strip_edges()
	var is_local := base_url.begins_with("http://127.0.0.1") or base_url.begins_with("http://localhost")
	if base_url.is_empty() or (api_key.is_empty() and not is_local):
		_set_status("Add your API key & base URL in Settings first.", COL_WARN)
		_open_settings_modal()
		return

	_input_edit.text = ""
	if _display_entries.is_empty():
		_chat_title = text.left(42) + ("..." if text.length() > 42 else "")

	var user_entry := {"kind": "user", "text": text}
	_display_entries.append(user_entry)
	_api_messages.append({"role": "user", "content": text})
	_append_user_card(text)
	_persist_chat()

	_user_scrolled_up = false
	_cancel_requested = false
	_step_count = 0
	_set_busy(true)
	_dispatch_next_llm_turn()


func _on_stop_pressed() -> void:
	_cancel_requested = true
	_compacting_chat = false
	if _waiting_tool_approval:
		_waiting_tool_approval = false
		_tool_approval_decided.emit("cancel")
	_client.cancel()
	_set_busy(false)
	_set_status("Stopped.", COL_WARN)
	_active_stream_label = null
	_active_thinking_label = null
	_active_thinking_toggle = null
	_persist_chat()


func _dispatch_next_llm_turn() -> void:
	if _cancel_requested:
		_set_busy(false)
		return

	var max_steps := maxi(1, int(_settings.get("max_steps", 25)))
	if _step_count >= max_steps:
		_set_busy(false)
		_append_notice_card("Paused after %d tool steps (adjust Max Steps in Settings to continue)." % max_steps, COL_WARN)
		_set_status("Max steps reached (%d)." % max_steps, COL_WARN)
		_persist_chat()
		return

	_step_count += 1
	var req_messages := _build_request_messages()
	var tools := _get_active_openai_tools()
	var model := str(_settings.get("model", "")).strip_edges()
	var temp := float(_settings.get("temperature", 0.3))
	var max_tokens := int(_settings.get("max_tokens", 4096))
	var use_stream := bool(_settings.get("stream", true))

	_active_assistant_entry = {"kind": "assistant", "text": "", "reasoning": ""}
	_display_entries.append(_active_assistant_entry)
	_append_assistant_card(_active_assistant_entry, true)
	var est_tok := _estimate_messages_tokens(req_messages)
	var saved_hint := (", saved ~%d" % _last_saved_tokens) if _last_saved_tokens > 0 else ""
	_set_status("Step %d/%d — %s (%d tools, ~%d tok%s)..." % [_step_count, max_steps, model, tools.size(), est_tok, saved_hint], COL_ACCENT)

	_testing_connection = false
	_client.send_chat(
		str(_settings.get("base_url", "")),
		str(_settings.get("api_key", "")),
		model,
		req_messages,
		tools,
		temp,
		max_tokens,
		use_stream,
	)


func _build_request_messages() -> Array:
	var sys_prompt := _build_system_prompt()
	var out: Array = [{"role": "system", "content": sys_prompt}]
	# Trim oldest history while never slicing in the middle of a tool_calls/tool pair.
	var start_idx := maxi(0, _api_messages.size() - MAX_API_HISTORY_MESSAGES)
	while start_idx < _api_messages.size():
		var m: Dictionary = _api_messages[start_idx]
		if str(m.get("role", "")) == "tool":
			start_idx += 1
		else:
			break
	var slice: Array = []
	for i in range(start_idx, _api_messages.size()):
		slice.append(_api_messages[i])

	_last_saved_tokens = 0
	if bool(_settings.get("smart_token_saver", true)):
		var compacted := _compact_messages_for_request(slice)
		for cm in compacted["messages"]:
			out.append(cm)
		_last_saved_tokens = int(int(compacted["saved_chars"]) / 4)
	else:
		for sm in slice:
			out.append(sm)
	return out


func _compact_messages_for_request(messages: Array) -> Dictionary:
	# Build map of tool_call_id -> {name, target_key} from assistant tool_calls.
	var call_meta: Dictionary = {}
	var tool_indices: Array[int] = []
	var latest_target_idx: Dictionary = {}

	for i in range(messages.size()):
		var msg_var: Variant = messages[i]
		if typeof(msg_var) != TYPE_DICTIONARY:
			continue
		var msg: Dictionary = msg_var
		var role := str(msg.get("role", ""))
		if role == "assistant":
			var tcs: Variant = msg.get("tool_calls", [])
			if typeof(tcs) == TYPE_ARRAY:
				for raw_tc in (tcs as Array):
					if typeof(raw_tc) != TYPE_DICTIONARY:
						continue
					var tc: Dictionary = raw_tc
					var tc_id := str(tc.get("id", ""))
					var fn_d: Dictionary = tc.get("function", {})
					var tname := str(fn_d.get("name", ""))
					var args_d: Dictionary = {}
					var p: Variant = JSON.parse_string(str(fn_d.get("arguments", "{}")))
					if typeof(p) == TYPE_DICTIONARY:
						args_d = p as Dictionary
					var target_key := _extract_tool_target_key(tname, args_d)
					call_meta[tc_id] = {"name": tname, "target": target_key, "is_read": _is_read_tool(tname)}
					if not target_key.is_empty() and _is_read_or_write_tool(tname):
						latest_target_idx[target_key] = i
		elif role == "tool":
			tool_indices.append(i)

	var keep_recent := maxi(2, int(_settings.get("keep_recent_tool_results", 4)))
	var recent_cutoff_pos := maxi(0, tool_indices.size() - keep_recent)
	var recent_set: Dictionary = {}
	for k in range(recent_cutoff_pos, tool_indices.size()):
		recent_set[tool_indices[k]] = true

	var saved_chars := 0
	var out: Array = []
	for i in range(messages.size()):
		var msg: Dictionary = messages[i]
		if str(msg.get("role", "")) != "tool":
			out.append(msg)
			continue

		var raw_content := str(msg.get("content", ""))
		var tc_id := str(msg.get("tool_call_id", ""))
		var meta: Dictionary = call_meta.get(tc_id, {"name": "tool", "target": "", "is_read": false})
		var tname := str(meta.get("name", "tool"))
		var target := str(meta.get("target", ""))
		var is_read := bool(meta.get("is_read", false))

		# 1. Deduplicate stale reads when the same file/scene was read or modified again later.
		if is_read and not target.is_empty() and int(latest_target_idx.get(target, -1)) > i and raw_content.length() > 180:
			var dedup_note := "[Superseded: newer read/edit of %s exists later in this chat — older copy omitted to save tokens & prevent stale data.]" % target
			saved_chars += maxi(0, raw_content.length() - dedup_note.length())
			out.append({"role": "tool", "tool_call_id": tc_id, "content": dedup_note})
			continue

		# 2. Keep the most recent N tool outputs 100% verbatim.
		if recent_set.has(i) or raw_content.length() <= 450:
			out.append(msg)
			continue

		# 3. Compact older bulky tool outputs while preserving ok/error/key facts.
		var summary := _summarize_old_tool_result(tname, raw_content)
		if summary.length() < raw_content.length():
			saved_chars += raw_content.length() - summary.length()
			out.append({"role": "tool", "tool_call_id": tc_id, "content": summary})
		else:
			out.append(msg)

	return {"messages": out, "saved_chars": saved_chars}


static func _is_read_tool(tname: String) -> bool:
	return tname in ["read_file", "read_script", "get_scene_tree", "get_script_for_node", "read_resource", "read_shader"]


static func _is_read_or_write_tool(tname: String) -> bool:
	return _is_read_tool(tname) or tname in ["write_file", "edit_file", "write_script", "patch_script", "save_scene", "add_node", "remove_node", "delete_node", "set_node_property"]


static func _extract_tool_target_key(tname: String, args: Dictionary) -> String:
	if tname in ["get_scene_tree", "save_scene", "add_node", "remove_node", "delete_node", "set_node_property"]:
		return "scene://active"
	for k in ["script_path", "path", "resource_path", "shader_path"]:
		var v := str(args.get(k, "")).strip_edges()
		if not v.is_empty():
			return v
	return ""


static func _summarize_old_tool_result(tname: String, raw_content: String) -> String:
	var parsed: Variant = JSON.parse_string(raw_content)
	if typeof(parsed) != TYPE_DICTIONARY:
		return "[Older %s output compacted (%d chars): %s... Re-call if needed.]" % [tname, raw_content.length(), raw_content.left(120)]
	var d: Dictionary = parsed
	var ok_val := bool(d.get("ok", not d.has("error")))
	# Always preserve error messages so the AI never repeats a mistake.
	if not ok_val:
		var err_txt := str(d.get("error", "failed")).left(320)
		return JSON.stringify({"ok": false, "tool": tname, "error": err_txt})
	var facts: Array[String] = ["ok:true"]
	for fk in ["path", "script_path", "scene_path", "count", "replacements", "valid", "match_mode", "files_searched"]:
		if d.has(fk):
			facts.append("%s:%s" % [fk, str(d[fk])])
	return "[Older %s result compacted (%s, %d chars). Re-call if full body is needed.]" % [tname, ", ".join(facts), raw_content.length()]


static func _estimate_messages_tokens(messages: Array) -> int:
	var chars := 0
	for m in messages:
		chars += JSON.stringify(m).length()
	return maxi(1, int(chars / 4))


func _build_system_prompt() -> String:
	var parts: Array[String] = []

	# Static prefix FIRST so OpenAI/DeepSeek/Gemini/OpenRouter prompt caching hits reliably (50-90% cheaper input tokens).
	parts.append(
		"You are an embedded Godot 4.8 Android coding assistant running directly inside the editor with in-process MCP tool access.\n" +
		"Keep responses concise and easy to read on a mobile screen. Call tools directly when inspecting or modifying the project."
	)

	var enabled_ids: Array = _settings.get("enabled_skills", [])
	if not enabled_ids.is_empty():
		var all_skills := MCPAIStoreRef.list_skills()
		for sk in all_skills:
			if enabled_ids.has(str(sk["id"])):
				var content := str(sk.get("content", "")).strip_edges()
				if not content.is_empty():
					parts.append("## Skill: %s\n%s" % [str(sk["title"]), content])

	# Compact index of locked tools so AI can request them on demand with user approval.
	if bool(_settings.get("allow_tool_requests", true)) and _dispatcher != null and _dispatcher.get_registry() != null:
		var registry := _dispatcher.get_registry()
		var enabled_cats: Array = _settings.get("enabled_categories", [])
		var extra := _get_combined_extra_tools()
		var locked_by_cat := registry.list_locked_tool_index(enabled_cats, extra)
		if not locked_by_cat.is_empty():
			var cat_keys: Array = locked_by_cat.keys()
			cat_keys.sort()
			var lines: Array[String] = [
				"## Extra Tools (Locked — Ask User Approval)",
				"Only your active preset tools are loaded to save tokens on mobile. If you need any tool or category below, call `request_tools` with `tools` (array of tool names and/or category names) and a brief `reason`. Once the user taps Approve, those tools become available immediately on your next step:",
			]
			for ck in cat_keys:
				var names_arr: Array = locked_by_cat[ck]
				lines.append("- %s: %s" % [str(ck), ", ".join(names_arr)])
			parts.append("\n".join(lines))

	# Dynamic state LAST so it never invalidates prompt caching for the static prefix above.
	var proj_name := str(ProjectSettings.get_setting("application/config/name", "Godot Project"))
	var renderer := str(ProjectSettings.get_setting("rendering/renderer/rendering_method.mobile", ProjectSettings.get_setting("rendering/renderer/rendering_method", "unknown")))
	var scene_info := "none open"
	if _ei != null:
		var root := _ei.get_edited_scene_root()
		if root != null:
			scene_info = "%s (root: %s / %s)" % [
				root.scene_file_path if not root.scene_file_path.is_empty() else "unsaved scene",
				root.name,
				root.get_class(),
			]
	parts.append("Context: Project=%s | Renderer=%s | Engine=%s | Active scene=%s" % [
		proj_name,
		renderer,
		Engine.get_version_info().get("string", "4.8"),
		scene_info,
	])

	return "\n\n".join(parts)


func _get_combined_extra_tools() -> Array[String]:
	var out: Array[String] = []
	var seen: Dictionary = {}
	for src in [_settings.get("saved_extra_tools", []), _session_unlocked_tools]:
		if typeof(src) != TYPE_ARRAY:
			continue
		for item in (src as Array):
			var n := str(item).strip_edges()
			if not n.is_empty() and not seen.has(n):
				seen[n] = true
				out.append(n)
	return out


func _get_active_mcp_tool_count() -> int:
	var all_tools := _get_active_openai_tools()
	var count := 0
	for t in all_tools:
		var fn_d: Dictionary = (t as Dictionary).get("function", {})
		if str(fn_d.get("name", "")) != REQUEST_TOOLS_NAME:
			count += 1
	return count


func _get_active_openai_tools() -> Array:
	if _dispatcher == null:
		return []
	var registry: MCPToolRegistryRef = _dispatcher.get_registry()
	if registry == null:
		return []
	var enabled_cats: Array = _settings.get("enabled_categories", [])
	# Filter via MCPToolRegistry directly because MCP get_definition() omits "category".
	var defs: Array = registry.list_tool_definitions_for_categories(enabled_cats)
	var extra_names := _get_combined_extra_tools()
	var seen_names: Dictionary = {}
	var out: Array = []
	for d_var in defs:
		if typeof(d_var) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = d_var
		var nm := str(d.get("name", ""))
		if nm.is_empty() or seen_names.has(nm):
			continue
		seen_names[nm] = true
		var schema: Dictionary = d.get("inputSchema", {"type": "object", "properties": {}})
		out.append({
			"type": "function",
			"function": {
				"name": nm,
				"description": str(d.get("description", "")),
				"parameters": schema,
			},
		})
	if not extra_names.is_empty():
		var extra_defs := registry.get_tool_definitions_by_names(extra_names)
		for d_var in extra_defs:
			if typeof(d_var) != TYPE_DICTIONARY:
				continue
			var d: Dictionary = d_var
			var nm := str(d.get("name", ""))
			if nm.is_empty() or seen_names.has(nm):
				continue
			seen_names[nm] = true
			var schema: Dictionary = d.get("inputSchema", {"type": "object", "properties": {}})
			out.append({
				"type": "function",
				"function": {
					"name": nm,
					"description": str(d.get("description", "")),
					"parameters": schema,
				},
			})

	# Inject lightweight request_tools meta-tool when extra locked tools exist.
	if bool(_settings.get("allow_tool_requests", true)):
		var locked := registry.list_locked_tool_index(enabled_cats, extra_names)
		if not locked.is_empty():
			out.append({
				"type": "function",
				"function": {
					"name": REQUEST_TOOLS_NAME,
					"description": "Ask the user to approve unlocking extra MCP tools or categories that are not currently enabled.",
					"parameters": {
						"type": "object",
						"properties": {
							"tools": {
								"type": "array",
								"items": {"type": "string"},
								"description": "Tool names or category names to unlock (e.g. ['create_animation', 'audio']).",
							},
							"reason": {
								"type": "string",
								"description": "Short explanation of why you need these tools.",
							},
						},
						"required": ["tools", "reason"],
						"additionalProperties": false,
					},
				},
			})
	return out


func _on_stream_status(text: String) -> void:
	if _testing_connection:
		_set_settings_status(text, COL_MUTED)
		return
	_set_status(text, COL_ACCENT)


func _on_stream_delta(content_chunk: String, reasoning_chunk: String) -> void:
	if _testing_connection:
		return
	if not reasoning_chunk.is_empty():
		_active_assistant_entry["reasoning"] = str(_active_assistant_entry.get("reasoning", "")) + reasoning_chunk
		if _active_thinking_label != null:
			_active_thinking_label.text = str(_active_assistant_entry["reasoning"])
		if _active_thinking_toggle != null:
			_active_thinking_toggle.visible = true
			_active_thinking_toggle.text = "Thinking (%d chars) — tap to toggle" % str(_active_assistant_entry["reasoning"]).length()
	if not content_chunk.is_empty():
		_active_assistant_entry["text"] = str(_active_assistant_entry.get("text", "")) + content_chunk
		if _active_stream_label != null:
			_active_stream_label.text = str(_active_assistant_entry["text"])
			_active_stream_label.visible = true
	_request_scroll_bottom()


func _on_chat_completed(message: Dictionary, usage: Dictionary) -> void:
	if _testing_connection:
		_testing_connection = false
		_set_settings_status("Connection OK! Model responded.", COL_OK)
		return

	if _compacting_chat:
		_compacting_chat = false
		var summary_txt := str(message.get("content", "")).strip_edges()
		if summary_txt.is_empty():
			_set_busy(false)
			_set_status("Compact failed: model returned empty summary.", COL_WARN)
			return
		var before_tok := _estimate_messages_tokens(_api_messages)
		var tail: Array = []
		var tail_start := maxi(0, _api_messages.size() - 4)
		while tail_start < _api_messages.size() and str((_api_messages[tail_start] as Dictionary).get("role", "")) == "tool":
			tail_start += 1
		for i in range(tail_start, _api_messages.size()):
			tail.append(_api_messages[i])
		var compacted_history: Array = [
			{"role": "user", "content": "[Compacted conversation summary — keep building accurately from this exact state]\n" + summary_txt},
			{"role": "assistant", "content": "Understood. I have the compacted technical summary and will continue accurately from here."},
		]
		for t_msg in tail:
			compacted_history.append(t_msg)
		_api_messages = compacted_history
		var after_tok := _estimate_messages_tokens(_api_messages)
		_persist_chat()
		_append_notice_card("Chat context compacted: ~%d → ~%d tokens (UI history preserved above)." % [before_tok, after_tok], COL_OK)
		_set_busy(false)
		_set_status("Compacted (~%d → ~%d tok)." % [before_tok, after_tok], COL_OK)
		_request_scroll_bottom()
		return

	var content := str(message.get("content", ""))
	var reasoning := str(message.get("reasoning", ""))
	var tool_calls: Array = message.get("tool_calls", [])

	_active_assistant_entry["text"] = content
	_active_assistant_entry["reasoning"] = reasoning
	if _active_stream_label != null:
		_active_stream_label.text = content
		_active_stream_label.visible = not content.is_empty()
	if _active_thinking_label != null and not reasoning.is_empty():
		_active_thinking_label.text = reasoning
	if _active_thinking_toggle != null:
		_active_thinking_toggle.visible = not reasoning.is_empty()
		if not reasoning.is_empty():
			_active_thinking_toggle.text = "Thinking (%d chars) — tap to toggle" % reasoning.length()

	# If the assistant returned neither text nor tool calls, drop the empty placeholder card.
	if content.is_empty() and reasoning.is_empty() and tool_calls.is_empty():
		_display_entries.erase(_active_assistant_entry)
		_rebuild_feed()
	elif content.is_empty() and reasoning.is_empty() and not tool_calls.is_empty():
		_display_entries.erase(_active_assistant_entry)
		if _messages_vbox.get_child_count() > 0:
			var last := _messages_vbox.get_child(_messages_vbox.get_child_count() - 1)
			last.queue_free()

	_active_stream_label = null
	_active_thinking_label = null
	_active_thinking_toggle = null

	var api_assistant: Dictionary = {
		"role": "assistant",
		"content": content,
	}
	if not tool_calls.is_empty():
		api_assistant["tool_calls"] = tool_calls
	_api_messages.append(api_assistant)
	_persist_chat()

	if not usage.is_empty():
		_last_prompt_tokens = int(usage.get("prompt_tokens", 0))
		_total_session_tokens += int(usage.get("total_tokens", 0))

	if tool_calls.is_empty():
		_set_busy(false)
		var parts: Array[String] = []
		if not usage.is_empty():
			parts.append("%d tok" % int(usage.get("total_tokens", 0)))
		if _last_saved_tokens > 0:
			parts.append("saved ~%d" % _last_saved_tokens)
		if _total_session_tokens > 0:
			parts.append("chat %d" % _total_session_tokens)
		var tok_info := (" (%s)" % ", ".join(parts)) if not parts.is_empty() else ""
		_set_status("Done%s." % tok_info, COL_OK)
		_request_scroll_bottom()
		return

	_execute_tool_calls_async(tool_calls)


func _on_compact_chat_pressed() -> void:
	if _running_loop:
		_set_status("Wait for the current turn to finish before compacting.", COL_WARN)
		return
	if _api_messages.size() < 6:
		_set_status("Chat is already short — nothing to compact yet.", COL_MUTED)
		return
	var base_url := str(_settings.get("base_url", "")).strip_edges()
	var api_key := str(_settings.get("api_key", "")).strip_edges()
	var is_local := base_url.begins_with("http://127.0.0.1") or base_url.begins_with("http://localhost")
	if base_url.is_empty() or (api_key.is_empty() and not is_local):
		_open_settings_modal()
		return

	var transcript_lines: Array[String] = []
	for msg_var in _build_request_messages().slice(1):
		if typeof(msg_var) != TYPE_DICTIONARY:
			continue
		var m: Dictionary = msg_var
		var role := str(m.get("role", "user")).to_upper()
		var body_txt := str(m.get("content", "")).strip_edges()
		if not body_txt.is_empty():
			transcript_lines.append("%s: %s" % [role, body_txt.left(1200)])
		var tcs: Variant = m.get("tool_calls", [])
		if typeof(tcs) == TYPE_ARRAY and not (tcs as Array).is_empty():
			var call_names: Array[String] = []
			for raw_tc in (tcs as Array):
				if typeof(raw_tc) == TYPE_DICTIONARY:
					var fn_d: Dictionary = (raw_tc as Dictionary).get("function", {})
					call_names.append(str(fn_d.get("name", "tool")))
			transcript_lines.append("TOOL_CALLS: %s" % ", ".join(call_names))

	var compact_prompt: Array = [
		{
			"role": "system",
			"content": "Create a concise, lossless technical handoff summary of this Godot 4.8 Android coding chat so work can continue with zero lost accuracy. Include ONLY factual bullet points: (1) Project/scene state, (2) Files created/edited & exact changes, (3) Errors/bugs still open with exact paths/lines, (4) User constraints/preferences, (5) Next step. No fluff.",
		},
		{
			"role": "user",
			"content": "Summarize accurately now:\n\n" + "\n\n".join(transcript_lines),
		},
	]

	_cancel_requested = false
	_compacting_chat = true
	_testing_connection = false
	_set_busy(true)
	_set_status("Compacting chat context to save tokens...", COL_ACCENT)
	_client.send_chat(
		base_url,
		api_key,
		str(_settings.get("model", "")).strip_edges(),
		compact_prompt,
		[],
		0.1,
		1024,
		false,
	)


func _execute_tool_calls_async(tool_calls: Array) -> void:
	for raw_tc in tool_calls:
		if _cancel_requested:
			_set_busy(false)
			return
		var tc: Dictionary = raw_tc
		var tc_id := str(tc.get("id", "call_%d" % Time.get_ticks_msec()))
		var fn_d: Dictionary = tc.get("function", {})
		var tool_name := str(fn_d.get("name", ""))
		var args_raw := str(fn_d.get("arguments", "{}")).strip_edges()
		var parsed_args: Dictionary = {}
		var arg_error := ""
		if not args_raw.is_empty() and args_raw != "null":
			var p: Variant = JSON.parse_string(args_raw)
			if typeof(p) == TYPE_DICTIONARY:
				parsed_args = p
			else:
				arg_error = "Invalid JSON tool arguments: %s" % args_raw.left(200)

		var tool_entry := {
			"kind": "tool",
			"name": tool_name,
			"args": args_raw if not args_raw.is_empty() else "{}",
			"status": "running",
			"result": "",
		}
		_display_entries.append(tool_entry)
		var card_refs := _append_tool_card(tool_entry)
		_set_status("Running %s..." % tool_name, COL_WARN)
		_request_scroll_bottom()

		# Yield one frame so Godot repaints the "Running..." card before executing!
		await get_tree().process_frame
		if _cancel_requested:
			tool_entry["status"] = "error"
			tool_entry["result"] = "Cancelled by user."
			_update_tool_card(card_refs, tool_entry)
			_api_messages.append({"role": "tool", "tool_call_id": tc_id, "content": JSON.stringify({"ok": false, "error": "cancelled"})})
			_persist_chat()
			_set_busy(false)
			return

		var res_dict: Dictionary
		if not arg_error.is_empty():
			res_dict = {"ok": false, "error": arg_error}
		elif tool_name == REQUEST_TOOLS_NAME:
			res_dict = await _handle_tool_unlock_request_async(parsed_args, card_refs, tool_entry)
			var ok_req := bool(res_dict.get("ok", false))
			var req_str := JSON.stringify(res_dict)
			if tool_entry["status"] == "running":
				tool_entry["status"] = "ok" if ok_req else "error"
			tool_entry["result"] = req_str
			_update_tool_card(card_refs, tool_entry)
			_api_messages.append({
				"role": "tool",
				"tool_call_id": tc_id,
				"content": req_str,
			})
			_persist_chat()
			_request_scroll_bottom()
			continue
		else:
			res_dict = _dispatcher.call_tool_direct(tool_name, parsed_args)
			var wait_start := Time.get_ticks_msec()
			while (
				not _cancel_requested
				and bool(res_dict.get("ok", false))
				and res_dict.has("ready")
				and not bool(res_dict.get("ready", true))
				and str(res_dict.get("reason", "")).ends_with("_pending")
				and (Time.get_ticks_msec() - wait_start) < 1500
			):
				await get_tree().process_frame
				res_dict = _dispatcher.call_tool_direct(tool_name, parsed_args)

		var ok: bool = bool(res_dict["ok"]) if res_dict.has("ok") else not res_dict.has("error")
		var res_str := JSON.stringify(res_dict)
		if res_str.length() > MAX_TOOL_OUTPUT_CHARS:
			res_str = res_str.left(MAX_TOOL_OUTPUT_CHARS) + "\n...[truncated %d chars]" % (res_str.length() - MAX_TOOL_OUTPUT_CHARS)

		tool_entry["status"] = "ok" if ok else "error"
		tool_entry["result"] = res_str
		_update_tool_card(card_refs, tool_entry)
		_api_messages.append({
			"role": "tool",
			"tool_call_id": tc_id,
			"content": res_str,
		})
		_persist_chat()
		_request_scroll_bottom()

	if not _cancel_requested:
		await get_tree().process_frame
		_dispatch_next_llm_turn()


func _handle_tool_unlock_request_async(args: Dictionary, _card_refs: Dictionary, tool_entry: Dictionary) -> Dictionary:
	if not bool(_settings.get("allow_tool_requests", true)):
		return {"ok": false, "approved": false, "error": "On-demand tool requests are disabled in Tools settings."}
	if _dispatcher == null or _dispatcher.get_registry() == null:
		return {"ok": false, "approved": false, "error": "Tool registry unavailable."}

	var raw_tools: Variant = args.get("tools", [])
	var req_list: Array = []
	if typeof(raw_tools) == TYPE_ARRAY:
		req_list = raw_tools as Array
	elif typeof(raw_tools) == TYPE_STRING and not str(raw_tools).strip_edges().is_empty():
		req_list = [str(raw_tools).strip_edges()]

	var resolved := _dispatcher.get_registry().resolve_tool_or_category_names(req_list)
	if resolved.is_empty():
		return {"ok": false, "approved": false, "error": "No valid tool or category names matched your request."}

	var reason := str(args.get("reason", "Needed to complete your request.")).strip_edges()
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := _style_box(Color(0.11, 0.145, 0.19), COL_WARN, 10, 12, 10, 1)
	sb.border_width_left = 3
	sb.border_color = COL_WARN
	card.add_theme_stylebox_override("panel", sb)
	_messages_vbox.add_child(card)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	card.add_child(v)

	var title := Label.new()
	title.text = "Approve Extra Tools (%d)" % resolved.size()
	title.add_theme_font_size_override("font_size", 13)
	title.add_theme_color_override("font_color", COL_WARN.lightened(0.2))
	v.add_child(title)

	var list_lbl := Label.new()
	list_lbl.text = "Tools: " + ", ".join(resolved)
	list_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	list_lbl.add_theme_font_size_override("font_size", 12)
	list_lbl.add_theme_color_override("font_color", COL_TEXT)
	v.add_child(list_lbl)

	var reason_lbl := Label.new()
	reason_lbl.text = "Reason: " + reason
	reason_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	reason_lbl.add_theme_font_size_override("font_size", 11)
	reason_lbl.add_theme_color_override("font_color", COL_MUTED)
	v.add_child(reason_lbl)

	var btn_row := HFlowContainer.new()
	btn_row.add_theme_constant_override("h_separation", 8)
	btn_row.add_theme_constant_override("v_separation", 6)
	v.add_child(btn_row)

	var approve_btn := Button.new()
	approve_btn.text = "Approve"
	approve_btn.custom_minimum_size = Vector2(96, 38)
	approve_btn.add_theme_stylebox_override("normal", _style_box(COL_OK.darkened(0.35), COL_OK, 8, 12, 6, 1))
	approve_btn.add_theme_color_override("font_color", Color.WHITE)
	approve_btn.pressed.connect(func() -> void:
		if _waiting_tool_approval:
			_waiting_tool_approval = false
			_tool_approval_decided.emit("approve")
	)
	btn_row.add_child(approve_btn)

	var save_btn := Button.new()
	save_btn.text = "Approve & Save"
	save_btn.custom_minimum_size = Vector2(126, 38)
	save_btn.add_theme_stylebox_override("normal", _style_box(COL_ACCENT.darkened(0.15), COL_ACCENT, 8, 12, 6, 1))
	save_btn.add_theme_color_override("font_color", Color.WHITE)
	save_btn.pressed.connect(func() -> void:
		if _waiting_tool_approval:
			_waiting_tool_approval = false
			_tool_approval_decided.emit("approve_save")
	)
	btn_row.add_child(save_btn)

	var deny_btn := Button.new()
	deny_btn.text = "Deny"
	deny_btn.custom_minimum_size = Vector2(82, 38)
	deny_btn.add_theme_stylebox_override("normal", _style_box(COL_ERR.darkened(0.35), COL_ERR, 8, 12, 6, 1))
	deny_btn.add_theme_color_override("font_color", Color.WHITE)
	deny_btn.pressed.connect(func() -> void:
		if _waiting_tool_approval:
			_waiting_tool_approval = false
			_tool_approval_decided.emit("deny")
	)
	btn_row.add_child(deny_btn)

	_waiting_tool_approval = true
	_set_status("Waiting for your approval to unlock %d tool(s)..." % resolved.size(), COL_WARN)
	_request_scroll_bottom()

	var decision: String = await _tool_approval_decided
	btn_row.queue_free()

	if decision == "approve" or decision == "approve_save":
		for tname in resolved:
			if not _session_unlocked_tools.has(tname):
				_session_unlocked_tools.append(tname)
		if decision == "approve_save":
			var saved: Array = (_settings.get("saved_extra_tools", []) as Array).duplicate()
			for tname in resolved:
				if not saved.has(tname):
					saved.append(tname)
			_settings["saved_extra_tools"] = saved
			MCPAIStoreRef.save_settings(_settings)
		_refresh_header_badges()
		title.text = "Approved (%d tool(s) unlocked%s)" % [resolved.size(), " & saved" if decision == "approve_save" else " for this chat"]
		title.add_theme_color_override("font_color", COL_OK.lightened(0.2))
		var ok_sb := _style_box(Color(0.09, 0.14, 0.11), COL_OK, 10, 12, 10, 1)
		ok_sb.border_width_left = 3
		ok_sb.border_color = COL_OK
		card.add_theme_stylebox_override("panel", ok_sb)
		tool_entry["status"] = "ok"
		return {
			"ok": true,
			"approved": true,
			"saved": decision == "approve_save",
			"unlocked_tools": resolved,
			"note": "Approved! These tools are now active and you can call them on your next step.",
		}

	title.text = "Denied (%s)" % ("cancelled" if decision == "cancel" else "user declined")
	title.add_theme_color_override("font_color", COL_ERR.lightened(0.2))
	var err_sb := _style_box(Color(0.15, 0.10, 0.11), COL_ERR, 10, 12, 10, 1)
	err_sb.border_width_left = 3
	err_sb.border_color = COL_ERR
	card.add_theme_stylebox_override("panel", err_sb)
	tool_entry["status"] = "error"
	return {
		"ok": false,
		"approved": false,
		"error": "User denied unlocking those tools. Continue using only the currently enabled tools.",
	}


func _on_request_failed(error_message: String, status_code: int) -> void:
	if _testing_connection:
		_testing_connection = false
		_set_settings_status("Failed: %s" % error_message, COL_ERR)
		return
	if _active_stream_label != null and str(_active_assistant_entry.get("text", "")).is_empty():
		_display_entries.erase(_active_assistant_entry)
		_rebuild_feed()
	_active_stream_label = null
	_active_thinking_label = null
	_active_thinking_toggle = null
	_set_busy(false)
	var prefix := "HTTP %d — " % status_code if status_code > 0 and not error_message.begins_with("HTTP ") else ""
	_append_notice_card(prefix + error_message, COL_ERR)
	_set_status("Error: %s" % error_message.left(120), COL_ERR)
	_persist_chat()


# --- Message Feed Rendering ---

func _rebuild_feed() -> void:
	for child in _messages_vbox.get_children():
		if child != _empty_state:
			child.queue_free()
	_empty_state.visible = _display_entries.is_empty()
	for entry_var in _display_entries:
		if typeof(entry_var) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = entry_var
		match str(entry.get("kind", "")):
			"user":
				_append_user_card(str(entry.get("text", "")))
			"assistant":
				_append_assistant_card(entry, false)
			"tool":
				_append_tool_card(entry)
			"notice":
				_append_notice_card(str(entry.get("text", "")), Color.from_string(str(entry.get("color", "#d29922")), COL_WARN), false)
	_request_scroll_bottom()


func _append_user_card(text: String) -> void:
	_empty_state.visible = false
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_messages_vbox.add_child(row)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.size_flags_stretch_ratio = 0.16
	row.add_child(spacer)

	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_stretch_ratio = 0.84
	card.add_theme_stylebox_override("panel", _style_box(COL_USER_BG, COL_USER_BORDER, 10, 12, 9, 1))
	row.add_child(card)

	var lbl := Label.new()
	lbl.text = text
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", COL_TEXT)
	card.add_child(lbl)


func _append_assistant_card(entry: Dictionary, is_live: bool) -> void:
	_empty_state.visible = false
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", _style_box(COL_SURFACE, COL_BORDER, 10, 12, 10, 1))
	_messages_vbox.add_child(card)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	card.add_child(v)

	var top_h := HBoxContainer.new()
	v.add_child(top_h)

	var role_lbl := Label.new()
	role_lbl.text = "AI"
	role_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	role_lbl.add_theme_font_size_override("font_size", 11)
	role_lbl.add_theme_color_override("font_color", COL_ACCENT)
	top_h.add_child(role_lbl)

	var copy_btn := Button.new()
	copy_btn.text = "Copy"
	copy_btn.flat = true
	copy_btn.add_theme_font_size_override("font_size", 11)
	copy_btn.add_theme_color_override("font_color", COL_MUTED)
	copy_btn.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(str(entry.get("text", "")))
		_set_status("Copied message to clipboard.", COL_OK)
	)
	top_h.add_child(copy_btn)

	# Collapsible thinking/reasoning block (for GLM / DeepSeek / Qwen3 models)
	var reasoning := str(entry.get("reasoning", ""))
	var think_btn := Button.new()
	think_btn.text = "Thinking (%d chars) — tap to toggle" % reasoning.length()
	think_btn.visible = not reasoning.is_empty()
	think_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	think_btn.add_theme_font_size_override("font_size", 11)
	think_btn.add_theme_color_override("font_color", COL_MUTED)
	think_btn.add_theme_stylebox_override("normal", _style_box(COL_SURFACE_ALT, COL_BORDER, 6, 8, 4, 1))
	v.add_child(think_btn)

	var think_lbl := Label.new()
	think_lbl.text = reasoning
	think_lbl.visible = false
	think_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	think_lbl.add_theme_font_size_override("font_size", 11)
	think_lbl.add_theme_color_override("font_color", COL_MUTED)
	v.add_child(think_lbl)

	think_btn.pressed.connect(func() -> void:
		think_lbl.visible = not think_lbl.visible
	)

	var body_lbl := Label.new()
	body_lbl.text = str(entry.get("text", ""))
	body_lbl.visible = not body_lbl.text.is_empty() or is_live
	body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body_lbl.add_theme_font_size_override("font_size", 13)
	body_lbl.add_theme_color_override("font_color", COL_TEXT)
	v.add_child(body_lbl)

	if is_live:
		_active_stream_label = body_lbl
		_active_thinking_label = think_lbl
		_active_thinking_toggle = think_btn


func _append_tool_card(entry: Dictionary) -> Dictionary:
	_empty_state.visible = false
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_messages_vbox.add_child(card)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	card.add_child(v)

	var toggle_btn := Button.new()
	toggle_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	toggle_btn.flat = true
	toggle_btn.add_theme_font_size_override("font_size", 12)
	v.add_child(toggle_btn)

	var detail_lbl := Label.new()
	detail_lbl.visible = false
	detail_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_lbl.add_theme_font_size_override("font_size", 11)
	detail_lbl.add_theme_color_override("font_color", COL_MUTED)
	v.add_child(detail_lbl)

	toggle_btn.pressed.connect(func() -> void:
		detail_lbl.visible = not detail_lbl.visible
	)

	var refs := {"card": card, "btn": toggle_btn, "detail": detail_lbl}
	_update_tool_card(refs, entry)
	return refs


func _update_tool_card(refs: Dictionary, entry: Dictionary) -> void:
	var card: PanelContainer = refs["card"]
	var btn: Button = refs["btn"]
	var detail: Label = refs["detail"]
	var status := str(entry.get("status", "running"))
	var tname := str(entry.get("name", "tool"))
	var accent := COL_WARN if status == "running" else (COL_OK if status == "ok" else COL_ERR)
	var tag := "RUN" if status == "running" else ("OK" if status == "ok" else "ERR")
	var sb := _style_box(Color(0.094, 0.122, 0.153), accent, 8, 10, 7, 1)
	sb.border_width_left = 3
	sb.border_color = accent
	card.add_theme_stylebox_override("panel", sb)
	var display_name := tname.replace("\r", " ").replace("\n", " ").strip_edges()
	if display_name.length() > 48:
		display_name = display_name.left(45) + "..."
	btn.text = "[%s]  %s" % [tag, display_name]
	btn.add_theme_color_override("font_color", accent.lightened(0.2))
	var res_txt := str(entry.get("result", ""))
	detail.text = "Args:\n%s%s" % [
		str(entry.get("args", "{}")),
		("\n\nResult:\n" + res_txt) if not res_txt.is_empty() else "",
	]


func _append_notice_card(text: String, color: Color, persist: bool = true) -> void:
	_empty_state.visible = false
	if persist:
		_display_entries.append({"kind": "notice", "text": text, "color": "#" + color.to_html(false)})
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _style_box(Color(0.11, 0.12, 0.14), color, 8, 10, 8, 1))
	_messages_vbox.add_child(card)
	var lbl := Label.new()
	lbl.text = text
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", color.lightened(0.2))
	card.add_child(lbl)


# --- Modals ---

func _open_modal(title_text: String) -> VBoxContainer:
	for ch in _modal_host.get_children():
		ch.queue_free()
	var outer := VBoxContainer.new()
	outer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	outer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_theme_constant_override("separation", 10)
	_modal_host.add_child(outer)

	var head := HBoxContainer.new()
	outer.add_child(head)
	var t := Label.new()
	t.text = title_text
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.add_theme_font_size_override("font_size", 16)
	t.add_theme_color_override("font_color", COL_TEXT)
	head.add_child(t)

	var close_btn := _make_chip_button("Close", COL_SURFACE_ALT)
	close_btn.pressed.connect(_close_modal)
	head.add_child(close_btn)

	var sc := ScrollContainer.new()
	sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(sc)

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 8)
	sc.add_child(body)

	_modal_backdrop.visible = true
	return body


func _close_modal() -> void:
	_modal_backdrop.visible = false
	_testing_connection = false
	_settings_status_label = null
	_settings_models_opt = null
	_server_http_status_lbl = null
	_server_ws_status_lbl = null
	_server_notice_lbl = null


func _set_settings_status(text: String, color: Color) -> void:
	if _settings_status_label != null and is_instance_valid(_settings_status_label):
		_settings_status_label.text = text
		_settings_status_label.add_theme_color_override("font_color", color)


func _open_settings_modal() -> void:
	var body := _open_modal("AI Provider Settings")

	var info := Label.new()
	info.text = "Stored securely in user://godot_mcp_ai/settings.json (never saved in res:// or git)."
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_theme_font_size_override("font_size", 11)
	info.add_theme_color_override("font_color", COL_MUTED)
	body.add_child(info)

	body.add_child(_field_label("Provider Preset"))
	var preset_opt := OptionButton.new()
	var current_label := str(_settings.get("provider_label", "Custom"))
	var sel_idx := 0
	for i in range(MCPAIStoreRef.PROVIDER_PRESETS.size()):
		var p: Dictionary = MCPAIStoreRef.PROVIDER_PRESETS[i]
		preset_opt.add_item(str(p["label"]), i)
		if str(p["label"]) == current_label:
			sel_idx = i
	preset_opt.selected = sel_idx
	body.add_child(preset_opt)

	body.add_child(_field_label("Base URL (OpenAI-compatible)"))
	_settings_base_url_input = LineEdit.new()
	_settings_base_url_input.text = str(_settings.get("base_url", ""))
	_settings_base_url_input.placeholder_text = "https://nano-gpt.com/api/v1"
	body.add_child(_settings_base_url_input)

	body.add_child(_field_label("API Key"))
	var key_row := HBoxContainer.new()
	key_row.add_theme_constant_override("separation", 6)
	body.add_child(key_row)
	_settings_api_key_input = LineEdit.new()
	_settings_api_key_input.text = str(_settings.get("api_key", ""))
	_settings_api_key_input.secret = true
	_settings_api_key_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_api_key_input.placeholder_text = "sk-... (leave empty for local Ollama)"
	key_row.add_child(_settings_api_key_input)
	var show_key_btn := _make_chip_button("Show", COL_SURFACE_ALT)
	show_key_btn.pressed.connect(func() -> void:
		_settings_api_key_input.secret = not _settings_api_key_input.secret
		show_key_btn.text = "Show" if _settings_api_key_input.secret else "Hide"
	)
	key_row.add_child(show_key_btn)

	body.add_child(_field_label("Model ID"))
	var model_row := HBoxContainer.new()
	model_row.add_theme_constant_override("separation", 6)
	body.add_child(model_row)
	_settings_model_input = LineEdit.new()
	_settings_model_input.text = str(_settings.get("model", ""))
	_settings_model_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_model_input.placeholder_text = "zai-org/GLM-4.5-Flash"
	model_row.add_child(_settings_model_input)
	var fetch_btn := _make_chip_button("Fetch Models", COL_SURFACE_ALT)
	fetch_btn.pressed.connect(func() -> void:
		_testing_connection = true
		_set_settings_status("Fetching models from /models...", COL_ACCENT)
		_client.fetch_models(_settings_base_url_input.text, _settings_api_key_input.text)
	)
	model_row.add_child(fetch_btn)

	_settings_models_opt = OptionButton.new()
	_settings_models_opt.visible = false
	var cached_models: Array = _settings.get("saved_models", [])
	if not cached_models.is_empty():
		_populate_models_dropdown(cached_models)
	_settings_models_opt.item_selected.connect(func(idx: int) -> void:
		var chosen := _settings_models_opt.get_item_text(idx)
		if not chosen.is_empty():
			_settings_model_input.text = chosen
	)
	body.add_child(_settings_models_opt)

	preset_opt.item_selected.connect(func(idx: int) -> void:
		var p: Dictionary = MCPAIStoreRef.PROVIDER_PRESETS[idx]
		var burl := str(p["base_url"])
		if not burl.is_empty():
			_settings_base_url_input.text = burl
		var pmod := str(p["model"])
		if not pmod.is_empty():
			_settings_model_input.text = pmod
	)

	var num_row := HFlowContainer.new()
	num_row.add_theme_constant_override("h_separation", 12)
	num_row.add_theme_constant_override("v_separation", 8)
	body.add_child(num_row)

	var t_box := VBoxContainer.new()
	t_box.add_child(_field_label("Temperature"))
	_settings_temp_spin = SpinBox.new()
	_settings_temp_spin.min_value = 0.0
	_settings_temp_spin.max_value = 2.0
	_settings_temp_spin.step = 0.05
	_settings_temp_spin.value = float(_settings.get("temperature", 0.3))
	t_box.add_child(_settings_temp_spin)
	num_row.add_child(t_box)

	var m_box := VBoxContainer.new()
	m_box.add_child(_field_label("Max Tokens"))
	_settings_max_tok_spin = SpinBox.new()
	_settings_max_tok_spin.min_value = 256
	_settings_max_tok_spin.max_value = 32768
	_settings_max_tok_spin.step = 256
	_settings_max_tok_spin.value = int(_settings.get("max_tokens", 4096))
	m_box.add_child(_settings_max_tok_spin)
	num_row.add_child(m_box)

	var s_box := VBoxContainer.new()
	s_box.add_child(_field_label("Max Tool Steps"))
	_settings_max_steps_spin = SpinBox.new()
	_settings_max_steps_spin.min_value = 1
	_settings_max_steps_spin.max_value = 50
	_settings_max_steps_spin.step = 1
	_settings_max_steps_spin.value = int(_settings.get("max_steps", 25))
	s_box.add_child(_settings_max_steps_spin)
	num_row.add_child(s_box)

	_settings_stream_check = CheckButton.new()
	_settings_stream_check.text = "Stream responses live (SSE)"
	_settings_stream_check.button_pressed = bool(_settings.get("stream", true))
	body.add_child(_settings_stream_check)

	_settings_token_saver_check = CheckButton.new()
	_settings_token_saver_check.text = "Smart Token Saver (prune old tool outputs & stale reads)"
	_settings_token_saver_check.button_pressed = bool(_settings.get("smart_token_saver", true))
	body.add_child(_settings_token_saver_check)

	_settings_status_label = Label.new()
	_settings_status_label.text = ""
	_settings_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_settings_status_label.add_theme_font_size_override("font_size", 12)
	body.add_child(_settings_status_label)

	var actions := HFlowContainer.new()
	actions.add_theme_constant_override("h_separation", 8)
	actions.add_theme_constant_override("v_separation", 8)
	body.add_child(actions)

	var test_btn := _make_chip_button("Test Connection", COL_SURFACE_ALT)
	test_btn.pressed.connect(func() -> void:
		_testing_connection = true
		_set_settings_status("Testing connection...", COL_ACCENT)
		_client.send_chat(
			_settings_base_url_input.text,
			_settings_api_key_input.text,
			_settings_model_input.text,
			[{"role": "user", "content": "Reply with just: OK"}],
			[],
			0.0,
			16,
			false,
		)
	)
	actions.add_child(test_btn)

	var save_btn := Button.new()
	save_btn.text = "Save Settings"
	save_btn.custom_minimum_size = Vector2(120, 38)
	save_btn.add_theme_stylebox_override("normal", _style_box(COL_ACCENT, COL_ACCENT, 8, 12, 8, 0))
	save_btn.add_theme_color_override("font_color", Color.WHITE)
	save_btn.pressed.connect(func() -> void:
		var chosen_preset: Dictionary = MCPAIStoreRef.PROVIDER_PRESETS[preset_opt.selected]
		_settings["provider_label"] = str(chosen_preset["label"])
		_settings["base_url"] = _settings_base_url_input.text.strip_edges()
		_settings["api_key"] = _settings_api_key_input.text.strip_edges()
		_settings["model"] = _settings_model_input.text.strip_edges()
		_settings["temperature"] = float(_settings_temp_spin.value)
		_settings["max_tokens"] = int(_settings_max_tok_spin.value)
		_settings["max_steps"] = int(_settings_max_steps_spin.value)
		_settings["stream"] = _settings_stream_check.button_pressed
		_settings["smart_token_saver"] = _settings_token_saver_check.button_pressed
		MCPAIStoreRef.save_settings(_settings)
		_refresh_header_badges()
		_close_modal()
		_set_status("Settings saved.", COL_OK)
	)
	actions.add_child(save_btn)


func _on_models_loaded(models: Array[String]) -> void:
	_testing_connection = false
	_settings["saved_models"] = models
	MCPAIStoreRef.save_settings(_settings)
	_populate_models_dropdown(models)
	_set_settings_status("Loaded %d models." % models.size(), COL_OK)


func _populate_models_dropdown(models: Array) -> void:
	if _settings_models_opt == null or not is_instance_valid(_settings_models_opt):
		return
	_settings_models_opt.clear()
	for m in models:
		_settings_models_opt.add_item(str(m))
	_settings_models_opt.visible = not models.is_empty()


func _open_tools_modal() -> void:
	var body := _open_modal("MCP Tool Selection")

	var help := Label.new()
	help.text = "Fewer tools = faster responses and fewer timeouts on mobile. Smart Core is recommended for everyday building."
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.add_theme_font_size_override("font_size", 11)
	help.add_theme_color_override("font_color", COL_MUTED)
	body.add_child(help)

	_tools_summary_label = Label.new()
	_tools_summary_label.add_theme_font_size_override("font_size", 12)
	_tools_summary_label.add_theme_color_override("font_color", COL_ACCENT)
	body.add_child(_tools_summary_label)

	var req_check := CheckButton.new()
	req_check.text = "Allow AI to request extra tools (asks approval)"
	req_check.button_pressed = bool(_settings.get("allow_tool_requests", true))
	req_check.toggled.connect(func(on: bool) -> void:
		_settings["allow_tool_requests"] = on
		MCPAIStoreRef.save_settings(_settings)
		_refresh_header_badges()
		_update_tools_summary()
	)
	body.add_child(req_check)

	var extra_now := _get_combined_extra_tools()
	if not extra_now.is_empty():
		var reset_btn := _make_chip_button("Reset Unlocked Extra Tools (%d)" % extra_now.size(), COL_SURFACE_ALT)
		reset_btn.pressed.connect(func() -> void:
			_session_unlocked_tools.clear()
			_settings["saved_extra_tools"] = []
			MCPAIStoreRef.save_settings(_settings)
			_refresh_header_badges()
			_open_tools_modal()
		)
		body.add_child(reset_btn)

	var presets_flow := HFlowContainer.new()
	presets_flow.add_theme_constant_override("h_separation", 6)
	presets_flow.add_theme_constant_override("v_separation", 6)
	body.add_child(presets_flow)

	for key in MCPAIStoreRef.TOOL_PRESETS.keys():
		var pinfo: Dictionary = MCPAIStoreRef.TOOL_PRESETS[key]
		var pb := _make_chip_button(str(pinfo["label"]), COL_SURFACE_ALT)
		var pkey := str(key)
		pb.pressed.connect(func() -> void:
			_settings["tool_preset"] = pkey
			_settings["enabled_categories"] = (MCPAIStoreRef.TOOL_PRESETS[pkey]["categories"] as Array).duplicate()
			MCPAIStoreRef.save_settings(_settings)
			_refresh_header_badges()
			_open_tools_modal()
		)
		presets_flow.add_child(pb)

	var grid := HFlowContainer.new()
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 6)
	body.add_child(grid)

	if _dispatcher != null and _dispatcher.get_registry() != null:
		var registry := _dispatcher.get_registry()
		var cats := registry.list_categories()
		var enabled: Array = (_settings.get("enabled_categories", []) as Array).duplicate()
		var allow_all := enabled.has("*")
		for cat in cats:
			var count := registry.list_tool_definitions(cat).size()
			var cb := CheckBox.new()
			cb.text = "%s (%d)" % [cat, count]
			cb.button_pressed = allow_all or enabled.has(cat)
			var cat_name := cat
			cb.toggled.connect(func(on: bool) -> void:
				var cur: Array = (_settings.get("enabled_categories", []) as Array).duplicate()
				if cur.has("*"):
					cur.clear()
					for all_c in cats:
						cur.append(all_c)
				if on and not cur.has(cat_name):
					cur.append(cat_name)
				elif not on:
					cur.erase(cat_name)
				_settings["tool_preset"] = "custom"
				_settings["enabled_categories"] = cur
				MCPAIStoreRef.save_settings(_settings)
				_update_tools_summary()
				_refresh_header_badges()
			)
			grid.add_child(cb)

	_update_tools_summary()


func _update_tools_summary() -> void:
	if _tools_summary_label == null or not is_instance_valid(_tools_summary_label):
		return
	var tools := _get_active_openai_tools()
	var approx_kb := float(JSON.stringify(tools).length()) / 1024.0
	_tools_summary_label.text = "Active: %d tools (~%.1f KB schema per request)" % [tools.size(), approx_kb]


func _open_skills_modal() -> void:
	var body := _open_modal("Skills & Prompt Rules")

	var info := Label.new()
	info.text = "Enabled skills are injected into the system prompt. Stored in user://godot_mcp_ai/skills/ (also reads res://.mcp_skills/*.md)."
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_theme_font_size_override("font_size", 11)
	info.add_theme_color_override("font_color", COL_MUTED)
	body.add_child(info)

	var skills := MCPAIStoreRef.list_skills()
	var enabled: Array = _settings.get("enabled_skills", [])

	for sk in skills:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		body.add_child(row)

		var cb := CheckBox.new()
		cb.text = "%s%s" % [str(sk["title"]), " [project]" if str(sk["source"]) == "project" else ""]
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cb.button_pressed = enabled.has(str(sk["id"]))
		var sid := str(sk["id"])
		cb.toggled.connect(func(on: bool) -> void:
			var cur: Array = (_settings.get("enabled_skills", []) as Array).duplicate()
			if on and not cur.has(sid):
				cur.append(sid)
			elif not on:
				cur.erase(sid)
			_settings["enabled_skills"] = cur
			MCPAIStoreRef.save_settings(_settings)
			_refresh_header_badges()
		)
		row.add_child(cb)

		var edit_btn := _make_chip_button("Edit", COL_SURFACE_ALT)
		var sk_copy := sk
		edit_btn.pressed.connect(func() -> void:
			_skill_id_edit.text = str(sk_copy["id"]).trim_prefix("project:")
			_skill_title_edit.text = str(sk_copy["title"])
			_skill_body_edit.text = str(sk_copy["content"])
		)
		row.add_child(edit_btn)

		if str(sk["source"]) == "user":
			var del_btn := _make_chip_button("Del", COL_SURFACE)
			del_btn.pressed.connect(func() -> void:
				MCPAIStoreRef.delete_skill(sid)
				var cur: Array = (_settings.get("enabled_skills", []) as Array).duplicate()
				cur.erase(sid)
				_settings["enabled_skills"] = cur
				MCPAIStoreRef.save_settings(_settings)
				_refresh_header_badges()
				_open_skills_modal()
			)
			row.add_child(del_btn)

	body.add_child(HSeparator.new())
	body.add_child(_field_label("Create / Edit Skill"))

	_skill_id_edit = LineEdit.new()
	_skill_id_edit.placeholder_text = "skill_id (e.g. my_rpg_rules)"
	body.add_child(_skill_id_edit)

	_skill_title_edit = LineEdit.new()
	_skill_title_edit.placeholder_text = "Display title"
	body.add_child(_skill_title_edit)

	_skill_body_edit = TextEdit.new()
	_skill_body_edit.custom_minimum_size = Vector2(0, 120)
	_skill_body_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_skill_body_edit.placeholder_text = "Write markdown instructions for the AI..."
	body.add_child(_skill_body_edit)

	var save_sk_btn := Button.new()
	save_sk_btn.text = "Save & Enable Skill"
	save_sk_btn.custom_minimum_size = Vector2(0, 38)
	save_sk_btn.add_theme_stylebox_override("normal", _style_box(COL_ACCENT, COL_ACCENT, 8, 12, 8, 0))
	save_sk_btn.add_theme_color_override("font_color", Color.WHITE)
	save_sk_btn.pressed.connect(func() -> void:
		var saved_id := MCPAIStoreRef.save_skill(_skill_id_edit.text, _skill_title_edit.text, _skill_body_edit.text)
		var cur: Array = (_settings.get("enabled_skills", []) as Array).duplicate()
		if not cur.has(saved_id):
			cur.append(saved_id)
		_settings["enabled_skills"] = cur
		MCPAIStoreRef.save_settings(_settings)
		_refresh_header_badges()
		_open_skills_modal()
	)
	body.add_child(save_sk_btn)


func _open_chats_modal() -> void:
	var body := _open_modal("Saved Chats")

	var new_chat_btn := _make_chip_button("+ Start New Chat", COL_ACCENT)
	new_chat_btn.add_theme_color_override("font_color", Color.WHITE)
	new_chat_btn.pressed.connect(func() -> void:
		_close_modal()
		_start_new_chat()
	)
	body.add_child(new_chat_btn)

	var chats := MCPAIStoreRef.list_chats()
	if chats.is_empty():
		var empty := Label.new()
		empty.text = "No saved conversations yet."
		empty.add_theme_color_override("font_color", COL_MUTED)
		body.add_child(empty)
		return

	for ch in chats:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		body.add_child(row)

		var open_btn := Button.new()
		open_btn.text = "%s (%d)%s" % [
			str(ch["title"]),
			int(ch["count"]),
			" • active" if str(ch["id"]) == _chat_id else "",
		]
		open_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		open_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var cid := str(ch["id"])
		open_btn.pressed.connect(func() -> void:
			var loaded := MCPAIStoreRef.load_chat(cid)
			if not loaded.is_empty():
				_chat_id = cid
				_chat_title = str(loaded.get("title", "Chat"))
				_display_entries = (loaded.get("display_entries", []) as Array).duplicate(true)
				_api_messages = (loaded.get("api_messages", []) as Array).duplicate(true)
				_settings["active_chat_id"] = _chat_id
				MCPAIStoreRef.save_settings(_settings)
				_rebuild_feed()
				_close_modal()
		)
		row.add_child(open_btn)

		var del_btn := _make_chip_button("Del", COL_SURFACE)
		del_btn.pressed.connect(func() -> void:
			MCPAIStoreRef.delete_chat(cid)
			if cid == _chat_id:
				_start_new_chat()
			_open_chats_modal()
		)
		row.add_child(del_btn)


func _open_server_modal() -> void:
	var body := _open_modal("MCP Server & Updates")

	var help := Label.new()
	help.text = "Control the local HTTP & WebSocket MCP servers for external clients (GPT Mobile, etc.) and manage plugin updates right here. Built-in AI Chat works in-process even if the external servers are stopped."
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.add_theme_font_size_override("font_size", 11)
	help.add_theme_color_override("font_color", COL_MUTED)
	body.add_child(help)

	var status_card := PanelContainer.new()
	status_card.add_theme_stylebox_override("panel", _style_box(COL_SURFACE, COL_BORDER, 8, 12, 10, 1))
	body.add_child(status_card)

	var status_v := VBoxContainer.new()
	status_v.add_theme_constant_override("separation", 6)
	status_card.add_child(status_v)

	_server_http_status_lbl = Label.new()
	_server_http_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_server_http_status_lbl.add_theme_font_size_override("font_size", 12)
	status_v.add_child(_server_http_status_lbl)

	_server_ws_status_lbl = Label.new()
	_server_ws_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_server_ws_status_lbl.add_theme_font_size_override("font_size", 12)
	status_v.add_child(_server_ws_status_lbl)

	var ctrl_row := HFlowContainer.new()
	ctrl_row.add_theme_constant_override("h_separation", 8)
	ctrl_row.add_theme_constant_override("v_separation", 8)
	body.add_child(ctrl_row)

	var start_btn := Button.new()
	start_btn.text = "Start Server"
	start_btn.custom_minimum_size = Vector2(108, 38)
	start_btn.add_theme_stylebox_override("normal", _style_box(COL_OK.darkened(0.35), COL_OK, 8, 12, 6, 1))
	start_btn.add_theme_color_override("font_color", Color.WHITE)
	start_btn.pressed.connect(func() -> void:
		if _plugin != null and _plugin.has_method("start_servers"):
			_plugin.call("start_servers")
		_refresh_server_badge()
		if _server_notice_lbl != null and is_instance_valid(_server_notice_lbl):
			_server_notice_lbl.text = "Server start requested."
			_server_notice_lbl.add_theme_color_override("font_color", COL_OK)
	)
	ctrl_row.add_child(start_btn)

	var stop_btn := Button.new()
	stop_btn.text = "Stop Server"
	stop_btn.custom_minimum_size = Vector2(108, 38)
	stop_btn.add_theme_stylebox_override("normal", _style_box(COL_ERR.darkened(0.35), COL_ERR, 8, 12, 6, 1))
	stop_btn.add_theme_color_override("font_color", Color.WHITE)
	stop_btn.pressed.connect(func() -> void:
		if _plugin != null and _plugin.has_method("stop_servers"):
			_plugin.call("stop_servers")
		_refresh_server_badge()
		if _server_notice_lbl != null and is_instance_valid(_server_notice_lbl):
			_server_notice_lbl.text = "External MCP servers stopped. Built-in AI Chat still works."
			_server_notice_lbl.add_theme_color_override("font_color", COL_WARN)
	)
	ctrl_row.add_child(stop_btn)

	var restart_btn := _make_chip_button("Restart", COL_SURFACE_ALT)
	restart_btn.custom_minimum_size = Vector2(96, 38)
	restart_btn.pressed.connect(func() -> void:
		if _plugin != null and _plugin.has_method("restart_servers"):
			_plugin.call("restart_servers")
		_refresh_server_badge()
		if _server_notice_lbl != null and is_instance_valid(_server_notice_lbl):
			_server_notice_lbl.text = "Servers restarted."
			_server_notice_lbl.add_theme_color_override("font_color", COL_ACCENT)
	)
	ctrl_row.add_child(restart_btn)

	_server_notice_lbl = Label.new()
	_server_notice_lbl.text = ""
	_server_notice_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_server_notice_lbl.add_theme_font_size_override("font_size", 11)
	body.add_child(_server_notice_lbl)

	body.add_child(HSeparator.new())
	body.add_child(_field_label("Bind Host & Ports"))

	var st := _get_plugin_server_status()
	var host_row := HBoxContainer.new()
	host_row.add_theme_constant_override("separation", 6)
	body.add_child(host_row)
	var host_lbl := Label.new()
	host_lbl.text = "Host"
	host_lbl.custom_minimum_size = Vector2(76, 0)
	host_lbl.add_theme_color_override("font_color", COL_MUTED)
	host_row.add_child(host_lbl)
	_server_host_input = LineEdit.new()
	_server_host_input.text = str(st.get("host", "127.0.0.1"))
	_server_host_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host_row.add_child(_server_host_input)

	var ports_row := HFlowContainer.new()
	ports_row.add_theme_constant_override("h_separation", 12)
	ports_row.add_theme_constant_override("v_separation", 8)
	body.add_child(ports_row)

	var hp_box := VBoxContainer.new()
	hp_box.add_child(_field_label("HTTP Port"))
	_server_http_port_spin = SpinBox.new()
	_server_http_port_spin.min_value = 1
	_server_http_port_spin.max_value = 65535
	_server_http_port_spin.step = 1
	_server_http_port_spin.value = int(st.get("http_port", 8765))
	hp_box.add_child(_server_http_port_spin)
	ports_row.add_child(hp_box)

	var wp_box := VBoxContainer.new()
	wp_box.add_child(_field_label("WS Port"))
	_server_ws_port_spin = SpinBox.new()
	_server_ws_port_spin.min_value = 1
	_server_ws_port_spin.max_value = 65535
	_server_ws_port_spin.step = 1
	_server_ws_port_spin.value = int(st.get("ws_port", 8766))
	wp_box.add_child(_server_ws_port_spin)
	ports_row.add_child(wp_box)

	var apply_btn := Button.new()
	apply_btn.text = "Apply & Restart Servers"
	apply_btn.custom_minimum_size = Vector2(0, 38)
	apply_btn.add_theme_stylebox_override("normal", _style_box(COL_ACCENT, COL_ACCENT, 8, 12, 6, 0))
	apply_btn.add_theme_color_override("font_color", Color.WHITE)
	apply_btn.pressed.connect(func() -> void:
		var host := _server_host_input.text.strip_edges()
		if host.is_empty():
			if _server_notice_lbl != null and is_instance_valid(_server_notice_lbl):
				_server_notice_lbl.text = "Host cannot be empty."
				_server_notice_lbl.add_theme_color_override("font_color", COL_ERR)
			return
		var hp := int(_server_http_port_spin.value)
		var wp := int(_server_ws_port_spin.value)
		ProjectSettings.set_setting(SETTING_BIND_HOST, host)
		ProjectSettings.set_setting(SETTING_HTTP_PORT, hp)
		ProjectSettings.set_setting(SETTING_WS_PORT, wp)
		ProjectSettings.save()
		if _plugin != null and _plugin.has_method("restart_servers"):
			_plugin.call("restart_servers")
		_refresh_server_badge()
		if _server_notice_lbl != null and is_instance_valid(_server_notice_lbl):
			_server_notice_lbl.text = "Applied and restarted on %s (HTTP:%d, WS:%d)." % [host, hp, wp]
			_server_notice_lbl.add_theme_color_override("font_color", COL_OK)
	)
	body.add_child(apply_btn)

	body.add_child(HSeparator.new())
	var updater := MCPUpdaterDockRef.new()
	updater.show_server_settings = false
	body.add_child(updater)

	_refresh_server_badge()


# --- Style Helpers ---

func _field_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_color_override("font_color", COL_MUTED)
	return l


func _make_chip_button(text: String, bg: Color) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 34)
	b.add_theme_font_size_override("font_size", 12)
	b.add_theme_color_override("font_color", COL_TEXT)
	b.add_theme_stylebox_override("normal", _style_box(bg, COL_BORDER, 7, 10, 5, 1))
	b.add_theme_stylebox_override("hover", _style_box(bg.lightened(0.1), COL_ACCENT, 7, 10, 5, 1))
	b.add_theme_stylebox_override("pressed", _style_box(bg.darkened(0.1), COL_ACCENT, 7, 10, 5, 1))
	return b


static func _style_box(bg: Color, border: Color, radius: int, pad_x: int, pad_y: int, border_w: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb
