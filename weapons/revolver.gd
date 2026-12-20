## Articulated single-action revolver extending [HitscanWeapon] with cylinder and heat tracking.
class_name Revolver
extends HitscanWeapon

# --------------------------------------
# PRIVATE VARIABLES
# --------------------------------------
## Cached visual meshes whose render layers toggle between world (3) and viewmodel (2).
var _mesh_instances: Array[MeshInstance3D] = []

## Cached articulated revolver skeleton discovered under the model hierarchy.
var _skeleton: Skeleton3D = null

## Bone index for the rotating cylinder.
var _cyl_bone_id: int = -1

## Bone index for the cocking hammer.
var _ham_bone_id: int = -1

## Bone index for the trigger.
var _trig_bone_id: int = -1

## Bone index for the ejector rod.
var _ejec_bone_id: int = -1

## Current active chamber index advancing on each fired shot.
var _chamber_idx: int = 0

## Normalized barrel heat shader accumulator in [0.0, 1.0].
var _heat_level: float = 0.0


# --------------------------------------
# LIFECYCLE METHODS
# --------------------------------------
## Initializes revolver defaults before scene tree entry.
func _init() -> void:
	weapon_tag = "revolver"
	ammo_type = &"revolver"
	default_slot = 2
	damage_per_shot = 25
	max_range = 50.0
	fire_rate = 0.5
	projectile_count = 1
	spread_angle = 0.0
	ammo_capacity = 6
	current_ammo = 6
	reserve_ammo = 6


## Discovers rig meshes and bones, applying world or FPS render layers.
func _ready() -> void:
	super._ready()
	_mesh_instances.clear()
	_collect_rig_nodes(self)
	if is_instance_valid(_skeleton):
		_cyl_bone_id = _skeleton.find_bone("bone_cylinder")
		_ham_bone_id = _skeleton.find_bone("bone_hammer")
		_trig_bone_id = _skeleton.find_bone("bone_trigger")
		_ejec_bone_id = _skeleton.find_bone("bone_ejector")

	_apply_render_layer(RENDER_LAYER_PLAYER if is_equipped else RENDER_LAYER_INTERACTIVE)


# --------------------------------------
# PUBLIC METHODS
# --------------------------------------
## Equips the revolver to [param player_body] and switches meshes to FPS render layer 2.
func equip_to_player(player_body: CharacterBody3D) -> void:
	super.equip_to_player(player_body)
	_apply_render_layer(RENDER_LAYER_PLAYER)


# --------------------------------------
# PRIVATE METHODS
# --------------------------------------
## Advances the cylinder chamber index and increases barrel heat on each shot.
func _on_shot_fired() -> void:
	var capacity: int = maxi(ammo_capacity, 1)
	_chamber_idx = (_chamber_idx + 1) % capacity
	_heat_level = clampf(_heat_level + 0.25, 0.0, 1.0)


## Recursively collects non-VFX [MeshInstance3D] parts and the articulated [Skeleton3D].
func _collect_rig_nodes(node: Node) -> void:
	if node is MuzzleFlash:
		return
	if node is Skeleton3D and not is_instance_valid(_skeleton):
		_skeleton = node as Skeleton3D
	elif node is MeshInstance3D:
		_mesh_instances.append(node as MeshInstance3D)
	for child: Node in node.get_children():
		_collect_rig_nodes(child)


## Assigns [param layer_mask] to all collected revolver [MeshInstance3D] parts.
func _apply_render_layer(layer_mask: int) -> void:
	for mesh_inst: MeshInstance3D in _mesh_instances:
		if is_instance_valid(mesh_inst):
			mesh_inst.layers = layer_mask
