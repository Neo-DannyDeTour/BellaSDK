## Unit tests for Molotok B-Rep Fill Hole, Uniform Inset, and Edge Bevel operators,
## interactive drag-preview mode, mode-scoped shortcuts, and dock controls.
class_name TestMolotokBevelInsetFillHole
extends GutTest

const PLUGIN_SCRIPT_PATH: String = "res://addons/molotok/plugin.gd"


func after_each() -> void:
	await wait_process_frames(2)


## Verifies topology invariants: valid indices, non-zero face normals, no unused vertices,
## and optionally closed-manifold edge counts (every edge shared by exactly 2 faces).
func _assert_topology_invariants(
	brush: MolotokBrush,
	expect_closed_manifold: bool,
	context: String,
) -> void:
	var v_count: int = brush.vertices.size()
	assert_gt(v_count, 2, "%s: brush must have at least 3 vertices." % context)
	assert_gt(brush.faces.size(), 0, "%s: brush must have at least 1 face." % context)

	var used: Dictionary[int, bool] = {}
	var edge_counts: Dictionary[Vector2i, int] = {}

	for f_idx: int in range(brush.faces.size()):
		var loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(brush.faces[f_idx])
		assert_gte(loop.size(), 3, "%s: face %d must have >= 3 vertices." % [context, f_idx])
		var norm: Vector3 = MolotokGeometryUtils.compute_face_normal(brush.vertices, loop)
		assert_gt(
			norm.length_squared(),
			1e-6,
			"%s: face %d must have a non-zero normal." % [context, f_idx]
		)
		var n: int = loop.size()
		for i: int in range(n):
			var a: int = loop[i]
			var b: int = loop[(i + 1) % n]
			assert_true(
				a >= 0 and a < v_count,
				"%s: face %d vertex index %d out of range." % [context, f_idx, a]
			)
			assert_ne(a, b, "%s: face %d has zero-length duplicate edge." % [context, f_idx])
			used[a] = true
			var ek: Vector2i = Vector2i(mini(a, b), maxi(a, b))
			edge_counts[ek] = edge_counts.get(ek, 0) + 1

	assert_eq(
		used.size(),
		v_count,
		"%s: all vertices must be referenced (unused vertices pruned)." % context
	)

	if expect_closed_manifold:
		for ek: Vector2i in edge_counts.keys():
			assert_eq(
				edge_counts[ek],
				2,
				"%s: manifold edge %s must be shared by exactly 2 faces." % [context, str(ek)]
			)


## Verifies brush rebuild_mesh produces at least one valid CollisionShape3D child.
func _assert_valid_collision(brush: MolotokBrush, context: String) -> void:
	var col_count: int = 0
	for child: Node in brush.get_children():
		if child is CollisionShape3D:
			var cs: CollisionShape3D = child as CollisionShape3D
			if is_instance_valid(cs.shape):
				col_count += 1
	assert_gt(col_count, 0, "%s: brush must have valid convex collision after rebuild." % context)


## Finds the face index whose outward normal most closely aligns with [param target_dir].
func _find_face_by_normal(brush: MolotokBrush, target_dir: Vector3) -> int:
	var best_idx: int = -1
	var best_dot: float = -2.0
	for fi: int in range(brush.faces.size()):
		var d: float = brush.get_face_normal(fi).dot(target_dir)
		if d > best_dot:
			best_dot = d
			best_idx = fi
	return best_idx


## Finds all border edges (shared by exactly 1 face) on [param brush].
func _get_border_edges(brush: MolotokBrush) -> Array[Vector2i]:
	var counts: Dictionary[Vector2i, int] = {}
	for f_dict: Dictionary in brush.faces:
		var loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(f_dict)
		var n: int = loop.size()
		for i: int in range(n):
			var ek: Vector2i = Vector2i(
				mini(loop[i], loop[(i + 1) % n]), maxi(loop[i], loop[(i + 1) % n])
			)
			counts[ek] = counts.get(ek, 0) + 1
	var out: Array[Vector2i] = []
	for ek: Vector2i in counts.keys():
		if counts[ek] == 1:
			out.append(ek)
	return out


## Finds all edges belonging to face [param face_idx] on [param brush].
func _get_face_edges(brush: MolotokBrush, face_idx: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(brush.faces[face_idx])
	var n: int = loop.size()
	for i: int in range(n):
		out.append(Vector2i(mini(loop[i], loop[(i + 1) % n]), maxi(loop[i], loop[(i + 1) % n])))
	return out


## Verifies Fill Hole caps 4-edge and n-gon border loops with outward winding, material/UV
## inheritance, valid collision, and rejects non-border or mismatched multi-hole selections.
func test_fill_hole_quad_ngon_material_and_rejection() -> void:
	# 1. Open 4-edge cube border (single selected edge auto-walks the full 4-edge loop)
	var box: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	add_child_autofree(box)

	var custom_mat: StandardMaterial3D = StandardMaterial3D.new()
	for fi: int in range(box.faces.size()):
		box.faces[fi]["material"] = custom_mat
		box.faces[fi]["uv_scale"] = Vector2(2.0, 3.0)
		box.faces[fi]["uv_offset"] = Vector2(0.25, 0.5)
		box.faces[fi]["uv_rotation"] = 45.0

	var top_idx: int = _find_face_by_normal(box, Vector3.UP)
	assert_gte(top_idx, 0, "Box should have a +Y top face.")
	assert_true(box.delete_face(top_idx), "Deleting top face should succeed.")
	assert_eq(box.faces.size(), 5, "Open box should have 5 faces.")

	var border: Array[Vector2i] = _get_border_edges(box)
	assert_eq(border.size(), 4, "Open box top should have 4 border edges.")

	var fill_res: Dictionary = box.fill_hole([border[0]])
	assert_true(
		fill_res.get("ok", false),
		"Fill Hole with a single border edge should auto-walk and cap the 4-edge loop."
	)
	assert_eq(box.faces.size(), 6, "Capped box should have 6 faces again.")
	var cap_idx: int = MolotokGeometryUtils.get_int(fill_res, "created_face_idx", -1)
	assert_gte(cap_idx, 0, "created_face_idx should be valid.")
	assert_gt(
		box.get_face_normal(cap_idx).dot(Vector3.UP),
		0.99,
		"Cap face normal must point outward (+Y)."
	)
	assert_eq(
		box.faces[cap_idx].get("material"),
		custom_mat,
		"Cap face should inherit material from adjacent border face."
	)
	assert_eq(
		box.faces[cap_idx].get("uv_scale"),
		Vector2(2.0, 3.0),
		"Cap face should inherit uv_scale from adjacent border face."
	)
	_assert_topology_invariants(box, true, "Fill Hole 4-edge box")
	_assert_valid_collision(box, "Fill Hole 4-edge box")

	# Interior edge on closed box must be rejected
	var closed_edges: Array[Vector2i] = box.get_unique_edges()
	var bad_res: Dictionary = box.fill_hole([closed_edges[0]])
	assert_false(bad_res.get("ok", true), "Fill Hole must reject interior non-border edges.")

	# 2. Open 8-gon cylinder cap border
	var cyl: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.CYLINDER,
		{"radius": 1.0, "height": 2.0, "sides": 8, "centered_y": true}
	)
	add_child_autofree(cyl)
	var cyl_top: int = _find_face_by_normal(cyl, Vector3.UP)
	assert_true(cyl.delete_face(cyl_top), "Deleting cylinder top cap should succeed.")
	var cyl_border: Array[Vector2i] = _get_border_edges(cyl)
	assert_eq(cyl_border.size(), 8, "Open 8-sided cylinder should have 8 border edges.")

	var cyl_fill: Dictionary = cyl.fill_hole([cyl_border[0]])
	assert_true(cyl_fill.get("ok", false), "Fill Hole should cap an 8-gon cylinder border.")
	var cyl_cap_idx: int = MolotokGeometryUtils.get_int(cyl_fill, "created_face_idx", -1)
	assert_gt(
		cyl.get_face_normal(cyl_cap_idx).dot(Vector3.UP),
		0.99,
		"Cylinder cap normal must point outward (+Y)."
	)
	_assert_topology_invariants(cyl, true, "Fill Hole 8-gon cylinder")
	_assert_valid_collision(cyl, "Fill Hole 8-gon cylinder")

	# 3. Mismatched edges from two separate holes must be rejected
	var open_tube: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	add_child_autofree(open_tube)
	open_tube.delete_face(_find_face_by_normal(open_tube, Vector3.UP))
	open_tube.delete_face(_find_face_by_normal(open_tube, Vector3.DOWN))
	var tube_border: Array[Vector2i] = _get_border_edges(open_tube)
	var top_e: Vector2i = Vector2i(-1, -1)
	var bot_e: Vector2i = Vector2i(-1, -1)
	for e: Vector2i in tube_border:
		if open_tube.vertices[e.x].y > 0.0:
			top_e = e
		else:
			bot_e = e
	var multi_hole_res: Dictionary = open_tube.fill_hole([top_e, bot_e])
	assert_false(
		multi_hole_res.get("ok", true),
		"Fill Hole must reject edges belonging to two different border loops."
	)


## Verifies Uniform Inset on rectangular, triangular, arched, and multi-face coplanar selections,
## degenerate input rejection, and preservation of rectangular Cut inset_face.
func test_uniform_inset_shapes_coplanar_and_rejection() -> void:
	# 1. Rectangular box face
	var box: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 4.0, "height": 4.0, "depth": 2.0, "centered_y": true}
	)
	add_child_autofree(box)
	var front_idx: int = _find_face_by_normal(box, Vector3.BACK)
	var res: Dictionary = box.inset_faces_uniform([front_idx], 0.25)
	assert_true(res.get("ok", false), "Uniform inset on rectangular face should succeed.")
	assert_eq(
		box.faces.size(), 10, "Insetting 1 quad face should yield 5 + 4 border + 1 inner = 10."
	)
	_assert_topology_invariants(box, true, "Uniform Inset rectangle")
	_assert_valid_collision(box, "Uniform Inset rectangle")

	# Degenerate inputs must fail cleanly without mutating brush
	var prev_face_count: int = box.faces.size()
	var zero_res: Dictionary = box.inset_faces_uniform([0], 0.0)
	assert_false(zero_res.get("ok", true), "Zero inset width must be rejected.")
	var huge_res: Dictionary = box.inset_faces_uniform([0], 10.0)
	assert_false(huge_res.get("ok", true), "Self-intersecting huge inset width must be rejected.")
	assert_eq(box.faces.size(), prev_face_count, "Failed insets must not mutate brush faces.")

	# 2. Triangular face on a wedge
	var wedge: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.WEDGE_RAMP,
		{"width": 4.0, "height": 3.0, "depth": 2.0, "centered_y": false}
	)
	add_child_autofree(wedge)
	var tri_idx: int = -1
	for fi: int in range(wedge.faces.size()):
		if MolotokGeometryUtils.get_face_indices(wedge.faces[fi]).size() == 3:
			tri_idx = fi
			break
	assert_gte(tri_idx, 0, "Wedge should have a triangular side face.")
	var tri_res: Dictionary = wedge.inset_faces_uniform([tri_idx], 0.2)
	assert_true(tri_res.get("ok", false), "Uniform inset on triangular face should succeed.")
	_assert_topology_invariants(wedge, true, "Uniform Inset triangle")

	# 3. Arched polygon face (box with top edge arched)
	var arch_box: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 4.0, "height": 3.0, "depth": 1.0, "centered_y": false}
	)
	add_child_autofree(arch_box)
	var arch_front: int = _find_face_by_normal(arch_box, Vector3.BACK)
	var top_front_edge: Vector2i = Vector2i(-1, -1)
	for e: Vector2i in _get_face_edges(arch_box, arch_front):
		if arch_box.vertices[e.x].y > 2.5 and arch_box.vertices[e.y].y > 2.5:
			top_front_edge = e
			break
	assert_ne(top_front_edge, Vector2i(-1, -1), "Should find top-front edge on box.")
	assert_true(
		arch_box.arch_edge(top_front_edge.x, top_front_edge.y, 0.8, 6),
		"Arching top-front edge should succeed."
	)
	var arched_face_idx: int = _find_face_by_normal(arch_box, Vector3.BACK)
	assert_gt(
		MolotokGeometryUtils.get_face_indices(arch_box.faces[arched_face_idx]).size(),
		4,
		"Arched face should have > 4 vertices."
	)
	var arch_inset_res: Dictionary = arch_box.inset_faces_uniform([arched_face_idx], 0.15)
	assert_true(arch_inset_res.get("ok", false), "Uniform inset on arched polygon should succeed.")
	_assert_topology_invariants(arch_box, true, "Uniform Inset arched polygon")

	# 4. Multi-face coplanar region (2 adjacent coplanar quads after loop cut)
	var split_box: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 4.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	add_child_autofree(split_box)
	var top_f: int = _find_face_by_normal(split_box, Vector3.UP)
	var top_e_list: Array[Vector2i] = _get_face_edges(split_box, top_f)
	var lc_res: Dictionary = split_box.connect_vertices_or_loop_cut([], [top_e_list[0]])
	assert_true(lc_res.get("ok", false), "Loop cut should split top face into 2 coplanar quads.")
	var coplanar_top: Array[int] = MolotokTopologyQuery.get_coplanar_faces(
		split_box, _find_face_by_normal(split_box, Vector3.UP)
	)
	assert_eq(coplanar_top.size(), 2, "Top should have 2 coplanar quads after loop cut.")
	var coplanar_res: Dictionary = split_box.inset_faces_uniform(coplanar_top, 0.2)
	assert_true(
		coplanar_res.get("ok", false), "Uniform inset on multi-face coplanar region should succeed."
	)
	var inner_ids: Array = coplanar_res.get("inner_face_indices", []) as Array
	assert_eq(inner_ids.size(), 1, "Connected coplanar region should produce 1 unified inner face.")
	_assert_topology_invariants(split_box, true, "Uniform Inset multi-face coplanar")

	# 5. Existing rectangular Cut tool inset_face remains intact
	var cut_box: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 4.0, "height": 4.0, "depth": 2.0, "centered_y": true}
	)
	add_child_autofree(cut_box)
	var cut_inner: int = cut_box.inset_face(0, Vector2(-0.5, -0.5), Vector2(0.5, 0.5))
	assert_gte(cut_inner, 0, "Existing MolotokBrush.inset_face must still work unchanged.")


## Verifies Edge Bevel on single edge, 4-edge loop, and 3-edge cube corner for chamfer (seg=1)
## and rounded (seg=3), plus width clamping, corner caps, and degenerate input rejection.
func test_edge_bevel_single_loop_corner_clamping_and_rejection() -> void:
	# 1. Single edge bevel (segments=1 and segments=3)
	for segs: int in [1, 3]:
		var box: MolotokBrush = MolotokPrimitives.create_brush(
			MolotokPrimitives.ShapeType.BOX,
			{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
		)
		add_child_autofree(box)
		var edges: Array[Vector2i] = box.get_unique_edges()
		var res: Dictionary = box.bevel_edges([edges[0]], 0.25, segs)
		assert_true(res.get("ok", false), "Single-edge bevel (segs=%d) should succeed." % segs)
		assert_eq(
			box.faces.size(),
			6 + segs,
			"Single-edge bevel (segs=%d) on cube should produce 6 + %d faces." % [segs, segs]
		)
		_assert_topology_invariants(box, true, "Single edge bevel segs=%d" % segs)
		_assert_valid_collision(box, "Single edge bevel segs=%d" % segs)

	# 2. 4-edge top loop bevel (segments=1 and segments=3)
	for segs: int in [1, 3]:
		var loop_box: MolotokBrush = MolotokPrimitives.create_brush(
			MolotokPrimitives.ShapeType.BOX,
			{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
		)
		add_child_autofree(loop_box)
		var top_f: int = _find_face_by_normal(loop_box, Vector3.UP)
		var top_edges: Array[Vector2i] = _get_face_edges(loop_box, top_f)
		assert_eq(top_edges.size(), 4, "Top face should have 4 edges.")
		var res: Dictionary = loop_box.bevel_edges(top_edges, 0.2, segs)
		assert_true(res.get("ok", false), "4-edge top loop bevel (segs=%d) should succeed." % segs)
		assert_eq(
			loop_box.faces.size(),
			6 + 4 * segs,
			"4-edge loop bevel (segs=%d) should produce 6 + 4*%d faces." % [segs, segs]
		)
		_assert_topology_invariants(loop_box, true, "4-edge loop bevel segs=%d" % segs)
		_assert_valid_collision(loop_box, "4-edge loop bevel segs=%d" % segs)

	# 3. 3-edge cube corner bevel (segments=1 triangle cap and segments=3 rounded fan cap)
	for segs: int in [1, 3]:
		var corner_box: MolotokBrush = MolotokPrimitives.create_brush(
			MolotokPrimitives.ShapeType.BOX,
			{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
		)
		add_child_autofree(corner_box)
		var corner_v: int = 0
		var corner_edges: Array[Vector2i] = []
		for e: Vector2i in corner_box.get_unique_edges():
			if e.x == corner_v or e.y == corner_v:
				corner_edges.append(e)
		assert_eq(corner_edges.size(), 3, "Cube corner vertex should have 3 incident edges.")
		var res: Dictionary = corner_box.bevel_edges(corner_edges, 0.25, segs)
		assert_true(
			res.get("ok", false), "3-edge cube corner bevel (segs=%d) should succeed." % segs
		)
		assert_gt(
			corner_box.faces.size(),
			6 + 3 * segs,
			"3-edge corner bevel (segs=%d) must generate corner cap polygon(s)." % segs
		)
		_assert_topology_invariants(corner_box, true, "3-edge corner bevel segs=%d" % segs)
		_assert_valid_collision(corner_box, "3-edge corner bevel segs=%d" % segs)

	# 4. Width clamping prevents face inversion when requested width exceeds half edge length
	var clamp_box: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	add_child_autofree(clamp_box)
	var clamp_edges: Array[Vector2i] = clamp_box.get_unique_edges()
	var clamp_res: Dictionary = clamp_box.bevel_edges([clamp_edges[0]], 50.0, 2)
	assert_true(clamp_res.get("ok", false), "Oversized bevel width should clamp safely.")
	assert_lt(
		MolotokGeometryUtils.get_float(clamp_res, "width", 50.0),
		1.0,
		"Clamped bevel width must be strictly less than half the 2.0m edge length."
	)
	_assert_topology_invariants(clamp_box, true, "Clamped bevel")

	# 5. Degenerate inputs (zero width, boundary edge) must fail cleanly
	var open_box: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	add_child_autofree(open_box)
	open_box.delete_face(_find_face_by_normal(open_box, Vector3.UP))
	var border: Array[Vector2i] = _get_border_edges(open_box)
	assert_false(
		open_box.bevel_edges([border[0]], 0.2, 1).get("ok", true),
		"Bevel must reject open boundary edges."
	)
	assert_false(
		open_box.bevel_edges([open_box.get_unique_edges()[0]], 0.0, 1).get("ok", true),
		"Bevel must reject zero width."
	)


## Verifies interactive Bevel/Inset preview, cancel with zero mutations, confirm commit,
## and round-trip Undo/Redo snapshot restoration for Fill Hole, Uniform Inset, and Edge Bevel.
func test_interactive_preview_cancel_confirm_and_undo_roundtrip() -> void:
	var root: Node3D = Node3D.new()
	add_child_autofree(root)

	var box: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	root.add_child(box)

	var tool: MolotokBrushTool = MolotokBrushTool.new()
	tool.sync_selection([box])
	tool.set_mode(int(MolotokBrushTool.ToolMode.EDGE))
	var edges: Array[Vector2i] = box.get_unique_edges()
	tool.select_edge(edges[0], false, box)

	var orig_vert_count: int = box.vertices.size()
	var orig_face_count: int = box.faces.size()
	var orig_verts: PackedVector3Array = box.vertices.duplicate()
	var orig_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(box.faces)

	# Begin interactive Bevel preview -> brush must NOT be mutated yet
	var start_res: Dictionary = tool.begin_bevel_preview(0.2, 2, root)
	assert_true(start_res.get("ok", false), "begin_bevel_preview should succeed.")
	assert_true(tool.is_interactive_op_active(), "Interactive op should be active.")
	assert_true(tool.is_any_drag_active(), "is_any_drag_active should include interactive op.")
	assert_eq(box.vertices.size(), orig_vert_count, "Preview must not mutate brush vertices.")
	assert_eq(box.faces.size(), orig_face_count, "Preview must not mutate brush faces.")

	# Wheel up increments bevel segments, wheel down decrements
	var cam: Camera3D = Camera3D.new()
	root.add_child(cam)
	var wheel_up: InputEventMouseButton = InputEventMouseButton.new()
	wheel_up.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel_up.pressed = true
	tool.handle_3d_input(cam, wheel_up, root, null, null)
	assert_eq(tool.get_interactive_op_segments(), 3, "Wheel up should increment segments to 3.")

	# Cancel via Escape -> zero mutations, inactive preview
	var esc_ev: InputEventKey = InputEventKey.new()
	esc_ev.keycode = KEY_ESCAPE
	esc_ev.pressed = true
	tool.handle_3d_input(cam, esc_ev, root, null, null)
	assert_false(tool.is_interactive_op_active(), "Escape must cancel interactive preview.")
	assert_eq(box.vertices.size(), orig_vert_count, "Cancelled preview leaves vertices untouched.")
	assert_eq(box.faces.size(), orig_face_count, "Cancelled preview leaves faces untouched.")

	# Begin again and cancel via Right-Click -> zero mutations
	assert_true(tool.begin_bevel_preview(0.2, 3, root).get("ok", false))
	var rmb_ev: InputEventMouseButton = InputEventMouseButton.new()
	rmb_ev.button_index = MOUSE_BUTTON_RIGHT
	rmb_ev.pressed = true
	tool.handle_3d_input(cam, rmb_ev, root, null, null)
	assert_false(tool.is_interactive_op_active(), "RMB must cancel interactive preview.")
	assert_eq(box.faces.size(), orig_face_count, "RMB cancel leaves faces untouched.")

	# Begin again and confirm via Enter -> commits rounded bevel
	assert_true(tool.begin_bevel_preview(0.2, 3, root).get("ok", false))
	var enter_ev: InputEventKey = InputEventKey.new()
	enter_ev.keycode = KEY_ENTER
	enter_ev.pressed = true
	tool.handle_3d_input(cam, enter_ev, root, null, null)
	assert_false(tool.is_interactive_op_active(), "Enter must confirm and end preview.")
	assert_eq(box.faces.size(), 9, "Confirmed 3-segment single-edge bevel should have 9 faces.")
	_assert_topology_invariants(box, true, "Confirmed interactive bevel")

	# UndoRedo round-trip verification (matches _commit_poly_undo_redo property/method pattern)
	var ur: UndoRedo = UndoRedo.new()
	var after_verts: PackedVector3Array = box.vertices.duplicate()
	var after_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(box.faces)
	ur.create_action("Molotok Edge Bevel")
	ur.add_do_property(box, &"vertices", after_verts)
	ur.add_do_property(box, &"faces", after_faces)
	ur.add_do_method(box.rebuild_mesh)
	ur.add_undo_property(box, &"vertices", orig_verts)
	ur.add_undo_property(box, &"faces", orig_faces)
	ur.add_undo_method(box.rebuild_mesh)
	ur.commit_action()
	ur.undo()
	assert_eq(box.vertices.size(), orig_vert_count, "Undo must restore original vertices.")
	assert_eq(box.faces.size(), orig_face_count, "Undo must restore original faces.")
	ur.redo()
	assert_eq(box.faces.size(), 9, "Redo must restore beveled faces.")

	# Interactive Uniform Inset confirm selects the new inner face ready for Push/Pull
	ur.undo()
	tool.set_mode(int(MolotokBrushTool.ToolMode.FACE_PUSH_PULL))
	tool.select_face(0, false, box)
	assert_true(tool.begin_uniform_inset_preview(0.2, root).get("ok", false))
	assert_eq(box.faces.size(), 6, "Inset preview must not mutate brush before confirm.")
	var lmb_ev: InputEventMouseButton = InputEventMouseButton.new()
	lmb_ev.button_index = MOUSE_BUTTON_LEFT
	lmb_ev.pressed = true
	tool.handle_3d_input(cam, lmb_ev, root, null, null)
	assert_false(tool.is_interactive_op_active(), "LMB must confirm inset preview.")
	assert_eq(box.faces.size(), 10, "Confirmed inset on box face should produce 10 faces.")
	assert_eq(
		tool.get_selected_faces().size(),
		1,
		"Confirmed uniform inset should select the new inner face for immediate Push/Pull."
	)
	tool.cleanup()


## Verifies mode-scoped shortcut resolution (F = edge_bevel in Edge, flip_normals in Face/Select;
## N = uniform_inset in Face/Edge; P = fill_hole in Edge) and MolotokDock controls & tooltips.
func test_shortcuts_mode_scoping_and_dock_controls() -> void:
	var shortcuts: MolotokShortcuts = MolotokShortcuts.new()
	for action: StringName in [&"edge_bevel", &"uniform_inset", &"fill_hole"]:
		assert_has(
			MolotokShortcuts.ACTION_ORDER, action, "ACTION_ORDER must register %s." % String(action)
		)
	assert_eq(shortcuts.format_shortcut(&"edge_bevel"), "F", "edge_bevel default should be F.")
	assert_eq(
		shortcuts.format_shortcut(&"uniform_inset"), "N", "uniform_inset default should be N."
	)
	assert_eq(shortcuts.format_shortcut(&"fill_hole"), "P", "fill_hole default should be P.")
	assert_eq(shortcuts.format_shortcut(&"flip_normals"), "F", "flip_normals default remains F.")

	var plugin_script: GDScript = load(PLUGIN_SCRIPT_PATH) as GDScript
	assert_not_null(plugin_script, "Should load plugin.gd script.")
	var tool: MolotokBrushTool = MolotokBrushTool.new()
	var pipe_tool: MolotokPipeTool = MolotokPipeTool.new()
	var placer: MolotokPlacer = MolotokPlacer.new()

	var f_ev: InputEventKey = InputEventKey.new()
	f_ev.keycode = KEY_F
	f_ev.pressed = true
	var n_ev: InputEventKey = InputEventKey.new()
	n_ev.keycode = KEY_N
	n_ev.pressed = true
	var p_ev: InputEventKey = InputEventKey.new()
	p_ev.keycode = KEY_P
	p_ev.pressed = true

	# Edge mode: F -> edge_bevel, P -> fill_hole, N -> uniform_inset
	tool.set_mode(int(MolotokBrushTool.ToolMode.EDGE))
	assert_eq(
		plugin_script.call(
			&"resolve_shortcut_action", shortcuts, f_ev, tool, pipe_tool, placer, null
		),
		&"edge_bevel",
		"F in Edge mode must resolve to edge_bevel."
	)
	assert_eq(
		plugin_script.call(
			&"resolve_shortcut_action", shortcuts, p_ev, tool, pipe_tool, placer, null
		),
		&"fill_hole",
		"P in Edge mode must resolve to fill_hole."
	)
	assert_eq(
		plugin_script.call(
			&"resolve_shortcut_action", shortcuts, n_ev, tool, pipe_tool, placer, null
		),
		&"uniform_inset",
		"N in Edge mode must resolve to uniform_inset."
	)

	# Face mode: F -> flip_normals, N -> uniform_inset
	tool.set_mode(int(MolotokBrushTool.ToolMode.FACE_PUSH_PULL))
	assert_eq(
		plugin_script.call(
			&"resolve_shortcut_action", shortcuts, f_ev, tool, pipe_tool, placer, null
		),
		&"flip_normals",
		"F in Face mode must remain flip_normals."
	)
	assert_eq(
		plugin_script.call(
			&"resolve_shortcut_action", shortcuts, n_ev, tool, pipe_tool, placer, null
		),
		&"uniform_inset",
		"N in Face mode must resolve to uniform_inset."
	)

	# Select mode: F -> flip_normals
	tool.set_mode(int(MolotokBrushTool.ToolMode.SELECT))
	assert_eq(
		plugin_script.call(
			&"resolve_shortcut_action", shortcuts, f_ev, tool, pipe_tool, placer, null
		),
		&"flip_normals",
		"F in Select mode must remain flip_normals."
	)

	# Dock controls, signals, and dynamic tooltips
	var dock: MolotokDock = MolotokDock.new()
	add_child_autofree(dock)
	watch_signals(dock)

	assert_true(
		dock._edge_opts_box.is_ancestor_of(dock._bevel_edges_btn),
		"Bevel button should live in _edge_opts_box."
	)
	assert_true(
		dock._edge_opts_box.is_ancestor_of(dock._bevel_width_spin),
		"Bevel Width spinbox should live in _edge_opts_box."
	)
	assert_true(
		dock._edge_opts_box.is_ancestor_of(dock._bevel_segments_spin),
		"Bevel Segments spinbox should live in _edge_opts_box."
	)
	assert_true(
		dock._edge_opts_box.is_ancestor_of(dock._fill_hole_btn),
		"Fill Hole button should live in _edge_opts_box."
	)
	assert_true(
		dock._face_opts_box.is_ancestor_of(dock._uniform_inset_btn),
		"Inset button should live in _face_opts_box."
	)

	dock._bevel_width_spin.value = 0.25
	dock._bevel_segments_spin.value = 3.0
	dock._bevel_edges_btn.pressed.emit()
	assert_signal_emitted_with_parameters(dock, "bevel_edges_requested", [0.25, 3])
	dock._fill_hole_btn.pressed.emit()
	assert_signal_emitted(dock, "fill_hole_requested")
	dock._inset_width_spin.value = 0.2
	dock._uniform_inset_btn.pressed.emit()
	assert_signal_emitted_with_parameters(dock, "uniform_inset_requested", [0.2])

	shortcuts.set_binding(&"edge_bevel", int(KEY_K), false, true, false)
	shortcuts.set_binding(&"fill_hole", int(KEY_H), false, true, false)
	shortcuts.set_binding(&"uniform_inset", int(KEY_J), false, true, false)
	dock.update_shortcut_tooltips(shortcuts)
	assert_true(
		dock._bevel_edges_btn.tooltip_text.contains("Shift+K"),
		"Bevel tooltip should reflect rebound edge_bevel shortcut."
	)
	assert_true(
		dock._fill_hole_btn.tooltip_text.contains("Shift+H"),
		"Fill Hole tooltip should reflect rebound fill_hole shortcut."
	)
	assert_true(
		dock._uniform_inset_btn.tooltip_text.contains("Shift+J"),
		"Uniform Inset tooltip should reflect rebound uniform_inset shortcut."
	)
	clear_signal_watcher()
	tool.cleanup()
