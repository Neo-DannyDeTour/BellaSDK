## Regression tests verifying off-thread [SaveManager] I/O, serialization, and [SceneTransition].
class_name TestSaveAsyncPipeline
extends GutTest


## Concrete SaveManager subclass for isolated test execution.
class ConcreteSaveManager:
	extends "res://core/save_manager.gd"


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
		for ext: String in [".dat", ".meta", ".webp"]:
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
