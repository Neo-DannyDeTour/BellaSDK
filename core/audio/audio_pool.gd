## Zero-allocation audio stream player pool manager for 60 FPS runtime stability.
# class_name AudioPool
extends Node

## Default pool capacity for pre-allocated 2D audio stream players.
const POOL_SIZE_2D: int = 16
## Default pool capacity for pre-allocated 3D audio stream players.
const POOL_SIZE_3D: int = 32

## Pool containing pre-allocated [AudioStreamPlayer] nodes for 2D SFX.
var _pool_2d: Array[AudioStreamPlayer] = []
## Pool containing pre-allocated [AudioStreamPlayer3D] nodes for 3D spatial SFX.
var _pool_3d: Array[AudioStreamPlayer3D] = []

## Index pointer tracking the next circular slot in the 2D pool.
var _index_2d: int = 0
## Index pointer tracking the next circular slot in the 3D pool.
var _index_3d: int = 0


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
	var player: AudioStreamPlayer = _pool_2d[_index_2d]
	_index_2d = (_index_2d + 1) % POOL_SIZE_2D
	player.stream = stream
	player.bus = bus
	player.play()
	return player


## Plays a 3D sound effect at [param global_pos] using a pooled player.
func play_sfx_3d(
	stream: AudioStream, global_pos: Vector3, bus: StringName = &"SFX"
) -> AudioStreamPlayer3D:
	_ensure_pools_allocated()
	if stream == null or _pool_3d.is_empty():
		return null
	var player: AudioStreamPlayer3D = _pool_3d[_index_3d]
	_index_3d = (_index_3d + 1) % POOL_SIZE_3D
	player.global_position = global_pos
	player.stream = stream
	player.bus = bus
	player.play()
	return player


## Obtains an idle 2D audio stream player from the pool.
func get_pooled_player_2d() -> AudioStreamPlayer:
	_ensure_pools_allocated()
	if _pool_2d.is_empty():
		return null
	var player: AudioStreamPlayer = _pool_2d[_index_2d]
	_index_2d = (_index_2d + 1) % POOL_SIZE_2D
	return player


## Obtains an idle 3D audio stream player from the pool.
func get_pooled_player_3d() -> AudioStreamPlayer3D:
	_ensure_pools_allocated()
	if _pool_3d.is_empty():
		return null
	var player: AudioStreamPlayer3D = _pool_3d[_index_3d]
	_index_3d = (_index_3d + 1) % POOL_SIZE_3D
	return player
