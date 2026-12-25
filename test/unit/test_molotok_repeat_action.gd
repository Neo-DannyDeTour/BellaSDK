## Unit tests for [MolotokActionRecorder] and Shift+G repeat last action workflow.
class_name TestMolotokRepeatAction
extends GutTest


## Verifies Shift+G repeat_last_action shortcut matching, persistence, and legacy config compat.
func test_molotok_shortcuts_repeat_last_action() -> void:
	var shortcuts: MolotokShortcuts = MolotokShortcuts.new()
	assert_has(
		MolotokShortcuts.ACTION_ORDER,
		&"repeat_last_action",
		"ACTION_ORDER must include repeat_last_action."
	)
	assert_eq(
		shortcuts.format_shortcut(&"repeat_last_action"),
		"Shift+G",
		"Default repeat_last_action shortcut should format as Shift+G."
	)

	var shift_g: InputEventKey = InputEventKey.new()
	shift_g.pressed = true
	shift_g.keycode = KEY_G
	shift_g.shift_pressed = true
	assert_true(
		shortcuts.matches_event(&"repeat_last_action", shift_g),
		"Shift+G should match repeat_last_action."
	)
	assert_false(
		shortcuts.matches_event(&"quick_thicken", shift_g), "Shift+G must not match quick_thicken."
	)

	var plain_g: InputEventKey = InputEventKey.new()
	plain_g.pressed = true
	plain_g.keycode = KEY_G
	plain_g.shift_pressed = false
	assert_true(
		shortcuts.matches_event(&"quick_thicken", plain_g), "Plain G should match quick_thicken."
	)
	assert_false(
		shortcuts.matches_event(&"repeat_last_action", plain_g),
		"Plain G must not match repeat_last_action."
	)

	# Legacy config without repeat_last_action_keycode should keep Shift+G default.
	var legacy_cfg_path: String = "user://test_molotok_legacy_shortcuts.cfg"
	var legacy_cfg: ConfigFile = ConfigFile.new()
	legacy_cfg.set_value(MolotokShortcuts.CONFIG_SECTION, "grid_smaller_keycode", int(KEY_MINUS))
	legacy_cfg.set_value(MolotokShortcuts.CONFIG_SECTION, "grid_smaller_ctrl", false)
	legacy_cfg.set_value(MolotokShortcuts.CONFIG_SECTION, "grid_smaller_shift", false)
	legacy_cfg.set_value(MolotokShortcuts.CONFIG_SECTION, "grid_smaller_alt", false)
	assert_eq(legacy_cfg.save(legacy_cfg_path), OK, "Saving legacy shortcuts cfg should succeed.")

	var from_legacy: MolotokShortcuts = MolotokShortcuts.new()
	assert_eq(
		from_legacy.load_from_config(legacy_cfg_path), OK, "Loading legacy cfg should succeed."
	)
	assert_eq(
		from_legacy.format_shortcut(&"repeat_last_action"),
		"Shift+G",
		"Missing repeat_last_action key in legacy config should keep Shift+G default."
	)
	DirAccess.remove_absolute(legacy_cfg_path)

	# Rebind and persist round-trip.
	var cfg_path: String = "user://test_molotok_repeat_shortcuts.cfg"
	shortcuts.set_binding(&"repeat_last_action", int(KEY_R), false, true, false)
	assert_eq(shortcuts.save_to_config(cfg_path), OK, "Saving rebound repeat shortcut succeeds.")
	var reloaded: MolotokShortcuts = MolotokShortcuts.new()
	assert_eq(reloaded.load_from_config(cfg_path), OK, "Reloading rebound repeat shortcut works.")
	assert_eq(
		reloaded.format_shortcut(&"repeat_last_action"),
		"Shift+R",
		"Reloaded repeat_last_action should be Shift+R."
	)
	DirAccess.remove_absolute(cfg_path)


## Verifies MolotokActionRecorder state transitions, defensive copies, and clear().
func test_action_recorder_state_transitions() -> void:
	var rec: MolotokActionRecorder = MolotokActionRecorder.new()
	assert_false(rec.has_last_action(), "Fresh recorder should have no last action.")
	assert_eq(
		rec.get_last_action_type(),
		MolotokActionRecorder.ActionType.NONE,
		"Fresh recorder type should be NONE."
	)
	assert_eq(rec.get_last_action_label(), "", "Fresh recorder label should be empty.")
	assert_true(rec.get_last_action().is_empty(), "Fresh recorder descriptor should be empty.")

	var src_params: Dictionary = {"distance": 0.5}
	rec.record(MolotokActionRecorder.ActionType.EXTRUDE_FACE, "Extrude Face", src_params)
	src_params["distance"] = 99.0

	assert_true(rec.has_last_action(), "Recorder should report has_last_action after record().")
	assert_eq(
		rec.get_last_action_type(),
		MolotokActionRecorder.ActionType.EXTRUDE_FACE,
		"Recorded type should be EXTRUDE_FACE."
	)
	assert_eq(rec.get_last_action_label(), "Extrude Face", "Recorded label should match.")
	var desc: Dictionary = rec.get_last_action()
	var desc_params: Dictionary = desc.get("params", {}) as Dictionary
	assert_almost_eq(
		MolotokGeometryUtils.get_float(desc_params, "distance", 0.0),
		0.5,
		0.0001,
		"Mutating caller params after record() must not mutate recorder state."
	)

	desc_params["distance"] = -5.0
	var desc_again: Dictionary = rec.get_last_action()
	var again_params: Dictionary = desc_again.get("params", {}) as Dictionary
	assert_almost_eq(
		MolotokGeometryUtils.get_float(again_params, "distance", 0.0),
		0.5,
		0.0001,
		"Mutating get_last_action() result must not mutate recorder state."
	)

	rec.record(MolotokActionRecorder.ActionType.MOVE_VERTEX, "Move Vertex", {"delta": Vector3.UP})
	assert_eq(
		rec.get_last_action_type(),
		MolotokActionRecorder.ActionType.MOVE_VERTEX,
		"New record() should replace previous action."
	)
	assert_eq(rec.get_last_action_label(), "Move Vertex", "Updated label should match.")

	rec.record(MolotokActionRecorder.ActionType.NONE, "Ignored", {})
	assert_false(rec.has_last_action(), "Recording ActionType.NONE should clear state.")

	rec.record(MolotokActionRecorder.ActionType.SUBDIVIDE_EDGE, "Subdivide Edge", {"t": 0.5})
	rec.clear()
	assert_false(rec.has_last_action(), "clear() should reset has_last_action to false.")
	assert_eq(rec.get_last_action_label(), "", "clear() should reset label to empty.")


## Verifies repeated face extrusion, vertex move, edge move, subdivide, arch, wall cut, and create.
func test_brush_tool_repeat_extrude_vertex_edge_and_create() -> void:
	var tool: MolotokBrushTool = MolotokBrushTool.new()
	var root: Node3D = Node3D.new()

	# 1. Repeated face extrusion.
	var box: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	root.add_child(box)
	tool.sync_selection([box])
	var front_hit: Dictionary = box.raycast_face(Vector3(0.0, 1.0, 4.0), Vector3(0.0, 0.0, -1.0))
	var front_idx: int = MolotokGeometryUtils.get_int(front_hit, "face_idx", -1)
	assert_gte(front_idx, 0, "Front ray should hit box face.")
	tool.select_face(front_idx, false)

	var ext_old_v: PackedVector3Array = box.vertices.duplicate()
	var ext_old_f: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(box.faces)
	box.extrude_face(front_idx, 0.5)
	tool._pp_dragging = true
	tool._pp_is_poly = true
	tool._pp_poly_brush = box
	tool._pp_face_idx = front_idx
	tool._pp_old_verts = ext_old_v
	tool._pp_old_faces = ext_old_f
	tool._pp_last_distance = 0.5
	tool._finish_push_pull_drag(null)
	assert_eq(tool.get_last_action_label(), "Extrude Face", "Extrude drag should be recorded.")

	var max_z_after_1: float = (
		((box.get_node("BrushMesh") as MeshInstance3D).mesh as ArrayMesh).get_aabb().end.z
	)
	assert_true(tool.repeat_last_action(root, null, null), "First repeat extrude should succeed.")
	var max_z_after_2: float = (
		((box.get_node("BrushMesh") as MeshInstance3D).mesh as ArrayMesh).get_aabb().end.z
	)
	assert_almost_eq(
		max_z_after_2 - max_z_after_1, 0.5, 0.01, "Repeated extrude should advance face by +0.5m."
	)
	assert_true(tool.repeat_last_action(root, null, null), "Second repeat extrude should succeed.")
	var max_z_after_3: float = (
		((box.get_node("BrushMesh") as MeshInstance3D).mesh as ArrayMesh).get_aabb().end.z
	)
	assert_almost_eq(
		max_z_after_3 - max_z_after_2,
		0.5,
		0.01,
		"Second repeated extrude should advance face by another +0.5m."
	)
	_assert_convex_only_collisions(box, "Repeatedly extruded box")

	# 2. Repeated vertex move.
	var vert_box: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	root.add_child(vert_box)
	tool.sync_selection([vert_box])
	var vert_old: PackedVector3Array = vert_box.vertices.duplicate()
	tool.select_vertex(0, false)
	var v0_start: Vector3 = vert_box.vertices[0]
	vert_box.move_vertex(0, v0_start + Vector3(0.0, 0.5, 0.0))
	tool._vert_dragging = true
	tool._vert_brush = vert_box
	tool._vert_idx = 0
	tool._vert_old_verts = vert_old
	tool._finish_vertex_drag(null)
	assert_eq(tool.get_last_action_label(), "Move Vertex", "Vertex move should be recorded.")

	assert_true(tool.repeat_last_action(root, null, null), "Repeat vertex move should succeed.")
	assert_eq(
		vert_box.vertices[0],
		v0_start + Vector3(0.0, 1.0, 0.0),
		"Repeated vertex move should apply the same +0.5m Y delta again."
	)

	# 3. Repeated edge move.
	var edge_box: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	root.add_child(edge_box)
	tool.sync_selection([edge_box])
	var edge: Vector2i = edge_box.get_unique_edges()[0]
	var edge_old: PackedVector3Array = edge_box.vertices.duplicate()
	var ea_start: Vector3 = edge_box.vertices[edge.x]
	var eb_start: Vector3 = edge_box.vertices[edge.y]
	tool.select_edge(edge, false)
	edge_box.move_edge(edge.x, edge.y, Vector3(0.25, 0.0, 0.0))
	tool._edge_dragging = true
	tool._edge_brush = edge_box
	tool._edge_pair = edge
	tool._edge_old_verts = edge_old
	tool._finish_edge_drag(null)
	assert_eq(tool.get_last_action_label(), "Move Edge", "Edge move should be recorded.")

	assert_true(tool.repeat_last_action(root, null, null), "Repeat edge move should succeed.")
	assert_eq(
		edge_box.vertices[edge.x],
		ea_start + Vector3(0.5, 0.0, 0.0),
		"Repeated edge move should shift edge.x by +0.25m again."
	)
	assert_eq(
		edge_box.vertices[edge.y],
		eb_start + Vector3(0.5, 0.0, 0.0),
		"Repeated edge move should shift edge.y by +0.25m again."
	)

	# 4. Repeated subdivide edge.
	var sub_box: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	root.add_child(sub_box)
	tool.sync_selection([sub_box])
	var sub_edges: Array[Vector2i] = sub_box.get_unique_edges()
	tool.select_edge(sub_edges[0], false)
	assert_true(tool.subdivide_selected_edge(null), "Initial subdivide_selected_edge succeeds.")
	assert_eq(tool.get_last_action_label(), "Subdivide Edge", "Subdivide should be recorded.")
	var verts_after_sub1: int = sub_box.vertices.size()
	tool.select_edge(sub_edges[1], false)
	assert_true(tool.repeat_last_action(root, null, null), "Repeat subdivide should succeed.")
	assert_eq(
		sub_box.vertices.size(), verts_after_sub1 + 1, "Repeat subdivide should add 1 vertex."
	)

	# 5. Repeated primitive creation.
	var create_root: Node3D = Node3D.new()
	tool.set_mode(int(MolotokBrushTool.ToolMode.BOX))
	tool._create_dragging = true
	tool._create_start_pt = Vector3(0.0, 0.0, 0.0)
	tool._create_end_pt = Vector3(2.0, 0.0, 2.0)
	tool._finish_create_drag(create_root, null, null)
	assert_eq(tool.get_last_action_label(), "Create Brush", "Create brush should be recorded.")
	assert_eq(create_root.get_child_count(), 1, "Initial create should add 1 brush.")

	assert_true(tool.repeat_last_action(create_root, null, null), "1st repeat create succeeds.")
	assert_true(tool.repeat_last_action(create_root, null, null), "2nd repeat create succeeds.")
	var created_brushes: Array[MolotokBrush] = []
	for child: Node in create_root.get_children():
		if child is MolotokBrush:
			created_brushes.append(child as MolotokBrush)
	assert_eq(created_brushes.size(), 3, "Two repeat creates should produce 3 brushes total.")
	assert_almost_eq(
		created_brushes[1].position.x - created_brushes[0].position.x,
		2.0,
		0.01,
		"Second brush should step by +2.0m along X."
	)
	assert_almost_eq(
		created_brushes[2].position.x - created_brushes[1].position.x,
		2.0,
		0.01,
		"Third brush should step by another +2.0m along X."
	)
	create_root.free()

	# 6. Repeated wall cut arch edit.
	var wall: MolotokWallBrush = MolotokWallBrush.new()
	root.add_child(wall)
	var cut0: int = wall.add_cut(-1.5, -0.5, 0.5, 1.5)
	var cut1: int = wall.add_cut(0.5, 1.5, 0.5, 1.5)
	tool.sync_selection([wall])
	tool._selected_cut_idx = cut0
	assert_true(tool.apply_arch_to_selected(0.4, 8, null), "Initial wall arch should succeed.")
	assert_eq(tool.get_last_action_label(), "Wall Arch Cut", "Wall arch should be recorded.")
	tool._selected_cut_idx = cut1
	assert_true(tool.repeat_last_action(root, null, null), "Repeat wall arch on cut1 succeeds.")
	assert_almost_eq(
		MolotokGeometryUtils.get_float(wall.cuts[cut1], "arch_height", 0.0),
		0.4,
		0.001,
		"Repeated wall arch should apply 0.4m arch_height to cut1."
	)
	tool.cleanup()
	root.free()


## Verifies repeat_last_action safe no-op guards for empty state, freed brush, OOB, drag, cleanup.
func test_brush_tool_repeat_noop_guards() -> void:
	var tool: MolotokBrushTool = MolotokBrushTool.new()
	var root: Node3D = Node3D.new()
	add_child_autofree(root)

	assert_false(
		tool.repeat_last_action(root, null, null),
		"repeat_last_action with no prior action must return false."
	)

	var temp_brush: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	tool.sync_selection([temp_brush])
	tool.select_face(0, false)
	tool.get_action_recorder().record(
		MolotokActionRecorder.ActionType.EXTRUDE_FACE, "Extrude Face", {"distance": 0.5}
	)

	# Active drag must block replay.
	tool._pp_dragging = true
	assert_false(
		tool.repeat_last_action(root, null, null),
		"repeat_last_action during active drag must return false."
	)
	tool._pp_dragging = false

	# Out-of-bounds face index must return false.
	tool._selected_face_idx = 999
	assert_false(
		tool.repeat_last_action(root, null, null),
		"repeat_last_action with out-of-bounds face index must return false."
	)

	# Out-of-bounds vertex index must return false.
	tool.get_action_recorder().record(
		MolotokActionRecorder.ActionType.MOVE_VERTEX, "Move Vertex", {"delta": Vector3.UP}
	)
	tool._selected_vert_idx = 999
	assert_false(
		tool.repeat_last_action(root, null, null),
		"repeat_last_action with out-of-bounds vertex index must return false."
	)

	# Out-of-bounds edge index must return false.
	tool.get_action_recorder().record(
		MolotokActionRecorder.ActionType.MOVE_EDGE, "Move Edge", {"delta": Vector3.RIGHT}
	)
	tool._selected_edge = Vector2i(0, 999)
	assert_false(
		tool.repeat_last_action(root, null, null),
		"repeat_last_action with out-of-bounds edge index must return false."
	)

	# Freed target brush must return false.
	tool.get_action_recorder().record(
		MolotokActionRecorder.ActionType.EXTRUDE_FACE, "Extrude Face", {"distance": 0.5}
	)
	tool.select_face(0, false)
	temp_brush.free()
	assert_false(
		tool.repeat_last_action(root, null, null),
		"repeat_last_action with freed brush must return false."
	)

	# Out-of-bounds wall cut index must return false.
	var wall: MolotokWallBrush = MolotokWallBrush.new()
	tool.sync_selection([wall])
	tool._selected_cut_idx = 5
	tool.get_action_recorder().record(
		MolotokActionRecorder.ActionType.WALL_EXTRUDE_CUT, "Wall Extrude Cut", {"delta": 0.25}
	)
	assert_false(
		tool.repeat_last_action(root, null, null),
		"repeat_last_action with out-of-bounds wall cut index must return false."
	)
	wall.free()

	# cleanup() must clear recorder state.
	assert_true(tool.has_last_action(), "Recorder should still hold action before cleanup().")
	tool.cleanup()
	assert_false(tool.has_last_action(), "cleanup() must clear recorder state.")
	assert_false(
		tool.repeat_last_action(root, null, null),
		"repeat_last_action after cleanup() must return false."
	)


func _assert_convex_only_collisions(body: StaticBody3D, label: String) -> int:
	var col_count: int = 0
	for child: Node in body.get_children():
		if child is CollisionShape3D:
			var cs: CollisionShape3D = child as CollisionShape3D
			col_count += 1
			assert_false(
				cs.shape is ConcavePolygonShape3D,
				"%s %s must not use ConcavePolygonShape3D." % [label, cs.name]
			)
			assert_true(
				cs.shape is ConvexPolygonShape3D,
				"%s %s should use ConvexPolygonShape3D." % [label, cs.name]
			)
	assert_gt(col_count, 0, "%s must have at least one CollisionShape3D." % label)
	return col_count
