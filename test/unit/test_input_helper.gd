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


## Verifies joypad button and analog axis formatting and cached procedural icon badges.
func test_joypad_event_labels_and_procedural_icons() -> void:
	var prev_locale: String = TranslationServer.get_locale()
	TranslationServer.set_locale("en")

	var btn_a: InputEventJoypadButton = InputEventJoypadButton.new()
	btn_a.button_index = JOY_BUTTON_A
	assert_eq(str(_input_helper.call("format_event_label", btn_a)), "A")
	var icon_a: Variant = _input_helper.call("get_event_icon", btn_a)
	assert_not_null(icon_a, "Joypad button A must resolve to a procedural badge texture.")
	assert_true(icon_a is Texture2D, "Procedural joypad button badge must be a Texture2D.")
	var icon_a_cached: Variant = _input_helper.call("get_event_icon", btn_a)
	assert_same(icon_a, icon_a_cached, "Repeated joypad badge lookups must return cached texture.")

	var btn_lb: InputEventJoypadButton = InputEventJoypadButton.new()
	btn_lb.button_index = JOY_BUTTON_LEFT_SHOULDER
	assert_eq(str(_input_helper.call("format_event_label", btn_lb)), "LB")
	assert_true(
		_input_helper.call("get_event_icon", btn_lb) is Texture2D,
		"Shoulder button must resolve to a procedural Texture2D badge."
	)

	var trig_rt: InputEventJoypadMotion = InputEventJoypadMotion.new()
	trig_rt.axis = JOY_AXIS_TRIGGER_RIGHT
	trig_rt.axis_value = 1.0
	assert_eq(str(_input_helper.call("format_event_label", trig_rt)), "RT")
	var icon_rt: Variant = _input_helper.call("get_event_icon", trig_rt)
	assert_true(icon_rt is Texture2D, "Trigger axis must resolve to a procedural Texture2D badge.")
	assert_same(
		icon_rt,
		_input_helper.call("get_event_icon", trig_rt),
		"Repeated joypad axis badge lookups must return cached texture."
	)

	var stick_up: InputEventJoypadMotion = InputEventJoypadMotion.new()
	stick_up.axis = JOY_AXIS_LEFT_Y
	stick_up.axis_value = -1.0
	assert_eq(str(_input_helper.call("format_event_label", stick_up)), "L-Stick Up")
	assert_true(
		_input_helper.call("get_event_icon", stick_up) is Texture2D,
		"Stick axis must resolve to a procedural Texture2D badge."
	)

	TranslationServer.set_locale(prev_locale)


## Verifies active device tracking, joypad ID updates, and active_device_changed signal emission.
func test_active_device_tracking_and_signal() -> void:
	var recorded: Array[Array] = []
	var listener: Callable = func(device_type: int, joypad_id: int) -> void:
		recorded.append([device_type, joypad_id])
	Signal(_input_helper, &"active_device_changed").connect(listener)

	assert_false(
		bool(_input_helper.call(&"is_gamepad_active")),
		"Default active device should be KEYBOARD_MOUSE."
	)

	var small_motion: InputEventJoypadMotion = InputEventJoypadMotion.new()
	small_motion.device = 2
	small_motion.axis = JOY_AXIS_RIGHT_X
	small_motion.axis_value = 0.1
	_input_helper.call(&"_input", small_motion)
	assert_false(
		bool(_input_helper.call(&"is_gamepad_active")),
		"Sub-threshold joypad motion must not switch active device."
	)
	assert_eq(recorded.size(), 0)

	var joy_btn: InputEventJoypadButton = InputEventJoypadButton.new()
	joy_btn.device = 2
	joy_btn.button_index = JOY_BUTTON_A
	joy_btn.pressed = true
	_input_helper.call(&"_input", joy_btn)
	assert_true(
		bool(_input_helper.call(&"is_gamepad_active")),
		"Pressed joypad button must switch active device to GAMEPAD."
	)
	assert_eq(int(_input_helper.call(&"get_active_joypad_id")), 2)
	assert_eq(recorded.size(), 1)

	var key_ev: InputEventKey = InputEventKey.new()
	key_ev.physical_keycode = KEY_E
	key_ev.pressed = true
	_input_helper.call(&"_input", key_ev)
	assert_false(
		bool(_input_helper.call(&"is_gamepad_active")),
		"Pressed key must switch active device back to KEYBOARD_MOUSE."
	)
	assert_eq(recorded.size(), 2)

	var strong_motion: InputEventJoypadMotion = InputEventJoypadMotion.new()
	strong_motion.device = 1
	strong_motion.axis = JOY_AXIS_LEFT_X
	strong_motion.axis_value = 0.8
	_input_helper.call(&"_input", strong_motion)
	assert_true(bool(_input_helper.call(&"is_gamepad_active")))
	assert_eq(int(_input_helper.call(&"get_active_joypad_id")), 1)
	assert_eq(recorded.size(), 3)

	var mouse_btn: InputEventMouseButton = InputEventMouseButton.new()
	mouse_btn.button_index = MOUSE_BUTTON_LEFT
	mouse_btn.pressed = true
	_input_helper.call(&"_input", mouse_btn)
	assert_false(bool(_input_helper.call(&"is_gamepad_active")))
	assert_eq(recorded.size(), 4)

	Signal(_input_helper, &"active_device_changed").disconnect(listener)


## Verifies get_primary_action_event() and get_action_key_label() follow the active input device.
func test_get_primary_action_event_switches_by_device() -> void:
	var action: StringName = &"test_input_helper_device_select"
	if InputMap.has_action(action):
		InputMap.erase_action(action)
	InputMap.add_action(action)

	var key_ev: InputEventKey = InputEventKey.new()
	key_ev.physical_keycode = KEY_E
	var joy_ev: InputEventJoypadButton = InputEventJoypadButton.new()
	joy_ev.button_index = JOY_BUTTON_X
	InputMap.action_add_event(action, key_ev)
	InputMap.action_add_event(action, joy_ev)

	assert_eq(_input_helper.call(&"get_primary_action_event", action), key_ev)
	assert_eq(str(_input_helper.call(&"get_action_key_label", action)), "E")

	var press_pad: InputEventJoypadButton = InputEventJoypadButton.new()
	press_pad.button_index = JOY_BUTTON_A
	press_pad.pressed = true
	_input_helper.call(&"_input", press_pad)

	assert_eq(_input_helper.call(&"get_primary_action_event", action), joy_ev)
	assert_eq(str(_input_helper.call(&"get_action_key_label", action)), "X")

	InputMap.erase_action(action)


## Verifies joypad button and axis labels localize across en, es, and ru locales.
func test_joypad_labels_localized_en_es_ru() -> void:
	var prev_locale: String = TranslationServer.get_locale()

	var dpad_up: InputEventJoypadButton = InputEventJoypadButton.new()
	dpad_up.button_index = JOY_BUTTON_DPAD_UP
	var start_btn: InputEventJoypadButton = InputEventJoypadButton.new()
	start_btn.button_index = JOY_BUTTON_START
	var r_stick_left: InputEventJoypadMotion = InputEventJoypadMotion.new()
	r_stick_left.axis = JOY_AXIS_RIGHT_X
	r_stick_left.axis_value = -1.0

	TranslationServer.set_locale("en")
	assert_eq(str(_input_helper.call(&"format_event_label", dpad_up)), "D-Pad Up")
	assert_eq(str(_input_helper.call(&"format_event_label", start_btn)), "Start")
	assert_eq(str(_input_helper.call(&"format_event_label", r_stick_left)), "R-Stick Left")

	TranslationServer.set_locale("es")
	assert_eq(str(_input_helper.call(&"format_event_label", dpad_up)), "Cruceta arriba")
	assert_eq(str(_input_helper.call(&"format_event_label", start_btn)), "Inicio")
	assert_eq(str(_input_helper.call(&"format_event_label", r_stick_left)), "Stick der. izquierda")

	TranslationServer.set_locale("ru")
	assert_eq(str(_input_helper.call(&"format_event_label", dpad_up)), "Крестовина вверх")
	assert_eq(str(_input_helper.call(&"format_event_label", start_btn)), "Старт")
	assert_eq(str(_input_helper.call(&"format_event_label", r_stick_left)), "Правый стик влево")

	TranslationServer.set_locale(prev_locale)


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


## Verifies PickupPromptHelper refreshes icon and label dynamically on active_device_changed.
func test_pickup_prompt_helper_switches_on_device_change() -> void:
	var host: Node3D = Node3D.new()
	var lbl: Label3D = Label3D.new()
	var icon: Sprite3D = Sprite3D.new()
	host.add_child(lbl)
	host.add_child(icon)
	add_child_autofree(host)

	var helper: PickupPromptHelper = PickupPromptHelper.new()
	helper.use_legacy_3d_prompt = true
	helper.setup(host, lbl, icon)

	InputHelper.call(&"set_active_device", 0, 0)
	helper.show_focused(lbl, icon)
	var kb_text: String = lbl.text

	InputHelper.call(&"set_active_device", 1, 0)
	assert_not_null(icon.texture, "Switching to gamepad must populate procedural badge texture.")
	assert_true(icon.visible, "Gamepad badge Sprite3D must become visible while focused.")
	assert_eq(lbl.text, "Press    to grab", "Prompt text should reserve icon space for gamepad.")

	InputHelper.call(&"set_active_device", 0, 0)
	assert_eq(lbl.text, kb_text, "Switching back to keyboard must restore keyboard prompt text.")

	helper.teardown()


## Verifies repeated missing joypad and keyboard icon lookups populate _missing_icon_cache.
func test_missing_icons_are_negatively_cached() -> void:
	var btn_a: InputEventJoypadButton = InputEventJoypadButton.new()
	btn_a.button_index = JOY_BUTTON_A
	var joy_candidates_var: Variant = _input_helper.call("get_gamepad_icon_candidates", btn_a)
	var joy_candidates: Array = joy_candidates_var if joy_candidates_var is Array else []
	assert_gt(joy_candidates.size(), 0, "Joypad button A should produce candidate icon paths.")

	var first_joy_icon: Variant = _input_helper.call("get_event_icon", btn_a)
	assert_not_null(
		first_joy_icon,
		"Joypad button A should fall back to a procedural badge when disk sprites are missing.",
	)
	var missing_cache: Dictionary = _input_helper.get("_missing_icon_cache") as Dictionary
	for candidate_path: Variant in joy_candidates:
		assert_true(
			missing_cache.has(str(candidate_path)),
			"Missing joypad icon path should be recorded in _missing_icon_cache.",
		)

	# Reset logged groups; a repeat call must skip AssetResolver.try_load() entirely.
	AssetResolver.reset_logged_groups()
	assert_same(
		_input_helper.call("get_event_icon", btn_a),
		first_joy_icon,
		"Repeated joypad icon lookup should return the cached procedural badge.",
	)
	assert_false(
		AssetResolver.has_logged_missing_group(&"ui_input_prompts"),
		"Repeated missing joypad icon lookup must not re-invoke AssetResolver.try_load().",
	)

	var key_space: InputEventKey = InputEventKey.new()
	key_space.physical_keycode = KEY_SPACE
	var key_result: Variant = _input_helper.call("get_event_icon", key_space)
	if key_result == null:
		var icon_base: String = str(_input_helper.get("ICON_BASE_PATH"))
		assert_true(
			(
				missing_cache.has(icon_base + "keyboard_space.png")
				and missing_cache.has(icon_base + "keyboard_space_icon.png")
			),
			"All missing keyboard candidate paths should be recorded in _missing_icon_cache.",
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
	var icon_base: String = str(_input_helper.get("ICON_BASE_PATH"))
	var icon_cache: Dictionary = _input_helper.get("_icon_cache") as Dictionary
	var missing_cache: Dictionary = _input_helper.get("_missing_icon_cache") as Dictionary
	missing_cache[icon_base + "keyboard_space.png"] = true
	icon_cache[icon_base + "keyboard_space_icon.png"] = fallback_tex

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
	var icon_base: String = str(_input_helper.get("ICON_BASE_PATH"))
	var icon_cache: Dictionary = _input_helper.get("_icon_cache") as Dictionary
	var missing_cache: Dictionary = _input_helper.get("_missing_icon_cache") as Dictionary
	icon_cache[icon_base + "keyboard_e.png"] = ImageTexture.new()
	missing_cache[icon_base + "keyboard_space.png"] = true

	_input_helper.call("clear_cache")

	assert_true(icon_cache.is_empty(), "clear_cache() must empty _icon_cache.")
	assert_true(missing_cache.is_empty(), "clear_cache() must empty _missing_icon_cache.")


## Verifies controller family classification for Xbox, PlayStation, Nintendo, and unknown devices.
func test_classify_controller_name_families() -> void:
	assert_eq(
		str(_input_helper.call("classify_controller_name", "Xbox Wireless Controller")), "xbox"
	)
	assert_eq(str(_input_helper.call("classify_controller_name", "XInput Gamepad")), "xbox")
	assert_eq(
		str(_input_helper.call("classify_controller_name", "Sony DualSense Wireless Controller")),
		"playstation"
	)
	assert_eq(str(_input_helper.call("classify_controller_name", "PS4 Controller")), "playstation")
	assert_eq(
		str(_input_helper.call("classify_controller_name", "Nintendo Switch Pro Controller")),
		"nintendo"
	)
	assert_eq(str(_input_helper.call("classify_controller_name", "Joy-Con (L/R)")), "nintendo")
	assert_eq(str(_input_helper.call("classify_controller_name", "Unknown USB Gamepad")), "generic")
	assert_eq(str(_input_helper.call("classify_controller_name", "")), "generic")


## Verifies controller_family_changed emits only when the active family changes.
func test_controller_family_changed_signal() -> void:
	var received: Array[String] = []
	Signal(_input_helper, &"controller_family_changed").connect(
		func(fam: String) -> void: received.append(fam)
	)

	_input_helper.call("set_controller_family", "xbox")
	assert_eq(str(_input_helper.call("get_controller_family")), "xbox")
	assert_eq(received, ["xbox"])

	_input_helper.call("set_controller_family", "xbox")
	assert_eq(received.size(), 1, "Setting the same family must not re-emit signal.")

	_input_helper.call("set_controller_family", "playstation")
	assert_eq(str(_input_helper.call("get_controller_family")), "playstation")
	assert_eq(received, ["xbox", "playstation"])

	_input_helper.call("set_controller_family", "unrecognized_vendor")
	assert_eq(str(_input_helper.call("get_controller_family")), "generic")
	assert_eq(received, ["xbox", "playstation", "generic"])


## Verifies device-matched icon candidate ordering, cached texture lookup, and procedural fallback.
func test_gamepad_icon_candidates_cached_lookup_and_fallback() -> void:
	var btn_a: InputEventJoypadButton = InputEventJoypadButton.new()
	btn_a.button_index = JOY_BUTTON_A

	_input_helper.call("set_controller_family", "playstation")
	var ps_candidates_var: Variant = _input_helper.call("get_gamepad_icon_candidates", btn_a)
	var ps_candidates: Array = ps_candidates_var if ps_candidates_var is Array else []
	assert_gt(ps_candidates.size(), 2, "Should include PlayStation and Generic fallback paths.")
	assert_true(
		str(ps_candidates[0]).contains("PlayStation Series/Default/playstation_button"),
		"First PlayStation candidate should target PlayStation Series directory."
	)
	assert_true(
		str(ps_candidates[ps_candidates.size() - 1]).contains("Generic/Default/generic_button"),
		"Trailing candidates should fall back to Generic directory."
	)

	# Without Kenney assets on disk, get_event_icon falls back to a procedural ImageTexture badge.
	# With Kenney assets installed locally, it loads the real Texture2D from the pack.
	var has_ps_asset: bool = ResourceLoader.exists(str(ps_candidates[0]))
	var initial_ps_icon: Variant = _input_helper.call("get_event_icon", btn_a)
	if has_ps_asset:
		assert_true(
			initial_ps_icon is Texture2D,
			"Installed Kenney assets should resolve to a Texture2D icon."
		)
	else:
		assert_true(
			initial_ps_icon is ImageTexture,
			"Missing Kenney assets should fall back to a procedural ImageTexture badge."
		)

	# Seeding _icon_cache verifies cached Texture2D lookup for the active family takes precedence.
	var img: Image = Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
	var ps_tex: ImageTexture = ImageTexture.create_from_image(img)
	var cache_var: Variant = _input_helper.get("_icon_cache")
	var cache: Dictionary = cache_var if cache_var is Dictionary else {}
	var prev_ps_cached: Variant = cache.get(str(ps_candidates[0]), null)
	cache[str(ps_candidates[0])] = ps_tex

	var resolved: Variant = _input_helper.call("get_event_icon", btn_a)
	assert_eq(resolved, ps_tex, "Cached PlayStation texture should be returned for button A.")

	# Switching to Xbox must never return the cached PlayStation texture.
	_input_helper.call("set_controller_family", "xbox")
	var xbox_candidates_var: Variant = _input_helper.call("get_gamepad_icon_candidates", btn_a)
	var xbox_candidates: Array = xbox_candidates_var if xbox_candidates_var is Array else []
	var has_xbox_asset: bool = (
		not xbox_candidates.is_empty() and ResourceLoader.exists(str(xbox_candidates[0]))
	)
	var xbox_icon: Variant = _input_helper.call("get_event_icon", btn_a)
	assert_ne(
		xbox_icon,
		ps_tex,
		"Switching to Xbox family must not return the cached PlayStation texture."
	)
	if not has_xbox_asset and not has_ps_asset:
		assert_eq(
			xbox_icon,
			initial_ps_icon,
			"Uncached Xbox family should fall back to cached procedural badge rather than PS texture."
		)

	# Caching a generic fallback texture verifies fallback resolution when family asset is absent.
	var generic_path: String = str(xbox_candidates[xbox_candidates.size() - 1])
	var generic_tex: ImageTexture = ImageTexture.create_from_image(img)
	var prev_generic_cached: Variant = cache.get(generic_path, null)
	cache[generic_path] = generic_tex
	if has_xbox_asset:
		assert_true(
			_input_helper.call("get_event_icon", btn_a) is Texture2D,
			"Installed Xbox asset should resolve to a Texture2D icon."
		)
	else:
		assert_eq(
			_input_helper.call("get_event_icon", btn_a),
			generic_tex,
			"Should fall back to Generic icon when family-specific asset is absent."
		)

	# Restore modified cache entries so other tests stay isolated.
	if prev_ps_cached == null:
		cache.erase(str(ps_candidates[0]))
	else:
		cache[str(ps_candidates[0])] = prev_ps_cached
	if prev_generic_cached == null:
		cache.erase(generic_path)
	else:
		cache[generic_path] = prev_generic_cached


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
