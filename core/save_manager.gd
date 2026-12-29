## Global autoload managing binary game state serialization and disk save files.
extends Node

## Emitted when save sequence finishes writing to disk.
signal save_completed

## Emitted when saving fails during disk write or metadata serialization.
signal save_failed(reason: String)

## Emitted when loading a save fails due to missing, tampered, or invalid files.
signal load_failed(reason: String, base_path: String)

## Emitted after a save game has been loaded and its state restored.
signal load_completed(base_path: String, same_level: bool)

## Emitted on the main thread when a background load validation task finishes.
signal load_task_finished(request_id: int)

## Emitted on the main thread when a background write task for a slot finishes.
signal save_write_finished(base_path: String, succeeded: bool)

## Encryption password string for binary save payloads.
const ENCRYPTION_KEY: String = "bella_sec_v1_99238"
## Magic 32-bit header ("GTEC" little-endian) identifying Godot encrypted files.
const ENCRYPTED_MAGIC: int = 0x43455447
## Godot FileAccessEncrypted 32-bit magic header ("GDEC" little-endian).
const GODOT_ENCRYPTED_MAGIC: int = 0x43454447
## Directory storing serialized save files.
const SAVES_DIR: String = "user://saves/"
## Fixed slot identifier used for quicksave and quickload operations.
const QUICKSAVE_ID: String = "quicksave"
## Slot identifier prefix used for rolling autosave slots.
const AUTOSAVE_PREFIX: String = "autosave_"
## Default maximum number of rolling autosave slots retained on disk.
const AUTOSAVE_MAX_SLOTS: int = 3
## Thumbnail pixel width for save slots.
const THUMB_WIDTH: int = 320
## Thumbnail pixel height for save slots.
const THUMB_HEIGHT: int = 180
## Fixed streaming buffer size (64 KiB) for chunked SHA-256 file hashing.
const HASH_CHUNK_SIZE: int = 65536

## Structured translation key for generic save failures.
const ERR_SAVE_FAILED: String = "SAVE_ERR_GENERIC"
## Structured translation key when writing encrypted save data fails.
const ERR_SAVE_WRITE_DATA: String = "SAVE_ERR_WRITE_DATA"
## Structured translation key when writing save metadata JSON fails.
const ERR_SAVE_WRITE_META: String = "SAVE_ERR_WRITE_META"

## Structured translation key for generic load failures.
const ERR_LOAD_FAILED: String = "LOAD_ERR_GENERIC"
## Structured translation key when save data or metadata files are missing.
const ERR_LOAD_MISSING_FILES: String = "LOAD_ERR_MISSING_FILES"
## Structured translation key when a save file lacks the expected encrypted header.
const ERR_LOAD_INVALID_HEADER: String = "LOAD_ERR_INVALID_HEADER"
## Structured translation key when opening/decrypting a save file fails.
const ERR_LOAD_DECRYPT_FAILED: String = "LOAD_ERR_DECRYPT_FAILED"
## Structured translation key when deserialized save state fails validation.
const ERR_LOAD_INVALID_STATE: String = "LOAD_ERR_INVALID_STATE"
## Structured translation key when quickload is invoked without an existing quicksave slot.
const ERR_LOAD_NO_QUICKSAVE: String = "LOAD_ERR_NO_QUICKSAVE"
## Structured translation key when opening a save metadata file fails.
const ERR_LOAD_META_READ_FAILED: String = "LOAD_ERR_META_READ_FAILED"
## Structured translation key when save metadata JSON cannot be parsed or is malformed.
const ERR_LOAD_META_INVALID: String = "LOAD_ERR_META_INVALID"
## Structured translation key when save metadata is missing a SHA-256 checksum.
const ERR_LOAD_CHECKSUM_MISSING: String = "LOAD_ERR_CHECKSUM_MISSING"
## Structured translation key when save data fails SHA-256 checksum verification.
const ERR_LOAD_CHECKSUM_MISMATCH: String = "LOAD_ERR_CHECKSUM_MISMATCH"
## Structured translation key when save metadata references an invalid level scene path.
const ERR_LOAD_INVALID_LEVEL: String = "LOAD_ERR_INVALID_LEVEL"
## Structured translation key when transitioning to the saved level scene fails.
const ERR_LOAD_SCENE_CHANGE_FAILED: String = "LOAD_ERR_SCENE_CHANGE_FAILED"
## Structured translation key when SceneTransition is already busy during load.
const ERR_LOAD_TRANSITION_BUSY: String = "LOAD_ERR_TRANSITION_BUSY"

## Canonical list of all structured translation keys emitted via save_failed and load_failed.
const KNOWN_ERROR_KEYS: Array[String] = [
	ERR_SAVE_FAILED,
	ERR_SAVE_WRITE_DATA,
	ERR_SAVE_WRITE_META,
	ERR_LOAD_FAILED,
	ERR_LOAD_MISSING_FILES,
	ERR_LOAD_INVALID_HEADER,
	ERR_LOAD_DECRYPT_FAILED,
	ERR_LOAD_INVALID_STATE,
	ERR_LOAD_NO_QUICKSAVE,
	ERR_LOAD_META_READ_FAILED,
	ERR_LOAD_META_INVALID,
	ERR_LOAD_CHECKSUM_MISSING,
	ERR_LOAD_CHECKSUM_MISMATCH,
	ERR_LOAD_INVALID_LEVEL,
	ERR_LOAD_SCENE_CHANGE_FAILED,
	ERR_LOAD_TRANSITION_BUSY,
]

## Cached checkpoint position marker in 3D space.
var last_checkpoint_pos: Vector3 = Vector3.ZERO
## Maximum number of rolling autosaves retained on disk after rotation.
var max_autosave_slots: int = AUTOSAVE_MAX_SLOTS
## Maps save slot base paths to active WorkerThreadPool write task IDs.
var _active_write_tasks: Dictionary = {}
## Maps save slot base paths to FIFO queues of pending serialized write jobs.
var _pending_write_jobs: Dictionary = {}
## Maps internal load request IDs to active WorkerThreadPool load task IDs.
var _active_load_tasks: Dictionary = {}
## Stores completed background load validation results keyed by request ID.
var _load_results: Dictionary = {}
## Monotonic counter generating unique background load request IDs.
var _next_load_request_id: int = 1
## Active nested count of in-flight load_save_game() calls suppressing redundant autosaves.
var _load_in_progress_count: int = 0
## Strictly monotonic microsecond counter ensuring unique rolling autosave slot IDs.
var _last_autosave_tick: int = 0
## Cached parsed .meta entries keyed by meta path -> {mtime, size, data}.
var _meta_cache: Dictionary = {}
## Cached uploaded thumbnail textures keyed by webp path -> {mtime, size, texture}.
var _thumbnail_cache: Dictionary = {}
## Maps thumbnail decode request IDs to active WorkerThreadPool task IDs.
var _active_thumbnail_tasks: Dictionary = {}
## Maps thumbnail cache keys to in-flight request records {request_id, callbacks}.
var _in_flight_thumbnail_requests: Dictionary = {}
## Monotonic counter generating unique background thumbnail decode request IDs.
var _next_thumbnail_request_id: int = 1
## Per-path invalidation generation counters preventing stale worker commits after overwrites.
var _thumbnail_invalidation_gen: Dictionary = {}


## Returns true when [param reason] is a canonical SaveManager error translation key.
func is_known_error_key(reason: String) -> bool:
	return KNOWN_ERROR_KEYS.has(reason)


## Verifies user save directory exists and sets always process mode.
func _ready() -> void:
	print("SaveManager: Initializing save system directory.")
	process_mode = Node.PROCESS_MODE_ALWAYS

	var dir: DirAccess = DirAccess.open("user://")
	if dir:
		if not dir.dir_exists("saves"):
			var err: Error = dir.make_dir("saves")
			if err != OK:
				push_error("SaveManager: Failed creating saves folder: " + str(err))
	else:
		push_error("SaveManager: Failed accessing user directory.")


## Waits for any in-flight worker tasks before node teardown.
func _exit_tree() -> void:
	for base_path: Variant in _active_write_tasks.keys():
		var task_id: int = int(_active_write_tasks[base_path])
		WorkerThreadPool.wait_for_task_completion(task_id)
	_active_write_tasks.clear()
	_pending_write_jobs.clear()

	for req_id: Variant in _active_load_tasks.keys():
		var task_id: int = int(_active_load_tasks[req_id])
		WorkerThreadPool.wait_for_task_completion(task_id)
	_active_load_tasks.clear()
	_load_results.clear()

	for req_id: Variant in _active_thumbnail_tasks.keys():
		var task_id: int = int(_active_thumbnail_tasks[req_id])
		WorkerThreadPool.wait_for_task_completion(task_id)
	_active_thumbnail_tasks.clear()
	_in_flight_thumbnail_requests.clear()
	_thumbnail_cache.clear()
	_meta_cache.clear()
	_thumbnail_invalidation_gen.clear()


## Returns true if at least one valid dat save file exists on disk.
func has_saves() -> bool:
	var dir: DirAccess = DirAccess.open(SAVES_DIR)
	if not dir:
		return false

	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".dat"):
			return true
		file_name = dir.get_next()
	return false


## Computes SHA-256 hexadecimal hash string by streaming file bytes in fixed chunks.
func compute_file_sha256(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if not file:
		return ""
	var hashing_context: HashingContext = HashingContext.new()
	var err: Error = hashing_context.start(HashingContext.HASH_SHA256)
	if err != OK:
		file.close()
		return ""
	while not file.eof_reached():
		var chunk: PackedByteArray = file.get_buffer(HASH_CHUNK_SIZE)
		if chunk.is_empty():
			break
		err = hashing_context.update(chunk)
		if err != OK:
			file.close()
			return ""
	file.close()
	var digest: PackedByteArray = hashing_context.finish()
	return digest.hex_encode()


## Validates level path against allowed project resource prefixes and scene locations.
func is_valid_level_path(level_path: String) -> bool:
	if level_path.is_empty():
		return true
	if (
		not level_path.begins_with("res://")
		or level_path.contains("..")
		or not level_path.ends_with(".tscn")
	):
		return false
	return (
		level_path.begins_with("res://levels/")
		or level_path == "res://test/vis_test.tscn"
		or level_path == "res://player/settings_level.tscn"
	)


## Returns true if [param level_path] is a playable level eligible for automatic saves.
func is_autosave_eligible_level(level_path: String) -> bool:
	if level_path.is_empty():
		return false
	if level_path == "res://player/settings_level.tscn":
		return false
	return is_valid_level_path(level_path)


## Returns true while [method load_save_game] is actively restoring a save file.
func is_loading_save() -> bool:
	return _load_in_progress_count > 0


## Returns true if [param save_id] identifies a rolling autosave slot.
static func is_autosave_id(save_id: String) -> bool:
	return save_id.begins_with(AUTOSAVE_PREFIX)


## Returns true if save metadata [param entry] represents an autosave slot.
static func is_autosave_entry(entry: Dictionary) -> bool:
	if bool(entry.get("is_autosave", false)):
		return true
	return is_autosave_id(str(entry.get("id", "")))


## Returns true when [param save_id] is non-empty and free of path traversal tokens.
static func is_valid_save_id(save_id: String) -> bool:
	var clean_id: String = save_id.strip_edges()
	return not (
		clean_id.is_empty()
		or clean_id.contains("..")
		or clean_id.contains("/")
		or clean_id.contains("\\")
	)


## Validates game state dictionary structure ensuring only node path mappings.
func validate_state_dictionary(state: Variant) -> bool:
	if not (state is Dictionary):
		return false
	var dict_state: Dictionary = state if state is Dictionary else {}
	for key: Variant in dict_state.keys():
		if not (key is String):
			return false
		var path_str: String = str(key)
		if not path_str.begins_with("/root/"):
			return false
		var val: Variant = dict_state[key]
		if not (val is Dictionary):
			return false
	return true


## Returns true if any active player node in the scene tree is currently marked as dead.
func has_dead_player() -> bool:
	var tree: SceneTree = get_tree()
	if not is_instance_valid(tree):
		return false
	for node: Node in tree.get_nodes_in_group(&"player"):
		if not is_instance_valid(node):
			continue
		if node is Player and (node as Player).is_dead:
			return true
		var raw_dead: Variant = node.get(&"is_dead")
		if raw_dead is bool and bool(raw_dead):
			return true
	for node: Node in tree.get_nodes_in_group(&"saveable"):
		if not is_instance_valid(node):
			continue
		if node is Player and (node as Player).is_dead:
			return true
	return false


## Captures state (and optional viewport thumbnail) on main thread, then writes off-thread.
func create_save(
	custom_name: String = "",
	is_fav: bool = false,
	existing_id: String = "",
	capture_thumbnail: bool = true
) -> void:
	if has_dead_player():
		var reason: String = "SaveManager: Cannot save while the player is dead."
		push_warning(reason)
		save_failed.emit(reason)
		return
	if not existing_id.is_empty() and not is_valid_save_id(existing_id):
		push_warning("SaveManager: Rejected invalid save_id: " + existing_id)
		save_failed.emit(ERR_SAVE_FAILED)
		return
	print("SaveManager: Initiating save sequence.")
	var viewport_img: Image = null
	if capture_thumbnail:
		get_tree().call_group("hide_on_save", "hide")

		await RenderingServer.frame_post_draw

		var viewport_texture: Texture2D = get_viewport().get_texture()
		if viewport_texture != null:
			viewport_img = viewport_texture.get_image()

		get_tree().call_group("hide_on_save", "show")
		if viewport_img == null or viewport_img.is_empty():
			push_warning("SaveManager: Viewport capture failed.")

	var timestamp: String = Time.get_datetime_string_from_system()
	var save_id: String = (
		existing_id.strip_edges() if not existing_id.is_empty() else str(Time.get_ticks_usec())
	)
	var display_name: String = custom_name if custom_name != "" else timestamp
	var base_path: String = SAVES_DIR + "save_" + save_id

	var current_scene_path: String = ""
	var current_scene: Node = get_tree().current_scene
	if current_scene:
		current_scene_path = current_scene.scene_file_path

	var snapshot: Dictionary = _collect_game_state()
	var thread_safe_state: Dictionary = snapshot.get("state", {})
	var saved_nodes_count: int = int(snapshot.get("count", 0))

	var job: Dictionary = {
		"base_path": base_path,
		"dat_path": base_path + ".dat",
		"meta_path": base_path + ".meta",
		"display_name": display_name,
		"timestamp": timestamp,
		"is_fav": is_fav,
		"is_autosave": is_autosave_id(save_id),
		"level_path": current_scene_path,
		"state": thread_safe_state,
		"count": saved_nodes_count,
		"thumbnail": viewport_img,
	}

	if _active_write_tasks.has(base_path):
		var queue_raw: Variant = _pending_write_jobs.get(base_path, [])
		var queue: Array = queue_raw if queue_raw is Array else []
		queue.append(job)
		_pending_write_jobs[base_path] = queue
	else:
		_start_write_job(base_path, job)


## Dispatches a single serialized save pipeline job onto [WorkerThreadPool].
func _start_write_job(base_path: String, job: Dictionary) -> void:
	var task_id: int = WorkerThreadPool.add_task(_threaded_save_pipeline.bind(job))
	_active_write_tasks[base_path] = task_id


## Removes [param path] from disk if it exists, ignoring missing files.
static func _remove_file_if_exists(path: String) -> void:
	if not path.is_empty() and FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


## Atomically replaces [param final_path] with [param tmp_path] on disk.
func _replace_file_atomic(tmp_path: String, final_path: String) -> Error:
	return DirAccess.rename_absolute(tmp_path, final_path)


## Executes encrypted dat temp write, SHA-256 hash, meta temp write, atomic rename, and thumbnail.
func _threaded_save_pipeline(job: Dictionary) -> void:
	var base_path: String = str(job.get("base_path", ""))
	var dat_path: String = str(job.get("dat_path", ""))
	var meta_path: String = str(job.get("meta_path", ""))
	var tmp_dat_path: String = dat_path + ".tmp"
	var tmp_meta_path: String = meta_path + ".tmp"
	var display_name: String = str(job.get("display_name", ""))
	var timestamp: String = str(job.get("timestamp", ""))
	var is_fav: bool = bool(job.get("is_fav", false))
	var is_autosave: bool = bool(job.get("is_autosave", false))
	var level_path: String = str(job.get("level_path", ""))
	var raw_state: Variant = job.get("state", {})
	var state_data: Dictionary = raw_state if raw_state is Dictionary else {}
	var saved_nodes_count: int = int(job.get("count", 0))
	var raw_thumb: Variant = job.get("thumbnail", null)

	var error_key: String = ""
	var error_detail: String = ""

	var dat_ok: bool = _threaded_write_data_checked(tmp_dat_path, state_data, saved_nodes_count)
	if not dat_ok:
		error_key = ERR_SAVE_WRITE_DATA
		error_detail = "Failed to write save data file: " + dat_path
	else:
		var payload_checksum: String = compute_file_sha256(tmp_dat_path)
		if payload_checksum.is_empty():
			error_key = ERR_SAVE_WRITE_DATA
			error_detail = "Failed to hash temporary save data file: " + tmp_dat_path
		else:
			var meta_ok: bool = _write_metadata_file_checked(
				tmp_meta_path,
				display_name,
				timestamp,
				is_fav,
				level_path,
				payload_checksum,
				is_autosave
			)
			if not meta_ok:
				error_key = ERR_SAVE_WRITE_META
				error_detail = "Failed to write save metadata file: " + meta_path
			else:
				var dat_rename_err: Error = _replace_file_atomic(tmp_dat_path, dat_path)
				if dat_rename_err != OK:
					error_key = ERR_SAVE_WRITE_DATA
					error_detail = "Failed to commit save data file: " + dat_path
				else:
					var meta_rename_err: Error = _replace_file_atomic(tmp_meta_path, meta_path)
					if meta_rename_err != OK:
						error_key = ERR_SAVE_WRITE_META
						error_detail = "Failed to commit save metadata file: " + meta_path

	_remove_file_if_exists(tmp_dat_path)
	_remove_file_if_exists(tmp_meta_path)

	if error_key.is_empty() and raw_thumb is Image:
		var thumb_img: Image = raw_thumb as Image
		if not thumb_img.is_empty():
			_process_and_save_thumbnail(thumb_img, base_path)

	_on_save_task_finished.call_deferred(base_path, error_key, error_detail)


## Applies queued metadata updates in FIFO order and dispatches the next queued save job, if any.
func _drain_pending_write_jobs(base_path: String) -> void:
	while _pending_write_jobs.has(base_path):
		var queue_raw: Variant = _pending_write_jobs[base_path]
		var queue: Array = queue_raw if queue_raw is Array else []
		if queue.is_empty():
			_pending_write_jobs.erase(base_path)
			return
		var next_raw: Variant = queue.pop_front()
		if queue.is_empty():
			_pending_write_jobs.erase(base_path)
		else:
			_pending_write_jobs[base_path] = queue
		if not (next_raw is Dictionary):
			continue
		var next_job: Dictionary = next_raw as Dictionary
		if str(next_job.get("job_type", "save")) == "meta_update":
			_apply_meta_update_sync(
				str(next_job.get("save_id", "")),
				base_path,
				str(next_job.get("new_name", "")),
				bool(next_job.get("is_favorite", false))
			)
		else:
			_start_write_job(base_path, next_job)
			return


## Reaps completed write task on main thread, emits completion/failure signal, and runs queued jobs.
func _on_save_task_finished(
	base_path: String, error_key: String = "", error_detail: String = ""
) -> void:
	if _active_write_tasks.has(base_path):
		var task_id: int = int(_active_write_tasks[base_path])
		WorkerThreadPool.wait_for_task_completion(task_id)
		_active_write_tasks.erase(base_path)

	var succeeded: bool = error_key.is_empty()
	if succeeded:
		var completed_id: String = base_path.trim_prefix(SAVES_DIR + "save_")
		if is_autosave_id(completed_id):
			_prune_autosaves()
		_meta_cache.erase(base_path + ".meta")
		invalidate_thumbnail_cache(base_path + ".webp")

	_drain_pending_write_jobs(base_path)

	if succeeded:
		print("SaveManager: Save complete. Emitting signal.")
		save_completed.emit()
	else:
		var log_detail: String = error_detail if not error_detail.is_empty() else error_key
		push_error("SaveManager: " + log_detail)
		save_failed.emit(error_key)

	save_write_finished.emit(base_path, succeeded)


## Resizes captured image and writes webp thumbnail on background thread.
func _process_and_save_thumbnail(img: Image, base_path: String) -> void:
	img.resize(THUMB_WIDTH, THUMB_HEIGHT, Image.INTERPOLATE_BILINEAR)
	var img_err: Error = img.save_webp(base_path + ".webp")
	if img_err != OK:
		push_warning("SaveManager: Thumbnail save failed: " + str(img_err))


## Writes precomputed metadata fields directly to JSON file on disk (thread-safe).
func _write_metadata_file(
	path: String,
	display_name: String,
	time_str: String,
	fav: bool,
	level_path: String,
	payload_checksum: String,
	is_autosave: bool = false
) -> void:
	_write_metadata_file_checked(
		path, display_name, time_str, fav, level_path, payload_checksum, is_autosave
	)


## Writes precomputed metadata fields to JSON file on disk and returns whether the write succeeded.
func _write_metadata_file_checked(
	path: String,
	display_name: String,
	time_str: String,
	fav: bool,
	level_path: String,
	payload_checksum: String,
	is_autosave: bool = false
) -> bool:
	var meta_dict: Dictionary = {
		"name": display_name,
		"timestamp": time_str,
		"is_favorite": fav,
		"level_path": level_path,
		"checksum": payload_checksum
	}
	if is_autosave:
		meta_dict["is_autosave"] = true

	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if not file:
		push_error("SaveManager: Failed metadata write: " + path)
		return false
	file.store_string(JSON.stringify(meta_dict))
	var write_err: Error = file.get_error()
	file.close()
	if write_err != OK:
		push_error("SaveManager: Metadata write error (%s): %s" % [str(write_err), path])
		return false
	return true


## Collects and deep-copies data from all nodes in the saveable group on the main thread.
func _collect_game_state() -> Dictionary:
	var total_state: Dictionary = {}
	var saveables: Array[Node] = get_tree().get_nodes_in_group("saveable")

	var saved_nodes_count: int = 0
	for node: Node in saveables:
		if node.has_method("get_save_data"):
			var node_data: Dictionary = node.call("get_save_data")
			var node_key: String = str(node.get_path())
			total_state[node_key] = node_data
			saved_nodes_count += 1
		else:
			push_warning("SaveManager: Missing get_save_data: " + node.name)

	var thread_safe_state: Dictionary = total_state.duplicate(true)
	return {"state": thread_safe_state, "count": saved_nodes_count}


## Writes encrypted binary game state dictionary to disk.
func _threaded_write_data(path: String, data: Dictionary, count: int) -> void:
	_threaded_write_data_checked(path, data, count)


## Writes encrypted binary game state dictionary to disk and returns whether the write succeeded.
func _threaded_write_data_checked(path: String, data: Dictionary, count: int) -> bool:
	var file: FileAccess = FileAccess.open_encrypted_with_pass(
		path, FileAccess.WRITE, ENCRYPTION_KEY
	)
	if not file:
		push_error("SaveManager: Encrypted write failed: " + path)
		return false
	file.store_var(data)
	var write_err: Error = file.get_error()
	file.close()
	if write_err != OK:
		push_error("SaveManager: Encrypted write error (%s): %s" % [str(write_err), path])
		return false
	print("SaveManager: Game state saved. Count: ", count)
	return true


## Verifies the 4-byte Godot encrypted file magic header before decryption.
func _has_encrypted_magic(path: String) -> bool:
	var probe: FileAccess = FileAccess.open(path, FileAccess.READ)
	if not probe:
		return false
	if probe.get_length() < 4:
		probe.close()
		return false
	var magic: int = probe.get_32()
	probe.close()
	return magic == ENCRYPTED_MAGIC or magic == GODOT_ENCRYPTED_MAGIC


## Reads, decrypts, and validates binary state file without touching SceneTree (thread-safe).
func _read_and_validate_state_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {
			"ok": false,
			"warning": "SaveManager: Target save missing: " + path,
			"error_key": ERR_LOAD_MISSING_FILES,
			"state": {},
		}

	if not _has_encrypted_magic(path):
		return {
			"ok": false,
			"warning": "SaveManager: Unrecognized or unencrypted save header: " + path,
			"error_key": ERR_LOAD_INVALID_HEADER,
			"state": {},
		}

	var file: FileAccess = FileAccess.open_encrypted_with_pass(
		path, FileAccess.READ, ENCRYPTION_KEY
	)
	if not file:
		return {
			"ok": false,
			"warning": "SaveManager: Failed opening encrypted save file: " + path,
			"error_key": ERR_LOAD_DECRYPT_FAILED,
			"state": {},
		}

	var loaded_data: Variant = file.get_var()
	file.close()

	if not validate_state_dictionary(loaded_data):
		return {
			"ok": false,
			"warning": "SaveManager: Corrupted or invalid state data structure in: " + path,
			"error_key": ERR_LOAD_INVALID_STATE,
			"state": {},
		}

	var total_state: Dictionary = loaded_data if loaded_data is Dictionary else {}
	return {"ok": true, "warning": "", "error_key": "", "state": total_state}


## Applies a validated state dictionary, restoring [WorldStateLedger] entries first.
func _apply_game_state(total_state: Dictionary) -> void:
	var loaded_nodes_count: int = 0
	var restored_ledger: bool = false

	# Pass 1: Restore WorldStateLedger before other nodes or streamed cells apply state.
	for node_path_str: String in total_state.keys():
		var candidate: Node = get_node_or_null(node_path_str)
		if candidate is WorldStateLedger:
			var raw_ledger_data: Variant = total_state[node_path_str]
			var ledger_data: Dictionary = raw_ledger_data if raw_ledger_data is Dictionary else {}
			candidate.call("load_save_data", ledger_data)
			loaded_nodes_count += 1
			restored_ledger = true

	# Pass 2: Restore all remaining saveable nodes.
	for node_path_str: String in total_state.keys():
		var node: Node = get_node_or_null(node_path_str)
		if node:
			if node is WorldStateLedger:
				continue
			if node.has_method("load_save_data"):
				var raw_node_data: Variant = total_state[node_path_str]
				var node_data: Dictionary = raw_node_data if raw_node_data is Dictionary else {}
				node.call("load_save_data", node_data)
				loaded_nodes_count += 1
			else:
				push_warning("SaveManager: Missing load_save_data: " + node.name)
		else:
			push_warning("SaveManager: Node missing from tree: " + node_path_str)

	if restored_ledger:
		var active_scene: Node = get_tree().current_scene if is_instance_valid(get_tree()) else null
		if is_instance_valid(active_scene):
			var part_mgr: WorldPartitionManager = (
				active_scene.find_child("WorldPartitionManager", true, false)
				as WorldPartitionManager
			)
			var player: Node3D = active_scene.find_child("Player", true, false) as Node3D
			if is_instance_valid(part_mgr) and is_instance_valid(player):
				part_mgr.update_streaming_focus(player.global_position, player.global_position)

	print("SaveManager: Restored nodes count: ", loaded_nodes_count)


## Strips known save file extensions to normalize a base path.
func _strip_save_extension(path: String) -> String:
	var clean_base: String = path
	for ext: String in [".meta", ".dat", ".webp", ".save"]:
		if clean_base.ends_with(ext):
			clean_base = clean_base.left(-ext.length())
			break
	return clean_base


## Deletes the .dat, .meta, and .webp file triplet for [param save_id].
## Returns [code]true[/code] if at least one file existed and all deletions succeeded.
func delete_save(save_id: String) -> bool:
	if not is_valid_save_id(save_id):
		return false
	var clean_id: String = save_id.strip_edges()

	var base_path: String = SAVES_DIR + "save_" + clean_id
	_pending_write_jobs.erase(base_path)
	if _active_write_tasks.has(base_path):
		var task_id: int = int(_active_write_tasks[base_path])
		WorkerThreadPool.wait_for_task_completion(task_id)
		_active_write_tasks.erase(base_path)

	var removed_any: bool = false
	var had_error: bool = false
	for ext: String in [".dat", ".meta", ".webp"]:
		var file_path: String = base_path + ext
		if FileAccess.file_exists(file_path):
			var err: Error = DirAccess.remove_absolute(file_path)
			if err == OK:
				removed_any = true
			else:
				push_error("SaveManager: Failed removing save file: " + file_path)
				had_error = true

	_meta_cache.erase(base_path + ".meta")
	invalidate_thumbnail_cache(base_path + ".webp")

	return removed_any and not had_error


## Returns [code]true[/code] if the dedicated quicksave slot exists on disk.
func has_quicksave() -> bool:
	var base_path: String = SAVES_DIR + "save_" + QUICKSAVE_ID
	return (
		FileAccess.file_exists(base_path + ".dat") and FileAccess.file_exists(base_path + ".meta")
	)


## Overwrites the single dedicated quicksave slot without creating duplicate files.
func quicksave(capture_thumbnail: bool = false) -> void:
	create_save("Quicksave", false, QUICKSAVE_ID, capture_thumbnail)


## Loads the dedicated quicksave slot if present, returning [code]true[/code] when started.
func quickload() -> bool:
	var base_path: String = SAVES_DIR + "save_" + QUICKSAVE_ID
	if not has_quicksave():
		push_warning("SaveManager: No quicksave slot found.")
		load_failed.emit(ERR_LOAD_NO_QUICKSAVE, base_path)
		return false
	load_save_game(base_path)
	return true


## Writes a rolling autosave using the off-thread write queue and emits a brief HUD notice.
## Returns [code]true[/code] when an autosave write job is queued, or [code]false[/code] if skipped.
func autosave(label: String = "", capture_thumbnail: bool = false, notify_hud: bool = true) -> bool:
	if is_loading_save():
		print("SaveManager: Skipping autosave while a save load is in progress.")
		return false

	var tree: SceneTree = get_tree()
	if is_instance_valid(tree) and is_instance_valid(tree.current_scene):
		var current_path: String = tree.current_scene.scene_file_path
		if not current_path.is_empty() and not is_autosave_eligible_level(current_path):
			print("SaveManager: Skipping autosave on non-playable scene: ", current_path)
			return false

	var tick: int = maxi(Time.get_ticks_usec(), _last_autosave_tick + 1)
	_last_autosave_tick = tick
	var save_id: String = AUTOSAVE_PREFIX + str(tick)
	var trimmed_label: String = label.strip_edges()
	var display_name: String = trimmed_label if not trimmed_label.is_empty() else tr("Autosave")

	create_save(display_name, false, save_id, capture_thumbnail)

	if notify_hud and is_instance_valid(Events):
		Events.hint_requested.emit(tr("Autosaved"), 2.0)

	return true


## Returns all rolling autosave metadata entries sorted newest-first by recency.
func get_autosaves() -> Array[Dictionary]:
	var autosaves: Array[Dictionary] = []
	for entry: Dictionary in get_all_saves():
		if is_autosave_entry(entry):
			autosaves.append(entry)
	autosaves.sort_custom(is_save_more_recent)
	return autosaves


## Removes oldest autosave slots exceeding [member max_autosave_slots] on disk.
func _prune_autosaves() -> void:
	var keep_limit: int = maxi(1, max_autosave_slots)
	var autosaves: Array[Dictionary] = get_autosaves()
	if autosaves.size() <= keep_limit:
		return

	for i: int in range(keep_limit, autosaves.size()):
		var old_id: String = str(autosaves[i].get("id", ""))
		if old_id.is_empty():
			continue
		var old_base: String = SAVES_DIR + "save_" + old_id
		if _active_write_tasks.has(old_base) or _pending_write_jobs.has(old_base):
			continue
		delete_save(old_id)


## Returns file size in bytes, or -1 if unavailable.
static func _get_file_size(path: String) -> int:
	if not FileAccess.file_exists(path):
		return -1
	return FileAccess.get_size(path)


## Builds a normalized save metadata dictionary with pre-parsed numeric sort keys.
static func _build_save_entry(
	parsed: Dictionary, base_path: String, save_id: String, modified_time: int
) -> Dictionary:
	var data: Dictionary = parsed.duplicate()
	data["base_path"] = base_path
	data["id"] = save_id
	data["modified_time"] = modified_time
	var ts_unix: int = parse_iso_timestamp(str(data.get("timestamp", "")))
	data["_sort_recency_time"] = ts_unix if ts_unix > 0 else modified_time
	data["_sort_modified_time"] = modified_time
	data["_sort_id_int"] = save_id.to_int()
	return data


## Clears all cached save metadata entries.
func clear_meta_cache() -> void:
	_meta_cache.clear()


## Evicts a single cached thumbnail and advances its invalidation generation.
func invalidate_thumbnail_cache(webp_path: String) -> void:
	if webp_path.is_empty():
		return
	_thumbnail_cache.erase(webp_path)
	var prev_gen: int = int(_thumbnail_invalidation_gen.get(webp_path, 0))
	_thumbnail_invalidation_gen[webp_path] = prev_gen + 1


## Clears all cached thumbnail textures and advances invalidation generations.
func clear_thumbnail_cache() -> void:
	for path_key: Variant in _thumbnail_cache.keys():
		var path_str: String = str(path_key)
		var prev_gen: int = int(_thumbnail_invalidation_gen.get(path_str, 0))
		_thumbnail_invalidation_gen[path_str] = prev_gen + 1
	_thumbnail_cache.clear()


## Returns the cached [ImageTexture] for [param webp_path] when disk mtime and size match.
func get_cached_thumbnail(webp_path: String) -> ImageTexture:
	if webp_path.is_empty() or not FileAccess.file_exists(webp_path):
		_thumbnail_cache.erase(webp_path)
		return null

	var raw_entry: Variant = _thumbnail_cache.get(webp_path, null)
	if not (raw_entry is Dictionary):
		return null
	var entry: Dictionary = raw_entry as Dictionary
	var mtime: int = int(FileAccess.get_modified_time(webp_path))
	var file_size: int = _get_file_size(webp_path)
	if int(entry.get("mtime", -1)) == mtime and int(entry.get("size", -1)) == file_size:
		var cached_tex: Variant = entry.get("texture", null)
		if cached_tex is ImageTexture:
			return cached_tex as ImageTexture
	_thumbnail_cache.erase(webp_path)
	return null


## Requests an off-thread WebP decode for [param webp_path], invoking [param callback] on main.
## Returns the background request ID, or 0 if resolved synchronously or missing.
func request_thumbnail_async(webp_path: String, callback: Callable) -> int:
	if webp_path.is_empty() or not FileAccess.file_exists(webp_path):
		_thumbnail_cache.erase(webp_path)
		if callback.is_valid():
			callback.call(null)
		return 0

	var cached: ImageTexture = get_cached_thumbnail(webp_path)
	if cached != null:
		if callback.is_valid():
			callback.call(cached)
		return 0

	var mtime: int = int(FileAccess.get_modified_time(webp_path))
	var file_size: int = _get_file_size(webp_path)
	var gen: int = int(_thumbnail_invalidation_gen.get(webp_path, 0))
	var cache_key: String = "%s|%d|%d|%d" % [webp_path, mtime, file_size, gen]

	if _in_flight_thumbnail_requests.has(cache_key):
		var existing_raw: Variant = _in_flight_thumbnail_requests[cache_key]
		if existing_raw is Dictionary:
			var existing: Dictionary = existing_raw as Dictionary
			var cb_list_raw: Variant = existing.get("callbacks", [])
			var cb_list: Array = cb_list_raw if cb_list_raw is Array else []
			cb_list.append(callback)
			existing["callbacks"] = cb_list
			return int(existing.get("request_id", 0))

	var request_id: int = _next_thumbnail_request_id
	_next_thumbnail_request_id += 1
	_in_flight_thumbnail_requests[cache_key] = {
		"request_id": request_id,
		"callbacks": [callback],
	}
	var task_id: int = WorkerThreadPool.add_task(
		_run_thumbnail_decode_task.bind(request_id, webp_path, mtime, file_size, gen, cache_key)
	)
	_active_thumbnail_tasks[request_id] = task_id
	return request_id


## Returns true if [param path] begins with a valid 12-byte RIFF/WEBP container header.
static func _has_webp_header(path: String) -> bool:
	var probe: FileAccess = FileAccess.open(path, FileAccess.READ)
	if not probe:
		return false
	if probe.get_length() < 12:
		probe.close()
		return false
	var header: PackedByteArray = probe.get_buffer(12)
	probe.close()
	if header.size() < 12:
		return false
	return (
		header[0] == 0x52
		and header[1] == 0x49
		and header[2] == 0x46
		and header[3] == 0x46
		and header[8] == 0x57
		and header[9] == 0x45
		and header[10] == 0x42
		and header[11] == 0x50
	)


## Worker entry point decoding a WebP thumbnail off-thread and deferring upload to main thread.
func _run_thumbnail_decode_task(
	request_id: int, webp_path: String, mtime: int, file_size: int, gen: int, cache_key: String
) -> void:
	var decoded: Image = null
	if FileAccess.file_exists(webp_path) and _has_webp_header(webp_path):
		var candidate: Image = Image.load_from_file(webp_path)
		if candidate != null and not candidate.is_empty():
			decoded = candidate
	_on_thumbnail_decode_completed.call_deferred(
		request_id, webp_path, mtime, file_size, gen, cache_key, decoded
	)


## Reaps completed thumbnail decode task on main thread, caches ImageTexture, and notifies callers.
func _on_thumbnail_decode_completed(
	request_id: int,
	webp_path: String,
	mtime: int,
	file_size: int,
	gen: int,
	cache_key: String,
	image: Image
) -> void:
	if _active_thumbnail_tasks.has(request_id):
		var task_id: int = int(_active_thumbnail_tasks[request_id])
		WorkerThreadPool.wait_for_task_completion(task_id)
		_active_thumbnail_tasks.erase(request_id)

	var callbacks: Array = []
	if _in_flight_thumbnail_requests.has(cache_key):
		var record_raw: Variant = _in_flight_thumbnail_requests[cache_key]
		_in_flight_thumbnail_requests.erase(cache_key)
		if record_raw is Dictionary:
			var record: Dictionary = record_raw as Dictionary
			var cb_raw: Variant = record.get("callbacks", [])
			if cb_raw is Array:
				callbacks = cb_raw as Array

	var texture: ImageTexture = null
	var current_gen: int = int(_thumbnail_invalidation_gen.get(webp_path, 0))
	if (
		image != null
		and not image.is_empty()
		and current_gen == gen
		and FileAccess.file_exists(webp_path)
		and int(FileAccess.get_modified_time(webp_path)) == mtime
		and _get_file_size(webp_path) == file_size
	):
		texture = ImageTexture.create_from_image(image)
		_thumbnail_cache[webp_path] = {
			"mtime": mtime,
			"size": file_size,
			"texture": texture,
		}

	for cb_variant: Variant in callbacks:
		if cb_variant is Callable:
			var cb: Callable = cb_variant as Callable
			if cb.is_valid():
				cb.call(texture)


## Returns parsed and sorted metadata list for all discovered save files.
func get_all_saves() -> Array[Dictionary]:
	var saves: Array[Dictionary] = []
	var dir: DirAccess = DirAccess.open(SAVES_DIR)
	if not dir:
		return saves

	var seen_meta_paths: Dictionary = {}
	dir.list_dir_begin()
	var file_name: String = dir.get_next()

	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".meta"):
			var meta_path: String = SAVES_DIR + file_name
			seen_meta_paths[meta_path] = true
			var mtime: int = int(FileAccess.get_modified_time(meta_path))
			var file_size: int = _get_file_size(meta_path)
			var cached_raw: Variant = _meta_cache.get(meta_path, null)
			var reused_entry: Dictionary = {}
			if cached_raw is Dictionary:
				var cached: Dictionary = cached_raw as Dictionary
				if (
					int(cached.get("mtime", -1)) == mtime
					and int(cached.get("size", -1)) == file_size
				):
					var cached_data_raw: Variant = cached.get("data", null)
					if cached_data_raw is Dictionary:
						reused_entry = (cached_data_raw as Dictionary).duplicate()

			if not reused_entry.is_empty():
				saves.append(reused_entry)
			else:
				var base_path: String = SAVES_DIR + file_name.replace(".meta", "")
				var meta_file: FileAccess = FileAccess.open(meta_path, FileAccess.READ)
				if meta_file:
					var raw_text: String = meta_file.get_as_text()
					meta_file.close()
					var parsed: Variant = JSON.parse_string(raw_text)
					if parsed is Dictionary:
						var save_id: String = file_name.trim_prefix("save_").trim_suffix(".meta")
						var entry: Dictionary = _build_save_entry(
							parsed as Dictionary, base_path, save_id, mtime
						)
						_meta_cache[meta_path] = {
							"mtime": mtime,
							"size": file_size,
							"data": entry,
						}
						saves.append(entry.duplicate())
		file_name = dir.get_next()

	for cached_path: Variant in _meta_cache.keys():
		if not seen_meta_paths.has(cached_path):
			_meta_cache.erase(cached_path)

	saves.sort_custom(_sort_saves)
	return saves


## Parses an ISO-8601 datetime string into Unix seconds, returning 0 for invalid or legacy strings.
static func parse_iso_timestamp(ts: String) -> int:
	var trimmed: String = ts.strip_edges()
	if trimmed.length() < 19:
		return 0
	if trimmed[4] != "-" or trimmed[7] != "-" or trimmed[13] != ":" or trimmed[16] != ":":
		return 0
	var sep: String = trimmed[10]
	if sep != "T" and sep != " ":
		return 0
	var iso_prefix: String = trimmed.substr(0, 19)
	for idx: int in [0, 1, 2, 3, 5, 6, 8, 9, 11, 12, 14, 15, 17, 18]:
		var ch: String = iso_prefix[idx]
		if ch < "0" or ch > "9":
			return 0
	return Time.get_unix_time_from_datetime_string(iso_prefix)


## Returns file modification time in Unix seconds for a save entry, or 0 if unavailable.
static func get_save_modified_time(entry: Dictionary) -> int:
	if entry.has("_sort_modified_time"):
		return int(entry["_sort_modified_time"])
	var raw_mtime: Variant = entry.get("modified_time", 0)
	if raw_mtime is int and int(raw_mtime) > 0:
		return int(raw_mtime)
	var base_path: String = str(entry.get("base_path", ""))
	if not base_path.is_empty():
		var meta_path: String = base_path + ".meta"
		if FileAccess.file_exists(meta_path):
			return int(FileAccess.get_modified_time(meta_path))
		var dat_path: String = base_path + ".dat"
		if FileAccess.file_exists(dat_path):
			return int(FileAccess.get_modified_time(dat_path))
	return 0


## Returns the best available Unix timestamp for sorting a save record by recency.
static func get_save_recency_time(entry: Dictionary) -> int:
	if entry.has("_sort_recency_time"):
		return int(entry["_sort_recency_time"])
	var ts_unix: int = parse_iso_timestamp(str(entry.get("timestamp", "")))
	if ts_unix > 0:
		return ts_unix
	return get_save_modified_time(entry)


## Returns true when save [param a] is strictly more recent than save [param b].
static func is_save_more_recent(a: Dictionary, b: Dictionary) -> bool:
	var a_time: int = get_save_recency_time(a)
	var b_time: int = get_save_recency_time(b)
	if a_time != b_time:
		return a_time > b_time

	var a_mtime: int = get_save_modified_time(a)
	var b_mtime: int = get_save_modified_time(b)
	if a_mtime != b_mtime:
		return a_mtime > b_mtime

	var a_id_int: int = (
		int(a["_sort_id_int"]) if a.has("_sort_id_int") else str(a.get("id", "0")).to_int()
	)
	var b_id_int: int = (
		int(b["_sort_id_int"]) if b.has("_sort_id_int") else str(b.get("id", "0")).to_int()
	)
	return a_id_int > b_id_int


## Returns the most recent save metadata dictionary from [param saves], ignoring favorite priority.
static func select_most_recent_save(saves: Array[Dictionary]) -> Dictionary:
	var best_save: Dictionary = {}
	var has_best: bool = false

	for entry: Dictionary in saves:
		var base_path: String = str(entry.get("base_path", ""))
		if base_path.is_empty():
			continue
		if not has_best or is_save_more_recent(entry, best_save):
			best_save = entry
			has_best = true

	return best_save


## Returns the most recent save metadata dictionary across all saves, or an empty dictionary.
func get_most_recent_save() -> Dictionary:
	return select_most_recent_save(get_all_saves())


## Returns the base path of the most recent save across all saves, or an empty string.
func get_most_recent_save_base_path() -> String:
	var latest: Dictionary = get_most_recent_save()
	return str(latest.get("base_path", ""))


## Compares two save records by favorite flag and recency timestamp order.
func _sort_saves(a: Dictionary, b: Dictionary) -> bool:
	var a_fav_raw: Variant = a.get("is_favorite", false)
	var b_fav_raw: Variant = b.get("is_favorite", false)
	var a_fav: bool = a_fav_raw if a_fav_raw is bool else false
	var b_fav: bool = b_fav_raw if b_fav_raw is bool else false

	if a_fav != b_fav:
		return a_fav

	return is_save_more_recent(a, b)


## Reads existing metadata, updates display fields, and rewrites file reusing stored checksum.
## Serializes behind active or pending write jobs for the same slot to prevent races.
func update_save_meta(save_id: String, new_name: String, is_favorite: bool) -> void:
	if not is_valid_save_id(save_id):
		push_warning("SaveManager: Rejected invalid save_id: " + save_id)
		return
	var clean_id: String = save_id.strip_edges()
	var base_path: String = SAVES_DIR + "save_" + clean_id
	if _active_write_tasks.has(base_path) or _pending_write_jobs.has(base_path):
		var queue_raw: Variant = _pending_write_jobs.get(base_path, [])
		var queue: Array = queue_raw if queue_raw is Array else []
		(
			queue
			. append(
				{
					"job_type": "meta_update",
					"save_id": clean_id,
					"new_name": new_name,
					"is_favorite": is_favorite,
				}
			)
		)
		_pending_write_jobs[base_path] = queue
		return
	_apply_meta_update_sync(clean_id, base_path, new_name, is_favorite)


## Synchronously applies a metadata rename/favorite update via temp-file atomic replace.
func _apply_meta_update_sync(
	clean_id: String, base_path: String, new_name: String, is_favorite: bool
) -> void:
	var path: String = base_path + ".meta"
	if not FileAccess.file_exists(path):
		_meta_cache.erase(path)
		return

	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if not file:
		return
	var raw_text: String = file.get_as_text()
	file.close()

	var parsed: Variant = JSON.parse_string(raw_text)
	if parsed is Dictionary:
		var data: Dictionary = parsed as Dictionary
		var timestamp_str: String = str(data.get("timestamp", ""))
		var level_path: String = str(data.get("level_path", ""))
		var stored_checksum: String = str(data.get("checksum", ""))
		var is_autosave: bool = bool(data.get("is_autosave", false)) or is_autosave_id(clean_id)
		if stored_checksum.is_empty():
			var dat_path: String = base_path + ".dat"
			if FileAccess.file_exists(dat_path):
				stored_checksum = compute_file_sha256(dat_path)
		var tmp_meta_path: String = path + ".tmp"
		var wrote_ok: bool = _write_metadata_file_checked(
			tmp_meta_path,
			new_name,
			timestamp_str,
			is_favorite,
			level_path,
			stored_checksum,
			is_autosave
		)
		if wrote_ok:
			var rename_err: Error = _replace_file_atomic(tmp_meta_path, path)
			if rename_err != OK:
				push_error("SaveManager: Failed to commit save metadata file: " + path)
				wrote_ok = false
		_remove_file_if_exists(tmp_meta_path)
		if wrote_ok:
			var updated_meta: Dictionary = {
				"name": new_name,
				"timestamp": timestamp_str,
				"is_favorite": is_favorite,
				"level_path": level_path,
				"checksum": stored_checksum,
			}
			if is_autosave:
				updated_meta["is_autosave"] = true
			var mtime: int = int(FileAccess.get_modified_time(path))
			var file_size: int = _get_file_size(path)
			_meta_cache[path] = {
				"mtime": mtime,
				"size": file_size,
				"data": _build_save_entry(updated_meta, base_path, clean_id, mtime),
			}
		else:
			_meta_cache.erase(path)


## Performs off-thread metadata parsing, SHA-256 check, header probe, and dat decryption.
func _threaded_load_and_validate(clean_base: String) -> Dictionary:
	var meta_path: String = clean_base + ".meta"
	var dat_path: String = clean_base + ".dat"

	if not FileAccess.file_exists(meta_path) or not FileAccess.file_exists(dat_path):
		return {
			"ok": false,
			"warning": "SaveManager: Missing save file set for: " + clean_base,
			"error_key": ERR_LOAD_MISSING_FILES,
		}

	var file: FileAccess = FileAccess.open(meta_path, FileAccess.READ)
	if not file:
		return {
			"ok": false,
			"warning": "SaveManager: Failed opening metadata file: " + meta_path,
			"error_key": ERR_LOAD_META_READ_FAILED,
		}
	var raw_text: String = file.get_as_text()
	file.close()

	var json: JSON = JSON.new()
	if json.parse(raw_text) != OK or not (json.data is Dictionary):
		return {
			"ok": false,
			"warning": "SaveManager: Invalid metadata JSON schema in: " + meta_path,
			"error_key": ERR_LOAD_META_INVALID,
		}
	var meta_data: Dictionary = json.data as Dictionary

	var expected_checksum: String = str(meta_data.get("checksum", ""))
	if expected_checksum.is_empty():
		return {
			"ok": false,
			"warning": "SaveManager: Missing or empty checksum in metadata: " + meta_path,
			"error_key": ERR_LOAD_CHECKSUM_MISSING,
		}

	var actual_checksum: String = compute_file_sha256(dat_path)
	if actual_checksum != expected_checksum:
		return {
			"ok": false,
			"warning":
			"SaveManager: Checksum mismatch. Save file tampered or corrupted: " + dat_path,
			"error_key": ERR_LOAD_CHECKSUM_MISMATCH,
		}

	var level_path: String = str(meta_data.get("level_path", ""))
	if not is_valid_level_path(level_path):
		return {
			"ok": false,
			"warning": "SaveManager: Rejected invalid or external level_path: " + level_path,
			"error_key": ERR_LOAD_INVALID_LEVEL,
		}

	var state_result: Dictionary = _read_and_validate_state_file(dat_path)
	if not bool(state_result.get("ok", false)):
		return state_result

	return {
		"ok": true,
		"warning": "",
		"error_key": "",
		"level_path": level_path,
		"state": state_result.get("state", {}),
	}


## Worker entry point executing background load validation and deferring completion to main thread.
func _run_load_task(request_id: int, clean_base: String) -> void:
	var result: Dictionary = _threaded_load_and_validate(clean_base)
	_on_load_task_completed.call_deferred(request_id, result)


## Reaps completed background load task on the main thread and resumes awaiting caller.
func _on_load_task_completed(request_id: int, result: Dictionary) -> void:
	if _active_load_tasks.has(request_id):
		var task_id: int = int(_active_load_tasks[request_id])
		WorkerThreadPool.wait_for_task_completion(task_id)
		_active_load_tasks.erase(request_id)

	_load_results[request_id] = result
	load_task_finished.emit(request_id)


## Validates and decrypts save off-thread, switches scene via SceneTransition, and restores state.
## Returns [code]true[/code] when the save is loaded and applied, or [code]false[/code] on failure.
func load_save_game(base_path: String) -> bool:
	_load_in_progress_count += 1
	var loaded: bool = await _load_save_game_internal(base_path)
	_load_in_progress_count = maxi(0, _load_in_progress_count - 1)
	return loaded


## Internal implementation of [method load_save_game] guarded by [_load_in_progress_count].
func _load_save_game_internal(base_path: String) -> bool:
	print("SaveManager: Loading game from base path: ", base_path)
	var clean_base: String = _strip_save_extension(base_path)

	while _active_write_tasks.has(clean_base) or _pending_write_jobs.has(clean_base):
		await save_write_finished

	var request_id: int = _next_load_request_id
	_next_load_request_id += 1

	var task_id: int = WorkerThreadPool.add_task(_run_load_task.bind(request_id, clean_base))
	_active_load_tasks[request_id] = task_id

	while not _load_results.has(request_id):
		var finished_id: int = await load_task_finished
		if finished_id == request_id:
			break

	var raw_result: Variant = _load_results.get(request_id, {})
	_load_results.erase(request_id)
	var result: Dictionary = raw_result if raw_result is Dictionary else {}

	if not bool(result.get("ok", false)):
		var warning_msg: String = str(result.get("warning", ""))
		if not warning_msg.is_empty():
			push_warning(warning_msg)
		else:
			push_warning("SaveManager: Failed to load save: " + clean_base)
		var error_key: String = str(result.get("error_key", ""))
		if error_key.is_empty():
			error_key = ERR_LOAD_FAILED
		load_failed.emit(error_key, clean_base)
		return false

	var level_path: String = str(result.get("level_path", ""))
	var raw_state: Variant = result.get("state", {})
	var state_data: Dictionary = raw_state if raw_state is Dictionary else {}

	var current_scene: Node = get_tree().current_scene
	var current_path: String = current_scene.scene_file_path if current_scene else ""
	var is_same_level: bool = level_path == "" or current_path == level_path

	if not is_same_level:
		if is_instance_valid(SceneTransition):
			return await _transition_and_apply_state(level_path, state_data, clean_base)

		var err: Error = get_tree().change_scene_to_file(level_path)
		if err != OK:
			var scene_err: String = "SaveManager: Failed changing scene to: " + level_path
			push_error(scene_err)
			load_failed.emit(ERR_LOAD_SCENE_CHANGE_FAILED, clean_base)
			return false

		await get_tree().process_frame
		await get_tree().process_frame

	_apply_game_state(state_data)
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	load_completed.emit(clean_base, is_same_level)
	return true


## Transitions to [param level_path] via [SceneTransition] and restores state before fade-in.
func _transition_and_apply_state(
	level_path: String, state_data: Dictionary, clean_base: String = ""
) -> bool:
	if int(SceneTransition.get_state()) != 0:
		var busy_err: String = (
			"SaveManager: SceneTransition busy, failed changing scene to: " + level_path
		)
		push_error(busy_err)
		load_failed.emit(ERR_LOAD_TRANSITION_BUSY, clean_base)
		return false

	var state_box: Dictionary = {"done": false, "ok": false}
	var on_swapped: Callable = func(swapped_path: String) -> void:
		if swapped_path != level_path:
			return
		_apply_game_state(state_data)
		get_tree().paused = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		state_box["ok"] = true
		state_box["done"] = true
		load_completed.emit(clean_base, false)

	var on_failed: Callable = func(failed_path: String, fail_detail: String = "") -> void:
		if failed_path != level_path:
			return
		var trans_err: String = "SaveManager: Failed changing scene to: " + level_path
		if not fail_detail.is_empty():
			trans_err += " (" + fail_detail + ")"
		push_error(trans_err)
		load_failed.emit(ERR_LOAD_SCENE_CHANGE_FAILED, clean_base)
		state_box["ok"] = false
		state_box["done"] = true

	SceneTransition.scene_swapped.connect(on_swapped)
	SceneTransition.transition_failed.connect(on_failed)

	SceneTransition.change_scene_to_file(level_path)

	while not bool(state_box["done"]):
		await get_tree().process_frame

	if SceneTransition.scene_swapped.is_connected(on_swapped):
		SceneTransition.scene_swapped.disconnect(on_swapped)
	if SceneTransition.transition_failed.is_connected(on_failed):
		SceneTransition.transition_failed.disconnect(on_failed)

	return bool(state_box["ok"])
