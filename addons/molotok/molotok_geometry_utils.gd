@tool
class_name MolotokGeometryUtils
extends RefCounted
## Shared geometry, collider, triangle-orientation, and dictionary helpers for Molotok.


## Runs VHACD convex decomposition via a temporary [MeshInstance3D] and returns convex shapes.
static func decompose_convex_shapes_vhacd(mesh: ArrayMesh) -> Array[Shape3D]:
	var shapes: Array[Shape3D] = []
	if not is_instance_valid(mesh):
		return shapes
	var temp_mi: MeshInstance3D = MeshInstance3D.new()
	temp_mi.mesh = mesh
	var settings: MeshConvexDecompositionSettings = MeshConvexDecompositionSettings.new()
	settings.max_concavity = 0.01
	settings.resolution = 200000
	settings.min_volume_per_convex_hull = 0.0001
	settings.max_convex_hulls = 16
	temp_mi.create_multiple_convex_collisions(settings)
	for child: Node in temp_mi.get_children():
		if child is StaticBody3D:
			for sub: Node in child.get_children():
				if sub is CollisionShape3D:
					var cs: CollisionShape3D = sub as CollisionShape3D
					if cs.shape is ConvexPolygonShape3D:
						shapes.append(cs.shape)
	temp_mi.free()
	if shapes.is_empty():
		var fallback: ConvexPolygonShape3D = mesh.create_convex_shape(true, true)
		if is_instance_valid(fallback):
			shapes.append(fallback)
	return shapes


## Removes excess numbered collider children starting at [param start_idx] with tree-safe freeing.
static func prune_stale_colliders(parent: Node, prefix: String, start_idx: int) -> void:
	if not is_instance_valid(parent):
		return
	var stale_idx: int = start_idx
	while true:
		var stale_name: String = "%s%d" % [prefix, stale_idx]
		var stale_node: Node = parent.get_node_or_null(stale_name)
		if not is_instance_valid(stale_node):
			break
		parent.remove_child(stale_node)
		if parent.is_inside_tree():
			stale_node.queue_free()
		else:
			stale_node.free()
		stale_idx += 1


## Checks triangle degeneracy and orients winding to [param expected_normal].
## Returns an empty [PackedVector3Array] if degenerate, or [p0, p1, p2, normal] otherwise.
static func orient_triangle(
	v0: Vector3,
	v1: Vector3,
	v2: Vector3,
	expected_normal: Vector3,
) -> PackedVector3Array:
	var cross_n: Vector3 = (v2 - v0).cross(v1 - v0)
	if cross_n.length_squared() < 1e-10:
		return PackedVector3Array()
	var norm: Vector3 = cross_n.normalized()
	var p0: Vector3 = v0
	var p1: Vector3 = v1
	var p2: Vector3 = v2
	if norm.dot(expected_normal) < 0.0:
		p1 = v2
		p2 = v1
		norm = -norm
	return PackedVector3Array([p0, p1, p2, norm])


## Safely reads a float field from [param dict] without Variant cast warnings.
static func get_float(dict: Dictionary, key: String, fallback: float) -> float:
	var raw: Variant = dict.get(key, fallback)
	if raw is float:
		return raw
	if raw is int:
		return float(raw)
	return fallback


## Safely reads an int field from [param dict] without Variant cast warnings.
static func get_int(dict: Dictionary, key: String, fallback: int) -> int:
	var raw: Variant = dict.get(key, fallback)
	if raw is int:
		return raw
	if raw is float:
		return int(raw)
	return fallback
