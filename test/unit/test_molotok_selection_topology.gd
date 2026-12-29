## Unit tests for MolotokSelectionState, MolotokTopologyQuery, multi-brush editing/clipping,
## smart selection shortcuts, and multi-brush 3D overlay rendering.
class_name TestMolotokSelectionTopology
extends GutTest


## Verifies MolotokSelectionState multi-brush tracking, canonical edges, add/remove/toggle,
## and sync_brushes pruning only deselected brushes.
func test_selection_state_containers_and_sync_pruning() -> void:
	var state: MolotokSelectionState = MolotokSelectionState.new()
	var brush_a: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	var brush_b: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	var brush_c: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	add_child_autofree(brush_a)
	add_child_autofree(brush_b)
	add_child_autofree(brush_c)

	var initial_brushes: Array[MolotokBrush] = [brush_a, brush_b]
	state.sync_brushes(initial_brushes)
	assert_eq(state.get_brushes().size(), 2, "Should track both selected brushes.")
	assert_eq(state.get_primary_brush(), brush_a, "First brush should be primary.")

	# Vertices across two brushes
	state.add_vertex(brush_a, 0)
	state.add_vertex(brush_a, 1)
	state.add_vertex(brush_b, 3)
	assert_eq(state.total_vertex_count(), 3, "Should track 3 vertices across 2 brushes.")
	assert_true(state.has_vertex(brush_a, 0), "brush_a vertex 0 should be selected.")
	assert_true(state.has_vertex(brush_b, 3), "brush_b vertex 3 should be selected.")

	# Remove single vertex
	state.remove_vertex(brush_a, 0)
	assert_false(state.has_vertex(brush_a, 0), "Removed vertex should not be selected.")
	assert_eq(state.total_vertex_count(), 2, "Should have 2 vertices remaining.")

	# Canonical edges: (5, 2) == (2, 5)
	assert_eq(
		MolotokSelectionState.canonical_edge(Vector2i(5, 2)),
		Vector2i(2, 5),
		"canonical_edge should normalize (5, 2) to (2, 5)."
	)
	state.add_edge(brush_a, Vector2i(3, 1))
	assert_true(
		state.has_edge(brush_a, Vector2i(1, 3)),
		"has_edge should match canonicalized edge regardless of vertex order."
	)
	state.add_edge(brush_b, Vector2i(0, 4))
	assert_eq(state.total_edge_count(), 2, "Should track 2 edges across 2 brushes.")
	state.remove_edge(brush_a, Vector2i(1, 3))
	assert_false(state.has_edge(brush_a, Vector2i(3, 1)), "Removed edge should be gone.")

	# Faces across two brushes
	state.add_face(brush_a, 0)
	state.add_face(brush_a, 2)
	state.add_face(brush_b, 4)
	assert_eq(state.total_face_count(), 3, "Should track 3 faces across 2 brushes.")

	# Sync with [brush_b, brush_c]: brush_a sub-objects pruned, brush_b preserved!
	var updated_brushes: Array[MolotokBrush] = [brush_b, brush_c]
	state.sync_brushes(updated_brushes)
	assert_eq(state.get_brushes().size(), 2, "Should track brush_b and brush_c.")
	assert_false(state.has_vertex(brush_a, 1), "Deselected brush_a vertex should be pruned.")
	assert_false(state.has_face(brush_a, 0), "Deselected brush_a face should be pruned.")
	assert_true(state.has_vertex(brush_b, 3), "Still-selected brush_b vertex must be preserved.")
	assert_true(
		state.has_edge(brush_b, Vector2i(0, 4)), "Still-selected brush_b edge must be preserved."
	)
	assert_true(state.has_face(brush_b, 4), "Still-selected brush_b face must be preserved.")


## Verifies MolotokTopologyQuery edge loop, edge ring, coplanar flood-fill, connected faces,
## grow/shrink, invert, and edge-ring-to-faces conversion on quads, cylinders, arches, and rooms.
func test_topology_query_on_box_cylinder_arch_and_room() -> void:
	# 1. Quad Box
	var box: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	add_child_autofree(box)

	var all_faces: Array[int] = MolotokTopologyQuery.get_all_faces(box)
	assert_eq(all_faces.size(), 6, "Box should have 6 faces.")

	var connected: Array[int] = MolotokTopologyQuery.get_connected_faces(box, 0)
	assert_eq(connected.size(), 6, "All 6 faces of a box are connected.")

	var coplanar: Array[int] = MolotokTopologyQuery.get_coplanar_faces(box, 0)
	assert_eq(coplanar.size(), 1, "Single face on an unsubdivided box has only 1 coplanar face.")

	var box_edges: Array[Vector2i] = _get_brush_edges(box)
	assert_eq(box_edges.size(), 12, "Box should have 12 edges.")

	var box_ring: Array[Vector2i] = MolotokTopologyQuery.get_edge_ring(box, [box_edges[0]])
	assert_eq(box_ring.size(), 4, "Box edge ring should contain 4 parallel quad edges.")

	var box_loop: Array[Vector2i] = MolotokTopologyQuery.get_edge_loop(box, box_edges[0])
	assert_gte(box_loop.size(), 1, "Box edge loop should contain at least the seed edge.")

	# Grow & shrink faces on box
	var grown_faces: Array[int] = MolotokTopologyQuery.grow_faces(box, [0])
	assert_eq(grown_faces.size(), 5, "Growing 1 box face should select it plus 4 neighbors.")
	var shrunk_faces: Array[int] = MolotokTopologyQuery.shrink_faces(box, grown_faces)
	assert_eq(shrunk_faces.size(), 1, "Shrinking 5 faces of a box should leave the center face.")
	assert_eq(shrunk_faces[0], 0, "Shrunk face should be the original seed face 0.")

	# Invert faces, vertices, edges
	var inv_faces: Array[int] = MolotokTopologyQuery.invert_faces(box, [0, 1])
	assert_eq(inv_faces.size(), 4, "Inverting 2 of 6 box faces should yield 4 faces.")
	var inv_verts: Array[int] = MolotokTopologyQuery.invert_vertices(box, [0, 1, 2])
	assert_eq(inv_verts.size(), 5, "Inverting 3 of 8 box vertices should yield 5 vertices.")
	var inv_edges: Array[Vector2i] = MolotokTopologyQuery.invert_edges(box, [box_edges[0]])
	assert_eq(inv_edges.size(), 11, "Inverting 1 of 12 box edges should yield 11 edges.")

	# 2. Cylinder (8 sides)
	var cyl: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.CYLINDER,
		{"radius": 1.0, "height": 2.0, "sides": 8, "centered_y": true}
	)
	add_child_autofree(cyl)

	var vertical_edge: Vector2i = Vector2i(-1, -1)
	var rim_edge: Vector2i = Vector2i(-1, -1)
	for edge: Vector2i in _get_brush_edges(cyl):
		var va: Vector3 = cyl.vertices[edge.x]
		var vb: Vector3 = cyl.vertices[edge.y]
		if absf(va.y - vb.y) > 1.0:
			vertical_edge = edge
		elif absf(va.y - vb.y) < 0.01:
			rim_edge = edge
	assert_ne(vertical_edge, Vector2i(-1, -1), "Cylinder should have a vertical side edge.")
	assert_ne(rim_edge, Vector2i(-1, -1), "Cylinder should have a horizontal rim edge.")

	var cyl_ring: Array[Vector2i] = MolotokTopologyQuery.get_edge_ring(cyl, [vertical_edge])
	assert_eq(
		cyl_ring.size(),
		8,
		"Edge ring on an 8-sided cylinder vertical edge should select all 8 vertical side edges."
	)
	var ring_faces: Array[int] = MolotokTopologyQuery.convert_edges_to_faces(cyl, cyl_ring)
	assert_eq(
		ring_faces.size(),
		8,
		"Converting 8-edge cylinder ring to faces should select all 8 side faces (excluding caps)."
	)

	var cyl_loop: Array[Vector2i] = MolotokTopologyQuery.get_edge_loop(cyl, rim_edge)
	assert_eq(
		cyl_loop.size(),
		8,
		"Edge loop on an 8-sided cylinder rim edge should select all 8 rim edges."
	)

	# 3. Arch
	var arch: MolotokBrush = (
		MolotokPrimitives
		. create_brush(
			MolotokPrimitives.ShapeType.ARCH,
			{
				"width": 4.0,
				"height": 3.0,
				"depth": 0.5,
				"segments": 6,
				"wall_thickness": 0.5,
			}
		)
	)
	add_child_autofree(arch)
	var arch_faces: Array[int] = MolotokTopologyQuery.get_all_faces(arch)
	assert_gt(arch_faces.size(), 6, "Arch should have multiple faces.")
	var max_coplanar_count: int = 0
	for fi: int in arch_faces:
		var cop: Array[int] = MolotokTopologyQuery.get_coplanar_faces(arch, fi)
		if cop.size() > max_coplanar_count:
			max_coplanar_count = cop.size()
	assert_gt(
		max_coplanar_count,
		1,
		"Arch front/back faces should flood-fill across multiple coplanar quads."
	)

	# 4. Room (box with inset face producing coplanar quad border)
	var room: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 6.0, "height": 3.0, "depth": 6.0, "centered_y": false}
	)
	add_child_autofree(room)
	var inset_idx: int = room.inset_face(0, Vector2(-0.5, -0.5), Vector2(0.5, 0.5))
	assert_gte(inset_idx, 0, "inset_face should return a valid inner face index.")
	var room_coplanar: Array[int] = MolotokTopologyQuery.get_coplanar_faces(room, inset_idx)
	assert_eq(
		room_coplanar.size(),
		5,
		"Inset face plus its 4 coplanar border quads should all be selected by coplanar flood-fill."
	)
	var room_grown_verts: Array[int] = MolotokTopologyQuery.grow_vertices(room, [0])
	assert_gt(room_grown_verts.size(), 1, "Growing a vertex should include adjacent vertices.")
	var room_shrunk_verts: Array[int] = MolotokTopologyQuery.shrink_vertices(room, room_grown_verts)
	assert_true(
		room_shrunk_verts.has(0),
		"Shrinking a 1-ring vertex neighborhood should keep the interior seed vertex."
	)


## Verifies multi-brush additive/subtractive selection, vertex drag, edge drag, and face delete
## all execute atomically across multiple brushes without clearing multi-brush selection.
func test_multi_brush_vertex_edge_drag_and_face_delete() -> void:
	var brush_a: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	var brush_b: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	brush_a.position = Vector3(-2.0, 0.0, 0.0)
	brush_b.position = Vector3(2.0, 0.0, 0.0)
	add_child_autofree(brush_a)
	add_child_autofree(brush_b)

	var tool: MolotokBrushTool = MolotokBrushTool.new()
	var sel_nodes: Array[Node] = [brush_a, brush_b]
	tool.sync_selection(sel_nodes)
	var state: MolotokSelectionState = tool.get_selection_state()
	assert_eq(state.get_brushes().size(), 2, "Tool should sync both brushes.")

	# Additive (Shift) and subtractive (Ctrl) vertex picks across two brushes
	tool.select_vertex(0, false, brush_a)
	tool.select_vertex(1, true, brush_b)
	tool.select_vertex(2, true, brush_a)
	assert_eq(state.total_vertex_count(), 3, "Additive pick should accumulate 3 vertices.")
	state.remove_vertex(brush_a, 2)
	assert_eq(state.total_vertex_count(), 2, "Subtract should remove vertex 2 on brush_a.")
	assert_eq(state.get_brushes().size(), 2, "Subtracting a vertex must keep both brushes.")

	# Multi-brush vertex move
	var orig_va0: Vector3 = brush_a.vertices[0]
	var orig_vb1: Vector3 = brush_b.vertices[1]
	var delta: Vector3 = Vector3(0.5, 1.0, -0.25)
	assert_true(
		tool.move_selected_vertices_world(delta, null),
		"move_selected_vertices_world should succeed across two brushes."
	)
	assert_almost_eq(
		brush_a.vertices[0].distance_to(orig_va0 + delta),
		0.0,
		0.001,
		"brush_a vertex 0 should move by exact world delta."
	)
	assert_almost_eq(
		brush_b.vertices[1].distance_to(orig_vb1 + delta),
		0.0,
		0.001,
		"brush_b vertex 1 should move by exact world delta."
	)

	# Multi-brush edge move
	var edge_a: Vector2i = _get_brush_edges(brush_a)[0]
	var edge_b: Vector2i = _get_brush_edges(brush_b)[0]
	var orig_ea_x: Vector3 = brush_a.vertices[edge_a.x]
	var orig_ea_y: Vector3 = brush_a.vertices[edge_a.y]
	var orig_eb_x: Vector3 = brush_b.vertices[edge_b.x]
	var orig_eb_y: Vector3 = brush_b.vertices[edge_b.y]
	tool.select_edge(edge_a, false, brush_a)
	tool.select_edge(edge_b, true, brush_b)
	var edge_delta: Vector3 = Vector3(0.0, 0.75, 0.5)
	assert_true(
		tool.move_selected_edges_world(edge_delta, null),
		"move_selected_edges_world should succeed across two brushes."
	)
	assert_almost_eq(
		brush_a.vertices[edge_a.x].distance_to(orig_ea_x + edge_delta),
		0.0,
		0.001,
		"brush_a edge endpoint x should move by world delta."
	)
	assert_almost_eq(
		brush_a.vertices[edge_a.y].distance_to(orig_ea_y + edge_delta),
		0.0,
		0.001,
		"brush_a edge endpoint y should move by world delta."
	)
	assert_almost_eq(
		brush_b.vertices[edge_b.x].distance_to(orig_eb_x + edge_delta),
		0.0,
		0.001,
		"brush_b edge endpoint x should move by world delta."
	)
	assert_almost_eq(
		brush_b.vertices[edge_b.y].distance_to(orig_eb_y + edge_delta),
		0.0,
		0.001,
		"brush_b edge endpoint y should move by world delta."
	)

	# Multi-brush face delete
	tool.set_mode(int(MolotokBrushTool.ToolMode.FACE_PUSH_PULL))
	tool.select_face(0, false, brush_a)
	tool.select_face(0, true, brush_b)
	assert_true(
		tool.delete_selected_face_or_cut(null),
		"delete_selected_face_or_cut should delete selected faces on both brushes."
	)
	assert_eq(brush_a.faces.size(), 5, "brush_a should have 5 faces after deleting 1 face.")
	assert_eq(brush_b.faces.size(), 5, "brush_b should have 5 faces after deleting 1 face.")
	assert_eq(
		state.get_brushes().size(),
		2,
		"Multi-brush selection must remain intact after multi-brush face delete."
	)


## Verifies selecting three MolotokBrush nodes and running CLIP, Halve Vertical, and
## Halve Horizontal splits every intersected brush while cleanly skipping non-intersecting
## brushes and preserving multi-brush selection.
func test_multi_brush_clip_and_halve_skip_non_intersecting() -> void:
	var root: Node3D = Node3D.new()
	add_child_autofree(root)

	var wall_1: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 4.0, "height": 3.0, "depth": 0.5, "centered_y": false}
	)
	wall_1.name = "Wall1"
	wall_1.position = Vector3(0.0, 0.0, -2.0)
	root.add_child(wall_1)

	var wall_2: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 4.0, "height": 3.0, "depth": 0.5, "centered_y": false}
	)
	wall_2.name = "Wall2"
	wall_2.position = Vector3(0.0, 0.0, 2.0)
	root.add_child(wall_2)

	var outside_wall: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 3.0, "depth": 0.5, "centered_y": false}
	)
	outside_wall.name = "OutsideWall"
	outside_wall.position = Vector3(10.0, 0.0, 0.0)
	root.add_child(outside_wall)

	var outside_verts_before: PackedVector3Array = outside_wall.vertices.duplicate()
	var outside_faces_before: int = outside_wall.faces.size()

	var tool: MolotokBrushTool = MolotokBrushTool.new()
	var sel_nodes: Array[Node] = [wall_1, wall_2, outside_wall]
	tool.sync_selection(sel_nodes)
	tool.set_clip_keep_mode(MolotokBrush.KEEP_BOTH)

	# Clip plane at X = 0 intersects wall_1 and wall_2, misses outside_wall (at X = 10)
	var cut_plane: Plane = Plane(Vector3.RIGHT, 0.0)
	assert_true(
		tool.clip_selected_by_world_plane(cut_plane, null, null),
		"Multi-brush clip should succeed even when one selected brush is outside the cut plane."
	)
	assert_eq(
		root.get_child_count(),
		5,
		"Two intersected brushes in KEEP_BOTH should spawn 2 back halves (3 + 2 = 5 children)."
	)
	assert_eq(
		outside_wall.vertices,
		outside_verts_before,
		"Non-intersecting brush vertices should remain untouched."
	)
	assert_eq(
		outside_wall.faces.size(),
		outside_faces_before,
		"Non-intersecting brush face count should remain untouched."
	)
	assert_gte(
		tool.get_selection_state().get_brushes().size(),
		3,
		"Selection must not be cleared down to a single brush after multi-brush clipping."
	)

	# Test Halve Vertical across three fresh brushes
	var h_root: Node3D = Node3D.new()
	add_child_autofree(h_root)
	var hb1: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 4.0, "height": 4.0, "depth": 2.0, "centered_y": true}
	)
	var hb2: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 4.0, "height": 4.0, "depth": 2.0, "centered_y": true}
	)
	var hb3: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 4.0, "height": 4.0, "depth": 2.0, "centered_y": true}
	)
	hb1.position = Vector3(0.0, 0.0, -4.0)
	hb2.position = Vector3(0.0, 0.0, 0.0)
	hb3.position = Vector3(0.0, 0.0, 4.0)
	h_root.add_child(hb1)
	h_root.add_child(hb2)
	h_root.add_child(hb3)

	var h_tool: MolotokBrushTool = MolotokBrushTool.new()
	var h_sel: Array[Node] = [hb1, hb2, hb3]
	h_tool.sync_selection(h_sel)
	assert_true(
		h_tool.halve_selected_vertical(null, null),
		"halve_selected_vertical should split all 3 selected brushes."
	)
	assert_eq(
		h_root.get_child_count(),
		6,
		"Halving 3 brushes vertically should spawn 3 back halves (3 + 3 = 6 children)."
	)

	# Test Halve Horizontal across three fresh brushes
	var hh_root: Node3D = Node3D.new()
	add_child_autofree(hh_root)
	var vb1: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 4.0, "depth": 2.0, "centered_y": true}
	)
	var vb2: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 4.0, "depth": 2.0, "centered_y": true}
	)
	var vb3: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 4.0, "depth": 2.0, "centered_y": true}
	)
	vb1.position = Vector3(-4.0, 0.0, 0.0)
	vb2.position = Vector3(0.0, 0.0, 0.0)
	vb3.position = Vector3(4.0, 0.0, 0.0)
	hh_root.add_child(vb1)
	hh_root.add_child(vb2)
	hh_root.add_child(vb3)

	var hh_tool: MolotokBrushTool = MolotokBrushTool.new()
	var hh_sel: Array[Node] = [vb1, vb2, vb3]
	hh_tool.sync_selection(hh_sel)
	assert_true(
		hh_tool.halve_selected_horizontal(null, null),
		"halve_selected_horizontal should split all 3 selected brushes."
	)
	assert_eq(
		hh_root.get_child_count(),
		6,
		"Halving 3 brushes horizontally should spawn 3 bottom halves (3 + 3 = 6 children)."
	)


## Verifies MolotokBrushTool smart selection actions (edge ring, object-to-faces,
## grow, shrink, invert) and multi-brush 3D overlay generation.
func test_brush_tool_smart_selection_actions_and_multi_overlay() -> void:
	var root: Node3D = Node3D.new()
	add_child_autofree(root)

	var cyl: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.CYLINDER,
		{"radius": 1.0, "height": 2.0, "sides": 8, "centered_y": true}
	)
	var box: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	box.position = Vector3(4.0, 0.0, 0.0)
	root.add_child(cyl)
	root.add_child(box)

	var tool: MolotokBrushTool = MolotokBrushTool.new()
	var sel: Array[Node] = [cyl, box]
	tool.sync_selection(sel)
	var state: MolotokSelectionState = tool.get_selection_state()

	# Select a vertical edge on the cylinder, expand edge ring (G), then convert to faces (Shift+3)
	tool.set_mode(int(MolotokBrushTool.ToolMode.EDGE))
	var vertical_edge: Vector2i = Vector2i(-1, -1)
	for edge: Vector2i in _get_brush_edges(cyl):
		if absf(cyl.vertices[edge.x].y - cyl.vertices[edge.y].y) > 1.0:
			vertical_edge = edge
			break
	assert_ne(vertical_edge, Vector2i(-1, -1), "Cylinder should have a vertical edge.")
	state.set_edges(cyl, [vertical_edge], true)

	assert_true(tool.select_edge_ring(), "select_edge_ring should expand cylinder vertical edge.")
	assert_eq(
		state.get_edges(cyl).size(),
		8,
		"Cylinder edge ring should select all 8 vertical side edges."
	)

	assert_true(
		tool.select_object_to_faces(),
		"select_object_to_faces in EDGE mode should convert selected edges to faces."
	)
	assert_eq(
		tool.get_mode(),
		int(MolotokBrushTool.ToolMode.FACE_PUSH_PULL),
		"select_object_to_faces should switch tool to FACE_PUSH_PULL mode."
	)
	assert_eq(
		state.get_faces(cyl).size(),
		8,
		"Converting cylinder edge ring to faces should select all 8 side faces."
	)

	# Invert faces on cylinder (should select the 2 cap faces)
	assert_true(tool.invert_selection(), "invert_selection should invert face selection.")
	assert_eq(
		state.get_faces(cyl).size(),
		2,
		"Inverting 8 side faces on cylinder should leave the 2 cap faces."
	)

	# Object-to-faces in NONE mode selects all faces across BOTH brushes
	tool.set_mode(int(MolotokBrushTool.ToolMode.NONE))
	assert_true(
		tool.select_object_to_faces(),
		"select_object_to_faces in NONE mode should select all faces of all selected brushes."
	)
	assert_eq(
		state.total_face_count(),
		cyl.faces.size() + box.faces.size(),
		"All faces across both cyl and box should be selected."
	)

	# Grow and shrink in FACE_PUSH_PULL mode on box
	state.clear_faces()
	state.add_face(box, 0)
	assert_true(tool.grow_selection(), "grow_selection should expand face selection.")
	assert_eq(state.get_faces(box).size(), 5, "Growing 1 box face should select 5 faces.")
	assert_true(tool.shrink_selection(), "shrink_selection should contract face selection.")
	assert_eq(state.get_faces(box).size(), 1, "Shrinking 5 box faces should leave 1 face.")

	# Verify multi-brush 3D overlay draws highlights for both brushes without error
	state.add_face(cyl, 0)
	tool._redraw_overlay(root)
	var overlay_node: MeshInstance3D = (
		root.get_node_or_null("MolotokBrushOverlay") as MeshInstance3D
	)
	assert_not_null(overlay_node, "Overlay MeshInstance3D should be created in scene root.")
	if is_instance_valid(overlay_node):
		var imm: ImmediateMesh = overlay_node.mesh as ImmediateMesh
		assert_not_null(imm, "Overlay should use ImmediateMesh.")
		assert_gt(
			imm.get_surface_count(),
			0,
			"Multi-brush overlay should emit highlight surfaces for selected brushes and faces."
		)
	tool.cleanup()


## Verifies all five new rebindable selection shortcuts (G, Ctrl+I, Shift+3, +, -),
## persistence, and presence in the Molotok shortcuts dialog.
func test_smart_selection_shortcuts_and_dialog() -> void:
	var shortcuts: MolotokShortcuts = MolotokShortcuts.new()
	var expected_actions: Array[StringName] = [
		&"select_edge_ring",
		&"invert_selection",
		&"object_to_faces",
		&"grow_selection",
		&"shrink_selection",
	]
	for action: StringName in expected_actions:
		assert_true(
			MolotokShortcuts.ACTION_ORDER.has(action),
			"ACTION_ORDER should include %s." % String(action)
		)

	# G -> select_edge_ring
	var g_ev: InputEventKey = InputEventKey.new()
	g_ev.pressed = true
	g_ev.keycode = KEY_G
	assert_true(
		shortcuts.matches_event(&"select_edge_ring", g_ev),
		"G should match default select_edge_ring shortcut."
	)

	# Ctrl+I -> invert_selection
	var inv_ev: InputEventKey = InputEventKey.new()
	inv_ev.pressed = true
	inv_ev.keycode = KEY_I
	inv_ev.ctrl_pressed = true
	assert_true(
		shortcuts.matches_event(&"invert_selection", inv_ev),
		"Ctrl+I should match default invert_selection shortcut."
	)

	# Shift+3 -> object_to_faces
	var obj_ev: InputEventKey = InputEventKey.new()
	obj_ev.pressed = true
	obj_ev.keycode = KEY_3
	obj_ev.shift_pressed = true
	assert_true(
		shortcuts.matches_event(&"object_to_faces", obj_ev),
		"Shift+3 should match default object_to_faces shortcut."
	)

	# + / Shift+= / KP+ -> grow_selection
	var plus_ev: InputEventKey = InputEventKey.new()
	plus_ev.pressed = true
	plus_ev.keycode = KEY_EQUAL
	plus_ev.shift_pressed = true
	assert_true(
		shortcuts.matches_event(&"grow_selection", plus_ev),
		"Shift+= (+) should match default grow_selection shortcut."
	)
	var kp_add_ev: InputEventKey = InputEventKey.new()
	kp_add_ev.pressed = true
	kp_add_ev.keycode = KEY_KP_ADD
	assert_true(
		shortcuts.matches_event(&"grow_selection", kp_add_ev),
		"Numpad + should match default grow_selection shortcut."
	)

	# - / KP- -> shrink_selection
	var minus_ev: InputEventKey = InputEventKey.new()
	minus_ev.pressed = true
	minus_ev.keycode = KEY_MINUS
	assert_true(
		shortcuts.matches_event(&"shrink_selection", minus_ev),
		"- should match default shrink_selection shortcut."
	)
	var kp_sub_ev: InputEventKey = InputEventKey.new()
	kp_sub_ev.pressed = true
	kp_sub_ev.keycode = KEY_KP_SUBTRACT
	assert_true(
		shortcuts.matches_event(&"shrink_selection", kp_sub_ev),
		"Numpad - should match default shrink_selection shortcut."
	)

	# Formatting and config persistence
	assert_eq(shortcuts.format_shortcut(&"select_edge_ring"), "G", "Format G.")
	assert_eq(shortcuts.format_shortcut(&"invert_selection"), "Ctrl+I", "Format Ctrl+I.")
	assert_eq(shortcuts.format_shortcut(&"object_to_faces"), "Shift+3", "Format Shift+3.")
	assert_eq(shortcuts.format_shortcut(&"grow_selection"), "+", "Format +.")
	assert_eq(shortcuts.format_shortcut(&"shrink_selection"), "-", "Format -.")

	var cfg_path: String = "user://test_molotok_smart_sel_shortcuts.cfg"
	shortcuts.set_binding(&"invert_selection", int(KEY_U), true, false, false)
	assert_eq(shortcuts.save_to_config(cfg_path), OK, "Saving rebound shortcut should succeed.")
	var reloaded: MolotokShortcuts = MolotokShortcuts.new()
	assert_eq(reloaded.load_from_config(cfg_path), OK, "Reloading shortcut should succeed.")
	assert_eq(
		reloaded.format_shortcut(&"invert_selection"),
		"Ctrl+U",
		"Reloaded invert_selection should be Ctrl+U."
	)
	DirAccess.remove_absolute(cfg_path)

	# Verify every new shortcut appears in the Molotok shortcuts dialog
	var dialog: AcceptDialog = shortcuts.build_shortcuts_dialog(func() -> void: pass)
	add_child_autofree(dialog)
	var labels_text: String = _collect_label_texts(dialog)
	for label: String in [
		"Select Edge Ring",
		"Invert Selection",
		"Object to Faces",
		"Grow Selection",
		"Shrink Selection",
	]:
		assert_true(
			labels_text.contains(label), "Shortcuts dialog should display row for '%s'." % label
		)


## Returns all unique canonical edges of [param brush] via MolotokTopologyQuery.build_adjacency.
func _get_brush_edges(brush: MolotokBrush) -> Array[Vector2i]:
	var adj: Dictionary = MolotokTopologyQuery.build_adjacency(brush.vertices, brush.faces)
	var raw_edges: Variant = adj.get("unique_edges", [])
	var edges: Array[Vector2i] = []
	if raw_edges is Array:
		for item: Variant in raw_edges as Array:
			if item is Vector2i:
				edges.append(item as Vector2i)
	return edges


## Recursively collects text from all Label descendants of [param node].
func _collect_label_texts(node: Node) -> String:
	var out: String = ""
	if node is Label:
		out += (node as Label).text + "\n"
	for child: Node in node.get_children():
		out += _collect_label_texts(child)
	return out


## Creates a deterministic 800x600 SubViewport with a Camera3D and scene root for marquee tests.
func _create_marquee_test_rig() -> Dictionary:
	var vp: SubViewport = SubViewport.new()
	vp.size = Vector2i(800, 600)
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child_autofree(vp)

	var scene_root: Node3D = Node3D.new()
	vp.add_child(scene_root)

	var camera: Camera3D = Camera3D.new()
	camera.fov = 60.0
	camera.near = 0.1
	camera.far = 200.0
	camera.position = Vector3(0.0, 0.0, 10.0)
	scene_root.add_child(camera)
	camera.look_at(Vector3.ZERO, Vector3.UP)

	return {"viewport": vp, "root": scene_root, "camera": camera}


## Dispatches a synthetic marquee LMB press, motion, and release sequence into [param tool].
func _dispatch_marquee_drag(
	tool: MolotokBrushTool,
	camera: Camera3D,
	scene_root: Node,
	start_pos: Vector2,
	end_pos: Vector2,
	shift_pressed: bool = false,
	ctrl_pressed: bool = false,
) -> int:
	var press: InputEventMouseButton = InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = start_pos
	press.shift_pressed = shift_pressed
	press.ctrl_pressed = ctrl_pressed
	var press_res: int = tool.handle_3d_input(camera, press, scene_root, null, null)
	if press_res != EditorPlugin.AFTER_GUI_INPUT_STOP:
		return press_res

	var motion: InputEventMouseMotion = InputEventMouseMotion.new()
	motion.position = end_pos
	motion.shift_pressed = shift_pressed
	motion.ctrl_pressed = ctrl_pressed
	tool.handle_3d_input(camera, motion, scene_root, null, null)

	var release: InputEventMouseButton = InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = end_pos
	release.shift_pressed = shift_pressed
	release.ctrl_pressed = ctrl_pressed
	return tool.handle_3d_input(camera, release, scene_root, null, null)


## Returns the 2D screen-space bounding Rect2 of [param brush] projected through [param camera].
func _brush_screen_rect(camera: Camera3D, brush: MolotokBrush, pad: float = 12.0) -> Rect2:
	var min_pt: Vector2 = Vector2(INF, INF)
	var max_pt: Vector2 = Vector2(-INF, -INF)
	var xf: Transform3D = brush.global_transform
	for v: Vector3 in brush.vertices:
		var sp: Vector2 = camera.unproject_position(xf * v)
		min_pt.x = minf(min_pt.x, sp.x)
		min_pt.y = minf(min_pt.y, sp.y)
		max_pt.x = maxf(max_pt.x, sp.x)
		max_pt.y = maxf(max_pt.y, sp.y)
	return Rect2(min_pt - Vector2(pad, pad), (max_pt - min_pt) + Vector2(pad * 2.0, pad * 2.0))


## Verifies Vertex marquee selection across multiple brushes, Shift-add, Ctrl-remove, and short
## empty-click clear vs Shift/Ctrl preserve.
func test_marquee_vertex_selection_modifiers_and_short_click() -> void:
	var rig: Dictionary = _create_marquee_test_rig()
	var scene_root: Node3D = rig["root"] as Node3D
	var camera: Camera3D = rig["camera"] as Camera3D

	var brush_a: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	var brush_b: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	brush_a.position = Vector3(-2.5, 0.0, 0.0)
	brush_b.position = Vector3(2.5, 0.0, 0.0)
	scene_root.add_child(brush_a)
	scene_root.add_child(brush_b)

	var tool: MolotokBrushTool = MolotokBrushTool.new()
	tool.set_mode(int(MolotokBrushTool.ToolMode.VERTEX))
	var state: MolotokSelectionState = tool.get_selection_state()

	# Drag across both brushes -> selects all 16 vertices (8 per box)
	var rect_a: Rect2 = _brush_screen_rect(camera, brush_a)
	var rect_b: Rect2 = _brush_screen_rect(camera, brush_b)
	var both_rect: Rect2 = rect_a.merge(rect_b)
	var res: int = _dispatch_marquee_drag(
		tool, camera, scene_root, both_rect.position, both_rect.end
	)
	assert_eq(res, EditorPlugin.AFTER_GUI_INPUT_STOP, "Vertex marquee should consume input.")
	assert_eq(state.get_vertices(brush_a).size(), 8, "Should select all 8 vertices on brush_a.")
	assert_eq(state.get_vertices(brush_b).size(), 8, "Should select all 8 vertices on brush_b.")

	# Ctrl-drag over brush_b -> removes brush_b vertices while preserving brush_a
	_dispatch_marquee_drag(tool, camera, scene_root, rect_b.position, rect_b.end, false, true)
	assert_eq(
		state.get_vertices(brush_a).size(), 8, "Ctrl-remove should preserve brush_a vertices."
	)
	assert_eq(state.get_vertices(brush_b).size(), 0, "Ctrl-remove should clear brush_b vertices.")

	# Shift-drag over brush_b -> adds brush_b vertices back alongside brush_a
	_dispatch_marquee_drag(tool, camera, scene_root, rect_b.position, rect_b.end, true, false)
	assert_eq(
		state.total_vertex_count(),
		16,
		"Shift-add marquee should restore all 16 vertices across both brushes."
	)

	# Short click (< 4px) in empty space with Shift held should NOT clear selection
	_dispatch_marquee_drag(
		tool, camera, scene_root, Vector2(10.0, 10.0), Vector2(11.0, 11.0), true, false
	)
	assert_eq(
		state.total_vertex_count(),
		16,
		"Short click with Shift held should preserve vertex selection."
	)

	# Short click (< 4px) in empty space without modifiers should clear vertex selection
	_dispatch_marquee_drag(
		tool, camera, scene_root, Vector2(10.0, 10.0), Vector2(12.0, 11.0), false, false
	)
	assert_eq(
		state.total_vertex_count(),
		0,
		"Short empty click without modifiers should clear vertex selection."
	)
	tool.cleanup()
	await get_tree().process_frame


## Verifies Edge marquee selection in enclosed (left-to-right) and touching (right-to-left) modes
## across multiple brushes with Shift-add and Ctrl-remove.
func test_marquee_edge_selection_enclosed_and_touching() -> void:
	var rig: Dictionary = _create_marquee_test_rig()
	var scene_root: Node3D = rig["root"] as Node3D
	var camera: Camera3D = rig["camera"] as Camera3D

	var brush_a: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	var brush_b: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	brush_a.position = Vector3(-2.5, 0.0, 0.0)
	brush_b.position = Vector3(2.5, 0.0, 0.0)
	scene_root.add_child(brush_a)
	scene_root.add_child(brush_b)

	var tool: MolotokBrushTool = MolotokBrushTool.new()
	tool.set_mode(int(MolotokBrushTool.ToolMode.EDGE))
	var state: MolotokSelectionState = tool.get_selection_state()

	var rect_a: Rect2 = _brush_screen_rect(camera, brush_a)
	var rect_b: Rect2 = _brush_screen_rect(camera, brush_b)
	var both_rect: Rect2 = rect_a.merge(rect_b)

	# Left-to-right enclosed drag covering both brushes selects all 24 edges (12 per box)
	_dispatch_marquee_drag(tool, camera, scene_root, both_rect.position, both_rect.end)
	assert_eq(state.get_edges(brush_a).size(), 12, "Enclosed drag should select 12 brush_a edges.")
	assert_eq(state.get_edges(brush_b).size(), 12, "Enclosed drag should select 12 brush_b edges.")

	# Narrow band across the vertical middle of brush_a (no vertices inside, only vertical edges
	# crossing): left-to-right (enclosed) selects 0, right-to-left (touching) selects crossed edges
	var mid_y: float = rect_a.get_center().y
	var slice_left: Vector2 = Vector2(rect_a.position.x - 10.0, mid_y - 12.0)
	var slice_right: Vector2 = Vector2(rect_a.end.x + 10.0, mid_y + 12.0)

	_dispatch_marquee_drag(tool, camera, scene_root, slice_left, slice_right)
	assert_eq(
		state.total_edge_count(),
		0,
		"Left-to-right enclosed slice without endpoints should select 0 edges."
	)

	# Right-to-left touching drag across the same band selects the vertical edges crossing it
	_dispatch_marquee_drag(tool, camera, scene_root, slice_right, slice_left)
	assert_gt(
		state.get_edges(brush_a).size(),
		0,
		"Right-to-left touching slice should select edges crossing the marquee box."
	)

	# Shift-add brush_b edges and Ctrl-remove brush_a edges
	_dispatch_marquee_drag(tool, camera, scene_root, rect_b.position, rect_b.end, true, false)
	assert_eq(state.get_edges(brush_b).size(), 12, "Shift-add should include brush_b edges.")
	_dispatch_marquee_drag(tool, camera, scene_root, rect_a.position, rect_a.end, false, true)
	assert_eq(state.get_edges(brush_a).size(), 0, "Ctrl-remove should clear brush_a edges.")
	assert_eq(state.get_edges(brush_b).size(), 12, "Ctrl-remove should keep brush_b edges.")
	tool.cleanup()
	await get_tree().process_frame


## Verifies Face marquee selection (enclosed & touching), Shift/Ctrl modifiers, and
## active_face_uv_changed signal emission.
func test_marquee_face_selection_and_uv_signal() -> void:
	var rig: Dictionary = _create_marquee_test_rig()
	var scene_root: Node3D = rig["root"] as Node3D
	var camera: Camera3D = rig["camera"] as Camera3D

	var brush_a: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	var brush_b: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	brush_a.position = Vector3(-2.5, 0.0, 0.0)
	brush_b.position = Vector3(2.5, 0.0, 0.0)
	scene_root.add_child(brush_a)
	scene_root.add_child(brush_b)

	var tool: MolotokBrushTool = MolotokBrushTool.new()
	tool.set_mode(int(MolotokBrushTool.ToolMode.FACE_PUSH_PULL))
	var state: MolotokSelectionState = tool.get_selection_state()

	var uv_signal_count: Array[int] = [0]
	var last_has_sel: Array[bool] = [false]
	tool.active_face_uv_changed.connect(
		func(_s: Vector2, _o: Vector2, _r: float, has_sel: bool) -> void:
			uv_signal_count[0] += 1
			last_has_sel[0] = has_sel
	)

	var rect_a: Rect2 = _brush_screen_rect(camera, brush_a)
	var rect_b: Rect2 = _brush_screen_rect(camera, brush_b)
	var both_rect: Rect2 = rect_a.merge(rect_b)

	# Enclosed drag across both brushes selects all 12 faces (6 per box)
	_dispatch_marquee_drag(tool, camera, scene_root, both_rect.position, both_rect.end)
	assert_eq(state.get_faces(brush_a).size(), 6, "Should select all 6 faces on brush_a.")
	assert_eq(state.get_faces(brush_b).size(), 6, "Should select all 6 faces on brush_b.")
	assert_gt(uv_signal_count[0], 0, "Face marquee should emit active_face_uv_changed.")
	assert_true(last_has_sel[0], "active_face_uv_changed should report has_selection = true.")

	# Right-to-left touching box across center of brush_a (start in empty space to the right)
	var mid_y: float = rect_a.get_center().y
	var touch_start: Vector2 = Vector2(rect_a.end.x + 15.0, mid_y - 10.0)
	var touch_end: Vector2 = Vector2(rect_a.position.x + rect_a.size.x * 0.5, mid_y + 10.0)
	_dispatch_marquee_drag(tool, camera, scene_root, touch_start, touch_end)
	assert_gt(
		state.get_faces(brush_a).size(),
		0,
		"Right-to-left touching marquee should select faces overlapping the box."
	)
	assert_eq(
		state.get_faces(brush_b).size(), 0, "Replace drag on brush_a should clear brush_b faces."
	)

	# Short empty click clears faces and emits active_face_uv_changed(has_selection=false)
	_dispatch_marquee_drag(tool, camera, scene_root, Vector2(10.0, 10.0), Vector2(11.0, 11.0))
	assert_eq(state.total_face_count(), 0, "Short empty click should clear face selection.")
	assert_false(last_has_sel[0], "Clearing faces should emit has_selection = false.")
	tool.cleanup()
	await get_tree().process_frame


## Verifies behind-camera culling for vertices, edges, and faces, plus Escape/RMB cancel and
## Alt-drag pass-through.
func test_marquee_behind_camera_culling_and_cancel() -> void:
	var rig: Dictionary = _create_marquee_test_rig()
	var scene_root: Node3D = rig["root"] as Node3D
	var camera: Camera3D = rig["camera"] as Camera3D

	var front_brush: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	var behind_brush: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	var straddle_brush: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 1.0, "height": 1.0, "depth": 6.0, "centered_y": true}
	)
	front_brush.position = Vector3(0.0, 0.0, 0.0)
	behind_brush.position = Vector3(0.0, 0.0, 15.0)
	straddle_brush.position = Vector3(2.0, 0.0, 10.0)
	scene_root.add_child(front_brush)
	scene_root.add_child(behind_brush)
	scene_root.add_child(straddle_brush)

	var tool: MolotokBrushTool = MolotokBrushTool.new()
	var state: MolotokSelectionState = tool.get_selection_state()

	# Full-viewport marquee in VERTEX, EDGE, and FACE modes must skip behind_brush
	# and enclosed edge mode must not select edges with an endpoint behind the camera
	for mode_val: int in [
		int(MolotokBrushTool.ToolMode.VERTEX),
		int(MolotokBrushTool.ToolMode.EDGE),
		int(MolotokBrushTool.ToolMode.FACE_PUSH_PULL),
	]:
		tool.set_mode(mode_val)
		_dispatch_marquee_drag(tool, camera, scene_root, Vector2(5.0, 5.0), Vector2(795.0, 595.0))
		assert_eq(
			state.get_vertices(behind_brush).size(),
			0,
			"Behind-camera brush vertices must never be selected."
		)
		assert_eq(
			state.get_edges(behind_brush).size(),
			0,
			"Behind-camera brush edges must never be selected."
		)
		assert_eq(
			state.get_faces(behind_brush).size(),
			0,
			"Behind-camera brush faces must never be selected."
		)
		if mode_val == int(MolotokBrushTool.ToolMode.EDGE):
			assert_lt(
				state.get_edges(straddle_brush).size(),
				12,
				"Enclosed edge marquee must skip straddling edges with behind-camera endpoints."
			)
		elif mode_val == int(MolotokBrushTool.ToolMode.FACE_PUSH_PULL):
			assert_lt(
				state.get_faces(straddle_brush).size(),
				6,
				"Enclosed face marquee must skip straddling faces with behind-camera vertices."
			)

	# Alt+LMB in empty space must pass through for camera orbit
	tool.set_mode(int(MolotokBrushTool.ToolMode.VERTEX))
	var alt_press: InputEventMouseButton = InputEventMouseButton.new()
	alt_press.button_index = MOUSE_BUTTON_LEFT
	alt_press.pressed = true
	alt_press.alt_pressed = true
	alt_press.position = Vector2(10.0, 10.0)
	var alt_res: int = tool.handle_3d_input(camera, alt_press, scene_root, null, null)
	assert_eq(
		alt_res,
		EditorPlugin.AFTER_GUI_INPUT_PASS,
		"Alt+LMB in empty space must pass through to camera orbit."
	)
	assert_false(tool.is_marquee_dragging(), "Alt+LMB must not start a marquee drag.")

	# Pre-select vertex 0 on front_brush, then start marquee and cancel with RMB
	state.set_vertices(front_brush, [0], true)
	var start_mb: InputEventMouseButton = InputEventMouseButton.new()
	start_mb.button_index = MOUSE_BUTTON_LEFT
	start_mb.pressed = true
	start_mb.position = Vector2(700.0, 10.0)
	tool.handle_3d_input(camera, start_mb, scene_root, null, null)

	var drag_motion: InputEventMouseMotion = InputEventMouseMotion.new()
	drag_motion.position = Vector2(100.0, 500.0)
	tool.handle_3d_input(camera, drag_motion, scene_root, null, null)
	assert_true(tool.is_marquee_dragging(), "Marquee drag should be active after empty LMB press.")
	assert_true(tool.is_any_drag_active(), "is_any_drag_active should include marquee drag.")
	assert_true(tool.is_marquee_touching(), "Right-to-left drag should report touching mode.")
	assert_eq(tool.get_marquee_camera(), camera, "Marquee camera should match originating camera.")
	assert_eq(
		tool.get_marquee_rect(),
		Rect2(100.0, 10.0, 600.0, 490.0),
		"Marquee rect should be normalized."
	)

	var rmb_cancel: InputEventMouseButton = InputEventMouseButton.new()
	rmb_cancel.button_index = MOUSE_BUTTON_RIGHT
	rmb_cancel.pressed = true
	rmb_cancel.position = Vector2(100.0, 500.0)
	tool.handle_3d_input(camera, rmb_cancel, scene_root, null, null)
	assert_false(tool.is_marquee_dragging(), "RMB should cancel active marquee drag.")
	assert_eq(
		state.get_vertices(front_brush), [0], "RMB cancel should preserve prior vertex selection."
	)

	# Start marquee again and cancel with Escape
	tool.handle_3d_input(camera, start_mb, scene_root, null, null)
	tool.handle_3d_input(camera, drag_motion, scene_root, null, null)
	assert_true(tool.is_marquee_dragging(), "Marquee drag should restart cleanly.")

	var esc_ev: InputEventKey = InputEventKey.new()
	esc_ev.pressed = true
	esc_ev.keycode = KEY_ESCAPE
	tool.handle_3d_input(camera, esc_ev, scene_root, null, null)
	assert_false(tool.is_marquee_dragging(), "Escape should cancel active marquee drag.")
	assert_eq(
		state.get_vertices(front_brush),
		[0],
		"Escape cancel should preserve prior vertex selection."
	)
	tool.cleanup()
	await get_tree().process_frame
