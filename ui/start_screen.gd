## Initial entry point screen unlocking audio context and pointer lock for web exports.
class_name StartScreen
extends Control

## Target scene path to load once the user initiates focus.
@export_file("*.tscn") var main_game_scene_path: String = "res://ui/main_menu.tscn"

## Single-fire guard preventing double activation between input and button press.
var _has_activated: bool = false

## Reference to the primary activation [Button] node.
@onready var start_button: Button = $CenterContainer/StartButton


## Initializes UI focus on the main action button with a visible cursor.
func _ready() -> void:
	print("StartScreen: _ready() called. Grabbing button focus.")
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	start_button.pressed.connect(_on_start_button_pressed)
	start_button.grab_focus()


## Listens for initial key presses or clicks to unlock session.
func _unhandled_input(event: InputEvent) -> void:
	if _has_activated:
		return
	if event is InputEventKey:
		var key_event: InputEventKey = event as InputEventKey
		if key_event.pressed and not key_event.echo:
			print("StartScreen: User interaction detected via key event.")
			get_viewport().set_input_as_handled()
			_activate_and_start()
	elif event is InputEventMouseButton:
		var mouse_event: InputEventMouseButton = event as InputEventMouseButton
		if mouse_event.pressed:
			print("StartScreen: User interaction detected via mouse event.")
			get_viewport().set_input_as_handled()
			_activate_and_start()
	elif event is InputEventJoypadButton:
		var joy_event: InputEventJoypadButton = event as InputEventJoypadButton
		if joy_event.pressed:
			print("StartScreen: User interaction detected via joypad button event.")
			get_viewport().set_input_as_handled()
			_activate_and_start()


## Handles the start button press event.
func _on_start_button_pressed() -> void:
	print("StartScreen: Start button pressed.")
	_activate_and_start()


## Keeps cursor visible for menu entry, triggers TTS greeting, and loads validated scene.
func _activate_and_start() -> void:
	if _has_activated:
		return
	_has_activated = true

	if is_instance_valid(start_button):
		start_button.disabled = true

	print("StartScreen: Keeping mouse visible and routing to game scene.")
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var tts: Node = SystemLocator.get_tts_manager()
	if is_instance_valid(tts) and tts.has_method("play_startup_message"):
		tts.call("play_startup_message")

	if main_game_scene_path.is_empty() or not ResourceLoader.exists(main_game_scene_path):
		push_error("StartScreen: Invalid or missing main_game_scene_path: " + main_game_scene_path)
		_has_activated = false
		if is_instance_valid(start_button):
			start_button.disabled = false
		return

	var err: Error = get_tree().change_scene_to_file(main_game_scene_path)
	if err != OK:
		push_error("StartScreen: Failed to load target scene: " + error_string(err))
		_has_activated = false
		if is_instance_valid(start_button):
			start_button.disabled = false
