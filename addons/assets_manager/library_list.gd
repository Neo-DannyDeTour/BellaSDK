@tool
extends ItemList

signal drag_failed(message: String)

var drag_allowed := true
var drag_validator: Callable
var tag_drag_source: Callable


func _get_drag_data(at_position: Vector2) -> Variant:
	var index := get_item_at_position(at_position, true)
	if index < 0:
		return null
	var sources: Array[String] = []
	if is_selected(index):
		for selected_index in get_selected_items():
			sources.append(str(get_item_metadata(selected_index)))
	else:
		sources.append(str(get_item_metadata(index)))
	var tag_data: Dictionary = tag_drag_source.call(sources) if tag_drag_source.is_valid() else {}
	var staged := _stage_drag_files(sources) if drag_allowed else PackedStringArray()
	if staged.is_empty() and tag_data.is_empty():
		if not drag_allowed:
			drag_failed.emit("ZIP entries cannot be dragged to the project. Use a copy action to import them.")
		return null
	var label := Label.new()
	label.text = sources[0].get_file() if sources.size() == 1 else "%d files" % sources.size()
	set_drag_preview(label)
	if staged.is_empty():
		return {"type": "asset_manager_tags", "asset_manager_tags": tag_data}
	return {"type": "files", "files": staged, "asset_manager_tags": tag_data}


func _stage_drag_file(source: String) -> String:
	var staged := _stage_drag_files([source])
	return staged[0] if not staged.is_empty() else ""


func _stage_drag_files(sources: Array[String]) -> PackedStringArray:
	var names: Dictionary = {}
	for source in sources:
		if drag_validator.is_valid():
			var problem: String = drag_validator.call(source)
			if not problem.is_empty():
				drag_failed.emit(problem)
				return PackedStringArray()
		if DirAccess.dir_exists_absolute(source):
			drag_failed.emit("Folder dragging is not supported. Select files instead.")
			return PackedStringArray()
		if not FileAccess.file_exists(source):
			drag_failed.emit("Cannot drag missing file: " + source)
			return PackedStringArray()
		var name := source.get_file()
		var key := name.to_lower() if OS.get_name() in ["Windows", "macOS"] else name
		if names.has(key):
			drag_failed.emit("Cannot drag files with the same name: " + name)
			return PackedStringArray()
		names[key] = true
	var directory := "res://.godot/asset_manager_drag/%s" % str(Time.get_ticks_usec())
	var error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
	if error != OK:
		drag_failed.emit("Could not prepare drag: %s" % error_string(error))
		return PackedStringArray()
	var staged := PackedStringArray()
	for source in sources:
		var target := directory.path_join(source.get_file())
		error = DirAccess.copy_absolute(source, ProjectSettings.globalize_path(target))
		if error != OK:
			for path in staged:
				DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
			DirAccess.remove_absolute(ProjectSettings.globalize_path(directory))
			drag_failed.emit("Could not prepare drag: %s: %s" % [source, error_string(error)])
			return PackedStringArray()
		staged.append(target)
	return staged
