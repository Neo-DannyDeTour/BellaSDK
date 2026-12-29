@tool
class_name MolotokBrushGizmoPlugin
extends EditorNode3DGizmoPlugin
## 3D editor gizmo providing viewport click-picking and clean n-gon wireframe for Molotok brushes.

## Gizmo material name for unselected brush wireframes.
const MAT_WIRE_IDLE: String = "wireframe_idle"

## Gizmo material name for selected brush wireframes.
const MAT_WIRE_SELECTED: String = "wireframe_selected"

## Gizmo material name for soft-shaded brush edges in the Hard/Soft Edges overlay.
const MAT_EDGE_SOFT: String = "edge_soft"

## Gizmo material name for hard-shaded brush edges in the Hard/Soft Edges overlay.
const MAT_EDGE_HARD: String = "edge_hard"

var _show_hard_soft_overlay: bool = false
var _edge_mode_active: bool = false


## Registers wireframe and Hard/Soft edge overlay materials.
func _init() -> void:
	create_material(MAT_WIRE_IDLE, Color(0.25, 0.85, 1.0, 0.45))
	create_material(MAT_WIRE_SELECTED, Color(1.0, 0.78, 0.18, 0.95))
	create_material(MAT_EDGE_SOFT, Color(0.2, 0.92, 0.55, 0.95))
	create_material(MAT_EDGE_HARD, Color(1.0, 0.38, 0.18, 0.95))


## Enables or disables the viewport Hard/Soft Edges overlay.
func set_hard_soft_overlay_enabled(enabled: bool) -> void:
	_show_hard_soft_overlay = enabled


## Returns true when the explicit Hard/Soft Edges overlay toggle is enabled.
func is_hard_soft_overlay_enabled() -> bool:
	return _show_hard_soft_overlay


## Tracks whether Molotok Edge editing mode is active to auto-show soft vs hard edges.
func set_edge_mode_active(active: bool) -> void:
	_edge_mode_active = active


## Returns true when Molotok Edge editing mode is active.
func is_edge_mode_active() -> bool:
	return _edge_mode_active


## Returns true when gizmos should draw distinct soft and hard edge materials.
func is_showing_hard_soft_edges() -> bool:
	return _show_hard_soft_overlay or _edge_mode_active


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

	var brush: MolotokBrush = node as MolotokBrush
	var tri_mesh: TriangleMesh = brush.get_mesh_triangle_mesh()
	if is_instance_valid(tri_mesh):
		gizmo.add_collision_triangles(tri_mesh)

	if is_showing_hard_soft_edges():
		var classified: Dictionary = build_classified_wireframe(brush)
		var hard_lines: PackedVector3Array = classified["hard_lines"] as PackedVector3Array
		var soft_lines: PackedVector3Array = classified["soft_lines"] as PackedVector3Array
		var hard_mat: Material = get_material(MAT_EDGE_HARD, gizmo)
		var soft_mat: Material = get_material(MAT_EDGE_SOFT, gizmo)
		if not hard_lines.is_empty() and is_instance_valid(hard_mat):
			gizmo.add_lines(hard_lines, hard_mat, false)
		if not soft_lines.is_empty() and is_instance_valid(soft_mat):
			gizmo.add_lines(soft_lines, soft_mat, false)
		return

	var is_selected: bool = _is_node_selected(node)
	var mat_name: String = MAT_WIRE_SELECTED if is_selected else MAT_WIRE_IDLE
	var line_mat: Material = get_material(mat_name, gizmo)
	var lines: PackedVector3Array = _build_brush_wireframe(brush)
	if not lines.is_empty() and is_instance_valid(line_mat):
		gizmo.add_lines(lines, line_mat, false)


## Splits unique n-gon perimeter edges of [param brush] into hard_lines and soft_lines arrays.
static func build_classified_wireframe(brush: MolotokBrush) -> Dictionary:
	var hard_lines: PackedVector3Array = PackedVector3Array()
	var soft_lines: PackedVector3Array = PackedVector3Array()
	if not is_instance_valid(brush):
		return {"hard_lines": hard_lines, "soft_lines": soft_lines}

	var soft_set: Dictionary[Vector2i, bool] = {}
	for raw_se: Vector2i in brush.soft_edges:
		var canon: Vector2i = MolotokGeometryUtils.canonical_edge(raw_se)
		if canon.x >= 0:
			soft_set[canon] = true

	var edges: Array[Vector2i] = brush.get_unique_edges()
	var v_count: int = brush.vertices.size()
	for edge: Vector2i in edges:
		if edge.x >= 0 and edge.x < v_count and edge.y >= 0 and edge.y < v_count:
			var canon_e: Vector2i = Vector2i(mini(edge.x, edge.y), maxi(edge.x, edge.y))
			if soft_set.has(canon_e):
				soft_lines.append(brush.vertices[edge.x])
				soft_lines.append(brush.vertices[edge.y])
			else:
				hard_lines.append(brush.vertices[edge.x])
				hard_lines.append(brush.vertices[edge.y])
	return {"hard_lines": hard_lines, "soft_lines": soft_lines}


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
