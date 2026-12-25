## Unit tests for InputHelper input formatting and icon lookup helper.
class_name TestInputHelper
extends GutTest

const INPUT_HELPER_SCRIPT: GDScript = preload("res://ui/InputHelper.gd")

## Primary InputHelper instance under test.
var _input_helper: Node = null


## Prepares a clean InputHelper node instance before each test execution.
func before_each() -> void:
	print("TestInputHelper: before_each() setup started.")
	AssetResolver.clear_cache()
	AssetResolver.reset_logged_groups()
	_input_helper = INPUT_HELPER_SCRIPT.new()
	add_child_autofree(_input_helper)


## Cleans up InputHelper node reference after each test execution.
func after_each() -> void:
	print("TestInputHelper: after_each() cleanup completed.")
	_input_helper = null
	AssetResolver.clear_cache()
	AssetResolver.reset_logged_groups()


## Verifies key label sanitization and stripping of internal physical tags.
func test_sanitize_key_name() -> void:
	print("TestInputHelper: test_sanitize_key_name() executing.")
	@warning_ignore("unsafe_method_access")
	var res_1: String = _input_helper.call("sanitize_key_name", "W (Physical)")
	assert_eq(res_1, "W", "Should strip '(Physical)' tag.")

	@warning_ignore("unsafe_method_access")
	var res_2: String = _input_helper.call("sanitize_key_name", "Space - Physical")
	assert_eq(res_2, "Space", "Should strip '- Physical' suffix.")

	@warning_ignore("unsafe_method_access")
	var res_3: String = _input_helper.call("sanitize_key_name", "Left Mouse Button")
	assert_eq(res_3, "LMB", "Should convert 'Left Mouse Button' to 'LMB'.")

	@warning_ignore("unsafe_method_access")
	var res_4: String = _input_helper.call("sanitize_key_name", "Right Mouse Button")
	assert_eq(res_4, "RMB", "Should convert 'Right Mouse Button' to 'RMB'.")

	@warning_ignore("unsafe_method_access")
	var res_5: String = _input_helper.call("sanitize_key_name", "Middle Mouse Button")
	assert_eq(res_5, "MMB", "Should convert 'Middle Mouse Button' to 'MMB'.")


## Verifies icon texture resolution logic for keyboard input events.
func test_get_event_icon_keyboard() -> void:
	print("TestInputHelper: test_get_event_icon_keyboard() executing.")
	var key_ev: InputEventKey = InputEventKey.new()
	key_ev.physical_keycode = KEY_SPACE

	@warning_ignore("unsafe_method_access")
	var icon: Variant = _input_helper.call("get_event_icon", key_ev)
	assert_true(icon == null or icon is Texture2D, "Icon result should be null or Texture2D.")


## Verifies icon texture resolution logic for mouse input events.
func test_get_event_icon_mouse() -> void:
	print("TestInputHelper: test_get_event_icon_mouse() executing.")
	var mouse_ev: InputEventMouseButton = InputEventMouseButton.new()
	mouse_ev.button_index = MOUSE_BUTTON_LEFT

	@warning_ignore("unsafe_method_access")
	var icon: Variant = _input_helper.call("get_event_icon", mouse_ev)
	assert_true(icon == null or icon is Texture2D, "Icon result should be null or Texture2D.")


## Verifies joypad button and analog axis formatting and null icon fallback.
func test_joypad_event_labels_and_icon_fallback() -> void:
	var btn_a: InputEventJoypadButton = InputEventJoypadButton.new()
	btn_a.button_index = JOY_BUTTON_A
	assert_eq(str(_input_helper.call("format_event_label", btn_a)), "A")
	assert_null(
		_input_helper.call("get_event_icon", btn_a),
		"Missing gamepad PNG assets must fall back to null icon cleanly."
	)

	var btn_lb: InputEventJoypadButton = InputEventJoypadButton.new()
	btn_lb.button_index = JOY_BUTTON_LEFT_SHOULDER
	assert_eq(str(_input_helper.call("format_event_label", btn_lb)), "LB")

	var trig_rt: InputEventJoypadMotion = InputEventJoypadMotion.new()
	trig_rt.axis = JOY_AXIS_TRIGGER_RIGHT
	trig_rt.axis_value = 1.0
	assert_eq(str(_input_helper.call("format_event_label", trig_rt)), "RT")

	var stick_up: InputEventJoypadMotion = InputEventJoypadMotion.new()
	stick_up.axis = JOY_AXIS_LEFT_Y
	stick_up.axis_value = -1.0
	assert_eq(str(_input_helper.call("format_event_label", stick_up)), "L-Stick Up")


## Verifies joypad button and axis chord ID decoding in get_action_key_label().
func test_get_action_key_label_joypad_chord() -> void:
	var action: StringName = &"test_input_helper_joy_chord"
	if InputMap.has_action(action):
		InputMap.erase_action(action)
	InputMap.add_action(action)

	var chord_ev: InputEventJoypadMotion = InputEventJoypadMotion.new()
	chord_ev.axis = JOY_AXIS_TRIGGER_RIGHT
	chord_ev.axis_value = 1.0
	chord_ev.set_meta("gesture", "ordered_chord")
	(
		chord_ev
		. set_meta(
			"chord_keys",
			[
				InputEventCodec.JOYPAD_BUTTON_ID_OFFSET + int(JOY_BUTTON_LEFT_SHOULDER),
				InputEventCodec.encode_joypad_axis_id(JOY_AXIS_TRIGGER_RIGHT, 1.0),
			]
		)
	)
	InputMap.action_add_event(action, chord_ev)

	assert_eq(str(_input_helper.call("get_action_key_label", action)), "LB → RT")
	InputMap.erase_action(action)


## Verifies repeated missing joypad and keyboard icon lookups populate _missing_icon_cache.
func test_missing_icons_are_negatively_cached() -> void:
	var btn_a: InputEventJoypadButton = InputEventJoypadButton.new()
	btn_a.button_index = JOY_BUTTON_A

	assert_null(_input_helper.call("get_event_icon", btn_a))
	var missing_cache: Dictionary = _input_helper.get("_missing_icon_cache") as Dictionary
	assert_true(
		missing_cache.has("gamepad_button_%d.png" % int(JOY_BUTTON_A)),
		"Missing joypad icon filename should be recorded in _missing_icon_cache.",
	)

	# Reset logged groups; a repeat call must skip AssetResolver.try_load() entirely.
	AssetResolver.reset_logged_groups()
	assert_null(_input_helper.call("get_event_icon", btn_a))
	assert_false(
		AssetResolver.has_logged_missing_group(&"ui_input_prompts"),
		"Repeated missing joypad icon lookup must not re-invoke AssetResolver.try_load().",
	)

	var key_space: InputEventKey = InputEventKey.new()
	key_space.physical_keycode = KEY_SPACE
	var key_result: Variant = _input_helper.call("get_event_icon", key_space)
	if key_result == null:
		assert_true(
			(
				missing_cache.has("keyboard_space.png")
				and missing_cache.has("keyboard_space_icon.png")
			),
			"All missing keyboard candidate filenames should be recorded in _missing_icon_cache.",
		)
		AssetResolver.reset_logged_groups()
		assert_null(_input_helper.call("get_event_icon", key_space))
		assert_false(
			AssetResolver.has_logged_missing_group(&"ui_input_prompts"),
			"Repeated missing keyboard icon lookup must not re-invoke AssetResolver.try_load().",
		)


## Verifies a missing earlier candidate still falls through to a later valid candidate.
func test_missing_earlier_candidate_resolves_later_candidate() -> void:
	var fallback_tex: ImageTexture = ImageTexture.new()
	var icon_cache: Dictionary = _input_helper.get("_icon_cache") as Dictionary
	var missing_cache: Dictionary = _input_helper.get("_missing_icon_cache") as Dictionary
	missing_cache["keyboard_space.png"] = true
	icon_cache["keyboard_space_icon.png"] = fallback_tex

	var key_space: InputEventKey = InputEventKey.new()
	key_space.physical_keycode = KEY_SPACE

	AssetResolver.reset_logged_groups()
	var resolved: Variant = _input_helper.call("get_event_icon", key_space)
	assert_same(
		resolved,
		fallback_tex,
		"get_event_icon() must skip cached-missing first candidate and return later valid icon.",
	)
	assert_false(
		AssetResolver.has_logged_missing_group(&"ui_input_prompts"),
		"Resolving via cached candidates must not call AssetResolver.try_load().",
	)


## Verifies clear_cache() resets both _icon_cache and _missing_icon_cache.
func test_clear_cache_resets_icon_caches() -> void:
	var icon_cache: Dictionary = _input_helper.get("_icon_cache") as Dictionary
	var missing_cache: Dictionary = _input_helper.get("_missing_icon_cache") as Dictionary
	icon_cache["keyboard_e.png"] = ImageTexture.new()
	missing_cache["gamepad_button_0.png"] = true

	_input_helper.call("clear_cache")

	assert_true(icon_cache.is_empty(), "clear_cache() must empty _icon_cache.")
	assert_true(missing_cache.is_empty(), "clear_cache() must empty _missing_icon_cache.")


## Verifies default and custom fallback values for missing and empty actions.
func test_get_action_key_label_missing_and_empty_action_fallbacks() -> void:
	var missing_action: StringName = &"test_input_helper_missing_action"
	if InputMap.has_action(missing_action):
		InputMap.erase_action(missing_action)

	assert_eq(
		str(_input_helper.call("get_action_key_label", missing_action)),
		"???",
		"Missing action with default fallback should return '???'."
	)
	assert_eq(
		str(_input_helper.call("get_action_key_label", missing_action, "E")),
		"E",
		"Missing action with custom fallback should return custom fallback."
	)
	assert_eq(
		str(_input_helper.call("get_action_key_label", missing_action, "")),
		"",
		"Missing action with empty fallback should return empty string."
	)

	var empty_action: StringName = &"test_input_helper_empty_action"
	if InputMap.has_action(empty_action):
		InputMap.erase_action(empty_action)
	InputMap.add_action(empty_action)

	assert_eq(
		str(_input_helper.call("get_action_key_label", empty_action)),
		"???",
		"Action with no events and default fallback should return '???'."
	)
	assert_eq(
		str(_input_helper.call("get_action_key_label", empty_action, "Left Click")),
		"Left Click",
		"Action with no events and custom fallback should return custom fallback."
	)
	InputMap.erase_action(empty_action)


## Verifies mouse button abbreviations returned by get_action_key_label().
func test_get_action_key_label_mouse_abbreviations() -> void:
	var action: StringName = &"test_input_helper_mouse_action"
	var cases: Array[Dictionary] = [
		{"button": MOUSE_BUTTON_LEFT, "expected": "LMB"},
		{"button": MOUSE_BUTTON_RIGHT, "expected": "RMB"},
		{"button": MOUSE_BUTTON_MIDDLE, "expected": "MMB"},
	]
	for entry: Dictionary in cases:
		if InputMap.has_action(action):
			InputMap.erase_action(action)
		InputMap.add_action(action)
		var mouse_ev: InputEventMouseButton = InputEventMouseButton.new()
		mouse_ev.button_index = entry["button"] as MouseButton
		InputMap.action_add_event(action, mouse_ev)
		assert_eq(
			str(_input_helper.call("get_action_key_label", action, "E")),
			str(entry["expected"]),
			"Mouse button should format to expected abbreviation."
		)
	if InputMap.has_action(action):
		InputMap.erase_action(action)


## Verifies joypad button and trigger labels returned by get_action_key_label().
func test_get_action_key_label_joypad_labels() -> void:
	var action: StringName = &"test_input_helper_joy_label"
	if InputMap.has_action(action):
		InputMap.erase_action(action)
	InputMap.add_action(action)

	var joy_btn: InputEventJoypadButton = InputEventJoypadButton.new()
	joy_btn.button_index = JOY_BUTTON_LEFT_SHOULDER
	InputMap.action_add_event(action, joy_btn)
	assert_eq(str(_input_helper.call("get_action_key_label", action, "E")), "LB")

	InputMap.action_erase_events(action)
	var joy_motion: InputEventJoypadMotion = InputEventJoypadMotion.new()
	joy_motion.axis = JOY_AXIS_TRIGGER_RIGHT
	joy_motion.axis_value = 1.0
	InputMap.action_add_event(action, joy_motion)
	assert_eq(str(_input_helper.call("get_action_key_label", action, "E")), "RT")

	InputMap.erase_action(action)


## Verifies simultaneous chord metadata joins keyboard and mouse parts with ' + '.
func test_get_action_key_label_simultaneous_chord() -> void:
	var action: StringName = &"test_input_helper_sim_chord"
	if InputMap.has_action(action):
		InputMap.erase_action(action)
	InputMap.add_action(action)

	var chord_ev: InputEventMouseButton = InputEventMouseButton.new()
	chord_ev.button_index = MOUSE_BUTTON_LEFT
	chord_ev.set_meta("chord_keys", [int(KEY_SHIFT), 100000 + int(MOUSE_BUTTON_LEFT)])
	InputMap.action_add_event(action, chord_ev)

	assert_eq(str(_input_helper.call("get_action_key_label", action, "E")), "Shift + LMB")
	InputMap.erase_action(action)


## Verifies keycode-only and physical-keycode InputEventKey bindings format cleanly.
func test_get_action_key_label_keycode_only_binding() -> void:
	var action: StringName = &"test_input_helper_keycode_only"
	if InputMap.has_action(action):
		InputMap.erase_action(action)
	InputMap.add_action(action)

	var keycode_ev: InputEventKey = InputEventKey.new()
	keycode_ev.physical_keycode = KEY_NONE
	keycode_ev.keycode = KEY_F
	InputMap.action_add_event(action, keycode_ev)
	assert_eq(
		str(_input_helper.call("get_action_key_label", action, "E")),
		"F",
		"Keycode-only binding without physical_keycode should format cleanly."
	)

	InputMap.action_erase_events(action)
	var physical_ev: InputEventKey = InputEventKey.new()
	physical_ev.physical_keycode = KEY_G
	physical_ev.keycode = KEY_NONE
	InputMap.action_add_event(action, physical_ev)
	assert_eq(
		str(_input_helper.call("get_action_key_label", action, "E")),
		"G",
		"Physical-keycode binding should strip '(Physical)' tag."
	)

	InputMap.erase_action(action)
