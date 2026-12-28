@tool
## Generates a multi-strand sagging catenary cable bundle [ArrayMesh] along a [Curve3D].
##
## Attach to a [Path3D] node and place control points along walls or between electrical boxes.
## Rebuilds purely on property changes and [signal Curve3D.changed] with zero per-frame cost.
class_name CatenaryWireBundle
extends Path3D

## Default ribbed black rubber cable material preloaded for zero-config placement.
const DEFAULT_CABLE_MATERIAL: Material = preload(
	"res://assets/materials/ribbed_black_cable_rubber/ribbed_black_cable_rubber.tres"
)
## Number of radial sides per cable strand cross-section.
const RADIAL_SIDES: int = 6
## Managed child [MeshInstance3D] node name.
const MESH_NODE_NAME: StringName = &"CableMesh"

## Number of individual cable strands in the bundle.
@export_range(1, 8, 1) var wire_count: int = 3:
	set(value):
		wire_count = maxi(1, value)
		_request_rebuild()

## Maximum vertical catenary sag depth in meters at the midpoint of each span.
@export_range(0.0, 2.5, 0.01) var sag_depth: float = 0.25:
	set(value):
		sag_depth = maxf(0.0, value)
		_request_rebuild()

## Radius of each individual cable strand in meters.
@export_range(0.003, 0.05, 0.001) var wire_radius: float = 0.012:
	set(value):
		wire_radius = maxf(0.003, value)
		_request_rebuild()

## Radial spread distance between strands at mid-span in meters.
@export_range(0.0, 0.25, 0.005) var bundle_spread: float = 0.04:
	set(value):
		bundle_spread = maxf(0.0, value)
		_request_rebuild()

## Subdivision segments generated per control-point span.
@export_range(4, 32, 1) var segments_per_span: int = 12:
	set(value):
		segments_per_span = maxi(4, value)
		_request_rebuild()

## Material applied to the generated cable bundle mesh.
@export var cable_material: Material = DEFAULT_CABLE_MATERIAL:
	set(value):
		cable_material = value
		_apply_material()

var _mesh_instance: MeshInstance3D = null
var _connected_curve: Curve3D = null


## Initializes the child [MeshInstance3D], connects [signal Curve3D.changed], and builds mesh.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	_ensure_mesh_instance()
	_connect_curve_signal()
	rebuild_mesh()


## Disconnects the [signal Curve3D.changed] callback when leaving the scene tree.
func _exit_tree() -> void:
	if is_instance_valid(_connected_curve):
		if _connected_curve.changed.is_connected(_on_curve_changed):
			_connected_curve.changed.disconnect(_on_curve_changed)
	_connected_curve = null


## Rebuilds the multi-strand sagging [ArrayMesh] from the current [member Path3D.curve].
func rebuild_mesh() -> void:
	if not is_inside_tree():
		return
	_ensure_mesh_instance()
	if not is_instance_valid(_mesh_instance):
		return
	_connect_curve_signal()

	if curve == null or curve.point_count < 2:
		_mesh_instance.mesh = null
		return

	var vertices: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var uvs: PackedVector2Array = PackedVector2Array()
	var indices: PackedInt32Array = PackedInt32Array()

	for strand_idx: int in range(wire_count):
		_append_strand(strand_idx, vertices, normals, uvs, indices)

	if vertices.is_empty():
		_mesh_instance.mesh = null
		return

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices

	var array_mesh: ArrayMesh = ArrayMesh.new()
	array_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_mesh_instance.mesh = array_mesh
	_apply_material()


## Finds or creates the managed child [MeshInstance3D] on Render Layer 1.
func _ensure_mesh_instance() -> void:
	if is_instance_valid(_mesh_instance):
		return
	var existing: Node = get_node_or_null(NodePath(MESH_NODE_NAME))
	if existing is MeshInstance3D:
		_mesh_instance = existing as MeshInstance3D
	else:
		var created: MeshInstance3D = MeshInstance3D.new()
		created.name = MESH_NODE_NAME
		created.layers = 1
		created.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(created)
		_mesh_instance = created


## Connects [signal Curve3D.changed] on the active [member Path3D.curve].
func _connect_curve_signal() -> void:
	if _connected_curve == curve:
		return
	if is_instance_valid(_connected_curve):
		if _connected_curve.changed.is_connected(_on_curve_changed):
			_connected_curve.changed.disconnect(_on_curve_changed)
	_connected_curve = curve
	if is_instance_valid(_connected_curve):
		if not _connected_curve.changed.is_connected(_on_curve_changed):
			_connected_curve.changed.connect(_on_curve_changed)


## Rebuilds the bundle when [member Path3D.curve] control points are edited.
func _on_curve_changed() -> void:
	_request_rebuild()


## Guards and triggers a mesh rebuild when inside the scene tree.
func _request_rebuild() -> void:
	if not is_inside_tree():
		return
	rebuild_mesh()


## Applies [member cable_material] onto the managed [MeshInstance3D].
func _apply_material() -> void:
	if not is_inside_tree() or not is_instance_valid(_mesh_instance):
		return
	var active_mat: Material = cable_material if cable_material != null else DEFAULT_CABLE_MATERIAL
	_mesh_instance.material_override = active_mat


## Samples one sagging cable strand and appends its swept tube geometry to mesh buffers.
func _append_strand(
	strand_idx: int,
	vertices: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	indices: PackedInt32Array,
) -> void:
	var span_count: int = curve.point_count - 1
	var strand_angle: float = (
		(TAU * float(strand_idx)) / float(maxi(wire_count, 1)) if wire_count > 1 else 0.0
	)
	var spread_mag: float = bundle_spread if wire_count > 1 else 0.0
	var sag_scale: float = 1.0
	if wire_count > 1:
		var frac: float = float(strand_idx) / float(wire_count - 1)
		sag_scale = lerpf(0.84, 1.18, frac)
	var strand_radius: float = wire_radius * lerpf(0.88, 1.08, fmod(float(strand_idx) * 0.37, 1.0))

	var points: PackedVector3Array = PackedVector3Array()
	var total_pts: int = span_count * segments_per_span + 1
	points.resize(total_pts)

	var write_idx: int = 0
	for span_idx: int in range(span_count):
		var start_step: int = 0 if span_idx == 0 else 1
		for step: int in range(start_step, segments_per_span + 1):
			var t: float = float(step) / float(segments_per_span)
			var base_pt: Vector3 = curve.sample(span_idx, t)
			var sag_factor: float = 4.0 * t * (1.0 - t)
			var sag_vec: Vector3 = Vector3(0.0, -sag_depth * sag_scale * sag_factor, 0.0)
			var radial_scale: float = spread_mag * (0.25 + 0.75 * sag_factor)
			var spread_vec: Vector3 = Vector3(
				cos(strand_angle) * radial_scale,
				sin(strand_angle) * radial_scale * 0.5,
				sin(strand_angle) * radial_scale,
			)
			points[write_idx] = base_pt + sag_vec + spread_vec
			write_idx += 1

	_sweep_polyline(points, strand_radius, vertices, normals, uvs, indices)


## Sweeps a closed circular tube along a 3D polyline using parallel-transport frames.
func _sweep_polyline(
	points: PackedVector3Array,
	radius: float,
	vertices: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	indices: PackedInt32Array,
) -> void:
	var count: int = points.size()
	if count < 2:
		return

	var base_vert: int = vertices.size()
	var ring_stride: int = RADIAL_SIDES + 1
	var prev_tan: Vector3 = (points[1] - points[0]).normalized()
	if prev_tan.length_squared() < 1e-6:
		prev_tan = Vector3.RIGHT

	var ref_up: Vector3 = Vector3.UP if absf(prev_tan.y) < 0.92 else Vector3.FORWARD
	var frame_n: Vector3 = prev_tan.cross(ref_up).normalized()
	var frame_b: Vector3 = prev_tan.cross(frame_n).normalized()
	var dist_accum: float = 0.0

	for i: int in range(count):
		var pt: Vector3 = points[i]
		if i > 0:
			dist_accum += pt.distance_to(points[i - 1])

		var tangent: Vector3 = prev_tan
		if i == 0:
			var d0: Vector3 = points[1] - points[0]
			if d0.length_squared() > 1e-8:
				tangent = d0.normalized()
		elif i == count - 1:
			var d1: Vector3 = points[count - 1] - points[count - 2]
			if d1.length_squared() > 1e-8:
				tangent = d1.normalized()
		else:
			var d_in: Vector3 = (points[i] - points[i - 1]).normalized()
			var d_out: Vector3 = (points[i + 1] - points[i]).normalized()
			var sum_t: Vector3 = d_in + d_out
			if sum_t.length_squared() > 1e-8:
				tangent = sum_t.normalized()

		var rot_axis: Vector3 = prev_tan.cross(tangent)
		if rot_axis.length_squared() > 1e-10:
			var rot_angle: float = prev_tan.angle_to(tangent)
			var rot_basis: Basis = Basis(rot_axis.normalized(), rot_angle)
			frame_n = (rot_basis * frame_n).normalized()
		frame_b = tangent.cross(frame_n).normalized()
		frame_n = frame_b.cross(tangent).normalized()
		prev_tan = tangent

		for side: int in range(ring_stride):
			var u_frac: float = float(side) / float(RADIAL_SIDES)
			var ang: float = u_frac * TAU
			var radial_dir: Vector3 = (frame_n * cos(ang) + frame_b * sin(ang)).normalized()
			vertices.append(pt + radial_dir * radius)
			normals.append(radial_dir)
			uvs.append(Vector2(u_frac, dist_accum * 2.0))

	for i: int in range(count - 1):
		var r0: int = base_vert + i * ring_stride
		var r1: int = r0 + ring_stride
		for side: int in range(RADIAL_SIDES):
			var a: int = r0 + side
			var b: int = r0 + side + 1
			var c: int = r1 + side + 1
			var d: int = r1 + side
			indices.append(a)
			indices.append(b)
			indices.append(c)
			indices.append(a)
			indices.append(c)
			indices.append(d)
