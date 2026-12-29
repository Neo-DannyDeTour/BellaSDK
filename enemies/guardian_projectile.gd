## High-speed projectile fired by guardian pillars triggering spherical damage explosions.
class_name EnergyBlast
extends Area3D

## Property identifier for deferred monitoring updates on [Area3D] nodes.
const PROP_MONITORING: StringName = &"monitoring"

## Speed in meters per second at which the projectile travels.
@export var speed: float = 25.0

## Health points deducted from targets caught in explosion radius.
@export var damage: int = 100

## Radius in meters of spherical damage area created upon detonation.
@export var explosion_radius: float = 4.0

## Maximum lifespan in seconds before self-detonating.
@export var lifetime: float = 3.0

## Tracks if projectile is currently undergoing explosion sequence.
var is_exploding: bool = false

## True when owned by a [GuardianPillar] pool and should deactivate instead of freeing.
var is_pooled: bool = false

## Movement velocity vector applied per frame during flight phase.
var velocity: Vector3 = Vector3.ZERO

## Active tween for explosion expansion visual.
var _explode_tween: Tween = null

## Pre-allocated sphere shape reused for explosion AOE physics queries.
var _explosion_shape: SphereShape3D = SphereShape3D.new()

## Pre-allocated shape query parameters reused for explosion AOE physics queries.
var _explosion_query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()

## Tracks whether the projectile is currently active in flight or exploding.
var _is_active: bool = false

## Monotonic token invalidating stale lifetime timers across pooled shots.
var _shot_token: int = 0

## Visual geometry of projectile that expands during explosion.
@onready var mesh: MeshInstance3D = $MeshInstance3D

## Collision shape used for initial impact detection.
@onready var collision: CollisionShape3D = $CollisionShape3D

## Timer dictating how long explosion visual persists before removal.
@onready var explosion_timer: Timer = $ExplosionTimer


## Initializes the projectile, configures collision masks, and caches explosion query objects.
func _ready() -> void:
	set_collision_mask_value(CollisionLayers.LAYER_ENVIRONMENT_IDX, true)
	set_collision_mask_value(CollisionLayers.LAYER_PLAYER_IDX, true)

	_explosion_shape.radius = explosion_radius
	_explosion_query.shape = _explosion_shape
	_explosion_query.collision_mask = CollisionLayers.MASK_ENVIRONMENT | CollisionLayers.MASK_PLAYER
	_explosion_query.collide_with_bodies = true
	_explosion_query.collide_with_areas = true

	explosion_timer.one_shot = true
	Utilities.safe_connect(explosion_timer.timeout, _on_explosion_timer_timeout)
	Utilities.safe_connect(body_entered, _on_body_entered)

	if is_pooled:
		deactivate_for_pool()
	else:
		_is_active = true
		_schedule_lifetime_timer(_shot_token)


## Returns true while this projectile is flying or playing its explosion sequence.
func is_active() -> bool:
	return _is_active


## Resets transform, visuals, velocity, monitoring, and timers for a pooled shot.
func activate_for_shot(spawn_transform: Transform3D, fire_direction: Vector3) -> void:
	_shot_token += 1
	_is_active = true
	is_exploding = false
	Utilities.safe_kill_tween(_explode_tween)
	_explode_tween = null
	if is_instance_valid(explosion_timer):
		explosion_timer.stop()
	global_transform = spawn_transform
	if is_instance_valid(mesh):
		mesh.scale = Vector3.ONE
	visible = true
	set_trajectory(fire_direction)
	set_deferred(PROP_MONITORING, true)
	set_physics_process(true)
	_schedule_lifetime_timer(_shot_token)


## Stops timers, tweens, physics, and monitoring, and hides the projectile for pool reuse.
func deactivate_for_pool() -> void:
	_shot_token += 1
	_is_active = false
	is_exploding = false
	velocity = Vector3.ZERO
	Utilities.safe_kill_tween(_explode_tween)
	_explode_tween = null
	if is_instance_valid(explosion_timer):
		explosion_timer.stop()
	if is_instance_valid(mesh):
		mesh.scale = Vector3.ONE
	set_physics_process(false)
	set_deferred(PROP_MONITORING, false)
	visible = false


## Defines the travel direction and calculates the final velocity vector.
## [param fire_direction] The normalized [Vector3] direction to aim the projectile.
func set_trajectory(fire_direction: Vector3) -> void:
	print("EnergyBlast: set_trajectory() - Direction set.")
	velocity = fire_direction.normalized() * speed


## Moves the projectile each frame unless it is currently exploding.
## [param delta] The time elapsed since the previous physics tick in seconds.
func _physics_process(delta: float) -> void:
	if is_exploding:
		return

	global_position += velocity * delta


## Triggers the explosion if the projectile hits a valid target.
## [param body] The [Node3D] struck by the projectile.
func _on_body_entered(body: Node3D) -> void:
	if not _is_active or is_exploding:
		return

	var body_script: Variant = body.get_script()
	var is_pillar: bool = (
		body.is_in_group(&"guardian_pillar")
		or (
			body_script is Script and (body_script as Script).get_global_name() == &"GuardianPillar"
		)
	)
	if is_pillar:
		print("EnergyBlast: Ignored collision with GuardianPillar.")
		return

	print("EnergyBlast: _on_body_entered() - Collided with ", body.name)
	_explode()


## Halts movement, expands mesh visually, and calculates AOE damage via [CollisionLayers].
func _explode() -> void:
	if is_exploding:
		return

	is_exploding = true
	set_physics_process(false)
	set_deferred(PROP_MONITORING, false)
	print("EnergyBlast: _explode() - Detonating at ", global_position)

	velocity = Vector3.ZERO

	_explode_tween = Utilities.reset_tween(self, _explode_tween)
	if is_instance_valid(_explode_tween):
		_explode_tween.tween_property(mesh, "scale", Vector3.ONE * explosion_radius, 0.15)

	var space_state: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if not is_equal_approx(_explosion_shape.radius, explosion_radius):
		_explosion_shape.radius = explosion_radius
	_explosion_query.transform = global_transform

	var results: Array[Dictionary] = space_state.intersect_shape(_explosion_query)
	print("EnergyBlast: Explosion caught ", results.size(), " objects in radius.")

	for result: Dictionary in results:
		var raw_collider: Variant = result.get("collider")
		if raw_collider is Node3D:
			_apply_damage(raw_collider as Node3D)

	explosion_timer.start(0.3)


## Schedules self-detonation after [member lifetime] seconds for [param token].
func _schedule_lifetime_timer(token: int) -> void:
	if not is_inside_tree() or lifetime <= 0.0:
		return
	var timer: SceneTreeTimer = get_tree().create_timer(lifetime)
	timer.timeout.connect(_on_lifetime_expired.bind(token))


## Detonates the projectile when its flight [member lifetime] elapses.
func _on_lifetime_expired(token: int) -> void:
	if token != _shot_token or not _is_active or is_exploding:
		return
	_explode()


## Deactivates pooled projectiles or frees standalone projectiles when explosion ends.
func _on_explosion_timer_timeout() -> void:
	if is_pooled:
		deactivate_for_pool()
	else:
		queue_free()


## Resolves target root and damage components via [NodeQuery].
## [param target] The [Node3D] caught in the blast radius.
func _apply_damage(target: Node3D) -> void:
	print("EnergyBlast: _apply_damage() - Analyzing target: ", target.name)
	var root_node: Node3D = NodeQuery.resolve_interactable_root(target)
	var raw_comp: Node = NodeQuery.find_first_child_of_type(root_node, HealthComponent)
	var comp: HealthComponent = raw_comp if raw_comp is HealthComponent else null

	if not is_instance_valid(comp) and target != root_node:
		var raw_comp2: Node = NodeQuery.find_first_child_of_type(target, HealthComponent)
		comp = raw_comp2 if raw_comp2 is HealthComponent else null

	if is_instance_valid(comp):
		print("EnergyBlast: Damaged health component on ", root_node.name)
		comp.take_damage(damage, global_position)
