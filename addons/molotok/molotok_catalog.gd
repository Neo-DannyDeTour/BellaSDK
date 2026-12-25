@tool
class_name MolotokCatalog
extends RefCounted
## Recursive unified asset catalog scanner and filter helper for Molotok (headless-safe).

## Identifier for scanning all configured asset roots.
const ROOT_ALL: String = "all"

## ProjectSettings key storing the configurable list of asset browser root directories.
const SETTING_ASSET_ROOTS: String = "addons/molotok/asset_roots"

## Asset type filter value showing every indexed asset.
const TYPE_ALL: String = "All Types"

## Asset type filter value for architectural prefabs, shells, and props.
const TYPE_PREFABS_PROPS: String = "Prefabs and Props"

## Asset type filter value for interactables, triggers, enemies, and NPCs.
const TYPE_GAMEPLAY_ENTITIES: String = "Gameplay Entities"

## Asset type filter value for material resources (.tres and .material).
const TYPE_MATERIALS: String = "Materials"

## Availability status for assets whose dependencies exist and are not LFS pointers or stubs.
const AVAILABILITY_AVAILABLE: String = "available"

## Availability status for assets missing themselves or any recursive [ext_resource] target.
const AVAILABILITY_MISSING_DEPENDENCY: String = "missing_dependency"

## Availability status for assets referencing an unpulled Git LFS v1 pointer file.
const AVAILABILITY_LFS_POINTER: String = "lfs_pointer"

## Availability status for assets backed by active stub ledger entries or DummySubScene payloads.
const AVAILABILITY_STUBBED: String = "stubbed"

## Canonical first-line header identifying an unpulled Git LFS v1 pointer file.
const GIT_LFS_POINTER_HEADER: String = "version https://git-lfs.github.com/spec/v1"

## Maximum file size in bytes considered when probing for a Git LFS pointer header.
const GIT_LFS_MAX_POINTER_BYTES: int = 1024

## Maximum recursion depth when statically inspecting nested .tscn/.tres ext_resource targets.
const MAX_DEPENDENCY_DEPTH: int = 4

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

## Shell command referenced in tooltips for installing full production assets.
const SETUP_ASSETS_COMMAND: String = "tools/scripts/update_assets.sh"

## Ordered asset type filter labels displayed in MolotokDock.
const ASSET_TYPE_FILTERS: Array[String] = [
	TYPE_ALL,
	TYPE_PREFABS_PROPS,
	TYPE_GAMEPLAY_ENTITIES,
	TYPE_MATERIALS,
]

## Default asset root paths used when ProjectSettings does not override them.
const DEFAULT_ASSET_ROOTS: PackedStringArray = [
	"res://prefabs",
	"res://environment/factory_shells",
	"res://props",
	"res://interactables",
	"res://triggers",
	"res://enemies",
	"res://npcs",
	"res://assets/materials",
	"res://prefabs/materials",
]

## Built-in metadata overrides for default root paths so labels, IDs, and asset types stay stable.
const _KNOWN_ROOT_META: Dictionary = {
	"res://prefabs":
	{
		"id": "prefabs",
		"label": "Prefabs",
		"asset_type": TYPE_PREFABS_PROPS,
		"include_materials": false,
	},
	"res://environment/factory_shells":
	{
		"id": "factory_shells",
		"label": "Factory Shells",
		"asset_type": TYPE_PREFABS_PROPS,
		"include_materials": false,
	},
	"res://props":
	{
		"id": "props",
		"label": "Props",
		"asset_type": TYPE_PREFABS_PROPS,
		"include_materials": false,
	},
	"res://interactables":
	{
		"id": "interactables",
		"label": "Interactables",
		"asset_type": TYPE_GAMEPLAY_ENTITIES,
		"include_materials": false,
	},
	"res://triggers":
	{
		"id": "triggers",
		"label": "Triggers",
		"asset_type": TYPE_GAMEPLAY_ENTITIES,
		"include_materials": false,
	},
	"res://enemies":
	{
		"id": "enemies",
		"label": "Enemies",
		"asset_type": TYPE_GAMEPLAY_ENTITIES,
		"include_materials": false,
	},
	"res://npcs":
	{
		"id": "npcs",
		"label": "NPCs",
		"asset_type": TYPE_GAMEPLAY_ENTITIES,
		"include_materials": false,
	},
	"res://assets/materials":
	{
		"id": "assets_materials",
		"label": "Materials",
		"asset_type": TYPE_MATERIALS,
		"include_materials": true,
	},
	"res://prefabs/materials":
	{
		"id": "prefabs_materials",
		"label": "Prefab Materials",
		"asset_type": TYPE_MATERIALS,
		"include_materials": true,
	},
}


## Ensures [constant SETTING_ASSET_ROOTS] is registered in [ProjectSettings] for editor editing.
static func ensure_project_settings() -> void:
	if not ProjectSettings.has_setting(SETTING_ASSET_ROOTS):
		ProjectSettings.set_setting(SETTING_ASSET_ROOTS, DEFAULT_ASSET_ROOTS.duplicate())
	ProjectSettings.set_initial_value(SETTING_ASSET_ROOTS, DEFAULT_ASSET_ROOTS.duplicate())
	(
		ProjectSettings
		. add_property_info(
			{
				"name": SETTING_ASSET_ROOTS,
				"type": TYPE_PACKED_STRING_ARRAY,
				"hint": PROPERTY_HINT_NONE,
				"hint_string": "",
			}
		)
	)


## Returns configured root folder paths from [ProjectSettings], falling back to defaults.
static func get_configured_root_paths() -> PackedStringArray:
	var configured: PackedStringArray = PackedStringArray()
	if ProjectSettings.has_setting(SETTING_ASSET_ROOTS):
		var raw: Variant = ProjectSettings.get_setting(SETTING_ASSET_ROOTS)
		if raw is PackedStringArray:
			configured = _normalize_root_paths(raw as PackedStringArray)
		elif raw is Array:
			var temp: PackedStringArray = PackedStringArray()
			for item: Variant in raw as Array:
				if item is String:
					temp.append(item as String)
			configured = _normalize_root_paths(temp)
	if configured.is_empty():
		return DEFAULT_ASSET_ROOTS.duplicate()
	return configured


## Returns ordered root preset dictionaries (id, label, path, asset_type, include_materials).
static func get_root_presets() -> Array[Dictionary]:
	var presets: Array[Dictionary] = []
	var used_ids: Dictionary[String, bool] = {}
	var paths: PackedStringArray = get_configured_root_paths()
	for root_path: String in paths:
		var preset: Dictionary = _build_preset_for_path(root_path, used_ids)
		presets.append(preset)
	(
		presets
		. append(
			{
				"id": ROOT_ALL,
				"label": "All",
				"path": "",
				"asset_type": TYPE_ALL,
				"include_materials": true,
			}
		)
	)
	return presets


## Recursively scans [param root_id] for .tscn scenes and material resources sorted by name.
static func scan_root(root_id: String, ledger_path: String = STUB_LEDGER_PATH) -> Array[Dictionary]:
	var normalized: String = root_id.strip_edges().to_lower()
	var presets: Array[Dictionary] = get_root_presets()
	var results: Array[Dictionary] = []
	var seen_paths: Dictionary[String, bool] = {}
	var avail_context: Dictionary = create_availability_context(ledger_path)

	if normalized == ROOT_ALL:
		for preset: Dictionary in presets:
			var pid: String = MolotokGeometryUtils.get_str(preset, "id")
			if pid == ROOT_ALL:
				continue
			_scan_preset(preset, results, seen_paths, avail_context)
	else:
		for preset: Dictionary in presets:
			var pid: String = MolotokGeometryUtils.get_str(preset, "id").to_lower()
			var plabel: String = MolotokGeometryUtils.get_str(preset, "label")
			var ppath: String = MolotokGeometryUtils.get_str(preset, "path")
			if (
				normalized == pid
				or normalized == plabel.to_lower()
				or _normalize_path(root_id) == ppath
			):
				_scan_preset(preset, results, seen_paths, avail_context)
				break

	results.sort_custom(_compare_entries)
	return results


## Returns true if [param entry] is classified as available (or lacks availability metadata).
static func is_entry_available(entry: Dictionary) -> bool:
	var status: String = MolotokGeometryUtils.get_str(entry, "availability", AVAILABILITY_AVAILABLE)
	return status.is_empty() or status == AVAILABILITY_AVAILABLE


## Returns true if [param file_path] starts with a Git LFS v1 pointer header.
static func is_git_lfs_pointer(file_path: String) -> bool:
	if file_path.is_empty() or not FileAccess.file_exists(file_path):
		return false
	var file: FileAccess = FileAccess.open(file_path, FileAccess.READ)
	if file == null:
		return false
	var file_len: int = file.get_length()
	if file_len <= 0 or file_len > GIT_LFS_MAX_POINTER_BYTES:
		file.close()
		return false
	var prefix_bytes: PackedByteArray = GIT_LFS_POINTER_HEADER.to_ascii_buffer()
	if file_len < prefix_bytes.size():
		file.close()
		return false
	var header_bytes: PackedByteArray = file.get_buffer(prefix_bytes.size())
	file.close()
	return header_bytes == prefix_bytes


## Extracts declared [ext_resource] target paths from a .tscn or .tres header without loading it.
static func extract_ext_resource_paths(file_path: String) -> PackedStringArray:
	var paths: PackedStringArray = PackedStringArray()
	var ext: String = file_path.get_extension().to_lower()
	if ext != "tscn" and ext != "tres":
		return paths
	if not FileAccess.file_exists(file_path):
		return paths
	var file: FileAccess = FileAccess.open(file_path, FileAccess.READ)
	if file == null:
		return paths
	var marker: String = 'path="'
	while not file.eof_reached():
		var line: String = file.get_line().strip_edges()
		if line.is_empty():
			continue
		if (
			line.begins_with("[sub_resource")
			or line.begins_with("[node")
			or line.begins_with("[resource")
			or line.begins_with("[connection")
		):
			break
		if not line.begins_with("[ext_resource"):
			continue
		var start_idx: int = line.find(marker)
		if start_idx < 0:
			continue
		start_idx += marker.length()
		var end_idx: int = line.find('"', start_idx)
		if end_idx <= start_idx:
			continue
		var dep_path: String = line.substr(start_idx, end_idx - start_idx).strip_edges()
		if dep_path.is_empty():
			continue
		if not dep_path.begins_with("res://") and not dep_path.begins_with("user://"):
			dep_path = file_path.get_base_dir().path_join(dep_path)
		paths.append(dep_path)
	file.close()
	return paths


## Loads active stub ledger entries from [param ledger_path], returning empty when absent.
static func load_active_stub_entries(ledger_path: String = STUB_LEDGER_PATH) -> Dictionary:
	if ledger_path.is_empty() or not FileAccess.file_exists(ledger_path):
		return {}
	var ledger_file: FileAccess = FileAccess.open(ledger_path, FileAccess.READ)
	if ledger_file == null:
		return {}
	var text: String = ledger_file.get_as_text()
	ledger_file.close()
	var json: JSON = JSON.new()
	if json.parse(text) != OK:
		return {}
	var parsed: Variant = json.data
	if parsed is Dictionary:
		var parsed_dict: Dictionary = parsed as Dictionary
		var files: Variant = parsed_dict.get("files", {})
		if files is Dictionary:
			return files as Dictionary
	return {}


## Creates a reusable memoization context for batch availability evaluation during a scan.
static func create_availability_context(
	ledger_path: String = STUB_LEDGER_PATH,
	max_depth: int = MAX_DEPENDENCY_DEPTH,
) -> Dictionary:
	return {
		"active_stubs": load_active_stub_entries(ledger_path),
		"max_depth": maxi(max_depth, 0),
		"file_exists_cache": {},
		"lfs_cache": {},
		"stub_cache": {},
		"ext_deps_cache": {},
		"result_cache": {},
	}


## Statically classifies [param asset_path] availability (available, missing_dependency, lfs, stub).
static func evaluate_asset_availability(
	asset_path: String,
	context: Dictionary = {},
	ledger_path: String = STUB_LEDGER_PATH,
	max_depth: int = MAX_DEPENDENCY_DEPTH,
) -> Dictionary:
	var ctx: Dictionary = (
		context if not context.is_empty() else create_availability_context(ledger_path, max_depth)
	)
	var effective_depth: int = MolotokGeometryUtils.get_int(ctx, "max_depth", maxi(max_depth, 0))
	if asset_path.is_empty() or not _cached_file_exists(asset_path, ctx):
		return _make_availability_result(
			false,
			AVAILABILITY_MISSING_DEPENDENCY,
			"missing_file",
			"Missing file: %s" % asset_path,
			asset_path,
		)
	if _cached_is_lfs_pointer(asset_path, ctx):
		return _make_availability_result(
			false,
			AVAILABILITY_LFS_POINTER,
			"git_lfs_pointer",
			"Unpulled Git LFS pointer: %s" % asset_path,
			asset_path,
		)
	if _cached_is_stub_asset(asset_path, ctx):
		return _make_availability_result(
			false,
			AVAILABILITY_STUBBED,
			"stubbed",
			"Stubbed placeholder asset: %s" % asset_path,
			asset_path,
		)
	var in_progress: Dictionary[String, bool] = {}
	return _evaluate_dependencies_recursive(asset_path, ctx, in_progress, effective_depth)


## Extracts sorted unique category strings from catalog [param entries].
static func extract_categories(entries: Array[Dictionary]) -> Array[String]:
	var seen: Dictionary[String, bool] = {}
	var categories: Array[String] = []
	for entry: Dictionary in entries:
		var cat: String = MolotokGeometryUtils.get_str(entry, "category")
		if not cat.is_empty() and not seen.has(cat):
			seen[cat] = true
			categories.append(cat)
	categories.sort()
	return categories


## Filters [param entries] by category, query, asset_type, and availability.
static func filter_entries(
	entries: Array[Dictionary],
	category: String,
	query: String,
	asset_type: String = TYPE_ALL,
	include_unavailable: bool = false,
) -> Array[Dictionary]:
	var target_cat: String = category.strip_edges()
	var filter_cat: bool = not target_cat.is_empty() and target_cat != "All Categories"
	var target_type: String = asset_type.strip_edges()
	var filter_type: bool = not target_type.is_empty() and target_type != TYPE_ALL
	var needle: String = query.strip_edges().to_lower()
	var filter_query: bool = not needle.is_empty()

	if include_unavailable and not filter_cat and not filter_type and not filter_query:
		return entries.duplicate()

	var filtered: Array[Dictionary] = []
	for entry: Dictionary in entries:
		if not include_unavailable and not is_entry_available(entry):
			continue
		if filter_type:
			var entry_type: String = MolotokGeometryUtils.get_str(entry, "asset_type")
			if entry_type != target_type:
				continue
		var entry_cat: String = MolotokGeometryUtils.get_str(entry, "category")
		if filter_cat and entry_cat != target_cat:
			continue
		if filter_query:
			var entry_name: String = MolotokGeometryUtils.get_str(entry, "name").to_lower()
			var entry_path: String = MolotokGeometryUtils.get_str(entry, "path").to_lower()
			var cat_lower: String = entry_cat.to_lower()
			if (
				not entry_name.contains(needle)
				and not cat_lower.contains(needle)
				and not entry_path.contains(needle)
			):
				continue
		filtered.append(entry)
	return filtered


## Returns true if [param file_path] is a .material or a .tres Material subclass.
static func is_material_resource_file(file_path: String) -> bool:
	var ext: String = file_path.get_extension().to_lower()
	if ext == "material":
		return true
	if ext != "tres":
		return false
	var res_type: String = _read_tres_resource_type(file_path)
	if res_type.is_empty():
		return false
	if res_type == "Material":
		return true
	var type_name: StringName = StringName(res_type)
	return ClassDB.class_exists(type_name) and ClassDB.is_parent_class(type_name, &"Material")


## Scans a single preset dictionary into [param out], deduplicating by [param seen_paths].
static func _scan_preset(
	preset: Dictionary,
	out: Array[Dictionary],
	seen_paths: Dictionary[String, bool],
	avail_context: Dictionary,
) -> void:
	var ppath: String = MolotokGeometryUtils.get_str(preset, "path")
	if ppath.is_empty():
		return
	var plabel: String = MolotokGeometryUtils.get_str(preset, "label")
	var asset_type: String = MolotokGeometryUtils.get_str(preset, "asset_type")
	var include_materials: bool = MolotokGeometryUtils.get_bool(preset, "include_materials")
	_scan_directory_recursive(
		ppath, ppath, plabel, asset_type, include_materials, out, seen_paths, avail_context
	)


## Recursively traverses [param current_dir] collecting .tscn scenes and Material resources.
static func _scan_directory_recursive(
	root_path: String,
	current_dir: String,
	root_label: String,
	default_asset_type: String,
	include_materials_dirs: bool,
	out: Array[Dictionary],
	seen_paths: Dictionary[String, bool],
	avail_context: Dictionary,
) -> void:
	var dir: DirAccess = DirAccess.open(current_dir)
	if dir == null:
		return
	dir.list_dir_begin()
	var item: String = dir.get_next()
	while not item.is_empty():
		if item == "." or item == ".." or item.begins_with("."):
			item = dir.get_next()
			continue
		var full_path: String = current_dir.path_join(item)
		if dir.current_is_dir():
			if include_materials_dirs or item.to_lower() != "materials":
				_scan_directory_recursive(
					root_path,
					full_path,
					root_label,
					default_asset_type,
					include_materials_dirs,
					out,
					seen_paths,
					avail_context,
				)
		elif not seen_paths.has(full_path):
			var lower_item: String = item.to_lower()
			if lower_item.ends_with(".tscn"):
				seen_paths[full_path] = true
				var cat: String = _extract_category(root_path, full_path)
				var scene_type: String = (
					default_asset_type
					if default_asset_type != TYPE_MATERIALS and not default_asset_type.is_empty()
					else TYPE_PREFABS_PROPS
				)
				var avail: Dictionary = evaluate_asset_availability(full_path, avail_context)
				(
					out
					. append(
						{
							"path": full_path,
							"name": item.get_basename(),
							"category": cat,
							"root_label": root_label,
							"asset_type": scene_type,
							"resource_kind": "scene",
							"availability":
							MolotokGeometryUtils.get_str(
								avail, "availability", AVAILABILITY_AVAILABLE
							),
							"availability_reason": MolotokGeometryUtils.get_str(avail, "reason"),
							"missing_path": MolotokGeometryUtils.get_str(avail, "missing_path"),
						}
					)
				)
			elif (
				(lower_item.ends_with(".tres") or lower_item.ends_with(".material"))
				and is_material_resource_file(full_path)
			):
				seen_paths[full_path] = true
				var mat_cat: String = _extract_category(root_path, full_path)
				var mat_avail: Dictionary = evaluate_asset_availability(full_path, avail_context)
				(
					out
					. append(
						{
							"path": full_path,
							"name": item.get_basename(),
							"category": mat_cat,
							"root_label": root_label,
							"asset_type": TYPE_MATERIALS,
							"resource_kind": "material",
							"availability":
							MolotokGeometryUtils.get_str(
								mat_avail, "availability", AVAILABILITY_AVAILABLE
							),
							"availability_reason":
							MolotokGeometryUtils.get_str(mat_avail, "reason"),
							"missing_path": MolotokGeometryUtils.get_str(mat_avail, "missing_path"),
						}
					)
				)
		item = dir.get_next()
	dir.list_dir_end()


## Builds a standardized availability result dictionary.
static func _make_availability_result(
	ok: bool,
	availability: String,
	code: String,
	reason: String,
	missing_path: String,
) -> Dictionary:
	return {
		"ok": ok,
		"availability": availability,
		"code": code,
		"reason": reason,
		"missing_path": missing_path,
	}


## Memoized [method FileAccess.file_exists] lookup stored inside [param ctx].
static func _cached_file_exists(file_path: String, ctx: Dictionary) -> bool:
	var cache: Dictionary = _get_context_dict(ctx, "file_exists_cache")
	if cache.has(file_path):
		return MolotokGeometryUtils.get_bool(cache, file_path, false)
	var exists: bool = FileAccess.file_exists(file_path)
	cache[file_path] = exists
	return exists


## Memoized Git LFS pointer check stored inside [param ctx].
static func _cached_is_lfs_pointer(file_path: String, ctx: Dictionary) -> bool:
	var cache: Dictionary = _get_context_dict(ctx, "lfs_cache")
	if cache.has(file_path):
		return MolotokGeometryUtils.get_bool(cache, file_path, false)
	var is_lfs: bool = is_git_lfs_pointer(file_path)
	cache[file_path] = is_lfs
	return is_lfs


## Memoized stub ledger and dummy payload check stored inside [param ctx].
static func _cached_is_stub_asset(file_path: String, ctx: Dictionary) -> bool:
	var cache: Dictionary = _get_context_dict(ctx, "stub_cache")
	if cache.has(file_path):
		return MolotokGeometryUtils.get_bool(cache, file_path, false)
	var stubs: Dictionary = _get_context_dict(ctx, "active_stubs")
	var is_stub: bool = _is_active_stub_asset(file_path, stubs) or _is_dummy_stub_payload(file_path)
	cache[file_path] = is_stub
	return is_stub


## Memoized [ext_resource] extraction stored inside [param ctx].
static func _cached_ext_resource_paths(file_path: String, ctx: Dictionary) -> PackedStringArray:
	var cache: Dictionary = _get_context_dict(ctx, "ext_deps_cache")
	if cache.has(file_path):
		var raw_cached: Variant = cache[file_path]
		if raw_cached is PackedStringArray:
			return raw_cached as PackedStringArray
	var deps: PackedStringArray = extract_ext_resource_paths(file_path)
	cache[file_path] = deps
	return deps


## Returns a sub-dictionary from [param ctx], creating it if absent.
static func _get_context_dict(ctx: Dictionary, key: String) -> Dictionary:
	var raw: Variant = ctx.get(key, null)
	if raw is Dictionary:
		return raw as Dictionary
	var created: Dictionary = {}
	ctx[key] = created
	return created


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
		recorded_sha256 = String((entry as Dictionary).get("sha256", "")).to_lower()
	elif entry is String:
		recorded_sha256 = String(entry).to_lower()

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

	if ext == "tscn" or ext == "scn":
		var scene_file: FileAccess = FileAccess.open(asset_path, FileAccess.READ)
		if scene_file == null:
			return false
		var byte_len: int = scene_file.get_length()
		if byte_len <= 0 or byte_len > DUMMY_TSCN_MAX_BYTES:
			scene_file.close()
			return false
		var text: String = scene_file.get_as_text()
		scene_file.close()
		return text.contains(DUMMY_TSCN_MARKER)

	return false


## Recursively validates [ext_resource] dependencies using memoized lookups in [param ctx].
static func _evaluate_dependencies_recursive(
	asset_path: String,
	ctx: Dictionary,
	in_progress: Dictionary[String, bool],
	remaining_depth: int,
) -> Dictionary:
	var result_cache: Dictionary = _get_context_dict(ctx, "result_cache")
	var cache_key: String = "%s|%d" % [asset_path, remaining_depth]
	if result_cache.has(cache_key):
		var raw_cached: Variant = result_cache[cache_key]
		if raw_cached is Dictionary:
			return raw_cached as Dictionary

	if in_progress.has(asset_path):
		return _make_availability_result(true, AVAILABILITY_AVAILABLE, "", "", "")

	in_progress[asset_path] = true
	var dep_paths: PackedStringArray = _cached_ext_resource_paths(asset_path, ctx)
	var final_result: Dictionary = _make_availability_result(
		true, AVAILABILITY_AVAILABLE, "", "", ""
	)
	var hit_cycle: bool = false

	for dep_path: String in dep_paths:
		if not _cached_file_exists(dep_path, ctx):
			final_result = _make_availability_result(
				false,
				AVAILABILITY_MISSING_DEPENDENCY,
				"missing_dependency",
				"Missing dependency: %s" % dep_path,
				dep_path,
			)
			break
		if _cached_is_lfs_pointer(dep_path, ctx):
			final_result = _make_availability_result(
				false,
				AVAILABILITY_LFS_POINTER,
				"lfs_dependency",
				"Unpulled Git LFS pointer dependency: %s" % dep_path,
				dep_path,
			)
			break
		if _cached_is_stub_asset(dep_path, ctx):
			final_result = _make_availability_result(
				false,
				AVAILABILITY_STUBBED,
				"stubbed",
				"Uses stubbed placeholder dependency: %s" % dep_path,
				dep_path,
			)
			break
		if remaining_depth > 0:
			var dep_ext: String = dep_path.get_extension().to_lower()
			if dep_ext == "tscn" or dep_ext == "tres":
				if in_progress.has(dep_path):
					hit_cycle = true
					continue
				var nested: Dictionary = _evaluate_dependencies_recursive(
					dep_path, ctx, in_progress, remaining_depth - 1
				)
				if not MolotokGeometryUtils.get_bool(nested, "ok", false):
					final_result = nested
					break

	in_progress.erase(asset_path)
	if not hit_cycle:
		result_cache[cache_key] = final_result
	return final_result


## Reads only the [gd_resource type="..."] header without loading the resource.
static func _read_tres_resource_type(file_path: String) -> String:
	var file: FileAccess = FileAccess.open(file_path, FileAccess.READ)
	if file == null:
		return ""
	var header: String = ""
	for _line_idx: int in range(4):
		if file.eof_reached():
			break
		var line: String = file.get_line().strip_edges()
		if line.is_empty():
			continue
		header = line
		break
	file.close()
	if not header.begins_with("[gd_resource"):
		return ""
	var marker: String = 'type="'
	var start_idx: int = header.find(marker)
	if start_idx < 0:
		return ""
	start_idx += marker.length()
	var end_idx: int = header.find('"', start_idx)
	if end_idx <= start_idx:
		return ""
	return header.substr(start_idx, end_idx - start_idx)


## Builds a root preset dictionary for [param root_path], inferring metadata for custom roots.
static func _build_preset_for_path(
	root_path: String, used_ids: Dictionary[String, bool]
) -> Dictionary:
	var normalized: String = _normalize_path(root_path)
	if _KNOWN_ROOT_META.has(normalized):
		var raw_known: Variant = _KNOWN_ROOT_META.get(normalized, {})
		if raw_known is Dictionary:
			var known: Dictionary = raw_known as Dictionary
			var known_id: String = MolotokGeometryUtils.get_str(known, "id")
			used_ids[known_id] = true
			return {
				"id": known_id,
				"label": MolotokGeometryUtils.get_str(known, "label"),
				"path": normalized,
				"asset_type": MolotokGeometryUtils.get_str(known, "asset_type"),
				"include_materials": MolotokGeometryUtils.get_bool(known, "include_materials"),
			}

	var rel: String = normalized.trim_prefix("res://")
	var base_id: String = rel.replace("/", "_").replace(" ", "_").to_lower()
	if base_id.is_empty() or base_id == ROOT_ALL:
		base_id = "custom_root"
	var unique_id: String = base_id
	var suffix: int = 2
	while used_ids.has(unique_id):
		unique_id = "%s_%d" % [base_id, suffix]
		suffix += 1
	used_ids[unique_id] = true

	var folder_name: String = normalized.get_file()
	var label: String = folder_name.capitalize() if not folder_name.is_empty() else normalized
	var lower_path: String = normalized.to_lower()
	var is_mat_root: bool = (
		folder_name.to_lower() == "materials"
		or folder_name.to_lower() == "material"
		or lower_path.contains("/materials")
	)
	var inferred_type: String = TYPE_PREFABS_PROPS
	if is_mat_root:
		inferred_type = TYPE_MATERIALS
	elif (
		lower_path.contains("/interactables")
		or lower_path.contains("/triggers")
		or lower_path.contains("/enemies")
		or lower_path.contains("/npcs")
		or lower_path.contains("/entities")
	):
		inferred_type = TYPE_GAMEPLAY_ENTITIES

	return {
		"id": unique_id,
		"label": label,
		"path": normalized,
		"asset_type": inferred_type,
		"include_materials": is_mat_root,
	}


## Normalizes and deduplicates a list of root paths.
static func _normalize_root_paths(paths: PackedStringArray) -> PackedStringArray:
	var result: PackedStringArray = PackedStringArray()
	var seen: Dictionary[String, bool] = {}
	for raw_path: String in paths:
		var normalized: String = _normalize_path(raw_path)
		if normalized.is_empty() or seen.has(normalized):
			continue
		seen[normalized] = true
		result.append(normalized)
	return result


## Trims whitespace and trailing slashes from a resource path.
static func _normalize_path(path: String) -> String:
	var trimmed: String = path.strip_edges()
	while trimmed.ends_with("/") and trimmed != "res://":
		trimmed = trimmed.left(trimmed.length() - 1)
	return trimmed


## Extracts first subfolder under [param root_path], or root folder basename if flat.
static func _extract_category(root_path: String, file_path: String) -> String:
	var prefix: String = root_path if root_path.ends_with("/") else root_path + "/"
	if file_path.begins_with(prefix):
		var rel: String = file_path.substr(prefix.length())
		var slash_idx: int = rel.find("/")
		if slash_idx > 0:
			return rel.substr(0, slash_idx)
	return root_path.get_file()


## Case-insensitive alphabetical comparator by entry name, then path.
static func _compare_entries(left: Dictionary, right: Dictionary) -> bool:
	var left_name: String = MolotokGeometryUtils.get_str(left, "name").to_lower()
	var right_name: String = MolotokGeometryUtils.get_str(right, "name").to_lower()
	if left_name != right_name:
		return left_name < right_name
	return MolotokGeometryUtils.get_str(left, "path") < MolotokGeometryUtils.get_str(right, "path")
