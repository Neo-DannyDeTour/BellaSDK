class_name TestGestureInputManager
extends GutTest
## GUT test suite verifying gesture input buffering and frame triggering states.

## Node instance for the gesture input manager under test.
var input_manager: Node = null


## Pre-test setup instantiating manager and configuring test input action map.
func before_each() -> void:
	print("TestGestureInputManager: before_each() setup.")
	var script: GDScript = load("res://core/gesture_input_manager.gd") as GDScript
	var raw_manager: Object = script.new()
	if raw_manager is Node:
		input_manager = raw_manager
		add_child_autofree(input_manager)

	if InputMap.has_action(&"test_action"):
		InputMap.erase_action(&"test_action")
	InputMap.add_action(&"test_action")


## Verifies that a fresh buffered action is consumed and purged from the buffer.
func test_consume_buffered_action() -> void:
	print("TestGestureInputManager: test_consume_buffered_action() called.")
	assert_not_null(input_manager, "Input manager node must be valid.")

	var now: float = Time.get_ticks_msec() / 1000.0
	var buffer_var: Variant = input_manager.get("_input_buffer")
	var buffer: Dictionary = buffer_var if buffer_var is Dictionary else {}
	buffer[&"test_action"] = now

	var consumed_var: Variant = input_manager.call("consume_buffered_action", &"test_action")
	var consumed: bool = consumed_var if consumed_var is bool else false
	assert_true(consumed, "Should successfully consume a buffered action.")

	var check_var: Variant = input_manager.get("_input_buffer")
	var buffer_check: Dictionary = check_var if check_var is Dictionary else {}
	var has_key: bool = buffer_check.has(&"test_action")
	assert_false(has_key, "Action should be removed from buffer.")


## Verifies that an expired action timestamp fails consumption and gets cleared.
func test_consume_expired_buffered_action() -> void:
	print("TestGestureInputManager: test_consume_expired_buffered_action() called.")
	assert_not_null(input_manager, "Input manager node must be valid.")

	var now: float = Time.get_ticks_msec() / 1000.0
	var duration_val: Variant = input_manager.get("BUFFER_DURATION")
	var buffer_duration: float = duration_val if duration_val is float else 0.2

	var buffer_var: Variant = input_manager.get("_input_buffer")
	var buffer: Dictionary = buffer_var if buffer_var is Dictionary else {}
	buffer[&"test_action"] = now - (buffer_duration + 0.1)

	var consumed_var: Variant = input_manager.call("consume_buffered_action", &"test_action")
	var consumed: bool = consumed_var if consumed_var is bool else false
	assert_false(consumed, "Should not consume an expired buffered action.")

	var check_var: Variant = input_manager.get("_input_buffer")
	var buffer_check: Dictionary = check_var if check_var is Dictionary else {}
	var has_key: bool = buffer_check.has(&"test_action")
	assert_false(has_key, "Expired action should be removed from buffer.")


## Verifies that an action triggered in the current physics frame reports true.
func test_is_action_just_triggered() -> void:
	print("TestGestureInputManager: test_is_action_just_triggered() called.")
	assert_not_null(input_manager, "Input manager node must be valid.")

	var current_frame: int = Engine.get_physics_frames()
	var triggered_var: Variant = input_manager.get("_triggered_actions_frame")
	var triggered_dict: Dictionary = triggered_var if triggered_var is Dictionary else {}
	triggered_dict[&"test_action"] = current_frame

	var result_var: Variant = input_manager.call("is_action_just_triggered", &"test_action")
	var is_triggered: bool = result_var if result_var is bool else false
	assert_true(is_triggered, "Should return true for action triggered this frame.")


## Verifies that an action released in the current physics frame reports true.
func test_is_action_just_released() -> void:
	print("TestGestureInputManager: test_is_action_just_released() called.")
	assert_not_null(input_manager, "Input manager node must be valid.")

	var current_frame: int = Engine.get_physics_frames()
	var released_var: Variant = input_manager.get("_released_actions_frame")
	var released_dict: Dictionary = released_var if released_var is Dictionary else {}
	released_dict[&"test_action"] = current_frame

	var result_var: Variant = input_manager.call("is_action_just_released", &"test_action")
	var is_released: bool = result_var if result_var is bool else false
	assert_true(is_released, "Should return true for action released this frame.")


## Cleans up temporary test actions added to [InputMap] during tests.
func after_each() -> void:
	var temp_actions: Array[StringName] = [
		&"test_action",
		&"test_single_tap",
		&"test_hold",
		&"test_chord",
		&"test_ordered_chord",
		&"test_remap_action",
		&"test_joy_btn",
		&"test_joy_axis",
		&"test_joy_chord",
		&"test_joy_ordered_chord",
		&"ui_test_ignored",
	]
	for action: StringName in temp_actions:
		if InputMap.has_action(action):
			InputMap.erase_action(action)


## Creates a key [InputEventKey] with matching physical and logical keycodes.
func _make_key_event(key: Key, pressed: bool, phys_key: Key = KEY_NONE) -> InputEventKey:
	var ev: InputEventKey = InputEventKey.new()
	ev.keycode = key
	ev.physical_keycode = phys_key if phys_key != KEY_NONE else key
	ev.pressed = pressed
	return ev


## Creates a mouse button [InputEventMouseButton].
func _make_mouse_event(button: MouseButton, pressed: bool) -> InputEventMouseButton:
	var ev: InputEventMouseButton = InputEventMouseButton.new()
	ev.button_index = button
	ev.pressed = pressed
	return ev


## Creates a joypad button [InputEventJoypadButton].
func _make_joy_button_event(button: JoyButton, pressed: bool) -> InputEventJoypadButton:
	var ev: InputEventJoypadButton = InputEventJoypadButton.new()
	ev.button_index = button
	ev.pressed = pressed
	return ev


## Creates a joypad motion [InputEventJoypadMotion].
func _make_joy_motion_event(axis: JoyAxis, value: float) -> InputEventJoypadMotion:
	var ev: InputEventJoypadMotion = InputEventJoypadMotion.new()
	ev.axis = axis
	ev.axis_value = value
	return ev


## Verifies rebuild_binding_cache() indexes non-ui_ actions and all chord keys while skipping ui_*.
func test_rebuild_binding_cache_indexes_non_ui_actions() -> void:
	assert_not_null(input_manager, "Input manager node must be valid.")

	InputMap.add_action(&"ui_test_ignored")
	InputMap.action_add_event(&"ui_test_ignored", _make_key_event(KEY_F12, true))

	InputMap.add_action(&"test_single_tap")
	InputMap.action_add_event(&"test_single_tap", _make_key_event(KEY_J, true))

	InputMap.add_action(&"test_ordered_chord")
	var chord_ev: InputEventKey = _make_key_event(KEY_1, true)
	chord_ev.set_meta("gesture", "ordered_chord")
	chord_ev.set_meta("chord_keys", [KEY_QUOTELEFT, KEY_1])
	InputMap.action_add_event(&"test_ordered_chord", chord_ev)

	input_manager.call("rebuild_binding_cache")

	var by_action_var: Variant = input_manager.get("_bindings_by_action")
	var by_action: Dictionary = by_action_var if by_action_var is Dictionary else {}
	assert_false(by_action.has(&"ui_test_ignored"), "ui_* actions must be excluded from cache.")
	assert_true(by_action.has(&"test_single_tap"), "Standard action must be indexed by action.")
	assert_true(by_action.has(&"test_ordered_chord"), "Ordered chord must be indexed by action.")

	var by_event_var: Variant = input_manager.get("_bindings_by_event_id")
	var by_event: Dictionary = by_event_var if by_event_var is Dictionary else {}
	assert_true(by_event.has(KEY_J), "Standard key must be indexed under its event_id.")
	assert_true(by_event.has(KEY_QUOTELEFT), "Ordered chord modifier must be indexed.")
	assert_true(by_event.has(KEY_1), "Ordered chord trigger key must be indexed.")


## Verifies cached O(1) _input() and polling for primary key and secondary mouse slots.
func test_cached_single_tap_and_polling() -> void:
	assert_not_null(input_manager, "Input manager node must be valid.")

	InputMap.add_action(&"test_single_tap")
	InputMap.action_add_event(&"test_single_tap", _make_key_event(KEY_J, true))
	InputMap.action_add_event(&"test_single_tap", _make_mouse_event(MOUSE_BUTTON_RIGHT, true))
	input_manager.call("rebuild_binding_cache")

	var triggered: Array[String] = []
	Signal(input_manager, &"action_triggered").connect(
		func(action: String, gesture: String) -> void: triggered.append("%s:%s" % [action, gesture])
	)

	input_manager.call("_input", _make_key_event(KEY_J, true))
	assert_true(
		triggered.has("test_single_tap:single_tap"), "Primary key press should dispatch single_tap."
	)
	assert_true(
		bool(input_manager.call("is_action_active", &"test_single_tap")),
		"is_action_active should be true while primary key is held."
	)
	assert_true(
		bool(input_manager.call("is_action_pressed", &"test_single_tap")),
		"is_action_pressed should be true while primary key is held."
	)

	input_manager.call("_input", _make_key_event(KEY_J, false))
	assert_false(
		bool(input_manager.call("is_action_active", &"test_single_tap")),
		"is_action_active should be false after release."
	)
	assert_false(
		bool(input_manager.call("is_action_pressed", &"test_single_tap")),
		"is_action_pressed should be false after release."
	)

	input_manager.call("_input", _make_mouse_event(MOUSE_BUTTON_RIGHT, true))
	assert_true(
		bool(input_manager.call("is_action_pressed", &"test_single_tap")),
		"Secondary mouse binding should report pressed."
	)
	input_manager.call("_input", _make_mouse_event(MOUSE_BUTTON_RIGHT, false))
	assert_false(
		bool(input_manager.call("is_action_pressed", &"test_single_tap")),
		"Secondary mouse binding should report released."
	)


## Verifies hold gestures (such as weapon_inspect) preserve threshold behavior with the cache.
func test_cached_hold_gesture_behavior() -> void:
	assert_not_null(input_manager, "Input manager node must be valid.")

	InputMap.add_action(&"test_hold")
	var hold_ev: InputEventKey = _make_key_event(KEY_K, true)
	hold_ev.set_meta("gesture", "hold")
	InputMap.action_add_event(&"test_hold", hold_ev)
	input_manager.call("rebuild_binding_cache")

	var triggered: Array[String] = []
	Signal(input_manager, &"action_triggered").connect(
		func(action: String, gesture: String) -> void: triggered.append("%s:%s" % [action, gesture])
	)

	input_manager.call("_input", _make_key_event(KEY_K, true))
	assert_false(
		triggered.has("test_hold:hold"), "Hold gesture must not trigger immediately on press."
	)

	input_manager.call("_process", 0.50)
	assert_true(
		triggered.has("test_hold:hold"),
		"Hold gesture should trigger after exceeding HOLD_THRESHOLD."
	)
	input_manager.call("_input", _make_key_event(KEY_K, false))


## Verifies ordered chords and deduplication when physical_keycode and keycode both match a chord.
func test_cached_ordered_chord_and_deduplication() -> void:
	assert_not_null(input_manager, "Input manager node must be valid.")

	InputMap.add_action(&"test_ordered_chord")
	var chord_ev: InputEventKey = _make_key_event(KEY_9, true)
	chord_ev.set_meta("gesture", "ordered_chord")
	chord_ev.set_meta("chord_keys", [KEY_QUOTELEFT, KEY_9])
	InputMap.action_add_event(&"test_ordered_chord", chord_ev)
	input_manager.call("rebuild_binding_cache")

	var triggered_chords: Array[String] = []
	var count_cb: Callable = func(action: String, gesture: String) -> void:
		if action == "test_ordered_chord" and gesture == "ordered_chord":
			triggered_chords.append(action)
	Signal(input_manager, &"action_triggered").connect(count_cb)

	# Pressing trigger key without modifier must not fire ordered chord.
	input_manager.call("_input", _make_key_event(KEY_9, true))
	input_manager.call("_input", _make_key_event(KEY_9, false))
	assert_eq(triggered_chords.size(), 0, "Ordered chord must not trigger without modifier held.")

	# Hold modifier then press trigger with distinct physical/logical IDs both in chord_keys.
	input_manager.call("_input", _make_key_event(KEY_QUOTELEFT, true))
	var dual_id_event: InputEventKey = _make_key_event(KEY_9, true, KEY_QUOTELEFT)
	var event_ids_var: Variant = input_manager.call("_get_event_ids", dual_id_event)
	var event_ids: Array[int] = []
	if event_ids_var is Array:
		for eid: Variant in event_ids_var:
			if eid is int:
				event_ids.append(eid)
	var input_id: int = int(input_manager.call("_get_unique_event_id", dual_id_event))
	var matches_var: Variant = input_manager.call("_get_bindings_for_event", input_id, event_ids)
	var matched_chord_entries: int = 0
	if matches_var is Array:
		for raw_entry: Variant in matches_var:
			if raw_entry is Object:
				var entry_obj: Object = raw_entry
				if entry_obj.get("action") == &"test_ordered_chord":
					matched_chord_entries += 1
	assert_eq(
		matched_chord_entries,
		1,
		"Distinct physical/logical keycodes matching the same chord must be deduplicated."
	)

	input_manager.call("_input", _make_key_event(KEY_9, true))
	assert_eq(
		triggered_chords.size(), 1, "Ordered chord should trigger once when modifier is held."
	)
	assert_true(
		bool(input_manager.call("is_action_active", &"test_ordered_chord")),
		"Ordered chord should report active while both keys are held."
	)

	input_manager.call("_input", _make_key_event(KEY_9, false))
	input_manager.call("_input", _make_key_event(KEY_QUOTELEFT, false))


## Verifies cache invalidation after remapping, clearing a slot, and rebuilding defaults.
func test_cache_invalidation_on_remap_clear_and_reset() -> void:
	assert_not_null(input_manager, "Input manager node must be valid.")

	InputMap.add_action(&"test_remap_action")
	InputMap.action_add_event(&"test_remap_action", _make_key_event(KEY_J, true))
	input_manager.call("rebuild_binding_cache")

	# Remap primary slot from KEY_J to KEY_L and add secondary slot KEY_M.
	InputMap.action_erase_events(&"test_remap_action")
	InputMap.action_add_event(&"test_remap_action", _make_key_event(KEY_L, true))
	InputMap.action_add_event(&"test_remap_action", _make_key_event(KEY_M, true))
	input_manager.call("rebuild_binding_cache")

	input_manager.call("_input", _make_key_event(KEY_J, true))
	assert_false(
		bool(input_manager.call("is_action_pressed", &"test_remap_action")),
		"Old primary key must not activate action after remap."
	)
	input_manager.call("_input", _make_key_event(KEY_J, false))

	input_manager.call("_input", _make_key_event(KEY_L, true))
	assert_true(
		bool(input_manager.call("is_action_pressed", &"test_remap_action")),
		"Remapped primary key must activate action immediately."
	)
	input_manager.call("_input", _make_key_event(KEY_L, false))

	input_manager.call("_input", _make_key_event(KEY_M, true))
	assert_true(
		bool(input_manager.call("is_action_pressed", &"test_remap_action")),
		"Remapped secondary key must activate action immediately."
	)
	input_manager.call("_input", _make_key_event(KEY_M, false))

	# Clear primary slot (leaving only KEY_M).
	InputMap.action_erase_events(&"test_remap_action")
	InputMap.action_add_event(&"test_remap_action", _make_key_event(KEY_M, true))
	input_manager.call("rebuild_binding_cache")

	input_manager.call("_input", _make_key_event(KEY_L, true))
	assert_false(
		bool(input_manager.call("is_action_pressed", &"test_remap_action")),
		"Cleared slot key must no longer activate action."
	)
	input_manager.call("_input", _make_key_event(KEY_L, false))


## Microbenchmark verifying O(1) cached lookup correctness and recording 1,000-op timings.
func test_cached_lookup_benchmark() -> void:
	assert_not_null(input_manager, "Input manager node must be valid.")

	InputMap.add_action(&"test_single_tap")
	InputMap.action_add_event(&"test_single_tap", _make_key_event(KEY_J, true))
	input_manager.call("rebuild_binding_cache")

	var press_ev: InputEventKey = _make_key_event(KEY_J, true)
	var release_ev: InputEventKey = _make_key_event(KEY_J, false)

	var t0: int = Time.get_ticks_usec()
	for _i: int in range(500):
		input_manager.call("_input", press_ev)
		input_manager.call("_input", release_ev)
	var t1: int = Time.get_ticks_usec()
	var input_ms: float = float(t1 - t0) / 1000.0

	input_manager.call("_input", press_ev)
	var active_count: int = 0
	var t2: int = Time.get_ticks_usec()
	for _i: int in range(500):
		if bool(input_manager.call("is_action_active", &"test_single_tap")):
			active_count += 1
		if bool(input_manager.call("is_action_pressed", &"test_single_tap")):
			active_count += 1
	var t3: int = Time.get_ticks_usec()
	var poll_ms: float = float(t3 - t2) / 1000.0
	input_manager.call("_input", release_ev)

	print(
		(
			"TestGestureInputManager Benchmark: 1000_events=%.3fms 1000_polls=%.3fms"
			% [input_ms, poll_ms]
		)
	)
	assert_eq(active_count, 1000, "All 1,000 cached polls while held should return true.")
	assert_false(
		bool(input_manager.call("is_action_active", &"test_single_tap")),
		"Action should be inactive after final release."
	)


## Verifies joypad button press, release, hold, and double-tap gesture detection.
func test_joypad_button_press_release_and_hold() -> void:
	assert_not_null(input_manager, "Input manager node must be valid.")

	InputMap.add_action(&"test_joy_btn")
	InputMap.action_add_event(&"test_joy_btn", _make_joy_button_event(JOY_BUTTON_A, true))
	InputMap.add_action(&"test_hold")
	var hold_ev: InputEventJoypadButton = _make_joy_button_event(JOY_BUTTON_X, true)
	hold_ev.set_meta("gesture", "hold")
	InputMap.action_add_event(&"test_hold", hold_ev)
	input_manager.call("rebuild_binding_cache")

	var triggered: Array[String] = []
	Signal(input_manager, &"action_triggered").connect(
		func(action: String, gesture: String) -> void: triggered.append("%s:%s" % [action, gesture])
	)

	input_manager.call("_input", _make_joy_button_event(JOY_BUTTON_A, true))
	assert_true(
		triggered.has("test_joy_btn:single_tap"), "Joypad button press should dispatch single_tap."
	)
	assert_true(
		bool(input_manager.call("is_action_pressed", &"test_joy_btn")),
		"Joypad button should report pressed while held."
	)

	input_manager.call("_input", _make_joy_button_event(JOY_BUTTON_A, false))
	assert_false(
		bool(input_manager.call("is_action_pressed", &"test_joy_btn")),
		"Joypad button should report released after release."
	)
	assert_true(
		bool(input_manager.call("is_action_just_released", &"test_joy_btn")),
		"Joypad button release should register just_released."
	)

	input_manager.call("_input", _make_joy_button_event(JOY_BUTTON_X, true))
	assert_false(
		triggered.has("test_hold:hold"), "Joypad hold must not trigger immediately on press."
	)
	input_manager.call("_process", 0.50)
	assert_true(
		triggered.has("test_hold:hold"),
		"Joypad hold should trigger after exceeding HOLD_THRESHOLD."
	)
	input_manager.call("_input", _make_joy_button_event(JOY_BUTTON_X, false))


## Verifies joypad analog axis deadzone activation (0.5) and release hysteresis (0.35).
func test_joypad_axis_deadzone_and_hysteresis() -> void:
	assert_not_null(input_manager, "Input manager node must be valid.")

	InputMap.add_action(&"test_joy_axis")
	InputMap.action_add_event(&"test_joy_axis", _make_joy_motion_event(JOY_AXIS_TRIGGER_RIGHT, 1.0))
	input_manager.call("rebuild_binding_cache")

	var triggered: Array[String] = []
	Signal(input_manager, &"action_triggered").connect(
		func(action: String, gesture: String) -> void:
			if action == "test_joy_axis":
				triggered.append("%s:%s" % [action, gesture])
	)

	# Below activation threshold (0.5) must be ignored.
	input_manager.call("_input", _make_joy_motion_event(JOY_AXIS_TRIGGER_RIGHT, 0.45))
	assert_eq(triggered.size(), 0, "Stick/trigger drift below 0.5 must not trigger action.")
	assert_false(bool(input_manager.call("is_action_pressed", &"test_joy_axis")))

	# Crossing activation threshold (>= 0.5) triggers press.
	input_manager.call("_input", _make_joy_motion_event(JOY_AXIS_TRIGGER_RIGHT, 0.65))
	assert_eq(triggered.size(), 1, "Trigger crossing 0.5 should dispatch single_tap once.")
	assert_true(bool(input_manager.call("is_action_pressed", &"test_joy_axis")))

	# Hysteresis zone (0.40 >= 0.35) must remain pressed without re-triggering.
	input_manager.call("_input", _make_joy_motion_event(JOY_AXIS_TRIGGER_RIGHT, 0.40))
	assert_eq(triggered.size(), 1, "Jitter in hysteresis band must not re-trigger.")
	assert_true(
		bool(input_manager.call("is_action_pressed", &"test_joy_axis")),
		"Axis must stay pressed above release threshold 0.35."
	)

	# Dropping below release threshold (< 0.35) releases cleanly.
	input_manager.call("_input", _make_joy_motion_event(JOY_AXIS_TRIGGER_RIGHT, 0.20))
	assert_false(
		bool(input_manager.call("is_action_pressed", &"test_joy_axis")),
		"Axis below 0.35 must release."
	)
	assert_true(
		bool(input_manager.call("is_action_just_released", &"test_joy_axis")),
		"Axis release below 0.35 must register just_released."
	)


## Verifies joypad button + analog trigger ordered chord matching and release.
func test_joypad_chord_matching() -> void:
	assert_not_null(input_manager, "Input manager node must be valid.")

	var lb_id: int = InputEventCodec.JOYPAD_BUTTON_ID_OFFSET + int(JOY_BUTTON_LEFT_SHOULDER)
	var rt_id: int = InputEventCodec.encode_joypad_axis_id(JOY_AXIS_TRIGGER_RIGHT, 1.0)

	InputMap.add_action(&"test_joy_ordered_chord")
	var chord_ev: InputEventJoypadMotion = _make_joy_motion_event(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	chord_ev.set_meta("gesture", "ordered_chord")
	chord_ev.set_meta("chord_keys", [lb_id, rt_id])
	InputMap.action_add_event(&"test_joy_ordered_chord", chord_ev)
	input_manager.call("rebuild_binding_cache")

	var triggered: Array[String] = []
	Signal(input_manager, &"action_triggered").connect(
		func(action: String, gesture: String) -> void:
			if action == "test_joy_ordered_chord":
				triggered.append("%s:%s" % [action, gesture])
	)

	# Triggering RT alone without LB held must not fire chord.
	input_manager.call("_input", _make_joy_motion_event(JOY_AXIS_TRIGGER_RIGHT, 0.8))
	input_manager.call("_input", _make_joy_motion_event(JOY_AXIS_TRIGGER_RIGHT, 0.0))
	assert_eq(triggered.size(), 0, "Joypad ordered chord must not trigger without modifier.")

	# Hold LB, then pull RT -> chord fires.
	input_manager.call("_input", _make_joy_button_event(JOY_BUTTON_LEFT_SHOULDER, true))
	input_manager.call("_input", _make_joy_motion_event(JOY_AXIS_TRIGGER_RIGHT, 0.85))
	assert_true(
		triggered.has("test_joy_ordered_chord:ordered_chord"),
		"Holding LB then pulling RT should trigger ordered_chord."
	)
	assert_true(
		bool(input_manager.call("is_action_active", &"test_joy_ordered_chord")),
		"Joypad ordered chord should report active while LB and RT are held."
	)

	input_manager.call("_input", _make_joy_motion_event(JOY_AXIS_TRIGGER_RIGHT, 0.0))
	input_manager.call("_input", _make_joy_button_event(JOY_BUTTON_LEFT_SHOULDER, false))
	assert_false(
		bool(input_manager.call("is_action_active", &"test_joy_ordered_chord")),
		"Joypad ordered chord should be inactive after release."
	)


## Verifies project.godot default describe_surroundings bindings carry explicit hold metadata.
func test_default_describe_surroundings_has_hold_metadata() -> void:
	assert_true(InputMap.has_action(&"sonar_ping"), "sonar_ping action must exist.")
	assert_true(
		InputMap.has_action(&"describe_surroundings"), "describe_surroundings action must exist."
	)

	var describe_events: Array[InputEvent] = InputMap.action_get_events(&"describe_surroundings")
	assert_gte(describe_events.size(), 2, "describe_surroundings should have keyboard and joypad.")
	for ev: InputEvent in describe_events:
		assert_true(
			ev.has_meta("gesture"),
			"Each describe_surroundings default event must have gesture meta."
		)
		assert_eq(
			str(ev.get_meta("gesture")),
			"hold",
			"describe_surroundings default events must use hold gesture."
		)

	var sonar_events: Array[InputEvent] = InputMap.action_get_events(&"sonar_ping")
	assert_gte(sonar_events.size(), 2, "sonar_ping should preserve keyboard and joypad bindings.")


## Verifies short tap on shared tap+hold input fires only single_tap on release before threshold.
func test_shared_tap_hold_short_tap_fires_only_tap_on_release() -> void:
	assert_not_null(input_manager, "Input manager node must be valid.")

	InputMap.add_action(&"test_single_tap")
	InputMap.action_add_event(&"test_single_tap", _make_key_event(KEY_T, true))
	InputMap.action_add_event(
		&"test_single_tap", _make_joy_button_event(JOY_BUTTON_LEFT_SHOULDER, true)
	)

	InputMap.add_action(&"test_hold")
	var hold_key: InputEventKey = _make_key_event(KEY_T, true)
	hold_key.set_meta("gesture", "hold")
	InputMap.action_add_event(&"test_hold", hold_key)
	var hold_joy: InputEventJoypadButton = _make_joy_button_event(JOY_BUTTON_LEFT_SHOULDER, true)
	hold_joy.set_meta("gesture", "hold")
	InputMap.action_add_event(&"test_hold", hold_joy)

	input_manager.call("rebuild_binding_cache")

	var triggered: Array[String] = []
	Signal(input_manager, &"action_triggered").connect(
		func(action: String, gesture: String) -> void:
			if action == "test_single_tap" or action == "test_hold":
				triggered.append("%s:%s" % [action, gesture])
	)

	# Keyboard T short tap: must not fire on press, fires only tap on release before HOLD_THRESHOLD.
	input_manager.call("_input", _make_key_event(KEY_T, true))
	assert_eq(triggered.size(), 0, "Shared single_tap must defer dispatch on press.")
	input_manager.call("_process", 0.15)
	assert_eq(triggered.size(), 0, "Neither tap nor hold should fire while held below threshold.")
	input_manager.call("_input", _make_key_event(KEY_T, false))
	assert_eq(
		triggered, ["test_single_tap:single_tap"], "Short tap release must fire only single_tap."
	)

	# Joypad button 9 short tap: same disambiguation behavior.
	triggered.clear()
	input_manager.call("_input", _make_joy_button_event(JOY_BUTTON_LEFT_SHOULDER, true))
	assert_eq(triggered.size(), 0, "Shared joypad single_tap must defer dispatch on press.")
	input_manager.call("_process", 0.20)
	input_manager.call("_input", _make_joy_button_event(JOY_BUTTON_LEFT_SHOULDER, false))
	assert_eq(
		triggered,
		["test_single_tap:single_tap"],
		"Short joypad tap release must fire only single_tap."
	)


## Verifies holding shared tap+hold input past HOLD_THRESHOLD fires only hold and cancels tap.
func test_shared_tap_hold_long_hold_fires_only_hold_and_cancels_tap() -> void:
	assert_not_null(input_manager, "Input manager node must be valid.")

	InputMap.add_action(&"test_single_tap")
	InputMap.action_add_event(&"test_single_tap", _make_key_event(KEY_T, true))
	InputMap.action_add_event(
		&"test_single_tap", _make_joy_button_event(JOY_BUTTON_LEFT_SHOULDER, true)
	)

	InputMap.add_action(&"test_hold")
	var hold_key: InputEventKey = _make_key_event(KEY_T, true)
	hold_key.set_meta("gesture", "hold")
	InputMap.action_add_event(&"test_hold", hold_key)
	var hold_joy: InputEventJoypadButton = _make_joy_button_event(JOY_BUTTON_LEFT_SHOULDER, true)
	hold_joy.set_meta("gesture", "hold")
	InputMap.action_add_event(&"test_hold", hold_joy)

	input_manager.call("rebuild_binding_cache")

	var triggered: Array[String] = []
	Signal(input_manager, &"action_triggered").connect(
		func(action: String, gesture: String) -> void:
			if action == "test_single_tap" or action == "test_hold":
				triggered.append("%s:%s" % [action, gesture])
	)

	# Keyboard T hold past HOLD_THRESHOLD.
	input_manager.call("_input", _make_key_event(KEY_T, true))
	input_manager.call("_process", 0.50)
	assert_eq(triggered, ["test_hold:hold"], "Holding past threshold must fire only hold.")
	input_manager.call("_input", _make_key_event(KEY_T, false))
	assert_eq(
		triggered,
		["test_hold:hold"],
		"Releasing after hold triggered must NOT fire cancelled single_tap."
	)

	# Joypad button 9 hold past HOLD_THRESHOLD.
	triggered.clear()
	input_manager.call("_input", _make_joy_button_event(JOY_BUTTON_LEFT_SHOULDER, true))
	input_manager.call("_process", 0.50)
	assert_eq(triggered, ["test_hold:hold"], "Joypad hold past threshold must fire only hold.")
	input_manager.call("_input", _make_joy_button_event(JOY_BUTTON_LEFT_SHOULDER, false))
	assert_eq(
		triggered,
		["test_hold:hold"],
		"Releasing joypad button after hold must NOT fire cancelled single_tap."
	)


## Verifies default sonar_ping and describe_surroundings on T and Joypad button 9 never double-fire.
func test_default_sonar_and_describe_disambiguation_and_remap() -> void:
	assert_not_null(input_manager, "Input manager node must be valid.")
	input_manager.call("rebuild_binding_cache")

	var triggered: Array[String] = []
	Signal(input_manager, &"action_triggered").connect(
		func(action: String, gesture: String) -> void:
			if action == "sonar_ping" or action == "describe_surroundings":
				triggered.append("%s:%s" % [action, gesture])
	)

	# Short tap on T -> only sonar_ping on release.
	input_manager.call("_input", _make_key_event(KEY_T, true))
	assert_eq(triggered.size(), 0, "sonar_ping must wait for release when sharing T with hold.")
	input_manager.call("_input", _make_key_event(KEY_T, false))
	assert_eq(triggered, ["sonar_ping:single_tap"])

	# Hold on T -> only describe_surroundings.
	triggered.clear()
	input_manager.call("_input", _make_key_event(KEY_T, true))
	input_manager.call("_process", 0.50)
	input_manager.call("_input", _make_key_event(KEY_T, false))
	assert_eq(triggered, ["describe_surroundings:hold"])

	# Remap test_hold away from test_single_tap's key -> single_tap fires immediately on press again.
	InputMap.add_action(&"test_single_tap")
	InputMap.action_add_event(&"test_single_tap", _make_key_event(KEY_U, true))
	InputMap.add_action(&"test_hold")
	var hold_u: InputEventKey = _make_key_event(KEY_U, true)
	hold_u.set_meta("gesture", "hold")
	InputMap.action_add_event(&"test_hold", hold_u)
	input_manager.call("rebuild_binding_cache")

	var remap_triggered: Array[String] = []
	Signal(input_manager, &"action_triggered").connect(
		func(action: String, gesture: String) -> void:
			if action == "test_single_tap":
				remap_triggered.append("%s:%s" % [action, gesture])
	)

	InputMap.action_erase_events(&"test_hold")
	var hold_y: InputEventKey = _make_key_event(KEY_Y, true)
	hold_y.set_meta("gesture", "hold")
	InputMap.action_add_event(&"test_hold", hold_y)
	input_manager.call("rebuild_binding_cache")

	input_manager.call("_input", _make_key_event(KEY_U, true))
	assert_eq(
		remap_triggered,
		["test_single_tap:single_tap"],
		"Unshared single_tap must fire immediately on press after hold is remapped away."
	)
	input_manager.call("_input", _make_key_event(KEY_U, false))
	assert_eq(
		remap_triggered.size(), 1, "Unshared single_tap must not fire a second time on release."
	)


## Asserts that all live input tracking dictionaries are empty and processing is stopped.
func _assert_input_state_cleared(context: String) -> void:
	var active_inputs_var: Variant = input_manager.get("_active_inputs")
	var active_inputs: Dictionary = active_inputs_var if active_inputs_var is Dictionary else {}
	assert_true(active_inputs.is_empty(), "%s: _active_inputs must be empty." % context)

	var held_keys_var: Variant = input_manager.get("_held_keys")
	var held_keys: Dictionary = held_keys_var if held_keys_var is Dictionary else {}
	assert_true(held_keys.is_empty(), "%s: _held_keys must be empty." % context)

	var active_axes_var: Variant = input_manager.get("_active_joypad_axes")
	var active_axes: Dictionary = active_axes_var if active_axes_var is Dictionary else {}
	assert_true(active_axes.is_empty(), "%s: _active_joypad_axes must be empty." % context)

	var input_buffer_var: Variant = input_manager.get("_input_buffer")
	var input_buffer: Dictionary = input_buffer_var if input_buffer_var is Dictionary else {}
	assert_true(input_buffer.is_empty(), "%s: _input_buffer must be empty." % context)

	var triggered_var: Variant = input_manager.get("_triggered_actions_frame")
	var triggered_dict: Dictionary = triggered_var if triggered_var is Dictionary else {}
	assert_true(triggered_dict.is_empty(), "%s: _triggered_actions_frame must be empty." % context)

	var released_var: Variant = input_manager.get("_released_actions_frame")
	var released_dict: Dictionary = released_var if released_var is Dictionary else {}
	assert_true(released_dict.is_empty(), "%s: _released_actions_frame must be empty." % context)

	assert_false(
		input_manager.is_processing(), "%s: _process() must be disabled after reset." % context
	)


## Verifies pause and focus-out notifications clear held inputs, holds, buffers, and joypad axes
## without emitting synthetic signals, and allow clean post-reset recovery.
func test_pause_and_focus_out_notifications_clear_active_state() -> void:
	assert_not_null(input_manager, "Input manager node must be valid.")

	InputMap.add_action(&"test_single_tap")
	InputMap.action_add_event(&"test_single_tap", _make_key_event(KEY_J, true))
	InputMap.action_add_event(&"test_single_tap", _make_key_event(KEY_T, true))

	InputMap.add_action(&"test_hold")
	var hold_ev: InputEventKey = _make_key_event(KEY_T, true)
	hold_ev.set_meta("gesture", "hold")
	InputMap.action_add_event(&"test_hold", hold_ev)

	InputMap.add_action(&"test_joy_axis")
	InputMap.action_add_event(&"test_joy_axis", _make_joy_motion_event(JOY_AXIS_TRIGGER_RIGHT, 1.0))

	input_manager.call("rebuild_binding_cache")

	var triggered: Array[String] = []
	Signal(input_manager, &"action_triggered").connect(
		func(action: String, gesture: String) -> void: triggered.append("%s:%s" % [action, gesture])
	)

	var notifications: Array[int] = [
		Node.NOTIFICATION_PAUSED,
		Node.NOTIFICATION_APPLICATION_FOCUS_OUT,
		Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT,
	]

	for notif: int in notifications:
		triggered.clear()

		# Activate a standard key (populates _held_keys, _input_buffer, _triggered_actions_frame).
		input_manager.call("_input", _make_key_event(KEY_J, true))
		# Activate a shared tap+hold key mid-hold (populates deferred single-tap and hold timer).
		input_manager.call("_input", _make_key_event(KEY_T, true))
		input_manager.call("_process", 0.20)
		# Activate a joypad axis (populates _active_joypad_axes).
		input_manager.call("_input", _make_joy_motion_event(JOY_AXIS_TRIGGER_RIGHT, 0.85))
		# Record a release frame entry to verify _released_actions_frame is also cleared.
		var released_var: Variant = input_manager.get("_released_actions_frame")
		if released_var is Dictionary:
			released_var[&"test_action"] = Engine.get_physics_frames()

		assert_true(
			bool(input_manager.call("is_action_pressed", &"test_single_tap")),
			"Precondition: key action should be pressed before notification %d." % notif
		)
		assert_true(
			bool(input_manager.call("is_action_active", &"test_joy_axis")),
			"Precondition: joypad axis should be active before notification %d." % notif
		)
		assert_true(
			input_manager.is_processing(),
			"Precondition: _process() should be active before notification %d." % notif
		)

		var count_before_reset: int = triggered.size()
		input_manager.notification(notif)

		_assert_input_state_cleared("notification %d" % notif)
		assert_eq(
			triggered.size(),
			count_before_reset,
			"Notification %d must not emit synthetic action_triggered signals." % notif
		)
		assert_false(
			bool(input_manager.call("is_action_pressed", &"test_single_tap")),
			"Held key must report unpressed after notification %d." % notif
		)
		assert_false(
			bool(input_manager.call("is_action_active", &"test_joy_axis")),
			"Active joypad axis must report inactive after notification %d." % notif
		)
		assert_false(
			bool(input_manager.call("consume_buffered_action", &"test_single_tap")),
			"Buffered action must be cleared after notification %d." % notif
		)

		# Advancing _process() after reset must not fire ghost holds or deferred single-taps.
		input_manager.call("_process", 0.60)
		assert_eq(
			triggered.size(),
			count_before_reset,
			"Advancing _process() after notification %d must not fire ghost actions." % notif
		)

		# Post-reset recovery: fresh key, hold, and joypad axis presses work normally.
		triggered.clear()
		input_manager.call("_input", _make_key_event(KEY_J, true))
		assert_true(
			triggered.has("test_single_tap:single_tap"),
			"Fresh key press must dispatch after notification %d." % notif
		)
		assert_true(
			bool(input_manager.call("is_action_pressed", &"test_single_tap")),
			"Fresh key press must report pressed after notification %d." % notif
		)
		input_manager.call("_input", _make_key_event(KEY_J, false))

		input_manager.call("_input", _make_key_event(KEY_T, true))
		input_manager.call("_process", 0.50)
		assert_true(
			triggered.has("test_hold:hold"),
			"Fresh hold must fire cleanly after notification %d." % notif
		)
		input_manager.call("_input", _make_key_event(KEY_T, false))

		input_manager.call("_input", _make_joy_motion_event(JOY_AXIS_TRIGGER_RIGHT, 0.85))
		assert_true(
			triggered.has("test_joy_axis:single_tap"),
			"Fresh joypad axis pull must dispatch after notification %d." % notif
		)
		input_manager.call("_input", _make_joy_motion_event(JOY_AXIS_TRIGGER_RIGHT, 0.0))


## Verifies rebuild_binding_cache() clears mid-hold inputs so remapping never leaves ghost holds.
func test_rebuild_binding_cache_mid_hold_clears_state_and_recovers() -> void:
	assert_not_null(input_manager, "Input manager node must be valid.")

	InputMap.add_action(&"test_hold")
	var hold_old: InputEventKey = _make_key_event(KEY_K, true)
	hold_old.set_meta("gesture", "hold")
	InputMap.action_add_event(&"test_hold", hold_old)

	InputMap.add_action(&"test_remap_action")
	InputMap.action_add_event(&"test_remap_action", _make_key_event(KEY_J, true))

	InputMap.add_action(&"test_joy_axis")
	InputMap.action_add_event(&"test_joy_axis", _make_joy_motion_event(JOY_AXIS_TRIGGER_RIGHT, 1.0))

	input_manager.call("rebuild_binding_cache")

	var triggered: Array[String] = []
	Signal(input_manager, &"action_triggered").connect(
		func(action: String, gesture: String) -> void: triggered.append("%s:%s" % [action, gesture])
	)

	# Hold KEY_K below HOLD_THRESHOLD, hold KEY_J, and pull right trigger.
	input_manager.call("_input", _make_key_event(KEY_K, true))
	input_manager.call("_input", _make_key_event(KEY_J, true))
	input_manager.call("_input", _make_joy_motion_event(JOY_AXIS_TRIGGER_RIGHT, 0.85))
	input_manager.call("_process", 0.25)

	assert_false(triggered.has("test_hold:hold"), "Hold must not have fired yet.")
	assert_true(bool(input_manager.call("is_action_pressed", &"test_remap_action")))

	# Remap test_hold from KEY_K to KEY_L mid-hold and rebuild the binding cache.
	InputMap.action_erase_events(&"test_hold")
	var hold_new: InputEventKey = _make_key_event(KEY_L, true)
	hold_new.set_meta("gesture", "hold")
	InputMap.action_add_event(&"test_hold", hold_new)

	var count_before_remap: int = triggered.size()
	input_manager.call("rebuild_binding_cache")

	_assert_input_state_cleared("mid-hold rebuild_binding_cache")
	assert_eq(
		triggered.size(),
		count_before_remap,
		"rebuild_binding_cache() must not emit synthetic signals."
	)
	assert_false(
		bool(input_manager.call("is_action_pressed", &"test_remap_action")),
		"Previously held action must be cleared after rebuild_binding_cache()."
	)

	# Releasing the old key and advancing _process() must not fire a ghost hold.
	input_manager.call("_input", _make_key_event(KEY_K, false))
	input_manager.call("_process", 0.60)
	assert_false(
		triggered.has("test_hold:hold"), "Old held key must not fire a ghost hold after remapping."
	)

	# Pressing and holding the newly remapped key works cleanly.
	triggered.clear()
	input_manager.call("_input", _make_key_event(KEY_L, true))
	input_manager.call("_process", 0.50)
	assert_true(
		triggered.has("test_hold:hold"), "Newly remapped hold key must fire cleanly after reset."
	)
	input_manager.call("_input", _make_key_event(KEY_L, false))
