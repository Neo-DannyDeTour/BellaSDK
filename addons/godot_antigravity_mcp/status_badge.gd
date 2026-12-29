@tool
extends PanelContainer

## Godot Antigravity MCP v3.2.0 — Google Material 3 Dark Control Center & Animated Toolbar Pill
## Features:
## - Google Material 3 dark surface elevation, rounded card system, segmented pill navigation
## - Live 3-column WebSocket / Runtime / Android ADB telemetry cards
## - Auto-detected Antigravity Hero Banner with 1-Click Plugin Setup & Launch Antigravity CTA
## - Dedicated Folders Hub: 1-Click OS File Explorer & Copy Path buttons for all 8 MCP directories
## - Pixel-accurate HiDPI & multi-window first-click PopupPanel clamping (zero overflow)

const AntigravitySetup = preload("core/antigravity_setup.gd")

signal restart_requested
signal clear_errors_requested
signal clear_log_requested
signal rescan_requested
signal push_context_requested(note: String)
signal settings_changed(patch: Dictionary)
signal regenerate_token_requested
signal clear_token_requested
signal setup_antigravity_requested
signal launch_antigravity_requested
signal open_directory_requested(dir_label: String, dir_path: String, create_if_missing: bool)

# --- Google Material 3 / Antigravity Dark Palette ---
const C_CANVAS := Color(0.063, 0.075, 0.102, 0.99)         # #10131A
const C_CANVAS_BORDER := Color(0.165, 0.200, 0.275, 1.0)   # #2A3346
const C_CARD := Color(0.094, 0.110, 0.145, 1.0)            # #181C25
const C_CARD_BORDER := Color(0.149, 0.176, 0.235, 1.0)     # #262D3C
const C_TRACK := Color(0.047, 0.059, 0.082, 1.0)           # #0C0F15
const C_TILE := Color(0.114, 0.137, 0.184, 1.0)            # #1D232F
const C_TILE_HOVER := Color(0.149, 0.180, 0.243, 1.0)      # #262E3E
const C_CONSOLE := Color(0.043, 0.055, 0.078, 1.0)         # #0B0E14

const C_BLUE := Color(0.259, 0.522, 0.957, 1.0)            # #4285F4 (Google Blue)
const C_BLUE_HOVER := Color(0.345, 0.580, 0.969, 1.0)      # #5894F7
const C_BLUE_TEXT := Color(0.541, 0.706, 0.973, 1.0)       # #8AB4F8
const C_BLUE_TONAL := Color(0.114, 0.184, 0.314, 1.0)      # #1D2F50
const C_BLUE_TONAL_H := Color(0.149, 0.235, 0.396, 1.0)    # #263C65

const C_GREEN := Color(0.204, 0.659, 0.325, 1.0)           # #34A853
const C_GREEN_TEXT := Color(0.427, 0.835, 0.549, 1.0)      # #6DD58C
const C_GREEN_TONAL := Color(0.071, 0.173, 0.118, 1.0)     # #122C1E
const C_GREEN_BORDER := Color(0.180, 0.545, 0.314, 0.9)

const C_AMBER := Color(0.984, 0.737, 0.016, 1.0)           # #FBBC04
const C_AMBER_TEXT := Color(0.992, 0.839, 0.388, 1.0)      # #FDD663
const C_AMBER_TONAL := Color(0.196, 0.145, 0.055, 1.0)     # #32250E

const C_RED := Color(0.918, 0.263, 0.208, 1.0)             # #EA4335
const C_RED_TEXT := Color(0.949, 0.545, 0.510, 1.0)        # #F28B82
const C_RED_TONAL := Color(0.204, 0.075, 0.086, 1.0)       # #341316

const C_VIOLET := Color(0.773, 0.541, 0.976, 1.0)          # #C58AF9

const C_TEXT := Color(0.929, 0.941, 0.957, 1.0)            # #EDF0F4
const C_TEXT_MUTED := Color(0.604, 0.643, 0.710, 1.0)      # #9AA4B5
const C_TEXT_DIM := Color(0.451, 0.494, 0.573, 1.0)        # #737E92


class _PulseDot extends Control:
	var dot_color: Color = Color(0.918, 0.263, 0.208, 1.0)
	var flash_color: Color = Color(0.259, 0.522, 0.957, 1.0)
	var phase: float = 0.0
	var flash_amount: float = 0.0
	var is_alert: bool = false

	func _init() -> void:
		custom_minimum_size = Vector2(14, 14)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var center := size * 0.5
		var pulse := 0.5 + 0.5 * sin(phase)
		var ring_radius := 4.4 + pulse * (3.0 if is_alert else 2.2) + flash_amount * 2.2
		var ring_alpha := (0.42 - pulse * 0.28) if is_alert else (0.34 - pulse * 0.22)
		var base_col := dot_color.lerp(flash_color, flash_amount * 0.75)

		draw_arc(center, ring_radius, 0.0, TAU, 24, Color(base_col.r, base_col.g, base_col.b, clampf(ring_alpha + flash_amount * 0.35, 0.06, 0.82)), 1.6, true)
		draw_circle(center, 3.8 + flash_amount * 0.8, base_col)
		draw_circle(center + Vector2(-1.0, -1.0), 1.1, Color(1.0, 1.0, 1.0, 0.65))


class _BrandMark extends Control:
	func _init() -> void:
		custom_minimum_size = Vector2(26, 26)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.48
		draw_circle(c, r, Color(0.114, 0.184, 0.314, 1.0))
		draw_arc(c, r - 0.8, 0.0, TAU, 32, Color(0.345, 0.580, 0.969, 0.85), 1.4, true)
		# Crisp Antigravity "A" chevron
		var apex := Vector2(c.x, c.y - r * 0.52)
		var bl := Vector2(c.x - r * 0.44, c.y + r * 0.44)
		var br := Vector2(c.x + r * 0.44, c.y + r * 0.44)
		draw_line(bl, apex, Color(0.541, 0.706, 0.973, 1.0), 2.2, true)
		draw_line(apex, br, Color(0.427, 0.835, 0.549, 1.0), 2.2, true)
		draw_line(Vector2(c.x - r * 0.22, c.y + r * 0.12), Vector2(c.x + r * 0.22, c.y + r * 0.12), Color(0.773, 0.541, 0.976, 0.95), 1.8, true)


var _i18n: RefCounted = null
var _brand_title: String = "Godot Antigravity MCP"
var _brand_version: String = "3.2.0"
var _addon_dir: String = "res://addons/godot_antigravity_mcp"

# Toolbar pill
var _style: StyleBoxFlat
var _dot: _PulseDot
var _label: Label
var _chevron: Label
var _hovered: bool = false

# Popup chrome & navigation
var _popup: PopupPanel
var _popup_title_label: Label
var _version_pill_label: Label
var _status_pill_panel: PanelContainer
var _status_pill_label: Label
var _lang_quick_btn: Button
var _nav_buttons: Array[Button] = []
var _views: Array[Control] = []
var _active_tab: int = 0

# Overview view
var _m_ws_title: Label
var _m_ws_val: Label
var _m_ws_sub: Label
var _m_rt_title: Label
var _m_rt_val: Label
var _m_rt_sub: Label
var _m_adb_title: Label
var _m_adb_val: Label
var _m_adb_sub: Label

var _hero_card: PanelContainer
var _hero_title: Label
var _hero_sub: Label
var _hero_launch_btn: Button
var _hero_setup_btn: Button

var _note_title: Label
var _note_input: LineEdit
var _send_note_btn: Button
var _push_ctx_btn: Button
var _scene_strip_label: Label
var _restart_btn: Button
var _rescan_btn: Button
var _clear_err_btn: Button

# Events view
var _filter_buttons: Dictionary = {}
var _event_filter_mode: String = "all"
var _clear_log_btn: Button
var _events_label: RichTextLabel

# Folders view
var _folders_intro_label: Label
var _folders_grid: GridContainer
var _folder_cards_built_sig: String = ""

# Settings view
var _sec_agy_title: Label
var _sec_agy_status: Label
var _setup_agy_btn: Button
var _launch_agy_cfg_btn: Button
var _copy_cfg_btn: Button
var _sec_bridge_title: Label
var _chk_eval: CheckBox
var _chk_readonly: CheckBox
var _chk_http: CheckBox
var _chk_runtime: CheckBox
var _lbl_ws_port: Label
var _lbl_http_port: Label
var _lbl_language: Label
var _lbl_token: Label
var _ws_port_spin: SpinBox
var _http_port_spin: SpinBox
var _lang_opt: OptionButton
var _token_display: LineEdit
var _copy_tok_btn: Button
var _regen_tok_btn: Button
var _clear_tok_btn: Button

# Toast snackbar
var _toast_panel: PanelContainer
var _toast_label: Label
var _toast_timer: float = 0.0

var _syncing_ui: bool = false
var _state_mode: String = "disconnected"
var _phase: float = 0.0
var _flash: float = 0.0
var _flash_color: Color = C_BLUE
var _last_state: Dictionary = {}


func _init() -> void:
	name = "GodotAntigravityBadge"
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	mouse_filter = Control.MOUSE_FILTER_STOP
	size_flags_vertical = Control.SIZE_SHRINK_CENTER

	_style = _make_box(C_RED_TONAL, C_RED, 999, 1, 10, 4)
	add_theme_stylebox_override("panel", _style)

	var hbox := HBoxContainer.new()
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_theme_constant_override("separation", 7)
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hbox)

	_dot = _PulseDot.new()
	hbox.add_child(_dot)

	_label = Label.new()
	_label.text = "Antigravity · Offline"
	_label.add_theme_font_size_override("font_size", 12)
	_label.add_theme_color_override("font_color", C_TEXT)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(_label)

	_chevron = Label.new()
	_chevron.text = "▾"
	_chevron.add_theme_font_size_override("font_size", 11)
	_chevron.add_theme_color_override("font_color", C_TEXT_MUTED)
	_chevron.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(_chevron)

	mouse_entered.connect(func() -> void: _hovered = true)
	mouse_exited.connect(func() -> void: _hovered = false)

	_build_popup()


func configure(i18n_ref: RefCounted, title_text: String, version_text: String, addon_dir_res: String) -> void:
	_i18n = i18n_ref
	_brand_title = title_text
	_brand_version = version_text
	_addon_dir = addon_dir_res
	if _popup_title_label != null:
		_popup_title_label.text = _brand_title
	if _version_pill_label != null:
		_version_pill_label.text = "v" + _brand_version
	_apply_locale()


func _t(key: String, args: Array = []) -> String:
	if _i18n != null:
		return String(_i18n.t(key, args))
	return key


# --- Material 3 Style Helpers ---

func _make_box(bg: Color, border: Color, radius: int = 10, border_w: int = 1, pad_x: int = 12, pad_y: int = 8) -> StyleBoxFlat:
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


func _style_button(btn: Button, variant: String = "tonal", radius: int = 8, pad_x: int = 12, pad_y: int = 6) -> void:
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.focus_mode = Control.FOCUS_NONE
	var bg: Color
	var bg_h: Color
	var bg_p: Color
	var border: Color
	var txt: Color
	match variant:
		"primary":
			bg = C_BLUE
			bg_h = C_BLUE_HOVER
			bg_p = Color(0.20, 0.45, 0.88, 1.0)
			border = C_BLUE_HOVER
			txt = Color(1.0, 1.0, 1.0, 1.0)
		"blue_tonal":
			bg = C_BLUE_TONAL
			bg_h = C_BLUE_TONAL_H
			bg_p = Color(0.18, 0.28, 0.46, 1.0)
			border = Color(0.259, 0.522, 0.957, 0.55)
			txt = C_BLUE_TEXT
		"danger":
			bg = C_RED_TONAL
			bg_h = Color(0.28, 0.10, 0.12, 1.0)
			bg_p = Color(0.34, 0.12, 0.14, 1.0)
			border = Color(0.918, 0.263, 0.208, 0.55)
			txt = C_RED_TEXT
		"ghost":
			bg = Color(0, 0, 0, 0)
			bg_h = C_TILE
			bg_p = C_TILE_HOVER
			border = Color(0, 0, 0, 0)
			txt = C_TEXT_MUTED
		_:
			bg = C_TILE
			bg_h = C_TILE_HOVER
			bg_p = Color(0.19, 0.23, 0.30, 1.0)
			border = C_CARD_BORDER
			txt = C_TEXT

	btn.add_theme_stylebox_override("normal", _make_box(bg, border, radius, 1, pad_x, pad_y))
	btn.add_theme_stylebox_override("hover", _make_box(bg_h, border.lightened(0.15), radius, 1, pad_x, pad_y))
	btn.add_theme_stylebox_override("pressed", _make_box(bg_p, C_BLUE, radius, 1, pad_x, pad_y))
	btn.add_theme_stylebox_override("disabled", _make_box(Color(bg.r, bg.g, bg.b, 0.35), Color(border.r, border.g, border.b, 0.25), radius, 1, pad_x, pad_y))
	btn.add_theme_color_override("font_color", txt)
	btn.add_theme_color_override("font_hover_color", txt)
	btn.add_theme_color_override("font_pressed_color", txt)
	btn.add_theme_color_override("font_disabled_color", C_TEXT_DIM)


func _style_line_edit(le: LineEdit) -> void:
	le.add_theme_stylebox_override("normal", _make_box(C_CONSOLE, C_CARD_BORDER, 8, 1, 10, 6))
	le.add_theme_stylebox_override("focus", _make_box(C_CONSOLE, C_BLUE, 8, 1, 10, 6))
	le.add_theme_stylebox_override("read_only", _make_box(C_CONSOLE, C_CARD_BORDER, 8, 1, 10, 6))
	le.add_theme_color_override("font_color", C_TEXT)
	le.add_theme_color_override("font_placeholder_color", C_TEXT_DIM)


# --- Popup Construction ---

func _build_popup() -> void:
	_popup = PopupPanel.new()
	_popup.name = "GodotAntigravityPopup"
	_popup.transparent_bg = false
	_popup.wrap_controls = false

	var pop_bg := _make_box(C_CANVAS, C_CANVAS_BORDER, 14, 1, 14, 14)
	pop_bg.shadow_color = Color(0.0, 0.0, 0.0, 0.48)
	pop_bg.shadow_size = 18
	_popup.add_theme_stylebox_override("panel", pop_bg)
	add_child(_popup)

	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 10)
	_popup.add_child(root)

	# 1. Header Bar
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 8)
	root.add_child(hdr)

	hdr.add_child(_BrandMark.new())

	_popup_title_label = Label.new()
	_popup_title_label.text = _brand_title
	_popup_title_label.add_theme_font_size_override("font_size", 15)
	_popup_title_label.add_theme_color_override("font_color", C_TEXT)
	hdr.add_child(_popup_title_label)

	var ver_pill := PanelContainer.new()
	ver_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ver_pill.add_theme_stylebox_override("panel", _make_box(C_BLUE_TONAL, Color(0.259, 0.522, 0.957, 0.4), 999, 1, 8, 2))
	_version_pill_label = Label.new()
	_version_pill_label.text = "v" + _brand_version
	_version_pill_label.add_theme_font_size_override("font_size", 10)
	_version_pill_label.add_theme_color_override("font_color", C_BLUE_TEXT)
	ver_pill.add_child(_version_pill_label)
	hdr.add_child(ver_pill)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(spacer)

	_status_pill_panel = PanelContainer.new()
	_status_pill_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_status_pill_panel.add_theme_stylebox_override("panel", _make_box(C_RED_TONAL, C_RED, 999, 1, 9, 2))
	_status_pill_label = Label.new()
	_status_pill_label.text = "● OFFLINE"
	_status_pill_label.add_theme_font_size_override("font_size", 10)
	_status_pill_label.add_theme_color_override("font_color", C_RED_TEXT)
	_status_pill_panel.add_child(_status_pill_label)
	hdr.add_child(_status_pill_panel)

	_lang_quick_btn = Button.new()
	_lang_quick_btn.text = "EN"
	_lang_quick_btn.add_theme_font_size_override("font_size", 11)
	_style_button(_lang_quick_btn, "tonal", 999, 9, 2)
	_lang_quick_btn.pressed.connect(_on_quick_lang_toggle)
	hdr.add_child(_lang_quick_btn)

	# 2. Material 3 Segmented Pill Navigation Bar (4 Views)
	var nav_track := PanelContainer.new()
	nav_track.add_theme_stylebox_override("panel", _make_box(C_TRACK, C_CARD_BORDER, 10, 1, 4, 4))
	root.add_child(nav_track)

	var nav_row := HBoxContainer.new()
	nav_row.add_theme_constant_override("separation", 4)
	nav_track.add_child(nav_row)

	for i in range(4):
		var nb := Button.new()
		nb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nb.add_theme_font_size_override("font_size", 12)
		var idx := i
		nb.pressed.connect(func() -> void: _select_tab(idx))
		nav_row.add_child(nb)
		_nav_buttons.append(nb)

	# 3. View Host
	var content_host := Control.new()
	content_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(content_host)

	var v_overview := _build_overview_view()
	var v_events := _build_events_view()
	var v_folders := _build_folders_view()
	var v_settings := _build_settings_view()
	_views = [v_overview, v_events, v_folders, v_settings]
	for v in _views:
		v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		content_host.add_child(v)

	# 4. Material Snackbar Toast
	_toast_panel = PanelContainer.new()
	_toast_panel.visible = false
	_toast_panel.add_theme_stylebox_override("panel", _make_box(C_GREEN_TONAL, C_GREEN_BORDER, 8, 1, 12, 6))
	_toast_label = Label.new()
	_toast_label.add_theme_font_size_override("font_size", 11)
	_toast_label.add_theme_color_override("font_color", C_GREEN_TEXT)
	_toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast_panel.add_child(_toast_label)
	root.add_child(_toast_panel)

	_select_tab(0)


func _select_tab(idx: int) -> void:
	_active_tab = clampi(idx, 0, _views.size() - 1)
	for i in range(_views.size()):
		_views[i].visible = (i == _active_tab)
		_style_button(_nav_buttons[i], "blue_tonal" if i == _active_tab else "ghost", 7, 8, 5)
	if _popup != null and _popup.visible:
		_refresh_popup_contents()


# --- View 1: Overview ---

func _build_overview_view() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)

	# 3-Column Live Telemetry Metric Cards
	var metrics := HBoxContainer.new()
	metrics.add_theme_constant_override("separation", 8)
	box.add_child(metrics)

	var ws_refs := _make_metric_card("WEBSOCKET")
	_m_ws_title = ws_refs[1]
	_m_ws_val = ws_refs[2]
	_m_ws_sub = ws_refs[3]
	metrics.add_child(ws_refs[0])

	var rt_refs := _make_metric_card("RUNTIME")
	_m_rt_title = rt_refs[1]
	_m_rt_val = rt_refs[2]
	_m_rt_sub = rt_refs[3]
	metrics.add_child(rt_refs[0])

	var adb_refs := _make_metric_card("ANDROID ADB")
	_m_adb_title = adb_refs[1]
	_m_adb_val = adb_refs[2]
	_m_adb_sub = adb_refs[3]
	metrics.add_child(adb_refs[0])

	# Hero Antigravity Banner Card
	_hero_card = PanelContainer.new()
	_hero_card.add_theme_stylebox_override("panel", _make_box(C_BLUE_TONAL, Color(0.259, 0.522, 0.957, 0.55), 11, 1, 14, 12))
	box.add_child(_hero_card)

	var hero_v := VBoxContainer.new()
	hero_v.add_theme_constant_override("separation", 8)
	_hero_card.add_child(hero_v)

	_hero_title = Label.new()
	_hero_title.add_theme_font_size_override("font_size", 13)
	_hero_title.add_theme_color_override("font_color", C_TEXT)
	hero_v.add_child(_hero_title)

	_hero_sub = Label.new()
	_hero_sub.add_theme_font_size_override("font_size", 11)
	_hero_sub.add_theme_color_override("font_color", C_TEXT_MUTED)
	_hero_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hero_v.add_child(_hero_sub)

	var hero_btns := HBoxContainer.new()
	hero_btns.add_theme_constant_override("separation", 8)
	hero_v.add_child(hero_btns)

	_hero_launch_btn = Button.new()
	_hero_launch_btn.add_theme_font_size_override("font_size", 12)
	_style_button(_hero_launch_btn, "primary", 8, 14, 7)
	_hero_launch_btn.pressed.connect(func() -> void: launch_antigravity_requested.emit())
	hero_btns.add_child(_hero_launch_btn)

	_hero_setup_btn = Button.new()
	_hero_setup_btn.add_theme_font_size_override("font_size", 12)
	_style_button(_hero_setup_btn, "blue_tonal", 8, 14, 7)
	_hero_setup_btn.pressed.connect(func() -> void: setup_antigravity_requested.emit())
	hero_btns.add_child(_hero_setup_btn)

	# Push Context Card
	var note_card := PanelContainer.new()
	note_card.add_theme_stylebox_override("panel", _make_box(C_CARD, C_CARD_BORDER, 11, 1, 14, 12))
	box.add_child(note_card)

	var note_v := VBoxContainer.new()
	note_v.add_theme_constant_override("separation", 8)
	note_card.add_child(note_v)

	_note_title = Label.new()
	_note_title.add_theme_font_size_override("font_size", 10)
	_note_title.add_theme_color_override("font_color", C_BLUE_TEXT)
	note_v.add_child(_note_title)

	var note_row := HBoxContainer.new()
	note_row.add_theme_constant_override("separation", 6)
	note_v.add_child(note_row)

	_note_input = LineEdit.new()
	_note_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_note_input.add_theme_font_size_override("font_size", 12)
	_style_line_edit(_note_input)
	_note_input.text_submitted.connect(_on_note_submitted)
	note_row.add_child(_note_input)

	_send_note_btn = Button.new()
	_send_note_btn.add_theme_font_size_override("font_size", 12)
	_style_button(_send_note_btn, "primary", 8, 12, 6)
	_send_note_btn.pressed.connect(func() -> void: _on_note_submitted(_note_input.text))
	note_row.add_child(_send_note_btn)

	_push_ctx_btn = Button.new()
	_push_ctx_btn.add_theme_font_size_override("font_size", 12)
	_style_button(_push_ctx_btn, "tonal", 8, 12, 6)
	_push_ctx_btn.pressed.connect(func() -> void:
		push_context_requested.emit("")
		show_toast(_t("toast_context_pushed"), false)
	)
	note_row.add_child(_push_ctx_btn)

	# Active Scene & Last Command Telemetry Strip
	var strip_card := PanelContainer.new()
	strip_card.add_theme_stylebox_override("panel", _make_box(C_TRACK, C_CARD_BORDER, 9, 1, 12, 8))
	box.add_child(strip_card)

	_scene_strip_label = Label.new()
	_scene_strip_label.add_theme_font_size_override("font_size", 11)
	_scene_strip_label.add_theme_color_override("font_color", C_TEXT_MUTED)
	_scene_strip_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	strip_card.add_child(_scene_strip_label)

	var push_spacer := Control.new()
	push_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(push_spacer)

	# Bottom Quick Action Pills
	var act_row := HBoxContainer.new()
	act_row.add_theme_constant_override("separation", 8)
	box.add_child(act_row)

	_restart_btn = Button.new()
	_restart_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_restart_btn.add_theme_font_size_override("font_size", 12)
	_style_button(_restart_btn, "tonal", 8, 10, 7)
	_restart_btn.pressed.connect(func() -> void:
		restart_requested.emit()
		show_toast(_t("toast_restarted"), false)
	)
	act_row.add_child(_restart_btn)

	_rescan_btn = Button.new()
	_rescan_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rescan_btn.add_theme_font_size_override("font_size", 12)
	_style_button(_rescan_btn, "tonal", 8, 10, 7)
	_rescan_btn.pressed.connect(func() -> void:
		rescan_requested.emit()
		show_toast(_t("toast_rescanned"), false)
	)
	act_row.add_child(_rescan_btn)

	_clear_err_btn = Button.new()
	_clear_err_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_clear_err_btn.add_theme_font_size_override("font_size", 12)
	_style_button(_clear_err_btn, "tonal", 8, 10, 7)
	_clear_err_btn.pressed.connect(func() -> void:
		clear_errors_requested.emit()
		show_toast(_t("toast_errors_cleared"), false)
	)
	act_row.add_child(_clear_err_btn)

	return box


func _make_metric_card(micro_label: String) -> Array:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", _make_box(C_CARD, C_CARD_BORDER, 10, 1, 12, 10))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	card.add_child(v)

	var t_lbl := Label.new()
	t_lbl.text = micro_label
	t_lbl.add_theme_font_size_override("font_size", 10)
	t_lbl.add_theme_color_override("font_color", C_TEXT_DIM)
	v.add_child(t_lbl)

	var v_lbl := Label.new()
	v_lbl.text = "—"
	v_lbl.add_theme_font_size_override("font_size", 14)
	v_lbl.add_theme_color_override("font_color", C_TEXT)
	v_lbl.clip_text = true
	v.add_child(v_lbl)

	var s_lbl := Label.new()
	s_lbl.text = ""
	s_lbl.add_theme_font_size_override("font_size", 10)
	s_lbl.add_theme_color_override("font_color", C_TEXT_MUTED)
	s_lbl.clip_text = true
	v.add_child(s_lbl)

	return [card, t_lbl, v_lbl, s_lbl]


# --- View 2: Live Events ---

func _build_events_view() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)

	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 6)
	box.add_child(bar)

	for mode in ["all", "push", "rpc", "errors"]:
		var chip := Button.new()
		chip.add_theme_font_size_override("font_size", 11)
		var m_str: String = mode
		chip.pressed.connect(func() -> void: _set_event_filter(m_str))
		bar.add_child(chip)
		_filter_buttons[m_str] = chip

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(sp)

	_clear_log_btn = Button.new()
	_clear_log_btn.add_theme_font_size_override("font_size", 11)
	_style_button(_clear_log_btn, "tonal", 999, 10, 4)
	_clear_log_btn.pressed.connect(func() -> void: clear_log_requested.emit())
	bar.add_child(_clear_log_btn)

	var console_card := PanelContainer.new()
	console_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	console_card.add_theme_stylebox_override("panel", _make_box(C_CONSOLE, C_CARD_BORDER, 10, 1, 10, 8))
	box.add_child(console_card)

	_events_label = RichTextLabel.new()
	_events_label.bbcode_enabled = true
	_events_label.scroll_following = true
	_events_label.selection_enabled = true
	_events_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_events_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_events_label.add_theme_font_size_override("normal_font_size", 11)
	_events_label.add_theme_color_override("default_color", C_TEXT)
	console_card.add_child(_events_label)

	_set_event_filter("all")
	return box


func _set_event_filter(mode: String) -> void:
	_event_filter_mode = mode
	for k in _filter_buttons.keys():
		var btn: Button = _filter_buttons[k]
		_style_button(btn, "blue_tonal" if String(k) == mode else "tonal", 999, 10, 4)
	if _popup != null and _popup.visible:
		_refresh_events_view()


# --- View 3: Dedicated MCP Folders Hub ---

func _build_folders_view() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)

	_folders_intro_label = Label.new()
	_folders_intro_label.add_theme_font_size_override("font_size", 11)
	_folders_intro_label.add_theme_color_override("font_color", C_TEXT_MUTED)
	_folders_intro_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_folders_intro_label)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)

	_folders_grid = GridContainer.new()
	_folders_grid.columns = 2
	_folders_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_folders_grid.add_theme_constant_override("h_separation", 8)
	_folders_grid.add_theme_constant_override("v_separation", 7)
	scroll.add_child(_folders_grid)

	return box


func _rebuild_folders_grid(dirs: Array) -> void:
	var sig: String = String(_i18n.get_language()) if _i18n != null else "en"
	for item in dirs:
		if item is Dictionary:
			sig += "|" + String(item.get("id", "")) + ":" + String(item.get("path", "")) + ":" + str(bool(item.get("exists", false)))
	if sig == _folder_cards_built_sig:
		return
	_folder_cards_built_sig = sig

	for child in _folders_grid.get_children():
		child.queue_free()

	for raw_item in dirs:
		if not (raw_item is Dictionary):
			continue
		var item: Dictionary = raw_item
		var title_text := _t(String(item.get("title_key", "dir_addon")))
		var dir_path := String(item.get("path", ""))
		var exists := bool(item.get("exists", false))
		var can_create := bool(item.get("can_create", false))

		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel", _make_box(C_CARD, C_CARD_BORDER, 10, 1, 10, 7))
		card.tooltip_text = dir_path if not dir_path.is_empty() else _t("dir_not_set")

		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 4)
		card.add_child(v)

		var top_row := HBoxContainer.new()
		top_row.add_theme_constant_override("separation", 7)
		v.add_child(top_row)

		var status_dot := PanelContainer.new()
		status_dot.custom_minimum_size = Vector2(8, 8)
		status_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var dot_col := C_GREEN_TEXT if exists else (C_AMBER_TEXT if can_create else C_TEXT_DIM)
		status_dot.add_theme_stylebox_override("panel", _make_box(dot_col, dot_col, 999, 0, 0, 0))
		top_row.add_child(status_dot)

		var title_lbl := Label.new()
		title_lbl.text = title_text
		title_lbl.add_theme_font_size_override("font_size", 12)
		title_lbl.add_theme_color_override("font_color", C_TEXT)
		title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title_lbl.clip_text = true
		top_row.add_child(title_lbl)

		var path_lbl := Label.new()
		path_lbl.add_theme_font_size_override("font_size", 10)
		path_lbl.add_theme_color_override("font_color", C_TEXT_MUTED if exists else C_TEXT_DIM)
		path_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		if dir_path.is_empty():
			path_lbl.text = _t("dir_not_set")
		elif not exists and can_create:
			path_lbl.text = _t("dir_will_create")
		else:
			path_lbl.text = _shorten_path(dir_path)
		path_lbl.tooltip_text = dir_path
		v.add_child(path_lbl)

		var btn_row := HBoxContainer.new()
		btn_row.add_theme_constant_override("separation", 6)
		v.add_child(btn_row)

		var open_btn := Button.new()
		open_btn.text = _t("btn_open")
		open_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		open_btn.add_theme_font_size_override("font_size", 11)
		open_btn.disabled = dir_path.is_empty()
		_style_button(open_btn, "blue_tonal" if not dir_path.is_empty() else "tonal", 7, 8, 3)
		open_btn.pressed.connect(func() -> void:
			open_directory_requested.emit(title_text, dir_path, can_create)
		)
		btn_row.add_child(open_btn)

		var copy_btn := Button.new()
		copy_btn.text = _t("btn_copy")
		copy_btn.add_theme_font_size_override("font_size", 11)
		copy_btn.disabled = dir_path.is_empty()
		_style_button(copy_btn, "tonal", 7, 8, 3)
		copy_btn.pressed.connect(func() -> void:
			DisplayServer.clipboard_set(dir_path)
			show_toast(_t("toast_copied"), false)
		)
		btn_row.add_child(copy_btn)

		_folders_grid.add_child(card)


func _shorten_path(p: String) -> String:
	var clean := p.replace("\\", "/")
	var home := OS.get_environment("USERPROFILE").strip_edges().replace("\\", "/")
	if home.is_empty():
		home = OS.get_environment("HOME").strip_edges().replace("\\", "/")
	if not home.is_empty() and clean.to_lower().begins_with(home.to_lower()):
		clean = "~" + clean.substr(home.length())
	if clean.length() <= 34:
		return clean
	var parts := clean.split("/")
	if parts.size() >= 3:
		var prefix := "~/" if clean.begins_with("~") else ".../"
		return prefix + ".../" + parts[parts.size() - 2] + "/" + parts[parts.size() - 1] if prefix == "~/" else ".../" + parts[parts.size() - 2] + "/" + parts[parts.size() - 1]
	return "..." + clean.right(31)


# --- View 4: Settings & Antigravity Integration ---

func _build_settings_view() -> Control:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED

	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 10)
	scroll.add_child(box)

	# Card 1: Antigravity Setup
	var agy_card := PanelContainer.new()
	agy_card.add_theme_stylebox_override("panel", _make_box(C_CARD, C_CARD_BORDER, 10, 1, 12, 10))
	box.add_child(agy_card)

	var agy_v := VBoxContainer.new()
	agy_v.add_theme_constant_override("separation", 7)
	agy_card.add_child(agy_v)

	_sec_agy_title = Label.new()
	_sec_agy_title.add_theme_font_size_override("font_size", 10)
	_sec_agy_title.add_theme_color_override("font_color", C_BLUE_TEXT)
	agy_v.add_child(_sec_agy_title)

	_sec_agy_status = Label.new()
	_sec_agy_status.add_theme_font_size_override("font_size", 11)
	_sec_agy_status.add_theme_color_override("font_color", C_TEXT_MUTED)
	_sec_agy_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	agy_v.add_child(_sec_agy_status)

	var agy_btns := HBoxContainer.new()
	agy_btns.add_theme_constant_override("separation", 6)
	agy_v.add_child(agy_btns)

	_setup_agy_btn = Button.new()
	_setup_agy_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_setup_agy_btn.add_theme_font_size_override("font_size", 11)
	_style_button(_setup_agy_btn, "primary", 8, 10, 6)
	_setup_agy_btn.pressed.connect(func() -> void: setup_antigravity_requested.emit())
	agy_btns.add_child(_setup_agy_btn)

	_launch_agy_cfg_btn = Button.new()
	_launch_agy_cfg_btn.add_theme_font_size_override("font_size", 11)
	_style_button(_launch_agy_cfg_btn, "blue_tonal", 8, 10, 6)
	_launch_agy_cfg_btn.pressed.connect(func() -> void: launch_antigravity_requested.emit())
	agy_btns.add_child(_launch_agy_cfg_btn)

	_copy_cfg_btn = Button.new()
	_copy_cfg_btn.add_theme_font_size_override("font_size", 11)
	_style_button(_copy_cfg_btn, "tonal", 8, 10, 6)
	_copy_cfg_btn.pressed.connect(_on_copy_snippet_pressed)
	agy_btns.add_child(_copy_cfg_btn)

	# Card 2: Bridge & Security
	var sec_card := PanelContainer.new()
	sec_card.add_theme_stylebox_override("panel", _make_box(C_CARD, C_CARD_BORDER, 10, 1, 12, 10))
	box.add_child(sec_card)

	var sec_v := VBoxContainer.new()
	sec_v.add_theme_constant_override("separation", 8)
	sec_card.add_child(sec_v)

	_sec_bridge_title = Label.new()
	_sec_bridge_title.add_theme_font_size_override("font_size", 10)
	_sec_bridge_title.add_theme_color_override("font_color", C_BLUE_TEXT)
	sec_v.add_child(_sec_bridge_title)

	var toggles := GridContainer.new()
	toggles.columns = 2
	toggles.add_theme_constant_override("h_separation", 12)
	toggles.add_theme_constant_override("v_separation", 4)
	sec_v.add_child(toggles)

	_chk_eval = _make_checkbox("allow_eval")
	_chk_readonly = _make_checkbox("read_only")
	_chk_http = _make_checkbox("http_enabled")
	_chk_runtime = _make_checkbox("runtime_bridge_enabled")
	toggles.add_child(_chk_eval)
	toggles.add_child(_chk_readonly)
	toggles.add_child(_chk_http)
	toggles.add_child(_chk_runtime)

	var ports_row := HBoxContainer.new()
	ports_row.add_theme_constant_override("separation", 8)
	sec_v.add_child(ports_row)

	_lbl_ws_port = Label.new()
	_lbl_ws_port.add_theme_font_size_override("font_size", 11)
	_lbl_ws_port.add_theme_color_override("font_color", C_TEXT_MUTED)
	ports_row.add_child(_lbl_ws_port)

	_ws_port_spin = SpinBox.new()
	_ws_port_spin.min_value = 1024
	_ws_port_spin.max_value = 65535
	_ws_port_spin.custom_minimum_size = Vector2(78, 0)
	_ws_port_spin.value_changed.connect(func(v: float) -> void:
		if not _syncing_ui:
			settings_changed.emit({"ws_port": int(v)})
	)
	ports_row.add_child(_ws_port_spin)

	_lbl_http_port = Label.new()
	_lbl_http_port.add_theme_font_size_override("font_size", 11)
	_lbl_http_port.add_theme_color_override("font_color", C_TEXT_MUTED)
	ports_row.add_child(_lbl_http_port)

	_http_port_spin = SpinBox.new()
	_http_port_spin.min_value = 1024
	_http_port_spin.max_value = 65535
	_http_port_spin.custom_minimum_size = Vector2(78, 0)
	_http_port_spin.value_changed.connect(func(v: float) -> void:
		if not _syncing_ui:
			settings_changed.emit({"http_port": int(v)})
	)
	ports_row.add_child(_http_port_spin)

	_lbl_language = Label.new()
	_lbl_language.add_theme_font_size_override("font_size", 11)
	_lbl_language.add_theme_color_override("font_color", C_TEXT_MUTED)
	ports_row.add_child(_lbl_language)

	_lang_opt = OptionButton.new()
	_lang_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lang_opt.add_item("Auto", 0)
	_lang_opt.add_item("English", 1)
	_lang_opt.add_item("Türkçe", 2)
	_lang_opt.item_selected.connect(func(idx: int) -> void:
		if not _syncing_ui:
			var vals := ["auto", "en", "tr"]
			settings_changed.emit({"language": vals[clampi(idx, 0, 2)]})
	)
	ports_row.add_child(_lang_opt)

	var tok_row := HBoxContainer.new()
	tok_row.add_theme_constant_override("separation", 6)
	sec_v.add_child(tok_row)

	_lbl_token = Label.new()
	_lbl_token.add_theme_font_size_override("font_size", 11)
	_lbl_token.add_theme_color_override("font_color", C_TEXT_MUTED)
	tok_row.add_child(_lbl_token)

	_token_display = LineEdit.new()
	_token_display.editable = false
	_token_display.secret = true
	_token_display.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_token_display.placeholder_text = "(required)"
	_token_display.add_theme_font_size_override("font_size", 11)
	_style_line_edit(_token_display)
	tok_row.add_child(_token_display)

	_copy_tok_btn = Button.new()
	_copy_tok_btn.add_theme_font_size_override("font_size", 11)
	_style_button(_copy_tok_btn, "tonal", 7, 8, 4)
	_copy_tok_btn.pressed.connect(func() -> void:
		var tok := String(_last_state.get("settings", {}).get("auth_token", ""))
		if not tok.is_empty():
			DisplayServer.clipboard_set(tok)
			show_toast(_t("toast_copied"), false)
	)
	tok_row.add_child(_copy_tok_btn)

	_regen_tok_btn = Button.new()
	_regen_tok_btn.add_theme_font_size_override("font_size", 11)
	_style_button(_regen_tok_btn, "blue_tonal", 7, 8, 4)
	_regen_tok_btn.pressed.connect(func() -> void: regenerate_token_requested.emit())
	tok_row.add_child(_regen_tok_btn)

	_clear_tok_btn = Button.new()
	_clear_tok_btn.visible = false
	_clear_tok_btn.add_theme_font_size_override("font_size", 11)
	_style_button(_clear_tok_btn, "danger", 7, 8, 4)
	_clear_tok_btn.pressed.connect(func() -> void: clear_token_requested.emit())
	tok_row.add_child(_clear_tok_btn)

	return scroll


func _make_checkbox(setting_key: String) -> CheckBox:
	var chk := CheckBox.new()
	chk.add_theme_font_size_override("font_size", 11)
	chk.add_theme_color_override("font_color", C_TEXT)
	chk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chk.focus_mode = Control.FOCUS_NONE
	chk.toggled.connect(func(v: bool) -> void:
		if not _syncing_ui:
			settings_changed.emit({setting_key: v})
	)
	return chk


# --- Locale & Interaction Handlers ---

func _apply_locale() -> void:
	if _nav_buttons.size() == 4:
		_nav_buttons[0].text = _t("tab_overview")
		_nav_buttons[1].text = _t("tab_events")
		_nav_buttons[2].text = _t("tab_folders")
		_nav_buttons[3].text = _t("tab_settings")

	if _lang_quick_btn != null and _i18n != null:
		_lang_quick_btn.text = String(_i18n.get_language()).to_upper()

	if _m_ws_title != null:
		_m_ws_title.text = _t("card_ws")
		_m_rt_title.text = _t("card_runtime")
		_m_adb_title.text = _t("card_android")
		_hero_launch_btn.text = _t("btn_launch_antigravity")
		_hero_setup_btn.text = _t("btn_setup_antigravity")
		_note_title.text = _t("note_title")
		_note_input.placeholder_text = _t("note_placeholder")
		_send_note_btn.text = _t("btn_send_note")
		_push_ctx_btn.text = _t("btn_push_context")
		_restart_btn.text = _t("btn_restart")
		_rescan_btn.text = _t("btn_rescan")
		_clear_err_btn.text = _t("btn_clear_errors")

	if _filter_buttons.has("all"):
		(_filter_buttons["all"] as Button).text = _t("filter_all")
		(_filter_buttons["push"] as Button).text = _t("filter_push")
		(_filter_buttons["rpc"] as Button).text = _t("filter_rpc")
		(_filter_buttons["errors"] as Button).text = _t("filter_errors")
		_clear_log_btn.text = _t("btn_clear_log")

	if _folders_intro_label != null:
		_folders_intro_label.text = _t("folders_intro")

	if _sec_agy_title != null:
		_sec_agy_title.text = _t("sec_antigravity")
		_sec_bridge_title.text = _t("sec_security")
		_setup_agy_btn.text = _t("btn_setup_antigravity")
		_launch_agy_cfg_btn.text = _t("btn_launch_antigravity")
		_copy_cfg_btn.text = _t("btn_copy_config")
		_chk_eval.text = _t("chk_allow_eval")
		_chk_readonly.text = _t("chk_read_only")
		_chk_http.text = _t("chk_http_fallback")
		_chk_runtime.text = _t("chk_runtime_bridge")
		_lbl_ws_port.text = _t("lbl_ws_port")
		_lbl_http_port.text = _t("lbl_http_port")
		_lbl_language.text = _t("lbl_language")
		_lbl_token.text = _t("lbl_token")
		_copy_tok_btn.text = _t("btn_copy")
		_regen_tok_btn.text = _t("btn_regen_token")
		_clear_tok_btn.text = _t("btn_clear_token")


func _on_quick_lang_toggle() -> void:
	var cur := String(_i18n.get_language()) if _i18n != null else "en"
	var next := "tr" if cur == "en" else "en"
	settings_changed.emit({"language": next})


func _on_note_submitted(text: String) -> void:
	var clean := text.strip_edges()
	push_context_requested.emit(clean)
	_note_input.text = ""
	show_toast(_t("toast_note_sent" if not clean.is_empty() else "toast_context_pushed"), false)


func _on_copy_snippet_pressed() -> void:
	var cfg: Dictionary = _last_state.get("settings", {})
	var snippet := AntigravitySetup.build_antigravity_snippet(_addon_dir, cfg)
	DisplayServer.clipboard_set(snippet)
	show_toast(_t("toast_copied"), false)


func show_toast(msg: String, is_error: bool = false) -> void:
	if _toast_panel == null or _toast_label == null:
		return
	_toast_label.text = msg
	_toast_panel.visible = true
	if is_error:
		_toast_panel.add_theme_stylebox_override("panel", _make_box(C_RED_TONAL, C_RED, 8, 1, 12, 6))
		_toast_label.add_theme_color_override("font_color", C_RED_TEXT)
	else:
		_toast_panel.add_theme_stylebox_override("panel", _make_box(C_GREEN_TONAL, C_GREEN_BORDER, 8, 1, 12, 6))
		_toast_label.add_theme_color_override("font_color", C_GREEN_TEXT)
	_toast_timer = 4.2


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		if _popup.visible:
			_popup.hide()
		else:
			_open_popup()
		accept_event()


# --- Pixel-Accurate First-Click PopupPanel Clamping ---

func _compute_clamped_popup_rect() -> Rect2i:
	var ed_scale := EditorInterface.get_editor_scale() if Engine.is_editor_hint() else 1.0
	var pop_w := int(round(584.0 * ed_scale))
	var pop_h := int(round(588.0 * ed_scale))
	var margin := int(round(12.0 * ed_scale))
	var gap := int(round(8.0 * ed_scale))

	var win := get_window()
	var embedded := win != null and win.is_embedding_subwindows()

	var bounds: Rect2i
	var badge_x: int
	var badge_y: int
	var badge_w := int(round(size.x))
	var badge_h := int(round(size.y))

	if embedded:
		var vp_sz := get_viewport_rect().size
		bounds = Rect2i(Vector2i.ZERO, Vector2i(int(round(vp_sz.x)), int(round(vp_sz.y))))
		var gr := get_global_rect()
		badge_x = int(round(gr.position.x))
		badge_y = int(round(gr.position.y))
	else:
		var scr_idx := win.current_screen if win != null else DisplayServer.get_primary_screen()
		bounds = DisplayServer.screen_get_usable_rect(scr_idx)
		var sp := get_screen_position()
		badge_x = int(round(sp.x))
		badge_y = int(round(sp.y))

	pop_w = mini(pop_w, maxi(360, bounds.size.x - margin * 2))
	pop_h = mini(pop_h, maxi(340, bounds.size.y - margin * 2))

	var pos_x := badge_x + badge_w - pop_w
	var pos_y := badge_y + badge_h + gap

	var min_x := bounds.position.x + margin
	var max_x := maxi(min_x, bounds.position.x + bounds.size.x - pop_w - margin)
	pos_x = clampi(pos_x, min_x, max_x)

	var min_y := bounds.position.y + margin
	var max_y := maxi(min_y, bounds.position.y + bounds.size.y - pop_h - margin)
	if pos_y > max_y:
		pos_y = badge_y - pop_h - gap
	pos_y = clampi(pos_y, min_y, max_y)

	return Rect2i(Vector2i(pos_x, pos_y), Vector2i(pop_w, pop_h))


func _enforce_popup_rect(rect: Rect2i) -> void:
	if _popup != null and _popup.visible:
		_popup.size = rect.size
		_popup.position = rect.position


func _open_popup() -> void:
	_apply_locale()
	_refresh_popup_contents()
	var rect := _compute_clamped_popup_rect()
	_popup.wrap_controls = false
	_popup.min_size = rect.size
	_popup.max_size = rect.size
	_popup.size = rect.size
	_popup.position = rect.position
	_popup.popup(rect)
	_enforce_popup_rect.call_deferred(rect)


# --- Live Animation & State Sync ---

func _process(delta: float) -> void:
	var speed := 4.8 if (_state_mode == "disconnected" or _state_mode == "error") else 2.4
	_phase = fmod(_phase + delta * speed, TAU)
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta * 2.8)
	if _toast_timer > 0.0:
		_toast_timer = maxf(0.0, _toast_timer - delta)
		if _toast_timer <= 0.0 and _toast_panel != null:
			_toast_panel.visible = false

	var target_bg := C_RED_TONAL
	var target_border := C_RED
	var target_dot := C_RED_TEXT
	var pulse := 0.5 + 0.5 * sin(_phase)

	match _state_mode:
		"connected":
			target_bg = C_GREEN_TONAL
			target_border = C_GREEN.lerp(C_GREEN_TEXT, pulse * 0.35)
			target_dot = C_GREEN_TEXT
		"connected_with_error":
			target_bg = C_AMBER_TONAL
			target_border = C_AMBER.lerp(C_AMBER_TEXT, pulse * 0.4)
			target_dot = C_AMBER_TEXT
		"error":
			target_bg = C_RED_TONAL
			target_border = C_RED.lerp(C_RED_TEXT, pulse * 0.55)
			target_dot = C_RED_TEXT
		_:
			target_bg = Color(0.114, 0.137, 0.184, 0.96)
			target_border = C_CARD_BORDER.lerp(C_BLUE, pulse * 0.35)
			target_dot = C_RED_TEXT

	if _hovered:
		target_bg = target_bg.lightened(0.08)
		target_border = target_border.lightened(0.14)

	if _flash > 0.0:
		target_border = target_border.lerp(_flash_color, _flash * 0.75)

	_style.bg_color = _style.bg_color.lerp(target_bg, minf(1.0, delta * 10.0))
	_style.border_color = _style.border_color.lerp(target_border, minf(1.0, delta * 10.0))

	_dot.dot_color = target_dot
	_dot.flash_color = _flash_color
	_dot.phase = _phase
	_dot.flash_amount = _flash
	_dot.is_alert = (_state_mode != "connected")
	_dot.queue_redraw()


func trigger_activity_pulse(kind: String = "rpc") -> void:
	_flash = 1.0
	match kind:
		"error": _flash_color = C_RED
		"push": _flash_color = C_VIOLET
		_: _flash_color = C_BLUE


func update_state(state: Dictionary) -> void:
	_last_state = state
	_apply_locale()

	var ws_listening := bool(state.get("ws_listening", false))
	var active_count := int(state.get("active_count", 0))
	var error_count := int(state.get("error_count", 0))
	var listen_error := String(state.get("listen_error", ""))
	var rtt_ms := float(state.get("last_rtt_ms", 0.0))
	var cfg: Dictionary = state.get("settings", {})
	var is_ro := bool(cfg.get("read_only", false))
	var ro_suffix := (" · " + _t("badge_readonly")) if is_ro else ""

	if not ws_listening or not listen_error.is_empty():
		_state_mode = "error"
		_label.text = _t("badge_error")
		_label.add_theme_color_override("font_color", C_RED_TEXT)
	elif active_count > 0:
		if error_count > 0:
			_state_mode = "connected_with_error"
			_label.text = _t("badge_connected_err", [active_count, error_count]) + ro_suffix
			_label.add_theme_color_override("font_color", C_AMBER_TEXT)
		else:
			_state_mode = "connected"
			if rtt_ms > 0.01:
				_label.text = _t("badge_connected_ms", [rtt_ms]) + ro_suffix
			else:
				_label.text = _t("badge_connected", [active_count]) + ro_suffix
			_label.add_theme_color_override("font_color", C_TEXT)
	else:
		_state_mode = "disconnected"
		if error_count > 0:
			_label.text = _t("badge_disconnected_err", [error_count]) + ro_suffix
		else:
			_label.text = _t("badge_disconnected") + ro_suffix
		_label.add_theme_color_override("font_color", C_TEXT_MUTED)

	if _popup.visible:
		_refresh_popup_contents()


func _refresh_popup_contents() -> void:
	var ws_listening := bool(_last_state.get("ws_listening", false))
	var ws_port := int(_last_state.get("ws_port", 6572))
	var active_count := int(_last_state.get("active_count", 0))
	var error_count := int(_last_state.get("error_count", 0))
	var total_requests := int(_last_state.get("total_requests", 0))
	var pushed_count := int(_last_state.get("pushed_count", 0))
	var rtt_ms := float(_last_state.get("last_rtt_ms", 0.0))
	var runtime_active := bool(_last_state.get("runtime_active", false))
	var cfg: Dictionary = _last_state.get("settings", {})
	var agy: Dictionary = _last_state.get("antigravity", {})
	var android_info: Dictionary = _last_state.get("android", {})
	var dirs: Array = _last_state.get("directories", [])

	# Header status pill
	match _state_mode:
		"connected":
			_status_pill_panel.add_theme_stylebox_override("panel", _make_box(C_GREEN_TONAL, C_GREEN_BORDER, 999, 1, 9, 2))
			_status_pill_label.text = "● " + _t("state_live")
			_status_pill_label.add_theme_color_override("font_color", C_GREEN_TEXT)
		"connected_with_error":
			_status_pill_panel.add_theme_stylebox_override("panel", _make_box(C_AMBER_TONAL, C_AMBER, 999, 1, 9, 2))
			_status_pill_label.text = "● " + _t("state_live_warn")
			_status_pill_label.add_theme_color_override("font_color", C_AMBER_TEXT)
		"error":
			_status_pill_panel.add_theme_stylebox_override("panel", _make_box(C_RED_TONAL, C_RED, 999, 1, 9, 2))
			_status_pill_label.text = "● " + _t("state_error")
			_status_pill_label.add_theme_color_override("font_color", C_RED_TEXT)
		_:
			_status_pill_panel.add_theme_stylebox_override("panel", _make_box(C_TILE, C_CARD_BORDER, 999, 1, 9, 2))
			_status_pill_label.text = "● " + _t("state_waiting")
			_status_pill_label.add_theme_color_override("font_color", C_TEXT_MUTED)

	# 3-Column Metric Cards
	if ws_listening:
		_m_ws_val.text = "ws://:%d" % ws_port
		_m_ws_val.add_theme_color_override("font_color", C_GREEN_TEXT if active_count > 0 else C_BLUE_TEXT)
		_m_ws_sub.text = _t("metric_clients", [active_count, rtt_ms]) if active_count > 0 else _t("metric_standby", [ws_port])
	else:
		_m_ws_val.text = _t("metric_port_err")
		_m_ws_val.add_theme_color_override("font_color", C_RED_TEXT)
		_m_ws_sub.text = String(_last_state.get("listen_error", ""))

	_m_rt_val.text = _t("metric_rt_live" if runtime_active else "metric_rt_idle")
	_m_rt_val.add_theme_color_override("font_color", C_GREEN_TEXT if runtime_active else C_TEXT)
	_m_rt_sub.text = _t("metric_pushed", [pushed_count, total_requests])

	var adb_ok := bool(android_info.get("adb_found", false))
	var presets_n: int = (android_info.get("android_presets", []) as Array).size() if android_info.get("android_presets") is Array else 0
	_m_adb_val.text = _t("metric_adb_ready" if adb_ok else "metric_adb_missing")
	_m_adb_val.add_theme_color_override("font_color", C_GREEN_TEXT if adb_ok else C_AMBER_TEXT)
	_m_adb_sub.text = _t("metric_presets", [presets_n])

	# Hero Antigravity Banner
	var agy_installed := bool(agy.get("installed", false))
	var agy_can_launch := bool(agy.get("can_launch", false))
	var mcp_ok := bool(agy.get("mcp_configured", false))
	var mcp_src := String(agy.get("mcp_source", "none"))

	if active_count > 0:
		_hero_card.add_theme_stylebox_override("panel", _make_box(C_GREEN_TONAL, C_GREEN_BORDER, 11, 1, 14, 12))
		_hero_title.text = _t("hero_connected_title")
		_hero_title.add_theme_color_override("font_color", C_GREEN_TEXT)
		_hero_sub.text = _t("hero_connected_sub", [mcp_src if mcp_ok else "ws"])
		_hero_launch_btn.visible = false
		_hero_setup_btn.visible = not mcp_ok
	elif not mcp_ok:
		_hero_card.add_theme_stylebox_override("panel", _make_box(C_BLUE_TONAL, Color(0.259, 0.522, 0.957, 0.65), 11, 1, 14, 12))
		_hero_title.text = _t("hero_setup_title")
		_hero_title.add_theme_color_override("font_color", C_BLUE_TEXT)
		_hero_sub.text = _t("hero_setup_sub")
		_hero_setup_btn.visible = true
		_hero_launch_btn.visible = agy_can_launch
	elif agy_installed and agy_can_launch:
		_hero_card.add_theme_stylebox_override("panel", _make_box(C_BLUE_TONAL, Color(0.259, 0.522, 0.957, 0.65), 11, 1, 14, 12))
		_hero_title.text = _t("hero_ready_title")
		_hero_title.add_theme_color_override("font_color", C_BLUE_TEXT)
		_hero_sub.text = _t("hero_ready_sub")
		_hero_launch_btn.visible = true
		_hero_setup_btn.visible = false
	else:
		_hero_card.add_theme_stylebox_override("panel", _make_box(C_AMBER_TONAL, C_AMBER, 11, 1, 14, 12))
		_hero_title.text = _t("hero_missing_title")
		_hero_title.add_theme_color_override("font_color", C_AMBER_TEXT)
		_hero_sub.text = _t("hero_missing_sub")
		_hero_launch_btn.visible = false
		_hero_setup_btn.visible = true

	# Active scene & last RPC telemetry strip
	if _scene_strip_label != null:
		var root := EditorInterface.get_edited_scene_root() if Engine.is_editor_hint() else null
		var cur_scn := root.scene_file_path if (root != null and not root.scene_file_path.is_empty()) else "—"
		var last_cmd := String(_last_state.get("last_command", "—"))
		_scene_strip_label.text = "%s   ·   %s   ·   %d err" % [cur_scn, last_cmd, error_count]

	# Events view
	_refresh_events_view()

	# Folders hub
	_rebuild_folders_grid(dirs)

	# Settings view
	var exe_str := String(agy.get("executable", ""))
	_sec_agy_status.text = ("%s · %s" % [mcp_src if mcp_ok else "MCP not configured", _shorten_path(exe_str) if not exe_str.is_empty() else _t("dir_not_set")])
	_launch_agy_cfg_btn.disabled = not agy_can_launch

	_syncing_ui = true
	_chk_eval.button_pressed = bool(cfg.get("allow_eval", false))
	_chk_readonly.button_pressed = bool(cfg.get("read_only", false))
	_chk_http.button_pressed = bool(cfg.get("http_enabled", true))
	_chk_runtime.button_pressed = bool(cfg.get("runtime_bridge_enabled", false))
	_ws_port_spin.value = int(cfg.get("ws_port", 6572))
	_http_port_spin.value = int(cfg.get("http_port", 6571))
	var lang_str := String(cfg.get("language", "auto"))
	_lang_opt.select(1 if lang_str == "en" else (2 if lang_str == "tr" else 0))
	var tok := String(cfg.get("auth_token", ""))
	_token_display.text = tok
	_copy_tok_btn.disabled = tok.is_empty()
	_syncing_ui = false


func _refresh_events_view() -> void:
	var events: Array = _last_state.get("events", [])
	var lines: Array[String] = []
	for i in range(events.size() - 1, -1, -1):
		var ev: Dictionary = events[i]
		var lvl := String(ev.get("level", "info"))
		if _event_filter_mode == "push" and lvl != "push":
			continue
		if _event_filter_mode == "rpc" and lvl not in ["ok", "info"]:
			continue
		if _event_filter_mode == "errors" and lvl not in ["error", "warn"]:
			continue
		var col := "#8AB4F8"
		var tag := "INFO"
		match lvl:
			"ok":
				col = "#6DD58C"
				tag = "RPC "
			"push":
				col = "#C58AF9"
				tag = "PUSH"
			"warn":
				col = "#FDD663"
				tag = "WARN"
			"error":
				col = "#F28B82"
				tag = "ERR "
		lines.append("[color=#737E92]%s[/color] [b][color=%s]%s[/color][/b] %s" % [String(ev.get("time", "")), col, tag, String(ev.get("message", ""))])
	_events_label.text = "\n".join(lines) if not lines.is_empty() else ("[color=#737E92]%s[/color]" % _t("no_events"))
