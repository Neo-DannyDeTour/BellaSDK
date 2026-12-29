## Coordinates options category tabs, diorama sandbox isolation, and preview camera routing.
class_name OptionsRouter
extends Control

## Emitted when the player clicks the master back button to exit the options menu.
signal back_requested

## Emitted when a category settings panel is lazily instantiated or adopted.
signal panel_instantiated(panel: Panel)

## Scene path for the video settings panel loaded on demand.
const VIDEO_PANEL_SCENE_PATH: String = "res://ui/video_options_panel.tscn"

## Scene path for the audio settings panel loaded on demand.
const AUDIO_PANEL_SCENE_PATH: String = "res://ui/audio_panel.tscn"

## Scene path for the gameplay settings panel loaded on demand.
const GAMEPLAY_PANEL_SCENE_PATH: String = "res://ui/GameplayPanel.tscn"

## Scene path for the controls settings panel loaded on demand.
const CONTROLS_PANEL_SCENE_PATH: String = "res://ui/controls_panel.tscn"

## Scene path for the accessibility settings panel loaded on demand.
const ACCESSIBILITY_PANEL_SCENE_PATH: String = "res://ui/accessibility_panel.tscn"

## Ordered scene paths for the five category settings panels.
const PANEL_SCENE_PATHS: Array[String] = [
	VIDEO_PANEL_SCENE_PATH,
	AUDIO_PANEL_SCENE_PATH,
	GAMEPLAY_PANEL_SCENE_PATH,
	CONTROLS_PANEL_SCENE_PATH,
	ACCESSIBILITY_PANEL_SCENE_PATH,
]

## Ordered unique node names used when adopting pre-existing mock panels.
const PANEL_UNIQUE_NAMES: Array[String] = [
	"%VideoOptionsPanel",
	"%AudioPanel",
	"%GameplayPanel",
	"%ControlsPanel",
	"%AccessibilityPanel",
]

## Visual layer bitmask assigned to diorama preview geometry (3D Render Layer 11).
const PREVIEW_LAYER_MASK: int = 1 << 10

## Visual layer bitmask assigned to volumetric fog volumes (3D Render Layer 10).
const VOLUMETRIC_LAYER_MASK: int = CollisionLayers.RENDER_MASK_VOLUMETRICS

## Path to the 3D diorama scene loaded on demand inside the isolated preview SubViewport.
const SETTINGS_LEVEL_SCENE_PATH: String = "res://player/settings_level.tscn"

## Fallback preview color used for diorama displays on clean clones without production assets.
const FALLBACK_PREVIEW_COLOR: Color = Color(0.1, 0.11, 0.14, 1.0)

## Preferred font size for options category tab buttons at 1280x780.
const HEADER_TAB_MAX_FONT_SIZE: int = 24

## Floor font size for options category tab buttons when wide fonts or locales are active.
const HEADER_TAB_MIN_FONT_SIZE: int = 14

## Minimum horizontal width reserved for the settings search input in TopHeaderBar.
const HEADER_SEARCH_MIN_WIDTH: float = 200.0

## Default horizontal width reserved for each visible tab-switch prompt icon in TopHeaderBar.
const HEADER_PROMPT_ICON_MIN_WIDTH: float = 32.0

## Custom dialog action identifier for discarding staged display edits on Options exit.
const ACTION_DISCARD_CHANGES: StringName = &"discard_changes"

## Fill color for the pending-edit indicator dot displayed on tabs with staged display changes.
const PENDING_INDICATOR_COLOR: Color = Color(0.95, 0.72, 0.2, 1.0)

## Border color for the pending-edit indicator dot displayed on tabs with staged display changes.
const PENDING_INDICATOR_BORDER_COLOR: Color = Color(0.12, 0.1, 0.08, 0.95)

## Cached reference to the primary graphics preview camera in the diorama.
var _graphics_camera: Camera3D = null

## Re-entrancy guard while adjusting TopHeaderBar tab typography.
var _is_fitting_header: bool = false

## Currently active category settings panel.
var _current_panel: Panel = null

## Cached reference to the preview post-process shader canvas layer.
var _preview_layer: CanvasLayer = null

## Cached list of vision assist silhouette meshes inside the diorama.
var _vision_meshes: Array[MeshInstance3D] = []

## Cached array of all cameras residing inside the diorama scene.
var _all_diorama_cameras: Array[Camera3D] = []

## Cached array of all [WorldEnvironment] nodes residing inside the diorama scene.
var _diorama_world_environments: Array[WorldEnvironment] = []

## Cached array of all [Light3D] nodes residing inside the diorama scene.
var _diorama_lights: Array[Light3D] = []

## Cached duplicated [Environment] resource bound to the diorama [World3D].
var _diorama_environment: Environment = null

## Tracks whether the instantiated diorama is currently kept alive in dormant sleep state.
var _is_diorama_sleeping: bool = false

## Cached runtime instance of the diorama 3D level.
var _instantiated_diorama: Node3D = null

## Backing reference to the video settings panel.
var _video_panel: Panel = null

## Backing reference to the audio settings panel.
var _audio_panel: Panel = null

## Backing reference to the gameplay settings panel.
var _gameplay_panel: Panel = null

## Backing reference to the controls settings panel.
var _controls_panel: Panel = null

## Backing reference to the accessibility settings panel.
var _accessibility_panel: Panel = null

## Reference to the video settings panel, lazily instantiated on first access.
var video_panel: Panel:
	get:
		return _ensure_panel(0)
	set(value):
		_video_panel = value

## Reference to the audio settings panel, lazily instantiated on first access.
var audio_panel: Panel:
	get:
		return _ensure_panel(1)
	set(value):
		_audio_panel = value

## Reference to the gameplay settings panel, lazily instantiated on first access.
var gameplay_panel: Panel:
	get:
		return _ensure_panel(2)
	set(value):
		_gameplay_panel = value

## Reference to the controls settings panel, lazily instantiated on first access.
var controls_panel: Panel:
	get:
		return _ensure_panel(3)
	set(value):
		_controls_panel = value

## Reference to the accessibility settings panel, lazily instantiated on first access.
var accessibility_panel: Panel:
	get:
		return _ensure_panel(4)
	set(value):
		_accessibility_panel = value

## Container hosting lazily instantiated category settings panels.
@onready var settings_area: Control = get_node_or_null("%SettingsArea") as Control

## Category tab button for video settings.
@onready var video_button: Button = %VideoButton

## Category tab button for audio settings.
@onready var audio_button: Button = %AudioButton

## Category tab button for gameplay settings.
@onready var gameplay_button: Button = (
	%GameplayPanelButton if has_node("%GameplayPanelButton") else %GameplayButton
)

## Category tab button for controls settings.
@onready var controls_button: Button = %ControlsButton

## Category tab button for accessibility settings.
@onready var accessibility_button: Button = %AccessibilityButton

## Top horizontal bar holding category tabs and the search field.
@onready var header_bar: HBoxContainer = find_child("TopHeaderBar", true, false) as HBoxContainer

## Container holding the five category tab buttons.
@onready var tab_buttons_container: HBoxContainer = get_node_or_null("%TabButtons") as HBoxContainer

## Left shoulder button prompt icon flanking [member tab_buttons_container].
@onready
var tab_prev_prompt_icon: TextureRect = get_node_or_null("%TabPrevPromptIcon") as TextureRect

## Right shoulder button prompt icon flanking [member tab_buttons_container].
@onready
var tab_next_prompt_icon: TextureRect = get_node_or_null("%TabNextPromptIcon") as TextureRect

## Search input inside TopHeaderBar.
@onready var settings_search_edit: LineEdit = get_node_or_null("%SettingsSearchEdit") as LineEdit

## Master back button returning the player to the main/pause menu.
@onready var master_back_button: Button = %MasterBackButton

## Reset to defaults button for active settings panels.
@onready var reset_defaults_button: Button = %ResetDefaultsButton

## Button to apply staged display changes with a 15-second confirmation countdown.
@onready var apply_changes_button: Button = get_node_or_null("%ApplyChangesButton") as Button

## Button to discard staged display changes without applying them.
@onready var cancel_changes_button: Button = get_node_or_null("%CancelChangesButton") as Button

## Confirmation dialog prompting the player to keep or revert applied display changes.
@onready var display_revert_dialog: ConfirmationDialog = (
	get_node_or_null("%DisplayRevertDialog") as ConfirmationDialog
)

## Countdown message label embedded in [member display_revert_dialog].
@onready var display_revert_label: Label = get_node_or_null("%DisplayRevertLabel") as Label

## Countdown progress bar embedded in [member display_revert_dialog].
@onready var display_revert_progress_bar: ProgressBar = (
	get_node_or_null("%DisplayRevertProgressBar") as ProgressBar
)

## Cached human-readable summary of the currently applied display batch.
var _active_display_batch_summary: String = ""

## Cached staged display changes dictionary for re-translating the active summary on locale switch.
var _active_display_batch_changes: Dictionary = {}

## Cached remaining countdown seconds for refreshing the display revert dialog on locale switch.
var _active_display_revert_seconds: int = 0

## Confirmation dialog prompting the player when exiting Options with staged display edits.
var unsaved_display_dialog: ConfirmationDialog = null

## Summary message label embedded in [member unsaved_display_dialog].
var unsaved_display_label: Label = null

## Custom Discard Changes button embedded in [member unsaved_display_dialog].
var _unsaved_discard_button: Button = null

## Tracks whether Options should close once the active display transaction is confirmed.
var _pending_exit_after_apply: bool = false

## Previously focused control restored when the player stays in Options from the exit dialog.
var _unsaved_dialog_return_focus: Control = null

## Pending-edit badge indicator attached to [member video_button].
var _video_pending_indicator: Panel = null

## Pending-edit badge indicator attached to [member accessibility_button].
var _accessibility_pending_indicator: Panel = null

## TextureRect displaying the live diorama inside the video settings panel.
var video_display: TextureRect = null

## TextureRect displaying the live diorama inside the accessibility settings panel.
var access_display: TextureRect = null

## Isolated SubViewport hosting the 3D settings diorama.
@onready
var diorama_viewport: SubViewport = find_child("DioramaViewport", true, false) as SubViewport


## Initializes the options router, configures the isolated diorama sandbox, and binds tabs.
func _ready() -> void:
	print("OptionsRouter: Initializing options router and diorama sandbox.")
	set_process(false)
	set_physics_process(false)

	_isolate_viewport_scenario()
	_adopt_existing_panels()
	_connect_tab_buttons()
	_wire_tab_focus_neighbors()
	_bind_nested_tab_containers()

	if is_instance_valid(UIFocusManager):
		if not UIFocusManager.input_modality_changed.is_connected(_on_input_modality_changed):
			UIFocusManager.input_modality_changed.connect(_on_input_modality_changed)
	if is_instance_valid(InputHelper):
		if not InputHelper.controller_family_changed.is_connected(_on_controller_family_changed):
			InputHelper.controller_family_changed.connect(_on_controller_family_changed)

	if is_instance_valid(master_back_button):
		master_back_button.pressed.connect(_on_master_back_pressed)

	if is_instance_valid(reset_defaults_button):
		reset_defaults_button.pressed.connect(_on_reset_defaults_pressed)

	if is_instance_valid(apply_changes_button):
		apply_changes_button.pressed.connect(_on_apply_changes_pressed)

	if is_instance_valid(cancel_changes_button):
		cancel_changes_button.pressed.connect(_on_cancel_changes_pressed)

	_configure_display_revert_dialog()
	_configure_unsaved_display_dialog()
	_setup_tab_pending_indicators()
	_connect_staged_display_signals()

	visibility_changed.connect(_on_visibility_changed)
	resized.connect(_fit_header_tab_typography)
	_current_panel = _video_panel
	_update_reset_button_visibility()
	_update_display_action_buttons()
	_route_diorama_view(_current_panel)
	_evaluate_diorama_state()
	_refresh_tab_prompt_icons()
	_fit_header_tab_typography.call_deferred()


## Handles gamepad bumper and keyboard tab-cycling shortcuts and search focus shortcut.
func _input(event: InputEvent) -> void:
	if event == null:
		return

	var tab_delta: int = _get_tab_switch_delta(event)
	var is_search_shortcut: bool = tab_delta == 0 and _is_search_focus_shortcut(event)
	if tab_delta == 0 and not is_search_shortcut:
		return

	if not is_visible_in_tree():
		return
	if is_controls_remapping() or has_active_dialog() or _is_text_input_focused():
		return

	var vp: Viewport = get_viewport()
	if tab_delta != 0:
		cycle_tab(tab_delta)
		if is_instance_valid(vp):
			vp.set_input_as_handled()
		return

	if is_search_shortcut and is_instance_valid(settings_search_edit):
		if settings_search_edit.is_visible_in_tree():
			settings_search_edit.grab_focus()
			if is_instance_valid(vp):
				vp.set_input_as_handled()


## Refits header tab typography and refreshes localized modal dialogs when locale or theme changes.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		if is_node_ready():
			_refresh_localized_dialogs()
			_fit_header_tab_typography.call_deferred()
	elif what == NOTIFICATION_THEME_CHANGED:
		if is_node_ready():
			_fit_header_tab_typography.call_deferred()


## Disconnects global [GraphicsManager], [UIFocusManager], and [InputHelper] signals on exit.
func _exit_tree() -> void:
	if is_instance_valid(UIFocusManager):
		if UIFocusManager.input_modality_changed.is_connected(_on_input_modality_changed):
			UIFocusManager.input_modality_changed.disconnect(_on_input_modality_changed)
	if is_instance_valid(InputHelper):
		if InputHelper.controller_family_changed.is_connected(_on_controller_family_changed):
			InputHelper.controller_family_changed.disconnect(_on_controller_family_changed)
	if not is_instance_valid(GraphicsManager):
		return
	if GraphicsManager.display_revert_started.is_connected(_on_display_revert_started):
		GraphicsManager.display_revert_started.disconnect(_on_display_revert_started)
	if GraphicsManager.display_revert_tick.is_connected(_on_display_revert_tick):
		GraphicsManager.display_revert_tick.disconnect(_on_display_revert_tick)
	if GraphicsManager.display_transaction_confirmed.is_connected(
		_on_display_transaction_confirmed
	):
		GraphicsManager.display_transaction_confirmed.disconnect(_on_display_transaction_confirmed)
	if GraphicsManager.display_transaction_reverted.is_connected(_on_display_transaction_reverted):
		GraphicsManager.display_transaction_reverted.disconnect(_on_display_transaction_reverted)


## Adopts any pre-existing mock category panels attached directly before _ready().
func _adopt_existing_panels() -> void:
	for tab_idx: int in range(PANEL_UNIQUE_NAMES.size()):
		if is_instance_valid(_get_backing_panel(tab_idx)):
			continue
		var existing: Panel = get_node_or_null(PANEL_UNIQUE_NAMES[tab_idx]) as Panel
		if is_instance_valid(existing):
			_set_backing_panel(tab_idx, existing)
			_configure_panel(tab_idx, existing, false)


## Returns the backing panel reference for [param tab_index] without instantiating it.
func _get_backing_panel(tab_index: int) -> Panel:
	match tab_index:
		0:
			return _video_panel
		1:
			return _audio_panel
		2:
			return _gameplay_panel
		3:
			return _controls_panel
		4:
			return _accessibility_panel
		_:
			return null


## Stores [param panel] into the backing field for [param tab_index].
func _set_backing_panel(tab_index: int, panel: Panel) -> void:
	match tab_index:
		0:
			_video_panel = panel
		1:
			_audio_panel = panel
		2:
			_gameplay_panel = panel
		3:
			_controls_panel = panel
		4:
			_accessibility_panel = panel


## Returns only the category panels that have already been instantiated.
func _get_instantiated_panels() -> Array[Panel]:
	var result: Array[Panel] = []
	for tab_idx: int in range(PANEL_SCENE_PATHS.size()):
		var panel: Panel = _get_backing_panel(tab_idx)
		if is_instance_valid(panel):
			result.append(panel)
	return result


## Returns already-instantiated category panels as a typed [Control] array without loading new ones.
func get_instantiated_panels() -> Array[Control]:
	var result: Array[Control] = []
	for panel: Panel in _get_instantiated_panels():
		result.append(panel)
	return result


## Ensures the category panel for [param tab_index] exists, reusing injected mocks or loading
## its scene on demand under [member settings_area].
func _ensure_panel(tab_index: int) -> Panel:
	if tab_index < 0 or tab_index >= PANEL_SCENE_PATHS.size():
		return null

	var cached: Panel = _get_backing_panel(tab_index)
	if is_instance_valid(cached):
		return cached

	var existing: Panel = get_node_or_null(PANEL_UNIQUE_NAMES[tab_index]) as Panel
	if is_instance_valid(existing):
		_set_backing_panel(tab_index, existing)
		_configure_panel(tab_index, existing, true)
		return existing

	if not is_inside_tree():
		return null

	var scene_path: String = PANEL_SCENE_PATHS[tab_index]
	var packed: PackedScene = ResourceLoader.load(scene_path) as PackedScene
	if not is_instance_valid(packed):
		push_error("OptionsRouter: Failed to load options panel scene at " + scene_path)
		return null

	var raw_node: Node = packed.instantiate()
	var panel: Panel = raw_node as Panel
	if not is_instance_valid(panel):
		push_error("OptionsRouter: Options panel scene root is not a Panel at " + scene_path)
		if is_instance_valid(raw_node):
			raw_node.queue_free()
		return null

	panel.visible = false
	var host: Node = settings_area if is_instance_valid(settings_area) else self
	host.add_child(panel)
	_set_backing_panel(tab_index, panel)
	_configure_panel(tab_index, panel, true)
	return panel


## Binds nested tabs, staged display signals, and diorama displays for a panel.
func _configure_panel(tab_index: int, panel: Panel, emit_signal: bool) -> void:
	_bind_panel_nested_tab_containers(panel)
	_connect_panel_staged_display_signal(panel)
	if tab_index == 0:
		video_display = panel.find_child("VideoDioramaDisplay", true, false) as TextureRect
		if is_instance_valid(_instantiated_diorama):
			_bind_diorama_textures()
	elif tab_index == 4:
		access_display = panel.find_child("AccessDioramaDisplay", true, false) as TextureRect
		if is_instance_valid(_instantiated_diorama):
			_bind_diorama_textures()
	if emit_signal:
		panel_instantiated.emit(panel)


## Returns true if the controls panel is instantiated and actively awaiting a remap binding.
func is_controls_remapping() -> bool:
	if is_instance_valid(_controls_panel) and _controls_panel is ControlsPanel:
		return (_controls_panel as ControlsPanel).is_remapping
	return false


## Cancels active control remapping when the controls panel has been instantiated.
func cancel_controls_remapping() -> void:
	if is_instance_valid(_controls_panel) and _controls_panel is ControlsPanel:
		(_controls_panel as ControlsPanel).cancel_remapping()


## Returns all options category panels as a typed array, lazily instantiating when in-tree.
func get_all_panels() -> Array[Control]:
	return [
		video_panel,
		audio_panel,
		gameplay_panel,
		controls_panel,
		accessibility_panel,
	]


## Returns true if any modal confirmation dialog in Options or its active panels is open.
func has_active_dialog() -> bool:
	if is_instance_valid(display_revert_dialog) and display_revert_dialog.visible:
		return true
	if is_instance_valid(unsaved_display_dialog) and unsaved_display_dialog.visible:
		return true
	for panel: Panel in _get_instantiated_panels():
		if panel.has_method(&"has_active_dialog") and bool(panel.call(&"has_active_dialog")):
			return true
		var dialogs: Array[Node] = panel.find_children("*", "AcceptDialog", true, false)
		for dlg_node: Node in dialogs:
			if dlg_node is AcceptDialog and (dlg_node as AcceptDialog).visible:
				return true
	return false


## Closes the topmost active confirmation dialog in Options, returning true if one was open.
func close_active_dialog() -> bool:
	if is_instance_valid(display_revert_dialog) and display_revert_dialog.visible:
		if is_instance_valid(GraphicsManager) and GraphicsManager.has_pending_display_transaction():
			GraphicsManager.rollback_display_transaction()
		if display_revert_dialog.visible:
			display_revert_dialog.hide()
		return true
	if is_instance_valid(unsaved_display_dialog) and unsaved_display_dialog.visible:
		_dismiss_unsaved_display_dialog()
		return true
	for panel: Panel in _get_instantiated_panels():
		if panel.has_method(&"close_active_dialog") and bool(panel.call(&"close_active_dialog")):
			return true
	return false


## Returns all category tab navigation buttons as a typed array.
func get_all_tab_buttons() -> Array[Button]:
	return [
		video_button,
		audio_button,
		gameplay_button,
		controls_button,
		accessibility_button,
	]


## Returns the zero-based index of the currently active category tab.
func get_current_tab_index() -> int:
	for tab_idx: int in range(PANEL_SCENE_PATHS.size()):
		if is_instance_valid(_current_panel) and _get_backing_panel(tab_idx) == _current_panel:
			return tab_idx
	return 0


## Cycles the active category tab by [param delta] with wrap-around across all five tabs.
func cycle_tab(delta: int) -> void:
	var tab_count: int = PANEL_SCENE_PATHS.size()
	if tab_count <= 0:
		return
	var next_idx: int = posmod(get_current_tab_index() + delta, tab_count)
	select_tab_by_index(next_idx)


## Moves keyboard/gamepad focus into the first valid control of the active settings panel.
func focus_active_panel() -> bool:
	var target_panel: Panel = _current_panel
	if not is_instance_valid(target_panel):
		target_panel = _ensure_panel(0)
	if not is_instance_valid(target_panel) or not target_panel.is_visible_in_tree():
		return false
	return is_instance_valid(_focus_panel_initial_control(target_panel))


## Focuses the first valid non-text control in [param panel] (falling back to first valid control).
func _focus_panel_initial_control(panel: Control) -> Control:
	if not is_instance_valid(panel) or not is_instance_valid(UIFocusManager):
		return null
	var preferred: Control = _find_first_non_text_focusable(panel)
	if is_instance_valid(preferred):
		UIFocusManager.focus_first_valid(panel)
		preferred.grab_focus()
		return preferred
	return UIFocusManager.focus_first_valid(panel)


## Depth-first searches [param root] for the first visible, enabled, non-text focusable control.
func _find_first_non_text_focusable(root: Node) -> Control:
	if not is_instance_valid(root) or not root.is_inside_tree():
		return null
	if root is CanvasItem and not (root as CanvasItem).visible:
		return null
	if root is TabContainer:
		var tabs: TabContainer = root as TabContainer
		var active_tab: Control = tabs.get_current_tab_control()
		if is_instance_valid(active_tab):
			var found_in_tab: Control = _find_first_non_text_focusable(active_tab)
			if is_instance_valid(found_in_tab):
				return found_in_tab
	if (
		root is Control
		and not (root is TabContainer)
		and not (root is LineEdit)
		and not (root is TextEdit)
	):
		var ctrl: Control = root as Control
		if UIFocusManager.is_control_focusable(ctrl):
			return ctrl
	for child: Node in root.get_children():
		var candidate: Control = _find_first_non_text_focusable(child)
		if is_instance_valid(candidate):
			return candidate
	return null


## Selects a category tab by its zero-based index.
func select_tab_by_index(index: int) -> void:
	var panel: Panel = _ensure_panel(index)
	if is_instance_valid(panel):
		_on_tab_pressed(panel)


## Switches to [param tab_idx] without overwriting focus, then reveals and focuses [param target].
func focus_setting_target(tab_idx: int, target: Control) -> void:
	var active_panel: Panel = _ensure_panel(tab_idx)
	if is_instance_valid(active_panel):
		_switch_to_panel(active_panel, false)

	if is_instance_valid(UIFocusManager):
		if is_instance_valid(target) and UIFocusManager.reveal_and_focus(target):
			return
		if is_instance_valid(active_panel) and is_visible_in_tree():
			UIFocusManager.focus_first_valid(active_panel)
	elif is_instance_valid(target):
		target.grab_focus()


## Registers all nested [TabContainer] nodes across already-instantiated options panels.
func _bind_nested_tab_containers() -> void:
	for panel: Panel in _get_instantiated_panels():
		_bind_panel_nested_tab_containers(panel)


## Registers all nested [TabContainer] nodes inside [param panel] for sub-tab focus routing.
func _bind_panel_nested_tab_containers(panel: Control) -> void:
	if not is_instance_valid(UIFocusManager) or not is_instance_valid(panel):
		return
	if panel is TabContainer:
		UIFocusManager.bind_tab_container_focus(panel as TabContainer)
	var nested_tabs: Array[Node] = panel.find_children("*", "TabContainer", true, false)
	for tab_node: Node in nested_tabs:
		if tab_node is TabContainer:
			UIFocusManager.bind_tab_container_focus(tab_node as TabContainer)


## Puts the diorama sandbox into dormant sleep and purges it from memory.
func teardown_diorama() -> void:
	_purge_diorama()


## Returns true if the diorama is instantiated and currently held in dormant sleep mode.
func is_diorama_sleeping() -> bool:
	return _is_diorama_sleeping and is_instance_valid(_instantiated_diorama)


## Returns read-only cached references to indexed diorama preview nodes.
func get_diorama_node_cache() -> Dictionary:
	return {
		"world_environments": _diorama_world_environments.duplicate(),
		"lights": _diorama_lights.duplicate(),
		"cameras": _all_diorama_cameras.duplicate(),
		"vision_meshes": _vision_meshes.duplicate(),
	}


## Configures the diorama [SubViewport] to completely dormant state.
func _isolate_viewport_scenario() -> void:
	if not is_instance_valid(diorama_viewport):
		return
	if not diorama_viewport.is_in_group(&"diorama_viewport"):
		diorama_viewport.add_to_group(&"diorama_viewport")
	if not is_instance_valid(diorama_viewport.world_3d):
		diorama_viewport.world_3d = World3D.new()
	diorama_viewport.own_world_3d = true
	var dio_w: World3D = diorama_viewport.find_world_3d()
	if is_instance_valid(dio_w):
		dio_w.environment = null
	diorama_viewport.disable_3d = true
	diorama_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	diorama_viewport.process_mode = Node.PROCESS_MODE_DISABLED
	_publish_diorama_node_cache()


## Returns true when the optional full production asset archive is installed.
func _has_full_production_assets() -> bool:
	return AssetAvailability.has_full_production_assets()


## Returns true when the 3D settings diorama can be loaded and rendered.
func is_diorama_available() -> bool:
	return _has_full_production_assets()


## Applies a procedural fallback texture to diorama preview displays when full assets are absent.
func _apply_clean_clone_diorama_fallback() -> void:
	var fallback_tex: Texture2D = AssetResolver.get_texture(
		"", &"options_diorama", FALLBACK_PREVIEW_COLOR, Vector2i(320, 180)
	)
	if is_instance_valid(video_display):
		video_display.texture = fallback_tex
		video_display.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		video_display.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	if is_instance_valid(access_display):
		access_display.texture = fallback_tex
		access_display.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		access_display.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED


## Instantiates the 3D diorama scene from scratch and indexes its nodes in a single pass.
func _rebuild_diorama() -> void:
	if not is_instance_valid(diorama_viewport):
		return
	if not is_diorama_available():
		_apply_clean_clone_diorama_fallback()
		return
	if is_instance_valid(_instantiated_diorama):
		_wake_diorama()
		return

	print("OptionsRouter: Building fresh diorama sandbox from scratch.")
	if not diorama_viewport.is_in_group(&"diorama_viewport"):
		diorama_viewport.add_to_group(&"diorama_viewport")
	if not is_instance_valid(diorama_viewport.world_3d):
		diorama_viewport.world_3d = World3D.new()
	diorama_viewport.own_world_3d = true

	VideoApplier.configure_diorama_sandbox(diorama_viewport)

	var settings_scene: PackedScene = ResourceLoader.load(SETTINGS_LEVEL_SCENE_PATH) as PackedScene
	if not is_instance_valid(settings_scene):
		push_warning("OptionsRouter: Failed to load diorama scene at " + SETTINGS_LEVEL_SCENE_PATH)
		_apply_clean_clone_diorama_fallback()
		return

	var raw_instance: Node = settings_scene.instantiate()
	if raw_instance is Node3D:
		_instantiated_diorama = raw_instance as Node3D
		diorama_viewport.add_child(_instantiated_diorama)
	elif is_instance_valid(raw_instance):
		raw_instance.queue_free()

	_neutralize_diorama_hotspots()
	_bind_diorama_textures()
	_is_diorama_sleeping = false
	diorama_viewport.disable_3d = false
	diorama_viewport.process_mode = Node.PROCESS_MODE_ALWAYS
	diorama_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE


## Puts the instantiated diorama into dormant sleep without freeing its scene tree.
func _sleep_diorama() -> void:
	print("OptionsRouter: Putting diorama sandbox to sleep.")
	_deactivate_all_diorama_cameras()
	_set_preview_shader_active(false)
	_is_diorama_sleeping = is_instance_valid(_instantiated_diorama)

	if is_instance_valid(diorama_viewport):
		diorama_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		diorama_viewport.process_mode = Node.PROCESS_MODE_DISABLED
		diorama_viewport.disable_3d = true

	if is_instance_valid(GraphicsManager):
		GraphicsManager.set_diorama_mode(false)


## Wakes a sleeping diorama instance and restores its isolated [World3D] environment.
func _wake_diorama() -> void:
	if not is_instance_valid(diorama_viewport) or not is_instance_valid(_instantiated_diorama):
		return
	print("OptionsRouter: Waking sleeping diorama sandbox.")
	if not is_instance_valid(diorama_viewport.world_3d):
		diorama_viewport.world_3d = World3D.new()
	diorama_viewport.own_world_3d = true

	var dio_w: World3D = diorama_viewport.find_world_3d()
	if is_instance_valid(dio_w) and is_instance_valid(_diorama_environment):
		_diorama_environment.sdfgi_enabled = false
		_diorama_environment.volumetric_fog_enabled = false
		dio_w.environment = _diorama_environment

	_publish_diorama_node_cache()
	_bind_diorama_textures()
	_is_diorama_sleeping = false
	diorama_viewport.disable_3d = false
	diorama_viewport.process_mode = Node.PROCESS_MODE_ALWAYS
	diorama_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE


## Destroys the diorama level, nullifies environment, and purges all GPU resources.
func _purge_diorama() -> void:
	print("OptionsRouter: Purging diorama sandbox from memory and GPU.")
	_deactivate_all_diorama_cameras()
	_set_preview_shader_active(false)
	_is_diorama_sleeping = false

	if is_instance_valid(GraphicsManager):
		GraphicsManager.set_diorama_mode(false)

	if is_instance_valid(_instantiated_diorama):
		_instantiated_diorama.queue_free()
		_instantiated_diorama = null

	_graphics_camera = null
	_diorama_environment = null
	_diorama_world_environments.clear()
	_diorama_lights.clear()
	_all_diorama_cameras.clear()
	_vision_meshes.clear()

	if is_instance_valid(diorama_viewport):
		diorama_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		diorama_viewport.process_mode = Node.PROCESS_MODE_DISABLED
		diorama_viewport.disable_3d = true
		var dio_w: World3D = diorama_viewport.find_world_3d()
		if is_instance_valid(dio_w):
			dio_w.environment = null
		_publish_diorama_node_cache()


## Binds the shared diorama [ViewportTexture] to the video and accessibility display rects.
func _bind_diorama_textures() -> void:
	if not is_instance_valid(diorama_viewport):
		return

	var tex: ViewportTexture = diorama_viewport.get_texture()

	if is_instance_valid(video_display):
		video_display.texture = tex
		video_display.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		video_display.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED

	if is_instance_valid(access_display):
		access_display.texture = tex
		access_display.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		access_display.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED

	_preview_layer = diorama_viewport.get_node_or_null("PreviewShaderLayer") as CanvasLayer
	if not is_instance_valid(_preview_layer):
		_preview_layer = get_node_or_null("PreviewShaderLayer") as CanvasLayer


## Connects category tab buttons using typed Callables.
func _connect_tab_buttons() -> void:
	if is_instance_valid(video_button):
		video_button.pressed.connect(select_tab_by_index.bind(0))
	if is_instance_valid(audio_button):
		audio_button.pressed.connect(select_tab_by_index.bind(1))
	if is_instance_valid(gameplay_button):
		gameplay_button.pressed.connect(select_tab_by_index.bind(2))
	if is_instance_valid(controls_button):
		controls_button.pressed.connect(select_tab_by_index.bind(3))
	if is_instance_valid(accessibility_button):
		accessibility_button.pressed.connect(select_tab_by_index.bind(4))


## Wires cyclic horizontal focus neighbors across the five category tab buttons.
func _wire_tab_focus_neighbors() -> void:
	var valid_tabs: Array[Button] = []
	for btn: Button in get_all_tab_buttons():
		if is_instance_valid(btn) and btn.is_inside_tree():
			valid_tabs.append(btn)
	var tab_count: int = valid_tabs.size()
	if tab_count < 2:
		return
	for i: int in range(tab_count):
		var btn: Button = valid_tabs[i]
		var prev_btn: Button = valid_tabs[posmod(i - 1, tab_count)]
		var next_btn: Button = valid_tabs[posmod(i + 1, tab_count)]
		btn.focus_neighbor_left = btn.get_path_to(prev_btn)
		btn.focus_neighbor_right = btn.get_path_to(next_btn)


## Returns -1 for previous-tab shortcuts, +1 for next-tab shortcuts, or 0 otherwise.
func _get_tab_switch_delta(event: InputEvent) -> int:
	if event is InputEventJoypadButton:
		var joy_btn: InputEventJoypadButton = event as InputEventJoypadButton
		if not joy_btn.pressed:
			return 0
		if joy_btn.button_index == JOY_BUTTON_LEFT_SHOULDER:
			return -1
		if joy_btn.button_index == JOY_BUTTON_RIGHT_SHOULDER:
			return 1
		return 0

	if event is InputEventKey:
		var key_ev: InputEventKey = event as InputEventKey
		if key_ev.pressed and not key_ev.echo:
			var code: Key = (
				key_ev.keycode if key_ev.keycode != KEY_NONE else key_ev.physical_keycode
			)
			if (
				code == KEY_TAB
				and key_ev.ctrl_pressed
				and not key_ev.alt_pressed
				and not key_ev.meta_pressed
			):
				return -1 if key_ev.shift_pressed else 1

	if event.is_action_pressed(&"ui_page_up", false) and not event.is_echo():
		return -1
	if event.is_action_pressed(&"ui_page_down", false) and not event.is_echo():
		return 1
	return 0


## Returns true when [param event] is a non-echo Ctrl+F press to focus settings search.
func _is_search_focus_shortcut(event: InputEvent) -> bool:
	if not (event is InputEventKey):
		return false
	var key_ev: InputEventKey = event as InputEventKey
	if not key_ev.pressed or key_ev.echo:
		return false
	if not key_ev.ctrl_pressed or key_ev.shift_pressed or key_ev.alt_pressed or key_ev.meta_pressed:
		return false
	var code: Key = key_ev.keycode if key_ev.keycode != KEY_NONE else key_ev.physical_keycode
	return code == KEY_F


## Returns true when a visible [LineEdit] or [TextEdit] currently owns viewport focus.
func _is_text_input_focused() -> bool:
	var vp: Viewport = get_viewport()
	if not is_instance_valid(vp):
		return false
	var focus_owner: Control = vp.gui_get_focus_owner()
	if not is_instance_valid(focus_owner) or not focus_owner.is_visible_in_tree():
		return false
	return focus_owner is LineEdit or focus_owner is TextEdit


## Updates shoulder button prompt icons when input modality changes.
func _on_input_modality_changed(_modality: int) -> void:
	_refresh_tab_prompt_icons()


## Updates shoulder button prompt icons when the active controller family changes.
func _on_controller_family_changed(_family: String) -> void:
	_refresh_tab_prompt_icons()


## Refreshes controller-family shoulder prompt icons beside [member tab_buttons_container].
func _refresh_tab_prompt_icons() -> void:
	if not is_instance_valid(tab_prev_prompt_icon) and not is_instance_valid(tab_next_prompt_icon):
		return

	var prev_was_visible: bool = (
		is_instance_valid(tab_prev_prompt_icon) and tab_prev_prompt_icon.visible
	)
	var next_was_visible: bool = (
		is_instance_valid(tab_next_prompt_icon) and tab_next_prompt_icon.visible
	)
	var show_gamepad_prompts: bool = (
		is_instance_valid(UIFocusManager) and UIFocusManager.is_using_gamepad()
	)

	if show_gamepad_prompts and is_instance_valid(InputHelper):
		var left_ev: InputEventJoypadButton = InputEventJoypadButton.new()
		left_ev.button_index = JOY_BUTTON_LEFT_SHOULDER
		var right_ev: InputEventJoypadButton = InputEventJoypadButton.new()
		right_ev.button_index = JOY_BUTTON_RIGHT_SHOULDER
		var left_tex: Texture2D = InputHelper.get_event_icon(left_ev)
		var right_tex: Texture2D = InputHelper.get_event_icon(right_ev)
		if is_instance_valid(tab_prev_prompt_icon):
			tab_prev_prompt_icon.texture = left_tex
			tab_prev_prompt_icon.visible = left_tex != null
		if is_instance_valid(tab_next_prompt_icon):
			tab_next_prompt_icon.texture = right_tex
			tab_next_prompt_icon.visible = right_tex != null
	else:
		if is_instance_valid(tab_prev_prompt_icon):
			tab_prev_prompt_icon.visible = false
		if is_instance_valid(tab_next_prompt_icon):
			tab_next_prompt_icon.visible = false

	var prev_now_visible: bool = (
		is_instance_valid(tab_prev_prompt_icon) and tab_prev_prompt_icon.visible
	)
	var next_now_visible: bool = (
		is_instance_valid(tab_next_prompt_icon) and tab_next_prompt_icon.visible
	)
	if prev_was_visible != prev_now_visible or next_was_visible != next_now_visible:
		_fit_header_tab_typography()


## Indexes and configures diorama environments, physics, render layers, lights, cameras, and meshes
## in a single recursive traversal.
func _neutralize_diorama_hotspots() -> void:
	if not is_instance_valid(diorama_viewport):
		return

	_diorama_world_environments.clear()
	_diorama_lights.clear()
	_all_diorama_cameras.clear()
	_vision_meshes.clear()
	_graphics_camera = null
	_diorama_environment = null

	var dio_world: World3D = diorama_viewport.find_world_3d()
	var walk_root: Node = (
		_instantiated_diorama if is_instance_valid(_instantiated_diorama) else diorama_viewport
	)
	_index_and_configure_diorama_node(
		walk_root, dio_world, PREVIEW_LAYER_MASK, PREVIEW_LAYER_MASK | VOLUMETRIC_LAYER_MASK
	)
	_publish_diorama_node_cache()


## Publishes the cached diorama node arrays onto [member diorama_viewport] metadata.
func _publish_diorama_node_cache() -> void:
	if not is_instance_valid(diorama_viewport):
		return
	(
		diorama_viewport
		. set_meta(
			VideoApplier.DIORAMA_CACHE_META,
			{
				"world_environments": _diorama_world_environments,
				"lights": _diorama_lights,
				"cameras": _all_diorama_cameras,
				"vision_meshes": _vision_meshes,
			}
		)
	)


## Evaluates whether the diorama should be active when options visibility changes.
func _on_visibility_changed() -> void:
	if not is_inside_tree():
		return
	if not is_visible_in_tree():
		_pending_exit_after_apply = false
		if is_instance_valid(unsaved_display_dialog) and unsaved_display_dialog.visible:
			unsaved_display_dialog.hide()
		_unsaved_dialog_return_focus = null
		_cleanup_pending_display_edits()
		if is_instance_valid(_controls_panel) and _controls_panel.has_method(&"cancel_remapping"):
			_controls_panel.call(&"cancel_remapping", false)
	_evaluate_diorama_state()
	if is_visible_in_tree() and is_instance_valid(_current_panel):
		_refresh_tab_prompt_icons()
		_fit_header_tab_typography.call_deferred()
		_update_display_action_buttons()
		if is_instance_valid(UIFocusManager):
			var vp: Viewport = get_viewport()
			var focus_owner: Control = vp.gui_get_focus_owner() if is_instance_valid(vp) else null
			if not is_instance_valid(focus_owner) or not is_ancestor_of(focus_owner):
				UIFocusManager.focus_first_valid(_current_panel)


## Switches the active category tab and updates diorama routing.
func _on_tab_pressed(active_panel: Panel) -> void:
	_switch_to_panel(active_panel, true)


## Activates [param active_panel], routes diorama view, and optionally focuses its first control.
func _switch_to_panel(active_panel: Panel, focus_first: bool = true) -> void:
	if not is_instance_valid(active_panel):
		return
	if (
		active_panel != _controls_panel
		and is_instance_valid(_controls_panel)
		and _controls_panel.has_method(&"cancel_remapping")
	):
		_controls_panel.call(&"cancel_remapping", false)
	print("OptionsRouter: Switching to category tab -> ", active_panel.name)
	_current_panel = active_panel

	for panel: Panel in _get_instantiated_panels():
		panel.visible = (panel == active_panel)
	active_panel.visible = true

	_update_reset_button_visibility()
	_update_display_action_buttons()
	_route_diorama_view(active_panel)
	_evaluate_diorama_state()
	if focus_first and is_visible_in_tree() and is_instance_valid(UIFocusManager):
		_focus_panel_initial_control(active_panel)


## Shows the Reset Defaults button on tabs that support resetting (Video, Controls, Accessibility).
func _update_reset_button_visibility() -> void:
	if is_instance_valid(reset_defaults_button):
		reset_defaults_button.visible = (
			is_instance_valid(_current_panel)
			and (
				_current_panel == _video_panel
				or _current_panel == _controls_panel
				or _current_panel == _accessibility_panel
			)
		)


## Routes the active diorama camera and vision assist meshes for the current tab.
func _route_diorama_view(active_panel: Panel) -> void:
	var is_video: bool = is_instance_valid(active_panel) and active_panel == _video_panel
	var is_access: bool = is_instance_valid(active_panel) and active_panel == _accessibility_panel

	for mesh: MeshInstance3D in _vision_meshes:
		if is_instance_valid(mesh):
			mesh.visible = is_access

	if is_video:
		_activate_graphics_camera()
	elif is_access:
		if (
			is_instance_valid(_accessibility_panel)
			and _accessibility_panel.has_method(&"_setup_diorama_cameras")
		):
			_accessibility_panel.call(&"_setup_diorama_cameras")
	else:
		_deactivate_all_diorama_cameras()


## Synchronizes diorama viewport isolation via [GraphicsManager].
func _evaluate_diorama_state() -> void:
	if not is_instance_valid(diorama_viewport):
		return

	var is_preview_tab: bool = (
		is_instance_valid(_current_panel)
		and (_current_panel == _video_panel or _current_panel == _accessibility_panel)
	)
	var diorama_ready: bool = is_diorama_available()
	var is_visible_now: bool = is_visible_in_tree()
	var should_render: bool = is_visible_now and is_preview_tab and diorama_ready

	if should_render:
		if is_instance_valid(_instantiated_diorama):
			_wake_diorama()
		else:
			_rebuild_diorama()
		GraphicsManager.set_diorama_mode(true)
		_route_diorama_view(_current_panel)
	elif is_visible_now and not is_preview_tab:
		_sleep_diorama()
	else:
		_purge_diorama()
		if is_visible_now and is_preview_tab and not diorama_ready:
			_apply_clean_clone_diorama_fallback()

	_set_preview_shader_active(should_render)


## Activates the primary graphics preview camera inside the diorama [SubViewport].
func _activate_graphics_camera() -> void:
	if not is_instance_valid(diorama_viewport):
		return

	_deactivate_all_diorama_cameras()

	if is_instance_valid(_graphics_camera):
		_graphics_camera.cull_mask = PREVIEW_LAYER_MASK | VOLUMETRIC_LAYER_MASK
		_graphics_camera.current = true
		_graphics_camera.process_mode = Node.PROCESS_MODE_ALWAYS


## Deactivates all cameras belonging to the diorama [SubViewport].
func _deactivate_all_diorama_cameras() -> void:
	for cam: Camera3D in _all_diorama_cameras:
		if is_instance_valid(cam):
			cam.clear_current(false)
			cam.process_mode = Node.PROCESS_MODE_DISABLED
	if is_instance_valid(_graphics_camera):
		_graphics_camera.clear_current(false)
		_graphics_camera.process_mode = Node.PROCESS_MODE_DISABLED


## Toggles the preview post-process shader layer inside the diorama.
func _set_preview_shader_active(is_active: bool) -> void:
	if is_instance_valid(_preview_layer):
		_preview_layer.visible = is_active
		_preview_layer.process_mode = (
			Node.PROCESS_MODE_ALWAYS if is_active else Node.PROCESS_MODE_DISABLED
		)


## Handles clicks on the master back button.
func _on_master_back_pressed() -> void:
	print("OptionsRouter: Master back button pressed.")
	request_exit()


## Requests exiting Options, prompting first when unapplied display edits are staged.
func request_exit() -> void:
	if has_staged_display_changes():
		_open_unsaved_display_dialog()
		return
	_complete_exit()


## Tears down the diorama, clears any pending display state, and emits [signal back_requested].
func _complete_exit() -> void:
	_pending_exit_after_apply = false
	_unsaved_dialog_return_focus = null
	if is_instance_valid(unsaved_display_dialog) and unsaved_display_dialog.visible:
		unsaved_display_dialog.hide()
	_cleanup_pending_display_edits()
	teardown_diorama()
	back_requested.emit()


## Invokes confirmed or direct default reset on Video, Controls, or Accessibility.
func _on_reset_defaults_pressed() -> void:
	print("OptionsRouter: Reset to defaults pressed.")
	if not is_instance_valid(_current_panel):
		return
	if _current_panel.has_method(&"request_reset_to_defaults"):
		_current_panel.call(&"request_reset_to_defaults")
	elif _current_panel.has_method(&"reset_to_defaults"):
		_current_panel.call(&"reset_to_defaults")
	_update_display_action_buttons()


## Configures styling and signal hooks for [member display_revert_dialog].
func _configure_display_revert_dialog() -> void:
	if not is_instance_valid(display_revert_dialog):
		return
	display_revert_dialog.process_mode = Node.PROCESS_MODE_ALWAYS
	display_revert_dialog.hide()
	SettingsControlHelpers.register_localized_modal(
		display_revert_dialog, "Keep Display Changes?", "Keep Changes", "Revert Now"
	)
	if not display_revert_dialog.confirmed.is_connected(_on_display_revert_confirmed):
		display_revert_dialog.confirmed.connect(_on_display_revert_confirmed)
	if not display_revert_dialog.canceled.is_connected(_on_display_revert_canceled):
		display_revert_dialog.canceled.connect(_on_display_revert_canceled)

	if is_instance_valid(display_revert_progress_bar):
		display_revert_progress_bar.max_value = float(GraphicsManager.DISPLAY_REVERT_DURATION_SEC)
		display_revert_progress_bar.value = float(GraphicsManager.DISPLAY_REVERT_DURATION_SEC)
		var fill_style: StyleBoxFlat = StyleBoxFlat.new()
		fill_style.bg_color = Color(0.86, 0.15, 0.15, 1.0)
		var bg_style: StyleBoxFlat = StyleBoxFlat.new()
		bg_style.bg_color = Color(0.08, 0.08, 0.1, 1.0)
		display_revert_progress_bar.add_theme_stylebox_override("fill", fill_style)
		display_revert_progress_bar.add_theme_stylebox_override("background", bg_style)


## Configures styling, buttons, and signal hooks for [member unsaved_display_dialog].
func _configure_unsaved_display_dialog() -> void:
	if not is_instance_valid(unsaved_display_dialog):
		unsaved_display_dialog = (get_node_or_null("%UnsavedDisplayDialog") as ConfirmationDialog)
	if not is_instance_valid(unsaved_display_dialog):
		unsaved_display_dialog = ConfirmationDialog.new()
		unsaved_display_dialog.name = "UnsavedDisplayDialog"
		unsaved_display_dialog.initial_position = (
			Window.WINDOW_INITIAL_POSITION_CENTER_MAIN_WINDOW_SCREEN
		)
		var content: VBoxContainer = VBoxContainer.new()
		content.name = "UnsavedDisplayContent"
		content.add_theme_constant_override(&"separation", 12)
		unsaved_display_label = Label.new()
		unsaved_display_label.name = "UnsavedDisplayLabel"
		unsaved_display_label.custom_minimum_size = Vector2(440.0, 0.0)
		unsaved_display_label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		unsaved_display_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		content.add_child(unsaved_display_label)
		unsaved_display_dialog.add_child(content)
		add_child(unsaved_display_dialog)
	elif not is_instance_valid(unsaved_display_label):
		unsaved_display_label = (
			unsaved_display_dialog.find_child("UnsavedDisplayLabel", true, false) as Label
		)

	unsaved_display_dialog.process_mode = Node.PROCESS_MODE_ALWAYS
	unsaved_display_dialog.hide()
	if not is_instance_valid(_unsaved_discard_button):
		_unsaved_discard_button = unsaved_display_dialog.add_button(
			tr("Discard Changes"), false, String(ACTION_DISCARD_CHANGES)
		)
	SettingsControlHelpers.register_localized_modal(
		unsaved_display_dialog,
		"Unsaved Display Changes",
		"Apply Changes",
		"Stay",
		"",
		[{"button": _unsaved_discard_button, "key": "Discard Changes"}]
	)
	if not unsaved_display_dialog.confirmed.is_connected(_on_unsaved_display_apply):
		unsaved_display_dialog.confirmed.connect(_on_unsaved_display_apply)
	if not unsaved_display_dialog.canceled.is_connected(_on_unsaved_display_stay):
		unsaved_display_dialog.canceled.connect(_on_unsaved_display_stay)
	if not unsaved_display_dialog.custom_action.is_connected(_on_unsaved_display_custom_action):
		unsaved_display_dialog.custom_action.connect(_on_unsaved_display_custom_action)


## Creates visual pending-edit indicator dots on the Video and Accessibility category tabs.
func _setup_tab_pending_indicators() -> void:
	if is_instance_valid(video_button) and not is_instance_valid(_video_pending_indicator):
		_video_pending_indicator = _create_tab_pending_indicator(video_button)
	if (
		is_instance_valid(accessibility_button)
		and not is_instance_valid(_accessibility_pending_indicator)
	):
		_accessibility_pending_indicator = _create_tab_pending_indicator(accessibility_button)


## Instantiates a non-interactive pending-edit badge anchored to the top-right of [param tab_btn].
func _create_tab_pending_indicator(tab_btn: Button) -> Panel:
	var badge: Panel = Panel.new()
	badge.name = "PendingIndicator"
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.visible = false
	badge.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	badge.offset_left = -16.0
	badge.offset_top = 6.0
	badge.offset_right = -6.0
	badge.offset_bottom = 16.0
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = PENDING_INDICATOR_COLOR
	style.border_color = PENDING_INDICATOR_BORDER_COLOR
	style.set_border_width_all(1)
	style.set_corner_radius_all(5)
	badge.add_theme_stylebox_override(&"panel", style)
	tab_btn.add_child(badge)
	return badge


## Returns true when [member video_panel] currently holds staged display edits.
func _has_video_staged_display_changes() -> bool:
	return (
		is_instance_valid(_video_panel)
		and _video_panel.has_method(&"has_staged_display_changes")
		and bool(_video_panel.call(&"has_staged_display_changes"))
	)


## Returns true when [member accessibility_panel] currently holds staged display edits.
func _has_accessibility_staged_display_changes() -> bool:
	return (
		is_instance_valid(_accessibility_panel)
		and _accessibility_panel.has_method(&"has_staged_display_changes")
		and bool(_accessibility_panel.call(&"has_staged_display_changes"))
	)


## Returns true if the pending-edit indicator for [param panel]'s category tab is currently visible.
func is_tab_pending_indicator_visible(panel: Control) -> bool:
	if panel == _video_panel:
		return is_instance_valid(_video_pending_indicator) and _video_pending_indicator.visible
	if panel == _accessibility_panel:
		return (
			is_instance_valid(_accessibility_pending_indicator)
			and _accessibility_pending_indicator.visible
		)
	return false


## Updates tab pending-edit badges and localized tooltips for Video and Accessibility tabs.
func _update_tab_pending_indicators() -> void:
	var video_dirty: bool = _has_video_staged_display_changes()
	var access_dirty: bool = _has_accessibility_staged_display_changes()
	if is_instance_valid(_video_pending_indicator):
		_video_pending_indicator.visible = video_dirty
	if is_instance_valid(_accessibility_pending_indicator):
		_accessibility_pending_indicator.visible = access_dirty
	if is_instance_valid(video_button):
		video_button.tooltip_text = (
			tr("Graphics (Unsaved Changes)") if video_dirty else tr("Graphics")
		)
	if is_instance_valid(accessibility_button):
		accessibility_button.tooltip_text = (
			tr("Accessibility (Unsaved Changes)") if access_dirty else tr("Accessibility")
		)


## Connects staged display signals from Video and Accessibility panels and [GraphicsManager].
## Connects staged_display_changed on [param panel] once if the signal exists.
func _connect_panel_staged_display_signal(panel: Control) -> void:
	if is_instance_valid(panel) and panel.has_signal(&"staged_display_changed"):
		var sig: Signal = Signal(panel, &"staged_display_changed")
		if not sig.is_connected(_on_staged_display_changed):
			sig.connect(_on_staged_display_changed)


## Connects staged display signals from instantiated display panels and [GraphicsManager].
func _connect_staged_display_signals() -> void:
	_connect_panel_staged_display_signal(_video_panel)
	_connect_panel_staged_display_signal(_accessibility_panel)

	if is_instance_valid(GraphicsManager):
		if not GraphicsManager.display_revert_started.is_connected(_on_display_revert_started):
			GraphicsManager.display_revert_started.connect(_on_display_revert_started)
		if not GraphicsManager.display_revert_tick.is_connected(_on_display_revert_tick):
			GraphicsManager.display_revert_tick.connect(_on_display_revert_tick)
		if not GraphicsManager.display_transaction_confirmed.is_connected(
			_on_display_transaction_confirmed
		):
			GraphicsManager.display_transaction_confirmed.connect(_on_display_transaction_confirmed)
		if not GraphicsManager.display_transaction_reverted.is_connected(
			_on_display_transaction_reverted
		):
			GraphicsManager.display_transaction_reverted.connect(_on_display_transaction_reverted)


## Returns true if either Video or Accessibility panels currently hold staged display edits.
func has_staged_display_changes() -> bool:
	var video_dirty: bool = (
		is_instance_valid(_video_panel)
		and _video_panel.has_method(&"has_staged_display_changes")
		and bool(_video_panel.call(&"has_staged_display_changes"))
	)
	var access_dirty: bool = (
		is_instance_valid(_accessibility_panel)
		and _accessibility_panel.has_method(&"has_staged_display_changes")
		and bool(_accessibility_panel.call(&"has_staged_display_changes"))
	)
	return video_dirty or access_dirty


## Collects merged staged display changes from Video and Accessibility panels.
func collect_staged_display_changes() -> Dictionary:
	var merged: Dictionary = {}
	if is_instance_valid(_video_panel) and _video_panel.has_method(&"get_staged_display_changes"):
		var video_changes: Variant = _video_panel.call(&"get_staged_display_changes")
		if video_changes is Dictionary:
			merged.merge(video_changes as Dictionary, true)
	if (
		is_instance_valid(_accessibility_panel)
		and _accessibility_panel.has_method(&"get_staged_display_changes")
	):
		var access_changes: Variant = _accessibility_panel.call(&"get_staged_display_changes")
		if access_changes is Dictionary:
			merged.merge(access_changes as Dictionary, true)
	return merged


## Updates visibility and enabled state of Apply and Cancel buttons in the bottom bar.
func _update_display_action_buttons() -> void:
	var has_staged: bool = has_staged_display_changes()
	var on_display_tab: bool = (
		is_instance_valid(_current_panel)
		and (_current_panel == _video_panel or _current_panel == _accessibility_panel)
	)
	var show_actions: bool = on_display_tab or has_staged

	if is_instance_valid(apply_changes_button):
		apply_changes_button.visible = show_actions
		apply_changes_button.disabled = not has_staged
	if is_instance_valid(cancel_changes_button):
		cancel_changes_button.visible = show_actions
		cancel_changes_button.disabled = not has_staged
	_update_tab_pending_indicators()


## Refreshes Apply/Cancel button state whenever staged display settings change.
func _on_staged_display_changed(_has_changes: bool) -> void:
	_update_display_action_buttons()


## Applies all staged display changes transactionally and opens the 15-second revert dialog.
func _on_apply_changes_pressed() -> void:
	var pending: Dictionary = collect_staged_display_changes()
	if pending.is_empty():
		return
	print("OptionsRouter: Applying staged display batch -> ", pending)
	_active_display_batch_changes = pending.duplicate(true)
	_active_display_batch_summary = _format_staged_summary(_active_display_batch_changes)
	GraphicsManager.begin_display_transaction(pending)


## Discards all staged display edits without mutating window or disk settings.
func _on_cancel_changes_pressed() -> void:
	print("OptionsRouter: Discarding staged display changes.")
	_discard_all_staged_changes()


## Rolls back any active unconfirmed transaction and discards staged edits.
func _cleanup_pending_display_edits() -> void:
	if is_instance_valid(GraphicsManager) and GraphicsManager.has_pending_display_transaction():
		GraphicsManager.rollback_display_transaction()
	_discard_all_staged_changes()


## Discards staged changes across both Video and Accessibility panels.
func _discard_all_staged_changes() -> void:
	if (
		is_instance_valid(_video_panel)
		and _video_panel.has_method(&"discard_staged_display_changes")
	):
		_video_panel.call(&"discard_staged_display_changes")
	if (
		is_instance_valid(_accessibility_panel)
		and _accessibility_panel.has_method(&"discard_staged_display_changes")
	):
		_accessibility_panel.call(&"discard_staged_display_changes")
	_update_display_action_buttons()


## Opens [member display_revert_dialog] centered within safe viewport bounds on transaction start.
func _on_display_revert_started(seconds_left: int) -> void:
	_update_display_revert_dialog(seconds_left)
	_popup_display_revert_dialog_clamped()


## Updates countdown text and progress bar on each second tick.
func _on_display_revert_tick(seconds_left: int) -> void:
	_update_display_revert_dialog(seconds_left)


## Confirms the active display transaction when the player clicks Keep Changes.
func _on_display_revert_confirmed() -> void:
	print("OptionsRouter: Player confirmed display changes.")
	GraphicsManager.confirm_display_transaction()


## Rolls back the active display transaction when the player clicks Revert Now or presses Escape.
func _on_display_revert_canceled() -> void:
	print("OptionsRouter: Player canceled display changes; rolling back.")
	GraphicsManager.rollback_display_transaction()


## Opens [member unsaved_display_dialog] with a summary of staged display changes.
func _open_unsaved_display_dialog() -> void:
	if not is_instance_valid(unsaved_display_dialog):
		_configure_unsaved_display_dialog()
	if not is_instance_valid(unsaved_display_dialog):
		_complete_exit()
		return
	if not unsaved_display_dialog.visible:
		var vp: Viewport = get_viewport()
		var focus_owner: Control = vp.gui_get_focus_owner() if is_instance_valid(vp) else null
		if (
			is_instance_valid(focus_owner)
			and is_ancestor_of(focus_owner)
			and not unsaved_display_dialog.is_ancestor_of(focus_owner)
		):
			_unsaved_dialog_return_focus = focus_owner
		else:
			_unsaved_dialog_return_focus = null
	_update_unsaved_display_dialog_text()
	_popup_unsaved_display_dialog_clamped()


## Refreshes [member unsaved_display_dialog] body copy with the localized staged summary.
func _update_unsaved_display_dialog_text() -> void:
	if not is_instance_valid(unsaved_display_dialog):
		return
	var summary: String = _format_staged_summary(collect_staged_display_changes())
	var message: String = (
		tr("You have unapplied display changes (%s). Apply them before leaving Options?") % summary
	)
	if is_instance_valid(unsaved_display_label):
		unsaved_display_label.text = message
	else:
		unsaved_display_dialog.dialog_text = message


## Opens [member unsaved_display_dialog] clamped inside the viewport and focuses Stay.
func _popup_unsaved_display_dialog_clamped() -> void:
	if not is_instance_valid(unsaved_display_dialog):
		return
	var vp: Viewport = get_viewport()
	var vp_size: Vector2 = (
		vp.get_visible_rect().size if is_instance_valid(vp) else Vector2(1280, 720)
	)
	var max_w: int = maxi(300, int(vp_size.x * 0.9))
	var max_h: int = maxi(180, int(vp_size.y * 0.9))
	var target_size: Vector2i = Vector2i(mini(520, max_w), mini(210, max_h))
	if is_instance_valid(unsaved_display_label):
		unsaved_display_label.custom_minimum_size = Vector2(
			float(maxi(240, target_size.x - 40)), 0.0
		)
	unsaved_display_dialog.min_size = Vector2i(mini(300, max_w), mini(180, max_h))
	unsaved_display_dialog.max_size = Vector2i(max_w, max_h)
	unsaved_display_dialog.size = target_size
	unsaved_display_dialog.popup_centered(target_size)
	_focus_unsaved_stay_button.call_deferred()


## Moves default keyboard focus to Stay inside [member unsaved_display_dialog].
func _focus_unsaved_stay_button() -> void:
	if not is_instance_valid(unsaved_display_dialog) or not unsaved_display_dialog.visible:
		return
	var stay_btn: Button = unsaved_display_dialog.get_cancel_button()
	if is_instance_valid(stay_btn):
		stay_btn.grab_focus()


## Hides [member unsaved_display_dialog], preserves staged edits, and restores Options focus.
func _dismiss_unsaved_display_dialog() -> void:
	if is_instance_valid(unsaved_display_dialog) and unsaved_display_dialog.visible:
		unsaved_display_dialog.hide()
	_restore_unsaved_dialog_focus()


## Restores keyboard/gamepad focus after closing [member unsaved_display_dialog] or reverting exit.
func _restore_unsaved_dialog_focus() -> void:
	var target: Control = _unsaved_dialog_return_focus
	_unsaved_dialog_return_focus = null
	if (
		is_instance_valid(target)
		and target.is_visible_in_tree()
		and target.focus_mode != Control.FOCUS_NONE
	):
		target.grab_focus()
		return
	if (
		is_visible_in_tree()
		and is_instance_valid(_current_panel)
		and is_instance_valid(UIFocusManager)
	):
		UIFocusManager.focus_first_valid(_current_panel)


## Applies staged display edits from [member unsaved_display_dialog] and exits after confirmation.
func _on_unsaved_display_apply() -> void:
	if is_instance_valid(unsaved_display_dialog) and unsaved_display_dialog.visible:
		unsaved_display_dialog.hide()
	var pending: Dictionary = collect_staged_display_changes()
	if pending.is_empty():
		_complete_exit()
		return
	_pending_exit_after_apply = true
	_on_apply_changes_pressed()


## Keeps the player inside Options when choosing Stay or canceling [member unsaved_display_dialog].
func _on_unsaved_display_stay() -> void:
	_dismiss_unsaved_display_dialog()


## Handles custom Discard Changes action in [member unsaved_display_dialog].
func _on_unsaved_display_custom_action(action: StringName) -> void:
	if action != ACTION_DISCARD_CHANGES:
		return
	if is_instance_valid(unsaved_display_dialog) and unsaved_display_dialog.visible:
		unsaved_display_dialog.hide()
	_discard_all_staged_changes()
	_complete_exit()


## Hides the revert dialog and resyncs staged state after confirmation.
func _on_display_transaction_confirmed() -> void:
	if is_instance_valid(display_revert_dialog) and display_revert_dialog.visible:
		display_revert_dialog.hide()
	_active_display_batch_summary = ""
	_active_display_batch_changes.clear()
	_active_display_revert_seconds = 0
	_reload_display_sections()
	_update_display_action_buttons()
	if _pending_exit_after_apply:
		_pending_exit_after_apply = false
		_complete_exit()


## Hides the revert dialog and resyncs UI controls after rollback or timeout.
func _on_display_transaction_reverted() -> void:
	if is_instance_valid(display_revert_dialog) and display_revert_dialog.visible:
		display_revert_dialog.hide()
	_active_display_batch_summary = ""
	_active_display_batch_changes.clear()
	_active_display_revert_seconds = 0
	var was_pending_exit: bool = _pending_exit_after_apply
	_pending_exit_after_apply = false
	_reload_display_sections()
	_update_display_action_buttons()
	if was_pending_exit:
		_restore_unsaved_dialog_focus()


## Reloads display and UI-scale widgets from active [GraphicsManager] state.
func _reload_display_sections() -> void:
	if is_instance_valid(_video_panel) and _video_panel.has_method(&"reload_display_section"):
		_video_panel.call(&"reload_display_section")
	if (
		is_instance_valid(_accessibility_panel)
		and _accessibility_panel.has_method(&"reload_display_ui_section")
	):
		_accessibility_panel.call(&"reload_display_ui_section")


## Refreshes localized modal dialogs, summaries, countdowns, and tab tooltips on locale change.
func _refresh_localized_dialogs() -> void:
	SettingsControlHelpers.refresh_localized_modal(display_revert_dialog)
	SettingsControlHelpers.refresh_localized_modal(unsaved_display_dialog)
	if is_instance_valid(unsaved_display_dialog) and unsaved_display_dialog.visible:
		_update_unsaved_display_dialog_text()
	_update_tab_pending_indicators()
	if not _active_display_batch_changes.is_empty():
		_active_display_batch_summary = _format_staged_summary(_active_display_batch_changes)
	if (
		_active_display_revert_seconds > 0
		or (is_instance_valid(display_revert_dialog) and display_revert_dialog.visible)
	):
		_update_display_revert_dialog(_active_display_revert_seconds)
	elif is_instance_valid(display_revert_label):
		display_revert_label.text = tr(
			"New display settings were applied. Reverting to previous display settings in 15 seconds."
		)


## Updates the dialog message and progress bar for [param seconds_left].
func _update_display_revert_dialog(seconds_left: int) -> void:
	if not is_instance_valid(display_revert_dialog):
		return
	_active_display_revert_seconds = seconds_left
	var summary_clause: String = ""
	if not _active_display_batch_summary.is_empty():
		summary_clause = " (" + _active_display_batch_summary + ")"
	var message: String = (
		tr(
			"New display settings%s were applied. Reverting to previous display settings in %d seconds."
		)
		% [summary_clause, seconds_left]
	)
	if is_instance_valid(display_revert_label):
		display_revert_label.text = message
	else:
		display_revert_dialog.dialog_text = message
	if is_instance_valid(display_revert_progress_bar):
		display_revert_progress_bar.max_value = float(GraphicsManager.DISPLAY_REVERT_DURATION_SEC)
		display_revert_progress_bar.value = float(seconds_left)


## Opens [member display_revert_dialog] clamped inside the viewport and focuses Revert Now.
func _popup_display_revert_dialog_clamped() -> void:
	if not is_instance_valid(display_revert_dialog):
		return
	var vp: Viewport = get_viewport()
	var vp_size: Vector2 = (
		vp.get_visible_rect().size if is_instance_valid(vp) else Vector2(1280, 720)
	)
	var max_w: int = maxi(280, int(vp_size.x * 0.9))
	var max_h: int = maxi(160, int(vp_size.y * 0.9))
	var target_size: Vector2i = Vector2i(mini(480, max_w), mini(190, max_h))
	if is_instance_valid(display_revert_label):
		display_revert_label.custom_minimum_size = Vector2(
			float(maxi(220, target_size.x - 40)), 0.0
		)
	display_revert_dialog.min_size = Vector2i(mini(280, max_w), mini(160, max_h))
	display_revert_dialog.max_size = Vector2i(max_w, max_h)
	display_revert_dialog.size = target_size
	display_revert_dialog.popup_centered(target_size)
	_focus_revert_now_button.call_deferred()


## Moves default keyboard focus to Revert Now so accidental Enter presses stay safe.
func _focus_revert_now_button() -> void:
	if not is_instance_valid(display_revert_dialog) or not display_revert_dialog.visible:
		return
	var cancel_btn: Button = display_revert_dialog.get_cancel_button()
	if is_instance_valid(cancel_btn):
		cancel_btn.grab_focus()


## Formats a human-readable summary string for the staged display batch.
func _format_staged_summary(changes: Dictionary) -> String:
	var parts: Array[String] = []
	if changes.has("display_mode"):
		var mode_val: int = int(changes["display_mode"])
		match mode_val:
			DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
				parts.append(tr("Fullscreen"))
			DisplayServer.WINDOW_MODE_FULLSCREEN:
				parts.append(tr("Borderless"))
			DisplayServer.WINDOW_MODE_WINDOWED:
				parts.append(tr("Windowed"))
	if changes.has("screen_index"):
		parts.append(tr("Monitor %d") % (int(changes["screen_index"]) + 1))
	if changes.has("resolution_x") or changes.has("resolution_y"):
		var rx: int = int(
			changes.get(
				"resolution_x",
				GraphicsManager.get_setting("resolution_x", VideoConfig.DEFAULT_RES_X)
			)
		)
		var ry: int = int(
			changes.get(
				"resolution_y",
				GraphicsManager.get_setting("resolution_y", VideoConfig.DEFAULT_RES_Y)
			)
		)
		parts.append("%d x %d" % [rx, ry])
	if changes.has("vsync_mode"):
		var vsync_val: int = int(changes["vsync_mode"])
		match vsync_val:
			DisplayServer.VSYNC_DISABLED:
				parts.append(tr("VSync Off"))
			DisplayServer.VSYNC_ENABLED:
				parts.append(tr("VSync On"))
			DisplayServer.VSYNC_ADAPTIVE:
				parts.append(tr("VSync Adaptive"))
	if changes.has("fps_limit"):
		var fps_val: int = int(changes["fps_limit"])
		parts.append(tr("Unlimited FPS") if fps_val <= 0 else tr("%d FPS") % fps_val)
	if changes.has("ui_scale"):
		parts.append(tr("UI Scale %.2fx") % float(changes["ui_scale"]))
	return ", ".join(parts)


## Dynamically scales TopHeaderBar tab typography so all five tabs and the search bar fit.
func _fit_header_tab_typography() -> void:
	if _is_fitting_header or not is_inside_tree():
		return
	var avail_width: float = size.x
	if is_instance_valid(header_bar) and header_bar.size.x > 0.0:
		avail_width = header_bar.size.x
	var vp: Viewport = get_viewport()
	if is_instance_valid(vp):
		var vp_usable: float = vp.get_visible_rect().size.x - 64.0
		if vp_usable > 200.0 and (avail_width <= 0.0 or avail_width > vp_usable):
			avail_width = vp_usable
	var tab_sep: float = 8.0
	if is_instance_valid(tab_buttons_container):
		tab_sep = float(tab_buttons_container.get_theme_constant(&"separation", &"HBoxContainer"))
	var bar_sep: float = 4.0
	if is_instance_valid(header_bar):
		bar_sep = float(header_bar.get_theme_constant(&"separation", &"HBoxContainer"))

	var prompt_reserve: float = 0.0
	for prompt_icon: TextureRect in [tab_prev_prompt_icon, tab_next_prompt_icon]:
		if is_instance_valid(prompt_icon) and prompt_icon.visible:
			var icon_w: float = maxf(
				HEADER_PROMPT_ICON_MIN_WIDTH,
				maxf(prompt_icon.custom_minimum_size.x, prompt_icon.size.x)
			)
			prompt_reserve += icon_w + bar_sep

	_is_fitting_header = true
	SettingsControlHelpers.fit_header_tab_typography(
		get_all_tab_buttons(),
		settings_search_edit,
		avail_width,
		tab_sep,
		bar_sep,
		HEADER_TAB_MAX_FONT_SIZE,
		HEADER_TAB_MIN_FONT_SIZE,
		HEADER_SEARCH_MIN_WIDTH,
		prompt_reserve
	)
	_is_fitting_header = false


## Single-pass recursive indexer configuring diorama environments, physics, layers, lights,
## cameras, and vision assist meshes without repeated subtree scans.
func _index_and_configure_diorama_node(
	node: Node, dio_world: World3D, mask: int, light_cull: int
) -> void:
	if not is_instance_valid(node):
		return

	if node is WorldEnvironment:
		var we: WorldEnvironment = node as WorldEnvironment
		_diorama_world_environments.append(we)
		if is_instance_valid(we.environment):
			we.environment = we.environment.duplicate()
			_diorama_environment = we.environment
			if is_instance_valid(dio_world):
				dio_world.environment = we.environment

	if node is CollisionObject3D:
		var c_obj: CollisionObject3D = node as CollisionObject3D
		c_obj.collision_layer = CollisionLayers.MASK_NONE
		c_obj.collision_mask = CollisionLayers.MASK_NONE
		c_obj.process_mode = Node.PROCESS_MODE_DISABLED

	if node is Light3D:
		var light_node: Light3D = node as Light3D
		light_node.layers = mask
		light_node.light_cull_mask = light_cull
		_diorama_lights.append(light_node)
	elif node is FogVolume:
		(node as FogVolume).layers = VOLUMETRIC_LAYER_MASK
	elif node is VisualInstance3D:
		(node as VisualInstance3D).layers = mask
		if node is MeshInstance3D and node.name == &"VisionAssistMesh":
			_vision_meshes.append(node as MeshInstance3D)

	if node is Camera3D:
		var cam: Camera3D = node as Camera3D
		cam.current = false
		if cam is ExtendedCamera3D:
			(cam as ExtendedCamera3D).is_player_camera = false
		_all_diorama_cameras.append(cam)
		if cam.name == &"Camera_graphics" or cam.name == &"Camera_Graphics":
			_graphics_camera = cam

	for child: Node in node.get_children():
		_index_and_configure_diorama_node(child, dio_world, mask, light_cull)
