## Unit tests for Molotok live brush dimension readouts and HUD pill formatting.
class_name TestMolotokLiveDimensions
extends GutTest


## Verifies live dimension readouts for create, push-pull, vertex, edge drags, cancel, and HUD pill.
func test_live_brush_dimension_readouts_and_hud_pill() -> void:
	var root: Node3D = Node3D.new()
	add_child_autofree(root)

	var cam: Camera3D = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 10.0
	cam.position = Vector3(0.0, 10.0, 0.0)
	root.add_child(cam)
	cam.look_at(Vector3.ZERO, Vector3.FORWARD)

	var tool: MolotokBrushTool = MolotokBrushTool.new()
	tool.set_grid_step(0.25)

	# Idle readout starts inactive and empty
	var idle_readout: Dictionary = tool.get_live_dimension_readout()
	assert_false(idle_readout.get("active", true), "Idle readout must start inactive.")
	assert_eq(idle_readout.get("summary", "x"), "", "Idle readout summary must be empty.")
	assert_eq((idle_readout.get("labels", []) as Array).size(), 0, "Idle labels must be empty.")

	# 1. Primitive creation: Wall
	tool.set_mode(int(MolotokBrushTool.ToolMode.WALL))
	tool._create_dragging = true
	tool._create_start_pt = Vector3(0.0, 0.0, 0.0)
	tool._create_end_pt = Vector3(4.0, 0.0, 0.0)
	tool._create_height = 3.0
	tool._compute_create_spec()
	var wall_ro: Dictionary = tool.get_live_dimension_readout()
	assert_true(wall_ro.get("active", false), "Wall create drag should activate readout.")
	assert_eq(
		wall_ro.get("summary", ""),
		"4.00m x 3.00m x 0.25m",
		"Wall create summary should format W x H x D in meters."
	)
	var wall_labels: Array = wall_ro.get("labels", []) as Array
	assert_eq(wall_labels.size(), 3, "Wall create readout should emit W, H, D labels.")
	assert_eq((wall_labels[0] as Dictionary).get("text", ""), "W 4.00m")
	assert_eq((wall_labels[1] as Dictionary).get("text", ""), "H 3.00m")
	assert_eq((wall_labels[2] as Dictionary).get("text", ""), "D 0.25m")

	# Ortho HUD pill appends active summary only while dragging
	var overlay: MolotokOrthoGridOverlay = MolotokOrthoGridOverlay.new()
	add_child_autofree(overlay)
	overlay.set_brush_tool(tool)
	assert_eq(
		overlay.get_live_dimension_summary(),
		"4.00m x 3.00m x 0.25m",
		"Ortho overlay should resolve active drag summary when dragging."
	)
	assert_eq(
		MolotokOrthoGridOverlay.format_hud_text("Top", 0.25, overlay.get_live_dimension_summary()),
		"Top | 0.25m | 4.00m x 3.00m x 0.25m",
		"HUD pill text should append active summary after grid step."
	)

	# 2. Primitive creation: Cylinder and Sphere
	tool.set_mode(int(MolotokBrushTool.ToolMode.CYLINDER))
	tool._create_dragging = true
	tool._create_start_pt = Vector3.ZERO
	tool._create_end_pt = Vector3(2.0, 0.0, 2.0)
	tool._compute_create_spec()
	var cyl_ro: Dictionary = tool.get_live_dimension_readout()
	assert_eq(
		cyl_ro.get("summary", ""),
		"R 1.00m x H 2.00m",
		"Cylinder create summary should format radius and height."
	)

	tool.set_mode(int(MolotokBrushTool.ToolMode.SPHERE))
	tool._create_dragging = true
	tool._create_start_pt = Vector3.ZERO
	tool._create_end_pt = Vector3(3.0, 0.0, 3.0)
	tool._compute_create_spec()
	var sph_ro: Dictionary = tool.get_live_dimension_readout()
	assert_eq(sph_ro.get("summary", ""), "R 1.50m", "Sphere create summary should format radius.")

	# Cancel clears readout and restores idle HUD pill
	tool.cancel()
	var canceled_ro: Dictionary = tool.get_live_dimension_readout()
	assert_false(canceled_ro.get("active", true), "cancel() must clear active readout.")
	assert_eq(canceled_ro.get("summary", "x"), "", "cancel() must clear summary.")
	assert_eq((canceled_ro.get("labels", []) as Array).size(), 0, "cancel() must clear labels.")
	assert_eq(
		overlay.get_live_dimension_summary(),
		"",
		"Ortho overlay must return empty summary when is_any_drag_active() is false."
	)
	assert_eq(
		MolotokOrthoGridOverlay.format_hud_text("Top", 0.25, overlay.get_live_dimension_summary()),
		"Top | 0.25m",
		"Idle HUD pill must remain unchanged as view label and grid step."
	)

	# 3. Push-pull extrusion drag
	var brush: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	root.add_child(brush)
	var front_idx: int = -1
	for i: int in range(brush.faces.size()):
		if brush.get_face_normal(i).dot(Vector3.BACK) > 0.99:
			front_idx = i
			break
	assert_gte(front_idx, 0, "Box brush should have a front +Z face.")

	var side_cam: Camera3D = Camera3D.new()
	side_cam.position = Vector3(8.0, 1.0, 0.0)
	root.add_child(side_cam)
	side_cam.look_at(Vector3(0.0, 1.0, 0.0), Vector3.UP)

	tool.set_mode(int(MolotokBrushTool.ToolMode.FACE_PUSH_PULL))
	var pp_faces: Array[int] = [front_idx]
	tool._pp_dragging = true
	tool._pp_drag_snapshots = [
		{
			"brush": brush,
			"faces": pp_faces,
			"old_verts": brush.vertices.duplicate(),
			"old_faces": MolotokGeometryUtils.clone_dict_array(brush.faces),
		}
	]
	tool._pp_hit_world = Vector3(0.0, 1.0, 1.0)
	tool._pp_face_normal_world = Vector3.BACK
	var p0: Vector2 = side_cam.unproject_position(tool._pp_hit_world)
	var p1: Vector2 = side_cam.unproject_position(tool._pp_hit_world + Vector3.BACK * 1.5)
	tool._pp_start_mouse = p0
	var pp_motion: InputEventMouseMotion = InputEventMouseMotion.new()
	pp_motion.position = p1
	pp_motion.shift_pressed = true
	tool._update_push_pull_drag(side_cam, pp_motion)
	var pp_ro: Dictionary = tool.get_live_dimension_readout()
	assert_true(pp_ro.get("active", false), "Push-pull drag should activate readout.")
	assert_eq(
		pp_ro.get("summary", ""),
		"Extrude +1.50m",
		"Push-pull summary should report signed extrusion meters."
	)
	var pp_labels: Array = pp_ro.get("labels", []) as Array
	assert_eq(pp_labels.size(), 1, "Push-pull should emit one extrusion label.")
	assert_eq((pp_labels[0] as Dictionary).get("text", ""), "+1.50m")
	tool._finish_push_pull_drag(null)
	assert_false(
		tool.get_live_dimension_readout().get("active", true),
		"_finish_push_pull_drag should clear readout."
	)

	# 4. Vertex drag
	var vert_brush: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	root.add_child(vert_brush)
	var vert_idx: int = 0
	var orig_vert_world: Vector3 = vert_brush.global_transform * vert_brush.vertices[vert_idx]
	tool.set_mode(int(MolotokBrushTool.ToolMode.VERTEX))
	var vert_indices: Array[int] = [vert_idx]
	tool._vert_dragging = true
	tool._vert_drag_snapshots = [
		{
			"brush": vert_brush,
			"verts": vert_indices,
			"old_verts": vert_brush.vertices.duplicate(),
			"old_faces": MolotokGeometryUtils.clone_dict_array(vert_brush.faces),
		}
	]
	tool._vert_drag_plane = Plane(Vector3.UP, orig_vert_world.y)
	tool._vert_start_hit = orig_vert_world
	var target_vert_world: Vector3 = orig_vert_world + Vector3(-1.0, 0.0, 0.0)
	tool._update_vertex_drag(cam, cam.unproject_position(target_vert_world))
	var vert_ro: Dictionary = tool.get_live_dimension_readout()
	assert_true(vert_ro.get("active", false), "Vertex drag should activate readout.")
	assert_eq(
		vert_ro.get("summary", ""),
		"Vertex 1.00m (-1.00m, +0.00m, +0.00m)",
		"Vertex summary should report snapped distance and axis deltas."
	)
	tool._finish_vertex_drag(null)
	assert_false(
		tool.get_live_dimension_readout().get("active", true),
		"_finish_vertex_drag should clear readout."
	)

	# 5. Edge drag
	var edge_brush: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	root.add_child(edge_brush)
	var edges: Array[Vector2i] = edge_brush.get_unique_edges()
	assert_gt(edges.size(), 0, "Brush should expose unique edges.")
	var edge_pair: Vector2i = edges[0]
	var ea: Vector3 = edge_brush.global_transform * edge_brush.vertices[edge_pair.x]
	var eb: Vector3 = edge_brush.global_transform * edge_brush.vertices[edge_pair.y]
	var edge_mid: Vector3 = (ea + eb) * 0.5
	var expected_edge_len: float = ea.distance_to(eb)
	tool.set_mode(int(MolotokBrushTool.ToolMode.EDGE))
	var edge_verts: Array[int] = [edge_pair.x, edge_pair.y]
	tool._edge_dragging = true
	tool._edge_drag_snapshots = [
		{
			"brush": edge_brush,
			"verts": edge_verts,
			"old_verts": edge_brush.vertices.duplicate(),
			"old_faces": MolotokGeometryUtils.clone_dict_array(edge_brush.faces),
		}
	]
	tool._edge_drag_plane = Plane(Vector3.UP, edge_mid.y)
	tool._edge_start_hit = edge_mid
	tool._update_edge_drag(cam, cam.unproject_position(edge_mid + Vector3(0.0, 0.0, 0.5)))
	var edge_ro: Dictionary = tool.get_live_dimension_readout()
	assert_true(edge_ro.get("active", false), "Edge drag should activate readout.")
	assert_eq(
		edge_ro.get("summary", ""),
		"Edge L %.2fm | d 0.50m" % expected_edge_len,
		"Edge summary should report live edge length and drag displacement."
	)
	tool._finish_edge_drag(null)
	assert_false(
		tool.get_live_dimension_readout().get("active", true),
		"_finish_edge_drag should clear readout."
	)

	# 6. Pill rect clamping inside viewport bounds
	var plugin_script: GDScript = load("res://addons/molotok/editor/plugin.gd") as GDScript
	var clamped_tl: Rect2 = (
		plugin_script.call(
			&"compute_clamped_pill_rect",
			Vector2(-50.0, -30.0),
			Vector2(80.0, 16.0),
			Vector2(400.0, 300.0)
		)
		as Rect2
	)
	assert_gte(clamped_tl.position.x, 4.0, "Clamped pill left edge must stay inside viewport.")
	assert_gte(clamped_tl.position.y, 4.0, "Clamped pill top edge must stay inside viewport.")
	var clamped_br: Rect2 = (
		plugin_script.call(
			&"compute_clamped_pill_rect",
			Vector2(450.0, 340.0),
			Vector2(80.0, 16.0),
			Vector2(400.0, 300.0)
		)
		as Rect2
	)
	assert_lte(
		clamped_br.position.x + clamped_br.size.x,
		396.0,
		"Clamped pill right edge must stay inside viewport."
	)
	assert_lte(
		clamped_br.position.y + clamped_br.size.y,
		296.0,
		"Clamped pill bottom edge must stay inside viewport."
	)

	tool.cleanup()
