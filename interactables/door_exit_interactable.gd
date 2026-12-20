## Interactive hinged factory exit door wrapping [door_exit.glb] with Tween swing and SFX.
class_name DoorExitInteractable
extends Node3D

## Emitted when the door leaf begins swinging to a new open or closed state.
signal state_changed(is_open: bool)

## Directional swing modes relative to the approaching player.
enum SwingMode {
	AWAY_FROM_PLAYER = 0,
	INWARD_ONLY = 1,
	OUTWARD_ONLY = 2,
}

## Yaw angle in radians when swinging toward -Z (90 deg around -0.5 X hinge).
const SWING_YAW_NEG_Z: float = 1.57079632679
## Yaw angle in radians when swinging toward +Z (-90 deg around -0.5 X hinge).
const SWING_YAW_POS_Z: float = -1.57079632679
## Duration in seconds for the door swing tween.
const SWING_DURATION: float = 0.55
## Group name used to look up the active player when no caller is passed.
const GROUP_PLAYER: StringName = &"player"

## Optional default door swing sound effect path resolved at runtime.
const DEFAULT_OPEN_SFX_PATH: String = "res://assets/sounds/7_Door.wav"

## Tracks whether the door is currently swung open.
@export var is_open: bool = false
## Controls whether the door swings away from the player or in a fixed direction.
@export var swing_mode: SwingMode = SwingMode.AWAY_FROM_PLAYER
## Sound effect played when the door swings open or closed.
@export var swing_sfx: AudioStream = null

## Active tween interpolating [member _door_leaf] rotation.
var _swing_tween: Tween = null

## Hinged [AnimatableBody3D] pivoted at the left jamb edge (-0.5, 0, 0).
@onready var _door_leaf: AnimatableBody3D = $DoorLeaf
## [InteractComponent] receiving crosshair hover and interact calls.
@onready var _interact_component: InteractComponent = $InteractComponent


## Validates hinged leaf and interact component, disabling unused per-frame ticks.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	assert(is_instance_valid(_door_leaf), "DoorExitInteractable requires DoorLeaf.")
	assert(
		is_instance_valid(_interact_component), "DoorExitInteractable requires InteractComponent."
	)
	if swing_sfx == null:
		swing_sfx = AssetResolver.get_audio(DEFAULT_OPEN_SFX_PATH, &"interactables_audio")
	if is_open:
		_door_leaf.rotation.y = _resolve_target_yaw(null)


## Kills active swing tween on tree exit.
func _exit_tree() -> void:
	Utilities.safe_kill_tween(_swing_tween)
	_swing_tween = null


## Toggles open/closed state and swings the hinged door leaf smoothly via [Tween].
func interact(caller: Node3D = null) -> void:
	if not is_instance_valid(_door_leaf) or not is_inside_tree():
		return
	is_open = not is_open
	var target_yaw: float = _resolve_target_yaw(caller) if is_open else 0.0

	_swing_tween = Utilities.reset_tween_ext(self, _swing_tween, Tween.TRANS_CUBIC, Tween.EASE_OUT)
	if is_instance_valid(_swing_tween):
		_swing_tween.tween_property(_door_leaf, "rotation:y", target_yaw, SWING_DURATION)
	else:
		_door_leaf.rotation.y = target_yaw

	if is_instance_valid(AudioPool) and swing_sfx != null:
		AudioPool.play_sfx_3d(swing_sfx, global_position)

	print("DoorExitInteractable: state_changed -> is_open=", is_open, " yaw=", target_yaw)
	state_changed.emit(is_open)


## Entry point invoked by [InteractComponent] when the player presses Interact.
func interact_with(player: Node3D) -> void:
	interact(player)


## Computes target yaw around the (-0.5, 0, 0) hinge according to [member swing_mode].
func _resolve_target_yaw(caller: Node3D) -> float:
	match swing_mode:
		SwingMode.INWARD_ONLY:
			return SWING_YAW_NEG_Z
		SwingMode.OUTWARD_ONLY:
			return SWING_YAW_POS_Z
		SwingMode.AWAY_FROM_PLAYER:
			var actor: Node3D = caller
			if not is_instance_valid(actor) and is_inside_tree():
				actor = get_tree().get_first_node_in_group(GROUP_PLAYER) as Node3D
			if is_instance_valid(actor):
				var local_pos: Vector3 = to_local(actor.global_position)
				return SWING_YAW_NEG_Z if local_pos.z >= 0.0 else SWING_YAW_POS_Z
			return SWING_YAW_NEG_Z
	return SWING_YAW_NEG_Z
