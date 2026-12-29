## Unit tests for Molotok face UV controls, Fit-to-Face, and World Space UV Peel.
class_name TestMolotokFaceUV
extends GutTest


## Evaluates the planar UV coordinate of local point [param pt] on [param brush] face [param f_idx].
func _eval_face_uv(brush: MolotokBrush, f_idx: int, pt: Vector3) -> Vector2:
	var norm: Vector3 = brush.get_face_normal(f_idx)
	var axes: Array[Vector3] = MolotokGeometryUtils.compute_face_axes(norm)
	var f_dict: Dictionary = brush.faces[f_idx]
	var uv_scale: Vector2 = MolotokGeometryUtils.get_vec2(f_dict, "uv_scale", Vector2.ONE)
	var uv_offset: Vector2 = MolotokGeometryUtils.get_vec2(f_dict, "uv_offset", Vector2.ZERO)
	var uv_rot: float = MolotokGeometryUtils.get_float(f_dict, "uv_rotation", 0.0)
	var uv: Vector2 = Vector2(pt.dot(axes[0]), pt.dot(axes[1]))
	if absf(uv_rot) > 1e-6:
		uv = uv.rotated(uv_rot)
	return uv * uv_scale + uv_offset


## Collects an ordered connected chain of face indices from [param candidates].
func _order_connected_strip(
	brush: MolotokBrush, candidates: Array[int], start_idx: int
) -> Array[int]:
	var ordered: Array[int] = [start_idx]
	var used: Dictionary[int, bool] = {start_idx: true}
	while true:
		var tail: int = ordered[ordered.size() - 1]
		var found_next: int = -1
		for cand: int in candidates:
			if used.has(cand):
				continue
			var shared: Dictionary = brush._find_shared_face_edge(brush, tail, cand)
			if bool(shared.get("found", false)):
				found_next = cand
				break
		if found_next < 0:
			break
		ordered.append(found_next)
		used[found_next] = true
	return ordered


## Verifies UV scale zero-clamping, get_face_uv, and strict 5-key face dictionary schema.
func test_uv_scale_sanitization_and_schema_preservation() -> void:
	var clamped_zero: Vector2 = MolotokBrush.sanitize_uv_scale(Vector2.ZERO)
	assert_almost_eq(
		clamped_zero.x, MolotokBrush.MIN_UV_SCALE, 1e-6, "Zero X scale should clamp positive."
	)
	assert_almost_eq(
		clamped_zero.y, MolotokBrush.MIN_UV_SCALE, 1e-6, "Zero Y scale should clamp positive."
	)

	var clamped_neg: Vector2 = MolotokBrush.sanitize_uv_scale(Vector2(-0.0001, 0.0002))
	assert_almost_eq(
		clamped_neg.x, -MolotokBrush.MIN_UV_SCALE, 1e-6, "Near-zero negative X preserves sign."
	)
	assert_almost_eq(
		clamped_neg.y, MolotokBrush.MIN_UV_SCALE, 1e-6, "Near-zero positive Y preserves sign."
	)

	var brush: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	assert_true(
		brush.set_face_uv(0, Vector2(0.0, -0.00001), Vector2(0.25, -0.5), 0.5),
		"set_face_uv should succeed while clamping near-zero scale."
	)
	var uv_data: Dictionary = brush.get_face_uv(0)
	assert_almost_eq(
		(uv_data["uv_scale"] as Vector2).x,
		MolotokBrush.MIN_UV_SCALE,
		1e-6,
		"Stored uv_scale.x must never be zero."
	)
	assert_almost_eq(
		(uv_data["uv_scale"] as Vector2).y,
		-MolotokBrush.MIN_UV_SCALE,
		1e-6,
		"Stored uv_scale.y must clamp away from zero preserving sign."
	)
	assert_eq(uv_data["uv_offset"], Vector2(0.25, -0.5), "Stored uv_offset should match.")
	assert_almost_eq(float(uv_data["uv_rotation"]), 0.5, 1e-6, "Stored uv_rotation should match.")
	assert_true(brush.get_face_uv(-1).is_empty(), "Invalid negative index returns empty dict.")
	assert_true(brush.get_face_uv(999).is_empty(), "Out-of-bounds index returns empty dict.")

	var f0: Dictionary = brush.faces[0]
	var expected_keys: Array[String] = [
		"indices", "material", "uv_scale", "uv_offset", "uv_rotation"
	]
	assert_eq(f0.keys().size(), expected_keys.size(), "Face dictionary must keep exactly 5 keys.")
	for k: String in expected_keys:
		assert_true(f0.has(k), "Face dictionary must contain key '%s'." % k)
	brush.free()


## Verifies fit_face_uv maps rectangular and rotated faces cleanly across [0, 1] on U and V.
func test_fit_face_uv_rectangular_and_rotated() -> void:
	var brush: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 4.0, "height": 2.5, "depth": 3.0}
	)
	var front_idx: int = -1
	for i: int in range(brush.faces.size()):
		if brush.get_face_normal(i).dot(Vector3.BACK) > 0.99:
			front_idx = i
			break
	assert_gte(front_idx, 0, "Box should have a +Z front face.")

	assert_true(brush.fit_face_uv(front_idx), "fit_face_uv should succeed on front face.")
	var poly: PackedVector3Array = brush.get_face_polygon(front_idx)
	var min_u: float = INF
	var max_u: float = -INF
	var min_v: float = INF
	var max_v: float = -INF
	for pt: Vector3 in poly:
		var uv: Vector2 = _eval_face_uv(brush, front_idx, pt)
		min_u = minf(min_u, uv.x)
		max_u = maxf(max_u, uv.x)
		min_v = minf(min_v, uv.y)
		max_v = maxf(max_v, uv.y)
	assert_almost_eq(min_u, 0.0, 0.001, "Fitted face min U should be 0.0.")
	assert_almost_eq(max_u, 1.0, 0.001, "Fitted face max U should be 1.0.")
	assert_almost_eq(min_v, 0.0, 0.001, "Fitted face min V should be 0.0.")
	assert_almost_eq(max_v, 1.0, 0.001, "Fitted face max V should be 1.0.")

	# Rotate 90 degrees and fit again; rotation should persist and bounds still map to [0, 1]
	brush.set_face_uv(front_idx, Vector2(2.0, 2.0), Vector2(0.5, 0.5), PI * 0.5)
	assert_true(brush.fit_face_uv(front_idx), "fit_face_uv should succeed on rotated face.")
	assert_almost_eq(
		float(brush.get_face_uv(front_idx)["uv_rotation"]),
		PI * 0.5,
		0.001,
		"fit_face_uv should preserve face uv_rotation."
	)
	min_u = INF
	max_u = -INF
	min_v = INF
	max_v = -INF
	for pt: Vector3 in poly:
		var uv: Vector2 = _eval_face_uv(brush, front_idx, pt)
		min_u = minf(min_u, uv.x)
		max_u = maxf(max_u, uv.x)
		min_v = minf(min_v, uv.y)
		max_v = maxf(max_v, uv.y)
	assert_almost_eq(min_u, 0.0, 0.001, "Rotated fitted face min U should be 0.0.")
	assert_almost_eq(max_u, 1.0, 0.001, "Rotated fitted face max U should be 1.0.")
	assert_almost_eq(min_v, 0.0, 0.001, "Rotated fitted face min V should be 0.0.")
	assert_almost_eq(max_v, 1.0, 0.001, "Rotated fitted face max V should be 1.0.")
	brush.free()


## Verifies UV Peel U and V along a cylinder strip and verifies disconnected faces are preserved.
func test_peel_faces_uv_cylinder_u_and_v_and_disconnected() -> void:
	var brush: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.CYLINDER, {"sides": 8, "radius": 2.0, "height": 3.0}
	)
	var side_faces: Array[int] = []
	for i: int in range(brush.faces.size()):
		if absf(brush.get_face_normal(i).y) < 0.5:
			side_faces.append(i)
	assert_eq(side_faces.size(), 8, "8-sided cylinder should have 8 side faces.")

	var ordered: Array[int] = _order_connected_strip(brush, side_faces, side_faces[0])
	assert_eq(ordered.size(), 8, "All 8 cylinder side faces should form a connected ring.")

	# Pick 4 consecutive connected faces + 1 disconnected face opposite on the cylinder
	var strip: Array[int] = [ordered[0], ordered[1], ordered[2], ordered[3]]
	var disconnected_idx: int = ordered[5]
	var orig_disc_scale: Vector2 = Vector2(3.0, 4.0)
	var orig_disc_offset: Vector2 = Vector2(0.7, -0.3)
	var orig_disc_rot: float = 0.45
	brush.set_face_uv(disconnected_idx, orig_disc_scale, orig_disc_offset, orig_disc_rot)

	var anchor_scale: Vector2 = Vector2(2.0, 0.5)
	brush.set_face_uv(strip[0], anchor_scale, Vector2(0.1, 0.2), 0.3)

	var selection: Array[int] = strip.duplicate()
	selection.append(disconnected_idx)

	# 1. UV Peel along U
	assert_true(
		brush.peel_faces_uv(selection, strip[0], true), "UV Peel U should succeed on cylinder."
	)
	for s_i: int in range(strip.size() - 1):
		var f_a: int = strip[s_i]
		var f_b: int = strip[s_i + 1]
		var shared: Dictionary = brush._find_shared_face_edge(brush, f_a, f_b)
		assert_true(bool(shared.get("found", false)), "Strip faces should share an edge.")
		var p0: Vector3 = shared["p0_src"] as Vector3
		var p1: Vector3 = shared["p1_src"] as Vector3
		var uv_a0: Vector2 = _eval_face_uv(brush, f_a, p0)
		var uv_b0: Vector2 = _eval_face_uv(brush, f_b, p0)
		var uv_a1: Vector2 = _eval_face_uv(brush, f_a, p1)
		var uv_b1: Vector2 = _eval_face_uv(brush, f_b, p1)
		assert_almost_eq(uv_b0.x, uv_a0.x, 0.001, "Peel U shared edge p0 U should match.")
		assert_almost_eq(uv_b0.y, uv_a0.y, 0.001, "Peel U shared edge p0 V should match.")
		assert_almost_eq(uv_b1.x, uv_a1.x, 0.001, "Peel U shared edge p1 U should match.")
		assert_almost_eq(uv_b1.y, uv_a1.y, 0.001, "Peel U shared edge p1 V should match.")
		var sc: Vector2 = brush.get_face_uv(f_b)["uv_scale"] as Vector2
		assert_almost_eq(absf(sc.x), anchor_scale.x, 0.001, "Peel U preserves U texel density.")
		assert_almost_eq(absf(sc.y), anchor_scale.y, 0.001, "Peel U preserves V texel density.")
		var u_center_a: float = _eval_face_uv(brush, f_a, brush.get_face_center(f_a)).x
		var u_center_b: float = _eval_face_uv(brush, f_b, brush.get_face_center(f_b)).x
		assert_gt(u_center_b, u_center_a, "Peel U should progress monotonically along +U.")

	var disc_uv: Dictionary = brush.get_face_uv(disconnected_idx)
	assert_eq(disc_uv["uv_scale"], orig_disc_scale, "Disconnected face uv_scale must stay intact.")
	assert_eq(
		disc_uv["uv_offset"], orig_disc_offset, "Disconnected face uv_offset must stay intact."
	)
	assert_almost_eq(
		float(disc_uv["uv_rotation"]),
		orig_disc_rot,
		1e-6,
		"Disconnected face uv_rotation must stay intact."
	)

	# 2. UV Peel along V
	assert_true(
		brush.peel_faces_uv(selection, strip[0], false), "UV Peel V should succeed on cylinder."
	)
	for s_i: int in range(strip.size() - 1):
		var f_a: int = strip[s_i]
		var f_b: int = strip[s_i + 1]
		var shared: Dictionary = brush._find_shared_face_edge(brush, f_a, f_b)
		var p0: Vector3 = shared["p0_src"] as Vector3
		var p1: Vector3 = shared["p1_src"] as Vector3
		var uv_a0: Vector2 = _eval_face_uv(brush, f_a, p0)
		var uv_b0: Vector2 = _eval_face_uv(brush, f_b, p0)
		var uv_a1: Vector2 = _eval_face_uv(brush, f_a, p1)
		var uv_b1: Vector2 = _eval_face_uv(brush, f_b, p1)
		assert_almost_eq(uv_b0.x, uv_a0.x, 0.001, "Peel V shared edge p0 U should match.")
		assert_almost_eq(uv_b0.y, uv_a0.y, 0.001, "Peel V shared edge p0 V should match.")
		assert_almost_eq(uv_b1.x, uv_a1.x, 0.001, "Peel V shared edge p1 U should match.")
		assert_almost_eq(uv_b1.y, uv_a1.y, 0.001, "Peel V shared edge p1 V should match.")
		var v_center_a: float = _eval_face_uv(brush, f_a, brush.get_face_center(f_a)).y
		var v_center_b: float = _eval_face_uv(brush, f_b, brush.get_face_center(f_b)).y
		assert_gt(v_center_b, v_center_a, "Peel V should progress monotonically along +V.")

	disc_uv = brush.get_face_uv(disconnected_idx)
	assert_eq(disc_uv["uv_offset"], orig_disc_offset, "Disconnected face still intact after V.")
	brush.free()


## Verifies UV Peel across an arch crown where compute_face_axes() flips handedness.
func test_peel_faces_uv_arch_across_crown() -> void:
	var brush: MolotokBrush = (
		MolotokPrimitives
		. create_brush(
			MolotokPrimitives.ShapeType.ARCH,
			{"width": 4.0, "height": 3.0, "depth": 1.0, "thickness": 0.5, "steps": 6},
		)
	)
	# Gather the 6 curved arch underside faces (pointing downward/inward above floor y=0)
	var arch_underside: Array[int] = []
	for i: int in range(brush.faces.size()):
		var n: Vector3 = brush.get_face_normal(i)
		var c: Vector3 = brush.get_face_center(i)
		if absf(n.z) < 0.5 and n.y < -0.05 and c.y > 0.1:
			arch_underside.append(i)
	assert_eq(arch_underside.size(), 6, "6-step arch should have 6 curved underside faces.")

	# Start from one endpoint of the open underside strip (lowest center.y / steepest side)
	var start_f: int = arch_underside[0]
	for f_idx: int in arch_underside:
		if brush.get_face_center(f_idx).x < brush.get_face_center(start_f).x:
			start_f = f_idx
	var open_strip: Array[int] = _order_connected_strip(brush, arch_underside, start_f)
	assert_eq(
		open_strip.size(), 6, "All 6 arch underside faces should form one connected open strip."
	)

	assert_true(
		brush.peel_faces_uv(open_strip, open_strip[0], true),
		"UV Peel U across arch crown should succeed."
	)
	for s_i: int in range(open_strip.size() - 1):
		var f_a: int = open_strip[s_i]
		var f_b: int = open_strip[s_i + 1]
		var shared: Dictionary = brush._find_shared_face_edge(brush, f_a, f_b)
		var p0: Vector3 = shared["p0_src"] as Vector3
		var p1: Vector3 = shared["p1_src"] as Vector3
		var uv_a0: Vector2 = _eval_face_uv(brush, f_a, p0)
		var uv_b0: Vector2 = _eval_face_uv(brush, f_b, p0)
		var uv_a1: Vector2 = _eval_face_uv(brush, f_a, p1)
		var uv_b1: Vector2 = _eval_face_uv(brush, f_b, p1)
		assert_almost_eq(uv_b0.x, uv_a0.x, 0.001, "Arch crown peel U p0 U must match.")
		assert_almost_eq(uv_b0.y, uv_a0.y, 0.001, "Arch crown peel U p0 V must match.")
		assert_almost_eq(uv_b1.x, uv_a1.x, 0.001, "Arch crown peel U p1 U must match.")
		assert_almost_eq(uv_b1.y, uv_a1.y, 0.001, "Arch crown peel U p1 V must match.")
		var u_a: float = _eval_face_uv(brush, f_a, brush.get_face_center(f_a)).x
		var u_b: float = _eval_face_uv(brush, f_b, brush.get_face_center(f_b)).x
		assert_gt(u_b, u_a, "Arch crown peel U must progress forward without folding back.")

	assert_true(
		brush.peel_faces_uv(open_strip, open_strip[0], false),
		"UV Peel V across arch crown should succeed."
	)
	for s_i: int in range(open_strip.size() - 1):
		var f_a: int = open_strip[s_i]
		var f_b: int = open_strip[s_i + 1]
		var shared: Dictionary = brush._find_shared_face_edge(brush, f_a, f_b)
		var p0: Vector3 = shared["p0_src"] as Vector3
		var p1: Vector3 = shared["p1_src"] as Vector3
		var uv_a0: Vector2 = _eval_face_uv(brush, f_a, p0)
		var uv_b0: Vector2 = _eval_face_uv(brush, f_b, p0)
		var uv_a1: Vector2 = _eval_face_uv(brush, f_a, p1)
		var uv_b1: Vector2 = _eval_face_uv(brush, f_b, p1)
		assert_almost_eq(uv_b0.x, uv_a0.x, 0.001, "Arch crown peel V p0 U must match.")
		assert_almost_eq(uv_b0.y, uv_a0.y, 0.001, "Arch crown peel V p0 V must match.")
		assert_almost_eq(uv_b1.x, uv_a1.x, 0.001, "Arch crown peel V p1 U must match.")
		assert_almost_eq(uv_b1.y, uv_a1.y, 0.001, "Arch crown peel V p1 V must match.")
		var v_a: float = _eval_face_uv(brush, f_a, brush.get_face_center(f_a)).y
		var v_b: float = _eval_face_uv(brush, f_b, brush.get_face_center(f_b)).y
		assert_gt(v_b, v_a, "Arch crown peel V must progress forward without folding back.")
	brush.free()


## Verifies MolotokBrushTool batch UV edit, grid-step shift, +90 rotate, Fit, Peel, and signals.
func test_brush_tool_uv_batch_edit_shift_rotate_fit_peel_and_signal() -> void:
	var brush: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 4.0, "height": 2.0, "depth": 2.0}
	)
	var tool: MolotokBrushTool = MolotokBrushTool.new()
	tool.set_grid_step(0.25)
	tool.set_mode(int(MolotokBrushTool.ToolMode.FACE_PUSH_PULL))
	var sel_nodes: Array[Node] = [brush]
	tool.sync_selection(sel_nodes)

	var signal_events: Array[Dictionary] = []
	tool.active_face_uv_changed.connect(
		func(sc: Vector2, off: Vector2, rot_deg: float, has_sel: bool) -> void:
			signal_events.append(
				{"scale": sc, "offset": off, "rot_deg": rot_deg, "has_sel": has_sel}
			)
	)

	var front_idx: int = -1
	var right_idx: int = -1
	for i: int in range(brush.faces.size()):
		var n: Vector3 = brush.get_face_normal(i)
		if n.dot(Vector3.BACK) > 0.99:
			front_idx = i
		elif n.dot(Vector3.RIGHT) > 0.99:
			right_idx = i
	assert_gte(front_idx, 0, "Box should have front face.")
	assert_gte(right_idx, 0, "Box should have right face.")

	brush.set_face_uv(front_idx, Vector2(2.0, 0.5), Vector2(0.1, -0.2), deg_to_rad(45.0))
	tool.select_face(front_idx, false)
	assert_eq(signal_events.size(), 1, "select_face should emit active_face_uv_changed.")
	assert_true(bool(signal_events[0]["has_sel"]), "Signal should report active selection.")
	assert_eq(signal_events[0]["scale"], Vector2(2.0, 0.5), "Signal should report face scale.")
	assert_almost_eq(float(signal_events[0]["rot_deg"]), 45.0, 0.01, "Signal reports degrees.")

	# Multi-select front and right faces and apply batch edit
	tool.select_face(right_idx, true)
	assert_true(
		tool.set_selected_faces_uv(Vector2(1.5, 2.5), Vector2(0.5, 0.25), 30.0),
		"Batch set_selected_faces_uv should succeed."
	)
	for f_idx: int in [front_idx, right_idx]:
		var f_uv: Dictionary = brush.get_face_uv(f_idx)
		assert_eq(f_uv["uv_scale"], Vector2(1.5, 2.5), "Batch edit should update uv_scale.")
		assert_eq(f_uv["uv_offset"], Vector2(0.5, 0.25), "Batch edit should update uv_offset.")
		assert_almost_eq(
			rad_to_deg(float(f_uv["uv_rotation"])), 30.0, 0.01, "Batch edit updates uv_rotation."
		)

	# Grid-stepped UV shift (+U by 0.25)
	assert_true(
		tool.shift_selected_faces_uv(Vector2(1.0, 0.0)), "Grid-stepped UV shift should succeed."
	)
	for f_idx: int in [front_idx, right_idx]:
		assert_eq(
			brush.get_face_uv(f_idx)["uv_offset"],
			Vector2(0.75, 0.25),
			"UV shift should nudge offset by grid_step."
		)

	# +90 degree rotation step
	assert_true(tool.rotate_selected_faces_uv(90.0), "+90 deg UV rotation step should succeed.")
	for f_idx: int in [front_idx, right_idx]:
		assert_almost_eq(
			rad_to_deg(float(brush.get_face_uv(f_idx)["uv_rotation"])),
			120.0,
			0.01,
			"+90 deg step should add 90 degrees to existing rotation."
		)

	# Fit-to-Face on selected faces
	assert_true(tool.fit_selected_faces_uv(), "fit_selected_faces_uv should succeed.")
	var poly: PackedVector3Array = brush.get_face_polygon(front_idx)
	var min_u: float = INF
	var max_u: float = -INF
	for pt: Vector3 in poly:
		var uv: Vector2 = _eval_face_uv(brush, front_idx, pt)
		min_u = minf(min_u, uv.x)
		max_u = maxf(max_u, uv.x)
	assert_almost_eq(min_u, 0.0, 0.001, "Tool Fit UV should map min U to 0.0.")
	assert_almost_eq(max_u, 1.0, 0.001, "Tool Fit UV should map max U to 1.0.")

	# UV Peel on connected front + right faces
	assert_true(tool.peel_selected_faces_uv(true), "peel_selected_faces_uv(true) should succeed.")
	var shared: Dictionary = brush._find_shared_face_edge(brush, front_idx, right_idx)
	var p0: Vector3 = shared["p0_src"] as Vector3
	var uv_f0: Vector2 = _eval_face_uv(brush, front_idx, p0)
	var uv_r0: Vector2 = _eval_face_uv(brush, right_idx, p0)
	assert_almost_eq(uv_r0.x, uv_f0.x, 0.001, "Tool Peel U should match shared edge U.")
	assert_almost_eq(uv_r0.y, uv_f0.y, 0.001, "Tool Peel U should match shared edge V.")

	# Align UV still resets cleanly
	assert_true(tool.align_selected_faces_uv(), "align_selected_faces_uv should still work.")
	assert_eq(brush.get_face_uv(front_idx)["uv_scale"], Vector2.ONE, "Align resets uv_scale.")
	assert_eq(brush.get_face_uv(front_idx)["uv_offset"], Vector2.ZERO, "Align resets uv_offset.")

	# Clearing selection emits has_sel = false
	tool.clear_subobject_selection()
	var last_evt: Dictionary = signal_events[signal_events.size() - 1]
	assert_false(bool(last_evt["has_sel"]), "Clearing selection should emit has_sel=false.")
	brush.free()


## Verifies MolotokDock Face UV controls sync silently and emit expected signals on user edits.
func test_dock_face_uv_controls_sync_and_signals() -> void:
	var dock: MolotokDock = MolotokDock.new()
	add_child_autofree(dock)
	dock.set_brush_mode_ui(int(MolotokBrushTool.ToolMode.FACE_PUSH_PULL))

	var uv_changes: Array[Dictionary] = []
	var shifts: Array[Vector2] = []
	var rot_steps: Array[float] = []
	var fit_count: Array[int] = [0]
	var peels: Array[bool] = []

	dock.face_uv_changed.connect(
		func(sc: Vector2, off: Vector2, rot_deg: float) -> void:
			uv_changes.append({"scale": sc, "offset": off, "rot_deg": rot_deg})
	)
	dock.uv_shift_requested.connect(func(dir: Vector2) -> void: shifts.append(dir))
	dock.uv_rotate_step_requested.connect(func(deg: float) -> void: rot_steps.append(deg))
	dock.fit_uv_requested.connect(func() -> void: fit_count[0] += 1)
	dock.peel_uv_requested.connect(func(along_u: bool) -> void: peels.append(along_u))

	# Programmatic sync must NOT emit face_uv_changed
	dock.set_face_uv_ui(Vector2(2.5, 0.75), Vector2(0.3, -0.4), 90.0)
	assert_eq(uv_changes.size(), 0, "set_face_uv_ui must not emit face_uv_changed.")
	assert_almost_eq(dock._uv_scale_x_spin.value, 2.5, 0.001, "Scale X spin should sync.")
	assert_almost_eq(dock._uv_scale_y_spin.value, 0.75, 0.001, "Scale Y spin should sync.")
	assert_almost_eq(dock._uv_offset_x_spin.value, 0.3, 0.001, "Offset X spin should sync.")
	assert_almost_eq(dock._uv_offset_y_spin.value, -0.4, 0.001, "Offset Y spin should sync.")
	assert_almost_eq(dock._uv_rot_spin.value, 90.0, 0.001, "Rotation spin should sync.")

	# User edit to 0.0 scale should clamp away from zero and emit face_uv_changed
	dock._uv_scale_x_spin.value = 0.0
	assert_eq(uv_changes.size(), 1, "User edit on UV spin should emit face_uv_changed.")
	assert_almost_eq(
		(uv_changes[0]["scale"] as Vector2).x,
		MolotokBrush.MIN_UV_SCALE,
		1e-6,
		"Dock should clamp zero UV scale before emitting."
	)

	# Trigger nudge, +90, Fit, and Peel buttons
	dock._uv_shift_left_btn.pressed.emit()
	dock._uv_shift_right_btn.pressed.emit()
	dock._uv_shift_down_btn.pressed.emit()
	dock._uv_shift_up_btn.pressed.emit()
	dock._uv_rot_90_btn.pressed.emit()
	dock._fit_uv_btn.pressed.emit()
	dock._peel_uv_u_btn.pressed.emit()
	dock._peel_uv_v_btn.pressed.emit()

	assert_eq(
		shifts,
		[Vector2(-1, 0), Vector2(1, 0), Vector2(0, -1), Vector2(0, 1)],
		"Shift buttons should emit cardinal UV nudge directions."
	)
	assert_eq(rot_steps, [90.0], "+90 deg button should emit 90.0.")
	assert_eq(fit_count[0], 1, "Fit UV button should emit fit_uv_requested.")
	assert_eq(peels, [true, false], "Peel U and Peel V buttons should emit true then false.")
