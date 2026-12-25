#class_name AudioManager
extends Node
## Polyphony-limited audio manager with pitch variation and concurrency suppression.

## Maximum simultaneous audio streams permitted for a single sound key.
const DEFAULT_CONCURRENCY_LIMIT: int = 4

## Active instance counts indexed by audio resource path.
var _active_sfx_counts: Dictionary[StringName, int] = {}

## Active finish callbacks indexed by pooled 2D player instance ID.
var _active_2d_callbacks: Dictionary[int, Callable] = {}

## Active stream keys indexed by pooled 2D player instance ID.
var _active_2d_stream_keys: Dictionary[int, StringName] = {}

## Active finish callbacks indexed by pooled 3D player instance ID.
var _active_3d_callbacks: Dictionary[int, Callable] = {}

## Active stream keys indexed by pooled 3D player instance ID.
var _active_3d_stream_keys: Dictionary[int, StringName] = {}


## Lifecycle initializer configuring process mode for audio persistence.
func _ready() -> void:
	print("[AudioManager] AudioManager Autoload initialized.")
	process_mode = Node.PROCESS_MODE_ALWAYS


## Plays 2D SFX with concurrency limiting and pitch variation.
func play_sfx_2d_throttled(
	stream: AudioStream,
	bus: StringName = &"SFX",
	pitch_range: Vector2 = Vector2(0.95, 1.05),
	concurrency_limit: int = DEFAULT_CONCURRENCY_LIMIT
) -> AudioStreamPlayer:
	if stream == null:
		return null

	var stream_key: StringName = StringName(stream.resource_path)
	var active_count: int = _active_sfx_counts.get(stream_key, 0)
	if active_count >= concurrency_limit:
		print("[AudioManager] Suppressed 2D SFX playback limit: ", stream_key)
		return null

	if not is_instance_valid(AudioPool):
		push_error("[AudioManager] AudioPool autoload not present in scene tree.")
		return null

	var player: AudioStreamPlayer = AudioPool.get_pooled_player_2d()
	if not is_instance_valid(player):
		return null

	_release_player_2d(player)

	var updated_count: int = _active_sfx_counts.get(stream_key, 0)
	_active_sfx_counts[stream_key] = updated_count + 1
	player.stream = stream
	player.bus = bus
	player.pitch_scale = randf_range(pitch_range.x, pitch_range.y)
	player.play()
	print("[AudioManager] Playing throttled 2D SFX: ", stream_key)

	var callable: Callable = _on_player_2d_finished.bind(player, stream_key)
	var player_id: int = player.get_instance_id()
	_active_2d_callbacks[player_id] = callable
	_active_2d_stream_keys[player_id] = stream_key
	if not player.finished.is_connected(callable):
		player.finished.connect(callable, CONNECT_ONE_SHOT)
	return player


## Plays 3D spatial SFX at [param global_pos] with concurrency limiting.
func play_sfx_3d_throttled(
	stream: AudioStream,
	global_pos: Vector3,
	bus: StringName = &"SFX",
	pitch_range: Vector2 = Vector2(0.95, 1.05),
	concurrency_limit: int = DEFAULT_CONCURRENCY_LIMIT
) -> AudioStreamPlayer3D:
	if stream == null:
		return null

	var stream_key: StringName = StringName(stream.resource_path)
	var active_count: int = _active_sfx_counts.get(stream_key, 0)
	if active_count >= concurrency_limit:
		print("[AudioManager] Suppressed 3D SFX playback limit: ", stream_key)
		return null

	if not is_instance_valid(AudioPool):
		push_error("[AudioManager] AudioPool autoload not present in scene tree.")
		return null

	var player: AudioStreamPlayer3D = AudioPool.get_pooled_player_3d()
	if not is_instance_valid(player):
		return null

	_release_player_3d(player)

	var updated_count: int = _active_sfx_counts.get(stream_key, 0)
	_active_sfx_counts[stream_key] = updated_count + 1
	player.global_position = global_pos
	player.stream = stream
	player.bus = bus
	player.pitch_scale = randf_range(pitch_range.x, pitch_range.y)
	player.play()
	print("[AudioManager] Playing throttled 3D SFX at: ", global_pos)

	var callable: Callable = _on_player_3d_finished.bind(player, stream_key)
	var player_id: int = player.get_instance_id()
	_active_3d_callbacks[player_id] = callable
	_active_3d_stream_keys[player_id] = stream_key
	if not player.finished.is_connected(callable):
		player.finished.connect(callable, CONNECT_ONE_SHOT)
	return player


## Disconnects stale completion callback and releases active count for a recycled 2D player.
func _release_player_2d(player: AudioStreamPlayer) -> void:
	var player_id: int = player.get_instance_id()
	if _active_2d_callbacks.has(player_id):
		var old_callable: Callable = _active_2d_callbacks[player_id]
		if player.finished.is_connected(old_callable):
			player.finished.disconnect(old_callable)
		_active_2d_callbacks.erase(player_id)
	if _active_2d_stream_keys.has(player_id):
		var old_key: StringName = _active_2d_stream_keys[player_id]
		_active_2d_stream_keys.erase(player_id)
		var current: int = _active_sfx_counts.get(old_key, 1)
		_active_sfx_counts[old_key] = maxi(0, current - 1)


## Disconnects stale completion callback and releases active count for a recycled 3D player.
func _release_player_3d(player: AudioStreamPlayer3D) -> void:
	var player_id: int = player.get_instance_id()
	if _active_3d_callbacks.has(player_id):
		var old_callable: Callable = _active_3d_callbacks[player_id]
		if player.finished.is_connected(old_callable):
			player.finished.disconnect(old_callable)
		_active_3d_callbacks.erase(player_id)
	if _active_3d_stream_keys.has(player_id):
		var old_key: StringName = _active_3d_stream_keys[player_id]
		_active_3d_stream_keys.erase(player_id)
		var current: int = _active_sfx_counts.get(old_key, 1)
		_active_sfx_counts[old_key] = maxi(0, current - 1)


## Decrements active count for 2D stream key upon playback completion.
func _on_player_2d_finished(player: AudioStreamPlayer, stream_key: StringName) -> void:
	if is_instance_valid(player):
		var player_id: int = player.get_instance_id()
		if _active_2d_callbacks.has(player_id):
			var old_callable: Callable = _active_2d_callbacks[player_id]
			if player.finished.is_connected(old_callable):
				player.finished.disconnect(old_callable)
			_active_2d_callbacks.erase(player_id)
		_active_2d_stream_keys.erase(player_id)
	var current: int = _active_sfx_counts.get(stream_key, 1)
	_active_sfx_counts[stream_key] = maxi(0, current - 1)


## Decrements active count for 3D stream key upon playback completion.
func _on_player_3d_finished(player: AudioStreamPlayer3D, stream_key: StringName) -> void:
	if is_instance_valid(player):
		var player_id: int = player.get_instance_id()
		if _active_3d_callbacks.has(player_id):
			var old_callable: Callable = _active_3d_callbacks[player_id]
			if player.finished.is_connected(old_callable):
				player.finished.disconnect(old_callable)
			_active_3d_callbacks.erase(player_id)
		_active_3d_stream_keys.erase(player_id)
	var current: int = _active_sfx_counts.get(stream_key, 1)
	_active_sfx_counts[stream_key] = maxi(0, current - 1)
