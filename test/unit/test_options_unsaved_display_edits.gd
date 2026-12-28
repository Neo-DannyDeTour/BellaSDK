## Unit tests for preserving staged display edits across Options tabs, Settings Search jumps,
## tab pending indicators, and exit confirmation dialog flows.
class_name TestOptionsUnsavedDisplayEdits
extends GutTest

const MAIN_MENU_SCENE: PackedScene = preload("res://ui/main_menu.tscn")

var _saved_locale: String = "en"
var _saved_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_VISIBLE
var _saved_display_settings: Dictionary = {}


## Captures locale, mouse mode, and active display settings before each test.
func before_each() -> void:
	_saved_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("en")
	_saved_mouse_mode = Input.mouse_mode
	if is_instance_valid(UIFocusManager):
		UIFocusManager.clear_history()
	_saved_display_settings = {
		"display_mode": GraphicsManager.get_setting("display_mode", VideoConfig.DEFAULT_DISPLAY),
		"resolution_x": GraphicsManager.get_setting("resolution_x", VideoConfig.DEFAULT_RES_X),
		"resolution_y": GraphicsManager.get_setting("resolution_y", VideoConfig.DEFAULT_RES_Y),
		"vsync_mode": GraphicsManager.get_setting("vsync_mode", VideoConfig.DEFAULT_VSYNC),
		"fps_limit": GraphicsManager.get_setting("fps_limit", VideoConfig.DEFAULT_FPS),
		"ui_scale":
		GraphicsManager.get_setting("ui_scale", AccessibilityDisplayUISection.DEFAULT_UI_SCALE),
	}


## Restores GraphicsManager transaction state, display settings, locale, and focus history.
func after_each() -> void:
	if is_instance_valid(GraphicsManager) and GraphicsManager.has_pending_display_transaction():
		GraphicsManager.rollback_display_transaction()
	if is_instance_valid(GraphicsManager):
		for key: String in _saved_display_settings.keys():
			GraphicsManager.active_config[key] = _saved_display_settings[key]
	TranslationServer.set_locale(_saved_locale)
	if is_instance_valid(UIFocusManager):
		UIFocusManager.clear_history()
	Input.mouse_mode = _saved_mouse_mode


## Builds a key press InputEvent.
func _make_key(code: Key, pressed: bool = true) -> InputEventKey:
	var ev: InputEventKey = InputEventKey.new()
	ev.physical_keycode = code
	ev.keycode = code
	ev.pressed = pressed
	return ev


## Builds a joypad button press InputEvent.
func _make_joy_button(button_idx: JoyButton, pressed: bool = true) -> InputEventJoypadButton:
	var ev: InputEventJoypadButton = InputEventJoypadButton.new()
	ev.button_index = button_idx
	ev.pressed = pressed
	return ev


## Instantiates MainMenu and opens the Options overlay.
func _open_options_menu() -> MainMenu:
	var menu: MainMenu = MAIN_MENU_SCENE.instantiate() as MainMenu
	add_child_autofree(menu)
	menu._on_options_pressed()
	assert_true(menu.options_menu_container.visible, "Options menu should be visible.")
	return menu


## Stages a different resolution in VideoOptions -> DisplaySection and returns the staged Vector2i.
func _stage_video_resolution_change(router: OptionsRouter) -> Vector2i:
	var video_panel: VideoOptions = router.video_panel as VideoOptions
	var display_sec: DisplaySection = video_panel.display_section
	var res_opt: OptionButton = display_sec.resolution_options
	assert_gt(res_opt.get_item_count(), 1, "Resolution dropdown must have multiple choices.")
	var current_idx: int = res_opt.selected
	var target_idx: int = 0 if current_idx != 0 else 1
	res_opt.select(target_idx)
	res_opt.item_selected.emit(target_idx)
	var staged: Dictionary = display_sec.get_staged_display_changes()
	assert_true(
		staged.has("resolution_x") and staged.has("resolution_y"),
		"Selecting a different resolution must stage resolution_x and resolution_y.",
	)
	return Vector2i(int(staged["resolution_x"]), int(staged["resolution_y"]))


## Stages a different UI scale in AccessibilityPanel -> AccessibilityDisplayUISection.
func _stage_accessibility_ui_scale_change(router: OptionsRouter) -> float:
	var access_panel: AccessibilityPanel = router.accessibility_panel as AccessibilityPanel
	var ui_sec: AccessibilityDisplayUISection = access_panel.display_ui_section
	var active_scale: float = float(
		GraphicsManager.get_setting("ui_scale", AccessibilityDisplayUISection.DEFAULT_UI_SCALE)
	)
	var target_scale: float = 1.25 if not is_equal_approx(active_scale, 1.25) else 1.15
	ui_sec.ui_scale_slider.value = target_scale
	ui_sec.ui_scale_slider.drag_ended.emit(true)
	assert_true(
		access_panel.has_staged_display_changes(),
		"Adjusting UI scale slider must stage a ui_scale display edit.",
	)
	return target_scale


## Verifies Video staged edits survive switching across all tabs and show pending tab indicator.
func test_video_staged_edit_survives_tab_switches_and_shows_indicator() -> void:
	var menu: MainMenu = _open_options_menu()
	var router: OptionsRouter = menu.options_router

	assert_false(router.has_staged_display_changes())
	assert_false(router.is_tab_pending_indicator_visible(router.video_panel))
	assert_false(router.is_tab_pending_indicator_visible(router.accessibility_panel))

	var target_res: Vector2i = _stage_video_resolution_change(router)
	assert_true(router.has_staged_display_changes())
	assert_true(router.is_tab_pending_indicator_visible(router.video_panel))
	assert_false(router.is_tab_pending_indicator_visible(router.accessibility_panel))

	# Switch through Audio (1), Gameplay (2), Controls (3), Accessibility (4), and back to Video (0).
	for tab_idx: int in [1, 2, 3, 4, 0]:
		router.select_tab_by_index(tab_idx)
		assert_true(
			router.has_staged_display_changes(),
			"Staged Video display edit must survive switching to tab %d." % tab_idx,
		)
		var staged: Dictionary = router.collect_staged_display_changes()
		assert_eq(int(staged.get("resolution_x", -1)), target_res.x)
		assert_eq(int(staged.get("resolution_y", -1)), target_res.y)
		assert_true(
			router.apply_changes_button.visible and not router.apply_changes_button.disabled,
			"ApplyChangesButton must stay visible and enabled on tab %d." % tab_idx,
		)
		assert_true(
			router.cancel_changes_button.visible and not router.cancel_changes_button.disabled,
			"CancelChangesButton must stay visible and enabled on tab %d." % tab_idx,
		)
		assert_true(
			router.is_tab_pending_indicator_visible(router.video_panel),
			"Video tab pending indicator must stay visible on tab %d." % tab_idx,
		)


## Verifies combined Video + Accessibility staged edits apply together in one transaction batch.
func test_combined_video_and_accessibility_edits_apply_in_single_batch() -> void:
	var menu: MainMenu = _open_options_menu()
	var router: OptionsRouter = menu.options_router

	var target_res: Vector2i = _stage_video_resolution_change(router)
	router.select_tab_by_index(4)
	var target_scale: float = _stage_accessibility_ui_scale_change(router)

	assert_true(router.is_tab_pending_indicator_visible(router.video_panel))
	assert_true(router.is_tab_pending_indicator_visible(router.accessibility_panel))

	var merged: Dictionary = router.collect_staged_display_changes()
	assert_eq(int(merged.get("resolution_x", -1)), target_res.x)
	assert_eq(int(merged.get("resolution_y", -1)), target_res.y)
	assert_almost_eq(float(merged.get("ui_scale", -1.0)), target_scale, 0.001)

	router.apply_changes_button.pressed.emit()
	assert_true(
		GraphicsManager.has_pending_display_transaction(),
		"Apply Changes must start one GraphicsManager display transaction.",
	)
	assert_true(
		router.display_revert_dialog.visible,
		"DisplayRevertDialog must open for the combined batch.",
	)
	assert_eq(int(GraphicsManager.get_setting("resolution_x", -1)), target_res.x)
	assert_eq(int(GraphicsManager.get_setting("resolution_y", -1)), target_res.y)
	assert_almost_eq(float(GraphicsManager.get_setting("ui_scale", -1.0)), target_scale, 0.001)

	# Confirming keeps Options open when triggered from bottom Apply Changes button.
	router.display_revert_dialog.confirmed.emit()
	assert_false(GraphicsManager.has_pending_display_transaction())
	assert_true(menu.options_menu_container.visible)
	assert_false(router.has_staged_display_changes())
	assert_false(router.is_tab_pending_indicator_visible(router.video_panel))
	assert_false(router.is_tab_pending_indicator_visible(router.accessibility_panel))


## Verifies Settings Search inline edit followed by tab jump preserves staged display edits.
func test_settings_search_jump_preserves_staged_display_edit() -> void:
	var menu: MainMenu = _open_options_menu()
	var router: OptionsRouter = menu.options_router
	var access_panel: AccessibilityPanel = router.accessibility_panel as AccessibilityPanel
	var ui_scale_slider: HSlider = access_panel.display_ui_section.ui_scale_slider

	# Stay on Video tab (0) and stage UI scale directly (as SettingsSearch mirrored controls do).
	var target_scale: float = _stage_accessibility_ui_scale_change(router)
	assert_true(router.has_staged_display_changes())

	# Simulate clicking the Settings Search row to jump to Accessibility tab (4).
	menu._on_setting_navigated(4, ui_scale_slider)
	assert_true(router.accessibility_panel.visible, "Search jump must activate Accessibility tab.")
	assert_true(
		router.has_staged_display_changes(),
		"Settings Search jump must preserve staged UI scale edit.",
	)
	assert_almost_eq(
		float(router.collect_staged_display_changes().get("ui_scale", -1.0)), target_scale, 0.001
	)
	assert_true(router.apply_changes_button.visible and not router.apply_changes_button.disabled)
	assert_true(router.cancel_changes_button.visible and not router.cancel_changes_button.disabled)


## Verifies Back, Escape, and Gamepad B open unsaved-changes dialog with summary instead of closing.
func test_exit_triggers_unsaved_dialog_and_stay_or_escape_preserves_edits() -> void:
	var menu: MainMenu = _open_options_menu()
	var router: OptionsRouter = menu.options_router
	var video_panel: VideoOptions = router.video_panel as VideoOptions
	var focus_ctrl: Control = video_panel.display_section.resolution_options
	focus_ctrl.grab_focus()

	var target_res: Vector2i = _stage_video_resolution_change(router)
	var expected_res_text: String = "%d x %d" % [target_res.x, target_res.y]

	# 1. Master Back button opens unsaved dialog with summary.
	router.master_back_button.pressed.emit()
	assert_true(
		router.unsaved_display_dialog.visible,
		"Clicking Back with staged display edits must open UnsavedDisplayDialog.",
	)
	assert_true(menu.options_menu_container.visible, "Options must remain open.")
	assert_true(
		router.unsaved_display_label.text.contains(expected_res_text),
		"UnsavedDisplayDialog must include formatted staged summary.",
	)

	# Choosing Stay closes dialog, preserves staged edits, keeps Options open, and restores focus.
	router.unsaved_display_dialog.canceled.emit()
	assert_false(router.unsaved_display_dialog.visible)
	assert_true(menu.options_menu_container.visible)
	assert_true(router.has_staged_display_changes())
	assert_eq(menu.get_viewport().gui_get_focus_owner(), focus_ctrl)

	# 2. Escape opens dialog; second Escape dismisses dialog without closing Options.
	menu._input(_make_key(KEY_ESCAPE, true))
	assert_true(
		router.unsaved_display_dialog.visible,
		"Pressing Escape with staged display edits must open UnsavedDisplayDialog.",
	)
	assert_true(menu.options_menu_container.visible)
	menu._input(_make_key(KEY_ESCAPE, true))
	assert_false(
		router.unsaved_display_dialog.visible,
		"Pressing Escape while UnsavedDisplayDialog is open must close only the dialog.",
	)
	assert_true(menu.options_menu_container.visible, "Options must stay open after dialog Escape.")
	assert_true(router.has_staged_display_changes(), "Staged edits must be preserved.")
	assert_eq(menu.get_viewport().gui_get_focus_owner(), focus_ctrl)

	# 3. Gamepad B opens dialog; second Gamepad B dismisses dialog without closing Options.
	menu._input(_make_joy_button(JOY_BUTTON_B, true))
	assert_true(router.unsaved_display_dialog.visible)
	menu._input(_make_joy_button(JOY_BUTTON_B, true))
	assert_false(router.unsaved_display_dialog.visible)
	assert_true(menu.options_menu_container.visible)
	assert_true(router.has_staged_display_changes())
	assert_eq(menu.get_viewport().gui_get_focus_owner(), focus_ctrl)


## Verifies choosing Discard Changes resets staged widgets and returns to main menu buttons.
func test_unsaved_dialog_discard_resets_widgets_and_exits_options() -> void:
	var menu: MainMenu = _open_options_menu()
	var router: OptionsRouter = menu.options_router
	var active_res_x: int = int(
		GraphicsManager.get_setting("resolution_x", VideoConfig.DEFAULT_RES_X)
	)
	var active_res_y: int = int(
		GraphicsManager.get_setting("resolution_y", VideoConfig.DEFAULT_RES_Y)
	)

	_stage_video_resolution_change(router)
	router.select_tab_by_index(4)
	_stage_accessibility_ui_scale_change(router)

	router.master_back_button.pressed.emit()
	assert_true(router.unsaved_display_dialog.visible)

	router.unsaved_display_dialog.custom_action.emit(OptionsRouter.ACTION_DISCARD_CHANGES)
	assert_false(router.unsaved_display_dialog.visible)
	assert_false(menu.options_menu_container.visible, "Discard must exit Options.")
	assert_true(menu.main_buttons.visible, "Discard must return to main menu buttons.")
	assert_false(router.has_staged_display_changes(), "Discard must clear all staged edits.")
	assert_false(router.is_tab_pending_indicator_visible(router.video_panel))
	assert_false(router.is_tab_pending_indicator_visible(router.accessibility_panel))
	assert_eq(int(GraphicsManager.get_setting("resolution_x", -1)), active_res_x)
	assert_eq(int(GraphicsManager.get_setting("resolution_y", -1)), active_res_y)


## Verifies Apply in exit dialog opens DisplayRevertDialog, exits on Keep, stays on Revert.
func test_unsaved_dialog_apply_exits_on_confirm_and_stays_on_revert() -> void:
	var menu: MainMenu = _open_options_menu()
	var router: OptionsRouter = menu.options_router

	# 1. Apply -> Revert Now keeps Options open.
	_stage_video_resolution_change(router)
	router.master_back_button.pressed.emit()
	assert_true(router.unsaved_display_dialog.visible)
	router.unsaved_display_dialog.confirmed.emit()
	assert_false(router.unsaved_display_dialog.visible)
	assert_true(
		router.display_revert_dialog.visible,
		"Apply in exit dialog must open DisplayRevertDialog.",
	)
	assert_true(menu.options_menu_container.visible, "Options must stay open during countdown.")

	router.display_revert_dialog.canceled.emit()
	assert_false(router.display_revert_dialog.visible)
	assert_false(GraphicsManager.has_pending_display_transaction())
	assert_true(
		menu.options_menu_container.visible,
		"Reverting display transaction must keep the player in Options.",
	)

	# 2. Apply -> Keep Changes closes Options and returns to main menu buttons.
	var target_res: Vector2i = _stage_video_resolution_change(router)
	router.master_back_button.pressed.emit()
	assert_true(router.unsaved_display_dialog.visible)
	router.unsaved_display_dialog.confirmed.emit()
	assert_true(router.display_revert_dialog.visible)
	assert_true(menu.options_menu_container.visible)

	router.display_revert_dialog.confirmed.emit()
	assert_false(router.display_revert_dialog.visible)
	assert_false(GraphicsManager.has_pending_display_transaction())
	assert_false(
		menu.options_menu_container.visible,
		"Confirming Keep Changes after Apply-and-Exit must close Options.",
	)
	assert_true(menu.main_buttons.visible)
	assert_eq(int(GraphicsManager.get_setting("resolution_x", -1)), target_res.x)
	assert_eq(int(GraphicsManager.get_setting("resolution_y", -1)), target_res.y)


## Verifies forcibly hiding Options rolls back active transactions and discards staged edits.
func test_forced_visibility_hide_rolls_back_active_transaction_and_staged_edits() -> void:
	var menu: MainMenu = _open_options_menu()
	var router: OptionsRouter = menu.options_router
	var active_res_x: int = int(
		GraphicsManager.get_setting("resolution_x", VideoConfig.DEFAULT_RES_X)
	)

	_stage_video_resolution_change(router)
	router.master_back_button.pressed.emit()
	router.unsaved_display_dialog.confirmed.emit()
	assert_true(GraphicsManager.has_pending_display_transaction())

	# Simulate external scene transition forcibly hiding Options.
	menu.options_menu_container.visible = false
	assert_false(
		GraphicsManager.has_pending_display_transaction(),
		"Forcibly hiding Options must defensively roll back unconfirmed display transactions.",
	)
	assert_false(
		router.has_staged_display_changes(),
		"Forcibly hiding Options must clear staged display edits.",
	)
	assert_eq(int(GraphicsManager.get_setting("resolution_x", -1)), active_res_x)


## Verifies UnsavedDisplayDialog refreshes translations and fits inside 1280x720 across locales.
func test_unsaved_display_dialog_localization_and_clamping() -> void:
	var menu: MainMenu = _open_options_menu()
	var router: OptionsRouter = menu.options_router
	_stage_video_resolution_change(router)
	router.select_tab_by_index(4)
	_stage_accessibility_ui_scale_change(router)
	router.master_back_button.pressed.emit()
	assert_true(router.unsaved_display_dialog.visible)

	for locale: String in GlobalSettings.SUPPORTED_LOCALES:
		TranslationServer.set_locale(locale)
		router._refresh_localized_dialogs()
		await get_tree().process_frame
		assert_lte(
			float(router.unsaved_display_dialog.size.x),
			1280.0 * 0.9,
			"UnsavedDisplayDialog width overflowed in locale=%s" % locale,
		)
		assert_lte(
			float(router.unsaved_display_dialog.size.y),
			720.0 * 0.9,
			"UnsavedDisplayDialog height overflowed in locale=%s" % locale,
		)
		assert_eq(
			router.unsaved_display_label.autowrap_mode,
			TextServer.AUTOWRAP_WORD_SMART,
			"UnsavedDisplayLabel must wrap long localized summaries.",
		)

	TranslationServer.set_locale("es")
	router._refresh_localized_dialogs()
	assert_eq(router.unsaved_display_dialog.title, "Cambios de pantalla sin guardar")
	assert_eq(router.unsaved_display_dialog.ok_button_text, "Aplicar cambios")
	assert_eq(router.unsaved_display_dialog.cancel_button_text, "Permanecer")
	assert_eq(router._unsaved_discard_button.text, "Descartar cambios")

	TranslationServer.set_locale("ru")
	router._refresh_localized_dialogs()
	assert_eq(router.unsaved_display_dialog.title, "Несохранённые изменения экрана")
	assert_eq(router.unsaved_display_dialog.ok_button_text, "Применить изменения")
	assert_eq(router.unsaved_display_dialog.cancel_button_text, "Остаться")
	assert_eq(router._unsaved_discard_button.text, "Отменить изменения")
