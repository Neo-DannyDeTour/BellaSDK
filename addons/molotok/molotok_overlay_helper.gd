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


## Formats a non-negative metric length with two decimal places.
static func format_meters(value: float) -> String:
	var clean: float = 0.0 if absf(value) < 0.0005 else value
	return "%.2fm" % clean


## Formats a signed metric delta with explicit sign and two decimal places.
static func format_signed_meters(value: float) -> String:
	if absf(value) < 0.0005:
		return "+0.00m"
	if value > 0.0:
		return "+%.2fm" % value
	return "%.2fm" % value


## Builds live creation dimension readout summary and world-anchored badge labels.
static func build_create_dimension_readout(
	mode_kind: StringName,
	center: Vector3,
	rot_basis: Basis,
	params: Dictionary,
	default_step: float,
	default_height: float,
) -> Dictionary:
	if mode_kind == &"cylinder":
		var cyl_r: float = MolotokGeometryUtils.get_float(params, "radius", 0.25)
		var cyl_h: float = MolotokGeometryUtils.get_float(params, "height", 2.0)
		var cyl_labels: Array[Dictionary] = [
			{
				"text": "R %s" % format_meters(cyl_r),
				"world_pos": center + rot_basis * Vector3(cyl_r * 0.5, cyl_h, 0.0),
			},
			{
				"text": "H %s" % format_meters(cyl_h),
				"world_pos": center + rot_basis * Vector3(cyl_r, cyl_h * 0.5, 0.0),
			},
		]
		return {
			"summary": "R %s x H %s" % [format_meters(cyl_r), format_meters(cyl_h)],
			"labels": cyl_labels,
		}

	if mode_kind == &"sphere":
		var sph_r: float = MolotokGeometryUtils.get_float(params, "radius", 0.25)
		var sph_summary: String = "R %s" % format_meters(sph_r)
		var sph_labels: Array[Dictionary] = [
			{
				"text": sph_summary,
				"world_pos": center + rot_basis * Vector3(sph_r * 0.5, sph_r, 0.0),
			},
		]
		return {"summary": sph_summary, "labels": sph_labels}

	var w: float = MolotokGeometryUtils.get_float(params, "width", default_step)
	var d: float = MolotokGeometryUtils.get_float(params, "depth", default_step)
	var h: float = (
		MolotokGeometryUtils.get_float(params, "thickness", default_step)
		if mode_kind == &"floor"
		else MolotokGeometryUtils.get_float(params, "height", default_height)
	)
	var summary: String = "%s x %s x %s" % [format_meters(w), format_meters(h), format_meters(d)]
	if mode_kind == &"stairs":
		var steps_cnt: int = MolotokGeometryUtils.get_int(params, "steps", 2)
		summary = "%s (%d steps)" % [summary, steps_cnt]
	var labels: Array[Dictionary] = [
		{
			"text": "W %s" % format_meters(w),
			"world_pos": center + rot_basis * Vector3(0.0, h, d * 0.5),
		},
		{
			"text": "H %s" % format_meters(h),
			"world_pos": center + rot_basis * Vector3(w * 0.5, h * 0.5, d * 0.5),
		},
		{
			"text": "D %s" % format_meters(d),
			"world_pos": center + rot_basis * Vector3(w * 0.5, h, 0.0),
		},
	]
	return {"summary": summary, "labels": labels}


## Builds live vertex drag dimension readout summary and badge label.
static func build_vertex_dimension_readout(
	delta_world: Vector3,
	snapped_world: Vector3,
) -> Dictionary:
	var dist: float = delta_world.length()
	var summary: String = (
		"Vertex %s (%s, %s, %s)"
		% [
			format_meters(dist),
			format_signed_meters(delta_world.x),
			format_signed_meters(delta_world.y),
			format_signed_meters(delta_world.z),
		]
	)
	var labels: Array[Dictionary] = [{"text": format_meters(dist), "world_pos": snapped_world}]
	return {"summary": summary, "labels": labels}


## Builds live edge drag dimension readout summary and badge label.
static func build_edge_dimension_readout(
	wa: Vector3,
	wb: Vector3,
	delta_world: Vector3,
) -> Dictionary:
	var badge_text: String = (
		"L %s | d %s" % [format_meters(wa.distance_to(wb)), format_meters(delta_world.length())]
	)
	var labels: Array[Dictionary] = [{"text": badge_text, "world_pos": (wa + wb) * 0.5}]
	return {"summary": "Edge %s" % badge_text, "labels": labels}


## Builds live Push/Pull face extrusion readout summary and badge label.
static func build_push_pull_dimension_readout(snapped_d: float, anchor: Vector3) -> Dictionary:
	var delta_label: String = format_signed_meters(snapped_d)
	var labels: Array[Dictionary] = [{"text": delta_label, "world_pos": anchor}]
	return {"summary": "Extrude %s" % delta_label, "labels": labels}


## Returns a shallow copy of a live dimension readout dictionary with active flag normalized.
static func copy_dimension_readout(readout: Dictionary) -> Dictionary:
	var summary: String = str(readout.get("summary", ""))
	var raw_labels: Variant = readout.get("labels", [])
	var labels_copy: Array[Dictionary] = []
	if raw_labels is Array:
		for entry: Variant in raw_labels as Array:
			if entry is Dictionary:
				labels_copy.append((entry as Dictionary).duplicate())
	return {
		"active": not summary.is_empty() or not labels_copy.is_empty(),
		"summary": summary,
		"labels": labels_copy,
	}
