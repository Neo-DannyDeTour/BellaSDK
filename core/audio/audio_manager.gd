#class_name AudioManager
extends Node
## Polyphony-limited audio manager with pitch variation and concurrency suppression.

## Maximum simultaneous audio streams permitted for a single sound key.
const DEFAULT_CONCURRENCY_LIMIT: int = 4

## Active instance counts indexed by audio resource path.
var _active_sfx_counts: Dictionary[StringName, int] = {}
## Active pooled players mapped to their tracked stream key.
var _active_players: Dictionary[Node, StringName] = {}
## Connected finished callbacks indexed by active pooled player.
var _active_player_callbacks: Dictionary[Node, Callable] = {}

## Registry mapping played audio stream paths to localized closed-caption metadata.
var caption_registry: AudioCaptionRegistry = AudioCaptionRegistry.get_default()


## Lifecycle initializer configuring process mode, pool reclaim tracking, and scene reset hooks.
func _ready() -> void:
	print("[AudioManager] AudioManager Autoload initialized.")
	process_mode = Node.PROCESS_MODE_ALWAYS
	var tree: SceneTree = get_tree()
	if is_instance_valid(tree):
		Utilities.safe_connect(tree.scene_changed, _on_scene_changed)
	if is_instance_valid(AudioPool):
		if not AudioPool.player_reclaimed.is_connected(_on_pool_player_reclaimed):
			AudioPool.player_reclaimed.connect(_on_pool_player_reclaimed)


## Disconnects global [SceneTree] and pool reclaim listeners when leaving the scene tree.
func _exit_tree() -> void:
	var tree: SceneTree = get_tree()
	if is_instance_valid(tree) and tree.scene_changed.is_connected(_on_scene_changed):
		tree.scene_changed.disconnect(_on_scene_changed)
	if is_instance_valid(AudioPool):
		if AudioPool.player_reclaimed.is_connected(_on_pool_player_reclaimed):
			AudioPool.player_reclaimed.disconnect(_on_pool_player_reclaimed)


## Clears active SFX concurrency state when the [SceneTree] transitions to a new scene.
func _on_scene_changed() -> void:
	print("[AudioManager] Scene changed, clearing active SFX concurrency counts.")
	for player: Node in _active_player_callbacks.keys():
		_disconnect_player_callback(player)
	_active_players.clear()
	_active_player_callbacks.clear()
	_active_sfx_counts.clear()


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

	if _active_players.has(player):
		_release_active_player(player)

	var current_count: int = _active_sfx_counts.get(stream_key, 0)
	_active_sfx_counts[stream_key] = current_count + 1
	_active_players[player] = stream_key

	player.stream = stream
	player.bus = bus
	player.pitch_scale = randf_range(pitch_range.x, pitch_range.y)
	player.play()
	_emit_caption_for_stream(stream, Vector3.ZERO, false)
	print("[AudioManager] Playing throttled 2D SFX: ", stream_key)

	var callable: Callable = _on_player_2d_finished.bind(player, stream_key)
	_active_player_callbacks[player] = callable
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

	if _active_players.has(player):
		_release_active_player(player)

	var current_count: int = _active_sfx_counts.get(stream_key, 0)
	_active_sfx_counts[stream_key] = current_count + 1
	_active_players[player] = stream_key

	player.global_position = global_pos
	player.stream = stream
	player.bus = bus
	player.pitch_scale = randf_range(pitch_range.x, pitch_range.y)
	player.play()
	_emit_caption_for_stream(stream, global_pos, true)
	print("[AudioManager] Playing throttled 3D SFX at: ", global_pos)

	var callable: Callable = _on_player_3d_finished.bind(player, stream_key)
	_active_player_callbacks[player] = callable
	if not player.finished.is_connected(callable):
		player.finished.connect(callable, CONNECT_ONE_SHOT)
	return player


## Releases tracked concurrency counts when [AudioPool] reclaims a busy player.
func _on_pool_player_reclaimed(player: Node) -> void:
	_release_active_player(player)


## Decrements active count for 2D stream key upon playback completion.
func _on_player_2d_finished(player: AudioStreamPlayer, stream_key: StringName) -> void:
	_handle_player_finished(player, stream_key)


## Decrements active count for 3D stream key upon playback completion.
func _on_player_3d_finished(player: AudioStreamPlayer3D, stream_key: StringName) -> void:
	_handle_player_finished(player, stream_key)


## Handles completion callbacks while guarding against duplicate decrements.
func _handle_player_finished(player: Node, stream_key: StringName) -> void:
	if player != null:
		if not _active_players.has(player) or _active_players[player] != stream_key:
			return
		_active_players.erase(player)
		_disconnect_player_callback(player)

	var current: int = _active_sfx_counts.get(stream_key, 0)
	_active_sfx_counts[stream_key] = maxi(0, current - 1)


## Plays a caller-owned [AudioStreamPlayer] or [AudioStreamPlayer3D] and emits a closed caption.
func play_player_with_caption(
	player: Node, caption_key_override: String = "", from_position: float = 0.0
) -> bool:
	if not is_instance_valid(player):
		return false

	if player is AudioStreamPlayer3D:
		var player_3d: AudioStreamPlayer3D = player as AudioStreamPlayer3D
		if player_3d.stream == null:
			return false
		player_3d.play(from_position)
		var world_pos: Vector3 = (
			player_3d.global_position if player_3d.is_inside_tree() else player_3d.position
		)
		_emit_caption_for_stream(player_3d.stream, world_pos, true, caption_key_override)
		return true

	if player is AudioStreamPlayer:
		var player_2d: AudioStreamPlayer = player as AudioStreamPlayer
		if player_2d.stream == null:
			return false
		player_2d.play(from_position)
		_emit_caption_for_stream(player_2d.stream, Vector3.ZERO, false, caption_key_override)
		return true

	return false


## Emits [signal Events.closed_caption_requested] when [param stream] is registered.
func _emit_caption_for_stream(
	stream: AudioStream, world_pos: Vector3, is_positional: bool, caption_key_override: String = ""
) -> void:
	if caption_registry == null:
		return
	caption_registry.emit_caption_for_stream(stream, world_pos, is_positional, caption_key_override)


## Releases tracking state and active count for a reclaimed or recycled player.
func _release_active_player(player: Node) -> void:
	if not _active_players.has(player):
		return

	var stream_key: StringName = _active_players[player]
	_active_players.erase(player)
	_disconnect_player_callback(player)

	var current: int = _active_sfx_counts.get(stream_key, 0)
	_active_sfx_counts[stream_key] = maxi(0, current - 1)


## Disconnects a stored finished callback from a pooled audio player if still connected.
func _disconnect_player_callback(player: Node) -> void:
	if not _active_player_callbacks.has(player):
		return

	var callback: Callable = _active_player_callbacks[player]
	_active_player_callbacks.erase(player)
	if not is_instance_valid(player):
		return

	if player is AudioStreamPlayer:
		var player_2d: AudioStreamPlayer = player
		if player_2d.finished.is_connected(callback):
			player_2d.finished.disconnect(callback)
	elif player is AudioStreamPlayer3D:
		var player_3d: AudioStreamPlayer3D = player
		if player_3d.finished.is_connected(callback):
			player_3d.finished.disconnect(callback)
