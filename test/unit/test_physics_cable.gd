## Unit tests verifying Jolt [PhysicsCable3D], tube mesh, [TetheredPlug], and [DoubleCable].
class_name TestPhysicsCable
extends GutTest

const DOUBLE_CABLE_SCENE: PackedScene = preload("res://interactables/double_cable.tscn")


## Verifies PhysicsCable3D builds real Jolt links colliding with walls/floors even with null start.
func test_physics_cable_builds_jolt_chain_and_tube() -> void:
	var plug: RigidBody3D = RigidBody3D.new()
	plug.name = "EndPlug"
	add_child_autofree(plug)
	plug.global_position = Vector3(2.0, 0.0, 0.0)

	var cable: PhysicsCable3D = PhysicsCable3D.new()
	cable.cable_length_meters = 3.0
	cable.end_plug = plug
	add_child_autofree(cable)

	var links: Array[RigidBody3D] = cable.get_physics_links()
	assert_gte(links.size(), PhysicsCable3D.MIN_LINKS)
	assert_lte(links.size(), PhysicsCable3D.MAX_LINKS)

	var first_link: RigidBody3D = links[0]
	assert_eq(first_link.collision_layer, CollisionLayers.MASK_DEBRIS)
	assert_eq(first_link.collision_mask, CollisionLayers.MASK_ENVIRONMENT)

	var tube_inst: MeshInstance3D = cable.get_tube_mesh_instance()
	assert_not_null(tube_inst)
	assert_true(tube_inst.mesh is ArrayMesh)
	assert_gt((tube_inst.mesh as ArrayMesh).get_surface_count(), 0)


## Verifies TetheredPlug clamps held target strictly to max_cable_length when opposite end is fixed.
func test_tethered_plug_clamps_stretch_when_anchored() -> void:
	var anchor: StaticBody3D = StaticBody3D.new()
	anchor.name = "FixedAnchor"
	add_child_autofree(anchor)
	anchor.global_position = Vector3.ZERO

	var plug: TetheredPlug = TetheredPlug.new()
	plug.anchor_point = anchor
	plug.max_cable_length = 3.0
	add_child_autofree(plug)

	var clamped: Vector3 = plug._constrain_hold_target(Vector3(10.0, 0.0, 0.0))
	assert_almost_eq(clamped.length(), 3.0, 0.001)
	assert_almost_eq(clamped.x, 3.0, 0.001)


## Verifies DoubleCable propagates length, thickness, color, and debug sphere to children.
func test_double_cable_propagates_root_settings() -> void:
	var dc: DoubleCable = DOUBLE_CABLE_SCENE.instantiate() as DoubleCable
	assert_not_null(dc)
	add_child_autofree(dc)

	dc.cable_length_meters = 5.5
	dc.thickness = 0.06
	dc.cable_color = Color(0.8, 0.2, 0.1)
	dc.show_length_area = true

	var cable: PhysicsCable3D = dc.get_node("PhysicsCable") as PhysicsCable3D
	var pa: TetheredPlug = dc.get_node("Plug_A") as TetheredPlug
	var pb: TetheredPlug = dc.get_node("Plug_B") as TetheredPlug

	assert_almost_eq(cable.cable_length_meters, 5.5, 0.001)
	assert_almost_eq(cable.thickness, 0.06, 0.001)
	assert_true(cable.show_debug_sphere)
	assert_almost_eq(pa.max_cable_length, 5.5, 0.001)
	assert_almost_eq(pb.max_cable_length, 5.5, 0.001)


## Verifies TetheredPlug updates energized_boost shader param on lume_mesh.
func test_tethered_plug_energized_boost_param() -> void:
	var plug: TetheredPlug = TetheredPlug.new()
	var lume: MeshInstance3D = MeshInstance3D.new()
	lume.name = "PlugLume"
	plug.add_child(lume)
	plug.lume_mesh = lume
	add_child_autofree(plug)
	await get_tree().process_frame

	assert_almost_eq(float(lume.get_instance_shader_parameter(&"energized_boost")), 0.0, 0.001)
	plug.set_power_state(true)
	assert_almost_eq(float(lume.get_instance_shader_parameter(&"energized_boost")), 1.0, 0.001)
	plug.set_power_state(false)
	assert_almost_eq(float(lume.get_instance_shader_parameter(&"energized_boost")), 0.0, 0.001)


## Verifies PhysicsCable3D attaches endpoints to cable_attach_marker when set.
func test_physics_cable_uses_cable_attach_marker() -> void:
	var plug_a: TetheredPlug = TetheredPlug.new()
	var marker_a: Marker3D = Marker3D.new()
	marker_a.position = Vector3(0.0, 0.0, 0.12)
	plug_a.add_child(marker_a)
	plug_a.cable_attach_marker = marker_a
	add_child_autofree(plug_a)
	plug_a.global_position = Vector3(1.0, 0.0, 0.0)

	var plug_b: TetheredPlug = TetheredPlug.new()
	var marker_b: Marker3D = Marker3D.new()
	marker_b.position = Vector3(0.0, 0.0, 0.12)
	plug_b.add_child(marker_b)
	plug_b.cable_attach_marker = marker_b
	add_child_autofree(plug_b)
	plug_b.global_position = Vector3(3.0, 0.0, 0.0)

	var cable: PhysicsCable3D = PhysicsCable3D.new()
	cable.start_anchor = plug_a
	cable.end_plug = plug_b
	add_child_autofree(cable)

	assert_almost_eq(cable._get_start_pos().distance_to(marker_a.global_position), 0.0, 0.001)
	assert_almost_eq(cable._get_end_pos().distance_to(marker_b.global_position), 0.0, 0.001)


## Verifies top_level tube mesh resets global_transform to identity when cable is offset.
func test_physics_cable_tube_stays_at_world_origin_when_offset() -> void:
	var cable: PhysicsCable3D = PhysicsCable3D.new()
	add_child_autofree(cable)
	cable.global_position = Vector3(12.0, 3.0, -7.0)
	cable._setup_visual_mesh()

	var tube_inst: MeshInstance3D = cable.get_tube_mesh_instance()
	assert_eq(tube_inst.global_transform, Transform3D.IDENTITY)


## Verifies PhysicsCable3D wakes processing and links when endpoint is picked up after sleep.
func test_physics_cable_wakes_on_item_picked_up_after_sleep() -> void:
	var plug: RigidBody3D = RigidBody3D.new()
	plug.name = "SleepingPlug"
	add_child_autofree(plug)

	var cable: PhysicsCable3D = PhysicsCable3D.new()
	cable.cable_length_meters = 2.0
	cable.end_plug = plug
	add_child_autofree(cable)

	for link: RigidBody3D in cable.get_physics_links():
		link.sleeping = true
	cable.set_physics_process(false)
	assert_false(cable.is_physics_processing())

	if is_instance_valid(Events):
		Events.item_picked_up.emit(plug, null)
	else:
		cable.wake()

	assert_true(cable.is_physics_processing(), "Cable should resume physics updates on pickup.")
	for link: RigidBody3D in cable.get_physics_links():
		assert_false(link.sleeping, "Cable links should wake on pickup.")


## Verifies repeated runtime updates reuse one dynamic surface in place with zero rebuilds.
func test_runtime_updates_reuse_dynamic_surface_in_place() -> void:
	var plug: RigidBody3D = RigidBody3D.new()
	plug.name = "MovingPlug"
	add_child_autofree(plug)
	plug.global_position = Vector3(2.0, 0.0, 0.0)

	var cable: PhysicsCable3D = PhysicsCable3D.new()
	cable.cable_length_meters = 3.0
	cable.end_plug = plug
	add_child_autofree(cable)

	var tube_inst: MeshInstance3D = cable.get_tube_mesh_instance()
	var tube_mesh: ArrayMesh = tube_inst.mesh as ArrayMesh
	assert_not_null(tube_mesh)
	assert_eq(tube_mesh.get_surface_count(), 1, "Cable must start with 1 dynamic surface.")

	var surf: Dictionary = RenderingServer.mesh_get_surface(tube_mesh.get_rid(), 0)
	var fmt: int = int(surf.get("format", 0))
	assert_true(
		(fmt & Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE) != 0,
		"Tube surface must enable ARRAY_FLAG_USE_DYNAMIC_UPDATE."
	)
	assert_eq(
		fmt & Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES,
		0,
		"Tube surface must omit ARRAY_FLAG_COMPRESS_ATTRIBUTES."
	)
	assert_eq(int(cable.get("_surface_rebuild_count")), 1)
	assert_eq(int(cable.get("_mesh_upload_count")), 0)

	var verts_before: PackedVector3Array = (cable.get("_verts") as PackedVector3Array).duplicate()
	for i: int in range(20):
		plug.global_position = Vector3(2.0 + float(i + 1) * 0.05, -0.25, float(i + 1) * 0.02)
		cable._rebuild_runtime_tube()

	assert_eq(tube_mesh.get_surface_count(), 1, "Surface count must stay 1 across runtime updates.")
	assert_eq(
		int(cable.get("_surface_rebuild_count")),
		1,
		"Repeated runtime updates must perform zero extra surface rebuilds."
	)
	assert_eq(
		int(cable.get("_mesh_upload_count")),
		20,
		"Each moving runtime tick must perform one in-place vertex/normal upload."
	)
	var verts_after: PackedVector3Array = cable.get("_verts") as PackedVector3Array
	assert_eq(verts_after.size(), verts_before.size(), "Vertex buffer size must stay constant.")
	assert_ne(
		verts_after[verts_after.size() - 1],
		verts_before[verts_before.size() - 1],
		"End ring vertices must update in place when endpoint moves."
	)


## Verifies settled ticks skip mesh uploads and changing thickness marks the mesh dirty.
func test_settled_ticks_skip_mesh_uploads_and_thickness_marks_dirty() -> void:
	var plug: RigidBody3D = RigidBody3D.new()
	plug.name = "SettledPlug"
	add_child_autofree(plug)
	plug.global_position = Vector3(2.0, 0.0, 0.0)

	var cable: PhysicsCable3D = PhysicsCable3D.new()
	cable.cable_length_meters = 3.0
	cable.thickness = 0.02
	cable.end_plug = plug
	add_child_autofree(cable)

	var initial_rebuilds: int = int(cable.get("_surface_rebuild_count"))
	var initial_uploads: int = int(cable.get("_mesh_upload_count"))

	for _tick: int in range(PhysicsCable3D.SETTLE_FRAME_THRESHOLD):
		var moved_sq: float = cable._rebuild_runtime_tube()
		assert_lte(moved_sq, PhysicsCable3D.SETTLE_EPSILON_SQ)

	assert_eq(
		int(cable.get("_surface_rebuild_count")),
		initial_rebuilds,
		"Settled ticks must not rebuild the surface."
	)
	assert_eq(
		int(cable.get("_mesh_upload_count")),
		initial_uploads,
		"Settled ticks must skip RenderingServer uploads."
	)

	cable.thickness = 0.08
	assert_true(bool(cable.get("_mesh_dirty")), "Changing thickness must mark mesh dirty.")
	cable._rebuild_runtime_tube()

	assert_eq(
		int(cable.get("_surface_rebuild_count")),
		initial_rebuilds,
		"Thickness update should upload in place without surface teardown."
	)
	assert_eq(
		int(cable.get("_mesh_upload_count")),
		initial_uploads + 1,
		"Dirty thickness must trigger one immediate in-place upload even when settled."
	)
	assert_false(bool(cable.get("_mesh_dirty")), "Dirty flag must clear after upload.")

	var verts: PackedVector3Array = cable.get("_verts") as PackedVector3Array
	var start_pos: Vector3 = cable._get_start_pos()
	assert_almost_eq(
		verts[0].distance_to(start_pos),
		0.08,
		0.002,
		"Tube ring radius must reflect updated thickness immediately."
	)


## Verifies topology changes and _setup_visual_mesh re-entry rebuild cleanly.
func test_topology_change_and_visual_reset_rebuild_cleanly() -> void:
	var plug: RigidBody3D = RigidBody3D.new()
	plug.name = "TopologyPlug"
	add_child_autofree(plug)
	plug.global_position = Vector3(2.0, 0.0, 0.0)

	var cable: PhysicsCable3D = PhysicsCable3D.new()
	cable.cable_length_meters = 2.4
	cable.radial_segments = 8
	cable.curve_subdivisions = 2
	cable.end_plug = plug
	add_child_autofree(cable)

	var initial_verts: int = (cable.get("_verts") as PackedVector3Array).size()
	assert_eq(int(cable.get("_surface_rebuild_count")), 1)

	cable.radial_segments = 12
	cable._rebuild_runtime_tube()
	var after_radial_verts: int = (cable.get("_verts") as PackedVector3Array).size()
	assert_gt(after_radial_verts, initial_verts, "More radial segments must increase vertex count.")
	assert_eq(int(cable.get("_surface_rebuild_count")), 2)

	plug.global_position = Vector3(2.3, 0.0, 0.0)
	var uploads_before_move: int = int(cable.get("_mesh_upload_count"))
	cable._rebuild_runtime_tube()
	assert_eq(int(cable.get("_surface_rebuild_count")), 2)
	assert_eq(int(cable.get("_mesh_upload_count")), uploads_before_move + 1)

	cable.curve_subdivisions = 3
	cable._rebuild_runtime_tube()
	var after_subdiv_verts: int = (cable.get("_verts") as PackedVector3Array).size()
	assert_gt(
		after_subdiv_verts, after_radial_verts, "More curve subdivisions must increase ring count."
	)
	assert_eq(int(cable.get("_surface_rebuild_count")), 3)

	cable._setup_visual_mesh()
	cable._rebuild_runtime_tube()
	var reset_mesh: ArrayMesh = cable.get_tube_mesh_instance().mesh as ArrayMesh
	assert_eq(reset_mesh.get_surface_count(), 1)
	assert_eq(int(cable.get("_surface_rebuild_count")), 4)

	var surf: Dictionary = RenderingServer.mesh_get_surface(reset_mesh.get_rid(), 0)
	var fmt: int = int(surf.get("format", 0))
	assert_true((fmt & Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE) != 0)

	plug.global_position = Vector3(2.6, 0.0, 0.0)
	var uploads_after_reset: int = int(cable.get("_mesh_upload_count"))
	cable._rebuild_runtime_tube()
	assert_eq(int(cable.get("_surface_rebuild_count")), 4)
	assert_eq(int(cable.get("_mesh_upload_count")), uploads_after_reset + 1)


## Verifies custom_aabb expands to enclose moved endpoints and links padded by thickness.
func test_custom_aabb_encloses_moved_endpoints() -> void:
	var plug: RigidBody3D = RigidBody3D.new()
	plug.name = "FarPlug"
	add_child_autofree(plug)
	plug.global_position = Vector3(1.0, 0.0, 0.0)

	var cable: PhysicsCable3D = PhysicsCable3D.new()
	cable.cable_length_meters = 3.0
	cable.thickness = 0.05
	cable.end_plug = plug
	add_child_autofree(cable)

	var moved_end: Vector3 = Vector3(6.5, -2.5, 4.0)
	var moved_mid: Vector3 = Vector3(3.0, -4.0, 2.0)
	plug.global_position = moved_end
	var links: Array[RigidBody3D] = cable.get_physics_links()
	links[0].global_position = moved_mid
	cable._rebuild_runtime_tube()

	var bounds: AABB = cable.get_tube_mesh_instance().custom_aabb
	var start_pos: Vector3 = cable._get_start_pos()
	assert_true(bounds.has_point(start_pos), "custom_aabb must enclose start position.")
	assert_true(bounds.has_point(moved_mid), "custom_aabb must enclose moved link position.")
	assert_true(bounds.has_point(moved_end), "custom_aabb must enclose moved end position.")
	assert_gte(bounds.end.x, moved_end.x + cable.thickness - 0.001)
	assert_lte(bounds.position.y, moved_mid.y - cable.thickness + 0.001)


## Benchmarks 600 cable tube updates comparing legacy surface rebuild vs in-place update.
func test_tube_update_600_tick_micro_benchmark() -> void:
	var plug: RigidBody3D = RigidBody3D.new()
	plug.name = "BenchPlug"
	add_child_autofree(plug)
	plug.global_position = Vector3(2.5, 0.0, 0.0)

	var cable: PhysicsCable3D = PhysicsCable3D.new()
	cable.cable_length_meters = 3.0
	cable.radial_segments = 8
	cable.curve_subdivisions = 2
	cable.end_plug = plug
	add_child_autofree(cable)

	var ticks: int = 600
	var smooth_pts: PackedVector3Array = (
		(cable.get("_smooth_points") as PackedVector3Array).duplicate()
	)
	var rings: int = smooth_pts.size()
	var sides: int = maxi(4, cable.radial_segments)
	var ring_stride: int = sides + 1
	var total_verts: int = rings * ring_stride

	# Before (legacy): fresh Packed*Arrays, cos/sin per vertex, index rewrite, clear + add_surface.
	var legacy_mesh: ArrayMesh = ArrayMesh.new()
	var legacy_start_us: int = Time.get_ticks_usec()
	for tick: int in range(ticks):
		smooth_pts[rings - 1] = Vector3(2.5 + sin(float(tick) * 0.05) * 0.25, -0.4, 0.1)
		var verts: PackedVector3Array = PackedVector3Array()
		var norms: PackedVector3Array = PackedVector3Array()
		var uvs: PackedVector2Array = PackedVector2Array()
		var indices: PackedInt32Array = PackedInt32Array()
		verts.resize(total_verts)
		norms.resize(total_verts)
		uvs.resize(total_verts)
		indices.resize((rings - 1) * sides * 6)
		var prev_tangent: Vector3 = Vector3.UP
		var normal: Vector3 = Vector3.RIGHT
		var v_coord: float = 0.0
		for r: int in range(rings):
			var tangent: Vector3 = cable._compute_tangent(smooth_pts, r)
			if r == 0:
				var up_hint: Vector3 = Vector3.UP if absf(tangent.y) < 0.9 else Vector3.RIGHT
				normal = up_hint.cross(tangent).normalized()
			else:
				v_coord += smooth_pts[r].distance_to(smooth_pts[r - 1])
				var dot_t: float = clampf(prev_tangent.dot(tangent), -1.0, 1.0)
				if dot_t < 0.9999:
					var axis: Vector3 = prev_tangent.cross(tangent)
					if axis.length_squared() > 0.000001:
						normal = (Basis(axis.normalized(), acos(dot_t)) * normal).normalized()
				normal = (normal - tangent * normal.dot(tangent)).normalized()
			prev_tangent = tangent
			var binormal: Vector3 = tangent.cross(normal).normalized()
			var center: Vector3 = smooth_pts[r]
			var base_v: int = r * ring_stride
			for s: int in range(ring_stride):
				var u: float = float(s) / float(sides)
				var theta: float = u * TAU
				var radial: Vector3 = (normal * cos(theta)) + (binormal * sin(theta))
				verts[base_v + s] = center + (radial * cable.thickness)
				norms[base_v + s] = radial
				uvs[base_v + s] = Vector2(u, v_coord)
		var idx_write: int = 0
		for r: int in range(rings - 1):
			var row_a: int = r * ring_stride
			var row_b: int = (r + 1) * ring_stride
			for s: int in range(sides):
				indices[idx_write] = row_a + s
				indices[idx_write + 1] = row_b + s
				indices[idx_write + 2] = row_a + s + 1
				indices[idx_write + 3] = row_a + s + 1
				indices[idx_write + 4] = row_b + s
				indices[idx_write + 5] = row_b + s + 1
				idx_write += 6
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = norms
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_INDEX] = indices
		legacy_mesh.clear_surfaces()
		legacy_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var legacy_elapsed_us: int = Time.get_ticks_usec() - legacy_start_us

	# After (in-place): persistent buffers, cached ring trig, RenderingServer vertex/normal upload.
	var rebuilds_before: int = int(cable.get("_surface_rebuild_count"))
	var uploads_before: int = int(cable.get("_mesh_upload_count"))
	var inplace_start_us: int = Time.get_ticks_usec()
	for tick: int in range(ticks):
		smooth_pts[rings - 1] = Vector3(2.5 + sin(float(tick) * 0.05) * 0.25, -0.4, 0.1)
		cable._rebuild_tube_mesh(smooth_pts)
	var inplace_elapsed_us: int = Time.get_ticks_usec() - inplace_start_us

	var speedup: float = float(legacy_elapsed_us) / maxf(1.0, float(inplace_elapsed_us))
	gut.p(
		(
			"PhysicsCable3D 600-tick benchmark: legacy_rebuild=%d us, in_place=%d us (%.2fx)"
			% [legacy_elapsed_us, inplace_elapsed_us, speedup]
		)
	)
	assert_eq(int(cable.get("_surface_rebuild_count")), rebuilds_before)
	assert_eq(int(cable.get("_mesh_upload_count")), uploads_before + ticks)
	assert_gt(legacy_elapsed_us, 0)
	assert_gt(inplace_elapsed_us, 0)
