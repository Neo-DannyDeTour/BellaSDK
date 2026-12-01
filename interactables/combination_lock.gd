## Interactive 3D padlock puzzle requiring a 3-character code to unlock.
class_name CombinationLock
extends Node3D

## Emitted when the player submits the matching [member secret_code].
signal unlocked

## Duration in seconds for camera focus and return tweens.
const CAMERA_TWEEN_DURATION: float = 0.4
## Vertical pop-up distance in meters for the shackle opening animation.
const SHACKLE_LIFT_M: float = 0.045
## Horizontal swing angle in degrees for the shackle opening animation.
const SHACKLE_SWING_DEG: float = 45.0
## Duration in seconds for the shackle vertical pop-up phase.
const SHACKLE_LIFT_DURATION: float = 0.18
## Duration in seconds for the shackle swing-open phase.
const SHACKLE_SWING_DURATION: float = 0.27

@export_category("Lock Settings")
## The 3-character string required to unlock this puzzle.
@export var secret_code: String = "123"
## If true, the dial uses letters A-Z instead of digits 0-9.
@export var use_letters: bool = false

@export_category("Visuals & Lighting")
## Target transform that the camera tweens toward on interaction.
@export var camera_view_point: Marker3D
## Packed scene for the UI overlay instantiated during interaction.
@export var lock_ui_scene: PackedScene
## Automatically turns on spotlight during interaction.
@export var enable_auto_light: bool = false

## Active instance of the spawned [MachineLockUI] overlay.
var active_ui: MachineLockUI = null
## Caches player character currently interacting with the lock.
var interacting_player: CharacterBody3D = null
## Stores initial camera global transform before focus tween starts.
var original_cam_transform: Transform3D = Transform3D.IDENTITY
## Tween animating camera and puzzle light transitions.
var camera_tween: Tween = null

## Tracks whether the lock has already been solved to prevent duplicate triggers.
var _is_solved: bool = false
## Cached player camera detached via top_level during focus to prevent parent roll tilt.
var _focused_camera: Camera3D = null
## Original local transform of [member _focused_camera] restored on release.
var _original_cam_local_transform: Transform3D = Transform3D.IDENTITY
## Active tween animating the padlock shackle opening sequence.
var _shackle_tween: Tween = null

## Component handling raycast detection and interaction prompts.
@onready
var interact_comp: InteractComponent = get_node_or_null("InteractComponent") as InteractComponent
## Optional spotlight illuminating the lock during interaction.
@onready var puzzle_light: SpotLight3D = get_node_or_null("SpotLight3D") as SpotLight3D
## Optional shackle mesh animated when the padlock unlocks.
@onready var _shackle_mesh: Node3D = get_node_or_null("Model/Shackle") as Node3D


## Clamps secret code, resets light energy, and connects interaction.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	secret_code = secret_code.left(3).to_upper()

	if is_instance_valid(puzzle_light):
		puzzle_light.light_energy = 0.0

	if is_instance_valid(interact_comp):
		Utilities.safe_connect(interact_comp.interacted, _on_interacted)


## Ensures detached camera and interaction signals are cleaned up on tree exit.
func _exit_tree() -> void:
	_restore_camera_parenting()
	if is_instance_valid(interact_comp):
		if interact_comp.interacted.is_connected(_on_interacted):
			interact_comp.interacted.disconnect(_on_interacted)


## Begins puzzle interaction sequence and locks player movement.
func _on_interacted(character: CharacterBody3D) -> void:
	print("CombinationLock: Player interacted with lock.")
	if _is_solved or interacting_player != null:
		return

	interacting_player = character
	var state_machine: PlayerStateMachine = (
		interacting_player.get_node_or_null("StateMachine") as PlayerStateMachine
	)

	if state_machine:
		state_machine.transition_to("MachineLock")
		_focus_camera_and_ui()


## Tweens camera to leveled view point via top_level slerp and spawns lock UI.
func _focus_camera_and_ui() -> void:
	print("CombinationLock: Focusing camera and displaying lock UI.")
	var camera: Camera3D = get_viewport().get_camera_3d()
	if is_instance_valid(camera) and is_instance_valid(camera_view_point):
		var start_global: Transform3D = camera.global_transform
		original_cam_transform = start_global
		_original_cam_local_transform = camera.transform
		_focused_camera = camera
		camera.top_level = true
		camera.global_transform = start_global

		var target_global: Transform3D = _compute_leveled_view_transform()
		camera_tween = Utilities.reset_tween_ext(
			self, camera_tween, Tween.TRANS_CUBIC, Tween.EASE_IN_OUT
		)
		if is_instance_valid(camera_tween):
			camera_tween.set_parallel(true)
			camera_tween.tween_method(
				_apply_camera_lerp.bind(camera, start_global, target_global),
				0.0,
				1.0,
				CAMERA_TWEEN_DURATION
			)
			if enable_auto_light and is_instance_valid(puzzle_light):
				camera_tween.tween_property(
					puzzle_light, "light_energy", 1.5, CAMERA_TWEEN_DURATION
				)

	if lock_ui_scene:
		var raw_ui: Node = lock_ui_scene.instantiate()
		if not (raw_ui is MachineLockUI):
			print("CombinationLock: UI is not MachineLockUI. Freeing.")
			raw_ui.queue_free()
			return

		active_ui = raw_ui as MachineLockUI
		get_tree().root.add_child(active_ui)

		active_ui.setup(use_letters)
		active_ui.code_submitted.connect(_on_code_submitted)
		active_ui.aborted.connect(_release_player)


## Validates submitted code, plays shackle open animation, emits [signal unlocked], and frees lock.
func _on_code_submitted(code: String) -> void:
	print("CombinationLock: Submitted code evaluated: ", code)
	if _is_solved:
		return
	if code == secret_code:
		print("CombinationLock: Lock Solved!")
		_is_solved = true

		if is_instance_valid(interact_comp):
			interact_comp.process_mode = Node.PROCESS_MODE_DISABLED

		_close_active_ui()
		unlocked.emit()

		if is_instance_valid(_shackle_mesh) and is_inside_tree():
			await _play_unlock_animation()

		_release_player()

		if is_instance_valid(camera_tween) and camera_tween.is_valid():
			await camera_tween.finished

		queue_free()
	else:
		print("CombinationLock: Incorrect Code.")


## Animates [member _shackle_mesh] popping upward and swinging open while camera is focused.
func _play_unlock_animation() -> void:
	_shackle_tween = Utilities.reset_tween(self, _shackle_tween)
	if not is_instance_valid(_shackle_tween) or not is_instance_valid(_shackle_mesh):
		return
	var target_y: float = _shackle_mesh.position.y + SHACKLE_LIFT_M
	var target_yaw: float = _shackle_mesh.rotation.y + deg_to_rad(SHACKLE_SWING_DEG)
	(
		_shackle_tween
		. tween_property(_shackle_mesh, "position:y", target_y, SHACKLE_LIFT_DURATION)
		. set_trans(Tween.TRANS_BACK)
		. set_ease(Tween.EASE_OUT)
	)
	(
		_shackle_tween
		. tween_property(_shackle_mesh, "rotation:y", target_yaw, SHACKLE_SWING_DURATION)
		. set_trans(Tween.TRANS_CUBIC)
		. set_ease(Tween.EASE_OUT)
	)
	await _shackle_tween.finished


## Restores camera transform, frees UI overlay, and releases player.
func _release_player() -> void:
	print("CombinationLock: Releasing player and resetting camera.")
	_close_active_ui()

	var camera: Camera3D = (
		_focused_camera if is_instance_valid(_focused_camera) else get_viewport().get_camera_3d()
	)
	if is_instance_valid(camera) and is_instance_valid(_focused_camera):
		var return_start: Transform3D = camera.global_transform
		var parent_node: Node3D = camera.get_parent() as Node3D
		var return_target: Transform3D = (
			parent_node.global_transform * _original_cam_local_transform
			if is_instance_valid(parent_node)
			else original_cam_transform
		)

		camera_tween = Utilities.reset_tween_ext(
			self, camera_tween, Tween.TRANS_CUBIC, Tween.EASE_IN_OUT
		)
		if is_instance_valid(camera_tween):
			camera_tween.set_parallel(true)
			camera_tween.tween_method(
				_apply_camera_lerp.bind(camera, return_start, return_target),
				0.0,
				1.0,
				CAMERA_TWEEN_DURATION
			)
			if is_instance_valid(puzzle_light):
				camera_tween.tween_property(
					puzzle_light, "light_energy", 0.0, CAMERA_TWEEN_DURATION
				)
			camera_tween.finished.connect(_restore_camera_parenting, Object.CONNECT_ONE_SHOT)
		else:
			_restore_camera_parenting()

	if is_instance_valid(interacting_player):
		var state_machine: PlayerStateMachine = (
			interacting_player.get_node_or_null("StateMachine") as PlayerStateMachine
		)
		if state_machine:
			state_machine.transition_to("Ground")
		interacting_player = null


## Computes a world-up leveled camera transform facing the lock from [member camera_view_point].
func _compute_leveled_view_transform() -> Transform3D:
	var target_pos: Vector3 = camera_view_point.global_position
	var look_dir: Vector3 = global_position - target_pos
	if look_dir.length_squared() > 0.0001:
		var up_ref: Vector3 = (
			Vector3.UP if absf(look_dir.normalized().dot(Vector3.UP)) < 0.98 else Vector3.FORWARD
		)
		return Transform3D(Basis.looking_at(look_dir, up_ref), target_pos)
	return camera_view_point.global_transform


## Applies quaternion-slerped transform interpolation to [param cam] at [param weight].
func _apply_camera_lerp(
	weight: float, cam: Camera3D, from_xform: Transform3D, to_xform: Transform3D
) -> void:
	if is_instance_valid(cam):
		cam.global_transform = from_xform.interpolate_with(to_xform, weight)


## Re-attaches [member _focused_camera] to its parent hierarchy with its saved local transform.
func _restore_camera_parenting() -> void:
	if is_instance_valid(_focused_camera):
		_focused_camera.top_level = false
		_focused_camera.transform = _original_cam_local_transform
		_focused_camera = null


## Frees the active [MachineLockUI] overlay if present.
func _close_active_ui() -> void:
	if is_instance_valid(active_ui):
		active_ui.queue_free()
		active_ui = null
