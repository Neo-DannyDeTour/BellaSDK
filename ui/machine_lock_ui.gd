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

## Toggles between alphanumeric letter mode and numeric mode.
var use_letters: bool = false

## Current character index stored for each combination wheel.
var wheel_indices: Array[int] = [0, 0, 0]

## Index of the wheel currently receiving keyboard or gamepad input.
var active_wheel: int = 0

## Tracks whether focus is currently positioned on the dedicated submit button.
var _submit_focused: bool = false

## Numerical character set used for digit lock mode.
const NUMBERS: String = "0123456789"

## Alphabetical character set used for letter lock mode.
const LETTERS: String = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"

## Highlight tint applied to the currently active wheel digit label.
const ACTIVE_WHEEL_COLOR: Color = Color(1.0, 0.9, 0.72, 1.0)

## Default tint applied to inactive wheel digit labels.
const INACTIVE_WHEEL_COLOR: Color = Color(0.82, 0.82, 0.85, 1.0)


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

	_focus_active_wheel()


## Configures lock mode, resets active wheel focus, and refreshes initial display labels.
func setup(is_letters_mode: bool) -> void:
	print("MachineLockUI: setup() called with letters mode: ", is_letters_mode)
	use_letters = is_letters_mode
	active_wheel = 0
	_submit_focused = false
	_update_all_labels()
	_focus_active_wheel()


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
		if _submit_focused:
			_submit_focused = false
			_focus_active_wheel()
		else:
			_on_button_pressed(active_wheel, 1)
			_focus_active_wheel()
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"ui_down") and not event.is_echo():
		if _submit_focused:
			_submit_focused = false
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


## Moves focus horizontally across wheels and the optional dedicated submit button.
func _move_wheel_focus(delta: int) -> void:
	var wheel_count: int = maxi(up_buttons.size(), 1)
	var has_submit: bool = is_instance_valid(submit_button)
	var total_stops: int = wheel_count + (1 if has_submit else 0)
	var current_stop: int = wheel_count if (_submit_focused and has_submit) else active_wheel
	var next_stop: int = (current_stop + delta + total_stops) % total_stops

	if has_submit and next_stop == wheel_count:
		_submit_focused = true
		submit_button.grab_focus()
		_update_active_wheel_visuals()
	else:
		_submit_focused = false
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
	active_wheel = wheel_index
	_update_active_wheel_visuals()


## Syncs submit focus state when the dedicated submit button receives focus.
func _on_submit_focused() -> void:
	_submit_focused = true
	_update_active_wheel_visuals()


## Updates label tinting so the currently focused wheel is clearly highlighted.
func _update_active_wheel_visuals() -> void:
	for i: int in range(labels.size()):
		if is_instance_valid(labels[i]):
			var is_active: bool = (not _submit_focused) and (i == active_wheel)
			labels[i].modulate = ACTIVE_WHEEL_COLOR if is_active else INACTIVE_WHEEL_COLOR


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
		_update_all_labels()
		_focus_active_wheel()


## Rotates target wheel by step direction and refreshes display.
func _on_button_pressed(wheel_index: int, direction: int) -> void:
	print("MachineLockUI: Player rotated wheel ", wheel_index, " dir: ", direction)
	var set_length: int = LETTERS.length() if use_letters else NUMBERS.length()
	wheel_indices[wheel_index] = (wheel_indices[wheel_index] + direction + set_length) % set_length
	active_wheel = wheel_index
	_submit_focused = false
	_update_all_labels()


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
