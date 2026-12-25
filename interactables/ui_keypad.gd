## Manages 2D numeric keypad UI input, display formatting, and submission signals.
class_name UIKeypad
extends Control

## Emitted when the player submits a non-empty numeric sequence.
## [param code] The submitted sequence string.
signal code_entered(code: String)

## Emitted whenever any keypad button is pressed.
## [param button_name] The identifier of the clicked button node.
signal button_clicked(button_name: String)

## Emitted when visual state changes, signaling the parent SubViewport to redraw.
signal display_updated

## The currently entered numeric code.
var entered_code: String = ""

## Indicates whether the keypad is locked temporarily after submission.
var is_locked_out: bool = false

## Reference to the UI LineEdit for displaying the code.
@onready var line_edit: LineEdit = $VBoxContainer/LineEdit

## Reference to the GridContainer holding the keypad buttons.
@onready var grid_container: GridContainer = $VBoxContainer/GridContainer


## Initializes button signals and configures keypad focus navigation.
func _ready() -> void:
	print("UIKeypad: Initialization started.")
	if is_instance_valid(line_edit):
		line_edit.focus_mode = Control.FOCUS_NONE
	for child: Node in grid_container.get_children():
		if child is Button:
			var btn: Button = child as Button
			btn.pressed.connect(_on_button_pressed.bind(btn.name))
			btn.focus_entered.connect(_on_button_focus_changed)
	print("UIKeypad: Button signals connected successfully.")
	display_updated.emit()


## Handles keyboard digits, Enter, Backspace, and Delete when forwarded to the keypad.
func _unhandled_input(event: InputEvent) -> void:
	if is_locked_out:
		return
	if event is InputEventKey and event.is_pressed() and not event.is_echo():
		if _handle_key_event(event as InputEventKey):
			get_viewport().set_input_as_handled()


## Focuses the first focusable keypad button in [member grid_container].
func focus_default_button() -> void:
	if not is_instance_valid(grid_container):
		return
	for child: Node in grid_container.get_children():
		if child is Button:
			var btn: Button = child as Button
			if btn.visible and not btn.disabled and btn.focus_mode != Control.FOCUS_NONE:
				btn.grab_focus()
				display_updated.emit()
				return


## Processes a pressed keyboard event for digits 0-9, Enter, Backspace, or Delete.
func _handle_key_event(key_event: InputEventKey) -> bool:
	var code: Key = (
		key_event.keycode if key_event.keycode != KEY_NONE else key_event.physical_keycode
	)
	if code == KEY_ENTER or code == KEY_KP_ENTER:
		_on_button_pressed("Enter")
		return true
	if code == KEY_BACKSPACE:
		_backspace_code()
		return true
	if code == KEY_DELETE:
		_on_button_pressed("Reset")
		return true

	var digit: String = _extract_digit_string(key_event)
	if not digit.is_empty():
		var vp: Viewport = get_viewport()
		if is_instance_valid(vp):
			var owner: Control = vp.gui_get_focus_owner()
			if is_instance_valid(owner):
				owner.release_focus()
		_on_button_pressed(digit)
		return true
	return false


## Extracts a single digit character ("0"-"9") from top-row or numpad key events.
func _extract_digit_string(key_event: InputEventKey) -> String:
	var key_str: String = OS.get_keycode_string(key_event.physical_keycode).to_upper()
	if key_str.is_empty():
		key_str = OS.get_keycode_string(key_event.keycode).to_upper()
	if key_str.length() == 1 and key_str.is_valid_int():
		return key_str
	if key_str.begins_with("KP "):
		var num_str: String = key_str.substr(3, 1)
		if num_str.is_valid_int():
			return num_str
	return ""


## Deletes the last entered digit from [member entered_code] and refreshes display.
func _backspace_code() -> void:
	if is_locked_out:
		return
	button_clicked.emit("Reset")
	if entered_code.length() > 0:
		entered_code = entered_code.left(entered_code.length() - 1)
		if is_instance_valid(line_edit):
			line_edit.text = entered_code
		display_updated.emit()


## Signals the parent SubViewport to redraw when button focus changes.
func _on_button_focus_changed() -> void:
	display_updated.emit()


## Routes button inputs to numeric concatenation, clearing, or code submission.
## [param button_name] The string name of the pressed button node.
func _on_button_pressed(button_name: String) -> void:
	if is_locked_out:
		return

	print("UIKeypad: Button pressed -> ", button_name)
	button_clicked.emit(button_name)

	if button_name.is_valid_int():
		if entered_code.length() < 4:
			entered_code += button_name
			line_edit.text = entered_code
			print("UIKeypad: Current code updated to -> ", entered_code)
			display_updated.emit()

	elif button_name == "Enter":
		print("UIKeypad: Enter button triggered.")
		_send_code()

	elif button_name == "Reset":
		_reset_display()
		print("UIKeypad: Code reset triggered.")


## Dispatches the completed code string if not empty.
func _send_code() -> void:
	print("UIKeypad: Attempting to send code -> ", entered_code)

	if entered_code.length() > 0:
		code_entered.emit(entered_code)
		print("UIKeypad: Success. Code emitted -> ", entered_code)
	else:
		print("UIKeypad: Failed. Code was empty.")


## Temporarily locks the keypad and shows visual validation status.
## [param is_correct] Whether the entered combination matched the valid code.
func display_result(is_correct: bool) -> void:
	print("UIKeypad: Displaying validation result -> ", is_correct)
	is_locked_out = true

	if is_correct:
		line_edit.add_theme_color_override("font_color", Color.GREEN)
		line_edit.text = "CORRECT"
	else:
		line_edit.add_theme_color_override("font_color", Color.RED)
		line_edit.text = "INCORRECT"

	display_updated.emit()
	get_tree().create_timer(1.5).timeout.connect(_reset_display)


## Clears active text and unlocks the keypad for subsequent entries.
func _reset_display() -> void:
	print("UIKeypad: Resetting display state.")
	entered_code = ""
	line_edit.text = ""
	line_edit.remove_theme_color_override("font_color")
	is_locked_out = false
	display_updated.emit()
