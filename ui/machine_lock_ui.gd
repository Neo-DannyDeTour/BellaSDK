## UI overlay managing 3-wheel combination lock input and code submission.
class_name MachineLockUI
extends CanvasLayer

## Emitted when player submits the final code combination.
signal code_submitted(code: String)

## Emitted when player cancels or closes the combination lock UI.
signal aborted

## Digit and character labels displaying active wheel values.
@export var labels: Array[Label] = []

## Buttons rotating wheels upward/forward.
@export var up_buttons: Array[Button] = []

## Buttons rotating wheels downward/backward.
@export var down_buttons: Array[Button] = []

## Dedicated button submitting the current combination code.
@export var submit_button: Button = null

## Dedicated button cancelling and closing the combination lock UI.
@export var cancel_button: Button = null

## Label displaying wrong-code status feedback.
@export var status_label: Label = null

## Label displaying tutorial-gated keyboard and gamepad control hints.
@export var control_hint_label: Label = null

## Toggles between alphanumeric letter mode and numeric mode.
var use_letters: bool = false

## Current character index stored for each combination wheel.
var wheel_indices: Array[int] = [0, 0, 0]

## Index of the wheel currently receiving keyboard or gamepad input.
var active_wheel: int = 0

## Tracks whether focus is currently positioned on the dedicated submit button.
var _submit_focused: bool = false

## Tracks whether focus is currently positioned on the dedicated cancel button.
var _cancel_focused: bool = false

## One-shot child timer clearing wrong-code status feedback after [constant FEEDBACK_DURATION].
var _feedback_timer: Timer = null

## Tracks whether wrong-code status feedback is currently displayed.
var _showing_incorrect_feedback: bool = false

## Numerical character set used for digit lock mode.
const NUMBERS: String = "0123456789"

## Alphabetical character set used for letter lock mode.
const LETTERS: String = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"

## Highlight tint applied to the currently active wheel digit label.
const ACTIVE_WHEEL_COLOR: Color = Color(1.0, 0.9, 0.72, 1.0)

## Default tint applied to inactive wheel digit labels.
const INACTIVE_WHEEL_COLOR: Color = Color(0.82, 0.82, 0.85, 1.0)

## Font color override applied to [member status_label] on incorrect code submission.
const WRONG_CODE_COLOR: Color = Color.RED

## Duration in seconds that wrong-code feedback remains visible before clearing.
const FEEDBACK_DURATION: float = 1.5

## Translation key for wrong-code status feedback.
const INCORRECT_CODE_KEY: String = "Incorrect code"

## Translation key for control hints in numeric lock mode.
const HINT_DIGITS_KEY: String = "0-9: Type | Arrows: Adjust | Enter: Unlock | Esc: Cancel"

## Translation key for control hints in letter lock mode.
const HINT_LETTERS_KEY: String = "A-Z: Type | Arrows: Adjust | Enter: Unlock | Esc: Cancel"


## Connects up, down, and submit button press signals and establishes initial wheel focus.
func _ready() -> void:
	print("MachineLockUI: Initializing lock UI buttons.")
	for i: int in range(up_buttons.size()):
		if is_instance_valid(up_buttons[i]):
			up_buttons[i].pressed.connect(_on_button_pressed.bind(i, 1))
			up_buttons[i].focus_entered.connect(_on_wheel_focused.bind(i))
		if i < down_buttons.size() and is_instance_valid(down_buttons[i]):
			down_buttons[i].pressed.connect(_on_button_pressed.bind(i, -1))
			down_buttons[i].focus_entered.connect(_on_wheel_focused.bind(i))

	if is_instance_valid(submit_button):
		submit_button.pressed.connect(_submit_code)
		submit_button.focus_entered.connect(_on_submit_focused)

	if is_instance_valid(cancel_button):
		cancel_button.pressed.connect(_on_cancel_pressed)
		cancel_button.focus_entered.connect(_on_cancel_focused)

	_clear_feedback()
	_update_control_hint_text()

	if is_instance_valid(GlobalSettings):
		if not GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.connect(_on_setting_changed)
	if is_instance_valid(Events):
		if not Events.high_contrast_toggled.is_connected(_on_high_contrast_toggled):
			Events.high_contrast_toggled.connect(_on_high_contrast_toggled)

	_sync_control_hint_visibility()
	_focus_active_wheel()


## Cleans up feedback timer and global setting signal connections on tree exit.
func _exit_tree() -> void:
	if is_instance_valid(_feedback_timer):
		_feedback_timer.stop()
		if _feedback_timer.timeout.is_connected(_on_feedback_timer_timeout):
			_feedback_timer.timeout.disconnect(_on_feedback_timer_timeout)
	if is_instance_valid(GlobalSettings):
		if GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.disconnect(_on_setting_changed)
	if is_instance_valid(Events):
		if Events.high_contrast_toggled.is_connected(_on_high_contrast_toggled):
			Events.high_contrast_toggled.disconnect(_on_high_contrast_toggled)


## Refreshes localized dynamic text when the active translation locale changes.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		_update_control_hint_text()
		if _showing_incorrect_feedback and is_instance_valid(status_label):
			status_label.text = tr(INCORRECT_CODE_KEY)


## Configures lock mode, resets active wheel focus, and refreshes initial display labels.
func setup(is_letters_mode: bool) -> void:
	print("MachineLockUI: setup() called with letters mode: ", is_letters_mode)
	use_letters = is_letters_mode
	active_wheel = 0
	_submit_focused = false
	_cancel_focused = false
	_clear_feedback()
	_update_control_hint_text()
	_sync_control_hint_visibility()
	_update_all_labels()
	_focus_active_wheel()


## Displays localized wrong-code feedback without resetting entered wheel values.
func show_incorrect_feedback() -> void:
	_showing_incorrect_feedback = true
	if is_instance_valid(status_label):
		if is_instance_valid(HighContrastManager):
			HighContrastManager.apply_text_color_override(
				status_label, WRONG_CODE_COLOR, HighContrastManager.SemanticRole.ALERT
			)
		else:
			status_label.add_theme_color_override("font_color", WRONG_CODE_COLOR)
		status_label.text = tr(INCORRECT_CODE_KEY)
		status_label.visible = true

	if is_inside_tree() and not is_queued_for_deletion():
		var timer: Timer = _ensure_feedback_timer()
		timer.start(FEEDBACK_DURATION)


## Handles directional wheel navigation, dedicated submit, cancellation, and direct typing.
func _input(event: InputEvent) -> void:
	if (
		(event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"exit"))
		and not event.is_echo()
	):
		print("MachineLockUI: Player aborted lock interaction.")
		aborted.emit()
		get_viewport().set_input_as_handled()
		return

	if use_letters and event is InputEventKey and event.is_pressed() and not event.is_echo():
		var letter_ev: InputEventKey = event as InputEventKey
		var letter_str: String = _extract_key_string(letter_ev)
		if (
			letter_str.length() == 1
			and letter_str.unicode_at(0) >= 65
			and letter_str.unicode_at(0) <= 90
		):
			_type_character(letter_str)
			get_viewport().set_input_as_handled()
			return

	if event.is_action_pressed(&"interact") and not event.is_echo():
		print("MachineLockUI: Player aborted lock interaction.")
		aborted.emit()
		get_viewport().set_input_as_handled()
		return

	if _is_dedicated_submit_event(event):
		print("MachineLockUI: Player triggered dedicated submit input.")
		_submit_code()
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"ui_left") and not event.is_echo():
		_move_wheel_focus(-1)
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"ui_right") and not event.is_echo():
		_move_wheel_focus(1)
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"ui_up") and not event.is_echo():
		if _submit_focused or _cancel_focused:
			_submit_focused = false
			_cancel_focused = false
			_focus_active_wheel()
		else:
			_on_button_pressed(active_wheel, 1)
			_focus_active_wheel()
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"ui_down") and not event.is_echo():
		if _submit_focused or _cancel_focused:
			_submit_focused = false
			_cancel_focused = false
			_focus_active_wheel()
		else:
			_on_button_pressed(active_wheel, -1)
			_focus_active_wheel()
		get_viewport().set_input_as_handled()
		return

	if not use_letters and event is InputEventKey and event.is_pressed() and not event.is_echo():
		var key_event: InputEventKey = event as InputEventKey
		var key_str: String = _extract_key_string(key_event)
		if key_str.length() == 1 and key_str.is_valid_int():
			_type_character(key_str)
			get_viewport().set_input_as_handled()
		elif key_str.begins_with("KP "):
			var num_str: String = key_str.substr(3, 1)
			if num_str.is_valid_int():
				_type_character(num_str)
				get_viewport().set_input_as_handled()


## Extracts an uppercase key label string from physical_keycode or keycode fallback.
func _extract_key_string(key_event: InputEventKey) -> String:
	var key_str: String = OS.get_keycode_string(key_event.physical_keycode).to_upper()
	if key_str.is_empty():
		key_str = OS.get_keycode_string(key_event.keycode).to_upper()
	return key_str


## Returns true if [param event] is a dedicated submit shortcut (Enter or Gamepad Start).
func _is_dedicated_submit_event(event: InputEvent) -> bool:
	if event is InputEventKey:
		var key_ev: InputEventKey = event as InputEventKey
		if key_ev.pressed and not key_ev.echo:
			return key_ev.keycode == KEY_ENTER or key_ev.keycode == KEY_KP_ENTER
	if event is InputEventJoypadButton:
		var joy_ev: InputEventJoypadButton = event as InputEventJoypadButton
		return joy_ev.pressed and joy_ev.button_index == JOY_BUTTON_START
	return false


## Moves focus horizontally across wheels and optional submit and cancel buttons.
func _move_wheel_focus(delta: int) -> void:
	var wheel_count: int = maxi(up_buttons.size(), 1)
	var has_submit: bool = is_instance_valid(submit_button)
	var has_cancel: bool = is_instance_valid(cancel_button)
	var submit_stop: int = wheel_count if has_submit else -1
	var cancel_stop: int = (wheel_count + (1 if has_submit else 0)) if has_cancel else -1
	var total_stops: int = wheel_count + (1 if has_submit else 0) + (1 if has_cancel else 0)

	var current_stop: int = active_wheel
	if _submit_focused and has_submit:
		current_stop = submit_stop
	elif _cancel_focused and has_cancel:
		current_stop = cancel_stop

	var next_stop: int = (current_stop + delta + total_stops) % total_stops

	if has_submit and next_stop == submit_stop:
		_submit_focused = true
		_cancel_focused = false
		submit_button.grab_focus()
		_update_active_wheel_visuals()
	elif has_cancel and next_stop == cancel_stop:
		_submit_focused = false
		_cancel_focused = true
		cancel_button.grab_focus()
		_update_active_wheel_visuals()
	else:
		_submit_focused = false
		_cancel_focused = false
		active_wheel = clampi(next_stop, 0, wheel_count - 1)
		_focus_active_wheel()


## Focuses the primary control for the current active wheel.
func _focus_active_wheel() -> void:
	if up_buttons.is_empty():
		return
	active_wheel = clampi(active_wheel, 0, up_buttons.size() - 1)
	var target_btn: Button = up_buttons[active_wheel]
	if is_instance_valid(target_btn) and target_btn.is_inside_tree():
		target_btn.grab_focus()
	_update_active_wheel_visuals()


## Syncs active wheel index when a wheel button receives focus.
func _on_wheel_focused(wheel_index: int) -> void:
	_submit_focused = false
	_cancel_focused = false
	active_wheel = wheel_index
	_update_active_wheel_visuals()


## Syncs submit focus state when the dedicated submit button receives focus.
func _on_submit_focused() -> void:
	_submit_focused = true
	_cancel_focused = false
	_update_active_wheel_visuals()


## Syncs cancel focus state when the dedicated cancel button receives focus.
func _on_cancel_focused() -> void:
	_submit_focused = false
	_cancel_focused = true
	_update_active_wheel_visuals()


## Emits [signal aborted] when the dedicated cancel button is pressed.
func _on_cancel_pressed() -> void:
	print("MachineLockUI: Player pressed cancel button.")
	aborted.emit()


## Updates label tinting so the currently focused wheel is clearly highlighted.
func _update_active_wheel_visuals() -> void:
	var active_color: Color = (
		HighContrastManager.resolve_color(
			ACTIVE_WHEEL_COLOR, HighContrastManager.SemanticRole.ACCENT
		)
		if is_instance_valid(HighContrastManager)
		else ACTIVE_WHEEL_COLOR
	)
	var inactive_color: Color = (
		HighContrastManager.resolve_color(
			INACTIVE_WHEEL_COLOR, HighContrastManager.SemanticRole.TEXT
		)
		if is_instance_valid(HighContrastManager)
		else INACTIVE_WHEEL_COLOR
	)
	for i: int in range(labels.size()):
		if is_instance_valid(labels[i]):
			var is_active: bool = (
				(not _submit_focused) and (not _cancel_focused) and (i == active_wheel)
			)
			labels[i].modulate = active_color if is_active else inactive_color


## Writes typed character to active wheel and advances to next wheel.
func _type_character(char_str: String) -> void:
	print("MachineLockUI: Player typed character: ", char_str)
	var target_set: String = LETTERS if use_letters else NUMBERS
	var char_index: int = target_set.find(char_str)

	if char_index != -1:
		var wheel_count: int = maxi(wheel_indices.size(), 1)
		wheel_indices[active_wheel] = char_index
		active_wheel = (active_wheel + 1) % wheel_count
		_submit_focused = false
		_cancel_focused = false
		_clear_feedback()
		_update_all_labels()
		_focus_active_wheel()


## Rotates target wheel by step direction and refreshes display.
func _on_button_pressed(wheel_index: int, direction: int) -> void:
	print("MachineLockUI: Player rotated wheel ", wheel_index, " dir: ", direction)
	var set_length: int = LETTERS.length() if use_letters else NUMBERS.length()
	wheel_indices[wheel_index] = (wheel_indices[wheel_index] + direction + set_length) % set_length
	active_wheel = wheel_index
	_submit_focused = false
	_cancel_focused = false
	_clear_feedback()
	_update_all_labels()


## Lazily creates and attaches the one-shot child [Timer] used to clear wrong-code feedback.
func _ensure_feedback_timer() -> Timer:
	if not is_instance_valid(_feedback_timer):
		_feedback_timer = Timer.new()
		_feedback_timer.name = "FeedbackTimer"
		_feedback_timer.one_shot = true
		_feedback_timer.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(_feedback_timer)
		Utilities.safe_connect(_feedback_timer.timeout, _on_feedback_timer_timeout)
	return _feedback_timer


## Clears wrong-code feedback when [member _feedback_timer] expires while still in the scene tree.
func _on_feedback_timer_timeout() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	_clear_feedback()


## Clears any displayed wrong-code status feedback without altering wheel values.
func _clear_feedback() -> void:
	_showing_incorrect_feedback = false
	if is_instance_valid(_feedback_timer):
		_feedback_timer.stop()
	if is_instance_valid(status_label):
		status_label.text = ""
		status_label.visible = false
		if is_instance_valid(HighContrastManager):
			HighContrastManager.clear_or_preserve_text_color(status_label, &"font_color")
		else:
			status_label.remove_theme_color_override("font_color")


## Refreshes feedback and wheel colors immediately when high contrast mode toggles.
func _on_high_contrast_toggled(_toggled_on: bool) -> void:
	if is_instance_valid(status_label):
		if _showing_incorrect_feedback:
			if is_instance_valid(HighContrastManager):
				HighContrastManager.apply_text_color_override(
					status_label, WRONG_CODE_COLOR, HighContrastManager.SemanticRole.ALERT
				)
			else:
				status_label.add_theme_color_override("font_color", WRONG_CODE_COLOR)
		elif is_instance_valid(HighContrastManager):
			HighContrastManager.clear_or_preserve_text_color(status_label, &"font_color")
		else:
			status_label.remove_theme_color_override("font_color")
	_update_active_wheel_visuals()


## Returns whether onscreen tutorial hints are enabled in [GlobalSettings].
func _should_show_tutorials() -> bool:
	if is_instance_valid(GlobalSettings):
		return GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_GAMEPLAY,
			SettingsSchema.KEY_SHOW_TUTORIALS,
			SettingsSchema.DEFAULT_SHOW_TUTORIALS
		)
	return SettingsSchema.DEFAULT_SHOW_TUTORIALS


## Updates [member control_hint_label] text for numeric or letter lock mode.
func _update_control_hint_text() -> void:
	if is_instance_valid(control_hint_label):
		control_hint_label.text = tr(HINT_LETTERS_KEY if use_letters else HINT_DIGITS_KEY)


## Synchronizes [member control_hint_label] visibility with the Gameplay/show_tutorials setting.
func _sync_control_hint_visibility() -> void:
	if is_instance_valid(control_hint_label):
		control_hint_label.visible = _should_show_tutorials()


## Updates [member control_hint_label] visibility live when Gameplay/show_tutorials changes.
func _on_setting_changed(section: String, key: String, value: Variant) -> void:
	if (
		section == SettingsSchema.SECTION_GAMEPLAY
		and key == SettingsSchema.KEY_SHOW_TUTORIALS
		and value is bool
	):
		if is_instance_valid(control_hint_label):
			control_hint_label.visible = value as bool


## Updates visual text of all wheel labels to match stored indices.
func _update_all_labels() -> void:
	var target_set: String = LETTERS if use_letters else NUMBERS
	for i: int in range(labels.size()):
		var idx: int = wheel_indices[i]
		labels[i].text = target_set.substr(idx, 1)
	_update_active_wheel_visuals()


## Compiles wheel characters into string and emits [signal code_submitted].
func _submit_code() -> void:
	var target_set: String = LETTERS if use_letters else NUMBERS
	var final_code: String = ""

	for idx: int in wheel_indices:
		final_code += target_set.substr(idx, 1)

	print("MachineLockUI: Player submitted code: ", final_code)
	code_submitted.emit(final_code)
