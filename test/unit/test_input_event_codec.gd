## Unit tests for InputEventCodec encoding, decoding, and joypad hysteresis helpers.
class_name TestInputEventCodec
extends GutTest


## Verifies canonical offset, limit, and hysteresis threshold constant values.
func test_canonical_constants() -> void:
	assert_eq(InputEventCodec.MOUSE_BUTTON_ID_OFFSET, 100000)
	assert_eq(InputEventCodec.JOYPAD_BUTTON_ID_OFFSET, 200000)
	assert_eq(InputEventCodec.JOYPAD_AXIS_ID_OFFSET, 300000)
	assert_eq(InputEventCodec.JOYPAD_AXIS_ID_LIMIT, 400000)
	assert_almost_eq(InputEventCodec.JOYPAD_AXIS_PRESS_THRESHOLD, 0.5, 0.0001)
	assert_almost_eq(InputEventCodec.JOYPAD_AXIS_RELEASE_THRESHOLD, 0.35, 0.0001)


## Verifies keyboard event encoding (physical and logical fallback) and decoding round-trip.
func test_key_event_encode_decode_round_trip() -> void:
	var phys_ev: InputEventKey = InputEventKey.new()
	phys_ev.physical_keycode = KEY_W
	phys_ev.keycode = KEY_E
	var phys_id: int = InputEventCodec.encode_event_id(phys_ev)
	assert_eq(phys_id, int(KEY_W), "Physical keycode must take precedence when set.")

	var decoded: InputEvent = InputEventCodec.decode_event_id(phys_id)
	assert_true(decoded is InputEventKey, "Decoded key ID must produce InputEventKey.")
	var decoded_key: InputEventKey = decoded as InputEventKey
	assert_eq(decoded_key.physical_keycode, KEY_W)

	var logical_ev: InputEventKey = InputEventKey.new()
	logical_ev.physical_keycode = KEY_NONE
	logical_ev.keycode = KEY_SPACE
	assert_eq(
		InputEventCodec.encode_event_id(logical_ev),
		int(KEY_SPACE),
		"Logical keycode must be used when physical_keycode is KEY_NONE."
	)


## Verifies mouse button event encoding and decoding round-trip.
func test_mouse_button_encode_decode_round_trip() -> void:
	var mouse_ev: InputEventMouseButton = InputEventMouseButton.new()
	mouse_ev.button_index = MOUSE_BUTTON_RIGHT
	var mouse_id: int = InputEventCodec.encode_event_id(mouse_ev)
	assert_eq(mouse_id, InputEventCodec.MOUSE_BUTTON_ID_OFFSET + int(MOUSE_BUTTON_RIGHT))

	var decoded: InputEvent = InputEventCodec.decode_event_id(mouse_id)
	assert_true(
		decoded is InputEventMouseButton, "Decoded mouse ID must produce InputEventMouseButton."
	)
	var decoded_mouse: InputEventMouseButton = decoded as InputEventMouseButton
	assert_eq(decoded_mouse.button_index, MOUSE_BUTTON_RIGHT)


## Verifies joypad button event encoding and decoding round-trip.
func test_joypad_button_encode_decode_round_trip() -> void:
	var btn_ev: InputEventJoypadButton = InputEventJoypadButton.new()
	btn_ev.button_index = JOY_BUTTON_LEFT_SHOULDER
	var btn_id: int = InputEventCodec.encode_event_id(btn_ev)
	assert_eq(btn_id, InputEventCodec.JOYPAD_BUTTON_ID_OFFSET + int(JOY_BUTTON_LEFT_SHOULDER))

	var decoded: InputEvent = InputEventCodec.decode_event_id(btn_id)
	assert_true(
		decoded is InputEventJoypadButton,
		"Decoded joypad button ID must produce InputEventJoypadButton."
	)
	var decoded_btn: InputEventJoypadButton = decoded as InputEventJoypadButton
	assert_eq(decoded_btn.button_index, JOY_BUTTON_LEFT_SHOULDER)


## Verifies signed joypad axis encoding and decoding round-trip for positive and negative axes.
func test_joypad_axis_encode_decode_round_trip() -> void:
	var pos_ev: InputEventJoypadMotion = InputEventJoypadMotion.new()
	pos_ev.axis = JOY_AXIS_TRIGGER_RIGHT
	pos_ev.axis_value = 0.85
	var pos_id: int = InputEventCodec.encode_event_id(pos_ev)
	assert_eq(
		pos_id,
		InputEventCodec.encode_joypad_axis_id(JOY_AXIS_TRIGGER_RIGHT, 1.0),
		"Positive axis motion must encode identically to encode_joypad_axis_id(..., 1.0)."
	)

	var decoded_pos: InputEvent = InputEventCodec.decode_event_id(pos_id)
	assert_true(decoded_pos is InputEventJoypadMotion)
	var pos_motion: InputEventJoypadMotion = decoded_pos as InputEventJoypadMotion
	assert_eq(pos_motion.axis, JOY_AXIS_TRIGGER_RIGHT)
	assert_almost_eq(pos_motion.axis_value, 1.0, 0.0001)

	var neg_ev: InputEventJoypadMotion = InputEventJoypadMotion.new()
	neg_ev.axis = JOY_AXIS_LEFT_Y
	neg_ev.axis_value = -0.75
	var neg_id: int = InputEventCodec.encode_event_id(neg_ev)
	assert_eq(
		neg_id,
		InputEventCodec.encode_joypad_axis_id(JOY_AXIS_LEFT_Y, -1.0),
		"Negative axis motion must encode identically to encode_joypad_axis_id(..., -1.0)."
	)

	var decoded_neg: InputEvent = InputEventCodec.decode_event_id(neg_id)
	assert_true(decoded_neg is InputEventJoypadMotion)
	var neg_motion: InputEventJoypadMotion = decoded_neg as InputEventJoypadMotion
	assert_eq(neg_motion.axis, JOY_AXIS_LEFT_Y)
	assert_almost_eq(neg_motion.axis_value, -1.0, 0.0001)

	assert_eq(
		InputEventCodec.encode_joypad_axis_id(JOY_AXIS_LEFT_X, 0.0),
		InputEventCodec.JOYPAD_AXIS_ID_OFFSET + int(JOY_AXIS_LEFT_X) * 2 + 1,
		"Zero axis_value must map to the positive sign bit (>= 0.0)."
	)


## Verifies unsupported or null events return -1 from encode_event_id().
func test_encode_unsupported_and_null_event() -> void:
	assert_eq(InputEventCodec.encode_event_id(null), -1)
	var mouse_motion: InputEventMouseMotion = InputEventMouseMotion.new()
	assert_eq(InputEventCodec.encode_event_id(mouse_motion), -1)


## Verifies step_joypad_axis_direction() across neutral, positive, negative, and cross-zero states.
func test_step_joypad_axis_direction_transitions() -> void:
	# Neutral (0) transitions
	assert_eq(InputEventCodec.step_joypad_axis_direction(0, 0.0), 0)
	assert_eq(InputEventCodec.step_joypad_axis_direction(0, 0.49), 0)
	assert_eq(InputEventCodec.step_joypad_axis_direction(0, -0.49), 0)
	assert_eq(InputEventCodec.step_joypad_axis_direction(0, 0.5), 1)
	assert_eq(InputEventCodec.step_joypad_axis_direction(0, 0.9), 1)
	assert_eq(InputEventCodec.step_joypad_axis_direction(0, -0.5), -1)
	assert_eq(InputEventCodec.step_joypad_axis_direction(0, -0.9), -1)

	# Positive (1) transitions: hold in hysteresis band, release below 0.35, cross-zero at <= -0.5
	assert_eq(InputEventCodec.step_joypad_axis_direction(1, 0.8), 1)
	assert_eq(InputEventCodec.step_joypad_axis_direction(1, 0.35), 1)
	assert_eq(InputEventCodec.step_joypad_axis_direction(1, 0.34), 0)
	assert_eq(InputEventCodec.step_joypad_axis_direction(1, 0.0), 0)
	assert_eq(InputEventCodec.step_joypad_axis_direction(1, -0.49), 0)
	assert_eq(InputEventCodec.step_joypad_axis_direction(1, -0.5), -1)
	assert_eq(InputEventCodec.step_joypad_axis_direction(1, -0.85), -1)

	# Negative (-1) transitions: hold in hysteresis band, release above -0.35, cross-zero at >= 0.5
	assert_eq(InputEventCodec.step_joypad_axis_direction(-1, -0.8), -1)
	assert_eq(InputEventCodec.step_joypad_axis_direction(-1, -0.35), -1)
	assert_eq(InputEventCodec.step_joypad_axis_direction(-1, -0.34), 0)
	assert_eq(InputEventCodec.step_joypad_axis_direction(-1, 0.0), 0)
	assert_eq(InputEventCodec.step_joypad_axis_direction(-1, 0.49), 0)
	assert_eq(InputEventCodec.step_joypad_axis_direction(-1, 0.5), 1)
	assert_eq(InputEventCodec.step_joypad_axis_direction(-1, 0.85), 1)
