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

## Tracks whether the latest entry came from direct digit typing rather than focus navigation.
var _direct_typing_active: bool = false

## One-shot timer resetting display feedback and lockout after validation.
var _reset_timer: Timer = null

## Reference to the UI LineEdit for displaying the code.
@onready var line_edit: LineEdit = $VBoxContainer/LineEdit

## Reference to the GridContainer holding the keypad buttons.
@onready var grid_container: GridContainer = $VBoxContainer/GridContainer


## Initializes button signals, focus navigation neighbors, and display state.
func _ready() -> void:
	print("UIKeypad: Initialization started.")
	if is_instance_valid(line_edit):
		line_edit.focus_mode = Control.FOCUS_NONE
		line_edit.editable = false

	var buttons: Array[Button] = []
	if is_instance_valid(grid_container):
		for child: Node in grid_container.get_children():
			if child is Button:
				var btn: Button = child as Button
				btn.focus_mode = Control.FOCUS_ALL
				btn.pressed.connect(_on_button_pressed.bind(btn.name))
				btn.focus_entered.connect(_on_button_focus_changed)
				btn.focus_exited.connect(_on_button_focus_changed)
				buttons.append(btn)
		_wire_grid_focus_neighbors(buttons, maxi(grid_container.columns, 1))

	print("UIKeypad: Button signals connected successfully.")
	display_updated.emit()


## Stops pending reset timers and clears lockout state when leaving the scene tree.
func _exit_tree() -> void:
	if is_instance_valid(_reset_timer):
		_reset_timer.stop()
	is_locked_out = false


## Focuses the default primary button on the keypad grid and requests a redraw.
func focus_default_button() -> Button:
	_direct_typing_active = false
	if not is_instance_valid(grid_container):
		return null
	var preferred: Button = grid_container.get_node_or_null("1") as Button
	if is_instance_valid(preferred) and preferred.is_inside_tree():
		preferred.grab_focus()
		display_updated.emit()
		return preferred
	for child: Node in grid_container.get_children():
		if child is Button:
			var btn: Button = child as Button
			if btn.is_inside_tree():
				btn.grab_focus()
				display_updated.emit()
				return btn
	return null


## Handles direct keyboard digits, Backspace, Delete, and Enter submission inside the keypad.
func _input(event: InputEvent) -> void:
	if is_locked_out:
		return

	if (
		event.is_action_pressed(&"ui_up")
		or event.is_action_pressed(&"ui_down")
		or event.is_action_pressed(&"ui_left")
		or event.is_action_pressed(&"ui_right")
		or event.is_action_pressed(&"ui_focus_next")
		or event.is_action_pressed(&"ui_focus_prev")
	):
		_direct_typing_active = false
		return

	if event is InputEventKey and event.is_pressed() and not event.is_echo():
		var key_ev: InputEventKey = event as InputEventKey
		var digit_str: String = _extract_digit_string(key_ev)
		if not digit_str.is_empty():
			_direct_typing_active = true
			_on_button_pressed(digit_str)
			var vp: Viewport = get_viewport()
			if is_instance_valid(vp):
				vp.set_input_as_handled()
			return

		var code: Key = (
			key_ev.physical_keycode if key_ev.physical_keycode != KEY_NONE else key_ev.keycode
		)
		if code == KEY_BACKSPACE:
			_delete_last_digit()
			var vp: Viewport = get_viewport()
			if is_instance_valid(vp):
				vp.set_input_as_handled()
			return

		if code == KEY_DELETE:
			_on_button_pressed("Reset")
			var vp: Viewport = get_viewport()
			if is_instance_valid(vp):
				vp.set_input_as_handled()
			return

		if code == KEY_ENTER or code == KEY_KP_ENTER:
			if _direct_typing_active and entered_code.length() > 0:
				_direct_typing_active = false
				_on_button_pressed("Enter")
				var vp: Viewport = get_viewport()
				if is_instance_valid(vp):
					vp.set_input_as_handled()
				return


## Wires explicit 2D focus neighbors across [param buttons] using [param columns].
func _wire_grid_focus_neighbors(buttons: Array[Button], columns: int) -> void:
	var count: int = buttons.size()
	if count == 0:
		return
	var rows: int = int(ceil(float(count) / float(columns)))
	for idx: int in range(count):
		var btn: Button = buttons[idx]
		var row: int = floori(float(idx) / float(columns))
		var col: int = idx % columns

		var left_col: int = (col - 1 + columns) % columns
		var left_idx: int = mini(row * columns + left_col, count - 1)
		var right_col: int = (col + 1) % columns
		var right_idx: int = row * columns + right_col
		if right_idx >= count:
			right_idx = row * columns

		var up_row: int = (row - 1 + rows) % rows
		var up_idx: int = up_row * columns + col
		while up_idx >= count and up_row > 0:
			up_row -= 1
			up_idx = up_row * columns + col

		var down_row: int = (row + 1) % rows
		var down_idx: int = down_row * columns + col
		if down_idx >= count:
			down_idx = col

		btn.focus_neighbor_left = btn.get_path_to(buttons[left_idx])
		btn.focus_neighbor_right = btn.get_path_to(buttons[right_idx])
		btn.focus_neighbor_top = btn.get_path_to(buttons[up_idx])
		btn.focus_neighbor_bottom = btn.get_path_to(buttons[down_idx])


## Emits [signal display_updated] so the parent [SubViewport] redraws button focus highlights.
func _on_button_focus_changed() -> void:
	display_updated.emit()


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


## Removes the most recently entered digit from the keypad display.
func _delete_last_digit() -> void:
	if entered_code.is_empty():
		return
	entered_code = entered_code.left(entered_code.length() - 1)
	if is_instance_valid(line_edit):
		line_edit.text = entered_code
	button_clicked.emit("Backspace")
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
			if is_instance_valid(line_edit):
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

	if is_instance_valid(line_edit):
		if is_correct:
			line_edit.add_theme_color_override("font_color", Color.GREEN)
			line_edit.text = "CORRECT"
		else:
			line_edit.add_theme_color_override("font_color", Color.RED)
			line_edit.text = "INCORRECT"

	display_updated.emit()
	if is_inside_tree() and not is_queued_for_deletion():
		var timer: Timer = _ensure_reset_timer()
		timer.start(1.5)


## Lazily creates and attaches the one-shot child [Timer] used to reset validation display.
func _ensure_reset_timer() -> Timer:
	if not is_instance_valid(_reset_timer):
		_reset_timer = Timer.new()
		_reset_timer.name = "ResetTimer"
		_reset_timer.one_shot = true
		_reset_timer.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(_reset_timer)
		Utilities.safe_connect(_reset_timer.timeout, _on_reset_timer_timeout)
	return _reset_timer


## Resets the keypad display when [member _reset_timer] expires while still in the scene tree.
func _on_reset_timer_timeout() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	_reset_display()


## Clears active text and unlocks the keypad for subsequent entries.
func _reset_display() -> void:
	print("UIKeypad: Resetting display state.")
	if is_instance_valid(_reset_timer):
		_reset_timer.stop()
	entered_code = ""
	if is_instance_valid(line_edit):
		line_edit.text = ""
		line_edit.remove_theme_color_override("font_color")
	is_locked_out = false
	display_updated.emit()
