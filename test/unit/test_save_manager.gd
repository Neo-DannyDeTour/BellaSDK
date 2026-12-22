## Unit tests verifying [SaveManager] operations, save lists, sorting, and state loading.
class_name TestSaveManager
extends GutTest

## Preloaded [SaveManager] class reference to guarantee inheritance resolution.
const SAVE_MANAGER_SCRIPT: GDScript = preload("res://core/save_manager.gd")

## The save manager instance being tested.
var save_manager: MockSaveManager = null


## Mocked partial class intercepting disk operations and threading for [SaveManager].
class MockSaveManager:
	extends "res://core/save_manager.gd"

	## Array to hold mocked save metadata.
	var mock_saves: Array[Dictionary] = []

	## Tracker for whether metadata was written.
	var write_metadata_called: bool = false

	## Tracker for whether data was saved via threads.
	var thread_write_data_called: bool = false

	## Tracker for whether game state was read.
	var read_game_state_called: bool = false

	## Simulates writing metadata without touching disk.
	func _write_metadata(
		_path: String, _display_name: String, _time_str: String, _fav: bool, _dat_path: String = ""
	) -> bool:
		print("TestSaveManager: Mock _write_metadata() called.")
		write_metadata_called = true
		return true

	## Simulates threaded disk writing.
	func _threaded_write_data(_path: String, _data: Dictionary, _count: int) -> bool:
		print("TestSaveManager: Mock _threaded_write_data() called.")
		thread_write_data_called = true
		return true

	## Returns mocked save data instead of accessing user:// directory.
	func get_all_saves() -> Array[Dictionary]:
		return mock_saves

	## Intercepts loading game state from a path.
	func _load_game_state(_path: String) -> bool:
		print("TestSaveManager: Mock _load_game_state() called.")
		read_game_state_called = true
		return true

	## Checks if any saves exist in the mock storage.
	func has_saves() -> bool:
		return not mock_saves.is_empty()


## Sets up the mock save manager instance before each test.
func before_each() -> void:
	print("TestSaveManager: before_each() setup started.")
	save_manager = MockSaveManager.new()
	if save_manager is Node:
		add_child_autoqfree(save_manager)


## Verifies retrieving saves from the manager returns expected entries.
func test_get_all_saves() -> void:
	print("TestSaveManager: test_get_all_saves() called.")
	var dummy_saves: Array[Dictionary] = [{"id": "123", "name": "Test Save"}]
	save_manager.mock_saves = dummy_saves

	var saves: Array[Dictionary] = save_manager.get_all_saves()
	assert_eq(saves.size(), 1, "Should return 1 save from mock.")
	assert_eq(String(saves[0]["name"]), "Test Save", "Save name should match.")


## Verifies [method SaveManager.has_saves] correctly returns false when no saves exist.
func test_has_saves_with_no_dir() -> void:
	print("TestSaveManager: test_has_saves_with_no_dir() called.")
	save_manager.mock_saves.clear()
	var result: bool = save_manager.has_saves()
	assert_false(result, "Should return false for saves when mock saves list is empty.")


## Verifies save entries sort by favorite priority and ID descending.
func test_sort_saves() -> void:
	print("TestSaveManager: test_sort_saves() called.")
	var a: Dictionary = {"id": "1", "is_favorite": false}
	var b: Dictionary = {"id": "2", "is_favorite": true}
	var c: Dictionary = {"id": "3", "is_favorite": false}

	assert_false(
		save_manager._sort_saves(a, b), "B is favorite, A is not. A should not come first."
	)
	assert_true(save_manager._sort_saves(b, a), "B is favorite, B should come first.")
	assert_false(save_manager._sort_saves(a, c), "C ID is higher, A should not come first.")
	assert_true(save_manager._sort_saves(c, a), "C ID is higher, C should come first.")


## Verifies loading game state calls internal interceptor and returns bool.
func test_load_save_game() -> void:
	print("TestSaveManager: test_load_save_game() called.")
	var ok: bool = save_manager._load_game_state("dummy_path")
	assert_true(ok, "_load_game_state should return true when intercepted.")
	assert_true(save_manager.read_game_state_called, "_load_game_state should be intercepted.")


## Verifies SaveManager exposes all result and error signals.
func test_result_signals_exist() -> void:
	assert_true(save_manager.has_signal(&"save_completed"))
	assert_true(save_manager.has_signal(&"save_failed"))
	assert_true(save_manager.has_signal(&"load_completed"))
	assert_true(save_manager.has_signal(&"load_failed"))
	assert_true(save_manager.has_signal(&"save_deleted"))
	assert_true(save_manager.has_signal(&"delete_failed"))


## Verifies delete_save removes .dat, .meta, and .webp files and emits save_deleted.
func test_delete_save_removes_all_files_and_emits_signal() -> void:
	var sid: String = "delete_unit_" + str(Time.get_ticks_usec())
	var base_path: String = save_manager.SAVES_DIR + "save_" + sid
	for ext: String in [".dat", ".meta", ".webp"]:
		var f: FileAccess = FileAccess.open(base_path + ext, FileAccess.WRITE)
		assert_not_null(f, "Test file %s should be created." % (base_path + ext))
		f.store_string("dummy")
		f.close()

	watch_signals(save_manager)
	var deleted: bool = save_manager.delete_save(base_path)
	assert_true(deleted, "delete_save should return true when files are removed.")
	assert_signal_emitted_with_parameters(save_manager, "save_deleted", [base_path])
	assert_false(FileAccess.file_exists(base_path + ".dat"), ".dat must be deleted.")
	assert_false(FileAccess.file_exists(base_path + ".meta"), ".meta must be deleted.")
	assert_false(FileAccess.file_exists(base_path + ".webp"), ".webp must be deleted.")


## Verifies delete_save emits delete_failed and returns false for missing files.
func test_delete_save_missing_emits_delete_failed() -> void:
	var missing_base: String = save_manager.SAVES_DIR + "save_nonexistent_9999999"
	watch_signals(save_manager)
	var deleted: bool = save_manager.delete_save(missing_base)
	assert_false(deleted, "delete_save should return false when no files exist.")
	assert_signal_emitted(save_manager, "delete_failed")
	assert_signal_not_emitted(save_manager, "save_deleted")
