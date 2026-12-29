## Manages key remapping, mouse look sensitivity, aim assist, and behavior modes.
class_name ControlsPanel
extends Panel

## Structure mapping categories to project input actions.
const ACTION_CATEGORIES: Dictionary = {
	"Movement": ["forward", "backward", "left", "right", "jump", "crouch", "sprint"],
	"Interactions & Combat":
	[
		"interact",
		"shoot",
		"secondary_fire",
		"reload",
		"weapon_inspect",
		"flashlight",
		"zoom",
		"weapon_slot_1",
		"weapon_slot_2",
		"weapon_slot_3",
		"weapon_slot_4",
		"weapon_slot_5",
		"last_weapon",
		"weapon_next",
		"weapon_prev",
		"sonar_ping",
		"describe_surroundings",
		"grenade_throw"
	],
	"UI & Navigation": ["exit", "quicksave", "quickload"],
	"Developer Stuff":
	[
		"noclip",
		"console",
		"debug_menu",
		"debug_toggle_metrics",
		"debug_toggle_ui",
		"debug_toggle_diagnostics",
		"debug_toggle_4",
		"debug_toggle_5",
		"debug_toggle_6",
		"debug_toggle_7",
		"debug_toggle_8",
		"debug_toggle_9"
	]
}

## Directory path for Kenney prompt icons.
const ICON_BASE_PATH: String = "res://assets/kenney_input-prompts_1.5/Keyboard & Mouse/Default/"

## Actions requiring continuous key holding.
const HOLD_ACTIONS: Array[String] = ["describe_surroundings", "weapon_inspect"]

## Actions that must always retain at least one bound input event.
const REQUIRED_ACTIONS: Array[String] = ["exit"]

## Inactivity duration in seconds before an active remap prompt auto-cancels.
const REMAP_IDLE_TIMEOUT: float = 8.0

## Minimum hold threshold duration in seconds.
const HOLD_TIME_THRESHOLD: float = 0.45

## Time gap allowed between consecutive taps.
const MULTI_TAP_TIME_WINDOW: float = 0.30

## Tap count required to register mashing.
const MASH_THRESHOLD_COUNT: int = 3

## Time window allowed to complete a chord.
const CHORD_COMPLETION_WINDOW: float = 0.25

## Display size for prompt textures inside buttons.
@export var prompt_icon_size: Vector2 = Vector2(36.0, 36.0)

## Indicates active remapping state.
var is_remapping: bool = false

## Action key currently being remapped.
var action_to_remap: String = ""

## Active slot being edited (0 or 1).
var target_slot_index: int = 0

## Reference to active remapping button.
var remapping_button: Button = null

## Pending candidate event being tested.
var _pending_event: InputEvent = null

## List of chord input events.
var _chord_events: Array[InputEvent] = []

## Flag indicating candidate key press.
var _is_candidate_pressed: bool = false

## Hold detection timer accumulator.
var _hold_timer: float = 0.0

## Multi-tap detection timer accumulator.
var _multi_tap_timer: float = 0.0

## Chord completion timer accumulator.
var _chord_timer: float = 0.0

## Remaining inactivity seconds before auto-canceling an idle remap prompt.
var _idle_cancel_timer: float = 0.0

## Last integer countdown second displayed in the idle remap prompt text.
var _last_idle_countdown_sec: int = -1

## Count of recorded sequential presses.
var _press_count: int = 0

## Guards against the release of the key/button that activated remap listening mode.
var _awaiting_initial_press: bool = false

## Event ID whose next release should be consumed after a hold finalize.
var _consume_release_event_id: int = -1

## Tracks active direction (-1 or 1) per joypad axis during remapping for deadzone hysteresis.
var _active_joypad_axes: Dictionary[int, int] = {}

## Confirmation dialog presented when a remapped input conflicts with another action.
var conflict_dialog: ConfirmationDialog = null

## Confirmation dialog presented before resetting all controls to defaults.
var reset_confirm_dialog: ConfirmationDialog = null

## Custom Replace button added to [member conflict_dialog].
var _conflict_replace_button: Button = null

## Pending target action awaiting conflict resolution.
var _pending_conflict_target_action: String = ""

## Pending target slot index awaiting conflict resolution.
var _pending_conflict_target_slot: int = 0

## Pending remapped event awaiting conflict resolution.
var _pending_conflict_event: InputEvent = null

## Conflicting source action currently holding the duplicate binding.
var _pending_conflict_source_action: String = ""

## Conflicting source slot index currently holding the duplicate binding.
var _pending_conflict_source_slot: int = 0

## Active remap button to restore focus to after conflict resolution.
var _pending_conflict_button: Button = null

## Focus owner captured before opening [member reset_confirm_dialog].
var _pre_reset_focus_owner: Control = null

## Slider for mouse look sensitivity.
@onready var mouse_sens_slider: HSlider = %MouseSensitivitySlider

## LineEdit input for mouse sensitivity.
@onready var mouse_sens_input: LineEdit = %MouseSensitivityLine

## Slider for controller look sensitivity.
@onready var controller_sens_slider: HSlider = get_node_or_null("%ControllerSensitivitySlider")

## LineEdit input for controller sensitivity.
@onready var controller_sens_input: LineEdit = get_node_or_null("%ControllerSensitivityLine")

## Slider for right-stick radial deadzone.
@onready var stick_deadzone_slider: HSlider = get_node_or_null("%StickDeadzoneSlider")

## LineEdit input for right-stick radial deadzone.
@onready var stick_deadzone_input: LineEdit = get_node_or_null("%StickDeadzoneLine")

## CheckButton for vertical axis inversion.
@onready var invert_y_toggle: CheckButton = %InvertYToggle

## Button for disabling aim assist.
@onready var aim_assist_off_button: Button = %AimAssistOffButton

## Button for medium aim assist.
@onready var aim_assist_mid_button: Button = %AimAssistMidButton

## Button for full aim assist.
@onready var aim_assist_full_button: Button = %AimAssistFullButton

## Slider for adjusting aim assist strength.
@onready var aim_assist_slider: HSlider = %AimAssistSlider

## LineEdit input for aim assist strength.
@onready var aim_assist_input: LineEdit = %AimAssistLine

## Slider for controller vibration.
@onready var vibration_slider: HSlider = get_node_or_null("%VibrationSlider")

## LineEdit input for vibration strength.
@onready var vibration_input: LineEdit = get_node_or_null("%VibrationLine")

## Container holding categorized action rows.
@onready var action_list_container: VBoxContainer = %ActionListContainer

## GridContainer displaying table headers.
@onready var header_grid: GridContainer = %HeaderGrid

## Label displaying crouch setting text.
@onready var crouch_mode_label: Label = %CrouchModeLabel

## OptionButton for crouch toggle mode.
@onready var crouch_mode_option: OptionButton = %CrouchModeOption

## Label displaying sprint setting text.
@onready var sprint_mode_label: Label = %SprintModeLabel

## OptionButton for sprint toggle mode.
@onready var sprint_mode_option: OptionButton = %SprintModeOption

## Label displaying valve setting text.
@onready var valve_mode_label: Label = %ValveModeLabel

## OptionButton for valve turn mode.
@onready var valve_mode_option: OptionButton = %ValveModeOption


## Configures UI listeners and builds the action rebind list in [method _ready].
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	print("UI: Controls Panel initialized.")
	if is_instance_valid(crouch_mode_option):
		crouch_mode_option.focus_mode = Control.FOCUS_ALL
	if is_instance_valid(sprint_mode_option):
		sprint_mode_option.focus_mode = Control.FOCUS_ALL
	if is_instance_valid(valve_mode_option):
		valve_mode_option.focus_mode = Control.FOCUS_ALL

	visibility_changed.connect(_on_visibility_changed)
	_setup_dialogs()
	_format_header_grid()
	_ensure_all_actions_registered()
	_setup_behavior_controls()
	_setup_mouse_aim_controls()
	_create_control_list()
	if is_instance_valid(GlobalSettings):
		if not GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.connect(_on_setting_changed)
	if is_instance_valid(InputHelper) and InputHelper.has_signal(&"controller_family_changed"):
		if not InputHelper.controller_family_changed.is_connected(_on_controller_family_changed):
			InputHelper.controller_family_changed.connect(_on_controller_family_changed)


## Disconnects live settings and controller listeners on tree exit.
func _exit_tree() -> void:
	if is_instance_valid(GlobalSettings):
		if GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.disconnect(_on_setting_changed)
	if is_instance_valid(InputHelper) and InputHelper.has_signal(&"controller_family_changed"):
		if InputHelper.controller_family_changed.is_connected(_on_controller_family_changed):
			InputHelper.controller_family_changed.disconnect(_on_controller_family_changed)


## Cancels any active remapping or open confirmation dialogs when the panel loses visibility.
func _on_visibility_changed() -> void:
	if is_visible_in_tree():
		return
	if is_remapping:
		cancel_remapping(false)
	if is_instance_valid(conflict_dialog) and conflict_dialog.visible:
		conflict_dialog.hide()
		resolve_conflict_cancel(false)
	if is_instance_valid(reset_confirm_dialog) and reset_confirm_dialog.visible:
		reset_confirm_dialog.hide()
		_on_reset_dialog_canceled(false)


## Initializes or lazily creates confirmation dialogs for conflicts and full resets.
func _setup_dialogs() -> void:
	_ensure_conflict_dialog()
	_ensure_reset_confirm_dialog()


## Ensures [member conflict_dialog] exists and has Swap, Replace, and Cancel actions wired.
func _ensure_conflict_dialog() -> ConfirmationDialog:
	if not is_instance_valid(conflict_dialog):
		conflict_dialog = get_node_or_null("%ConflictDialog") as ConfirmationDialog
	if not is_instance_valid(conflict_dialog):
		conflict_dialog = ConfirmationDialog.new()
		conflict_dialog.name = "ConflictDialog"
		add_child(conflict_dialog)
	conflict_dialog.hide()
	if not is_instance_valid(_conflict_replace_button):
		_conflict_replace_button = conflict_dialog.add_button(tr("Replace"), false, "replace")
	var conflict_custom_buttons: Array[Dictionary] = []
	if is_instance_valid(_conflict_replace_button):
		conflict_custom_buttons.append({"button": _conflict_replace_button, "key": "Replace"})
	SettingsControlHelpers.register_localized_modal(
		conflict_dialog, "Input Conflict", "Swap", "Cancel", "", conflict_custom_buttons
	)
	if not conflict_dialog.confirmed.is_connected(_on_conflict_dialog_confirmed):
		conflict_dialog.confirmed.connect(_on_conflict_dialog_confirmed)
	if not conflict_dialog.canceled.is_connected(_on_conflict_dialog_canceled):
		conflict_dialog.canceled.connect(_on_conflict_dialog_canceled)
	if not conflict_dialog.custom_action.is_connected(_on_conflict_dialog_custom_action):
		conflict_dialog.custom_action.connect(_on_conflict_dialog_custom_action)
	return conflict_dialog


## Ensures [member reset_confirm_dialog] exists and has Reset and Cancel actions wired.
func _ensure_reset_confirm_dialog() -> ConfirmationDialog:
	if not is_instance_valid(reset_confirm_dialog):
		reset_confirm_dialog = get_node_or_null("%ResetConfirmDialog") as ConfirmationDialog
	if not is_instance_valid(reset_confirm_dialog):
		reset_confirm_dialog = ConfirmationDialog.new()
		reset_confirm_dialog.name = "ResetConfirmDialog"
		add_child(reset_confirm_dialog)
	reset_confirm_dialog.hide()
	SettingsControlHelpers.register_localized_modal(
		reset_confirm_dialog,
		"Reset Controls",
		"Reset",
		"Cancel",
		(
			"Reset all keybinds, sensitivity, aim assist, vibration, and control behavior modes "
			+ "to defaults?"
		)
	)
	if not reset_confirm_dialog.confirmed.is_connected(_on_reset_dialog_confirmed):
		reset_confirm_dialog.confirmed.connect(_on_reset_dialog_confirmed)
	if not reset_confirm_dialog.canceled.is_connected(_on_reset_dialog_canceled):
		reset_confirm_dialog.canceled.connect(_on_reset_dialog_canceled)
	return reset_confirm_dialog


## Refreshes all visible action slot icons when the connected controller family changes.
func _on_controller_family_changed(_family: String) -> void:
	_refresh_all_slot_buttons()


## Cancels an active remapping session, restores UI state, and optionally restores focus.
func cancel_remapping(restore_focus: bool = true) -> void:
	if not is_remapping and not is_instance_valid(remapping_button):
		return
	var active_btn: Button = remapping_button
	var action_name: String = action_to_remap
	var slot_idx: int = target_slot_index
	is_remapping = false
	set_process(false)
	remapping_button = null
	action_to_remap = ""
	target_slot_index = 0
	_consume_release_event_id = -1
	_reset_gesture_state()
	if is_instance_valid(active_btn):
		if active_btn.button_pressed:
			active_btn.set_pressed_no_signal(false)
		if not action_name.is_empty():
			_update_slot_button_text(active_btn, action_name, slot_idx)
		if restore_focus and active_btn.is_visible_in_tree():
			active_btn.grab_focus()


## Monitors input gesture and inactivity auto-cancel timers each frame while remapping is active.
func _process(delta: float) -> void:
	if not is_remapping:
		return

	if _pending_event == null and _chord_events.is_empty():
		_idle_cancel_timer -= delta
		if _idle_cancel_timer <= 0.0:
			cancel_remapping(true)
			return
		_update_remap_idle_prompt()
		return

	if _pending_event == null:
		return

	if _chord_timer > 0.0:
		_chord_timer -= delta
		if _chord_timer <= 0.0 and _chord_events.size() > 1:
			_finalize_chord_remap()
			return

	if _is_candidate_pressed:
		_hold_timer += delta
		if _hold_timer >= HOLD_TIME_THRESHOLD:
			if _press_count >= 2:
				_pending_event.set_meta("gesture", "double_tap_hold")
			else:
				_pending_event.set_meta("gesture", "hold")
			_finalize_gesture_remap(_pending_event)
	elif _multi_tap_timer > 0.0:
		_multi_tap_timer -= delta
		if _multi_tap_timer <= 0.0:
			if _press_count >= MASH_THRESHOLD_COUNT:
				_pending_event.set_meta("gesture", "mash")
			elif _press_count == 2:
				_pending_event.set_meta("gesture", "double_tap")
			else:
				_pending_event.set_meta("gesture", "single_tap")
			_finalize_gesture_remap(_pending_event)


## Closes the topmost active confirmation dialog and restores prior focus, returning true if open.
func close_active_dialog() -> bool:
	if is_instance_valid(conflict_dialog) and conflict_dialog.visible:
		conflict_dialog.hide()
		resolve_conflict_cancel(true)
		return true
	if is_instance_valid(reset_confirm_dialog) and reset_confirm_dialog.visible:
		reset_confirm_dialog.hide()
		_on_reset_dialog_canceled(true)
		return true
	return false


## Captures incoming input events during remapping and handles dialog cancel guards.
func _input(event: InputEvent) -> void:
	if not visible:
		return

	if is_instance_valid(conflict_dialog) and conflict_dialog.visible:
		if _is_cancel_dialog_event(event):
			close_active_dialog()
			_mark_input_handled()
		return

	if is_instance_valid(reset_confirm_dialog) and reset_confirm_dialog.visible:
		if _is_cancel_dialog_event(event):
			close_active_dialog()
			_mark_input_handled()
		return

	if not is_remapping:
		if _consume_release_event_id != -1:
			if (
				event is InputEventKey
				or event is InputEventMouseButton
				or event is InputEventJoypadButton
			):
				if (
					not event.is_pressed()
					and InputEventCodec.encode_event_id(event) == _consume_release_event_id
				):
					_consume_release_event_id = -1
					_mark_input_handled()
				elif event.is_pressed():
					_consume_release_event_id = -1
		return

	if _is_cancel_remap_event(event):
		cancel_remapping(true)
		_mark_input_handled()
		return

	if event is InputEventKey:
		var key_event: InputEventKey = event
		if key_event.is_echo():
			_mark_input_handled()
			return
		var clean_key: InputEventKey = InputEventKey.new()
		clean_key.physical_keycode = key_event.physical_keycode
		clean_key.keycode = key_event.keycode
		_capture_discrete_remap_event(clean_key, key_event.is_pressed())
		_mark_input_handled()
	elif event is InputEventMouseButton:
		var mouse_event: InputEventMouseButton = event
		var clean_mouse: InputEventMouseButton = InputEventMouseButton.new()
		clean_mouse.button_index = mouse_event.button_index
		_capture_discrete_remap_event(clean_mouse, mouse_event.is_pressed())
		_mark_input_handled()
	elif event is InputEventJoypadButton:
		var joy_event: InputEventJoypadButton = event
		var clean_joy: InputEventJoypadButton = InputEventJoypadButton.new()
		clean_joy.button_index = joy_event.button_index
		_capture_discrete_remap_event(clean_joy, joy_event.is_pressed())
		_mark_input_handled()
	elif event is InputEventJoypadMotion:
		_capture_joypad_motion_remap_event(event as InputEventJoypadMotion)


## Returns true when [param event] is a keyboard Escape press that cancels active remapping.
func _is_cancel_remap_event(event: InputEvent) -> bool:
	if not (event is InputEventKey):
		return false
	var key_event: InputEventKey = event
	if not key_event.is_pressed() or key_event.is_echo():
		return false
	return key_event.keycode == KEY_ESCAPE or key_event.physical_keycode == KEY_ESCAPE


## Returns true when [param event] cancels an open confirmation dialog (ui_cancel or Gamepad B).
func _is_cancel_dialog_event(event: InputEvent) -> bool:
	if event.is_action_pressed("ui_cancel"):
		return true
	if event is InputEventJoypadButton:
		var joy_btn: InputEventJoypadButton = event
		if joy_btn.is_pressed() and joy_btn.button_index == JOY_BUTTON_B:
			return true
	return false


## Updates the active remap button prompt with the remaining inactivity countdown in seconds.
func _update_remap_idle_prompt() -> void:
	if not is_instance_valid(remapping_button):
		return
	var remaining_sec: int = maxi(1, ceili(_idle_cancel_timer))
	if remaining_sec == _last_idle_countdown_sec:
		return
	_last_idle_countdown_sec = remaining_sec
	remapping_button.text = tr("Press, Hold, 2x, Mash, or Chord... (%ds)") % remaining_sec


## Marks the current viewport input event as handled when inside a viewport.
func _mark_input_handled() -> void:
	var vp: Viewport = get_viewport()
	if vp != null:
		vp.set_input_as_handled()


## Guards initial activation release before feeding discrete inputs to gesture detection.
func _capture_discrete_remap_event(clean_event: InputEvent, is_pressed: bool) -> void:
	if _awaiting_initial_press:
		if not is_pressed:
			return
		_awaiting_initial_press = false
	_process_gesture_event(clean_event, is_pressed)


## Applies deadzone and hysteresis edge detection to joypad motion events during remapping.
func _capture_joypad_motion_remap_event(motion: InputEventJoypadMotion) -> void:
	var axis_idx: int = int(motion.axis)
	var val: float = motion.axis_value
	var prev_dir: int = _active_joypad_axes[axis_idx] if _active_joypad_axes.has(axis_idx) else 0
	var new_dir: int = InputEventCodec.step_joypad_axis_direction(prev_dir, val)

	if absf(val) >= InputEventCodec.JOYPAD_AXIS_RELEASE_THRESHOLD or new_dir != prev_dir:
		_mark_input_handled()

	if new_dir == prev_dir:
		return

	if prev_dir != 0:
		var release_motion: InputEventJoypadMotion = InputEventJoypadMotion.new()
		release_motion.axis = motion.axis
		release_motion.axis_value = float(prev_dir)
		_capture_discrete_remap_event(release_motion, false)

	if new_dir != 0:
		_active_joypad_axes[axis_idx] = new_dir
		var press_motion: InputEventJoypadMotion = InputEventJoypadMotion.new()
		press_motion.axis = motion.axis
		press_motion.axis_value = float(new_dir)
		_capture_discrete_remap_event(press_motion, true)
	else:
		_active_joypad_axes.erase(axis_idx)


## Opens the confirmation dialog before resetting all controls settings to defaults.
func request_reset_to_defaults() -> void:
	print("UI: ControlsPanel -> Requesting reset confirmation.")
	if is_remapping:
		cancel_remapping(false)
	var vp: Viewport = get_viewport()
	_pre_reset_focus_owner = vp.gui_get_focus_owner() if vp != null else null
	var dlg: ConfirmationDialog = _ensure_reset_confirm_dialog()
	dlg.popup_centered()
	var cancel_btn: Button = dlg.get_cancel_button()
	if is_instance_valid(cancel_btn) and cancel_btn.is_visible_in_tree():
		cancel_btn.grab_focus()
		return
	var ok_btn: Button = dlg.get_ok_button()
	if is_instance_valid(ok_btn) and ok_btn.is_visible_in_tree():
		ok_btn.grab_focus()


## Executes the full reset after player confirmation and restores UI focus.
func _on_reset_dialog_confirmed() -> void:
	reset_to_defaults()
	_restore_pre_reset_focus()


## Cancels the pending reset without changing settings and optionally restores focus.
func _on_reset_dialog_canceled(restore_focus: bool = true) -> void:
	if restore_focus:
		_restore_pre_reset_focus()
	else:
		_pre_reset_focus_owner = null


## Restores focus to the control focused prior to opening [member reset_confirm_dialog].
func _restore_pre_reset_focus() -> void:
	var target_ctrl: Control = _pre_reset_focus_owner
	_pre_reset_focus_owner = null
	if is_instance_valid(target_ctrl) and target_ctrl.is_visible_in_tree():
		target_ctrl.grab_focus()


## Resets all bindings, shared input controls, and behavior modes to canonical defaults.
func reset_to_defaults() -> void:
	print("UI: ControlsPanel -> Executing full reset to defaults.")
	if is_remapping:
		cancel_remapping(false)
	InputMap.load_from_project_settings()
	if is_instance_valid(GlobalSettings):
		GlobalSettings.ensure_default_actions()
	for category: String in ACTION_CATEGORIES.keys():
		for action: String in ACTION_CATEGORIES[category]:
			_save_action_mapping(action)

	SettingsControlHelpers.reset_shared_input_controls(get_tree())
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_TOGGLE_CROUCH,
		SettingsSchema.DEFAULT_TOGGLE_CROUCH
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_TOGGLE_SPRINT,
		SettingsSchema.DEFAULT_TOGGLE_SPRINT
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY,
		SettingsSchema.KEY_VALVE_TURN_MODE,
		SettingsSchema.DEFAULT_VALVE_TURN_MODE
	)

	_reload_shared_input_widgets()
	_populate_behavior_controls()
	_refresh_all_slot_buttons()

	if is_instance_valid(GestureInputManager):
		GestureInputManager.rebuild_binding_cache()
	_reload_accessibility_controls_sections()


## Reloads sensitivity, deadzone, invert Y, aim assist, and vibration widgets from [GlobalSettings].
func _reload_shared_input_widgets() -> void:
	var shared_sliders: Array[HSlider] = [
		mouse_sens_slider,
		aim_assist_slider,
		vibration_slider,
		controller_sens_slider,
		stick_deadzone_slider
	]
	var shared_inputs: Array[LineEdit] = [
		mouse_sens_input,
		aim_assist_input,
		vibration_input,
		controller_sens_input,
		stick_deadzone_input
	]
	var aim_buttons: Array[Button] = [
		aim_assist_off_button, aim_assist_mid_button, aim_assist_full_button
	]
	SettingsControlHelpers.load_shared_input_controls(
		get_tree(), shared_sliders, shared_inputs, invert_y_toggle, aim_buttons
	)


## Refreshes all action slot buttons and clear-button disabled states, or for a single action.
func _refresh_all_slot_buttons(only_action: String = "") -> void:
	if not is_instance_valid(action_list_container):
		return
	var grids: Array[Node] = action_list_container.find_children("", "GridContainer", true, false)
	for grid: Node in grids:
		for child: Node in grid.get_children():
			if not (child is Button):
				continue
			var btn: Button = child as Button
			if btn.has_meta("clear_action"):
				var clear_action_meta: Variant = btn.get_meta("clear_action")
				var clear_action: String = clear_action_meta if clear_action_meta is String else ""
				if not only_action.is_empty() and clear_action != only_action:
					continue
				btn.disabled = _should_disable_clear_button(clear_action)
				continue
			if not btn.has_meta("slot"):
				continue
			if is_remapping and btn == remapping_button:
				continue
			var action_meta: Variant = btn.get_meta("action")
			var slot_meta: Variant = btn.get_meta("slot")
			var action_name: String = action_meta if action_meta is String else ""
			if not only_action.is_empty() and action_name != only_action:
				continue
			var slot_id: int = slot_meta if slot_meta is int else 0
			_update_slot_button_text(btn, action_name, slot_id)


## Returns true when [param action] is required to retain at least one bound event.
func _is_required_action(action: String) -> bool:
	return action in REQUIRED_ACTIONS


## Returns true when clear buttons for [param action] must be disabled to preserve a required bind.
func _should_disable_clear_button(action: String) -> bool:
	if not _is_required_action(action):
		return false
	if not InputMap.has_action(action):
		return true
	return InputMap.action_get_events(action).size() <= 1


## Updates the disabled state of all clear buttons belonging to [param action].
func _update_clear_buttons_for_action(action: String) -> void:
	if not is_instance_valid(action_list_container):
		return
	var should_disable: bool = _should_disable_clear_button(action)
	var grids: Array[Node] = action_list_container.find_children("", "GridContainer", true, false)
	for grid: Node in grids:
		for child: Node in grid.get_children():
			if child is Button and child.has_meta("clear_action"):
				if str(child.get_meta("clear_action")) == action:
					(child as Button).disabled = should_disable


## Reloads any [AccessibilityControlsSection] nodes in the scene tree to stay synchronized.
func _reload_accessibility_controls_sections() -> void:
	var tree: SceneTree = get_tree()
	if not is_instance_valid(tree) or not is_instance_valid(tree.root):
		return
	var grids: Array[Node] = tree.root.find_children("", "GridContainer", true, false)
	for node: Node in grids:
		if node is AccessibilityControlsSection:
			(node as AccessibilityControlsSection).load_settings()


## Connects and synchronizes mouse, controller, and aim input widgets.
func _setup_mouse_aim_controls() -> void:
	print("UI: Configuring Mouse & Aim sliders.")
	var shared_sliders: Array[HSlider] = [
		mouse_sens_slider,
		aim_assist_slider,
		vibration_slider,
		controller_sens_slider,
		stick_deadzone_slider
	]
	var shared_inputs: Array[LineEdit] = [
		mouse_sens_input,
		aim_assist_input,
		vibration_input,
		controller_sens_input,
		stick_deadzone_input
	]
	var aim_buttons: Array[Button] = [
		aim_assist_off_button, aim_assist_mid_button, aim_assist_full_button
	]
	SettingsControlHelpers.bind_shared_input_controls(
		SettingsSliderBinder.CommitMode.LIVE_DRAG_SAVE_GLOBAL,
		get_tree(),
		shared_sliders,
		shared_inputs,
		invert_y_toggle,
		aim_buttons,
		false
	)
	SettingsControlHelpers.load_shared_input_controls(
		get_tree(), shared_sliders, shared_inputs, invert_y_toggle, aim_buttons
	)


## Formats the 5-column header grid and creates missing reset headers.
func _format_header_grid() -> void:
	print("UI: Formatting controls header grid.")
	if not is_instance_valid(header_grid):
		return
	header_grid.columns = 5
	header_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var labels: Array[Node] = header_grid.get_children()
	if labels.is_empty():
		return

	var reset_primary_header: Label = (
		header_grid.get_node_or_null("ColClearPrimary")
		if header_grid.get_node_or_null("ColClearPrimary") is Label
		else null
	)
	if reset_primary_header == null:
		reset_primary_header = Label.new()
		reset_primary_header.name = "ColClearPrimary"
		header_grid.add_child(reset_primary_header)

	var action_header: Label = (
		header_grid.get_node_or_null("ColAction")
		if header_grid.get_node_or_null("ColAction") is Label
		else null
	)
	var primary_header: Label = (
		header_grid.get_node_or_null("ColPrimary")
		if header_grid.get_node_or_null("ColPrimary") is Label
		else null
	)
	var secondary_header: Label = (
		header_grid.get_node_or_null("ColSecondary")
		if header_grid.get_node_or_null("ColSecondary") is Label
		else null
	)
	var reset_secondary_header: Label = (
		header_grid.get_node_or_null("ColClear")
		if header_grid.get_node_or_null("ColClear") is Label
		else null
	)

	if is_instance_valid(action_header):
		header_grid.move_child(action_header, 0)
		action_header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		action_header.size_flags_stretch_ratio = 2.0
		action_header.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT

	if is_instance_valid(primary_header):
		header_grid.move_child(primary_header, 1)
		primary_header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		primary_header.size_flags_stretch_ratio = 2.0
		primary_header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	if is_instance_valid(reset_primary_header):
		header_grid.move_child(reset_primary_header, 2)
		reset_primary_header.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		reset_primary_header.custom_minimum_size = Vector2(40.0, 0.0)
		reset_primary_header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		if is_instance_valid(reset_secondary_header):
			reset_primary_header.theme_type_variation = (
				reset_secondary_header.theme_type_variation
			)
			reset_primary_header.text = reset_secondary_header.text

	if is_instance_valid(secondary_header):
		header_grid.move_child(secondary_header, 3)
		secondary_header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		secondary_header.size_flags_stretch_ratio = 2.0
		secondary_header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	if is_instance_valid(reset_secondary_header):
		header_grid.move_child(reset_secondary_header, 4)
		reset_secondary_header.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		reset_secondary_header.custom_minimum_size = Vector2(40.0, 0.0)
		reset_secondary_header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


## Ensures all defined actions exist in [InputMap].
func _ensure_all_actions_registered() -> void:
	print("ControlsPanel: Verifying action mappings in InputMap.")
	if is_instance_valid(GlobalSettings):
		GlobalSettings.ensure_default_actions(true)
	for category: String in ACTION_CATEGORIES.keys():
		for action: String in ACTION_CATEGORIES[category]:
			if not InputMap.has_action(action):
				print("System: Registering missing action: ", action)
				InputMap.add_action(action)
	if is_instance_valid(GestureInputManager):
		GestureInputManager.rebuild_binding_cache()


## Refreshes localized behavior labels, dropdown items, action list, and modals on locale changes.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_populate_behavior_controls()
		_create_control_list()
		_refresh_localized_dialogs()


## Refreshes [member conflict_dialog] and [member reset_confirm_dialog] on locale change.
func _refresh_localized_dialogs() -> void:
	SettingsControlHelpers.refresh_localized_modals([conflict_dialog, reset_confirm_dialog])
	if (
		is_instance_valid(conflict_dialog)
		and _pending_conflict_event != null
		and not _pending_conflict_source_action.is_empty()
	):
		_refresh_conflict_dialog_body(conflict_dialog)


## Configures behavior dropdowns for crouch, sprint, and valve interactions.
func _setup_behavior_controls() -> void:
	print("UI: Configuring Input Behavior dropdowns.")
	_populate_behavior_controls()

	if is_instance_valid(crouch_mode_option):
		crouch_mode_option.item_selected.connect(
			func(idx: int) -> void:
				var m: String = SettingsControlHelpers.get_dropdown_canonical_value(
					crouch_mode_option, idx
				)
				var toggle_enabled: bool = m == "Toggle"
				print("Settings: Changed Crouch Mode -> ", m)
				GlobalSettings.save_setting(
					SettingsSchema.SECTION_ACCESSIBILITY,
					SettingsSchema.KEY_TOGGLE_CROUCH,
					toggle_enabled
				)
		)

	if is_instance_valid(sprint_mode_option):
		sprint_mode_option.item_selected.connect(
			func(idx: int) -> void:
				var m: String = SettingsControlHelpers.get_dropdown_canonical_value(
					sprint_mode_option, idx
				)
				var toggle_enabled: bool = m == "Toggle"
				print("Settings: Changed Sprint Mode -> ", m)
				GlobalSettings.save_setting(
					SettingsSchema.SECTION_ACCESSIBILITY,
					SettingsSchema.KEY_TOGGLE_SPRINT,
					toggle_enabled
				)
		)

	if is_instance_valid(valve_mode_option):
		valve_mode_option.item_selected.connect(
			func(idx: int) -> void:
				var m: String = SettingsControlHelpers.get_dropdown_canonical_value(
					valve_mode_option, idx
				)
				print("Settings: Changed Valve Mode -> ", m)
				GlobalSettings.save_setting(
					SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_VALVE_TURN_MODE, m
				)
		)


## Synchronizes crouch and sprint dropdowns when updated externally.
func _on_setting_changed(section: String, key: String, value: Variant) -> void:
	if section != SettingsSchema.SECTION_ACCESSIBILITY or not (value is bool):
		return
	var target_idx: int = 1 if (value as bool) else 0
	if key == SettingsSchema.KEY_TOGGLE_CROUCH and is_instance_valid(crouch_mode_option):
		if crouch_mode_option.selected != target_idx:
			crouch_mode_option.selected = target_idx
	elif key == SettingsSchema.KEY_TOGGLE_SPRINT and is_instance_valid(sprint_mode_option):
		if sprint_mode_option.selected != target_idx:
			sprint_mode_option.selected = target_idx


## Populates localized labels and canonical-metadata dropdown items for input behaviors.
func _populate_behavior_controls() -> void:
	if is_instance_valid(crouch_mode_label):
		crouch_mode_label.set_meta("translation_key", "Crouch Mode")
		crouch_mode_label.text = tr("Crouch Mode")
	if is_instance_valid(sprint_mode_label):
		sprint_mode_label.set_meta("translation_key", "Sprint Mode")
		sprint_mode_label.text = tr("Sprint Mode")
	if is_instance_valid(valve_mode_label):
		valve_mode_label.set_meta("translation_key", "Valve Turn Mode")
		valve_mode_label.text = tr("Valve Turn Mode")

	if is_instance_valid(crouch_mode_option):
		crouch_mode_option.clear()
		crouch_mode_option.add_item(tr("Hold"), 0)
		crouch_mode_option.set_item_metadata(0, "Hold")
		crouch_mode_option.add_item(tr("Toggle"), 1)
		crouch_mode_option.set_item_metadata(1, "Toggle")
		var is_toggle_crouch: bool = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_TOGGLE_CROUCH,
			SettingsSchema.DEFAULT_TOGGLE_CROUCH
		)
		crouch_mode_option.selected = 1 if is_toggle_crouch else 0

	if is_instance_valid(sprint_mode_option):
		sprint_mode_option.clear()
		sprint_mode_option.add_item(tr("Hold"), 0)
		sprint_mode_option.set_item_metadata(0, "Hold")
		sprint_mode_option.add_item(tr("Toggle"), 1)
		sprint_mode_option.set_item_metadata(1, "Toggle")
		var is_toggle_sprint: bool = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_TOGGLE_SPRINT,
			SettingsSchema.DEFAULT_TOGGLE_SPRINT
		)
		sprint_mode_option.selected = 1 if is_toggle_sprint else 0

	if is_instance_valid(valve_mode_option):
		valve_mode_option.clear()
		valve_mode_option.add_item(tr("Hold"), 0)
		valve_mode_option.set_item_metadata(0, "Hold")
		valve_mode_option.add_item(tr("One-Time Press"), 1)
		valve_mode_option.set_item_metadata(1, "One-Time Press")
		valve_mode_option.add_item(tr("Rapid Mash"), 2)
		valve_mode_option.set_item_metadata(2, "Rapid Mash")
		var sv_val: Variant = GlobalSettings.get_setting(
			SettingsSchema.SECTION_GAMEPLAY,
			SettingsSchema.KEY_VALVE_TURN_MODE,
			SettingsSchema.DEFAULT_VALVE_TURN_MODE
		)
		var sv: String = sv_val if sv_val is String else SettingsSchema.DEFAULT_VALVE_TURN_MODE
		SettingsControlHelpers.select_dropdown_text(valve_mode_option, sv)


## Generates action list remapping items grouped by category.
func _create_control_list() -> void:
	if not is_instance_valid(action_list_container):
		return
	print("UI: Building categorized controls list.")
	for child: Node in action_list_container.get_children():
		child.queue_free()

	for category: String in ACTION_CATEGORIES.keys():
		var category_title: Label = Label.new()
		category_title.set_meta("translation_key", category)
		category_title.text = tr(category)
		category_title.theme_type_variation = "HeaderMedium"
		action_list_container.add_child(category_title)

		var grid: GridContainer = GridContainer.new()
		grid.columns = 5
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		action_list_container.add_child(grid)

		var actions: Array = ACTION_CATEGORIES[category]
		for action: String in actions:
			_create_action_row(grid, action)


## Creates a rebind row with primary and secondary slots.
func _create_action_row(parent_grid: GridContainer, action: String) -> void:
	var action_key: String = action.replace("_", " ").capitalize()
	var action_label: Label = Label.new()
	action_label.set_meta("translation_key", action_key)
	action_label.text = tr(action_key)
	action_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	action_label.size_flags_stretch_ratio = 2.0
	action_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent_grid.add_child(action_label)

	var primary_btn: Button = Button.new()
	primary_btn.focus_mode = Control.FOCUS_ALL
	primary_btn.toggle_mode = true
	primary_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	primary_btn.size_flags_stretch_ratio = 2.0
	primary_btn.set_meta("action", action)
	primary_btn.set_meta("slot", 0)
	primary_btn.toggled.connect(_on_remap_button_toggled.bind(primary_btn, action, 0))
	parent_grid.add_child(primary_btn)

	var clear_primary_btn: Button = Button.new()
	clear_primary_btn.focus_mode = Control.FOCUS_ALL
	clear_primary_btn.text = "✕"
	clear_primary_btn.custom_minimum_size = Vector2(40.0, 0.0)
	clear_primary_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	clear_primary_btn.tooltip_text = tr("Clear primary binding")
	clear_primary_btn.set_meta("clear_action", action)
	clear_primary_btn.set_meta("clear_slot", 0)
	parent_grid.add_child(clear_primary_btn)

	var secondary_btn: Button = Button.new()
	secondary_btn.focus_mode = Control.FOCUS_ALL
	secondary_btn.toggle_mode = true
	secondary_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	secondary_btn.size_flags_stretch_ratio = 2.0
	secondary_btn.set_meta("action", action)
	secondary_btn.set_meta("slot", 1)
	secondary_btn.toggled.connect(_on_remap_button_toggled.bind(secondary_btn, action, 1))
	parent_grid.add_child(secondary_btn)

	var clear_secondary_btn: Button = Button.new()
	clear_secondary_btn.focus_mode = Control.FOCUS_ALL
	clear_secondary_btn.text = "✕"
	clear_secondary_btn.custom_minimum_size = Vector2(40.0, 0.0)
	clear_secondary_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	clear_secondary_btn.tooltip_text = tr("Clear secondary binding")
	clear_secondary_btn.set_meta("clear_action", action)
	clear_secondary_btn.set_meta("clear_slot", 1)
	parent_grid.add_child(clear_secondary_btn)

	clear_primary_btn.pressed.connect(
		_on_clear_slot_pressed.bind(action, 0, primary_btn, secondary_btn)
	)
	clear_secondary_btn.pressed.connect(
		_on_clear_slot_pressed.bind(action, 1, primary_btn, secondary_btn)
	)

	var disable_clear: bool = _should_disable_clear_button(action)
	clear_primary_btn.disabled = disable_clear
	clear_secondary_btn.disabled = disable_clear

	_update_slot_button_text(primary_btn, action, 0)
	_update_slot_button_text(secondary_btn, action, 1)


## Clears an event slot binding and syncs UI buttons.
func _on_clear_slot_pressed(
	action: String, slot_index: int, primary_btn: Button, secondary_btn: Button
) -> void:
	print("UI: Player cleared slot ", slot_index, " for action: ", action)
	if is_remapping:
		if remapping_button == primary_btn or remapping_button == secondary_btn:
			remapping_button.button_pressed = false

	if InputMap.has_action(action):
		var events: Array[InputEvent] = InputMap.action_get_events(action)
		if _is_required_action(action) and events.size() <= 1:
			_update_clear_buttons_for_action(action)
			return
		if slot_index == 0 and events.size() > 0:
			events.remove_at(0)
		elif slot_index == 1 and events.size() > 1:
			events.remove_at(1)

		InputMap.action_erase_events(action)
		for ev: InputEvent in events:
			InputMap.action_add_event(action, ev)

	_save_action_mapping(action)
	_update_slot_button_text(primary_btn, action, 0)
	_update_slot_button_text(secondary_btn, action, 1)
	_update_clear_buttons_for_action(action)
	if is_instance_valid(GestureInputManager):
		GestureInputManager.rebuild_binding_cache()


## Normalizes input string names.
func _sanitize_key_name(raw_text: String) -> String:
	var clean: String = raw_text
	clean = clean.replace(" - Physical", "")
	clean = clean.replace(" (Physical)", "")
	clean = clean.replace("Physical ", "")
	return clean.strip_edges()


## Builds an icon or text control for an event.
func _create_event_display_node(event: InputEvent) -> Control:
	var icon_tex: Texture2D = (
		InputHelper.get_event_icon(event) if is_instance_valid(InputHelper) else null
	)
	if icon_tex != null:
		var tex_rect: TextureRect = TextureRect.new()
		tex_rect.texture = icon_tex
		tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tex_rect.custom_minimum_size = prompt_icon_size
		tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return tex_rect
	var lbl: Label = Label.new()
	lbl.text = (
		InputHelper.format_event_label(event)
		if is_instance_valid(InputHelper)
		else _sanitize_key_name(event.as_text())
	)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return lbl


## Updates display layout and icons on a slot button.
func _update_slot_button_text(button: Button, action: String, slot_index: int) -> void:
	if not is_instance_valid(button):
		return
	var events: Array[InputEvent] = InputMap.action_get_events(action)
	var existing_container: Node = button.get_node_or_null("PreviewContainer")
	if existing_container != null:
		button.remove_child(existing_container)
		existing_container.queue_free()

	button.icon = null
	button.text = ""

	if events.size() <= slot_index:
		button.text = "—"
		return

	var target_ev: InputEvent = events[slot_index]
	var gesture: String = ""
	if target_ev.has_meta("gesture"):
		var raw_gesture: Variant = target_ev.get_meta("gesture")
		if raw_gesture is String:
			gesture = raw_gesture

	var container: HBoxContainer = HBoxContainer.new()
	container.name = "PreviewContainer"
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	container.alignment = BoxContainer.ALIGNMENT_CENTER
	container.set_anchors_preset(Control.PRESET_FULL_RECT)
	container.add_theme_constant_override("separation", 6)
	button.add_child(container)

	var prefix: String = ""
	if gesture == "hold" or action in HOLD_ACTIONS:
		prefix = tr("Hold")
	elif gesture == "double_tap":
		prefix = "2x"
	elif gesture == "double_tap_hold":
		prefix = tr("2x Hold")
	elif gesture == "mash":
		prefix = tr("Mash")

	if not prefix.is_empty():
		var prefix_label: Label = Label.new()
		prefix_label.text = prefix
		prefix_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		container.add_child(prefix_label)

	if target_ev.has_meta("chord_keys"):
		var raw_keys: Variant = target_ev.get_meta("chord_keys")
		var keys_array: Array = []
		if raw_keys is Array:
			keys_array = raw_keys
		var is_ordered: bool = gesture == "ordered_chord"
		for i: int in range(keys_array.size()):
			var key_val: Variant = keys_array[i]
			var key_id: int = 0
			if key_val is int:
				key_id = key_val
			var ev: InputEvent = InputEventCodec.decode_event_id(key_id)
			container.add_child(_create_event_display_node(ev))
			if i < keys_array.size() - 1:
				var sep: Label = Label.new()
				sep.text = " → " if is_ordered else " + "
				sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
				container.add_child(sep)
	else:
		container.add_child(_create_event_display_node(target_ev))


## Handles remapping button click to listen for hardware inputs.
func _on_remap_button_toggled(
	toggled_on: bool, button: Button, action: String, slot_index: int
) -> void:
	if not is_instance_valid(button):
		return
	var existing_container: Node = button.get_node_or_null("PreviewContainer")
	if existing_container != null:
		button.remove_child(existing_container)
		existing_container.queue_free()

	if toggled_on:
		print("UI: Remap started for: ", action, " [Slot ", slot_index, "]")
		if is_instance_valid(remapping_button) and remapping_button != button:
			remapping_button.button_pressed = false

		is_remapping = true
		set_process(true)
		remapping_button = button
		action_to_remap = action
		target_slot_index = slot_index
		_reset_gesture_state()
		_awaiting_initial_press = true
		_consume_release_event_id = -1
		_idle_cancel_timer = REMAP_IDLE_TIMEOUT
		_last_idle_countdown_sec = -1
		button.icon = null
		_update_remap_idle_prompt()
	else:
		print("UI: Remap canceled for: ", action)
		if remapping_button == button:
			is_remapping = false
			set_process(false)
			remapping_button = null
			_reset_gesture_state()
		_update_slot_button_text(button, action, slot_index)


## Resets gesture recognition variables.
func _reset_gesture_state() -> void:
	print("System: Resetting gesture state.")
	_pending_event = null
	_chord_events.clear()
	_is_candidate_pressed = false
	_hold_timer = 0.0
	_multi_tap_timer = 0.0
	_chord_timer = 0.0
	_idle_cancel_timer = 0.0
	_last_idle_countdown_sec = -1
	_press_count = 0
	_awaiting_initial_press = false
	_active_joypad_axes.clear()


## Checks if two events correspond to identical hardware keys.
func _is_same_input(ev1: InputEvent, ev2: InputEvent) -> bool:
	if ev1 is InputEventKey and ev2 is InputEventKey:
		var k1: InputEventKey = ev1
		var k2: InputEventKey = ev2
		if k1.physical_keycode != KEY_NONE and k2.physical_keycode != KEY_NONE:
			return k1.physical_keycode == k2.physical_keycode
		return k1.keycode == k2.keycode
	if ev1 is InputEventMouseButton and ev2 is InputEventMouseButton:
		var m1: InputEventMouseButton = ev1
		var m2: InputEventMouseButton = ev2
		return m1.button_index == m2.button_index
	if ev1 is InputEventJoypadButton and ev2 is InputEventJoypadButton:
		var jb1: InputEventJoypadButton = ev1
		var jb2: InputEventJoypadButton = ev2
		return jb1.button_index == jb2.button_index
	if ev1 is InputEventJoypadMotion and ev2 is InputEventJoypadMotion:
		var jm1: InputEventJoypadMotion = ev1
		var jm2: InputEventJoypadMotion = ev2
		return jm1.axis == jm2.axis and signf(jm1.axis_value) == signf(jm2.axis_value)
	return false


## Feeds cleaned input event into gesture detection pipeline.
func _process_gesture_event(clean_event: InputEvent, is_pressed: bool) -> void:
	if is_pressed:
		var exists: bool = false
		for ev: InputEvent in _chord_events:
			if _is_same_input(ev, clean_event):
				exists = true
				break
		if not exists:
			_chord_events.append(clean_event)

		if _chord_events.size() > 1:
			_chord_timer = CHORD_COMPLETION_WINDOW
			if is_instance_valid(remapping_button):
				remapping_button.text = tr("Chord detecting...")
			return

		if _pending_event == null or not _is_same_input(_pending_event, clean_event):
			_pending_event = clean_event
			_press_count = 1
			_is_candidate_pressed = true
			_hold_timer = 0.0
			_multi_tap_timer = 0.0
			if is_instance_valid(remapping_button):
				remapping_button.text = tr("Holding...")
		else:
			_press_count += 1
			_is_candidate_pressed = true
			_hold_timer = 0.0
			if _press_count >= MASH_THRESHOLD_COUNT:
				_multi_tap_timer = MULTI_TAP_TIME_WINDOW
				if is_instance_valid(remapping_button):
					remapping_button.text = tr("Mashing (%d)...") % _press_count
			elif _press_count == 2:
				if is_instance_valid(remapping_button):
					remapping_button.text = tr("Holding 2x...")
	else:
		if _chord_events.size() > 1:
			return
		if _is_candidate_pressed and _pending_event != null:
			_is_candidate_pressed = false
			if _hold_timer < HOLD_TIME_THRESHOLD:
				_multi_tap_timer = MULTI_TAP_TIME_WINDOW
				if is_instance_valid(remapping_button):
					remapping_button.text = tr("Waiting next tap...")


## Finalizes chord keys sequence binding.
func _finalize_chord_remap() -> void:
	var base_event: InputEvent = _chord_events[_chord_events.size() - 1]
	var key_ids: Array[int] = []
	for ev: InputEvent in _chord_events:
		key_ids.append(InputEventCodec.encode_event_id(ev))
	base_event.set_meta("gesture", "ordered_chord")
	base_event.set_meta("chord_keys", key_ids)
	_finalize_gesture_remap(base_event)


## Normalizes an event's gesture metadata, defaulting absent metadata to "single_tap".
func _get_effective_gesture(event: InputEvent) -> String:
	if event != null and event.has_meta("gesture"):
		var raw_gesture: Variant = event.get_meta("gesture")
		if raw_gesture is String:
			var gesture_str: String = raw_gesture
			if not gesture_str.is_empty():
				return gesture_str
	return "single_tap"


## Extracts ordered integer event IDs from an event's chord_keys metadata.
func _get_chord_keys(event: InputEvent) -> Array[int]:
	var keys: Array[int] = []
	if event == null or not event.has_meta("chord_keys"):
		return keys
	var raw_keys: Variant = event.get_meta("chord_keys")
	if raw_keys is Array:
		var raw_arr: Array = raw_keys
		for item: Variant in raw_arr:
			if item is int:
				keys.append(item)
	return keys


## Returns true when two bound events match in gesture type, event ID, and chord sequence.
func _are_bindings_conflicting(ev1: InputEvent, ev2: InputEvent) -> bool:
	if ev1 == null or ev2 == null:
		return false
	var g1: String = _get_effective_gesture(ev1)
	var g2: String = _get_effective_gesture(ev2)
	if g1 != g2:
		return false
	if g1 == "ordered_chord" or g1 == "chord":
		var c1: Array[int] = _get_chord_keys(ev1)
		var c2: Array[int] = _get_chord_keys(ev2)
		if not c1.is_empty() or not c2.is_empty():
			if g1 == "chord":
				var s1: Array[int] = c1.duplicate()
				var s2: Array[int] = c2.duplicate()
				s1.sort()
				s2.sort()
				return s1 == s2
			return c1 == c2
	var id1: int = InputEventCodec.encode_event_id(ev1)
	var id2: int = InputEventCodec.encode_event_id(ev2)
	return id1 != -1 and id1 == id2


## Scans [constant ACTION_CATEGORIES] for an existing binding conflicting with [param candidate].
func find_binding_conflict(
	target_action: String, _target_slot: int, candidate: InputEvent
) -> Dictionary:
	if candidate == null:
		return {}
	for category: String in ACTION_CATEGORIES.keys():
		var actions: Array = ACTION_CATEGORIES[category]
		for action: String in actions:
			if action == target_action or not InputMap.has_action(action):
				continue
			var events: Array[InputEvent] = InputMap.action_get_events(action)
			for slot_idx: int in range(events.size()):
				if _are_bindings_conflicting(events[slot_idx], candidate):
					return {
						"action": action,
						"slot": slot_idx,
						"event": events[slot_idx],
					}
	return {}


## Formats an action identifier into a localized display label for dialog messages.
func _format_action_display_name(action: String) -> String:
	return tr(action.replace("_", " ").capitalize())


## Formats a candidate [InputEvent] into a concise readable label for conflict prompts.
func _format_event_display_name(event: InputEvent) -> String:
	if event == null:
		return "???"
	if event.has_meta("chord_keys"):
		var keys: Array[int] = _get_chord_keys(event)
		if not keys.is_empty():
			var parts: PackedStringArray = PackedStringArray()
			for key_id: int in keys:
				var ev: InputEvent = InputEventCodec.decode_event_id(key_id)
				var part: String = (
					InputHelper.format_event_label(ev)
					if is_instance_valid(InputHelper)
					else _sanitize_key_name(ev.as_text())
				)
				parts.append(part)
			var sep: String = " → " if _get_effective_gesture(event) == "ordered_chord" else " + "
			return sep.join(parts)
	return (
		InputHelper.format_event_label(event)
		if is_instance_valid(InputHelper)
		else _sanitize_key_name(event.as_text())
	)


## Stores finalized event into slot after checking for gesture-aware conflicts.
func _finalize_gesture_remap(new_event: InputEvent) -> void:
	var action_name: String = action_to_remap
	var slot_idx: int = target_slot_index
	var should_consume_release: bool = _is_candidate_pressed
	var active_btn: Button = remapping_button
	is_remapping = false
	set_process(false)
	remapping_button = null
	_reset_gesture_state()
	_consume_release_event_id = (
		InputEventCodec.encode_event_id(new_event) if should_consume_release else -1
	)

	var conflict: Dictionary = find_binding_conflict(action_name, slot_idx, new_event)
	if not conflict.is_empty():
		if is_instance_valid(active_btn):
			active_btn.set_pressed_no_signal(false)
			_update_slot_button_text(active_btn, action_name, slot_idx)
		_open_conflict_dialog(
			action_name,
			slot_idx,
			new_event,
			str(conflict.get("action", "")),
			int(conflict.get("slot", 0)),
			active_btn
		)
		return

	_assign_event_to_action_slot(action_name, slot_idx, new_event)
	_save_action_mapping(action_name)
	_update_clear_buttons_for_action(action_name)
	if is_instance_valid(active_btn):
		active_btn.set_pressed_no_signal(false)
		_update_slot_button_text(active_btn, action_name, slot_idx)
		if active_btn.is_visible_in_tree():
			active_btn.grab_focus()
	if is_instance_valid(GestureInputManager):
		GestureInputManager.rebuild_binding_cache()


## Returns true when replacing [param source_action] would leave a required action unbound.
func _would_conflict_replace_unbind_required(source_action: String) -> bool:
	return _should_disable_clear_button(source_action)


## Returns true when swapping [param target_action] slot [param target_slot] with
## [param source_action] would leave a required action unbound.
func _would_conflict_swap_unbind_required(
	target_action: String, target_slot: int, source_action: String
) -> bool:
	return (
		_get_slot_event(target_action, target_slot) == null
		and _should_disable_clear_button(source_action)
	)


## Opens [member conflict_dialog] with Swap, Replace, and Cancel options for a detected conflict.
func _open_conflict_dialog(
	target_action: String,
	target_slot: int,
	new_event: InputEvent,
	source_action: String,
	source_slot: int,
	active_btn: Button
) -> void:
	_pending_conflict_target_action = target_action
	_pending_conflict_target_slot = target_slot
	_pending_conflict_event = new_event
	_pending_conflict_source_action = source_action
	_pending_conflict_source_slot = source_slot
	_pending_conflict_button = active_btn

	var dlg: ConfirmationDialog = _ensure_conflict_dialog()
	var ok_btn: Button = dlg.get_ok_button()
	var cancel_btn: Button = dlg.get_cancel_button()
	if is_instance_valid(ok_btn):
		ok_btn.disabled = false
	if is_instance_valid(_conflict_replace_button):
		_conflict_replace_button.disabled = false

	var replace_blocked: bool = _would_conflict_replace_unbind_required(source_action)
	var swap_blocked: bool = _would_conflict_swap_unbind_required(
		target_action, target_slot, source_action
	)
	if is_instance_valid(_conflict_replace_button) and replace_blocked:
		_conflict_replace_button.disabled = true
	if is_instance_valid(ok_btn) and swap_blocked:
		ok_btn.disabled = true

	_refresh_conflict_dialog_body(dlg)
	dlg.popup_centered()
	if swap_blocked:
		if is_instance_valid(cancel_btn) and cancel_btn.is_visible_in_tree():
			cancel_btn.grab_focus()
	elif is_instance_valid(ok_btn) and ok_btn.is_visible_in_tree():
		ok_btn.grab_focus()


## Updates [param dlg] body text with localized input and action names for the pending conflict.
func _refresh_conflict_dialog_body(dlg: ConfirmationDialog) -> void:
	if not is_instance_valid(dlg) or _pending_conflict_event == null:
		return
	var input_label: String = _format_event_display_name(_pending_conflict_event)
	var conflict_label: String = _format_action_display_name(_pending_conflict_source_action)
	var replace_blocked: bool = _would_conflict_replace_unbind_required(
		_pending_conflict_source_action
	)
	var swap_blocked: bool = _would_conflict_swap_unbind_required(
		_pending_conflict_target_action,
		_pending_conflict_target_slot,
		_pending_conflict_source_action
	)
	var body_key: String = "%s is already bound to %s. Swap bindings, replace it, or cancel?"
	if swap_blocked:
		body_key = (
			"%s is already bound to %s, which must keep at least one binding. "
			+ "Swap and Replace are unavailable for an empty slot."
		)
	elif replace_blocked:
		body_key = (
			"%s is already bound to %s, which must keep at least one binding. "
			+ "Replace is unavailable; swap bindings or cancel?"
		)
	SettingsControlHelpers.set_localized_modal_body(dlg, body_key, [input_label, conflict_label])


## Handles [signal ConfirmationDialog.confirmed] on [member conflict_dialog] (Swap).
func _on_conflict_dialog_confirmed() -> void:
	resolve_conflict_swap(true)


## Handles [signal ConfirmationDialog.canceled] on [member conflict_dialog] (Cancel).
func _on_conflict_dialog_canceled() -> void:
	resolve_conflict_cancel(true)


## Handles custom actions on [member conflict_dialog] (Replace).
func _on_conflict_dialog_custom_action(action: StringName) -> void:
	if action == &"replace":
		if is_instance_valid(conflict_dialog):
			conflict_dialog.hide()
		resolve_conflict_replace(true)


## Returns the bound [InputEvent] at [param slot_index] for [param action], or null if empty.
func _get_slot_event(action: String, slot_index: int) -> InputEvent:
	if not InputMap.has_action(action):
		return null
	var events: Array[InputEvent] = InputMap.action_get_events(action)
	if slot_index >= 0 and slot_index < events.size():
		return events[slot_index]
	return null


## Removes the bound [InputEvent] at [param slot_index] from [param action].
func _remove_event_from_action_slot(action: String, slot_index: int) -> void:
	if not InputMap.has_action(action):
		return
	var events: Array[InputEvent] = InputMap.action_get_events(action)
	if slot_index < 0 or slot_index >= events.size():
		return
	events.remove_at(slot_index)
	InputMap.action_erase_events(action)
	for ev: InputEvent in events:
		InputMap.action_add_event(action, ev)


## Resolves the pending input conflict by swapping both action slots.
func resolve_conflict_swap(restore_focus: bool = true) -> void:
	if _pending_conflict_target_action.is_empty() or _pending_conflict_event == null:
		_clear_pending_conflict(restore_focus)
		return
	var target_action: String = _pending_conflict_target_action
	var target_slot: int = _pending_conflict_target_slot
	var new_event: InputEvent = _pending_conflict_event
	var source_action: String = _pending_conflict_source_action
	var source_slot: int = _pending_conflict_source_slot

	var previous_target_event: InputEvent = _get_slot_event(target_action, target_slot)
	if previous_target_event == null and _should_disable_clear_button(source_action):
		resolve_conflict_cancel(restore_focus)
		return
	_assign_event_to_action_slot(target_action, target_slot, new_event)
	if previous_target_event != null:
		_assign_event_to_action_slot(source_action, source_slot, previous_target_event)
	else:
		_remove_event_from_action_slot(source_action, source_slot)

	_save_action_mapping(target_action)
	_save_action_mapping(source_action)
	_refresh_all_slot_buttons(target_action)
	_refresh_all_slot_buttons(source_action)
	if is_instance_valid(GestureInputManager):
		GestureInputManager.rebuild_binding_cache()
	_clear_pending_conflict(restore_focus)


## Resolves the pending input conflict by clearing the conflicting slot and assigning the new one.
func resolve_conflict_replace(restore_focus: bool = true) -> void:
	if _pending_conflict_target_action.is_empty() or _pending_conflict_event == null:
		_clear_pending_conflict(restore_focus)
		return
	var target_action: String = _pending_conflict_target_action
	var target_slot: int = _pending_conflict_target_slot
	var new_event: InputEvent = _pending_conflict_event
	var source_action: String = _pending_conflict_source_action
	var source_slot: int = _pending_conflict_source_slot
	if _should_disable_clear_button(source_action):
		resolve_conflict_cancel(restore_focus)
		return

	_remove_event_from_action_slot(source_action, source_slot)
	_assign_event_to_action_slot(target_action, target_slot, new_event)

	_save_action_mapping(target_action)
	_save_action_mapping(source_action)
	_refresh_all_slot_buttons(target_action)
	_refresh_all_slot_buttons(source_action)
	if is_instance_valid(GestureInputManager):
		GestureInputManager.rebuild_binding_cache()
	_clear_pending_conflict(restore_focus)


## Cancels the pending input conflict without modifying any bindings.
func resolve_conflict_cancel(restore_focus: bool = true) -> void:
	var target_action: String = _pending_conflict_target_action
	var target_slot: int = _pending_conflict_target_slot
	var active_btn: Button = _pending_conflict_button
	if is_instance_valid(active_btn) and not target_action.is_empty():
		_update_slot_button_text(active_btn, target_action, target_slot)
	_clear_pending_conflict(restore_focus)


## Clears pending conflict fields and optionally restores focus to the active remap button.
func _clear_pending_conflict(restore_focus: bool) -> void:
	var active_btn: Button = _pending_conflict_button
	_pending_conflict_target_action = ""
	_pending_conflict_target_slot = 0
	_pending_conflict_event = null
	_pending_conflict_source_action = ""
	_pending_conflict_source_slot = 0
	_pending_conflict_button = null
	if restore_focus and is_instance_valid(active_btn) and active_btn.is_visible_in_tree():
		active_btn.grab_focus()


## Assigns an event directly to an action slot.
func _assign_event_to_action_slot(action: String, slot_index: int, new_event: InputEvent) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var events: Array[InputEvent] = InputMap.action_get_events(action)
	if slot_index == 0:
		if events.is_empty():
			InputMap.action_add_event(action, new_event)
		else:
			events[0] = new_event
			InputMap.action_erase_events(action)
			for ev: InputEvent in events:
				InputMap.action_add_event(action, ev)
	elif slot_index == 1:
		if events.is_empty() or events.size() == 1:
			InputMap.action_add_event(action, new_event)
		else:
			events[1] = new_event
			InputMap.action_erase_events(action)
			for ev: InputEvent in events:
				InputMap.action_add_event(action, ev)


## Persists a single modified action mapping.
func _save_action_mapping(action: String) -> void:
	print("System: Saving action mapping for: ", action)
	if InputMap.has_action(action):
		var events: Array[InputEvent] = InputMap.action_get_events(action)
		if events.is_empty() and not _is_required_action(action):
			GlobalSettings.save_setting(
				SettingsSchema.SECTION_CONTROLS, action, SettingsSchema.KEYBIND_UNBOUND_SENTINEL
			)
			return
		GlobalSettings.save_setting(SettingsSchema.SECTION_CONTROLS, action, events)
