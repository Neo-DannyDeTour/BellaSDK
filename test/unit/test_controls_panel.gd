## Unit tests for ControlsPanel conflict swap modal, confirmed full reset, and live glyph refresh.
class_name TestControlsPanel
extends GutTest

const CONTROLS_PANEL_SCENE: PackedScene = preload("res://ui/controls_panel.tscn")

var _panel: ControlsPanel = null
var _saved_actions: Dictionary[String, Array] = {}
var _saved_mouse_sens: float = 1.0
var _saved_gamepad_sens: float = 1.0
var _saved_gamepad_deadzone: float = 0.15
var _saved_invert_y: bool = false
var _saved_aim_mode: int = 1
var _saved_aim_flag: bool = true
var _saved_aim_amount: float = 0.5
var _saved_vibration: float = 1.0
var _saved_toggle_crouch: bool = false
var _saved_toggle_sprint: bool = false
var _saved_valve_mode: String = "Hold"
var _saved_controller_family: String = "generic"


## Captures InputMap and GlobalSettings state and instantiates a fresh ControlsPanel.
func before_each() -> void:
	_saved_actions.clear()
	for category: String in ControlsPanel.ACTION_CATEGORIES.keys():
		var actions: Array = ControlsPanel.ACTION_CATEGORIES[category]
		for action: String in actions:
			if InputMap.has_action(action):
				_saved_actions[action] = InputMap.action_get_events(action).duplicate()

	_saved_mouse_sens = GlobalSettings.get_setting_float("Controls", "mouse_sensitivity", 1.0)
	_saved_gamepad_sens = GlobalSettings.get_setting_float(
		SettingsSchema.SECTION_CONTROLS,
		SettingsSchema.KEY_GAMEPAD_SENSITIVITY,
		SettingsSchema.DEFAULT_GAMEPAD_SENSITIVITY
	)
	_saved_gamepad_deadzone = GlobalSettings.get_setting_float(
		SettingsSchema.SECTION_CONTROLS,
		SettingsSchema.KEY_GAMEPAD_DEADZONE,
		SettingsSchema.DEFAULT_GAMEPAD_DEADZONE
	)
	_saved_invert_y = GlobalSettings.get_setting_bool("Controls", "invert_y", false)
	_saved_aim_mode = GlobalSettings.get_setting_int("Gameplay", "aim_assist_mode", 1)
	_saved_aim_flag = GlobalSettings.get_setting_bool("Gameplay", "aim_assist", true)
	_saved_aim_amount = GlobalSettings.get_setting_float("Gameplay", "aim_assist_amount", 0.5)
	_saved_vibration = GlobalSettings.get_setting_float("Gameplay", "vibration_strength", 1.0)
	_saved_toggle_crouch = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_TOGGLE_CROUCH, false
	)
	_saved_toggle_sprint = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_TOGGLE_SPRINT, false
	)
	_saved_valve_mode = str(
		GlobalSettings.get_setting(
			SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_VALVE_TURN_MODE, "Hold"
		)
	)
	if is_instance_valid(InputHelper):
		_saved_controller_family = str(InputHelper.call("get_controller_family"))

	_panel = CONTROLS_PANEL_SCENE.instantiate() as ControlsPanel
	add_child_autofree(_panel)


## Restores InputMap, GlobalSettings, and InputHelper state after each test.
func after_each() -> void:
	for action: String in _saved_actions.keys():
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		InputMap.action_erase_events(action)
		for ev: InputEvent in _saved_actions[action]:
			InputMap.action_add_event(action, ev)
		GlobalSettings.save_setting("Controls", action, InputMap.action_get_events(action))

	GlobalSettings.save_setting("Controls", "mouse_sensitivity", _saved_mouse_sens)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_GAMEPAD_SENSITIVITY, _saved_gamepad_sens
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_CONTROLS,
		SettingsSchema.KEY_GAMEPAD_DEADZONE,
		_saved_gamepad_deadzone
	)
	GlobalSettings.save_setting("Controls", "invert_y", _saved_invert_y)
	GlobalSettings.save_setting("Gameplay", "aim_assist_mode", _saved_aim_mode)
	GlobalSettings.save_setting("Gameplay", "aim_assist", _saved_aim_flag)
	GlobalSettings.save_setting("Gameplay", "aim_assist_amount", _saved_aim_amount)
	GlobalSettings.save_setting("Gameplay", "vibration_strength", _saved_vibration)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_TOGGLE_CROUCH, _saved_toggle_crouch
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_TOGGLE_SPRINT, _saved_toggle_sprint
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_VALVE_TURN_MODE, _saved_valve_mode
	)
	if is_instance_valid(InputHelper):
		InputHelper.call("set_controller_family", _saved_controller_family)
	if is_instance_valid(GestureInputManager):
		GestureInputManager.rebuild_binding_cache()
	_panel = null
	await get_tree().process_frame


## Builds a clean key InputEvent with optional gesture metadata.
func _make_key(code: Key, gesture: String = "") -> InputEventKey:
	var ev: InputEventKey = InputEventKey.new()
	ev.physical_keycode = code
	ev.keycode = code
	if not gesture.is_empty():
		ev.set_meta("gesture", gesture)
	return ev


## Finds the slot button in ControlsPanel matching action and slot index.
func _find_slot_button(action: String, slot_idx: int) -> Button:
	var grids: Array[Node] = _panel.action_list_container.find_children(
		"", "GridContainer", true, false
	)
	for grid: Node in grids:
		for child: Node in grid.get_children():
			if child is Button and child.has_meta("action") and child.has_meta("slot"):
				if (
					str(child.get_meta("action")) == action
					and int(child.get_meta("slot")) == slot_idx
				):
					return child as Button
	return null


## Verifies gesture-aware conflict detection ignores distinct gestures and checks chord order.
func test_conflict_detection_respects_gesture_and_ordered_chord() -> void:
	InputMap.action_erase_events("reload")
	InputMap.action_add_event("reload", _make_key(KEY_R))
	InputMap.action_erase_events("weapon_inspect")
	InputMap.action_add_event("weapon_inspect", _make_key(KEY_R, "hold"))

	# Tap R on interact conflicts with reload (tap), not weapon_inspect (hold).
	var tap_r: InputEventKey = _make_key(KEY_R, "single_tap")
	var tap_conflict: Dictionary = _panel.find_binding_conflict("interact", 0, tap_r)
	assert_eq(str(tap_conflict.get("action", "")), "reload")

	# Hold R on reload does NOT conflict with reload itself, and DOES conflict with weapon_inspect.
	var hold_r: InputEventKey = _make_key(KEY_R, "hold")
	var hold_conflict: Dictionary = _panel.find_binding_conflict("reload", 0, hold_r)
	assert_eq(str(hold_conflict.get("action", "")), "weapon_inspect")

	# Hold R on weapon_inspect does NOT conflict with reload (tap).
	var no_conflict: Dictionary = _panel.find_binding_conflict("weapon_inspect", 0, hold_r)
	assert_true(no_conflict.is_empty(), "Distinct gestures on the same key must not conflict.")

	# Ordered chord detection respects exact key order.
	InputMap.action_erase_events("sonar_ping")
	var chord_ab: InputEventKey = _make_key(KEY_B, "ordered_chord")
	chord_ab.set_meta("chord_keys", [int(KEY_A), int(KEY_B)])
	InputMap.action_add_event("sonar_ping", chord_ab)

	var same_chord: InputEventKey = _make_key(KEY_B, "ordered_chord")
	same_chord.set_meta("chord_keys", [int(KEY_A), int(KEY_B)])
	var chord_conflict: Dictionary = _panel.find_binding_conflict("interact", 0, same_chord)
	assert_eq(str(chord_conflict.get("action", "")), "sonar_ping")

	var reversed_chord: InputEventKey = _make_key(KEY_A, "ordered_chord")
	reversed_chord.set_meta("chord_keys", [int(KEY_B), int(KEY_A)])
	var reversed_conflict: Dictionary = _panel.find_binding_conflict("interact", 0, reversed_chord)
	assert_true(reversed_conflict.is_empty(), "Reversed ordered chord must not conflict.")


## Verifies Swap, Replace, and Cancel conflict resolution update InputMap, settings, and focus.
func test_conflict_swap_replace_and_cancel() -> void:
	InputMap.action_erase_events("jump")
	InputMap.action_add_event("jump", _make_key(KEY_SPACE))
	InputMap.action_erase_events("interact")
	InputMap.action_add_event("interact", _make_key(KEY_E))

	var interact_btn: Button = _find_slot_button("interact", 0)
	assert_not_null(interact_btn)

	# Trigger remap of interact slot 0 to Space -> opens conflict dialog.
	_panel._on_remap_button_toggled(true, interact_btn, "interact", 0)
	_panel._finalize_gesture_remap(_make_key(KEY_SPACE, "single_tap"))
	assert_true(_panel.conflict_dialog.visible, "Conflict dialog should open on duplicate binding.")
	assert_true(
		_panel.conflict_dialog.dialog_text.contains("Jump"),
		"Conflict dialog should name the conflicting action."
	)

	# 1. Cancel leaves both bindings intact.
	_panel.conflict_dialog.hide()
	_panel.conflict_dialog.canceled.emit()
	assert_eq((InputMap.action_get_events("jump")[0] as InputEventKey).physical_keycode, KEY_SPACE)
	assert_eq((InputMap.action_get_events("interact")[0] as InputEventKey).physical_keycode, KEY_E)

	# 2. Swap exchanges Space and E between jump and interact.
	_panel._on_remap_button_toggled(true, interact_btn, "interact", 0)
	_panel._finalize_gesture_remap(_make_key(KEY_SPACE, "single_tap"))
	assert_true(_panel.conflict_dialog.visible)
	_panel.conflict_dialog.hide()
	_panel.conflict_dialog.confirmed.emit()
	assert_eq(
		(InputMap.action_get_events("interact")[0] as InputEventKey).physical_keycode, KEY_SPACE
	)
	assert_eq((InputMap.action_get_events("jump")[0] as InputEventKey).physical_keycode, KEY_E)

	# 3. Replace moves E back to interact and clears jump.
	_panel._on_remap_button_toggled(true, interact_btn, "interact", 0)
	_panel._finalize_gesture_remap(_make_key(KEY_E, "single_tap"))
	assert_true(_panel.conflict_dialog.visible)
	_panel.conflict_dialog.custom_action.emit(&"replace")
	assert_false(_panel.conflict_dialog.visible)
	assert_eq((InputMap.action_get_events("interact")[0] as InputEventKey).physical_keycode, KEY_E)
	assert_eq(InputMap.action_get_events("jump").size(), 0)


## Verifies canceling reset changes nothing, while confirming resets all controls and reloads sync.
func test_reset_confirmation_cancel_and_confirm_full_reset() -> void:
	# Create a lightweight AccessibilityControlsSection to verify reload sync.
	var acc_section: AccessibilityControlsSection = AccessibilityControlsSection.new()
	var acc_crouch: CheckButton = CheckButton.new()
	acc_crouch.name = "ToggleCrouchButton"
	acc_crouch.unique_name_in_owner = true
	acc_section.add_child(acc_crouch)
	acc_crouch.owner = acc_section
	var acc_swim: CheckButton = CheckButton.new()
	acc_swim.name = "InfiniteSwimToggle"
	acc_swim.unique_name_in_owner = true
	acc_section.add_child(acc_swim)
	acc_swim.owner = acc_section
	var acc_ammo: CheckButton = CheckButton.new()
	acc_ammo.name = "InfiniteAmmoToggle"
	acc_ammo.unique_name_in_owner = true
	acc_section.add_child(acc_ammo)
	acc_ammo.owner = acc_section
	var acc_gp_sens: HSlider = HSlider.new()
	acc_gp_sens.name = "ControllerSensitivitySlider"
	acc_gp_sens.unique_name_in_owner = true
	acc_section.add_child(acc_gp_sens)
	acc_gp_sens.owner = acc_section
	var acc_gp_dz: HSlider = HSlider.new()
	acc_gp_dz.name = "StickDeadzoneSlider"
	acc_gp_dz.unique_name_in_owner = true
	acc_section.add_child(acc_gp_dz)
	acc_gp_dz.owner = acc_section
	add_child_autofree(acc_section)

	# Mutate bindings and all control settings away from defaults.
	InputMap.action_erase_events("jump")
	InputMap.action_add_event("jump", _make_key(KEY_K))
	GlobalSettings.save_setting("Controls", "mouse_sensitivity", 3.25)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_GAMEPAD_SENSITIVITY, 2.25
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_GAMEPAD_DEADZONE, 0.35
	)
	GlobalSettings.save_setting("Controls", "invert_y", true)
	GlobalSettings.save_setting("Gameplay", "aim_assist_mode", 0)
	GlobalSettings.save_setting("Gameplay", "aim_assist", false)
	GlobalSettings.save_setting("Gameplay", "aim_assist_amount", 0.1)
	GlobalSettings.save_setting("Gameplay", "vibration_strength", 0.2)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_TOGGLE_CROUCH, true
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_TOGGLE_SPRINT, true
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_VALVE_TURN_MODE, "Rapid Mash"
	)
	acc_section.load_settings()
	assert_true(acc_crouch.button_pressed)

	# Request reset and cancel -> nothing changes.
	_panel.request_reset_to_defaults()
	assert_true(_panel.reset_confirm_dialog.visible)
	_panel.reset_confirm_dialog.hide()
	_panel.reset_confirm_dialog.canceled.emit()

	assert_eq((InputMap.action_get_events("jump")[0] as InputEventKey).physical_keycode, KEY_K)
	assert_almost_eq(
		GlobalSettings.get_setting_float("Controls", "mouse_sensitivity", -1.0), 3.25, 0.001
	)
	assert_true(GlobalSettings.get_setting_bool("Controls", "invert_y", false))
	assert_eq(GlobalSettings.get_setting_int("Gameplay", "aim_assist_mode", -1), 0)
	assert_true(
		GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_TOGGLE_CROUCH, false
		)
	)

	# Request reset and confirm -> everything resets and AccessibilityControlsSection reloads.
	_panel.request_reset_to_defaults()
	assert_true(_panel.reset_confirm_dialog.visible)
	_panel.reset_confirm_dialog.hide()
	_panel.reset_confirm_dialog.confirmed.emit()

	assert_almost_eq(
		GlobalSettings.get_setting_float("Controls", "mouse_sensitivity", -1.0),
		SettingsSchema.DEFAULT_MOUSE_SENSITIVITY,
		0.001
	)
	assert_almost_eq(
		GlobalSettings.get_setting_float(
			SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_GAMEPAD_SENSITIVITY, -1.0
		),
		SettingsSchema.DEFAULT_GAMEPAD_SENSITIVITY,
		0.001
	)
	assert_almost_eq(
		GlobalSettings.get_setting_float(
			SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_GAMEPAD_DEADZONE, -1.0
		),
		SettingsSchema.DEFAULT_GAMEPAD_DEADZONE,
		0.001
	)
	assert_almost_eq(
		_panel.controller_sens_slider.value, SettingsSchema.DEFAULT_GAMEPAD_SENSITIVITY, 0.001
	)
	assert_almost_eq(
		_panel.stick_deadzone_slider.value, SettingsSchema.DEFAULT_GAMEPAD_DEADZONE, 0.001
	)
	assert_almost_eq(acc_gp_sens.value, SettingsSchema.DEFAULT_GAMEPAD_SENSITIVITY, 0.001)
	assert_almost_eq(acc_gp_dz.value, SettingsSchema.DEFAULT_GAMEPAD_DEADZONE, 0.001)
	assert_false(GlobalSettings.get_setting_bool("Controls", "invert_y", true))
	assert_eq(
		GlobalSettings.get_setting_int("Gameplay", "aim_assist_mode", -1),
		SettingsSchema.DEFAULT_AIM_ASSIST_MODE
	)
	assert_almost_eq(
		GlobalSettings.get_setting_float("Gameplay", "aim_assist_amount", -1.0),
		SettingsSchema.DEFAULT_AIM_ASSIST_AMOUNT,
		0.001
	)
	assert_almost_eq(
		GlobalSettings.get_setting_float("Gameplay", "vibration_strength", -1.0),
		SettingsSchema.DEFAULT_VIBRATION_STRENGTH,
		0.001
	)
	assert_false(
		GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_TOGGLE_CROUCH, true
		)
	)
	assert_false(
		GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_TOGGLE_SPRINT, true
		)
	)
	assert_eq(
		str(
			GlobalSettings.get_setting(
				SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_VALVE_TURN_MODE, ""
			)
		),
		"Hold"
	)
	assert_eq(_panel.crouch_mode_option.selected, 0)
	assert_eq(_panel.sprint_mode_option.selected, 0)
	assert_eq(_panel.valve_mode_option.selected, 0)
	assert_false(acc_crouch.button_pressed, "AccessibilityControlsSection should reload on reset.")


## Verifies Gamepad B cancels open conflict and reset confirmation dialogs cleanly.
func test_gamepad_b_cancels_dialogs() -> void:
	InputMap.action_erase_events("jump")
	InputMap.action_add_event("jump", _make_key(KEY_SPACE))
	InputMap.action_erase_events("interact")
	InputMap.action_add_event("interact", _make_key(KEY_E))

	var interact_btn: Button = _find_slot_button("interact", 0)
	_panel._on_remap_button_toggled(true, interact_btn, "interact", 0)
	_panel._finalize_gesture_remap(_make_key(KEY_SPACE, "single_tap"))
	assert_true(_panel.conflict_dialog.visible)

	var joy_b: InputEventJoypadButton = InputEventJoypadButton.new()
	joy_b.button_index = JOY_BUTTON_B
	joy_b.pressed = true
	_panel._input(joy_b)
	assert_false(_panel.conflict_dialog.visible, "Gamepad B should cancel conflict dialog.")
	assert_eq((InputMap.action_get_events("interact")[0] as InputEventKey).physical_keycode, KEY_E)

	_panel.request_reset_to_defaults()
	assert_true(_panel.reset_confirm_dialog.visible)
	_panel._input(joy_b)
	assert_false(_panel.reset_confirm_dialog.visible, "Gamepad B should cancel reset dialog.")


## Verifies InputHelper.controller_family_changed refreshes displayed gamepad icons live.
func test_controller_family_changed_refreshes_slot_buttons() -> void:
	var joy_a: InputEventJoypadButton = InputEventJoypadButton.new()
	joy_a.button_index = JOY_BUTTON_A
	InputMap.action_erase_events("jump")
	InputMap.action_add_event("jump", joy_a)

	var img_xbox: Image = Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
	var tex_xbox: ImageTexture = ImageTexture.create_from_image(img_xbox)
	var img_ps: Image = Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
	var tex_ps: ImageTexture = ImageTexture.create_from_image(img_ps)

	var xbox_paths_var: Variant = InputHelper.call("get_gamepad_icon_candidates", joy_a, "xbox")
	var ps_paths_var: Variant = InputHelper.call(
		"get_gamepad_icon_candidates", joy_a, "playstation"
	)
	var xbox_path: String = str((xbox_paths_var as Array)[0])
	var ps_path: String = str((ps_paths_var as Array)[0])
	var cache: Dictionary = InputHelper.get("_icon_cache") as Dictionary
	cache[xbox_path] = tex_xbox
	cache[ps_path] = tex_ps

	InputHelper.call("set_controller_family", "xbox")
	await get_tree().process_frame
	var jump_btn: Button = _find_slot_button("jump", 0)
	assert_not_null(jump_btn)
	var tex_rects_xbox: Array[Node] = jump_btn.find_children("", "TextureRect", true, false)
	assert_eq(tex_rects_xbox.size(), 1)
	assert_eq((tex_rects_xbox[0] as TextureRect).texture, tex_xbox)

	# Switching family emits controller_family_changed and refreshes the button live.
	InputHelper.call("set_controller_family", "playstation")
	await get_tree().process_frame
	var tex_rects_ps: Array[Node] = jump_btn.find_children("", "TextureRect", true, false)
	assert_eq(tex_rects_ps.size(), 1)
	assert_eq((tex_rects_ps[0] as TextureRect).texture, tex_ps)

	cache.erase(xbox_path)
	cache.erase(ps_path)


## Builds a JoypadButton InputEvent with the given button index and pressed state.
func _make_joy_button(button_index: JoyButton, pressed: bool) -> InputEventJoypadButton:
	var ev: InputEventJoypadButton = InputEventJoypadButton.new()
	ev.button_index = button_index
	ev.pressed = pressed
	return ev


## Finds the clear button in ControlsPanel matching action and slot index.
func _find_clear_button(action: String, slot_idx: int) -> Button:
	var grids: Array[Node] = _panel.action_list_container.find_children(
		"", "GridContainer", true, false
	)
	for grid: Node in grids:
		for child: Node in grid.get_children():
			if child is Button and child.has_meta("clear_action") and child.has_meta("clear_slot"):
				if (
					str(child.get_meta("clear_action")) == action
					and int(child.get_meta("clear_slot")) == slot_idx
				):
					return child as Button
	return null


## Verifies pressing JOY_BUTTON_B during remapping binds single tap, hold, and chord gestures.
func test_joy_button_b_binds_tap_hold_and_chord_instead_of_canceling() -> void:
	InputMap.action_erase_events("crouch")
	InputMap.action_add_event("crouch", _make_key(KEY_CTRL))
	var crouch_slot_1: Button = _find_slot_button("crouch", 1)
	assert_not_null(crouch_slot_1)

	# 1. Single tap JOY_BUTTON_B binds instead of canceling.
	_panel._on_remap_button_toggled(true, crouch_slot_1, "crouch", 1)
	assert_true(_panel.is_remapping)
	_panel._input(_make_joy_button(JOY_BUTTON_B, true))
	assert_true(_panel.is_remapping, "JOY_BUTTON_B press must not cancel remapping.")
	_panel._input(_make_joy_button(JOY_BUTTON_B, false))
	_panel._process(ControlsPanel.MULTI_TAP_TIME_WINDOW + 0.05)
	assert_false(_panel.is_remapping)
	var tap_events: Array[InputEvent] = InputMap.action_get_events("crouch")
	assert_eq(tap_events.size(), 2)
	assert_true(tap_events[1] is InputEventJoypadButton)
	assert_eq((tap_events[1] as InputEventJoypadButton).button_index, JOY_BUTTON_B)
	assert_eq(str(tap_events[1].get_meta("gesture", "")), "single_tap")

	# 2. Hold JOY_BUTTON_B binds with "hold" gesture metadata.
	_panel._on_remap_button_toggled(true, crouch_slot_1, "crouch", 1)
	_panel._input(_make_joy_button(JOY_BUTTON_B, true))
	_panel._process(ControlsPanel.HOLD_TIME_THRESHOLD + 0.05)
	_panel._input(_make_joy_button(JOY_BUTTON_B, false))
	assert_false(_panel.is_remapping)
	var hold_events: Array[InputEvent] = InputMap.action_get_events("crouch")
	assert_eq(hold_events.size(), 2)
	assert_true(hold_events[1] is InputEventJoypadButton)
	assert_eq((hold_events[1] as InputEventJoypadButton).button_index, JOY_BUTTON_B)
	assert_eq(str(hold_events[1].get_meta("gesture", "")), "hold")

	# 3. Chord containing JOY_BUTTON_B (e.g. LB + B) binds as ordered_chord.
	_panel._on_remap_button_toggled(true, crouch_slot_1, "crouch", 1)
	_panel._input(_make_joy_button(JOY_BUTTON_LEFT_SHOULDER, true))
	_panel._input(_make_joy_button(JOY_BUTTON_B, true))
	_panel._process(ControlsPanel.CHORD_COMPLETION_WINDOW + 0.05)
	assert_false(_panel.is_remapping)
	var chord_events: Array[InputEvent] = InputMap.action_get_events("crouch")
	assert_eq(chord_events.size(), 2)
	assert_eq(str(chord_events[1].get_meta("gesture", "")), "ordered_chord")
	var expected_b_id: int = InputEventCodec.encode_event_id(_make_joy_button(JOY_BUTTON_B, true))
	var recorded_chord: Variant = chord_events[1].get_meta("chord_keys", [])
	assert_true(recorded_chord is Array and (recorded_chord as Array).has(expected_b_id))


## Verifies KEY_ESCAPE cancels immediately and 8s idle timeout auto-cancels and restores focus.
func test_escape_cancels_and_idle_timer_auto_cancels_with_countdown_and_focus() -> void:
	var jump_btn: Button = _find_slot_button("jump", 0)
	assert_not_null(jump_btn)

	# 1. KEY_ESCAPE cancels immediately.
	_panel._on_remap_button_toggled(true, jump_btn, "jump", 0)
	assert_true(_panel.is_remapping)
	assert_true(jump_btn.text.contains("8"), "Initial remap prompt should show 8s countdown.")
	var esc_ev: InputEventKey = _make_key(KEY_ESCAPE)
	esc_ev.pressed = true
	_panel._input(esc_ev)
	assert_false(_panel.is_remapping, "KEY_ESCAPE must cancel active remapping immediately.")

	# 2. 8-second idle countdown updates text, auto-cancels, and restores focus to slot button.
	_panel._on_remap_button_toggled(true, jump_btn, "jump", 0)
	assert_true(_panel.is_remapping)
	_panel._process(3.1)
	assert_true(_panel.is_remapping, "Remapping should remain active before 8 seconds elapse.")
	assert_true(jump_btn.text.contains("5"), "Countdown should update as idle time elapses.")
	_panel._process(5.0)
	assert_false(_panel.is_remapping, "Remapping should auto-cancel after 8 seconds of inactivity.")
	assert_eq(
		_panel.get_viewport().gui_get_focus_owner(),
		jump_btn,
		"Idle auto-cancel must restore focus to the slot button."
	)


## Verifies clearing all slots of an optional action persists unbound state across boot and resets.
func test_clearing_optional_action_persists_unbound_and_reset_restores_default() -> void:
	var primary_btn: Button = _find_slot_button("grenade_throw", 0)
	var secondary_btn: Button = _find_slot_button("grenade_throw", 1)
	assert_not_null(primary_btn)
	assert_not_null(secondary_btn)

	while not InputMap.action_get_events("grenade_throw").is_empty():
		_panel._on_clear_slot_pressed("grenade_throw", 0, primary_btn, secondary_btn)

	assert_eq(InputMap.action_get_events("grenade_throw").size(), 0)
	assert_eq(
		GlobalSettings.get_setting(SettingsSchema.SECTION_CONTROLS, "grenade_throw", null),
		SettingsSchema.KEYBIND_UNBOUND_SENTINEL,
		"Clearing all slots of an optional action must save KEYBIND_UNBOUND_SENTINEL."
	)

	# Simulate boot: reload project defaults then apply saved input mappings.
	InputMap.load_from_project_settings()
	GlobalSettings.ensure_default_actions()
	GlobalSettings.call("_apply_input_mappings")
	assert_eq(
		InputMap.action_get_events("grenade_throw").size(),
		0,
		"Cleared optional action must remain unbound after _apply_input_mappings() on boot."
	)

	# Resetting to defaults restores bindings and overwrites the unbound sentinel.
	_panel.reset_to_defaults()
	assert_gt(
		InputMap.action_get_events("grenade_throw").size(),
		0,
		"reset_to_defaults() must restore default bindings for previously unbound actions."
	)
	var saved_after_reset: Variant = GlobalSettings.get_setting(
		SettingsSchema.SECTION_CONTROLS, "grenade_throw", null
	)
	assert_true(
		saved_after_reset is Array and not (saved_after_reset as Array).is_empty(),
		"reset_to_defaults() must replace saved unbound sentinels with default event arrays."
	)


## Verifies ControlsPanel blocks clearing the last remaining binding of exit and disables clear UI.
func test_exit_action_cannot_clear_last_binding() -> void:
	InputMap.action_erase_events("exit")
	InputMap.action_add_event("exit", _make_key(KEY_ESCAPE))
	InputMap.action_add_event("exit", _make_joy_button(JOY_BUTTON_START, false))
	_panel._refresh_all_slot_buttons("exit")

	var primary_btn: Button = _find_slot_button("exit", 0)
	var secondary_btn: Button = _find_slot_button("exit", 1)
	var clear_primary: Button = _find_clear_button("exit", 0)
	var clear_secondary: Button = _find_clear_button("exit", 1)
	assert_not_null(primary_btn)
	assert_not_null(secondary_btn)
	assert_not_null(clear_primary)
	assert_not_null(clear_secondary)
	assert_false(clear_primary.disabled, "Clear button should be enabled when exit has 2 bindings.")

	# Clearing slot 1 leaves 1 binding and disables clear buttons.
	_panel._on_clear_slot_pressed("exit", 1, primary_btn, secondary_btn)
	assert_eq(InputMap.action_get_events("exit").size(), 1)
	assert_true(clear_primary.disabled, "Clear button must be disabled when exit has 1 binding.")
	assert_true(clear_secondary.disabled)

	# Attempting to clear the last remaining slot is blocked.
	_panel._on_clear_slot_pressed("exit", 0, primary_btn, secondary_btn)
	assert_eq(
		InputMap.action_get_events("exit").size(),
		1,
		"ControlsPanel must prevent removing the last binding of exit."
	)


## Verifies ACTION_CATEGORIES includes secondary_fire, excludes ttsandy, and reload has defaults.
func test_action_categories_and_reload_defaults() -> void:
	var combat_actions: Array = ControlsPanel.ACTION_CATEGORIES["Interactions & Combat"]
	assert_true(
		combat_actions.has("secondary_fire"), "Interactions & Combat must include secondary_fire."
	)
	assert_false(combat_actions.has("ttsandy"), "ACTION_CATEGORIES must not list orphaned ttsandy.")
	assert_false(
		ControlsPanel.HOLD_ACTIONS.has("ttsandy"), "HOLD_ACTIONS must not list orphaned ttsandy."
	)
	assert_not_null(_find_slot_button("secondary_fire", 0))

	_panel.reset_to_defaults()
	var reload_events: Array[InputEvent] = InputMap.action_get_events("reload")
	var has_key_r: bool = false
	var has_joy_x: bool = false
	for ev: InputEvent in reload_events:
		if ev is InputEventKey:
			var key_ev: InputEventKey = ev
			if key_ev.physical_keycode == KEY_R or key_ev.keycode == KEY_R:
				has_key_r = true
		elif ev is InputEventJoypadButton:
			if (ev as InputEventJoypadButton).button_index == JOY_BUTTON_X:
				has_joy_x = true
	assert_true(has_key_r, "reload must have default KEY_R binding after reset.")
	assert_true(has_joy_x, "reload must have default JOY_BUTTON_X binding after reset.")


## Verifies single-bound exit conflicts block Replace on occupied slots while allowing Swap.
func test_single_bound_exit_conflict_occupied_slot_blocks_replace_allows_swap() -> void:
	InputMap.action_erase_events("exit")
	InputMap.action_add_event("exit", _make_key(KEY_P))
	InputMap.action_erase_events("interact")
	InputMap.action_add_event("interact", _make_key(KEY_E))
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_CONTROLS, "exit", InputMap.action_get_events("exit")
	)

	var interact_btn: Button = _find_slot_button("interact", 0)
	assert_not_null(interact_btn)

	# Trigger conflict with single-bound exit on occupied interact slot 0.
	_panel._on_remap_button_toggled(true, interact_btn, "interact", 0)
	_panel._finalize_gesture_remap(_make_key(KEY_P, "single_tap"))
	assert_true(_panel.conflict_dialog.visible)
	assert_false(
		_panel.conflict_dialog.get_ok_button().disabled,
		"Swap must stay enabled when the target slot is occupied."
	)
	assert_true(
		_panel._conflict_replace_button.disabled,
		"Replace must be disabled when it would leave exit with zero bindings."
	)
	assert_true(
		_panel.conflict_dialog.dialog_text.contains("Replace is unavailable"),
		"Conflict dialog body should explain why Replace is unavailable."
	)

	# Direct resolve_conflict_replace call must still cancel without unbinding exit.
	_panel.conflict_dialog.hide()
	_panel.resolve_conflict_replace(true)
	assert_eq(InputMap.action_get_events("exit").size(), 1)
	assert_eq((InputMap.action_get_events("exit")[0] as InputEventKey).physical_keycode, KEY_P)
	assert_eq((InputMap.action_get_events("interact")[0] as InputEventKey).physical_keycode, KEY_E)
	var saved_exit: Variant = GlobalSettings.get_setting(
		SettingsSchema.SECTION_CONTROLS, "exit", null
	)
	assert_true(
		saved_exit is Array and (saved_exit as Array).size() == 1,
		"Blocked Replace must not persist an empty exit mapping."
	)

	# Swap on occupied slot succeeds and keeps exit bound with the previous target event.
	_panel._on_remap_button_toggled(true, interact_btn, "interact", 0)
	_panel._finalize_gesture_remap(_make_key(KEY_P, "single_tap"))
	assert_true(_panel.conflict_dialog.visible)
	_panel.conflict_dialog.hide()
	_panel.conflict_dialog.confirmed.emit()
	assert_eq((InputMap.action_get_events("interact")[0] as InputEventKey).physical_keycode, KEY_P)
	assert_eq(InputMap.action_get_events("exit").size(), 1)
	assert_eq((InputMap.action_get_events("exit")[0] as InputEventKey).physical_keycode, KEY_E)


## Verifies single-bound exit conflicts on empty slots disable Swap and Replace, focus Cancel,
## and block direct resolution calls without saving an empty exit mapping.
func test_single_bound_exit_empty_slot_blocks_swap_replace_and_focuses_cancel() -> void:
	InputMap.action_erase_events("exit")
	InputMap.action_add_event("exit", _make_key(KEY_P))
	InputMap.action_erase_events("interact")
	InputMap.action_add_event("interact", _make_key(KEY_E))
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_CONTROLS, "exit", InputMap.action_get_events("exit")
	)

	var interact_slot_1: Button = _find_slot_button("interact", 1)
	assert_not_null(interact_slot_1)

	# Trigger conflict with single-bound exit on empty secondary slot 1.
	_panel._on_remap_button_toggled(true, interact_slot_1, "interact", 1)
	_panel._finalize_gesture_remap(_make_key(KEY_P, "single_tap"))
	assert_true(_panel.conflict_dialog.visible)
	assert_true(
		_panel.conflict_dialog.get_ok_button().disabled,
		"Swap must be disabled when swapping with an empty slot would unbind exit."
	)
	assert_true(
		_panel._conflict_replace_button.disabled,
		"Replace must be disabled when it would unbind exit."
	)
	assert_true(
		_panel.conflict_dialog.get_cancel_button().has_focus(),
		"Cancel button must receive focus when Swap is disabled."
	)
	assert_true(
		_panel.conflict_dialog.dialog_text.contains("Swap and Replace are unavailable"),
		"Conflict dialog body should explain why Swap and Replace are unavailable."
	)

	# Direct resolve_conflict_swap call must cancel without stripping exit.
	_panel.conflict_dialog.hide()
	_panel.resolve_conflict_swap(true)
	assert_eq(InputMap.action_get_events("exit").size(), 1)
	assert_eq((InputMap.action_get_events("exit")[0] as InputEventKey).physical_keycode, KEY_P)
	assert_eq(InputMap.action_get_events("interact").size(), 1)
	var saved_exit: Variant = GlobalSettings.get_setting(
		SettingsSchema.SECTION_CONTROLS, "exit", null
	)
	assert_true(
		saved_exit is Array and (saved_exit as Array).size() == 1,
		"Blocked empty-slot Swap must not persist an empty exit mapping."
	)

	# Direct resolve_conflict_replace on empty slot must also cancel without stripping exit.
	_panel._on_remap_button_toggled(true, interact_slot_1, "interact", 1)
	_panel._finalize_gesture_remap(_make_key(KEY_P, "single_tap"))
	_panel.conflict_dialog.hide()
	_panel.resolve_conflict_replace(true)
	assert_eq(InputMap.action_get_events("exit").size(), 1)
	assert_eq((InputMap.action_get_events("exit")[0] as InputEventKey).physical_keycode, KEY_P)
	assert_eq(InputMap.action_get_events("interact").size(), 1)


## Verifies two-bound exit conflicts allow both Swap and Replace, and dialog buttons re-enable
## when ConflictDialog is reused for normal conflicts after a blocked conflict.
func test_two_bound_exit_conflict_and_conflict_dialog_button_reenabling() -> void:
	# First trigger a blocked conflict to disable both Swap and Replace on ConflictDialog.
	InputMap.action_erase_events("exit")
	InputMap.action_add_event("exit", _make_key(KEY_P))
	InputMap.action_erase_events("interact")
	InputMap.action_add_event("interact", _make_key(KEY_E))
	var interact_slot_1: Button = _find_slot_button("interact", 1)
	_panel._on_remap_button_toggled(true, interact_slot_1, "interact", 1)
	_panel._finalize_gesture_remap(_make_key(KEY_P, "single_tap"))
	assert_true(_panel.conflict_dialog.get_ok_button().disabled)
	assert_true(_panel._conflict_replace_button.disabled)
	_panel.conflict_dialog.hide()
	_panel.conflict_dialog.canceled.emit()

	# Now give exit 2 bindings -> both Swap and Replace must be re-enabled and allowed.
	InputMap.action_add_event("exit", _make_joy_button(JOY_BUTTON_START, false))
	_panel._on_remap_button_toggled(true, interact_slot_1, "interact", 1)
	_panel._finalize_gesture_remap(_make_key(KEY_P, "single_tap"))
	assert_true(_panel.conflict_dialog.visible)
	assert_false(
		_panel.conflict_dialog.get_ok_button().disabled,
		"Swap must be re-enabled when exit has 2 bindings."
	)
	assert_false(
		_panel._conflict_replace_button.disabled,
		"Replace must be re-enabled when exit has 2 bindings."
	)

	# Replace succeeds and leaves exit with its remaining binding (JOY_BUTTON_START).
	_panel.conflict_dialog.custom_action.emit(&"replace")
	assert_false(_panel.conflict_dialog.visible)
	assert_eq(InputMap.action_get_events("exit").size(), 1)
	assert_true(InputMap.action_get_events("exit")[0] is InputEventJoypadButton)
	assert_eq(InputMap.action_get_events("interact").size(), 2)
	assert_eq((InputMap.action_get_events("interact")[1] as InputEventKey).physical_keycode, KEY_P)


## Verifies ResetConfirmDialog focuses Cancel rather than Reset when opened.
func test_reset_dialog_focuses_cancel_button() -> void:
	_panel.request_reset_to_defaults()
	assert_true(_panel.reset_confirm_dialog.visible)
	assert_true(
		_panel.reset_confirm_dialog.get_cancel_button().has_focus(),
		"ResetConfirmDialog must focus Cancel by default to prevent accidental resets."
	)
	assert_false(
		_panel.reset_confirm_dialog.get_ok_button().has_focus(),
		"ResetConfirmDialog must not focus Reset (OK) by default."
	)
	_panel.reset_confirm_dialog.hide()
	_panel.reset_confirm_dialog.canceled.emit()
