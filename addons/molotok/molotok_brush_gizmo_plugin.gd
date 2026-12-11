@tool
class_name MolotokBrushGizmoPlugin
extends EditorNode3DGizmoPlugin
## 3D editor gizmo providing viewport click-picking and clean n-gon wireframe for Molotok brushes.

## Gizmo material name for unselected brush wireframes.
const MAT_WIRE_IDLE: String = "wireframe_idle"

## Gizmo material name for selected brush wireframes.
const MAT_WIRE_SELECTED: String = "wireframe_selected"


## Registers wireframe materials used for unselected and selected brushes.
func _init() -> void:
	create_material(MAT_WIRE_IDLE, Color(0.25, 0.85, 1.0, 0.45))
	create_material(MAT_WIRE_SELECTED, Color(1.0, 0.78, 0.18, 0.95))


## Returns the human-readable gizmo name shown in Godot's viewport gizmo menu.
func _get_gizmo_name() -> String:
	return "MolotokBrush"


## Attaches this gizmo to both [MolotokBrush] and legacy [MolotokWallBrush] nodes.
func _has_gizmo(for_node_3d: Node3D) -> bool:
	return for_node_3d is MolotokBrush or for_node_3d is MolotokWallBrush


## Populates viewport picking triangles and n-gon perimeter lines without internal diagonals.
func _redraw(gizmo: EditorNode3DGizmo) -> void:
	gizmo.clear()
	var node: Node3D = gizmo.get_node_3d()
	if not is_instance_valid(node):
		return

	var is_selected: bool = _is_node_selected(node)
	var mat_name: String = MAT_WIRE_SELECTED if is_selected else MAT_WIRE_IDLE
	var line_mat: Material = get_material(mat_name, gizmo)

	if node is MolotokBrush:
		var brush: MolotokBrush = node as MolotokBrush
		var tri_mesh: TriangleMesh = brush.get_mesh_triangle_mesh()
		if is_instance_valid(tri_mesh):
			gizmo.add_collision_triangles(tri_mesh)
		var lines: PackedVector3Array = _build_brush_wireframe(brush)
		if not lines.is_empty() and is_instance_valid(line_mat):
			gizmo.add_lines(lines, line_mat, false)
		return

	if node is MolotokWallBrush:
		var wall: MolotokWallBrush = node as MolotokWallBrush
		var tri_mesh: TriangleMesh = wall.get_mesh_triangle_mesh()
		if is_instance_valid(tri_mesh):
			gizmo.add_collision_triangles(tri_mesh)
		var lines: PackedVector3Array = _build_wall_wireframe(wall)
		if not lines.is_empty() and is_instance_valid(line_mat):
			gizmo.add_lines(lines, line_mat, false)


## Builds clean n-gon perimeter edges for a [MolotokBrush].
func _build_brush_wireframe(brush: MolotokBrush) -> PackedVector3Array:
	var lines: PackedVector3Array = PackedVector3Array()
	var edges: Array[Vector2i] = brush.get_unique_edges()
	var v_count: int = brush.vertices.size()
	for edge: Vector2i in edges:
		if edge.x >= 0 and edge.x < v_count and edge.y >= 0 and edge.y < v_count:
			lines.append(brush.vertices[edge.x])
			lines.append(brush.vertices[edge.y])
	return lines


## Builds clean box and cut perimeter edges for a legacy [MolotokWallBrush].
func _build_wall_wireframe(wall: MolotokWallBrush) -> PackedVector3Array:
	var lines: PackedVector3Array = PackedVector3Array()
	var hw: float = wall.wall_width * 0.5
	var hh: float = wall.wall_height
	var hd: float = wall.wall_depth * 0.5

	var b0: Vector3 = Vector3(-hw, 0.0, -hd)
	var b1: Vector3 = Vector3(hw, 0.0, -hd)
	var b2: Vector3 = Vector3(hw, 0.0, hd)
	var b3: Vector3 = Vector3(-hw, 0.0, hd)
	var t0: Vector3 = Vector3(-hw, hh, -hd)
	var t1: Vector3 = Vector3(hw, hh, -hd)
	var t2: Vector3 = Vector3(hw, hh, hd)
	var t3: Vector3 = Vector3(-hw, hh, hd)

	_append_seg(lines, b0, b1)
	_append_seg(lines, b1, b2)
	_append_seg(lines, b2, b3)
	_append_seg(lines, b3, b0)
	_append_seg(lines, t0, t1)
	_append_seg(lines, t1, t2)
	_append_seg(lines, t2, t3)
	_append_seg(lines, t3, t0)
	_append_seg(lines, b0, t0)
	_append_seg(lines, b1, t1)
	_append_seg(lines, b2, t2)
	_append_seg(lines, b3, t3)
	return lines


## Appends one line segment from [param a] to [param b] into [param lines].
func _append_seg(lines: PackedVector3Array, a: Vector3, b: Vector3) -> void:
	lines.append(a)
	lines.append(b)


## Returns true when [param node] is currently in Godot's EditorSelection.
func _is_node_selected(node: Node3D) -> bool:
	if not Engine.is_editor_hint():
		return false
	var sel: EditorSelection = EditorInterface.get_selection()
	if not is_instance_valid(sel):
		return false
	return sel.get_selected_nodes().has(node)
