## Unit tests for SceneLoadRecoveryOverlay focus lifecycle, signals, navigation, and localization.
class_name TestSceneLoadRecoveryOverlay
extends GutTest

var _saved_locale: String = "en"


func before_each() -> void:
	_saved_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("en")
	if is_instance_valid(UIFocusManager):
		UIFocusManager.clear_history()


func after_each() -> void:
	TranslationServer.set_locale(_saved_locale)
	clear_signal_watcher()
	if is_instance_valid(UIFocusManager):
		UIFocusManager.clear_history()


## Verifies present() pushes a menu layer and focuses Retry, while dismiss() restores prior focus
## and removes the overlay from UIFocusManager stacks.
func test_present_and_dismiss_restore_prior_focus_and_balance_stacks() -> void:
	var host: VBoxContainer = VBoxContainer.new()
	var prior_btn: Button = Button.new()
	prior_btn.text = "Prior"
	host.add_child(prior_btn)
	add_child_autofree(host)

	var overlay: SceneLoadRecoveryOverlay = SceneLoadRecoveryOverlay.new()
	add_child_autofree(overlay)

	assert_false(overlay.visible, "Overlay must start hidden.")
	prior_btn.grab_focus()
	assert_eq(get_viewport().gui_get_focus_owner(), prior_btn)

	overlay.present("Unable to Load Scene")
	assert_true(overlay.visible, "Overlay must become visible on present().")
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		overlay.retry_button,
		"present() must focus retry_button.",
	)
	assert_eq(UIFocusManager._focus_stack.size(), 1, "present() must push prior focus once.")
	assert_true(
		UIFocusManager._active_roots.has(overlay),
		"present() must register overlay in _active_roots.",
	)

	overlay.dismiss()
	assert_false(overlay.visible, "dismiss() must hide the overlay.")
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		prior_btn,
		"dismiss() must restore focus to the control focused before present().",
	)
	assert_eq(UIFocusManager._focus_stack.size(), 0, "dismiss() must pop the pushed focus entry.")
	assert_false(
		UIFocusManager._active_roots.has(overlay),
		"dismiss() must unregister overlay from _active_roots.",
	)


## Verifies repeated error-retry cycles, duplicate present(), and duplicate dismiss()
## never grow focus history or pop an outer menu's focus entry.
func test_repeated_error_retry_cycles_and_duplicate_calls_stay_balanced() -> void:
	var outer_root: VBoxContainer = VBoxContainer.new()
	var outer_btn: Button = Button.new()
	var prior_btn: Button = Button.new()
	outer_root.add_child(outer_btn)
	outer_root.add_child(prior_btn)
	add_child_autofree(outer_root)

	var overlay: SceneLoadRecoveryOverlay = SceneLoadRecoveryOverlay.new()
	add_child_autofree(overlay)

	UIFocusManager.push_current_focus(outer_btn)
	prior_btn.grab_focus()

	for cycle: int in range(4):
		overlay.present("Attempt %d" % cycle)
		# Duplicate present() while already visible must not push a second entry.
		overlay.present("Attempt %d updated" % cycle)
		assert_eq(
			UIFocusManager._focus_stack.size(),
			2,
			"Duplicate present() must not grow _focus_stack beyond outer + prior.",
		)
		assert_eq(
			UIFocusManager._active_roots.count(overlay),
			1,
			"Overlay must appear only once in _active_roots.",
		)
		assert_eq(
			get_viewport().gui_get_focus_owner(),
			overlay.retry_button,
			"Duplicate present() must keep focus on retry_button.",
		)

		overlay.dismiss()
		# Duplicate dismiss() while hidden must be a safe no-op that preserves outer_btn.
		overlay.dismiss()
		assert_eq(
			get_viewport().gui_get_focus_owner(),
			prior_btn,
			"dismiss() must restore prior_btn on cycle %d." % cycle,
		)
		assert_eq(
			UIFocusManager._focus_stack,
			[outer_btn],
			"dismiss() must leave outer menu focus history intact on cycle %d." % cycle,
		)
		assert_false(UIFocusManager._active_roots.has(overlay))

	# Silent dismiss(false) must discard the overlay's entry without moving focus or popping outer.
	overlay.present("Silent close test")
	assert_eq(UIFocusManager._focus_stack, [outer_btn, prior_btn])
	overlay.dismiss(false)
	overlay.dismiss(false)
	assert_eq(
		UIFocusManager._focus_stack,
		[outer_btn],
		"dismiss(false) must discard only the overlay's focus entry.",
	)
	assert_false(UIFocusManager._active_roots.has(overlay))


## Verifies freeing an open overlay unregisters it from UIFocusManager without leaking entries.
func test_freeing_open_overlay_unregisters_focus_layer() -> void:
	var host: VBoxContainer = VBoxContainer.new()
	var outer_btn: Button = Button.new()
	var prior_btn: Button = Button.new()
	host.add_child(outer_btn)
	host.add_child(prior_btn)
	add_child_autofree(host)

	UIFocusManager.push_current_focus(outer_btn)
	prior_btn.grab_focus()

	var overlay: SceneLoadRecoveryOverlay = SceneLoadRecoveryOverlay.new()
	add_child(overlay)
	overlay.present("Free while open")
	assert_eq(UIFocusManager._focus_stack, [outer_btn, prior_btn])
	assert_true(UIFocusManager._active_roots.has(overlay))

	remove_child(overlay)
	overlay.free()

	assert_eq(
		UIFocusManager._active_roots.size(),
		0,
		"Freeing an open overlay must remove it from _active_roots.",
	)
	assert_eq(
		UIFocusManager._focus_stack,
		[outer_btn],
		"Freeing an open overlay must discard its pushed entry while keeping outer history.",
	)


## Verifies Retry and Return to Main Menu buttons emit their respective signals.
func test_retry_and_return_to_menu_signals() -> void:
	var overlay: SceneLoadRecoveryOverlay = SceneLoadRecoveryOverlay.new()
	add_child_autofree(overlay)
	watch_signals(overlay)

	overlay.present("Load failed")
	overlay.retry_button.pressed.emit()
	assert_signal_emit_count(
		overlay, "retry_requested", 1, "Retry button must emit retry_requested."
	)

	overlay.return_to_menu_button.pressed.emit()
	assert_signal_emit_count(
		overlay,
		"return_to_menu_requested",
		1,
		"Return to Main Menu button must emit return_to_menu_requested.",
	)


## Verifies bidirectional horizontal and tab focus neighbor wiring between the two action buttons.
func test_focus_neighbor_wiring_between_action_buttons() -> void:
	var overlay: SceneLoadRecoveryOverlay = SceneLoadRecoveryOverlay.new()
	add_child_autofree(overlay)

	var retry_btn: Button = overlay.retry_button
	var menu_btn: Button = overlay.return_to_menu_button
	assert_not_null(retry_btn)
	assert_not_null(menu_btn)

	assert_eq(retry_btn.get_node_or_null(retry_btn.focus_neighbor_left), menu_btn)
	assert_eq(retry_btn.get_node_or_null(retry_btn.focus_neighbor_right), menu_btn)
	assert_eq(retry_btn.get_node_or_null(retry_btn.focus_next), menu_btn)
	assert_eq(retry_btn.get_node_or_null(retry_btn.focus_previous), menu_btn)

	assert_eq(menu_btn.get_node_or_null(menu_btn.focus_neighbor_left), retry_btn)
	assert_eq(menu_btn.get_node_or_null(menu_btn.focus_neighbor_right), retry_btn)
	assert_eq(menu_btn.get_node_or_null(menu_btn.focus_next), retry_btn)
	assert_eq(menu_btn.get_node_or_null(menu_btn.focus_previous), retry_btn)


## Verifies locale updates refresh title, message, and button labels, including custom translators.
func test_locale_updates_and_custom_translator() -> void:
	var overlay: SceneLoadRecoveryOverlay = SceneLoadRecoveryOverlay.new(
		"Unable to Load Level", false, "TestRecoveryOverlay"
	)
	add_child_autofree(overlay)
	assert_null(overlay.backdrop_rect, "Backdrop must be omitted when p_show_backdrop is false.")

	var msg_key: String = (
		"No level was selected to load. " + "Please return to the main menu and try again."
	)
	overlay.present(msg_key)
	assert_eq(overlay.title_label.text, "Unable to Load Level")
	assert_eq(overlay.message_label.text, msg_key)
	assert_eq(overlay.retry_button.text, "Retry")
	assert_eq(overlay.return_to_menu_button.text, "Return to Main Menu")

	TranslationServer.set_locale("es")
	overlay.notification(Node.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(overlay.title_label.text, "No se pudo cargar el nivel")
	assert_eq(
		overlay.message_label.text,
		(
			"No se seleccionó ningún nivel para cargar. "
			+ "Vuelve al menú principal e inténtalo de nuevo."
		),
	)
	assert_eq(overlay.retry_button.text, "Reintentar")
	assert_eq(overlay.return_to_menu_button.text, "Volver al menú principal")

	TranslationServer.set_locale("ru")
	overlay.notification(Node.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(overlay.retry_button.text, tr("Retry"))
	assert_eq(overlay.return_to_menu_button.text, tr("Return to Main Menu"))

	# Custom translator callable overrides default tr() lookup for the message body.
	var custom_translator: Callable = func(key: String) -> String:
		return "[%s:%s]" % [TranslationServer.get_locale(), key]
	overlay.set_message_key("CUSTOM_KEY", custom_translator)
	assert_eq(overlay.message_label.text, "[ru:CUSTOM_KEY]")

	TranslationServer.set_locale("en")
	overlay.notification(Node.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(overlay.message_label.text, "[en:CUSTOM_KEY]")
