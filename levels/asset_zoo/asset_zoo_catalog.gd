## Discovers and deduplicates showcase assets across BellaSDK zones for [AssetZooBuilder].
@tool
class_name AssetZooCatalog
extends RefCounted

## Ordered zone display names matching the showcase layout.
const ZONE_ORDER: Array[String] = [
	"Prefabs",
	"NPCs",
	"Enemies",
	"Props",
	"Interactables",
	"Weapons",
	"Raw Models",
]

## Maps each scene-based zone name to its root resource directory.
const SCENE_ZONE_DIRS: Dictionary[String, String] = {
	"Prefabs": "res://prefabs",
	"NPCs": "res://npcs",
	"Enemies": "res://enemies",
	"Props": "res://props",
	"Interactables": "res://interactables",
	"Weapons": "res://weapons",
}

## Zone display name for standalone unreferenced 3D model files.
const RAW_MODELS_ZONE: String = "Raw Models"

## Root directory scanned recursively for standalone raw 3D models.
const RAW_MODELS_DIR: String = "res://assets/models"

## Subdirectory under [member RAW_MODELS_DIR] excluded to avoid prefab duplication.
const EXCLUDED_RAW_PREFIX: String = "res://assets/models/prefabs/"

## Allowed file extensions for scene-based zones.
const SCENE_EXTENSIONS: Array[String] = [".tscn"]

## Allowed file extensions for raw 3D model assets.
const MODEL_EXTENSIONS: Array[String] = [".glb", ".gltf", ".obj"]

## Regex matching model resource paths embedded inside `.tscn` text files.
const MODEL_REF_PATTERN: String = "res://assets/models/[^\"'\\s]+\\.(?:glb|gltf|obj)"


## Immutable catalog entry describing a single showcase zone and its sorted asset paths.
class ZoneData:
	extends RefCounted

	## Display name of the zone (for example, `"Prefabs"` or `"Raw Models"`).
	var name: String = ""

	## Alphabetically sorted `res://` asset paths belonging to this zone.
	var paths: Array[String] = []

	## Initializes a [ZoneData] entry with its display name and sorted asset paths.
	func _init(zone_name: String, asset_paths: Array[String]) -> void:
		name = zone_name
		paths = asset_paths


## Scans all BellaSDK asset zones and returns them in [constant ZONE_ORDER].
static func build_catalog() -> Array[ZoneData]:
	var zones: Array[ZoneData] = []
	var seen_paths: Dictionary[String, bool] = {}
	var referenced_models: Dictionary[String, bool] = {}
	var referenced_stems: Dictionary[String, bool] = {}

	var ref_regex: RegEx = RegEx.new()
	var compile_err: int = ref_regex.compile("(?i)" + MODEL_REF_PATTERN)
	if compile_err != OK:
		push_warning("AssetZooCatalog: failed to compile model reference regex.")

	for zone_name: String in ZONE_ORDER:
		if zone_name == RAW_MODELS_ZONE:
			continue
		var root_dir: String = SCENE_ZONE_DIRS.get(zone_name, "")
		var found: Array[String] = _scan_recursive(root_dir, SCENE_EXTENSIONS)
		var unique_paths: Array[String] = []
		for path: String in found:
			var key: String = path.to_lower()
			if seen_paths.has(key):
				continue
			seen_paths[key] = true
			unique_paths.append(path)
			referenced_stems[path.get_file().get_basename().to_lower()] = true
			_collect_tscn_model_refs(path, ref_regex, referenced_models)
		unique_paths.sort()
		zones.append(ZoneData.new(zone_name, unique_paths))

	var raw_paths: Array[String] = _collect_raw_models(
		seen_paths,
		referenced_models,
		referenced_stems,
	)
	zones.append(ZoneData.new(RAW_MODELS_ZONE, raw_paths))
	return zones


## Scans [constant RAW_MODELS_DIR] and excludes prefab sources and referenced models.
static func _collect_raw_models(
	seen_paths: Dictionary[String, bool],
	referenced_models: Dictionary[String, bool],
	referenced_stems: Dictionary[String, bool],
) -> Array[String]:
	var candidates: Array[String] = _scan_recursive(RAW_MODELS_DIR, MODEL_EXTENSIONS)
	var excluded_prefix_lower: String = EXCLUDED_RAW_PREFIX.to_lower()
	var unique_raw: Array[String] = []

	for path: String in candidates:
		var lower_path: String = path.to_lower()
		if lower_path.begins_with(excluded_prefix_lower):
			continue
		if seen_paths.has(lower_path):
			continue
		if referenced_models.has(lower_path):
			continue
		var stem: String = path.get_file().get_basename().to_lower()
		if referenced_stems.has(stem):
			continue
		seen_paths[lower_path] = true
		unique_raw.append(path)

	unique_raw.sort()
	return unique_raw


## Extracts model paths referenced by a `.tscn` file into [param referenced_models].
static func _collect_tscn_model_refs(
	tscn_path: String,
	ref_regex: RegEx,
	referenced_models: Dictionary[String, bool],
) -> void:
	if not FileAccess.file_exists(tscn_path):
		return
	var file: FileAccess = FileAccess.open(tscn_path, FileAccess.READ)
	if file == null:
		return
	var content: String = file.get_as_text()
	file.close()
	if content.is_empty():
		return

	var matches: Array[RegExMatch] = ref_regex.search_all(content)
	for reg_match: RegExMatch in matches:
		var matched_path: String = reg_match.get_string(0).to_lower()
		referenced_models[matched_path] = true


## Recursively collects files under [param root_dir] matching [param extensions].
static func _scan_recursive(
	root_dir: String,
	extensions: Array[String],
) -> Array[String]:
	var results: Array[String] = []
	if root_dir.is_empty():
		return results
	var dir: DirAccess = DirAccess.open(root_dir)
	if dir == null:
		return results

	var err: int = dir.list_dir_begin()
	if err != OK:
		return results

	var entry: String = dir.get_next()
	while not entry.is_empty():
		if not entry.begins_with("."):
			var full_path: String = root_dir.path_join(entry)
			if dir.current_is_dir():
				var sub_results: Array[String] = _scan_recursive(full_path, extensions)
				results.append_array(sub_results)
			elif _has_extension(entry, extensions):
				results.append(full_path)
		entry = dir.get_next()

	dir.list_dir_end()
	return results


## Checks whether [param file_name] ends with any extension in [param extensions].
static func _has_extension(file_name: String, extensions: Array[String]) -> bool:
	var lower_name: String = file_name.to_lower()
	for ext: String in extensions:
		if lower_name.ends_with(ext):
			return true
	return false
