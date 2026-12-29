## Unit tests for pause-mode Return to Main Menu button, MenuConfirmDialog,
## destructive pause action confirmation guards, ChapterScreen pause confirmation,
## Escape/Gamepad B cancel routing, and dialog reset on pause teardown.
class_name TestPauseMenuConfirmPrompts
extends GutTest

const MAIN_MENU_SCENE: PackedScene = preload("res://ui/main_menu.tscn")
const CHAPTER_SCREEN_SCENE: PackedScene = preload("res://ui/menu_chapter_screen.tscn")
const CONFIRM_DIALOG_SCENE: PackedScene = preload("res://ui/menu_confirm_dialog.tscn")
const REFERENCE_VIEWPORT_SIZE: Vector2 = Vector2(1280.0, 780.0)


## Minimal pause host exposing toggle_pause() to activate MainMenu pause context.
class MockPauseHost:
	extends Node

	var toggle_count: int = 0

	func toggle_pause() -> void:
		toggle_count += 1


## Subclass recording ReturnToMainMenu transition without replacing the GUT runner scene.
class ProbePauseMainMenu:
	extends MainMenu

	var prepared_count: int = 0
	var transition_requested: bool = false

	func prepare_for_level_transition() -> void:
		prepared_count += 1
		await super.prepare_for_level_transition()

	func _transition_to_main_menu() -> void:
		transition_requested = true


var _saved_locale: String = "en"
var _saved_paused: bool = false
var _saved_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_VISIBLE


func before_each() -> void:
	_saved_locale = TranslationServer.get_locale()
	_saved_paused = get_tree().paused
	_saved_mouse_mode = Input.mouse_mode
	TranslationServer.set_locale("en")
	get_tree().paused = false
	if is_instance_valid(UIFocusManager):
		UIFocusManager.clear_history()


func after_each() -> void:
	get_tree().paused = _saved_paused
	TranslationServer.set_locale(_saved_locale)
	Input.mouse_mode = _saved_mouse_mode
	if is_instance_valid(UIFocusManager):
		UIFocusManager.clear_history()
	# Clean up any LoadingScreen added to root during chapter launch tests.
	var root: Window = get_tree().root
	if is_instance_valid(root):
		for child: Node in root.get_children():
			if child is LoadingScreen:
				child.queue_free()


## Builds a key press InputEvent for Escape cancel testing.
func _make_key(code: Key, pressed: bool = true) -> InputEventKey:
	var ev: InputEventKey = InputEventKey.new()
	ev.physical_keycode = code
	ev.keycode = code
	ev.pressed = pressed
	return ev


## Builds a joypad button press InputEvent for Gamepad B cancel testing.
func _make_joy_button(button_idx: JoyButton, pressed: bool = true) -> InputEventJoypadButton:
	var ev: InputEventJoypadButton = InputEventJoypadButton.new()
	ev.button_index = button_idx
	ev.pressed = pressed
	return ev


## Instantiates MainMenu inside a MockPauseHost so pause mode is active.
func _create_paused_main_menu() -> Array:
	var host: MockPauseHost = MockPauseHost.new()
	add_child_autofree(host)
	var menu: MainMenu = MAIN_MENU_SCENE.instantiate() as MainMenu
	host.add_child(menu)
	return [host, menu]


## Verifies ReturnToMainMenu is hidden on title screen, visible when paused, and placed above Exit.
func test_return_to_main_menu_visibility_and_ordering() -> void:
	var title_menu: MainMenu = MAIN_MENU_SCENE.instantiate() as MainMenu
	add_child_autofree(title_menu)

	assert_false(title_menu.is_pause_mode(), "Standalone MainMenu must not be in pause mode.")
	assert_not_null(title_menu.return_to_main_menu_button, "ReturnToMainMenu button must exist.")
	assert_false(
		title_menu.return_to_main_menu_button.visible,
		"ReturnToMainMenu must be hidden on the standalone title screen.",
	)

	var paused_pair: Array = _create_paused_main_menu()
	var pause_menu: MainMenu = paused_pair[1] as MainMenu
	assert_true(pause_menu.is_pause_mode(), "Hosted MainMenu must detect pause mode.")
	assert_true(
		pause_menu.return_to_main_menu_button.visible,
		"ReturnToMainMenu must be visible when paused.",
	)
	assert_eq(
		pause_menu.return_to_main_menu_button.get_index() + 1,
		pause_menu.exit_button.get_index(),
		"ReturnToMainMenu must be placed directly above Exit in MainButtons.",
	)


## Verifies all 8 pause buttons fit cleanly within PlateContainer and 1280x780 across locales.
func test_pause_menu_eight_buttons_fit_within_1280x780_across_locales() -> void:
	var paused_pair: Array = _create_paused_main_menu()
	var menu: MainMenu = paused_pair[1] as MainMenu
	menu.load_button.show()

	var plate_container: Control = menu.find_child("PlateContainer", true, false) as Control
	assert_not_null(plate_container, "PlateContainer must exist.")

	for locale: String in GlobalSettings.SUPPORTED_LOCALES:
		TranslationServer.set_locale(locale)
		menu.propagate_notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
		await get_tree().process_frame

		var min_sz: Vector2 = menu.main_buttons.get_combined_minimum_size()
		assert_lte(
			min_sz.x,
			REFERENCE_VIEWPORT_SIZE.x,
			"MainButtons width %.1f overflowed 1280px in locale=%s" % [min_sz.x, locale],
		)
		assert_lte(
			min_sz.y,
			REFERENCE_VIEWPORT_SIZE.y,
			"MainButtons height %.1f overflowed 780px in locale=%s" % [min_sz.y, locale],
		)


## Verifies MenuConfirmDialog defaults focus to Cancel, localizes text, and restores trigger focus.
func test_menu_confirm_dialog_defaults_focus_to_cancel_and_localizes() -> void:
	var container: VBoxContainer = VBoxContainer.new()
	add_child_autofree(container)
	var trigger_btn: Button = Button.new()
	trigger_btn.text = "Trigger"
	container.add_child(trigger_btn)

	var dlg: MenuConfirmDialog = CONFIRM_DIALOG_SCENE.instantiate() as MenuConfirmDialog
	add_child_autofree(dlg)

	assert_eq(
		dlg.process_mode,
		Node.PROCESS_MODE_ALWAYS,
		"MenuConfirmDialog must use PROCESS_MODE_ALWAYS so it works while paused.",
	)

	trigger_btn.grab_focus()
	var confirmed_calls: Array[int] = []
	dlg.open_prompt(
		MainMenu.CONFIRM_RETURN_TITLE,
		MainMenu.CONFIRM_RETURN_BODY,
		MainMenu.CONFIRM_RETURN_ACTION,
		func() -> void: confirmed_calls.append(1),
		trigger_btn,
		container,
	)

	assert_true(dlg.visible, "MenuConfirmDialog must be visible after open_prompt().")
	assert_eq(dlg.title, "Return to Main Menu?")
	assert_eq(dlg.ok_button_text, "Return to Main Menu")
	assert_eq(dlg.cancel_button_text, "Cancel")
	assert_true(
		dlg.get_cancel_button().has_focus(),
		"Default focus inside MenuConfirmDialog must land on the Cancel button.",
	)

	TranslationServer.set_locale("es")
	dlg.notification(Node.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(dlg.title, "¿Volver al menú principal?")
	assert_eq(dlg.ok_button_text, "Volver al menú principal")
	assert_eq(dlg.cancel_button_text, "Cancelar")

	TranslationServer.set_locale("ru")
	dlg.notification(Node.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(dlg.title, "Вернуться в главное меню?")
	assert_eq(dlg.ok_button_text, "Вернуться в главное меню")
	assert_eq(dlg.cancel_button_text, "Отмена")

	assert_true(dlg.close_active_dialog(), "close_active_dialog() must close the visible dialog.")
	assert_false(dlg.visible, "Dialog must hide after cancel.")
	assert_eq(confirmed_calls.size(), 0, "Confirm callback must not fire when canceled.")
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		trigger_btn,
		"Focus must return to the triggering button after canceling.",
	)


## Verifies ReturnToMainMenu, RestartGame, and Exit open MenuConfirmDialog in pause mode,
## and Escape/Gamepad B cancels only the dialog without resuming gameplay.
func test_pause_menu_guards_destructive_actions_and_cancel_routing() -> void:
	var paused_pair: Array = _create_paused_main_menu()
	var host: MockPauseHost = paused_pair[0] as MockPauseHost
	var menu: MainMenu = paused_pair[1] as MainMenu
	get_tree().paused = true

	# 1. Return to Main Menu -> Escape dismisses only the dialog and restores focus.
	menu.return_to_main_menu_button.grab_focus()
	menu.return_to_main_menu_button.pressed.emit()
	assert_true(menu.confirm_dialog.visible, "ReturnToMainMenu must open MenuConfirmDialog.")
	assert_eq(menu.confirm_dialog.title, "Return to Main Menu?")
	assert_eq(menu.confirm_dialog.ok_button_text, "Return to Main Menu")
	assert_true(menu.confirm_dialog.get_cancel_button().has_focus())

	menu._input(_make_key(KEY_ESCAPE, true))
	assert_false(menu.confirm_dialog.visible, "Escape must dismiss MenuConfirmDialog.")
	assert_true(menu.main_buttons.visible, "Pause menu must stay open after canceling dialog.")
	assert_true(get_tree().paused, "Gameplay must remain paused after canceling dialog.")
	assert_eq(host.toggle_count, 0, "Cancel must not invoke toggle_pause() to resume gameplay.")
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		menu.return_to_main_menu_button,
		"Focus must return to ReturnToMainMenu button on cancel.",
	)

	# 2. RestartGame -> Gamepad B dismisses only the dialog and restores focus.
	menu.restart_button.grab_focus()
	menu.restart_button.pressed.emit()
	assert_true(menu.confirm_dialog.visible, "RestartGame must open MenuConfirmDialog when paused.")
	assert_eq(menu.confirm_dialog.title, "Restart Level?")
	assert_eq(menu.confirm_dialog.ok_button_text, "Restart")
	assert_true(menu.confirm_dialog.get_cancel_button().has_focus())

	menu._input(_make_joy_button(JOY_BUTTON_B, true))
	assert_false(menu.confirm_dialog.visible, "Gamepad B must dismiss MenuConfirmDialog.")
	assert_true(get_tree().paused, "Gameplay must remain paused after canceling Restart.")
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		menu.restart_button,
		"Focus must return to RestartGame button on cancel.",
	)

	# 3. Exit -> Escape dismisses only the dialog and restores focus.
	menu.exit_button.grab_focus()
	menu.exit_button.pressed.emit()
	assert_true(menu.confirm_dialog.visible, "Exit must open MenuConfirmDialog when paused.")
	assert_eq(menu.confirm_dialog.title, "Exit Game?")
	assert_eq(menu.confirm_dialog.ok_button_text, "Exit")
	assert_true(menu.confirm_dialog.get_cancel_button().has_focus())

	menu._input(_make_key(KEY_ESCAPE, true))
	assert_false(menu.confirm_dialog.visible, "Escape must dismiss Exit MenuConfirmDialog.")
	assert_true(get_tree().paused, "Gameplay must remain paused after canceling Exit.")
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		menu.exit_button,
		"Focus must return to Exit button on cancel.",
	)


## Verifies ChapterScreen confirms Play and double-click while paused,
## and launches immediately from the standalone title screen.
func test_chapter_screen_pause_confirmation_and_title_immediate_launch() -> void:
	# 1. Pause mode: Play click and double-click require confirmation before transitioning.
	var paused_pair: Array = _create_paused_main_menu()
	var pause_menu: MainMenu = paused_pair[1] as MainMenu
	get_tree().paused = true

	var paused_chapters: ChapterScreen = CHAPTER_SCREEN_SCENE.instantiate() as ChapterScreen
	pause_menu.add_child(paused_chapters)
	await get_tree().process_frame

	assert_true(
		paused_chapters.is_in_pause_context(),
		"ChapterScreen hosted under paused MainMenu must detect pause context.",
	)
	assert_not_null(paused_chapters.selected_chapter, "A chapter should be selected by default.")

	paused_chapters.play_button.grab_focus()
	paused_chapters.play_button.pressed.emit()
	assert_true(
		paused_chapters.confirm_dialog.visible,
		"Clicking Play while paused must open MenuConfirmDialog.",
	)
	assert_false(
		paused_chapters._is_transitioning,
		"ChapterScreen must not set _is_transitioning before confirmation.",
	)
	assert_true(paused_chapters.confirm_dialog.get_cancel_button().has_focus())

	# Escape closes only the confirmation dialog, keeping ChapterScreen open.
	paused_chapters._input(_make_key(KEY_ESCAPE, true))
	assert_false(paused_chapters.confirm_dialog.visible)
	assert_false(
		paused_chapters.is_queued_for_deletion(),
		"Escape while confirm dialog is open must not close ChapterScreen.",
	)
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		paused_chapters.play_button,
		"Focus must return to PlayButton after canceling chapter confirmation.",
	)

	# Double-clicking a chapter card while paused opens MenuConfirmDialog and restores card focus.
	var first_card_btn: HorrorButton = null
	for child: Node in paused_chapters.chapter_list.get_children():
		if child is CanvasItem and (child as CanvasItem).visible:
			var candidate: HorrorButton = child.get_node_or_null("HorrorButton") as HorrorButton
			if is_instance_valid(candidate):
				first_card_btn = candidate
				break
	assert_not_null(first_card_btn, "At least one visible chapter card button must exist.")

	first_card_btn.grab_focus()
	var dbl_click: InputEventMouseButton = InputEventMouseButton.new()
	dbl_click.button_index = MOUSE_BUTTON_LEFT
	dbl_click.pressed = true
	dbl_click.double_click = true
	paused_chapters._on_image_gui_input(dbl_click, paused_chapters.selected_chapter, first_card_btn)
	assert_true(
		paused_chapters.confirm_dialog.visible,
		"Double-clicking a chapter card while paused must open MenuConfirmDialog.",
	)
	assert_false(paused_chapters._is_transitioning)

	paused_chapters._input(_make_joy_button(JOY_BUTTON_B, true))
	assert_false(paused_chapters.confirm_dialog.visible)
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		first_card_btn,
		"Focus must return to the double-clicked chapter card on cancel.",
	)

	# 2. Standalone title screen: Play launches immediately without confirmation dialog.
	get_tree().paused = false
	var title_menu: MainMenu = MAIN_MENU_SCENE.instantiate() as MainMenu
	add_child_autofree(title_menu)
	var title_chapters: ChapterScreen = CHAPTER_SCREEN_SCENE.instantiate() as ChapterScreen
	title_menu.add_child(title_chapters)
	await get_tree().process_frame

	assert_false(
		title_chapters.is_in_pause_context(),
		"ChapterScreen under standalone title menu must not report pause context.",
	)
	title_chapters.play_button.pressed.emit()
	assert_false(
		title_chapters.confirm_dialog.visible,
		"Launching a chapter from the standalone title screen must not show confirmation dialog.",
	)
	assert_true(
		title_chapters._is_transitioning,
		"Launching a chapter from the title screen must transition immediately.",
	)


## Verifies open confirmation dialogs reset on _return_to_main_buttons() and toggle_pause() hide.
func test_open_confirm_dialogs_reset_on_return_and_pause_hide() -> void:
	var paused_pair: Array = _create_paused_main_menu()
	var menu: MainMenu = paused_pair[1] as MainMenu
	menu.exit_button.pressed.emit()
	assert_true(menu.confirm_dialog.visible)

	menu._return_to_main_buttons()
	assert_false(
		menu.confirm_dialog.visible,
		"_return_to_main_buttons() must reset any open confirmation dialog.",
	)

	var controller: SystemMenuController = SystemMenuController.new()
	add_child_autofree(controller)
	controller.toggle_pause()
	var pause_menu: MainMenu = controller.menu_instance as MainMenu
	assert_not_null(pause_menu)

	pause_menu.return_to_main_menu_button.pressed.emit()
	assert_true(pause_menu.confirm_dialog.visible)

	controller.toggle_pause()
	assert_false(
		pause_menu.confirm_dialog.visible,
		"SystemMenuController.toggle_pause() hiding pause menu must reset open confirm dialogs.",
	)
	assert_false(get_tree().paused)


## Verifies confirming ReturnToMainMenu runs prepare_for_level_transition, unpauses,
## restores visible mouse mode, and triggers the title-screen transition.
func test_confirming_return_to_main_menu_unpauses_and_transitions() -> void:
	var host: MockPauseHost = MockPauseHost.new()
	add_child_autofree(host)

	var menu: ProbePauseMainMenu = ProbePauseMainMenu.new()
	var main_btns: VBoxContainer = VBoxContainer.new()
	main_btns.name = "MainButtons"
	menu.add_child(main_btns)
	main_btns.owner = menu
	main_btns.unique_name_in_owner = true

	var return_btn: Button = Button.new()
	return_btn.name = "ReturnToMainMenu"
	main_btns.add_child(return_btn)
	return_btn.owner = menu
	return_btn.unique_name_in_owner = true

	var dlg: MenuConfirmDialog = CONFIRM_DIALOG_SCENE.instantiate() as MenuConfirmDialog
	dlg.name = "MenuConfirmDialog"
	menu.add_child(dlg)
	dlg.owner = menu
	dlg.unique_name_in_owner = true

	# Add minimal required @onready nodes referenced by MainMenu.
	for entry: Array in [
		["GameNameLabel", Label.new(), true],
		["PlateCenterContainer", CenterContainer.new(), true],
		["CenterContainer", Control.new(), true],
		["SaveLoadPanel", Panel.new(), false],
		["Continue", Button.new(), true],
		["NewGame", Button.new(), true],
		["RestartGame", Button.new(), true],
		["SaveGame", Button.new(), true],
		["LoadGame", Button.new(), true],
		["Options", Button.new(), true],
		["Exit", Button.new(), true],
	]:
		var node: Node = entry[1] as Node
		node.name = str(entry[0])
		if bool(entry[2]):
			node.unique_name_in_owner = true
		menu.add_child(node)
		node.owner = menu

	host.add_child(menu)
	get_tree().paused = true

	menu.return_to_main_menu_button.pressed.emit()
	assert_true(menu.confirm_dialog.visible, "ReturnToMainMenu must open confirmation dialog.")
	menu.confirm_dialog.confirmed.emit()
	await get_tree().process_frame
	await get_tree().process_frame

	assert_eq(menu.prepared_count, 1, "prepare_for_level_transition() must run once.")
	assert_false(get_tree().paused, "Scene tree must be unpaused after confirming Return.")
	assert_eq(Input.mouse_mode, Input.MOUSE_MODE_VISIBLE, "Mouse mode must be VISIBLE.")
	assert_true(menu.transition_requested, "SceneTransition to main_menu.tscn must be triggered.")


## Verifies MenuConfirmDialog balances UIFocusManager._focus_stack across confirm,
## close_active_dialog(false), reset_dialog(), and re-opened prompts without popping outer entries.
func test_menu_confirm_dialog_balances_focus_stack_across_close_paths() -> void:
	var container: VBoxContainer = VBoxContainer.new()
	add_child_autofree(container)
	var outer_btn: Button = Button.new()
	var trigger_a: Button = Button.new()
	var trigger_b: Button = Button.new()
	container.add_child(outer_btn)
	container.add_child(trigger_a)
	container.add_child(trigger_b)

	var dlg: MenuConfirmDialog = CONFIRM_DIALOG_SCENE.instantiate() as MenuConfirmDialog
	add_child_autofree(dlg)

	UIFocusManager.push_current_focus(outer_btn)
	assert_eq(UIFocusManager._focus_stack, [outer_btn])

	# 1. Confirming must execute callback and pop the dialog's pushed focus entry.
	var confirm_count: Array[int] = []
	trigger_a.grab_focus()
	dlg.open_prompt(
		MainMenu.CONFIRM_RETURN_TITLE,
		MainMenu.CONFIRM_RETURN_BODY,
		MainMenu.CONFIRM_RETURN_ACTION,
		func() -> void: confirm_count.append(1),
		trigger_a,
		container,
	)
	assert_eq(UIFocusManager._focus_stack, [outer_btn, trigger_a])
	dlg.confirmed.emit()
	assert_eq(confirm_count.size(), 1, "Confirm callback must run on confirmed.")
	assert_eq(
		UIFocusManager._focus_stack,
		[outer_btn],
		"Confirming MenuConfirmDialog must pop its pushed focus entry.",
	)

	# 2. Silent close_active_dialog(false) must pop without restoring focus or popping outer_btn.
	trigger_a.grab_focus()
	(
		dlg
		. open_prompt(
			MainMenu.CONFIRM_RETURN_TITLE,
			MainMenu.CONFIRM_RETURN_BODY,
			MainMenu.CONFIRM_RETURN_ACTION,
			Callable(),
			trigger_a,
			container,
		)
	)
	assert_eq(UIFocusManager._focus_stack, [outer_btn, trigger_a])
	assert_true(dlg.close_active_dialog(false))
	assert_false(dlg.close_active_dialog(false))
	assert_eq(
		UIFocusManager._focus_stack,
		[outer_btn],
		"close_active_dialog(false) must pop only the dialog's focus entry.",
	)

	# 3. reset_dialog() (even called repeatedly) must pop once and keep outer_btn intact.
	trigger_a.grab_focus()
	(
		dlg
		. open_prompt(
			MainMenu.CONFIRM_RETURN_TITLE,
			MainMenu.CONFIRM_RETURN_BODY,
			MainMenu.CONFIRM_RETURN_ACTION,
			Callable(),
			trigger_a,
			container,
		)
	)
	assert_eq(UIFocusManager._focus_stack, [outer_btn, trigger_a])
	dlg.reset_dialog()
	dlg.reset_dialog()
	assert_eq(
		UIFocusManager._focus_stack,
		[outer_btn],
		"Repeated reset_dialog() calls must not pop outer menu focus entries.",
	)

	# 4. Re-opening open_prompt() while already open must replace the prior pushed entry.
	trigger_a.grab_focus()
	(
		dlg
		. open_prompt(
			MainMenu.CONFIRM_RETURN_TITLE,
			MainMenu.CONFIRM_RETURN_BODY,
			MainMenu.CONFIRM_RETURN_ACTION,
			Callable(),
			trigger_a,
			container,
		)
	)
	assert_eq(UIFocusManager._focus_stack, [outer_btn, trigger_a])
	(
		dlg
		. open_prompt(
			MainMenu.CONFIRM_EXIT_TITLE,
			MainMenu.CONFIRM_EXIT_BODY,
			MainMenu.CONFIRM_EXIT_ACTION,
			Callable(),
			trigger_b,
			container,
		)
	)
	assert_eq(
		UIFocusManager._focus_stack,
		[outer_btn, trigger_b],
		"Re-opening open_prompt() while open must not leak the first trigger onto _focus_stack.",
	)
	dlg.reset_dialog()
	assert_eq(UIFocusManager._focus_stack, [outer_btn])
