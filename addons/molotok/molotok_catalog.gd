@tool
class_name MolotokCatalog
extends RefCounted
## Recursive prefab catalog scanner and filter helper for Molotok (headless-safe).

## Identifier for scanning all configured prefab roots.
const ROOT_ALL: String = "all"


## Returns ordered root preset dictionaries with keys: id, label, path.
static func get_root_presets() -> Array[Dictionary]:
	var presets: Array[Dictionary] = []
	presets.append({"id": "prefabs", "label": "Prefabs", "path": "res://prefabs"})
	(
		presets
		. append(
			{
				"id": "factory_shells",
				"label": "Factory Shells",
				"path": "res://environment/factory_shells",
			}
		)
	)
	presets.append({"id": "props", "label": "Props", "path": "res://props"})
	presets.append({"id": ROOT_ALL, "label": "All", "path": ""})
	return presets


## Recursively scans [param root_id] for .tscn prefabs and returns entries sorted by name.
static func scan_root(root_id: String) -> Array[Dictionary]:
	var normalized: String = root_id.strip_edges().to_lower()
	var presets: Array[Dictionary] = get_root_presets()
	var results: Array[Dictionary] = []

	if normalized == ROOT_ALL:
		for preset: Dictionary in presets:
			var pid: String = _get_str(preset, "id")
			if pid == ROOT_ALL:
				continue
			var ppath: String = _get_str(preset, "path")
			var plabel: String = _get_str(preset, "label")
			_scan_directory_recursive(ppath, ppath, plabel, results)
	else:
		for preset: Dictionary in presets:
			var pid: String = _get_str(preset, "id").to_lower()
			var plabel: String = _get_str(preset, "label")
			var ppath: String = _get_str(preset, "path")
			if (
				normalized == pid
				or normalized == plabel.to_lower()
				or root_id.strip_edges() == ppath
			):
				_scan_directory_recursive(ppath, ppath, plabel, results)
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


## Filters [param entries] by [param category] and case-insensitive [param query] substring.
static func filter_entries(
	entries: Array[Dictionary],
	category: String,
	query: String,
) -> Array[Dictionary]:
	var target_cat: String = category.strip_edges()
	var filter_cat: bool = not target_cat.is_empty() and target_cat != "All Categories"
	var needle: String = query.strip_edges().to_lower()
	var filter_query: bool = not needle.is_empty()

	if not filter_cat and not filter_query:
		return entries.duplicate()

	var filtered: Array[Dictionary] = []
	for entry: Dictionary in entries:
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


## Recursively traverses [param current_dir] collecting .tscn scene metadata into [param out].
static func _scan_directory_recursive(
	root_path: String,
	current_dir: String,
	root_label: String,
	out: Array[Dictionary],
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
			if item.to_lower() != "materials":
				_scan_directory_recursive(root_path, full_path, root_label, out)
		elif item.to_lower().ends_with(".tscn"):
			var cat: String = _extract_category(root_path, full_path)
			(
				out
				. append(
					{
						"path": full_path,
						"name": item.get_basename(),
						"category": cat,
						"root_label": root_label,
					}
				)
			)
		item = dir.get_next()
	dir.list_dir_end()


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


## Case-insensitive alphabetical comparator by entry name, then path.
static func _compare_entries(left: Dictionary, right: Dictionary) -> bool:
	var left_name: String = _get_str(left, "name").to_lower()
	var right_name: String = _get_str(right, "name").to_lower()
	if left_name != right_name:
		return left_name < right_name
	return _get_str(left, "path") < _get_str(right, "path")
