@tool
class_name MolotokBrushGizmoPlugin
extends EditorNode3DGizmoPlugin
## 3D editor gizmo providing viewport click-picking and clean n-gon wireframe for Molotok brushes.

## Gizmo material name for unselected brush wireframes.
const MAT_WIRE_IDLE: String = "wireframe_idle"

## Gizmo material name for selected brush wireframes.
const MAT_WIRE_SELECTED: String = "wireframe_selected"

## Gizmo material name for N-gon (>4 vertex face) warning perimeter overlay.
const MAT_NGON_WARNING: String = "ngon_warning"

## Small outward normal offset (meters) so N-gon warning lines do not Z-fight with faces.
const NGON_NORMAL_OFFSET: float = 0.004

var _show_ngon_overlay: bool = false


## Registers wireframe and N-gon warning materials used for brush overlays.
func _init() -> void:
	create_material(MAT_WIRE_IDLE, Color(0.25, 0.85, 1.0, 0.45))
	create_material(MAT_WIRE_SELECTED, Color(1.0, 0.78, 0.18, 0.95))
	create_material(MAT_NGON_WARNING, Color(1.0, 0.22, 0.18, 0.95))


## Enables or disables highlighting of faces with more than 4 vertices.
func set_show_ngon_overlay(enabled: bool) -> void:
	_show_ngon_overlay = enabled


## Returns true when the N-gon warning overlay pass is enabled.
func is_show_ngon_overlay_enabled() -> bool:
	return _show_ngon_overlay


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

	if _show_ngon_overlay:
		var ngon_mat: Material = get_material(MAT_NGON_WARNING, gizmo)
		var ngon_lines: PackedVector3Array = build_ngon_wireframe(brush)
		if not ngon_lines.is_empty() and is_instance_valid(ngon_mat):
			gizmo.add_lines(ngon_lines, ngon_mat, false)


## Builds perimeter warning lines for every N-gon (>4 vertex) face on [param brush].
static func build_ngon_wireframe(brush: MolotokBrush) -> PackedVector3Array:
	var lines: PackedVector3Array = PackedVector3Array()
	if not is_instance_valid(brush):
		return lines
	var v_count: int = brush.vertices.size()
	for f_idx: int in brush.get_ngon_face_indices():
		var loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(brush.faces[f_idx])
		var n: int = loop.size()
		if n <= 4:
			continue
		var norm_off: Vector3 = brush.get_face_normal(f_idx) * NGON_NORMAL_OFFSET
		for i: int in range(n):
			var a: int = loop[i]
			var b: int = loop[(i + 1) % n]
			if a >= 0 and a < v_count and b >= 0 and b < v_count:
				lines.append(brush.vertices[a] + norm_off)
				lines.append(brush.vertices[b] + norm_off)
	return lines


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
