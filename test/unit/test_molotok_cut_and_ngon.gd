## Unit tests for Molotok Quad Slice, Knife Cut, loop-cut N-gon warnings, and N-gon overlay/UI.
class_name TestMolotokCutAndNgon
extends GutTest


## Verifies M x N Quad Slice subdivides a quad into M*N sub-quads, clamps bounds,
## preserves per-face material/UVs, and inserts shared border vertices into neighbor faces.
func test_quad_slice_subdivision_t_junctions_and_uv_preservation() -> void:
	var box: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	add_child_autofree(box)

	var custom_mat: StandardMaterial3D = StandardMaterial3D.new()
	box.faces[0]["material"] = custom_mat
	box.faces[0]["uv_scale"] = Vector2(2.5, 1.5)
	box.faces[0]["uv_offset"] = Vector2(0.25, -0.5)
	box.faces[0]["uv_rotation"] = 0.5
	var orig_normal: Vector3 = box.get_face_normal(0)
	var orig_loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(box.faces[0])
	var orig_edges: Array[Vector2i] = []
	for i: int in range(4):
		var a: int = orig_loop[i]
		var b: int = orig_loop[(i + 1) % 4]
		orig_edges.append(Vector2i(mini(a, b), maxi(a, b)))

	# Reject 1x1 no-op cleanly without mutating the brush.
	var noop_res: Dictionary = box.quad_slice_faces([0], 1, 1)
	assert_false(bool(noop_res.get("ok", true)), "1x1 quad slice should be rejected as a no-op.")
	assert_eq(box.faces.size(), 6, "Rejected 1x1 slice must leave face count unchanged.")

	# Slice face 0 into 2 cols x 3 rows -> 6 sub-quads (total 11 faces).
	var res: Dictionary = box.quad_slice_faces([0], 2, 3)
	assert_true(bool(res.get("ok", false)), "2x3 quad slice on a box quad should succeed.")
	assert_eq(int(res.get("sliced_count", 0)), 1, "Should report 1 sliced quad.")
	assert_eq(int(res.get("created_faces", 0)), 6, "2x3 slice should create 6 sub-quads.")
	assert_eq(int(res.get("skipped_non_quads", -1)), 0, "No non-quads should be skipped.")
	assert_eq(box.faces.size(), 11, "Box should now have 5 neighbor faces + 6 sub-quads.")

	var new_indices: Array = res.get("new_face_indices", []) as Array
	assert_eq(new_indices.size(), 6, "new_face_indices should list all 6 sub-quads.")
	for raw_fi: Variant in new_indices:
		var fi: int = int(raw_fi)
		var sub_loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(box.faces[fi])
		assert_eq(sub_loop.size(), 4, "Every sliced sub-face must be a 4-vertex quad.")
		assert_gt(
			box.get_face_normal(fi).dot(orig_normal),
			0.99,
			"Sliced sub-quad must preserve outward face normal."
		)
		assert_eq(
			box.faces[fi].get("material", null),
			custom_mat,
			"Sliced sub-quad must preserve per-face material."
		)
		assert_eq(
			MolotokGeometryUtils.get_vec2(box.faces[fi], "uv_scale", Vector2.ZERO),
			Vector2(2.5, 1.5),
			"Sliced sub-quad must preserve uv_scale."
		)
		assert_eq(
			MolotokGeometryUtils.get_vec2(box.faces[fi], "uv_offset", Vector2.ZERO),
			Vector2(0.25, -0.5),
			"Sliced sub-quad must preserve uv_offset."
		)

	# Verify neighbor faces sharing border edges received the split vertices (no T-junctions).
	var neighbors_with_splits: int = 0
	for f_idx: int in range(box.faces.size()):
		if new_indices.has(f_idx):
			continue
		var nb_loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(box.faces[f_idx])
		if nb_loop.size() > 4:
			neighbors_with_splits += 1
	assert_eq(
		neighbors_with_splits,
		4,
		"All 4 side faces adjacent to the sliced face must receive shared border split vertices."
	)
	assert_eq(
		box.get_ngon_face_indices().size(),
		4,
		"Adjacent neighbor faces with inserted border vertices should be detectable as N-gons."
	)

	# Verify clamping of out-of-range division counts (e.g., 99 -> 16).
	var clamp_box: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	add_child_autofree(clamp_box)
	var clamp_res: Dictionary = clamp_box.quad_slice_faces([0], 99, 0)
	assert_true(bool(clamp_res.get("ok", false)), "Out-of-bounds cols/rows should clamp to [1,16].")
	assert_eq(int(clamp_res.get("cols", 0)), 16, "Cols should clamp to 16.")
	assert_eq(int(clamp_res.get("rows", 0)), 1, "Rows should clamp to 1.")
	assert_eq(int(clamp_res.get("created_faces", 0)), 16, "16x1 slice should produce 16 quads.")


## Verifies Quad Slice skips triangles and N-gons while slicing valid quads in mixed selections.
func test_quad_slice_skips_non_quads_and_reports_via_tool() -> void:
	var brush: MolotokBrush = _create_mixed_topology_brush()
	add_child_autofree(brush)

	var tool: MolotokBrushTool = MolotokBrushTool.new()
	tool.sync_selection([brush])
	var state: MolotokSelectionState = tool.get_selection_state()
	# Face 0 = quad, Face 1 = triangle, Face 2 = pentagon (N-gon)
	state.set_faces(brush, [0, 1, 2], true)

	var res: Dictionary = tool.quad_slice_selected_faces(2, 2, null)
	assert_true(bool(res.get("ok", false)), "Mixed selection with a quad should succeed.")
	assert_eq(int(res.get("sliced_count", 0)), 1, "Only the 1 quad face should be sliced.")
	assert_eq(int(res.get("created_faces", 0)), 4, "2x2 quad slice should produce 4 sub-quads.")
	assert_eq(int(res.get("skipped_non_quads", 0)), 2, "Triangle and pentagon should be skipped.")
	assert_true(
		str(res.get("message", "")).contains("2 non-quad skipped"),
		"Tool status message should report skipped non-quad faces."
	)

	# Selecting only non-quad faces should fail cleanly.
	var only_non_quad: Dictionary = brush.quad_slice_faces([4, 5], 2, 2)
	assert_false(
		bool(only_non_quad.get("ok", true)),
		"Quad slicing only non-quad faces should return ok=false."
	)


## Verifies diagonal vertex-to-vertex knife cut splits a quad into two valid triangles.
func test_knife_cut_vertex_to_vertex_diagonal() -> void:
	var box: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	add_child_autofree(box)

	var orig_loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(box.faces[0])
	var orig_norm: Vector3 = box.get_face_normal(0)
	var p_start: Vector3 = box.vertices[orig_loop[0]]
	var p_end: Vector3 = box.vertices[orig_loop[2]]

	var res: Dictionary = box.knife_cut_face(0, PackedVector3Array([p_start, p_end]))
	assert_true(bool(res.get("ok", false)), "Diagonal vertex-to-vertex knife cut should succeed.")
	assert_eq(box.faces.size(), 7, "Splitting 1 box face should yield 7 total faces.")
	var new_faces: Array = res.get("new_face_indices", []) as Array
	assert_eq(new_faces.size(), 2, "Knife cut should produce 2 faces from the target face.")
	for raw_fi: Variant in new_faces:
		var fi: int = int(raw_fi)
		assert_eq(
			box.get_face_edge_count(fi),
			3,
			"Diagonal cut of a quad should produce two 3-edge triangles."
		)
		assert_gt(
			box.get_face_normal(fi).dot(orig_norm),
			0.99,
			"Split triangle must preserve outward face normal."
		)


## Verifies edge-to-edge and multi-point interior knife cuts split neighbor boundary edges cleanly.
func test_knife_cut_edge_to_edge_and_multipoint() -> void:
	var box: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	add_child_autofree(box)

	var orig_loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(box.faces[0])
	var p0: Vector3 = box.vertices[orig_loop[0]]
	var p1: Vector3 = box.vertices[orig_loop[1]]
	var p2: Vector3 = box.vertices[orig_loop[2]]
	var p3: Vector3 = box.vertices[orig_loop[3]]
	var mid_01: Vector3 = p0.lerp(p1, 0.5)
	var mid_23: Vector3 = p2.lerp(p3, 0.5)
	var center: Vector3 = box.get_face_center(0)
	var bend_pt: Vector3 = center + (p1 - p0).normalized() * 0.25

	var res: Dictionary = box.knife_cut_face(0, PackedVector3Array([mid_01, bend_pt, mid_23]))
	assert_true(bool(res.get("ok", false)), "Multi-point edge-to-edge knife cut should succeed.")
	assert_eq(box.faces.size(), 7, "Knife cut should split target face into 2 faces.")

	# Both opposite neighbor faces sharing edges (p0,p1) and (p2,p3) must be split (5 verts each).
	var ngons: Array[int] = box.get_ngon_face_indices()
	assert_gte(
		ngons.size(),
		2,
		"Neighbor faces sharing knife-split boundary edges must receive the new border vertices."
	)


## Verifies invalid knife paths (self-intersecting, collinear boundary, off-boundary) are rejected.
func test_knife_cut_rejects_invalid_paths_without_mutating() -> void:
	var box: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	add_child_autofree(box)

	var orig_vert_count: int = box.vertices.size()
	var orig_face_count: int = box.faces.size()
	var loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(box.faces[0])
	var p0: Vector3 = box.vertices[loop[0]]
	var p1: Vector3 = box.vertices[loop[1]]
	var p2: Vector3 = box.vertices[loop[2]]
	var p3: Vector3 = box.vertices[loop[3]]

	# 1. Collinear along existing boundary edge (p0 -> p1)
	var col_res: Dictionary = box.knife_cut_face(0, PackedVector3Array([p0, p1]))
	assert_false(bool(col_res.get("ok", true)), "Collinear boundary-edge knife cut must fail.")

	# 2. Self-intersecting X-shaped path
	var cross_pts: PackedVector3Array = PackedVector3Array(
		[
			p0,
			p0.lerp(p2, 0.7),
			p1.lerp(p3, 0.7),
			p1.lerp(p3, 0.2),
			p2,
		]
	)
	var self_res: Dictionary = box.knife_cut_face(0, cross_pts)
	assert_false(bool(self_res.get("ok", true)), "Self-intersecting knife path must fail.")

	# 3. Off-boundary endpoints (strictly interior)
	var center: Vector3 = box.get_face_center(0)
	var off_res: Dictionary = box.knife_cut_face(
		0, PackedVector3Array([center, center.lerp(p0, 0.5)])
	)
	assert_false(bool(off_res.get("ok", true)), "Knife path not ending on boundary must fail.")

	assert_eq(box.vertices.size(), orig_vert_count, "Failed knife cuts must not mutate vertices.")
	assert_eq(box.faces.size(), orig_face_count, "Failed knife cuts must not mutate faces.")


## Verifies loop-cut stops at an N-gon face and reports an explicit N-gon warning message.
func test_loop_cut_reports_ngon_stop_warning() -> void:
	var box: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	add_child_autofree(box)

	# Subdivide one edge of face 0 so the two incident faces become 5-gons (N-gons),
	# while the other 4 faces around the orthogonal ring still include quads + an N-gon stop.
	var f0_loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(box.faces[0])
	var split_v: int = box.subdivide_edge(f0_loop[0], f0_loop[1], 0.5)
	assert_gte(split_v, 0, "subdivide_edge should succeed to create an N-gon face.")
	assert_gt(box.get_ngon_face_indices().size(), 0, "Brush should now contain N-gon faces.")

	# Find an edge belonging to a remaining quad face whose ring traverses into an N-gon face.
	var seed_edge: Vector2i = Vector2i(-1, -1)
	for edge: Vector2i in box.get_unique_edges():
		var probe: Dictionary = MolotokTopologyOps.connect_vertices_or_loop_cut(
			box.vertices, box.faces, [], [edge]
		)
		var stopped_ngons: Array = probe.get("stopped_ngon_faces", []) as Array
		if bool(probe.get("ok", false)) and not stopped_ngons.is_empty():
			seed_edge = edge
			break

	assert_ne(
		seed_edge,
		Vector2i(-1, -1),
		"Should find a quad edge whose loop cut halts at an adjacent N-gon."
	)

	var tool: MolotokBrushTool = MolotokBrushTool.new()
	tool.sync_selection([box])
	tool.set_mode(int(MolotokBrushTool.ToolMode.EDGE))
	tool.select_edge(seed_edge, false, box)

	var tool_res: Dictionary = tool.connect_or_loop_cut_selected(null)
	assert_true(bool(tool_res.get("ok", false)), "Loop cut should still split valid ring quads.")
	assert_gt(
		int(tool_res.get("stopped_ngon_count", 0)),
		0,
		"Loop cut result should report stopped_ngon_count > 0."
	)
	assert_true(
		str(tool_res.get("message", "")).to_lower().contains("n-gon"),
		"Loop cut status message should explicitly warn when stopped by an N-gon."
	)


## Verifies N-gon detection, gizmo wireframe builder, CutSubMode, and MolotokDock UI controls.
func test_ngon_gizmo_wireframe_and_dock_controls() -> void:
	var box: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	add_child_autofree(box)

	assert_eq(
		MolotokBrushGizmoPlugin.MAT_NGON_WARNING,
		"ngon_warning",
		"Gizmo plugin should expose N-gon warning material constant."
	)
	assert_eq(
		MolotokBrushGizmoPlugin.build_ngon_wireframe(box).size(),
		0,
		"Pure-quad box should produce 0 N-gon wireframe segments."
	)

	# Create an N-gon on face 0 and verify wireframe generation (2 faces * 5 edges * 2 pts = 20).
	var f0_loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(box.faces[0])
	box.subdivide_edge(f0_loop[0], f0_loop[1], 0.5)
	var ngon_lines: PackedVector3Array = MolotokBrushGizmoPlugin.build_ngon_wireframe(box)
	assert_eq(
		ngon_lines.size(),
		20,
		"Two 5-gon faces should emit 20 perimeter line vertices (10 segments)."
	)

	# Verify MolotokBrushTool CutSubMode defaults and signal emission.
	var tool: MolotokBrushTool = MolotokBrushTool.new()
	watch_signals(tool)
	assert_eq(
		tool.get_cut_sub_mode(),
		int(MolotokBrushTool.CutSubMode.INSET_RECT),
		"ToolMode.CUT should default to INSET_RECT sub-mode."
	)
	tool.set_cut_sub_mode(int(MolotokBrushTool.CutSubMode.KNIFE))
	assert_eq(
		tool.get_cut_sub_mode(),
		int(MolotokBrushTool.CutSubMode.KNIFE),
		"set_cut_sub_mode should switch to KNIFE."
	)
	assert_signal_emitted_with_parameters(
		tool, "cut_sub_mode_changed", [int(MolotokBrushTool.CutSubMode.KNIFE)]
	)

	# Verify MolotokDock controls, mode visibility, signals, and edge-count badge.
	var dock: MolotokDock = MolotokDock.new()
	add_child_autofree(dock)
	watch_signals(dock)

	assert_not_null(dock._show_ngons_check, "Dock should create Show N-gons checkbox.")
	assert_not_null(dock._face_edge_count_badge, "Dock should create face edge-count badge.")
	assert_not_null(dock._cut_opts_box, "Dock should create Cut options container.")
	assert_not_null(dock._quad_slice_btn, "Dock should create Quad Slice button.")

	dock.set_brush_mode_ui(int(MolotokBrushTool.ToolMode.CUT))
	assert_true(dock._cut_opts_box.visible, "Cut options bar should be visible in ToolMode.CUT.")
	dock._cut_sub_mode_option.select(1)
	dock._cut_sub_mode_option.item_selected.emit(1)
	assert_signal_emitted_with_parameters(
		dock, "cut_sub_mode_changed", [int(MolotokBrushTool.CutSubMode.KNIFE)]
	)

	dock.set_brush_mode_ui(int(MolotokBrushTool.ToolMode.FACE_PUSH_PULL))
	assert_true(dock._face_opts_box.visible, "Face options bar should be visible in FACE mode.")
	dock._quad_slice_cols_spin.value = 3.0
	dock._quad_slice_rows_spin.value = 4.0
	dock._quad_slice_btn.pressed.emit()
	assert_signal_emitted_with_parameters(dock, "quad_slice_requested", [3, 4])

	dock._show_ngons_check.button_pressed = true
	assert_signal_emitted_with_parameters(dock, "show_ngons_toggled", [true])

	dock.set_face_edge_count_ui(5, 1)
	assert_true(dock._face_edge_count_badge.visible, "Badge should be visible for selected face.")
	assert_true(
		dock._face_edge_count_badge.text.contains("5-gon"),
		"Badge should highlight N-gon edge count."
	)
	dock.set_face_edge_count_ui(4, 1)
	assert_true(
		dock._face_edge_count_badge.text.contains("Quad"), "Badge should show Quad for 4-edge face."
	)
	dock.set_face_edge_count_ui(0, 0)
	assert_false(dock._face_edge_count_badge.visible, "Badge should hide when no face is selected.")

	clear_signal_watcher()


## Builds a small brush containing a quad (0), triangle (1), and pentagon N-gon (2).
func _create_mixed_topology_brush() -> MolotokBrush:
	var brush: MolotokBrush = MolotokBrush.new()
	brush.vertices = PackedVector3Array(
		[
			# Quad (0..3) at z = 0
			Vector3(0.0, 0.0, 0.0),
			Vector3(2.0, 0.0, 0.0),
			Vector3(2.0, 2.0, 0.0),
			Vector3(0.0, 2.0, 0.0),
			# Triangle (4..6) at x = 3
			Vector3(3.0, 0.0, 0.0),
			Vector3(5.0, 0.0, 0.0),
			Vector3(4.0, 2.0, 0.0),
			# Pentagon (7..11) at x = 6
			Vector3(6.0, 0.0, 0.0),
			Vector3(8.0, 0.0, 0.0),
			Vector3(8.5, 1.0, 0.0),
			Vector3(7.0, 2.0, 0.0),
			Vector3(5.5, 1.0, 0.0),
		]
	)
	brush.faces = [
		MolotokBrush.make_face(PackedInt32Array([0, 3, 2, 1])),
		MolotokBrush.make_face(PackedInt32Array([4, 6, 5])),
		MolotokBrush.make_face(PackedInt32Array([7, 11, 10, 9, 8])),
	]
	brush.rebuild_mesh()
	return brush
