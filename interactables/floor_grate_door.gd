## Articulated 1.5m x 1.5m hinged floor grate door with lift-then-swing tweening.
class_name FloorGrateDoor
extends Node3D

## Emitted when the grate door finishes opening or closing.
signal state_changed(open_state: bool)

## Emitted when the grate door finishes opening.
signal opened

## Emitted when the grate door finishes closing.
signal closed

## Node name for the static outer frame mesh inside [code]floor_grate_door.glb[/code].
const NODE_GLB_FRAME: String = "DoorFrame"

## Node name for the hinged grate leaf mesh inside [code]floor_grate_door.glb[/code].
const NODE_GLB_LEAF: String = "DoorLeaf"

## Vertical lift height in meters before the grate leaf swings open.
const LIFT_HEIGHT_M: float = 0.15

## Duration in seconds of the vertical lift phase.
const LIFT_DURATION_SEC: float = 0.35

## Duration in seconds of the hinged swing phase.
const SWING_DURATION_SEC: float = 0.65

## Target rotation angle around X in degrees when fully open.
const OPEN_ANGLE_DEG: float = 90.0

## Preloaded ORM material for the static frame and hinge straps.
const MAT_FRAME: Material = preload(
	"res://assets/models/floor_grate_door/mat_floor_grate_frame.tres"
)

## Preloaded ORM material for the yellow-painted steel leaf border.
const MAT_YELLOW: Material = preload(
	"res://assets/models/floor_grate_door/mat_floor_grate_yellow.tres"
)

## Preloaded ORM material for the steel grate bars and welded grab handles.
const MAT_BARS: Material = preload("res://assets/models/floor_grate_door/mat_floor_grate_bars.tres")

## Enables or disables direct player interaction toggling.
@export var allow_player_interact: bool = true

## Current commanded open state of the floor grate door.
var is_open: bool = false

## Initial closed local Y position of the hinged leaf body.
var _closed_y: float = 0.055

## Active sequential tween driving lift and swing animations.
var _door_tween: Tween = null

## Cached reference to the imported GLB root node.
@onready var _model_root: Node3D = get_node_or_null(^"FloorGrateDoorModel") as Node3D

## Cached reference to the kinematic [AnimatableBody3D] driving the leaf collider and mesh.
@onready
var _door_leaf_body: AnimatableBody3D = get_node_or_null(^"DoorLeafBody") as AnimatableBody3D


## Validates required nodes, applies ORM materials, and reparents leaf mesh to its body.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)

	assert(_model_root != null, "FloorGrateDoor: Missing FloorGrateDoorModel node.")
	assert(_door_leaf_body != null, "FloorGrateDoor: Missing DoorLeafBody AnimatableBody3D.")

	_door_leaf_body.collision_layer = CollisionLayers.MASK_INTERACTIVE
	_closed_y = _door_leaf_body.position.y

	var frame_mesh: MeshInstance3D = (
		_model_root.find_child(NODE_GLB_FRAME, true, false) as MeshInstance3D
	)
	var leaf_mesh: MeshInstance3D = (
		_model_root.find_child(NODE_GLB_LEAF, true, false) as MeshInstance3D
	)
	assert(frame_mesh != null, "FloorGrateDoor: Missing DoorFrame mesh in GLB.")
	assert(leaf_mesh != null, "FloorGrateDoor: Missing DoorLeaf mesh in GLB.")

	frame_mesh.set_surface_override_material(0, MAT_FRAME)
	leaf_mesh.set_surface_override_material(0, MAT_YELLOW)
	leaf_mesh.set_surface_override_material(1, MAT_BARS)
	leaf_mesh.set_surface_override_material(2, MAT_FRAME)

	leaf_mesh.reparent(_door_leaf_body, false)
	leaf_mesh.transform = Transform3D.IDENTITY


## Receives direct player interaction dispatched from [InteractComponent].
func interact_with(character: CharacterBody3D) -> void:
	if not allow_player_interact:
		return
	print("FloorGrateDoor: Interacted with by ", character.name)
	toggle_open()


## Opens the floor grate door.
func open() -> void:
	set_open(true)


## Closes the floor grate door.
func close() -> void:
	set_open(false)


## Toggles between open and closed states.
func toggle_open() -> void:
	set_open(not is_open)


## Animates the floor grate door sequentially between closed and open states.
func set_open(open_state: bool) -> void:
	if is_open == open_state:
		return
	is_open = open_state
	print("FloorGrateDoor: state changed -> is_open=", is_open)

	if not is_instance_valid(_door_leaf_body):
		_emit_completion_signals()
		return

	_door_tween = Utilities.reset_tween(self, _door_tween)
	if _door_tween == null:
		_emit_completion_signals()
		return

	if is_open:
		var lift_y: float = _closed_y + LIFT_HEIGHT_M
		var open_rad: float = deg_to_rad(OPEN_ANGLE_DEG)
		(
			_door_tween
			. tween_property(_door_leaf_body, ^"position:y", lift_y, LIFT_DURATION_SEC)
			. set_trans(Tween.TRANS_QUAD)
			. set_ease(Tween.EASE_OUT)
		)
		(
			_door_tween
			. tween_property(_door_leaf_body, ^"rotation:x", open_rad, SWING_DURATION_SEC)
			. set_trans(Tween.TRANS_CUBIC)
			. set_ease(Tween.EASE_OUT)
		)
	else:
		(
			_door_tween
			. tween_property(_door_leaf_body, ^"rotation:x", 0.0, SWING_DURATION_SEC)
			. set_trans(Tween.TRANS_CUBIC)
			. set_ease(Tween.EASE_IN_OUT)
		)
		(
			_door_tween
			. tween_property(_door_leaf_body, ^"position:y", _closed_y, LIFT_DURATION_SEC)
			. set_trans(Tween.TRANS_QUAD)
			. set_ease(Tween.EASE_IN)
		)

	_door_tween.tween_callback(_emit_completion_signals)


## Emits completion signals after the sequential lift/swing tween finishes.
func _emit_completion_signals() -> void:
	print("FloorGrateDoor: animation completed -> is_open=", is_open)
	state_changed.emit(is_open)
	if is_open:
		opened.emit()
	else:
		closed.emit()
