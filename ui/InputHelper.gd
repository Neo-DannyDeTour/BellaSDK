## Utility singleton managing keybind formatting, active device tracking, and icon resolution.
# class_name InputHelperClass
extends Node

## Emitted when the active input device type or active joypad ID changes.
signal active_device_changed(device_type: InputDeviceType, joypad_id: int)
## Emitted when the detected controller family changes on connect or disconnect.
signal controller_family_changed(family: String)

## Supported high-level input device categories for dynamic prompt rendering.
enum InputDeviceType {
	KEYBOARD_MOUSE,
	GAMEPAD,
}

## Base directory path where Kenney keyboard and mouse prompt icons are stored.
const ICON_BASE_PATH: String = "res://assets/kenney_input-prompts_1.5/Keyboard & Mouse/Default/"

## Root directory containing Kenney Input Prompts 1.5 device subdirectories.
const ICON_PACK_ROOT: String = "res://assets/kenney_input-prompts_1.5/"

## Optional preloaded sprite overrides keyed by prompt filename (e.g. "gamepad_button_0.png").
const PRELOADED_ICONS: Dictionary[String, Texture2D] = {}

## Minimum analog stick/trigger deflection required to switch active input device to gamepad.
const GAMEPAD_AXIS_SWITCH_THRESHOLD: float = 0.35

## Procedural gamepad badge texture size in pixels.
const BADGE_SIZE: int = 64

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

## Overridable root directory for Kenney prompt pack resolution.
var icon_pack_root: String = ICON_PACK_ROOT

## Active controller family derived from connected joypads.
var _active_controller_family: String = FAMILY_GENERIC

## Cached textures mapped to avoid redundant lookups or procedural regeneration at 60 FPS.
var _icon_cache: Dictionary[String, Texture2D] = {}

## Cached missing icon resource paths to skip repeated disk lookups on misses.
var _missing_icon_cache: Dictionary[String, bool] = {}


## Detects initially connected controllers and connects joypad hotplug notifications.
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_refresh_active_controller_family(false)
	if not Input.joy_connection_changed.is_connected(_on_joy_connection_changed):
		Input.joy_connection_changed.connect(_on_joy_connection_changed)


## Disconnects joypad connection listeners when exiting the scene tree.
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


## Scans connected joypads and updates the active controller family.
func _refresh_active_controller_family(should_emit: bool) -> void:
	var connected_pads: Array[int] = Input.get_connected_joypads()
	var next_family: String = FAMILY_GENERIC
	if not connected_pads.is_empty():
		next_family = classify_controller_name(Input.get_joy_name(connected_pads[0]))
	if should_emit:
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


## Resolves an [InputEvent] to a matching prompt icon texture or cached procedural gamepad badge.
func get_event_icon(event: InputEvent) -> Texture2D:
	if event == null:
		return null

	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		var gamepad_paths: Array[String] = get_gamepad_icon_candidates(event)
		var family_tex: Texture2D = _load_first_cached_icon(gamepad_paths)
		if family_tex != null:
			return family_tex
		if event is InputEventJoypadButton:
			var joy_btn: InputEventJoypadButton = event as InputEventJoypadButton
			var btn_file: String = "gamepad_button_%d.png" % int(joy_btn.button_index)
			if (
				joy_btn.button_index == JOY_BUTTON_LEFT_SHOULDER
				or joy_btn.button_index == JOY_BUTTON_RIGHT_SHOULDER
			):
				btn_file = "%s_%s" % [_active_controller_family, btn_file]
			return _resolve_gamepad_icon(btn_file, joy_btn)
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

	var candidate_paths: Array[String] = []
	for file_name: String in possible_filenames:
		if PRELOADED_ICONS.has(file_name):
			var preloaded_tex: Texture2D = PRELOADED_ICONS[file_name]
			if preloaded_tex != null:
				_icon_cache[file_name] = preloaded_tex
				return preloaded_tex
		candidate_paths.append(ICON_BASE_PATH + file_name)
	return _load_first_cached_icon(candidate_paths)


## Clears cached icon textures and negative icon lookup entries.
func clear_cache() -> void:
	_icon_cache.clear()
	_missing_icon_cache.clear()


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
func get_action_key_label(action: StringName, fallback: String = "???") -> String:
	var primary_ev: InputEvent = get_primary_action_event(action)
	if primary_ev == null:
		return fallback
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


## Handles joypad hotplug to update controller family and active device fallback.
func _on_joy_connection_changed(device: int, connected: bool) -> void:
	if connected:
		var detected: String = classify_controller_name(Input.get_joy_name(device))
		set_controller_family(detected)
		return
	_refresh_active_controller_family(true)
	if active_device != InputDeviceType.GAMEPAD or device != active_joypad_id:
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
				match _active_controller_family:
					FAMILY_PLAYSTATION:
						glyph = "L1"
					FAMILY_NINTENDO:
						glyph = "L"
					_:
						glyph = "LB"
				shape = "pill"
			JOY_BUTTON_RIGHT_SHOULDER:
				match _active_controller_family:
					FAMILY_PLAYSTATION:
						glyph = "R1"
					FAMILY_NINTENDO:
						glyph = "R"
					_:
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
