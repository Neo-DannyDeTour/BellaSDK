## Controls accessibility, visual, and gameplay ergonomics options.
class_name AccessibilityPanel
extends Panel

## Emitted when staged display/UI scale changes become dirty or clean.
signal staged_display_changed(has_changes: bool)

## Section managing vision assist and high contrast silhouettes.
@export var vision_section: AccessibilityVisionSection

## Section managing environment adjustments and screen filters.
@export var visuals_section: AccessibilityVisualsSection

## Section managing display scale, typography, and FOV.
@export var display_ui_section: AccessibilityDisplayUISection

## Section managing gameplay controls, vibration, and sensitivity.
@export var controls_section: AccessibilityControlsSection

## Section managing subtitles, TTS, and mono audio mixing.
@export var subs_audio_section: AccessibilitySubsAudioSection

## TabContainer organizing settings sections into distinct tabs.
@export var settings_tabs: TabContainer


## Lifecycle initialization method orchestrating child components.
func _ready() -> void:
	print("AccessibilityPanel: Initializing accessibility panel.")
	_resolve_section_references()
	_connect_event_bus()
	_connect_tab_routing()
	_connect_section_hover_routing()
	if is_instance_valid(display_ui_section):
		display_ui_section.staged_ui_scale_changed.connect(_on_staged_ui_scale_changed)
	_load_all_sections()
	visible = true


## Disconnects global [Events] signals when exiting the scene tree.
func _exit_tree() -> void:
	if not is_instance_valid(Events):
		return
	if Events.colorblind_mode_changed.is_connected(_on_external_colorblind_changed):
		Events.colorblind_mode_changed.disconnect(_on_external_colorblind_changed)
	if Events.high_contrast_toggled.is_connected(_on_external_high_contrast_changed):
		Events.high_contrast_toggled.disconnect(_on_external_high_contrast_changed)
	if Events.photosensitivity_mode_toggled.is_connected(_on_external_photosensitivity_changed):
		Events.photosensitivity_mode_toggled.disconnect(_on_external_photosensitivity_changed)
	if Events.vision_assist_toggled.is_connected(_on_external_vision_assist_changed):
		Events.vision_assist_toggled.disconnect(_on_external_vision_assist_changed)
	if Events.font_scale_changed.is_connected(_on_font_scale_changed):
		Events.font_scale_changed.disconnect(_on_font_scale_changed)


## Resolves section node references via Scene Unique Names or subtree lookup.
func _resolve_section_references() -> void:
	print("AccessibilityPanel: Resolving section node references.")
	if vision_section == null:
		vision_section = get_node_or_null("%VisionSection") as AccessibilityVisionSection
	if vision_section == null:
		vision_section = find_child("VisionSection", true, false) as AccessibilityVisionSection
	if visuals_section == null:
		visuals_section = get_node_or_null("%VisualsSection") as AccessibilityVisualsSection
	if visuals_section == null:
		visuals_section = find_child("VisualsSection", true, false) as AccessibilityVisualsSection
	if display_ui_section == null:
		display_ui_section = get_node_or_null("%DisplayUISection") as AccessibilityDisplayUISection
	if display_ui_section == null:
		display_ui_section = (
			find_child("DisplayUISection", true, false) as AccessibilityDisplayUISection
		)
	if controls_section == null:
		controls_section = get_node_or_null("%ControlsSection") as AccessibilityControlsSection
	if controls_section == null:
		controls_section = (
			find_child("ControlsSection", true, false) as AccessibilityControlsSection
		)
	if subs_audio_section == null:
		subs_audio_section = get_node_or_null("%SubsAudioSection") as AccessibilitySubsAudioSection
	if subs_audio_section == null:
		subs_audio_section = (
			find_child("SubsAudioSection", true, false) as AccessibilitySubsAudioSection
		)
	if settings_tabs == null:
		settings_tabs = get_node_or_null("%SettingsTabs") as TabContainer
	if settings_tabs == null:
		settings_tabs = find_child("SettingsTabs", true, false) as TabContainer


## Connects tab selection events to toggle preview shaders.
func _connect_tab_routing() -> void:
	print("AccessibilityPanel: Connecting tab routing signals.")
	if is_instance_valid(settings_tabs):
		settings_tabs.tab_changed.connect(_on_tab_changed)


## Handles tab switching in [TabContainer] to disable preview shaders.
func _on_tab_changed(tab_index: int) -> void:
	print("AccessibilityPanel: Switched to tab index: ", tab_index)
	if not is_instance_valid(settings_tabs) or not is_instance_valid(vision_section):
		return
	var active_tab: Node = settings_tabs.get_child(tab_index)
	var is_vision_active: bool = (
		active_tab == vision_section or active_tab.is_ancestor_of(vision_section)
	)
	vision_section.set_preview_effects_active(is_vision_active)


## Connects mouse hover and focus events to toggle preview shaders.
func _connect_section_hover_routing() -> void:
	print("AccessibilityPanel: Binding section hover and focus routing.")
	var activate_preview: Callable = func() -> void:
		if is_instance_valid(vision_section):
			vision_section.set_preview_effects_active(true)
	var deactivate_preview: Callable = func() -> void:
		if is_instance_valid(vision_section):
			vision_section.set_preview_effects_active(false)

	if is_instance_valid(vision_section):
		vision_section.mouse_entered.connect(activate_preview)
		_connect_subtree_focus_entered(vision_section, activate_preview)

	var non_vision_sections: Array[Control] = [
		visuals_section, display_ui_section, controls_section, subs_audio_section
	]
	for section: Control in non_vision_sections:
		if is_instance_valid(section):
			section.mouse_entered.connect(deactivate_preview)
			_connect_subtree_focus_entered(section, deactivate_preview)


## Recursively connects [signal Control.focus_entered] on [param root] and descendants.
func _connect_subtree_focus_entered(root: Node, callback: Callable) -> void:
	if not is_instance_valid(root):
		return
	if root is Control:
		var ctrl: Control = root as Control
		if not ctrl.focus_entered.is_connected(callback):
			ctrl.focus_entered.connect(callback)
	for child: Node in root.get_children():
		_connect_subtree_focus_entered(child, callback)


## Delegates settings loading to each individual section controller.
func _load_all_sections() -> void:
	print("AccessibilityPanel: Loading all section configurations.")
	if is_instance_valid(vision_section):
		vision_section.load_settings()
	if is_instance_valid(visuals_section):
		visuals_section.load_settings()
	if is_instance_valid(display_ui_section):
		display_ui_section.load_settings()
	if is_instance_valid(controls_section):
		controls_section.load_settings()
	if is_instance_valid(subs_audio_section):
		subs_audio_section.load_settings()


## Subscribes to global [Events] bus signals to sync UI with commands.
func _connect_event_bus() -> void:
	print("AccessibilityPanel: Connecting to global Events bus.")
	Events.colorblind_mode_changed.connect(_on_external_colorblind_changed)
	Events.high_contrast_toggled.connect(_on_external_high_contrast_changed)
	Events.photosensitivity_mode_toggled.connect(_on_external_photosensitivity_changed)
	Events.vision_assist_toggled.connect(_on_external_vision_assist_changed)
	Events.font_scale_changed.connect(_on_font_scale_changed)


## Forwards external colorblind changes to the visuals section.
func _on_external_colorblind_changed(mode: int) -> void:
	print("AccessibilityPanel: Colorblind mode changed to: ", mode)
	if is_instance_valid(visuals_section):
		visuals_section.sync_external_colorblind(mode)


## Forwards external high contrast changes to visuals section.
func _on_external_high_contrast_changed(active: bool) -> void:
	print("AccessibilityPanel: High contrast toggled: ", active)
	if is_instance_valid(visuals_section):
		visuals_section.sync_external_high_contrast(active)


## Forwards external photosensitivity changes to visuals section.
func _on_external_photosensitivity_changed(active: bool) -> void:
	print("AccessibilityPanel: Photosensitivity toggled: ", active)
	if is_instance_valid(visuals_section):
		visuals_section.sync_external_photosensitivity(active)


## Forwards external vision assist toggle changes to vision section.
func _on_external_vision_assist_changed(active: bool) -> void:
	print("AccessibilityPanel: Vision assist toggled: ", active)
	if is_instance_valid(vision_section):
		vision_section.sync_external_vision_assist(active)


## Responds to global font scaling updates and refreshes panel theme caches.
func _on_font_scale_changed(scale_factor: float) -> void:
	print("AccessibilityPanel: Font scale changed: ", scale_factor)
	_propagate_theme_refresh(self)


## Notifies control nodes down subtree to invalidate theme caches.
func _propagate_theme_refresh(node: Node) -> void:
	if not is_instance_valid(node):
		return
	if node is Control:
		(node as Control).notification(Control.NOTIFICATION_THEME_CHANGED)
	for child: Node in node.get_children():
		_propagate_theme_refresh(child)


## Returns true if [member display_ui_section] holds staged UI scale edits.
func has_staged_display_changes() -> bool:
	return is_instance_valid(display_ui_section) and display_ui_section.has_staged_changes()


## Returns staged display edits from [member display_ui_section].
func get_staged_display_changes() -> Dictionary:
	if is_instance_valid(display_ui_section):
		return display_ui_section.get_staged_display_changes()
	return {}


## Discards staged UI scale edits and resyncs [member display_ui_section].
func discard_staged_display_changes() -> void:
	if is_instance_valid(display_ui_section):
		display_ui_section.discard_staged_changes()


## Reloads [member display_ui_section] from active [GraphicsManager] state.
func reload_display_ui_section() -> void:
	if is_instance_valid(display_ui_section):
		display_ui_section.load_settings()


## Resets all Accessibility settings to safe default values and refreshes all sections.
func reset_to_defaults() -> void:
	print("AccessibilityPanel: Resetting all accessibility settings to defaults.")
	if GraphicsManager.has_pending_display_transaction():
		GraphicsManager.rollback_display_transaction()
	discard_staged_display_changes()

	(
		GlobalSettings
		. save_settings_bulk(
			SettingsSchema.SECTION_SETTINGS,
			{
				"base_fov": AccessibilityDisplayUISection.DEFAULT_FOV,
				"disable_sprint_fov": AccessibilityDisplayUISection.DEFAULT_DISABLE_SPRINT_FOV,
				"ui_scale": AccessibilityDisplayUISection.DEFAULT_UI_SCALE,
				"font_mode": AccessibilityDisplayUISection.DEFAULT_FONT_MODE,
				"font_scale": AccessibilityDisplayUISection.DEFAULT_FONT_SCALE,
				"colorblind_mode": AccessibilityVisualsSection.DEFAULT_COLORBLIND_MODE,
				"screen_filter": AccessibilityVisualsSection.DEFAULT_SCREEN_FILTER,
				"brightness": AccessibilityVisualsSection.DEFAULT_BRIGHTNESS,
				"contrast": AccessibilityVisualsSection.DEFAULT_CONTRAST,
				"saturation": AccessibilityVisualsSection.DEFAULT_SATURATION,
				"gamma": AccessibilityVisualsSection.DEFAULT_GAMMA,
				"film_grain": AccessibilityVisualsSection.DEFAULT_FILM_GRAIN,
				"high_contrast": AccessibilityVisualsSection.DEFAULT_HIGH_CONTRAST,
				"outline_mode": AccessibilityVisualsSection.DEFAULT_OUTLINE_MODE,
				"outline_first_sight": AccessibilityVisualsSection.DEFAULT_OUTLINE_FIRST_SIGHT,
				"outline_periodic": AccessibilityVisualsSection.DEFAULT_OUTLINE_PERIODIC,
				"outline_color": AccessibilityVisualsSection.DEFAULT_OUTLINE_COLOR_INDEX,
				"outline_blink_speed": AccessibilityVisualsSection.DEFAULT_OUTLINE_BLINK_SPEED,
				"outline_min_intensity": AccessibilityVisualsSection.DEFAULT_OUTLINE_MIN_INTENSITY,
				"outline_max_intensity": AccessibilityVisualsSection.DEFAULT_OUTLINE_MAX_INTENSITY,
				"outline_interval": AccessibilityVisualsSection.DEFAULT_OUTLINE_INTERVAL,
				"outline_duration": AccessibilityVisualsSection.DEFAULT_OUTLINE_DURATION,
			},
			false
		)
	)

	(
		GlobalSettings
		. save_settings_bulk(
			SettingsSchema.SECTION_ACCESSIBILITY,
			{
				"photosensitivity": AccessibilityVisualsSection.DEFAULT_PHOTOSENSITIVITY,
				SettingsSchema.KEY_REDUCE_MOTION: SettingsSchema.DEFAULT_REDUCE_MOTION,
				SettingsSchema.KEY_TOGGLE_CROUCH: SettingsSchema.DEFAULT_TOGGLE_CROUCH,
				SettingsSchema.KEY_TOGGLE_SPRINT: SettingsSchema.DEFAULT_TOGGLE_SPRINT,
				SettingsSchema.KEY_CANCEL_CROUCH_ON_JUMP:
				SettingsSchema.DEFAULT_CANCEL_CROUCH_ON_JUMP,
				SettingsSchema.KEY_INFINITE_SWIM: SettingsSchema.DEFAULT_INFINITE_SWIM,
				SettingsSchema.KEY_INFINITE_AMMO: SettingsSchema.DEFAULT_INFINITE_AMMO,
				SettingsSchema.KEY_TTS_ENABLED: SettingsSchema.DEFAULT_TTS_ENABLED,
				SettingsSchema.KEY_SUBTITLES_ENABLED:
				AccessibilitySubsAudioSection.DEFAULT_SUBTITLES_ENABLED,
				SettingsSchema.KEY_SUBTITLE_SIZE: AccessibilitySubsAudioSection.DEFAULT_SUB_SIZE,
				SettingsSchema.KEY_SUBTITLE_BG_OPACITY:
				AccessibilitySubsAudioSection.DEFAULT_SUB_BG_OPACITY,
				SettingsSchema.KEY_SUBTITLE_TEXT_COLOR:
				AccessibilitySubsAudioSection.DEFAULT_SUB_COLOR_INDEX,
				SettingsSchema.KEY_SUBTITLE_BG_COLOR:
				AccessibilitySubsAudioSection.DEFAULT_SUB_BG_COLOR_INDEX,
				SettingsSchema.KEY_SUBTITLE_SPEAKER_COLOR:
				AccessibilitySubsAudioSection.DEFAULT_SUB_SPEAKER_COLOR_INDEX,
				SettingsSchema.KEY_SUBTITLE_SHOW_NAMES:
				AccessibilitySubsAudioSection.DEFAULT_SUB_SHOW_NAMES,
				SettingsSchema.KEY_SUBTITLE_COLORS:
				AccessibilitySubsAudioSection.DEFAULT_SUB_COLORS,
			},
			false
		)
	)

	var vision_defaults: Dictionary = {
		SettingsSchema.KEY_VISION_ASSIST_ENABLED: AccessibilityVisionSection.DEFAULT_VISION_ASSIST,
		SettingsSchema.KEY_VISION_ASSIST_MODE:
		AccessibilityVisionSection.DEFAULT_VISION_ASSIST_MODE,
	}
	for grp_key: String in SettingsSchema.VISION_GROUP_DEFAULT_COLORS.keys():
		vision_defaults[SettingsSchema.get_vision_color_key(grp_key)] = (
			SettingsSchema.VISION_GROUP_DEFAULT_COLORS[grp_key]
		)
	GlobalSettings.save_settings_bulk(SettingsSchema.SECTION_VISION_ASSIST, vision_defaults, false)

	(
		GlobalSettings
		. save_settings_bulk(
			SettingsSchema.SECTION_GAMEPLAY,
			{
				SettingsSchema.KEY_AIM_ASSIST_MODE: SettingsSchema.DEFAULT_AIM_ASSIST_MODE,
				SettingsSchema.KEY_AIM_ASSIST_AMOUNT:
				AccessibilityControlsSection.DEFAULT_AIM_ASSIST_AMOUNT,
				SettingsSchema.KEY_VIBRATION_STRENGTH:
				AccessibilityControlsSection.DEFAULT_VIBRATION,
			},
			false
		)
	)
	(
		GlobalSettings
		. save_settings_bulk(
			SettingsSchema.SECTION_CONTROLS,
			{
				SettingsSchema.KEY_INVERT_Y: SettingsSchema.DEFAULT_INVERT_Y,
				SettingsSchema.KEY_MOUSE_SENSITIVITY: SettingsSchema.DEFAULT_MOUSE_SENSITIVITY,
			},
			false
		)
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_AUDIO,
		SettingsSchema.KEY_MONO_AUDIO,
		SettingsSchema.DEFAULT_MONO_AUDIO,
		true
	)

	GraphicsManager.set_setting("ui_scale", AccessibilityDisplayUISection.DEFAULT_UI_SCALE)
	SettingsBootApplier.apply_mono_audio(SettingsSchema.DEFAULT_MONO_AUDIO)

	if is_instance_valid(Events):
		var font_ids: Array[String] = GlobalSettings.get_font_ids()
		if not font_ids.is_empty():
			Events.font_changed.emit(font_ids[0])
		Events.font_scale_changed.emit(AccessibilityDisplayUISection.DEFAULT_FONT_SCALE)
		Events.colorblind_mode_changed.emit(AccessibilityVisualsSection.DEFAULT_COLORBLIND_MODE)
		Events.high_contrast_toggled.emit(AccessibilityVisualsSection.DEFAULT_HIGH_CONTRAST)
		Events.photosensitivity_mode_toggled.emit(
			AccessibilityVisualsSection.DEFAULT_PHOTOSENSITIVITY
		)
		Events.reduce_motion_toggled.emit(SettingsSchema.DEFAULT_REDUCE_MOTION)
		Events.screen_filter_changed.emit("off")
		Events.vision_assist_toggled.emit(AccessibilityVisionSection.DEFAULT_VISION_ASSIST)
		Events.infinite_swim_toggled.emit(SettingsSchema.DEFAULT_INFINITE_SWIM)
		Events.infinite_ammo_toggled.emit(SettingsSchema.DEFAULT_INFINITE_AMMO)
		Events.aim_assist_mode_changed.emit(SettingsSchema.DEFAULT_AIM_ASSIST_MODE)

	_load_all_sections()


## Forwards staged UI scale state changes from [member display_ui_section].
func _on_staged_ui_scale_changed(has_changes: bool) -> void:
	staged_display_changed.emit(has_changes)


## Refreshes docked diorama cameras and syncs preview shader with the active sub-tab.
func _setup_diorama_cameras() -> void:
	print("AccessibilityPanel: Refreshing diorama cameras.")
	if is_instance_valid(vision_section):
		vision_section.cache_diorama_cameras()
		var is_vision_active: bool = false
		if is_instance_valid(settings_tabs):
			var active_tab: Control = settings_tabs.get_current_tab_control()
			if is_instance_valid(active_tab):
				is_vision_active = (
					active_tab == vision_section or active_tab.is_ancestor_of(vision_section)
				)
		vision_section.set_preview_effects_active(is_vision_active)
	if is_instance_valid(display_ui_section):
		display_ui_section.apply_current_fov_to_preview()
