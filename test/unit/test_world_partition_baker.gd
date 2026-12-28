## Unit tests verifying [WorldPartitionBaker] HLOD generation, bounds, neighbors, and ownership.
class_name TestWorldPartitionBaker
extends GutTest


## Verifies whole-level LevelOccluder stays resident in shell Environment.
func test_env_node_names_contains_level_occluder() -> void:
	assert_true(
		WorldPartitionBaker.ENV_NODE_NAMES.has("LevelOccluder"),
		"LevelOccluder must stay resident in Environment.",
	)


## Verifies static MeshInstance3D nodes generate HLOD surfaces while dynamic/clutter skip.
func test_build_cell_hlod_mesh_includes_static_and_skips_dynamic_or_clutter() -> void:
	var worker: WorldPartitionBaker.PartitionBakeWorker = (
		WorldPartitionBaker.PartitionBakeWorker.new()
	)
	var cell_root: Node3D = Node3D.new()
	add_child_autofree(cell_root)

	var static_mi: MeshInstance3D = MeshInstance3D.new()
	static_mi.name = "StaticBuilding"
	var building_box: BoxMesh = BoxMesh.new()
	building_box.size = Vector3(4.0, 4.0, 4.0)
	static_mi.mesh = building_box
	static_mi.position = Vector3(12.0, 4.0, -8.0)
	cell_root.add_child(static_mi)

	var small_mi: MeshInstance3D = MeshInstance3D.new()
	small_mi.name = "SmallStaticProp"
	small_mi.mesh = BoxMesh.new()
	small_mi.position = Vector3(50.0, 0.0, 0.0)
	cell_root.add_child(small_mi)

	var clutter_mi: MeshInstance3D = MeshInstance3D.new()
	clutter_mi.name = "TinyClutter"
	var clutter_box: BoxMesh = BoxMesh.new()
	clutter_box.size = Vector3(4.0, 4.0, 4.0)
	clutter_mi.mesh = clutter_box
	clutter_mi.visibility_range_end = 30.0
	cell_root.add_child(clutter_mi)

	var rig_skel: Skeleton3D = Skeleton3D.new()
	cell_root.add_child(rig_skel)
	var rigged_mi: MeshInstance3D = MeshInstance3D.new()
	rigged_mi.name = "RiggedMesh"
	rigged_mi.mesh = BoxMesh.new()
	rig_skel.add_child(rigged_mi)

	var dyn_body: RigidBody3D = RigidBody3D.new()
	cell_root.add_child(dyn_body)
	var dyn_mi: MeshInstance3D = MeshInstance3D.new()
	dyn_mi.name = "DynamicProp"
	dyn_mi.mesh = BoxMesh.new()
	dyn_body.add_child(dyn_mi)

	var sub_vp: SubViewport = SubViewport.new()
	cell_root.add_child(sub_vp)
	var vp_mi: MeshInstance3D = MeshInstance3D.new()
	vp_mi.name = "ViewportMesh"
	vp_mi.mesh = BoxMesh.new()
	sub_vp.add_child(vp_mi)

	var hlod: ArrayMesh = worker._build_cell_hlod_mesh(cell_root)
	assert_not_null(hlod, "Expected HLOD ArrayMesh from static MeshInstance3D.")
	assert_eq(hlod.get_surface_count(), 1, "Expected 1 merged surface for static BoxMesh.")
	var hlod_aabb: AABB = hlod.get_aabb()
	assert_almost_eq(hlod_aabb.get_center().x, 12.0, 0.01)
	assert_almost_eq(hlod_aabb.get_center().y, 4.0, 0.01)
	assert_almost_eq(hlod_aabb.get_center().z, -8.0, 0.01)
	assert_almost_eq(hlod_aabb.size.x, 4.0, 0.01)


## Verifies cell bounds inflate to cover oversized visual meshes and clamp extreme extents.
func test_compute_cell_bounds_inflates_for_oversized_mesh() -> void:
	var worker: WorldPartitionBaker.PartitionBakeWorker = (
		WorldPartitionBaker.PartitionBakeWorker.new()
	)
	var cell_size: Vector3 = Vector3(64.0, 32.0, 64.0)
	var origin: Vector3 = Vector3(0.0, 0.0, 0.0)
	var cell_root: Node3D = Node3D.new()
	add_child_autofree(cell_root)

	var big_mesh: BoxMesh = BoxMesh.new()
	big_mesh.size = Vector3(120.0, 80.0, 10.0)
	var big_mi: MeshInstance3D = MeshInstance3D.new()
	big_mi.mesh = big_mesh
	big_mi.position = Vector3(90.0, 40.0, 32.0)
	cell_root.add_child(big_mi)

	var sub_vp: SubViewport = SubViewport.new()
	cell_root.add_child(sub_vp)
	var ignored_mesh: BoxMesh = BoxMesh.new()
	ignored_mesh.size = Vector3(400.0, 400.0, 400.0)
	var ignored_mi: MeshInstance3D = MeshInstance3D.new()
	ignored_mi.mesh = ignored_mesh
	ignored_mi.position = Vector3(-200.0, -200.0, -200.0)
	sub_vp.add_child(ignored_mi)

	var bounds: AABB = worker._compute_cell_bounds(cell_root, origin, cell_size)
	assert_true(bounds.encloses(AABB(origin, cell_size)), "Bounds must contain base cell.")
	assert_almost_eq(bounds.position.x, 0.0, 0.01)
	assert_almost_eq(bounds.end.x, 150.0, 0.01)
	assert_almost_eq(bounds.end.y, 80.0, 0.01)
	assert_gte(bounds.position.z, 0.0, "SubViewport visual must be excluded from bounds.")


## Verifies 26-neighbor lookup populates neighbor_ids for adjacent 3D grid cells only.
func test_populate_neighbor_ids_finds_26_grid_neighbors() -> void:
	var worker: WorldPartitionBaker.PartitionBakeWorker = (
		WorldPartitionBaker.PartitionBakeWorker.new()
	)
	var manifest: WorldPartitionManifest = WorldPartitionManifest.new()
	var coords: Array[Vector3i] = [
		Vector3i(0, 0, 0),
		Vector3i(1, 0, 0),
		Vector3i(-1, 1, -1),
		Vector3i(2, 0, 0),
	]
	for coord: Vector3i in coords:
		var desc: WorldCellDescriptor = WorldCellDescriptor.new()
		desc.cell_id = StringName("cell_%d_%d_%d" % [coord.x, coord.y, coord.z])
		desc.is_zone = false
		desc.grid_coord = coord
		manifest.cells.append(desc)

	worker._populate_neighbor_ids(manifest)
	var center: WorldCellDescriptor = manifest.get_cell(&"cell_0_0_0")
	assert_eq(center.neighbor_ids.size(), 2)
	assert_true(center.neighbor_ids.has("cell_1_0_0"))
	assert_true(center.neighbor_ids.has("cell_-1_1_-1"))
	assert_false(center.neighbor_ids.has("cell_0_0_0"))
	assert_false(center.neighbor_ids.has("cell_2_0_0"))


## Verifies _collect_owned stops at instanced sub-scene boundaries to preserve external refs.
func test_collect_owned_preserves_sub_scene_boundaries() -> void:
	var worker: WorldPartitionBaker.PartitionBakeWorker = (
		WorldPartitionBaker.PartitionBakeWorker.new()
	)
	var src_root: Node3D = Node3D.new()
	add_child_autofree(src_root)

	var inst_root: Node3D = Node3D.new()
	inst_root.scene_file_path = "res://fake_sub_scene.tscn"
	src_root.add_child(inst_root)
	inst_root.owner = src_root

	var editable_child: Node3D = Node3D.new()
	inst_root.add_child(editable_child)
	editable_child.owner = src_root

	var owned: Array[Node] = []
	worker._collect_owned(inst_root, src_root, owned)
	assert_eq(owned.size(), 1, "Must collect only sub-scene root, not editable children.")
	assert_eq(owned[0], inst_root)
	assert_null(editable_child.owner, "Editable child must not retain old_root ownership.")
