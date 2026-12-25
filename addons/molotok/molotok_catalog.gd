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
static func scan_root(root_id: String) -> Array[Dictionary]:
	var normalized: String = root_id.strip_edges().to_lower()
	var presets: Array[Dictionary] = get_root_presets()
	var results: Array[Dictionary] = []
	var seen_paths: Dictionary[String, bool] = {}

	if normalized == ROOT_ALL:
		for preset: Dictionary in presets:
			var pid: String = _get_str(preset, "id")
			if pid == ROOT_ALL:
				continue
			_scan_preset(preset, results, seen_paths)
	else:
		for preset: Dictionary in presets:
			var pid: String = _get_str(preset, "id").to_lower()
			var plabel: String = _get_str(preset, "label")
			var ppath: String = _get_str(preset, "path")
			if (
				normalized == pid
				or normalized == plabel.to_lower()
				or _normalize_path(root_id) == ppath
			):
				_scan_preset(preset, results, seen_paths)
				break

	results.sort_custom(_compare_entries)
	return results


## Extracts sorted unique category strings from catalog [param entries].
static func extract_categories(entries: Array[Dictionary]) -> Array[String]:
	var seen: Dictionary[String, bool] = {}
	var categories: Array[String] = []
	for entry: Dictionary in entries:
		var cat: String = _get_str(entry, "category")
		if not cat.is_empty() and not seen.has(cat):
			seen[cat] = true
			categories.append(cat)
	categories.sort()
	return categories


## Filters [param entries] by [param category], [param query], and optional [param asset_type].
static func filter_entries(
	entries: Array[Dictionary],
	category: String,
	query: String,
	asset_type: String = TYPE_ALL,
) -> Array[Dictionary]:
	var target_cat: String = category.strip_edges()
	var filter_cat: bool = not target_cat.is_empty() and target_cat != "All Categories"
	var target_type: String = asset_type.strip_edges()
	var filter_type: bool = not target_type.is_empty() and target_type != TYPE_ALL
	var needle: String = query.strip_edges().to_lower()
	var filter_query: bool = not needle.is_empty()

	if not filter_cat and not filter_type and not filter_query:
		return entries.duplicate()

	var filtered: Array[Dictionary] = []
	for entry: Dictionary in entries:
		if filter_type:
			var entry_type: String = _get_str(entry, "asset_type")
			if entry_type != target_type:
				continue
		var entry_cat: String = _get_str(entry, "category")
		if filter_cat and entry_cat != target_cat:
			continue
		if filter_query:
			var entry_name: String = _get_str(entry, "name").to_lower()
			var entry_path: String = _get_str(entry, "path").to_lower()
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
) -> void:
	var ppath: String = _get_str(preset, "path")
	if ppath.is_empty():
		return
	var plabel: String = _get_str(preset, "label")
	var asset_type: String = _get_str(preset, "asset_type")
	var include_materials: bool = _get_bool(preset, "include_materials")
	_scan_directory_recursive(ppath, ppath, plabel, asset_type, include_materials, out, seen_paths)


## Recursively traverses [param current_dir] collecting .tscn scenes and Material resources.
static func _scan_directory_recursive(
	root_path: String,
	current_dir: String,
	root_label: String,
	default_asset_type: String,
	include_materials_dirs: bool,
	out: Array[Dictionary],
	seen_paths: Dictionary[String, bool],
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
						}
					)
				)
			elif (
				(lower_item.ends_with(".tres") or lower_item.ends_with(".material"))
				and is_material_resource_file(full_path)
			):
				seen_paths[full_path] = true
				var mat_cat: String = _extract_category(root_path, full_path)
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
						}
					)
				)
		item = dir.get_next()
	dir.list_dir_end()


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
			var known_id: String = _get_str(known, "id")
			used_ids[known_id] = true
			return {
				"id": known_id,
				"label": _get_str(known, "label"),
				"path": normalized,
				"asset_type": _get_str(known, "asset_type"),
				"include_materials": _get_bool(known, "include_materials"),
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


## Safely reads a String field from a catalog [Dictionary] without Variant warnings.
static func _get_str(dict: Dictionary, key: String) -> String:
	var raw: Variant = dict.get(key, "")
	if raw is String:
		return raw
	return ""


## Safely reads a bool field from a catalog [Dictionary] without Variant warnings.
static func _get_bool(dict: Dictionary, key: String) -> bool:
	var raw: Variant = dict.get(key, false)
	if raw is bool:
		return raw
	return false


## Case-insensitive alphabetical comparator by entry name, then path.
static func _compare_entries(left: Dictionary, right: Dictionary) -> bool:
	var left_name: String = _get_str(left, "name").to_lower()
	var right_name: String = _get_str(right, "name").to_lower()
	if left_name != right_name:
		return left_name < right_name
	return _get_str(left, "path") < _get_str(right, "path")
