## Unit tests and micro-benchmark for [LightningManager] and LightningOrb optimizations:
## physics-tick raycasting with query reuse, dynamic ArrayMesh updates, and visibility gating.
class_name TestLightningOptimization
extends GutTest

## Packed scene for the procedural lightning orb.
const LIGHTNING_ORB_SCENE: PackedScene = preload("res://environment/lightning_orb.tscn")

## Packed scene for [LightningManager].
const LIGHTNING_MANAGER_SCENE: PackedScene = preload("res://environment/lightning_manager.tscn")

## Number of update ticks measured in the micro-benchmark.
const BENCHMARK_TICKS: int = 200


## Verifies LightningOrb uses a local-to-scene ArrayMesh, reuses its ray query, and avoids rebuilds.
func test_lightning_orb_dynamic_array_mesh_and_ray_query_reuse() -> void:
	var orb: Node3D = LIGHTNING_ORB_SCENE.instantiate() as Node3D
	assert_not_null(orb, "LightningOrb scene must instantiate.")
	add_child_autofree(orb)

	var arc_instance: MeshInstance3D = (
		orb.find_child("ArcMeshInstance", true, false) as MeshInstance3D
	)
	assert_not_null(arc_instance, "ArcMeshInstance must exist.")
	assert_true(arc_instance.mesh is ArrayMesh, "ArcMeshInstance must use ArrayMesh.")
	assert_false(arc_instance.mesh is ImmediateMesh, "ArcMeshInstance must not use ImmediateMesh.")
	assert_true(
		arc_instance.mesh.resource_local_to_scene,
		"ArcMeshInstance ArrayMesh must be local to scene to avoid cross-instance corruption.",
	)

	var arc_mesh: ArrayMesh = arc_instance.mesh as ArrayMesh
	assert_eq(arc_mesh.get_surface_count(), 1, "LightningOrb must create one persistent surface.")

	var query_before: PhysicsRayQueryParameters3D = (
		orb.get(&"_ray_query") as PhysicsRayQueryParameters3D
	)
	assert_not_null(query_before, "LightningOrb must pre-allocate a reusable _ray_query.")
	assert_eq(
		query_before.collision_mask,
		int(orb.get(&"ENVIRONMENT_COLLISION_MASK")),
		"_ray_query must use ENVIRONMENT_COLLISION_MASK.",
	)

	var rebuilds_before: int = int(orb.get(&"_surface_rebuild_count"))
	for _i: int in range(10):
		orb.call(&"_sample_ground_strikes")
		assert_true(bool(orb.get(&"_arcs_dirty")), "_sample_ground_strikes must mark _arcs_dirty.")
		orb.call(&"_update_lightning_arcs")

	var query_after: PhysicsRayQueryParameters3D = (
		orb.get(&"_ray_query") as PhysicsRayQueryParameters3D
	)
	assert_same(query_after, query_before, "_ray_query instance must be reused across strikes.")
	assert_eq(
		int(orb.get(&"_surface_rebuild_count")),
		rebuilds_before,
		"Ticking LightningOrb must update vertices in place without rebuilding surfaces.",
	)
	assert_eq(arc_mesh.get_surface_count(), 1, "Persistent surface count must remain 1.")


## Verifies LightningOrb gates both _process and _physics_process via VisibilityGateComponent.
func test_lightning_orb_visibility_gate_toggles_both_process_callbacks() -> void:
	var cam: Camera3D = Camera3D.new()
	cam.position = Vector3(0.0, 2.0, 5.0)
	add_child_autofree(cam)
	cam.current = true

	var orb: Node3D = LIGHTNING_ORB_SCENE.instantiate() as Node3D
	add_child_autofree(orb)

	var vis_gate: VisibilityGateComponent = orb.get(&"_vis_gate") as VisibilityGateComponent
	assert_not_null(vis_gate, "LightningOrb must attach a VisibilityGateComponent.")

	vis_gate.set_on_screen(false)
	assert_false(orb.is_processing(), "Off-screen LightningOrb must disable _process.")
	assert_false(
		orb.is_physics_processing(), "Off-screen LightningOrb must disable _physics_process."
	)

	vis_gate.set_on_screen(true)
	assert_true(orb.is_processing(), "On-screen in-range LightningOrb must enable _process.")
	assert_true(
		orb.is_physics_processing(),
		"On-screen in-range LightningOrb must enable _physics_process.",
	)

	vis_gate.set_on_screen(false)
	assert_false(orb.is_processing(), "Leaving screen must disable _process again.")
	assert_false(orb.is_physics_processing(), "Leaving screen must disable _physics_process again.")


## Verifies LightningOrb rebuilds buffers cleanly when runtime exports change.
func test_lightning_orb_rebuilds_buffers_on_export_changes() -> void:
	var orb: Node3D = LIGHTNING_ORB_SCENE.instantiate() as Node3D
	add_child_autofree(orb)

	var initial_verts: int = (orb.get(&"_vertices") as PackedVector3Array).size()
	orb.set(&"strike_count", 5)
	var after_strike_verts: int = (orb.get(&"_vertices") as PackedVector3Array).size()
	assert_gt(after_strike_verts, initial_verts, "Increasing strike_count must grow vertex buffer.")

	orb.set(&"air_tendril_count", 1)
	var after_tendril_verts: int = (orb.get(&"_vertices") as PackedVector3Array).size()
	assert_lt(
		after_tendril_verts,
		after_strike_verts,
		"Decreasing air_tendril_count must shrink vertex buffer.",
	)

	orb.set(&"arc_generations", 3)
	var after_gen_verts: int = (orb.get(&"_vertices") as PackedVector3Array).size()
	assert_lt(
		after_gen_verts,
		after_tendril_verts,
		"Decreasing arc_generations must shrink vertex buffer.",
	)

	orb.call(&"_sample_ground_strikes")
	orb.call(&"_update_lightning_arcs")
	var arc_mesh: ArrayMesh = orb.get(&"_arc_mesh") as ArrayMesh
	assert_eq(arc_mesh.get_surface_count(), 1, "Surface must remain valid after export changes.")


## Verifies LightningManager attaches VisibilityGateComponent with marker bounds and gates _process.
func test_lightning_manager_visibility_gate_and_persistent_surface() -> void:
	var mgr: LightningManager = _create_configured_manager()
	add_child_autofree(mgr)

	var vis_gate: VisibilityGateComponent = mgr.get(&"_vis_gate") as VisibilityGateComponent
	assert_not_null(vis_gate, "LightningManager must attach VisibilityGateComponent.")

	var notifier: VisibleOnScreenNotifier3D = vis_gate.get_notifier()
	assert_not_null(notifier, "VisibilityGateComponent must have a VisibleOnScreenNotifier3D.")
	assert_true(
		notifier.aabb.has_point(Vector3(2.15, -1.34, -0.81)),
		"Notifier AABB must enclose source_marker.",
	)
	assert_true(
		notifier.aabb.has_point(Vector3(0.0, -4.16, -16.99)),
		"Notifier AABB must enclose farthest receiver_marker.",
	)

	# Starts striking (strike_enabled = true in scene), but off-screen => _process disabled.
	assert_true(
		mgr.is_striking, "LightningManager must start striking when strike_enabled is true."
	)
	vis_gate.set_on_screen(false)
	assert_false(mgr.is_processing(), "Off-screen LightningManager must disable _process.")

	vis_gate.set_on_screen(true)
	assert_true(mgr.is_processing(), "On-screen striking LightningManager must enable _process.")

	var array_mesh: ArrayMesh = mgr.get(&"_array_mesh") as ArrayMesh
	assert_eq(array_mesh.get_surface_count(), 1, "LightningManager must have 1 persistent surface.")
	var rebuilds_before: int = int(mgr.get(&"_surface_rebuild_count"))

	for _i: int in range(10):
		mgr.call(&"_update_lightning_vertices")

	assert_eq(
		int(mgr.get(&"_surface_rebuild_count")),
		rebuilds_before,
		"Flicker ticks must update vertices in place with zero surface rebuilds.",
	)

	# stop_strike() hides mesh without tearing down the persistent surface.
	mgr.stop_strike()
	var mesh_instance: MeshInstance3D = mgr.get(&"_mesh_instance") as MeshInstance3D
	assert_false(mgr.is_processing(), "stop_strike must disable _process.")
	assert_false(mesh_instance.visible, "stop_strike must hide _mesh_instance.")
	assert_eq(
		array_mesh.get_surface_count(),
		1,
		"stop_strike must preserve the static surface buffers.",
	)

	mgr.strike()
	assert_true(mesh_instance.visible, "strike must show _mesh_instance again.")
	assert_true(mgr.is_processing(), "On-screen strike must re-enable _process.")


## Verifies null/freed receiver_markers entries collapse to degenerate zero vertices.
func test_lightning_manager_collapses_invalid_receiver_and_handles_companion_toggle() -> void:
	var mgr: LightningManager = _create_configured_manager()
	add_child_autofree(mgr)

	mgr.call(&"_update_lightning_vertices")
	var verts_per_receiver: int = int(mgr.get(&"_verts_per_receiver"))
	assert_gt(verts_per_receiver, 0, "verts_per_receiver must be positive.")

	# Null out the middle receiver slot and update.
	var updated_receivers: Array[Node3D] = mgr.receiver_markers.duplicate()
	updated_receivers[1] = null
	mgr.receiver_markers = updated_receivers
	mgr.call(&"_update_lightning_vertices")

	var verts: PackedVector3Array = mgr.get(&"_vertices") as PackedVector3Array
	var mid_start: int = verts_per_receiver
	for k: int in range(verts_per_receiver):
		assert_eq(
			verts[mid_start + k],
			Vector3.ZERO,
			"Invalid receiver slot vertices must collapse to Vector3.ZERO.",
		)

	# Toggling enable_companion must rebuild buffers to the smaller vertex count.
	var verts_with_companion: int = verts.size()
	mgr.enable_companion = false
	var verts_without_companion: int = (mgr.get(&"_vertices") as PackedVector3Array).size()
	assert_lt(
		verts_without_companion,
		verts_with_companion,
		"Disabling enable_companion must shrink vertex buffer.",
	)


## Micro-benchmark over 200 ticks confirming fast in-place updates and zero surface rebuilds.
func test_lightning_200_tick_micro_benchmark() -> void:
	var orb: Node3D = LIGHTNING_ORB_SCENE.instantiate() as Node3D
	add_child_autofree(orb)

	var mgr: LightningManager = _create_configured_manager()
	add_child_autofree(mgr)

	# Warm up
	orb.call(&"_sample_ground_strikes")
	orb.call(&"_update_lightning_arcs")
	mgr.call(&"_update_lightning_vertices")

	var orb_rebuilds_before: int = int(orb.get(&"_surface_rebuild_count"))
	var mgr_rebuilds_before: int = int(mgr.get(&"_surface_rebuild_count"))

	var t0: int = Time.get_ticks_usec()
	for _i: int in range(BENCHMARK_TICKS):
		orb.call(&"_sample_ground_strikes")
		orb.call(&"_update_lightning_arcs")
	var orb_us: int = Time.get_ticks_usec() - t0

	var t1: int = Time.get_ticks_usec()
	for _j: int in range(BENCHMARK_TICKS):
		mgr.call(&"_update_lightning_vertices")
	var mgr_us: int = Time.get_ticks_usec() - t1

	gut.p(
		(
			"LightningOrb 200 ticks: %.3f ms (%.3f ms/tick)"
			% [orb_us / 1000.0, orb_us / float(BENCHMARK_TICKS * 1000)]
		)
	)
	gut.p(
		(
			"LightningManager 200 ticks: %.3f ms (%.3f ms/tick)"
			% [mgr_us / 1000.0, mgr_us / float(BENCHMARK_TICKS * 1000)]
		)
	)

	assert_eq(
		int(orb.get(&"_surface_rebuild_count")),
		orb_rebuilds_before,
		"LightningOrb must perform zero surface rebuilds during 200 update ticks.",
	)
	assert_eq(
		int(mgr.get(&"_surface_rebuild_count")),
		mgr_rebuilds_before,
		"LightningManager must perform zero surface rebuilds during 200 update ticks.",
	)


func _create_configured_manager() -> LightningManager:
	var mgr: LightningManager = LIGHTNING_MANAGER_SCENE.instantiate() as LightningManager
	var src: Marker3D = Marker3D.new()
	src.position = Vector3(2.15, -1.34, -0.81)
	mgr.add_child(src)
	mgr.source_marker = src

	var receivers: Array[Node3D] = []
	var positions: Array[Vector3] = [
		Vector3(-10.61, -2.26, -8.01),
		Vector3(0.0, -4.16, -16.99),
		Vector3(-3.85, -3.54, 3.78),
	]
	for p: Vector3 in positions:
		var marker: Marker3D = Marker3D.new()
		marker.position = p
		mgr.add_child(marker)
		receivers.append(marker)
	mgr.receiver_markers = receivers
	return mgr
