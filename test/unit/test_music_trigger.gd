## Unit tests for [MusicTrigger3D] teardown, transitions, crossfade interruption, and master lookup.
class_name TestMusicTrigger
extends GutTest


## Builds a deterministic multi-second WAV stream so pooled players stay active in headless mode.
func _make_test_stream(seconds: float = 4.0) -> AudioStreamWAV:
	var stream: AudioStreamWAV = AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_8_BITS
	stream.mix_rate = 8000
	stream.stereo = false
	var sample_count: int = int(8000.0 * seconds)
	var bytes: PackedByteArray = PackedByteArray()
	bytes.resize(sample_count)
	stream.data = bytes
	return stream


## Stops any lingering pooled audio after each test to keep AudioPool clean.
func after_each() -> void:
	if is_instance_valid(AudioPool):
		AudioPool.stop_all()


## Verifies freeing a playing MusicTrigger3D stops pooled players, kills tween, and clears refs.
func test_exit_tree_stops_players_kills_tween_and_clears_references() -> void:
	var mt: MusicTrigger3D = MusicTrigger3D.new()
	mt.name = "TeardownMusicTrigger"
	mt.audio_stream = _make_test_stream(4.0)
	mt.crossfade_duration = 1.0
	add_child(mt)

	mt.play_section(1, 0.0, 4.0, true)
	mt.request_switch(2, 0.0, 4.0, true, MusicTrigger3D.SwitchMode.IMMEDIATE, 1.0)

	var player_a: AudioStreamPlayer = mt._player_a
	var player_b: AudioStreamPlayer = mt._player_b
	var tween: Tween = mt._crossfade_tween
	assert_not_null(player_a, "Primary pooled player must be acquired.")
	assert_not_null(player_b, "Secondary pooled player must be acquired.")
	assert_true(
		is_instance_valid(tween) and tween.is_valid(),
		"Active crossfade tween must exist during transition."
	)
	assert_true(player_a.playing or player_b.playing, "Audio players must be playing before exit.")

	mt.queue_free()
	await wait_process_frames(2)

	assert_false(player_a.playing, "Primary pooled player must stop on MusicTrigger3D exit.")
	assert_false(player_b.playing, "Secondary pooled player must stop on MusicTrigger3D exit.")
	assert_false(tween.is_valid(), "Active crossfade tween must be killed on MusicTrigger3D exit.")


## Verifies _execute_transition() on an off-tree MusicTrigger3D falls back without null tween error.
func test_execute_transition_off_tree_falls_back_without_error() -> void:
	var mt: MusicTrigger3D = MusicTrigger3D.new()
	mt.name = "OffTreeMusicTrigger"
	mt.audio_stream = _make_test_stream(4.0)
	mt.crossfade_duration = 0.5
	add_child(mt)

	mt.play_section(1, 0.0, 4.0, true)
	var old_active: AudioStreamPlayer = mt._active_player
	var old_standby: AudioStreamPlayer = mt._standby_player
	assert_true(old_active.playing, "Initial active player must be playing.")

	# Remove from tree so Utilities.reset_tween() returns null, then re-attach players to test
	# off-tree _execute_transition() fallback directly.
	remove_child(mt)
	mt._ensure_players_initialized()
	old_active = mt._active_player
	old_standby = mt._standby_player
	old_active.stream = mt.audio_stream
	old_active.play(0.0)

	mt._queued_section = 2
	mt._queued_start_time = 0.0
	mt._queued_end_time = 4.0
	mt._queued_looping = true
	mt._queued_crossfade = 0.5
	mt._execute_transition()

	assert_null(mt._crossfade_tween, "Off-tree transition must not retain a tween.")
	assert_eq(mt._active_player, old_standby, "Standby player must become active on fallback.")
	assert_almost_eq(
		mt._active_player.volume_db,
		0.0,
		0.001,
		"New active player must switch to 0 dB immediately."
	)
	assert_false(
		old_active.playing, "Old active player must stop immediately on off-tree fallback."
	)

	mt._active_player.stop()
	mt.free()


## Verifies play_section() interrupts an active crossfade and stops _standby_player.
func test_play_section_interrupts_active_crossfade_and_stops_standby() -> void:
	var mt: MusicTrigger3D = MusicTrigger3D.new()
	mt.name = "CrossfadeInterruptTrigger"
	mt.audio_stream = _make_test_stream(4.0)
	add_child_autofree(mt)

	mt.play_section(1, 0.0, 4.0, true)
	mt.request_switch(2, 0.0, 4.0, true, MusicTrigger3D.SwitchMode.IMMEDIATE, 1.5)

	var active_tween: Tween = mt._crossfade_tween
	var standby_before: AudioStreamPlayer = mt._standby_player
	assert_true(
		is_instance_valid(active_tween) and active_tween.is_valid(),
		"Crossfade tween should be valid before play_section() interruption."
	)
	assert_true(
		standby_before.playing,
		"Standby player should still be fading out before play_section() interruption."
	)

	mt.play_section(3, 0.0, 4.0, true)

	assert_false(
		active_tween.is_valid(), "play_section() must kill any active crossfade tween immediately."
	)
	assert_null(mt._crossfade_tween, "play_section() must clear _crossfade_tween reference.")
	assert_false(
		standby_before.playing, "play_section() must stop _standby_player so only one track plays."
	)
	assert_true(mt._active_player.playing, "New section must play on _active_player.")
	assert_eq(mt._current_section, 3, "Current section index must update to 3.")


## Verifies _resolve_master_trigger() ignores freed connected_music_trigger and falls back cleanly.
func test_resolve_master_trigger_ignores_freed_connected_master() -> void:
	var freed_master: MusicTrigger3D = MusicTrigger3D.new()
	freed_master.name = "FreedMaster"
	freed_master.audio_stream = _make_test_stream(4.0)
	add_child(freed_master)

	var slave: MusicTrigger3D = MusicTrigger3D.new()
	slave.name = "SlaveTrigger"
	slave.connected_music_trigger = freed_master
	add_child_autofree(slave)

	assert_eq(
		slave._resolve_master_trigger(),
		freed_master,
		"Valid connected_music_trigger must resolve before freeing."
	)

	freed_master.free()

	assert_null(
		slave._resolve_master_trigger(),
		"Freed connected_music_trigger with no group fallback must resolve to null."
	)
	assert_null(
		slave.connected_music_trigger,
		"Freed connected_music_trigger reference must be cleared to null."
	)

	var fallback_master: MusicTrigger3D = MusicTrigger3D.new()
	fallback_master.name = "FallbackMaster"
	fallback_master.audio_stream = _make_test_stream(4.0)
	add_child_autofree(fallback_master)

	var second_freed: MusicTrigger3D = MusicTrigger3D.new()
	second_freed.name = "SecondFreedMaster"
	second_freed.audio_stream = _make_test_stream(4.0)
	add_child(second_freed)
	slave.connected_music_trigger = second_freed
	second_freed.free()

	assert_eq(
		slave._resolve_master_trigger(),
		fallback_master,
		"Freed connected_music_trigger must fall back to a valid master in TRIGGER_GROUP."
	)
	assert_null(
		slave.connected_music_trigger,
		"Freed connected_music_trigger reference must be cleared before group fallback."
	)
