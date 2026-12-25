## Zero-allocation audio stream player pool manager for 60 FPS runtime stability.
# class_name AudioPool
extends Node

## Emitted when a busy pooled player is stopped and reclaimed on pool wraparound.
signal player_reclaimed(player: Node)

## Default pool capacity for pre-allocated 2D audio stream players.
const POOL_SIZE_2D: int = 16
## Default pool capacity for pre-allocated 3D audio stream players.
const POOL_SIZE_3D: int = 32
## Default bus assigned to reset pooled audio players.
const DEFAULT_BUS: StringName = &"SFX"
## Default pitch scale restored on every acquired audio player.
const DEFAULT_PITCH_SCALE: float = 1.0
## Default volume in decibels restored on every acquired audio player.
const DEFAULT_VOLUME_DB: float = 0.0
## Default 3D maximum attenuation distance (0.0 = unlimited).
const DEFAULT_MAX_DISTANCE: float = 0.0
## Default 3D unit size restored on every acquired 3D audio player.
const DEFAULT_UNIT_SIZE: float = 10.0

## Pool containing pre-allocated [AudioStreamPlayer] nodes for 2D SFX.
var _pool_2d: Array[AudioStreamPlayer] = []
## Pool containing pre-allocated [AudioStreamPlayer3D] nodes for 3D spatial SFX.
var _pool_3d: Array[AudioStreamPlayer3D] = []

## Index pointer tracking the next circular slot in the 2D pool.
var _index_2d: int = 0
## Index pointer tracking the next circular slot in the 3D pool.
var _index_3d: int = 0

## Registry mapping played audio stream paths to localized closed-caption metadata.
var caption_registry: AudioCaptionRegistry = AudioCaptionRegistry.get_default()


## Lifecycle constructor initializing baseline audio pool state.
func _init() -> void:
	print("[AudioPool] _init() called.")


## Pre-allocates audio player instances and binds global event listeners.
func _ready() -> void:
	print("[AudioPool] Initializing audio pool and binding events...")
	_ensure_pools_allocated()
	_connect_event_bus()
	var tree: SceneTree = get_tree()
	if is_instance_valid(tree):
		Utilities.safe_connect(tree.scene_changed, _on_scene_changed)


## Disconnects global event bus and [SceneTree] listeners when leaving the scene tree.
func _exit_tree() -> void:
	if Events.sfx_3d_requested.is_connected(_on_sfx_3d_requested):
		Events.sfx_3d_requested.disconnect(_on_sfx_3d_requested)
	var tree: SceneTree = get_tree()
	if is_instance_valid(tree) and tree.scene_changed.is_connected(_on_scene_changed):
		tree.scene_changed.disconnect(_on_scene_changed)


## Stops all pooled 2D and 3D audio players without reallocating the pool.
func stop_all() -> void:
	for player_2d: AudioStreamPlayer in _pool_2d:
		if is_instance_valid(player_2d):
			player_2d.stop()
	for player_3d: AudioStreamPlayer3D in _pool_3d:
		if is_instance_valid(player_3d):
			player_3d.stop()
	_index_2d = 0
	_index_3d = 0


## Stops all pooled audio players when the [SceneTree] transitions to a new scene.
func _on_scene_changed() -> void:
	print("[AudioPool] Scene changed, stopping all pooled audio players.")
	stop_all()


## Binds listeners to the global event bus.
func _connect_event_bus() -> void:
	print("[AudioPool] Checking for global event bus...")
	if not Events.sfx_3d_requested.is_connected(_on_sfx_3d_requested):
		Events.sfx_3d_requested.connect(_on_sfx_3d_requested)
	print("[AudioPool] Event bus signals connected successfully.")


## Handles 3D sound effect requests from [signal Events.sfx_3d_requested].
func _on_sfx_3d_requested(
	stream: AudioStream, global_pos: Vector3, bus: StringName = &"SFX"
) -> void:
	play_sfx_3d(stream, global_pos, bus)


## Allocates and instantiates audio nodes if not yet populated.
func _ensure_pools_allocated() -> void:
	if _pool_2d.is_empty():
		for i: int in range(POOL_SIZE_2D):
			var player_2d: AudioStreamPlayer = AudioStreamPlayer.new()
			player_2d.name = "AudioPool2D_%d" % i
			player_2d.bus = &"SFX"
			add_child(player_2d)
			_pool_2d.append(player_2d)

	if _pool_3d.is_empty():
		for j: int in range(POOL_SIZE_3D):
			var player_3d: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
			player_3d.name = "AudioPool3D_%d" % j
			player_3d.bus = &"SFX"
			add_child(player_3d)
			_pool_3d.append(player_3d)


## Plays a 2D sound effect using a recycled pooled player.
func play_sfx_2d(stream: AudioStream, bus: StringName = &"SFX") -> AudioStreamPlayer:
	_ensure_pools_allocated()
	if stream == null or _pool_2d.is_empty():
		return null
	var player: AudioStreamPlayer = _acquire_player_2d()
	if player == null:
		return null
	player.stream = stream
	player.bus = bus
	player.play()
	_emit_caption_for_stream(stream, Vector3.ZERO, false)
	return player


## Plays a 3D sound effect at [param global_pos] using a pooled player.
func play_sfx_3d(
	stream: AudioStream, global_pos: Vector3, bus: StringName = &"SFX"
) -> AudioStreamPlayer3D:
	_ensure_pools_allocated()
	if stream == null or _pool_3d.is_empty():
		return null
	var player: AudioStreamPlayer3D = _acquire_player_3d()
	if player == null:
		return null
	player.global_position = global_pos
	player.stream = stream
	player.bus = bus
	player.play()
	_emit_caption_for_stream(stream, global_pos, true)
	return player


## Emits [signal Events.closed_caption_requested] when [param stream] is registered.
func _emit_caption_for_stream(stream: AudioStream, world_pos: Vector3, is_positional: bool) -> void:
	if caption_registry == null or not is_instance_valid(Events):
		return
	var entry: AudioCaptionEntry = caption_registry.lookup_stream(stream)
	if entry == null:
		return
	Events.closed_caption_requested.emit(
		entry.caption_key,
		entry.category,
		entry.priority,
		world_pos,
		is_positional,
		entry.max_range,
		entry.duration
	)


## Obtains an idle 2D audio stream player from the pool, falling back to ring reclaim.
func get_pooled_player_2d() -> AudioStreamPlayer:
	return _acquire_player_2d()


## Obtains an idle 3D audio stream player from the pool, falling back to ring reclaim.
func get_pooled_player_3d() -> AudioStreamPlayer3D:
	return _acquire_player_3d()


## Selects an idle 2D player starting at [member _index_2d] or reclaims the next slot.
func _acquire_player_2d() -> AudioStreamPlayer:
	_ensure_pools_allocated()
	if _pool_2d.is_empty():
		return null

	var pool_size: int = _pool_2d.size()
	var selected_index: int = _index_2d
	var found_idle: bool = false
	for offset: int in range(pool_size):
		var candidate_index: int = (_index_2d + offset) % pool_size
		if not _pool_2d[candidate_index].playing:
			selected_index = candidate_index
			found_idle = true
			break

	var player: AudioStreamPlayer = _pool_2d[selected_index]
	_index_2d = (selected_index + 1) % pool_size

	if not found_idle and player.playing:
		player.stop()
		player_reclaimed.emit(player)

	_reset_player_2d(player)
	return player


## Selects an idle 3D player starting at [member _index_3d] or reclaims the next slot.
func _acquire_player_3d() -> AudioStreamPlayer3D:
	_ensure_pools_allocated()
	if _pool_3d.is_empty():
		return null

	var pool_size: int = _pool_3d.size()
	var selected_index: int = _index_3d
	var found_idle: bool = false
	for offset: int in range(pool_size):
		var candidate_index: int = (_index_3d + offset) % pool_size
		if not _pool_3d[candidate_index].playing:
			selected_index = candidate_index
			found_idle = true
			break

	var player: AudioStreamPlayer3D = _pool_3d[selected_index]
	_index_3d = (selected_index + 1) % pool_size

	if not found_idle and player.playing:
		player.stop()
		player_reclaimed.emit(player)

	_reset_player_3d(player)
	return player


## Resets mutable audio properties on a pooled 2D player to baseline defaults.
func _reset_player_2d(player: AudioStreamPlayer) -> void:
	player.pitch_scale = DEFAULT_PITCH_SCALE
	player.volume_db = DEFAULT_VOLUME_DB
	player.bus = DEFAULT_BUS


## Resets mutable audio and spatial properties on a pooled 3D player to Godot defaults.
func _reset_player_3d(player: AudioStreamPlayer3D) -> void:
	player.pitch_scale = DEFAULT_PITCH_SCALE
	player.volume_db = DEFAULT_VOLUME_DB
	player.bus = DEFAULT_BUS
	player.max_distance = DEFAULT_MAX_DISTANCE
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	player.unit_size = DEFAULT_UNIT_SIZE
