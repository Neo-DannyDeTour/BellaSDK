## Unit tests for Molotok interactive Mirror Plane, Temporary Pivot Shift, and Shift+G sweeps.
class_name TestMolotokMirrorPivot
extends GutTest


## Verifies Shift+F and Insert shortcut defaults, matching, rebinding, and ConfigFile persistence.
func test_shortcuts_mirror_and_pivot_defaults_rebind_and_persist() -> void:
	var shortcuts: MolotokShortcuts = MolotokShortcuts.new()
	assert_has(
		MolotokShortcuts.ACTION_ORDER, &"tool_mirror", "ACTION_ORDER must include tool_mirror."
	)
	assert_has(
		MolotokShortcuts.ACTION_ORDER, &"tool_pivot", "ACTION_ORDER must include tool_pivot."
	)
	assert_eq(
		shortcuts.format_shortcut(&"tool_mirror"),
		"Shift+F",
		"Default tool_mirror shortcut should format as Shift+F.",
	)
	assert_eq(
		shortcuts.format_shortcut(&"tool_pivot"),
		"Insert",
		"Default tool_pivot shortcut should format as Insert.",
	)

	var shift_f: InputEventKey = InputEventKey.new()
	shift_f.pressed = true
	shift_f.keycode = KEY_F
	shift_f.shift_pressed = true
	assert_true(
		shortcuts.matches_event(&"tool_mirror", shift_f), "Shift+F should match tool_mirror."
	)
	assert_false(
		shortcuts.matches_event(&"flip_normals", shift_f), "Shift+F must not match flip_normals."
	)

	var plain_f: InputEventKey = InputEventKey.new()
	plain_f.pressed = true
	plain_f.keycode = KEY_F
	assert_true(
		shortcuts.matches_event(&"flip_normals", plain_f), "Plain F should match flip_normals."
	)
	assert_false(
		shortcuts.matches_event(&"tool_mirror", plain_f), "Plain F must not match tool_mirror."
	)

	var ins_key: InputEventKey = InputEventKey.new()
	ins_key.pressed = true
	ins_key.keycode = KEY_INSERT
	assert_true(shortcuts.matches_event(&"tool_pivot", ins_key), "Insert should match tool_pivot.")

	var cfg_path: String = "user://test_molotok_mirror_pivot_shortcuts.cfg"
	shortcuts.set_binding(&"tool_mirror", int(KEY_M), false, true, false)
	shortcuts.set_binding(&"tool_pivot", int(KEY_P), false, false, true)
	assert_eq(shortcuts.save_to_config(cfg_path), OK, "Saving rebound shortcuts should succeed.")

	var reloaded: MolotokShortcuts = MolotokShortcuts.new()
	assert_eq(reloaded.load_from_config(cfg_path), OK, "Reloading rebound shortcuts should work.")
	assert_eq(
		reloaded.format_shortcut(&"tool_mirror"),
		"Shift+M",
		"Reloaded tool_mirror should be Shift+M.",
	)
	assert_eq(
		reloaded.format_shortcut(&"tool_pivot"),
		"Alt+P",
		"Reloaded tool_pivot should be Alt+P.",
	)
	DirAccess.remove_absolute(cfg_path)


## Verifies MolotokToolRail buttons/tooltips and MolotokDock contextual options bars.
func test_tool_rail_and_dock_contextual_bars() -> void:
	var rail: MolotokToolRail = MolotokToolRail.new()
	add_child_autofree(rail)
	var shortcuts: MolotokShortcuts = MolotokShortcuts.new()
	rail.update_shortcut_tooltips(shortcuts)

	var mirror_mode: int = int(MolotokBrushTool.ToolMode.MIRROR_PLANE)
	var pivot_mode: int = int(MolotokBrushTool.ToolMode.PIVOT_SHIFT)
	assert_true(rail._buttons_by_mode.has(mirror_mode), "Tool rail must have Mirror Plane button.")
	assert_true(rail._buttons_by_mode.has(pivot_mode), "Tool rail must have Pivot Shift button.")
	assert_string_contains(
		(rail._buttons_by_mode[mirror_mode] as Button).tooltip_text,
		"Shift+F",
		"Mirror Plane tooltip should include Shift+F.",
	)
	assert_string_contains(
		(rail._buttons_by_mode[pivot_mode] as Button).tooltip_text,
		"Insert",
		"Pivot Shift tooltip should include Insert.",
	)

	shortcuts.set_binding(&"tool_mirror", int(KEY_K), false, true, false)
	shortcuts.set_binding(&"tool_pivot", int(KEY_HOME), false, false, false)
	rail.update_shortcut_tooltips(shortcuts)
	assert_string_contains(
		(rail._buttons_by_mode[mirror_mode] as Button).tooltip_text,
		"Shift+K",
		"Mirror Plane tooltip should update dynamically after rebind.",
	)
	assert_string_contains(
		(rail._buttons_by_mode[pivot_mode] as Button).tooltip_text,
		"Home",
		"Pivot Shift tooltip should update dynamically after rebind.",
	)

	var dock: MolotokDock = MolotokDock.new()
	add_child_autofree(dock)
	dock.set_brush_mode_ui(mirror_mode)
	assert_true(dock._mirror_opts_box.visible, "Mirror options bar should show in MIRROR_PLANE.")
	assert_false(dock._pivot_opts_box.visible, "Pivot options bar should hide in MIRROR_PLANE.")
	assert_true(dock._tool_options_bar.visible, "Contextual options bar should be visible.")

	dock.set_brush_mode_ui(pivot_mode)
	assert_false(dock._mirror_opts_box.visible, "Mirror options bar should hide in PIVOT_SHIFT.")
	assert_true(dock._pivot_opts_box.visible, "Pivot options bar should show in PIVOT_SHIFT.")
	assert_true(dock._tool_options_bar.visible, "Contextual options bar should be visible.")


## Verifies reflected vertices, reversed winding, outward normals, convex colliders, and materials.
func test_mirror_reflected_vertex_math_winding_normals_colliders_and_materials() -> void:
	var root: Node3D = Node3D.new()
	add_child_autofree(root)

	var brush_a: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.WEDGE_RAMP, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	brush_a.name = &"RoomHalfA"
	brush_a.position = Vector3(3.0, 0.0, 0.0)
	root.add_child(brush_a)
	brush_a.rebuild_mesh()

	var custom_mat: StandardMaterial3D = StandardMaterial3D.new()
	custom_mat.albedo_color = Color(0.2, 0.6, 0.9, 1.0)
	brush_a.set_face_material(0, custom_mat)
	brush_a.set_face_material(1, MolotokBrush.TOOL_NODRAW_MATERIAL)
	brush_a.set_face_material(2, MolotokBrush.TOOL_SHADOW_BLOCKER_MATERIAL)
	brush_a.set_face_material(3, MolotokBrush.TOOL_PLAYER_CLIP_MATERIAL)
	brush_a.set_face_uv(0, Vector2(0.5, 0.25), Vector2(0.1, 0.2), 0.25)

	var brush_b: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 1.0, "height": 3.0, "depth": 1.0}
	)
	brush_b.name = &"RoomHalfB"
	brush_b.position = Vector3(5.0, 0.0, 2.0)
	root.add_child(brush_b)
	brush_b.rebuild_mesh()

	var tool: MolotokBrushTool = MolotokBrushTool.new()
	tool.sync_selection([brush_a, brush_b])

	var x_plane: Plane = Plane(Vector3.RIGHT, 0.0)
	assert_true(
		tool.mirror_selected_by_world_plane(x_plane, true, null, null, true),
		"Mirroring multi-brush room half across X=0 should succeed.",
	)

	var mirrored_brushes: Array[MolotokBrush] = tool.get_selected_poly_brushes()
	assert_eq(mirrored_brushes.size(), 2, "Both brushes should produce mirrored duplicates.")
	assert_eq(root.get_child_count(), 4, "Root should contain original + mirrored pair.")

	var mir_a: MolotokBrush = mirrored_brushes[0]
	var mir_b: MolotokBrush = mirrored_brushes[1]

	assert_gt(
		mir_a.global_transform.basis.determinant(),
		0.99,
		"Mirrored brush A must keep a positive-determinant transform (never negative scale).",
	)
	assert_gt(
		mir_b.global_transform.basis.determinant(),
		0.99,
		"Mirrored brush B must keep a positive-determinant transform.",
	)
	assert_almost_eq(mir_a.position.x, -3.0, 0.001, "Mirrored A origin X should reflect to -3.")
	assert_almost_eq(mir_b.position.x, -5.0, 0.001, "Mirrored B origin X should reflect to -5.")

	# Verify exact reflected world vertex coordinates.
	for i: int in range(brush_a.vertices.size()):
		var orig_w: Vector3 = brush_a.global_transform * brush_a.vertices[i]
		var mir_w: Vector3 = mir_a.global_transform * mir_a.vertices[i]
		assert_almost_eq(mir_w.x, -orig_w.x, 0.001, "Reflected vertex X should negate.")
		assert_almost_eq(mir_w.y, orig_w.y, 0.001, "Reflected vertex Y should match.")
		assert_almost_eq(mir_w.z, orig_w.z, 0.001, "Reflected vertex Z should match.")

	# Verify outward-facing normals on mirrored brush A.
	var center_a: Vector3 = Vector3.ZERO
	for v: Vector3 in mir_a.vertices:
		center_a += v
	center_a /= float(mir_a.vertices.size())
	for fi: int in range(mir_a.faces.size()):
		var norm: Vector3 = mir_a.get_face_normal(fi)
		var f_center: Vector3 = mir_a.get_face_center(fi)
		assert_gt(
			norm.dot(f_center - center_a),
			0.0,
			"Mirrored face %d must have outward-facing normal after winding reversal." % fi,
		)

	# Verify preserved materials, tool roles, and planar UVs.
	assert_eq(mir_a.faces[0].get("material"), custom_mat, "Custom face material must be preserved.")
	assert_eq(
		MolotokBrush.get_material_tool_role(mir_a.faces[1].get("material") as Material),
		MolotokBrush.TOOL_ROLE_NODRAW,
		"Nodraw tool role must be preserved.",
	)
	assert_eq(
		MolotokBrush.get_material_tool_role(mir_a.faces[2].get("material") as Material),
		MolotokBrush.TOOL_ROLE_SHADOW_BLOCKER,
		"Shadow blocker tool role must be preserved.",
	)
	assert_eq(
		MolotokBrush.get_material_tool_role(mir_a.faces[3].get("material") as Material),
		MolotokBrush.TOOL_ROLE_PLAYER_CLIP,
		"Player clip tool role must be preserved.",
	)
	assert_eq(
		MolotokGeometryUtils.get_vec2(mir_a.faces[0], "uv_scale", Vector2.ZERO),
		Vector2(0.5, 0.25),
		"Planar UV scale must be preserved on mirrored face.",
	)

	_assert_convex_only_collisions(mir_a, "Mirrored brush A")
	_assert_convex_only_collisions(mir_b, "Mirrored brush B")


## Verifies Flip-in-Place, selected-face mirroring, and quick World/Work-Plane axis mirroring.
func test_mirror_flip_in_place_selected_faces_and_quick_axes() -> void:
	var root: Node3D = Node3D.new()
	add_child_autofree(root)

	var box: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	box.position = Vector3(4.0, 0.0, 0.0)
	root.add_child(box)
	box.rebuild_mesh()

	var tool: MolotokBrushTool = MolotokBrushTool.new()
	tool.sync_selection([box])

	# Flip-in-Place along World X axis.
	assert_true(
		tool.mirror_selected_along_axis(0, false, null, null),
		"Flip-in-Place along X should succeed.",
	)
	assert_eq(root.get_child_count(), 1, "Flip-in-Place must not create a duplicate node.")
	assert_almost_eq(box.position.x, -4.0, 0.001, "Flipped brush origin X should move to -4.")
	assert_gt(
		box.global_transform.basis.determinant(),
		0.99,
		"Flipped brush must keep positive determinant.",
	)
	_assert_convex_only_collisions(box, "Flipped-in-place box")

	# Selected-face mirror (duplicate face across local X=0).
	var initial_face_count: int = box.faces.size()
	tool.select_face(0, false)
	assert_true(
		tool.mirror_selected_by_world_plane(Plane(Vector3.RIGHT, 0.0), true, null, null, false),
		"Selected-face mirror duplicate should succeed.",
	)
	assert_eq(
		box.faces.size(),
		initial_face_count + 1,
		"Duplicating 1 selected mirrored face should append 1 face.",
	)
	await get_tree().process_frame


## Verifies MIRROR_PLANE 2-point drag preview and Escape/cancel cleanup leaves no stray nodes.
func test_mirror_drag_overlay_and_cancel_leaves_no_stray_nodes() -> void:
	var root: Node3D = Node3D.new()
	add_child_autofree(root)

	var box: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	box.position = Vector3(2.0, 0.0, 0.0)
	root.add_child(box)
	box.rebuild_mesh()

	var tool: MolotokBrushTool = MolotokBrushTool.new()
	tool.sync_selection([box])
	tool.set_mode(int(MolotokBrushTool.ToolMode.MIRROR_PLANE))
	tool._mirror_dragging = true
	tool._mirror_start_pt = Vector3(0.0, 0.0, -2.0)
	tool._mirror_end_pt = Vector3(0.0, 0.0, 2.0)
	tool._mirror_plane_normal = Vector3.RIGHT
	tool._redraw_overlay(root)

	var overlay_node: MeshInstance3D = (
		root.get_node_or_null("MolotokBrushOverlay") as MeshInstance3D
	)
	assert_not_null(overlay_node, "Mirror drag should create live 3D overlay node.")
	var imm: ImmediateMesh = overlay_node.mesh as ImmediateMesh
	assert_gt(imm.get_surface_count(), 0, "Mirror overlay should emit plane and wireframe lines.")

	tool.cancel()
	assert_false(tool.is_any_drag_active(), "Cancel must end active mirror drag.")
	assert_eq(
		tool.get_mode(), int(MolotokBrushTool.ToolMode.NONE), "Cancel must exit MIRROR_PLANE."
	)
	assert_null(
		root.get_node_or_null("MolotokBrushOverlay"),
		"Cancel must remove temporary overlay node without leaving stray previews.",
	)
	assert_eq(root.get_child_count(), 1, "Cancelled mirror drag must not duplicate brushes.")
	await get_tree().process_frame


## Verifies PIVOT_SHIFT temporary placement, quick snaps, and explicit Bake Origin invariance.
func test_pivot_shift_temporary_placement_quick_snaps_and_bake_origin() -> void:
	var root: Node3D = Node3D.new()
	add_child_autofree(root)

	var box: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 4.0, "depth": 2.0}
	)
	box.position = Vector3(2.0, 1.0, -1.0)
	root.add_child(box)
	box.rebuild_mesh()

	var orig_pos: Vector3 = box.position
	var orig_world_verts: PackedVector3Array = PackedVector3Array()
	for v: Vector3 in box.vertices:
		orig_world_verts.append(box.global_transform * v)

	var tool: MolotokBrushTool = MolotokBrushTool.new()
	tool.sync_selection([box])
	tool.set_mode(int(MolotokBrushTool.ToolMode.PIVOT_SHIFT))
	assert_true(tool.has_custom_pivot(), "Entering PIVOT_SHIFT should initialize temporary pivot.")

	var origin_snap: Vector3 = tool.snap_pivot_to_origin()
	assert_eq(origin_snap, Vector3.ZERO, "Origin snap should place pivot at (0,0,0).")

	var floor_snap: Vector3 = tool.snap_pivot_to_selection_floor()
	assert_almost_eq(floor_snap.x, 2.0, 0.001, "Floor snap X should match selection center X.")
	assert_almost_eq(floor_snap.y, 1.0, 0.001, "Floor snap Y should match selection min Y.")
	assert_almost_eq(floor_snap.z, -1.0, 0.001, "Floor snap Z should match selection center Z.")

	var center_snap: Vector3 = tool.snap_pivot_to_selection_center()
	assert_almost_eq(center_snap.y, 3.0, 0.001, "Center snap Y should match vertical midpoint.")

	# Moving temporary pivot must NOT mutate brush node origin!
	assert_eq(
		box.position,
		orig_pos,
		"Temporary pivot placement must never mutate brush node origin before explicit Bake.",
	)

	# Explicit Bake Origin moves node origin to pivot while keeping world vertices identical.
	tool.set_custom_pivot(Vector3(0.0, 1.0, 0.0))
	assert_true(
		tool.bake_pivot_to_selected_origins(null),
		"Bake Pivot to Origin should succeed with active temporary pivot.",
	)
	assert_almost_eq(box.position.x, 0.0, 0.001, "Baked origin X should move to pivot X.")
	assert_almost_eq(box.position.y, 1.0, 0.001, "Baked origin Y should move to pivot Y.")
	assert_almost_eq(box.position.z, 0.0, 0.001, "Baked origin Z should move to pivot Z.")
	for i: int in range(box.vertices.size()):
		var baked_w: Vector3 = box.global_transform * box.vertices[i]
		assert_almost_eq(
			baked_w.distance_to(orig_world_verts[i]),
			0.0,
			0.001,
			"Baked vertex %d must keep identical world position." % i,
		)

	tool.reset_custom_pivot()
	assert_false(tool.has_custom_pivot(), "Reset should clear temporary custom pivot.")


## Verifies curved tunnel sweep around off-center pivot + Shift+G repeat descriptor.
func test_pivot_curved_tunnel_sweep_and_shift_g_repeat() -> void:
	var root: Node3D = Node3D.new()
	add_child_autofree(root)

	var tunnel: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 1.0, "height": 3.0, "depth": 2.0}
	)
	tunnel.name = &"TunnelSeg"
	tunnel.position = Vector3(4.0, 0.0, 0.0)
	root.add_child(tunnel)
	tunnel.rebuild_mesh()

	var tool: MolotokBrushTool = MolotokBrushTool.new()
	tool.sync_selection([tunnel])
	tool.set_custom_pivot(Vector3.ZERO)

	var step_rad: float = deg_to_rad(15.0)
	assert_true(
		tool.rotate_selected_around_pivot(Vector3.UP, step_rad, true, null, null),
		"First pivot rotate+duplicate step should succeed.",
	)
	assert_eq(
		tool.get_action_recorder().get_last_action_type(),
		MolotokActionRecorder.ActionType.PIVOT_TRANSFORM,
		"Action recorder should store PIVOT_TRANSFORM descriptor.",
	)

	# Press Shift+G 5 more times to complete a 90-degree curved tunnel sweep (6 new segments).
	for step_idx: int in range(2, 7):
		assert_true(
			tool.repeat_last_action(root, null, null),
			"Shift+G repeat step %d should succeed." % step_idx,
		)
		var cur: MolotokBrush = tool.get_selected_poly_brush()
		var expected_angle: float = step_rad * float(step_idx)
		var expected_pos: Vector3 = Basis(Vector3.UP, expected_angle) * Vector3(4.0, 0.0, 0.0)
		assert_almost_eq(
			cur.position.distance_to(expected_pos),
			0.0,
			0.01,
			"Sweep segment %d should sit uniformly on radius-4 arc." % step_idx,
		)
		assert_gt(
			cur.global_transform.basis.determinant(),
			0.99,
			"Sweep segment %d must keep positive determinant." % step_idx,
		)
		_assert_convex_only_collisions(cur, "Tunnel sweep segment %d" % step_idx)

	assert_eq(root.get_child_count(), 7, "Original + 6 repeated sweep segments should exist.")


## Verifies floor-level vertical scaling around pivot and sub-object pivot transform.
func test_pivot_floor_scaling_and_subobject_pivot_transform() -> void:
	var root: Node3D = Node3D.new()
	add_child_autofree(root)

	var column: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 1.0, "height": 2.0, "depth": 1.0}
	)
	column.position = Vector3(0.0, 0.0, 0.0)
	root.add_child(column)
	column.rebuild_mesh()

	var tool: MolotokBrushTool = MolotokBrushTool.new()
	tool.sync_selection([column])
	tool.snap_pivot_to_selection_floor()

	assert_true(
		tool.scale_selected_around_pivot(Vector3(1.0, 1.5, 1.0), false, null, null),
		"Floor-pivoted vertical scaling should succeed.",
	)
	var bounds: Dictionary = tool.compute_selection_world_bounds()
	var min_p: Vector3 = bounds["min"] as Vector3
	var max_p: Vector3 = bounds["max"] as Vector3
	assert_almost_eq(min_p.y, 0.0, 0.001, "Floor contact Y must remain fixed at 0.0m.")
	assert_almost_eq(max_p.y, 3.0, 0.001, "Top of column should scale from 2.0m to 3.0m.")
	assert_gt(
		column.global_transform.basis.determinant(),
		0.99,
		"Scaled brush must maintain positive-determinant orthonormal basis.",
	)
	_assert_convex_only_collisions(column, "Floor-scaled column")

	# Sub-object vertex scaling around custom pivot.
	tool.select_vertex(0, false)
	var v0_before: Vector3 = column.global_transform * column.vertices[0]
	tool.set_custom_pivot(Vector3.ZERO)
	assert_true(
		tool.scale_selected_around_pivot(Vector3(2.0, 1.0, 1.0), false, null, null),
		"Sub-object vertex pivot scale should succeed.",
	)
	var v0_after: Vector3 = column.global_transform * column.vertices[0]
	assert_almost_eq(
		v0_after.x, v0_before.x * 2.0, 0.001, "Selected vertex X should scale 2x around pivot."
	)


## Verifies MIRROR_BRUSH repeat descriptor and clean no-op guards with empty selection.
func test_mirror_repeat_and_noop_guards() -> void:
	var root: Node3D = Node3D.new()
	add_child_autofree(root)
	var tool: MolotokBrushTool = MolotokBrushTool.new()

	assert_false(
		tool.mirror_selected_along_axis(0, true, null, null),
		"Mirror with no selection must return false cleanly.",
	)
	assert_false(
		tool.rotate_selected_around_pivot(Vector3.UP, deg_to_rad(15.0), true, null, null),
		"Pivot rotate with no selection must return false cleanly.",
	)
	assert_false(
		tool.bake_pivot_to_selected_origins(null),
		"Bake pivot without custom pivot/selection must return false cleanly.",
	)

	var box: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 1.0, "height": 1.0, "depth": 1.0}
	)
	box.position = Vector3(2.0, 0.0, 0.0)
	root.add_child(box)
	box.rebuild_mesh()
	tool.sync_selection([box])

	assert_true(
		tool.mirror_selected_by_world_plane(Plane(Vector3.RIGHT, 0.0), true, null, null, true),
		"Initial mirror should succeed and record MIRROR_BRUSH.",
	)
	assert_eq(
		tool.get_action_recorder().get_last_action_type(),
		MolotokActionRecorder.ActionType.MIRROR_BRUSH,
		"Action recorder should store MIRROR_BRUSH.",
	)
	assert_true(
		tool.repeat_last_action(root, null, null),
		"Shift+G repeat of MIRROR_BRUSH should succeed.",
	)
	assert_eq(root.get_child_count(), 3, "Original + mirrored + repeated mirror should exist.")


## Asserts that [param brush] uses strictly convex Jolt-compatible collision shapes.
func _assert_convex_only_collisions(brush: MolotokBrush, label: String) -> void:
	var convex_count: int = 0
	for child: Node in brush.get_children():
		if child is CollisionShape3D:
			var cs: CollisionShape3D = child as CollisionShape3D
			assert_false(
				cs.shape is ConcavePolygonShape3D,
				"%s must never generate ConcavePolygonShape3D." % label,
			)
			if cs.shape is ConvexPolygonShape3D:
				convex_count += 1
	assert_gt(convex_count, 0, "%s must have at least one ConvexPolygonShape3D." % label)
