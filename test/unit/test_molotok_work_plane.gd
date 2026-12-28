## Unit tests for Molotok shifted work plane math, shortcuts, face picker, tools, and gizmo.
class_name TestMolotokWorkPlane
extends GutTest


## Verifies work-plane round-trips, plane-space snapping, and exact identity equivalence.
func test_grid_math_work_plane_transforms_and_identity_equivalence() -> void:
	assert_true(
		MolotokGridMath.is_identity_work_plane(Transform3D.IDENTITY),
		"Transform3D.IDENTITY should be detected as identity work plane.",
	)
	var shifted_basis: Basis = (
		Basis(Vector3.UP, deg_to_rad(30.0)) * Basis(Vector3.RIGHT, deg_to_rad(15.0))
	)
	var work_plane: Transform3D = Transform3D(
		shifted_basis.orthonormalized(), Vector3(2.0, 1.5, -3.0)
	)
	assert_false(
		MolotokGridMath.is_identity_work_plane(work_plane),
		"Rotated/translated plane must not be treated as identity.",
	)

	var sample_world: Vector3 = Vector3(4.13, 2.87, -1.42)
	assert_eq(
		MolotokGridMath.world_to_work_plane(sample_world, Transform3D.IDENTITY),
		sample_world,
		"Identity world_to_work_plane must return input unchanged.",
	)
	assert_eq(
		MolotokGridMath.work_plane_to_world(sample_world, Transform3D.IDENTITY),
		sample_world,
		"Identity work_plane_to_world must return input unchanged.",
	)
	assert_eq(
		MolotokGridMath.snap_vector3_on_plane(sample_world, 0.25, Transform3D.IDENTITY, true),
		MolotokGridMath.snap_vector3(sample_world, 0.25, true),
		"Identity snap_vector3_on_plane must match snap_vector3 bit-for-bit.",
	)
	assert_eq(
		MolotokGridMath.snap_delta_on_plane(sample_world, 0.5, Transform3D.IDENTITY, true),
		MolotokGridMath.snap_vector3(sample_world, 0.5, true),
		"Identity snap_delta_on_plane must match snap_vector3 bit-for-bit.",
	)

	var local_pt: Vector3 = MolotokGridMath.world_to_work_plane(sample_world, work_plane)
	var round_trip: Vector3 = MolotokGridMath.work_plane_to_world(local_pt, work_plane)
	assert_almost_eq(round_trip.x, sample_world.x, 0.0001, "Round-trip X should match.")
	assert_almost_eq(round_trip.y, sample_world.y, 0.0001, "Round-trip Y should match.")
	assert_almost_eq(round_trip.z, sample_world.z, 0.0001, "Round-trip Z should match.")

	var raw_local: Vector3 = Vector3(1.13, 0.37, -0.62)
	var raw_world: Vector3 = MolotokGridMath.work_plane_to_world(raw_local, work_plane)
	var snapped_world: Vector3 = MolotokGridMath.snap_vector3_on_plane(
		raw_world, 0.25, work_plane, true
	)
	var snapped_local: Vector3 = MolotokGridMath.world_to_work_plane(snapped_world, work_plane)
	assert_almost_eq(snapped_local.x, 1.25, 0.0001, "Plane-local X should snap to 1.25.")
	assert_almost_eq(snapped_local.y, 0.25, 0.0001, "Plane-local Y should snap to 0.25.")
	assert_almost_eq(snapped_local.z, -0.5, 0.0001, "Plane-local Z should snap to -0.5.")

	var delta_local: Vector3 = Vector3(0.62, -0.11, 1.38)
	var delta_world: Vector3 = work_plane.basis * delta_local
	var snapped_dw: Vector3 = MolotokGridMath.snap_delta_on_plane(
		delta_world, 0.5, work_plane, true
	)
	var snapped_dl: Vector3 = work_plane.basis.inverse() * snapped_dw
	assert_almost_eq(snapped_dl.x, 0.5, 0.0001, "Delta X should snap to 0.5 in plane space.")
	assert_almost_eq(snapped_dl.y, 0.0, 0.0001, "Delta Y should snap to 0.0 in plane space.")
	assert_almost_eq(snapped_dl.z, 1.5, 0.0001, "Delta Z should snap to 1.5 in plane space.")


## Verifies orthonormal right-handed work-plane construction from flat, angled, and sloped faces.
func test_grid_math_build_work_plane_from_face() -> void:
	var flat_xf: Transform3D = MolotokGridMath.build_work_plane_from_face(
		Vector3(1.0, 2.0, 3.0), Vector3.UP
	)
	assert_eq(flat_xf.origin, Vector3(1.0, 2.0, 3.0), "Origin should match hit_pos.")
	assert_almost_eq(flat_xf.basis.determinant(), 1.0, 0.0001, "Basis must be right-handed.")
	assert_almost_eq(flat_xf.basis.y.dot(Vector3.UP), 1.0, 0.0001, "+Y should align to UP.")

	var wall_n: Vector3 = Vector3(sin(deg_to_rad(30.0)), 0.0, cos(deg_to_rad(30.0))).normalized()
	var wall_xf: Transform3D = MolotokGridMath.build_work_plane_from_face(Vector3.ZERO, wall_n)
	assert_almost_eq(wall_xf.basis.determinant(), 1.0, 0.0001, "Wall plane must be right-handed.")
	assert_almost_eq(wall_xf.basis.y.dot(wall_n), 1.0, 0.0001, "+Y must match 30-deg wall normal.")
	assert_almost_eq(wall_xf.basis.x.y, 0.0, 0.0001, "Wall plane +X should remain horizontal.")

	var roof_n: Vector3 = Vector3(0.0, cos(deg_to_rad(45.0)), sin(deg_to_rad(45.0))).normalized()
	var roof_xf: Transform3D = MolotokGridMath.build_work_plane_from_face(
		Vector3(0.0, 4.0, 0.0), roof_n
	)
	assert_almost_eq(roof_xf.basis.determinant(), 1.0, 0.0001, "Roof plane must be right-handed.")
	assert_almost_eq(roof_xf.basis.y.dot(roof_n), 1.0, 0.0001, "+Y must match 45-deg roof normal.")

	var ref_dir: Vector3 = Vector3(cos(deg_to_rad(30.0)), 0.0, sin(deg_to_rad(30.0))).normalized()
	var ref_xf: Transform3D = MolotokGridMath.build_work_plane_from_face(
		Vector3.ZERO, Vector3.UP, ref_dir
	)
	assert_almost_eq(
		ref_xf.basis.x.dot(ref_dir), 1.0, 0.0001, "Explicit ref_axis should align plane +X."
	)


## Verifies edge-aligned wall pose on arbitrary Transform3D and identity bit-for-bit parity.
func test_grid_math_wall_pose_on_plane_and_identity_equivalence() -> void:
	var p0: Vector3 = Vector3(1.0, 0.0, 2.0)
	var p1: Vector3 = Vector3(4.0, 0.0, 2.1)
	var base_pose: Dictionary = MolotokGridMath.compute_edge_aligned_wall_pose(
		p0, p1, 0.25, 0.5, 90.0
	)
	var id_pose: Dictionary = MolotokGridMath.compute_edge_aligned_wall_pose_on_plane(
		p0, p1, 0.25, 0.5, Transform3D.IDENTITY, 90.0
	)
	assert_eq(id_pose["width"], base_pose["width"], "Identity width must match.")
	assert_eq(id_pose["center"], base_pose["center"], "Identity center must match.")
	assert_eq(id_pose["yaw"], base_pose["yaw"], "Identity yaw must match.")
	assert_eq(id_pose["end_pt"], base_pose["end_pt"], "Identity end_pt must match.")

	var wp: Transform3D = Transform3D(
		Basis(Vector3.UP, deg_to_rad(30.0)) * Basis(Vector3.RIGHT, deg_to_rad(20.0)),
		Vector3(3.0, 1.0, -2.0),
	)
	var start_w: Vector3 = wp * Vector3(0.0, 0.0, 0.0)
	var end_w: Vector3 = wp * Vector3(2.5, 0.0, 0.05)
	var pose: Dictionary = MolotokGridMath.compute_edge_aligned_wall_pose_on_plane(
		start_w, end_w, 0.5, 0.5, wp, 90.0
	)
	var raw_w: Variant = pose.get("width", 0.0)
	var raw_basis: Variant = pose.get("basis", Basis.IDENTITY)
	var raw_center: Variant = pose.get("center", Vector3.ZERO)
	assert_almost_eq(raw_w as float, 2.5, 0.0001, "Snapped wall width on plane should be 2.5m.")
	var b: Basis = raw_basis as Basis
	assert_almost_eq(
		b.y.dot(wp.basis.y.normalized()),
		1.0,
		0.0001,
		"Wall basis +Y should align with work plane normal.",
	)
	var local_center: Vector3 = MolotokGridMath.world_to_work_plane(raw_center as Vector3, wp)
	assert_almost_eq(local_center.x, 1.25, 0.0001, "Wall local center X should be 1.25m.")
	assert_almost_eq(local_center.y, 0.0, 0.0001, "Wall local center Y should sit on plane.")
	assert_almost_eq(local_center.z, 0.25, 0.0001, "Wall local center Z should offset half depth.")


## Verifies pick_work_plane (Shift+Q) and reset_work_plane (Alt+Shift+Q) registration and config.
func test_shortcuts_work_plane_pick_and_reset_persistence() -> void:
	var shortcuts: MolotokShortcuts = MolotokShortcuts.new()
	assert_has(
		MolotokShortcuts.ACTION_ORDER,
		&"pick_work_plane",
		"ACTION_ORDER must include pick_work_plane.",
	)
	assert_has(
		MolotokShortcuts.ACTION_ORDER,
		&"reset_work_plane",
		"ACTION_ORDER must include reset_work_plane.",
	)
	assert_eq(shortcuts.format_shortcut(&"pick_work_plane"), "Shift+Q")
	assert_eq(shortcuts.format_shortcut(&"reset_work_plane"), "Shift+Alt+Q")

	var shift_q: InputEventKey = InputEventKey.new()
	shift_q.pressed = true
	shift_q.keycode = KEY_Q
	shift_q.shift_pressed = true
	assert_true(
		shortcuts.matches_event(&"pick_work_plane", shift_q),
		"Shift+Q should match pick_work_plane.",
	)
	assert_false(
		shortcuts.matches_event(&"reset_work_plane", shift_q),
		"Shift+Q must not match reset_work_plane.",
	)

	var alt_shift_q: InputEventKey = InputEventKey.new()
	alt_shift_q.pressed = true
	alt_shift_q.keycode = KEY_Q
	alt_shift_q.shift_pressed = true
	alt_shift_q.alt_pressed = true
	assert_true(
		shortcuts.matches_event(&"reset_work_plane", alt_shift_q),
		"Alt+Shift+Q should match reset_work_plane.",
	)
	assert_false(
		shortcuts.matches_event(&"pick_work_plane", alt_shift_q),
		"Alt+Shift+Q must not match pick_work_plane.",
	)

	var cfg_path: String = "user://test_molotok_work_plane_shortcuts.cfg"
	shortcuts.set_binding(&"pick_work_plane", int(KEY_W), false, true, false)
	shortcuts.set_binding(&"reset_work_plane", int(KEY_W), false, true, true)
	assert_eq(shortcuts.save_to_config(cfg_path), OK, "Saving shortcuts should succeed.")

	var reloaded: MolotokShortcuts = MolotokShortcuts.new()
	assert_eq(reloaded.load_from_config(cfg_path), OK, "Loading shortcuts should succeed.")
	assert_eq(reloaded.format_shortcut(&"pick_work_plane"), "Shift+W")
	assert_eq(reloaded.format_shortcut(&"reset_work_plane"), "Shift+Alt+W")

	var dialog: AcceptDialog = shortcuts.build_shortcuts_dialog(Callable())
	var labels: Array[String] = []
	_collect_label_texts(dialog, labels)
	assert_has(labels, "Pick Work Plane", "Shortcuts dialog must show Pick Work Plane.")
	assert_has(labels, "Reset Work Plane", "Shortcuts dialog must show Reset Work Plane.")
	dialog.free()


## Verifies face-pick hover, Escape/RMB cancel, Enter/LMB commit, and non-serialized 3D gizmo.
func test_brush_tool_face_pick_commit_and_cancel_with_gizmo() -> void:
	var root: Node3D = Node3D.new()
	add_child(root)

	var cam: Camera3D = Camera3D.new()
	cam.position = Vector3(0.0, 0.5, 6.0)
	root.add_child(cam)
	cam.look_at(Vector3(0.0, 0.5, 0.0), Vector3.UP)

	var brush: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	brush.position = Vector3(0.0, 0.0, 0.0)
	brush.rotation_degrees = Vector3(0.0, 30.0, 0.0)
	root.add_child(brush)
	brush.rebuild_mesh()

	var tool: MolotokBrushTool = MolotokBrushTool.new()
	var picked_planes: Array[Transform3D] = []
	var cancel_count: Array[int] = [0]
	tool.work_plane_picked.connect(func(xf: Transform3D) -> void: picked_planes.append(xf))
	tool.work_plane_pick_cancelled.connect(func() -> void: cancel_count[0] += 1)

	tool.set_mode(int(MolotokBrushTool.ToolMode.WALL))
	tool.begin_pick_work_plane()
	assert_eq(
		tool.get_mode(),
		int(MolotokBrushTool.ToolMode.PICK_WORK_PLANE),
		"begin_pick_work_plane should enter PICK_WORK_PLANE mode.",
	)

	var screen_pt: Vector2 = cam.unproject_position(Vector3(0.0, 0.5, 0.0))
	var motion: InputEventMouseMotion = InputEventMouseMotion.new()
	motion.position = screen_pt
	tool.handle_3d_input(cam, motion, root, null, null)

	var esc_ev: InputEventKey = InputEventKey.new()
	esc_ev.pressed = true
	esc_ev.keycode = KEY_ESCAPE
	tool.handle_3d_input(cam, esc_ev, root, null, null)
	assert_eq(
		tool.get_mode(),
		int(MolotokBrushTool.ToolMode.WALL),
		"Escape should restore previous tool mode.",
	)
	assert_eq(
		tool.get_work_plane(),
		Transform3D.IDENTITY,
		"Escape cancel must leave active work plane unchanged.",
	)
	assert_eq(cancel_count[0], 1, "Escape should emit work_plane_pick_cancelled.")

	tool.begin_pick_work_plane()
	tool.handle_3d_input(cam, motion, root, null, null)
	var rmb_ev: InputEventMouseButton = InputEventMouseButton.new()
	rmb_ev.pressed = true
	rmb_ev.button_index = MOUSE_BUTTON_RIGHT
	rmb_ev.position = screen_pt
	tool.handle_3d_input(cam, rmb_ev, root, null, null)
	assert_eq(
		tool.get_work_plane(),
		Transform3D.IDENTITY,
		"Right-click cancel must leave active work plane unchanged.",
	)
	assert_eq(cancel_count[0], 2, "Right-click should emit work_plane_pick_cancelled.")

	tool.begin_pick_work_plane()
	tool.handle_3d_input(cam, motion, root, null, null)
	var enter_ev: InputEventKey = InputEventKey.new()
	enter_ev.pressed = true
	enter_ev.keycode = KEY_ENTER
	tool.handle_3d_input(cam, enter_ev, root, null, null)
	assert_eq(picked_planes.size(), 1, "Enter should commit hovered face as work plane.")
	assert_false(
		MolotokGridMath.is_identity_work_plane(tool.get_work_plane()),
		"Committed 30-deg face work plane must not be identity.",
	)
	var expected_n: Vector3 = Vector3(sin(deg_to_rad(30.0)), 0.0, cos(deg_to_rad(30.0)))
	assert_almost_eq(
		tool.get_work_plane().basis.y.dot(expected_n),
		1.0,
		0.01,
		"Committed plane +Y should match 30-deg brush face normal.",
	)

	var gizmo_node: Node = root.get_node_or_null("MolotokWorkPlaneOverlay")
	assert_not_null(gizmo_node, "3D work-plane gizmo node should exist when plane is active.")
	if is_instance_valid(gizmo_node):
		assert_null(gizmo_node.owner, "Temporary work-plane gizmo must not be owned for .tscn.")

	tool.set_work_plane(Transform3D.IDENTITY)
	tool.refresh_work_plane_overlay(root)
	assert_null(
		root.get_node_or_null("MolotokWorkPlaneOverlay"),
		"Resetting work plane to identity must remove the 3D gizmo node.",
	)

	tool.cleanup()
	remove_child(root)
	root.free()
	await get_tree().process_frame


## Verifies primitive creation, drag planes, and clip planes respect shifted work plane.
func test_brush_tool_create_and_drag_planes_on_work_plane() -> void:
	var root: Node3D = Node3D.new()
	add_child(root)

	var cam: Camera3D = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	cam.position = Vector3(0.0, 5.0, 5.0)
	root.add_child(cam)
	cam.look_at(Vector3.ZERO, Vector3.UP)

	var wp: Transform3D = Transform3D(
		Basis(Vector3.UP, deg_to_rad(30.0)) * Basis(Vector3.RIGHT, deg_to_rad(25.0)),
		Vector3(1.0, 2.0, -1.0),
	)
	var tool: MolotokBrushTool = MolotokBrushTool.new()
	tool.set_grid_step(0.5)
	tool.set_work_plane(wp)

	var drag_plane: Plane = tool._compute_drag_plane(cam, wp.origin)
	assert_almost_eq(
		drag_plane.normal.dot(wp.basis.y.normalized()),
		1.0,
		0.0001,
		"Vertex/edge drag plane normal should align with shifted work plane.",
	)
	var clip_plane: Plane = tool._compute_clip_work_plane(cam)
	assert_almost_eq(
		clip_plane.normal.dot(wp.basis.y.normalized()),
		1.0,
		0.0001,
		"Clip work plane normal should align with shifted work plane.",
	)

	tool.set_mode(int(MolotokBrushTool.ToolMode.BOX))
	tool._create_start_pt = wp * Vector3(0.0, 0.0, 0.0)
	tool._create_end_pt = wp * Vector3(2.0, 0.0, 1.5)
	var box_spec: Dictionary = tool._compute_create_spec()
	assert_true(box_spec["valid"] as bool, "Box spec on shifted plane should be valid.")
	var box_basis: Basis = box_spec["basis"] as Basis
	assert_almost_eq(
		box_basis.y.dot(wp.basis.y.normalized()),
		1.0,
		0.0001,
		"Box basis +Y should align with shifted work plane.",
	)
	tool._finish_create_drag(root, null, null)
	var created_box: MolotokBrush = tool._selected_poly_brush
	assert_not_null(created_box, "Created box brush should be spawned.")
	if is_instance_valid(created_box):
		assert_almost_eq(
			created_box.basis.y.dot(wp.basis.y.normalized()),
			1.0,
			0.0001,
			"Spawned box brush must be oriented to the shifted work plane.",
		)

	tool.set_mode(int(MolotokBrushTool.ToolMode.WALL))
	tool._create_start_pt = wp * Vector3(0.0, 0.0, 0.0)
	tool._create_end_pt = wp * Vector3(3.0, 0.0, 0.0)
	var wall_spec: Dictionary = tool._compute_create_spec()
	assert_true(wall_spec["valid"] as bool, "Wall spec on shifted plane should be valid.")
	var wall_basis: Basis = wall_spec["basis"] as Basis
	assert_almost_eq(
		wall_basis.y.dot(wp.basis.y.normalized()),
		1.0,
		0.0001,
		"Wall basis +Y should align with shifted work plane.",
	)

	tool.cleanup()
	remove_child(root)
	root.free()


## Verifies MolotokPlacer and MolotokPipeTool intersect and snap on the active shifted work plane.
func test_placer_and_pipe_tool_work_plane_snapping() -> void:
	var root: Node3D = Node3D.new()
	add_child(root)

	var wp: Transform3D = Transform3D(
		Basis(Vector3.UP, deg_to_rad(30.0)) * Basis(Vector3.RIGHT, deg_to_rad(20.0)),
		Vector3(2.0, 1.0, -1.0),
	)
	var cam: Camera3D = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	cam.position = wp * Vector3(1.13, 5.0, -0.62)
	root.add_child(cam)
	cam.look_at(wp * Vector3(1.13, 0.0, -0.62), wp.basis.z)

	var placer: MolotokPlacer = MolotokPlacer.new()
	placer.set_grid_step(0.5)
	placer.set_work_plane(wp)
	assert_eq(placer.get_work_plane(), wp, "Placer should store active work plane.")

	var target_screen: Vector2 = cam.unproject_position(wp * Vector3(1.13, 0.0, -0.62))
	placer._update_ghost_from_cursor(cam, target_screen)
	var placer_local: Vector3 = MolotokGridMath.world_to_work_plane(placer._last_snapped_pos, wp)
	assert_almost_eq(placer_local.x, 1.0, 0.01, "Placer X should snap to 1.0 in plane space.")
	assert_almost_eq(placer_local.y, 0.0, 0.01, "Placer Y should lie on work plane.")
	assert_almost_eq(placer_local.z, -0.5, 0.01, "Placer Z should snap to -0.5 in plane space.")

	var pipe_tool: MolotokPipeTool = MolotokPipeTool.new()
	pipe_tool.set_grid_step(0.5)
	pipe_tool.set_work_plane(wp)
	assert_eq(pipe_tool.get_work_plane(), wp, "PipeTool should store active work plane.")

	var resolved: Dictionary = pipe_tool._resolve_cursor_point(
		cam, target_screen, root, null, pipe_tool._get_active_ref_point(), true
	)
	assert_true(resolved["hit"] as bool, "Pipe cursor resolve should hit shifted work plane.")
	var pipe_local: Vector3 = MolotokGridMath.world_to_work_plane(resolved["point"] as Vector3, wp)
	assert_almost_eq(pipe_local.x, 1.0, 0.01, "Pipe X should snap to 1.0 in plane space.")
	assert_almost_eq(pipe_local.y, 0.0, 0.01, "Pipe Y should lie on work plane.")
	assert_almost_eq(pipe_local.z, -0.5, 0.01, "Pipe Z should snap to -0.5 in plane space.")

	placer.cancel()
	pipe_tool.cleanup()
	remove_child(root)
	root.free()


## Verifies Pick Work Plane rail button highlight, live tooltip rebind, and toggle signal.
func test_tool_rail_pick_work_plane_button_highlight_and_tooltip() -> void:
	var rail: MolotokToolRail = MolotokToolRail.new()
	add_child(rail)

	var pick_mode: int = int(MolotokBrushTool.ToolMode.PICK_WORK_PLANE)
	assert_has(
		rail._buttons_by_mode,
		pick_mode,
		"MolotokToolRail must include a Pick Work Plane button.",
	)
	var pick_btn: Button = rail._buttons_by_mode[pick_mode]
	assert_not_null(pick_btn, "Pick Work Plane button should be instantiated.")
	assert_true(pick_btn.toggle_mode, "Pick Work Plane button must be a toggle button.")
	assert_eq(
		pick_btn.icon,
		MolotokToolRail.ICON_WORK_PLANE,
		"Pick Work Plane button must use work_plane.svg icon.",
	)

	var shortcuts: MolotokShortcuts = MolotokShortcuts.new()
	rail.update_shortcut_tooltips(shortcuts)
	assert_eq(
		pick_btn.tooltip_text,
		"Pick Work Plane (Shift+Q)",
		"Initial tooltip should include default Shift+Q binding.",
	)

	shortcuts.set_binding(&"pick_work_plane", int(KEY_E), false, true, false)
	rail.update_shortcut_tooltips(shortcuts)
	assert_eq(
		pick_btn.tooltip_text,
		"Pick Work Plane (Shift+E)",
		"Rebinding pick_work_plane must immediately update the rail button tooltip.",
	)

	rail.set_active_mode(pick_mode)
	assert_true(pick_btn.button_pressed, "PICK_WORK_PLANE mode must press the rail button.")
	assert_eq(
		pick_btn.modulate,
		MolotokToolRail.ACTIVE_MODULATE,
		"PICK_WORK_PLANE mode must highlight the rail button.",
	)

	rail.set_active_mode(int(MolotokBrushTool.ToolMode.WALL))
	assert_false(pick_btn.button_pressed, "Switching mode must unpress Pick Work Plane button.")
	assert_eq(
		pick_btn.modulate,
		MolotokToolRail.IDLE_MODULATE,
		"Switching mode must restore idle tint on Pick Work Plane button.",
	)

	var pick_requests: Array[int] = [0]
	var tool_modes: Array[int] = []
	rail.pick_work_plane_requested.connect(func() -> void: pick_requests[0] += 1)
	rail.tool_selected.connect(func(mode: int) -> void: tool_modes.append(mode))
	pick_btn.button_pressed = true
	assert_eq(
		pick_requests[0],
		1,
		"Clicking Pick Work Plane rail button must emit pick_work_plane_requested.",
	)
	assert_true(
		tool_modes.is_empty(),
		"Clicking Pick Work Plane rail button should not emit generic tool_selected.",
	)

	remove_child(rail)
	rail.free()


## Verifies dock persistent Work Plane badge survives list refreshes, Reset/Cancel UI, and tooltips.
func test_dock_work_plane_badge_reset_hint_and_tooltip() -> void:
	var dock: MolotokDock = MolotokDock.new()
	dock.visible = false
	add_child(dock)

	assert_not_null(dock._work_plane_badge, "Dock must create persistent Work Plane badge.")
	assert_not_null(dock._reset_work_plane_btn, "Dock must create Reset Plane button.")
	assert_eq(dock._work_plane_badge.text, "Plane: World", "Default badge must show Plane: World.")
	assert_eq(
		dock._work_plane_badge.modulate,
		MolotokDock.WORK_PLANE_WORLD_MODULATE,
		"Default badge must use dimmed World tint.",
	)
	assert_true(
		dock._reset_work_plane_btn.disabled,
		"Reset Plane button must be disabled when on World Grid.",
	)

	var shortcuts: MolotokShortcuts = MolotokShortcuts.new()
	dock.update_shortcut_tooltips(shortcuts)
	assert_eq(
		dock._reset_work_plane_btn.tooltip_text,
		"Reset Work Plane to World Grid (Shift+Alt+Q)",
		"Reset Plane tooltip must include default reset_work_plane binding.",
	)
	shortcuts.set_binding(&"reset_work_plane", int(KEY_R), false, true, true)
	dock.update_shortcut_tooltips(shortcuts)
	assert_eq(
		dock._reset_work_plane_btn.tooltip_text,
		"Reset Work Plane to World Grid (Shift+Alt+R)",
		"Rebinding reset_work_plane must immediately update Reset Plane tooltip.",
	)

	dock.set_brush_mode_ui(int(MolotokBrushTool.ToolMode.PICK_WORK_PLANE))
	assert_true(
		dock._tool_options_bar.visible,
		"Contextual tool options bar must be visible during PICK_WORK_PLANE.",
	)
	assert_true(
		dock._work_plane_opts_box.visible,
		"Contextual Pick Work Plane hint row must be visible during PICK_WORK_PLANE.",
	)

	var cancel_clicks: Array[int] = [0]
	dock.cancel_work_plane_pick_requested.connect(func() -> void: cancel_clicks[0] += 1)
	dock._cancel_work_plane_btn.pressed.emit()
	assert_eq(cancel_clicks[0], 1, "Cancel button must emit cancel_work_plane_pick_requested.")

	dock.set_brush_mode_ui(int(MolotokBrushTool.ToolMode.NONE))
	assert_false(
		dock._work_plane_opts_box.visible,
		"Pick Work Plane hint row must hide when leaving PICK_WORK_PLANE mode.",
	)

	var shifted_wp: Transform3D = Transform3D(
		Basis(Vector3.UP, deg_to_rad(30.0)) * Basis(Vector3.RIGHT, deg_to_rad(20.0)),
		Vector3(1.0, 2.0, -3.0),
	)
	dock.set_work_plane_ui(shifted_wp)
	assert_eq(
		dock._work_plane_badge.text,
		"Plane: Shifted",
		"Shifted work plane must update badge to Plane: Shifted.",
	)
	assert_eq(
		dock._work_plane_badge.modulate,
		MolotokDock.WORK_PLANE_SHIFTED_MODULATE,
		"Shifted work plane must highlight the dock badge.",
	)
	assert_false(
		dock._reset_work_plane_btn.disabled,
		"Shifted work plane must enable Reset Plane button.",
	)

	dock._populate_asset_list()
	assert_eq(
		dock._work_plane_badge.text,
		"Plane: Shifted",
		"Filtering/populating asset list must not overwrite the persistent Work Plane badge.",
	)
	assert_false(
		dock._reset_work_plane_btn.disabled,
		"Filtering/populating asset list must keep Reset Plane button enabled.",
	)

	var reset_clicks: Array[int] = [0]
	dock.reset_work_plane_requested.connect(func() -> void: reset_clicks[0] += 1)
	dock._reset_work_plane_btn.pressed.emit()
	assert_eq(reset_clicks[0], 1, "Reset Plane button must emit reset_work_plane_requested.")

	dock.set_work_plane_ui(Transform3D.IDENTITY)
	assert_eq(
		dock._work_plane_badge.text,
		"Plane: World",
		"Resetting to identity must restore Plane: World badge.",
	)
	assert_true(
		dock._reset_work_plane_btn.disabled,
		"Resetting to identity must disable Reset Plane button.",
	)

	remove_child(dock)
	dock.free()


## Recursively collects text from all Label descendants of [param node].
func _collect_label_texts(node: Node, out_texts: Array[String]) -> void:
	if node is Label:
		out_texts.append((node as Label).text)
	for child: Node in node.get_children():
		_collect_label_texts(child, out_texts)
