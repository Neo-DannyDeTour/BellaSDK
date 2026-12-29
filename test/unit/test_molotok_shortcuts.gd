## Unit tests for MolotokShortcuts dialog capture, Clear, Reset confirmation, and key conflicts.
class_name TestMolotokShortcuts
extends GutTest


## Verifies all built-in default bindings are unique and select_edge_ring defaults to Alt+G.
func test_default_bindings_have_no_duplicates() -> void:
	var shortcuts: MolotokShortcuts = MolotokShortcuts.new()
	assert_eq(
		shortcuts.format_shortcut(&"quick_thicken"), "G", "quick_thicken should remain bound to G."
	)
	assert_eq(
		shortcuts.format_shortcut(&"select_edge_ring"),
		"Alt+G",
		"select_edge_ring should default to Alt+G so quick_thicken does not shadow it."
	)
	for action: StringName in MolotokShortcuts.ACTION_ORDER:
		var binding: Dictionary = shortcuts.get_binding(action)
		var kc: int = MolotokGeometryUtils.get_int(binding, "keycode", int(KEY_NONE))
		var ctrl: bool = MolotokGeometryUtils.get_bool(binding, "ctrl", false)
		var shift: bool = MolotokGeometryUtils.get_bool(binding, "shift", false)
		var alt: bool = MolotokGeometryUtils.get_bool(binding, "alt", false)
		var conflict: StringName = shortcuts.find_conflict(action, kc, ctrl, shift, alt)
		assert_eq(
			conflict,
			&"",
			"Default binding for %s must not collide with %s." % [String(action), String(conflict)]
		)


## Verifies KEY_ESCAPE is rejected by set_binding and ignored when loaded from config.
func test_escape_rejected_in_set_binding_and_config_load() -> void:
	var shortcuts: MolotokShortcuts = MolotokShortcuts.new()
	var original: String = shortcuts.format_shortcut(&"tool_cut")
	shortcuts.set_binding(&"tool_cut", int(KEY_ESCAPE), false, false, false)
	assert_eq(
		shortcuts.format_shortcut(&"tool_cut"),
		original,
		"set_binding must reject KEY_ESCAPE and preserve existing binding."
	)

	var cfg_path: String = "user://test_molotok_escape_reject.cfg"
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value(MolotokShortcuts.CONFIG_SECTION, "tool_cut_keycode", int(KEY_ESCAPE))
	cfg.set_value(MolotokShortcuts.CONFIG_SECTION, "tool_cut_ctrl", false)
	cfg.set_value(MolotokShortcuts.CONFIG_SECTION, "tool_cut_shift", false)
	cfg.set_value(MolotokShortcuts.CONFIG_SECTION, "tool_cut_alt", false)
	assert_eq(cfg.save(cfg_path), OK, "Saving Escape config fixture should succeed.")

	var reloaded: MolotokShortcuts = MolotokShortcuts.new()
	assert_eq(reloaded.load_from_config(cfg_path), OK, "Loading config fixture should succeed.")
	assert_eq(
		reloaded.format_shortcut(&"tool_cut"),
		original,
		"load_from_config must ignore stored KEY_ESCAPE and keep the default binding."
	)
	DirAccess.remove_absolute(cfg_path)


## Verifies Escape cancels key capture without mutating bindings or emitting on_changed.
func test_escape_cancels_capture_without_changing_binding() -> void:
	var shortcuts: MolotokShortcuts = MolotokShortcuts.new()
	var changed_count: Array[int] = [0]
	var dialog: AcceptDialog = shortcuts.build_shortcuts_dialog(
		func() -> void: changed_count[0] += 1
	)
	add_child_autofree(dialog)

	var controller: MolotokShortcuts.ShortcutDialogController = _find_controller(dialog)
	assert_not_null(controller, "Dialog should contain ShortcutDialogController.")
	if not is_instance_valid(controller):
		return

	var orig_binding: String = shortcuts.format_shortcut(&"tool_cut")
	controller.begin_rebind(&"tool_cut")
	assert_eq(controller._capturing_action, &"tool_cut", "Controller should be capturing tool_cut.")
	assert_eq(
		controller._key_labels[&"tool_cut"].text,
		"Press key...",
		"Row label should prompt for key press while capturing."
	)

	var esc_ev: InputEventKey = InputEventKey.new()
	esc_ev.pressed = true
	esc_ev.keycode = KEY_ESCAPE
	controller._on_window_input(esc_ev)

	assert_eq(controller._capturing_action, &"", "Escape should exit capture mode.")
	assert_eq(
		shortcuts.format_shortcut(&"tool_cut"),
		orig_binding,
		"Escape during capture must leave the existing binding unchanged."
	)
	assert_eq(
		controller._key_labels[&"tool_cut"].text,
		orig_binding,
		"Row label should restore original shortcut text after Escape cancel."
	)
	assert_eq(
		controller._rebind_buttons[&"tool_cut"].text,
		"Rebind",
		"Rebind button text should restore to Rebind after Escape cancel."
	)
	assert_eq(changed_count[0], 0, "Canceling capture with Escape must not invoke on_changed.")


## Verifies per-row Clear button unbinds an action to KEY_NONE and updates UI.
func test_clear_button_unbinds_action() -> void:
	var shortcuts: MolotokShortcuts = MolotokShortcuts.new()
	var changed_count: Array[int] = [0]
	var dialog: AcceptDialog = shortcuts.build_shortcuts_dialog(
		func() -> void: changed_count[0] += 1
	)
	add_child_autofree(dialog)

	var controller: MolotokShortcuts.ShortcutDialogController = _find_controller(dialog)
	assert_not_null(controller, "Dialog should contain ShortcutDialogController.")
	if not is_instance_valid(controller):
		return

	assert_true(
		controller._clear_buttons.has(&"tool_cut"),
		"Each shortcut row should register a Clear button."
	)
	var clear_btn: Button = controller._clear_buttons[&"tool_cut"]
	assert_eq(clear_btn.text, "Clear", "Clear button should be labeled Clear.")

	clear_btn.pressed.emit()

	assert_eq(
		shortcuts.get_binding(&"tool_cut").get("keycode", -1),
		int(KEY_NONE),
		"Clicking Clear should set the action keycode to KEY_NONE."
	)
	assert_eq(
		shortcuts.format_shortcut(&"tool_cut"),
		"Unbound",
		"Cleared shortcut should format as Unbound."
	)
	assert_eq(
		controller._key_labels[&"tool_cut"].text,
		"Unbound",
		"Row key label should update to Unbound after clicking Clear."
	)
	assert_eq(changed_count[0], 1, "Clearing a binding should invoke on_changed once.")


## Verifies Reset Defaults opens a ConfirmationDialog and only resets when confirmed.
func test_reset_defaults_requires_confirmation() -> void:
	var shortcuts: MolotokShortcuts = MolotokShortcuts.new()
	shortcuts.set_binding(&"tool_cut", int(KEY_K), true, false, true)
	var changed_count: Array[int] = [0]
	var dialog: AcceptDialog = shortcuts.build_shortcuts_dialog(
		func() -> void: changed_count[0] += 1
	)
	add_child_autofree(dialog)

	var controller: MolotokShortcuts.ShortcutDialogController = _find_controller(dialog)
	assert_not_null(controller, "Dialog should contain ShortcutDialogController.")
	if not is_instance_valid(controller):
		return

	controller._on_custom_action(&"reset_defaults")

	assert_eq(
		shortcuts.format_shortcut(&"tool_cut"),
		"Ctrl+Alt+K",
		"Clicking Reset Defaults must not wipe custom bindings before confirmation."
	)
	assert_eq(
		changed_count[0],
		0,
		"Clicking Reset Defaults must not invoke on_changed before confirmation."
	)
	var confirm_dialog: ConfirmationDialog = (
		dialog.find_child("ResetConfirmDialog", true, false) as ConfirmationDialog
	)
	assert_not_null(confirm_dialog, "Clicking Reset Defaults should create a ConfirmationDialog.")
	if not is_instance_valid(confirm_dialog):
		return

	confirm_dialog.canceled.emit()
	assert_eq(
		shortcuts.format_shortcut(&"tool_cut"),
		"Ctrl+Alt+K",
		"Canceling reset confirmation must preserve custom bindings."
	)
	assert_eq(changed_count[0], 0, "Canceling reset confirmation must not invoke on_changed.")

	confirm_dialog.confirmed.emit()

	assert_eq(
		shortcuts.format_shortcut(&"tool_cut"),
		"C",
		"Confirming reset dialog should restore default bindings."
	)
	assert_eq(
		controller._key_labels[&"tool_cut"].text,
		"C",
		"Confirming reset dialog should refresh row labels."
	)
	assert_eq(changed_count[0], 1, "Confirming reset dialog should invoke on_changed once.")


## Verifies duplicate key capture is rejected with conflict warning while self-rebind is allowed.
func test_duplicate_key_rejected_and_self_rebind_allowed() -> void:
	var shortcuts: MolotokShortcuts = MolotokShortcuts.new()
	var changed_count: Array[int] = [0]
	var dialog: AcceptDialog = shortcuts.build_shortcuts_dialog(
		func() -> void: changed_count[0] += 1
	)
	add_child_autofree(dialog)

	var controller: MolotokShortcuts.ShortcutDialogController = _find_controller(dialog)
	assert_not_null(controller, "Dialog should contain ShortcutDialogController.")
	if not is_instance_valid(controller):
		return

	# Attempt to rebind tool_cut (C) to G, which is already used by quick_thicken.
	controller.begin_rebind(&"tool_cut")
	var conflict_ev: InputEventKey = InputEventKey.new()
	conflict_ev.pressed = true
	conflict_ev.keycode = KEY_G
	controller._on_window_input(conflict_ev)

	assert_eq(
		shortcuts.format_shortcut(&"tool_cut"),
		"C",
		"Conflicting key must not overwrite tool_cut binding."
	)
	assert_eq(changed_count[0], 0, "Rejected conflicting key must not invoke on_changed.")
	assert_true(
		controller._hint_label.text.contains("Quick Thicken"),
		"Hint label should display the conflicting action name."
	)
	assert_eq(
		controller._capturing_action,
		&"tool_cut",
		"Capture mode should remain active after a conflict so the user can pick another key."
	)

	# Rebinding tool_cut to its own current key (C) must NOT trigger a self-conflict.
	var self_ev: InputEventKey = InputEventKey.new()
	self_ev.pressed = true
	self_ev.keycode = KEY_C
	controller._on_window_input(self_ev)

	assert_eq(
		controller._capturing_action,
		&"",
		"Rebinding an action to its own current key should complete capture cleanly."
	)
	assert_eq(
		shortcuts.format_shortcut(&"tool_cut"),
		"C",
		"Self-rebind should keep the action's current binding."
	)
	assert_eq(changed_count[0], 1, "Self-rebind should complete and invoke on_changed.")


## Finds the ShortcutDialogController child node inside [param dialog].
func _find_controller(dialog: AcceptDialog) -> MolotokShortcuts.ShortcutDialogController:
	for child: Node in dialog.get_children():
		if child is MolotokShortcuts.ShortcutDialogController:
			return child as MolotokShortcuts.ShortcutDialogController
	return null
