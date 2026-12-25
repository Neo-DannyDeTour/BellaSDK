@tool
class_name MolotokPrefabExporter
extends RefCounted
## Exports a [MolotokBrush] or [MolotokWallBrush] into an editable [MolotokBrush] .tscn prefab.


## Resolves the sanitized target `.tscn` path for [param prefab_name] under [param out_dir].
static func resolve_prefab_path(
	prefab_name: String,
	out_dir: String = "res://prefabs/custom",
) -> String:
	var snake_name: String = _sanitize_snake_name(prefab_name)
	if snake_name.is_empty():
		return ""
	var clean_dir: String = out_dir.strip_edges()
	while clean_dir.ends_with("/") and clean_dir != "res://" and clean_dir != "user://":
		clean_dir = clean_dir.substr(0, clean_dir.length() - 1)
	if clean_dir.is_empty():
		clean_dir = "res://prefabs/custom"
	return clean_dir.path_join("%s.tscn" % snake_name)


## Saves [param brush] as an editable [MolotokBrush] prefab scene under [param out_dir].
static func save_brush_as_prefab(
	brush: Node,
	prefab_name: String,
	out_dir: String = "res://prefabs/custom",
	allow_overwrite: bool = false,
) -> Dictionary:
	if not is_instance_valid(brush):
		return {"ok": false, "error": "Invalid MolotokBrush.", "path": ""}

	var snake_name: String = _sanitize_snake_name(prefab_name)
	if snake_name.is_empty():
		return {"ok": false, "error": "Prefab name cannot be empty.", "path": ""}

	if not (brush is MolotokBrush or brush is MolotokWallBrush):
		return {"ok": false, "error": "Expected MolotokBrush or MolotokWallBrush.", "path": ""}

	var saved_path: String = resolve_prefab_path(prefab_name, out_dir)
	if not allow_overwrite and FileAccess.file_exists(saved_path):
		return {
			"ok": false,
			"exists": true,
			"error": "Prefab already exists: %s" % saved_path.get_file(),
			"path": saved_path,
		}

	var export_brush: MolotokBrush = null
	if brush is MolotokBrush:
		var src: MolotokBrush = brush as MolotokBrush
		export_brush = MolotokBrush.new()
		export_brush.vertices = src.vertices.duplicate()
		var cloned_faces: Array[Dictionary] = []
		for f_dict: Dictionary in src.faces:
			cloned_faces.append(f_dict.duplicate(true))
		export_brush.faces = cloned_faces
		export_brush.brush_material = src.brush_material
	elif brush is MolotokWallBrush:
		export_brush = MolotokBrush.from_wall_brush(brush as MolotokWallBrush)

	if not is_instance_valid(export_brush):
		return {"ok": false, "error": "Failed to convert brush for export.", "path": ""}

	export_brush.transform = Transform3D.IDENTITY
	export_brush.collision_layer = 1
	export_brush.collision_mask = 0
	export_brush.serialize_children = true
	export_brush.name = _to_pascal_case(snake_name)
	export_brush.rebuild_mesh()

	var src_mesh_inst: MeshInstance3D = export_brush.get_node_or_null("BrushMesh") as MeshInstance3D
	var src_shadow_inst: MeshInstance3D = (
		export_brush.get_node_or_null("BrushShadowMesh") as MeshInstance3D
	)
	var has_visible_mesh: bool = (
		is_instance_valid(src_mesh_inst)
		and is_instance_valid(src_mesh_inst.mesh)
		and src_mesh_inst.mesh.get_surface_count() > 0
	)
	var has_shadow_mesh: bool = (
		is_instance_valid(src_shadow_inst)
		and is_instance_valid(src_shadow_inst.mesh)
		and src_shadow_inst.mesh.get_surface_count() > 0
	)
	var has_tri_mesh: bool = is_instance_valid(export_brush.get_mesh_triangle_mesh())
	if not has_visible_mesh and not has_shadow_mesh and not has_tri_mesh:
		export_brush.free()
		return {"ok": false, "error": "Brush has no generated mesh.", "path": ""}

	var tool_mesh_inst: Node = export_brush.get_node_or_null("BrushToolMesh")
	if is_instance_valid(tool_mesh_inst):
		export_brush.remove_child(tool_mesh_inst)
		tool_mesh_inst.free()

	var clean_dir: String = saved_path.get_base_dir()
	var mk_err: Error = DirAccess.make_dir_recursive_absolute(clean_dir)
	if mk_err != OK and mk_err != ERR_ALREADY_EXISTS:
		export_brush.free()
		return {"ok": false, "error": "Failed to create output directory.", "path": ""}

	var packed: PackedScene = PackedScene.new()
	var pack_err: Error = packed.pack(export_brush)
	export_brush.free()
	if pack_err != OK:
		return {"ok": false, "error": "Failed to pack prefab scene.", "path": ""}

	var save_err: Error = ResourceSaver.save(packed, saved_path)
	if save_err != OK:
		return {"ok": false, "error": "Failed to save prefab scene.", "path": ""}

	return {"ok": true, "error": "", "path": saved_path}


## Converts an arbitrary prefab name into a clean lowercase snake_case file stem.
static func _sanitize_snake_name(raw_name: String) -> String:
	var stem: String = raw_name.strip_edges()
	if stem.to_lower().ends_with(".tscn"):
		stem = stem.substr(0, stem.length() - 5)
	stem = stem.to_lower()
	var out: String = ""
	var prev_underscore: bool = true
	for idx: int in range(stem.length()):
		var ch: String = stem.substr(idx, 1)
		var is_alnum: bool = (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9")
		if is_alnum:
			out += ch
			prev_underscore = false
		elif not prev_underscore:
			out += "_"
			prev_underscore = true
	while out.ends_with("_"):
		out = out.substr(0, out.length() - 1)
	return out


## Converts a snake_case file stem into a valid PascalCase root node name.
static func _to_pascal_case(snake_name: String) -> String:
	var parts: PackedStringArray = snake_name.split("_", false)
	var out: String = ""
	for part: String in parts:
		if part.is_empty():
			continue
		out += part.substr(0, 1).to_upper() + part.substr(1)
	if out.is_empty():
		return "CustomWallPrefab"
	if out.substr(0, 1) >= "0" and out.substr(0, 1) <= "9":
		return "Wall" + out
	return out
