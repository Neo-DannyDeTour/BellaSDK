## Shared base state for wolf wall traversal mechanics (wall climbing and wall running).
class_name WolfWallTraversalState
extends PlayerState

## Group tag identifying geometry permissible for wolf wall traversal.
const GROUP_WOLF_CLIMBABLE: StringName = &"wolf_climbable"

## Maximum forward raycast reach in meters for surface-to-surface jump transfers.
const SURFACE_TRANSFER_REACH: float = 18.0

## Launch speed in meters per second when leaping toward another climbable surface.
const SURFACE_TRANSFER_SPEED: float = 22.0

## Grace duration in seconds before losing wall contact ejects the player into air.
const WALL_LOST_GRACE_DURATION: float = 0.15

## Reference to the active [WolfClimbSurface] being traversed.
var active_surface: WolfClimbSurface = null

## Grace timer preventing instant ejection when wall contact drops.
var _wall_lost_time: float = 0.0

## Reusable transition payload dictionary to avoid heap allocations.
var _transition_msg: Dictionary = {}

## Reusable RID array for forward surface transfer raycasts.
var _transfer_exclude_rids: Array[RID] = []

## Reusable raycast query parameters for wall-snapping checks.
var _snap_query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()

## Reusable RID exclusion array for wall-snapping raycasts.
var _snap_exclude_rids: Array[RID] = []


## Extracts an optional [WolfClimbSurface] reference from a transition message.
func _extract_climb_surface(msg: Dictionary) -> WolfClimbSurface:
	var raw_surface: Variant = msg.get(&"climb_surface", null)
	if raw_surface is WolfClimbSurface:
		return raw_surface
	return null


## Updates wall-lost grace timer and returns true when [constant WALL_LOST_GRACE_DURATION] passes.
func _update_wall_lost_time(p: CharacterBody3D, delta: float) -> bool:
	if p.is_on_wall():
		_wall_lost_time = 0.0
	else:
		_wall_lost_time += delta
	return _wall_lost_time > WALL_LOST_GRACE_DURATION


## Snaps player flush against wall to eliminate air gaps.
func _snap_to_wall(p: Player, norm: Vector3, log_prefix: String = "WolfWallTraversalState") -> void:
	print(log_prefix, ": Snapping player flush to wall surface.")
	var space: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
	var start_pos: Vector3 = p.global_position + Vector3.UP * 0.5
	var end_pos: Vector3 = start_pos - norm * 1.5
	_snap_exclude_rids.clear()
	_snap_exclude_rids.append(p.get_rid())
	_snap_query.from = start_pos
	_snap_query.to = end_pos
	_snap_query.exclude = _snap_exclude_rids
	var hit: Dictionary = space.intersect_ray(_snap_query)
	if not hit.is_empty():
		var hit_pos: Vector3 = hit.get("position", Vector3.ZERO)
		p.global_position.x = hit_pos.x + norm.x * 0.45
		p.global_position.z = hit_pos.z + norm.z * 0.45


## Raycasts along camera look vector and leaps toward another climbable surface if found.
func _try_surface_transfer_jump(
	p: Player,
	active_wall_normal: Vector3,
	log_prefix: String = "WolfWallTraversalState",
) -> bool:
	if not is_instance_valid(p.camera_controller):
		return false

	var cam_ctrl: CameraController = p.camera_controller
	var start_pos: Vector3 = (
		cam_ctrl.camera.global_position
		if is_instance_valid(cam_ctrl.camera)
		else p.global_position + Vector3(0.0, 1.5, 0.0)
	)
	var look_dir: Vector3 = cam_ctrl.get_camera_look_dir().normalized()
	var end_pos: Vector3 = start_pos + (look_dir * SURFACE_TRANSFER_REACH)

	_transfer_exclude_rids.clear()
	_transfer_exclude_rids.append(p.get_rid())
	if is_instance_valid(active_surface):
		_transfer_exclude_rids.append(active_surface.get_rid())

	var space: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
	var mask: int = CollisionLayers.MASK_ENVIRONMENT | CollisionLayers.MASK_INTERACTIVE
	var hit: Dictionary = NodeQuery.cast_ray(
		space, start_pos, end_pos, mask, _transfer_exclude_rids
	)
	if hit.is_empty():
		return false

	var collider: Object = hit.get("collider")
	var col_node: Node = collider as Node
	if not is_instance_valid(col_node) or not _is_climbable_node(col_node):
		return false

	print(log_prefix, ": Surface-to-surface transfer jump to ", col_node.name)
	if is_instance_valid(active_surface):
		active_surface.set_dismount_cooldown(p, 600)

	var hit_pos: Vector3 = hit.get("position", end_pos)
	p.global_position += active_wall_normal * 0.35
	var to_target: Vector3 = hit_pos - p.global_position
	var dist: float = maxf(to_target.length(), 1.0)
	var flight_time: float = clampf(dist / SURFACE_TRANSFER_SPEED, 0.15, 0.85)
	var launch_vel: Vector3 = to_target / flight_time
	launch_vel.y += 0.5 * 9.8 * flight_time
	p.velocity = launch_vel

	_transition_msg.clear()
	_transition_msg[&"jump"] = true
	_transition_msg[&"wall_jump_launch"] = true
	_transition_msg[&"launch_duration"] = flight_time
	state_machine.transition_to(&"Air", _transition_msg)
	return true


## Checks whether [param node] or its ancestors belong to [constant GROUP_WOLF_CLIMBABLE].
func _is_climbable_node(node: Node) -> bool:
	var curr: Node = node
	while is_instance_valid(curr):
		if curr.is_in_group(GROUP_WOLF_CLIMBABLE):
			return true
		curr = curr.get_parent()
	return false
