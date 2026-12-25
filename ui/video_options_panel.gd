## Coordinates video sub-panels, preset synchronization, and restart dialogs.
class_name VideoOptions
extends Panel

## Emitted when staged display changes in [DisplaySection] become dirty or clean.
signal staged_display_changed(has_changes: bool)

## Cached pending rendering driver identifier chosen before application restart.
var _pending_renderer: String = ""

## Cached pending GPU adapter hardware index chosen before application restart.
var _pending_gpu_index: int = -1

## Active translation key for the restart confirmation dialog body.
var _pending_restart_body_key: String = ""

## Active format arguments for the restart confirmation dialog body.
var _pending_restart_body_args: Array = []

## Focus owner captured before opening [member restart_dialog].
var _pre_restart_focus_owner: Control = null

## Guard flag preventing recursive signal loops during bulk preset or default resets.
var _is_applying_batch: bool = false

## Reference to the display settings sub-section [DisplaySection].
@onready var display_section: DisplaySection = %DisplaySection

## Reference to the quality settings sub-section [QualitySection].
@onready var quality_section: QualitySection = %QualitySection

## Reference to the effects settings sub-section [EffectsSection].
@onready var effects_section: EffectsSection = %EffectsSection

## Reference to the hardware settings sub-section [HardwareSection].
@onready var hardware_section: HardwareSection = %HardwareSection

## Reference to the application restart confirmation [ConfirmationDialog].
@onready var restart_dialog: ConfirmationDialog = %RestartDialog

## Reference to the diorama preview socket [Control].
@onready var diorama_socket: Control = %VideoDioramaSocket


## Connects sub-section events and synchronizes initial state with [GraphicsManager].
func _ready() -> void:
	print("VideoOptions: Initializing video options panel coordinator.")
	set_process(false)
	set_physics_process(false)

	if is_instance_valid(restart_dialog):
		restart_dialog.hide()
		SettingsControlHelpers.register_localized_modal(
			restart_dialog, "Restart Required", "Restart", "Cancel"
		)

	resized.connect(_on_panel_resized)
	visibility_changed.connect(_on_visibility_changed)
	_on_panel_resized()

	display_section.display_settings_changed.connect(_on_display_settings_changed)
	display_section.staged_display_changed.connect(_on_staged_display_changed)
	quality_section.preset_changed.connect(_on_preset_changed)
	quality_section.quality_settings_changed.connect(_on_pipeline_settings_changed)
	effects_section.effects_settings_changed.connect(_on_pipeline_settings_changed)
	hardware_section.restart_required.connect(_on_restart_required)
	if is_instance_valid(restart_dialog):
		restart_dialog.confirmed.connect(_on_restart_dialog_confirmed)
		restart_dialog.canceled.connect(_on_restart_dialog_canceled)

	if not GraphicsManager.settings_changed.is_connected(_on_external_settings_changed):
		GraphicsManager.settings_changed.connect(_on_external_settings_changed)


## Disconnects global signals and ensures diorama sleeps when removed from scene tree.
func _exit_tree() -> void:
	print("VideoOptions: Exiting tree; disconnecting global signals.")
	if GraphicsManager.settings_changed.is_connected(_on_external_settings_changed):
		GraphicsManager.settings_changed.disconnect(_on_external_settings_changed)


## Refreshes localized restart confirmation dialog text when the active locale changes.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		if not _pending_renderer.is_empty() and not _pending_restart_body_key.is_empty():
			SettingsControlHelpers.set_localized_modal_body(
				restart_dialog, _pending_restart_body_key, _resolve_restart_body_args()
			)
		else:
			SettingsControlHelpers.refresh_localized_modal(restart_dialog)


## Resets all video settings to the default "Ultra" preset and refreshes all sub-sections.
func reset_to_defaults() -> void:
	print("VideoOptions: Resetting video settings to 'Ultra' defaults.")
	_is_applying_batch = true
	if GraphicsManager.has_pending_display_transaction():
		GraphicsManager.rollback_display_transaction()
	GraphicsManager.reset_to_defaults()
	display_section.load_settings()
	quality_section.load_settings()
	effects_section.load_settings()
	hardware_section.load_settings()
	_is_applying_batch = false


## Returns true when [DisplaySection] holds unapplied display edits.
func has_staged_display_changes() -> bool:
	return is_instance_valid(display_section) and display_section.has_staged_changes()


## Returns the staged display edits dictionary from [DisplaySection].
func get_staged_display_changes() -> Dictionary:
	if is_instance_valid(display_section):
		return display_section.get_staged_display_changes()
	return {}


## Discards staged display edits and resyncs [DisplaySection] widgets.
func discard_staged_display_changes() -> void:
	if is_instance_valid(display_section):
		display_section.discard_staged_changes()


## Reloads [DisplaySection] widgets from active [GraphicsManager] state.
func reload_display_section() -> void:
	if is_instance_valid(display_section):
		display_section.load_settings()


## Forwards staged display state changes from [DisplaySection].
func _on_staged_display_changed(has_changes: bool) -> void:
	staged_display_changed.emit(has_changes)


## Handles display setting edits from [DisplaySection] (staged until explicit Apply).
func _on_display_settings_changed() -> void:
	if _is_applying_batch:
		return


## Handles quality or effect setting updates from [QualitySection] or [EffectsSection].
func _on_pipeline_settings_changed() -> void:
	if _is_applying_batch:
		return
	if GraphicsManager.is_diorama_active:
		GraphicsManager.update_diorama_preview()
	else:
		GraphicsManager.commit_gameplay_pipeline()


## Applies a master quality preset across [QualitySection], [EffectsSection], and [GraphicsManager].
func _on_preset_changed(preset: String) -> void:
	if _is_applying_batch:
		return

	print("VideoOptions: Master preset selected -> ", preset)
	if not VideoConfig.PRESETS.has(preset):
		return

	_is_applying_batch = true
	GraphicsManager.apply_preset(preset)
	var raw_preset: Variant = VideoConfig.PRESETS[preset]
	var preset_data: Dictionary = raw_preset if raw_preset is Dictionary else {}
	quality_section.apply_preset_dict(preset_data)
	effects_section.apply_preset_dict(preset_data)
	_is_applying_batch = false


## Synchronizes UI widgets if [GraphicsManager] state changes externally.
func _on_external_settings_changed(_config: Dictionary) -> void:
	if _is_applying_batch:
		return


## Closes [member restart_dialog] if open, clears pending state, and restores prior focus.
func close_active_dialog() -> bool:
	if is_instance_valid(restart_dialog) and restart_dialog.visible:
		restart_dialog.hide()
		_on_restart_dialog_canceled(true)
		return true
	return false


## Handles cancel input for an open restart dialog when tested standalone outside MainMenu.
func _input(event: InputEvent) -> void:
	if not visible:
		return
	if is_instance_valid(restart_dialog) and restart_dialog.visible:
		if _is_cancel_dialog_event(event):
			close_active_dialog()
			var vp: Viewport = get_viewport()
			if vp != null:
				vp.set_input_as_handled()


## Returns true when [param event] cancels an open confirmation dialog (ui_cancel or Gamepad B).
func _is_cancel_dialog_event(event: InputEvent) -> bool:
	if event.is_action_pressed("ui_cancel"):
		return true
	if event is InputEventJoypadButton:
		var joy_btn: InputEventJoypadButton = event
		if joy_btn.is_pressed() and joy_btn.button_index == JOY_BUTTON_B:
			return true
	return false


## Closes [member restart_dialog] and clears pending restart state when panel loses visibility.
func _on_visibility_changed() -> void:
	if is_visible_in_tree():
		return
	if is_instance_valid(restart_dialog) and restart_dialog.visible:
		restart_dialog.hide()
		_on_restart_dialog_canceled(false)
	else:
		_pending_renderer = ""
		_pending_gpu_index = -1
		_pending_restart_body_key = ""
		_pending_restart_body_args.clear()
		_pre_restart_focus_owner = null


## Displays the restart confirmation dialog when GPU or renderer backend changes.
func _on_restart_required(
	body_key: String, rend_key: String, gpu_idx: int, body_args: Array = []
) -> void:
	print("VideoOptions: Prompting player for application restart.")
	var vp: Viewport = get_viewport()
	_pre_restart_focus_owner = vp.gui_get_focus_owner() if vp != null else null
	_pending_renderer = rend_key
	_pending_gpu_index = gpu_idx
	_pending_restart_body_key = body_key
	_pending_restart_body_args = body_args.duplicate()
	if not is_instance_valid(restart_dialog):
		return
	SettingsControlHelpers.set_localized_modal_body(
		restart_dialog, body_key, _resolve_restart_body_args()
	)
	restart_dialog.popup_centered()
	var cancel_btn: Button = restart_dialog.get_cancel_button()
	if is_instance_valid(cancel_btn) and cancel_btn.is_visible_in_tree():
		cancel_btn.grab_focus()
	else:
		var ok_btn: Button = restart_dialog.get_ok_button()
		if is_instance_valid(ok_btn) and ok_btn.is_visible_in_tree():
			ok_btn.grab_focus()


## Resolves localized format arguments for the pending restart confirmation dialog body.
func _resolve_restart_body_args() -> Array:
	if _pending_restart_body_args.is_empty():
		return []
	if not _pending_renderer.is_empty():
		var translated_args: Array = []
		for arg: Variant in _pending_restart_body_args:
			translated_args.append(tr(str(arg)))
		return translated_args
	return _pending_restart_body_args.duplicate()


## Clears pending restart state when [member restart_dialog] is canceled and restores focus.
func _on_restart_dialog_canceled(restore_focus: bool = true) -> void:
	_pending_renderer = ""
	_pending_gpu_index = -1
	_pending_restart_body_key = ""
	_pending_restart_body_args.clear()
	var target_ctrl: Control = _pre_restart_focus_owner
	_pre_restart_focus_owner = null
	if restore_focus and is_instance_valid(target_ctrl) and target_ctrl.is_visible_in_tree():
		target_ctrl.grab_focus()


## Persists renderer or GPU launch flags and restarts the process.
func _on_restart_dialog_confirmed() -> void:
	print("VideoOptions: Restart confirmed; saving hardware flags and restarting.")
	_pre_restart_focus_owner = null
	var restart_args: Array[String] = []

	if not _pending_renderer.is_empty():
		GlobalSettings.save_setting("Settings", "renderer", _pending_renderer, true)
		var driver_val: String = "opengl3" if _pending_renderer == "gl_compatibility" else "vulkan"
		restart_args.append("--rendering-driver")
		restart_args.append(driver_val)

	if _pending_gpu_index >= 0:
		GlobalSettings.save_setting("Settings", "gpu_adapter_index", _pending_gpu_index, true)
		ProjectSettings.set_setting("rendering/vulkan/rendering_device/device", _pending_gpu_index)
		restart_args.append("--gpu-index")
		restart_args.append(str(_pending_gpu_index))

	GlobalSettings.flush_to_disk()
	OS.set_restart_on_exit(true, PackedStringArray(restart_args))
	get_tree().quit()


## Adapts diorama preview socket sizing for compact and 1280x780 viewports.
func _on_panel_resized() -> void:
	if not is_instance_valid(diorama_socket):
		return
	var compact: bool = size.x < 760.0 or size.y < 520.0
	diorama_socket.visible = not compact
	if compact:
		diorama_socket.custom_minimum_size = Vector2.ZERO
		return
	var target_width: float = clampf(size.x * 0.36, 360.0, 560.0)
	var target_height: float = clampf(size.y * 0.65, 320.0, 480.0)
	diorama_socket.custom_minimum_size = Vector2(target_width, target_height)
