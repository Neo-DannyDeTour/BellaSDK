## Unit tests for Molotok per-edge soft/hard normals, J shortcut, gizmo overlay, and topology ops.
class_name TestMolotokEdgeNormals
extends GutTest


## Extracts all vertex positions and normals from every surface of [param mesh].
func _collect_mesh_vertices_and_normals(mesh: ArrayMesh) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not is_instance_valid(mesh):
		return out
	for s_idx: int in range(mesh.get_surface_count()):
		var arrays: Array = mesh.surface_get_arrays(s_idx)
		if arrays.size() <= Mesh.ARRAY_NORMAL:
			continue
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
		var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] as PackedVector3Array
		for i: int in range(mini(verts.size(), norms.size())):
			out.append({"surface": s_idx, "pos": verts[i], "normal": norms[i]})
	return out


## Finds all emitted normals matching [param target_pos] (and optional [param surface_idx]).
func _normals_at_pos(
	samples: Array[Dictionary],
	target_pos: Vector3,
	surface_idx: int = -1,
) -> Array[Vector3]:
	var found: Array[Vector3] = []
	for entry: Dictionary in samples:
		if surface_idx >= 0 and int(entry["surface"]) != surface_idx:
			continue
		var pos: Vector3 = entry["pos"] as Vector3
		if pos.distance_to(target_pos) < 0.001:
			found.append(entry["normal"] as Vector3)
	return found


## Verifies default boxes have empty soft_edges, flat normals, and unchanged collision shapes.
func test_default_box_flat_normals_and_collision_independence() -> void:
	var brush: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	add_child_autofree(brush)
	assert_eq(brush.soft_edges.size(), 0, "Default box should have no soft_edges.")

	var col_before: CollisionShape3D = brush.get_node_or_null("BrushCol_0") as CollisionShape3D
	assert_not_null(col_before, "Box should generate BrushCol_0.")
	var shape_before: ConvexPolygonShape3D = col_before.shape as ConvexPolygonShape3D
	assert_not_null(shape_before, "Box collider should be ConvexPolygonShape3D.")
	var pts_before: PackedVector3Array = shape_before.points.duplicate()

	var mesh_inst: MeshInstance3D = brush.get_node_or_null("BrushMesh") as MeshInstance3D
	var flat_samples: Array[Dictionary] = _collect_mesh_vertices_and_normals(
		mesh_inst.mesh as ArrayMesh
	)
	var corner_flat: Array[Vector3] = _normals_at_pos(flat_samples, Vector3(1.0, 2.0, 1.0))
	assert_gt(corner_flat.size(), 0, "Corner should have emitted vertices.")
	for n: Vector3 in corner_flat:
		var is_axis_aligned: bool = absf(n.x) > 0.99 or absf(n.y) > 0.99 or absf(n.z) > 0.99
		assert_true(is_axis_aligned, "Flat box normals should be axis-aligned.")

	# Mark all edges soft and verify collision shape points remain identical.
	brush.set_edges_soft(brush.get_unique_edges(), true)
	var col_after: CollisionShape3D = brush.get_node_or_null("BrushCol_0") as CollisionShape3D
	var shape_after: ConvexPolygonShape3D = col_after.shape as ConvexPolygonShape3D
	assert_eq(
		shape_after.points,
		pts_before,
		"Smoothing edges must not alter convex collision shape geometry.",
	)


## Verifies soft edges average normals across different materials and concave n-gon faces.
func test_soft_edge_spans_materials_and_concave_ngon() -> void:
	var mat_a: StandardMaterial3D = StandardMaterial3D.new()
	mat_a.albedo_color = Color(0.8, 0.2, 0.2)
	var mat_b: StandardMaterial3D = StandardMaterial3D.new()
	mat_b.albedo_color = Color(0.2, 0.2, 0.8)

	# Concave L-shaped face on Y=0 (normal +Y) sharing edge (0, 1) with a vertical quad (+Z).
	var brush: MolotokBrush = MolotokBrush.new()
	add_child_autofree(brush)
	brush.vertices = PackedVector3Array(
		[
			Vector3(0.0, 0.0, 0.0),  # 0
			Vector3(2.0, 0.0, 0.0),  # 1
			Vector3(2.0, 0.0, -2.0),  # 2
			Vector3(1.0, 0.0, -2.0),  # 3
			Vector3(1.0, 0.0, -1.0),  # 4 (reflex/concave vertex)
			Vector3(0.0, 0.0, -1.0),  # 5
			Vector3(0.0, -2.0, 0.0),  # 6
			Vector3(2.0, -2.0, 0.0),  # 7
		]
	)
	brush.faces = [
		MolotokBrush.make_face(PackedInt32Array([0, 5, 4, 3, 2, 1]), mat_a),
		MolotokBrush.make_face(PackedInt32Array([0, 1, 7, 6]), mat_b),
	]
	brush.soft_edges = [Vector2i(0, 1)]
	brush.rebuild_mesh()

	var mesh_inst: MeshInstance3D = brush.get_node_or_null("BrushMesh") as MeshInstance3D
	var mesh: ArrayMesh = mesh_inst.mesh as ArrayMesh
	assert_eq(mesh.get_surface_count(), 2, "Two distinct materials should produce two surfaces.")

	var samples: Array[Dictionary] = _collect_mesh_vertices_and_normals(mesh)
	var s0_v0: Array[Vector3] = _normals_at_pos(samples, Vector3(0.0, 0.0, 0.0), 0)
	var s1_v0: Array[Vector3] = _normals_at_pos(samples, Vector3(0.0, 0.0, 0.0), 1)
	assert_gt(s0_v0.size(), 0, "Surface 0 should emit shared vertex 0.")
	assert_gt(s1_v0.size(), 0, "Surface 1 should emit shared vertex 0.")

	# Face 0 area = 3.0 (+Y), Face 1 area = 4.0 (+Z) => area-weighted normal = (0, 3, 4).normalized().
	var expected_smooth: Vector3 = Vector3(0.0, 3.0, 4.0).normalized()
	for n: Vector3 in s0_v0:
		assert_almost_eq(
			n.dot(expected_smooth),
			1.0,
			0.001,
			"Concave n-gon surface 0 should receive area-weighted smooth normal across material seam.",
		)
	for n: Vector3 in s1_v0:
		assert_almost_eq(
			n.dot(expected_smooth),
			1.0,
			0.001,
			"Quad surface 1 should receive identical smooth normal across material seam.",
		)

	# Unshared vertex 2 on face 0 should keep flat +Y normal.
	var far_norms: Array[Vector3] = _normals_at_pos(samples, Vector3(2.0, 0.0, -2.0), 0)
	assert_gt(far_norms.size(), 0, "Unshared vertex 2 should exist.")
	for n: Vector3 in far_norms:
		assert_almost_eq(n.dot(Vector3.UP), 1.0, 0.001, "Unshared vertex should remain flat +Y.")


## Verifies degenerate back-to-back opposing faces sharing a soft edge fall back to face normals.
func test_degenerate_opposing_faces_fallback_to_face_normal() -> void:
	var brush: MolotokBrush = MolotokBrush.new()
	add_child_autofree(brush)
	brush.vertices = PackedVector3Array(
		[
			Vector3(0.0, 0.0, 0.0),
			Vector3(1.0, 0.0, 0.0),
			Vector3(1.0, 1.0, 0.0),
			Vector3(0.0, 1.0, 0.0),
		]
	)
	brush.faces = [
		MolotokBrush.make_face(PackedInt32Array([0, 3, 2, 1])),
		MolotokBrush.make_face(PackedInt32Array([0, 1, 2, 3])),
	]
	brush.soft_edges = [Vector2i(0, 1)]
	brush.rebuild_mesh()

	var mesh_inst: MeshInstance3D = brush.get_node_or_null("BrushMesh") as MeshInstance3D
	var samples: Array[Dictionary] = _collect_mesh_vertices_and_normals(mesh_inst.mesh as ArrayMesh)
	assert_gt(samples.size(), 0, "Opposing faces should still emit triangles.")
	for entry: Dictionary in samples:
		var n: Vector3 = entry["normal"] as Vector3
		assert_almost_eq(
			n.length(),
			1.0,
			0.001,
			"Degenerate zero-sum smooth normal must fall back to unit face normal.",
		)
		assert_gt(absf(n.z), 0.99, "Fallback normal should match owning +/-Z face normal.")


## Verifies stale or out-of-range soft_edges are ignored in rebuild_mesh and stripped on write.
func test_stale_and_out_of_range_soft_edges_ignored_and_stripped() -> void:
	var brush: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 1.0, "height": 1.0, "depth": 1.0}
	)
	add_child_autofree(brush)
	var valid_edge: Vector2i = brush.get_unique_edges()[0]
	brush.soft_edges = [
		Vector2i(-1, 2),
		Vector2i(0, 999),
		Vector2i(2, 2),
		Vector2i(0, 6),  # Diagonal, not a box face edge
		Vector2i(valid_edge.y, valid_edge.x),  # Unsorted valid edge
		valid_edge,  # Duplicate
	]
	brush.rebuild_mesh()
	assert_not_null(
		(brush.get_node_or_null("BrushMesh") as MeshInstance3D).mesh,
		"rebuild_mesh should ignore invalid soft_edges safely.",
	)

	var cleaned: Array[Vector2i] = brush.sanitize_soft_edges()
	assert_eq(
		cleaned.size(), 1, "sanitize_soft_edges should strip all invalid and duplicate pairs."
	)
	assert_eq(cleaned[0], valid_edge, "Remaining edge should be canonicalized.")


## Verifies toggle_edge_normals shortcut (J), toggle rule, and multi-brush tool toggle.
func test_shortcut_and_multi_brush_toggle_edge_normals() -> void:
	assert_has(
		MolotokShortcuts.ACTION_ORDER,
		&"toggle_edge_normals",
		"ACTION_ORDER must register toggle_edge_normals.",
	)
	var shortcuts: MolotokShortcuts = MolotokShortcuts.new()
	assert_eq(
		shortcuts.format_shortcut(&"toggle_edge_normals"),
		"J",
		"toggle_edge_normals should default to KEY_J.",
	)
	var ev: InputEventKey = InputEventKey.new()
	ev.keycode = KEY_J
	ev.pressed = true
	assert_true(
		shortcuts.matches_event(&"toggle_edge_normals", ev),
		"Pressing J should match toggle_edge_normals.",
	)

	var brush_a: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 1.0, "height": 1.0, "depth": 1.0}
	)
	var brush_b: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 1.0, "height": 1.0, "depth": 1.0}
	)
	add_child_autofree(brush_a)
	add_child_autofree(brush_b)
	var edge_a: Vector2i = brush_a.get_unique_edges()[0]
	var edge_b: Vector2i = brush_b.get_unique_edges()[0]
	brush_a.set_edges_soft([edge_a], true)
	assert_true(brush_a.is_edge_soft(edge_a), "Brush A edge should start soft.")
	assert_false(brush_b.is_edge_soft(edge_b), "Brush B edge should start hard.")

	var tool: MolotokBrushTool = MolotokBrushTool.new()
	tool.set_mode(int(MolotokBrushTool.ToolMode.EDGE))
	tool.sync_selection([brush_a, brush_b])
	tool.select_edge(edge_a, false, brush_a)
	tool.select_edge(edge_b, true, brush_b)

	# Mixed (one soft, one hard) -> sets ALL selected edges soft.
	var res_soft: Dictionary = tool.toggle_selected_edge_normals(null)
	assert_true(bool(res_soft.get("ok", false)), "Mixed toggle should succeed.")
	assert_true(bool(res_soft.get("soft", false)), "Mixed toggle should set all edges soft.")
	assert_true(brush_a.is_edge_soft(edge_a), "Brush A edge should remain soft.")
	assert_true(brush_b.is_edge_soft(edge_b), "Brush B edge should become soft.")

	# All soft -> sets ALL selected edges hard.
	var res_hard: Dictionary = tool.toggle_selected_edge_normals(null)
	assert_true(bool(res_hard.get("ok", false)), "All-soft toggle should succeed.")
	assert_false(bool(res_hard.get("soft", true)), "All-soft toggle should set all edges hard.")
	assert_false(brush_a.is_edge_soft(edge_a), "Brush A edge should become hard.")
	assert_false(brush_b.is_edge_soft(edge_b), "Brush B edge should become hard.")
	tool.cleanup()


## Verifies MolotokDock Soft / Hard (J) button and Hard/Soft Edges overlay toggle.
func test_dock_edge_normals_button_and_overlay_toggle() -> void:
	var dock: MolotokDock = MolotokDock.new()
	add_child_autofree(dock)

	assert_not_null(
		dock._toggle_edge_normals_btn, "Edge options box should have Soft / Hard button."
	)
	assert_eq(
		dock._toggle_edge_normals_btn.get_parent(),
		dock._edge_opts_box,
		"Soft / Hard button should live inside _edge_opts_box.",
	)
	var shortcuts: MolotokShortcuts = MolotokShortcuts.new()
	dock.update_shortcut_tooltips(shortcuts)
	assert_eq(
		dock._toggle_edge_normals_btn.text,
		"Soft / Hard (J)",
		"Soft / Hard button text should include shortcut key.",
	)

	var toggle_count: Array[int] = [0]
	dock.toggle_edge_normals_requested.connect(func() -> void: toggle_count[0] += 1)
	dock._toggle_edge_normals_btn.pressed.emit()
	assert_eq(toggle_count[0], 1, "Clicking Soft / Hard button should emit toggle signal.")

	var overlay_states: Array[bool] = []
	dock.hard_soft_overlay_toggled.connect(
		func(enabled: bool) -> void: overlay_states.append(enabled)
	)
	assert_false(dock.is_hard_soft_overlay_enabled(), "Overlay should default to disabled.")
	dock._hard_soft_overlay_check.button_pressed = true
	assert_true(dock.is_hard_soft_overlay_enabled(), "Overlay checkbox should reflect true.")
	assert_eq(overlay_states, [true], "Toggling overlay checkbox should emit signal.")


## Verifies MolotokBrushGizmoPlugin classifies soft vs hard edges without internal diagonals.
func test_gizmo_plugin_hard_soft_edge_classification() -> void:
	assert_eq(
		MolotokBrushGizmoPlugin.MAT_EDGE_SOFT,
		"edge_soft",
		"Gizmo plugin should define distinct MAT_EDGE_SOFT material name.",
	)
	assert_eq(
		MolotokBrushGizmoPlugin.MAT_EDGE_HARD,
		"edge_hard",
		"Gizmo plugin should define distinct MAT_EDGE_HARD material name.",
	)

	var box: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 1.0, "height": 1.0, "depth": 1.0}
	)
	add_child_autofree(box)
	var unique_edges: Array[Vector2i] = box.get_unique_edges()
	assert_eq(unique_edges.size(), 12, "Box should have 12 unique perimeter edges.")
	box.set_edges_soft([unique_edges[0], unique_edges[1], unique_edges[2]], true)

	var classified: Dictionary = MolotokBrushGizmoPlugin.build_classified_wireframe(box)
	var soft_lines: PackedVector3Array = classified["soft_lines"] as PackedVector3Array
	var hard_lines: PackedVector3Array = classified["hard_lines"] as PackedVector3Array
	assert_eq(soft_lines.size(), 6, "3 soft edges should emit 6 line endpoints.")
	assert_eq(hard_lines.size(), 18, "9 hard edges should emit 18 line endpoints (no diagonals).")


## Verifies soft_edges remap across subdivide, loop cut, dissolve, delete, detach, clip, and merge.
func test_topology_ops_preserve_and_remap_soft_edges() -> void:
	# 1. Subdivide a soft edge -> both halves stay soft.
	var sub_box: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	add_child_autofree(sub_box)
	var target_e: Vector2i = sub_box.get_unique_edges()[0]
	sub_box.set_edges_soft([target_e], true)
	var mid_vi: int = sub_box.subdivide_edge(target_e.x, target_e.y, 0.5)
	assert_gte(mid_vi, 0, "subdivide_edge should succeed.")
	assert_false(
		sub_box.is_edge_soft(target_e), "Original edge should be replaced after subdivide."
	)
	assert_true(
		sub_box.is_edge_soft(Vector2i(target_e.x, mid_vi)),
		"First subdivided half should remain soft.",
	)
	assert_true(
		sub_box.is_edge_soft(Vector2i(mid_vi, target_e.y)),
		"Second subdivided half should remain soft.",
	)

	# 2. Loop cut across a soft edge -> both split halves stay soft.
	var lc_box: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	add_child_autofree(lc_box)
	var lc_edge: Vector2i = lc_box.get_unique_edges()[0]
	lc_box.set_edges_soft([lc_edge], true)
	var lc_res: Dictionary = lc_box.connect_vertices_or_loop_cut([], [lc_edge])
	assert_true(bool(lc_res.get("ok", false)), "Loop cut should succeed.")
	assert_eq(
		lc_box.soft_edges.size(), 2, "Loop cut splitting a soft edge should keep both halves soft."
	)

	# 3. Dissolve interior edge preserves unrelated soft edges with zero stale indices.
	var diss_edges: Array[Vector2i] = []
	for raw_e: Variant in lc_res.get("new_edges", []):
		if raw_e is Vector2i:
			diss_edges.append(raw_e as Vector2i)
	var diss_res: Dictionary = lc_box.dissolve_edges([diss_edges[0]])
	assert_true(bool(diss_res.get("ok", false)), "Dissolve should succeed.")
	assert_eq(
		lc_box.soft_edges.size(),
		lc_box.sanitize_soft_edges().size(),
		"Dissolve must leave zero stale soft_edges.",
	)

	# 4. Delete face prunes orphan vertices and remaps remaining soft_edges cleanly.
	var del_cyl: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.CYLINDER, {"sides": 8, "radius": 1.0, "height": 2.0}
	)
	add_child_autofree(del_cyl)
	var initial_soft: int = del_cyl.soft_edges.size()
	assert_eq(initial_soft, 8, "8-sided cylinder should start with 8 soft vertical seam edges.")
	assert_true(del_cyl.delete_face(0), "Deleting one side face should succeed.")
	assert_eq(
		del_cyl.soft_edges.size(),
		del_cyl.sanitize_soft_edges().size(),
		"delete_face must leave zero stale soft_edges.",
	)
	assert_gt(del_cyl.soft_edges.size(), 0, "Remaining soft cylinder seams should be preserved.")

	# 5. Detach faces preserves soft edges on both remaining and detached brushes.
	var det_cyl: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.CYLINDER, {"sides": 8, "radius": 1.0, "height": 2.0}
	)
	add_child_autofree(det_cyl)
	var det_res: Dictionary = det_cyl.detach_faces([0, 1])
	assert_true(bool(det_res.get("ok", false)), "detach_faces should succeed.")
	var detached: MolotokBrush = det_res.get("detached_brush", null) as MolotokBrush
	assert_not_null(detached, "detach_faces should return detached brush.")
	add_child_autofree(detached)
	assert_gt(detached.soft_edges.size(), 0, "Detached curved faces should preserve soft seam.")
	assert_eq(
		detached.soft_edges.size(),
		detached.sanitize_soft_edges().size(),
		"Detached brush must have zero stale soft_edges.",
	)
	assert_gt(det_cyl.soft_edges.size(), 0, "Remaining cylinder should preserve its soft seams.")
	assert_eq(
		det_cyl.soft_edges.size(),
		det_cyl.sanitize_soft_edges().size(),
		"Remaining brush must have zero stale soft_edges.",
	)

	# 6. Clip by plane preserves soft edges on kept halves.
	var clip_cyl: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.CYLINDER, {"sides": 8, "radius": 1.0, "height": 2.0}
	)
	add_child_autofree(clip_cyl)
	var clip_res: Dictionary = clip_cyl.clip_by_plane(
		Plane(Vector3.UP, 1.0), MolotokBrush.KEEP_BOTH
	)
	assert_true(bool(clip_res.get("ok", false)), "clip_by_plane should succeed.")
	var back_cyl: MolotokBrush = clip_res.get("back", null) as MolotokBrush
	assert_not_null(back_cyl, "KEEP_BOTH clip should return back brush.")
	add_child_autofree(back_cyl)
	assert_eq(
		clip_cyl.soft_edges.size(), 8, "Upper clipped cylinder half should keep 8 soft seams."
	)
	assert_eq(
		back_cyl.soft_edges.size(), 8, "Lower clipped cylinder half should keep 8 soft seams."
	)

	# 7. Merge two brushes preserves soft edges from both.
	var m_a: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.CYLINDER, {"sides": 6, "radius": 0.5, "height": 1.0}
	)
	var m_b: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.CYLINDER, {"sides": 6, "radius": 0.5, "height": 1.0}
	)
	m_b.position = Vector3(3.0, 0.0, 0.0)
	add_child_autofree(m_a)
	add_child_autofree(m_b)
	var merge_res: Dictionary = m_a.merge_brushes([m_b])
	assert_true(bool(merge_res.get("ok", false)), "merge_brushes should succeed.")
	assert_eq(m_a.soft_edges.size(), 12, "Merged cylinders should preserve all 12 soft seams.")
	assert_eq(
		m_a.soft_edges.size(),
		m_a.sanitize_soft_edges().size(),
		"Merged brush must have zero stale soft_edges.",
	)
	await get_tree().process_frame


## Verifies MolotokPrefabExporter preserves soft_edges in exported .tscn prefabs.
func test_prefab_exporter_preserves_soft_edges() -> void:
	var cyl: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.CYLINDER, {"sides": 8, "radius": 0.5, "height": 2.0}
	)
	add_child_autofree(cyl)
	var out_dir: String = "user://test_molotok_soft_edges_prefabs"
	var res: Dictionary = MolotokPrefabExporter.save_brush_as_prefab(
		cyl, "soft_cyl_test", out_dir, true
	)
	assert_true(bool(res.get("ok", false)), "Prefab export should succeed.")
	var saved_path: String = str(res.get("path", ""))
	assert_true(FileAccess.file_exists(saved_path), "Exported prefab file should exist.")

	var packed: PackedScene = (
		ResourceLoader.load(saved_path, "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	)
	assert_not_null(packed, "Exported prefab should load cleanly.")
	var inst: MolotokBrush = packed.instantiate() as MolotokBrush
	assert_not_null(inst, "Loaded prefab root should be MolotokBrush.")
	add_child_autofree(inst)
	assert_eq(
		inst.soft_edges.size(),
		cyl.soft_edges.size(),
		"Exported prefab must preserve all soft_edges.",
	)
	DirAccess.remove_absolute(saved_path)


## Verifies CYLINDER, ARCH, and SPHERE_DOME have smooth curved walls and crisp caps/borders.
func test_curved_primitives_default_soft_walls_and_hard_caps() -> void:
	# 1. CYLINDER: smooth radial wall normals, crisp +/-Y caps.
	var cyl: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.CYLINDER, {"sides": 8, "radius": 1.0, "height": 2.0}
	)
	add_child_autofree(cyl)
	assert_eq(cyl.soft_edges.size(), 8, "8-sided cylinder should mark 8 vertical seams soft.")
	var cyl_mesh: ArrayMesh = (
		(cyl.get_node_or_null("BrushMesh") as MeshInstance3D).mesh as ArrayMesh
	)
	var cyl_samples: Array[Dictionary] = _collect_mesh_vertices_and_normals(cyl_mesh)
	var top_pt: Vector3 = Vector3(1.0, 2.0, 0.0)
	var top_norms: Array[Vector3] = _normals_at_pos(cyl_samples, top_pt)
	var saw_cap_up: bool = false
	var saw_smooth_radial: bool = false
	for n: Vector3 in top_norms:
		if n.dot(Vector3.UP) > 0.99:
			saw_cap_up = true
		elif n.dot(Vector3.RIGHT) > 0.99:
			saw_smooth_radial = true
	assert_true(saw_cap_up, "Cylinder top cap should retain crisp +Y normal.")
	assert_true(
		saw_smooth_radial,
		"Cylinder wall seam at (1, 2, 0) should average to radial +X normal.",
	)

	# 2. ARCH: interior arch soffit edges soft, flat wall borders hard.
	var arch: MolotokBrush = (
		MolotokPrimitives
		. create_brush(
			MolotokPrimitives.ShapeType.ARCH,
			{"width": 3.0, "height": 3.0, "depth": 0.5, "arch_steps": 6},
		)
	)
	add_child_autofree(arch)
	assert_eq(
		arch.soft_edges.size(),
		5,
		"6-step arch should mark 5 interior curved soffit edges soft.",
	)
	assert_eq(
		arch.soft_edges.size(),
		arch.sanitize_soft_edges().size(),
		"All arch soft_edges must reference valid arch edges.",
	)

	# 3. SPHERE_DOME (dome mode): curved interior soft, bottom rim hard.
	var dome: MolotokBrush = (
		MolotokPrimitives
		. create_brush(
			MolotokPrimitives.ShapeType.SPHERE_DOME,
			{"radius": 1.0, "rings": 4, "segments": 8, "is_dome": true},
		)
	)
	add_child_autofree(dome)
	assert_gt(dome.soft_edges.size(), 0, "Dome should mark curved interior edges soft.")
	var dome_mesh: ArrayMesh = (
		(dome.get_node_or_null("BrushMesh") as MeshInstance3D).mesh as ArrayMesh
	)
	var dome_samples: Array[Dictionary] = _collect_mesh_vertices_and_normals(dome_mesh)
	var rim_norms: Array[Vector3] = _normals_at_pos(dome_samples, Vector3(1.0, 0.0, 0.0))
	var saw_flat_bottom: bool = false
	for n: Vector3 in rim_norms:
		if n.dot(Vector3.DOWN) > 0.99:
			saw_flat_bottom = true
	assert_true(saw_flat_bottom, "Dome bottom cap should keep crisp -Y normal.")
