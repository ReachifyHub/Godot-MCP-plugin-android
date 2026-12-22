@tool
class_name MCPAIChatPanel
extends Control
## Full-screen mobile-first AI Chat workspace living in Godot's Main Screen tab
## ("AI Chat" alongside 2D / 3D / Script / AssetLib). Connects directly to ANY
## OpenAI-compatible API with real SSE token streaming and calls all 163 MCP tools
## in-process through the shared MCPDispatcher (zero localhost socket overhead).

const MCPAIStoreRef := preload("mcp_ai_store.gd")
const MCPOpenAIClientRef := preload("mcp_openai_client.gd")
const MCPDispatcherRef := preload("../protocol/mcp_dispatcher.gd")
const MCPToolRegistryRef := preload("../protocol/mcp_tool_registry.gd")
const MCPUpdaterDockRef := preload("../ui/mcp_updater_dock.gd")
const ExaWebToolsRef := preload("../tools/web/exa_web_tools.gd")

const SETTING_BIND_HOST := "godot_mcp_android/bind_host"
const SETTING_HTTP_PORT := "godot_mcp_android/http_port"
const SETTING_WS_PORT := "godot_mcp_android/ws_port"
const MAX_TOOL_OUTPUT_CHARS := 8000
const MAX_API_HISTORY_MESSAGES := 48
const REQUEST_TOOLS_NAME := "request_tools"
const MAX_IMAGES_PER_MESSAGE := 4
const KEEP_RECENT_IMAGE_TURNS := 2
const EST_IMAGE_TOKENS := 765
const AUTO_COMPACT_MIN_MESSAGES := 22
const AUTO_COMPACT_HARD_MESSAGES := 34
const AUTO_COMPACT_KEEP_TAIL := 8
const AUTO_COMPACT_MAX_TRANSCRIPT_CHARS := 48000
const MAX_UNDO_SNAPSHOTS := 20
const TOUCH_DRAG_THRESHOLD_PX := 12.0
const WRAP_DISABLE_CHAR_LIMIT := 4000
const WRAP_DISABLE_LINE_LIMIT := 600
const PASTE_CHIP_AUTO_FOLD_CHARS := 400
const PASTE_CHIP_AUTO_FOLD_LINES := 4
const INPUT_AUTO_FOLD_CHARS := 1200
const INPUT_LARGE_INSERT_DELTA := 350
const USER_CARD_COLLAPSE_CHARS := 1800
const USER_CARD_PREVIEW_CHARS := 900
const THINKING_LEVELS := [
	{"id": "default", "label": "Default (Model)", "chip": "Think: Auto", "desc": "Let the model decide natively (omits parameter — safe for all models)."},
	{"id": "off", "label": "Off (None)", "chip": "Think: Off", "desc": "Disable reasoning tokens where supported for fastest, cheapest replies."},
	{"id": "low", "label": "Low", "chip": "Think: Low", "desc": "Light, fast reasoning for straightforward edits."},
	{"id": "medium", "label": "Medium", "chip": "Think: Med", "desc": "Balanced reasoning depth for typical Godot debugging."},
	{"id": "high", "label": "High", "chip": "Think: High", "desc": "Deep reasoning for tough bugs, physics, or architecture."},
	{"id": "max", "label": "Max", "chip": "Think: Max", "desc": "Maximum reasoning budget (slowest, highest token use)."},
]
const REASONING_MODES := [
	{"id": "auto", "label": "Auto (OpenRouter vs OpenAI)"},
	{"id": "openai", "label": "reasoning_effort (OpenAI / NanoGPT / Gemini)"},
	{"id": "openrouter", "label": "reasoning.effort (OpenRouter)"},
	{"id": "none", "label": "Never send parameter"},
]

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
var _active_role_label: Label = null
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
var _pending_attachments: Array = []
var _pending_pasted_blocks: Array[Dictionary] = []
var _pending_send_after_compact: bool = false
var _undo_stack: Array[Dictionary] = []
var _undo_next_id: int = 1
var _last_input_text_len: int = 0
var _updating_input_programmatically: bool = false
var _touch_active: bool = false
var _touch_finger_id: int = -1
var _touch_dragging: bool = false
var _touch_start_pos: Vector2 = Vector2.ZERO
var _touch_last_pos: Vector2 = Vector2.ZERO
var _touch_drag_dist: float = 0.0
var _touch_velocity_y: float = 0.0
var _touch_last_ms: int = 0
var _suppress_card_tap_until_ms: int = 0

# UI refs
var _root_vbox: VBoxContainer
var _status_dot: ColorRect
var _model_btn: Button
var _tools_btn: Button
var _skills_btn: Button
var _server_btn: Button
var _status_label: Label
var _timer_label: Label = null
var _scroll: ScrollContainer
var _messages_vbox: VBoxContainer
var _empty_state: VBoxContainer
var _attachments_strip: HFlowContainer
var _attach_btn: Button
var _think_btn: Button
var _undo_header_btn: Button
var _input_edit: TextEdit
var _send_btn: Button
var _stop_btn: Button
var _kb_spacer: Control
var _img_dialog_fs: FileDialog
var _img_dialog_res: FileDialog
var _modal_backdrop: ColorRect
var _modal_host: PanelContainer

# Dynamic modal state
var _settings_status_label: Label = null
var _settings_models_opt: OptionButton = null
var _settings_model_input: LineEdit = null
var _settings_base_url_input: LineEdit = null
var _settings_api_key_input: LineEdit = null
var _settings_exa_key_input: LineEdit = null
var _settings_temp_spin: SpinBox = null
var _settings_max_tok_spin: SpinBox = null
var _settings_max_steps_spin: SpinBox = null
var _settings_stream_check: CheckButton = null
var _settings_token_saver_check: CheckButton = null
var _settings_auto_compact_check: CheckButton = null
var _settings_img_dim_spin: SpinBox = null
var _settings_think_opt: OptionButton = null
var _settings_reason_mode_opt: OptionButton = null
var _file_search_edit: LineEdit = null
var _file_list_vbox: VBoxContainer = null
var _cached_project_files: Array[String] = []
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
var _total_worked_ms: int = 0
var _turn_started_ms: int = 0
var _last_turn_worked_ms: int = 0
var _last_timer_tick_ms: int = 0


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


func _process(delta: float) -> void:
	# Kinetic momentum scrolling for mobile touch drags inside the chat feed.
	if not _touch_active and absf(_touch_velocity_y) > 8.0 and _scroll != null:
		var vbar_m := _scroll.get_v_scroll_bar()
		if vbar_m != null:
			var next_v := clampf(float(_scroll.scroll_vertical) - _touch_velocity_y * delta, 0.0, maxf(0.0, vbar_m.max_value - vbar_m.page))
			_scroll.scroll_vertical = int(round(next_v))
			if next_v <= 0.5 or next_v >= vbar_m.max_value - vbar_m.page - 0.5:
				_touch_velocity_y = 0.0
			else:
				_touch_velocity_y *= pow(0.04, delta)
	elif not _touch_active and absf(_touch_velocity_y) <= 8.0:
		_touch_velocity_y = 0.0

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
	if _running_loop and now_ms - _last_timer_tick_ms >= 250:
		_last_timer_tick_ms = now_ms
		_refresh_timer_label()
	if now_ms - _last_server_poll_ms >= 1000:
		_last_server_poll_ms = now_ms
		_refresh_server_badge()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or _scroll == null or (_modal_backdrop != null and _modal_backdrop.visible):
		return
	var scroll_rect := _scroll.get_global_rect()

	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			if scroll_rect.has_point(st.position) and not _touch_active:
				_touch_active = true
				_touch_finger_id = st.index
				_touch_dragging = false
				_touch_start_pos = st.position
				_touch_last_pos = st.position
				_touch_drag_dist = 0.0
				_touch_velocity_y = 0.0
				_touch_last_ms = Time.get_ticks_msec()
		elif st.index == _touch_finger_id:
			if _touch_dragging:
				_suppress_card_tap_until_ms = Time.get_ticks_msec() + 180
			_touch_active = false
			_touch_finger_id = -1
			_touch_dragging = false
	elif event is InputEventScreenDrag and _touch_active and (event as InputEventScreenDrag).index == _touch_finger_id:
		var sd := event as InputEventScreenDrag
		var delta_y := sd.position.y - _touch_last_pos.y
		_touch_drag_dist += sd.position.distance_to(_touch_last_pos)
		_touch_last_pos = sd.position
		if not _touch_dragging and _touch_drag_dist >= TOUCH_DRAG_THRESHOLD_PX:
			_touch_dragging = true
		if _touch_dragging:
			var vbar := _scroll.get_v_scroll_bar()
			if vbar != null:
				var max_sc := maxf(0.0, vbar.max_value - vbar.page)
				_scroll.scroll_vertical = int(clampf(float(_scroll.scroll_vertical) - delta_y, 0.0, max_sc))
				_user_scrolled_up = (max_sc - float(_scroll.scroll_vertical)) > 90.0
			var now_ms := Time.get_ticks_msec()
			var dt := maxf(0.004, float(now_ms - _touch_last_ms) / 1000.0)
			_touch_velocity_y = lerpf(_touch_velocity_y, clampf(delta_y / dt, -2600.0, 2600.0), 0.45)
			_touch_last_ms = now_ms
			get_viewport().set_input_as_handled()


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

	var status_row := HBoxContainer.new()
	status_row.add_theme_constant_override("separation", 10)
	status_bar.add_child(status_row)

	_status_label = Label.new()
	_status_label.text = "Ready — direct in-process MCP tool access (no localhost lag)."
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.add_theme_font_size_override("font_size", 11)
	_status_label.add_theme_color_override("font_color", COL_MUTED)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_row.add_child(_status_label)

	_timer_label = Label.new()
	_timer_label.text = ""
	_timer_label.visible = false
	_timer_label.size_flags_horizontal = Control.SIZE_SHRINK_END
	_timer_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_timer_label.tooltip_text = "Live agent working time & total worked time for this chat"
	_timer_label.add_theme_font_size_override("font_size", 11)
	_timer_label.add_theme_color_override("font_color", COL_MUTED)
	status_row.add_child(_timer_label)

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
	feed_margin.mouse_filter = Control.MOUSE_FILTER_PASS
	feed_margin.add_theme_constant_override("margin_left", 10)
	feed_margin.add_theme_constant_override("margin_right", 10)
	feed_margin.add_theme_constant_override("margin_top", 10)
	feed_margin.add_theme_constant_override("margin_bottom", 10)
	_scroll.add_child(feed_margin)

	_messages_vbox = VBoxContainer.new()
	_messages_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_messages_vbox.mouse_filter = Control.MOUSE_FILTER_PASS
	_messages_vbox.add_theme_constant_override("separation", 10)
	feed_margin.add_child(_messages_vbox)

	# -- Empty State --
	_empty_state = VBoxContainer.new()
	_empty_state.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_empty_state.mouse_filter = Control.MOUSE_FILTER_PASS
	_empty_state.add_theme_constant_override("separation", 10)
	_messages_vbox.add_child(_empty_state)

	var welcome_card := PanelContainer.new()
	welcome_card.mouse_filter = Control.MOUSE_FILTER_PASS
	welcome_card.add_theme_stylebox_override("panel", _style_box(COL_SURFACE, COL_BORDER, 10, 14, 14, 1))
	_empty_state.add_child(welcome_card)

	var wc_v := VBoxContainer.new()
	wc_v.mouse_filter = Control.MOUSE_FILTER_PASS
	wc_v.add_theme_constant_override("separation", 6)
	welcome_card.add_child(wc_v)

	var wt := Label.new()
	wt.text = "Built-in Godot MCP AI Assistant"
	wt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wt.add_theme_font_size_override("font_size", 16)
	wt.add_theme_color_override("font_color", COL_TEXT)
	wt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	wc_v.add_child(wt)

	var wd := Label.new()
	wd.text = "Chat with any OpenAI-compatible model (NanoGPT, OpenRouter, OpenAI, DeepSeek, Groq, Gemini, Ollama) directly inside Godot. Calls MCP tools in-process so Android won't kill a second app."
	wd.mouse_filter = Control.MOUSE_FILTER_IGNORE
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
			_set_input_text_safe(ptext)
			_on_send_pressed()
		)
		starters.add_child(chip)

	# -- Composer Bar --
	var composer := PanelContainer.new()
	composer.add_theme_stylebox_override("panel", _style_box(COL_BAR, COL_BORDER, 0, 10, 8, 1))
	_root_vbox.add_child(composer)

	var comp_v := VBoxContainer.new()
	comp_v.add_theme_constant_override("separation", 6)
	composer.add_child(comp_v)

	_attachments_strip = HFlowContainer.new()
	_attachments_strip.visible = false
	_attachments_strip.add_theme_constant_override("h_separation", 8)
	_attachments_strip.add_theme_constant_override("v_separation", 6)
	comp_v.add_child(_attachments_strip)

	var tool_bar := HFlowContainer.new()
	tool_bar.add_theme_constant_override("h_separation", 6)
	tool_bar.add_theme_constant_override("v_separation", 6)
	comp_v.add_child(tool_bar)

	_attach_btn = _make_chip_button("+ Img", COL_SURFACE_ALT)
	_attach_btn.custom_minimum_size = Vector2(62, 34)
	_attach_btn.tooltip_text = "Attach image(s) in memory only (not saved to disk)"
	_attach_btn.pressed.connect(_open_attach_image_modal)
	tool_bar.add_child(_attach_btn)

	var at_btn := _make_chip_button("@ File", COL_SURFACE_ALT)
	at_btn.custom_minimum_size = Vector2(64, 34)
	at_btn.tooltip_text = "Insert a project file path (@res://...)"
	at_btn.pressed.connect(_open_file_mention_modal)
	tool_bar.add_child(at_btn)

	var paste_btn := _make_chip_button("Paste", COL_SURFACE_ALT)
	paste_btn.custom_minimum_size = Vector2(60, 34)
	paste_btn.tooltip_text = "Safely paste short or very long prompts from clipboard"
	paste_btn.pressed.connect(_on_paste_prompt_pressed)
	tool_bar.add_child(paste_btn)

	_think_btn = _make_chip_button(_thinking_chip_label(), COL_SURFACE)
	_think_btn.custom_minimum_size = Vector2(88, 34)
	_think_btn.tooltip_text = "Pick thinking / reasoning level for thinking models"
	_think_btn.pressed.connect(_open_thinking_modal)
	tool_bar.add_child(_think_btn)

	var fix_err_btn := _make_chip_button("Fix Err", Color(0.28, 0.14, 0.15))
	fix_err_btn.custom_minimum_size = Vector2(68, 34)
	fix_err_btn.tooltip_text = "Scan for Godot parse/runtime errors and ask AI to fix them"
	fix_err_btn.add_theme_color_override("font_color", COL_ERR.lightened(0.25))
	fix_err_btn.pressed.connect(_on_fix_error_chip_pressed)
	tool_bar.add_child(fix_err_btn)

	_undo_header_btn = _make_chip_button("Undo", COL_SURFACE)
	_undo_header_btn.visible = false
	_undo_header_btn.custom_minimum_size = Vector2(72, 34)
	_undo_header_btn.tooltip_text = "Undo the AI's last file edit"
	_undo_header_btn.pressed.connect(_undo_latest_snapshot)
	tool_bar.add_child(_undo_header_btn)

	var comp_h := HBoxContainer.new()
	comp_h.add_theme_constant_override("separation", 8)
	comp_v.add_child(comp_h)

	_input_edit = TextEdit.new()
	_input_edit.placeholder_text = "Ask AI... (type @ for files, or tap Paste for long prompts)"
	_input_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_input_edit.custom_minimum_size = Vector2(0, 64)
	_input_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_input_edit.scroll_fit_content_height = false
	_input_edit.scroll_smooth = false
	_input_edit.scroll_v_scroll_speed = 40.0
	_input_edit.context_menu_enabled = true
	_input_edit.middle_mouse_paste_enabled = true
	_input_edit.add_theme_stylebox_override("normal", _style_box(COL_SURFACE, COL_BORDER, 8, 10, 8, 1))
	_input_edit.add_theme_stylebox_override("focus", _style_box(COL_SURFACE, COL_ACCENT, 8, 10, 8, 1))
	_input_edit.add_theme_color_override("font_color", COL_TEXT)
	_input_edit.add_theme_color_override("font_placeholder_color", COL_MUTED)
	_input_edit.gui_input.connect(_on_input_gui_input)
	_input_edit.text_changed.connect(_on_input_text_changed)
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

	# -- Image Picker FileDialogs (device storage + res:// project) --
	var img_filters := PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp, *.bmp ; Images"])
	_img_dialog_fs = FileDialog.new()
	_img_dialog_fs.file_mode = FileDialog.FILE_MODE_OPEN_FILES
	_img_dialog_fs.access = FileDialog.ACCESS_FILESYSTEM
	_img_dialog_fs.use_native_dialog = false
	_img_dialog_fs.title = "Pick Image(s) from Device"
	_img_dialog_fs.filters = img_filters
	_img_dialog_fs.files_selected.connect(_on_images_selected)
	_img_dialog_fs.file_selected.connect(func(p: String) -> void: _on_images_selected(PackedStringArray([p])))
	add_child(_img_dialog_fs)

	_img_dialog_res = FileDialog.new()
	_img_dialog_res.file_mode = FileDialog.FILE_MODE_OPEN_FILES
	_img_dialog_res.access = FileDialog.ACCESS_RESOURCES
	_img_dialog_res.use_native_dialog = false
	_img_dialog_res.title = "Pick Image(s) from Project (res://)"
	_img_dialog_res.filters = img_filters
	_img_dialog_res.files_selected.connect(_on_images_selected)
	_img_dialog_res.file_selected.connect(func(p: String) -> void: _on_images_selected(PackedStringArray([p])))
	add_child(_img_dialog_res)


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
	_refresh_think_badge()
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


static func _format_duration_ms(ms: int) -> String:
	var total_s := maxi(0, int(ms / 1000))
	var h := int(total_s / 3600)
	var m := int((total_s % 3600) / 60)
	var s := total_s % 60
	if h > 0:
		return "%dh %02dm %02ds" % [h, m, s]
	if m > 0:
		return "%dm %02ds" % [m, s]
	return "%ds" % s


func _get_current_turn_elapsed_ms() -> int:
	if _running_loop and _turn_started_ms > 0:
		return maxi(0, Time.get_ticks_msec() - _turn_started_ms)
	return _last_turn_worked_ms


func _get_total_worked_ms_live() -> int:
	if _running_loop and _turn_started_ms > 0:
		return _total_worked_ms + maxi(0, Time.get_ticks_msec() - _turn_started_ms)
	return _total_worked_ms


func _refresh_timer_label() -> void:
	if _timer_label == null:
		return
	var live_total := _get_total_worked_ms_live()
	if _running_loop and _turn_started_ms > 0:
		var cur_ms := _get_current_turn_elapsed_ms()
		var cur_txt := _format_duration_ms(cur_ms)
		if _total_worked_ms > 0:
			_timer_label.text = "Working %s • Total %s" % [cur_txt, _format_duration_ms(live_total)]
		else:
			_timer_label.text = "Working %s" % cur_txt
		_timer_label.add_theme_color_override("font_color", COL_ACCENT.lightened(0.2))
		_timer_label.visible = true
		if _active_role_label != null and is_instance_valid(_active_role_label):
			_active_role_label.text = "AI • %s" % cur_txt
	elif live_total > 0:
		if _last_turn_worked_ms > 0 and _last_turn_worked_ms < live_total:
			_timer_label.text = "Last %s • Total %s" % [_format_duration_ms(_last_turn_worked_ms), _format_duration_ms(live_total)]
		else:
			_timer_label.text = "Total %s" % _format_duration_ms(live_total)
		_timer_label.add_theme_color_override("font_color", COL_MUTED)
		_timer_label.visible = true
	else:
		_timer_label.text = ""
		_timer_label.visible = false


func _set_busy(busy: bool) -> void:
	if busy and not _running_loop:
		_turn_started_ms = Time.get_ticks_msec()
		_last_timer_tick_ms = _turn_started_ms
	elif not busy and _running_loop:
		var elapsed := maxi(0, Time.get_ticks_msec() - _turn_started_ms) if _turn_started_ms > 0 else 0
		_total_worked_ms += elapsed
		_last_turn_worked_ms = elapsed
		_turn_started_ms = 0
		if not _active_assistant_entry.is_empty():
			_active_assistant_entry["worked_ms"] = elapsed
		if _active_role_label != null and is_instance_valid(_active_role_label):
			_active_role_label.text = "AI • %s" % _format_duration_ms(elapsed) if elapsed >= 1000 else "AI"
	_running_loop = busy
	_send_btn.visible = not busy
	_stop_btn.visible = busy
	_status_dot.color = COL_ACCENT if busy else COL_OK
	_refresh_timer_label()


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
			_total_worked_ms = maxi(0, int(data.get("total_worked_ms", 0)))
			_last_turn_worked_ms = 0
			_turn_started_ms = 0
			_refresh_timer_label()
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
	_total_worked_ms = 0
	_last_turn_worked_ms = 0
	_turn_started_ms = 0
	_pending_attachments.clear()
	_pending_pasted_blocks.clear()
	_refresh_attachments_strip()
	_refresh_timer_label()
	_settings["active_chat_id"] = _chat_id
	MCPAIStoreRef.save_settings(_settings)
	_rebuild_feed()
	_set_status("Started a new chat.")


func _persist_chat() -> void:
	if _chat_id.is_empty():
		_chat_id = MCPAIStoreRef.new_chat_id()
	MCPAIStoreRef.save_chat(_chat_id, _chat_title, _display_entries, _api_messages, _get_total_worked_ms_live())
	_settings["active_chat_id"] = _chat_id
	MCPAIStoreRef.save_settings(_settings)


# --- Sending & Agent Loop ---

func _on_send_pressed() -> void:
	if _running_loop:
		return
	var typed := _sanitize_prompt_text(_input_edit.text).strip_edges()
	var parts: Array[String] = []
	for blk in _pending_pasted_blocks:
		var bt := str(blk.get("text", "")).strip_edges()
		if not bt.is_empty():
			parts.append(bt)
	if not typed.is_empty():
		parts.append(typed)
	var text := "\n\n".join(parts)
	var atts: Array = _pending_attachments.duplicate(true)
	if text.is_empty() and atts.is_empty():
		return
	if text.is_empty() and not atts.is_empty():
		text = "Please inspect the attached image(s)."

	var base_url := str(_settings.get("base_url", "")).strip_edges()
	var api_key := str(_settings.get("api_key", "")).strip_edges()
	var is_local := base_url.begins_with("http://127.0.0.1") or base_url.begins_with("http://localhost")
	if base_url.is_empty() or (api_key.is_empty() and not is_local):
		_set_status("Add your API key & base URL in Settings first.", COL_WARN)
		_open_settings_modal()
		return

	_set_input_text_safe("", true)
	_pending_attachments.clear()
	_pending_pasted_blocks.clear()
	_refresh_attachments_strip()

	if _display_entries.is_empty():
		_chat_title = text.left(42) + ("..." if text.length() > 42 else "")

	var user_entry: Dictionary = {"kind": "user", "text": text}
	var api_user: Dictionary = {"role": "user", "content": text}
	if not atts.is_empty():
		user_entry["attachments"] = atts
		api_user["attachments"] = atts
	_display_entries.append(user_entry)
	_api_messages.append(api_user)
	_append_user_card(text, atts)
	_persist_chat()

	_user_scrolled_up = false
	_cancel_requested = false
	_step_count = 0
	_set_busy(true)

	# Automatically compact older turns before sending when chat grows large (keeps last 8 msgs verbatim).
	if bool(_settings.get("auto_compact", true)) and _should_auto_compact():
		_pending_send_after_compact = true
		_start_compact_request(true)
		return

	_dispatch_next_llm_turn()


func _on_stop_pressed() -> void:
	_cancel_requested = true
	_compacting_chat = false
	_pending_send_after_compact = false
	if _waiting_tool_approval:
		_waiting_tool_approval = false
		_tool_approval_decided.emit("cancel")
	_client.cancel()
	_set_busy(false)
	_set_status("Stopped after %s." % _format_duration_ms(_last_turn_worked_ms), COL_WARN)
	_active_stream_label = null
	_active_role_label = null
	_active_thinking_label = null
	_active_thinking_toggle = null
	_persist_chat()


func _dispatch_next_llm_turn() -> void:
	if _cancel_requested:
		_set_busy(false)
		return

	var max_steps := int(_settings.get("max_steps", 25))
	if max_steps > 0 and _step_count >= max_steps:
		_set_busy(false)
		var paused_dur := _format_duration_ms(_last_turn_worked_ms)
		_append_notice_card("Paused after %d tool steps (%s; raise Max Tool Steps or set 0 for unlimited in Settings)." % [max_steps, paused_dur], COL_WARN)
		_set_status("Max steps reached (%d, %s)." % [max_steps, paused_dur], COL_WARN)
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
	var step_label := ("Step %d" % _step_count) if max_steps <= 0 else ("Step %d/%d" % [_step_count, max_steps])
	var think_lvl := str(_settings.get("thinking_level", "default"))
	var reason_mode := str(_settings.get("reasoning_param_mode", "auto"))
	var think_hint := (", think=%s" % think_lvl) if think_lvl != "default" else ""
	_set_status("%s — %s (%d tools, ~%d tok%s%s)..." % [step_label, model, tools.size(), est_tok, saved_hint, think_hint], COL_ACCENT)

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
		think_lvl,
		reason_mode,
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
	var working: Array = slice
	if bool(_settings.get("smart_token_saver", true)):
		var compacted := _compact_messages_for_request(slice)
		working = compacted["messages"]
		_last_saved_tokens = int(int(compacted["saved_chars"]) / 4)

	var mat := _materialize_multimodal_messages(working)
	for mm in mat["messages"]:
		out.append(mm)
	_last_saved_tokens += int(mat["saved_img_tokens"])
	return out


func _materialize_multimodal_messages(messages: Array) -> Dictionary:
	# Find user messages with image attachments so Smart Token Saver keeps only the newest N turns as full images.
	var img_msg_indices: Array[int] = []
	for i in range(messages.size()):
		var mv: Variant = messages[i]
		if typeof(mv) != TYPE_DICTIONARY:
			continue
		var m: Dictionary = mv
		if str(m.get("role", "")) == "user" and typeof(m.get("attachments", null)) == TYPE_ARRAY:
			var atts: Array = m["attachments"]
			if not atts.is_empty():
				img_msg_indices.append(i)

	var smart_saver := bool(_settings.get("smart_token_saver", true))
	var keep_set: Dictionary = {}
	if not smart_saver:
		for idx in img_msg_indices:
			keep_set[idx] = true
	else:
		var cutoff := maxi(0, img_msg_indices.size() - KEEP_RECENT_IMAGE_TURNS)
		for k in range(cutoff, img_msg_indices.size()):
			keep_set[img_msg_indices[k]] = true

	var saved_img_tokens := 0
	var out: Array = []
	for i in range(messages.size()):
		var mv: Variant = messages[i]
		if typeof(mv) != TYPE_DICTIONARY:
			out.append(mv)
			continue
		var m: Dictionary = mv
		if str(m.get("role", "")) != "user" or typeof(m.get("attachments", null)) != TYPE_ARRAY:
			out.append(m)
			continue
		var atts: Array = m["attachments"]
		if atts.is_empty():
			out.append({"role": "user", "content": str(m.get("content", ""))})
			continue

		var text_body := str(m.get("content", ""))
		if not keep_set.has(i):
			var omitted_notes: Array[String] = []
			for att_v in atts:
				if typeof(att_v) == TYPE_DICTIONARY:
					var ad: Dictionary = att_v
					omitted_notes.append("[Earlier image: %s (%dx%d) — omitted from older turn to save tokens]" % [
						str(ad.get("name", "image")),
						int(ad.get("width", 0)),
						int(ad.get("height", 0)),
					])
					saved_img_tokens += EST_IMAGE_TOKENS
			var merged := text_body
			if not omitted_notes.is_empty():
				merged = (text_body + "\n" if not text_body.is_empty() else "") + "\n".join(omitted_notes)
			out.append({"role": "user", "content": merged})
			continue

		# Build OpenAI-compatible multimodal content parts for vision models.
		var parts: Array = []
		if not text_body.is_empty():
			parts.append({"type": "text", "text": text_body})
		var missing_notes: Array[String] = []
		for att_v in atts:
			if typeof(att_v) != TYPE_DICTIONARY:
				continue
			var ad: Dictionary = att_v
			var data_url := MCPAIStoreRef.get_image_data_url(ad)
			if not data_url.is_empty():
				parts.append({
					"type": "image_url",
					"image_url": {"url": data_url},
				})
			else:
				missing_notes.append("[Image not cached on disk: %s]" % str(ad.get("name", "image")))
		if not missing_notes.is_empty():
			parts.append({"type": "text", "text": "\n".join(missing_notes)})
		if parts.is_empty():
			out.append({"role": "user", "content": text_body})
		elif parts.size() == 1 and str((parts[0] as Dictionary).get("type", "")) == "text":
			out.append({"role": "user", "content": str((parts[0] as Dictionary).get("text", ""))})
		else:
			out.append({"role": "user", "content": parts})

	return {"messages": out, "saved_img_tokens": saved_img_tokens}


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
	for fk in ["path", "script_path", "scene_path", "query", "result_count", "count", "replacements", "valid", "match_mode", "files_searched"]:
		if d.has(fk):
			facts.append("%s:%s" % [fk, str(d[fk])])
	return "[Older %s result compacted (%s, %d chars). Re-call if full body is needed.]" % [tname, ", ".join(facts), raw_content.length()]


static func _estimate_messages_tokens(messages: Array) -> int:
	var chars := 0
	var img_tokens := 0
	for m in messages:
		if typeof(m) == TYPE_DICTIONARY:
			var md: Dictionary = m
			var c_var: Variant = md.get("content", null)
			if typeof(c_var) == TYPE_ARRAY:
				for p_var in (c_var as Array):
					if typeof(p_var) == TYPE_DICTIONARY:
						var pd: Dictionary = p_var
						if str(pd.get("type", "")) == "image_url":
							img_tokens += EST_IMAGE_TOKENS
						else:
							chars += JSON.stringify(pd).length()
				continue
			var atts_var: Variant = md.get("attachments", null)
			if typeof(atts_var) == TYPE_ARRAY:
				img_tokens += (atts_var as Array).size() * EST_IMAGE_TOKENS
				chars += str(c_var).length()
				continue
		chars += JSON.stringify(m).length()
	return maxi(1, int(chars / 4) + img_tokens)


func _build_system_prompt() -> String:
	var parts: Array[String] = []

	# Static prefix FIRST so OpenAI/DeepSeek/Gemini/OpenRouter prompt caching hits reliably (50-90% cheaper input tokens).
	parts.append(
		"You are an embedded Godot 4.8 Android coding assistant running directly inside the editor with in-process MCP tool access.\n" +
		"Keep responses concise and easy to read on a mobile screen. Call tools directly when inspecting or modifying the project. When the user writes @res://path, inspect that exact file directly."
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
				if str(ck) == "web" and not _has_exa_key():
					continue
				var names_arr: Array = locked_by_cat[ck]
				lines.append("- %s: %s" % [str(ck), ", ".join(names_arr)])
			if lines.size() > 2:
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
	var has_exa := _has_exa_key()
	for d_var in defs:
		if typeof(d_var) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = d_var
		var nm := str(d.get("name", ""))
		if nm.is_empty() or seen_names.has(nm):
			continue
		if not has_exa and ExaWebToolsRef.is_web_tool(nm):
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
			if not has_exa and ExaWebToolsRef.is_web_tool(nm):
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


func _has_exa_key() -> bool:
	return not str(_settings.get("exa_api_key", "")).strip_edges().is_empty()


func _run_exa_on_thread_async(tool_name: String, args: Dictionary, api_key: String) -> Dictionary:
	var box := {"done": false, "result": {}}
	var mtx := Mutex.new()
	var t := Thread.new()
	var err := t.start(func() -> void:
		var out := ExaWebToolsRef.execute_tool_with_key(tool_name, args.duplicate(true), api_key)
		mtx.lock()
		box["result"] = out
		box["done"] = true
		mtx.unlock()
	)
	if err != OK:
		return {"ok": false, "error": "Failed to start web thread (%s)" % error_string(err)}
	while true:
		if _cancel_requested:
			break
		mtx.lock()
		var finished := bool(box["done"])
		mtx.unlock()
		if finished:
			break
		await get_tree().process_frame
	if _cancel_requested:
		t.wait_to_finish()
		return {"ok": false, "error": "cancelled"}
	t.wait_to_finish()
	mtx.lock()
	var res: Dictionary = (box["result"] as Dictionary).duplicate(true)
	mtx.unlock()
	return res


func _test_exa_key_async(api_key: String) -> void:
	var clean := api_key.strip_edges()
	if clean.is_empty():
		_set_settings_status("Enter an Exa API key first.", COL_WARN)
		return
	_set_settings_status("Testing Exa API key...", COL_ACCENT)
	var box := {"done": false, "result": {}}
	var mtx := Mutex.new()
	var t := Thread.new()
	var err := t.start(func() -> void:
		var out := ExaWebToolsRef.test_api_key(clean)
		mtx.lock()
		box["result"] = out
		box["done"] = true
		mtx.unlock()
	)
	if err != OK:
		_set_settings_status("Exa test failed to start: %s" % error_string(err), COL_ERR)
		return
	while true:
		mtx.lock()
		var finished := bool(box["done"])
		mtx.unlock()
		if finished:
			break
		await get_tree().process_frame
	t.wait_to_finish()
	mtx.lock()
	var res: Dictionary = (box["result"] as Dictionary).duplicate(true)
	mtx.unlock()
	if bool(res.get("ok", false)):
		_set_settings_status(str(res.get("message", "Exa API key OK!")), COL_OK)
	else:
		_set_settings_status("Exa error: %s" % str(res.get("error", "failed")), COL_ERR)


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
		var resume_send := _pending_send_after_compact
		_pending_send_after_compact = false
		var summary_txt := str(message.get("content", "")).strip_edges()
		if summary_txt.is_empty():
			if resume_send:
				_set_status("Auto-compact skipped; sending message...", COL_MUTED)
				_dispatch_next_llm_turn()
				return
			_set_busy(false)
			_set_status("Compact failed: model returned empty summary.", COL_WARN)
			return
		var before_tok := _estimate_messages_tokens(_api_messages)
		var tail: Array = []
		var tail_start := maxi(0, _api_messages.size() - AUTO_COMPACT_KEEP_TAIL)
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
		var lbl_prefix := "Auto-compacted" if resume_send else "Chat context compacted"
		_append_notice_card("%s: ~%d -> ~%d tok (last %d msgs kept verbatim)." % [lbl_prefix, before_tok, after_tok, tail.size()], COL_OK)
		_request_scroll_bottom()
		if resume_send:
			_dispatch_next_llm_turn()
			return
		_set_busy(false)
		_set_status("Compacted (~%d -> ~%d tok)." % [before_tok, after_tok], COL_OK)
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
	_active_role_label = null
	_active_thinking_label = null
	_active_thinking_toggle = null

	var api_assistant: Dictionary = {
		"role": "assistant",
		"content": content,
	}
	if not tool_calls.is_empty():
		api_assistant["tool_calls"] = tool_calls
	_api_messages.append(api_assistant)

	if not usage.is_empty():
		_last_prompt_tokens = int(usage.get("prompt_tokens", 0))
		_total_session_tokens += int(usage.get("total_tokens", 0))

	if tool_calls.is_empty():
		_set_busy(false)
		var parts: Array[String] = []
		if _last_turn_worked_ms > 0:
			parts.append(_format_duration_ms(_last_turn_worked_ms))
		if not usage.is_empty():
			parts.append("%d tok" % int(usage.get("total_tokens", 0)))
		if _last_saved_tokens > 0:
			parts.append("saved ~%d" % _last_saved_tokens)
		if _total_session_tokens > 0:
			parts.append("chat %d" % _total_session_tokens)
		var tok_info := (" (%s)" % ", ".join(parts)) if not parts.is_empty() else ""
		_persist_chat()
		_set_status("Done%s." % tok_info, COL_OK)
		_request_scroll_bottom()
		return

	_persist_chat()
	_execute_tool_calls_async(tool_calls)


func _should_auto_compact() -> bool:
	if _api_messages.size() < AUTO_COMPACT_MIN_MESSAGES:
		return false
	if _api_messages.size() >= AUTO_COMPACT_HARD_MESSAGES:
		return true
	var threshold := maxi(4000, int(_settings.get("auto_compact_tokens", 14000)))
	return _estimate_messages_tokens(_api_messages) >= threshold


func _on_compact_chat_pressed() -> void:
	if _running_loop:
		_set_status("Wait for the current turn to finish before compacting.", COL_WARN)
		return
	if _api_messages.size() <= AUTO_COMPACT_KEEP_TAIL + 2:
		_set_status("Chat is already short — nothing to compact yet.", COL_MUTED)
		return
	_pending_send_after_compact = false
	_start_compact_request(false)


func _start_compact_request(is_auto: bool) -> void:
	var base_url := str(_settings.get("base_url", "")).strip_edges()
	var api_key := str(_settings.get("api_key", "")).strip_edges()
	var is_local := base_url.begins_with("http://127.0.0.1") or base_url.begins_with("http://localhost")
	if base_url.is_empty() or (api_key.is_empty() and not is_local):
		if is_auto:
			_pending_send_after_compact = false
			_dispatch_next_llm_turn()
		else:
			_open_settings_modal()
		return

	# Compact only the older portion BEFORE the verbatim tail so recent edits/errors stay 100% intact.
	var cut := maxi(2, _api_messages.size() - AUTO_COMPACT_KEEP_TAIL)
	while cut < _api_messages.size() and str((_api_messages[cut] as Dictionary).get("role", "")) == "tool":
		cut += 1
	var older_slice: Array = []
	for i in range(cut):
		older_slice.append(_api_messages[i])

	var transcript_lines: Array[String] = []
	for msg_var in older_slice:
		if typeof(msg_var) != TYPE_DICTIONARY:
			continue
		var m: Dictionary = msg_var
		var role := str(m.get("role", "user")).to_upper()
		var content_var: Variant = m.get("content", "")
		var body_txt := ""
		if typeof(content_var) == TYPE_ARRAY:
			var t_parts: Array[String] = []
			var img_count := 0
			for p_var in (content_var as Array):
				if typeof(p_var) == TYPE_DICTIONARY:
					var pd: Dictionary = p_var
					if str(pd.get("type", "")) == "image_url":
						img_count += 1
					elif str(pd.get("type", "")) == "text":
						t_parts.append(str(pd.get("text", "")))
			if img_count > 0:
				t_parts.append("[%d image(s) attached]" % img_count)
			body_txt = " ".join(t_parts).strip_edges()
		else:
			body_txt = str(content_var).strip_edges()
			if typeof(m.get("attachments", null)) == TYPE_ARRAY and not (m["attachments"] as Array).is_empty():
				body_txt += " [%d image(s) attached]" % (m["attachments"] as Array).size()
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

	var joined_transcript := "\n\n".join(transcript_lines)
	if joined_transcript.length() > AUTO_COMPACT_MAX_TRANSCRIPT_CHARS:
		joined_transcript = "...[earliest turns omitted]\n\n" + joined_transcript.right(AUTO_COMPACT_MAX_TRANSCRIPT_CHARS)

	var compact_prompt: Array = [
		{
			"role": "system",
			"content": "Create a concise, lossless technical handoff summary of the OLDER part of this Godot 4.8 Android coding chat so work continues with ZERO lost accuracy. Include ONLY factual bullet points: (1) Project/scene state, (2) Files created/edited & exact changes, (3) Errors/bugs still open with exact paths/lines, (4) User constraints/preferences, (5) Decisions made. No fluff.",
		},
		{
			"role": "user",
			"content": "Summarize accurately now:\n\n" + joined_transcript,
		},
	]

	_cancel_requested = false
	_compacting_chat = true
	_testing_connection = false
	_set_busy(true)
	_set_status("Auto-compacting older history to save tokens..." if is_auto else "Compacting chat context to save tokens...", COL_ACCENT)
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
		elif ExaWebToolsRef.is_web_tool(tool_name):
			res_dict = await _run_exa_on_thread_async(tool_name, parsed_args, str(_settings.get("exa_api_key", "")))
		else:
			var pending_snap := _capture_undo_snapshot(tool_name, parsed_args)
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

			if not pending_snap.is_empty():
				var did_ok: bool = bool(res_dict["ok"]) if res_dict.has("ok") else not res_dict.has("error")
				if did_ok:
					var uid := _commit_undo_snapshot(pending_snap)
					tool_entry["undo_id"] = uid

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
	if _compacting_chat:
		_compacting_chat = false
		var resume_send := _pending_send_after_compact
		_pending_send_after_compact = false
		# Only bypass compact and send directly on HTTP errors (e.g. 400/413/429).
		# On network/connection failure (status_code == 0), stop cleanly instead of hammering the dead socket with a bigger payload.
		if resume_send and status_code > 0:
			_set_status("Auto-compact skipped (HTTP %d); sending message..." % status_code, COL_WARN)
			_dispatch_next_llm_turn()
			return
		_set_busy(false)
		var label := "Auto-compact network error: " if resume_send else "Compact failed: "
		_append_notice_card(label + error_message, COL_ERR)
		_set_status("Error (%s): %s" % [_format_duration_ms(_last_turn_worked_ms), error_message.left(100)], COL_ERR)
		_persist_chat()
		return
	if _active_stream_label != null and str(_active_assistant_entry.get("text", "")).is_empty():
		_display_entries.erase(_active_assistant_entry)
		_rebuild_feed()
	_active_stream_label = null
	_active_role_label = null
	_active_thinking_label = null
	_active_thinking_toggle = null
	_set_busy(false)
	var prefix := "HTTP %d — " % status_code if status_code > 0 and not error_message.begins_with("HTTP ") else ""
	_append_notice_card(prefix + error_message, COL_ERR)
	_set_status("Error (%s): %s" % [_format_duration_ms(_last_turn_worked_ms), error_message.left(100)], COL_ERR)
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
				var u_atts: Array = entry.get("attachments", []) if typeof(entry.get("attachments", null)) == TYPE_ARRAY else []
				_append_user_card(str(entry.get("text", "")), u_atts)
			"assistant":
				_append_assistant_card(entry, false)
			"tool":
				_append_tool_card(entry)
			"notice":
				_append_notice_card(str(entry.get("text", "")), Color.from_string(str(entry.get("color", "#d29922")), COL_WARN), false)
	_request_scroll_bottom()


func _append_user_card(text: String, attachments: Array = []) -> void:
	_empty_state.visible = false
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	_messages_vbox.add_child(row)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.size_flags_stretch_ratio = 0.16
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(spacer)

	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_stretch_ratio = 0.84
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	card.add_theme_stylebox_override("panel", _style_box(COL_USER_BG, COL_USER_BORDER, 10, 12, 9, 1))
	row.add_child(card)

	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_PASS
	v.add_theme_constant_override("separation", 6)
	card.add_child(v)

	if not attachments.is_empty():
		var img_flow := HFlowContainer.new()
		img_flow.mouse_filter = Control.MOUSE_FILTER_PASS
		img_flow.add_theme_constant_override("h_separation", 6)
		img_flow.add_theme_constant_override("v_separation", 6)
		v.add_child(img_flow)
		for att_v in attachments:
			if typeof(att_v) != TYPE_DICTIONARY:
				continue
			var ad: Dictionary = att_v
			var thumb := _make_image_thumb_button(ad, Vector2(124, 124))
			img_flow.add_child(thumb)

	if not text.is_empty():
		var is_long := text.length() > USER_CARD_COLLAPSE_CHARS
		var lbl := Label.new()
		lbl.text = (text.left(USER_CARD_PREVIEW_CHARS) + "\n\n... [%d more chars hidden]" % (text.length() - USER_CARD_PREVIEW_CHARS)) if is_long else text
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.add_theme_font_size_override("font_size", 13)
		lbl.add_theme_color_override("font_color", COL_TEXT)
		v.add_child(lbl)
		if is_long:
			var expand_btn := Button.new()
			expand_btn.text = "Show full prompt (%d chars)" % text.length()
			expand_btn.flat = true
			expand_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			expand_btn.mouse_filter = Control.MOUSE_FILTER_PASS
			expand_btn.add_theme_font_size_override("font_size", 11)
			expand_btn.add_theme_color_override("font_color", COL_ACCENT.lightened(0.2))
			var expanded := [false]
			var full_text := text
			expand_btn.pressed.connect(func() -> void:
				if _is_scroll_tap_suppressed():
					return
				expanded[0] = not expanded[0]
				if expanded[0]:
					lbl.text = full_text
					expand_btn.text = "Collapse prompt"
				else:
					lbl.text = full_text.left(USER_CARD_PREVIEW_CHARS) + "\n\n... [%d more chars hidden]" % (full_text.length() - USER_CARD_PREVIEW_CHARS)
					expand_btn.text = "Show full prompt (%d chars)" % full_text.length()
			)
			v.add_child(expand_btn)


func _append_assistant_card(entry: Dictionary, is_live: bool) -> void:
	_empty_state.visible = false
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	card.add_theme_stylebox_override("panel", _style_box(COL_SURFACE, COL_BORDER, 10, 12, 10, 1))
	_messages_vbox.add_child(card)

	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_PASS
	v.add_theme_constant_override("separation", 6)
	card.add_child(v)

	var top_h := HBoxContainer.new()
	top_h.mouse_filter = Control.MOUSE_FILTER_PASS
	v.add_child(top_h)

	var role_lbl := Label.new()
	var card_worked_ms := int(entry.get("worked_ms", 0))
	if is_live and _running_loop:
		role_lbl.text = "AI • %s" % _format_duration_ms(_get_current_turn_elapsed_ms())
	elif card_worked_ms >= 1000:
		role_lbl.text = "AI • %s" % _format_duration_ms(card_worked_ms)
	else:
		role_lbl.text = "AI"
	role_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	role_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	role_lbl.add_theme_font_size_override("font_size", 11)
	role_lbl.add_theme_color_override("font_color", COL_ACCENT)
	top_h.add_child(role_lbl)

	var copy_btn := Button.new()
	copy_btn.text = "Copy"
	copy_btn.flat = true
	copy_btn.mouse_filter = Control.MOUSE_FILTER_PASS
	copy_btn.add_theme_font_size_override("font_size", 11)
	copy_btn.add_theme_color_override("font_color", COL_MUTED)
	copy_btn.pressed.connect(func() -> void:
		if _is_scroll_tap_suppressed():
			return
		DisplayServer.clipboard_set(str(entry.get("text", "")))
		_set_status("Copied message to clipboard.", COL_OK)
	)
	top_h.add_child(copy_btn)

	# Collapsible thinking/reasoning block (for GLM / DeepSeek / Qwen3 models)
	var reasoning := str(entry.get("reasoning", ""))
	var think_btn := Button.new()
	think_btn.text = "Thinking (%d chars) — tap to toggle" % reasoning.length()
	think_btn.visible = not reasoning.is_empty()
	think_btn.mouse_filter = Control.MOUSE_FILTER_PASS
	think_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	think_btn.add_theme_font_size_override("font_size", 11)
	think_btn.add_theme_color_override("font_color", COL_MUTED)
	think_btn.add_theme_stylebox_override("normal", _style_box(COL_SURFACE_ALT, COL_BORDER, 6, 8, 4, 1))
	v.add_child(think_btn)

	var think_lbl := Label.new()
	think_lbl.text = reasoning
	think_lbl.visible = false
	think_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	think_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	think_lbl.add_theme_font_size_override("font_size", 11)
	think_lbl.add_theme_color_override("font_color", COL_MUTED)
	v.add_child(think_lbl)

	think_btn.pressed.connect(func() -> void:
		if _is_scroll_tap_suppressed():
			return
		think_lbl.visible = not think_lbl.visible
	)

	var body_lbl := Label.new()
	body_lbl.text = str(entry.get("text", ""))
	body_lbl.visible = not body_lbl.text.is_empty() or is_live
	body_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body_lbl.add_theme_font_size_override("font_size", 13)
	body_lbl.add_theme_color_override("font_color", COL_TEXT)
	v.add_child(body_lbl)

	if is_live:
		_active_stream_label = body_lbl
		_active_role_label = role_lbl
		_active_thinking_label = think_lbl
		_active_thinking_toggle = think_btn


func _append_tool_card(entry: Dictionary) -> Dictionary:
	_empty_state.visible = false
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	_messages_vbox.add_child(card)

	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_PASS
	v.add_theme_constant_override("separation", 6)
	card.add_child(v)

	var head_h := HBoxContainer.new()
	head_h.mouse_filter = Control.MOUSE_FILTER_PASS
	head_h.add_theme_constant_override("separation", 6)
	v.add_child(head_h)

	var toggle_btn := Button.new()
	toggle_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	toggle_btn.flat = true
	toggle_btn.mouse_filter = Control.MOUSE_FILTER_PASS
	toggle_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toggle_btn.add_theme_font_size_override("font_size", 12)
	head_h.add_child(toggle_btn)

	var undo_btn := _make_chip_button("Undo", Color(0.28, 0.21, 0.09))
	undo_btn.visible = false
	undo_btn.custom_minimum_size = Vector2(58, 28)
	undo_btn.mouse_filter = Control.MOUSE_FILTER_PASS
	undo_btn.add_theme_color_override("font_color", COL_WARN.lightened(0.25))
	head_h.add_child(undo_btn)

	var detail_lbl := Label.new()
	detail_lbl.visible = false
	detail_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	detail_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_lbl.add_theme_font_size_override("font_size", 11)
	detail_lbl.add_theme_color_override("font_color", COL_MUTED)
	v.add_child(detail_lbl)

	toggle_btn.pressed.connect(func() -> void:
		if _is_scroll_tap_suppressed():
			return
		detail_lbl.visible = not detail_lbl.visible
	)

	var refs := {"card": card, "btn": toggle_btn, "undo_btn": undo_btn, "detail": detail_lbl}
	undo_btn.pressed.connect(func() -> void:
		if _is_scroll_tap_suppressed():
			return
		var uid := int(entry.get("undo_id", 0))
		if uid > 0 and _apply_undo_by_id(uid):
			entry["status"] = "undone"
			entry["undo_id"] = 0
			_update_tool_card(refs, entry)
			_persist_chat()
	)
	_update_tool_card(refs, entry)
	return refs


func _update_tool_card(refs: Dictionary, entry: Dictionary) -> void:
	var card: PanelContainer = refs["card"]
	var btn: Button = refs["btn"]
	var undo_btn: Button = refs["undo_btn"]
	var detail: Label = refs["detail"]
	var status := str(entry.get("status", "running"))
	var tname := str(entry.get("name", "tool"))
	var accent := COL_WARN if status == "running" else (COL_OK if status == "ok" else (COL_MUTED if status == "undone" else COL_ERR))
	var tag := "RUN" if status == "running" else ("OK" if status == "ok" else ("UNDONE" if status == "undone" else "ERR"))
	var sb := _style_box(Color(0.094, 0.122, 0.153), accent, 8, 10, 7, 1)
	sb.border_width_left = 3
	sb.border_color = accent
	card.add_theme_stylebox_override("panel", sb)
	var display_name := tname.replace("\r", " ").replace("\n", " ").strip_edges()
	if display_name.length() > 40:
		display_name = display_name.left(37) + "..."
	btn.text = "[%s]  %s" % [tag, display_name]
	btn.add_theme_color_override("font_color", accent.lightened(0.2))
	var uid := int(entry.get("undo_id", 0))
	if undo_btn != null:
		undo_btn.visible = uid > 0 and _has_undo_id(uid)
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
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	card.add_theme_stylebox_override("panel", _style_box(Color(0.11, 0.12, 0.14), color, 8, 10, 8, 1))
	_messages_vbox.add_child(card)
	var lbl := Label.new()
	lbl.text = text
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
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

	body.add_child(_field_label("Exa Web API Key (optional — enables web_search & web_fetch)"))
	var exa_row := HBoxContainer.new()
	exa_row.add_theme_constant_override("separation", 6)
	body.add_child(exa_row)
	_settings_exa_key_input = LineEdit.new()
	_settings_exa_key_input.text = str(_settings.get("exa_api_key", ""))
	_settings_exa_key_input.secret = true
	_settings_exa_key_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_exa_key_input.placeholder_text = "Your Exa key (dashboard.exa.ai) — enables live web browsing"
	exa_row.add_child(_settings_exa_key_input)
	var show_exa_btn := _make_chip_button("Show", COL_SURFACE_ALT)
	show_exa_btn.pressed.connect(func() -> void:
		_settings_exa_key_input.secret = not _settings_exa_key_input.secret
		show_exa_btn.text = "Show" if _settings_exa_key_input.secret else "Hide"
	)
	exa_row.add_child(show_exa_btn)
	var test_exa_btn := _make_chip_button("Test Exa", COL_SURFACE_ALT)
	test_exa_btn.pressed.connect(func() -> void:
		_test_exa_key_async(_settings_exa_key_input.text)
	)
	exa_row.add_child(test_exa_btn)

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
	s_box.add_child(_field_label("Max Tool Steps (0=∞)"))
	_settings_max_steps_spin = SpinBox.new()
	_settings_max_steps_spin.min_value = 0
	_settings_max_steps_spin.max_value = 500
	_settings_max_steps_spin.step = 1
	_settings_max_steps_spin.value = int(_settings.get("max_steps", 25))
	_settings_max_steps_spin.tooltip_text = "Max autonomous tool steps per message (1–500, or 0 for unlimited — use Stop anytime)."
	s_box.add_child(_settings_max_steps_spin)
	num_row.add_child(s_box)

	var img_box := VBoxContainer.new()
	img_box.add_child(_field_label("Max Image px"))
	_settings_img_dim_spin = SpinBox.new()
	_settings_img_dim_spin.min_value = 512
	_settings_img_dim_spin.max_value = 2048
	_settings_img_dim_spin.step = 128
	_settings_img_dim_spin.value = int(_settings.get("image_max_dim", 1280))
	img_box.add_child(_settings_img_dim_spin)
	num_row.add_child(img_box)

	_settings_stream_check = CheckButton.new()
	_settings_stream_check.text = "Stream responses live (SSE)"
	_settings_stream_check.button_pressed = bool(_settings.get("stream", true))
	body.add_child(_settings_stream_check)

	_settings_token_saver_check = CheckButton.new()
	_settings_token_saver_check.text = "Smart Token Saver (prune old tool outputs & stale reads)"
	_settings_token_saver_check.button_pressed = bool(_settings.get("smart_token_saver", true))
	body.add_child(_settings_token_saver_check)

	_settings_auto_compact_check = CheckButton.new()
	_settings_auto_compact_check.text = "Auto-compact long chats (always keeps last 8 msgs)"
	_settings_auto_compact_check.button_pressed = bool(_settings.get("auto_compact", true))
	body.add_child(_settings_auto_compact_check)

	var think_row := HBoxContainer.new()
	think_row.add_theme_constant_override("separation", 10)
	body.add_child(think_row)

	var th_box := VBoxContainer.new()
	th_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	th_box.add_child(_field_label("Thinking Level"))
	_settings_think_opt = OptionButton.new()
	var cur_think := str(_settings.get("thinking_level", "default")).to_lower()
	var sel_think := 0
	for i in range(THINKING_LEVELS.size()):
		var t_item: Dictionary = THINKING_LEVELS[i]
		_settings_think_opt.add_item(str(t_item["label"]))
		if str(t_item["id"]) == cur_think:
			sel_think = i
	_settings_think_opt.selected = sel_think
	th_box.add_child(_settings_think_opt)
	think_row.add_child(th_box)

	var rm_box := VBoxContainer.new()
	rm_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rm_box.add_child(_field_label("Reasoning Param"))
	_settings_reason_mode_opt = OptionButton.new()
	var cur_rmode := str(_settings.get("reasoning_param_mode", "auto")).to_lower()
	var sel_rmode := 0
	for i in range(REASONING_MODES.size()):
		var rm_item: Dictionary = REASONING_MODES[i]
		_settings_reason_mode_opt.add_item(str(rm_item["label"]))
		if str(rm_item["id"]) == cur_rmode:
			sel_rmode = i
	_settings_reason_mode_opt.selected = sel_rmode
	rm_box.add_child(_settings_reason_mode_opt)
	think_row.add_child(rm_box)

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
			"default",
			"none",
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
		if _settings_exa_key_input != null:
			_settings["exa_api_key"] = _settings_exa_key_input.text.strip_edges()
		_settings["model"] = _settings_model_input.text.strip_edges()
		_settings["temperature"] = float(_settings_temp_spin.value)
		_settings["max_tokens"] = int(_settings_max_tok_spin.value)
		_settings["max_steps"] = int(_settings_max_steps_spin.value)
		_settings["stream"] = _settings_stream_check.button_pressed
		_settings["smart_token_saver"] = _settings_token_saver_check.button_pressed
		_settings["auto_compact"] = _settings_auto_compact_check.button_pressed
		_settings["image_max_dim"] = int(_settings_img_dim_spin.value)
		if _settings_think_opt != null and _settings_think_opt.selected >= 0 and _settings_think_opt.selected < THINKING_LEVELS.size():
			_settings["thinking_level"] = str((THINKING_LEVELS[_settings_think_opt.selected] as Dictionary)["id"])
		if _settings_reason_mode_opt != null and _settings_reason_mode_opt.selected >= 0 and _settings_reason_mode_opt.selected < REASONING_MODES.size():
			_settings["reasoning_param_mode"] = str((REASONING_MODES[_settings_reason_mode_opt.selected] as Dictionary)["id"])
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
		var ch_ms := int(ch.get("total_worked_ms", 0))
		var ch_time := (" • %s" % _format_duration_ms(ch_ms)) if ch_ms >= 1000 else ""
		open_btn.text = "%s (%d)%s%s" % [
			str(ch["title"]),
			int(ch["count"]),
			ch_time,
			" • active" if str(ch["id"]) == _chat_id else "",
		]
		open_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		open_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var cid := str(ch["id"])
		open_btn.pressed.connect(func() -> void:
			if _running_loop:
				_on_stop_pressed()
			var loaded := MCPAIStoreRef.load_chat(cid)
			if not loaded.is_empty():
				_chat_id = cid
				_chat_title = str(loaded.get("title", "Chat"))
				_display_entries = (loaded.get("display_entries", []) as Array).duplicate(true)
				_api_messages = (loaded.get("api_messages", []) as Array).duplicate(true)
				_total_worked_ms = maxi(0, int(loaded.get("total_worked_ms", 0)))
				_last_turn_worked_ms = 0
				_turn_started_ms = 0
				_refresh_timer_label()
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

	body.add_child(HSeparator.new())
	body.add_child(_field_label("Android Play Window / Embed Mode (Godot 4.8)"))
	var es: EditorSettings = EditorInterface.get_editor_settings() if _ei == null else _ei.get_editor_settings()
	var es_info_lines: Array[String] = []
	var has_embed_key := false
	var has_android_win_key := false
	if es != null:
		has_embed_key = es.has_setting("run/window_placement/game_embed_mode")
		has_android_win_key = es.has_setting("run/window_placement/android_window")
		if has_embed_key:
			es_info_lines.append("game_embed_mode = %s" % str(es.get_setting("run/window_placement/game_embed_mode")))
		if has_android_win_key:
			es_info_lines.append("android_window = %s" % str(es.get_setting("run/window_placement/android_window")))
	if es_info_lines.is_empty():
		es_info_lines.append("Hidden in this Android build (Godot Android forces Single-Window Mode). Use Editor Settings -> Advanced -> Run -> Window Placement -> Android Window if visible.")
	var es_lbl := Label.new()
	es_lbl.text = "\n".join(es_info_lines)
	es_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	es_lbl.add_theme_font_size_override("font_size", 11)
	es_lbl.add_theme_color_override("font_color", COL_MUTED)
	body.add_child(es_lbl)

	if es != null and (has_embed_key or has_android_win_key):
		var win_btn := _make_chip_button("Apply Recommended Play Window Mode", COL_SURFACE_ALT)
		win_btn.pressed.connect(func() -> void:
			var changed: Array[String] = []
			if has_embed_key:
				es.set_setting("run/window_placement/game_embed_mode", -1)
				changed.append("game_embed_mode = -1 (disabled)")
			if has_android_win_key:
				es.set_setting("run/window_placement/android_window", 1)
				changed.append("android_window = 1 (Same as Editor)")
			es_lbl.text = "Updated: " + ", ".join(changed)
			es_lbl.add_theme_color_override("font_color", COL_OK.lightened(0.2))
		)
		body.add_child(win_btn)

	_refresh_server_badge()


# --- Image Attachments (MEMORY-ONLY, zero disk caching) ---

func _open_attach_image_modal() -> void:
	var body := _open_modal("Attach Image (No Disk Cache)")

	var info := Label.new()
	info.text = "Images are kept in memory only (never saved or cached on your phone). Auto-resized to max %d px to save RAM & tokens." % int(_settings.get("image_max_dim", 1280))
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_theme_font_size_override("font_size", 11)
	info.add_theme_color_override("font_color", COL_MUTED)
	body.add_child(info)

	var remaining := MAX_IMAGES_PER_MESSAGE - _pending_attachments.size()
	if remaining <= 0:
		var lim := Label.new()
		lim.text = "Limit reached (%d images per message). Remove one or send your message first." % MAX_IMAGES_PER_MESSAGE
		lim.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lim.add_theme_color_override("font_color", COL_WARN)
		body.add_child(lim)
		return

	var dev_btn := Button.new()
	dev_btn.text = "Pick from Device / Downloads"
	dev_btn.custom_minimum_size = Vector2(0, 44)
	dev_btn.add_theme_stylebox_override("normal", _style_box(COL_ACCENT, COL_ACCENT, 8, 12, 8, 0))
	dev_btn.add_theme_color_override("font_color", Color.WHITE)
	dev_btn.pressed.connect(func() -> void:
		_close_modal()
		if _img_dialog_fs != null:
			for candidate in ["/storage/emulated/0/Pictures", "/storage/emulated/0/DCIM/Screenshots", "/storage/emulated/0/Download", "/storage/emulated/0"]:
				if DirAccess.dir_exists_absolute(candidate):
					_img_dialog_fs.current_dir = candidate
					break
			_img_dialog_fs.popup_centered_ratio(0.92)
	)
	body.add_child(dev_btn)

	var res_btn := Button.new()
	res_btn.text = "Pick from Project (res://)"
	res_btn.custom_minimum_size = Vector2(0, 44)
	res_btn.add_theme_stylebox_override("normal", _style_box(COL_SURFACE_ALT, COL_BORDER, 8, 12, 8, 1))
	res_btn.add_theme_color_override("font_color", COL_TEXT)
	res_btn.pressed.connect(func() -> void:
		_close_modal()
		if _img_dialog_res != null:
			_img_dialog_res.current_dir = "res://"
			_img_dialog_res.popup_centered_ratio(0.92)
	)
	body.add_child(res_btn)

	var clip_btn := Button.new()
	clip_btn.text = "Paste Image from Clipboard"
	clip_btn.custom_minimum_size = Vector2(0, 44)
	clip_btn.add_theme_stylebox_override("normal", _style_box(COL_SURFACE_ALT, COL_BORDER, 8, 12, 8, 1))
	clip_btn.add_theme_color_override("font_color", COL_TEXT)
	clip_btn.pressed.connect(func() -> void:
		_close_modal()
		_paste_image_from_clipboard()
	)
	body.add_child(clip_btn)

	var tip := Label.new()
	tip.text = "Up to %d images per message (%d left). Supports PNG, JPG, WEBP, BMP. Zero files written to storage." % [MAX_IMAGES_PER_MESSAGE, remaining]
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.add_theme_font_size_override("font_size", 11)
	tip.add_theme_color_override("font_color", COL_MUTED)
	body.add_child(tip)


func _on_images_selected(paths: PackedStringArray) -> void:
	var max_dim := int(_settings.get("image_max_dim", 1280))
	var added := 0
	var errors: Array[String] = []
	for p in paths:
		if _pending_attachments.size() >= MAX_IMAGES_PER_MESSAGE:
			errors.append("Max %d images per message reached." % MAX_IMAGES_PER_MESSAGE)
			break
		var encoded: Dictionary = MCPAIStoreRef.encode_image_from_path(p, max_dim)
		if bool(encoded.get("ok", false)):
			_pending_attachments.append(encoded)
			added += 1
		else:
			errors.append(str(encoded.get("error", "Failed to load image.")))
	_refresh_attachments_strip()
	if added > 0 and errors.is_empty():
		_set_status("Attached %d image(s) in memory (not cached)." % added, COL_OK)
	elif not errors.is_empty():
		_set_status("Image: %s" % errors[0], COL_WARN)


func _paste_image_from_clipboard() -> void:
	if _pending_attachments.size() >= MAX_IMAGES_PER_MESSAGE:
		_set_status("Max %d images per message reached." % MAX_IMAGES_PER_MESSAGE, COL_WARN)
		return
	if not DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		_set_status("Clipboard images are not supported on this display.", COL_WARN)
		return
	if not DisplayServer.clipboard_has_image():
		_set_status("No image found in clipboard.", COL_WARN)
		return
	var img := DisplayServer.clipboard_get_image()
	if img == null or img.is_empty():
		_set_status("Clipboard image was empty.", COL_WARN)
		return
	var encoded: Dictionary = MCPAIStoreRef.encode_image_memory(img, "clipboard", int(_settings.get("image_max_dim", 1280)))
	if bool(encoded.get("ok", false)):
		_pending_attachments.append(encoded)
		_refresh_attachments_strip()
		_set_status("Pasted image (%dx%d) in memory." % [int(encoded.get("width", 0)), int(encoded.get("height", 0))], COL_OK)
	else:
		_set_status(str(encoded.get("error", "Failed to encode clipboard image.")), COL_ERR)


func _refresh_attachments_strip() -> void:
	if _attachments_strip == null or not is_instance_valid(_attachments_strip):
		return
	for ch in _attachments_strip.get_children():
		ch.queue_free()
	var has_any := (not _pending_attachments.is_empty()) or (not _pending_pasted_blocks.is_empty())
	_attachments_strip.visible = has_any
	if _attach_btn != null and is_instance_valid(_attach_btn):
		_attach_btn.text = "+ Img" if _pending_attachments.is_empty() else ("Img (%d)" % _pending_attachments.size())

	for i in range(_pending_attachments.size()):
		var ad: Dictionary = _pending_attachments[i]
		var chip := PanelContainer.new()
		chip.add_theme_stylebox_override("panel", _style_box(COL_SURFACE, COL_BORDER, 8, 6, 6, 1))
		_attachments_strip.add_child(chip)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		chip.add_child(row)

		var thumb := _make_image_thumb_button(ad, Vector2(46, 46))
		row.add_child(thumb)

		var meta_v := VBoxContainer.new()
		meta_v.alignment = BoxContainer.ALIGNMENT_CENTER
		meta_v.add_theme_constant_override("separation", 2)
		row.add_child(meta_v)

		var nm := str(ad.get("name", "image"))
		if nm.length() > 16:
			nm = nm.left(13) + "..."
		var name_lbl := Label.new()
		name_lbl.text = nm
		name_lbl.add_theme_font_size_override("font_size", 11)
		name_lbl.add_theme_color_override("font_color", COL_TEXT)
		meta_v.add_child(name_lbl)

		var kb := int(round(float(int(ad.get("bytes", 0))) / 1024.0))
		var dim_lbl := Label.new()
		dim_lbl.text = "%dx%d • %d KB" % [int(ad.get("width", 0)), int(ad.get("height", 0)), maxi(1, kb)]
		dim_lbl.add_theme_font_size_override("font_size", 10)
		dim_lbl.add_theme_color_override("font_color", COL_MUTED)
		meta_v.add_child(dim_lbl)

		var rm_btn := Button.new()
		rm_btn.text = "x"
		rm_btn.custom_minimum_size = Vector2(26, 26)
		rm_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		rm_btn.add_theme_font_size_override("font_size", 12)
		rm_btn.add_theme_color_override("font_color", COL_ERR.lightened(0.2))
		rm_btn.add_theme_stylebox_override("normal", _style_box(COL_SURFACE_ALT, COL_BORDER, 6, 4, 2, 1))
		var idx := i
		rm_btn.pressed.connect(func() -> void:
			if idx >= 0 and idx < _pending_attachments.size():
				_pending_attachments.remove_at(idx)
				_refresh_attachments_strip()
		)
		row.add_child(rm_btn)

	# Pasted long-prompt chips (keeps Android TextEdit responsive with zero lag/truncation).
	for j in range(_pending_pasted_blocks.size()):
		var blk: Dictionary = _pending_pasted_blocks[j]
		var btxt := str(blk.get("text", ""))
		var bchars := btxt.length()
		var blines := int(blk.get("lines", 1))
		var pchip := PanelContainer.new()
		pchip.add_theme_stylebox_override("panel", _style_box(COL_SURFACE_ALT, COL_ACCENT, 8, 8, 6, 1))
		_attachments_strip.add_child(pchip)

		var prow := HBoxContainer.new()
		prow.add_theme_constant_override("separation", 6)
		pchip.add_child(prow)

		var view_btn := Button.new()
		var chip_snippet := _preview_snippet(btxt, 26)
		if chip_snippet.is_empty():
			view_btn.text = "Pasted text (%d chars, %d lines)" % [bchars, blines]
		else:
			view_btn.text = "Pasted (%dc, %dl): %s" % [bchars, blines, chip_snippet]
		view_btn.flat = true
		view_btn.add_theme_font_size_override("font_size", 11)
		view_btn.add_theme_color_override("font_color", COL_TEXT)
		var pidx := j
		view_btn.pressed.connect(func() -> void:
			_open_pasted_preview_modal(pidx)
		)
		prow.add_child(view_btn)

		var prm_btn := Button.new()
		prm_btn.text = "x"
		prm_btn.custom_minimum_size = Vector2(26, 26)
		prm_btn.add_theme_font_size_override("font_size", 12)
		prm_btn.add_theme_color_override("font_color", COL_ERR.lightened(0.2))
		prm_btn.add_theme_stylebox_override("normal", _style_box(COL_SURFACE, COL_BORDER, 6, 4, 2, 1))
		prm_btn.pressed.connect(func() -> void:
			if pidx >= 0 and pidx < _pending_pasted_blocks.size():
				_pending_pasted_blocks.remove_at(pidx)
				_refresh_attachments_strip()
		)
		prow.add_child(prm_btn)


func _make_image_thumb_button(att: Dictionary, box_size: Vector2) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = box_size
	btn.clip_contents = true
	btn.flat = false
	btn.mouse_filter = Control.MOUSE_FILTER_PASS
	btn.add_theme_stylebox_override("normal", _style_box(Color(0.08, 0.1, 0.13), COL_BORDER, 6, 2, 2, 1))
	btn.add_theme_stylebox_override("hover", _style_box(Color(0.08, 0.1, 0.13), COL_ACCENT, 6, 2, 2, 1))
	btn.tooltip_text = "%s (%dx%d)" % [str(att.get("name", "image")), int(att.get("width", 0)), int(att.get("height", 0))]

	var tex_var: Variant = att.get("texture", null)
	if tex_var is Texture2D:
		var tr := TextureRect.new()
		tr.texture = tex_var as Texture2D
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tr.set_anchors_preset(Control.PRESET_FULL_RECT)
		btn.add_child(tr)
	else:
		btn.text = "Sent\n%dx%d" % [int(att.get("width", 0)), int(att.get("height", 0))]
		btn.add_theme_font_size_override("font_size", 10)
		btn.add_theme_color_override("font_color", COL_MUTED)

	var att_copy := att.duplicate(false)
	btn.pressed.connect(func() -> void:
		if _is_scroll_tap_suppressed():
			return
		_open_image_preview_modal(att_copy)
	)
	return btn


func _open_image_preview_modal(att: Dictionary) -> void:
	var title_txt := str(att.get("name", "Image Preview"))
	var body := _open_modal(title_txt)

	var kb := int(round(float(int(att.get("bytes", 0))) / 1024.0))
	var meta := Label.new()
	meta.text = "%dx%d px  •  %s  •  ~%d KB  (in memory only — not cached)" % [
		int(att.get("width", 0)),
		int(att.get("height", 0)),
		str(att.get("mime", "image/jpeg")),
		maxi(1, kb),
	]
	meta.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	meta.add_theme_font_size_override("font_size", 11)
	meta.add_theme_color_override("font_color", COL_MUTED)
	body.add_child(meta)

	var tex_var: Variant = att.get("texture", null)
	if tex_var is Texture2D:
		var tr := TextureRect.new()
		tr.texture = tex_var as Texture2D
		tr.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.custom_minimum_size = Vector2(0, 320)
		tr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		body.add_child(tr)
	else:
		var err_lbl := Label.new()
		err_lbl.text = "Image was sent in an earlier session and was not cached to disk to save storage."
		err_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		err_lbl.add_theme_color_override("font_color", COL_MUTED)
		body.add_child(err_lbl)


# --- Touch Tap Helper ---

func _is_scroll_tap_suppressed() -> bool:
	return _touch_dragging or Time.get_ticks_msec() < _suppress_card_tap_until_ms


# --- Thinking Level Picker & Safe Long-Prompt Paste ---

func _thinking_chip_label() -> String:
	var cur := str(_settings.get("thinking_level", "default")).to_lower()
	for t_item in THINKING_LEVELS:
		if str((t_item as Dictionary)["id"]) == cur:
			return str((t_item as Dictionary)["chip"])
	return "Think: Auto"


func _refresh_think_badge() -> void:
	if _think_btn == null or not is_instance_valid(_think_btn):
		return
	var cur := str(_settings.get("thinking_level", "default")).to_lower()
	_think_btn.text = _thinking_chip_label()
	if cur != "default" and cur != "off":
		_think_btn.add_theme_stylebox_override("normal", _style_box(Color(0.14, 0.23, 0.34), COL_ACCENT, 7, 10, 6, 1))
		_think_btn.add_theme_color_override("font_color", COL_TEXT)
	else:
		_think_btn.add_theme_stylebox_override("normal", _style_box(COL_SURFACE, COL_BORDER, 7, 10, 6, 1))
		_think_btn.add_theme_color_override("font_color", COL_MUTED if cur == "off" else COL_TEXT)


func _open_thinking_modal() -> void:
	var body := _open_modal("Thinking / Reasoning Level")
	var info := Label.new()
	info.text = "Applies to thinking models (OpenAI, OpenRouter, NanoGPT, Gemini, Qwen, GLM, DeepSeek). If a model rejects the parameter, it automatically retries without it."
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_theme_font_size_override("font_size", 11)
	info.add_theme_color_override("font_color", COL_MUTED)
	body.add_child(info)

	var cur := str(_settings.get("thinking_level", "default")).to_lower()
	for t_item in THINKING_LEVELS:
		var td: Dictionary = t_item
		var tid := str(td["id"])
		var btn := Button.new()
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.custom_minimum_size = Vector2(0, 44)
		var mark := "● " if tid == cur else "   "
		btn.text = "%s%s — %s" % [mark, str(td["label"]), str(td["desc"])]
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn.add_theme_font_size_override("font_size", 12)
		btn.add_theme_stylebox_override(
			"normal",
			_style_box(Color(0.14, 0.23, 0.34) if tid == cur else COL_SURFACE_ALT, COL_ACCENT if tid == cur else COL_BORDER, 8, 10, 8, 1)
		)
		btn.add_theme_color_override("font_color", COL_TEXT)
		btn.pressed.connect(func() -> void:
			_settings["thinking_level"] = tid
			MCPAIStoreRef.save_settings(_settings)
			_refresh_think_badge()
			_close_modal()
			_set_status("Thinking level set to: %s" % str(td["label"]), COL_OK)
		)
		body.add_child(btn)


func _has_control_bytes(text: String) -> bool:
	var bytes := text.to_utf8_buffer()
	for b in bytes:
		if (b < 32 and b != 9 and b != 10) or b == 127:
			return true
	return false


func _has_invisible_formatting_chars(text: String) -> bool:
	for inv in ["\ufeff", "\u200b", "\u200c", "\u200d", "\u2060", "\ufffc", "\u00a0"]:
		if text.contains(inv):
			return true
	return false


func _preview_snippet(text: String, max_len: int = 32) -> String:
	var one_line := text.replace("\n", " ").replace("\t", " ").strip_edges()
	while one_line.contains("  "):
		one_line = one_line.replace("  ", " ")
	if one_line.length() <= max_len:
		return one_line
	return one_line.left(max_len).strip_edges() + "..."


func _sanitize_prompt_text(raw: String) -> String:
	if raw.is_empty():
		return ""
	var clean := raw.replace("\r\n", "\n").replace("\r", "\n")
	# Strip invisible formatting/object-replacement chars injected by browsers or Android Spannables.
	for inv in ["\ufeff", "\u200b", "\u200c", "\u200d", "\u2060", "\ufffc"]:
		if clean.contains(inv):
			clean = clean.replace(inv, "")
	if clean.contains("\u00a0"):
		clean = clean.replace("\u00a0", " ")
	# Drop non-printable ASCII control bytes (keep tab=9, newline=10) via PackedByteArray.
	# Never call char(0) — Godot 4.8 rejects char(0) at parse time.
	var bytes := clean.to_utf8_buffer()
	var needs_filter := false
	for b in bytes:
		if (b < 32 and b != 9 and b != 10) or b == 127:
			needs_filter = true
			break
	if needs_filter:
		var filtered := PackedByteArray()
		for b in bytes:
			if (b >= 32 and b != 127) or b == 9 or b == 10:
				filtered.append(b)
		clean = filtered.get_string_from_utf8()
	return clean


func _update_input_wrap_mode(text: String) -> void:
	if _input_edit == null:
		return
	var should_disable_wrap := text.length() > WRAP_DISABLE_CHAR_LIMIT
	if not should_disable_wrap and text.length() > WRAP_DISABLE_LINE_LIMIT:
		for line in text.split("\n"):
			if line.length() > WRAP_DISABLE_LINE_LIMIT:
				should_disable_wrap = true
				break
	var target_mode := TextEdit.LINE_WRAPPING_NONE if should_disable_wrap else TextEdit.LINE_WRAPPING_BOUNDARY
	if _input_edit.wrap_mode != target_mode:
		_input_edit.wrap_mode = target_mode


func _set_input_text_safe(text: String, drop_focus: bool = false) -> void:
	if _input_edit == null:
		return
	var clean := _sanitize_prompt_text(text)
	_updating_input_programmatically = true
	if drop_focus:
		if _input_edit.has_ime_text():
			_input_edit.cancel_ime()
		if _input_edit.has_focus():
			_input_edit.release_focus()
		_input_edit.clear()
	_update_input_wrap_mode(clean)
	_input_edit.text = clean
	_last_input_text_len = clean.length()
	_updating_input_programmatically = false


func _add_pasted_block(raw_text: String) -> void:
	var clean := _sanitize_prompt_text(raw_text)
	if clean.strip_edges().is_empty():
		return
	var line_count := clean.count("\n") + 1
	_pending_pasted_blocks.append({
		"text": clean,
		"lines": line_count,
	})
	_refresh_attachments_strip()


func _on_paste_prompt_pressed() -> void:
	var raw_clip := DisplayServer.clipboard_get()
	var clip := _sanitize_prompt_text(raw_clip)
	if clip.strip_edges().is_empty():
		_set_status("Clipboard is empty.", COL_WARN)
		return
	var bad_utf8 := clip.count("\ufffd")
	var snippet := _preview_snippet(clip, 34)
	if clip.length() >= PASTE_CHIP_AUTO_FOLD_CHARS or clip.count("\n") >= (PASTE_CHIP_AUTO_FOLD_LINES - 1) or bad_utf8 >= 3:
		_add_pasted_block(clip)
		if bad_utf8 >= 3:
			_set_status("Clipboard had %d unreadable chars — tap the chip to inspect." % bad_utf8, COL_WARN)
		else:
			_set_status("Pasted %d chars safely: \"%s\" — tap chip to preview or Send." % [clip.length(), snippet], COL_OK)
		return
	if _input_edit == null:
		return
	var cur := _sanitize_prompt_text(_input_edit.text)
	var joined := (cur + clip) if cur.is_empty() or cur.ends_with("\n") or cur.ends_with(" ") else (cur + "\n" + clip)
	if joined.length() >= PASTE_CHIP_AUTO_FOLD_CHARS or joined.count("\n") >= (PASTE_CHIP_AUTO_FOLD_LINES - 1):
		_add_pasted_block(joined)
		_set_input_text_safe("", true)
		_set_status("Combined prompt (%d chars) folded into chip: \"%s\"" % [joined.length(), _preview_snippet(joined, 34)], COL_OK)
		return
	_set_input_text_safe(joined, true)
	var last_line := maxi(0, _input_edit.get_line_count() - 1)
	_input_edit.set_caret_line(last_line)
	_input_edit.set_caret_column(_input_edit.get_line(last_line).length())
	if not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		_input_edit.grab_focus()
	_set_status("Pasted %d chars: \"%s\"" % [clip.length(), snippet], COL_OK)


func _open_pasted_preview_modal(idx: int) -> void:
	if idx < 0 or idx >= _pending_pasted_blocks.size():
		return
	var blk: Dictionary = _pending_pasted_blocks[idx]
	var full_txt := str(blk.get("text", ""))
	var body := _open_modal("Pasted Prompt (%d chars)" % full_txt.length())
	var note := Label.new()
	note.text = "Stored safely outside the main input box so Android keyboards can't scramble or freeze it. Full text is sent verbatim when you tap Send."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", 11)
	note.add_theme_color_override("font_color", COL_MUTED)
	body.add_child(note)

	var preview_panel := PanelContainer.new()
	preview_panel.custom_minimum_size = Vector2(0, 240)
	preview_panel.add_theme_stylebox_override("panel", _style_box(COL_SURFACE, COL_BORDER, 8, 10, 10, 1))
	body.add_child(preview_panel)

	var preview_scroll := ScrollContainer.new()
	preview_scroll.custom_minimum_size = Vector2(0, 220)
	preview_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	preview_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_panel.add_child(preview_scroll)

	var preview_lbl := Label.new()
	var show_limit := 16000
	preview_lbl.text = (full_txt.left(show_limit) + "\n\n... [preview capped; all %d chars will still be sent]" % full_txt.length()) if full_txt.length() > show_limit else full_txt
	preview_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	preview_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_lbl.add_theme_font_size_override("font_size", 12)
	preview_lbl.add_theme_color_override("font_color", COL_TEXT)
	preview_scroll.add_child(preview_lbl)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	body.add_child(actions)

	var copy_btn := _make_chip_button("Copy Clean", COL_SURFACE_ALT)
	copy_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy_btn.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(full_txt)
		_set_status("Copied clean text (%d chars) to clipboard." % full_txt.length(), COL_OK)
	)
	actions.add_child(copy_btn)

	var rm_btn := _make_chip_button("Remove Pasted Text", Color(0.28, 0.14, 0.15))
	rm_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rm_btn.add_theme_color_override("font_color", COL_ERR.lightened(0.25))
	rm_btn.pressed.connect(func() -> void:
		if idx >= 0 and idx < _pending_pasted_blocks.size():
			_pending_pasted_blocks.remove_at(idx)
			_refresh_attachments_strip()
		_close_modal()
	)
	actions.add_child(rm_btn)


# --- @file Mentions ---

func _on_input_text_changed() -> void:
	if _input_edit == null or _updating_input_programmatically:
		return
	var cur := _input_edit.text
	var cur_len := cur.length()
	var delta := cur_len - _last_input_text_len

	# Fold medium/large direct pastes immediately out of TextEdit to avoid Android
	# keyboard event-pool scrambling ("rubbish text") and TextServer ANRs/freezes.
	if delta >= INPUT_LARGE_INSERT_DELTA or cur_len > INPUT_AUTO_FOLD_CHARS:
		var clean_fold := _sanitize_prompt_text(cur)
		_add_pasted_block(clean_fold)
		_set_input_text_safe("", true)
		_set_status("Direct paste (%d chars) folded into chip: \"%s\" — tip: use Paste button for cleanest copy." % [clean_fold.length(), _preview_snippet(clean_fold, 28)], COL_OK)
		return

	# Never mutate _input_edit.text while Android IME has an active composing range
	# (otherwise Gboard/Samsung Keyboard replays stale text and scrambles words).
	if _input_edit.has_ime_text():
		return

	# Strip carriage returns, invisible formatting chars, and control bytes (never char(0)).
	if cur.contains("\r") or _has_invisible_formatting_chars(cur) or _has_control_bytes(cur):
		var clean := _sanitize_prompt_text(cur)
		_set_input_text_safe(clean, true)
		cur = clean
		cur_len = clean.length()

	_update_input_wrap_mode(cur)

	if cur_len == _last_input_text_len + 1:
		var col := _input_edit.get_caret_column()
		var line_idx := _input_edit.get_caret_line()
		var line_txt := _input_edit.get_line(line_idx)
		if col > 0 and col <= line_txt.length() and line_txt[col - 1] == "@":
			var prev_ok := col == 1 or line_txt[col - 2] in [" ", "\t", "\n", "(", "["]
			if prev_ok:
				_last_input_text_len = cur_len
				_open_file_mention_modal(true)
				return
	_last_input_text_len = cur_len


func _collect_project_files(dir_path: String, out: Array[String], limit: int = 300) -> void:
	if out.size() >= limit:
		return
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	d.list_dir_begin()
	var fname := d.get_next()
	while not fname.is_empty() and out.size() < limit:
		if fname.begins_with("."):
			fname = d.get_next()
			continue
		var full := dir_path.path_join(fname)
		if d.current_is_dir():
			if fname in ["addons", ".godot", ".git", "node_modules"]:
				fname = d.get_next()
				continue
			_collect_project_files(full, out, limit)
		else:
			var ext := fname.get_extension().to_lower()
			if ext in ["gd", "tscn", "tres", "gdshader", "cfg", "json", "md", "txt", "svg", "png", "jpg", "webp"]:
				out.append(full)
		fname = d.get_next()
	d.list_dir_end()


func _open_file_mention_modal(strip_trailing_at: bool = false) -> void:
	var body := _open_modal("Mention Project File (@file)")
	_cached_project_files.clear()
	_collect_project_files("res://", _cached_project_files, 300)
	_cached_project_files.sort()

	_file_search_edit = LineEdit.new()
	_file_search_edit.placeholder_text = "Filter files (e.g. player, hud, main.tscn)..."
	body.add_child(_file_search_edit)

	_file_list_vbox = VBoxContainer.new()
	_file_list_vbox.add_theme_constant_override("separation", 4)
	body.add_child(_file_list_vbox)

	_file_search_edit.text_changed.connect(func(q: String) -> void:
		_populate_file_mention_list(q, strip_trailing_at)
	)
	_populate_file_mention_list("", strip_trailing_at)


func _populate_file_mention_list(query: String, strip_trailing_at: bool) -> void:
	if _file_list_vbox == null or not is_instance_valid(_file_list_vbox):
		return
	for ch in _file_list_vbox.get_children():
		ch.queue_free()
	var q := query.strip_edges().to_lower()
	var shown := 0
	for p in _cached_project_files:
		if not q.is_empty() and not p.to_lower().contains(q):
			continue
		var btn := Button.new()
		btn.text = p
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.custom_minimum_size = Vector2(0, 36)
		btn.add_theme_font_size_override("font_size", 12)
		btn.add_theme_color_override("font_color", COL_TEXT)
		btn.add_theme_stylebox_override("normal", _style_box(COL_SURFACE, COL_BORDER, 6, 10, 6, 1))
		var file_path := p
		btn.pressed.connect(func() -> void:
			_insert_file_mention(file_path, strip_trailing_at)
			_close_modal()
		)
		_file_list_vbox.add_child(btn)
		shown += 1
		if shown >= 60:
			break
	if shown == 0:
		var empty := Label.new()
		empty.text = "No matching project files found."
		empty.add_theme_color_override("font_color", COL_MUTED)
		_file_list_vbox.add_child(empty)


func _insert_file_mention(path: String, strip_trailing_at: bool) -> void:
	if _input_edit == null:
		return
	var token := "@%s " % path
	var cur := _input_edit.text
	if strip_trailing_at and cur.ends_with("@"):
		_input_edit.text = cur.left(cur.length() - 1) + token
	elif cur.is_empty() or cur.ends_with(" ") or cur.ends_with("\n"):
		_input_edit.text = cur + token
	else:
		_input_edit.text = cur + " " + token
	_last_input_text_len = _input_edit.text.length()
	_input_edit.grab_focus()


# --- Error Quick-Fix Chip ---

func _on_fix_error_chip_pressed() -> void:
	if _running_loop:
		_set_status("Wait for the current turn to finish first.", COL_WARN)
		return
	if _dispatcher == null:
		_set_status("Tool dispatcher unavailable.", COL_ERR)
		return

	_set_status("Scanning project & logs for errors...", COL_ACCENT)
	var findings: Array[String] = []

	var vp: Dictionary = _dispatcher.call_tool_direct("validate_project", {})
	if bool(vp.get("ok", false)):
		var errs_v: Variant = vp.get("errors", vp.get("issues", []))
		if typeof(errs_v) == TYPE_ARRAY and not (errs_v as Array).is_empty():
			findings.append("validate_project errors:\n" + JSON.stringify(errs_v).left(2000))
	elif vp.has("error"):
		findings.append("validate_project reported: " + str(vp.get("error", "")))

	var ed_log: Dictionary = _dispatcher.call_tool_direct("get_editor_log", {"level": "errors_and_warnings", "max_lines": 40})
	if bool(ed_log.get("ok", false)):
		var ed_lines_v: Variant = ed_log.get("lines", [])
		if typeof(ed_lines_v) == TYPE_ARRAY and not (ed_lines_v as Array).is_empty():
			var ed_joined := "\n".join(PackedStringArray(ed_lines_v))
			findings.append("get_editor_log (errors & warnings):\n" + ed_joined.left(2200))

	var go: Dictionary = _dispatcher.call_tool_direct("get_game_output", {"level": "errors_and_warnings", "max_lines": 40})
	if bool(go.get("ok", false)):
		var go_lines_v: Variant = go.get("lines", [])
		if typeof(go_lines_v) == TYPE_ARRAY and not (go_lines_v as Array).is_empty():
			var go_joined := "\n".join(PackedStringArray(go_lines_v))
			findings.append("get_game_output (errors & warnings):\n" + go_joined.left(2000))
		else:
			var go_entries_v: Variant = go.get("entries", [])
			if typeof(go_entries_v) == TYPE_ARRAY and not (go_entries_v as Array).is_empty():
				findings.append("get_game_output:\n" + JSON.stringify(go_entries_v).left(2000))

	if _ei != null:
		var se := _ei.get_script_editor()
		if se != null:
			var cur_script := se.get_current_script()
			if cur_script != null and not cur_script.resource_path.is_empty():
				var vs: Dictionary = _dispatcher.call_tool_direct("validate_gdscript", {"script_path": cur_script.resource_path})
				if vs.has("valid") and not bool(vs.get("valid", true)):
					findings.append("Active script %s validation:\n%s" % [cur_script.resource_path, JSON.stringify(vs).left(1200)])

	if findings.is_empty():
		_set_status("No errors detected right now!", COL_OK)
		_append_notice_card("Error scan finished: no parse or project errors detected.", COL_OK)
		return

	_set_input_text_safe("Please inspect and fix these Godot errors:\n\n" + "\n\n".join(findings), true)
	_on_send_pressed()


# --- One-Tap File Undo ---

func _undo_target_path_for_tool(tool_name: String, args: Dictionary) -> String:
	if not (tool_name in ["write_file", "edit_file", "write_script", "patch_script", "save_scene", "create_scene"]):
		return ""
	for k in ["script_path", "path", "scene_path"]:
		var v := str(args.get(k, "")).strip_edges()
		if not v.is_empty():
			return v
	if tool_name == "save_scene" and _ei != null:
		var root := _ei.get_edited_scene_root()
		if root != null and not root.scene_file_path.is_empty():
			return root.scene_file_path
	return ""


func _capture_undo_snapshot(tool_name: String, args: Dictionary) -> Dictionary:
	var target := _undo_target_path_for_tool(tool_name, args)
	if target.is_empty():
		return {}
	var existed := FileAccess.file_exists(target)
	var content := PackedByteArray()
	if existed:
		content = FileAccess.get_file_as_bytes(target)
	return {
		"tool": tool_name,
		"path": target,
		"existed": existed,
		"bytes": content,
	}


func _commit_undo_snapshot(snap: Dictionary) -> int:
	var uid := _undo_next_id
	_undo_next_id += 1
	snap["id"] = uid
	_undo_stack.append(snap)
	while _undo_stack.size() > MAX_UNDO_SNAPSHOTS:
		_undo_stack.pop_front()
	_refresh_undo_button()
	return uid


func _has_undo_id(uid: int) -> bool:
	for s in _undo_stack:
		if int(s.get("id", 0)) == uid:
			return true
	return false


func _refresh_undo_button() -> void:
	if _undo_header_btn == null or not is_instance_valid(_undo_header_btn):
		return
	_undo_header_btn.visible = not _undo_stack.is_empty()
	_undo_header_btn.text = "Undo (%d)" % _undo_stack.size()


func _undo_latest_snapshot() -> void:
	if _undo_stack.is_empty():
		return
	var snap: Dictionary = _undo_stack[_undo_stack.size() - 1]
	_apply_undo_by_id(int(snap.get("id", 0)))


func _apply_undo_by_id(uid: int) -> bool:
	var found_idx := -1
	for i in range(_undo_stack.size()):
		if int(_undo_stack[i].get("id", 0)) == uid:
			found_idx = i
			break
	if found_idx == -1:
		return false
	var snap: Dictionary = _undo_stack[found_idx]
	var target := str(snap.get("path", ""))
	var existed := bool(snap.get("existed", false))
	var ok := false
	if existed:
		var f := FileAccess.open(target, FileAccess.WRITE)
		if f != null:
			f.store_buffer(snap["bytes"] as PackedByteArray)
			f.close()
			ok = true
	else:
		if FileAccess.file_exists(target):
			ok = DirAccess.remove_absolute(ProjectSettings.globalize_path(target)) == OK
		else:
			ok = true

	if not ok:
		_set_status("Undo failed for %s" % target, COL_ERR)
		return false

	_undo_stack.remove_at(found_idx)
	_refresh_undo_button()
	if _ei != null:
		var se := _ei.get_script_editor()
		if se != null and se.has_method("reload_open_files"):
			se.call("reload_open_files")
		var rfs := _ei.get_resource_filesystem()
		if rfs != null:
			rfs.scan()
	var msg := "Undid %s on %s." % [str(snap.get("tool", "edit")), target]
	_append_notice_card(msg, COL_WARN)
	_set_status(msg, COL_OK)
	return true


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
