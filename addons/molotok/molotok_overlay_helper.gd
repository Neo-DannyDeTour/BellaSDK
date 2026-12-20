@tool
class_name MolotokOverlayHelper
extends RefCounted
## Manages a temporary 3D [ImmediateMesh] wireframe overlay node and line/cross emission.

var _node_name: StringName = &"MolotokOverlay"
var _mesh_inst: MeshInstance3D = null
var _material: StandardMaterial3D = null


## Creates an overlay helper that names its temporary [MeshInstance3D] [param node_name].
func _init(node_name: StringName = &"MolotokOverlay") -> void:
	_node_name = node_name


## Ensures the temporary [MeshInstance3D] overlay exists under [param edited_root].
func ensure_node(edited_root: Node) -> MeshInstance3D:
	if not is_instance_valid(edited_root):
		return null
	if is_instance_valid(_mesh_inst):
		if _mesh_inst.get_parent() == edited_root:
			return _mesh_inst
		clear()
	var inst: MeshInstance3D = MeshInstance3D.new()
	inst.name = _node_name
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	inst.mesh = ImmediateMesh.new()
	edited_root.add_child(inst)
	_mesh_inst = inst
	return inst


## Removes and frees any active 3D overlay [MeshInstance3D].
func clear() -> void:
	if is_instance_valid(_mesh_inst):
		var in_tree: bool = _mesh_inst.is_inside_tree()
		var parent_node: Node = _mesh_inst.get_parent()
		if is_instance_valid(parent_node):
			parent_node.remove_child(_mesh_inst)
		if in_tree:
			_mesh_inst.queue_free()
		else:
			_mesh_inst.free()
	_mesh_inst = null


## Returns or creates the cached unshaded vertex-colored overlay line material.
func get_material() -> StandardMaterial3D:
	if is_instance_valid(_material):
		return _material
	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.vertex_color_use_as_albedo = true
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return _material


## Emits one colored 3D line segment from [param a] to [param b] into [param imm].
static func emit_line(imm: ImmediateMesh, a: Vector3, b: Vector3, color: Color) -> void:
	imm.surface_set_color(color)
	imm.surface_add_vertex(a)
	imm.surface_set_color(color)
	imm.surface_add_vertex(b)


## Emits a 3-axis cross marker of half-size [param radius] centered at [param center].
static func emit_cross(imm: ImmediateMesh, center: Vector3, radius: float, color: Color) -> void:
	emit_line(imm, center - Vector3(radius, 0.0, 0.0), center + Vector3(radius, 0.0, 0.0), color)
	emit_line(imm, center - Vector3(0.0, radius, 0.0), center + Vector3(0.0, radius, 0.0), color)
	emit_line(imm, center - Vector3(0.0, 0.0, radius), center + Vector3(0.0, 0.0, radius), color)
