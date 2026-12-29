@tool
class_name MolotokPrefabExporter
extends RefCounted
## Exports a single [MolotokBrush] or multi-node 3D selection into a reusable .tscn prefab.

## Duplicate flags preserving signals, groups, scripts, and nested instanced scenes.
const _CLONE_FLAGS: int = (
	Node.DUPLICATE_SIGNALS
	| Node.DUPLICATE_GROUPS
	| Node.DUPLICATE_SCRIPTS
	| Node.DUPLICATE_USE_INSTANTIATION
)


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

	if not (brush is MolotokBrush):
		return {"ok": false, "error": "Expected MolotokBrush.", "path": ""}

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
		export_brush.soft_edges = src.soft_edges.duplicate()
		export_brush.brush_material = src.brush_material
	else:
		return {"ok": false, "error": "Expected MolotokBrush.", "path": ""}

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


## Saves one or more top-level 3D nodes as a reusable .tscn prefab under [param out_dir].
static func save_nodes_as_prefab(
	nodes: Array[Node],
	prefab_name: String,
	out_dir: String = "res://prefabs/custom",
	allow_overwrite: bool = false,
) -> Dictionary:
	var targets: Array[Node3D] = MolotokPlacer.filter_top_level_nodes(nodes)
	if targets.is_empty():
		return {
			"ok": false,
			"error": "Select one or more 3D nodes first.",
			"path": "",
			"anchor_transform": Transform3D.IDENTITY,
		}

	var snake_name: String = _sanitize_snake_name(prefab_name)
	if snake_name.is_empty():
		return {
			"ok": false,
			"error": "Prefab name cannot be empty.",
			"path": "",
			"anchor_transform": Transform3D.IDENTITY,
		}

	var saved_path: String = resolve_prefab_path(prefab_name, out_dir)
	if not allow_overwrite and FileAccess.file_exists(saved_path):
		return {
			"ok": false,
			"exists": true,
			"error": "Prefab already exists: %s" % saved_path.get_file(),
			"path": saved_path,
			"anchor_transform": Transform3D.IDENTITY,
		}

	if _is_single_bare_brush(targets):
		var single_brush: MolotokBrush = targets[0] as MolotokBrush
		var single_anchor: Transform3D = _get_node_world_transform(single_brush)
		var single_res: Dictionary = save_brush_as_prefab(
			single_brush, prefab_name, out_dir, allow_overwrite
		)
		single_res["anchor_transform"] = single_anchor
		return single_res

	var anchor_xform: Transform3D = compute_selection_anchor(targets)
	var anchor_inv: Transform3D = anchor_xform.affine_inverse()
	var export_root: Node3D = Node3D.new()
	export_root.name = _to_pascal_case(snake_name)
	export_root.transform = Transform3D.IDENTITY

	for src_node: Node3D in targets:
		var cloned: Node = src_node.duplicate(_CLONE_FLAGS)
		if not is_instance_valid(cloned) or not (cloned is Node3D):
			if is_instance_valid(cloned):
				cloned.free()
			export_root.free()
			return {
				"ok": false,
				"error": "Failed to clone node '%s' for export." % String(src_node.name),
				"path": "",
				"anchor_transform": Transform3D.IDENTITY,
			}
		var cloned_3d: Node3D = cloned as Node3D
		cloned_3d.name = src_node.name
		var src_world_xform: Transform3D = _get_node_world_transform(src_node)
		cloned_3d.transform = anchor_inv * src_world_xform
		export_root.add_child(cloned_3d, true)
		_prepare_cloned_subtree(cloned_3d, export_root)

	var clean_dir: String = saved_path.get_base_dir()
	var mk_err: Error = DirAccess.make_dir_recursive_absolute(clean_dir)
	if mk_err != OK and mk_err != ERR_ALREADY_EXISTS:
		export_root.free()
		return {
			"ok": false,
			"error": "Failed to create output directory.",
			"path": "",
			"anchor_transform": Transform3D.IDENTITY,
		}

	var packed: PackedScene = PackedScene.new()
	var pack_err: Error = packed.pack(export_root)
	export_root.free()
	if pack_err != OK:
		return {
			"ok": false,
			"error": "Failed to pack prefab scene.",
			"path": "",
			"anchor_transform": Transform3D.IDENTITY,
		}

	var save_err: Error = ResourceSaver.save(packed, saved_path)
	if save_err != OK:
		return {
			"ok": false,
			"error": "Failed to save prefab scene.",
			"path": "",
			"anchor_transform": Transform3D.IDENTITY,
		}

	return {
		"ok": true,
		"error": "",
		"path": saved_path,
		"anchor_transform": anchor_xform,
	}


## Computes the world-space selection anchor (identity rotation at target origins' centroid).
static func compute_selection_anchor(targets: Array[Node3D]) -> Transform3D:
	if targets.is_empty():
		return Transform3D.IDENTITY
	var sum_origin: Vector3 = Vector3.ZERO
	var count: int = 0
	for node_3d: Node3D in targets:
		if not is_instance_valid(node_3d):
			continue
		sum_origin += _get_node_world_transform(node_3d).origin
		count += 1
	if count <= 0:
		return Transform3D.IDENTITY
	return Transform3D(Basis.IDENTITY, sum_origin / float(count))


## Returns true if [param targets] is a single [MolotokBrush] with no custom user child nodes.
static func _is_single_bare_brush(targets: Array[Node3D]) -> bool:
	if targets.size() != 1:
		return false
	var candidate: Node3D = targets[0]
	if not (candidate is MolotokBrush):
		return false
	if not candidate.scene_file_path.is_empty():
		return false
	return not _has_user_children(candidate as MolotokBrush)


## Returns true if [param brush] contains any child outside its generated mesh/collider nodes.
static func _has_user_children(brush: MolotokBrush) -> bool:
	if not is_instance_valid(brush):
		return false
	for child: Node in brush.get_children():
		if not _is_internal_brush_child(child):
			return true
	return false


## Returns true if [param child] is an internal generated [MolotokBrush] mesh or collider node.
static func _is_internal_brush_child(child: Node) -> bool:
	if not is_instance_valid(child):
		return false
	var child_name: StringName = child.name
	return (
		child_name == MolotokBrush.BRUSH_MESH_NODE_NAME
		or child_name == MolotokBrush.BRUSH_SHADOW_MESH_NODE_NAME
		or child_name == MolotokBrush.BRUSH_TOOL_MESH_NODE_NAME
		or String(child_name).begins_with("BrushCol_")
	)


## Returns world transform for [param node] whether or not it is currently inside the SceneTree.
static func _get_node_world_transform(node: Node3D) -> Transform3D:
	if not is_instance_valid(node):
		return Transform3D.IDENTITY
	return node.global_transform if node.is_inside_tree() else node.transform


## Prepares cloned nodes for packing, rebuilding brushes and preserving nested instanced scenes.
static func _prepare_cloned_subtree(node: Node, export_root: Node) -> void:
	if not is_instance_valid(node):
		return
	node.owner = export_root
	if not node.scene_file_path.is_empty():
		return

	if node is MolotokBrush:
		var brush: MolotokBrush = node as MolotokBrush
		brush.vertices = brush.vertices.duplicate()
		var cloned_faces: Array[Dictionary] = []
		for f_dict: Dictionary in brush.faces:
			cloned_faces.append(f_dict.duplicate(true))
		brush.faces = cloned_faces
		brush.serialize_children = true
		brush.rebuild_mesh()
		var tool_mesh: Node = brush.get_node_or_null(
			NodePath(MolotokBrush.BRUSH_TOOL_MESH_NODE_NAME)
		)
		if is_instance_valid(tool_mesh):
			brush.remove_child(tool_mesh)
			tool_mesh.free()

	for child: Node in node.get_children():
		_prepare_cloned_subtree(child, export_root)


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
