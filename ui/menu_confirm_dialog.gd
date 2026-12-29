## Reusable pause-safe modal confirmation dialog with localized copy and UIFocusManager handoff.
class_name MenuConfirmDialog
extends ConfirmationDialog

## Default translation key used for the cancel button when none is specified.
const DEFAULT_CANCEL_KEY: String = "Cancel"

## Minimum dialog width and height in pixels to keep wrapped prompts legible.
const DEFAULT_MIN_SIZE: Vector2i = Vector2i(460, 170)

## Minimum label width in pixels before wrapping long localized warning text.
const DEFAULT_LABEL_MIN_WIDTH: float = 420.0

## Pending callback executed only when the player explicitly confirms the dialog.
var _on_confirm: Callable = Callable()

## Control that triggered the dialog, used to restore keyboard/gamepad focus on cancel.
var _trigger_control: Control = null

## Menu container root passed to [UIFocusManager] when restoring focus on cancel.
var _fallback_root: Control = null

## Control pushed onto [UIFocusManager] by the active prompt for balanced cleanup.
var _pushed_focus_control: Control = null


## Configures pause-safe processing, centered placement, label wrapping, and dialog signals.
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	initial_position = Window.WINDOW_INITIAL_POSITION_CENTER_MAIN_WINDOW_SCREEN
	min_size = DEFAULT_MIN_SIZE
	_configure_dialog_label()

	if not confirmed.is_connected(_on_confirmed):
		confirmed.connect(_on_confirmed)
	if not canceled.is_connected(_on_canceled):
		canceled.connect(_on_canceled)
	if not close_requested.is_connected(_on_close_requested):
		close_requested.connect(_on_close_requested)
	if not window_input.is_connected(_on_window_input):
		window_input.connect(_on_window_input)

	hide()


## Refreshes localized strings on locale changes and cleans up pushed focus on tree exit.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		SettingsControlHelpers.refresh_localized_modal(self)
	elif what == NOTIFICATION_EXIT_TREE:
		_clear_pending_state()


## Opens the confirmation dialog centered with localized strings and Cancel focused by default.
func open_prompt(
	title_key: String,
	body_key: String,
	confirm_key: String,
	on_confirm: Callable,
	trigger_control: Control = null,
	fallback_root: Control = null,
	cancel_key: String = DEFAULT_CANCEL_KEY,
	body_args: Array = [],
) -> void:
	_pop_pushed_focus_entry()
	_on_confirm = on_confirm
	_fallback_root = fallback_root

	var recorded_trigger: Control = trigger_control
	if not is_instance_valid(recorded_trigger):
		var vp: Viewport = get_viewport()
		if is_instance_valid(vp):
			recorded_trigger = vp.gui_get_focus_owner()
	_trigger_control = recorded_trigger

	if is_instance_valid(UIFocusManager) and is_instance_valid(_trigger_control):
		if UIFocusManager.push_current_focus(_trigger_control):
			_pushed_focus_control = _trigger_control

	SettingsControlHelpers.register_localized_modal(
		self, title_key, confirm_key, cancel_key, body_key
	)
	if not body_args.is_empty():
		SettingsControlHelpers.set_localized_modal_body(self, body_key, body_args)

	_configure_dialog_label()
	reset_size()
	size = Vector2i(maxi(size.x, DEFAULT_MIN_SIZE.x), maxi(size.y, DEFAULT_MIN_SIZE.y))
	popup_centered()
	_focus_cancel_button()
	_focus_cancel_button.call_deferred()


## Closes the dialog if visible, clears pending callbacks, and optionally restores prior focus.
func close_active_dialog(restore_focus: bool = true) -> bool:
	if not visible:
		_clear_pending_state()
		return false

	_on_confirm = Callable()
	hide()
	if restore_focus:
		_restore_focus_after_cancel()
	else:
		_clear_pending_state()
	return true


## Hides the dialog and clears pending state without altering focus (used during menu teardown).
func reset_dialog() -> void:
	_clear_pending_state()
	if visible:
		hide()


## Configures the internal dialog label to wrap cleanly across EN, ES, and RU locales.
func _configure_dialog_label() -> void:
	var lbl: Label = get_label()
	if is_instance_valid(lbl):
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.custom_minimum_size = Vector2(DEFAULT_LABEL_MIN_WIDTH, 0.0)


## Moves focus to the Cancel button so accidental double-Accept cannot confirm destructive actions.
func _focus_cancel_button() -> void:
	if not visible:
		return
	var cancel_btn: Button = get_cancel_button()
	if is_instance_valid(cancel_btn) and cancel_btn.is_visible_in_tree():
		cancel_btn.grab_focus()
		return
	var ok_btn: Button = get_ok_button()
	if is_instance_valid(ok_btn) and ok_btn.is_visible_in_tree():
		ok_btn.grab_focus()


## Executes the pending callback after the player explicitly confirms the dialog.
func _on_confirmed() -> void:
	var callback: Callable = _on_confirm
	_clear_pending_state()
	if visible:
		hide()
	if callback.is_valid():
		callback.call()


## Dismisses the dialog and restores focus to the triggering control on Cancel.
func _on_canceled() -> void:
	_on_confirm = Callable()
	if visible:
		hide()
	_restore_focus_after_cancel()


## Treats window close button presses identically to Cancel.
func _on_close_requested() -> void:
	close_active_dialog(true)


## Handles Gamepad B presses when the dialog sub-window holds input focus.
func _on_window_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventJoypadButton:
		var joy_btn: InputEventJoypadButton = event as InputEventJoypadButton
		if joy_btn.is_pressed() and joy_btn.button_index == JOY_BUTTON_B:
			close_active_dialog(true)
			set_input_as_handled()


## Restores keyboard/gamepad focus to the triggering control via [UIFocusManager].
func _restore_focus_after_cancel() -> void:
	var target_ctrl: Control = _trigger_control
	var root_ctrl: Control = _fallback_root
	var pushed_ctrl: Control = _pushed_focus_control
	_trigger_control = null
	_fallback_root = null
	_pushed_focus_control = null

	if is_instance_valid(UIFocusManager):
		var restored: Control = UIFocusManager.restore_previous_focus(root_ctrl)
		if is_instance_valid(restored):
			return
		if pushed_ctrl != null:
			UIFocusManager.pop_focus_entry(pushed_ctrl)

	if (
		is_instance_valid(target_ctrl)
		and target_ctrl.is_inside_tree()
		and target_ctrl.is_visible_in_tree()
	):
		target_ctrl.grab_focus()


## Clears stored callback, focus references, and any unconsumed focus history entry.
func _clear_pending_state() -> void:
	_on_confirm = Callable()
	_trigger_control = null
	_fallback_root = null
	_pop_pushed_focus_entry()


## Discards the focus entry pushed by the active prompt without altering viewport focus.
func _pop_pushed_focus_entry() -> void:
	var pushed_ctrl: Control = _pushed_focus_control
	_pushed_focus_control = null
	if pushed_ctrl != null and is_instance_valid(UIFocusManager):
		UIFocusManager.pop_focus_entry(pushed_ctrl)
