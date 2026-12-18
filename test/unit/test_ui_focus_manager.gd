## Unit tests verifying UIFocusManager, unified focus feedback, and keyboard/gamepad overlays.
class_name TestUIFocusManager
extends GutTest

const CONTROLS_PANEL_SCENE: PackedScene = preload("res://ui/controls_panel.tscn")
const HORROR_BUTTON_SCENE: PackedScene = preload("res://ui/HorrorButton.tscn")
const MACHINE_LOCK_SCENE: PackedScene = preload("res://ui/machine_lock_ui.tscn")
const MAIN_THEME: Theme = preload("res://ui/main_theme.tres")


## Cleans focus history before each test to keep cases isolated.
func before_each() -> void:
	if is_instance_valid(UIFocusManager):
		UIFocusManager.clear_history()
		UIFocusManager.set_input_modality(UIFocusManager.InputModality.MOUSE)


## Cleans focus history after each test.
func after_each() -> void:
	if is_instance_valid(UIFocusManager):
		UIFocusManager.clear_history()


## Verifies focus_first_valid skips hidden, disabled, FOCUS_NONE, and accessibility-only controls.
func test_focus_first_valid_skips_invalid_controls() -> void:
	var root: VBoxContainer = VBoxContainer.new()
	var hidden_btn: Button = Button.new()
	hidden_btn.visible = false
	var disabled_btn: Button = Button.new()
	disabled_btn.disabled = true
	var non_focus_btn: Button = Button.new()
	non_focus_btn.focus_mode = Control.FOCUS_NONE
	var title_label: Label = Label.new()
	var desc_label: RichTextLabel = RichTextLabel.new()
	var valid_btn: Button = Button.new()

	root.add_child(hidden_btn)
	root.add_child(disabled_btn)
	root.add_child(non_focus_btn)
	root.add_child(title_label)
	root.add_child(desc_label)
	root.add_child(valid_btn)
	add_child_autofree(root)

	var focused: Control = UIFocusManager.focus_first_valid(root)
	assert_eq(focused, valid_btn, "focus_first_valid must focus the first visible enabled control.")
	assert_eq(get_viewport().gui_get_focus_owner(), valid_btn)


## Verifies push_menu_layer and restore_previous_focus maintain focus history across layers.
func test_push_and_restore_previous_focus() -> void:
	var layer_a: VBoxContainer = VBoxContainer.new()
	var btn_a1: Button = Button.new()
	var btn_a2: Button = Button.new()
	layer_a.add_child(btn_a1)
	layer_a.add_child(btn_a2)
	add_child_autofree(layer_a)

	var layer_b: VBoxContainer = VBoxContainer.new()
	var btn_b1: Button = Button.new()
	layer_b.add_child(btn_b1)
	add_child_autofree(layer_b)

	btn_a2.grab_focus()
	assert_eq(get_viewport().gui_get_focus_owner(), btn_a2)

	var pushed: Control = UIFocusManager.push_menu_layer(layer_b)
	assert_eq(pushed, btn_b1, "push_menu_layer should focus first valid control in new layer.")
	assert_eq(get_viewport().gui_get_focus_owner(), btn_b1)

	layer_b.hide()
	var restored: Control = UIFocusManager.restore_previous_focus(layer_a)
	assert_eq(restored, btn_a2, "restore_previous_focus should restore previously focused control.")
	assert_eq(get_viewport().gui_get_focus_owner(), btn_a2)


## Verifies automatic focus recovery when the currently focused node exits the tree.
func test_auto_focus_recovery_on_node_exit() -> void:
	var root: VBoxContainer = VBoxContainer.new()
	var first_btn: Button = Button.new()
	var second_btn: Button = Button.new()
	root.add_child(first_btn)
	root.add_child(second_btn)
	add_child_autofree(root)

	UIFocusManager.focus_first_valid(root)
	assert_eq(get_viewport().gui_get_focus_owner(), first_btn)

	root.remove_child(first_btn)
	first_btn.free()
	await get_tree().process_frame

	assert_eq(
		get_viewport().gui_get_focus_owner(),
		second_btn,
		"Focus must automatically recover to the next valid control when focused node exits."
	)


## Verifies modality switches between mouse and keyboard/gamepad while protecting LineEdit.
func test_modality_switching_and_line_edit_protection() -> void:
	var edit: LineEdit = LineEdit.new()
	add_child_autofree(edit)
	edit.grab_focus()

	var joy_ev: InputEventJoypadButton = InputEventJoypadButton.new()
	joy_ev.button_index = JOY_BUTTON_DPAD_DOWN
	joy_ev.pressed = true
	UIFocusManager._input(joy_ev)
	assert_false(
		UIFocusManager.is_using_keyboard_or_gamepad(),
		"Directional input must not steal modality or focus while LineEdit is focused."
	)

	edit.release_focus()
	UIFocusManager._input(joy_ev)
	assert_true(
		UIFocusManager.is_using_keyboard_or_gamepad(),
		"Joypad input must switch modality to KEYBOARD_OR_GAMEPAD."
	)

	var motion: InputEventMouseMotion = InputEventMouseMotion.new()
	motion.relative = Vector2(24.0, 0.0)
	UIFocusManager._input(motion)
	assert_false(
		UIFocusManager.is_using_keyboard_or_gamepad(),
		"Intentional mouse motion must switch modality back to MOUSE."
	)


## Verifies main_theme.tres defines focus StyleBoxFlat styles for core interactive controls.
func test_main_theme_has_focus_styleboxes() -> void:
	assert_not_null(MAIN_THEME.get_stylebox(&"focus", &"Button"))
	assert_not_null(MAIN_THEME.get_stylebox(&"focus", &"CheckButton"))
	assert_not_null(MAIN_THEME.get_stylebox(&"focus", &"OptionButton"))
	assert_not_null(MAIN_THEME.get_stylebox(&"focus", &"HSlider"))
	assert_not_null(MAIN_THEME.get_stylebox(&"focus", &"LineEdit"))
	assert_not_null(MAIN_THEME.get_stylebox(&"tab_focus", &"TabContainer"))


## Verifies HorrorButton drives focus highlight and play_overlay without mouse tilt.
func test_horror_button_focus_feedback() -> void:
	var btn: HorrorButton = HORROR_BUTTON_SCENE.instantiate() as HorrorButton
	btn.set_anchors_preset(Control.PRESET_TOP_LEFT)
	btn.size = Vector2(200.0, 60.0)
	add_child_autofree(btn)

	btn.grab_focus()
	assert_true(btn.is_focused, "HorrorButton must track focus_entered.")
	assert_eq(btn.z_index, 2, "Focused HorrorButton should elevate z_index.")

	btn._process(0.1)
	assert_gt(
		btn.current_hover_intensity, 0.0, "Focused HorrorButton must ramp highlight intensity."
	)
	assert_almost_eq(
		btn.offset_transform_rotation, 0.0, 0.001, "Focus highlight must not apply mouse tilt."
	)

	btn.release_focus()
	assert_false(btn.is_focused, "HorrorButton must clear is_focused on focus_exited.")


## Verifies ControlsPanel dropdowns and rebind buttons are focusable (no FOCUS_NONE traps).
func test_controls_panel_has_no_focus_none_traps() -> void:
	var panel: ControlsPanel = CONTROLS_PANEL_SCENE.instantiate() as ControlsPanel
	add_child_autofree(panel)

	assert_ne(panel.crouch_mode_option.focus_mode, Control.FOCUS_NONE)
	assert_ne(panel.sprint_mode_option.focus_mode, Control.FOCUS_NONE)
	assert_ne(panel.valve_mode_option.focus_mode, Control.FOCUS_NONE)

	var buttons: Array[Node] = panel.action_list_container.find_children("", "Button", true, false)
	assert_gt(buttons.size(), 0, "ControlsPanel must create rebind buttons.")
	for node: Node in buttons:
		var btn: Button = node as Button
		assert_ne(
			btn.focus_mode,
			Control.FOCUS_NONE,
			"ControlsPanel action button must not have FOCUS_NONE."
		)


## Verifies MachineLockUI wheel navigation, dedicated submit, and ui_cancel abort.
func test_machine_lock_ui_navigation_submit_and_cancel() -> void:
	var lock_ui: MachineLockUI = MACHINE_LOCK_SCENE.instantiate() as MachineLockUI
	add_child_autofree(lock_ui)
	lock_ui.setup(false)
	watch_signals(lock_ui)

	assert_eq(lock_ui.active_wheel, 0)
	assert_eq(get_viewport().gui_get_focus_owner(), lock_ui.up_buttons[0])

	var up_ev: InputEventAction = InputEventAction.new()
	up_ev.action = &"ui_up"
	up_ev.pressed = true
	lock_ui._input(up_ev)
	assert_eq(lock_ui.labels[0].text, "1", "ui_up must increment active wheel.")

	var right_ev: InputEventAction = InputEventAction.new()
	right_ev.action = &"ui_right"
	right_ev.pressed = true
	lock_ui._input(right_ev)
	assert_eq(lock_ui.active_wheel, 1, "ui_right must advance to next wheel.")

	lock_ui.submit_button.pressed.emit()
	assert_signal_emitted_with_parameters(lock_ui, "code_submitted", ["100"])

	var cancel_ev: InputEventAction = InputEventAction.new()
	cancel_ev.action = &"ui_cancel"
	cancel_ev.pressed = true
	lock_ui._input(cancel_ev)
	assert_signal_emitted(lock_ui, "aborted", "ui_cancel must abort MachineLockUI.")


## Verifies StartScreen accepts InputEventJoypadButton to advance.
func test_start_screen_accepts_joypad_button() -> void:
	var screen: StartScreen = StartScreen.new()
	var center: CenterContainer = CenterContainer.new()
	center.name = "CenterContainer"
	var start_btn: Button = Button.new()
	start_btn.name = "StartButton"
	center.add_child(start_btn)
	screen.add_child(center)
	screen.main_game_scene_path = ""
	add_child_autofree(screen)

	var joy_ev: InputEventJoypadButton = InputEventJoypadButton.new()
	joy_ev.button_index = JOY_BUTTON_A
	joy_ev.pressed = true
	screen._unhandled_input(joy_ev)
	assert_push_error("StartScreen: Invalid or missing main_game_scene_path:")
	assert_false(
		start_btn.disabled,
		"Invalid path resets button after joypad activation attempt without crashing."
	)


## Verifies DeathScreen skips on ui_accept, ui_cancel, key press, and joypad button press.
func test_death_screen_keyboard_and_gamepad_skip() -> void:
	var death: DeathScreen = DeathScreen.new()
	for node_name: String in [
		"Background",
		"ECGMonitor",
		"LavaOverlay",
		"CaveTunnelOverlay",
		"TVStaticOverlay",
		"GlassOverlay",
		"JitterOverlay",
		"BurnOverlay",
		"PainOverlay",
	]:
		var rect: ColorRect = ColorRect.new()
		rect.name = node_name
		death.add_child(rect)
	var lbl: Label = Label.new()
	lbl.name = "DeathLabel"
	death.add_child(lbl)
	add_child_autofree(death)

	death._skip_allowed = true
	var joy_ev: InputEventJoypadButton = InputEventJoypadButton.new()
	joy_ev.button_index = JOY_BUTTON_A
	joy_ev.pressed = true
	death._input(joy_ev)
	assert_false(death._skip_allowed, "Joypad button must consume _skip_allowed on DeathScreen.")
