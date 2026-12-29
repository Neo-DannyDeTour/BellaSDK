## Transient player state carryover buffer for cross-map level transitions.
##
## Stored outside [member Global.cached_data] so it survives [signal SceneTree.scene_changed]
## during atomic and threaded scene swaps, then clears immediately after restoration or failure.
class_name LevelTransitionCarryover
extends RefCounted

## True when a changelevel transition has armed carryover capture for the next swap.
var is_armed: bool = false

## True when outgoing player state has been captured and is awaiting restoration.
var has_snapshot: bool = false

## Matching [InfoLandmark] identifier linking outgoing and incoming spaces.
var landmark_name: StringName = &""

## Fallback spawn anchor identifier used when no matching [InfoLandmark] exists.
var target_spawn_anchor: StringName = &""

## Whether collected keycards in [KeycardSystem] should survive the active transition.
var preserve_keycards: bool = true

## Serialized outgoing player state (health, weapon inventory) from [method Player.get_save_data].
var player_data: Dictionary = {}

## Snapshot of keycard IDs captured from [KeycardSystem] when [member preserve_keycards] is true.
var keycards: Array[StringName] = []

## True when a matching outgoing [InfoLandmark] was found and relative offset was recorded.
var has_landmark_offset: bool = false

## Outgoing player position expressed in the outgoing [InfoLandmark]'s orthonormal local space.
var landmark_local_position: Vector3 = Vector3.ZERO

## Outgoing player yaw offset relative to the outgoing [InfoLandmark]'s yaw in radians.
var landmark_yaw_offset: float = 0.0

## True when outgoing camera pitch was captured for view-angle continuity.
var has_camera_pitch: bool = false

## Outgoing camera pitch in radians.
var camera_pitch: float = 0.0


## Arms carryover capture for an upcoming level transition.
func arm(
	p_landmark_name: StringName = &"",
	p_target_spawn_anchor: StringName = &"",
	p_preserve_keycards: bool = true,
) -> void:
	clear()
	is_armed = true
	landmark_name = p_landmark_name
	target_spawn_anchor = p_target_spawn_anchor
	preserve_keycards = p_preserve_keycards


## Returns true if carryover is armed for capture or holds a captured snapshot.
func is_active() -> bool:
	return is_armed or has_snapshot


## Returns true when [KeycardSystem] should keep cards across [signal SceneTree.scene_changed].
func should_preserve_keycards() -> bool:
	return is_active() and preserve_keycards


## Clears all armed parameters and captured snapshot data.
func clear() -> void:
	is_armed = false
	has_snapshot = false
	landmark_name = &""
	target_spawn_anchor = &""
	preserve_keycards = true
	player_data.clear()
	keycards.clear()
	has_landmark_offset = false
	landmark_local_position = Vector3.ZERO
	landmark_yaw_offset = 0.0
	has_camera_pitch = false
	camera_pitch = 0.0


## Computes player position and yaw offset relative to [param landmark_transform].
static func compute_landmark_offset(
	player_transform: Transform3D,
	landmark_transform: Transform3D,
) -> Dictionary:
	var ortho_basis: Basis = landmark_transform.basis.orthonormalized()
	var delta_world: Vector3 = player_transform.origin - landmark_transform.origin
	var local_pos: Vector3 = ortho_basis.inverse() * delta_world
	var player_yaw: float = player_transform.basis.orthonormalized().get_euler().y
	var landmark_yaw: float = ortho_basis.get_euler().y
	var yaw_offset: float = wrapf(player_yaw - landmark_yaw, -PI, PI)
	return {
		"local_position": local_pos,
		"yaw_offset": yaw_offset,
	}


## Reconstructs a world [Transform3D] from [param target_landmark_transform] and relative offset.
static func apply_landmark_offset(
	target_landmark_transform: Transform3D,
	local_position: Vector3,
	yaw_offset: float,
) -> Transform3D:
	var ortho_basis: Basis = target_landmark_transform.basis.orthonormalized()
	var world_pos: Vector3 = target_landmark_transform.origin + (ortho_basis * local_position)
	var target_yaw: float = wrapf(ortho_basis.get_euler().y + yaw_offset, -PI, PI)
	var world_basis: Basis = Basis.from_euler(Vector3(0.0, target_yaw, 0.0))
	return Transform3D(world_basis, world_pos)


## Captures outgoing player state, keycards, and landmark offset from [param outgoing_scene].
func capture_from_scene(outgoing_scene: Node) -> bool:
	if not is_armed:
		return false

	has_snapshot = false
	player_data.clear()
	keycards.clear()
	has_landmark_offset = false
	landmark_local_position = Vector3.ZERO
	landmark_yaw_offset = 0.0
	has_camera_pitch = false
	camera_pitch = 0.0

	if not is_instance_valid(outgoing_scene):
		return false

	var player: Node3D = _find_player_in_scene(outgoing_scene)
	if not is_instance_valid(player):
		return false

	if player.has_method(&"get_save_data"):
		var raw_data: Variant = player.call(&"get_save_data")
		if raw_data is Dictionary:
			player_data = (raw_data as Dictionary).duplicate(true)

	if player_data.has("head_rot_x"):
		var raw_pitch: Variant = player_data.get("head_rot_x")
		if raw_pitch is float:
			camera_pitch = raw_pitch as float
			has_camera_pitch = true
		elif raw_pitch is int:
			camera_pitch = float(raw_pitch as int)
			has_camera_pitch = true

	if landmark_name != &"":
		var outgoing_landmark: InfoLandmark = InfoLandmark.find_in_scene(
			outgoing_scene, landmark_name
		)
		if is_instance_valid(outgoing_landmark):
			var offset: Dictionary = compute_landmark_offset(
				player.global_transform, outgoing_landmark.global_transform
			)
			var raw_local: Variant = offset.get("local_position", Vector3.ZERO)
			var raw_yaw: Variant = offset.get("yaw_offset", 0.0)
			if raw_local is Vector3:
				landmark_local_position = raw_local as Vector3
			if raw_yaw is float:
				landmark_yaw_offset = raw_yaw as float
			has_landmark_offset = true

	if preserve_keycards and is_instance_valid(KeycardSystem):
		keycards = KeycardSystem.get_cards()

	has_snapshot = true
	return true


## Restores captured player loadout, keycards, and spawn transform onto [param incoming_scene].
func apply_to_scene(
	incoming_scene: Node,
	partition_mgr: WorldPartitionManager = null,
) -> bool:
	if not has_snapshot or not is_instance_valid(incoming_scene):
		return false

	if preserve_keycards and is_instance_valid(KeycardSystem):
		KeycardSystem.restore_cards(keycards)

	var player: Node3D = _find_player_in_scene(incoming_scene)
	if not is_instance_valid(player):
		return false

	if player.has_method(&"load_save_data"):
		if player is Player:
			(player as Player).load_save_data(player_data, false)
		else:
			player.call(&"load_save_data", player_data)

	_apply_spawn_transform(incoming_scene, player, partition_mgr)
	return true


## Applies matching [InfoLandmark] offset, fallback [member target_spawn_anchor], or leaves default.
func _apply_spawn_transform(
	incoming_scene: Node,
	player: Node3D,
	partition_mgr: WorldPartitionManager = null,
) -> void:
	if has_landmark_offset and landmark_name != &"":
		var incoming_landmark: InfoLandmark = InfoLandmark.find_in_scene(
			incoming_scene, landmark_name
		)
		if is_instance_valid(incoming_landmark):
			var target_xform: Transform3D = apply_landmark_offset(
				incoming_landmark.global_transform,
				landmark_local_position,
				landmark_yaw_offset,
			)
			player.global_transform = target_xform
			if player is CharacterBody3D:
				(player as CharacterBody3D).velocity = Vector3.ZERO
			_sync_camera_orientation(player, target_xform.basis.get_euler().y)
			return

	if target_spawn_anchor != &"":
		if (
			is_instance_valid(partition_mgr)
			and is_instance_valid(partition_mgr.manifest)
			and partition_mgr.manifest.has_anchor(target_spawn_anchor)
		):
			var anchor_xform: Transform3D = partition_mgr.manifest.get_anchor(target_spawn_anchor)
			player.global_transform = anchor_xform
			if player is CharacterBody3D:
				(player as CharacterBody3D).velocity = Vector3.ZERO
			_sync_camera_orientation(player, anchor_xform.basis.get_euler().y)
			return

		var anchor_node: Node3D = (
			incoming_scene.find_child(String(target_spawn_anchor), true, false) as Node3D
		)
		if is_instance_valid(anchor_node):
			player.global_transform = anchor_node.global_transform
			if player is CharacterBody3D:
				(player as CharacterBody3D).velocity = Vector3.ZERO
			_sync_camera_orientation(player, anchor_node.global_transform.basis.get_euler().y)
			return


## Aligns the incoming player's [CameraController] yaw and preserved pitch if available.
func _sync_camera_orientation(player: Node3D, target_yaw: float) -> void:
	if not (player is Player):
		return
	var typed_player: Player = player as Player
	if not is_instance_valid(typed_player.camera_controller):
		return
	var pitch: float = (
		camera_pitch if has_camera_pitch else typed_player.camera_controller.global_rotation.x
	)
	typed_player.camera_controller.global_rotation = Vector3(pitch, target_yaw, 0.0)


## Finds the active [Player] (or named Player [Node3D]) scoped to [param scene_root].
static func _find_player_in_scene(scene_root: Node) -> Node3D:
	if not is_instance_valid(scene_root):
		return null
	if scene_root is Player:
		return scene_root as Node3D
	var direct: Node = scene_root.find_child("Player", true, false)
	if direct is Node3D:
		return direct as Node3D
	var found_player: Node = NodeQuery.find_first_child_of_type(scene_root, Player)
	if found_player is Node3D:
		return found_player as Node3D
	return null
