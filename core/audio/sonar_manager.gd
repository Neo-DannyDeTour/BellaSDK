## Manages spatial navigation sonar pings and categorized audio cues for accessibility.
#class_name SonarManager
extends Node

## Emitted when a sonar scan finishes scanning the surroundings with target count.
signal on_scan_completed(targets_found: int)

## Maximum concurrent [AudioStreamPlayer3D] pooled for echo playback.
const MAX_AUDIO_PLAYERS: int = 16

## Dedicated audio bus name for accessibility sound effects.
const SFX_BUS_NAME: StringName = &"AccesibilitySFX"

## Minimum spatial distance squared (1.0m) to filter duplicate level instances.
const SPATIAL_DEDUPLICATION_THRESHOLD_SQ: float = 1.0

## Optional external audio paths for sonar ping and echo cues.
const PING_EMITTER_SFX_PATH: String = "res://assets/sounds/ping_emitter_sound.mp3"
const INTERACTABLE_ECHO_SFX_PATH: String = "res://assets/sounds/echo_sound.mp3"
const WAYPOINT_ECHO_SFX_PATH: String = "res://assets/sounds/waypoint_sound.mp3"
const HAZARD_ECHO_SFX_PATH: String = "res://assets/sounds/watch_out_hazard_sound.mp3"

@export_category("Sonar Audio Streams")
## Sound played centered on the player when triggering a ping scan.
@export var ping_emitter_sound: AudioStream

## Audio stream used for interactable physical objects.
@export var interactable_echo_sound: AudioStream

## Audio stream used for navigational waypoints and exit routes.
@export var waypoint_echo_sound: AudioStream

## Audio stream used for environmental hazards, enemies, or drop-offs.
@export var hazard_echo_sound: AudioStream

@export_category("Sonar Tuning")
## Maximum scan radius in meters.
@export var scan_radius: float = 25.0

## Speed of virtual sound wave in meters per second for staggered playback.
@export var wave_speed: float = 40.0

## Minimum time in seconds between consecutive echoes to prevent audio clutter.
@export var min_cue_separation: float = 0.05

## Maximum number of targets audible in a single scan.
@export var max_audible_targets: int = 8

## Collision mask used for physics raycast occlusion detection.
@export_flags_3d_physics var occlusion_collision_mask: int = CollisionLayers.MASK_ENVIRONMENT

## Dedicated [AudioStreamPlayer] for the outgoing local ping chime.
var _local_ping_player: AudioStreamPlayer = null

## Incremental ID tracking active sweeps to cancel stale timers on rapid pings.
var _current_sweep_id: int = 0


## Initializes audio player pool and connects to global event dispatcher.
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	print("SonarManager: Initializing spatial audio pool.")
	_resolve_optional_audio_streams()
	_setup_audio_nodes()

	if not Events.sonar_ping_requested.is_connected(trigger_sonar):
		Events.sonar_ping_requested.connect(trigger_sonar)
		print("SonarManager: Hooked to Events.sonar_ping_requested.")


## Disconnects global event bus listeners when leaving the scene tree.
func _exit_tree() -> void:
	if Events.sonar_ping_requested.is_connected(trigger_sonar):
		Events.sonar_ping_requested.disconnect(trigger_sonar)


## Populates optional sonar audio streams via [AssetResolver] when unset.
func _resolve_optional_audio_streams() -> void:
	if ping_emitter_sound == null:
		ping_emitter_sound = AssetResolver.get_audio(PING_EMITTER_SFX_PATH, &"sonar_audio")
	if interactable_echo_sound == null:
		interactable_echo_sound = AssetResolver.get_audio(
			INTERACTABLE_ECHO_SFX_PATH, &"sonar_audio"
		)
	if waypoint_echo_sound == null:
		waypoint_echo_sound = AssetResolver.get_audio(WAYPOINT_ECHO_SFX_PATH, &"sonar_audio")
	if hazard_echo_sound == null:
		hazard_echo_sound = AssetResolver.get_audio(HAZARD_ECHO_SFX_PATH, &"sonar_audio")


## Executes active sonar sweep centered on origin node using [method Utilities.delay_call].
func trigger_sonar(origin_node: Node3D) -> void:
	if not is_instance_valid(origin_node):
		print("SonarManager: Invalid origin node passed to trigger_sonar.")
		return

	_current_sweep_id += 1
	var active_sweep_id: int = _current_sweep_id

	print("SonarManager: Ping triggered at: ", origin_node.global_position)
	if is_instance_valid(_local_ping_player) and _local_ping_player.stream != null:
		_local_ping_player.play()

	var target_viewport: Viewport = origin_node.get_viewport()
	var origin_pos: Vector3 = origin_node.global_position
	var forward_dir: Vector3 = -origin_node.global_transform.basis.z.normalized()
	var space_state: PhysicsDirectSpaceState3D = origin_node.get_world_3d().direct_space_state

	var query_groups: Array[StringName] = [
		&"hazard", &"waypoint", &"interactables", &"interactable", &"props"
	]

	if not is_inside_tree():
		return
	var tree: SceneTree = get_tree()
	if tree == null:
		return

	var candidate_nodes: Array[Node3D] = AudioTargetScanner.collect_targets(
		tree, origin_node, target_viewport, query_groups, 0.0, Callable(), false
	)

	var scan_radius_sq: float = scan_radius * scan_radius
	var use_spatial_dedup: bool = SPATIAL_DEDUPLICATION_THRESHOLD_SQ > 0.0
	var cell_size: float = sqrt(SPATIAL_DEDUPLICATION_THRESHOLD_SQ) if use_spatial_dedup else 1.0
	var spatial_hash: Dictionary[Vector3i, Array] = {}
	var targets_to_ping: Array[Dictionary] = []
	for target_3d: Node3D in candidate_nodes:
		var target_pos: Vector3 = target_3d.global_position
		var dist_sq: float = origin_pos.distance_squared_to(target_pos)
		if dist_sq > scan_radius_sq:
			continue
		if use_spatial_dedup:
			var base_cell: Vector3i = Vector3i(
				int(floorf(target_pos.x / cell_size)),
				int(floorf(target_pos.y / cell_size)),
				int(floorf(target_pos.z / cell_size))
			)
			var is_dup: bool = false
			for dx: int in range(-1, 2):
				for dy: int in range(-1, 2):
					for dz: int in range(-1, 2):
						var ncell: Vector3i = Vector3i(
							base_cell.x + dx, base_cell.y + dy, base_cell.z + dz
						)
						if not spatial_hash.has(ncell):
							continue
						var bucket: Array = spatial_hash[ncell]
						for seen_item: Variant in bucket:
							if (
								seen_item is Vector3
								and (
									(seen_item as Vector3).distance_squared_to(target_pos)
									< SPATIAL_DEDUPLICATION_THRESHOLD_SQ
								)
							):
								is_dup = true
								break
						if is_dup:
							break
					if is_dup:
						break
				if is_dup:
					break
			if is_dup:
				continue
			if spatial_hash.has(base_cell):
				(spatial_hash[base_cell] as Array).append(target_pos)
			else:
				spatial_hash[base_cell] = [target_pos]
		var priority: int = _get_target_priority(target_3d)
		(
			targets_to_ping
			. append(
				{
					"node": target_3d,
					"distance_sq": dist_sq,
					"priority": priority,
				}
			)
		)

	targets_to_ping.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			var raw_pri_a: Variant = a.get("priority", 0)
			var raw_pri_b: Variant = b.get("priority", 0)
			var pri_a: int = raw_pri_a if raw_pri_a is int else 0
			var pri_b: int = raw_pri_b if raw_pri_b is int else 0
			if pri_a != pri_b:
				return pri_a < pri_b
			var raw_dist_a: Variant = a.get("distance_sq", 0.0)
			var raw_dist_b: Variant = b.get("distance_sq", 0.0)
			var dist_a: float = raw_dist_a if raw_dist_a is float else 0.0
			var dist_b: float = raw_dist_b if raw_dist_b is float else 0.0
			return dist_a < dist_b
	)

	if max_audible_targets <= 0:
		targets_to_ping.clear()
	elif targets_to_ping.size() > max_audible_targets:
		targets_to_ping = targets_to_ping.slice(0, max_audible_targets)

	targets_to_ping.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			var raw_dist_a: Variant = a.get("distance_sq", 0.0)
			var raw_dist_b: Variant = b.get("distance_sq", 0.0)
			var dist_a: float = raw_dist_a if raw_dist_a is float else 0.0
			var dist_b: float = raw_dist_b if raw_dist_b is float else 0.0
			return dist_a < dist_b
	)

	var last_scheduled_time: float = 0.0
	for target_data: Dictionary in targets_to_ping:
		var raw_node: Variant = target_data.get("node")
		var target_node: Node3D = raw_node as Node3D if raw_node is Node3D else null
		var raw_dist_sq: Variant = target_data.get("distance_sq", 0.0)
		var dist_sq: float = raw_dist_sq if raw_dist_sq is float else 0.0
		var distance: float = sqrt(dist_sq)
		var is_occluded: bool = (
			_check_occlusion(space_state, origin_pos, target_node)
			if is_instance_valid(target_node)
			else false
		)
		var natural_delay: float = distance / wave_speed
		var scheduled_delay: float = maxf(natural_delay, last_scheduled_time + min_cue_separation)
		last_scheduled_time = scheduled_delay

		Utilities.delay_call(
			self,
			scheduled_delay,
			_play_target_echo.bind(
				active_sweep_id, origin_pos, forward_dir, target_node, is_occluded
			)
		)

	print("SonarManager: Sonar sweep completed with %d targets." % targets_to_ping.size())
	on_scan_completed.emit(targets_to_ping.size())


## Checks whether any ancestor of [param node] exists in [param target_map].
func _has_ancestor_in_targets(node: Node, target_map: Dictionary[int, Node3D]) -> bool:
	var parent: Node = node.get_parent()
	while is_instance_valid(parent):
		if target_map.has(parent.get_instance_id()):
			return true
		parent = parent.get_parent()
	return false


## Maps a 3D world position to its integer spatial hash grid cell.
func _get_spatial_cell(pos: Vector3, cell_size: float) -> Vector3i:
	return Vector3i(
		int(floorf(pos.x / cell_size)),
		int(floorf(pos.y / cell_size)),
		int(floorf(pos.z / cell_size))
	)


## Checks the 27 neighboring spatial hash cells for an exact squared-distance duplicate.
func _is_spatial_duplicate(
	pos: Vector3, spatial_hash: Dictionary[Vector3i, Array], cell_size: float, threshold_sq: float
) -> bool:
	var base_cell: Vector3i = _get_spatial_cell(pos, cell_size)
	for dx: int in range(-1, 2):
		for dy: int in range(-1, 2):
			for dz: int in range(-1, 2):
				var neighbor_cell: Vector3i = Vector3i(
					base_cell.x + dx, base_cell.y + dy, base_cell.z + dz
				)
				if not spatial_hash.has(neighbor_cell):
					continue
				var bucket: Array = spatial_hash[neighbor_cell]
				for seen_item: Variant in bucket:
					if seen_item is Vector3:
						var seen_pos: Vector3 = seen_item
						if seen_pos.distance_squared_to(pos) < threshold_sq:
							return true
	return false


## Inserts a 3D world position into its corresponding spatial hash bucket.
func _insert_spatial_position(
	pos: Vector3, spatial_hash: Dictionary[Vector3i, Array], cell_size: float
) -> void:
	var cell: Vector3i = _get_spatial_cell(pos, cell_size)
	if spatial_hash.has(cell):
		var bucket: Array = spatial_hash[cell]
		bucket.append(pos)
	else:
		spatial_hash[cell] = [pos]


## Configures local ping player and resolves accessibility audio bus routing.
func _setup_audio_nodes() -> void:
	print("SonarManager: Configuring audio bus routing.")
	var resolved_bus: StringName = SFX_BUS_NAME
	if AudioServer.get_bus_index(resolved_bus) == -1:
		resolved_bus = &"AccessibilitySFX"
		if AudioServer.get_bus_index(resolved_bus) == -1:
			resolved_bus = &"Master"

	_local_ping_player = AudioPool.get_pooled_player_2d()
	if is_instance_valid(_local_ping_player):
		_local_ping_player.bus = resolved_bus
		if ping_emitter_sound != null:
			_local_ping_player.stream = ping_emitter_sound


## Calculates integer priority rank for audio filtering.
func _get_target_priority(target_node: Node3D) -> int:
	if target_node.is_in_group(&"hazard"):
		return 0
	if target_node.is_in_group(&"waypoint"):
		return 1
	return 2


## Casts physics ray using [method Utilities.raycast_3d] to verify line of sight.
func _check_occlusion(
	space_state: PhysicsDirectSpaceState3D, origin_pos: Vector3, target_node: Node3D
) -> bool:
	var exclude: Array[RID] = []
	if target_node is CollisionObject3D:
		var target_col: CollisionObject3D = target_node
		exclude.append(target_col.get_rid())

	var result: Dictionary = Utilities.raycast_3d(
		space_state, origin_pos, target_node.global_position, occlusion_collision_mask, exclude
	)
	return not result.is_empty()


## Resolves audio stream based on group membership.
func _resolve_target_stream(target_node: Node3D) -> AudioStream:
	if target_node.is_in_group(&"hazard") and hazard_echo_sound != null:
		return hazard_echo_sound
	if target_node.is_in_group(&"waypoint") and waypoint_echo_sound != null:
		return waypoint_echo_sound
	return interactable_echo_sound


## Plays spatialized 3D echo at target location via [AudioPool].
func _play_target_echo(
	sweep_id: int, player_pos: Vector3, forward_dir: Vector3, target_node: Node3D, is_occluded: bool
) -> void:
	if sweep_id != _current_sweep_id:
		return

	if not is_instance_valid(target_node):
		return

	var stream_to_play: AudioStream = _resolve_target_stream(target_node)
	if stream_to_play == null:
		return

	var resolved_bus: StringName = SFX_BUS_NAME
	if AudioServer.get_bus_index(resolved_bus) == -1:
		resolved_bus = &"AccessibilitySFX"
		if AudioServer.get_bus_index(resolved_bus) == -1:
			resolved_bus = &"Master"

	var player_3d: AudioStreamPlayer3D = AudioPool.play_sfx_3d(
		stream_to_play, target_node.global_position, resolved_bus
	)
	if not is_instance_valid(player_3d):
		return

	player_3d.max_distance = scan_radius
	player_3d.attenuation_model = (AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE)
	player_3d.unit_size = 3.0

	var height_diff: float = target_node.global_position.y - player_pos.y
	var elevation_factor: float = clampf(height_diff / 4.0, -0.3, 0.3)
	var final_pitch: float = 1.0 + elevation_factor
	var final_volume_db: float = 0.0

	var to_target: Vector3 = (target_node.global_position - player_pos).normalized()
	var dot: float = forward_dir.dot(to_target)
	if dot < 0.0:
		final_pitch *= lerpf(0.85, 1.0, dot + 1.0)
		final_volume_db -= lerpf(4.0, 0.0, dot + 1.0)

	if is_occluded:
		final_volume_db -= 6.0
		final_pitch *= 0.8

	player_3d.pitch_scale = clampf(final_pitch, 0.5, 2.0)
	player_3d.volume_db = final_volume_db

	print(
		"SonarManager: Echoing ",
		target_node.name,
		" | Pitch: ",
		player_3d.pitch_scale,
		" | Vol: ",
		player_3d.volume_db,
		"dB | Occluded: ",
		is_occluded
	)
