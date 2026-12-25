## Pure static helpers for inspection zoom step and virtual lens cursor input.
class_name InspectionInput
extends RefCounted

## Joypad device index sampled for virtual magnifying lens steering.
const VIRTUAL_LENS_JOYPAD_DEVICE: int = 0

## Analog right-stick deadzone applied when steering the virtual magnifying lens.
const VIRTUAL_LENS_STICK_DEADZONE: float = 0.2


## Returns +1.0 for zoom-in, -1.0 for zoom-out, or 0.0 for unrelated keyboard/gamepad events.
static func get_zoom_step_direction(event: InputEvent) -> float:
	if event == null or event.is_echo():
		return 0.0
	if event.is_action_pressed(&"ui_page_up"):
		return 1.0
	if event.is_action_pressed(&"ui_page_down"):
		return -1.0
	if event is InputEventKey and event.is_pressed():
		var key_ev: InputEventKey = event as InputEventKey
		var code: Key = (
			key_ev.physical_keycode if key_ev.physical_keycode != KEY_NONE else key_ev.keycode
		)
		if code == KEY_EQUAL or code == KEY_PLUS or code == KEY_KP_ADD or code == KEY_BRACKETRIGHT:
			return 1.0
		if code == KEY_MINUS or code == KEY_KP_SUBTRACT or code == KEY_BRACKETLEFT:
			return -1.0
	elif event is InputEventJoypadButton:
		var joy_ev: InputEventJoypadButton = event as InputEventJoypadButton
		if joy_ev.pressed:
			if joy_ev.button_index == JOY_BUTTON_RIGHT_SHOULDER:
				return 1.0
			if joy_ev.button_index == JOY_BUTTON_LEFT_SHOULDER:
				return -1.0
	return 0.0


## Samples directional arrows, D-pad, and gamepad right stick to steer the virtual lens cursor.
static func get_virtual_lens_input() -> Vector2:
	var dir: Vector2 = Input.get_vector(&"ui_left", &"ui_right", &"ui_up", &"ui_down")
	var pad_vec: Vector2 = Vector2(
		Input.get_joy_axis(VIRTUAL_LENS_JOYPAD_DEVICE, JOY_AXIS_RIGHT_X),
		Input.get_joy_axis(VIRTUAL_LENS_JOYPAD_DEVICE, JOY_AXIS_RIGHT_Y),
	)
	if pad_vec.length() >= VIRTUAL_LENS_STICK_DEADZONE:
		dir += pad_vec
	if dir.length() > 1.0:
		dir = dir.normalized()
	return dir
