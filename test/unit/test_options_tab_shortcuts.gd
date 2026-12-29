## Unit tests for Options tab shortcuts, controller prompt icons, tab focus wrapping,
## and idle search-box escape routing.
class_name TestOptionsTabShortcuts
extends GutTest

const MAIN_MENU_SCENE: PackedScene = preload("res://ui/main_menu.tscn")

var _saved_locale: String = "en"
var _saved_controller_family: String = "generic"
var _saved_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_VISIBLE


## Captures locale, controller family, focus state, and mouse mode before each test.
func before_each() -> void:
	_saved_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("en")
	_saved_mouse_mode = Input.mouse_mode
	if is_instance_valid(InputHelper):
		_saved_controller_family = InputHelper.get_controller_family()
	if is_instance_valid(UIFocusManager):
		UIFocusManager.clear_history()
		UIFocusManager.set_input_modality(UIFocusManager.InputModality.MOUSE)


## Restores locale, controller family, display transactions, and focus state after each test.
func after_each() -> void:
	if is_instance_valid(GraphicsManager) and GraphicsManager.has_pending_display_transaction():
		GraphicsManager.rollback_display_transaction()
	if is_instance_valid(InputHelper):
		InputHelper.set_controller_family(_saved_controller_family)
	if is_instance_valid(UIFocusManager):
		UIFocusManager.clear_history()
		UIFocusManager.set_input_modality(UIFocusManager.InputModality.MOUSE)
	TranslationServer.set_locale(_saved_locale)
	Input.mouse_mode = _saved_mouse_mode
	await get_tree().process_frame


## Builds a joypad button press InputEvent.
func _make_joy_button(button_idx: JoyButton, pressed: bool = true) -> InputEventJoypadButton:
	var ev: InputEventJoypadButton = InputEventJoypadButton.new()
	ev.button_index = button_idx
	ev.pressed = pressed
	return ev


## Builds a keyboard key InputEvent with optional modifiers.
func _make_key(
	code: Key, pressed: bool = true, ctrl: bool = false, shift: bool = false, echo: bool = false
) -> InputEventKey:
	var ev: InputEventKey = InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = pressed
	ev.ctrl_pressed = ctrl
	ev.shift_pressed = shift
	ev.echo = echo
	return ev


## Builds a UI action press InputEvent.
func _make_action(action_name: StringName, pressed: bool = true) -> InputEventAction:
	var ev: InputEventAction = InputEventAction.new()
	ev.action = action_name
	ev.pressed = pressed
	return ev


## Instantiates MainMenu and opens Options on tab 0.
func _open_options_menu() -> MainMenu:
	var menu: MainMenu = MAIN_MENU_SCENE.instantiate() as MainMenu
	add_child_autofree(menu)
	menu._on_options_pressed()
	return menu


## Verifies LB/RB, ui_page_up/ui_page_down, and Ctrl+Tab/Ctrl+Shift+Tab cycle tabs with wrap-around
## and focus the newly selected panel's first valid control.
func test_tab_shortcuts_cycle_all_tabs_with_wrap_and_focus_active_panel() -> void:
	var menu: MainMenu = _open_options_menu()
	var router: OptionsRouter = menu.options_router
	assert_eq(router.get_current_tab_index(), 0, "Options should open on Video tab (0).")

	# Gamepad RB cycles forward 0 -> 1 -> 2 -> 3 -> 4 -> 0 (wrap).
	for expected_idx: int in [1, 2, 3, 4, 0]:
		router._input(_make_joy_button(JOY_BUTTON_RIGHT_SHOULDER, true))
		assert_eq(
			router.get_current_tab_index(),
			expected_idx,
			"RB must cycle to tab index %d." % expected_idx
		)
		var active_panel: Panel = router._current_panel
		var focus_owner: Control = get_viewport().gui_get_focus_owner()
		assert_not_null(focus_owner, "Focus owner must be set after RB tab switch.")
		assert_true(
			focus_owner == active_panel or active_panel.is_ancestor_of(focus_owner),
			"Focus must land inside active panel %s after RB." % active_panel.name
		)

	# Gamepad LB wraps backward 0 -> 4 -> 3.
	router._input(_make_joy_button(JOY_BUTTON_LEFT_SHOULDER, true))
	assert_eq(router.get_current_tab_index(), 4, "LB from tab 0 must wrap to Accessibility (4).")
	router._input(_make_joy_button(JOY_BUTTON_LEFT_SHOULDER, true))
	assert_eq(router.get_current_tab_index(), 3, "LB from tab 4 must move to Controls (3).")

	# Keyboard ui_page_down / ui_page_up.
	router._input(_make_action(&"ui_page_down", true))
	assert_eq(router.get_current_tab_index(), 4, "ui_page_down must advance from 3 to 4.")
	router._input(_make_action(&"ui_page_down", true))
	assert_eq(router.get_current_tab_index(), 0, "ui_page_down must wrap from 4 to 0.")
	router._input(_make_action(&"ui_page_up", true))
	assert_eq(router.get_current_tab_index(), 4, "ui_page_up must wrap from 0 to 4.")

	# Keyboard Ctrl+Tab and Ctrl+Shift+Tab.
	router._input(_make_key(KEY_TAB, true, true, false))
	assert_eq(router.get_current_tab_index(), 0, "Ctrl+Tab must wrap from 4 to 0.")
	router._input(_make_key(KEY_TAB, true, true, false))
	assert_eq(router.get_current_tab_index(), 1, "Ctrl+Tab must advance from 0 to 1.")
	router._input(_make_key(KEY_TAB, true, true, true))
	assert_eq(router.get_current_tab_index(), 0, "Ctrl+Shift+Tab must step back from 1 to 0.")
	router._input(_make_key(KEY_TAB, true, true, true))
	assert_eq(router.get_current_tab_index(), 4, "Ctrl+Shift+Tab must wrap from 0 to 4.")

	# Plain Tab (without Ctrl) must not switch category tabs.
	router._input(_make_key(KEY_TAB, true, false, false))
	assert_eq(router.get_current_tab_index(), 4, "Plain Tab must not switch Options tabs.")


## Verifies tab shortcuts are blocked when hidden, remapping, dialog open, or text input focused.
func test_tab_shortcuts_guarded_against_hidden_remap_dialogs_and_text_input() -> void:
	var menu: MainMenu = _open_options_menu()
	var router: OptionsRouter = menu.options_router
	assert_eq(router.get_current_tab_index(), 0)

	# 1. Hidden Options must ignore tab shortcuts.
	menu.options_menu_container.visible = false
	router._input(_make_joy_button(JOY_BUTTON_RIGHT_SHOULDER, true))
	router._input(_make_action(&"ui_page_down", true))
	router._input(_make_key(KEY_TAB, true, true, false))
	assert_eq(router.get_current_tab_index(), 0, "Hidden Options must ignore tab shortcuts.")
	menu.options_menu_container.visible = true

	# 2. Focused LineEdit (SettingsSearchEdit) must block tab shortcuts.
	menu.settings_search.search_bar.grab_focus()
	assert_true(menu.settings_search.is_search_bar_focused())
	router._input(_make_joy_button(JOY_BUTTON_RIGHT_SHOULDER, true))
	router._input(_make_action(&"ui_page_down", true))
	router._input(_make_key(KEY_TAB, true, true, false))
	assert_eq(
		router.get_current_tab_index(), 0, "Focused LineEdit must block tab-switching shortcuts."
	)
	router.focus_active_panel()

	# 3. DisplayRevertDialog visible must block tab shortcuts.
	router.display_revert_dialog.popup_centered()
	assert_true(router.has_active_dialog())
	router._input(_make_joy_button(JOY_BUTTON_RIGHT_SHOULDER, true))
	router._input(_make_action(&"ui_page_down", true))
	assert_eq(
		router.get_current_tab_index(), 0, "Visible DisplayRevertDialog must block tab shortcuts."
	)
	router.display_revert_dialog.hide()

	# 4. unsaved_display_dialog visible must block tab shortcuts.
	router._open_unsaved_display_dialog()
	assert_true(router.unsaved_display_dialog.visible)
	assert_true(router.has_active_dialog())
	router._input(_make_joy_button(JOY_BUTTON_RIGHT_SHOULDER, true))
	router._input(_make_action(&"ui_page_down", true))
	assert_eq(
		router.get_current_tab_index(),
		0,
		"Visible unsaved_display_dialog must block tab shortcuts."
	)
	router._dismiss_unsaved_display_dialog()

	# 5. Active ControlsPanel remapping must block tab shortcuts so shoulder buttons can be bound.
	router.select_tab_by_index(3)
	var controls_panel: ControlsPanel = router.controls_panel as ControlsPanel
	assert_not_null(controls_panel)
	var grids: Array[Node] = controls_panel.action_list_container.find_children(
		"", "GridContainer", true, false
	)
	var slot_btn: Button = null
	for grid: Node in grids:
		for child: Node in grid.get_children():
			if child is Button and child.has_meta("action") and child.has_meta("slot"):
				slot_btn = child as Button
				break
		if is_instance_valid(slot_btn):
			break
	assert_not_null(slot_btn, "ControlsPanel must contain a rebindable slot button.")
	var action_name: String = str(slot_btn.get_meta("action"))
	var slot_idx: int = int(slot_btn.get_meta("slot"))
	controls_panel._on_remap_button_toggled(true, slot_btn, action_name, slot_idx)
	assert_true(router.is_controls_remapping())
	router._input(_make_joy_button(JOY_BUTTON_RIGHT_SHOULDER, true))
	assert_eq(
		router.get_current_tab_index(),
		3,
		"RB during active remapping must not switch tabs away from Controls."
	)
	controls_panel.cancel_remapping()


## Verifies shoulder prompt icons toggle by modality, update per controller family,
## and keep TopHeaderBar within 1216px across locales and fonts.
func test_shoulder_prompt_icons_modality_family_and_header_fit() -> void:
	var menu: MainMenu = _open_options_menu()
	var router: OptionsRouter = menu.options_router
	assert_not_null(router.tab_prev_prompt_icon, "TabPrevPromptIcon must exist in TopHeaderBar.")
	assert_not_null(router.tab_next_prompt_icon, "TabNextPromptIcon must exist in TopHeaderBar.")

	# Default mouse modality hides shoulder prompts.
	assert_false(router.tab_prev_prompt_icon.visible, "Prev prompt must hide in mouse modality.")
	assert_false(router.tab_next_prompt_icon.visible, "Next prompt must hide in mouse modality.")

	# Switching to gamepad modality shows both shoulder prompts matching controller family.
	InputHelper.set_controller_family(InputHelper.FAMILY_XBOX)
	UIFocusManager._input(_make_joy_button(JOY_BUTTON_DPAD_RIGHT, true))
	assert_true(UIFocusManager.is_using_gamepad())
	assert_true(router.tab_prev_prompt_icon.visible, "Prev prompt must show in gamepad mode.")
	assert_true(router.tab_next_prompt_icon.visible, "Next prompt must show in gamepad mode.")
	assert_not_null(router.tab_prev_prompt_icon.texture, "Prev prompt must have a texture.")
	assert_not_null(router.tab_next_prompt_icon.texture, "Next prompt must have a texture.")
	var xbox_left: Texture2D = router.tab_prev_prompt_icon.texture

	# Switching controller family updates icons live.
	InputHelper.set_controller_family(InputHelper.FAMILY_PLAYSTATION)
	var ps_left: Texture2D = router.tab_prev_prompt_icon.texture
	assert_not_null(ps_left, "PlayStation prev prompt must have a texture.")
	assert_ne(ps_left, xbox_left, "Switching Xbox -> PlayStation must update shoulder icon.")

	InputHelper.set_controller_family(InputHelper.FAMILY_NINTENDO)
	var switch_left: Texture2D = router.tab_prev_prompt_icon.texture
	assert_not_null(switch_left, "Nintendo Switch prev prompt must have a texture.")
	assert_ne(switch_left, ps_left, "Switching PlayStation -> Switch must update shoulder icon.")

	# TopHeaderBar with both prompt icons visible must fit within 1216px across EN/ES/RU and fonts.
	router.header_bar.size = Vector2(1216.0, 48.0)
	var tab_buttons: Array[Button] = router.get_all_tab_buttons()
	for locale: String in ["en", "es", "ru"]:
		TranslationServer.set_locale(locale)
		for font_id: String in GlobalSettings.get_font_ids():
			var font_res: Font = GlobalSettings.get_font_resource(font_id)
			for btn: Button in tab_buttons:
				btn.add_theme_font_override(&"font", font_res)
			router._fit_header_tab_typography()
			var min_w: float = router.header_bar.get_combined_minimum_size().x
			assert_lte(
				min_w,
				1216.0,
				(
					"TopHeaderBar with prompts overflowed 1216px for locale=%s font=%s (w=%.1f)"
					% [locale, font_id, min_w]
				)
			)

	# Switching back to keyboard modality hides shoulder prompts.
	UIFocusManager._input(_make_action(&"ui_down", true))
	assert_false(UIFocusManager.is_using_gamepad())
	assert_false(router.tab_prev_prompt_icon.visible, "Prev prompt must hide in keyboard mode.")
	assert_false(router.tab_next_prompt_icon.visible, "Next prompt must hide in keyboard mode.")


## Verifies horizontal focus neighbors wrap across the five tab buttons without entering search.
func test_tab_buttons_horizontal_focus_wraps_within_tab_bar() -> void:
	var menu: MainMenu = _open_options_menu()
	var router: OptionsRouter = menu.options_router

	assert_eq(
		router.accessibility_button.find_valid_focus_neighbor(SIDE_RIGHT),
		router.video_button,
		"Moving right from AccessibilityButton must wrap to VideoButton."
	)
	assert_eq(
		router.video_button.find_valid_focus_neighbor(SIDE_LEFT),
		router.accessibility_button,
		"Moving left from VideoButton must wrap to AccessibilityButton."
	)
	assert_eq(
		router.video_button.find_valid_focus_neighbor(SIDE_RIGHT),
		router.audio_button,
		"Moving right from VideoButton must focus AudioButton."
	)
	assert_eq(
		router.controls_button.find_valid_focus_neighbor(SIDE_RIGHT),
		router.accessibility_button,
		"Moving right from ControlsButton must focus AccessibilityButton."
	)


## Verifies ui_down and Escape/Gamepad B in an idle focused SettingsSearchEdit return focus
## to the active settings panel while keeping Options open.
func test_idle_search_bar_down_and_cancel_return_focus_to_active_panel() -> void:
	var menu: MainMenu = _open_options_menu()
	var router: OptionsRouter = menu.options_router
	var search: SettingsSearch = menu.settings_search

	# Switch to Audio tab so we verify focus returns to the currently active panel (Audio).
	router.select_tab_by_index(1)
	var audio_panel: Panel = router.audio_panel
	assert_true(audio_panel.visible)

	# 1. Pressing ui_down in idle search bar returns focus to Audio panel.
	search.search_bar.grab_focus()
	assert_true(search.is_search_bar_focused())
	assert_false(search.is_dropdown_open())
	search.search_bar.gui_input.emit(_make_action(&"ui_down", true))
	assert_true(menu.options_menu_container.visible, "Options must stay open on search Down.")
	var focus_after_down: Control = get_viewport().gui_get_focus_owner()
	assert_not_null(focus_after_down)
	assert_true(
		focus_after_down == audio_panel or audio_panel.is_ancestor_of(focus_after_down),
		"Down from idle search bar must focus the active settings panel."
	)

	# 2. Pressing Escape in idle search bar returns focus to Audio panel and keeps Options open.
	search.search_bar.grab_focus()
	assert_true(search.is_search_bar_focused())
	menu._input(_make_key(KEY_ESCAPE, true))
	assert_true(menu.options_menu_container.visible, "Options must stay open on search Escape.")
	var focus_after_esc: Control = get_viewport().gui_get_focus_owner()
	assert_not_null(focus_after_esc)
	assert_true(
		focus_after_esc == audio_panel or audio_panel.is_ancestor_of(focus_after_esc),
		"Escape from idle search bar must focus the active settings panel."
	)

	# 3. Pressing Gamepad B in idle search bar returns focus to Audio panel and keeps Options open.
	search.search_bar.grab_focus()
	assert_true(search.is_search_bar_focused())
	menu._input(_make_joy_button(JOY_BUTTON_B, true))
	assert_true(menu.options_menu_container.visible, "Options must stay open on search Gamepad B.")
	var focus_after_b: Control = get_viewport().gui_get_focus_owner()
	assert_not_null(focus_after_b)
	assert_true(
		focus_after_b == audio_panel or audio_panel.is_ancestor_of(focus_after_b),
		"Gamepad B from idle search bar must focus the active settings panel."
	)

	# 4. Pressing Escape again (now focused inside Audio panel) closes Options normally.
	menu._input(_make_key(KEY_ESCAPE, true))
	assert_false(
		menu.options_menu_container.visible,
		"Second Escape after leaving search bar must close Options."
	)
