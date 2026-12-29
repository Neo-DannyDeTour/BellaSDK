## Static helpers detecting whether optional full production assets and dev flags exist.
class_name AssetAvailability
extends RefCounted

## URL to the optional full project asset archive on Google Drive.
const FULL_ASSETS_URL: String = (
	"https://drive.google.com/drive/folders/" + "1EIplMuRXGZBpfP5XdidS_mtlFUrvjh8J?usp=drive_link"
)

## Local gitignored ledger written by [code]tools/scripts/setup_assets.py --mode stubs[/code].
const STUB_LEDGER_PATH: String = "res://assets/.bellasdk_stub_state.json"

## SHA-256 hex digest of the synthetic [code]DUMMY_WAV[/code] placeholder from setup_assets.py.
const DUMMY_WAV_SHA256: String = "3cdd176f8914da7c3d9d298ea2c4793d4d43bf3ce3e7c6cdf1bbe749a0f2f5c9"

## SHA-256 hex digest of the synthetic [code]DUMMY_GLB[/code] placeholder from setup_assets.py.
const DUMMY_GLB_SHA256: String = "eda47e6f1c7979c42270d417d8c2504dda431eefe221b91862be6c63685660aa"

## Root node declaration emitted by [code]setup_assets.py[/code] for synthetic scene stubs.
const DUMMY_TSCN_MARKER: String = '[node name="DummySubScene" type="Node3D"]'

## Maximum byte size inspected when checking whether a scene file is a synthetic stub.
const DUMMY_TSCN_MAX_BYTES: int = 256

## Sentinel gitignored production assets required for full production levels.
const FULL_ASSET_SENTINEL_PATHS: PackedStringArray = [
	"res://assets/sounds/ConcreteFS_1.wav",
	"res://assets/weapons/wolf_hands.tscn",
	"res://assets/models/chain_link_fence_kit/fence_door_bay_4m.glb",
	"res://npcs/bella/bella_player.tscn",
]

## Command-line flags that opt into dev map auto-launch in debug builds.
const DEBUG_AUTO_LAUNCH_FLAGS: PackedStringArray = [
	"--testbed",
	"--auto-launch-testbed",
]

## Cached default result for [method has_full_production_assets] (-1 = unset, 0 = false, 1 = true).
static var _cached_full_assets_result: int = -1


## Clears the process-lifetime cache for default [method has_full_production_assets] checks.
static func reset_asset_detection_cache() -> void:
	_cached_full_assets_result = -1


## Returns true when any opt-in debug auto-launch flag is present in CLI arguments.
static func has_debug_auto_launch_flag(
	cmdline_args: PackedStringArray = OS.get_cmdline_args(),
	user_args: PackedStringArray = OS.get_cmdline_user_args(),
) -> bool:
	for flag: String in DEBUG_AUTO_LAUNCH_FLAGS:
		if cmdline_args.has(flag) or user_args.has(flag):
			return true
	return false


## Returns true when all sentinel production assets from the full archive are installed.
static func has_full_production_assets(
	sentinel_paths: PackedStringArray = FULL_ASSET_SENTINEL_PATHS,
	ledger_path: String = STUB_LEDGER_PATH,
) -> bool:
	var use_cache: bool = (
		sentinel_paths == FULL_ASSET_SENTINEL_PATHS and ledger_path == STUB_LEDGER_PATH
	)
	if use_cache and _cached_full_assets_result != -1:
		return _cached_full_assets_result == 1

	var result: bool = true
	var active_stubs: Dictionary = _load_active_stub_entries(ledger_path)
	for asset_path: String in sentinel_paths:
		if not FileAccess.file_exists(asset_path):
			result = false
			break
		if _is_active_stub_asset(asset_path, active_stubs):
			result = false
			break
		if _is_dummy_stub_payload(asset_path):
			result = false
			break

	if use_cache:
		_cached_full_assets_result = 1 if result else 0
	return result


## Loads the active stub entries dictionary from [param ledger_path], or returns empty if absent.
static func _load_active_stub_entries(ledger_path: String = STUB_LEDGER_PATH) -> Dictionary:
	if ledger_path.is_empty() or not FileAccess.file_exists(ledger_path):
		return {}
	var ledger_file: FileAccess = FileAccess.open(ledger_path, FileAccess.READ)
	if ledger_file == null:
		return {}
	var parsed: Variant = JSON.parse_string(ledger_file.get_as_text())
	if parsed is Dictionary:
		var parsed_dict: Dictionary = parsed as Dictionary
		var files: Variant = parsed_dict.get("files", {})
		if files is Dictionary:
			return files as Dictionary
	return {}


## Returns true if [param asset_path] is recorded as an unmodified active stub in [param stubs].
static func _is_active_stub_asset(asset_path: String, stubs: Dictionary) -> bool:
	if stubs.is_empty():
		return false
	var rel_path: String = asset_path.trim_prefix("res://")
	var entry: Variant = null
	if stubs.has(rel_path):
		entry = stubs[rel_path]
	elif stubs.has(asset_path):
		entry = stubs[asset_path]
	else:
		return false

	var recorded_sha256: String = ""
	if entry is Dictionary:
		var entry_dict: Dictionary = entry as Dictionary
		var raw_sha: Variant = entry_dict.get("sha256", "")
		var sha_str: String = raw_sha if raw_sha is String else ""
		recorded_sha256 = sha_str.to_lower()
	elif entry is String:
		var entry_str: String = entry as String
		recorded_sha256 = entry_str.to_lower()

	if recorded_sha256.is_empty():
		return true

	var actual_sha256: String = FileAccess.get_sha256(asset_path).to_lower()
	if actual_sha256.is_empty():
		return true
	return actual_sha256 == recorded_sha256


## Returns true if [param asset_path] matches a synthetic dummy stub payload from setup_assets.py.
static func _is_dummy_stub_payload(asset_path: String) -> bool:
	var ext: String = asset_path.get_extension().to_lower()
	if ext == "wav" or ext == "glb":
		var actual_sha256: String = FileAccess.get_sha256(asset_path).to_lower()
		if ext == "wav" and actual_sha256 == DUMMY_WAV_SHA256:
			return true
		if ext == "glb" and actual_sha256 == DUMMY_GLB_SHA256:
			return true
		return false

	if ext == "tscn":
		var scene_file: FileAccess = FileAccess.open(asset_path, FileAccess.READ)
		if scene_file == null:
			return false
		var byte_len: int = scene_file.get_length()
		if byte_len <= 0 or byte_len > DUMMY_TSCN_MAX_BYTES:
			return false
		var header: PackedByteArray = scene_file.get_buffer(mini(4, byte_len))
		if header.is_empty() or header[0] == 0x89 or header.has(0):
			return false
		scene_file.seek(0)
		var text: String = scene_file.get_as_text()
		return text.contains(DUMMY_TSCN_MARKER)

	return false
