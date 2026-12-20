## Utility singleton managing keybind formatting and icon texture resolution.
# class_name InputHelperClass
extends Node

## Base directory path where Kenney input prompt icons are stored.
const ICON_BASE_PATH: String = "res://assets/kenney_input-prompts_1.5/Keyboard & Mouse/Default/"

## Event ID offset reserved for mouse buttons in chord serialization.
const MOUSE_BUTTON_ID_OFFSET: int = 100000

## Event ID offset reserved for joypad buttons in chord serialization.
const JOYPAD_BUTTON_ID_OFFSET: int = 200000

## Event ID offset reserved for signed joypad axes in chord serialization.
const JOYPAD_AXIS_ID_OFFSET: int = 300000

## Upper bound (exclusive) for encoded joypad axis IDs.
const JOYPAD_AXIS_ID_LIMIT: int = 400000

## Cached textures mapped to avoid redundant lookups at 60 FPS.
var _icon_cache: Dictionary[String, Texture2D] = {}


## Resolves an [InputEvent] to a matching default Kenney prompt icon texture.
func get_event_icon(event: InputEvent) -> Texture2D:
	print("InputHelper: Resolving icon for input event -> ", event.as_text())
	var possible_filenames: Array[String] = []

	if event is InputEventKey:
		var key_event: InputEventKey = event
		var code: Key = (
			key_event.physical_keycode
			if key_event.physical_keycode != KEY_NONE
			else key_event.keycode
		)
		var key_str: String = OS.get_keycode_string(code).to_lower()

		match code:
			KEY_SPACE:
				possible_filenames.append("keyboard_space.png")
				possible_filenames.append("keyboard_space_icon.png")
			KEY_ENTER:
				possible_filenames.append("keyboard_return.png")
				possible_filenames.append("keyboard_enter.png")
			KEY_SHIFT:
				possible_filenames.append("keyboard_shift.png")
			KEY_CTRL:
				possible_filenames.append("keyboard_ctrl.png")
			KEY_ALT:
				possible_filenames.append("keyboard_alt.png")
			KEY_TAB:
				possible_filenames.append("keyboard_tab.png")
			KEY_ESCAPE:
				possible_filenames.append("keyboard_escape.png")
			KEY_BACKSPACE:
				possible_filenames.append("keyboard_backspace.png")
			KEY_CAPSLOCK:
				possible_filenames.append("keyboard_capslock.png")
			KEY_SLASH:
				possible_filenames.append("keyboard_slash_forward.png")
			KEY_BACKSLASH:
				possible_filenames.append("keyboard_slash_back.png")
			KEY_SEMICOLON:
				possible_filenames.append("keyboard_semicolon.png")
			KEY_PERIOD:
				possible_filenames.append("keyboard_period.png")
			KEY_COMMA:
				possible_filenames.append("keyboard_comma.png")
			KEY_MINUS:
				possible_filenames.append("keyboard_minus.png")
			KEY_EQUAL:
				possible_filenames.append("keyboard_equals.png")
			_:
				if key_str.length() == 1:
					possible_filenames.append("keyboard_%s.png" % key_str)
					possible_filenames.append("keyboard_%s_outline.png" % key_str)

	elif event is InputEventMouseButton:
		var mouse_event: InputEventMouseButton = event
		match mouse_event.button_index:
			MOUSE_BUTTON_LEFT:
				possible_filenames.append("mouse_left.png")
				possible_filenames.append("mouse_left_click.png")
				possible_filenames.append("mouse_left_outline.png")
			MOUSE_BUTTON_RIGHT:
				possible_filenames.append("mouse_right.png")
				possible_filenames.append("mouse_right_click.png")
				possible_filenames.append("mouse_right_outline.png")
			MOUSE_BUTTON_MIDDLE:
				possible_filenames.append("mouse_middle.png")
				possible_filenames.append("mouse_scroll.png")
			MOUSE_BUTTON_WHEEL_UP:
				possible_filenames.append("mouse_scroll_up.png")
			MOUSE_BUTTON_WHEEL_DOWN:
				possible_filenames.append("mouse_scroll_down.png")
	elif event is InputEventJoypadButton:
		var joy_btn: InputEventJoypadButton = event
		possible_filenames.append("gamepad_button_%d.png" % int(joy_btn.button_index))
	elif event is InputEventJoypadMotion:
		var joy_motion: InputEventJoypadMotion = event
		var dir_tag: String = "pos" if joy_motion.axis_value >= 0.0 else "neg"
		possible_filenames.append("gamepad_axis_%d_%s.png" % [int(joy_motion.axis), dir_tag])

	if possible_filenames.is_empty():
		return null

	for file_name: String in possible_filenames:
		if _icon_cache.has(file_name):
			return _icon_cache[file_name]
		var res: Resource = AssetResolver.try_load(ICON_BASE_PATH + file_name, &"ui_input_prompts")
		if res is Texture2D:
			var tex: Texture2D = res as Texture2D
			_icon_cache[file_name] = tex
			return tex

	return null


## Formats any [InputEvent] into a concise human-readable prompt label.
func format_event_label(event: InputEvent) -> String:
	if event == null:
		return "???"
	if event is InputEventJoypadButton:
		var joy_btn: InputEventJoypadButton = event
		return _format_joypad_button_label(joy_btn.button_index)
	if event is InputEventJoypadMotion:
		var joy_motion: InputEventJoypadMotion = event
		return _format_joypad_motion_label(joy_motion.axis, joy_motion.axis_value)
	return sanitize_key_name(event.as_text())


## Maps a [JoyButton] index to a concise controller button label.
func _format_joypad_button_label(button_index: JoyButton) -> String:
	match button_index:
		JOY_BUTTON_A:
			return "A"
		JOY_BUTTON_B:
			return "B"
		JOY_BUTTON_X:
			return "X"
		JOY_BUTTON_Y:
			return "Y"
		JOY_BUTTON_BACK:
			return "Back"
		JOY_BUTTON_GUIDE:
			return "Guide"
		JOY_BUTTON_START:
			return "Start"
		JOY_BUTTON_LEFT_STICK:
			return "L3"
		JOY_BUTTON_RIGHT_STICK:
			return "R3"
		JOY_BUTTON_LEFT_SHOULDER:
			return "LB"
		JOY_BUTTON_RIGHT_SHOULDER:
			return "RB"
		JOY_BUTTON_DPAD_UP:
			return "D-Pad Up"
		JOY_BUTTON_DPAD_DOWN:
			return "D-Pad Down"
		JOY_BUTTON_DPAD_LEFT:
			return "D-Pad Left"
		JOY_BUTTON_DPAD_RIGHT:
			return "D-Pad Right"
		JOY_BUTTON_MISC1:
			return "Share"
		JOY_BUTTON_PADDLE1:
			return "P1"
		JOY_BUTTON_PADDLE2:
			return "P2"
		JOY_BUTTON_PADDLE3:
			return "P3"
		JOY_BUTTON_PADDLE4:
			return "P4"
		JOY_BUTTON_TOUCHPAD:
			return "Touchpad"
		_:
			return "Pad %d" % int(button_index)


## Maps a [JoyAxis] and direction sign to a concise controller axis or trigger label.
func _format_joypad_motion_label(axis: JoyAxis, axis_value: float) -> String:
	var is_positive: bool = axis_value >= 0.0
	match axis:
		JOY_AXIS_LEFT_X:
			return "L-Stick Right" if is_positive else "L-Stick Left"
		JOY_AXIS_LEFT_Y:
			return "L-Stick Down" if is_positive else "L-Stick Up"
		JOY_AXIS_RIGHT_X:
			return "R-Stick Right" if is_positive else "R-Stick Left"
		JOY_AXIS_RIGHT_Y:
			return "R-Stick Down" if is_positive else "R-Stick Up"
		JOY_AXIS_TRIGGER_LEFT:
			return "LT"
		JOY_AXIS_TRIGGER_RIGHT:
			return "RT"
		_:
			return "Axis %d %s" % [int(axis), "+" if is_positive else "-"]


## Formats a hardware input key into a clean string stripped of internal tags.
func sanitize_key_name(raw_text: String) -> String:
	print("InputHelper: Sanitizing raw key label string -> ", raw_text)
	if raw_text.begins_with("Joypad Button "):
		var btn_parts: PackedStringArray = raw_text.split(" ")
		if btn_parts.size() >= 3 and btn_parts[2].is_valid_int():
			return _format_joypad_button_label(int(btn_parts[2]) as JoyButton)
	if raw_text.begins_with("Joypad Motion on Axis "):
		var axis_rest: String = raw_text.trim_prefix("Joypad Motion on Axis ")
		var axis_tokens: PackedStringArray = axis_rest.split(" ")
		if axis_tokens.size() >= 1 and axis_tokens[0].is_valid_int():
			var axis_idx: JoyAxis = int(axis_tokens[0]) as JoyAxis
			var axis_val: float = -1.0 if raw_text.contains("with Value -") else 1.0
			return _format_joypad_motion_label(axis_idx, axis_val)

	var clean: String = raw_text
	clean = clean.replace(" (Physical)", "")
	clean = clean.replace(" - Physical", "")
	clean = clean.replace(" (Physics)", "")
	clean = clean.replace(" - Physics", "")
	clean = clean.replace("Physical ", "")
	clean = clean.replace("Left Mouse Button", "LMB")
	clean = clean.replace("Right Mouse Button", "RMB")
	clean = clean.replace("Middle Mouse Button", "MMB")
	return clean.strip_edges()


## Retrieves the primary keybind label for [param action] formatted for UI display.
func get_action_key_label(action: StringName) -> String:
	var events: Array[InputEvent] = InputMap.action_get_events(action)
	if events.is_empty():
		return "???"
	var primary_ev: InputEvent = events[0]
	if primary_ev.has_meta("chord_keys"):
		var raw_keys: Variant = primary_ev.get_meta("chord_keys")
		if raw_keys is Array:
			var parts: PackedStringArray = PackedStringArray()
			for item: Variant in raw_keys:
				if item is int:
					var key_id: int = item
					if key_id >= JOYPAD_AXIS_ID_OFFSET and key_id < JOYPAD_AXIS_ID_LIMIT:
						var raw_axis: int = key_id - JOYPAD_AXIS_ID_OFFSET
						var axis: JoyAxis = int(raw_axis / 2.0) as JoyAxis
						var axis_val: float = 1.0 if (raw_axis % 2) == 1 else -1.0
						parts.append(_format_joypad_motion_label(axis, axis_val))
					elif key_id >= JOYPAD_BUTTON_ID_OFFSET and key_id < JOYPAD_AXIS_ID_OFFSET:
						var btn_idx: JoyButton = (key_id - JOYPAD_BUTTON_ID_OFFSET) as JoyButton
						parts.append(_format_joypad_button_label(btn_idx))
					elif key_id >= MOUSE_BUTTON_ID_OFFSET and key_id < JOYPAD_BUTTON_ID_OFFSET:
						var mb: InputEventMouseButton = InputEventMouseButton.new()
						mb.button_index = (key_id - MOUSE_BUTTON_ID_OFFSET) as MouseButton
						parts.append(sanitize_key_name(mb.as_text()))
					else:
						parts.append(sanitize_key_name(OS.get_keycode_string(key_id as Key)))
			if not parts.is_empty():
				var gesture_meta: Variant = primary_ev.get_meta("gesture", "")
				var sep: String = " → " if str(gesture_meta) == "ordered_chord" else " + "
				return sep.join(parts)
	return format_event_label(primary_ev)


## Resolves the best matching [InputEvent] for [param action] based on gamepad preference.
func get_action_event_for_modality(action: StringName, prefer_gamepad: bool = false) -> InputEvent:
	if not InputMap.has_action(action):
		return null
	var events: Array[InputEvent] = InputMap.action_get_events(action)
	if events.is_empty():
		return null

	for ev: InputEvent in events:
		var is_pad: bool = ev is InputEventJoypadButton or ev is InputEventJoypadMotion
		if prefer_gamepad and is_pad:
			return ev
		if not prefer_gamepad and not is_pad:
			return ev

	return events[0]


## Resolves the prompt icon texture for [param action] matching the active input modality.
func get_action_icon_for_modality(action: StringName, prefer_gamepad: bool = false) -> Texture2D:
	var ev: InputEvent = get_action_event_for_modality(action, prefer_gamepad)
	if ev == null:
		return null
	return get_event_icon(ev)


## Resolves the formatted prompt label for [param action] matching the active input modality.
func get_action_label_for_modality(
	action: StringName, prefer_gamepad: bool = false, fallback: String = "???"
) -> String:
	if not InputMap.has_action(action):
		return fallback
	var events: Array[InputEvent] = InputMap.action_get_events(action)
	if events.is_empty():
		return fallback

	var ev: InputEvent = get_action_event_for_modality(action, prefer_gamepad)
	if ev == null:
		return fallback
	if ev == events[0] and ev.has_meta("chord_keys"):
		return get_action_key_label(action)
	return format_event_label(ev)
