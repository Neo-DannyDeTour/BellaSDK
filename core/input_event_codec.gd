## Pure static codec for hardware input event IDs and joypad axis hysteresis transitions.
class_name InputEventCodec
extends RefCounted

## Event ID offset reserved for mouse buttons.
const MOUSE_BUTTON_ID_OFFSET: int = 100000

## Event ID offset reserved for joypad buttons.
const JOYPAD_BUTTON_ID_OFFSET: int = 200000

## Event ID offset reserved for signed joypad axes.
const JOYPAD_AXIS_ID_OFFSET: int = 300000

## Upper bound (exclusive) for encoded joypad axis IDs.
const JOYPAD_AXIS_ID_LIMIT: int = 400000

## Axis deflection magnitude required to trigger a digital press edge.
const JOYPAD_AXIS_PRESS_THRESHOLD: float = 0.5

## Axis deflection magnitude below which an active axis releases (hysteresis).
const JOYPAD_AXIS_RELEASE_THRESHOLD: float = 0.35


## Encodes a signed joypad axis into a unique non-overlapping integer ID.
static func encode_joypad_axis_id(axis: JoyAxis, axis_value: float) -> int:
	return JOYPAD_AXIS_ID_OFFSET + int(axis) * 2 + (1 if axis_value >= 0.0 else 0)


## Encodes a supported [InputEvent] into a unique integer ID, or returns -1 if unsupported.
static func encode_event_id(event: InputEvent) -> int:
	if event is InputEventKey:
		var k: InputEventKey = event
		return int(k.physical_keycode) if k.physical_keycode != KEY_NONE else int(k.keycode)
	if event is InputEventMouseButton:
		var m: InputEventMouseButton = event
		return MOUSE_BUTTON_ID_OFFSET + int(m.button_index)
	if event is InputEventJoypadButton:
		var jb: InputEventJoypadButton = event
		return JOYPAD_BUTTON_ID_OFFSET + int(jb.button_index)
	if event is InputEventJoypadMotion:
		var jm: InputEventJoypadMotion = event
		return encode_joypad_axis_id(jm.axis, jm.axis_value)
	return -1


## Decodes a serialized integer event ID back into its corresponding [InputEvent].
static func decode_event_id(event_id: int) -> InputEvent:
	if event_id >= JOYPAD_AXIS_ID_OFFSET and event_id < JOYPAD_AXIS_ID_LIMIT:
		var raw_axis: int = event_id - JOYPAD_AXIS_ID_OFFSET
		var axis_ev: InputEventJoypadMotion = InputEventJoypadMotion.new()
		axis_ev.axis = int(raw_axis / 2.0) as JoyAxis
		axis_ev.axis_value = 1.0 if (raw_axis % 2) == 1 else -1.0
		return axis_ev
	if event_id >= JOYPAD_BUTTON_ID_OFFSET and event_id < JOYPAD_AXIS_ID_OFFSET:
		var joy_ev: InputEventJoypadButton = InputEventJoypadButton.new()
		joy_ev.button_index = (event_id - JOYPAD_BUTTON_ID_OFFSET) as JoyButton
		return joy_ev
	if event_id >= MOUSE_BUTTON_ID_OFFSET and event_id < JOYPAD_BUTTON_ID_OFFSET:
		var mouse_ev: InputEventMouseButton = InputEventMouseButton.new()
		mouse_ev.button_index = (event_id - MOUSE_BUTTON_ID_OFFSET) as MouseButton
		return mouse_ev
	var key_ev: InputEventKey = InputEventKey.new()
	key_ev.physical_keycode = event_id as Key
	return key_ev


## Computes the next discrete joypad axis direction (-1, 0, or 1) using press/release hysteresis.
static func step_joypad_axis_direction(prev_dir: int, axis_value: float) -> int:
	var new_dir: int = prev_dir
	if prev_dir == 0:
		if axis_value >= JOYPAD_AXIS_PRESS_THRESHOLD:
			new_dir = 1
		elif axis_value <= -JOYPAD_AXIS_PRESS_THRESHOLD:
			new_dir = -1
	elif prev_dir == 1:
		if axis_value <= -JOYPAD_AXIS_PRESS_THRESHOLD:
			new_dir = -1
		elif axis_value < JOYPAD_AXIS_RELEASE_THRESHOLD:
			new_dir = 0
	elif prev_dir == -1:
		if axis_value >= JOYPAD_AXIS_PRESS_THRESHOLD:
			new_dir = 1
		elif axis_value > -JOYPAD_AXIS_RELEASE_THRESHOLD:
			new_dir = 0
	return new_dir
