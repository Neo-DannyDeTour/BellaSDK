## Unit tests for Options confirmation dialog cancel routing across MainMenu, OptionsRouter,
## ControlsPanel, and VideoOptions.
class_name TestOptionsDialogCancelRouting
extends GutTest

const MAIN_MENU_SCENE: PackedScene = preload("res://ui/main_menu.tscn")
const CONTROLS_PANEL_SCENE: PackedScene = preload("res://ui/controls_panel.tscn")
const VIDEO_OPTIONS_SCENE: PackedScene = preload("res://ui/video_options_panel.tscn")

var _saved_actions: Dictionary[String, Array] = {}
var _saved_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_VISIBLE


## Captures InputMap bindings and mouse mode before each test.
func before_each() -> void:
	if is_instance_valid(UIFocusManager):
		UIFocusManager.clear_history()
	_saved_mouse_mode = Input.mouse_mode
	_saved_actions.clear()
	for action: String in ["jump", "interact", "exit"]:
		if InputMap.has_action(action):
			_saved_actions[action] = InputMap.action_get_events(action).duplicate()


## Restores InputMap bindings, GraphicsManager transaction state, and mouse mode after each test.
func after_each() -> void:
	if is_instance_valid(GraphicsManager) and GraphicsManager.has_pending_display_transaction():
		GraphicsManager.rollback_display_transaction()
	for action: String in _saved_actions.keys():
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		InputMap.action_erase_events(action)
		for ev: InputEvent in _saved_actions[action]:
			InputMap.action_add_event(action, ev)
	if is_instance_valid(UIFocusManager):
		UIFocusManager.clear_history()
	Input.mouse_mode = _saved_mouse_mode
	await get_tree().process_frame


## Builds a key press InputEvent with optional gesture metadata.
func _make_key(code: Key, pressed: bool = true, gesture: String = "") -> InputEventKey:
	var ev: InputEventKey = InputEventKey.new()
	ev.physical_keycode = code
	ev.keycode = code
	ev.pressed = pressed
	if not gesture.is_empty():
		ev.set_meta("gesture", gesture)
	return ev


## Builds a joypad button press InputEvent.
func _make_joy_button(button_idx: JoyButton, pressed: bool = true) -> InputEventJoypadButton:
	var ev: InputEventJoypadButton = InputEventJoypadButton.new()
	ev.button_index = button_idx
	ev.pressed = pressed
	return ev


## Finds the slot button in a ControlsPanel matching action and slot index.
func _find_slot_button(panel: ControlsPanel, action: String, slot_idx: int) -> Button:
	var grids: Array[Node] = panel.action_list_container.find_children(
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


## Returns true if either the OK or Cancel button of [param dlg] currently holds focus.
func _dialog_button_has_focus(dlg: ConfirmationDialog) -> bool:
	var cancel_btn: Button = dlg.get_cancel_button()
	var ok_btn: Button = dlg.get_ok_button()
	return (
		(is_instance_valid(cancel_btn) and cancel_btn.has_focus())
		or (is_instance_valid(ok_btn) and ok_btn.has_focus())
	)


## Triggers ConflictDialog on [param panel] by remapping interact slot 0 to jump's KEY_SPACE.
func _open_conflict_dialog(panel: ControlsPanel) -> Button:
	InputMap.action_erase_events("jump")
	InputMap.action_add_event("jump", _make_key(KEY_SPACE))
	InputMap.action_erase_events("interact")
	InputMap.action_add_event("interact", _make_key(KEY_E))
	var interact_btn: Button = _find_slot_button(panel, "interact", 0)
	assert_not_null(interact_btn, "Interact slot 0 button must exist.")
	panel._on_remap_button_toggled(true, interact_btn, "interact", 0)
	panel._finalize_gesture_remap(_make_key(KEY_SPACE, true, "single_tap"))
	return interact_btn


## Verifies ControlsPanel.close_active_dialog() and standalone Escape/Gamepad B cancel guards.
func test_controls_panel_close_active_dialog_and_standalone_input() -> void:
	var panel: ControlsPanel = CONTROLS_PANEL_SCENE.instantiate() as ControlsPanel
	add_child_autofree(panel)

	assert_false(
		panel.close_active_dialog(),
		"close_active_dialog() must return false when no dialog is open.",
	)

	# 1. ConflictDialog dismissed via close_active_dialog() restores focus and clears state.
	var interact_btn: Button = _open_conflict_dialog(panel)
	assert_true(panel.conflict_dialog.visible, "ConflictDialog should be visible.")
	assert_true(
		panel.close_active_dialog(),
		"close_active_dialog() must return true when ConflictDialog is open.",
	)
	assert_false(panel.conflict_dialog.visible, "ConflictDialog must be hidden.")
	assert_eq(panel._pending_conflict_target_action, "", "Pending conflict action must clear.")
	assert_null(panel._pending_conflict_event, "Pending conflict event must clear.")
	assert_eq(
		panel.get_viewport().gui_get_focus_owner(),
		interact_btn,
		"Focus must return to the remapped action button.",
	)

	# 2. ResetConfirmDialog dismissed via close_active_dialog() restores prior focus.
	var prior_ctrl: Control = panel.invert_y_toggle
	prior_ctrl.grab_focus()
	panel.request_reset_to_defaults()
	assert_true(panel.reset_confirm_dialog.visible, "ResetConfirmDialog should be visible.")
	assert_true(
		panel.close_active_dialog(),
		"close_active_dialog() must return true when ResetConfirmDialog is open.",
	)
	assert_false(panel.reset_confirm_dialog.visible, "ResetConfirmDialog must be hidden.")
	assert_eq(
		panel.get_viewport().gui_get_focus_owner(),
		prior_ctrl,
		"Focus must return to the control focused before ResetConfirmDialog opened.",
	)

	# 3. Standalone _input() still handles Escape and Gamepad B outside MainMenu.
	_open_conflict_dialog(panel)
	assert_true(panel.conflict_dialog.visible)
	panel._input(_make_key(KEY_ESCAPE, true))
	assert_false(
		panel.conflict_dialog.visible,
		"Standalone ControlsPanel._input() must dismiss ConflictDialog on Escape.",
	)
	assert_eq(panel.get_viewport().gui_get_focus_owner(), interact_btn)

	prior_ctrl.grab_focus()
	panel.request_reset_to_defaults()
	assert_true(panel.reset_confirm_dialog.visible)
	panel._input(_make_joy_button(JOY_BUTTON_B, true))
	assert_false(
		panel.reset_confirm_dialog.visible,
		"Standalone ControlsPanel._input() must dismiss ResetConfirmDialog on Gamepad B.",
	)
	assert_eq(panel.get_viewport().gui_get_focus_owner(), prior_ctrl)


## Verifies VideoOptions restart dialog focus, cancel cleanup, close_active_dialog, and visibility.
func test_video_options_restart_dialog_focus_cancel_and_visibility() -> void:
	var video_panel: VideoOptions = VIDEO_OPTIONS_SCENE.instantiate() as VideoOptions
	add_child_autofree(video_panel)

	assert_false(
		video_panel.close_active_dialog(),
		"close_active_dialog() must return false when RestartDialog is closed.",
	)

	# Switch to Hardware sub-tab so hardware controls are visible in tree.
	var tabs: TabContainer = video_panel.find_child("SettingsTabs", true, false) as TabContainer
	assert_not_null(tabs, "VideoOptions must contain SettingsTabs.")
	tabs.current_tab = 3
	var trigger_btn: Button = video_panel.hardware_section.renderer_mobile_button
	trigger_btn.grab_focus()
	assert_eq(video_panel.get_viewport().gui_get_focus_owner(), trigger_btn)

	# 1. Opening RestartDialog focuses a dialog button and records pending values.
	video_panel._on_restart_required("Restart required?", "mobile", 2)
	assert_true(video_panel.restart_dialog.visible, "RestartDialog should open.")
	assert_true(
		_dialog_button_has_focus(video_panel.restart_dialog),
		"Opening RestartDialog must focus a dialog button.",
	)
	assert_eq(video_panel._pending_renderer, "mobile")
	assert_eq(video_panel._pending_gpu_index, 2)

	# 2. close_active_dialog() hides RestartDialog, clears pending state, and restores focus.
	assert_true(
		video_panel.close_active_dialog(),
		"close_active_dialog() must return true when RestartDialog is open.",
	)
	assert_false(video_panel.restart_dialog.visible, "RestartDialog must be hidden.")
	assert_eq(video_panel._pending_renderer, "", "Pending renderer must clear on cancel.")
	assert_eq(video_panel._pending_gpu_index, -1, "Pending GPU index must clear on cancel.")
	assert_eq(
		video_panel.get_viewport().gui_get_focus_owner(),
		trigger_btn,
		"Focus must return to the triggering hardware control.",
	)

	# 3. Standalone _input() handles Gamepad B on RestartDialog.
	video_panel._on_restart_required("Restart required?", "gl_compatibility", 1)
	assert_true(video_panel.restart_dialog.visible)
	video_panel._input(_make_joy_button(JOY_BUTTON_B, true))
	assert_false(video_panel.restart_dialog.visible)
	assert_eq(video_panel._pending_renderer, "")
	assert_eq(video_panel._pending_gpu_index, -1)
	assert_eq(video_panel.get_viewport().gui_get_focus_owner(), trigger_btn)

	# 4. Losing panel visibility closes RestartDialog and clears pending state.
	video_panel._on_restart_required("Restart required?", "mobile", 3)
	assert_true(video_panel.restart_dialog.visible)
	video_panel.visible = false
	assert_false(
		video_panel.restart_dialog.visible,
		"Hiding VideoOptions must close RestartDialog.",
	)
	assert_eq(video_panel._pending_renderer, "", "Hiding VideoOptions must clear pending renderer.")
	assert_eq(
		video_panel._pending_gpu_index,
		-1,
		"Hiding VideoOptions must clear pending GPU index.",
	)


## Verifies OptionsRouter.close_active_dialog() handles DisplayRevertDialog and child panels.
func test_options_router_close_active_dialog_delegation() -> void:
	var menu: MainMenu = MAIN_MENU_SCENE.instantiate() as MainMenu
	add_child_autofree(menu)
	menu._on_options_pressed()

	var router: OptionsRouter = menu.options_router
	assert_not_null(router)
	assert_false(
		router.close_active_dialog(),
		"OptionsRouter.close_active_dialog() must return false when no dialog is open.",
	)

	# 1. DisplayRevertDialog
	router.display_revert_dialog.popup_centered()
	assert_true(router.display_revert_dialog.visible)
	assert_true(
		router.close_active_dialog(),
		"OptionsRouter.close_active_dialog() must close DisplayRevertDialog.",
	)
	assert_false(router.display_revert_dialog.visible)

	# 2. VideoOptions RestartDialog
	var video_panel: VideoOptions = router.video_panel as VideoOptions
	video_panel._on_restart_required("Restart?", "mobile", 1)
	assert_true(video_panel.restart_dialog.visible)
	assert_true(
		router.close_active_dialog(),
		"OptionsRouter.close_active_dialog() must delegate to VideoOptions.",
	)
	assert_false(video_panel.restart_dialog.visible)
	assert_eq(video_panel._pending_renderer, "")
	assert_eq(video_panel._pending_gpu_index, -1)

	# 3. ControlsPanel ResetConfirmDialog
	router.select_tab_by_index(3)
	var controls_panel: ControlsPanel = router.controls_panel as ControlsPanel
	controls_panel.request_reset_to_defaults()
	assert_true(controls_panel.reset_confirm_dialog.visible)
	assert_true(
		router.close_active_dialog(),
		"OptionsRouter.close_active_dialog() must delegate to ControlsPanel.",
	)
	assert_false(controls_panel.reset_confirm_dialog.visible)


## Verifies MainMenu._input() dismisses Options confirmation dialogs on Escape and Gamepad B
## without closing the Options menu, and restores focus.
func test_main_menu_cancel_routing_for_options_dialogs() -> void:
	var menu: MainMenu = MAIN_MENU_SCENE.instantiate() as MainMenu
	add_child_autofree(menu)
	menu._on_options_pressed()
	assert_true(menu.options_menu_container.visible, "Options menu should be open.")

	var router: OptionsRouter = menu.options_router
	var controls_panel: ControlsPanel = router.controls_panel as ControlsPanel
	var video_panel: VideoOptions = router.video_panel as VideoOptions

	# 1. ConflictDialog under MainMenu: Escape and Gamepad B close only the dialog.
	router.select_tab_by_index(3)
	for cancel_ev: InputEvent in [
		_make_key(KEY_ESCAPE, true), _make_joy_button(JOY_BUTTON_B, true)
	]:
		var interact_btn: Button = _open_conflict_dialog(controls_panel)
		assert_true(controls_panel.conflict_dialog.visible)
		menu._input(cancel_ev)
		assert_false(
			controls_panel.conflict_dialog.visible,
			"Cancel input must close ConflictDialog.",
		)
		assert_true(
			menu.options_menu_container.visible,
			"Options menu must remain open after canceling ConflictDialog.",
		)
		assert_eq(
			menu.get_viewport().gui_get_focus_owner(),
			interact_btn,
			"Focus must return to the remapped action button.",
		)

	# 2. ResetConfirmDialog under MainMenu: Escape and Gamepad B close only the dialog.
	for cancel_ev: InputEvent in [
		_make_key(KEY_ESCAPE, true), _make_joy_button(JOY_BUTTON_B, true)
	]:
		var prior_ctrl: Control = controls_panel.invert_y_toggle
		prior_ctrl.grab_focus()
		router.reset_defaults_button.pressed.emit()
		assert_true(controls_panel.reset_confirm_dialog.visible)
		menu._input(cancel_ev)
		assert_false(
			controls_panel.reset_confirm_dialog.visible,
			"Cancel input must close ResetConfirmDialog.",
		)
		assert_true(
			menu.options_menu_container.visible,
			"Options menu must remain open after canceling ResetConfirmDialog.",
		)
		assert_eq(
			menu.get_viewport().gui_get_focus_owner(),
			prior_ctrl,
			"Focus must return to the control focused before ResetConfirmDialog opened.",
		)

	# 3. RestartDialog under MainMenu: Escape and Gamepad B close only the dialog.
	router.select_tab_by_index(0)
	var tabs: TabContainer = video_panel.find_child("SettingsTabs", true, false) as TabContainer
	tabs.current_tab = 3
	var trigger_btn: Button = video_panel.hardware_section.renderer_compat_button
	for cancel_ev: InputEvent in [
		_make_key(KEY_ESCAPE, true), _make_joy_button(JOY_BUTTON_B, true)
	]:
		trigger_btn.grab_focus()
		video_panel._on_restart_required("Restart required?", "gl_compatibility", 1)
		assert_true(video_panel.restart_dialog.visible)
		assert_true(
			_dialog_button_has_focus(video_panel.restart_dialog),
			"RestartDialog must focus a dialog button when opened.",
		)
		menu._input(cancel_ev)
		assert_false(
			video_panel.restart_dialog.visible,
			"Cancel input must close RestartDialog.",
		)
		assert_true(
			menu.options_menu_container.visible,
			"Options menu must remain open after canceling RestartDialog.",
		)
		assert_eq(video_panel._pending_renderer, "")
		assert_eq(video_panel._pending_gpu_index, -1)
		assert_eq(
			menu.get_viewport().gui_get_focus_owner(),
			trigger_btn,
			"Focus must return to the triggering hardware control.",
		)

	# 4. With no active popup, Escape returns to main menu buttons.
	menu._input(_make_key(KEY_ESCAPE, true))
	assert_false(
		menu.options_menu_container.visible,
		"Escape with no open dialog must close Options menu.",
	)
	assert_true(menu.main_buttons.visible, "Main menu buttons must become visible.")

	# 5. Re-open Options and verify Gamepad B with no active popup also returns to main buttons.
	menu._on_options_pressed()
	assert_true(menu.options_menu_container.visible)
	menu._input(_make_joy_button(JOY_BUTTON_B, true))
	assert_false(
		menu.options_menu_container.visible,
		"Gamepad B with no open dialog must close Options menu.",
	)
	assert_true(menu.main_buttons.visible)


## Verifies MainMenu._input() preserves cancel priority: remap > search popup > options dialog.
func test_main_menu_cancel_priority_order_preserved() -> void:
	var menu: MainMenu = MAIN_MENU_SCENE.instantiate() as MainMenu
	add_child_autofree(menu)
	menu._on_options_pressed()

	var router: OptionsRouter = menu.options_router
	router.select_tab_by_index(3)
	var controls_panel: ControlsPanel = router.controls_panel as ControlsPanel

	# 1. Active remapping lets Gamepad B and non-Escape exit inputs pass through, while Escape cancels.
	var jump_btn: Button = _find_slot_button(controls_panel, "jump", 0)
	controls_panel._on_remap_button_toggled(true, jump_btn, "jump", 0)
	assert_true(controls_panel.is_remapping)
	menu._input(_make_joy_button(JOY_BUTTON_B, true))
	assert_true(
		controls_panel.is_remapping,
		"MainMenu._input() must not cancel active remapping on Gamepad B.",
	)
	menu._input(_make_joy_button(JOY_BUTTON_START, true))
	assert_true(
		controls_panel.is_remapping,
		"MainMenu._input() must not cancel active remapping on Gamepad Start (exit).",
	)
	menu._input(_make_key(KEY_ESCAPE, true))
	assert_false(controls_panel.is_remapping, "Escape must cancel active remapping first.")
	assert_true(menu.options_menu_container.visible, "Options menu must stay open.")

	# 2. Open search popup closes before Options dialogs.
	controls_panel.request_reset_to_defaults()
	assert_true(controls_panel.reset_confirm_dialog.visible)
	menu.settings_search.search_results_panel.visible = true
	menu._input(_make_key(KEY_ESCAPE, true))
	assert_false(
		menu.settings_search.search_results_panel.visible,
		"Search results popup must close before Options dialogs.",
	)
	assert_true(
		controls_panel.reset_confirm_dialog.visible,
		"ResetConfirmDialog must remain open when search popup consumes cancel.",
	)
	assert_true(menu.options_menu_container.visible)

	# Next cancel closes ResetConfirmDialog while keeping Options open.
	menu._input(_make_key(KEY_ESCAPE, true))
	assert_false(controls_panel.reset_confirm_dialog.visible)
	assert_true(menu.options_menu_container.visible)

	# Next cancel returns to main buttons.
	menu._input(_make_key(KEY_ESCAPE, true))
	assert_false(menu.options_menu_container.visible)
	assert_true(menu.main_buttons.visible)


## Verifies MainMenu._input() handles Gamepad Start, remapped exit, and Gamepad B to resume.
func test_main_menu_exit_and_gamepad_b_back_out_and_resume() -> void:
	var menu_controller: SystemMenuController = SystemMenuController.new()
	var menu: MainMenu = MAIN_MENU_SCENE.instantiate() as MainMenu
	menu_controller.menu_instance = menu
	menu_controller.add_child(menu)
	add_child_autofree(menu_controller)

	# Pause via Gamepad Start, open Options, back out via Gamepad Start, resume via Gamepad Start.
	menu_controller._unhandled_input(_make_joy_button(JOY_BUTTON_START, true))
	assert_true(menu_controller.is_paused, "Gamepad Start must open pause menu.")
	assert_true(menu.visible, "MainMenu should be visible while paused.")

	menu._on_options_pressed()
	assert_true(menu.options_menu_container.visible)
	menu._input(_make_joy_button(JOY_BUTTON_START, true))
	assert_false(
		menu.options_menu_container.visible,
		"Gamepad Start (exit) must close Options submenu.",
	)
	assert_true(menu.main_buttons.visible)

	menu._input(_make_joy_button(JOY_BUTTON_START, true))
	await wait_process_frames(2)
	assert_false(menu_controller.is_paused, "Gamepad Start on top-level pause must resume game.")
	assert_false(get_tree().paused, "Scene tree must unpause on Gamepad Start resume.")

	# Pause again, verify Gamepad B resumes from top-level pause menu.
	menu_controller._unhandled_input(_make_joy_button(JOY_BUTTON_START, true))
	assert_true(menu_controller.is_paused)
	menu._input(_make_joy_button(JOY_BUTTON_B, true))
	await wait_process_frames(2)
	assert_false(menu_controller.is_paused, "Gamepad B on top-level pause must resume game.")
	assert_false(get_tree().paused, "Scene tree must unpause on Gamepad B resume.")

	# Remap exit to KEY_P and verify it opens pause, backs out of Options, and resumes.
	InputMap.action_erase_events(&"exit")
	InputMap.action_add_event(&"exit", _make_key(KEY_P, false))
	menu_controller._unhandled_input(_make_key(KEY_P, true))
	assert_true(menu_controller.is_paused, "Custom remapped exit key must open pause menu.")
	menu._on_options_pressed()
	menu._input(_make_key(KEY_P, true))
	assert_false(
		menu.options_menu_container.visible, "Custom remapped exit key must close Options submenu."
	)
	menu._input(_make_key(KEY_P, true))
	await wait_process_frames(2)
	assert_false(
		menu_controller.is_paused, "Custom remapped exit key on top-level pause must resume game."
	)
	assert_false(get_tree().paused)
