## Regression tests for [DestructibleGlass] background Voronoi precomputation and hull reuse.
extends GutTest

const DESTRUCTIBLE_GLASS_SCENE: PackedScene = preload("res://interactables/destructible_glass.tscn")


## Verifies instant breach on the same frame as tree entry waits cleanly for worker completion.
func test_instant_breach_before_worker_completion() -> void:
	var holder: Node3D = Node3D.new()
	add_child_autofree(holder)
	var glass: DestructibleGlass = DESTRUCTIBLE_GLASS_SCENE.instantiate() as DestructibleGlass
	assert_not_null(glass)
	glass.size = Vector2(2.0, 2.0)
	glass.break_radius = 0.28
	holder.add_child(glass)

	# Trigger breach immediately without awaiting frames so worker task may still be in flight.
	glass.take_damage(60.0, glass.global_position, Vector3.FORWARD)
	assert_true(glass.is_broken())
	assert_eq(glass._precompute_task_id, -1)
	assert_gt(glass.get_alive_shard_count(), 4)
	assert_eq(glass._mesh_rebuild_count, 1)


## Verifies single mesh rebuild per breach and zero duplicate convex hull cooks across hits.
func test_single_mesh_rebuild_and_hull_reuse_across_breaches() -> void:
	var holder: Node3D = Node3D.new()
	add_child_autofree(holder)
	var glass: DestructibleGlass = DESTRUCTIBLE_GLASS_SCENE.instantiate() as DestructibleGlass
	assert_not_null(glass)
	glass.size = Vector2(2.0, 2.0)
	glass.break_radius = 0.28
	holder.add_child(glass)

	await get_tree().process_frame
	await get_tree().process_frame

	glass.take_damage(60.0, glass.global_position, Vector3.FORWARD)
	assert_true(glass.is_broken())
	assert_eq(glass._mesh_rebuild_count, 1)

	var alive_after_first: int = glass.get_alive_shard_count()
	assert_gt(alive_after_first, 4)

	var debris_count: int = 0
	for child: Node in holder.get_children():
		if child is RigidBody3D:
			debris_count += 1
	assert_gt(debris_count, 0)
	assert_lte(debris_count, DestructibleGlass.MAX_DEBRIS_PER_HIT)

	var cooks_after_first: int = glass._convex_hull_cook_count
	assert_eq(cooks_after_first, alive_after_first + debris_count)

	# Subsequent hit must reuse existing static shard hulls for falling debris (zero new cooks).
	glass.take_damage(60.0, glass.global_position + Vector3(0.75, 0.75, 0.0), Vector3.FORWARD)
	assert_lt(glass.get_alive_shard_count(), alive_after_first)
	assert_eq(glass._mesh_rebuild_count, 2)
	assert_eq(glass._convex_hull_cook_count, cooks_after_first)


## Verifies repair_glass restores intact state, restarts precomputation, and repeats cleanly.
func test_repair_glass_cycles_and_precompute_restart() -> void:
	var holder: Node3D = Node3D.new()
	add_child_autofree(holder)
	var glass: DestructibleGlass = DESTRUCTIBLE_GLASS_SCENE.instantiate() as DestructibleGlass
	assert_not_null(glass)
	glass.size = Vector2(1.5, 2.0)
	holder.add_child(glass)

	for _cycle: int in range(2):
		await get_tree().process_frame
		glass.shatter(glass.global_position, Vector3.FORWARD)
		assert_true(glass.is_broken())
		assert_eq(glass._mesh_rebuild_count, 1)

		glass.repair_glass()
		assert_false(glass.is_broken())
		assert_eq(glass.get_alive_shard_count(), 1)
		assert_eq(glass._mesh_rebuild_count, 0)
		assert_eq(glass._convex_hull_cook_count, 0)
		assert_ne(glass._precompute_task_id, -1)


## Verifies ARMORED panes never schedule Voronoi worker tasks and mode toggles stay safe.
func test_armored_mode_skips_voronoi_precomputation() -> void:
	var armored: DestructibleGlass = DESTRUCTIBLE_GLASS_SCENE.instantiate() as DestructibleGlass
	assert_not_null(armored)
	armored.mode = DestructibleGlass.GlassMode.ARMORED
	add_child_autofree(armored)

	assert_eq(armored._precompute_task_id, -1)
	assert_true(armored._precomputed_voronoi.is_empty())

	armored.take_damage(500.0, armored.global_position, Vector3.FORWARD)
	assert_false(armored.is_broken())
	assert_eq(armored._precompute_task_id, -1)
	assert_eq(armored._mesh_rebuild_count, 0)
	assert_eq(armored._convex_hull_cook_count, 0)

	# Toggling ARMORED -> BREAKABLE schedules precomputation; toggling back cancels cleanly.
	armored.mode = DestructibleGlass.GlassMode.BREAKABLE
	assert_ne(armored._precompute_task_id, -1)
	armored.mode = DestructibleGlass.GlassMode.ARMORED
	assert_eq(armored._precompute_task_id, -1)
	assert_true(armored._precomputed_voronoi.is_empty())


## Verifies runtime size changes and immediate exit_tree wait cleanly for worker tasks.
func test_size_change_and_immediate_exit_tree_wait_cleanly() -> void:
	var holder: Node3D = Node3D.new()
	add_child_autofree(holder)
	var glass: DestructibleGlass = DESTRUCTIBLE_GLASS_SCENE.instantiate() as DestructibleGlass
	assert_not_null(glass)
	holder.add_child(glass)

	glass.size = Vector2(2.5, 2.0)
	assert_ne(glass._precompute_task_id, -1)
	glass.take_damage(60.0, glass.global_position, Vector3.FORWARD)
	assert_true(glass.is_broken())
	assert_gt(glass.get_alive_shard_count(), 4)

	# Instantiate a second pane and immediately remove it to test _exit_tree task join.
	var ephemeral: DestructibleGlass = DESTRUCTIBLE_GLASS_SCENE.instantiate() as DestructibleGlass
	assert_not_null(ephemeral)
	holder.add_child(ephemeral)
	assert_ne(ephemeral._precompute_task_id, -1)
	ephemeral.free()
	assert_true(true)
