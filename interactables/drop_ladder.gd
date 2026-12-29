@tool
## Animated 2-piece sliding metal ladder wired for [EventSequenceTrigger] control.
class_name DropLadder
extends Node3D

## Emitted when the sliding lower section finishes extending downward.
signal extended

## Emitted when the sliding lower section finishes retracting upward.
signal retracted

## Fixed height of the upper ladder section in meters.
const RETRACTED_HEIGHT: float = 2.5

## Width of the climbable [Ladder] trigger volume in meters.
const TRIGGER_WIDTH: float = 0.65

## Depth of the climbable [Ladder] trigger volume in meters.
const TRIGGER_DEPTH: float = 0.12

## Forward local Z offset positioning [Ladder] trigger clear of solid rails.
const TRIGGER_Z_OFFSET: float = 0.25

## Small upward rebound distance in meters when the lower section hits its stop.
const BOUNCE_OFFSET_M: float = 0.04

## Duration in seconds for the rebound rise phase after impact.
const BOUNCE_UP_TIME: float = 0.06

## Duration in seconds for the rebound settle phase after impact.
const BOUNCE_DOWN_TIME: float = 0.08

## Optional metal scrape SFX path played when sliding starts.
const SFX_SLIDE_PATH: String = "res://assets/sounds/10_LadderMetal1.wav"

## Optional heavy metal clank SFX path played when the ladder hits its bottom stop.
const SFX_CLANK_PATH: String = "res://assets/sounds/10_LadderMetal4.wav"

## Optional weathered galvanized steel [ORMMaterial3D] path applied to ladder meshes.
const LADDER_MATERIAL_PATH: String = (
	"res://assets/materials/weathered_galvanized_steel/" + "weathered_galvanized_steel.tres"
)

## Whether the ladder starts already extended and climbable at scene load.
@export var start_extended: bool = false:
	set(value):
		start_extended = value
		if is_inside_tree() and Engine.is_editor_hint():
			set_extended_immediate(start_extended)

## Downward vertical travel distance of the lower ladder section in meters.
@export_range(0.5, 4.0, 0.05) var slide_distance: float = 2.0:
	set(value):
		slide_distance = value
		if is_inside_tree() and Engine.is_editor_hint():
			set_extended_immediate(_is_extended)

## Duration in seconds for the gravity-accelerated drop animation.
@export_range(0.1, 3.0, 0.05) var drop_duration: float = 0.65

## Duration in seconds for the smooth upward retraction animation.
@export_range(0.1, 3.0, 0.05) var retract_duration: float = 0.85

## Enables climbing trigger automatically once the ladder is fully extended.
@export var climbable_when_extended: bool = true

## Current logical extension state of the ladder.
var _is_extended: bool = false

## True while a drop or retract [Tween] is actively running.
var _is_animating: bool = false

## Active [Tween] driving [member _lower_section] and [member _lower_body].
var _slide_tween: Tween = null

## Fixed upper ladder mesh child resolved from imported GLB.
var _upper_section: Node3D = null

## Sliding lower ladder mesh child resolved from imported GLB.
var _lower_section: Node3D = null

## Local resting Y position of [member _lower_section] when retracted.
var _lower_rest_y: float = 0.0

## Local resting Y position of [member _lower_body] when retracted.
var _lower_body_rest_y: float = -1.25

## Imported 2-piece ladder GLB root [Node3D].
@onready var _mesh_root: Node3D = get_node_or_null("LadderMesh") as Node3D

## Static physics collider moving with [member _lower_section].
@onready var _lower_body: StaticBody3D = get_node_or_null("LowerBody") as StaticBody3D

## Child [Ladder] trigger volume enabled only when extended.
@onready var _ladder_trigger: Ladder = get_node_or_null("LadderTrigger") as Ladder


## Disables per-frame processing, binds sub-meshes/materials, and sets initial pose.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	assert(is_instance_valid(_mesh_root), "DropLadder: Missing LadderMesh child.")
	assert(is_instance_valid(_lower_body), "DropLadder: Missing LowerBody child.")
	assert(is_instance_valid(_ladder_trigger), "DropLadder: Missing LadderTrigger child.")

	_resolve_submeshes()
	_apply_visual_setup()
	if is_instance_valid(_lower_body):
		_lower_body_rest_y = _lower_body.position.y
	set_extended_immediate(start_extended)


## Kills any active [Tween] safely before leaving the scene tree.
func _exit_tree() -> void:
	if is_instance_valid(_slide_tween) and _slide_tween.is_valid():
		_slide_tween.kill()
	_slide_tween = null


## Extends the lower ladder section downward with a gravity drop and stop clank.
func extend() -> void:
	if _is_extended and not _is_animating:
		return
	if not is_inside_tree():
		return

	print("DropLadder: Extending ", name, " by ", slide_distance, "m")
	_is_animating = true
	_is_extended = true
	_set_trigger_enabled(false)
	_play_3d_sfx(AssetResolver.get_audio(SFX_SLIDE_PATH, &"interactables_audio"))

	var target_mesh_y: float = _lower_rest_y - slide_distance
	var target_body_y: float = _lower_body_rest_y - slide_distance
	var bounce_mesh_y: float = target_mesh_y + BOUNCE_OFFSET_M
	var bounce_body_y: float = target_body_y + BOUNCE_OFFSET_M

	_slide_tween = Utilities.reset_tween(self, _slide_tween)
	if not is_instance_valid(_slide_tween):
		set_extended_immediate(true)
		extended.emit()
		return

	_slide_tween.set_parallel(true)
	if is_instance_valid(_lower_section):
		(
			_slide_tween
			. tween_property(_lower_section, "position:y", target_mesh_y, drop_duration)
			. set_trans(Tween.TRANS_QUAD)
			. set_ease(Tween.EASE_IN)
		)
	if is_instance_valid(_lower_body):
		(
			_slide_tween
			. tween_property(_lower_body, "position:y", target_body_y, drop_duration)
			. set_trans(Tween.TRANS_QUAD)
			. set_ease(Tween.EASE_IN)
		)

	_slide_tween.chain().tween_callback(
		_play_3d_sfx.bind(AssetResolver.get_audio(SFX_CLANK_PATH, &"interactables_audio"))
	)

	_slide_tween.chain().set_parallel(true)
	if is_instance_valid(_lower_section):
		(
			_slide_tween
			. tween_property(_lower_section, "position:y", bounce_mesh_y, BOUNCE_UP_TIME)
			. set_trans(Tween.TRANS_QUAD)
			. set_ease(Tween.EASE_OUT)
		)
	if is_instance_valid(_lower_body):
		(
			_slide_tween
			. tween_property(_lower_body, "position:y", bounce_body_y, BOUNCE_UP_TIME)
			. set_trans(Tween.TRANS_QUAD)
			. set_ease(Tween.EASE_OUT)
		)

	_slide_tween.chain().set_parallel(true)
	if is_instance_valid(_lower_section):
		(
			_slide_tween
			. tween_property(_lower_section, "position:y", target_mesh_y, BOUNCE_DOWN_TIME)
			. set_trans(Tween.TRANS_QUAD)
			. set_ease(Tween.EASE_IN)
		)
	if is_instance_valid(_lower_body):
		(
			_slide_tween
			. tween_property(_lower_body, "position:y", target_body_y, BOUNCE_DOWN_TIME)
			. set_trans(Tween.TRANS_QUAD)
			. set_ease(Tween.EASE_IN)
		)

	_slide_tween.chain().tween_callback(_on_extend_finished)


## Retracts the lower ladder section smoothly back into the upper rail frame.
func retract() -> void:
	if not _is_extended and not _is_animating:
		return
	if not is_inside_tree():
		return

	print("DropLadder: Retracting ", name)
	_is_animating = true
	_is_extended = false
	_set_trigger_enabled(false)
	_play_3d_sfx(AssetResolver.get_audio(SFX_SLIDE_PATH, &"interactables_audio"))

	_slide_tween = Utilities.reset_tween(self, _slide_tween)
	if not is_instance_valid(_slide_tween):
		set_extended_immediate(false)
		retracted.emit()
		return

	_slide_tween.set_parallel(true)
	if is_instance_valid(_lower_section):
		(
			_slide_tween
			. tween_property(_lower_section, "position:y", _lower_rest_y, retract_duration)
			. set_trans(Tween.TRANS_SINE)
			. set_ease(Tween.EASE_IN_OUT)
		)
	if is_instance_valid(_lower_body):
		(
			_slide_tween
			. tween_property(_lower_body, "position:y", _lower_body_rest_y, retract_duration)
			. set_trans(Tween.TRANS_SINE)
			. set_ease(Tween.EASE_IN_OUT)
		)

	_slide_tween.chain().tween_callback(_on_retract_finished)


## Toggles between extended and retracted ladder states.
func toggle() -> void:
	if _is_extended:
		retract()
	else:
		extend()


## Returns true when the ladder is extended or currently extending.
func is_extended() -> bool:
	return _is_extended


## Returns true while a slide animation [Tween] is active.
func is_animating() -> bool:
	return _is_animating


## Snaps pose, lower collision body, and [Ladder] trigger without animation or SFX.
## [param target_extended] True for extended pose, false for retracted pose.
func set_extended_immediate(target_extended: bool) -> void:
	if is_instance_valid(_slide_tween) and _slide_tween.is_valid():
		_slide_tween.kill()
	_slide_tween = null
	_is_animating = false
	_is_extended = target_extended

	var drop_offset: float = -slide_distance if target_extended else 0.0
	if is_instance_valid(_lower_section):
		_lower_section.position.y = _lower_rest_y + drop_offset
	if is_instance_valid(_lower_body):
		_lower_body.position.y = _lower_body_rest_y + drop_offset

	_sync_trigger_geometry()
	_set_trigger_enabled(target_extended and climbable_when_extended)


## Resolves UpperSection and LowerSection nodes inside [member _mesh_root].
func _resolve_submeshes() -> void:
	if not is_instance_valid(_mesh_root):
		return
	var upper_node: Node = _mesh_root.find_child("UpperSection", true, false)
	if upper_node is Node3D:
		_upper_section = upper_node as Node3D
	var lower_node: Node = _mesh_root.find_child("LowerSection", true, false)
	if lower_node is Node3D:
		_lower_section = lower_node as Node3D
		_lower_rest_y = _lower_section.position.y


## Applies shared ladder material and Render Layer 3 to mesh children.
func _apply_visual_setup() -> void:
	var ladder_material: Material = AssetResolver.get_material(
		LADDER_MATERIAL_PATH, &"interactables_materials", Color(0.45, 0.48, 0.5, 1.0), 0.7, 0.45
	)
	for section: Node3D in [_upper_section, _lower_section]:
		if section is MeshInstance3D:
			var mi: MeshInstance3D = section as MeshInstance3D
			mi.material_override = ladder_material
			mi.layers = CollisionLayers.RENDER_MASK_INTERACTIVE


## Resizes and centers [member _ladder_trigger] for the full extended height.
func _sync_trigger_geometry() -> void:
	if not is_instance_valid(_ladder_trigger):
		return
	var total_height: float = RETRACTED_HEIGHT + slide_distance
	_ladder_trigger.ladder_size = Vector3(TRIGGER_WIDTH, total_height, TRIGGER_DEPTH)
	_ladder_trigger.position = Vector3(0.0, -total_height * 0.5, TRIGGER_Z_OFFSET)


## Enables or disables [member _ladder_trigger] monitoring safely.
## [param enabled] Desired climbable state for the trigger volume.
func _set_trigger_enabled(enabled: bool) -> void:
	if not is_instance_valid(_ladder_trigger):
		return
	_ladder_trigger.set_deferred(&"monitoring", enabled)
	_ladder_trigger.set_deferred(&"monitorable", enabled)
	_ladder_trigger.process_mode = (
		Node.PROCESS_MODE_INHERIT if enabled else Node.PROCESS_MODE_DISABLED
	)
	if Engine.is_editor_hint():
		_ladder_trigger.visible = enabled


## Plays a 3D spatialized sound effect at the ladder bottom via [AudioPool].
## [param stream] Audio stream to play at runtime.
func _play_3d_sfx(stream: AudioStream) -> void:
	if Engine.is_editor_hint() or stream == null:
		return
	if not is_inside_tree():
		return
	var sfx_pos: Vector3 = global_position + Vector3(0.0, -RETRACTED_HEIGHT, 0.0)
	if is_instance_valid(AudioPool):
		AudioPool.play_sfx_3d(stream, sfx_pos)


## Finalizes extension state, enables climbing trigger, and emits [signal extended].
func _on_extend_finished() -> void:
	_is_animating = false
	_sync_trigger_geometry()
	_set_trigger_enabled(climbable_when_extended)
	print("DropLadder: Extended -> ", name)
	extended.emit()


## Finalizes retraction state and emits [signal retracted].
func _on_retract_finished() -> void:
	_is_animating = false
	print("DropLadder: Retracted -> ", name)
	retracted.emit()
