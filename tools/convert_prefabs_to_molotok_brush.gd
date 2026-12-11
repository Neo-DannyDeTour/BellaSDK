## Headless converter migrating 64 geometric and opening prefabs to editable MolotokBrush scenes.
## Run via: godot --headless -s res://tools/convert_prefabs_to_molotok_brush.gd
extends SceneTree

## Folders scanned automatically for target prefab scenes.
const TARGET_DIRS: Array[String] = [
	"res://prefabs/primitives",
	"res://prefabs/openings",
]

## Individual prefab scenes outside primitives/ and openings/ included in the migration.
const EXTRA_TARGETS: Array[String] = [
	"res://prefabs/stairs/stair_landing_2x2.tscn",
	"res://prefabs/architecture/arch_column_cut_4m.tscn",
	"res://prefabs/architecture/arch_column_edge_4m.tscn",
]

## Required shared material path prefix for all converted prefabs.
const MATERIAL_PREFIX: String = "res://prefabs/materials/"

## Fallback shared material if an existing prefab lacks an identifiable material path.
const FALLBACK_MATERIAL: Material = preload("res://prefabs/materials/prefab_grid_grey.tres")

## Maximum triangle budget enforced per prefab by TestPrefabsIntegrity.
const MAX_TRIANGLES: int = 1200


## Collects all 64 target scenes, converts each to MolotokBrush, verifies, and quits.
func _initialize() -> void:
	var targets: PackedStringArray = _collect_targets()
	print("[convert_prefabs] Found %d target prefabs." % targets.size())
	var converted: int = 0
	var failed: int = 0

	for scene_path: String in targets:
		if _convert_one(scene_path):
			converted += 1
		else:
			failed += 1

	print(
		(
			"[convert_prefabs] Converted %d / %d prefabs (failed=%d)."
			% [converted, targets.size(), failed]
		)
	)
	quit(0 if failed == 0 and converted == 64 else 1)


## Gathers the sorted list of 64 target .tscn paths.
func _collect_targets() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for dir_path: String in TARGET_DIRS:
		if not DirAccess.dir_exists_absolute(dir_path):
			continue
		var files: PackedStringArray = DirAccess.get_files_at(dir_path)
		for file_name: String in files:
			if file_name.get_extension() == "tscn":
				out.append(dir_path.path_join(file_name))
	for extra: String in EXTRA_TARGETS:
		if FileAccess.file_exists(extra):
			out.append(extra)
	out.sort()
	return out


## Converts a single prefab scene at [param scene_path] to a serialized MolotokBrush .tscn.
func _convert_one(scene_path: String) -> bool:
	var original_uid: String = _read_scene_uid(scene_path)
	var packed_in: PackedScene = ResourceLoader.load(scene_path) as PackedScene
	if not is_instance_valid(packed_in):
		push_error("[convert_prefabs] Failed to load %s" % scene_path)
		return false

	var src_root: Node = packed_in.instantiate()
	if not is_instance_valid(src_root):
		push_error("[convert_prefabs] Failed to instantiate %s" % scene_path)
		return false

	var root_name: String = String(src_root.name)
	var mat: Material = _extract_shared_material(src_root)
	var orig_colliders: Array[Dictionary] = _extract_convex_colliders(src_root)
	var slug: String = scene_path.get_file().get_basename()

	var brush: MolotokBrush = _build_parametric_brush(slug, mat)
	if not is_instance_valid(brush):
		brush = _build_mesh_brush(src_root, mat)
	src_root.free()

	if not is_instance_valid(brush):
		push_error("[convert_prefabs] Could not build MolotokBrush for %s" % scene_path)
		return false

	brush.name = StringName(root_name)
	brush.collision_layer = 1
	brush.collision_mask = 0
	brush.brush_material = mat
	brush.serialize_children = true
	brush.rebuild_mesh()
	_apply_preserved_colliders(brush, orig_colliders)

	var tri_count: int = _count_brush_triangles(brush)
	if tri_count <= 0 or tri_count > MAX_TRIANGLES:
		push_error("[convert_prefabs] %s triangle count invalid: %d" % [scene_path, tri_count])
		brush.free()
		return false

	var packed_out: PackedScene = PackedScene.new()
	var pack_err: Error = packed_out.pack(brush)
	brush.free()
	if pack_err != OK:
		push_error(
			"[convert_prefabs] pack() failed for %s: %s" % [scene_path, error_string(pack_err)]
		)
		return false

	var save_err: Error = ResourceSaver.save(packed_out, scene_path)
	if save_err != OK:
		push_error(
			"[convert_prefabs] save() failed for %s: %s" % [scene_path, error_string(save_err)]
		)
		return false

	if not original_uid.is_empty():
		_restore_scene_uid(scene_path, original_uid)

	print(
		(
			"[convert_prefabs] OK %-36s tris=%d mat=%s"
			% [slug, tri_count, mat.resource_path.get_file()]
		)
	)
	return true


## Builds a clean parametric MolotokBrush for primitives and flat opening walls.
func _build_parametric_brush(slug: String, mat: Material) -> MolotokBrush:
	var box_specs: Dictionary = _get_box_specs()
	if box_specs.has(slug):
		var raw_spec: Variant = box_specs[slug]
		if raw_spec is Dictionary:
			var params: Dictionary = (raw_spec as Dictionary).duplicate()
			params["centered_y"] = false
			return MolotokPrimitives.create_brush(MolotokPrimitives.ShapeType.BOX, params, mat)

	var cyl_specs: Dictionary = _get_cylinder_specs()
	if cyl_specs.has(slug):
		var raw_cyl: Variant = cyl_specs[slug]
		if raw_cyl is Dictionary:
			return MolotokPrimitives.create_brush(
				MolotokPrimitives.ShapeType.CYLINDER, raw_cyl as Dictionary, mat
			)

	var wedge_specs: Dictionary = _get_wedge_specs()
	if wedge_specs.has(slug):
		var raw_wedge: Variant = wedge_specs[slug]
		if raw_wedge is Dictionary:
			return MolotokPrimitives.create_brush(
				MolotokPrimitives.ShapeType.WEDGE_RAMP, raw_wedge as Dictionary, mat
			)

	if slug == "prim_sphere_1m":
		return (
			MolotokPrimitives
			. create_brush(
				MolotokPrimitives.ShapeType.SPHERE_DOME,
				{"radius": 0.5, "rings": 8, "segments": 16, "is_dome": false, "centered": false},
				mat,
			)
		)
	if slug == "prim_dome_half_4m":
		return (
			MolotokPrimitives
			. create_brush(
				MolotokPrimitives.ShapeType.SPHERE_DOME,
				{"radius": 2.0, "rings": 6, "segments": 16, "is_dome": true, "centered": false},
				mat,
			)
		)
	if slug == "prim_arch_semicircle_4m":
		return (
			MolotokPrimitives
			. create_brush(
				MolotokPrimitives.ShapeType.ARCH,
				{
					"width": 4.0,
					"height": 3.0,
					"depth": 0.5,
					"arch_width": 2.0,
					"arch_height": 2.2,
					"steps": 12,
				},
				mat,
			)
		)

	var opening_specs: Dictionary = _get_opening_wall_specs()
	if opening_specs.has(slug):
		var raw_open: Variant = opening_specs[slug]
		if raw_open is Dictionary:
			return _create_opening_wall_brush(raw_open as Dictionary, mat)

	return null


## Converts a parametric opening wall dictionary into a MolotokBrush.
func _create_opening_wall_brush(spec: Dictionary, mat: Material) -> MolotokBrush:
	var raw_w: Variant = spec.get("width", 4.0)
	var raw_h: Variant = spec.get("height", 3.0)
	var raw_d: Variant = spec.get("depth", 0.25)
	var w: float = float(raw_w) if (raw_w is float or raw_w is int) else 4.0
	var h: float = float(raw_h) if (raw_h is float or raw_h is int) else 3.0
	var d: float = float(raw_d) if (raw_d is float or raw_d is int) else 0.25
	var openings: Array[Rect2] = []
	var raw_rects: Variant = spec.get("openings", [])
	if raw_rects is Array:
		for item: Variant in raw_rects as Array:
			if item is Rect2:
				openings.append(item as Rect2)

	var data: Dictionary = MolotokPrimitives.make_opening_wall(w, h, d, openings)
	var brush: MolotokBrush = MolotokBrush.new()
	brush.brush_material = mat
	var raw_v: Variant = data.get("vertices", PackedVector3Array())
	var raw_f: Variant = data.get("faces", [])
	brush.vertices = raw_v if raw_v is PackedVector3Array else PackedVector3Array()
	var typed_faces: Array[Dictionary] = []
	if raw_f is Array:
		for f_item: Variant in raw_f as Array:
			if f_item is Dictionary:
				typed_faces.append(f_item as Dictionary)
	brush.faces = typed_faces
	return brush


## Builds a MolotokBrush from the first MeshInstance3D under [param src_root], baking its offset.
func _build_mesh_brush(src_root: Node, mat: Material) -> MolotokBrush:
	var mesh_nodes: Array[Node] = src_root.find_children("*", "MeshInstance3D", true, false)
	for node: Node in mesh_nodes:
		var mi: MeshInstance3D = node as MeshInstance3D
		if is_instance_valid(mi) and is_instance_valid(mi.mesh):
			var rel_xform: Transform3D = _compute_relative_transform(src_root, mi)
			var baked_mesh: Mesh = _bake_mesh_transform(mi.mesh, rel_xform)
			return MolotokBrush.from_mesh(baked_mesh, mat)
	return null


## Returns the transform of [param target] relative to [param root].
func _compute_relative_transform(root: Node, target: Node3D) -> Transform3D:
	var chain: Array[Transform3D] = []
	var cursor: Node = target
	while is_instance_valid(cursor) and cursor != root:
		if cursor is Node3D:
			chain.append((cursor as Node3D).transform)
		cursor = cursor.get_parent()
	var result: Transform3D = Transform3D.IDENTITY
	for idx: int in range(chain.size() - 1, -1, -1):
		result = result * chain[idx]
	return result


## Returns [param src_mesh] with [param xform] baked into vertex positions when non-identity.
func _bake_mesh_transform(src_mesh: Mesh, xform: Transform3D) -> Mesh:
	if xform.is_equal_approx(Transform3D.IDENTITY):
		return src_mesh
	var out_mesh: ArrayMesh = ArrayMesh.new()
	var norm_basis: Basis = xform.basis.inverse().transposed()
	for s_idx: int in range(src_mesh.get_surface_count()):
		var arrays: Array = src_mesh.surface_get_arrays(s_idx)
		if arrays.size() <= Mesh.ARRAY_VERTEX:
			continue
		var raw_v: Variant = arrays[Mesh.ARRAY_VERTEX]
		if not (raw_v is PackedVector3Array):
			continue
		var src_verts: PackedVector3Array = raw_v
		var dst_verts: PackedVector3Array = PackedVector3Array()
		dst_verts.resize(src_verts.size())
		for i: int in range(src_verts.size()):
			dst_verts[i] = xform * src_verts[i]
		arrays[Mesh.ARRAY_VERTEX] = dst_verts

		if arrays.size() > Mesh.ARRAY_NORMAL and arrays[Mesh.ARRAY_NORMAL] is PackedVector3Array:
			var src_norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var dst_norms: PackedVector3Array = PackedVector3Array()
			dst_norms.resize(src_norms.size())
			for i: int in range(src_norms.size()):
				dst_norms[i] = (norm_basis * src_norms[i]).normalized()
			arrays[Mesh.ARRAY_NORMAL] = dst_norms

		out_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var surf_mat: Material = src_mesh.surface_get_material(s_idx)
		if is_instance_valid(surf_mat):
			out_mesh.surface_set_material(out_mesh.get_surface_count() - 1, surf_mat)
	return out_mesh


## Extracts direct convex CollisionShape3D specs from [param src_root].
func _extract_convex_colliders(src_root: Node) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for child: Node in src_root.get_children():
		var cs: CollisionShape3D = child as CollisionShape3D
		if not is_instance_valid(cs) or not is_instance_valid(cs.shape):
			continue
		if cs.shape is ConcavePolygonShape3D:
			continue
		out.append({"shape": cs.shape.duplicate(), "transform": cs.transform})
	return out


## Replaces coarse VHACD hulls on [param brush] with exact preserved convex colliders.
func _apply_preserved_colliders(brush: MolotokBrush, colliders: Array[Dictionary]) -> void:
	if colliders.is_empty():
		return
	var to_remove: Array[Node] = []
	for child: Node in brush.get_children():
		if child is CollisionShape3D:
			to_remove.append(child)
	for stale: Node in to_remove:
		brush.remove_child(stale)
		stale.free()

	for idx: int in range(colliders.size()):
		var entry: Dictionary = colliders[idx]
		var raw_shape: Variant = entry.get("shape", null)
		var raw_xform: Variant = entry.get("transform", Transform3D.IDENTITY)
		if not (raw_shape is Shape3D):
			continue
		var cs: CollisionShape3D = CollisionShape3D.new()
		cs.name = StringName("BrushCol_%d" % idx)
		cs.shape = raw_shape as Shape3D
		cs.transform = raw_xform if raw_xform is Transform3D else Transform3D.IDENTITY
		brush.add_child(cs)
		cs.owner = brush


## Extracts the shared material under res://prefabs/materials/ from [param src_root].
func _extract_shared_material(src_root: Node) -> Material:
	var mesh_nodes: Array[Node] = src_root.find_children("*", "MeshInstance3D", true, false)
	for node: Node in mesh_nodes:
		var mi: MeshInstance3D = node as MeshInstance3D
		if not is_instance_valid(mi) or not is_instance_valid(mi.mesh):
			continue
		for surf_i: int in range(mi.mesh.get_surface_count()):
			var mat: Material = mi.get_active_material(surf_i)
			if is_instance_valid(mat) and mat.resource_path.begins_with(MATERIAL_PREFIX):
				return mat
	return FALLBACK_MATERIAL


## Counts emitted triangles across all surfaces of [param brush]'s BrushMesh.
func _count_brush_triangles(brush: MolotokBrush) -> int:
	var mi: MeshInstance3D = brush.get_node_or_null("BrushMesh") as MeshInstance3D
	if not is_instance_valid(mi) or not is_instance_valid(mi.mesh):
		return 0
	var mesh: Mesh = mi.mesh
	var total: int = 0
	for s_idx: int in range(mesh.get_surface_count()):
		var arrays: Array = mesh.surface_get_arrays(s_idx)
		var raw_idx: Variant = arrays[Mesh.ARRAY_INDEX]
		if raw_idx is PackedInt32Array and not (raw_idx as PackedInt32Array).is_empty():
			total += floori(float((raw_idx as PackedInt32Array).size()) / 3.0)
		elif arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array:
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			total += floori(float(verts.size()) / 3.0)
	return total


## Reads any explicit uid:// string from line 1 of an existing .tscn file.
func _read_scene_uid(scene_path: String) -> String:
	var f: FileAccess = FileAccess.open(scene_path, FileAccess.READ)
	if f == null:
		return ""
	var first_line: String = f.get_line()
	f.close()
	var uid_key: String = 'uid="'
	var start: int = first_line.find(uid_key)
	if start < 0:
		return ""
	var val_start: int = start + uid_key.length()
	var val_end: int = first_line.find('"', val_start)
	if val_end <= val_start:
		return ""
	return first_line.substr(val_start, val_end - val_start)


## Restores [param original_uid] in line 1 of [param scene_path] if ResourceSaver altered it.
func _restore_scene_uid(scene_path: String, original_uid: String) -> void:
	var f_read: FileAccess = FileAccess.open(scene_path, FileAccess.READ)
	if f_read == null:
		return
	var text: String = f_read.get_as_text()
	f_read.close()
	var nl: int = text.find("\n")
	if nl < 0:
		return
	var header: String = text.substr(0, nl)
	var body: String = text.substr(nl)
	if header.contains('uid="%s"' % original_uid):
		return
	var updated_header: String = header
	var uid_key: String = 'uid="'
	var uid_pos: int = header.find(uid_key)
	if uid_pos >= 0:
		var val_start: int = uid_pos + uid_key.length()
		var val_end: int = header.find('"', val_start)
		if val_end > val_start:
			updated_header = (header.substr(0, val_start) + original_uid + header.substr(val_end))
	elif header.ends_with("]"):
		updated_header = header.substr(0, header.length() - 1) + ' uid="%s"]' % original_uid
	var f_write: FileAccess = FileAccess.open(scene_path, FileAccess.WRITE)
	if f_write != null:
		f_write.store_string(updated_header + body)
		f_write.close()


## Returns parametric box specifications keyed by prefab slug.
func _get_box_specs() -> Dictionary:
	return {
		"prim_beam_4m": {"width": 0.25, "height": 0.25, "depth": 4.0},
		"prim_cube_1m": {"width": 1.0, "height": 1.0, "depth": 1.0},
		"prim_cube_2m": {"width": 2.0, "height": 2.0, "depth": 2.0},
		"prim_cube_4m": {"width": 4.0, "height": 4.0, "depth": 4.0},
		"prim_pillar_sq_4m": {"width": 0.5, "height": 4.0, "depth": 0.5},
		"prim_slab_1x1": {"width": 1.0, "height": 0.25, "depth": 1.0},
		"prim_slab_2x2": {"width": 2.0, "height": 0.25, "depth": 2.0},
		"prim_slab_4x2": {"width": 4.0, "height": 0.25, "depth": 2.0},
		"prim_slab_4x4": {"width": 4.0, "height": 0.25, "depth": 4.0},
		"prim_wall_2x3": {"width": 2.0, "height": 3.0, "depth": 0.25},
		"prim_wall_4x3": {"width": 4.0, "height": 3.0, "depth": 0.25},
		"prim_wall_4x4": {"width": 4.0, "height": 4.0, "depth": 0.25},
		"prim_wall_low_2x1": {"width": 2.0, "height": 1.0, "depth": 0.25},
		"stair_landing_2x2": {"width": 2.0, "height": 0.25, "depth": 2.0},
	}


## Returns parametric cylinder/regular-prism specifications keyed by prefab slug.
func _get_cylinder_specs() -> Dictionary:
	return {
		"prim_cylinder_1x2": {"radius": 0.5, "height": 2.0, "sides": 16},
		"prim_cylinder_1x4": {"radius": 0.5, "height": 4.0, "sides": 16},
		"prim_hex_prism_4m": {"radius": 0.5, "height": 4.0, "sides": 6},
		"prim_oct_prism_4m": {"radius": 0.5, "height": 4.0, "sides": 8},
	}


## Returns parametric wedge ramp specifications keyed by prefab slug.
func _get_wedge_specs() -> Dictionary:
	return {
		"prim_wedge_1x1": {"width": 1.0, "height": 1.0, "depth": 1.0},
		"prim_wedge_2x1": {"width": 2.0, "height": 1.0, "depth": 2.0},
		"prim_wedge_4x2": {"width": 2.0, "height": 2.0, "depth": 4.0},
	}


## Returns parametric flat opening wall specifications keyed by prefab slug.
func _get_opening_wall_specs() -> Dictionary:
	return {
		"door_wall_single_4x3":
		{
			"width": 4.0,
			"height": 3.0,
			"depth": 0.25,
			"openings": [Rect2(-0.6, 0.0, 1.2, 2.4)],
		},
		"door_wall_single_4x4":
		{
			"width": 4.0,
			"height": 4.0,
			"depth": 0.25,
			"openings": [Rect2(-0.6, 0.0, 1.2, 2.4)],
		},
		"door_wall_double_4x3":
		{
			"width": 4.0,
			"height": 3.0,
			"depth": 0.25,
			"openings": [Rect2(-1.2, 0.0, 2.4, 2.4)],
		},
		"door_wall_double_4x4":
		{
			"width": 4.0,
			"height": 4.0,
			"depth": 0.25,
			"openings": [Rect2(-1.2, 0.0, 2.4, 2.4)],
		},
		"door_frame_single_ar":
		{
			"width": 1.4,
			"height": 3.0,
			"depth": 0.25,
			"openings": [Rect2(-0.6, 0.0, 1.2, 2.4), Rect2(-0.6, 2.5, 1.2, 0.4)],
		},
		"door_frame_windows":
		{
			"width": 3.0,
			"height": 3.0,
			"depth": 0.25,
			"openings":
			[
				Rect2(-1.4, 0.9, 0.7, 1.5),
				Rect2(-1.4, 2.5, 0.7, 0.4),
				Rect2(-0.6, 0.0, 1.2, 2.4),
				Rect2(-0.6, 2.5, 1.2, 0.4),
				Rect2(0.7, 0.9, 0.7, 1.5),
				Rect2(0.7, 2.5, 0.7, 0.4),
			],
		},
		"window_wall_1x1_thin":
		{
			"width": 4.0,
			"height": 3.0,
			"depth": 0.25,
			"openings": [Rect2(-0.5, 1.0, 1.0, 1.0)],
		},
		"window_wall_1x1_thick":
		{
			"width": 4.0,
			"height": 3.0,
			"depth": 0.25,
			"openings": [Rect2(-0.5, 1.0, 1.0, 1.0)],
		},
		"window_wall_1x2_thin":
		{
			"width": 4.0,
			"height": 3.0,
			"depth": 0.25,
			"openings": [Rect2(-0.5, 0.8, 1.0, 2.0)],
		},
		"window_wall_1x2_thick":
		{
			"width": 4.0,
			"height": 3.0,
			"depth": 0.25,
			"openings": [Rect2(-0.5, 0.8, 1.0, 2.0)],
		},
		"window_wall_2x2_thin":
		{
			"width": 4.0,
			"height": 3.0,
			"depth": 0.25,
			"openings": [Rect2(-1.0, 0.9, 2.0, 1.5)],
		},
		"window_wall_2x2_thick":
		{
			"width": 4.0,
			"height": 3.0,
			"depth": 0.25,
			"openings": [Rect2(-1.0, 0.9, 2.0, 1.5)],
		},
		"window_wall_3x2_thin":
		{
			"width": 4.0,
			"height": 3.0,
			"depth": 0.25,
			"openings": [Rect2(-1.5, 0.9, 3.0, 1.5)],
		},
		"window_wall_3x2_thick":
		{
			"width": 4.0,
			"height": 3.0,
			"depth": 0.25,
			"openings": [Rect2(-1.5, 0.9, 3.0, 1.5)],
		},
		"window_wall_apartment_4x3":
		{
			"width": 4.0,
			"height": 3.0,
			"depth": 0.25,
			"openings": [Rect2(-1.45, 0.9, 1.0, 1.5), Rect2(0.45, 0.9, 1.0, 1.5)],
		},
	}
