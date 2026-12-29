## Stateless helper sharing gamepad Controls settings sync, right-stick polling, and look math.
class_name GamepadLookHelper
extends RefCounted


## Clamps [param multiplier] to canonical [SettingsSchema] gamepad sensitivity bounds.
static func clamp_sensitivity(multiplier: float) -> float:
	return clampf(
		multiplier, SettingsSchema.MIN_GAMEPAD_SENSITIVITY, SettingsSchema.MAX_GAMEPAD_SENSITIVITY
	)


## Clamps [param deadzone] to canonical [SettingsSchema] gamepad radial deadzone bounds.
static func clamp_deadzone(deadzone: float) -> float:
	return clampf(
		deadzone, SettingsSchema.MIN_GAMEPAD_DEADZONE, SettingsSchema.MAX_GAMEPAD_DEADZONE
	)


## Loads invert-Y, gamepad sensitivity, and deadzone from [GlobalSettings] onto [param target].
static func load_controls_settings(target: Object) -> void:
	if not is_instance_valid(target) or not is_instance_valid(GlobalSettings):
		return
	target.set(
		&"invert_y",
		GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_CONTROLS,
			SettingsSchema.KEY_INVERT_Y,
			SettingsSchema.DEFAULT_INVERT_Y
		)
	)
	var sensitivity: float = GlobalSettings.get_setting_float(
		SettingsSchema.SECTION_CONTROLS,
		SettingsSchema.KEY_GAMEPAD_SENSITIVITY,
		SettingsSchema.DEFAULT_GAMEPAD_SENSITIVITY
	)
	_apply_sensitivity_to_target(target, sensitivity)
	var deadzone: float = GlobalSettings.get_setting_float(
		SettingsSchema.SECTION_CONTROLS,
		SettingsSchema.KEY_GAMEPAD_DEADZONE,
		SettingsSchema.DEFAULT_GAMEPAD_DEADZONE
	)
	_apply_deadzone_to_target(target, deadzone)


## Applies a live [constant SettingsSchema.SECTION_CONTROLS] setting update onto [param target].
## Returns true when a matching gamepad/look setting was applied.
static func apply_controls_setting_change(
	target: Object, section: String, key: String, value: Variant
) -> bool:
	if not is_instance_valid(target) or section != SettingsSchema.SECTION_CONTROLS:
		return false
	if key == SettingsSchema.KEY_INVERT_Y and value is bool:
		target.set(&"invert_y", value as bool)
		return true
	if key == SettingsSchema.KEY_GAMEPAD_SENSITIVITY and (value is float or value is int):
		_apply_sensitivity_to_target(target, float(value))
		return true
	if key == SettingsSchema.KEY_GAMEPAD_DEADZONE and (value is float or value is int):
		_apply_deadzone_to_target(target, float(value))
		return true
	return false


## Safely connects [param callback] to [signal GlobalSettings.setting_changed].
static func connect_settings_listener(callback: Callable) -> bool:
	if not callback.is_valid() or not is_instance_valid(GlobalSettings):
		return false
	if not GlobalSettings.setting_changed.is_connected(callback):
		GlobalSettings.setting_changed.connect(callback)
		return true
	return false


## Safely disconnects [param callback] from [signal GlobalSettings.setting_changed].
static func disconnect_settings_listener(callback: Callable) -> bool:
	if not callback.is_valid() or not is_instance_valid(GlobalSettings):
		return false
	if GlobalSettings.setting_changed.is_connected(callback):
		GlobalSettings.setting_changed.disconnect(callback)
		return true
	return false


## Polls the active joypad's right-stick axes via [InputHelper] and [CameraController].
static func poll_active_right_stick() -> Vector2:
	var joypad_id: int = InputHelper.get_active_joypad_id() if is_instance_valid(InputHelper) else 0
	return CameraController.poll_right_stick(joypad_id)


## Computes curved stick look deltas scaled by sensitivity, multiplier, optional scale, and delta.
static func compute_stick_look_delta(
	raw_stick: Vector2,
	delta: float,
	deadzone: float,
	base_sensitivity: float,
	sensitivity_multiplier: float,
	sensitivity_scale: float = 1.0
) -> Vector2:
	if delta <= 0.0:
		return Vector2.ZERO
	var curved: Vector2 = CameraController.evaluate_stick_vector(raw_stick, deadzone)
	if curved.is_zero_approx():
		return Vector2.ZERO
	var step: float = base_sensitivity * sensitivity_multiplier * sensitivity_scale * delta
	return curved * step


## Applies yaw to [param yaw_target] and clamped pitch in radians to [param pitch_target].
## Returns the updated clamped pitch angle in radians.
static func apply_yaw_pitch_radians(
	yaw_target: Node3D,
	pitch_target: Node3D,
	current_pitch: float,
	yaw_rad: float,
	pitch_rad: float,
	invert_y: bool,
	min_pitch: float,
	max_pitch: float,
	reset_pitch_basis: bool = false
) -> float:
	var y_multiplier: float = -1.0 if invert_y else 1.0
	if is_instance_valid(yaw_target):
		yaw_target.rotate_y(-yaw_rad)
	var next_pitch: float = clampf(current_pitch - (pitch_rad * y_multiplier), min_pitch, max_pitch)
	if is_instance_valid(pitch_target):
		if reset_pitch_basis:
			pitch_target.transform.basis = Basis()
			pitch_target.rotate_x(next_pitch)
		else:
			pitch_target.rotation.x = next_pitch
	return next_pitch


## Invokes [method set_gamepad_sensitivity] on [param target] or sets the clamped property directly.
static func _apply_sensitivity_to_target(target: Object, multiplier: float) -> void:
	if target.has_method(&"set_gamepad_sensitivity"):
		target.call(&"set_gamepad_sensitivity", multiplier)
	else:
		target.set(&"gamepad_sensitivity_multiplier", clamp_sensitivity(multiplier))


## Invokes [method set_gamepad_deadzone] on [param target] or sets the clamped property directly.
static func _apply_deadzone_to_target(target: Object, deadzone: float) -> void:
	if target.has_method(&"set_gamepad_deadzone"):
		target.call(&"set_gamepad_deadzone", deadzone)
	else:
		target.set(&"gamepad_deadzone", clamp_deadzone(deadzone))
