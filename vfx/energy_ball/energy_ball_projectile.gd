## Event-driven 3D energy orb projectile using per-instance shader uniforms.
class_name EnergyBallProjectile
extends Area3D

## Emitted once upon world/entity impact or max-range dissipation.
signal impacted(hit_position: Vector3, collider: Node3D)

## Pre-allocated shader uniform identifier for outer aura tint.
const PARAM_AURA_COLOR: StringName = &"aura_color"
## Pre-allocated shader uniform identifier for outer aura emission strength.
const PARAM_EMISSION_ENERGY: StringName = &"emission_energy"
## Pre-allocated shader uniform identifier for outer aura pulse rate.
const PARAM_PULSE_SPEED: StringName = &"pulse_speed"
## Pre-allocated shader uniform identifier for inner core tint.
const PARAM_CORE_COLOR: StringName = &"core_color"
## Pre-allocated shader uniform identifier for inner core emission strength.
const PARAM_CORE_EMISSION: StringName = &"core_emission"

## Render layers 3 (Interactive) and 10 (Volumetrics) combined mask (516).
const RENDER_MASK_PROJECTILE_VFX: int = (
	CollisionLayers.RENDER_MASK_INTERACTIVE | CollisionLayers.RENDER_MASK_VOLUMETRICS
)

## Inner sculpted plasma core [MeshInstance3D].
@export var core_mesh: MeshInstance3D
## Outer additive aura shell [MeshInstance3D].
@export var shell_mesh: MeshInstance3D
## Spherical impact [CollisionShape3D].
@export var collision_shape: CollisionShape3D
## Linear travel speed in meters per second.
@export var speed: float = 18.0
## Maximum travel distance before self-dissipation.
@export var max_range: float = 30.0

var _direction: Vector3 = Vector3.FORWARD
var _spawn_origin: Vector3 = Vector3.ZERO
var _max_range_sq: float = 900.0
var _impact_tween: Tween = null
var _active: bool = false


## Validates exported references, configures layers, and parks physics until launch.
func _ready() -> void:
	assert(core_mesh != null, "EnergyBallProjectile requires core_mesh")
	assert(shell_mesh != null, "EnergyBallProjectile requires shell_mesh")
	assert(collision_shape != null, "EnergyBallProjectile requires collision_shape")

	collision_layer = CollisionLayers.MASK_INTERACTIVE
	collision_mask = CollisionLayers.MASK_SOLID_WORLD
	core_mesh.layers = RENDER_MASK_PROJECTILE_VFX
	shell_mesh.layers = RENDER_MASK_PROJECTILE_VFX

	Utilities.safe_connect(area_entered, _on_area_entered)
	Utilities.safe_connect(body_entered, _on_body_entered)
	set_physics_process(false)


## Advances projectile and checks squared travel distance against [member max_range].
func _physics_process(delta: float) -> void:
	global_position += _direction * speed * delta
	if global_position.distance_squared_to(_spawn_origin) >= _max_range_sq:
		_detonate(global_position, null)


## Initializes trajectory, applies per-instance shader uniforms, and starts flight.
func launch(
	origin: Vector3,
	direction: Vector3,
	tint: Color = Color(0.85, 0.95, 1.0, 1.0),
	energy: float = 3.5
) -> void:
	Utilities.safe_kill_tween(_impact_tween)
	_impact_tween = null

	if is_inside_tree():
		global_position = origin
	else:
		position = origin
	scale = Vector3.ONE
	_spawn_origin = origin
	_direction = direction.normalized()
	_max_range_sq = max_range * max_range
	_active = true

	core_mesh.set_instance_shader_parameter(PARAM_CORE_COLOR, tint)
	core_mesh.set_instance_shader_parameter(PARAM_CORE_EMISSION, energy * 1.4)
	shell_mesh.set_instance_shader_parameter(PARAM_AURA_COLOR, tint)
	shell_mesh.set_instance_shader_parameter(PARAM_EMISSION_ENERGY, energy)
	shell_mesh.set_instance_shader_parameter(PARAM_PULSE_SPEED, 2.5)

	set_deferred(&"monitoring", true)
	collision_shape.set_deferred(&"disabled", false)
	set_physics_process(true)
	print("EnergyBallProjectile launched from %s" % str(origin))


## Handles [Area3D] target collisions.
func _on_area_entered(area: Area3D) -> void:
	_detonate(global_position, area)


## Handles [StaticBody3D] / [CharacterBody3D] environment and unit collisions.
func _on_body_entered(body: Node3D) -> void:
	_detonate(global_position, body)


## Halts physics, disables collision, plays flash-collapse tween, and frees node.
func _detonate(hit_pos: Vector3, target: Node3D) -> void:
	if not _active:
		return
	_active = false
	set_physics_process(false)
	set_deferred(&"monitoring", false)
	collision_shape.set_deferred(&"disabled", true)

	print("EnergyBallProjectile impacted at %s" % str(hit_pos))
	impacted.emit(hit_pos, target)

	_impact_tween = Utilities.reset_tween(self, _impact_tween)
	if _impact_tween == null:
		queue_free()
		return

	_impact_tween.set_parallel(true)
	_impact_tween.tween_property(self, ^"scale", Vector3.ONE * 1.6, 0.12)
	_impact_tween.tween_method(_set_instance_energy, 10.0, 0.0, 0.14)
	_impact_tween.chain().tween_callback(queue_free)


## Updates emission intensity across both sub-meshes without material duplication.
func _set_instance_energy(value: float) -> void:
	if is_instance_valid(core_mesh):
		core_mesh.set_instance_shader_parameter(PARAM_CORE_EMISSION, value * 1.4)
	if is_instance_valid(shell_mesh):
		shell_mesh.set_instance_shader_parameter(PARAM_EMISSION_ENERGY, value)
