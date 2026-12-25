## Unit tests for [AudioManager] validating concurrency throttling and active counter tracking.
class_name TestAudioManager
extends GutTest

const AUDIO_MANAGER_SCRIPT: GDScript = preload("res://core/audio/audio_manager.gd")

## The [AudioManager] node instance under test.
var _audio_manager: Node = null

## Reusable mock audio stream for throttling tests.
var _dummy_stream: AudioStreamWAV = null


## Allocates persistent mock audio stream before entire test run.
func before_all() -> void:
	_dummy_stream = AudioStreamWAV.new()
	_dummy_stream.take_over_path("res://core/audio/mock_sound.wav")


## Deallocates mock audio stream after entire test run.
func after_all() -> void:
	_dummy_stream = null


## Prepares test audio manager before each test execution.
func before_each() -> void:
	print("TestAudioManager: Setting up test environment.")
	_audio_manager = AUDIO_MANAGER_SCRIPT.new()
	add_child_autoqfree(_audio_manager)


## Clears local instance references after each test execution.
func after_each() -> void:
	print("TestAudioManager: Tearing down test environment.")
	_audio_manager = null


## Verifies null audio streams return null cleanly.
func test_null_stream_returns_null() -> void:
	print("TestAudioManager: test_null_stream_returns_null() executing.")
	var res_2d: AudioStreamPlayer = _audio_manager.call(
		&"play_sfx_2d_throttled", null, &"SFX", Vector2(1.0, 1.0), 4
	)
	assert_null(res_2d, "Null 2D stream must return null.")

	var res_3d: AudioStreamPlayer3D = _audio_manager.call(
		&"play_sfx_3d_throttled", null, Vector3.ZERO, &"SFX", Vector2(1.0, 1.0), 4
	)
	assert_null(res_3d, "Null 3D stream must return null.")


## Verifies 2D playback throttling suppresses sounds exceeding concurrency limit.
func test_concurrency_limit_suppression_2d() -> void:
	print("TestAudioManager: test_concurrency_limit_suppression_2d() executing.")
	var p1: AudioStreamPlayer = _audio_manager.call(
		&"play_sfx_2d_throttled", _dummy_stream, &"SFX", Vector2(1.0, 1.0), 2
	)
	assert_not_null(p1, "First stream request should play.")

	var p2: AudioStreamPlayer = _audio_manager.call(
		&"play_sfx_2d_throttled", _dummy_stream, &"SFX", Vector2(1.0, 1.0), 2
	)
	assert_not_null(p2, "Second stream request within limit should play.")

	var p3: AudioStreamPlayer = _audio_manager.call(
		&"play_sfx_2d_throttled", _dummy_stream, &"SFX", Vector2(1.0, 1.0), 2
	)
	assert_null(p3, "Third stream request exceeding concurrency limit of 2 must be suppressed.")


## Verifies 3D spatial playback throttling suppresses sounds exceeding concurrency limit.
func test_concurrency_limit_suppression_3d() -> void:
	print("TestAudioManager: test_concurrency_limit_suppression_3d() executing.")
	var p1: AudioStreamPlayer3D = _audio_manager.call(
		&"play_sfx_3d_throttled",
		_dummy_stream,
		Vector3(1.0, 0.0, 0.0),
		&"SFX",
		Vector2(1.0, 1.0),
		1
	)
	assert_not_null(p1, "First 3D stream request should play.")

	var p2: AudioStreamPlayer3D = _audio_manager.call(
		&"play_sfx_3d_throttled",
		_dummy_stream,
		Vector3(2.0, 0.0, 0.0),
		&"SFX",
		Vector2(1.0, 1.0),
		1
	)
	assert_null(p2, "Second 3D stream request exceeding limit of 1 must be suppressed.")


## Verifies completion callbacks decrement the active stream count for subsequent playback.
func test_active_count_decrements_on_finish() -> void:
	print("TestAudioManager: test_active_count_decrements_on_finish() executing.")
	var p1: AudioStreamPlayer = _audio_manager.call(
		&"play_sfx_2d_throttled", _dummy_stream, &"SFX", Vector2(1.0, 1.0), 1
	)
	assert_not_null(p1, "Initial stream request should play.")

	var stream_key: StringName = StringName(_dummy_stream.resource_path)
	var counts_dict: Dictionary = _audio_manager.get(&"_active_sfx_counts")
	var count: int = str(counts_dict.get(stream_key, 0)).to_int()
	assert_eq(count, 1, "Active count must equal 1.")

	# Simulate completion callback
	_audio_manager.call(&"_on_player_2d_finished", p1, stream_key)
	counts_dict = _audio_manager.get(&"_active_sfx_counts")
	count = str(counts_dict.get(stream_key, 0)).to_int()
	assert_eq(count, 0, "Active count must decrement to 0 on finish.")

	# Now another request can play
	var p2: AudioStreamPlayer = _audio_manager.call(
		&"play_sfx_2d_throttled", _dummy_stream, &"SFX", Vector2(1.0, 1.0), 1
	)
	assert_not_null(p2, "Subsequent playback should succeed after count was freed.")


## Verifies pool wrap-around disconnects stale finished signals and releases prior active counts.
func test_pool_wrap_around_recycles_players_without_signal_errors() -> void:
	var pool_size_2d: int = int(AudioPool.get(&"POOL_SIZE_2D"))
	var first_stream: AudioStreamGenerator = AudioStreamGenerator.new()
	first_stream.resource_path = "res://tests/wrap_first_2d.wav"

	var first_player: AudioStreamPlayer = _audio_manager.call(
		&"play_sfx_2d_throttled", first_stream, &"SFX", Vector2.ONE, 1
	)
	assert_not_null(first_player, "Initial 2D stream should play.")

	for i: int in range(pool_size_2d):
		var filler: AudioStreamGenerator = AudioStreamGenerator.new()
		filler.resource_path = "res://tests/wrap_filler_2d_%d.wav" % i
		var filler_player: AudioStreamPlayer = _audio_manager.call(
			&"play_sfx_2d_throttled", filler, &"SFX", Vector2.ONE, 1
		)
		assert_not_null(filler_player, "Filler 2D stream %d should play cleanly." % i)

	var counts_dict: Dictionary = _audio_manager.get(&"_active_sfx_counts")
	assert_eq(
		int(counts_dict.get(StringName(first_stream.resource_path), -1)),
		0,
		"Recycling the first 2D player must release its previous stream active count."
	)

	var pool_size_3d: int = int(AudioPool.get(&"POOL_SIZE_3D"))
	var first_3d: AudioStreamGenerator = AudioStreamGenerator.new()
	first_3d.resource_path = "res://tests/wrap_first_3d.wav"
	var first_player_3d: AudioStreamPlayer3D = _audio_manager.call(
		&"play_sfx_3d_throttled", first_3d, Vector3.ZERO, &"SFX", Vector2.ONE, 1
	)
	assert_not_null(first_player_3d, "Initial 3D stream should play.")

	for j: int in range(pool_size_3d):
		var filler_3d: AudioStreamGenerator = AudioStreamGenerator.new()
		filler_3d.resource_path = "res://tests/wrap_filler_3d_%d.wav" % j
		var filler_player_3d: AudioStreamPlayer3D = _audio_manager.call(
			&"play_sfx_3d_throttled", filler_3d, Vector3(float(j), 0.0, 0.0), &"SFX", Vector2.ONE, 1
		)
		assert_not_null(filler_player_3d, "Filler 3D stream %d should play cleanly." % j)

	counts_dict = _audio_manager.get(&"_active_sfx_counts")
	assert_eq(
		int(counts_dict.get(StringName(first_3d.resource_path), -1)),
		0,
		"Recycling the first 3D player must release its previous stream active count."
	)

	var pool_2d: Array = AudioPool.get(&"_pool_2d")
	for player_item: Variant in pool_2d:
		if player_item is AudioStreamPlayer:
			(player_item as AudioStreamPlayer).stop()
	var pool_3d: Array = AudioPool.get(&"_pool_3d")
	for player_item: Variant in pool_3d:
		if player_item is AudioStreamPlayer3D:
			(player_item as AudioStreamPlayer3D).stop()


## Verifies reclaiming a busy pooled player during wraparound decrements active SFX counts.
func test_reclaimed_player_cleans_up_count_on_wraparound() -> void:
	print("TestAudioManager: test_reclaimed_player_cleans_up_count_on_wraparound() executing.")
	var throttled_stream: AudioStreamGenerator = AudioStreamGenerator.new()
	throttled_stream.resource_path = "res://core/audio/mock_wraparound_throttled.wav"
	var filler_stream: AudioStreamGenerator = AudioStreamGenerator.new()
	filler_stream.resource_path = "res://core/audio/mock_wraparound_filler.wav"

	var throttled_player: AudioStreamPlayer = _audio_manager.call(
		&"play_sfx_2d_throttled", throttled_stream, &"SFX", Vector2(1.0, 1.0), 1
	)
	assert_not_null(throttled_player, "Initial throttled playback should succeed.")
	assert_true(throttled_player.playing, "Generator stream should remain actively playing.")

	var suppressed: AudioStreamPlayer = _audio_manager.call(
		&"play_sfx_2d_throttled", throttled_stream, &"SFX", Vector2(1.0, 1.0), 1
	)
	assert_null(suppressed, "Second playback at concurrency limit 1 must be suppressed.")

	# Fill all remaining 2D pool slots and force wraparound reclaim of the busy throttled player.
	var reclaimed_target: bool = false
	for i: int in range(AudioPool.POOL_SIZE_2D):
		var filler_player: AudioStreamPlayer = AudioPool.play_sfx_2d(filler_stream, &"SFX")
		if filler_player == throttled_player:
			reclaimed_target = true

	assert_true(
		reclaimed_target,
		"Pool wraparound across 16 busy slots must eventually reclaim the throttled player."
	)

	var stream_key: StringName = StringName(throttled_stream.resource_path)
	var counts_dict: Dictionary = _audio_manager.get(&"_active_sfx_counts")
	var count: int = str(counts_dict.get(stream_key, 0)).to_int()
	assert_eq(count, 0, "Reclaiming the busy player must decrement its active SFX count to 0.")

	var resumed_player: AudioStreamPlayer = _audio_manager.call(
		&"play_sfx_2d_throttled", throttled_stream, &"SFX", Vector2(1.0, 1.0), 1
	)
	assert_not_null(
		resumed_player,
		"Throttled sound must be playable again after pool wraparound reclaimed its slot."
	)

	# Stop all autoload 2D pool players so subsequent tests begin with idle slots.
	var pool_2d: Array = AudioPool.get(&"_pool_2d")
	for player_item: Variant in pool_2d:
		if player_item is AudioStreamPlayer:
			(player_item as AudioStreamPlayer).stop()


## Verifies duplicate finish callback invocations do not double-decrement active SFX counts.
func test_duplicate_finish_callback_guard() -> void:
	print("TestAudioManager: test_duplicate_finish_callback_guard() executing.")
	var p1: AudioStreamPlayer = _audio_manager.call(
		&"play_sfx_2d_throttled", _dummy_stream, &"SFX", Vector2(1.0, 1.0), 2
	)
	var p2: AudioStreamPlayer = _audio_manager.call(
		&"play_sfx_2d_throttled", _dummy_stream, &"SFX", Vector2(1.0, 1.0), 2
	)
	assert_not_null(p1, "First 2D playback should succeed.")
	assert_not_null(p2, "Second 2D playback should succeed.")

	var stream_key: StringName = StringName(_dummy_stream.resource_path)
	_audio_manager.call(&"_on_player_2d_finished", p1, stream_key)
	_audio_manager.call(&"_on_player_2d_finished", p1, stream_key)

	var counts_dict: Dictionary = _audio_manager.get(&"_active_sfx_counts")
	var count: int = str(counts_dict.get(stream_key, 0)).to_int()
	assert_eq(count, 1, "Duplicate finish callback for p1 must not decrement p2's active count.")

	_audio_manager.call(&"_on_player_2d_finished", p2, stream_key)
	counts_dict = _audio_manager.get(&"_active_sfx_counts")
	count = str(counts_dict.get(stream_key, 0)).to_int()
	assert_eq(count, 0, "Active count should reach 0 once p2 finishes.")
