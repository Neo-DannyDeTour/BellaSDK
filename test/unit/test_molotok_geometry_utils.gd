## Unit tests for [MolotokGeometryUtils] B-Rep geometry and face-dictionary helpers.
class_name TestMolotokGeometryUtils
extends GutTest


## Verifies MolotokGeometryUtils B-Rep geometry and face-dictionary helpers.
func test_geometry_utils_brep_and_face_helpers() -> void:
	# weld_spatial_vertex
	var welded_verts: PackedVector3Array = PackedVector3Array()
	var spatial_grid: Dictionary[Vector3i, Array] = {}
	var idx0: int = MolotokGeometryUtils.weld_spatial_vertex(
		Vector3(0.0, 0.0, 0.0), welded_verts, spatial_grid, 0.01
	)
	var idx1: int = MolotokGeometryUtils.weld_spatial_vertex(
		Vector3(0.004, -0.003, 0.002), welded_verts, spatial_grid, 0.01
	)
	var idx2: int = MolotokGeometryUtils.weld_spatial_vertex(
		Vector3(1.0, 0.0, 0.0), welded_verts, spatial_grid, 0.01
	)
	assert_eq(idx0, 0, "First welded vertex should get index 0.")
	assert_eq(idx1, 0, "Vertex within epsilon should weld to index 0.")
	assert_eq(idx2, 1, "Vertex outside epsilon should append at index 1.")
	assert_eq(welded_verts.size(), 2, "Welded vertex array should contain 2 unique positions.")

	# compute_polygon_normal & compute_face_normal (CW winding -> +Y outward in Godot)
	var quad_verts: PackedVector3Array = PackedVector3Array(
		[
			Vector3(0.0, 0.0, 0.0),
			Vector3(1.0, 0.0, 0.0),
			Vector3(1.0, 0.0, 1.0),
			Vector3(0.0, 0.0, 1.0),
		]
	)
	var poly_norm: Vector3 = MolotokGeometryUtils.compute_polygon_normal(quad_verts)
	assert_gt(poly_norm.dot(Vector3.UP), 0.99, "CW XZ quad should produce +Y normal.")
	var face_norm: Vector3 = MolotokGeometryUtils.compute_face_normal(
		quad_verts, PackedInt32Array([0, 1, 2, 3])
	)
	assert_almost_eq(
		face_norm.distance_to(poly_norm),
		0.0,
		0.0001,
		"compute_face_normal should match compute_polygon_normal."
	)
	assert_eq(
		MolotokGeometryUtils.compute_polygon_normal(
			PackedVector3Array([Vector3.ZERO, Vector3.RIGHT])
		),
		Vector3.ZERO,
		"Polygon with fewer than 3 vertices should return ZERO normal."
	)
	assert_eq(
		MolotokGeometryUtils.compute_face_normal(quad_verts, PackedInt32Array([0, 1])),
		Vector3.ZERO,
		"Face loop with fewer than 3 indices should return ZERO normal."
	)

	# compute_face_axes: wall normal and horizontal cap normal
	var wall_axes: Array[Vector3] = MolotokGeometryUtils.compute_face_axes(Vector3.FORWARD)
	assert_eq(wall_axes.size(), 2, "compute_face_axes should return [u_axis, v_axis].")
	assert_almost_eq(wall_axes[0].length(), 1.0, 0.0001, "Wall u_axis should be unit length.")
	assert_almost_eq(wall_axes[1].length(), 1.0, 0.0001, "Wall v_axis should be unit length.")
	assert_almost_eq(
		wall_axes[0].dot(Vector3.FORWARD),
		0.0,
		0.0001,
		"Wall u_axis should be orthogonal to normal."
	)
	assert_almost_eq(
		wall_axes[0].dot(wall_axes[1]), 0.0, 0.0001, "Wall u_axis and v_axis should be orthogonal."
	)
	var cap_axes: Array[Vector3] = MolotokGeometryUtils.compute_face_axes(Vector3.UP)
	assert_eq(cap_axes[0], Vector3.RIGHT, "Upward cap normal should use Vector3.RIGHT as u_axis.")
	assert_almost_eq(
		cap_axes[1].dot(Vector3.UP), 0.0, 0.0001, "Cap v_axis should be orthogonal to normal."
	)

	# dedup_consecutive & count_unique_indices
	var deduped: PackedInt32Array = MolotokGeometryUtils.dedup_consecutive(
		PackedInt32Array([1, 1, 2, 3, 3, 2, 1])
	)
	assert_eq(
		deduped,
		PackedInt32Array([1, 2, 3, 2]),
		"dedup_consecutive should drop adjacent and wrap-around duplicate indices."
	)
	assert_eq(
		MolotokGeometryUtils.count_unique_indices(PackedInt32Array([4, 2, 4, 7, 2])),
		3,
		"count_unique_indices should count distinct indices."
	)
	assert_eq(
		MolotokGeometryUtils.count_unique_indices(PackedInt32Array()),
		0,
		"count_unique_indices should return 0 for empty loop."
	)

	# clone_dict_array, clone_face_with_indices, to_typed_faces, get_face_indices
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	var orig_face: Dictionary = {
		"indices": PackedInt32Array([0, 1, 2]),
		"material": mat,
		"uv_scale": Vector2(2.0, 3.0),
		"uv_offset": Vector2(0.5, -0.25),
		"uv_rotation": 45.0,
	}
	var cloned_face: Dictionary = MolotokGeometryUtils.clone_face_with_indices(
		orig_face, PackedInt32Array([2, 1, 0])
	)
	assert_eq(
		MolotokGeometryUtils.get_face_indices(cloned_face),
		PackedInt32Array([2, 1, 0]),
		"clone_face_with_indices should replace indices."
	)
	assert_eq(cloned_face["material"], mat, "clone_face_with_indices should preserve material.")
	assert_eq(
		cloned_face["uv_scale"],
		Vector2(2.0, 3.0),
		"clone_face_with_indices should preserve uv_scale."
	)
	assert_eq(
		cloned_face["uv_offset"],
		Vector2(0.5, -0.25),
		"clone_face_with_indices should preserve uv_offset."
	)
	assert_almost_eq(
		float(cloned_face["uv_rotation"]),
		45.0,
		0.0001,
		"clone_face_with_indices should preserve uv_rotation."
	)
	assert_eq(
		MolotokGeometryUtils.get_face_indices({"indices": "bad"}),
		PackedInt32Array(),
		"get_face_indices should return empty array for non-PackedInt32Array value."
	)

	var src_arr: Array[Dictionary] = [orig_face]
	var cloned_arr: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(src_arr)
	cloned_arr[0]["uv_rotation"] = 90.0
	assert_almost_eq(
		float(src_arr[0]["uv_rotation"]),
		45.0,
		0.0001,
		"clone_dict_array should deep-copy dictionaries independently."
	)

	var mixed_raw: Array = [orig_face, "not_a_dict", 123, cloned_face]
	var typed_faces: Array[Dictionary] = MolotokGeometryUtils.to_typed_faces(mixed_raw)
	assert_eq(typed_faces.size(), 2, "to_typed_faces should filter out non-Dictionary items.")
	assert_true(
		MolotokGeometryUtils.to_typed_faces("not_an_array").is_empty(),
		"to_typed_faces should return empty array for non-Array input."
	)

	# prune_unused_vertices: orphan compaction + degenerate-face handling
	var prune_verts: PackedVector3Array = PackedVector3Array(
		[
			Vector3(99.0, 99.0, 99.0),
			Vector3(0.0, 0.0, 0.0),
			Vector3(1.0, 0.0, 0.0),
			Vector3(0.0, 0.0, 1.0),
			Vector3(-99.0, -99.0, -99.0),
		]
	)
	var valid_face: Dictionary = MolotokGeometryUtils.clone_face_with_indices(
		orig_face, PackedInt32Array([1, 2, 3])
	)
	var degen_face: Dictionary = MolotokGeometryUtils.clone_face_with_indices(
		orig_face, PackedInt32Array([1, 2])
	)
	var prune_input_faces: Array[Dictionary] = [valid_face, degen_face]

	var pruned_drop: Dictionary = MolotokGeometryUtils.prune_unused_vertices(
		prune_verts, prune_input_faces
	)
	var drop_verts: PackedVector3Array = pruned_drop["vertices"] as PackedVector3Array
	var drop_faces: Array[Dictionary] = MolotokGeometryUtils.to_typed_faces(pruned_drop["faces"])
	assert_eq(drop_verts.size(), 3, "prune_unused_vertices should compact out unreferenced verts.")
	assert_eq(
		drop_faces.size(),
		1,
		"prune_unused_vertices should drop degenerate (< 3 index) faces by default."
	)
	assert_eq(
		MolotokGeometryUtils.get_face_indices(drop_faces[0]),
		PackedInt32Array([0, 1, 2]),
		"prune_unused_vertices should remap surviving face indices to compacted vertices."
	)

	var pruned_keep: Dictionary = MolotokGeometryUtils.prune_unused_vertices(
		prune_verts, prune_input_faces, false
	)
	var keep_faces: Array[Dictionary] = MolotokGeometryUtils.to_typed_faces(pruned_keep["faces"])
	assert_eq(
		keep_faces.size(),
		2,
		"prune_unused_vertices with drop_degenerate=false should retain < 3 index faces."
	)
	assert_eq(
		MolotokGeometryUtils.get_face_indices(keep_faces[1]),
		PackedInt32Array([0, 1]),
		"Retained degenerate face should still have its indices remapped."
	)
