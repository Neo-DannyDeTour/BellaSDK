## Controls mouse look, key toggles, vibration, and aim assistance.
class_name AccessibilityControlsSection
extends GridContainer

# --------------------------------------
# CONSTANTS
# --------------------------------------
## Default constant value for mouse look sensitivity.
const DEFAULT_MOUSE_SENSITIVITY: float = 1.0

## Default constant value for gamepad look sensitivity multiplier.
const DEFAULT_GAMEPAD_SENSITIVITY: float = SettingsSchema.DEFAULT_GAMEPAD_SENSITIVITY

## Default constant value for gamepad right-stick deadzone.
const DEFAULT_GAMEPAD_DEADZONE: float = SettingsSchema.DEFAULT_GAMEPAD_DEADZONE

## Default constant value for motion sickness reduction.
const DEFAULT_REDUCE_MOTION: bool = false

## Default constant value for gamepad vibration strength.
const DEFAULT_VIBRATION: float = 1.0

## Default constant value for aim assistance strength.
const DEFAULT_AIM_ASSIST_AMOUNT: float = 0.5

## Default constant value for aim assistance mode (0=Off, 1=Mid, 2=Full).
const DEFAULT_AIM_ASSIST_MODE: int = 1

## Default constant value for vertical camera look inversion.
const DEFAULT_INVERT_Y: bool = false

## Default constant value for crouch toggle behavior.
const DEFAULT_TOGGLE_CROUCH: bool = false

## Default constant value for sprint toggle behavior.
const DEFAULT_TOGGLE_SPRINT: bool = false

## Default constant value for canceling crouch on jump.
const DEFAULT_CANCEL_CROUCH_ON_JUMP: bool = true

## Default constant value for infinite swim accessibility toggle.
const DEFAULT_INFINITE_SWIM: bool = false

## Default constant value for infinite ammo accessibility toggle.
const DEFAULT_INFINITE_AMMO: bool = false

# --------------------------------------
# NODE REFERENCES
# --------------------------------------
## Slider for adjusting mouse look sensitivity.
@onready var mouse_sens_slider: HSlider = get_node_or_null("%MouseSensitivitySlider")

## Text input for manual mouse sensitivity entry.
@onready var mouse_sens_input: LineEdit = get_node_or_null("%MouseSensitivityLine")

## Slider for adjusting controller look sensitivity.
@onready var controller_sens_slider: HSlider = get_node_or_null("%ControllerSensitivitySlider")

## Text input for manual controller sensitivity entry.
@onready var controller_sens_input: LineEdit = get_node_or_null("%ControllerSensitivityLine")

## Slider for adjusting right-stick radial deadzone.
@onready var stick_deadzone_slider: HSlider = get_node_or_null("%StickDeadzoneSlider")

## Text input for manual right-stick deadzone entry.
@onready var stick_deadzone_input: LineEdit = get_node_or_null("%StickDeadzoneLine")

## Toggle switch for vertical camera axis inversion.
@onready var invert_y_toggle: CheckButton = get_node_or_null("%InvertYToggle")

## Toggle switch for crouch key toggle behavior.
@onready var toggle_crouch_button: CheckButton = get_node_or_null("%ToggleCrouchButton")

## Toggle switch for sprint key toggle behavior.
@onready var toggle_sprint_button: CheckButton = get_node_or_null("%ToggleSprintButton")

## Toggle switch for canceling crouch when jumping.
@onready var cancel_crouch_jump_button: CheckButton = get_node_or_null("%CancelCrouchOnJumpButton")

## Buttons for selecting aim assist mode.
@onready var aim_assist_off_button: Button = get_node_or_null("%AimAssistOffButton")
@onready var aim_assist_mid_button: Button = get_node_or_null("%AimAssistMidButton")
@onready var aim_assist_full_button: Button = get_node_or_null("%AimAssistFullButton")

## Slider for adjusting aim assistance strength.
@onready var aim_assist_slider: HSlider = get_node_or_null("%AimAssistSlider")

## Text input for manual aim assistance strength entry.
@onready var aim_assist_input: LineEdit = get_node_or_null("%AimAssistLine")

## Slider for adjusting vibration strength.
@onready var vibration_slider: HSlider = get_node_or_null("%VibrationSlider")

## Text input for manual vibration strength entry.
@onready var vibration_input: LineEdit = get_node_or_null("%VibrationLine")

## Toggle switch for screen motion and shake reduction.
@onready var reduce_motion_toggle: CheckButton = get_node_or_null("%ReduceMotionToggle")

## Toggle switch for unlimited underwater oxygen.
@onready var infinite_swim_toggle: CheckButton = _resolve_swim_toggle()

## Toggle switch for infinite reserve ammunition.
@onready var infinite_ammo_toggle: CheckButton = _resolve_ammo_toggle()


## Lifecycle initialization method connecting controls inputs and loading preferences.
func _ready() -> void:
	print("UI: Initializing Controls Section.")
	_connect_signals()
	load_settings()


## Cleans up external event subscriptions on exit tree.
func _exit_tree() -> void:
	if Events.infinite_ammo_toggled.is_connected(_on_external_infinite_ammo_toggled):
		Events.infinite_ammo_toggled.disconnect(_on_external_infinite_ammo_toggled)
	if is_instance_valid(GlobalSettings):
		if GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.disconnect(_on_setting_changed)


## Resolves the infinite swim CheckButton with fallback searching.
func _resolve_swim_toggle() -> CheckButton:
	var unique_node: Node = get_node_or_null("%InfiniteSwimToggle")
	var btn: CheckButton = null
	if unique_node is CheckButton:
		btn = unique_node

	if not is_instance_valid(btn):
		var found_child: Node = find_child("InfiniteSwimToggle", true, false)
		if found_child is CheckButton:
			btn = found_child

	if not is_instance_valid(btn):
		push_error("AccessibilityControlsSection: Could not find InfiniteSwimToggle node!")
	return btn


## Resolves the infinite ammo CheckButton with fallback searching.
func _resolve_ammo_toggle() -> CheckButton:
	var unique_node: Node = get_node_or_null("%InfiniteAmmoToggle")
	var btn: CheckButton = null
	if unique_node is CheckButton:
		btn = unique_node

	if not is_instance_valid(btn):
		var found_child: Node = find_child("InfiniteAmmoToggle", true, false)
		if found_child is CheckButton:
			btn = found_child

	if not is_instance_valid(btn):
		push_error("AccessibilityControlsSection: Could not find InfiniteAmmoToggle node!")
	return btn


## Connects interactive controls inputs and slider listeners.
func _connect_signals() -> void:
	print("UI: Binding controls section input signals.")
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
		SettingsSliderBinder.CommitMode.THROTTLED_GLOBAL,
		get_tree(),
		shared_sliders,
		shared_inputs,
		invert_y_toggle,
		aim_buttons,
		true
	)

	if is_instance_valid(toggle_crouch_button):
		toggle_crouch_button.toggled.connect(_on_toggle_crouch_toggled)
	if is_instance_valid(toggle_sprint_button):
		toggle_sprint_button.toggled.connect(_on_toggle_sprint_toggled)
	if is_instance_valid(cancel_crouch_jump_button):
		cancel_crouch_jump_button.toggled.connect(_on_cancel_crouch_jump_toggled)
	if is_instance_valid(reduce_motion_toggle):
		reduce_motion_toggle.toggled.connect(_on_reduce_motion_toggled)
	if is_instance_valid(infinite_swim_toggle):
		if not infinite_swim_toggle.toggled.is_connected(_on_infinite_swim_toggled):
			infinite_swim_toggle.toggled.connect(_on_infinite_swim_toggled)
	if is_instance_valid(infinite_ammo_toggle):
		if not infinite_ammo_toggle.toggled.is_connected(_on_infinite_ammo_toggled):
			infinite_ammo_toggle.toggled.connect(_on_infinite_ammo_toggled)

	if not Events.infinite_ammo_toggled.is_connected(_on_external_infinite_ammo_toggled):
		Events.infinite_ammo_toggled.connect(_on_external_infinite_ammo_toggled)
	if is_instance_valid(GlobalSettings):
		if not GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.connect(_on_setting_changed)


## Loads stored control preferences from [GlobalSettings] silently.
func load_settings() -> void:
	print("UI: Loading Controls settings.")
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
		get_tree(),
		shared_sliders,
		shared_inputs,
		invert_y_toggle,
		aim_buttons,
		DEFAULT_MOUSE_SENSITIVITY,
		DEFAULT_AIM_ASSIST_AMOUNT,
		DEFAULT_VIBRATION,
		DEFAULT_INVERT_Y,
		DEFAULT_AIM_ASSIST_MODE,
		DEFAULT_GAMEPAD_SENSITIVITY,
		DEFAULT_GAMEPAD_DEADZONE
	)

	if is_instance_valid(toggle_crouch_button):
		var crouch: bool = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_TOGGLE_CROUCH,
			SettingsSchema.DEFAULT_TOGGLE_CROUCH
		)
		toggle_crouch_button.set_pressed_no_signal(crouch)

	if is_instance_valid(toggle_sprint_button):
		var sprint: bool = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_TOGGLE_SPRINT,
			SettingsSchema.DEFAULT_TOGGLE_SPRINT
		)
		toggle_sprint_button.set_pressed_no_signal(sprint)

	if is_instance_valid(cancel_crouch_jump_button):
		var cancel_jump: bool = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_CANCEL_CROUCH_ON_JUMP,
			SettingsSchema.DEFAULT_CANCEL_CROUCH_ON_JUMP
		)
		cancel_crouch_jump_button.set_pressed_no_signal(cancel_jump)

	if is_instance_valid(reduce_motion_toggle):
		var reduce: bool = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_REDUCE_MOTION,
			SettingsSchema.DEFAULT_REDUCE_MOTION
		)
		reduce_motion_toggle.set_pressed_no_signal(reduce)

	if is_instance_valid(infinite_swim_toggle):
		var inf_swim: bool = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_INFINITE_SWIM,
			SettingsSchema.DEFAULT_INFINITE_SWIM
		)
		infinite_swim_toggle.set_pressed_no_signal(inf_swim)

	if is_instance_valid(infinite_ammo_toggle):
		var inf_ammo: bool = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_INFINITE_AMMO,
			SettingsSchema.DEFAULT_INFINITE_AMMO
		)
		infinite_ammo_toggle.set_pressed_no_signal(inf_ammo)


## Handles toggle crouch button mode setting.
func _on_toggle_crouch_toggled(toggled_on: bool) -> void:
	var current: bool = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_TOGGLE_CROUCH,
		SettingsSchema.DEFAULT_TOGGLE_CROUCH
	)
	if current == toggled_on:
		return

	print("Player toggled Toggle Crouch to: ", toggled_on)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_TOGGLE_CROUCH, toggled_on
	)


## Handles toggle sprint button mode setting.
func _on_toggle_sprint_toggled(toggled_on: bool) -> void:
	var current: bool = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_TOGGLE_SPRINT,
		SettingsSchema.DEFAULT_TOGGLE_SPRINT
	)
	if current == toggled_on:
		return

	print("Player toggled Toggle Sprint to: ", toggled_on)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_TOGGLE_SPRINT, toggled_on
	)


## Handles cancel crouch on jump setting.
func _on_cancel_crouch_jump_toggled(toggled_on: bool) -> void:
	var current: bool = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_CANCEL_CROUCH_ON_JUMP,
		SettingsSchema.DEFAULT_CANCEL_CROUCH_ON_JUMP
	)
	if current == toggled_on:
		return

	print("Player toggled Cancel Crouch On Jump to: ", toggled_on)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_CANCEL_CROUCH_ON_JUMP, toggled_on
	)


## Synchronizes mirrored controls toggles when changed from another panel or console.
func _on_setting_changed(section: String, key: String, value: Variant) -> void:
	if section != SettingsSchema.SECTION_ACCESSIBILITY or not (value is bool):
		return
	var bool_val: bool = value as bool
	match key:
		SettingsSchema.KEY_TOGGLE_CROUCH:
			if (
				is_instance_valid(toggle_crouch_button)
				and toggle_crouch_button.button_pressed != bool_val
			):
				toggle_crouch_button.set_pressed_no_signal(bool_val)
		SettingsSchema.KEY_TOGGLE_SPRINT:
			if (
				is_instance_valid(toggle_sprint_button)
				and toggle_sprint_button.button_pressed != bool_val
			):
				toggle_sprint_button.set_pressed_no_signal(bool_val)
		SettingsSchema.KEY_CANCEL_CROUCH_ON_JUMP:
			if (
				is_instance_valid(cancel_crouch_jump_button)
				and cancel_crouch_jump_button.button_pressed != bool_val
			):
				cancel_crouch_jump_button.set_pressed_no_signal(bool_val)
		SettingsSchema.KEY_REDUCE_MOTION:
			if (
				is_instance_valid(reduce_motion_toggle)
				and reduce_motion_toggle.button_pressed != bool_val
			):
				reduce_motion_toggle.set_pressed_no_signal(bool_val)


## Handles motion reduction toggle updates.
func _on_reduce_motion_toggled(toggled_on: bool) -> void:
	var current: bool = GlobalSettings.get_setting_bool(
		"Accessibility", "reduce_motion", DEFAULT_REDUCE_MOTION
	)
	if current == toggled_on:
		return

	print("Player toggled Reduce Motion to: ", toggled_on)
	GlobalSettings.save_setting("Accessibility", "reduce_motion", toggled_on)
	if is_instance_valid(Events):
		Events.reduce_motion_toggled.emit(toggled_on)
	var controller: CameraController = SettingsControlHelpers.get_camera_controller(get_tree())
	if is_instance_valid(controller):
		controller.reduce_motion = toggled_on


## Handles infinite swim toggle updates and broadcasts state changes.
func _on_infinite_swim_toggled(toggled_on: bool) -> void:
	var current: bool = GlobalSettings.get_setting_bool(
		"Accessibility", "infinite_swim", DEFAULT_INFINITE_SWIM
	)
	if current == toggled_on:
		return

	print("Player toggled Infinite Swim to: ", toggled_on)
	GlobalSettings.save_setting("Accessibility", "infinite_swim", toggled_on, true)
	if is_instance_valid(Events):
		Events.infinite_swim_toggled.emit(toggled_on)


## Handles infinite ammo toggle updates and broadcasts state changes.
func _on_infinite_ammo_toggled(toggled_on: bool) -> void:
	var current: bool = GlobalSettings.get_setting_bool(
		"Accessibility", "infinite_ammo", DEFAULT_INFINITE_AMMO
	)
	if current == toggled_on:
		return

	print("Player toggled Infinite Ammo to: ", toggled_on)
	GlobalSettings.save_setting("Accessibility", "infinite_ammo", toggled_on, true)
	if is_instance_valid(Events):
		Events.infinite_ammo_toggled.emit(toggled_on)


## Updates toggle state when changed externally via console.
func _on_external_infinite_ammo_toggled(enabled: bool) -> void:
	if is_instance_valid(infinite_ammo_toggle) and infinite_ammo_toggle.button_pressed != enabled:
		infinite_ammo_toggle.set_pressed_no_signal(enabled)
