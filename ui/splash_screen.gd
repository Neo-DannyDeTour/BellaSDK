## A simple UI node that displays splash screens randomly.
##
## This script picks a random [Texture2D] from the assigned array and shows it,
## waiting a set amount of time before transitioning to the main menu.
class_name SplashScreen
extends Control

## Drag and drop your images into this array in the inspector.
@export var splash_images: Array[Texture2D] = []

## Target scene path loaded after the splash screen completes or is skipped.
@export_file("*.tscn") var next_scene_path: String = "res://ui/main_menu.tscn"

## Seconds to display the splash screen before transitioning automatically.
@export var display_duration: float = 3.0

## Single-fire guard preventing duplicate transitions from timer and input skip.
var _has_transitioned: bool = false

## The node used to display the selected texture.
@onready var texture_rect: TextureRect = $TextureRect


## Called when the node enters the scene tree for the first time.
## Randomizes the random number generator, selects a splash image,
## and starts a delay timer before loading the next scene.
func _ready() -> void:
	randomize()

	if splash_images.size() > 0 and is_instance_valid(texture_rect):
		var random_index: int = randi() % splash_images.size()
		texture_rect.texture = splash_images[random_index]

	var timer: SceneTreeTimer = get_tree().create_timer(maxf(display_duration, 0.0))
	timer.timeout.connect(_on_splash_timeout, Object.CONNECT_ONE_SHOT)


## Skips the splash screen immediately when the player presses a key, mouse, or joypad button.
func _unhandled_input(event: InputEvent) -> void:
	if _has_transitioned:
		return
	if event is InputEventKey:
		var key_event: InputEventKey = event as InputEventKey
		if key_event.pressed and not key_event.echo:
			get_viewport().set_input_as_handled()
			_transition_to_next_scene()
	elif event is InputEventMouseButton:
		var mouse_event: InputEventMouseButton = event as InputEventMouseButton
		if mouse_event.pressed:
			get_viewport().set_input_as_handled()
			_transition_to_next_scene()
	elif event is InputEventJoypadButton:
		var joy_event: InputEventJoypadButton = event as InputEventJoypadButton
		if joy_event.pressed:
			get_viewport().set_input_as_handled()
			_transition_to_next_scene()


## Handles automatic transition once the splash display timer expires.
func _on_splash_timeout() -> void:
	if not is_inside_tree() or _has_transitioned:
		return
	_transition_to_next_scene()


## Transitions cleanly to [member next_scene_path] via [SceneTransition] with a single-fire guard.
func _transition_to_next_scene() -> void:
	if _has_transitioned:
		return
	_has_transitioned = true

	var target_path: String = next_scene_path
	if target_path.is_empty():
		target_path = "res://ui/main_menu.tscn"

	if is_instance_valid(SceneTransition):
		SceneTransition.change_scene_to_file(target_path)
		return

	if not ResourceLoader.exists(target_path):
		push_error("SplashScreen: Target scene path does not exist: " + target_path)
		_has_transitioned = false
		return

	var err: Error = get_tree().change_scene_to_file(target_path)
	if err != OK:
		push_error("SplashScreen: Failed to load next scene with error: " + error_string(err))
		_has_transitioned = false
