## Unit tests for ControlsPanel conflict swap modal, confirmed full reset, and live glyph refresh.
class_name TestControlsPanel
extends GutTest

const CONTROLS_PANEL_SCENE: PackedScene = preload("res://ui/controls_panel.tscn")

var _panel: ControlsPanel = null
var _saved_actions: Dictionary[String, Array] = {}
var _saved_mouse_sens: float = 1.0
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
	add_child_autofree(acc_section)

	# Mutate bindings and all control settings away from defaults.
	InputMap.action_erase_events("jump")
	InputMap.action_add_event("jump", _make_key(KEY_K))
	GlobalSettings.save_setting("Controls", "mouse_sensitivity", 3.25)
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
