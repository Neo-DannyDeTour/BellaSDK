## Interactive iron bed frame prop with velocity-gated metallic impact SFX.
class_name BedFrameProp
extends RigidBody3D

## Composite physics mask matching solid world, player, debris, and enemy layers.
const BED_COLLISION_MASK: int = (
	CollisionLayers.MASK_SOLID_WORLD
	| CollisionLayers.MASK_PLAYER
	| CollisionLayers.MASK_DEBRIS
	| CollisionLayers.MASK_ENEMIES
)

## Shared PBR material applied to child meshes without runtime duplication.
@export var frame_material: Material = null
## Dry mono metallic clatter variations triggered on hard impacts.
@export var impact_sfx: Array[AudioStream] = []
## Minimum linear speed (m/s) required to trigger impact SFX.
@export var min_impact_speed: float = 1.6
## Minimum time (ms) between consecutive impact sounds.
@export var sfx_cooldown_ms: int = 180

var _last_impact_ms: int = 0

@onready var _visual_root: Node3D = $Visual


## Disables per-frame processing, applies interactive layers/material, and binds impact SFX.
func _ready() -> void:
	assert(_visual_root != null, "Visual child node missing.")
	assert(min_impact_speed >= 0.0, "min_impact_speed must be non-negative.")
	assert(sfx_cooldown_ms >= 0, "sfx_cooldown_ms must be non-negative.")
	set_process(false)
	set_physics_process(false)
	can_sleep = true
	collision_layer = CollisionLayers.MASK_INTERACTIVE
	collision_mask = BED_COLLISION_MASK
	_configure_visual_meshes(_visual_root)
	body_entered.connect(_on_body_entered)


## Enforces interactive render layer and shared material across re-imported GLB meshes.
func _configure_visual_meshes(node: Node) -> void:
	var mesh_instance: MeshInstance3D = node as MeshInstance3D
	if mesh_instance != null:
		mesh_instance.layers = CollisionLayers.RENDER_MASK_INTERACTIVE
		if frame_material != null:
			mesh_instance.material_override = frame_material
	for child: Node in node.get_children():
		_configure_visual_meshes(child)


## Plays a random impact SFX via [AudioPool] when collision speed exceeds threshold.
func _on_body_entered(_body: Node) -> void:
	if impact_sfx.is_empty():
		return
	var speed_sq: float = linear_velocity.length_squared()
	if speed_sq < min_impact_speed * min_impact_speed:
		return
	var now_ms: int = Time.get_ticks_msec()
	if now_ms - _last_impact_ms < sfx_cooldown_ms:
		return
	_last_impact_ms = now_ms
	var sfx_index: int = randi_range(0, impact_sfx.size() - 1)
	var stream: AudioStream = impact_sfx[sfx_index]
	if stream != null:
		AudioPool.play_sfx_3d(stream, global_position)
