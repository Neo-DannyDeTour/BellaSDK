## Full-screen 2D magnifying glass overlay shader controller.
##
## Listens to [Events] to restrict activation exclusively to active note reading sessions.
class_name MagnifyingGlassUI
extends CanvasLayer

## Shader uniform key for normalized mouse UV coordinates.
const PARAM_MOUSE_UV: StringName = &"mouse_uv"
## Shader uniform key for viewport aspect ratio.
const PARAM_ASPECT_RATIO: StringName = &"aspect_ratio"
## Shader uniform key for zoom magnification factor.
const PARAM_ZOOM: StringName = &"zoom"
## Shader uniform key for glass radius in UV space.
const PARAM_GLASS_RADIUS_UV: StringName = &"glass_radius_uv"

@export_category("Zoom Settings")
## Minimum allowed zoom multiplier.
@export var min_zoom: float = 1.5
## Maximum allowed zoom multiplier.
@export var max_zoom: float = 5.0
## How much the zoom changes per mouse wheel scroll.
@export var zoom_step: float = 0.5

@export_category("Radius Settings")
## Minimum allowed radius for the glass on screen.
@export var min_radius: float = 0.1
## Maximum allowed radius for the glass on screen.
@export var max_radius: float = 0.4
## How much the radius changes per mouse wheel scroll.
@export var radius_step: float = 0.05

## Node reference to the full-screen ColorRect that holds the shader material.
@onready var glass_rect: ColorRect = $ColorRect

## Current active state of the magnifying glass overlay.
var _is_active: bool = false
## Tracks whether the player is currently reading an inspected item.
var _is_holding_item: bool = false
## Current zoom multiplier passed to the shader.
var _current_zoom: float = 2.0
## Current radius of the magnifying glass passed to the shader.
var _current_radius: float = 0.15


## Initializes UI visibility and binds signal listeners to [Events].
func _ready() -> void:
	set_process(false)
	if is_instance_valid(glass_rect):
		glass_rect.hide()

	if is_instance_valid(Events):
		if (
			Events.has_signal(&"note_opened")
			and not Events.note_opened.is_connected(_on_note_opened)
		):
			Events.note_opened.connect(_on_note_opened)
		if (
			Events.has_signal(&"note_closed")
			and not Events.note_closed.is_connected(_on_note_closed)
		):
			Events.note_closed.connect(_on_note_closed)

	print("MagnifyingGlassUI: Initialized and connected to Events bus.")


## Disconnects global [Events] signals when removed from the scene tree.
func _exit_tree() -> void:
	if not is_instance_valid(Events):
		return
	if Events.has_signal(&"note_opened") and Events.note_opened.is_connected(_on_note_opened):
		Events.note_opened.disconnect(_on_note_opened)
	if Events.has_signal(&"note_closed") and Events.note_closed.is_connected(_on_note_closed):
		Events.note_closed.disconnect(_on_note_closed)


## Listens for unhandled keyboard and mouse wheel inputs to control glass zoom.
## [param event] The unhandled [InputEvent] to process.
func _unhandled_input(event: InputEvent) -> void:
	if not _is_holding_item:
		return

	# Toggle on zoom action press only while an item is held
	if event.is_action_pressed(&"zoom") and not event.is_echo():
		_toggle_glass()
		get_viewport().set_input_as_handled()
		return

	if not _is_active:
		return

	var scale_dir: float = _get_non_mouse_zoom_direction(event)
	if not is_zero_approx(scale_dir):
		_adjust_glass(scale_dir)
		get_viewport().set_input_as_handled()
		return

	# Handle mouse wheel scaling
	if event is InputEventMouseButton:
		var mouse_event: InputEventMouseButton = event if event is InputEventMouseButton else null
		if mouse_event.pressed:
			if mouse_event.button_index == MOUSE_BUTTON_WHEEL_UP:
				_adjust_glass(1.0)
			elif mouse_event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_adjust_glass(-1.0)


## Updates mouse position and aspect ratio uniforms on the shader material each frame.
## [param _delta] Frame delta time in seconds.
func _process(_delta: float) -> void:
	if not _is_active or not is_instance_valid(glass_rect):
		return

	var shader_mat: ShaderMaterial = (
		glass_rect.material if glass_rect.material is ShaderMaterial else null
	)
	if shader_mat == null:
		return

	var screen_size: Vector2 = get_viewport().get_visible_rect().size
	var use_centered_lens: bool = (
		is_instance_valid(UIFocusManager) and UIFocusManager.is_using_keyboard_or_gamepad()
	)
	var mouse_uv: Vector2 = Vector2(0.5, 0.5)
	if not use_centered_lens and screen_size.x > 0.0 and screen_size.y > 0.0:
		var mouse_pos: Vector2 = get_viewport().get_mouse_position()
		mouse_uv = mouse_pos / screen_size
	var aspect: float = screen_size.x / screen_size.y if screen_size.y > 0.0 else 1.0

	shader_mat.set_shader_parameter(PARAM_MOUSE_UV, mouse_uv)
	shader_mat.set_shader_parameter(PARAM_ASPECT_RATIO, aspect)


## Callback triggered when a note or readable item is opened.
## [param _note_text] Text content sent by the opened note.
func _on_note_opened(_note_text: String) -> void:
	_is_holding_item = true
	print("MagnifyingGlassUI: Note opened. Magnifying glass interaction enabled.")


## Callback triggered when a note reading session is closed.
func _on_note_closed() -> void:
	_is_holding_item = false
	if _is_active:
		_toggle_glass()
	print("MagnifyingGlassUI: Note closed. Magnifying glass disabled.")


## Toggles visibility and active state of the 2D magnifying shader.
func _toggle_glass() -> void:
	_is_active = not _is_active
	set_process(_is_active)

	if _is_active:
		if is_instance_valid(glass_rect):
			glass_rect.show()
			_update_shader_params()
		print("MagnifyingGlassUI: Glass ACTIVATED.")
	else:
		if is_instance_valid(glass_rect):
			glass_rect.hide()
		print("MagnifyingGlassUI: Glass DEACTIVATED.")


## Increments or decrements zoom factor and radius limits.
## [param direction] Direction multiplier (positive for zoom in, negative for zoom out).
func _adjust_glass(direction: float) -> void:
	_current_zoom = clampf(_current_zoom + (zoom_step * direction), min_zoom, max_zoom)
	_current_radius = clampf(_current_radius + (radius_step * direction), min_radius, max_radius)

	_update_shader_params()
	print("MagnifyingGlassUI: Adjusted | Zoom: ", _current_zoom, " | Radius: ", _current_radius)


## Returns +1.0 / -1.0 for keyboard page or gamepad bumper zoom scaling, or 0.0.
func _get_non_mouse_zoom_direction(event: InputEvent) -> float:
	if event.is_action_pressed(&"ui_page_up"):
		return 1.0
	if event.is_action_pressed(&"ui_page_down"):
		return -1.0
	if event is InputEventJoypadButton:
		var joy_ev: InputEventJoypadButton = event as InputEventJoypadButton
		if joy_ev.pressed:
			if joy_ev.button_index == JOY_BUTTON_RIGHT_SHOULDER:
				return 1.0
			if joy_ev.button_index == JOY_BUTTON_LEFT_SHOULDER:
				return -1.0
	return 0.0


## Pushes current zoom and radius values to the shader material parameters.
func _update_shader_params() -> void:
	if not is_instance_valid(glass_rect):
		return

	var shader_mat: ShaderMaterial = (
		glass_rect.material if glass_rect.material is ShaderMaterial else null
	)
	if shader_mat != null:
		shader_mat.set_shader_parameter(PARAM_ZOOM, _current_zoom)
		shader_mat.set_shader_parameter(PARAM_GLASS_RADIUS_UV, _current_radius)
		if is_instance_valid(UIFocusManager) and UIFocusManager.is_using_keyboard_or_gamepad():
			shader_mat.set_shader_parameter(PARAM_MOUSE_UV, Vector2(0.5, 0.5))
		print("MagnifyingGlassUI: Shader parameters updated in UI.")
