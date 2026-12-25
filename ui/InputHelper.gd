## Utility singleton managing keybind formatting and icon texture resolution.
# class_name InputHelperClass
extends Node

## Emitted when the detected controller family changes on connect or disconnect.
signal controller_family_changed(family: String)

## Base directory path where Kenney keyboard and mouse prompt icons are stored.
const ICON_BASE_PATH: String = "res://assets/kenney_input-prompts_1.5/Keyboard & Mouse/Default/"

## Root directory containing Kenney Input Prompts 1.5 device subdirectories.
const ICON_PACK_ROOT: String = "res://assets/kenney_input-prompts_1.5/"

## Canonical controller family identifier for Xbox controllers.
const FAMILY_XBOX: String = "xbox"

## Canonical controller family identifier for PlayStation controllers.
const FAMILY_PLAYSTATION: String = "playstation"

## Canonical controller family identifier for Nintendo controllers.
const FAMILY_NINTENDO: String = "nintendo"

## Canonical controller family identifier for generic or unknown controllers.
const FAMILY_GENERIC: String = "generic"

## Valid canonical controller family identifiers.
const VALID_FAMILIES: Array[String] = [
	FAMILY_XBOX,
	FAMILY_PLAYSTATION,
	FAMILY_NINTENDO,
	FAMILY_GENERIC,
]

## Kenney Input Prompts 1.5 subdirectories searched per controller family.
const FAMILY_ICON_DIRS: Dictionary[String, String] = {
	FAMILY_XBOX: "Xbox Series/Default/",
	FAMILY_PLAYSTATION: "PlayStation Series/Default/",
	FAMILY_NINTENDO: "Nintendo Switch/Default/",
	FAMILY_GENERIC: "Generic/Default/",
}

## Overridable root directory for Kenney prompt pack resolution.
var icon_pack_root: String = ICON_PACK_ROOT

## Active controller family derived from connected joypads.
var _active_controller_family: String = FAMILY_GENERIC

## Cached textures mapped by full resource path to avoid redundant lookups at 60 FPS.
var _icon_cache: Dictionary[String, Texture2D] = {}

## Cached missing icon resource paths to skip repeated disk lookups on misses.
var _missing_icon_cache: Dictionary[String, bool] = {}


## Detects initially connected controllers and subscribes to joypad connection changes.
func _ready() -> void:
	_refresh_active_controller_family(false)
	if not Input.joy_connection_changed.is_connected(_on_joy_connection_changed):
		Input.joy_connection_changed.connect(_on_joy_connection_changed)


## Disconnects joypad connection listeners when exiting the scene tree.
func _exit_tree() -> void:
	if Input.joy_connection_changed.is_connected(_on_joy_connection_changed):
		Input.joy_connection_changed.disconnect(_on_joy_connection_changed)


## Classifies a raw joypad device name into a canonical controller family string.
func classify_controller_name(joy_name: String) -> String:
	var lower: String = joy_name.strip_edges().to_lower()
	if lower.is_empty():
		return FAMILY_GENERIC
	if (
		lower.contains("playstation")
		or lower.contains("dualshock")
		or lower.contains("dualsense")
		or lower.contains("ps3")
		or lower.contains("ps4")
		or lower.contains("ps5")
		or lower.contains("sony")
		or lower.contains("sixaxis")
	):
		return FAMILY_PLAYSTATION
	if (
		lower.contains("nintendo")
		or lower.contains("switch")
		or lower.contains("joy-con")
		or lower.contains("joycon")
		or lower.contains("pro controller")
		or lower.contains("wii")
		or lower.contains("gamecube")
	):
		return FAMILY_NINTENDO
	if (
		lower.contains("xbox")
		or lower.contains("xinput")
		or lower.contains("x-box")
		or lower.contains("microsoft")
		or lower.contains("360")
		or lower.contains("xone")
	):
		return FAMILY_XBOX
	return FAMILY_GENERIC


## Returns the currently active controller family identifier.
func get_controller_family() -> String:
	return _active_controller_family


## Updates the active controller family and emits [signal controller_family_changed] if changed.
func set_controller_family(family: String) -> void:
	var normalized: String = family.strip_edges().to_lower()
	if not VALID_FAMILIES.has(normalized):
		normalized = FAMILY_GENERIC
	if normalized == _active_controller_family:
		return
	_active_controller_family = normalized
	controller_family_changed.emit(_active_controller_family)


## Handles Godot [signal Input.joy_connection_changed] events to keep glyph family current.
func _on_joy_connection_changed(device: int, connected: bool) -> void:
	if connected:
		var detected: String = classify_controller_name(Input.get_joy_name(device))
		set_controller_family(detected)
	else:
		_refresh_active_controller_family(true)


## Scans connected joypads and updates the active controller family.
func _refresh_active_controller_family(emit_signal: bool) -> void:
	var connected_pads: Array[int] = Input.get_connected_joypads()
	var next_family: String = FAMILY_GENERIC
	if not connected_pads.is_empty():
		next_family = classify_controller_name(Input.get_joy_name(connected_pads[0]))
	if emit_signal:
		set_controller_family(next_family)
	else:
		_active_controller_family = next_family


## Returns ordered candidate resource paths for a joypad event and controller family.
func get_gamepad_icon_candidates(event: InputEvent, family: String = "") -> Array[String]:
	var target_family: String = (
		family.strip_edges().to_lower() if not family.is_empty() else _active_controller_family
	)
	if not VALID_FAMILIES.has(target_family):
		target_family = FAMILY_GENERIC

	var families_to_check: Array[String] = [target_family]
	if target_family != FAMILY_GENERIC:
		families_to_check.append(FAMILY_GENERIC)

	var candidates: Array[String] = []
	for fam: String in families_to_check:
		var sub_dir: String = FAMILY_ICON_DIRS.get(fam, "Generic/Default/")
		var filenames: Array[String] = _get_gamepad_filenames_for_family(event, fam)
		for file_name: String in filenames:
			candidates.append(icon_pack_root + sub_dir + file_name)
	return candidates


## Maps a joypad button or motion event to Kenney filenames for a specific controller family.
func _get_gamepad_filenames_for_family(event: InputEvent, family: String) -> Array[String]:
	if event is InputEventJoypadButton:
		return _get_joypad_button_filenames((event as InputEventJoypadButton).button_index, family)
	if event is InputEventJoypadMotion:
		var motion: InputEventJoypadMotion = event as InputEventJoypadMotion
		return _get_joypad_axis_filenames(motion.axis, motion.axis_value >= 0.0, family)
	return []


## Kenney prompt PNG filenames per [enum JoyButton] for Xbox controllers.
const XBOX_BUTTON_ICONS: Dictionary = {
	JOY_BUTTON_A: ["xbox_button_color_a.png", "xbox_button_a.png"],
	JOY_BUTTON_B: ["xbox_button_color_b.png", "xbox_button_b.png"],
	JOY_BUTTON_X: ["xbox_button_color_x.png", "xbox_button_x.png"],
	JOY_BUTTON_Y: ["xbox_button_color_y.png", "xbox_button_y.png"],
	JOY_BUTTON_BACK: ["xbox_button_view.png", "xbox_button_back.png"],
	JOY_BUTTON_GUIDE: ["xbox_guide.png"],
	JOY_BUTTON_START: ["xbox_button_menu.png", "xbox_button_start.png"],
	JOY_BUTTON_LEFT_STICK: ["xbox_stick_l_press.png", "xbox_ls.png"],
	JOY_BUTTON_RIGHT_STICK: ["xbox_stick_r_press.png", "xbox_rs.png"],
	JOY_BUTTON_LEFT_SHOULDER: ["xbox_lb.png"],
	JOY_BUTTON_RIGHT_SHOULDER: ["xbox_rb.png"],
	JOY_BUTTON_DPAD_UP: ["xbox_dpad_up.png"],
	JOY_BUTTON_DPAD_DOWN: ["xbox_dpad_down.png"],
	JOY_BUTTON_DPAD_LEFT: ["xbox_dpad_left.png"],
	JOY_BUTTON_DPAD_RIGHT: ["xbox_dpad_right.png"],
	JOY_BUTTON_MISC1: ["xbox_button_share.png"],
}

## Kenney prompt PNG filenames per [enum JoyButton] for PlayStation controllers.
const PLAYSTATION_BUTTON_ICONS: Dictionary = {
	JOY_BUTTON_A: ["playstation_button_color_cross.png", "playstation_button_cross.png"],
	JOY_BUTTON_B: ["playstation_button_color_circle.png", "playstation_button_circle.png"],
	JOY_BUTTON_X: ["playstation_button_color_square.png", "playstation_button_square.png"],
	JOY_BUTTON_Y: ["playstation_button_color_triangle.png", "playstation_button_triangle.png"],
	JOY_BUTTON_BACK:
	[
		"playstation5_button_create.png",
		"playstation4_button_share.png",
		"playstation_button_select.png",
	],
	JOY_BUTTON_START:
	[
		"playstation5_button_options.png",
		"playstation4_button_options.png",
		"playstation_button_start.png",
	],
	JOY_BUTTON_LEFT_STICK: ["playstation_stick_l_press.png", "playstation_trigger_l3.png"],
	JOY_BUTTON_RIGHT_STICK: ["playstation_stick_r_press.png", "playstation_trigger_r3.png"],
	JOY_BUTTON_LEFT_SHOULDER: ["playstation_trigger_l1.png"],
	JOY_BUTTON_RIGHT_SHOULDER: ["playstation_trigger_r1.png"],
	JOY_BUTTON_DPAD_UP: ["playstation_dpad_up.png"],
	JOY_BUTTON_DPAD_DOWN: ["playstation_dpad_down.png"],
	JOY_BUTTON_DPAD_LEFT: ["playstation_dpad_left.png"],
	JOY_BUTTON_DPAD_RIGHT: ["playstation_dpad_right.png"],
	JOY_BUTTON_TOUCHPAD: ["playstation4_touchpad.png", "playstation5_touchpad.png"],
}

## Kenney prompt PNG filenames per [enum JoyButton] for Nintendo Switch controllers.
const NINTENDO_BUTTON_ICONS: Dictionary = {
	JOY_BUTTON_A: ["switch_button_b.png"],
	JOY_BUTTON_B: ["switch_button_a.png"],
	JOY_BUTTON_X: ["switch_button_y.png"],
	JOY_BUTTON_Y: ["switch_button_x.png"],
	JOY_BUTTON_BACK: ["switch_button_minus.png"],
	JOY_BUTTON_GUIDE: ["switch_button_home.png"],
	JOY_BUTTON_START: ["switch_button_plus.png"],
	JOY_BUTTON_LEFT_STICK: ["switch_stick_l_press.png"],
	JOY_BUTTON_RIGHT_STICK: ["switch_stick_r_press.png"],
	JOY_BUTTON_LEFT_SHOULDER: ["switch_button_l.png"],
	JOY_BUTTON_RIGHT_SHOULDER: ["switch_button_r.png"],
	JOY_BUTTON_DPAD_UP: ["switch_dpad_up.png"],
	JOY_BUTTON_DPAD_DOWN: ["switch_dpad_down.png"],
	JOY_BUTTON_DPAD_LEFT: ["switch_dpad_left.png"],
	JOY_BUTTON_DPAD_RIGHT: ["switch_dpad_right.png"],
	JOY_BUTTON_MISC1: ["switch_button_capture.png"],
}

## Kenney prompt PNG filenames per [enum JoyButton] for generic controllers.
const GENERIC_BUTTON_ICONS: Dictionary = {
	JOY_BUTTON_A: ["generic_button_circle_a.png", "generic_button_a.png"],
	JOY_BUTTON_B: ["generic_button_circle_b.png", "generic_button_b.png"],
	JOY_BUTTON_X: ["generic_button_circle_x.png", "generic_button_x.png"],
	JOY_BUTTON_Y: ["generic_button_circle_y.png", "generic_button_y.png"],
	JOY_BUTTON_LEFT_STICK: ["generic_stick_press.png"],
	JOY_BUTTON_RIGHT_STICK: ["generic_stick_press.png"],
	JOY_BUTTON_LEFT_SHOULDER: ["generic_button_l1.png", "generic_button_lb.png"],
	JOY_BUTTON_RIGHT_SHOULDER: ["generic_button_r1.png", "generic_button_rb.png"],
	JOY_BUTTON_DPAD_UP: ["generic_dpad_up.png"],
	JOY_BUTTON_DPAD_DOWN: ["generic_dpad_down.png"],
	JOY_BUTTON_DPAD_LEFT: ["generic_dpad_left.png"],
	JOY_BUTTON_DPAD_RIGHT: ["generic_dpad_right.png"],
}


## Returns Kenney prompt PNG filenames for a [enum JoyButton] in the given family.
func _get_joypad_button_filenames(button_index: JoyButton, family: String) -> Array[String]:
	var table: Dictionary = GENERIC_BUTTON_ICONS
	match family:
		FAMILY_XBOX:
			table = XBOX_BUTTON_ICONS
		FAMILY_PLAYSTATION:
			table = PLAYSTATION_BUTTON_ICONS
		FAMILY_NINTENDO:
			table = NINTENDO_BUTTON_ICONS
	var result: Array[String] = []
	if table.has(button_index):
		var raw_list: Variant = table[button_index]
		if raw_list is Array:
			for item: Variant in raw_list as Array:
				if item is String:
					result.append(item)
	return result


## Returns Kenney prompt PNG filenames for a [enum JoyAxis] direction in the given family.
func _get_joypad_axis_filenames(axis: JoyAxis, is_positive: bool, family: String) -> Array[String]:
	match family:
		FAMILY_XBOX:
			match axis:
				JOY_AXIS_LEFT_X:
					return ["xbox_stick_l_right.png" if is_positive else "xbox_stick_l_left.png"]
				JOY_AXIS_LEFT_Y:
					return ["xbox_stick_l_down.png" if is_positive else "xbox_stick_l_up.png"]
				JOY_AXIS_RIGHT_X:
					return ["xbox_stick_r_right.png" if is_positive else "xbox_stick_r_left.png"]
				JOY_AXIS_RIGHT_Y:
					return ["xbox_stick_r_down.png" if is_positive else "xbox_stick_r_up.png"]
				JOY_AXIS_TRIGGER_LEFT:
					return ["xbox_lt.png"]
				JOY_AXIS_TRIGGER_RIGHT:
					return ["xbox_rt.png"]
		FAMILY_PLAYSTATION:
			match axis:
				JOY_AXIS_LEFT_X:
					return [
						(
							"playstation_stick_l_right.png"
							if is_positive
							else "playstation_stick_l_left.png"
						)
					]
				JOY_AXIS_LEFT_Y:
					return [
						(
							"playstation_stick_l_down.png"
							if is_positive
							else "playstation_stick_l_up.png"
						)
					]
				JOY_AXIS_RIGHT_X:
					return [
						(
							"playstation_stick_r_right.png"
							if is_positive
							else "playstation_stick_r_left.png"
						)
					]
				JOY_AXIS_RIGHT_Y:
					return [
						(
							"playstation_stick_r_down.png"
							if is_positive
							else "playstation_stick_r_up.png"
						)
					]
				JOY_AXIS_TRIGGER_LEFT:
					return ["playstation_trigger_l2.png"]
				JOY_AXIS_TRIGGER_RIGHT:
					return ["playstation_trigger_r2.png"]
		FAMILY_NINTENDO:
			match axis:
				JOY_AXIS_LEFT_X:
					return [
						"switch_stick_l_right.png" if is_positive else "switch_stick_l_left.png"
					]
				JOY_AXIS_LEFT_Y:
					return ["switch_stick_l_down.png" if is_positive else "switch_stick_l_up.png"]
				JOY_AXIS_RIGHT_X:
					return [
						"switch_stick_r_right.png" if is_positive else "switch_stick_r_left.png"
					]
				JOY_AXIS_RIGHT_Y:
					return ["switch_stick_r_down.png" if is_positive else "switch_stick_r_up.png"]
				JOY_AXIS_TRIGGER_LEFT:
					return ["switch_button_zl.png"]
				JOY_AXIS_TRIGGER_RIGHT:
					return ["switch_button_zr.png"]
		_:
			match axis:
				JOY_AXIS_LEFT_X, JOY_AXIS_RIGHT_X:
					return ["generic_stick_right.png" if is_positive else "generic_stick_left.png"]
				JOY_AXIS_LEFT_Y, JOY_AXIS_RIGHT_Y:
					return ["generic_stick_down.png" if is_positive else "generic_stick_up.png"]
				JOY_AXIS_TRIGGER_LEFT:
					return ["generic_button_l2.png", "generic_button_lt.png"]
				JOY_AXIS_TRIGGER_RIGHT:
					return ["generic_button_r2.png", "generic_button_rt.png"]
	return []


## Loads and caches a [Texture2D] from the first existing resource path in [param paths].
func _load_first_cached_icon(paths: Array[String]) -> Texture2D:
	for full_path: String in paths:
		if _icon_cache.has(full_path):
			return _icon_cache[full_path]
		if _missing_icon_cache.has(full_path):
			continue
		var res: Resource = AssetResolver.try_load(full_path, &"ui_input_prompts")
		if res is Texture2D:
			var tex: Texture2D = res as Texture2D
			_icon_cache[full_path] = tex
			return tex
		_missing_icon_cache[full_path] = true
	return null


## Resolves an [InputEvent] to a matching default Kenney prompt icon texture.
func get_event_icon(event: InputEvent) -> Texture2D:
	if event == null:
		return null
	print("InputHelper: Resolving icon for input event -> ", event.as_text())
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		var gamepad_paths: Array[String] = get_gamepad_icon_candidates(event)
		return _load_first_cached_icon(gamepad_paths)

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

	if possible_filenames.is_empty():
		return null

	var candidate_paths: Array[String] = []
	for file_name: String in possible_filenames:
		candidate_paths.append(ICON_BASE_PATH + file_name)
	return _load_first_cached_icon(candidate_paths)


## Clears cached icon textures and negative icon lookup entries.
func clear_cache() -> void:
	_icon_cache.clear()
	_missing_icon_cache.clear()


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
func get_action_key_label(action: StringName, fallback: String = "???") -> String:
	if not InputMap.has_action(action):
		return fallback
	var events: Array[InputEvent] = InputMap.action_get_events(action)
	if events.is_empty():
		return fallback
	var primary_ev: InputEvent = events[0]
	if primary_ev.has_meta("chord_keys"):
		var raw_keys: Variant = primary_ev.get_meta("chord_keys")
		if raw_keys is Array:
			var parts: PackedStringArray = PackedStringArray()
			for item: Variant in raw_keys:
				if item is int:
					var key_id: int = item
					parts.append(format_event_label(InputEventCodec.decode_event_id(key_id)))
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
