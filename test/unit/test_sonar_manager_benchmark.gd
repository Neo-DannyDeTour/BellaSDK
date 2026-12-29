## Unit test and benchmark for SonarManager without requiring a global class_name.
class_name TestSonarManagerBenchmark
extends GutTest

## Script reference for instantiating the unexposed SonarManager node.
const SONAR_SCRIPT: GDScript = preload("res://core/audio/sonar_manager.gd")

## The SonarManager node instance under test.
var _sonar_manager: Node = null
## The origin [Node3D] used for triggering sonar pings.
var _origin_node: Node3D = null
## Array of created target nodes for cleanup.
var _target_nodes: Array[Node3D] = []


## Setup method executed before each test.
func before_each() -> void:
	print("TestSonarManagerBenchmark: Setting up test environment and target nodes.")
	var raw_instance: Variant = SONAR_SCRIPT.new()
	if raw_instance is Node:
		_sonar_manager = raw_instance
	add_child_autofree(_sonar_manager)

	_origin_node = Node3D.new()
	add_child_autofree(_origin_node)
	_origin_node.global_position = Vector3.ZERO

	var groups: Array[StringName] = [
		&"hazard", &"waypoint", &"interactables", &"interactable", &"props"
	]
	for i: int in range(25):
		var target: Node3D = Node3D.new()
		var group_idx: int = i % groups.size()
		target.add_to_group(groups[group_idx])
		add_child_autofree(target)
		target.global_position = Vector3(float(i + 1), 0.0, 0.0)
		_target_nodes.append(target)


## Tests functionality and measures performance of triggering sonar sweeps.
func test_sonar_trigger_performance() -> void:
	print("TestSonarManagerBenchmark: Executing test_sonar_trigger_performance benchmark.")
	assert_not_null(_sonar_manager, "SonarManager should be initialized.")

	var start_time: int = Time.get_ticks_usec()
	for i: int in range(100):
		_sonar_manager.call("trigger_sonar", _origin_node)
	var elapsed_time: int = Time.get_ticks_usec() - start_time

	print("TestSonarManagerBenchmark: 100 pings elapsed time (usec): ", elapsed_time)
	assert_true(elapsed_time >= 0, "Elapsed time should be non-negative.")


## Instrumented SonarManager subclass counting occlusion raycasts and capturing results.
class _InstrumentedSonarManager:
	extends "res://core/audio/sonar_manager.gd"
	var raycast_count: int = 0
	var raycast_targets: Array[Node3D] = []
	var occlusion_results: Dictionary[int, bool] = {}

	func _check_occlusion(
		space_state: PhysicsDirectSpaceState3D, origin_pos: Vector3, target_node: Node3D
	) -> bool:
		raycast_count += 1
		raycast_targets.append(target_node)
		var occluded: bool = super._check_occlusion(space_state, origin_pos, target_node)
		occlusion_results[target_node.get_instance_id()] = occluded
		return occluded


## Computes the median value of a non-empty integer array.
func _median_int(values: Array[int]) -> int:
	var sorted: Array[int] = values.duplicate()
	sorted.sort()
	return sorted[sorted.size() >> 1]


## Benchmarks a dense 300-target scene and asserts raycasts never exceed max_audible_targets.
func test_dense_300_targets_benchmark_and_raycast_cap() -> void:
	var sonar: _InstrumentedSonarManager = _InstrumentedSonarManager.new()
	add_child_autofree(sonar)

	var origin: Node3D = Node3D.new()
	add_child_autofree(origin)
	origin.global_position = Vector3(1000.0, 0.0, 0.0)

	var groups: Array[StringName] = [
		&"hazard", &"waypoint", &"interactables", &"interactable", &"props"
	]
	for i: int in range(300):
		var target: Node3D = Node3D.new()
		target.name = "DenseSonarTarget_%d" % i
		target.add_to_group(groups[i % groups.size()])
		add_child_autofree(target)
		var angle: float = float(i) * 0.61803398875 * TAU
		var radius: float = 2.0 + float(i % 150) * 0.35
		target.global_position = (
			origin.global_position + Vector3(cos(angle) * radius, 0.5, sin(angle) * radius)
		)

	watch_signals(sonar)
	var timings_usec: Array[int] = []
	var max_raycasts: int = 0
	for _run: int in range(15):
		sonar.raycast_count = 0
		sonar.raycast_targets.clear()
		var t0: int = Time.get_ticks_usec()
		sonar.trigger_sonar(origin)
		timings_usec.append(Time.get_ticks_usec() - t0)
		max_raycasts = maxi(max_raycasts, sonar.raycast_count)

	var median_usec: int = _median_int(timings_usec)
	print(
		(
			"TestSonarManagerBenchmark: 300-target median (usec): %d | raycasts: %d"
			% [median_usec, max_raycasts]
		)
	)
	assert_lte(
		max_raycasts,
		sonar.max_audible_targets,
		"Raycast count must never exceed max_audible_targets."
	)
	assert_eq(max_raycasts, sonar.max_audible_targets, "Dense sweep should cap at 8 raycasts.")
	assert_signal_emitted_with_parameters(sonar, &"on_scan_completed", [sonar.max_audible_targets])


## Verifies priority selection (hazard < waypoint < interactable) and distance-ordered scheduling.
func test_priority_ordering_and_max_audible_targets_cap() -> void:
	var sonar: _InstrumentedSonarManager = _InstrumentedSonarManager.new()
	sonar.max_audible_targets = 4
	add_child_autofree(sonar)

	var origin: Node3D = Node3D.new()
	add_child_autofree(origin)
	origin.global_position = Vector3(2000.0, 0.0, 0.0)

	var close_interactable_1: Node3D = Node3D.new()
	close_interactable_1.add_to_group(&"interactables")
	add_child_autofree(close_interactable_1)
	close_interactable_1.global_position = origin.global_position + Vector3(2.0, 0.0, 0.0)

	var close_interactable_2: Node3D = Node3D.new()
	close_interactable_2.add_to_group(&"interactables")
	add_child_autofree(close_interactable_2)
	close_interactable_2.global_position = origin.global_position + Vector3(4.0, 0.0, 0.0)

	var wp_near: Node3D = Node3D.new()
	wp_near.add_to_group(&"waypoint")
	add_child_autofree(wp_near)
	wp_near.global_position = origin.global_position + Vector3(10.0, 0.0, 0.0)

	var wp_far: Node3D = Node3D.new()
	wp_far.add_to_group(&"waypoint")
	add_child_autofree(wp_far)
	wp_far.global_position = origin.global_position + Vector3(12.0, 0.0, 0.0)

	var haz_near: Node3D = Node3D.new()
	haz_near.add_to_group(&"hazard")
	add_child_autofree(haz_near)
	haz_near.global_position = origin.global_position + Vector3(15.0, 0.0, 0.0)

	var haz_far: Node3D = Node3D.new()
	haz_far.add_to_group(&"hazard")
	add_child_autofree(haz_far)
	haz_far.global_position = origin.global_position + Vector3(18.0, 0.0, 0.0)

	watch_signals(sonar)
	sonar.trigger_sonar(origin)

	assert_eq(sonar.raycast_count, 4, "Should cast exactly max_audible_targets rays.")
	assert_eq(
		sonar.raycast_targets,
		[wp_near, wp_far, haz_near, haz_far],
		"Top priority targets must be selected and scheduled in ascending distance order."
	)
	assert_signal_emitted_with_parameters(sonar, &"on_scan_completed", [4])


## Verifies out-of-radius parent children survive while in-radius parent children are pruned.
func test_ancestor_pruning_post_culling_behavior() -> void:
	var sonar: _InstrumentedSonarManager = _InstrumentedSonarManager.new()
	add_child_autofree(sonar)

	var origin: Node3D = Node3D.new()
	add_child_autofree(origin)
	origin.global_position = Vector3(3000.0, 0.0, 0.0)

	var far_parent: Node3D = Node3D.new()
	far_parent.add_to_group(&"interactables")
	add_child_autofree(far_parent)
	far_parent.global_position = origin.global_position + Vector3(40.0, 0.0, 0.0)

	var child_of_far_parent: Node3D = Node3D.new()
	child_of_far_parent.add_to_group(&"interactables")
	far_parent.add_child(child_of_far_parent)
	child_of_far_parent.global_position = origin.global_position + Vector3(5.0, 0.0, 0.0)

	var near_parent: Node3D = Node3D.new()
	near_parent.add_to_group(&"interactables")
	add_child_autofree(near_parent)
	near_parent.global_position = origin.global_position + Vector3(8.0, 0.0, 0.0)

	var child_of_near_parent: Node3D = Node3D.new()
	child_of_near_parent.add_to_group(&"interactables")
	near_parent.add_child(child_of_near_parent)
	child_of_near_parent.global_position = origin.global_position + Vector3(11.0, 0.0, 0.0)

	sonar.trigger_sonar(origin)

	assert_eq(
		sonar.raycast_targets,
		[child_of_far_parent, near_parent],
		"Child of out-of-radius parent must survive while child of in-radius parent is pruned."
	)


## Verifies sonar sweeps detect targets tagged only with singular "interactable".
func test_singular_interactable_group_detected() -> void:
	var sonar: _InstrumentedSonarManager = _InstrumentedSonarManager.new()
	add_child_autofree(sonar)

	var origin: Node3D = Node3D.new()
	add_child_autofree(origin)
	origin.global_position = Vector3(3500.0, 0.0, 0.0)

	var singular_target: Node3D = Node3D.new()
	singular_target.add_to_group(&"interactable")
	add_child_autofree(singular_target)
	singular_target.global_position = origin.global_position + Vector3(6.0, 0.0, 0.0)

	sonar.trigger_sonar(origin)

	assert_eq(
		sonar.raycast_targets,
		[singular_target],
		"Sonar sweep must detect nodes tagged only with singular 'interactable'."
	)


## Verifies 3D spatial hash boundary deduplication and early radius culling before hashing.
func test_spatial_hash_boundary_deduplication() -> void:
	var sonar: _InstrumentedSonarManager = _InstrumentedSonarManager.new()
	add_child_autofree(sonar)

	var origin: Node3D = Node3D.new()
	add_child_autofree(origin)
	origin.global_position = Vector3(4000.0, 0.0, 0.0)

	var target_a: Node3D = Node3D.new()
	target_a.add_to_group(&"interactables")
	add_child_autofree(target_a)
	target_a.global_position = origin.global_position + Vector3(4.95, 0.0, 0.0)

	var target_b_dup: Node3D = Node3D.new()
	target_b_dup.add_to_group(&"interactables")
	add_child_autofree(target_b_dup)
	target_b_dup.global_position = origin.global_position + Vector3(5.05, 0.0, 0.0)

	var target_c_distinct: Node3D = Node3D.new()
	target_c_distinct.add_to_group(&"interactables")
	add_child_autofree(target_c_distinct)
	target_c_distinct.global_position = origin.global_position + Vector3(5.96, 0.0, 0.0)

	var out_of_radius_d: Node3D = Node3D.new()
	out_of_radius_d.add_to_group(&"interactables")
	add_child_autofree(out_of_radius_d)
	out_of_radius_d.global_position = origin.global_position + Vector3(25.2, 0.0, 0.0)

	var in_radius_e: Node3D = Node3D.new()
	in_radius_e.add_to_group(&"interactables")
	add_child_autofree(in_radius_e)
	in_radius_e.global_position = origin.global_position + Vector3(24.9, 0.0, 0.0)

	sonar.trigger_sonar(origin)

	assert_eq(
		sonar.raycast_targets,
		[target_a, target_c_distinct, in_radius_e],
		"Cross-cell duplicates must merge while distant out-of-radius nodes must not suppress."
	)


## Verifies deferred occlusion raycasts match physics line-of-sight with an environment wall.
func test_occlusion_parity_with_physics_wall() -> void:
	var sonar: _InstrumentedSonarManager = _InstrumentedSonarManager.new()
	add_child_autofree(sonar)

	var origin: Node3D = Node3D.new()
	add_child_autofree(origin)
	origin.global_position = Vector3(5000.0, 1.0, 0.0)

	var wall: StaticBody3D = StaticBody3D.new()
	wall.collision_layer = CollisionLayers.MASK_ENVIRONMENT
	var shape_node: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(6.0, 6.0, 0.5)
	shape_node.shape = box
	wall.add_child(shape_node)
	add_child_autofree(wall)
	wall.global_position = origin.global_position + Vector3(0.0, 0.0, -5.0)

	var clear_target: Node3D = Node3D.new()
	clear_target.add_to_group(&"interactables")
	add_child_autofree(clear_target)
	clear_target.global_position = origin.global_position + Vector3(0.0, 0.0, -2.0)

	var occluded_target: Node3D = Node3D.new()
	occluded_target.add_to_group(&"interactables")
	add_child_autofree(occluded_target)
	occluded_target.global_position = origin.global_position + Vector3(0.0, 0.0, -8.0)

	await get_tree().physics_frame
	await get_tree().physics_frame

	sonar.trigger_sonar(origin)

	assert_eq(sonar.raycast_count, 2, "Should cast one ray per selected target.")
	assert_false(
		sonar.occlusion_results.get(clear_target.get_instance_id(), true),
		"Target in front of wall must not be occluded."
	)
	assert_true(
		sonar.occlusion_results.get(occluded_target.get_instance_id(), false),
		"Target behind wall must be occluded."
	)
