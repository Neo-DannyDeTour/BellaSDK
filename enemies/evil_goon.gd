## Physics-driven test dummy with bobbing motion, knockback, and decoupled gore VFX.
class_name EvilGoon
extends RigidBody3D

## Vertical offset from origin for fatal gore burst emission.
const DEATH_FX_OFFSET: Vector3 = Vector3(0.0, 0.4, 0.0)

## Half-height clamp margin ensuring hit height stays within torso bounds.
const HIT_HEIGHT_CLAMP: float = 0.6

## Squared camera distance threshold (100m) beyond which bobbing pauses so physics sleeps.
const MAX_ACTIVE_DIST_SQ: float = 10000.0

## Coarse interval in seconds for camera distance checks while on screen.
const DIST_CHECK_INTERVAL: float = 0.25

## Injected [HealthComponent] managing entity life points and death handling.
@export var health_component: HealthComponent

## Injected [FactionComponent] governing allegiance and hostility rules.
@export var faction_component: FactionComponent

## The impulse force applied to the dummy when struck by attacks.
@export var knockback_force: float = 0.5

## The vertical impulse added during knockback to lift the dummy.
@export var vertical_kick: float = 0.7

@export_group("Audio Streams (Future Setup)")
## Audio stream played at hit location when taking projectile damage.
@export var hit_sound: AudioStream

## Audio stream played at entity location during death explosion.
@export var death_sound: AudioStream

## Target audio bus name routing spatial gore sound effects.
@export var sfx_bus: StringName = &"SFX"

## Accumulated elapsed time used to compute the oscillating bob motion.
var time_passed: float = 0.0

## Last incoming normalized projectile direction for death splatter alignment.
var _last_hit_dir: Vector3 = Vector3.DOWN

## Guard preventing duplicate death emissions within the same physics frame.
var _is_dead: bool = false

## Visibility and distance gate pausing bobbing forces when off screen or beyond 100m.
var _vis_gate: VisibilityGateComponent = null

## Whether bobbing forces are currently active in [method _integrate_forces].
var _bob_active: bool = false


## Initializes dependencies, resolves [HealthComponent], and sets physics layers.
func _ready() -> void:
	print("EvilGoon: Initializing goon entity.")
	set_process(false)
	set_physics_process(false)

	collision_layer = CollisionLayers.MASK_ENEMIES
	collision_mask = (
		CollisionLayers.MASK_ENVIRONMENT
		| CollisionLayers.MASK_PLAYER
		| CollisionLayers.MASK_INTERACTIVE
		| CollisionLayers.MASK_ENEMIES
	)

	if not is_instance_valid(health_component):
		var raw_hc: Node = NodeQuery.find_first_child_of_type(self, HealthComponent)
		health_component = raw_hc if raw_hc is HealthComponent else null

	assert(is_instance_valid(health_component), "EvilGoon: HealthComponent is mandatory.")
	if is_instance_valid(health_component):
		health_component.use_pooling = false
		Utilities.safe_connect(health_component.died, _on_health_component_died)
		print("EvilGoon: Bound to HealthComponent with ", health_component.current_health, " HP.")

	if not is_instance_valid(faction_component):
		var raw_fc: Node = NodeQuery.find_first_child_of_type(self, FactionComponent)
		faction_component = raw_fc if raw_fc is FactionComponent else null

	assert(is_instance_valid(faction_component), "EvilGoon: FactionComponent is mandatory.")
	if is_instance_valid(faction_component):
		faction_component.faction = Types.Faction.ENEMY
		faction_component.hostile_mask = int(Types.Faction.PLAYER)
		faction_component.is_passive = false

	_vis_gate = (
		VisibilityGateComponent
		. attach(
			self,
			AABB(Vector3(-0.75, -1.25, -0.75), Vector3(1.5, 2.5, 1.5)),
			&"EvilGoonVisibilityNotifier",
			MAX_ACTIVE_DIST_SQ,
			DIST_CHECK_INTERVAL,
		)
	)
	if is_instance_valid(_vis_gate):
		Utilities.safe_connect(_vis_gate.active_state_changed, _on_visibility_active_changed)
		_bob_active = _vis_gate.is_active


## Applies oscillatory vertical bobbing force on the physics body while visible and in range.
func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if not _bob_active or _is_dead:
		return
	time_passed += state.step
	var bob: float = sin(time_passed * 2.0) * 0.5
	state.apply_force(Vector3(0.0, bob, 0.0))


## Inflicts damage, requests centered entry/exit blood VFX, and applies knockback.
func take_damage(amount: int, hit_position: Vector3, dir: Vector3) -> void:
	if _is_dead:
		return

	print("EvilGoon: take_damage() called. Amount: ", amount)
	_last_hit_dir = dir.normalized() if not dir.is_zero_approx() else Vector3.DOWN

	var clamped_y: float = clampf(
		hit_position.y, global_position.y - HIT_HEIGHT_CLAMP, global_position.y + HIT_HEIGHT_CLAMP
	)
	var core_hit_pos: Vector3 = Vector3(global_position.x, clamped_y, global_position.z)

	_play_spatial_sound(hit_sound, core_hit_pos)

	if is_instance_valid(health_component):
		health_component.take_damage(amount)

	# If damage proved lethal, die() already emitted the fatal blood burst.
	if _is_dead:
		return

	Events.blood_fx_requested.emit(core_hit_pos, _last_hit_dir, false)

	var punch: Vector3 = _last_hit_dir * knockback_force
	punch.y += vertical_kick
	apply_central_impulse(punch)


## Executes death sequence, requests fatal gore burst via [Events], and frees node.
func die() -> void:
	if _is_dead:
		return
	_is_dead = true

	print("EvilGoon: die() called. Emitting fatal blood_fx_requested and freeing node.")
	_play_spatial_sound(death_sound, global_position)
	Events.blood_fx_requested.emit(global_position + DEATH_FX_OFFSET, _last_hit_dir, true)
	Events.enemy_killed.emit(self, null)
	queue_free()


## Triggered when [signal HealthComponent.died] is emitted.
func _on_health_component_died() -> void:
	print("EvilGoon: _on_health_component_died() received from HealthComponent.")
	die()


## Updates bobbing state and wakes unfrozen living bodies when re-entering active range.
func _on_visibility_active_changed(active: bool) -> void:
	_bob_active = active
	if active and not _is_dead and not freeze:
		sleeping = false


## Relays 3D positional audio requests to the global [Events] bus singleton.
func _play_spatial_sound(stream: AudioStream, at_pos: Vector3) -> void:
	if not is_instance_valid(stream):
		return
	print("EvilGoon: Emitting sfx_3d_requested for audio at ", at_pos)
	Events.sfx_3d_requested.emit(stream, at_pos, sfx_bus)
