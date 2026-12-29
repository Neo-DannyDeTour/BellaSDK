## Regression tests verifying off-thread [SaveManager] I/O, serialization, and [SceneTransition].
class_name TestSaveAsyncPipeline
extends GutTest


## Concrete SaveManager subclass for isolated test execution.
class ConcreteSaveManager:
	extends "res://core/save_manager.gd"


## Concrete SaveManager subclass with optional worker delay and deterministic write fault injection.
class FaultInjectableSaveManager:
	extends "res://core/save_manager.gd"

	## Optional worker-thread delay (ms) before writing to keep writes in-flight across frames.
	var write_delay_msec: int = 0
	## When true, the next encrypted data write writes partial temp bytes and returns false.
	var fail_next_dat_write: bool = false
	## When true, the next metadata write writes partial temp bytes and returns false.
	var fail_next_meta_write: bool = false

	## Overrides checked encrypted write to inject delay or simulated disk failure.
	func _threaded_write_data_checked(path: String, data: Dictionary, count: int) -> bool:
		if write_delay_msec > 0:
			OS.delay_msec(write_delay_msec)
		if fail_next_dat_write:
			fail_next_dat_write = false
			var partial: FileAccess = FileAccess.open(path, FileAccess.WRITE)
			if partial:
				partial.store_string("PARTIAL_FAILED_DAT")
				partial.close()
			return false
		return super._threaded_write_data_checked(path, data, count)

	## Overrides checked metadata write to inject simulated disk failure.
	func _write_metadata_file_checked(
		path: String,
		display_name: String,
		time_str: String,
		fav: bool,
		level_path: String,
		payload_checksum: String,
		is_autosave: bool = false
	) -> bool:
		if fail_next_meta_write:
			fail_next_meta_write = false
			var partial: FileAccess = FileAccess.open(path, FileAccess.WRITE)
			if partial:
				partial.store_string("{partial")
				partial.close()
			return false
		return super._write_metadata_file_checked(
			path, display_name, time_str, fav, level_path, payload_checksum, is_autosave
		)


## Minimal saveable node tracking saved and restored dictionary state.
class MockSaveableNode:
	extends Node

	## Arbitrary value serialized into save state.
	var score: int = 0
	## Arbitrary tag serialized into save state.
	var label: String = ""

	## Returns current state dictionary for SaveManager serialization.
	func get_save_data() -> Dictionary:
		return {"score": score, "label": label}

	## Restores node fields from loaded state dictionary.
	func load_save_data(data: Dictionary) -> void:
		score = int(data.get("score", 0))
		label = str(data.get("label", ""))


## The concrete save manager instance under test.
var save_manager: ConcreteSaveManager = null
## List of save IDs created during a test so after_each removes them cleanly.
var _created_save_ids: Array[String] = []


## Instantiates a fresh SaveManager before each test.
func before_each() -> void:
	save_manager = ConcreteSaveManager.new()
	add_child_autoqfree(save_manager)
	_created_save_ids.clear()


## Removes any save slot files created during the test.
func after_each() -> void:
	for sid: String in _created_save_ids:
		var base_path: String = save_manager.SAVES_DIR + "save_" + sid
		for ext: String in [".dat", ".meta", ".webp", ".dat.tmp", ".meta.tmp"]:
			if FileAccess.file_exists(base_path + ext):
				DirAccess.remove_absolute(base_path + ext)
	_created_save_ids.clear()


## Verifies chunked SHA-256 matches reference full-buffer SHA-256 across multiple 64 KiB chunks.
func test_chunked_sha256_multi_chunk_file() -> void:
	var test_path: String = save_manager.SAVES_DIR + "save_chunk_hash_test.dat"
	_created_save_ids.append("chunk_hash_test")

	var payload: PackedByteArray = PackedByteArray()
	payload.resize(150000)
	for i: int in range(payload.size()):
		payload[i] = (i * 31 + 7) % 256

	var file: FileAccess = FileAccess.open(test_path, FileAccess.WRITE)
	assert_not_null(file, "Multi-chunk test file should open for writing.")
	file.store_buffer(payload)
	file.close()

	var ref_ctx: HashingContext = HashingContext.new()
	assert_eq(ref_ctx.start(HashingContext.HASH_SHA256), OK)
	assert_eq(ref_ctx.update(payload), OK)
	var expected_hex: String = ref_ctx.finish().hex_encode()

	var actual_hex: String = save_manager.compute_file_sha256(test_path)
	assert_eq(actual_hex.length(), 64, "Digest must be a 64-character hex string.")
	assert_eq(actual_hex, expected_hex, "Chunked SHA-256 must match reference full-buffer hash.")


## Verifies create_save offloads writes, skips thumbnail when disabled, and loads back cleanly.
func test_create_save_off_thread_without_thumbnail_and_load_roundtrip() -> void:
	var sid: String = "async_roundtrip_" + str(Time.get_ticks_usec())
	_created_save_ids.append(sid)
	var base_path: String = save_manager.SAVES_DIR + "save_" + sid

	var saveable: MockSaveableNode = MockSaveableNode.new()
	saveable.name = "AsyncRoundtripNode"
	saveable.score = 420
	saveable.label = "checkpoint_alpha"
	saveable.add_to_group("saveable")
	add_child_autoqfree(saveable)

	var signal_info: Dictionary = {"count": 0, "on_main_thread": false}
	save_manager.save_completed.connect(
		func() -> void:
			signal_info["count"] = int(signal_info["count"]) + 1
			signal_info["on_main_thread"] = (OS.get_thread_caller_id() == OS.get_main_thread_id())
	)

	save_manager.create_save("Async Slot", false, sid, false)
	await save_manager.save_completed

	assert_eq(int(signal_info["count"]), 1, "save_completed must emit once.")
	assert_true(
		bool(signal_info["on_main_thread"]),
		"save_completed must be emitted on the main thread via call_deferred."
	)
	assert_true(FileAccess.file_exists(base_path + ".dat"), "Encrypted .dat must exist on disk.")
	assert_true(FileAccess.file_exists(base_path + ".meta"), "Metadata .meta must exist on disk.")
	assert_false(
		FileAccess.file_exists(base_path + ".webp"),
		"Thumbnail .webp must not be created when capture_thumbnail is false."
	)

	# Mutate node state and restore asynchronously via load_save_game.
	saveable.score = 0
	saveable.label = "mutated"
	await save_manager.load_save_game(base_path)

	assert_eq(saveable.score, 420, "Score should be restored from off-thread decrypted save.")
	assert_eq(saveable.label, "checkpoint_alpha", "Label should be restored accurately.")


## Verifies overlapping writes to the same slot serialize cleanly without file corruption.
func test_overlapping_writes_same_slot_serialize_cleanly() -> void:
	var sid: String = "async_overlap_" + str(Time.get_ticks_usec())
	_created_save_ids.append(sid)
	var base_path: String = save_manager.SAVES_DIR + "save_" + sid

	var saveable: MockSaveableNode = MockSaveableNode.new()
	saveable.name = "AsyncOverlapNode"
	saveable.add_to_group("saveable")
	add_child_autoqfree(saveable)

	var completed_box: Dictionary = {"count": 0}
	save_manager.save_completed.connect(
		func() -> void: completed_box["count"] = int(completed_box["count"]) + 1
	)

	saveable.score = 11
	saveable.label = "first_write"
	save_manager.create_save("First", false, sid, false)

	saveable.score = 99
	saveable.label = "second_write"
	save_manager.create_save("Second", true, sid, false)

	while int(completed_box["count"]) < 2:
		await save_manager.save_completed

	assert_eq(int(completed_box["count"]), 2, "Both serialized writes must emit save_completed.")

	saveable.score = -1
	saveable.label = "cleared"
	await save_manager.load_save_game(base_path)

	assert_eq(saveable.score, 99, "Second serialized write must win cleanly.")
	assert_eq(saveable.label, "second_write", "Final persisted label must match second write.")


## Verifies off-thread load validation rejects tampered payloads and leaves node state untouched.
func test_off_thread_load_rejects_tampered_checksum() -> void:
	var sid: String = "async_tamper_" + str(Time.get_ticks_usec())
	_created_save_ids.append(sid)
	var base_path: String = save_manager.SAVES_DIR + "save_" + sid

	var saveable: MockSaveableNode = MockSaveableNode.new()
	saveable.name = "AsyncTamperNode"
	saveable.score = 777
	saveable.label = "original"
	saveable.add_to_group("saveable")
	add_child_autoqfree(saveable)

	save_manager.create_save("Tamper Test", false, sid, false)
	await save_manager.save_completed

	# Tamper with the .dat file bytes on disk.
	var dat_path: String = base_path + ".dat"
	var read_file: FileAccess = FileAccess.open(dat_path, FileAccess.READ)
	assert_not_null(read_file)
	var bytes: PackedByteArray = read_file.get_buffer(read_file.get_length())
	read_file.close()
	bytes[bytes.size() - 1] = bytes[bytes.size() - 1] ^ 0xFF
	var write_file: FileAccess = FileAccess.open(dat_path, FileAccess.WRITE)
	assert_not_null(write_file)
	write_file.store_buffer(bytes)
	write_file.close()

	saveable.score = 123
	saveable.label = "untouched"
	await save_manager.load_save_game(base_path)

	assert_push_warning("Checksum mismatch", "Tampered save must log checksum mismatch warning.")
	assert_eq(saveable.score, 123, "Tampered load must not overwrite node score.")
	assert_eq(saveable.label, "untouched", "Tampered load must not overwrite node label.")


## Verifies update_save_meta reuses stored checksum and level_path without re-hashing dat.
func test_update_save_meta_reuses_stored_checksum() -> void:
	var sid: String = "meta_reuse_" + str(Time.get_ticks_usec())
	_created_save_ids.append(sid)
	var meta_path: String = save_manager.SAVES_DIR + "save_" + sid + ".meta"
	var sentinel_checksum: String = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
	var original_level: String = "res://levels/level_01.tscn"

	var meta_file: FileAccess = FileAccess.open(meta_path, FileAccess.WRITE)
	assert_not_null(meta_file)
	meta_file.store_string(
		JSON.stringify(
			{
				"name": "Initial",
				"timestamp": "2026-12-12T00:00:00",
				"is_favorite": false,
				"level_path": original_level,
				"checksum": sentinel_checksum
			}
		)
	)
	meta_file.close()

	save_manager.update_save_meta(sid, "Renamed", true)

	var updated_file: FileAccess = FileAccess.open(meta_path, FileAccess.READ)
	assert_not_null(updated_file)
	var parsed: Variant = JSON.parse_string(updated_file.get_as_text())
	updated_file.close()
	assert_true(parsed is Dictionary)
	var updated_meta: Dictionary = parsed if parsed is Dictionary else {}
	assert_eq(str(updated_meta.get("name", "")), "Renamed")
	assert_true(bool(updated_meta.get("is_favorite", false)))
	assert_eq(
		str(updated_meta.get("checksum", "")),
		sentinel_checksum,
		"update_save_meta must preserve stored checksum without re-hashing."
	)
	assert_eq(
		str(updated_meta.get("level_path", "")),
		original_level,
		"update_save_meta must preserve stored level_path."
	)


## Verifies SceneTransition exposes scene_swapped and transition_failed signals.
func test_scene_transition_exposes_hooks() -> void:
	assert_true(
		SceneTransition.has_signal(&"scene_swapped"),
		"SceneTransition must expose scene_swapped signal for post-swap state restoration."
	)
	assert_true(
		SceneTransition.has_signal(&"transition_failed"),
		"SceneTransition must expose transition_failed signal for error recovery."
	)


## Verifies load_save_game resumes cleanly instead of hanging when an in-flight write fails.
func test_load_save_game_resumes_after_failed_in_flight_write() -> void:
	var mgr: FaultInjectableSaveManager = FaultInjectableSaveManager.new()
	add_child_autoqfree(mgr)
	mgr.write_delay_msec = 40
	mgr.fail_next_dat_write = true

	var sid: String = "async_fail_wake_" + str(Time.get_ticks_usec())
	_created_save_ids.append(sid)
	var base_path: String = mgr.SAVES_DIR + "save_" + sid

	var save_completed_count: Array[int] = [0]
	var save_failed_keys: Array[String] = []
	var load_failed_keys: Array[String] = []
	mgr.save_completed.connect(func() -> void: save_completed_count[0] += 1)
	mgr.save_failed.connect(func(reason: String) -> void: save_failed_keys.append(reason))
	mgr.load_failed.connect(
		func(reason: String, _bp: String) -> void: load_failed_keys.append(reason)
	)

	mgr.create_save("Doomed Slot", false, sid, false)
	assert_true(
		mgr._active_write_tasks.has(base_path),
		"Background write task must be active before load_save_game awaits it."
	)

	var loaded: bool = await mgr.load_save_game(base_path)
	assert_push_error("Failed to write save data file", "Failed write should log an error.")
	assert_push_warning("Missing save file set", "Loading missing failed slot should warn.")
	assert_false(loaded, "load_save_game must return false when new slot write failed.")
	assert_eq(save_completed_count[0], 0, "save_completed must not emit on failed write.")
	assert_eq(
		save_failed_keys, [mgr.ERR_SAVE_WRITE_DATA], "save_failed must emit ERR_SAVE_WRITE_DATA."
	)
	assert_eq(
		load_failed_keys,
		[mgr.ERR_LOAD_MISSING_FILES],
		"load_failed must emit ERR_LOAD_MISSING_FILES after waking."
	)
	assert_false(
		FileAccess.file_exists(base_path + ".dat.tmp"),
		"Temporary .dat.tmp must be removed after failed write."
	)
	assert_false(
		FileAccess.file_exists(base_path + ".meta.tmp"),
		"Temporary .meta.tmp must be removed after failed write."
	)


## Verifies failed slot overwrites keep prior .dat/.meta intact, clean .tmp, and emit save_failed.
func test_failed_overwrite_preserves_prior_slot_and_cleans_temp_files() -> void:
	var mgr: FaultInjectableSaveManager = FaultInjectableSaveManager.new()
	add_child_autoqfree(mgr)

	var sid: String = "async_overwrite_fail_" + str(Time.get_ticks_usec())
	_created_save_ids.append(sid)
	var base_path: String = mgr.SAVES_DIR + "save_" + sid
	var dat_path: String = base_path + ".dat"
	var meta_path: String = base_path + ".meta"

	var saveable: MockSaveableNode = MockSaveableNode.new()
	saveable.name = "OverwritePreserveNode"
	saveable.score = 111
	saveable.label = "version_one"
	saveable.add_to_group("saveable")
	add_child_autoqfree(saveable)

	mgr.create_save("Version One", false, sid, false)
	await mgr.save_completed

	var orig_dat_hash: String = mgr.compute_file_sha256(dat_path)
	var orig_meta_file: FileAccess = FileAccess.open(meta_path, FileAccess.READ)
	assert_not_null(orig_meta_file)
	var orig_meta_text: String = orig_meta_file.get_as_text()
	orig_meta_file.close()

	var completed_count: Array[int] = [0]
	var failed_keys: Array[String] = []
	mgr.save_completed.connect(func() -> void: completed_count[0] += 1)
	mgr.save_failed.connect(func(reason: String) -> void: failed_keys.append(reason))

	# 1. Fail encrypted data write during overwrite while load_save_game awaits completion.
	mgr.write_delay_msec = 40
	mgr.fail_next_dat_write = true
	saveable.score = 222
	saveable.label = "version_two"
	mgr.create_save("Version Two", true, sid, false)

	var loaded_prior: bool = await mgr.load_save_game(base_path)
	assert_push_error("Failed to write save data file", "Failed dat overwrite should log error.")
	assert_true(
		loaded_prior, "load_save_game must wake after failed overwrite and load intact prior save."
	)
	assert_eq(completed_count[0], 0, "Failed dat overwrite must never emit save_completed.")
	assert_eq(
		failed_keys,
		[mgr.ERR_SAVE_WRITE_DATA],
		"Failed dat overwrite must emit ERR_SAVE_WRITE_DATA."
	)
	assert_eq(saveable.score, 111, "Prior save score must be restored intact.")
	assert_eq(saveable.label, "version_one", "Prior save label must be restored intact.")
	assert_eq(
		mgr.compute_file_sha256(dat_path),
		orig_dat_hash,
		"Prior .dat contents must remain unchanged after failed dat overwrite."
	)
	var after_dat_fail_meta: FileAccess = FileAccess.open(meta_path, FileAccess.READ)
	assert_not_null(after_dat_fail_meta)
	assert_eq(
		after_dat_fail_meta.get_as_text(),
		orig_meta_text,
		"Prior .meta contents must remain unchanged after failed dat overwrite."
	)
	after_dat_fail_meta.close()
	assert_false(FileAccess.file_exists(dat_path + ".tmp"), "No leftover .dat.tmp allowed.")
	assert_false(FileAccess.file_exists(meta_path + ".tmp"), "No leftover .meta.tmp allowed.")

	# 2. Fail metadata write during overwrite after temp .dat write succeeded.
	mgr.write_delay_msec = 0
	mgr.fail_next_meta_write = true
	saveable.score = 333
	saveable.label = "version_three"
	mgr.create_save("Version Three", true, sid, false)
	await mgr.save_write_finished
	assert_push_error("Failed to write save metadata file", "Failed meta overwrite should log.")

	assert_eq(completed_count[0], 0, "Failed meta overwrite must never emit save_completed.")
	assert_eq(
		failed_keys,
		[mgr.ERR_SAVE_WRITE_DATA, mgr.ERR_SAVE_WRITE_META],
		"Failed meta overwrite must emit ERR_SAVE_WRITE_META."
	)
	assert_eq(
		mgr.compute_file_sha256(dat_path),
		orig_dat_hash,
		"Prior .dat must remain unchanged when .meta write fails."
	)
	var after_meta_fail_file: FileAccess = FileAccess.open(meta_path, FileAccess.READ)
	assert_not_null(after_meta_fail_file)
	assert_eq(
		after_meta_fail_file.get_as_text(),
		orig_meta_text,
		"Prior .meta must remain unchanged when .meta write fails."
	)
	after_meta_fail_file.close()
	assert_false(FileAccess.file_exists(dat_path + ".tmp"), "No leftover .dat.tmp after meta fail.")
	assert_false(
		FileAccess.file_exists(meta_path + ".tmp"), "No leftover .meta.tmp after meta fail."
	)


## Verifies update_save_meta serializes behind an in-flight background save without race/corruption.
func test_concurrent_update_save_meta_preserves_checksum_and_latest_fields() -> void:
	var mgr: FaultInjectableSaveManager = FaultInjectableSaveManager.new()
	add_child_autoqfree(mgr)
	mgr.write_delay_msec = 50

	var sid: String = "async_meta_race_" + str(Time.get_ticks_usec())
	_created_save_ids.append(sid)
	var base_path: String = mgr.SAVES_DIR + "save_" + sid
	var dat_path: String = base_path + ".dat"
	var meta_path: String = base_path + ".meta"

	var saveable: MockSaveableNode = MockSaveableNode.new()
	saveable.name = "ConcurrentMetaNode"
	saveable.score = 555
	saveable.label = "concurrent_payload"
	saveable.add_to_group("saveable")
	add_child_autoqfree(saveable)

	mgr.create_save("Initial Slot Name", false, sid, false)
	assert_true(
		mgr._active_write_tasks.has(base_path),
		"Background save task must be active when update_save_meta is called."
	)
	mgr.update_save_meta(sid, "Renamed While Saving", true)
	assert_true(
		mgr._pending_write_jobs.has(base_path),
		"update_save_meta must queue behind the active write task."
	)

	await mgr.save_write_finished

	var meta_file: FileAccess = FileAccess.open(meta_path, FileAccess.READ)
	assert_not_null(meta_file, "Metadata file must exist after serialized save + meta update.")
	var parsed: Variant = JSON.parse_string(meta_file.get_as_text())
	meta_file.close()
	assert_true(parsed is Dictionary, "Metadata JSON must remain valid.")
	var meta_dict: Dictionary = parsed as Dictionary
	assert_eq(
		str(meta_dict.get("name", "")),
		"Renamed While Saving",
		"Queued metadata rename must be preserved after background save completes."
	)
	assert_true(
		bool(meta_dict.get("is_favorite", false)),
		"Queued favorite flag must be preserved after background save completes."
	)
	var expected_checksum: String = mgr.compute_file_sha256(dat_path)
	assert_eq(
		str(meta_dict.get("checksum", "")),
		expected_checksum,
		"Metadata checksum must match the committed .dat file."
	)
	assert_false(FileAccess.file_exists(meta_path + ".tmp"), "No leftover .meta.tmp allowed.")

	saveable.score = 0
	saveable.label = "mutated"
	var loaded: bool = await mgr.load_save_game(base_path)
	assert_true(loaded, "Slot must load cleanly after concurrent update_save_meta.")
	assert_eq(saveable.score, 555, "Saved score must restore intact.")
	assert_eq(saveable.label, "concurrent_payload", "Saved label must restore intact.")


## Verifies traversal and empty save IDs are rejected by create_save, update_save_meta, and delete.
func test_invalid_and_traversal_save_ids_are_rejected() -> void:
	assert_true(save_manager.is_valid_save_id("quicksave"))
	assert_true(save_manager.is_valid_save_id("slot_42"))
	assert_false(save_manager.is_valid_save_id(""))
	assert_false(save_manager.is_valid_save_id("   "))
	assert_false(save_manager.is_valid_save_id("../escape"))
	assert_false(save_manager.is_valid_save_id("foo/bar"))
	assert_false(save_manager.is_valid_save_id("foo\\bar"))

	var completed_count: Array[int] = [0]
	var failed_reasons: Array[String] = []
	save_manager.save_completed.connect(func() -> void: completed_count[0] += 1)
	save_manager.save_failed.connect(func(reason: String) -> void: failed_reasons.append(reason))

	var bad_ids: Array[String] = ["../escape", "foo/bar", "foo\\bar", "   "]
	for bad_id: String in bad_ids:
		save_manager.create_save("Bad Save", false, bad_id, false)
		save_manager.update_save_meta(bad_id, "Bad Rename", true)
		assert_false(
			save_manager.delete_save(bad_id), "delete_save must reject invalid ID: " + bad_id
		)

	assert_eq(
		failed_reasons.size(),
		bad_ids.size(),
		"create_save must emit save_failed for each invalid existing_id."
	)
	assert_eq(completed_count[0], 0, "create_save must never emit save_completed for invalid IDs.")
	assert_false(
		FileAccess.file_exists("user://escape.dat"),
		"Traversal ID must not write files outside SAVES_DIR."
	)
	assert_false(
		FileAccess.file_exists("user://escape.meta"),
		"Traversal ID must not write metadata outside SAVES_DIR."
	)
