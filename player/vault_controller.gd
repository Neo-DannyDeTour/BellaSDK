## Manages multi-height raycasts, ledge finding, and vault animation execution.
class_name VaultController
extends Node

# --------------------------------------
# SIGNALS
# --------------------------------------

## Emitted when a vault movement sequence starts.
signal vault_started

## Emitted when a vault movement sequence completes.
signal vault_finished

## Emitted when crouching stance toggles during a vault.
signal crouch_state_changed(is_crouching: bool)

# --------------------------------------
# CONSTANTS
# --------------------------------------

## Vertical height offsets (meters) used for forward wall-detection raycasts.
const FORWARD_SCAN_HEIGHTS: Array[float] = [1.5, 1.0, 0.5]

## Horizontal inward offsets (meters) used for downward ledge-top raycasts.
const DOWNWARD_SCAN_OFFSETS: Array[float] = [0.15, 0.08]

## Collision mask targeting Layer 1 (Environment) and Layer 3 (Interactive).
const SCAN_COLLISION_MASK: int = (1 << 0) | (1 << 2)

## Squared distance threshold (m^2) for re-emitting an active ledge prompt position.
const PROMPT_POS_CHANGE_EPSILON_SQ: float = 0.0001

# --------------------------------------
# EXPORTS
# --------------------------------------
@export_category("Node References")

## Character body [CharacterBody3D] used for physical movement.
@export var player_body: CharacterBody3D

## View [Camera3D] used to derive forward heading.
@export var camera: Camera3D

## Head [Node3D] used for camera vertical offsets.
@export var head: Node3D

## Eye level [Node3D] used for rotational roll tilts.
@export var eyes: Node3D

## Full-height physical [CollisionShape3D].
@export var standing_collision: CollisionShape3D

## Crouch-height physical [CollisionShape3D].
@export var crouching_collision: CollisionShape3D

@export_category("Vault Settings")

## Maximum height considered a step instead of a vault.
@export var max_step_height: float = 0.5

## Target vertical depth for head position during crouching vaults.
@export var crouching_depth: float = 0.7

## Clearance depth in meters required behind ledge to complete vault.
@export var vault_depth_clearance: float = 0.5

## Maximum vertical reach in meters for standing ledge vaults.
@export var max_reach: float = 2.1

## Automatically scans for vaultable ledges during physics frames.
@export var auto_scan: bool = true:
	set(value):
		auto_scan = value
		if not auto_scan:
			_scan_timer = 0.0
			can_vault_current_ledge = false
			_emit_vault_prompt(false, Vector3.ZERO)

## Minimum interval in seconds between automatic background ledge scans.
@export var scan_interval: float = 0.08

# --------------------------------------
# VARIABLES
# --------------------------------------

## Tracks whether a vault tween sequence is actively executing.
var is_vaulting: bool = false

## Flags whether the most recent raycast scan discovered a ledge.
var can_vault_current_ledge: bool = false

## World space coordinate of the top surface of the detected ledge.
var current_ledge_point: Vector3 = Vector3.ZERO

## World space coordinate of the outer edge of the detected ledge.
var current_ledge_edge: Vector3 = Vector3.ZERO

## Height differential between the player body and the ledge top.
var current_vault_height: float = 0.0

## Flags whether landing clearance mandates ending in a crouch.
var current_vault_requires_crouch: bool = false

## Flags whether the player is currently carrying an object.
var is_holding_item: bool = false

## Active managed tween driving vault motion via [method Utilities.reset_tween].
var _vault_tween: Tween = null

## Accumulated time in seconds since the previous background ledge scan.
var _scan_timer: float = 0.0

## Physics frame index of the most recent executed ledge scan.
var _last_scan_physics_frame: int = -1

## Reach limit used during the most recent executed ledge scan.
var _last_scan_reach_limit: float = -1.0

## Cached availability state from the most recent emitted vault prompt.
var _last_prompt_available: bool = false

## Cached world position from the most recent emitted vault prompt.
var _last_prompt_pos: Vector3 = Vector3.ZERO

## Reusable raycast exclusion list containing the current player body [RID].
var _exclude_rids: Array[RID] = []


## Initializes controller properties and connects to event signals.
func _ready() -> void:
	print("VaultController: _ready() called. Initialized.")
	Utilities.safe_connect(Events.held_item_changed, _on_held_item_changed)


## Disconnects global [Events] listeners when leaving the scene tree.
func _exit_tree() -> void:
	if is_instance_valid(Events) and Events.held_item_changed.is_connected(_on_held_item_changed):
		Events.held_item_changed.disconnect(_on_held_item_changed)


## Physics frame update managing throttled obstacle and ledge scanning.
## [param delta] Elapsed physics frame delta in seconds.
func _physics_process(delta: float) -> void:
	if (
		auto_scan
		and not is_holding_item
		and is_instance_valid(player_body)
		and is_instance_valid(camera)
	):
		if not is_vaulting:
			_scan_timer += delta
			if _scan_timer >= scan_interval:
				process_vault_scan(max_reach)


## Handles held item status changes, resetting and silencing prompt if held.
## [param is_holding] True if an object is actively carried.
func _on_held_item_changed(is_holding: bool) -> void:
	print("VaultController: _on_held_item_changed() called -> ", is_holding)
	is_holding_item = is_holding
	if is_holding:
		can_vault_current_ledge = false
		_emit_vault_prompt(false, Vector3.ZERO)


# --------------------------------------
# CORE PROCESS LOGIC
# --------------------------------------


## Emits [signal Events.vault_prompt_updated] only when prompt state or ledge position changes.
## [param is_available] True if a vaultable ledge is currently available.
## [param edge_pos] World-space coordinate of the ledge edge.
func _emit_vault_prompt(is_available: bool, edge_pos: Vector3) -> void:
	var availability_changed: bool = is_available != _last_prompt_available
	var pos_changed: bool = (
		is_available
		and edge_pos.distance_squared_to(_last_prompt_pos) > PROMPT_POS_CHANGE_EPSILON_SQ
	)
	if not availability_changed and not pos_changed:
		return

	_last_prompt_available = is_available
	_last_prompt_pos = edge_pos if is_available else Vector3.ZERO
	if is_instance_valid(Events):
		Events.vault_prompt_updated.emit(is_available, _last_prompt_pos)


## Executes a single scan raycast using cached mask and exclusion list.
## [param space_state] Active 3D physics direct space state.
## [param origin] Ray start position in world space.
## [param target] Ray end position in world space.
## [return] Hit dictionary returned by [method Utilities.raycast_3d].
func _cast_scan_ray(
	space_state: PhysicsDirectSpaceState3D, origin: Vector3, target: Vector3
) -> Dictionary:
	return Utilities.raycast_3d(space_state, origin, target, SCAN_COLLISION_MASK, _exclude_rids)


## Returns the current engine physics frame index.
## [return] Active physics frame counter from [method Engine.get_physics_frames].
func _get_physics_frame() -> int:
	return Engine.get_physics_frames()


## Casts rays using [method Utilities.raycast_3d] to identify ledge geometry.
## [param reach_limit] Maximum reach distance in meters.
## [param force] Bypasses same-frame scan deduplication when true.
func process_vault_scan(reach_limit: float = 2.1, force: bool = false) -> void:
	var current_physics_frame: int = _get_physics_frame()
	if (
		not force
		and current_physics_frame == _last_scan_physics_frame
		and is_equal_approx(reach_limit, _last_scan_reach_limit)
	):
		return

	_last_scan_physics_frame = current_physics_frame
	_last_scan_reach_limit = reach_limit
	_scan_timer = 0.0
	can_vault_current_ledge = false

	if is_vaulting or is_holding_item:
		_emit_vault_prompt(false, Vector3.ZERO)
		return

	if not is_instance_valid(player_body) or not is_instance_valid(camera):
		_emit_vault_prompt(false, Vector3.ZERO)
		return

	var world_3d: World3D = player_body.get_world_3d()
	if not is_instance_valid(world_3d):
		return

	var space_state: PhysicsDirectSpaceState3D = world_3d.direct_space_state
	if not space_state:
		return

	var body_rid: RID = player_body.get_rid()
	if _exclude_rids.size() != 1 or _exclude_rids[0] != body_rid:
		_exclude_rids.clear()
		_exclude_rids.append(body_rid)

	var forward_dir: Vector3 = -camera.global_transform.basis.z
	forward_dir.y = 0.0
	forward_dir = forward_dir.normalized()

	# 1. FORWARD CAST (Multi-Height Wall Check against Layer 1 Environment and Layer 3 Interactive)
	var forward_result: Dictionary = {}

	for height_offset: float in FORWARD_SCAN_HEIGHTS:
		var detect_start: Vector3 = player_body.global_position + Vector3(0.0, height_offset, 0.0)
		var detect_end: Vector3 = detect_start + (forward_dir * 1.2)

		var hit: Dictionary = _cast_scan_ray(space_state, detect_start, detect_end)
		if not hit.is_empty():
			var hit_collider: Object = hit.get("collider")
			if _is_airborne_or_invalid_target(hit_collider):
				_emit_vault_prompt(false, Vector3.ZERO)
				return

			var hit_norm: Vector3 = hit.get("normal", Vector3.ZERO)
			if absf(hit_norm.y) <= 0.2:
				forward_result = hit
				break

	if forward_result.is_empty():
		_emit_vault_prompt(false, Vector3.ZERO)
		return

	var highest_hit: Vector3 = forward_result.get("position", Vector3.ZERO)
	var hit_normal: Vector3 = forward_result.get("normal", Vector3.ZERO)

	# 2. DOWNWARD CAST (Find Ledge Top)
	var down_result: Dictionary = {}
	for offset: float in DOWNWARD_SCAN_OFFSETS:
		var down_start: Vector3 = highest_hit - (hit_normal * offset)
		down_start.y = player_body.global_position.y + reach_limit
		var down_end: Vector3 = down_start + Vector3(0.0, -reach_limit - 0.5, 0.0)

		var candidate: Dictionary = _cast_scan_ray(space_state, down_start, down_end)
		var norm: Vector3 = candidate.get("normal", Vector3.ZERO)
		if not candidate.is_empty() and norm.y >= 0.7:
			var candidate_pos: Vector3 = candidate.get("position", Vector3.ZERO)
			var h: float = candidate_pos.y - player_body.global_position.y
			if h > max_step_height and h <= reach_limit:
				down_result = candidate
				break

	if down_result.is_empty():
		_emit_vault_prompt(false, Vector3.ZERO)
		return

	var down_collider: Object = down_result.get("collider")
	if _is_airborne_or_invalid_target(down_collider):
		_emit_vault_prompt(false, Vector3.ZERO)
		return

	var ledge_point: Vector3 = down_result.get("position", Vector3.ZERO)
	var vault_height: float = ledge_point.y - player_body.global_position.y

	# 3. CLEARANCE CAST (Headroom Check)
	var clearance_start: Vector3 = ledge_point + (forward_dir * 0.15) + Vector3(0.0, 0.05, 0.0)
	var clearance_end: Vector3 = clearance_start + Vector3(0.0, 1.64, 0.0)

	var clearance_result: Dictionary = _cast_scan_ray(space_state, clearance_start, clearance_end)
	var requires_crouch: bool = false

	if not clearance_result.is_empty():
		var hit_y: float = clearance_result.get("position", Vector3.ZERO).y
		var hit_height: float = hit_y - ledge_point.y
		if hit_height < 0.9:
			_emit_vault_prompt(false, Vector3.ZERO)
			return
		requires_crouch = true

	# SUCCESS
	can_vault_current_ledge = true
	current_ledge_point = ledge_point
	current_vault_height = vault_height
	current_vault_requires_crouch = requires_crouch

	var exact_edge: Vector3 = highest_hit
	exact_edge.y = ledge_point.y + 0.03
	exact_edge += hit_normal * 0.05
	current_ledge_edge = exact_edge

	_emit_vault_prompt(true, exact_edge)


## Verifies if a body is non-climbable or actively tumbling through the air.
## [param collider] The hit physics body or area.
## [return] True if the target should be ignored.
func _is_airborne_or_invalid_target(collider: Object) -> bool:
	if not collider is Node:
		return true

	var node: Node = collider if collider is Node else null

	if _is_collider_or_parent_in_group(node, "not_climbable"):
		return true

	if node is RigidBody3D:
		var rb: RigidBody3D = node if node is RigidBody3D else null
		if "is_held" in rb and rb.get("is_held"):
			return true
		if rb.linear_velocity.length() > 0.25:
			return true

	return false


# --------------------------------------
# VAULT EXECUTION
# --------------------------------------


## Initiates a vault sequence towards cached ledge if available.
## [param is_currently_crouching] Player's starting crouch stance flag.
## [return] True if vault execution began successfully.
func try_vault(is_currently_crouching: bool) -> bool:
	print("VaultController: try_vault() called.")
	if is_holding_item or is_vaulting:
		return false

	if (
		auto_scan
		and is_instance_valid(player_body)
		and is_instance_valid(camera)
		and _last_scan_physics_frame != _get_physics_frame()
	):
		process_vault_scan(max_reach)

	if not can_vault_current_ledge:
		return false

	can_vault_current_ledge = false

	var forward_dir: Vector3 = -camera.global_transform.basis.z
	forward_dir.y = 0.0
	forward_dir = forward_dir.normalized()

	_emit_vault_prompt(false, Vector3.ZERO)

	_perform_vault(
		current_ledge_point,
		forward_dir,
		current_vault_height,
		current_vault_requires_crouch,
		is_currently_crouching
	)

	return true


## Runs tween animations moving character body onto ledge using [method Utilities.reset_tween].
## [param target_point] Destination point coordinate on top of the ledge.
## [param forward_dir] Normalized forward movement direction vector.
## [param vault_height] Vertical distance to travel in meters.
## [param force_crouch] Mandates ending stance crouched due to low headroom.
## [param is_currently_crouching] Starting stance crouch state.
func _perform_vault(
	target_point: Vector3,
	forward_dir: Vector3,
	vault_height: float,
	force_crouch: bool,
	is_currently_crouching: bool
) -> void:
	print("VaultController: _perform_vault() called.")
	is_vaulting = true
	vault_started.emit()

	if force_crouch:
		if not is_currently_crouching:
			crouch_state_changed.emit(true)
		standing_collision.disabled = true
		crouching_collision.disabled = false

	var vault_time: float = clampf(vault_height * 0.75, 0.4, 1.5)
	var final_pos: Vector3 = target_point + (forward_dir * 0.2)

	_vault_tween = Utilities.reset_tween(self, _vault_tween)
	if not is_instance_valid(_vault_tween):
		is_vaulting = false
		return

	_vault_tween.set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	_vault_tween.set_parallel(true)

	(
		_vault_tween
		. tween_property(player_body, "global_position:y", final_pos.y + 0.1, vault_time * 0.7)
		. set_trans(Tween.TRANS_QUAD)
		. set_ease(Tween.EASE_OUT)
	)

	(
		_vault_tween
		. tween_property(player_body, "global_position", final_pos, vault_time * 0.3)
		. set_trans(Tween.TRANS_LINEAR)
		. set_delay(vault_time * 0.7)
	)

	if force_crouch:
		(
			_vault_tween
			. tween_property(head, "position:y", crouching_depth, vault_time * 0.6)
			. set_trans(Tween.TRANS_SINE)
			. set_ease(Tween.EASE_OUT)
		)

	var tilt_amount: float = deg_to_rad(5.0)
	(
		_vault_tween
		. tween_property(eyes, "rotation:z", tilt_amount, vault_time * 0.5)
		. set_trans(Tween.TRANS_SINE)
		. set_ease(Tween.EASE_IN_OUT)
	)

	_vault_tween.tween_property(eyes, "rotation:z", 0.0, vault_time * 0.5).set_delay(
		vault_time * 0.5
	)

	_vault_tween.chain().tween_callback(
		func() -> void:
			is_vaulting = false
			eyes.rotation.z = 0.0
			_ensure_player_unstuck(forward_dir)
			print("VaultController: Vault finished.")
			vault_finished.emit()
	)


## Tests motion recovery to push player clear if stuck in walls.
## [param forward_dir] Facing direction during vault traversal.
func _ensure_player_unstuck(forward_dir: Vector3) -> void:
	print("VaultController: _ensure_player_unstuck() called.")
	var params: PhysicsTestMotionParameters3D = PhysicsTestMotionParameters3D.new()
	params.from = player_body.global_transform
	params.motion = Vector3.ZERO
	params.recovery_as_collision = true

	var result: PhysicsTestMotionResult3D = PhysicsTestMotionResult3D.new()
	var is_stuck: bool = PhysicsServer3D.body_test_motion(player_body.get_rid(), params, result)

	if is_stuck:
		var push_vector: Vector3 = result.get_travel()
		if push_vector == Vector3.ZERO:
			player_body.global_position -= forward_dir * 0.5
			print("VaultController: Player stuck. Backed out.")
		else:
			player_body.global_position += push_vector
			print("VaultController: Corrected overlap by: ", push_vector)


## Checks whether collider or its parent hierarchy belongs to group.
## [param collider] Hit physics body or area.
## [param group_name] Group string identifier.
## [return] True if any node up to 4 ancestors belongs to group.
func _is_collider_or_parent_in_group(collider: Object, group_name: String) -> bool:
	if not collider is Node:
		return false

	var current_node: Node = collider if collider is Node else null
	for i: int in range(4):
		if current_node == null:
			return false
		if current_node.is_in_group(group_name):
			return true
		current_node = current_node.get_parent()

	return false
