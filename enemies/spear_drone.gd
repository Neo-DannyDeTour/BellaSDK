class_name SpearDrone
extends CharacterBody3D
## Flying enemy drone that tracks, locks trajectory for dodge window, then dashes straight.

## Emitted when drone switches combat states.
signal state_changed(old_state: DroneState, new_state: DroneState)

enum DroneState {
	IDLE,
	CHARGING,
	LOCKED,
	DASHING,
	RECOVERING,
}

const LOS_POLL_INTERVAL: float = 0.2
const ENV_COLLISION_MASK: int = 1
const TARGET_AIM_HEIGHT: float = 1.0
const HOVER_AMP: float = 0.14
const HOVER_FREQ: float = 2.6
const SHAKE_AMP: float = 0.045

## Seconds spent tracking target before locking trajectory.
@export var charge_duration: float = 0.6

## Seconds trajectory stays frozen before launch (fair dodge window).
@export var lock_duration: float = 0.5

## Seconds drone stays vulnerable after dash stops.
@export var recovery_duration: float = 1.5

## Linear speed (m/s) during straight spear dash.
@export var dash_speed: float = 28.0

## Maximum travel distance (m) before dash aborts into recovery.
@export var max_dash_distance: float = 22.0

## Damage dealt to hostile [HealthComponent] on spear impact.
@export var dash_damage: int = 25

## Turn rate (rad/s) while tracking target during charge.
@export var track_turn_speed: float = 8.0

var _state: DroneState = DroneState.IDLE
var _state_timer: float = 0.0
var _los_timer: float = 0.0
var _hover_time: float = 0.0
var _dash_traveled: float = 0.0
var _dash_dir: Vector3 = Vector3.FORWARD
var _target: Node3D = null
var _candidates: Array[Node3D] = []
var _los_exclude: Array[RID] = []
var _los_query: PhysicsRayQueryParameters3D = null
var _is_on_screen: bool = true

@onready var _visual_root: Node3D = $VisualRoot
@onready var _eye_mesh: MeshInstance3D = $VisualRoot/EyeMesh
@onready var _telegraph_beam: MeshInstance3D = $VisualRoot/TelegraphBeam
@onready var _aggro_area: Area3D = $AggroArea
@onready var _screen_notifier: VisibleOnScreenNotifier3D = $VisibleOnScreenNotifier3D
@onready var _faction_component: FactionComponent = $Components/FactionComponent
@onready var _health_component: HealthComponent = $Components/HealthComponent


func _ready() -> void:
	assert(charge_duration > 0.0 and lock_duration > 0.0, "Charge/lock durations must be > 0.")
	assert(dash_speed > 0.0 and max_dash_distance > 0.0, "Dash speed/distance must be > 0.")
	assert(dash_damage > 0, "Dash damage must be > 0.")

	_los_exclude = [get_rid()]
	_los_query = PhysicsRayQueryParameters3D.new()
	_los_query.collision_mask = ENV_COLLISION_MASK
	_los_query.hit_from_inside = false
	_los_query.exclude = _los_exclude

	_telegraph_beam.visible = false
	_aggro_area.body_entered.connect(_on_aggro_body_entered)
	_aggro_area.body_exited.connect(_on_aggro_body_exited)
	_screen_notifier.screen_entered.connect(_on_screen_entered)
	_screen_notifier.screen_exited.connect(_on_screen_exited)
	_health_component.died.connect(_on_died)

	set_process(false)
	set_physics_process(false)

	print(
		"SpearDrone: READY pos=",
		global_position,
		" aggro_mask=",
		_aggro_area.collision_mask,
		" monitoring=",
		_aggro_area.monitoring
	)
	_sync_initial_overlaps()


func _physics_process(delta: float) -> void:
	match _state:
		DroneState.IDLE:
			_tick_idle(delta)
		DroneState.CHARGING:
			_tick_charging(delta)
		DroneState.LOCKED:
			_tick_locked(delta)
		DroneState.DASHING:
			_tick_dashing(delta)
		DroneState.RECOVERING:
			_tick_recovering(delta)


func _sync_initial_overlaps() -> void:
	await get_tree().physics_frame
	if not is_instance_valid(self) or not is_inside_tree():
		return
	_is_on_screen = _screen_notifier.is_on_screen()
	var bodies: Array[Node3D] = _aggro_area.get_overlapping_bodies()
	print("SpearDrone: initial overlaps=", bodies.size(), " on_screen=", _is_on_screen)
	for body: Node3D in bodies:
		_try_register_candidate(body)
	_update_processing_gate()


func _tick_idle(delta: float) -> void:
	if _is_on_screen:
		_hover_time += delta
		_visual_root.position = Vector3(0.0, sin(_hover_time * HOVER_FREQ) * HOVER_AMP, 0.0)
		_visual_root.rotation = _visual_root.rotation.lerp(Vector3.ZERO, minf(1.0, delta * 6.0))

	_los_timer -= delta
	if _los_timer > 0.0:
		return
	_los_timer = LOS_POLL_INTERVAL

	var acquired: Node3D = _find_visible_hostile()
	if acquired != null:
		_target = acquired
		_enter_state(DroneState.CHARGING)
	elif _candidates.is_empty():
		set_physics_process(false)


func _tick_charging(delta: float) -> void:
	if not is_instance_valid(_target):
		_target = null
		_enter_state(DroneState.IDLE)
		return

	var aim_pos: Vector3 = _get_target_aim_pos(_target)
	var to_target: Vector3 = aim_pos - global_position
	if to_target.length_squared() > 0.001:
		var dir: Vector3 = to_target.normalized()
		var up_axis: Vector3 = Vector3.FORWARD if absf(dir.dot(Vector3.UP)) > 0.99 else Vector3.UP
		var desired_basis: Basis = Basis.looking_at(dir, up_axis)
		var current_basis: Basis = global_basis.orthonormalized()
		global_basis = current_basis.slerp(desired_basis, minf(1.0, track_turn_speed * delta))

	var progress: float = clampf(1.0 - (_state_timer / charge_duration), 0.0, 1.0)
	_visual_root.position = Vector3(0.0, 0.0, progress * 0.25)
	_eye_mesh.scale = Vector3.ONE * (1.0 + progress * 0.35)

	_state_timer -= delta
	if _state_timer <= 0.0:
		_lock_trajectory()
		_enter_state(DroneState.LOCKED)


func _tick_locked(delta: float) -> void:
	# Zero tracking here: trajectory stays frozen for fair dodge window.
	var shake_x: float = sin(_state_timer * 75.0) * SHAKE_AMP
	var shake_y: float = cos(_state_timer * 63.0) * SHAKE_AMP
	_visual_root.position = Vector3(shake_x, shake_y, 0.25)

	_state_timer -= delta
	if _state_timer <= 0.0:
		_enter_state(DroneState.DASHING)


func _tick_dashing(delta: float) -> void:
	var step: Vector3 = _dash_dir * dash_speed * delta
	var collision: KinematicCollision3D = move_and_collide(step)

	if collision != null:
		_handle_dash_impact(collision.get_collider())
		_enter_state(DroneState.RECOVERING)
		return

	_dash_traveled += step.length()
	if _dash_traveled >= max_dash_distance:
		_enter_state(DroneState.RECOVERING)


func _tick_recovering(delta: float) -> void:
	_visual_root.position = _visual_root.position.lerp(Vector3.ZERO, minf(1.0, delta * 8.0))
	_visual_root.rotation.x = lerpf(_visual_root.rotation.x, -0.35, minf(1.0, delta * 6.0))

	_state_timer -= delta
	if _state_timer <= 0.0:
		_enter_state(DroneState.IDLE)


func _enter_state(new_state: DroneState) -> void:
	if _state == new_state:
		return
	var old_state: DroneState = _state
	_state = new_state
	print(
		"SpearDrone: DroneState ",
		DroneState.keys()[old_state],
		" -> ",
		DroneState.keys()[new_state]
	)

	match new_state:
		DroneState.IDLE:
			_eye_mesh.scale = Vector3.ONE
			_telegraph_beam.visible = false
			_los_timer = 0.0
			_update_processing_gate()
		DroneState.CHARGING:
			_state_timer = charge_duration
			_telegraph_beam.visible = false
		DroneState.LOCKED:
			_state_timer = lock_duration
			_eye_mesh.scale = Vector3.ONE * 1.45
			_telegraph_beam.visible = true
		DroneState.DASHING:
			_dash_traveled = 0.0
			_visual_root.position = Vector3.ZERO
			_telegraph_beam.visible = false
		DroneState.RECOVERING:
			_state_timer = recovery_duration
			_eye_mesh.scale = Vector3.ONE * 0.75
			_telegraph_beam.visible = false

	state_changed.emit(old_state, new_state)


func _lock_trajectory() -> void:
	if is_instance_valid(_target):
		var aim_pos: Vector3 = _get_target_aim_pos(_target)
		var delta_vec: Vector3 = aim_pos - global_position
		if delta_vec.length_squared() > 0.001:
			_dash_dir = delta_vec.normalized()
			var up_axis: Vector3 = (
				Vector3.FORWARD if absf(_dash_dir.dot(Vector3.UP)) > 0.99 else Vector3.UP
			)
			global_basis = Basis.looking_at(_dash_dir, up_axis)
			return
	_dash_dir = -global_basis.z.normalized()


func _handle_dash_impact(collider: Object) -> void:
	if not (collider is Node):
		return
	var collider_node: Node = collider as Node
	var other_faction: FactionComponent = FactionComponent.get_faction_component(collider_node)
	if not _faction_component.is_hostile_to(other_faction):
		return

	var target_health: HealthComponent = _get_health_component(collider_node)
	if target_health != null:
		target_health.take_damage(dash_damage, global_position)


func _find_visible_hostile() -> Node3D:
	var best_target: Node3D = null
	var best_dist_sq: float = INF
	var write_idx: int = 0

	# Compact invalid entries in place to avoid array allocations.
	for i: int in range(_candidates.size()):
		var candidate: Node3D = _candidates[i]
		if not is_instance_valid(candidate):
			continue
		_candidates[write_idx] = candidate
		write_idx += 1

		var dist_sq: float = global_position.distance_squared_to(candidate.global_position)
		if dist_sq < best_dist_sq and _has_line_of_sight(candidate):
			best_dist_sq = dist_sq
			best_target = candidate

	if write_idx < _candidates.size():
		_candidates.resize(write_idx)
	return best_target


func _has_line_of_sight(candidate: Node3D) -> bool:
	var world: World3D = get_world_3d()
	if world == null:
		return false
	_los_exclude.resize(1)
	if candidate is CollisionObject3D:
		var col_obj: CollisionObject3D = candidate as CollisionObject3D
		_los_exclude.append(col_obj.get_rid())
	_los_query.exclude = _los_exclude
	_los_query.from = global_position
	_los_query.to = _get_target_aim_pos(candidate)
	var hit: Dictionary = world.direct_space_state.intersect_ray(_los_query)
	if not hit.is_empty():
		print("SpearDrone: LOS blocked by ", hit.get("collider"), " at ", hit.get("position"))
	return hit.is_empty()


func _get_target_aim_pos(node: Node3D) -> Vector3:
	return node.global_position + Vector3(0.0, TARGET_AIM_HEIGHT, 0.0)


func _get_health_component(node: Node) -> HealthComponent:
	var direct: Node = node.get_node_or_null("Components/HealthComponent")
	if direct is HealthComponent:
		return direct as HealthComponent
	var root_child: Node = node.get_node_or_null("HealthComponent")
	if root_child is HealthComponent:
		return root_child as HealthComponent
	var found: Node = NodeQuery.find_first_child_of_type(node, HealthComponent)
	if found is HealthComponent:
		return found as HealthComponent
	return null


func _update_processing_gate() -> void:
	# Keep LOS polling active whenever a candidate is inside AggroArea, even behind camera.
	var needs_tick: bool = _state != DroneState.IDLE or not _candidates.is_empty()
	set_physics_process(needs_tick)


func _try_register_candidate(body: Node3D) -> void:
	if body == self or not is_instance_valid(body):
		return
	var other_faction: FactionComponent = FactionComponent.get_faction_component(body)
	var hostile: bool = _faction_component.is_hostile_to(other_faction)
	print("SpearDrone: body=", body.name, " faction=", other_faction, " hostile=", hostile)
	if not hostile:
		return
	if not _candidates.has(body):
		_candidates.append(body)


func _on_aggro_body_entered(body: Node3D) -> void:
	_try_register_candidate(body)
	_update_processing_gate()


func _on_aggro_body_exited(body: Node3D) -> void:
	var idx: int = _candidates.find(body)
	if idx != -1:
		_candidates.remove_at(idx)
	if body == _target and _state == DroneState.IDLE:
		_target = null
	_update_processing_gate()


func _on_screen_entered() -> void:
	_is_on_screen = true


func _on_screen_exited() -> void:
	_is_on_screen = false


func _on_died() -> void:
	set_physics_process(false)
	_telegraph_beam.visible = false
	_candidates.clear()
	_target = null
