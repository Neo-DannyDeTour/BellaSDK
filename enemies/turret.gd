## Automated defense turret tracking hostiles and sleeping when offscreen.
class_name Turret
extends Node3D

# --------------------------------------
# ENUMS
# --------------------------------------
## Operational mode enum representing scanning or engaging states.
enum TurretState { SCANNING, ENGAGING }

# --------------------------------------
# EXPORTS
# --------------------------------------
## Whether the turret ignores player and hostile targeting entirely.
@export var is_friendly: bool = false

## Rotational speed in radians per second while panning for targets.
@export var scan_speed: float = 1.5

## Interpolation turn speed factor when aiming head at targets.
@export var turn_speed: float = 8.0

## Cooldown duration in seconds between consecutive weapon discharges.
@export var fire_rate: float = 0.15

## Maximum spherical detection radius in meters for target acquisition.
@export var detection_radius: float = 15.0

## Distance to player beyond which the turret sleeps if offscreen.
@export var sleep_distance: float = 35.0

## Interval in seconds between player proximity distance evaluations.
@export var proximity_interval: float = 0.5

## Base damage points inflicted per hit on the target's [HealthComponent].
@export var damage: int = 10

## Spatial offset vector applied to the target center coordinates.
@export var aim_offset: Vector3 = Vector3(0.0, 1.2, 0.0)

## Sound stream played when discharging hitscan weapon via [AudioPool].
@export var shoot_sound: AudioStream

## Injected [ObjectPool] managing reusable hitscan tracer visual instances.
@export var tracer_pool: ObjectPool

## Display duration in seconds before recycling a pooled hitscan tracer.
@export var tracer_duration: float = 0.1

# --------------------------------------
# NODE REFERENCES
# --------------------------------------
## Bounding volume notifier checking if turret is within view frustum.
@onready var screen_notifier: VisibleOnScreenNotifier3D = $VisibleOnScreenNotifier3D

## Rotating head pivot [Node3D] containing weapon barrel and muzzle.
@onready var head: Node3D = $Head

## Area3D volume used to detect overlapping hostile bodies.
@onready var detection_area: Area3D = $DetectionArea

## Spherical collision shape dictating early detection boundaries.
@onready var detection_shape: CollisionShape3D = $DetectionArea/CollisionShape3D

## Fallback tracer particle system spawned during active shooting.
@onready var bullet_particles: GPUParticles3D = $Head/Muzzle/GPUParticles3D

## Directional [RayCast3D] used for muzzle forward vector math.
@onready var hitscan_ray: RayCast3D = $Head/Muzzle/HitscanRay

## The [FactionComponent] managing hostility and targeting rules.
@onready var faction_component: FactionComponent = (
	get_node_or_null("FactionComponent")
	if get_node_or_null("FactionComponent") is FactionComponent
	else null
)

# --------------------------------------
# VARIABLES
# --------------------------------------
## Current active state determining if turret pans or tracks targets.
var current_state: TurretState = TurretState.SCANNING

## The hostile [Node3D] entity currently acquired and tracked.
var target: Node3D = null

## Cached [HealthComponent] on current target to avoid repeat lookups.
var target_health_comp: HealthComponent = null

## Remaining cooldown time in seconds before next shot can occur.
var fire_cooldown: float = 0.0

## Cached collision [RID] array of this turret to prevent self-hits.
var _exclude_rids: Array[RID] = []

## Cached reference to active player node in the scene tree.
var _cached_player: Node3D = null

## Timer counting elapsed seconds toward next proximity check.
var _proximity_timer: float = 0.0

## Flag indicating whether this turret is dormant to save CPU.
var _is_sleeping: bool = false

## Flag indicating whether turret bounding box is inside camera view.
var _is_on_screen: bool = false

## Timer used for low-frequency proximity polling when turret is asleep offscreen.
var _sleep_proximity_timer: Timer = null

## Monotonic token incremented on tree exit to invalidate pending tracer recycle callbacks.
var _state_token: int = 0

## Pausable one-shot child timer recycling active pooled hitscan tracers.
var _tracer_recycle_timer: Timer = null

## Pending state token captured when [member _tracer_recycle_timer] was started.
var _pending_tracer_token: int = 0

## Wait duration in seconds currently armed on [member _tracer_recycle_timer].
var _tracer_timer_wait: float = 0.0

## Queue of active pooled tracers with remaining display lifetimes in seconds.
var _pending_tracers: Array[Dictionary] = []


## Initializes collision shapes, caches references, and binds screen visibility.
func _ready() -> void:
	print("Turret: Initializing turret instance: ", name)
	_sleep_proximity_timer = Timer.new()
	_sleep_proximity_timer.name = "SleepProximityTimer"
	_sleep_proximity_timer.one_shot = false
	_sleep_proximity_timer.process_mode = Node.PROCESS_MODE_PAUSABLE
	_sleep_proximity_timer.wait_time = proximity_interval
	_sleep_proximity_timer.timeout.connect(_evaluate_sleep_state)
	add_child(_sleep_proximity_timer)
	var raw_viz: Node = get_node_or_null("EditorTriggerVisualizer")
	var visualizer: EditorTriggerVisualizer = (
		raw_viz if raw_viz is EditorTriggerVisualizer else null
	)
	if is_instance_valid(visualizer):
		visualizer.set("shape_type", EditorTriggerVisualizer.ShapeType.SPHERE)
		visualizer.set("trigger_size", Vector3.ONE * (detection_radius * 2.0))

	var sphere: SphereShape3D = SphereShape3D.new()
	sphere.radius = detection_radius
	detection_shape.shape = sphere

	detection_area.body_entered.connect(_on_body_entered)
	detection_area.body_exited.connect(_on_body_exited)
	detection_area.area_entered.connect(_on_area_entered)
	detection_area.area_exited.connect(_on_area_exited)

	screen_notifier.screen_entered.connect(_on_screen_entered)
	screen_notifier.screen_exited.connect(_on_screen_exited)
	_is_on_screen = screen_notifier.is_on_screen()

	hitscan_ray.enabled = false
	hitscan_ray.collide_with_areas = true
	_build_exclude_rids(self)
	_evaluate_sleep_state()


## Stops child timers and recycles any pending pooled tracers when leaving the scene tree.
func _exit_tree() -> void:
	_state_token += 1
	if is_instance_valid(_sleep_proximity_timer):
		_sleep_proximity_timer.stop()
	if is_instance_valid(_tracer_recycle_timer):
		_tracer_recycle_timer.stop()
	_tracer_timer_wait = 0.0
	var pending_copy: Array[Dictionary] = _pending_tracers.duplicate()
	_pending_tracers.clear()
	for entry: Dictionary in pending_copy:
		var tracer_var: Variant = entry.get("tracer", null)
		if tracer_var is Node:
			_recycle_tracer(tracer_var as Node)


## Signal callback when turret enters camera view frustum.
func _on_screen_entered() -> void:
	print("Turret: Entered camera frustum: ", name)
	_is_on_screen = true
	_evaluate_sleep_state()


## Signal callback when turret leaves camera view frustum.
func _on_screen_exited() -> void:
	print("Turret: Left camera frustum: ", name)
	_is_on_screen = false
	_evaluate_sleep_state()


## Evaluates sleep state based on screen visibility or proximity.
func _evaluate_sleep_state() -> void:
	if not is_instance_valid(_cached_player):
		_find_player()

	var is_nearby: bool = false
	if is_instance_valid(_cached_player):
		var dist_sq: float = global_position.distance_squared_to(_cached_player.global_position)
		is_nearby = dist_sq <= (sleep_distance * sleep_distance)

	var should_sleep: bool = not (_is_on_screen or is_nearby)

	if should_sleep != _is_sleeping:
		_is_sleeping = should_sleep
		if _is_sleeping:
			_enter_sleep()
		else:
			_wake_up()


## Puts turret to sleep, disabling area monitoring and particles.
func _enter_sleep() -> void:
	print("Turret: Entering sleep mode: ", name)
	set_process(false)
	if is_instance_valid(_sleep_proximity_timer):
		_sleep_proximity_timer.start(proximity_interval)
	detection_area.monitoring = false
	bullet_particles.emitting = false
	if target != null:
		_set_target(null)
		_change_state(TurretState.SCANNING)


## Wakes turret from sleep, reenabling monitoring and scanning.
func _wake_up() -> void:
	print("Turret: Waking up from sleep mode: ", name)
	if is_instance_valid(_sleep_proximity_timer):
		_sleep_proximity_timer.stop()
	set_process(true)
	detection_area.monitoring = true
	_acquire_new_target()


## Finds and caches player instance using [NodeQuery].
func _find_player() -> void:
	print("Turret: Searching for player instance in group.")
	var player_node: Node = NodeQuery.get_single_node_in_group(get_tree(), &"player")
	if player_node is Node3D:
		_cached_player = player_node


## Recursively aggregates collision [RID] instances across child nodes.
func _build_exclude_rids(node: Node) -> void:
	if node is CollisionObject3D:
		var col_obj: CollisionObject3D = node
		_exclude_rids.append(col_obj.get_rid())
	for i: int in node.get_child_count():
		_build_exclude_rids(node.get_child(i))


## Steps sleep checks, panning rotations, and active target engagements.
func _process(delta: float) -> void:
	_proximity_timer += delta
	if _proximity_timer >= proximity_interval:
		_proximity_timer = 0.0
		_evaluate_sleep_state()

	if _is_sleeping:
		return

	if is_friendly:
		_process_scanning(delta)
		return

	match current_state:
		TurretState.SCANNING:
			_process_scanning(delta)
		TurretState.ENGAGING:
			_process_engaging(delta)


## Changes state and handles particle deactivation on scan transition.
func _change_state(new_state: TurretState) -> void:
	print("Turret: Transitioning operational state to: ", new_state)
	current_state = new_state

	if current_state == TurretState.SCANNING:
		bullet_particles.emitting = false


## Pans turret head continuously around its Y axis while searching.
func _process_scanning(delta: float) -> void:
	head.rotate_y(scan_speed * delta)


## Tracks active target, validates line of sight, and triggers shots.
func _process_engaging(delta: float) -> void:
	if not _is_active_target(target):
		_set_target(null)
		_change_state(TurretState.SCANNING)
		return

	_aim_at_target(delta)

	if _has_line_of_sight() and _is_aimed_at_target():
		_handle_shooting(delta)
	else:
		bullet_particles.emitting = false


## Assigns target entity and resolves [HealthComponent] using helper lookup.
func _set_target(new_target: Node3D) -> void:
	print("Turret: Assigning target entity: ", new_target)
	target = new_target
	target_health_comp = null

	if target == null:
		return

	target_health_comp = _resolve_health_component(target)


## Resolves [HealthComponent] on target via property, metadata, or [NodeQuery].
static func _resolve_health_component(node: Node) -> HealthComponent:
	if not is_instance_valid(node):
		return null

	if "health_component" in node:
		var comp_prop: Variant = node.get(&"health_component")
		if comp_prop is HealthComponent:
			return comp_prop as HealthComponent

	if node.has_meta(&"health_component"):
		var meta_prop: Variant = node.get_meta(&"health_component")
		if meta_prop is HealthComponent:
			return meta_prop as HealthComponent

	var found: Node = NodeQuery.find_first_child_of_type(node, HealthComponent)
	if found is HealthComponent:
		return found as HealthComponent

	for child: Node in node.get_children():
		var nested: HealthComponent = _resolve_health_component(child)
		if nested != null:
			return nested

	return null


## Validates that target is alive, visible, and processing.
func _is_active_target(node: Node3D) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	if not node.visible or node.process_mode == Node.PROCESS_MODE_DISABLED:
		return false
	return true


## Validates target hostility strictly via entity [FactionComponent].
func _is_hostile(node: Node) -> bool:
	if faction_component == null or node == null:
		return false

	var other_fc: FactionComponent = FactionComponent.get_faction_component(node)
	if other_fc == null:
		return false

	return faction_component.is_hostile_to(other_fc)


## Computes target offset, clearing offset for [ShootingTarget].
func _get_actual_aim_offset() -> Vector3:
	if target is ShootingTarget:
		return Vector3.ZERO
	return aim_offset


## Interpolates head rotation toward target using quaternion slerp.
func _aim_at_target(delta: float) -> void:
	var target_pos: Vector3 = target.global_position + _get_actual_aim_offset()
	var cur_tr: Transform3D = head.global_transform
	var target_tr: Transform3D = cur_tr.looking_at(target_pos, Vector3.UP, true)

	var cur_q: Quaternion = cur_tr.basis.get_rotation_quaternion()
	var tgt_q: Quaternion = target_tr.basis.get_rotation_quaternion()

	head.global_transform.basis = Basis(cur_q.slerp(tgt_q, turn_speed * delta))


## Performs space state raycast and volumetric smoke check to confirm clear line of sight.
func _has_line_of_sight() -> bool:
	if not is_instance_valid(target):
		return false

	var start_pos: Vector3 = hitscan_ray.global_position
	var end_pos: Vector3 = target.global_position + _get_actual_aim_offset()

	var smoke_mgr: Node = get_node_or_null("/root/SmokeManager")
	if is_instance_valid(smoke_mgr) and smoke_mgr.has_method(&"is_line_of_sight_obscured"):
		var obscured: Variant = smoke_mgr.call(&"is_line_of_sight_obscured", start_pos, end_pos)
		if obscured is bool and obscured:
			return false

	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state

	var mask: int = (
		CollisionLayers.MASK_ENVIRONMENT
		| CollisionLayers.MASK_PLAYER
		| CollisionLayers.MASK_ENEMIES
	)
	var result: Dictionary = NodeQuery.cast_ray(space, start_pos, end_pos, mask, _exclude_rids)
	if result.is_empty():
		return false

	var raw_collider: Variant = result.get("collider")
	if raw_collider == target:
		return true
	if raw_collider is Node:
		return target.is_ancestor_of(raw_collider as Node)
	return false


## Evaluates dot product between muzzle forward vector and target.
func _is_aimed_at_target() -> bool:
	var target_pos: Vector3 = target.global_position + _get_actual_aim_offset()
	var dir_to_target: Vector3 = hitscan_ray.global_position.direction_to(target_pos)
	var ray_target: Vector3 = hitscan_ray.to_global(hitscan_ray.target_position)
	var forward_dir: Vector3 = hitscan_ray.global_position.direction_to(ray_target)

	return forward_dir.dot(dir_to_target) > 0.98


## Decrements weapon cooldown and fires when ready.
func _handle_shooting(delta: float) -> void:
	fire_cooldown -= delta
	if fire_cooldown <= 0.0:
		shoot()
		fire_cooldown = fire_rate


## Fires weapon, triggers audio, spawns pooled tracer, and damages target.
func shoot() -> void:
	print("Turret: Discharging hitscan weapon at target: ", target.name)
	var muzzle_pos: Vector3 = hitscan_ray.global_position
	var target_pos: Vector3 = target.global_position + _get_actual_aim_offset()

	if is_instance_valid(tracer_pool):
		_spawn_tracer_effect(muzzle_pos, target_pos)
	else:
		bullet_particles.emitting = true

	var has_registered_caption: bool = false
	if is_instance_valid(shoot_sound):
		has_registered_caption = (
			AudioCaptionRegistry.get_default().lookup_stream(shoot_sound) != null
		)
		AudioPool.play_sfx_3d(shoot_sound, muzzle_pos)
	if not has_registered_caption and is_instance_valid(Events):
		Events.closed_caption_requested.emit(
			"CC_TURRET_FIRE",
			AudioCaptionRegistry.CATEGORY_COMBAT,
			AudioCaptionRegistry.PRIORITY_HIGH,
			muzzle_pos,
			true,
			40.0,
			2.2
		)
	if is_instance_valid(target):
		_damage_target()


## Spawns hitscan tracer visual from [ObjectPool] between muzzle and hit point.
func _spawn_tracer_effect(start_pos: Vector3, end_pos: Vector3) -> void:
	print("Turret: Spawning pooled tracer from ", start_pos, " to ", end_pos)
	if not is_instance_valid(tracer_pool) or not is_inside_tree() or is_queued_for_deletion():
		return

	var tracer: Node = tracer_pool.spawn(start_pos)
	if not is_instance_valid(tracer):
		return

	if tracer is Node3D:
		var tracer_3d: Node3D = tracer
		if start_pos.distance_squared_to(end_pos) > 0.001:
			tracer_3d.look_at(end_pos, Vector3.UP)

	if tracer.has_method(&"setup_tracer"):
		tracer.call(&"setup_tracer", start_pos, end_pos)

	_advance_pending_tracers_elapsed()
	_pending_tracers.append({"tracer": tracer, "remaining": maxf(tracer_duration, 0.001)})
	_schedule_next_tracer_recycle()


## Lazily creates and attaches the pausable one-shot [Timer] for pooled tracer recycling.
func _ensure_tracer_recycle_timer() -> Timer:
	if not is_instance_valid(_tracer_recycle_timer):
		_tracer_recycle_timer = Timer.new()
		_tracer_recycle_timer.name = "TracerRecycleTimer"
		_tracer_recycle_timer.one_shot = true
		_tracer_recycle_timer.process_mode = Node.PROCESS_MODE_PAUSABLE
		add_child(_tracer_recycle_timer)
		Utilities.safe_connect(_tracer_recycle_timer.timeout, _on_tracer_recycle_timeout)
	return _tracer_recycle_timer


## Subtracts elapsed timer progress from queued tracers before appending a new overlapping shot.
func _advance_pending_tracers_elapsed() -> void:
	if _pending_tracers.is_empty():
		return
	var elapsed: float = 0.0
	if is_instance_valid(_tracer_recycle_timer) and not _tracer_recycle_timer.is_stopped():
		elapsed = maxf(0.0, _tracer_timer_wait - _tracer_recycle_timer.time_left)
	if elapsed <= 0.0:
		return
	for entry: Dictionary in _pending_tracers:
		var remaining: float = float(entry.get("remaining", 0.0))
		entry["remaining"] = maxf(0.0, remaining - elapsed)


## Arms [member _tracer_recycle_timer] for the earliest expiring pending pooled tracer.
func _schedule_next_tracer_recycle() -> void:
	if _pending_tracers.is_empty() or not is_inside_tree() or is_queued_for_deletion():
		return
	var min_remaining: float = INF
	for entry: Dictionary in _pending_tracers:
		var remaining: float = float(entry.get("remaining", 0.0))
		if remaining < min_remaining:
			min_remaining = remaining
	_tracer_timer_wait = maxf(min_remaining, 0.001)
	_pending_tracer_token = _state_token
	var timer: Timer = _ensure_tracer_recycle_timer()
	timer.start(_tracer_timer_wait)


## Recycles all due pooled tracers and reschedules remaining overlapping tracers.
func _on_tracer_recycle_timeout() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	if _pending_tracer_token != _state_token:
		return
	var still_pending: Array[Dictionary] = []
	for entry: Dictionary in _pending_tracers:
		var remaining: float = float(entry.get("remaining", 0.0)) - _tracer_timer_wait
		if remaining <= 0.0005:
			var tracer_var: Variant = entry.get("tracer", null)
			if tracer_var is Node:
				_recycle_tracer(tracer_var as Node)
		else:
			entry["remaining"] = remaining
			still_pending.append(entry)
	_pending_tracers = still_pending
	_tracer_timer_wait = 0.0
	if not _pending_tracers.is_empty():
		_schedule_next_tracer_recycle()


## Recycles pooled hitscan tracer instance back to [member tracer_pool].
func _recycle_tracer(tracer: Node) -> void:
	var tracer_id: StringName = tracer.name if is_instance_valid(tracer) else &"null"
	print("Turret: Recycling pooled tracer: ", tracer_id)
	if is_instance_valid(tracer_pool) and is_instance_valid(tracer):
		tracer_pool.recycle(tracer)


## Applies damage to cached [HealthComponent] on target.
func _damage_target() -> void:
	if is_instance_valid(target_health_comp):
		print("Turret: Dealing hitscan damage: ", damage)
		target_health_comp.take_damage(damage, global_position)


## Handles new bodies entering spherical detection boundary.
func _on_body_entered(body: Node3D) -> void:
	if _is_sleeping or is_friendly:
		return
	if _is_hostile(body) and _is_active_target(body):
		print("Turret: Hostile body entered perimeter: ", body.name)
		_set_target(body)
		_change_state(TurretState.ENGAGING)


## Handles bodies exiting detection boundary and re-acquires.
func _on_body_exited(body: Node3D) -> void:
	if body == target:
		print("Turret: Target body left perimeter: ", body.name)
		_acquire_new_target()


## Handles new areas entering spherical detection boundary.
func _on_area_entered(area: Area3D) -> void:
	if _is_sleeping or is_friendly:
		return
	if _is_hostile(area) and _is_active_target(area):
		print("Turret: Hostile area entered perimeter: ", area.name)
		_set_target(area)
		_change_state(TurretState.ENGAGING)


## Handles areas exiting detection boundary and re-acquires.
func _on_area_exited(area: Area3D) -> void:
	if area == target:
		print("Turret: Target area left perimeter: ", area.name)
		_acquire_new_target()


## Scans overlapping colliders in detection area for hostile target.
func _acquire_new_target() -> void:
	if _is_sleeping:
		return

	print("Turret: Scanning overlapping geometry for hostile targets.")
	_set_target(null)

	for b: Node3D in detection_area.get_overlapping_bodies():
		if _is_hostile(b) and _is_active_target(b) and b != self:
			_set_target(b)
			_change_state(TurretState.ENGAGING)
			return

	for a: Area3D in detection_area.get_overlapping_areas():
		if _is_hostile(a) and _is_active_target(a):
			_set_target(a)
			_change_state(TurretState.ENGAGING)
			return

	_change_state(TurretState.SCANNING)
