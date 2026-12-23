## Utility singleton managing keybind formatting, active device tracking, and icon resolution.
# class_name InputHelperClass
extends Node

## Emitted when the active input device type or active joypad ID changes.
signal active_device_changed(device_type: InputDeviceType, joypad_id: int)

## Supported high-level input device categories for dynamic prompt rendering.
enum InputDeviceType {
	KEYBOARD_MOUSE,
	GAMEPAD,
}

## Base directory path where Kenney input prompt icons are stored.
const ICON_BASE_PATH: String = "res://assets/kenney_input-prompts_1.5/Keyboard & Mouse/Default/"

## Optional preloaded sprite overrides keyed by prompt filename (e.g. "gamepad_button_0.png").
const PRELOADED_ICONS: Dictionary[String, Texture2D] = {}

## Event ID offset reserved for mouse buttons in chord serialization.
const MOUSE_BUTTON_ID_OFFSET: int = 100000

## Event ID offset reserved for joypad buttons in chord serialization.
const JOYPAD_BUTTON_ID_OFFSET: int = 200000

## Event ID offset reserved for signed joypad axes in chord serialization.
const JOYPAD_AXIS_ID_OFFSET: int = 300000

## Upper bound (exclusive) for encoded joypad axis IDs.
const JOYPAD_AXIS_ID_LIMIT: int = 400000

## Minimum analog stick/trigger deflection required to switch active input device to gamepad.
const GAMEPAD_AXIS_SWITCH_THRESHOLD: float = 0.35

## Procedural gamepad badge texture size in pixels.
const BADGE_SIZE: int = 64

## Compact 3x5 bitmap pixel font patterns for procedural gamepad badge glyphs.
const GLYPH_BITMAPS: Dictionary[String, Array] = {
	"A": ["010", "101", "111", "101", "101"],
	"B": ["110", "101", "110", "101", "110"],
	"C": ["011", "100", "100", "100", "011"],
	"D": ["110", "101", "101", "101", "110"],
	"E": ["111", "100", "110", "100", "111"],
	"F": ["111", "100", "110", "100", "100"],
	"G": ["011", "100", "101", "101", "011"],
	"H": ["101", "101", "111", "101", "101"],
	"I": ["111", "010", "010", "010", "111"],
	"J": ["001", "001", "001", "101", "010"],
	"K": ["101", "101", "110", "101", "101"],
	"L": ["100", "100", "100", "100", "111"],
	"M": ["101", "111", "101", "101", "101"],
	"N": ["110", "101", "101", "101", "101"],
	"O": ["010", "101", "101", "101", "010"],
	"P": ["110", "101", "110", "100", "100"],
	"Q": ["010", "101", "101", "111", "011"],
	"R": ["110", "101", "110", "101", "101"],
	"S": ["011", "100", "010", "001", "110"],
	"T": ["111", "010", "010", "010", "010"],
	"U": ["101", "101", "101", "101", "010"],
	"V": ["101", "101", "101", "101", "010"],
	"W": ["101", "101", "101", "111", "101"],
	"X": ["101", "101", "010", "101", "101"],
	"Y": ["101", "101", "010", "010", "010"],
	"Z": ["111", "001", "010", "100", "111"],
	"0": ["111", "101", "101", "101", "111"],
	"1": ["010", "110", "010", "010", "111"],
	"2": ["110", "001", "010", "100", "111"],
	"3": ["110", "001", "010", "001", "110"],
	"4": ["101", "101", "111", "001", "001"],
	"5": ["111", "100", "110", "001", "110"],
	"6": ["011", "100", "111", "101", "111"],
	"7": ["111", "001", "010", "010", "010"],
	"8": ["111", "101", "111", "101", "111"],
	"9": ["111", "101", "111", "001", "110"],
	"+": ["000", "010", "111", "010", "000"],
	"-": ["000", "000", "111", "000", "000"],
	"^": ["010", "101", "000", "000", "000"],
	"<": ["001", "010", "100", "010", "001"],
	">": ["100", "010", "001", "010", "100"],
}

## Currently active input device type for dynamic HUD and world prompt selection.
var active_device: InputDeviceType = InputDeviceType.KEYBOARD_MOUSE

## Currently active joypad device index (0-based).
var active_joypad_id: int = 0

## Cached textures mapped to avoid redundant lookups or procedural regeneration at 60 FPS.
var _icon_cache: Dictionary[String, Texture2D] = {}


## Connects joypad hotplug notifications so disconnected controllers fall back cleanly.
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not Input.joy_connection_changed.is_connected(_on_joy_connection_changed):
		Input.joy_connection_changed.connect(_on_joy_connection_changed)


## Disconnects joypad hotplug notifications when removed from the scene tree.
func _exit_tree() -> void:
	if Input.joy_connection_changed.is_connected(_on_joy_connection_changed):
		Input.joy_connection_changed.disconnect(_on_joy_connection_changed)


## Tracks the most recently used input device and active joypad ID from live events.
func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton:
		var joy_btn: InputEventJoypadButton = event as InputEventJoypadButton
		if joy_btn.pressed:
			var dev_id: int = joy_btn.device if joy_btn.device >= 0 else active_joypad_id
			set_active_device(InputDeviceType.GAMEPAD, dev_id)
	elif event is InputEventJoypadMotion:
		var joy_motion: InputEventJoypadMotion = event as InputEventJoypadMotion
		if absf(joy_motion.axis_value) >= GAMEPAD_AXIS_SWITCH_THRESHOLD:
			var dev_id: int = joy_motion.device if joy_motion.device >= 0 else active_joypad_id
			set_active_device(InputDeviceType.GAMEPAD, dev_id)
	elif event is InputEventKey:
		var key_ev: InputEventKey = event as InputEventKey
		if key_ev.pressed and not key_ev.echo:
			set_active_device(InputDeviceType.KEYBOARD_MOUSE, active_joypad_id)
	elif event is InputEventMouseButton:
		var mouse_btn: InputEventMouseButton = event as InputEventMouseButton
		if mouse_btn.pressed:
			set_active_device(InputDeviceType.KEYBOARD_MOUSE, active_joypad_id)


## Returns the currently active [enum InputDeviceType].
func get_active_device() -> InputDeviceType:
	return active_device


## Returns true when a gamepad is the currently active input device.
func is_gamepad_active() -> bool:
	return active_device == InputDeviceType.GAMEPAD


## Returns the currently active joypad device index.
func get_active_joypad_id() -> int:
	return active_joypad_id


## Explicitly sets the active input device and joypad ID, emitting [signal active_device_changed].
func set_active_device(device_type: InputDeviceType, joypad_id: int = -1) -> void:
	var next_joypad_id: int = maxi(joypad_id, 0) if joypad_id >= 0 else active_joypad_id
	if active_device == device_type and active_joypad_id == next_joypad_id:
		return
	active_device = device_type
	active_joypad_id = next_joypad_id
	active_device_changed.emit(active_device, active_joypad_id)


## Selects the first [InputEvent] bound to [param action] matching the active device, or events[0].
func get_primary_action_event(action: StringName, preferred_device: int = -1) -> InputEvent:
	if not InputMap.has_action(action):
		return null
	var events: Array[InputEvent] = InputMap.action_get_events(action)
	if events.is_empty():
		return null

	var target_device: InputDeviceType = (
		active_device if preferred_device < 0 else (preferred_device as InputDeviceType)
	)
	for ev: InputEvent in events:
		if _event_matches_device(ev, target_device):
			return ev

	return events[0]


## Resolves the prompt icon texture for [param action] using the active input device binding.
func get_action_icon(action: StringName) -> Texture2D:
	var primary_ev: InputEvent = get_primary_action_event(action)
	if primary_ev == null:
		return null
	return get_event_icon(primary_ev)


## Resolves an [InputEvent] to a matching prompt icon texture or cached procedural gamepad badge.
func get_event_icon(event: InputEvent) -> Texture2D:
	if event == null:
		return null

	if event is InputEventJoypadButton:
		var joy_btn: InputEventJoypadButton = event as InputEventJoypadButton
		var btn_file: String = "gamepad_button_%d.png" % int(joy_btn.button_index)
		return _resolve_gamepad_icon(btn_file, joy_btn)

	if event is InputEventJoypadMotion:
		var joy_motion: InputEventJoypadMotion = event as InputEventJoypadMotion
		var dir_tag: String = "pos" if joy_motion.axis_value >= 0.0 else "neg"
		var axis_file: String = "gamepad_axis_%d_%s.png" % [int(joy_motion.axis), dir_tag]
		return _resolve_gamepad_icon(axis_file, joy_motion)

	var possible_filenames: Array[String] = []

	if event is InputEventKey:
		var key_event: InputEventKey = event as InputEventKey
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
		var mouse_event: InputEventMouseButton = event as InputEventMouseButton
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

	if possible_filenames.is_empty():
		return null

	for file_name: String in possible_filenames:
		if _icon_cache.has(file_name):
			return _icon_cache[file_name]
		if PRELOADED_ICONS.has(file_name):
			var preloaded_tex: Texture2D = PRELOADED_ICONS[file_name]
			if preloaded_tex != null:
				_icon_cache[file_name] = preloaded_tex
				return preloaded_tex
		var res: Resource = AssetResolver.try_load(ICON_BASE_PATH + file_name, &"ui_input_prompts")
		if res is Texture2D:
			var tex: Texture2D = res as Texture2D
			_icon_cache[file_name] = tex
			return tex

	return null


## Formats any [InputEvent] into a concise localized human-readable prompt label.
func format_event_label(event: InputEvent) -> String:
	if event == null:
		return "???"
	if event is InputEventJoypadButton:
		var joy_btn: InputEventJoypadButton = event as InputEventJoypadButton
		return _format_joypad_button_label(joy_btn.button_index)
	if event is InputEventJoypadMotion:
		var joy_motion: InputEventJoypadMotion = event as InputEventJoypadMotion
		return _format_joypad_motion_label(joy_motion.axis, joy_motion.axis_value)
	return sanitize_key_name(event.as_text())


## Maps a [JoyButton] index to a concise localized controller button label.
func _format_joypad_button_label(button_index: JoyButton) -> String:
	match button_index:
		JOY_BUTTON_A:
			return tr("A")
		JOY_BUTTON_B:
			return tr("B")
		JOY_BUTTON_X:
			return tr("X")
		JOY_BUTTON_Y:
			return tr("Y")
		JOY_BUTTON_BACK:
			return tr("Back")
		JOY_BUTTON_GUIDE:
			return tr("Guide")
		JOY_BUTTON_START:
			return tr("Start")
		JOY_BUTTON_LEFT_STICK:
			return tr("L3")
		JOY_BUTTON_RIGHT_STICK:
			return tr("R3")
		JOY_BUTTON_LEFT_SHOULDER:
			return tr("LB")
		JOY_BUTTON_RIGHT_SHOULDER:
			return tr("RB")
		JOY_BUTTON_DPAD_UP:
			return tr("D-Pad Up")
		JOY_BUTTON_DPAD_DOWN:
			return tr("D-Pad Down")
		JOY_BUTTON_DPAD_LEFT:
			return tr("D-Pad Left")
		JOY_BUTTON_DPAD_RIGHT:
			return tr("D-Pad Right")
		JOY_BUTTON_MISC1:
			return tr("Share")
		JOY_BUTTON_PADDLE1:
			return tr("P1")
		JOY_BUTTON_PADDLE2:
			return tr("P2")
		JOY_BUTTON_PADDLE3:
			return tr("P3")
		JOY_BUTTON_PADDLE4:
			return tr("P4")
		JOY_BUTTON_TOUCHPAD:
			return tr("Touchpad")
		_:
			return tr("Pad %d") % int(button_index)


## Maps a [JoyAxis] and direction sign to a concise localized controller axis or trigger label.
func _format_joypad_motion_label(axis: JoyAxis, axis_value: float) -> String:
	var is_positive: bool = axis_value >= 0.0
	match axis:
		JOY_AXIS_LEFT_X:
			return tr("L-Stick Right") if is_positive else tr("L-Stick Left")
		JOY_AXIS_LEFT_Y:
			return tr("L-Stick Down") if is_positive else tr("L-Stick Up")
		JOY_AXIS_RIGHT_X:
			return tr("R-Stick Right") if is_positive else tr("R-Stick Left")
		JOY_AXIS_RIGHT_Y:
			return tr("R-Stick Down") if is_positive else tr("R-Stick Up")
		JOY_AXIS_TRIGGER_LEFT:
			return tr("LT")
		JOY_AXIS_TRIGGER_RIGHT:
			return tr("RT")
		_:
			return tr("Axis %d %s") % [int(axis), "+" if is_positive else "-"]


## Formats a hardware input key into a clean string stripped of internal tags.
func sanitize_key_name(raw_text: String) -> String:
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


## Retrieves the active-device keybind label for [param action] formatted for UI display.
func get_action_key_label(action: StringName) -> String:
	var primary_ev: InputEvent = get_primary_action_event(action)
	if primary_ev == null:
		return "???"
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


## Handles controller disconnects by switching to another connected pad or keyboard/mouse.
func _on_joy_connection_changed(device: int, connected: bool) -> void:
	if connected or active_device != InputDeviceType.GAMEPAD or device != active_joypad_id:
		return
	var remaining: Array[int] = Input.get_connected_joypads()
	if not remaining.is_empty():
		set_active_device(InputDeviceType.GAMEPAD, remaining[0])
	else:
		set_active_device(InputDeviceType.KEYBOARD_MOUSE, 0)


## Returns true if [param event] belongs to [param device_type].
static func _event_matches_device(event: InputEvent, device_type: InputDeviceType) -> bool:
	if device_type == InputDeviceType.GAMEPAD:
		return event is InputEventJoypadButton or event is InputEventJoypadMotion
	return event is InputEventKey or event is InputEventMouseButton


## Resolves a gamepad badge from cache, optional [constant PRELOADED_ICONS], or procedural draw.
func _resolve_gamepad_icon(cache_key: String, event: InputEvent) -> Texture2D:
	if _icon_cache.has(cache_key):
		return _icon_cache[cache_key]
	if PRELOADED_ICONS.has(cache_key):
		var preloaded_tex: Texture2D = PRELOADED_ICONS[cache_key]
		if preloaded_tex != null:
			_icon_cache[cache_key] = preloaded_tex
			return preloaded_tex
	var generated: Texture2D = _generate_procedural_gamepad_badge(event)
	if generated != null:
		_icon_cache[cache_key] = generated
	return generated


## Generates a crisp 64x64 procedural [ImageTexture] badge for a gamepad button or axis event.
func _generate_procedural_gamepad_badge(event: InputEvent) -> ImageTexture:
	var img: Image = Image.create_empty(BADGE_SIZE, BADGE_SIZE, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))

	var glyph: String = "?"
	var border_color: Color = Color(0.86, 0.89, 0.94, 1.0)
	var fill_color: Color = Color(0.11, 0.13, 0.17, 0.94)
	var shape: String = "circle"

	if event is InputEventJoypadButton:
		var joy_btn: InputEventJoypadButton = event as InputEventJoypadButton
		match joy_btn.button_index:
			JOY_BUTTON_A:
				glyph = "A"
				border_color = Color(0.28, 0.84, 0.42, 1.0)
			JOY_BUTTON_B:
				glyph = "B"
				border_color = Color(0.92, 0.30, 0.30, 1.0)
			JOY_BUTTON_X:
				glyph = "X"
				border_color = Color(0.26, 0.58, 0.96, 1.0)
			JOY_BUTTON_Y:
				glyph = "Y"
				border_color = Color(0.96, 0.78, 0.22, 1.0)
			JOY_BUTTON_LEFT_SHOULDER:
				glyph = "LB"
				shape = "pill"
			JOY_BUTTON_RIGHT_SHOULDER:
				glyph = "RB"
				shape = "pill"
			JOY_BUTTON_LEFT_STICK:
				glyph = "L3"
				border_color = Color(0.45, 0.82, 0.96, 1.0)
			JOY_BUTTON_RIGHT_STICK:
				glyph = "R3"
				border_color = Color(0.45, 0.82, 0.96, 1.0)
			JOY_BUTTON_START:
				glyph = "ST"
				shape = "pill"
			JOY_BUTTON_BACK:
				glyph = "BK"
				shape = "pill"
			JOY_BUTTON_GUIDE:
				glyph = "GD"
				shape = "circle"
			JOY_BUTTON_MISC1:
				glyph = "SH"
				shape = "pill"
			JOY_BUTTON_TOUCHPAD:
				glyph = "TP"
				shape = "pill"
			JOY_BUTTON_DPAD_UP:
				glyph = "U"
				shape = "dpad_up"
			JOY_BUTTON_DPAD_DOWN:
				glyph = "D"
				shape = "dpad_down"
			JOY_BUTTON_DPAD_LEFT:
				glyph = "L"
				shape = "dpad_left"
			JOY_BUTTON_DPAD_RIGHT:
				glyph = "R"
				shape = "dpad_right"
			JOY_BUTTON_PADDLE1:
				glyph = "P1"
				shape = "pill"
			JOY_BUTTON_PADDLE2:
				glyph = "P2"
				shape = "pill"
			JOY_BUTTON_PADDLE3:
				glyph = "P3"
				shape = "pill"
			JOY_BUTTON_PADDLE4:
				glyph = "P4"
				shape = "pill"
			_:
				glyph = "P%d" % int(joy_btn.button_index)
				shape = "pill"
	elif event is InputEventJoypadMotion:
		var joy_motion: InputEventJoypadMotion = event as InputEventJoypadMotion
		var is_pos: bool = joy_motion.axis_value >= 0.0
		match joy_motion.axis:
			JOY_AXIS_TRIGGER_LEFT:
				glyph = "LT"
				shape = "pill"
				border_color = Color(0.45, 0.82, 0.96, 1.0)
			JOY_AXIS_TRIGGER_RIGHT:
				glyph = "RT"
				shape = "pill"
				border_color = Color(0.45, 0.82, 0.96, 1.0)
			JOY_AXIS_LEFT_X:
				glyph = "L>" if is_pos else "L<"
				border_color = Color(0.45, 0.82, 0.96, 1.0)
			JOY_AXIS_LEFT_Y:
				glyph = "LV" if is_pos else "L^"
				border_color = Color(0.45, 0.82, 0.96, 1.0)
			JOY_AXIS_RIGHT_X:
				glyph = "R>" if is_pos else "R<"
				border_color = Color(0.45, 0.82, 0.96, 1.0)
			JOY_AXIS_RIGHT_Y:
				glyph = "RV" if is_pos else "R^"
				border_color = Color(0.45, 0.82, 0.96, 1.0)
			_:
				glyph = "A%d" % int(joy_motion.axis)
				shape = "pill"

	if shape == "pill":
		_draw_badge_pill(img, fill_color, border_color)
		_draw_glyph_text(img, glyph, Color.WHITE)
	elif shape.begins_with("dpad_"):
		_draw_badge_dpad(img, shape, fill_color, border_color)
	else:
		_draw_badge_circle(img, fill_color, border_color)
		_draw_glyph_text(img, glyph, Color.WHITE)

	return ImageTexture.create_from_image(img)


## Renders a circular badge with outer ring border onto [param img].
static func _draw_badge_circle(img: Image, fill_color: Color, border_color: Color) -> void:
	var center: float = float(BADGE_SIZE - 1) * 0.5
	var outer_r: float = float(BADGE_SIZE) * 0.45
	var inner_r: float = outer_r - 4.0
	for y: int in range(BADGE_SIZE):
		for x: int in range(BADGE_SIZE):
			var dx: float = float(x) - center
			var dy: float = float(y) - center
			var dist: float = sqrt(dx * dx + dy * dy)
			if dist <= inner_r:
				img.set_pixel(x, y, fill_color)
			elif dist <= outer_r:
				img.set_pixel(x, y, border_color)


## Renders a rounded rectangular shoulder/trigger pill badge onto [param img].
static func _draw_badge_pill(img: Image, fill_color: Color, border_color: Color) -> void:
	var left: int = 4
	var right: int = BADGE_SIZE - 5
	var top: int = 12
	var bottom: int = BADGE_SIZE - 13
	var radius: float = 12.0
	var border_w: float = 4.0

	for y: int in range(top, bottom + 1):
		for x: int in range(left, right + 1):
			var clamped_x: float = clampf(float(x), float(left) + radius, float(right) - radius)
			var clamped_y: float = clampf(float(y), float(top) + radius, float(bottom) - radius)
			var dx: float = float(x) - clamped_x
			var dy: float = float(y) - clamped_y
			var dist: float = sqrt(dx * dx + dy * dy)
			if dist > radius:
				continue
			var on_edge: bool = (
				dist >= radius - border_w
				or x < left + int(border_w)
				or x > right - int(border_w)
				or y < top + int(border_w)
				or y > bottom - int(border_w)
			)
			img.set_pixel(x, y, border_color if on_edge else fill_color)


## Renders a D-pad cross badge with the requested arm highlighted onto [param img].
static func _draw_badge_dpad(
	img: Image, direction_shape: String, fill_color: Color, border_color: Color
) -> void:
	var accent: Color = Color(0.32, 0.80, 0.98, 1.0)
	_fill_rect(img, 22, 6, 42, 58, border_color)
	_fill_rect(img, 6, 22, 58, 42, border_color)
	_fill_rect(img, 25, 9, 39, 55, fill_color)
	_fill_rect(img, 9, 25, 55, 39, fill_color)

	match direction_shape:
		"dpad_up":
			_fill_rect(img, 26, 10, 38, 26, accent)
		"dpad_down":
			_fill_rect(img, 26, 38, 38, 54, accent)
		"dpad_left":
			_fill_rect(img, 10, 26, 26, 38, accent)
		"dpad_right":
			_fill_rect(img, 38, 26, 54, 38, accent)


## Fills an axis-aligned rectangle of pixels clamped to [param img] bounds.
static func _fill_rect(img: Image, x0: int, y0: int, x1: int, y1: int, color: Color) -> void:
	var min_x: int = clampi(x0, 0, BADGE_SIZE)
	var max_x: int = clampi(x1, 0, BADGE_SIZE)
	var min_y: int = clampi(y0, 0, BADGE_SIZE)
	var max_y: int = clampi(y1, 0, BADGE_SIZE)
	for y: int in range(min_y, max_y):
		for x: int in range(min_x, max_x):
			img.set_pixel(x, y, color)


## Renders centered crisp bitmap text onto [param img] using [constant GLYPH_BITMAPS].
static func _draw_glyph_text(img: Image, text: String, color: Color) -> void:
	var upper: String = text.to_upper()
	var char_count: int = upper.length()
	if char_count <= 0:
		return

	var scale: int = 4 if char_count == 1 else (3 if char_count == 2 else 2)
	var char_w: int = 3 * scale
	var char_h: int = 5 * scale
	var gap: int = scale
	var total_w: int = (char_count * char_w) + ((char_count - 1) * gap)
	var start_x: int = int((BADGE_SIZE - total_w) / 2.0)
	var start_y: int = int((BADGE_SIZE - char_h) / 2.0)

	for idx: int in range(char_count):
		var ch: String = upper.substr(idx, 1)
		if not GLYPH_BITMAPS.has(ch):
			continue
		var rows: Array = GLYPH_BITMAPS[ch]
		var origin_x: int = start_x + idx * (char_w + gap)
		for row_idx: int in range(rows.size()):
			var row_str: String = str(rows[row_idx])
			for col_idx: int in range(row_str.length()):
				if row_str.substr(col_idx, 1) == "1":
					_fill_rect(
						img,
						origin_x + col_idx * scale,
						start_y + row_idx * scale,
						origin_x + (col_idx + 1) * scale,
						start_y + (row_idx + 1) * scale,
						color
					)
