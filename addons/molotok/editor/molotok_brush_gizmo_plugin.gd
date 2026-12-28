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


## Attaches this gizmo to [MolotokBrush] nodes.
func _has_gizmo(for_node_3d: Node3D) -> bool:
	return for_node_3d is MolotokBrush


## Populates viewport picking triangles and n-gon perimeter lines without internal diagonals.
func _redraw(gizmo: EditorNode3DGizmo) -> void:
	gizmo.clear()
	var node: Node3D = gizmo.get_node_3d()
	if not is_instance_valid(node) or not (node is MolotokBrush):
		return

	var is_selected: bool = _is_node_selected(node)
	var mat_name: String = MAT_WIRE_SELECTED if is_selected else MAT_WIRE_IDLE
	var line_mat: Material = get_material(mat_name, gizmo)

	var brush: MolotokBrush = node as MolotokBrush
	var tri_mesh: TriangleMesh = brush.get_mesh_triangle_mesh()
	if is_instance_valid(tri_mesh):
		gizmo.add_collision_triangles(tri_mesh)
	var lines: PackedVector3Array = _build_brush_wireframe(brush)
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


## Returns true when [param node] is currently in Godot's EditorSelection.
func _is_node_selected(node: Node3D) -> bool:
	if not Engine.is_editor_hint():
		return false
	var sel: EditorSelection = EditorInterface.get_selection()
	if not is_instance_valid(sel):
		return false
	return sel.get_selected_nodes().has(node)
