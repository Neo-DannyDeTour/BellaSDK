## Coordinates video sub-panels, preset synchronization, and restart dialogs.
class_name VideoOptions
extends Panel

## Emitted when staged display changes in [DisplaySection] become dirty or clean.
signal staged_display_changed(has_changes: bool)

## Cached pending rendering driver identifier chosen before application restart.
var _pending_renderer: String = ""

## Cached pending GPU adapter hardware index chosen before application restart.
var _pending_gpu_index: int = -1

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

	resized.connect(_on_panel_resized)
	_on_panel_resized()

	display_section.display_settings_changed.connect(_on_display_settings_changed)
	display_section.staged_display_changed.connect(_on_staged_display_changed)
	quality_section.preset_changed.connect(_on_preset_changed)
	quality_section.quality_settings_changed.connect(_on_pipeline_settings_changed)
	effects_section.effects_settings_changed.connect(_on_pipeline_settings_changed)
	hardware_section.restart_required.connect(_on_restart_required)
	restart_dialog.confirmed.connect(_on_restart_dialog_confirmed)

	if not GraphicsManager.settings_changed.is_connected(_on_external_settings_changed):
		GraphicsManager.settings_changed.connect(_on_external_settings_changed)


## Disconnects global signals and ensures diorama sleeps when removed from scene tree.
func _exit_tree() -> void:
	print("VideoOptions: Exiting tree; disconnecting global signals.")
	if GraphicsManager.settings_changed.is_connected(_on_external_settings_changed):
		GraphicsManager.settings_changed.disconnect(_on_external_settings_changed)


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


## Displays the restart confirmation dialog when GPU or renderer backend changes.
func _on_restart_required(msg: String, rend_key: String, gpu_idx: int) -> void:
	print("VideoOptions: Prompting player for application restart.")
	_pending_renderer = rend_key
	_pending_gpu_index = gpu_idx
	restart_dialog.dialog_text = msg
	restart_dialog.popup_centered()


## Persists renderer or GPU launch flags and restarts the process.
func _on_restart_dialog_confirmed() -> void:
	print("VideoOptions: Restart confirmed; saving hardware flags and restarting.")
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
