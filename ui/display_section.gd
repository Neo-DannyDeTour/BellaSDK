## Controls window mode, active monitor, screen resolution, VSync, and framerate cap.
class_name DisplaySection
extends VBoxContainer

## Emitted when any display or window setting is modified by the player.
signal display_settings_changed

## Emitted whenever staged display values diverge from or match active [GraphicsManager] state.
signal staged_display_changed(has_changes: bool)

## Buffered display edits awaiting explicit Apply confirmation.
var _staged_display: Dictionary = {}

## Reference to the exclusive fullscreen toggle [Button].
@onready var fullscreen_button: Button = %FullscreenButton

## Reference to the borderless windowed toggle [Button].
@onready var borderless_button: Button = %BorderlessButton

## Reference to the windowed mode toggle [Button].
@onready var windowed_button: Button = %WindowedButton

## Reference to the active monitor selection [OptionButton].
@onready var monitor_options: OptionButton = %MonitorOptionButton

## Reference to the screen resolution selection [OptionButton].
@onready var resolution_options: OptionButton = %ResolutionOptionButton

## Reference to the framerate cap selection [OptionButton].
@onready var fps_options: OptionButton = %FPSOptionButton

## Reference to the VSync disabled toggle [Button].
@onready var vsync_disabled_button: Button = %VSyncDisabledButton

## Reference to the VSync enabled toggle [Button].
@onready var vsync_enabled_button: Button = %VSyncEnabledButton

## Reference to the VSync adaptive toggle [Button].
@onready var vsync_adaptive_button: Button = %VSyncAdaptiveButton


## Initializes display widgets, button groups, and signal listeners.
func _ready() -> void:
	print("DisplaySection: Initializing display settings UI.")
	set_process(false)
	set_physics_process(false)
	_setup_button_groups()
	_populate_dropdowns()
	_connect_signals()
	load_settings()


## Synchronizes all display UI controls with the active configuration in [GraphicsManager].
func load_settings() -> void:
	print("DisplaySection: Synchronizing display UI with active configuration.")
	_staged_display.clear()
	var display_mode: int = _get_active_int("display_mode", VideoConfig.DEFAULT_DISPLAY)
	_update_display_mode_buttons(display_mode)

	var vsync_mode: int = _get_active_int("vsync_mode", VideoConfig.DEFAULT_VSYNC)
	_update_vsync_buttons(vsync_mode, display_mode)

	var fps_cap: int = _get_active_int("fps_limit", VideoConfig.DEFAULT_FPS)
	_select_fps_option(fps_cap)

	var screen_idx: int = _get_active_int("screen_index", 0)
	if screen_idx >= 0 and screen_idx < monitor_options.get_item_count():
		monitor_options.select(screen_idx)

	var native_res: Vector2i = VideoConfig.get_native_resolution(screen_idx)
	_populate_resolution_dropdown(native_res)
	var res_x: int = _get_active_int("resolution_x", native_res.x)
	var res_y: int = _get_active_int("resolution_y", native_res.y)
	_select_dropdown_text(resolution_options, str(res_x) + " x " + str(res_y))
	staged_display_changed.emit(false)


## Returns a copy of currently staged display changes that differ from active configuration.
func get_staged_display_changes() -> Dictionary:
	return _staged_display.duplicate(true)


## Returns true when one or more staged display settings differ from active configuration.
func has_staged_changes() -> bool:
	return not _staged_display.is_empty()


## Discards all staged display edits and resyncs UI widgets to active [GraphicsManager] state.
func discard_staged_changes() -> void:
	if _staged_display.is_empty():
		return
	load_settings()


## Configures unified [ButtonGroup] and pressed visual styles for display and VSync buttons.
func _setup_button_groups() -> void:
	var display_btns: Array[Button] = [
		fullscreen_button,
		borderless_button,
		windowed_button,
	]
	_configure_toggle_group(display_btns)

	var vsync_btns: Array[Button] = [
		vsync_disabled_button,
		vsync_enabled_button,
		vsync_adaptive_button,
	]
	_configure_toggle_group(vsync_btns)


## Applies [ButtonGroup] and consistent pressed styleboxes to a row of buttons.
func _configure_toggle_group(buttons: Array[Button]) -> void:
	var group: ButtonGroup = ButtonGroup.new()
	var pressed_style: StyleBoxFlat = StyleBoxFlat.new()
	pressed_style.bg_color = Color(0.06, 0.06, 0.07, 1.0)
	pressed_style.border_color = Color(0.3, 0.3, 0.35, 1.0)
	pressed_style.set_border_width_all(1)
	pressed_style.set_corner_radius_all(3)

	for btn: Button in buttons:
		if not is_instance_valid(btn):
			continue
		btn.toggle_mode = true
		btn.button_group = group
		btn.add_theme_stylebox_override("pressed", pressed_style)
		btn.add_theme_stylebox_override("hover_pressed", pressed_style)
		btn.add_theme_color_override("font_pressed_color", Color(0.7, 0.7, 0.7, 1.0))


## Refreshes localized dropdown labels while preserving active selections.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_populate_dropdowns()
		load_settings()


## Populates resolution, framerate cap, and monitor dropdown selectors.
func _populate_dropdowns() -> void:
	var screen_idx: int = GlobalSettings.get_setting_int("Settings", "screen_index", 0)
	_populate_resolution_dropdown(VideoConfig.get_native_resolution(screen_idx))

	fps_options.clear()
	for fps_label: String in VideoConfig.FPS_LIMITS.keys():
		fps_options.add_item(tr(fps_label))
		fps_options.set_item_metadata(fps_options.get_item_count() - 1, fps_label)

	monitor_options.clear()
	var screen_count: int = maxi(DisplayServer.get_screen_count(), 1)
	for idx: int in range(screen_count):
		monitor_options.add_item(tr("Monitor %d") % (idx + 1))


## Populates resolution dropdown including [param native_res] if not in [VideoConfig].
func _populate_resolution_dropdown(native_res: Vector2i) -> void:
	resolution_options.clear()
	var native_label: String = str(native_res.x) + " x " + str(native_res.y)
	var has_native: bool = false
	for res_label: String in VideoConfig.RESOLUTIONS.keys():
		if res_label == native_label:
			has_native = true
		resolution_options.add_item(res_label)
		resolution_options.set_item_metadata(resolution_options.get_item_count() - 1, res_label)
	if not has_native and native_res.x > 0 and native_res.y > 0:
		resolution_options.add_item(native_label)
		resolution_options.set_item_metadata(resolution_options.get_item_count() - 1, native_label)


## Connects UI widget signals using typed Callables.
func _connect_signals() -> void:
	fullscreen_button.pressed.connect(
		_on_display_mode_selected.bind(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
	)
	borderless_button.pressed.connect(
		_on_display_mode_selected.bind(DisplayServer.WINDOW_MODE_FULLSCREEN)
	)
	windowed_button.pressed.connect(
		_on_display_mode_selected.bind(DisplayServer.WINDOW_MODE_WINDOWED)
	)

	vsync_disabled_button.pressed.connect(
		_on_vsync_mode_selected.bind(DisplayServer.VSYNC_DISABLED)
	)
	vsync_enabled_button.pressed.connect(_on_vsync_mode_selected.bind(DisplayServer.VSYNC_ENABLED))
	vsync_adaptive_button.pressed.connect(
		_on_vsync_mode_selected.bind(DisplayServer.VSYNC_ADAPTIVE)
	)

	monitor_options.item_selected.connect(_on_monitor_selected)
	resolution_options.item_selected.connect(_on_resolution_selected)
	fps_options.item_selected.connect(_on_fps_selected)


## Updates display mode toggle button states without emitting signals.
func _update_display_mode_buttons(active_mode: int) -> void:
	fullscreen_button.set_pressed_no_signal(
		active_mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
	)
	borderless_button.set_pressed_no_signal(active_mode == DisplayServer.WINDOW_MODE_FULLSCREEN)
	windowed_button.set_pressed_no_signal(active_mode == DisplayServer.WINDOW_MODE_WINDOWED)
	#resolution_options.disabled = active_mode != DisplayServer.WINDOW_MODE_WINDOWED


## Updates VSync toggle button states without emitting signals or mutating [GraphicsManager].
func _update_vsync_buttons(active_vsync: int, display_mode: int) -> int:
	var is_exclusive: bool = display_mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
	vsync_adaptive_button.disabled = not is_exclusive

	if not is_exclusive and active_vsync == DisplayServer.VSYNC_ADAPTIVE:
		active_vsync = DisplayServer.VSYNC_ENABLED

	vsync_disabled_button.set_pressed_no_signal(active_vsync == DisplayServer.VSYNC_DISABLED)
	vsync_enabled_button.set_pressed_no_signal(active_vsync == DisplayServer.VSYNC_ENABLED)
	vsync_adaptive_button.set_pressed_no_signal(active_vsync == DisplayServer.VSYNC_ADAPTIVE)
	return active_vsync


## Selects the dropdown entry matching [param fps_cap].
func _select_fps_option(fps_cap: int) -> void:
	for idx: int in range(fps_options.get_item_count()):
		var label: String = SettingsControlHelpers.get_dropdown_canonical_value(fps_options, idx)
		if VideoConfig.FPS_LIMITS.get(label, -1) == fps_cap:
			fps_options.select(idx)
			return


## Selects the dropdown item matching [param target_text].
func _select_dropdown_text(dropdown: OptionButton, target_text: String) -> void:
	SettingsControlHelpers.select_dropdown_text(dropdown, target_text)


## Handles display mode button selection and stages the change without immediate apply.
func _on_display_mode_selected(mode: int) -> void:
	print("DisplaySection: Player staged display mode -> ", mode)
	_update_display_mode_buttons(mode)
	var cur_vsync: int = _get_effective_int("vsync_mode", VideoConfig.DEFAULT_VSYNC)
	var clamped_vsync: int = _update_vsync_buttons(cur_vsync, mode)
	_stage_value("display_mode", mode)
	if _staged_display.has("display_mode"):
		_staged_display["display_mode_user_set"] = true
	else:
		_staged_display.erase("display_mode_user_set")
	if clamped_vsync != cur_vsync:
		_stage_value("vsync_mode", clamped_vsync)
	staged_display_changed.emit(has_staged_changes())
	display_settings_changed.emit()


## Handles VSync mode button selection and stages the change without immediate apply.
func _on_vsync_mode_selected(mode: int) -> void:
	print("DisplaySection: Player staged VSync mode -> ", mode)
	var cur_display: int = _get_effective_int("display_mode", VideoConfig.DEFAULT_DISPLAY)
	var clamped_vsync: int = _update_vsync_buttons(mode, cur_display)
	_stage_value("vsync_mode", clamped_vsync)
	staged_display_changed.emit(has_staged_changes())
	display_settings_changed.emit()


## Handles target monitor selection and stages the change without immediate apply.
func _on_monitor_selected(index: int) -> void:
	print("DisplaySection: Player staged monitor index -> ", index)
	var native_res: Vector2i = VideoConfig.get_native_resolution(index)
	_populate_resolution_dropdown(native_res)
	var res_user_set: bool = _get_effective_bool("resolution_user_set", false)
	if not res_user_set:
		_stage_value("resolution_x", native_res.x)
		_stage_value("resolution_y", native_res.y)
		_select_dropdown_text(resolution_options, str(native_res.x) + " x " + str(native_res.y))
	else:
		var eff_x: int = _get_effective_int("resolution_x", native_res.x)
		var eff_y: int = _get_effective_int("resolution_y", native_res.y)
		_select_dropdown_text(resolution_options, str(eff_x) + " x " + str(eff_y))
	_stage_value("screen_index", index)
	staged_display_changed.emit(has_staged_changes())
	display_settings_changed.emit()


## Handles screen resolution selection and stages the change without immediate apply.
func _on_resolution_selected(index: int) -> void:
	var label: String = SettingsControlHelpers.get_dropdown_canonical_value(
		resolution_options, index
	)
	var res: Vector2i = _parse_resolution_label(label)
	print("DisplaySection: Player staged resolution -> ", res)
	_stage_value("resolution_x", res.x)
	_stage_value("resolution_y", res.y)
	if _staged_display.has("resolution_x") or _staged_display.has("resolution_y"):
		_staged_display["resolution_user_set"] = true
	else:
		_staged_display.erase("resolution_user_set")
	staged_display_changed.emit(has_staged_changes())
	display_settings_changed.emit()


## Parses a "W x H" resolution label into a [Vector2i].
func _parse_resolution_label(label: String) -> Vector2i:
	if VideoConfig.RESOLUTIONS.has(label):
		var preset_val: Variant = VideoConfig.RESOLUTIONS[label]
		if preset_val is Vector2i:
			return preset_val
	var parts: PackedStringArray = label.split("x")
	if parts.size() == 2:
		var w_str: String = parts[0].strip_edges()
		var h_str: String = parts[1].strip_edges()
		if w_str.is_valid_int() and h_str.is_valid_int():
			return Vector2i(w_str.to_int(), h_str.to_int())
	return VideoConfig.get_native_resolution(0)


## Handles framerate limit selection and stages the change without immediate apply.
func _on_fps_selected(index: int) -> void:
	var label: String = SettingsControlHelpers.get_dropdown_canonical_value(fps_options, index)
	var limit: int = VideoConfig.FPS_LIMITS.get(label, VideoConfig.DEFAULT_FPS)
	print("DisplaySection: Player staged FPS cap -> ", limit)
	_stage_value("fps_limit", limit)
	staged_display_changed.emit(has_staged_changes())
	display_settings_changed.emit()


## Stages [param value] for [param key], pruning it when it matches active config.
func _stage_value(key: String, value: Variant) -> void:
	var active_val: Variant = GraphicsManager.get_setting(key, null)
	if typeof(active_val) == typeof(value) and active_val == value:
		_staged_display.erase(key)
	else:
		_staged_display[key] = value


## Reads an integer setting from [GraphicsManager] with fallback to [GlobalSettings].
func _get_active_int(key: String, default_val: int) -> int:
	var raw: Variant = GraphicsManager.get_setting(key, null)
	if raw is int:
		return raw
	if raw is float:
		var f_val: float = raw
		return int(f_val)
	return GlobalSettings.get_setting_int("Settings", key, default_val)


## Reads the staged or active integer value for [param key].
func _get_effective_int(key: String, default_val: int) -> int:
	if _staged_display.has(key):
		var raw: Variant = _staged_display[key]
		if raw is int:
			return raw
	return _get_active_int(key, default_val)


## Reads the staged or active boolean value for [param key].
func _get_effective_bool(key: String, default_val: bool) -> bool:
	if _staged_display.has(key):
		var raw: Variant = _staged_display[key]
		if raw is bool:
			return raw
	var active_raw: Variant = GraphicsManager.get_setting(key, null)
	if active_raw is bool:
		return active_raw
	return GlobalSettings.get_setting_bool("Settings", key, default_val)
