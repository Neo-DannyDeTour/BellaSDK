@tool
class_name RoadsideBollard
extends StaticBody3D
## Static roadside bollard with per-instance tilt and shader grime.
##
## Tilts [member model_root] and [member collision_shape] around base pivot.
## Drives [code]grime_amount[/code] via [method GeometryInstance3D.set_instance_shader_parameter].

## Shader instance uniform name for base splash grime intensity.
const PARAM_GRIME: StringName = &"grime_amount"
## Half-height of the bollard shaft used to pivot [member collision_shape] at ground base.
const HALF_HEIGHT: float = 0.475

## Lean angle away from vertical in degrees.
@export_range(-35.0, 35.0, 0.5, "degrees") var tilt_deg: float = 0.0:
	set = _set_tilt_deg
## Horizontal compass direction of the lean in degrees.
@export_range(-180.0, 180.0, 1.0, "degrees") var tilt_yaw_deg: float = 0.0:
	set = _set_tilt_yaw_deg
## Ground splash grime intensity near base.
@export_range(0.0, 1.0, 0.05) var grime_amount: float = 0.25:
	set = _set_grime_amount

@onready var model_root: Node3D = $BollardModel as Node3D
@onready var mesh_instance: MeshInstance3D = $BollardModel/RoadsideBollard as MeshInstance3D
@onready var collision_shape: CollisionShape3D = $CollisionShape3D as CollisionShape3D


## Disables per-frame processing, locks environment layers, and applies tilt and grime.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	assert(model_root != null, "Missing BollardModel child")
	assert(mesh_instance != null, "Missing BollardModel/RoadsideBollard mesh")
	assert(collision_shape != null, "Missing CollisionShape3D child")
	collision_layer = CollisionLayers.MASK_ENVIRONMENT
	collision_mask = CollisionLayers.MASK_NONE
	mesh_instance.layers = CollisionLayers.RENDER_MASK_ENVIRONMENT
	_apply_tilt()
	_apply_grime()


## Clamps [member tilt_deg] and updates base-pivot transform when in tree.
func _set_tilt_deg(value: float) -> void:
	tilt_deg = clampf(value, -35.0, 35.0)
	if is_inside_tree() and is_instance_valid(model_root):
		_apply_tilt()


## Clamps [member tilt_yaw_deg] and updates base-pivot transform when in tree.
func _set_tilt_yaw_deg(value: float) -> void:
	tilt_yaw_deg = clampf(value, -180.0, 180.0)
	if is_inside_tree() and is_instance_valid(model_root):
		_apply_tilt()


## Clamps [member grime_amount] and updates per-instance shader uniform when in tree.
func _set_grime_amount(value: float) -> void:
	grime_amount = clampf(value, 0.0, 1.0)
	if is_inside_tree() and is_instance_valid(mesh_instance):
		_apply_grime()


## Applies base-pivot lean to [member model_root] and direct child [member collision_shape].
func _apply_tilt() -> void:
	if not is_instance_valid(model_root) or not is_instance_valid(collision_shape):
		return
	var tilt_basis: Basis = Basis.from_euler(
		Vector3(deg_to_rad(tilt_deg), deg_to_rad(tilt_yaw_deg), 0.0)
	)
	model_root.transform = Transform3D(tilt_basis, Vector3.ZERO)
	# Keep CollisionShape3D as direct StaticBody3D child while matching base-pivot lean.
	var shape_origin: Vector3 = tilt_basis * Vector3(0.0, HALF_HEIGHT, 0.0)
	collision_shape.transform = Transform3D(tilt_basis, shape_origin)


## Pushes [member grime_amount] to [member mesh_instance] without duplicating material.
func _apply_grime() -> void:
	if not is_instance_valid(mesh_instance):
		return
	mesh_instance.set_instance_shader_parameter(PARAM_GRIME, grime_amount)
