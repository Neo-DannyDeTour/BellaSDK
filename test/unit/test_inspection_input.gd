## Unit tests for InspectionInput static zoom step and virtual lens helpers.
class_name TestInspectionInput
extends GutTest


## Releases any directional UI actions pressed during virtual lens tests.
func after_each() -> void:
	for action_name: StringName in [&"ui_left", &"ui_right", &"ui_up", &"ui_down"]:
		if Input.is_action_pressed(action_name):
			Input.action_release(action_name)


## Verifies canonical joypad device index and stick deadzone constants.
func test_virtual_lens_constants() -> void:
	assert_eq(InspectionInput.VIRTUAL_LENS_JOYPAD_DEVICE, 0)
	assert_almost_eq(InspectionInput.VIRTUAL_LENS_STICK_DEADZONE, 0.2, 0.0001)


## Verifies echo events are ignored even for valid zoom keycodes.
func test_zoom_step_ignores_echo_events() -> void:
	var echo_in: InputEventKey = InputEventKey.new()
	echo_in.physical_keycode = KEY_EQUAL
	echo_in.keycode = KEY_EQUAL
	echo_in.pressed = true
	echo_in.echo = true
	assert_almost_eq(
		InspectionInput.get_zoom_step_direction(echo_in),
		0.0,
		0.0001,
		"Echo zoom-in key event must return 0.0."
	)

	var echo_out: InputEventKey = InputEventKey.new()
	echo_out.physical_keycode = KEY_MINUS
	echo_out.keycode = KEY_MINUS
	echo_out.pressed = true
	echo_out.echo = true
	assert_almost_eq(
		InspectionInput.get_zoom_step_direction(echo_out),
		0.0,
		0.0001,
		"Echo zoom-out key event must return 0.0."
	)


## Verifies ui_page_up and ui_page_down action events return +1.0 and -1.0 when pressed.
func test_zoom_step_page_actions() -> void:
	var page_up: InputEventAction = InputEventAction.new()
	page_up.action = &"ui_page_up"
	page_up.pressed = true
	assert_almost_eq(
		InspectionInput.get_zoom_step_direction(page_up),
		1.0,
		0.0001,
		"Pressed ui_page_up action must zoom in (+1.0)."
	)

	var page_down: InputEventAction = InputEventAction.new()
	page_down.action = &"ui_page_down"
	page_down.pressed = true
	assert_almost_eq(
		InspectionInput.get_zoom_step_direction(page_down),
		-1.0,
		0.0001,
		"Pressed ui_page_down action must zoom out (-1.0)."
	)

	var page_up_released: InputEventAction = InputEventAction.new()
	page_up_released.action = &"ui_page_up"
	page_up_released.pressed = false
	assert_almost_eq(
		InspectionInput.get_zoom_step_direction(page_up_released),
		0.0,
		0.0001,
		"Released ui_page_up action must return 0.0."
	)


## Verifies all zoom-in and zoom-out physical keycodes and logical keycode fallback.
func test_zoom_step_physical_and_logical_keycodes() -> void:
	var zoom_in_keys: Array[Key] = [KEY_EQUAL, KEY_PLUS, KEY_KP_ADD, KEY_BRACKETRIGHT]
	for key_code: Key in zoom_in_keys:
		var ev: InputEventKey = InputEventKey.new()
		ev.physical_keycode = key_code
		ev.pressed = true
		assert_almost_eq(
			InspectionInput.get_zoom_step_direction(ev),
			1.0,
			0.0001,
			"Physical zoom-in key %d must return +1.0." % int(key_code)
		)

	var zoom_out_keys: Array[Key] = [KEY_MINUS, KEY_KP_SUBTRACT, KEY_BRACKETLEFT]
	for key_code: Key in zoom_out_keys:
		var ev: InputEventKey = InputEventKey.new()
		ev.physical_keycode = key_code
		ev.pressed = true
		assert_almost_eq(
			InspectionInput.get_zoom_step_direction(ev),
			-1.0,
			0.0001,
			"Physical zoom-out key %d must return -1.0." % int(key_code)
		)

	# Physical keycode takes precedence over logical keycode when non-zero.
	var phys_priority: InputEventKey = InputEventKey.new()
	phys_priority.physical_keycode = KEY_EQUAL
	phys_priority.keycode = KEY_MINUS
	phys_priority.pressed = true
	assert_almost_eq(
		InspectionInput.get_zoom_step_direction(phys_priority),
		1.0,
		0.0001,
		"physical_keycode must take precedence over logical keycode."
	)

	# Logical keycode is used when physical_keycode is KEY_NONE.
	var logical_in: InputEventKey = InputEventKey.new()
	logical_in.physical_keycode = KEY_NONE
	logical_in.keycode = KEY_PLUS
	logical_in.pressed = true
	assert_almost_eq(
		InspectionInput.get_zoom_step_direction(logical_in),
		1.0,
		0.0001,
		"Logical keycode must be used when physical_keycode is KEY_NONE."
	)

	var logical_out: InputEventKey = InputEventKey.new()
	logical_out.physical_keycode = KEY_NONE
	logical_out.keycode = KEY_BRACKETLEFT
	logical_out.pressed = true
	assert_almost_eq(
		InspectionInput.get_zoom_step_direction(logical_out),
		-1.0,
		0.0001,
		"Logical zoom-out keycode must return -1.0 when physical_keycode is KEY_NONE."
	)

	# Released keys must return 0.0.
	var released_key: InputEventKey = InputEventKey.new()
	released_key.physical_keycode = KEY_EQUAL
	released_key.pressed = false
	assert_almost_eq(
		InspectionInput.get_zoom_step_direction(released_key),
		0.0,
		0.0001,
		"Released key event must return 0.0."
	)


## Verifies gamepad shoulder buttons return +1.0 / -1.0 when pressed and 0.0 otherwise.
func test_zoom_step_gamepad_shoulder_buttons() -> void:
	var rb_pressed: InputEventJoypadButton = InputEventJoypadButton.new()
	rb_pressed.button_index = JOY_BUTTON_RIGHT_SHOULDER
	rb_pressed.pressed = true
	assert_almost_eq(
		InspectionInput.get_zoom_step_direction(rb_pressed),
		1.0,
		0.0001,
		"Pressed RB must return +1.0."
	)

	var lb_pressed: InputEventJoypadButton = InputEventJoypadButton.new()
	lb_pressed.button_index = JOY_BUTTON_LEFT_SHOULDER
	lb_pressed.pressed = true
	assert_almost_eq(
		InspectionInput.get_zoom_step_direction(lb_pressed),
		-1.0,
		0.0001,
		"Pressed LB must return -1.0."
	)

	var rb_released: InputEventJoypadButton = InputEventJoypadButton.new()
	rb_released.button_index = JOY_BUTTON_RIGHT_SHOULDER
	rb_released.pressed = false
	assert_almost_eq(
		InspectionInput.get_zoom_step_direction(rb_released),
		0.0,
		0.0001,
		"Released RB must return 0.0."
	)

	var other_btn: InputEventJoypadButton = InputEventJoypadButton.new()
	other_btn.button_index = JOY_BUTTON_A
	other_btn.pressed = true
	assert_almost_eq(
		InspectionInput.get_zoom_step_direction(other_btn),
		0.0,
		0.0001,
		"Unrelated joypad button must return 0.0."
	)


## Verifies null, unrelated keys, and mouse events return 0.0.
func test_zoom_step_neutral_and_unrelated_events() -> void:
	assert_almost_eq(
		InspectionInput.get_zoom_step_direction(null), 0.0, 0.0001, "Null event must return 0.0."
	)

	var unrelated_key: InputEventKey = InputEventKey.new()
	unrelated_key.physical_keycode = KEY_A
	unrelated_key.pressed = true
	assert_almost_eq(
		InspectionInput.get_zoom_step_direction(unrelated_key),
		0.0,
		0.0001,
		"Unrelated key event must return 0.0."
	)

	var mouse_btn: InputEventMouseButton = InputEventMouseButton.new()
	mouse_btn.button_index = MOUSE_BUTTON_WHEEL_UP
	mouse_btn.pressed = true
	assert_almost_eq(
		InspectionInput.get_zoom_step_direction(mouse_btn),
		0.0,
		0.0001,
		"Mouse wheel event is handled separately and must return 0.0."
	)

	var mouse_motion: InputEventMouseMotion = InputEventMouseMotion.new()
	assert_almost_eq(
		InspectionInput.get_zoom_step_direction(mouse_motion),
		0.0,
		0.0001,
		"Mouse motion event must return 0.0."
	)


## Verifies get_virtual_lens_input() returns zero at rest and clamps diagonal direction input.
func test_virtual_lens_input_rest_and_directional_actions() -> void:
	assert_eq(
		InspectionInput.get_virtual_lens_input(),
		Vector2.ZERO,
		"Virtual lens input must be Vector2.ZERO when no controls are pressed."
	)

	Input.action_press(&"ui_right")
	Input.action_press(&"ui_down")
	var diag: Vector2 = InspectionInput.get_virtual_lens_input()
	assert_gt(diag.x, 0.0, "ui_right must produce positive X virtual lens input.")
	assert_gt(diag.y, 0.0, "ui_down must produce positive Y virtual lens input.")
	assert_lte(diag.length(), 1.0001, "Diagonal virtual lens input must be normalized to <= 1.0.")
