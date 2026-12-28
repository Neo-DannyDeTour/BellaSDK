## Self-contained first-person character controller for fresh-clone fallback boot.
##
## Provides WASD movement, sprint, crouch, jump, and mouse look with zero external assets.
class_name FallbackPlayer
extends CharacterBody3D

## Base horizontal walking speed in meters per second.
@export var walk_speed: float = 6.0

## Horizontal sprinting speed in meters per second.
@export var sprint_speed: float = 9.5

## Horizontal crouching speed in meters per second.
@export var crouch_speed: float = 3.2

## Upward jump impulse velocity in meters per second.
@export var jump_velocity: float = 5.5

## Mouse look sensitivity in radians per pixel.
@export var mouse_sensitivity: float = 0.0025

## Gamepad right-stick look sensitivity in radians per second at full deflection.
@export var gamepad_look_sensitivity: float = 2.5

## Standing eye height offset for the head pivot in meters.
@export var standing_head_height: float = 1.6

## Crouching eye height offset for the head pivot in meters.
@export var crouching_head_height: float = 1.0

## Gravity acceleration in meters per second squared.
var _gravity: float = 9.8

## Current camera vertical pitch angle in radians.
var _pitch: float = 0.0

## Whether vertical camera look input is inverted.
var invert_y: bool = false

## Multiplier applied to [member gamepad_look_sensitivity] from [GlobalSettings].
var gamepad_sensitivity_multiplier: float = SettingsSchema.DEFAULT_GAMEPAD_SENSITIVITY

## Configured radial inner deadzone threshold applied to right-stick look axes.
var gamepad_deadzone: float = SettingsSchema.DEFAULT_GAMEPAD_DEADZONE

## Head pivot node controlling vertical camera pitch.
@onready var head: Node3D = get_node_or_null("Head") as Node3D

## First-person camera mounted under [member head].
@onready var camera: Camera3D = get_node_or_null("Head/Camera3D") as Camera3D


## Initializes gravity from project settings and captures the mouse on interactive runs.
func _ready() -> void:
	add_to_group(&"player")
	var raw_gravity: Variant = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)
	_gravity = float(raw_gravity) if (raw_gravity is float or raw_gravity is int) else 9.8
	if is_instance_valid(GlobalSettings):
		invert_y = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_CONTROLS,
			SettingsSchema.KEY_INVERT_Y,
			SettingsSchema.DEFAULT_INVERT_Y
		)
		set_gamepad_sensitivity(
			GlobalSettings.get_setting_float(
				SettingsSchema.SECTION_CONTROLS,
				SettingsSchema.KEY_GAMEPAD_SENSITIVITY,
				SettingsSchema.DEFAULT_GAMEPAD_SENSITIVITY
			)
		)
		set_gamepad_deadzone(
			GlobalSettings.get_setting_float(
				SettingsSchema.SECTION_CONTROLS,
				SettingsSchema.KEY_GAMEPAD_DEADZONE,
				SettingsSchema.DEFAULT_GAMEPAD_DEADZONE
			)
		)
		if not GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.connect(_on_setting_changed)
	if is_instance_valid(camera):
		camera.current = true
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Disconnects settings listener when removed from the scene tree.
func _exit_tree() -> void:
	if (
		is_instance_valid(GlobalSettings)
		and GlobalSettings.setting_changed.is_connected(_on_setting_changed)
	):
		GlobalSettings.setting_changed.disconnect(_on_setting_changed)


## Sets gamepad look sensitivity multiplier clamped to canonical schema bounds.
func set_gamepad_sensitivity(multiplier: float) -> void:
	gamepad_sensitivity_multiplier = clampf(
		multiplier, SettingsSchema.MIN_GAMEPAD_SENSITIVITY, SettingsSchema.MAX_GAMEPAD_SENSITIVITY
	)


## Sets gamepad right-stick radial deadzone clamped to canonical schema bounds.
func set_gamepad_deadzone(deadzone: float) -> void:
	gamepad_deadzone = clampf(
		deadzone, SettingsSchema.MIN_GAMEPAD_DEADZONE, SettingsSchema.MAX_GAMEPAD_DEADZONE
	)


## Syncs live vertical inversion and gamepad look preference changes from [GlobalSettings].
func _on_setting_changed(section: String, key: String, value: Variant) -> void:
	if section != SettingsSchema.SECTION_CONTROLS:
		return
	if key == SettingsSchema.KEY_INVERT_Y and value is bool:
		invert_y = value as bool
	elif key == SettingsSchema.KEY_GAMEPAD_SENSITIVITY and (value is float or value is int):
		set_gamepad_sensitivity(float(value))
	elif key == SettingsSchema.KEY_GAMEPAD_DEADZONE and (value is float or value is int):
		set_gamepad_deadzone(float(value))


## Polls right-stick look axes each frame for controller camera rotation.
func _process(delta: float) -> void:
	var joypad_id: int = 0
	var input_helper: Node = get_node_or_null("/root/InputHelper")
	if is_instance_valid(input_helper) and input_helper.has_method(&"get_active_joypad_id"):
		joypad_id = int(input_helper.call(&"get_active_joypad_id"))
	apply_stick_look(CameraController.poll_right_stick(joypad_id), delta)


## Applies right-stick look rotation using radial deadzone and nonlinear response curve.
func apply_stick_look(raw_stick: Vector2, delta: float) -> void:
	if delta <= 0.0:
		return
	var curved: Vector2 = CameraController.evaluate_stick_vector(raw_stick, gamepad_deadzone)
	if curved.is_zero_approx():
		return
	var step_rad: float = gamepad_look_sensitivity * gamepad_sensitivity_multiplier * delta
	_apply_look_radians(curved.x * step_rad, curved.y * step_rad)


## Applies yaw and clamped pitch deltas in radians honoring [member invert_y].
func _apply_look_radians(yaw_rad: float, pitch_rad: float) -> void:
	var y_multiplier: float = -1.0 if invert_y else 1.0
	rotate_y(-yaw_rad)
	_pitch = clampf(_pitch - (pitch_rad * y_multiplier), -1.45, 1.45)
	if is_instance_valid(head):
		head.rotation.x = _pitch


## Handles mouse look rotation and cursor capture toggling.
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion: InputEventMouseMotion = event as InputEventMouseMotion
		_apply_look_radians(
			motion.relative.x * mouse_sensitivity, motion.relative.y * mouse_sensitivity
		)
	elif event is InputEventMouseButton:
		var button: InputEventMouseButton = event as InputEventMouseButton
		if (
			button.pressed
			and button.button_index == MOUSE_BUTTON_LEFT
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED
			and DisplayServer.get_name() != "headless"
		):
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event.is_action_pressed(&"ui_cancel") or _is_action_just_pressed(&"exit"):
		if _get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
			_set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
			var viewport: Viewport = get_viewport()
			if is_instance_valid(viewport):
				viewport.set_input_as_handled()


## Applies gravity, jumping, crouching, and horizontal locomotion each physics tick.
func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= _gravity * delta
	elif _is_action_just_pressed(&"jump"):
		velocity.y = jump_velocity

	var is_crouching: bool = _is_action_pressed(&"crouch")
	var is_sprinting: bool = _is_action_pressed(&"sprint") and not is_crouching
	if is_instance_valid(head):
		var target_y: float = crouching_head_height if is_crouching else standing_head_height
		head.position.y = lerpf(head.position.y, target_y, clampf(delta * 12.0, 0.0, 1.0))

	var move_input: Vector2 = _get_movement_vector()
	var direction: Vector3 = (
		(transform.basis * Vector3(move_input.x, 0.0, move_input.y)).normalized()
	)
	var target_speed: float = walk_speed
	if is_crouching:
		target_speed = crouch_speed
	elif is_sprinting:
		target_speed = sprint_speed

	if direction.length_squared() > 0.0:
		velocity.x = direction.x * target_speed
		velocity.z = direction.z * target_speed
	else:
		velocity.x = move_toward(velocity.x, 0.0, target_speed)
		velocity.z = move_toward(velocity.z, 0.0, target_speed)

	move_and_slide()


## Returns the current mouse mode (overridable in headless unit tests).
func _get_mouse_mode() -> Input.MouseMode:
	return Input.mouse_mode


## Updates the active mouse mode (overridable in headless unit tests).
func _set_mouse_mode(mode: Input.MouseMode) -> void:
	Input.mouse_mode = mode


## Reads horizontal movement input using project actions with safe guards.
static func _get_movement_vector() -> Vector2:
	var x_axis: float = 0.0
	var z_axis: float = 0.0
	if _is_action_pressed(&"right"):
		x_axis += 1.0
	if _is_action_pressed(&"left"):
		x_axis -= 1.0
	if _is_action_pressed(&"backward"):
		z_axis += 1.0
	if _is_action_pressed(&"forward"):
		z_axis -= 1.0
	return Vector2(x_axis, z_axis)


## Returns true if [param action] exists in [InputMap] and is currently held.
static func _is_action_pressed(action: StringName) -> bool:
	return InputMap.has_action(action) and Input.is_action_pressed(action)


## Returns true if [param action] exists in [InputMap] and was just pressed.
static func _is_action_just_pressed(action: StringName) -> bool:
	return InputMap.has_action(action) and Input.is_action_just_pressed(action)
