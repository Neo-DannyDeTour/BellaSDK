## Unit tests for [AudioPool] validating player pre-allocation and recycled playback.
class_name TestAudioPool
extends GutTest

const AUDIO_POOL_SCRIPT: GDScript = preload("res://core/audio/audio_pool.gd")
const SONAR_MANAGER_SCRIPT: GDScript = preload("res://core/audio/sonar_manager.gd")

## The [AudioPool] node instance under test.
var _audio_pool: Node = null

## Reusable mock audio stream for playback verification.
var _dummy_stream: AudioStreamWAV = null


## Prepares test audio pool and dummy stream before each test execution.
func before_each() -> void:
	print("TestAudioPool: Setting up test environment.")
	_dummy_stream = AudioStreamWAV.new()

	_audio_pool = AUDIO_POOL_SCRIPT.new()
	add_child_autoqfree(_audio_pool)


## Clears local instance references after each test execution.
func after_each() -> void:
	print("TestAudioPool: Tearing down test environment.")
	_audio_pool = null
	_dummy_stream = null


## Verifies default pool capacities and player node naming conventions.
func test_pool_allocation_capacities() -> void:
	print("TestAudioPool: test_pool_allocation_capacities() executing.")
	var pool_2d: Array = _audio_pool.get(&"_pool_2d")
	var pool_3d: Array = _audio_pool.get(&"_pool_3d")

	assert_not_null(pool_2d, "2D pool array should be initialized.")
	assert_eq(pool_2d.size(), 16, "2D pool capacity should default to 16 players.")

	assert_not_null(pool_3d, "3D pool array should be initialized.")
	assert_eq(pool_3d.size(), 32, "3D pool capacity should default to 32 players.")

	var first_player: AudioStreamPlayer = pool_2d[0]
	assert_eq(first_player.name, &"AudioPool2D_0", "First 2D player name format should match.")
	assert_eq(first_player.bus, &"SFX", "Players should default to SFX bus.")


## Verifies circular index slot rotation on repeated 2D play requests.
func test_play_sfx_2d_rotates_slots() -> void:
	print("TestAudioPool: test_play_sfx_2d_rotates_slots() executing.")
	var p1: AudioStreamPlayer = _audio_pool.call(&"play_sfx_2d", _dummy_stream, &"SFX")
	assert_not_null(p1, "First 2D play request should return active player.")
	assert_eq(p1.stream, _dummy_stream, "Player stream should be assigned.")

	var p2: AudioStreamPlayer = _audio_pool.call(&"play_sfx_2d", _dummy_stream, &"SFX")
	assert_not_null(p2, "Second 2D play request should return next player.")
	assert_ne(p1, p2, "Sequential play requests must rotate to distinct pooled players.")


## Verifies 3D position and bus assignment on spatial play requests.
func test_play_sfx_3d_spatial_properties() -> void:
	print("TestAudioPool: test_play_sfx_3d_spatial_properties() executing.")
	var target_pos: Vector3 = Vector3(12.0, -4.0, 7.5)
	var player_3d: AudioStreamPlayer3D = _audio_pool.call(
		&"play_sfx_3d", _dummy_stream, target_pos, &"SFX"
	)

	assert_not_null(player_3d, "3D play request should return active player.")
	assert_eq(player_3d.global_position, target_pos, "3D player must match target coordinates.")
	assert_eq(player_3d.stream, _dummy_stream, "Stream resource must be assigned.")


## Verifies null audio stream calls return null safely.
func test_null_stream_handling() -> void:
	print("TestAudioPool: test_null_stream_handling() executing.")
	var null_2d: AudioStreamPlayer = _audio_pool.call(&"play_sfx_2d", null, &"SFX")
	assert_null(null_2d, "play_sfx_2d with null stream must return null.")

	var null_3d: AudioStreamPlayer3D = _audio_pool.call(&"play_sfx_3d", null, Vector3.ZERO, &"SFX")
	assert_null(null_3d, "play_sfx_3d with null stream must return null.")


## Verifies manual pooled player retrieval advances circular pointers.
func test_get_pooled_player_retrieval() -> void:
	print("TestAudioPool: test_get_pooled_player_retrieval() executing.")
	var p2d_a: AudioStreamPlayer = _audio_pool.call(&"get_pooled_player_2d")
	var p2d_b: AudioStreamPlayer = _audio_pool.call(&"get_pooled_player_2d")
	assert_not_null(p2d_a, "Idle 2D player retrieval should succeed.")
	assert_not_null(p2d_b, "Second 2D player retrieval should succeed.")
	assert_ne(p2d_a, p2d_b, "Retrieved players must advance circularly.")

	var p3d_a: AudioStreamPlayer3D = _audio_pool.call(&"get_pooled_player_3d")
	var p3d_b: AudioStreamPlayer3D = _audio_pool.call(&"get_pooled_player_3d")
	assert_not_null(p3d_a, "Idle 3D player retrieval should succeed.")
	assert_not_null(p3d_b, "Second 3D player retrieval should succeed.")
	assert_ne(p3d_a, p3d_b, "Retrieved 3D players must advance circularly.")


## Verifies pool prefers idle slots over playing slots and emits player_reclaimed on wraparound.
func test_idle_slot_preference_and_reclaim_on_wraparound() -> void:
	print("TestAudioPool: test_idle_slot_preference_and_reclaim_on_wraparound() executing.")
	var playing_stream: AudioStreamGenerator = AudioStreamGenerator.new()

	var first: AudioStreamPlayer = _audio_pool.call(&"play_sfx_2d", playing_stream, &"SFX")
	assert_not_null(first, "First 2D playback should succeed.")
	assert_true(first.playing, "Generator stream should stay playing.")

	# Point ring index back to busy slot 0 and verify pool selects an idle slot instead.
	_audio_pool.set(&"_index_2d", 0)
	var second: AudioStreamPlayer = _audio_pool.call(&"get_pooled_player_2d")
	assert_not_null(second, "Idle slot fallback should return a player.")
	assert_ne(second, first, "Pool must skip playing slot 0 when idle slots exist.")
	assert_true(first.playing, "Busy slot 0 must keep playing when an idle slot is chosen.")

	# Fill all remaining 2D slots so every slot is actively playing.
	for i: int in range(15):
		var p: AudioStreamPlayer = _audio_pool.call(&"play_sfx_2d", playing_stream, &"SFX")
		assert_not_null(p, "All 16 slots should be acquirable.")

	var pool_2d: Array = _audio_pool.get(&"_pool_2d")
	for player_item: Variant in pool_2d:
		if player_item is AudioStreamPlayer:
			assert_true(
				(player_item as AudioStreamPlayer).playing,
				"Every 2D slot should be busy before wraparound reclaim."
			)

	watch_signals(_audio_pool)
	var expected_reclaimed: AudioStreamPlayer = pool_2d[_audio_pool.get(&"_index_2d")]
	var reclaimed: AudioStreamPlayer = _audio_pool.call(&"get_pooled_player_2d")
	assert_eq(
		reclaimed,
		expected_reclaimed,
		"When all slots are busy, pool must fall back to reclaiming the next ring slot."
	)
	assert_false(reclaimed.playing, "Reclaimed busy player must be stopped before reuse.")
	assert_signal_emitted_with_parameters(_audio_pool, &"player_reclaimed", [expected_reclaimed])

	for player_item: Variant in pool_2d:
		if player_item is AudioStreamPlayer:
			(player_item as AudioStreamPlayer).stop()


## Verifies 2D and 3D audio player properties reset to defaults when slots are reused.
func test_player_properties_reset_on_reuse() -> void:
	print("TestAudioPool: test_player_properties_reset_on_reuse() executing.")
	var p2d: AudioStreamPlayer = _audio_pool.call(&"get_pooled_player_2d")
	p2d.pitch_scale = 1.65
	p2d.volume_db = -12.0
	p2d.bus = &"Master"

	for i: int in range(15):
		_audio_pool.call(&"get_pooled_player_2d")

	var p2d_reused: AudioStreamPlayer = _audio_pool.call(&"get_pooled_player_2d")
	assert_eq(p2d_reused, p2d, "16th subsequent 2D request should wrap to the original slot.")
	assert_almost_eq(p2d_reused.pitch_scale, 1.0, 0.001, "2D pitch_scale must reset to 1.0.")
	assert_almost_eq(p2d_reused.volume_db, 0.0, 0.001, "2D volume_db must reset to 0.0.")
	assert_eq(p2d_reused.bus, &"SFX", "2D bus must reset to SFX.")

	var p3d: AudioStreamPlayer3D = _audio_pool.call(&"get_pooled_player_3d")
	p3d.pitch_scale = 0.65
	p3d.volume_db = -9.5
	p3d.bus = &"Master"
	p3d.max_distance = 25.0
	p3d.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	p3d.unit_size = 3.0

	for j: int in range(31):
		_audio_pool.call(&"get_pooled_player_3d")

	var p3d_reused: AudioStreamPlayer3D = _audio_pool.call(&"get_pooled_player_3d")
	assert_eq(p3d_reused, p3d, "32nd subsequent 3D request should wrap to the original slot.")
	assert_almost_eq(p3d_reused.pitch_scale, 1.0, 0.001, "3D pitch_scale must reset to 1.0.")
	assert_almost_eq(p3d_reused.volume_db, 0.0, 0.001, "3D volume_db must reset to 0.0.")
	assert_eq(p3d_reused.bus, &"SFX", "3D bus must reset to SFX.")
	assert_almost_eq(p3d_reused.max_distance, 0.0, 0.001, "3D max_distance must reset to 0.0.")
	assert_eq(
		p3d_reused.attenuation_model,
		AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE,
		"3D attenuation_model must reset to ATTENUATION_INVERSE_DISTANCE."
	)
	assert_almost_eq(p3d_reused.unit_size, 10.0, 0.001, "3D unit_size must reset to 10.0.")


## Verifies SonarManager local ping player stays isolated after 16+ 2D AudioPool requests.
func test_local_sonar_ping_isolated_after_2d_pool_requests() -> void:
	print("TestAudioPool: test_local_sonar_ping_isolated_after_2d_pool_requests() executing.")
	var sonar_raw: Variant = SONAR_MANAGER_SCRIPT.new()
	assert_true(sonar_raw is Node, "SonarManager script must instantiate a Node.")
	var sonar: Node = sonar_raw as Node
	var ping_stream: AudioStreamWAV = AudioStreamWAV.new()
	sonar.set(&"ping_emitter_sound", ping_stream)
	add_child_autoqfree(sonar)

	var local_ping: AudioStreamPlayer = sonar.get(&"_local_ping_player")
	assert_not_null(local_ping, "SonarManager must create a dedicated _local_ping_player.")
	assert_eq(local_ping.get_parent(), sonar, "Local ping player must be a child of SonarManager.")
	var original_bus: StringName = local_ping.bus

	var other_stream: AudioStreamWAV = AudioStreamWAV.new()
	for i: int in range(AudioPool.POOL_SIZE_2D + 4):
		var pooled: AudioStreamPlayer = AudioPool.play_sfx_2d(other_stream, &"SFX")
		assert_ne(pooled, local_ping, "AudioPool must never hand out SonarManager's ping player.")
		if pooled != null:
			pooled.pitch_scale = 1.8

	assert_eq(
		local_ping.stream,
		ping_stream,
		"Local sonar ping stream must remain intact after 16+ 2D pool requests."
	)
	assert_eq(
		local_ping.bus,
		original_bus,
		"Local sonar ping bus must remain intact after 16+ 2D pool requests."
	)
	assert_almost_eq(
		local_ping.pitch_scale,
		1.0,
		0.001,
		"Local sonar ping pitch_scale must remain unaffected by 2D pool traffic."
	)
