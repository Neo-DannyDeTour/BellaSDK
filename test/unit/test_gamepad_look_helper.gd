## Unit tests for [GamepadLookHelper] clamping, live Controls updates, and yaw-pitch look math.
class_name TestGamepadLookHelper
extends GutTest


## Lightweight mock target verifying setter delegation and property updates.
class MockLookTarget:
	extends RefCounted

	var invert_y: bool = false
	var gamepad_sensitivity_multiplier: float = SettingsSchema.DEFAULT_GAMEPAD_SENSITIVITY
	var gamepad_deadzone: float = SettingsSchema.DEFAULT_GAMEPAD_DEADZONE
	var sensitivity_setter_calls: int = 0
	var deadzone_setter_calls: int = 0

	func set_gamepad_sensitivity(multiplier: float) -> void:
		sensitivity_setter_calls += 1
		gamepad_sensitivity_multiplier = GamepadLookHelper.clamp_sensitivity(multiplier)

	func set_gamepad_deadzone(deadzone: float) -> void:
		deadzone_setter_calls += 1
		gamepad_deadzone = GamepadLookHelper.clamp_deadzone(deadzone)


## Minimal property-only mock target without custom setter methods.
class PropertyOnlyTarget:
	extends RefCounted

	var invert_y: bool = false
	var gamepad_sensitivity_multiplier: float = SettingsSchema.DEFAULT_GAMEPAD_SENSITIVITY
	var gamepad_deadzone: float = SettingsSchema.DEFAULT_GAMEPAD_DEADZONE


## Verifies sensitivity and deadzone clamping against canonical [SettingsSchema] bounds.
func test_clamp_sensitivity_and_deadzone() -> void:
	assert_almost_eq(
		GamepadLookHelper.clamp_sensitivity(0.01),
		SettingsSchema.MIN_GAMEPAD_SENSITIVITY,
		0.0001,
		"Sensitivity below minimum must clamp to MIN_GAMEPAD_SENSITIVITY."
	)
	assert_almost_eq(
		GamepadLookHelper.clamp_sensitivity(1.75),
		1.75,
		0.0001,
		"In-range sensitivity must remain unchanged."
	)
	assert_almost_eq(
		GamepadLookHelper.clamp_sensitivity(99.0),
		SettingsSchema.MAX_GAMEPAD_SENSITIVITY,
		0.0001,
		"Sensitivity above maximum must clamp to MAX_GAMEPAD_SENSITIVITY."
	)

	assert_almost_eq(
		GamepadLookHelper.clamp_deadzone(-0.5),
		SettingsSchema.MIN_GAMEPAD_DEADZONE,
		0.0001,
		"Deadzone below minimum must clamp to MIN_GAMEPAD_DEADZONE."
	)
	assert_almost_eq(
		GamepadLookHelper.clamp_deadzone(0.25),
		0.25,
		0.0001,
		"In-range deadzone must remain unchanged."
	)
	assert_almost_eq(
		GamepadLookHelper.clamp_deadzone(0.95),
		SettingsSchema.MAX_GAMEPAD_DEADZONE,
		0.0001,
		"Deadzone above maximum must clamp to MAX_GAMEPAD_DEADZONE."
	)


## Verifies live SECTION_CONTROLS dispatch updates valid fields and ignores mismatched events.
func test_apply_controls_setting_change_dispatch() -> void:
	var target: MockLookTarget = MockLookTarget.new()

	assert_true(
		GamepadLookHelper.apply_controls_setting_change(
			target, SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_INVERT_Y, true
		),
		"Bool invert_y update must be applied."
	)
	assert_true(target.invert_y)

	assert_true(
		GamepadLookHelper.apply_controls_setting_change(
			target, SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_GAMEPAD_SENSITIVITY, 5
		),
		"Int sensitivity update must be accepted and clamped."
	)
	assert_almost_eq(
		target.gamepad_sensitivity_multiplier, SettingsSchema.MAX_GAMEPAD_SENSITIVITY, 0.0001
	)
	assert_eq(target.sensitivity_setter_calls, 1)

	assert_true(
		GamepadLookHelper.apply_controls_setting_change(
			target, SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_GAMEPAD_DEADZONE, 0.01
		),
		"Float deadzone update must be accepted and clamped."
	)
	assert_almost_eq(target.gamepad_deadzone, SettingsSchema.MIN_GAMEPAD_DEADZONE, 0.0001)
	assert_eq(target.deadzone_setter_calls, 1)

	assert_false(
		GamepadLookHelper.apply_controls_setting_change(
			target, SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_INVERT_Y, false
		),
		"Non-Controls section updates must be ignored."
	)
	assert_true(target.invert_y)

	assert_false(
		GamepadLookHelper.apply_controls_setting_change(
			target, SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_INVERT_Y, "invalid"
		),
		"Mismatched value type must be ignored."
	)
	assert_false(
		GamepadLookHelper.apply_controls_setting_change(
			target, SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_GAMEPAD_SENSITIVITY, "bad"
		),
		"Non-numeric sensitivity value must be ignored."
	)
	assert_false(
		GamepadLookHelper.apply_controls_setting_change(
			null, SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_INVERT_Y, false
		),
		"Null target must safely return false."
	)

	var plain: PropertyOnlyTarget = PropertyOnlyTarget.new()
	assert_true(
		GamepadLookHelper.apply_controls_setting_change(
			plain, SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_GAMEPAD_SENSITIVITY, 9.0
		),
		"Property-only target must receive clamped sensitivity."
	)
	assert_almost_eq(
		plain.gamepad_sensitivity_multiplier, SettingsSchema.MAX_GAMEPAD_SENSITIVITY, 0.0001
	)


## Verifies load_controls_settings and safe connect/disconnect on GlobalSettings.
func test_load_and_listener_lifecycle() -> void:
	var saved_inv: bool = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_CONTROLS,
		SettingsSchema.KEY_INVERT_Y,
		SettingsSchema.DEFAULT_INVERT_Y
	)
	var saved_sens: float = GlobalSettings.get_setting_float(
		SettingsSchema.SECTION_CONTROLS,
		SettingsSchema.KEY_GAMEPAD_SENSITIVITY,
		SettingsSchema.DEFAULT_GAMEPAD_SENSITIVITY
	)
	var saved_dz: float = GlobalSettings.get_setting_float(
		SettingsSchema.SECTION_CONTROLS,
		SettingsSchema.KEY_GAMEPAD_DEADZONE,
		SettingsSchema.DEFAULT_GAMEPAD_DEADZONE
	)

	GlobalSettings.save_setting(SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_INVERT_Y, true)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_GAMEPAD_SENSITIVITY, 2.25
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_GAMEPAD_DEADZONE, 0.90
	)

	var target: MockLookTarget = MockLookTarget.new()
	GamepadLookHelper.load_controls_settings(target)
	assert_true(target.invert_y)
	assert_almost_eq(target.gamepad_sensitivity_multiplier, 2.25, 0.0001)
	assert_almost_eq(target.gamepad_deadzone, SettingsSchema.MAX_GAMEPAD_DEADZONE, 0.0001)

	var received: Array[String] = []
	var listener: Callable = func(section: String, key: String, _value: Variant) -> void:
		received.append(section + ":" + key)

	assert_true(GamepadLookHelper.connect_settings_listener(listener))
	assert_false(
		GamepadLookHelper.connect_settings_listener(listener),
		"Connecting the same listener twice must be a no-op."
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_GAMEPAD_SENSITIVITY, 1.5
	)
	assert_true(received.has("Controls:gamepad_sensitivity"))

	assert_true(GamepadLookHelper.disconnect_settings_listener(listener))
	assert_false(
		GamepadLookHelper.disconnect_settings_listener(listener),
		"Disconnecting an already disconnected listener must return false."
	)
	received.clear()
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_GAMEPAD_SENSITIVITY, 1.25
	)
	assert_eq(received.size(), 0, "Disconnected listener must not receive further updates.")

	GlobalSettings.save_setting(
		SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_INVERT_Y, saved_inv
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_GAMEPAD_SENSITIVITY, saved_sens
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_GAMEPAD_DEADZONE, saved_dz
	)


## Verifies curved stick look delta calculation across deadzone, delta, and sensitivity scaling.
func test_compute_stick_look_delta() -> void:
	assert_eq(
		GamepadLookHelper.compute_stick_look_delta(Vector2(1.0, 0.0), 0.0, 0.15, 2.5, 1.0),
		Vector2.ZERO,
		"Zero delta must return zero look delta."
	)
	assert_eq(
		GamepadLookHelper.compute_stick_look_delta(Vector2(0.1, 0.05), 0.1, 0.15, 2.5, 1.0),
		Vector2.ZERO,
		"Input within deadzone must return zero look delta."
	)
	var full_delta: Vector2 = GamepadLookHelper.compute_stick_look_delta(
		Vector2(1.0, 0.0), 0.1, 0.15, 2.5, 1.5, 0.5
	)
	assert_almost_eq(full_delta.x, 2.5 * 1.5 * 0.5 * 0.1, 0.0001)
	assert_almost_eq(full_delta.y, 0.0, 0.0001)


## Verifies yaw-pitch rotation math for both direct rotation.x and basis-reset modes with clamps.
func test_apply_yaw_pitch_radians() -> void:
	var body: Node3D = Node3D.new()
	var head: Node3D = Node3D.new()
	body.add_child(head)
	add_child_autoqfree(body)

	var pitch: float = GamepadLookHelper.apply_yaw_pitch_radians(
		body, head, 0.0, 0.3, 0.4, false, -1.45, 1.45
	)
	assert_almost_eq(body.rotation.y, -0.3, 0.0001, "Positive yaw input must rotate -Y.")
	assert_almost_eq(pitch, -0.4, 0.0001, "Non-inverted positive pitch input must pitch down.")
	assert_almost_eq(head.rotation.x, -0.4, 0.0001)

	pitch = GamepadLookHelper.apply_yaw_pitch_radians(
		body, head, pitch, 0.0, 5.0, true, -1.45, 1.45
	)
	assert_almost_eq(pitch, 1.45, 0.0001, "Inverted pitch must clamp at max_pitch.")
	assert_almost_eq(head.rotation.x, 1.45, 0.0001)

	var drone_body: Node3D = Node3D.new()
	var drone_cam: Node3D = Node3D.new()
	drone_cam.rotation = Vector3(0.2, 0.5, 0.4)
	drone_body.add_child(drone_cam)
	add_child_autoqfree(drone_body)

	var drone_pitch: float = GamepadLookHelper.apply_yaw_pitch_radians(
		drone_body, drone_cam, 0.0, 0.25, 3.0, false, -1.5, 1.5, true
	)
	assert_almost_eq(drone_body.rotation.y, -0.25, 0.0001)
	assert_almost_eq(drone_pitch, -1.5, 0.0001, "Drone pitch must clamp at -1.5 rad.")
	assert_almost_eq(drone_cam.rotation.x, -1.5, 0.0001)
	assert_almost_eq(
		drone_cam.rotation.y, 0.0, 0.0001, "Basis reset mode must clear prior Y rotation."
	)
	assert_almost_eq(
		drone_cam.rotation.z, 0.0, 0.0001, "Basis reset mode must clear prior Z rotation."
	)
