@tool
class_name MolotokPlaytestRequest
extends RefCounted
## Transient file-backed spawn override for launching a playtest from the 3D editor camera.
##
## Writes the editor camera pose to a JSON file under `user://` before calling
## `EditorInterface.play_current_scene()`, so the running [Player] can consume the override
## once on startup without modifying or saving the edited `.tscn` scene file.

## Default user-data path for the transient playtest request JSON file.
const DEFAULT_PATH: String = "user://molotok_playtest_request.json"

## Maximum age in seconds before an unconsumed playtest request is treated as stale.
const TTL_SECONDS: float = 120.0


## Writes a transient playtest spawn request for [param scene_path] at [param path].
## Returns true on success, or false if [param scene_path] is empty or writing fails.
static func write(
	scene_path: String,
	spawn_position: Vector3,
	spawn_yaw: float,
	spawn_pitch: float,
	path: String = DEFAULT_PATH,
	now_unix: float = -1.0,
) -> bool:
	var clean_scene_path: String = scene_path.strip_edges()
	if clean_scene_path.is_empty():
		return false

	var abs_dir: String = ProjectSettings.globalize_path(path.get_base_dir())
	if not abs_dir.is_empty() and not DirAccess.dir_exists_absolute(abs_dir):
		var mk_err: Error = DirAccess.make_dir_recursive_absolute(abs_dir)
		if mk_err != OK:
			return false

	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false

	var stamp: float = now_unix if now_unix > 0.0 else Time.get_unix_time_from_system()
	var payload: Dictionary = {
		"stamp": stamp,
		"scene_path": clean_scene_path,
		"spawn_position": [spawn_position.x, spawn_position.y, spawn_position.z],
		"spawn_yaw": spawn_yaw,
		"spawn_pitch": spawn_pitch,
	}
	file.store_string(JSON.stringify(payload))
	file.close()
	return true


## Reads and unconditionally deletes the playtest request file at [param path].
## Returns the parsed request dictionary when valid, unexpired, and matching
## [param expected_scene_path]; otherwise returns an empty dictionary.
static func consume(
	expected_scene_path: String,
	path: String = DEFAULT_PATH,
	now_unix: float = -1.0,
) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}

	var text: String = ""
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file != null:
		text = file.get_as_text().strip_edges()
		# Close handle before deleting so Windows does not reject the removal.
		file.close()

	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	if text.is_empty():
		return {}

	var json: JSON = JSON.new()
	if json.parse(text) != OK:
		return {}
	if not (json.data is Dictionary):
		return {}

	var raw: Dictionary = json.data as Dictionary
	var raw_stamp: Variant = raw.get("stamp", 0.0)
	var stamp: float = 0.0
	if raw_stamp is float or raw_stamp is int:
		stamp = float(raw_stamp)
	var current_time: float = now_unix if now_unix > 0.0 else Time.get_unix_time_from_system()
	if stamp <= 0.0 or (current_time - stamp) > TTL_SECONDS:
		return {}

	var raw_scene_path: Variant = raw.get("scene_path", "")
	var req_scene_path: String = (
		(raw_scene_path as String).strip_edges() if raw_scene_path is String else ""
	)
	var clean_expected: String = expected_scene_path.strip_edges()
	if req_scene_path.is_empty() or clean_expected.is_empty() or req_scene_path != clean_expected:
		return {}

	var raw_pos: Variant = raw.get("spawn_position", null)
	if not (raw_pos is Array):
		return {}
	var pos_arr: Array = raw_pos as Array
	if pos_arr.size() != 3:
		return {}
	for comp: Variant in pos_arr:
		if not (comp is float or comp is int):
			return {}

	var spawn_position: Vector3 = Vector3(float(pos_arr[0]), float(pos_arr[1]), float(pos_arr[2]))
	var raw_yaw: Variant = raw.get("spawn_yaw", 0.0)
	var raw_pitch: Variant = raw.get("spawn_pitch", 0.0)
	var spawn_yaw: float = float(raw_yaw) if (raw_yaw is float or raw_yaw is int) else 0.0
	var spawn_pitch: float = float(raw_pitch) if (raw_pitch is float or raw_pitch is int) else 0.0

	return {
		"stamp": stamp,
		"scene_path": req_scene_path,
		"spawn_position": spawn_position,
		"spawn_yaw": spawn_yaw,
		"spawn_pitch": spawn_pitch,
	}
