## Unit tests for FallbackStarterBanner layer ordering, pause visibility,
## cursor-gated actions, dismiss hotkey, dynamic InputHelper hints, and cancel copy.
class_name TestFallbackBanner
extends GutTest

const SDK_STARTER_SCENE_PATH: String = "res://levels/sdk_starter.tscn"
const FALLBACK_BLOCKOUT_SCENE_PATH: String = "res://levels/fallback_blockout.tscn"

var _initial_paused: bool = false
var _initial_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_VISIBLE
var _saved_actions: Dictionary[StringName, Array] = {}


func before_each() -> void:
	_initial_paused = get_tree().paused
	_initial_mouse_mode = Input.mouse_mode
	_saved_actions.clear()
	get_tree().paused = false


func after_each() -> void:
	for action: StringName in _saved_actions.keys():
		if InputMap.has_action(action):
			InputMap.action_erase_events(action)
			var events: Array = _saved_actions[action]
			for ev: Variant in events:
				if ev is InputEvent:
					InputMap.action_add_event(action, ev as InputEvent)
	_saved_actions.clear()
	get_tree().paused = _initial_paused
	Input.mouse_mode = _initial_mouse_mode


func _backup_action(action: StringName) -> void:
	if _saved_actions.has(action):
		return
	if InputMap.has_action(action):
		_saved_actions[action] = InputMap.action_get_events(action).duplicate()


func _rebind_action_to_key(action: StringName, keycode: Key) -> void:
	_backup_action(action)
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	InputMap.action_erase_events(action)
	var ev: InputEventKey = InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	InputMap.action_add_event(action, ev)


func _create_banner() -> FallbackStarterBanner:
	var banner: FallbackStarterBanner = FallbackStarterBanner.new()
	add_child_autofree(banner)
	return banner


## Verifies layer sits above gameplay HUD and below MainMenu (layer 100) with PROCESS_MODE_ALWAYS.
func test_layer_ordering_and_process_mode() -> void:
	var banner: FallbackStarterBanner = _create_banner()
	assert_eq(banner.layer, 10, "FallbackStarterBanner should use layer 10.")
	assert_lt(banner.layer, 100, "FallbackStarterBanner must draw below MainMenu (layer 100).")
	assert_gt(banner.layer, 0, "FallbackStarterBanner must draw above default gameplay HUD.")
	assert_eq(
		banner.process_mode,
		Node.PROCESS_MODE_ALWAYS,
		"FallbackStarterBanner must keep PROCESS_MODE_ALWAYS to react to pause changes.",
	)


## Verifies BannerMargin hides on pause, reappears on unpause, and stays hidden if dismissed first.
func test_pause_visibility_and_dismissal_persistence() -> void:
	var banner: FallbackStarterBanner = _create_banner()
	var margin: MarginContainer = banner.get_node("BannerMargin") as MarginContainer
	assert_not_null(margin, "BannerMargin child must exist.")
	assert_true(margin.visible, "BannerMargin should be visible initially while unpaused.")

	get_tree().paused = true
	banner._process(0.0)
	assert_false(margin.visible, "BannerMargin must hide while SceneTree is paused.")

	get_tree().paused = false
	banner._process(0.0)
	assert_true(margin.visible, "BannerMargin should reappear on unpause when not dismissed.")

	# Dismiss before pausing and confirm unpausing keeps the banner hidden.
	var hide_buttons: Array[Node] = banner.find_children("", "Button", true, false)
	var clicked: bool = false
	for btn_node: Node in hide_buttons:
		var btn: Button = btn_node as Button
		if btn != null and btn.text == "Hide":
			btn.pressed.emit()
			clicked = true
			break
	assert_true(clicked, "Hide button should exist inside FallbackStarterBanner.")
	assert_true(banner.is_dismissed(), "Clicking Hide should mark banner as dismissed.")
	assert_false(margin.visible, "Clicking Hide should hide BannerMargin.")

	get_tree().paused = true
	banner._process(0.0)
	assert_false(margin.visible, "Dismissed banner must stay hidden during pause.")

	get_tree().paused = false
	banner._process(0.0)
	assert_false(
		margin.visible,
		"Dismissed banner must remain hidden after resuming gameplay until toggled again.",
	)


## Verifies ActionsRow is only shown when Input.mouse_mode is MOUSE_MODE_VISIBLE.
func test_actions_row_gated_on_cursor_visibility() -> void:
	var banner: FallbackStarterBanner = _create_banner()
	var actions_row: HBoxContainer = banner.find_child("ActionsRow", true, false) as HBoxContainer
	assert_not_null(actions_row, "ActionsRow child must exist.")

	banner.update_actions_visibility(Input.MOUSE_MODE_CAPTURED)
	assert_false(
		actions_row.visible,
		"ActionsRow must be hidden while mouse is captured so buttons are not unclickable.",
	)

	banner.update_actions_visibility(Input.MOUSE_MODE_CONFINED_HIDDEN)
	assert_false(
		actions_row.visible,
		"ActionsRow must stay hidden when cursor is not MOUSE_MODE_VISIBLE.",
	)

	banner.update_actions_visibility(Input.MOUSE_MODE_VISIBLE)
	assert_true(
		actions_row.visible,
		"ActionsRow must be visible when mouse cursor is MOUSE_MODE_VISIBLE.",
	)


## Verifies dismiss_key toggles visibility when unpaused and is ignored while paused.
func test_dismiss_key_toggle_and_pause_guard() -> void:
	var banner: FallbackStarterBanner = _create_banner()
	var margin: MarginContainer = banner.get_node("BannerMargin") as MarginContainer
	assert_eq(banner.dismiss_key, KEY_H, "Default dismiss_key should be KEY_H.")

	var key_event: InputEventKey = InputEventKey.new()
	key_event.pressed = true
	key_event.keycode = KEY_H

	# Pressing dismiss_key while paused must not toggle dismissal.
	get_tree().paused = true
	banner._process(0.0)
	banner._unhandled_input(key_event)
	assert_false(
		banner.is_dismissed(),
		"dismiss_key must not toggle dismissal while paused.",
	)

	get_tree().paused = false
	banner._process(0.0)
	assert_true(margin.visible, "BannerMargin should be visible after unpausing.")

	# Pressing dismiss_key while unpaused hides the banner.
	banner._unhandled_input(key_event)
	assert_true(banner.is_dismissed(), "dismiss_key should dismiss banner while unpaused.")
	assert_false(margin.visible, "BannerMargin should hide after dismiss_key press.")

	# Pressing dismiss_key again restores the banner.
	banner._unhandled_input(key_event)
	assert_false(banner.is_dismissed(), "Second dismiss_key press should restore banner.")
	assert_true(margin.visible, "BannerMargin should reappear after second dismiss_key press.")


## Verifies dynamic InputHelper labels, unbound/missing fallbacks, device signal, and unpause sync.
func test_dynamic_input_helper_labels_and_fallbacks() -> void:
	_rebind_action_to_key(&"forward", KEY_Z)
	_rebind_action_to_key(&"left", KEY_Q)
	_rebind_action_to_key(&"backward", KEY_S)
	_rebind_action_to_key(&"right", KEY_D)
	_rebind_action_to_key(&"jump", KEY_J)
	_rebind_action_to_key(&"sprint", KEY_K)
	_rebind_action_to_key(&"crouch", KEY_C)
	_rebind_action_to_key(&"ui_cancel", KEY_TAB)

	var banner: FallbackStarterBanner = _create_banner()
	var controls_label: Label = banner.find_child("ControlsLabel", true, false) as Label
	assert_not_null(controls_label, "ControlsLabel child must exist.")
	assert_string_contains(controls_label.text, "Move: ZQSD")
	assert_string_contains(controls_label.text, "Jump: J")
	assert_string_contains(controls_label.text, "Sprint: K")
	assert_string_contains(controls_label.text, "Crouch: C")
	assert_string_contains(controls_label.text, "Pause: Tab")
	assert_string_contains(controls_label.text, "Hide: H")

	# Rebind jump while paused and verify unpausing refreshes the hint text.
	get_tree().paused = true
	banner._process(0.0)
	_rebind_action_to_key(&"jump", KEY_B)
	get_tree().paused = false
	banner._process(0.0)
	assert_string_contains(
		controls_label.text,
		"Jump: B",
		"Unpausing should refresh control hints from InputHelper.",
	)

	# Rebind sprint and emit InputHelper.active_device_changed to verify live signal refresh.
	_rebind_action_to_key(&"sprint", KEY_V)
	InputHelper.active_device_changed.emit(InputHelper.InputDeviceType.KEYBOARD_MOUSE, 0)
	assert_string_contains(
		controls_label.text,
		"Sprint: V",
		"InputHelper.active_device_changed should refresh control hints.",
	)

	# Erase an action binding and confirm fallback label is used rather than an empty string.
	InputMap.action_erase_events(&"crouch")
	banner.refresh_controls_hint()
	assert_string_contains(
		controls_label.text,
		"Crouch: Ctrl",
		"Unbound action should fall back cleanly to default key label.",
	)

	# Unavailable InputHelper (null) should fall back cleanly to default key labels.
	var fallback_text: String = banner.build_controls_hint(null)
	assert_string_contains(fallback_text, "Move: WASD")
	assert_string_contains(fallback_text, "Jump: Space")
	assert_string_contains(fallback_text, "Sprint: Shift")
	assert_string_contains(fallback_text, "Crouch: Ctrl")
	assert_string_contains(fallback_text, "Pause: Esc")
	assert_string_contains(fallback_text, "Hide: H")


## Verifies cancel_action_label default ("Pause") and scene override ("Cursor") in fallback scenes.
func test_cancel_action_label_override_and_scene_config() -> void:
	var banner: FallbackStarterBanner = _create_banner()
	var controls_label: Label = banner.find_child("ControlsLabel", true, false) as Label
	assert_eq(banner.cancel_action_label, "Pause")
	assert_string_contains(controls_label.text, "Pause:")

	banner.cancel_action_label = "Cursor"
	assert_string_contains(controls_label.text, "Cursor:")
	assert_false(controls_label.text.contains("Pause:"))

	assert_eq(
		_get_scene_banner_cancel_label(SDK_STARTER_SCENE_PATH),
		"Pause",
		"sdk_starter.tscn FallbackBanner should label ui_cancel as Pause.",
	)
	assert_eq(
		_get_scene_banner_cancel_label(FALLBACK_BLOCKOUT_SCENE_PATH),
		"Cursor",
		"fallback_blockout.tscn FallbackBanner should label ui_cancel as Cursor.",
	)


func _get_scene_banner_cancel_label(scene_path: String) -> String:
	var packed: PackedScene = load(scene_path) as PackedScene
	assert_not_null(packed, "Expected fallback scene to load: %s" % scene_path)
	if packed == null:
		return ""
	var state: SceneState = packed.get_state()
	for node_idx: int in range(state.get_node_count()):
		if state.get_node_name(node_idx) != &"FallbackBanner":
			continue
		for prop_idx: int in range(state.get_node_property_count(node_idx)):
			if state.get_node_property_name(node_idx, prop_idx) == &"cancel_action_label":
				return str(state.get_node_property_value(node_idx, prop_idx))
		return "Pause"
	return ""
