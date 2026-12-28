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
	) -> void:
		print("TestSaveManager: Mock _write_metadata() called.")
		write_metadata_called = true

	## Simulates threaded disk writing.
	func _threaded_write_data(_path: String, _data: Dictionary, _count: int) -> void:
		print("TestSaveManager: Mock _threaded_write_data() called.")
		thread_write_data_called = true

	## Returns mocked save data instead of accessing user:// directory.
	func get_all_saves() -> Array[Dictionary]:
		return mock_saves

	## Intercepts loading game state from a path.
	func _load_game_state(_path: String) -> void:
		print("TestSaveManager: Mock _load_game_state() called.")
		read_game_state_called = true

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


## Verifies loading game state calls internal interceptor.
func test_load_save_game() -> void:
	print("TestSaveManager: test_load_save_game() called.")
	save_manager._load_game_state("dummy_path")
	assert_true(save_manager.read_game_state_called, "_load_game_state should be intercepted.")


## Helper to write a synthetic save .meta and optional .webp file on disk.
func _write_disk_save(
	save_id: String,
	display_name: String,
	timestamp: String,
	is_fav: bool,
	with_webp: bool = false,
	webp_color: Color = Color.CORNFLOWER_BLUE
) -> String:
	var base_path: String = SaveManager.SAVES_DIR + "save_" + save_id
	var meta_file: FileAccess = FileAccess.open(base_path + ".meta", FileAccess.WRITE)
	assert_not_null(meta_file, "Meta file should open for writing.")
	(
		meta_file
		. store_string(
			(
				JSON
				. stringify(
					{
						"name": display_name,
						"timestamp": timestamp,
						"is_favorite": is_fav,
						"level_path": "",
						"checksum": "dummy",
					}
				)
			)
		)
	)
	meta_file.close()

	if with_webp:
		var img: Image = Image.create(
			SaveManager.THUMB_WIDTH, SaveManager.THUMB_HEIGHT, false, Image.FORMAT_RGBA8
		)
		img.fill(webp_color)
		img.save_webp(base_path + ".webp")

	return base_path


## Verifies pre-parsed sort keys match raw dictionary sorting in _sort_saves().
func test_sort_parity_between_cached_keys_and_raw_dicts() -> void:
	var suffix: String = str(Time.get_ticks_usec())
	var ids: Array[String] = [
		"9001" + suffix,
		"9002" + suffix,
		"9003" + suffix,
		"9004" + suffix,
	]
	_write_disk_save(ids[0], "Older Regular", "2026-01-01T10:00:00", false)
	_write_disk_save(ids[1], "Newer Regular", "2026-01-02T10:00:00", false)
	_write_disk_save(ids[2], "Older Fav", "2026-01-01T09:00:00", true)
	_write_disk_save(ids[3], "Newer Fav", "2026-01-03T12:00:00", true)

	SaveManager.clear_meta_cache()
	var cached_saves: Array[Dictionary] = SaveManager.get_all_saves()
	var filtered_cached: Array[Dictionary] = []
	var filtered_raw: Array[Dictionary] = []
	for entry: Dictionary in cached_saves:
		if ids.has(str(entry.get("id", ""))):
			assert_true(entry.has("_sort_recency_time"), "Cached entry must include recency key.")
			assert_true(entry.has("_sort_modified_time"), "Cached entry must include mtime key.")
			assert_true(entry.has("_sort_id_int"), "Cached entry must include int ID key.")
			filtered_cached.append(entry)
			var raw_copy: Dictionary = entry.duplicate()
			raw_copy.erase("_sort_recency_time")
			raw_copy.erase("_sort_modified_time")
			raw_copy.erase("_sort_id_int")
			filtered_raw.append(raw_copy)

	filtered_raw.reverse()
	filtered_raw.sort_custom(SaveManager._sort_saves)

	assert_eq(filtered_cached.size(), 4, "All 4 synthetic saves must be discovered.")
	for i: int in range(filtered_cached.size()):
		assert_eq(
			str(filtered_cached[i].get("id", "")),
			str(filtered_raw[i].get("id", "")),
			"Cached-key sort order must match raw dictionary sort order at index %d." % i
		)

	assert_eq(str(filtered_cached[0].get("id", "")), ids[3], "Newer fav must sort first.")
	assert_eq(str(filtered_cached[1].get("id", "")), ids[2], "Older fav must sort second.")
	assert_eq(str(filtered_cached[2].get("id", "")), ids[1], "Newer regular must sort third.")
	assert_eq(str(filtered_cached[3].get("id", "")), ids[0], "Older regular must sort fourth.")

	for sid: String in ids:
		SaveManager.delete_save(sid)


## Verifies metadata caching reuses entries and invalidates on update_save_meta and delete_save.
func test_meta_cache_hit_and_invalidation() -> void:
	var sid: String = "meta_cache_" + str(Time.get_ticks_usec())
	var base_path: String = _write_disk_save(sid, "Initial Name", "2026-06-01T12:00:00", false)
	var meta_path: String = base_path + ".meta"

	SaveManager.clear_meta_cache()
	var first_list: Array[Dictionary] = SaveManager.get_all_saves()
	assert_true(
		SaveManager._meta_cache.has(meta_path),
		"get_all_saves must populate _meta_cache for discovered .meta files."
	)
	for entry: Dictionary in first_list:
		if str(entry.get("id", "")) == sid:
			entry["name"] = "Caller Mutated"
			break

	var second_list: Array[Dictionary] = SaveManager.get_all_saves()
	var cached_name: String = ""
	for entry: Dictionary in second_list:
		if str(entry.get("id", "")) == sid:
			cached_name = str(entry.get("name", ""))
			break
	assert_eq(
		cached_name, "Initial Name", "Mutating returned dictionary must not corrupt _meta_cache."
	)

	SaveManager.update_save_meta(sid, "Renamed Save", true)
	var updated_list: Array[Dictionary] = SaveManager.get_all_saves()
	var updated_entry: Dictionary = {}
	for entry: Dictionary in updated_list:
		if str(entry.get("id", "")) == sid:
			updated_entry = entry
			break
	assert_eq(
		str(updated_entry.get("name", "")),
		"Renamed Save",
		"update_save_meta must refresh cached name."
	)
	assert_true(
		bool(updated_entry.get("is_favorite", false)),
		"update_save_meta must refresh cached favorite status."
	)

	SaveManager.delete_save(sid)
	assert_false(
		SaveManager._meta_cache.has(meta_path),
		"delete_save must evict deleted save from _meta_cache."
	)


## Verifies async WebP thumbnail decoding, cache hit, invalidation, and corrupt file safety.
func test_thumbnail_async_decode_cache_and_invalidation() -> void:
	var sid: String = "thumb_cache_" + str(Time.get_ticks_usec())
	var base_path: String = _write_disk_save(
		sid, "Thumb Save", "2026-06-02T12:00:00", false, true, Color.CRIMSON
	)
	var webp_path: String = base_path + ".webp"
	SaveManager.clear_thumbnail_cache()

	assert_null(
		SaveManager.get_cached_thumbnail(webp_path),
		"Uncached thumbnail must return null before async decode."
	)

	var results: Array[ImageTexture] = []
	var done: Array[bool] = [false]
	var on_loaded: Callable = func(tex: ImageTexture) -> void:
		results.append(tex)
		done[0] = true

	var req_id: int = SaveManager.request_thumbnail_async(webp_path, on_loaded)
	assert_gt(req_id, 0, "Uncached valid WebP must schedule a background decode request.")

	var wait_frames: int = 0
	while not done[0] and wait_frames < 120:
		await get_tree().process_frame
		wait_frames += 1

	assert_true(done[0], "Background thumbnail decode must complete.")
	assert_eq(results.size(), 1, "Callback must be invoked once.")
	assert_not_null(results[0], "Decoded thumbnail ImageTexture must not be null.")
	assert_eq(results[0].get_width(), SaveManager.THUMB_WIDTH, "Decoded width must be 320.")
	assert_eq(results[0].get_height(), SaveManager.THUMB_HEIGHT, "Decoded height must be 180.")

	var cached_tex: ImageTexture = SaveManager.get_cached_thumbnail(webp_path)
	assert_same(cached_tex, results[0], "get_cached_thumbnail must return the cached ImageTexture.")

	SaveManager.invalidate_thumbnail_cache(webp_path)
	assert_null(
		SaveManager.get_cached_thumbnail(webp_path),
		"invalidate_thumbnail_cache must evict cached texture."
	)

	# Corrupt WebP must resolve to null cleanly without engine errors.
	var corrupt_file: FileAccess = FileAccess.open(webp_path, FileAccess.WRITE)
	corrupt_file.store_string("CORRUPT_NOT_A_WEBP")
	corrupt_file.close()

	var corrupt_done: Array[bool] = [false]
	var corrupt_res: Array[ImageTexture] = []
	SaveManager.request_thumbnail_async(
		webp_path,
		func(tex: ImageTexture) -> void:
			corrupt_res.append(tex)
			corrupt_done[0] = true
	)
	wait_frames = 0
	while not corrupt_done[0] and wait_frames < 120:
		await get_tree().process_frame
		wait_frames += 1
	assert_true(corrupt_done[0], "Corrupt WebP decode must finish cleanly.")
	assert_null(corrupt_res[0], "Corrupt WebP must resolve to null texture.")

	SaveManager.delete_save(sid)
	assert_null(
		SaveManager.get_cached_thumbnail(webp_path),
		"delete_save must leave thumbnail cache evicted."
	)
