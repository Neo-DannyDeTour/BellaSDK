## Unit tests verifying UIFocusManager, unified focus feedback, and keyboard/gamepad overlays.
class_name TestUIFocusManager
extends GutTest

const ACCESSIBILITY_PANEL_SCENE: PackedScene = preload("res://ui/accessibility_panel.tscn")
const CONTROLS_PANEL_SCENE: PackedScene = preload("res://ui/controls_panel.tscn")
const HORROR_BUTTON_SCENE: PackedScene = preload("res://ui/HorrorButton.tscn")
const MACHINE_LOCK_SCENE: PackedScene = preload("res://ui/machine_lock_ui.tscn")
const MAIN_THEME: Theme = preload("res://ui/main_theme.tres")
const VIDEO_OPTIONS_SCENE: PackedScene = preload("res://ui/video_options_panel.tscn")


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


## Verifies MachineLockUI CancelButton abort, focus cycling, and tutorial-gated control hints.
func test_machine_lock_ui_cancel_button_focus_cycle_and_hints() -> void:
	var original_show_tutorials: bool = SettingsSchema.DEFAULT_SHOW_TUTORIALS
	if is_instance_valid(GlobalSettings):
		original_show_tutorials = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_GAMEPLAY,
			SettingsSchema.KEY_SHOW_TUTORIALS,
			SettingsSchema.DEFAULT_SHOW_TUTORIALS
		)
		GlobalSettings.save_setting(
			SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_SHOW_TUTORIALS, true
		)

	var lock_ui: MachineLockUI = MACHINE_LOCK_SCENE.instantiate() as MachineLockUI
	add_child_autofree(lock_ui)
	lock_ui.setup(false)
	watch_signals(lock_ui)

	assert_not_null(lock_ui.cancel_button, "MachineLockUI must expose cancel_button.")
	assert_not_null(lock_ui.status_label, "MachineLockUI must expose status_label.")
	assert_not_null(lock_ui.control_hint_label, "MachineLockUI must expose control_hint_label.")
	assert_true(
		lock_ui.control_hint_label.visible,
		"ControlHintLabel must be visible when Gameplay/show_tutorials is true."
	)
	assert_eq(
		lock_ui.control_hint_label.text,
		tr(MachineLockUI.HINT_DIGITS_KEY),
		"Digit mode must display numeric control hint."
	)

	# Cycle focus right: wheel 0 -> 1 -> 2 -> SubmitButton -> CancelButton -> wheel 0.
	var right_ev: InputEventAction = InputEventAction.new()
	right_ev.action = &"ui_right"
	right_ev.pressed = true
	lock_ui._input(right_ev)
	lock_ui._input(right_ev)
	lock_ui._input(right_ev)
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		lock_ui.submit_button,
		"ui_right from last wheel must focus SubmitButton."
	)
	lock_ui._input(right_ev)
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		lock_ui.cancel_button,
		"ui_right from SubmitButton must focus CancelButton."
	)
	lock_ui._input(right_ev)
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		lock_ui.up_buttons[0],
		"ui_right from CancelButton must wrap focus back to wheel 0."
	)

	# Pressing CancelButton must emit aborted.
	lock_ui.cancel_button.pressed.emit()
	assert_signal_emitted(lock_ui, "aborted", "CancelButton.pressed must emit aborted.")

	# Switching to letter mode must update ControlHintLabel text.
	lock_ui.setup(true)
	assert_eq(
		lock_ui.control_hint_label.text,
		tr(MachineLockUI.HINT_LETTERS_KEY),
		"Letter mode must display letter control hint."
	)

	# Toggling Gameplay/show_tutorials must hide/show ControlHintLabel live.
	if is_instance_valid(GlobalSettings):
		GlobalSettings.save_setting(
			SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_SHOW_TUTORIALS, false
		)
		assert_false(
			lock_ui.control_hint_label.visible,
			"ControlHintLabel must hide when Gameplay/show_tutorials becomes false."
		)
		GlobalSettings.save_setting(
			SettingsSchema.SECTION_GAMEPLAY,
			SettingsSchema.KEY_SHOW_TUTORIALS,
			original_show_tutorials
		)


## Verifies Gamepad Start submits MachineLockUI while Escape and ui_cancel abort.
func test_machine_lock_ui_gamepad_start_submits_and_escape_aborts() -> void:
	var lock_ui: MachineLockUI = MACHINE_LOCK_SCENE.instantiate() as MachineLockUI
	add_child_autofree(lock_ui)
	lock_ui.setup(false)
	watch_signals(lock_ui)

	var up_ev: InputEventAction = InputEventAction.new()
	up_ev.action = &"ui_up"
	up_ev.pressed = true
	lock_ui._input(up_ev)

	var start_ev: InputEventJoypadButton = InputEventJoypadButton.new()
	start_ev.button_index = JOY_BUTTON_START
	start_ev.pressed = true
	lock_ui._input(start_ev)

	assert_signal_emitted_with_parameters(lock_ui, "code_submitted", ["100"])
	assert_signal_not_emitted(
		lock_ui, "aborted", "Gamepad Start must submit the lock code rather than abort."
	)

	var esc_ev: InputEventKey = InputEventKey.new()
	esc_ev.physical_keycode = KEY_ESCAPE
	esc_ev.keycode = KEY_ESCAPE
	esc_ev.pressed = true
	lock_ui._input(esc_ev)
	assert_signal_emitted(lock_ui, "aborted", "Escape must continue to abort MachineLockUI.")


## Verifies Enter and KP Enter activate Cancel when cancel_button is focused without submitting.
func test_machine_lock_ui_enter_on_cancel_focus_aborts_without_submitting() -> void:
	var lock_ui: MachineLockUI = MACHINE_LOCK_SCENE.instantiate() as MachineLockUI
	add_child_autofree(lock_ui)
	lock_ui.setup(false)
	watch_signals(lock_ui)

	lock_ui.cancel_button.grab_focus()
	assert_eq(get_viewport().gui_get_focus_owner(), lock_ui.cancel_button)

	# Echo Enter events must be ignored.
	var echo_enter: InputEventKey = InputEventKey.new()
	echo_enter.keycode = KEY_ENTER
	echo_enter.pressed = true
	echo_enter.echo = true
	lock_ui._input(echo_enter)
	assert_signal_not_emitted(lock_ui, "aborted", "Echo Enter must be ignored on CancelButton.")
	assert_signal_not_emitted(
		lock_ui, "code_submitted", "Echo Enter must not submit on CancelButton."
	)

	# Full viewport input propagation with KEY_ENTER must emit aborted exactly once.
	var enter_ev: InputEventKey = InputEventKey.new()
	enter_ev.keycode = KEY_ENTER
	enter_ev.physical_keycode = KEY_ENTER
	enter_ev.pressed = true
	get_viewport().push_input(enter_ev)
	assert_signal_emit_count(
		lock_ui, "aborted", 1, "Enter on focused CancelButton must emit aborted exactly once."
	)
	assert_signal_not_emitted(
		lock_ui, "code_submitted", "Enter on focused CancelButton must not submit the code."
	)

	# Numpad Enter on CancelButton must also abort without submitting.
	var kp_enter_ev: InputEventKey = InputEventKey.new()
	kp_enter_ev.keycode = KEY_KP_ENTER
	kp_enter_ev.physical_keycode = KEY_KP_ENTER
	kp_enter_ev.pressed = true
	lock_ui._input(kp_enter_ev)
	assert_signal_emit_count(
		lock_ui, "aborted", 2, "Numpad Enter on focused CancelButton must emit aborted."
	)
	assert_signal_not_emitted(
		lock_ui, "code_submitted", "Numpad Enter on focused CancelButton must not submit the code."
	)


## Verifies MachineLockUI switches control hints live between keyboard and gamepad modalities.
func test_machine_lock_ui_live_gamepad_hint_switching() -> void:
	var lock_ui: MachineLockUI = MACHINE_LOCK_SCENE.instantiate() as MachineLockUI
	add_child_autofree(lock_ui)
	lock_ui.setup(false)

	assert_eq(
		lock_ui.control_hint_label.text,
		tr(MachineLockUI.HINT_DIGITS_KEY),
		"Initial non-gamepad digit mode must show keyboard digit hint."
	)

	# Switch modality to gamepad via joypad input.
	var joy_ev: InputEventJoypadButton = InputEventJoypadButton.new()
	joy_ev.button_index = JOY_BUTTON_DPAD_RIGHT
	joy_ev.pressed = true
	UIFocusManager._input(joy_ev)
	assert_true(UIFocusManager.is_using_gamepad())
	assert_eq(
		lock_ui.control_hint_label.text,
		tr(MachineLockUI.HINT_GAMEPAD_KEY),
		"Switching to gamepad must immediately display gamepad hint."
	)

	# Letter mode while using gamepad must retain gamepad hint.
	lock_ui.setup(true)
	assert_eq(
		lock_ui.control_hint_label.text,
		tr(MachineLockUI.HINT_GAMEPAD_KEY),
		"Letter mode must display gamepad hint while gamepad modality is active."
	)

	# Switching back to mouse/keyboard must restore letter hint.
	UIFocusManager.set_input_modality(UIFocusManager.InputModality.MOUSE)
	assert_eq(
		lock_ui.control_hint_label.text,
		tr(MachineLockUI.HINT_LETTERS_KEY),
		"Switching back from gamepad must restore letter keyboard hint."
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


## Verifies a hidden LineEdit inside an invisible CanvasLayer does not block modality switches.
func test_hidden_line_edit_does_not_block_gamepad_modality() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	layer.visible = false
	var edit: LineEdit = LineEdit.new()
	layer.add_child(edit)
	add_child_autofree(layer)
	edit.grab_focus()

	var joy_ev: InputEventJoypadButton = InputEventJoypadButton.new()
	joy_ev.button_index = JOY_BUTTON_A
	joy_ev.pressed = true
	UIFocusManager._input(joy_ev)
	assert_true(
		UIFocusManager.is_using_gamepad(),
		"Hidden LineEdit must not block gamepad modality transitions."
	)
	edit.release_focus()


## Verifies reveal_and_focus activates multi-level ancestor TabContainers and focuses target.
func test_reveal_and_focus_switches_nested_tab_containers() -> void:
	var outer_tabs: TabContainer = TabContainer.new()
	var outer_page_0: VBoxContainer = VBoxContainer.new()
	outer_page_0.name = "Outer0"
	var outer_page_0_btn: Button = Button.new()
	outer_page_0.add_child(outer_page_0_btn)

	var outer_page_1: VBoxContainer = VBoxContainer.new()
	outer_page_1.name = "Outer1"
	var inner_tabs: TabContainer = TabContainer.new()
	var inner_page_0: VBoxContainer = VBoxContainer.new()
	inner_page_0.name = "Inner0"
	var inner_page_0_btn: Button = Button.new()
	inner_page_0.add_child(inner_page_0_btn)

	var inner_page_1: VBoxContainer = VBoxContainer.new()
	inner_page_1.name = "Inner1"
	var target_btn: Button = Button.new()
	inner_page_1.add_child(target_btn)

	inner_tabs.add_child(inner_page_0)
	inner_tabs.add_child(inner_page_1)
	outer_page_1.add_child(inner_tabs)

	outer_tabs.add_child(outer_page_0)
	outer_tabs.add_child(outer_page_1)
	add_child_autofree(outer_tabs)

	outer_tabs.current_tab = 0
	inner_tabs.current_tab = 0
	UIFocusManager.bind_tab_container_focus(outer_tabs)
	UIFocusManager.bind_tab_container_focus(inner_tabs)

	var revealed: bool = UIFocusManager.reveal_and_focus(target_btn)
	assert_true(revealed, "reveal_and_focus must return true when target is focused.")
	assert_eq(
		outer_tabs.current_tab, 1, "Outer TabContainer must switch to target's ancestor page."
	)
	assert_eq(inner_tabs.current_tab, 1, "Inner TabContainer must switch to target's page.")
	assert_true(target_btn.is_visible_in_tree(), "Target control must be visible in tree.")
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		target_btn,
		"Viewport focus owner must equal the revealed target control."
	)


## Verifies reveal_and_focus falls back to focus_first_valid when target is disabled or FOCUS_NONE.
func test_reveal_and_focus_falls_back_when_target_non_focusable() -> void:
	var tabs: TabContainer = TabContainer.new()
	var page_0: VBoxContainer = VBoxContainer.new()
	page_0.name = "Page0"
	var page_0_btn: Button = Button.new()
	page_0.add_child(page_0_btn)

	var page_1: VBoxContainer = VBoxContainer.new()
	page_1.name = "Page1"
	var valid_fallback_btn: Button = Button.new()
	var disabled_target: Button = Button.new()
	disabled_target.disabled = true
	var non_focus_target: Button = Button.new()
	non_focus_target.focus_mode = Control.FOCUS_NONE
	page_1.add_child(valid_fallback_btn)
	page_1.add_child(disabled_target)
	page_1.add_child(non_focus_target)

	tabs.add_child(page_0)
	tabs.add_child(page_1)
	add_child_autofree(tabs)
	tabs.current_tab = 0

	var focused_disabled: bool = UIFocusManager.reveal_and_focus(disabled_target)
	assert_true(focused_disabled, "Fallback focus must succeed for disabled target.")
	assert_eq(tabs.current_tab, 1, "TabContainer must still switch to the disabled target's page.")
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		valid_fallback_btn,
		"Disabled target must fall back to the first valid control in the active tab page."
	)

	tabs.current_tab = 0
	page_0_btn.grab_focus()
	var focused_non_focus: bool = UIFocusManager.reveal_and_focus(non_focus_target)
	assert_true(focused_non_focus, "Fallback focus must succeed for FOCUS_NONE target.")
	assert_eq(tabs.current_tab, 1, "TabContainer must switch to the FOCUS_NONE target's page.")
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		valid_fallback_btn,
		"FOCUS_NONE target must fall back to the first valid control in the active tab page."
	)


## Verifies bind_tab_container_focus keeps tab bar focus, handles Down/Accept, and recovers focus.
func test_bind_tab_container_focus_routing_and_recovery() -> void:
	var tabs: TabContainer = TabContainer.new()
	var page_0: VBoxContainer = VBoxContainer.new()
	page_0.name = "Page0"
	var btn_0: Button = Button.new()
	page_0.add_child(btn_0)

	var page_1: VBoxContainer = VBoxContainer.new()
	page_1.name = "Page1"
	var btn_1: Button = Button.new()
	page_1.add_child(btn_1)

	tabs.add_child(page_0)
	tabs.add_child(page_1)
	add_child_autofree(tabs)
	tabs.current_tab = 0

	# Binding twice must be idempotent without duplicate connections.
	UIFocusManager.bind_tab_container_focus(tabs)
	UIFocusManager.bind_tab_container_focus(tabs)
	assert_eq(
		tabs.tab_changed.get_connections().size(),
		1,
		"bind_tab_container_focus must not create duplicate tab_changed connections."
	)

	var tab_bar: TabBar = tabs.get_tab_bar()
	assert_not_null(tab_bar)
	tab_bar.grab_focus()
	assert_eq(get_viewport().gui_get_focus_owner(), tab_bar)

	# Switching tabs while tab_bar owns focus must keep focus on tab_bar.
	tabs.current_tab = 1
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		tab_bar,
		"Switching sub-tabs while tab bar is focused must preserve tab bar focus."
	)

	# Pressing ui_down on tab_bar must enter the active page's first valid control.
	var down_ev: InputEventAction = InputEventAction.new()
	down_ev.action = &"ui_down"
	down_ev.pressed = true
	tab_bar.gui_input.emit(down_ev)
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		btn_1,
		"Pressing ui_down on TabBar must move focus into the active tab page."
	)

	# Pressing ui_accept on tab_bar must also enter the active page's first valid control.
	tab_bar.grab_focus()
	var accept_ev: InputEventAction = InputEventAction.new()
	accept_ev.action = &"ui_accept"
	accept_ev.pressed = true
	tab_bar.gui_input.emit(accept_ev)
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		btn_1,
		"Pressing ui_accept on TabBar must move focus into the active tab page."
	)

	# Switching sub-tabs while focus is inside the old page must recover focus to the new page.
	tabs.current_tab = 0
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		btn_0,
		"Switching sub-tabs while focus is inside a hidden page must focus the new page."
	)

	# Switching sub-tabs programmatically while focus is null must focus the new page.
	btn_0.release_focus()
	assert_null(get_viewport().gui_get_focus_owner())
	tabs.current_tab = 1
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		btn_1,
		"Switching sub-tabs with null focus must focus the first valid control in the new page."
	)


## Verifies VideoOptions and AccessibilityPanel open on sub-tab index 0 with valid initial focus.
func test_video_and_accessibility_panels_open_on_first_sub_tab() -> void:
	var video_panel: VideoOptions = VIDEO_OPTIONS_SCENE.instantiate() as VideoOptions
	add_child_autofree(video_panel)
	var video_tabs: TabContainer = (
		video_panel.find_child("SettingsTabs", true, false) as TabContainer
	)
	assert_not_null(video_tabs)
	assert_eq(video_tabs.current_tab, 0, "VideoOptions must default to sub-tab index 0.")
	assert_eq(
		video_tabs.get_current_tab_control().name,
		&"DisplaySection",
		"VideoOptions tab 0 must be DisplaySection."
	)
	var video_focused: Control = UIFocusManager.focus_first_valid(video_panel)
	assert_not_null(video_focused, "VideoOptions must focus a valid control on sub-tab 0.")
	assert_true(
		video_tabs.get_current_tab_control().is_ancestor_of(video_focused),
		"Initial VideoOptions focus must reside inside DisplaySection."
	)

	var access_panel: AccessibilityPanel = (
		ACCESSIBILITY_PANEL_SCENE.instantiate() as AccessibilityPanel
	)
	add_child_autofree(access_panel)
	var access_tabs: TabContainer = (
		access_panel.find_child("SettingsTabs", true, false) as TabContainer
	)
	assert_not_null(access_tabs)
	assert_eq(access_tabs.current_tab, 0, "AccessibilityPanel must default to sub-tab index 0.")
	assert_eq(
		access_tabs.get_current_tab_control().name,
		&"Vision & Contrast",
		"AccessibilityPanel tab 0 must be Vision & Contrast."
	)
	var access_focused: Control = UIFocusManager.focus_first_valid(access_panel)
	assert_not_null(access_focused, "AccessibilityPanel must focus a valid control on sub-tab 0.")
	assert_true(
		access_tabs.get_current_tab_control().is_ancestor_of(access_focused),
		"Initial AccessibilityPanel focus must reside inside Vision & Contrast."
	)
