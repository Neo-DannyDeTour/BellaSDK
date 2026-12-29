## Unit tests for MolotokPipe procedural sweep geometry, bends, UVs, and cylinder collision.
class_name TestMolotokPipe
extends GutTest


## Helper counting CollisionShape3D children on a MolotokPipe instance.
func _get_collision_shapes(pipe: MolotokPipe) -> Array[CollisionShape3D]:
	var shapes: Array[CollisionShape3D] = []
	for child: Node in pipe.get_children():
		if child is CollisionShape3D:
			shapes.append(child as CollisionShape3D)
	return shapes


## Helper returning the generated ArrayMesh from a MolotokPipe instance.
func _get_pipe_mesh(pipe: MolotokPipe) -> ArrayMesh:
	var mesh_inst: MeshInstance3D = pipe.get_node_or_null("PipeMesh") as MeshInstance3D
	if not is_instance_valid(mesh_inst):
		return null
	return mesh_inst.mesh as ArrayMesh


## Helper computing total polyline arc length of a PackedVector3Array.
func _polyline_length(pts: PackedVector3Array) -> float:
	var total: float = 0.0
	for idx: int in range(pts.size() - 1):
		total += pts[idx].distance_to(pts[idx + 1])
	return total


## Frees test children before waiting a frame so deferred frees settle before orphan checks.
func after_each() -> void:
	for child: Node in get_children():
		if child != _awaiter and is_instance_valid(child) and not child.is_queued_for_deletion():
			child.queue_free()
	await get_tree().process_frame


## Verifies empty and 1-point pipes emit no mesh surfaces, no collisions, and no errors.
func test_empty_and_single_point_produce_empty_mesh_and_no_collisions() -> void:
	var pipe: MolotokPipe = MolotokPipe.new()
	add_child_autofree(pipe)

	var mesh_empty: ArrayMesh = _get_pipe_mesh(pipe)
	var surf_empty: int = mesh_empty.get_surface_count() if is_instance_valid(mesh_empty) else 0
	assert_eq(surf_empty, 0, "Empty pipe should have 0 surfaces.")
	assert_eq(_get_collision_shapes(pipe).size(), 0, "Empty pipe should have 0 collision shapes.")
	assert_true(pipe.get_centerline().is_empty(), "Empty pipe centerline should be empty.")
	assert_null(pipe.get_mesh_triangle_mesh(), "Empty pipe TriangleMesh should be null.")

	pipe.points = PackedVector3Array([Vector3(1.0, 2.0, 3.0)])
	var mesh_one: ArrayMesh = _get_pipe_mesh(pipe)
	var surf_one: int = mesh_one.get_surface_count() if is_instance_valid(mesh_one) else 0
	assert_eq(surf_one, 0, "Single-point pipe should have 0 surfaces.")
	assert_eq(
		_get_collision_shapes(pipe).size(), 0, "Single-point pipe should have 0 collision shapes."
	)
	assert_true(pipe.get_centerline().is_empty(), "Single-point centerline should be empty.")


## Verifies 2-point straight pipe vertex count, 1 cylinder collider, layers, and AABB bounds.
func test_two_points_straight_vertex_count_cylinder_and_aabb() -> void:
	var pipe: MolotokPipe = MolotokPipe.new()
	pipe.radius = 0.2
	pipe.sides = 12
	pipe.end_caps = true
	pipe.points = PackedVector3Array([Vector3.ZERO, Vector3(4.0, 0.0, 0.0)])
	add_child_autofree(pipe)

	assert_eq(pipe.collision_layer, 1, "Pipe must use physics layer 1 (Environment).")
	assert_eq(pipe.collision_mask, 0, "Pipe static body must use collision_mask 0.")

	var mesh: ArrayMesh = _get_pipe_mesh(pipe)
	assert_not_null(mesh, "2-point pipe should build an ArrayMesh.")
	assert_eq(mesh.get_surface_count(), 1, "Pipe mesh should have 1 surface.")

	var arrays: Array = mesh.surface_get_arrays(0)
	var raw_verts: Variant = arrays[Mesh.ARRAY_VERTEX]
	assert_true(raw_verts is PackedVector3Array, "Surface should expose vertex array.")
	var verts: PackedVector3Array = (
		raw_verts if raw_verts is PackedVector3Array else PackedVector3Array()
	)
	var expected_tube_verts: int = (pipe.sides + 1) * 2
	var expected_cap_verts: int = (pipe.sides + 1) * 2
	assert_eq(
		verts.size(),
		expected_tube_verts + expected_cap_verts,
		"Capped straight pipe vert count should equal (sides+1)*2 + caps."
	)

	var aabb: AABB = mesh.get_aabb()
	assert_almost_eq(aabb.size.x, 4.0, 0.001, "AABB length should match segment length.")
	assert_almost_eq(aabb.size.y, 0.4, 0.001, "AABB Y diameter should match 2 * radius.")
	assert_almost_eq(aabb.size.z, 0.4, 0.001, "AABB Z diameter should match 2 * radius.")

	var cols: Array[CollisionShape3D] = _get_collision_shapes(pipe)
	assert_eq(cols.size(), 1, "Straight pipe should create 1 CylinderShape3D.")
	assert_true(cols[0].shape is CylinderShape3D, "Collider shape must be CylinderShape3D.")
	var cyl: CylinderShape3D = cols[0].shape as CylinderShape3D
	assert_almost_eq(cyl.radius, 0.2, 0.0001, "Cylinder radius should match pipe radius.")
	assert_almost_eq(cyl.height, 4.0, 0.001, "Cylinder height should match straight run length.")
	assert_almost_eq(
		cols[0].transform.origin.distance_to(Vector3(2.0, 0.0, 0.0)),
		0.0,
		0.001,
		"Cylinder should sit at segment midpoint."
	)

	pipe.end_caps = false
	var open_mesh: ArrayMesh = _get_pipe_mesh(pipe)
	var open_arrays: Array = open_mesh.surface_get_arrays(0)
	var raw_open: Variant = open_arrays[Mesh.ARRAY_VERTEX]
	var open_verts: PackedVector3Array = (
		raw_open if raw_open is PackedVector3Array else PackedVector3Array()
	)
	assert_eq(
		open_verts.size(),
		expected_tube_verts,
		"Uncapped straight pipe vert count should equal (sides+1)*2."
	)


## Verifies 90-degree L-shape centerline arc length and 2 straight-run cylinder colliders.
func test_l_shape_90_degree_centerline_length_and_two_cylinders() -> void:
	var seg_len: float = 2.0
	var bend_r: float = 0.4
	var pipe: MolotokPipe = MolotokPipe.new()
	pipe.bend_radius = bend_r
	pipe.bend_steps = 12
	pipe.points = PackedVector3Array(
		[
			Vector3(0.0, 0.0, 0.0),
			Vector3(seg_len, 0.0, 0.0),
			Vector3(seg_len, seg_len, 0.0),
		]
	)
	add_child_autofree(pipe)

	var centerline: PackedVector3Array = pipe.get_centerline()
	var actual_len: float = _polyline_length(centerline)
	var expected_len: float = (2.0 * seg_len) - (2.0 * bend_r) + (PI * bend_r * 0.5)
	assert_almost_eq(
		actual_len, expected_len, 0.01, "L-shape centerline length should match 2L - 2r + pi*r/2."
	)

	var cols: Array[CollisionShape3D] = _get_collision_shapes(pipe)
	assert_eq(cols.size(), 2, "L-shape pipe should create 2 straight-run cylinder colliders.")
	for col: CollisionShape3D in cols:
		assert_true(col.shape is CylinderShape3D, "Each L-shape collider must be CylinderShape3D.")
		var cyl: CylinderShape3D = col.shape as CylinderShape3D
		assert_almost_eq(
			cyl.height, seg_len - bend_r, 0.001, "Each straight run should exclude bend tangent."
		)


## Verifies oversized bend_radius clamps cleanly on short segments with zero self-overlap.
func test_bend_clamp_on_short_segment_prevents_self_overlap() -> void:
	var pipe: MolotokPipe = MolotokPipe.new()
	pipe.bend_radius = 2.0
	pipe.bend_steps = 6
	pipe.points = PackedVector3Array(
		[
			Vector3(0.0, 0.0, 0.0),
			Vector3(0.5, 0.0, 0.0),
			Vector3(0.5, 0.5, 0.0),
			Vector3(1.0, 0.5, 0.0),
		]
	)
	add_child_autofree(pipe)

	var centerline: PackedVector3Array = pipe.get_centerline()
	assert_gt(centerline.size(), 4, "Clamped bends should still produce rounded arc samples.")

	for idx: int in range(centerline.size() - 1):
		var cur_pt: Vector3 = centerline[idx]
		var next_pt: Vector3 = centerline[idx + 1]
		assert_true(
			next_pt.x >= cur_pt.x - 0.0001 and next_pt.y >= cur_pt.y - 0.0001,
			"Clamped fillet centerline must advance monotonically without doubling back."
		)
		assert_true(
			(
				cur_pt.x >= -0.0001
				and cur_pt.x <= 1.0001
				and cur_pt.y >= -0.0001
				and cur_pt.y <= 0.5001
			),
			"Fillet samples must stay within segment bounds."
		)


## Verifies collinear interior points pass straight through with no extra bend samples added.
func test_collinear_points_add_no_bend_samples() -> void:
	var pipe: MolotokPipe = MolotokPipe.new()
	pipe.bend_radius = 0.4
	pipe.bend_steps = 8
	pipe.points = PackedVector3Array(
		[
			Vector3(0.0, 0.0, 0.0),
			Vector3(2.0, 0.0, 0.0),
			Vector3(4.0, 0.0, 0.0),
		]
	)
	add_child_autofree(pipe)

	var centerline: PackedVector3Array = pipe.get_centerline()
	assert_eq(centerline.size(), 3, "Collinear corner should add zero bend arc samples.")
	assert_almost_eq(
		_polyline_length(centerline), 4.0, 0.001, "Collinear pipe length should remain exact."
	)


## Verifies consecutive duplicate points closer than MIN_POINT_DIST are skipped cleanly.
func test_duplicate_consecutive_points_are_skipped() -> void:
	var pipe: MolotokPipe = MolotokPipe.new()
	pipe.points = PackedVector3Array(
		[
			Vector3(0.0, 0.0, 0.0),
			Vector3(0.0, 0.0, 0.0),
			Vector3(0.0004, 0.0, 0.0),
			Vector3(3.0, 0.0, 0.0),
			Vector3(3.0, 0.0, 0.0003),
		]
	)
	add_child_autofree(pipe)

	var centerline: PackedVector3Array = pipe.get_centerline()
	assert_eq(centerline.size(), 2, "Duplicate consecutive points must be skipped.")
	assert_eq(_get_collision_shapes(pipe).size(), 1, "Deduplicated straight run has 1 cylinder.")


## Verifies metric UVs map U to circumference meters and V at path end to centerline length.
func test_metric_uv_v_matches_centerline_length() -> void:
	var pipe: MolotokPipe = MolotokPipe.new()
	pipe.radius = 0.25
	pipe.sides = 12
	pipe.bend_radius = 0.4
	pipe.bend_steps = 8
	pipe.end_caps = false
	pipe.points = PackedVector3Array(
		[
			Vector3(0.0, 0.0, 0.0),
			Vector3(2.0, 0.0, 0.0),
			Vector3(2.0, 3.0, 0.0),
		]
	)
	add_child_autofree(pipe)

	var expected_len: float = _polyline_length(pipe.get_centerline())
	var mesh: ArrayMesh = _get_pipe_mesh(pipe)
	var arrays: Array = mesh.surface_get_arrays(0)
	var raw_uvs: Variant = arrays[Mesh.ARRAY_TEX_UV]
	assert_true(raw_uvs is PackedVector2Array, "Pipe mesh must include UV array.")
	var uvs: PackedVector2Array = raw_uvs if raw_uvs is PackedVector2Array else PackedVector2Array()

	var ring_stride: int = pipe.sides + 1
	assert_almost_eq(uvs[0].x, 0.0, 0.001, "Ring start U should be 0.")
	assert_almost_eq(
		uvs[pipe.sides].x,
		TAU * pipe.radius,
		0.001,
		"Ring seam U should equal circumference meters."
	)
	assert_almost_eq(uvs[0].y, 0.0, 0.001, "Start ring V should be 0.")
	var last_v: float = uvs[uvs.size() - ring_stride].y
	assert_almost_eq(
		last_v, expected_len, 0.005, "End ring V should match centerline arc length in meters."
	)


## Verifies disabling collision_enabled removes all collision shapes and re-enabling restores them.
func test_collision_enabled_false_creates_zero_shapes() -> void:
	var pipe: MolotokPipe = MolotokPipe.new()
	pipe.points = PackedVector3Array([Vector3.ZERO, Vector3(3.0, 0.0, 0.0)])
	add_child_autofree(pipe)
	assert_eq(_get_collision_shapes(pipe).size(), 1, "Enabled collision should create 1 cylinder.")

	pipe.collision_enabled = false
	assert_eq(_get_collision_shapes(pipe).size(), 0, "collision_enabled=false must yield 0 shapes.")

	pipe.collision_enabled = true
	assert_eq(
		_get_collision_shapes(pipe).size(), 1, "Re-enabling collision_enabled restores shapes."
	)


## Verifies parallel-transport frames preserve normal continuity (> 0.99 dot) without 3D twist.
func test_parallel_transport_no_twist_normal_continuity() -> void:
	var pipe: MolotokPipe = MolotokPipe.new()
	pipe.sides = 12
	pipe.bend_radius = 0.5
	pipe.bend_steps = 16
	pipe.end_caps = false
	pipe.points = PackedVector3Array(
		[
			Vector3(0.0, 0.0, 0.0),
			Vector3(2.0, 0.0, 0.0),
			Vector3(2.0, 2.0, 0.0),
			Vector3(2.0, 2.0, 2.0),
			Vector3(0.0, 2.0, 2.0),
		]
	)
	add_child_autofree(pipe)

	var mesh: ArrayMesh = _get_pipe_mesh(pipe)
	var arrays: Array = mesh.surface_get_arrays(0)
	var raw_norms: Variant = arrays[Mesh.ARRAY_NORMAL]
	assert_true(raw_norms is PackedVector3Array, "Pipe mesh must expose vertex normals.")
	var norms: PackedVector3Array = (
		raw_norms if raw_norms is PackedVector3Array else PackedVector3Array()
	)

	var ring_stride: int = pipe.sides + 1
	var ring_count: int = int(norms.size() / float(ring_stride))
	assert_gt(ring_count, 20, "3D multi-bend path should produce sampled bend rings.")

	for r_idx: int in range(ring_count - 1):
		var n_prev: Vector3 = norms[r_idx * ring_stride]
		var n_cur: Vector3 = norms[(r_idx + 1) * ring_stride]
		var dot_val: float = n_prev.dot(n_cur)
		assert_gt(
			dot_val,
			0.99,
			(
				"Consecutive ring frame normals must stay continuous (dot=%.4f at ring %d)."
				% [dot_val, r_idx]
			)
		)


## Verifies flanges, mutators, TriangleMesh picking, and 180-degree reversal safety.
func test_flanges_mutators_triangle_mesh_and_reversal() -> void:
	var pipe: MolotokPipe = MolotokPipe.new()
	add_child_autofree(pipe)

	var i0: int = pipe.add_point(Vector3.ZERO)
	var i1: int = pipe.add_point(Vector3(2.0, 0.0, 0.0))
	assert_eq(i0, 0, "First add_point returns index 0.")
	assert_eq(i1, 1, "Second add_point returns index 1.")

	pipe.insert_point(1, Vector3(1.0, 0.0, 0.0))
	assert_eq(pipe.points.size(), 3, "insert_point inserts into points array.")
	pipe.set_point(1, Vector3(1.0, 1.0, 0.0))
	assert_eq(pipe.points[1], Vector3(1.0, 1.0, 0.0), "set_point updates control point.")
	assert_not_null(pipe.get_mesh_triangle_mesh(), "Valid pipe returns non-null TriangleMesh.")

	var base_aabb: AABB = _get_pipe_mesh(pipe).get_aabb()
	pipe.flanges = true
	var flange_aabb: AABB = _get_pipe_mesh(pipe).get_aabb()
	assert_gt(
		flange_aabb.size.z,
		base_aabb.size.z,
		"Enabling flanges should expand radial AABB by flange ring radius."
	)

	assert_true(pipe.remove_point(1), "remove_point returns true on valid index.")
	assert_false(pipe.remove_point(99), "remove_point returns false on out-of-range index.")
	assert_eq(pipe.points.size(), 2, "remove_point removes the targeted point.")

	pipe.flanges = false
	pipe.points = PackedVector3Array(
		[
			Vector3(0.0, 0.0, 0.0),
			Vector3(2.0, 0.0, 0.0),
			Vector3(0.0, 0.0, 0.0),
		]
	)
	var rev_mesh: ArrayMesh = _get_pipe_mesh(pipe)
	assert_not_null(rev_mesh, "180-degree reversal should produce a finite fallback mesh.")
	var rev_arrays: Array = rev_mesh.surface_get_arrays(0)
	var raw_rev_verts: Variant = rev_arrays[Mesh.ARRAY_VERTEX]
	var rev_verts: PackedVector3Array = (
		raw_rev_verts if raw_rev_verts is PackedVector3Array else PackedVector3Array()
	)
	for vert: Vector3 in rev_verts:
		assert_true(vert.is_finite(), "Reversal fallback vertices must all be finite.")


## Verifies outward CW triangle winding and pipe_material override vs default fallback.
func test_outward_winding_and_material_assignment() -> void:
	var pipe: MolotokPipe = MolotokPipe.new()
	pipe.end_caps = true
	pipe.flanges = true
	pipe.points = PackedVector3Array([Vector3.ZERO, Vector3(2.0, 0.0, 0.0)])
	add_child_autofree(pipe)

	var mesh: ArrayMesh = _get_pipe_mesh(pipe)
	assert_eq(
		mesh.surface_get_material(0),
		MolotokPipe.DEFAULT_PIPE_MATERIAL,
		"Null pipe_material should fall back to DEFAULT_PIPE_MATERIAL."
	)

	var arrays: Array = mesh.surface_get_arrays(0)
	var raw_verts: Variant = arrays[Mesh.ARRAY_VERTEX]
	var raw_norms: Variant = arrays[Mesh.ARRAY_NORMAL]
	var raw_indices: Variant = arrays[Mesh.ARRAY_INDEX]
	var verts: PackedVector3Array = (
		raw_verts if raw_verts is PackedVector3Array else PackedVector3Array()
	)
	var norms: PackedVector3Array = (
		raw_norms if raw_norms is PackedVector3Array else PackedVector3Array()
	)
	var indices: PackedInt32Array = (
		raw_indices if raw_indices is PackedInt32Array else PackedInt32Array()
	)
	assert_gt(indices.size(), 0, "Pipe mesh must be indexed.")

	var tri_count: int = int(indices.size() / 3.0)
	for t_idx: int in range(tri_count):
		var i0: int = indices[t_idx * 3]
		var i1: int = indices[t_idx * 3 + 1]
		var i2: int = indices[t_idx * 3 + 2]
		var face_n: Vector3 = (verts[i2] - verts[i0]).cross(verts[i1] - verts[i0])
		if face_n.length_squared() < 1e-10:
			continue
		var avg_n: Vector3 = (norms[i0] + norms[i1] + norms[i2]).normalized()
		assert_gt(
			face_n.normalized().dot(avg_n),
			0.5,
			"Triangle %d winding must face outward along vertex normals." % t_idx
		)

	var custom_mat: StandardMaterial3D = StandardMaterial3D.new()
	pipe.pipe_material = custom_mat
	var custom_mesh: ArrayMesh = _get_pipe_mesh(pipe)
	assert_eq(
		custom_mesh.surface_get_material(0),
		custom_mat,
		"Custom pipe_material should override default material on surface 0."
	)
