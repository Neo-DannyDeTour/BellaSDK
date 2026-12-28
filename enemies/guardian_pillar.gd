## Stationary turret sweeping an area and firing projectiles at hostiles.
class_name GuardianPillar
extends StaticBody3D

## Defines operational states for the pillar state machine.
enum State { SCANNING, TARGETING, FROZEN, COOLDOWN }

## Extra range margin in meters added to [member vision_radius] for wake checks.
const WAKE_DIST_MARGIN: float = 20.0

## Coarse interval in seconds for camera proximity wake checks.
const WAKE_CHECK_INTERVAL: float = 0.25

## Interval in seconds between throttled vision cone and line-of-sight queries.
const PERCEPTION_POLL_INTERVAL: float = 0.2

## Number of pre-allocated [EnergyBlast] projectiles in this turret's ring buffer.
const PROJECTILE_POOL_SIZE: int = 4

## When true, ignores hostiles and stays in an idle scanning state.
@export var is_friendly: bool = false

## Sweep rotation speed of the head in radians per second.
@export var scan_speed: float = 1.5

## Seconds the pillar tracks a target before locking position.
@export var targeting_time: float = 2.0

## Seconds the pillar remains locked on target before firing.
@export var freeze_time: float = 1.0

## Scene instantiated when firing projectile attacks.
@export var projectile_scene: PackedScene

## Maximum target detection range in meters.
@export var vision_radius: float = 25.0

## Total field of view detection angle in degrees.
@export var field_of_view_degrees: float = 60.0

## Active operational state of the turret.
var current_state: GuardianPillar.State = GuardianPillar.State.SCANNING

## Currently tracked hostile target, or null if unassigned.
var target_player: Node3D = null

## Spatial node containing rotating turret head components.
@onready var head: Node3D = $Head

## Visible laser mesh component used during targeting.
@onready var laser_mesh: MeshInstance3D = $Head/LaserBeam

## Marker transform defining projectile spawn coordinates.
@onready var spawn_point: Marker3D = $Head/ProjectileSpawnPoint

## State timer driving phase transition durations.
@onready var state_timer: Timer = $StateTimer

## Pre-allocated sphere shape for vision cone queries.
var _vision_shape: SphereShape3D = SphereShape3D.new()

## Pre-allocated shape query parameters for vision cone detection.
var _vision_query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()

## Pre-allocated ray query parameters for line-of-sight checks.
var _los_query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()

## Coarse timer checking player/camera proximity before enabling 60Hz scanning.
var _wake_timer: Timer = null

## Tracks whether the player camera is within active scanning range.
var _is_player_nearby: bool = false

## Accumulator gating throttled vision cone sweeps during scanning.
var _vision_poll_timer: float = 0.0

## Accumulator gating throttled line-of-sight raycasts during targeting.
var _los_poll_timer: float = 0.0

## Cached reference to the global SmokeManager autoload.
var _smoke_manager: Node = null

## Bounded ring buffer of pre-allocated [EnergyBlast] projectiles owned by this turret.
var _projectile_pool: Array[EnergyBlast] = []

## Next ring-buffer slot index for [member _projectile_pool].
var _projectile_pool_index: int = 0

## True once [member _projectile_pool] has been initialized.
var _projectile_pool_initialized: bool = false


## Orients targeting laser and binds state timer completion.
func _ready() -> void:
	print("GuardianPillar: Initializing defense turret.")
	add_to_group(&"guardian_pillar")
	laser_mesh.hide()
	laser_mesh.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	_vision_shape.radius = vision_radius
	_vision_query.shape = _vision_shape
	_vision_query.collision_mask = CollisionLayers.MASK_PLAYER
	_los_query.collision_mask = CollisionLayers.MASK_ENVIRONMENT | CollisionLayers.MASK_PLAYER
	_los_query.exclude = [get_rid()]
	_smoke_manager = SmokeManager if is_instance_valid(SmokeManager) else null
	Utilities.safe_connect(state_timer.timeout, _on_state_timer_timeout)
	set_physics_process(false)
	_setup_wake_timer()
	_init_projectile_pool.call_deferred()


## Cleans up turret-owned pooled [EnergyBlast] projectiles when exiting the scene tree.
func _exit_tree() -> void:
	_free_projectile_pool(true)


## Updates state logic per physics frame tick.
func _physics_process(delta: float) -> void:
	match current_state:
		GuardianPillar.State.SCANNING:
			_process_scanning(delta)
		GuardianPillar.State.TARGETING:
			_process_targeting(delta)
		GuardianPillar.State.FROZEN:
			pass
		GuardianPillar.State.COOLDOWN:
			pass


## Rotates turret head at 60 Hz and inspects vision cone at 5 Hz for hostiles.
func _process_scanning(delta: float) -> void:
	head.rotate_y(scan_speed * delta)
	_vision_poll_timer -= delta
	if _vision_poll_timer > 0.0 and not is_zero_approx(_vision_poll_timer):
		return
	_vision_poll_timer = PERCEPTION_POLL_INTERVAL
	_detect_player_in_cone()


## Queries world space within vision cone using [CollisionLayers.MASK_PLAYER].
func _detect_player_in_cone() -> void:
	if is_friendly:
		return

	var space_state: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if not is_equal_approx(_vision_shape.radius, vision_radius):
		_vision_shape.radius = vision_radius
	_vision_query.transform = global_transform

	var results: Array[Dictionary] = space_state.intersect_shape(_vision_query)

	for result: Dictionary in results:
		var raw_collider: Variant = result.get("collider")
		var player_node: Node3D = raw_collider as Node3D if raw_collider is Node3D else null
		if player_node != null and player_node.is_in_group(&"player"):
			var dir_to_player: Vector3 = head.global_position.direction_to(
				player_node.global_position
			)
			var forward_dir: Vector3 = -head.global_basis.z
			var angle_to_player: float = rad_to_deg(forward_dir.angle_to(dir_to_player))

			if angle_to_player <= field_of_view_degrees * 0.5:
				if _has_line_of_sight(player_node):
					print("GuardianPillar: Target spotted. Locking on.")
					target_player = player_node
					_change_state(GuardianPillar.State.TARGETING)
					return


## Raycasts toward target using [CollisionLayers] and [SmokeManager] to confirm line of sight.
func _has_line_of_sight(target: Node3D) -> bool:
	var start_pos: Vector3 = head.global_position
	var end_pos: Vector3 = target.global_position

	if _smoke_manager == SmokeManager:
		if (
			is_instance_valid(SmokeManager)
			and SmokeManager.is_line_of_sight_obscured(start_pos, end_pos)
		):
			return false
	elif (
		is_instance_valid(_smoke_manager)
		and _smoke_manager.has_method(&"is_line_of_sight_obscured")
	):
		if bool(_smoke_manager.call(&"is_line_of_sight_obscured", start_pos, end_pos)):
			return false

	var space_state: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	_los_query.from = start_pos
	_los_query.to = end_pos

	var result: Dictionary = space_state.intersect_ray(_los_query)
	return not result.is_empty() and result.get("collider") == target


## Adjusts head to track active target and scales laser beam, polling LOS at 5 Hz.
func _process_targeting(delta: float) -> void:
	if is_friendly or not is_instance_valid(target_player):
		_change_state(GuardianPillar.State.SCANNING)
		return

	_los_poll_timer -= delta
	if _los_poll_timer <= 0.0 or is_zero_approx(_los_poll_timer):
		_los_poll_timer = PERCEPTION_POLL_INTERVAL
		if not _has_line_of_sight(target_player):
			_change_state(GuardianPillar.State.SCANNING)
			return

	var target_pos: Vector3 = target_player.global_position
	head.look_at(target_pos, Vector3.UP)

	var dist_sq: float = head.global_position.distance_squared_to(target_pos)
	var dist: float = sqrt(dist_sq)

	laser_mesh.scale.y = dist * 0.5
	laser_mesh.position = Vector3(0.0, 0.0, -dist * 0.5)


## Transitions operational state machine and adjusts timers.
func _change_state(new_state: GuardianPillar.State) -> void:
	current_state = new_state
	print("GuardianPillar: State transitioned to ", GuardianPillar.State.keys()[current_state])
	_sync_physics_processing()

	match current_state:
		GuardianPillar.State.SCANNING:
			laser_mesh.hide()
			target_player = null
			_vision_poll_timer = 0.0
		GuardianPillar.State.TARGETING:
			laser_mesh.show()
			_los_poll_timer = PERCEPTION_POLL_INTERVAL
			state_timer.start(targeting_time)
		GuardianPillar.State.FROZEN:
			state_timer.start(freeze_time)
		GuardianPillar.State.COOLDOWN:
			laser_mesh.hide()
			state_timer.start(2.0)


## Advances state machine when active timer period elapses.
func _on_state_timer_timeout() -> void:
	print("GuardianPillar: State timer elapsed for ", GuardianPillar.State.keys()[current_state])
	match current_state:
		GuardianPillar.State.TARGETING:
			_change_state(GuardianPillar.State.FROZEN)
		GuardianPillar.State.FROZEN:
			_shoot_projectile()
			_change_state(GuardianPillar.State.COOLDOWN)
		GuardianPillar.State.COOLDOWN:
			_change_state(GuardianPillar.State.SCANNING)


## Fires a pooled [EnergyBlast] projectile from [member _projectile_pool].
func _shoot_projectile() -> void:
	print("GuardianPillar: Firing projectile.")
	if projectile_scene == null:
		printerr("GuardianPillar: Missing projectile scene reference!")
		return

	var proj: EnergyBlast = _acquire_pooled_projectile()
	if not is_instance_valid(proj):
		return

	var aim_direction: Vector3 = -spawn_point.global_transform.basis.z
	proj.activate_for_shot(spawn_point.global_transform, aim_direction)


## Pre-allocates the bounded ring buffer of [EnergyBlast] projectiles for this turret.
func _init_projectile_pool() -> void:
	if _projectile_pool_initialized or not is_inside_tree() or is_queued_for_deletion():
		return
	if projectile_scene == null:
		return
	var container: Node = _get_projectile_container()
	if not is_instance_valid(container):
		return
	_projectile_pool_initialized = true

	for _i: int in range(PROJECTILE_POOL_SIZE):
		var raw_proj: Node = projectile_scene.instantiate()
		if not (raw_proj is EnergyBlast):
			printerr("GuardianPillar: Spawned scene is not EnergyBlast. Freeing.")
			if is_instance_valid(raw_proj):
				raw_proj.queue_free()
			break
		var proj: EnergyBlast = raw_proj as EnergyBlast
		proj.is_pooled = true
		container.add_child(proj)
		proj.deactivate_for_pool()
		_projectile_pool.append(proj)


## Acquires an idle (or next ring-buffer) pooled [EnergyBlast] projectile.
func _acquire_pooled_projectile() -> EnergyBlast:
	if not _projectile_pool_initialized:
		_init_projectile_pool()
	if _projectile_pool.is_empty():
		return null
	var pool_size: int = _projectile_pool.size()
	for offset: int in range(pool_size):
		var idx: int = (_projectile_pool_index + offset) % pool_size
		var candidate: EnergyBlast = _projectile_pool[idx]
		if is_instance_valid(candidate) and not candidate.is_active():
			_projectile_pool_index = (idx + 1) % pool_size
			return candidate
	var fallback: EnergyBlast = _projectile_pool[_projectile_pool_index]
	_projectile_pool_index = (_projectile_pool_index + 1) % pool_size
	if is_instance_valid(fallback):
		fallback.deactivate_for_pool()
		return fallback
	return null


## Returns the parent container used for pooled world-space [EnergyBlast] projectiles.
func _get_projectile_container() -> Node:
	var parent_node: Node = (
		get_parent() if is_instance_valid(get_parent()) else get_tree().current_scene
	)
	if not is_instance_valid(parent_node):
		parent_node = get_tree().root
	return parent_node


## Deactivates and frees all turret-owned pooled [EnergyBlast] nodes.
func _free_projectile_pool(immediate_if_detached: bool = false) -> void:
	for proj: EnergyBlast in _projectile_pool:
		if is_instance_valid(proj):
			proj.deactivate_for_pool()
			if immediate_if_detached and not is_instance_valid(proj.get_parent()):
				proj.free()
			elif not proj.is_queued_for_deletion():
				proj.queue_free()
	_projectile_pool.clear()
	_projectile_pool_index = 0
	_projectile_pool_initialized = false


## Creates coarse proximity timer gating 60Hz [method _physics_process] scanning.
func _setup_wake_timer() -> void:
	_wake_timer = Timer.new()
	_wake_timer.wait_time = WAKE_CHECK_INTERVAL
	_wake_timer.one_shot = false
	_wake_timer.autostart = true
	add_child(_wake_timer)
	Utilities.safe_connect(_wake_timer.timeout, _on_wake_timer_timeout)
	_on_wake_timer_timeout()


## Evaluates camera distance to wake or sleep turret scanning.
func _on_wake_timer_timeout() -> void:
	if not is_inside_tree():
		return
	var vp: Viewport = get_viewport()
	var cam: Camera3D = vp.get_camera_3d() if is_instance_valid(vp) else null
	if not is_instance_valid(cam):
		_is_player_nearby = false
		_sync_physics_processing()
		return
	var wake_radius: float = vision_radius + WAKE_DIST_MARGIN
	_is_player_nearby = (
		global_position.distance_squared_to(cam.global_position) <= wake_radius * wake_radius
	)
	_sync_physics_processing()


## Enables [method _physics_process] only when nearby and in an active scan/target state.
func _sync_physics_processing() -> void:
	var needs_tick: bool = (
		current_state == GuardianPillar.State.SCANNING
		or current_state == GuardianPillar.State.TARGETING
	)
	set_physics_process(_is_player_nearby and needs_tick)
