## Regression tests for HexShieldSphere static geometry caching, single-tween spawn,
## per-imp shield reuse across expiry/explosion cycles, and zero orphan leaks.
class_name TestHexShieldReuse
extends GutTest

## The [HexShieldSphere] scene under test.
const HEX_SHIELD_SCENE: PackedScene = preload("res://enemies/hex_shield_sphere.tscn")

## Isolated container freed after each test.
var _test_root: Node3D = null


## Sets up a clean test root and clears static geometry cache before each test.
func before_each() -> void:
	HexShieldSphere.clear_geometry_cache()
	_test_root = Node3D.new()
	add_child_autofree(_test_root)


## Clears static geometry cache after each test so static resources do not linger at exit.
func after_each() -> void:
	HexShieldSphere.clear_geometry_cache()


## Verifies 3 EnemyImp instances share cached ArrayMesh and ConvexPolygonShape3D resources.
func test_three_imps_share_cached_geometry_and_convex_hulls() -> void:
	var imps: Array[EnemyImp] = []
	var shields: Array[HexShieldSphere] = []

	for i: int in range(3):
		var imp: EnemyImp = EnemyImp.new()
		imp.position = Vector3(float(i) * 4.0, 0.0, 0.0)
		_test_root.add_child(imp)
		imps.append(imp)

		assert_true(imp._deploy_hex_shield(), "Imp %d must deploy shield." % i)
		var shield: HexShieldSphere = (
			NodeQuery.find_first_child_of_type(imp, HexShieldSphere) as HexShieldSphere
		)
		assert_not_null(shield, "Imp %d must have active HexShieldSphere child." % i)
		shields.append(shield)

	var first_shield: HexShieldSphere = shields[0]
	assert_eq(first_shield._tile_meshes.size(), 162, "Default subdivisions=2 yields 162 tiles.")
	assert_eq(first_shield._tile_shapes.size(), 162, "Default subdivisions=2 yields 162 shapes.")

	for imp_idx: int in range(1, 3):
		var other: HexShieldSphere = shields[imp_idx]
		assert_ne(other, first_shield, "Each imp owns its own HexShieldSphere node.")
		assert_eq(other._tile_meshes.size(), first_shield._tile_meshes.size())
		assert_eq(other._tile_shapes.size(), first_shield._tile_shapes.size())
		for tile_idx: int in range(first_shield._tile_meshes.size()):
			assert_same(
				other._tile_meshes[tile_idx].mesh,
				first_shield._tile_meshes[tile_idx].mesh,
				"Imp %d tile %d must share cached ArrayMesh." % [imp_idx, tile_idx]
			)
			assert_same(
				other._tile_shapes[tile_idx].shape,
				first_shield._tile_shapes[tile_idx].shape,
				"Imp %d tile %d must share cached ConvexPolygonShape3D." % [imp_idx, tile_idx]
			)


## Verifies redeploying after expiry reuses the same shield and allocates zero child nodes.
func test_imp_reuses_shield_across_expiry_cycles_without_new_allocations() -> void:
	var imp: EnemyImp = EnemyImp.new()
	_test_root.add_child(imp)

	assert_null(
		NodeQuery.find_first_child_of_type(imp, HexShieldSphere),
		"No HexShieldSphere child before first deployment."
	)
	assert_true(imp._deploy_hex_shield(), "First deployment must succeed.")

	var first_shield: HexShieldSphere = (
		NodeQuery.find_first_child_of_type(imp, HexShieldSphere) as HexShieldSphere
	)
	assert_not_null(first_shield)
	assert_false(first_shield.free_on_explode, "Imp shield must disable free_on_explode.")
	assert_false(first_shield.auto_generate, "Imp shield must disable auto_generate.")
	assert_false(first_shield.is_processing())
	assert_false(first_shield.is_physics_processing())

	var initial_mesh_ids: Array[int] = []
	var initial_shape_ids: Array[int] = []
	for m: MeshInstance3D in first_shield._tile_meshes:
		initial_mesh_ids.append(m.get_instance_id())
	for s: CollisionShape3D in first_shield._tile_shapes:
		initial_shape_ids.append(s.get_instance_id())

	# Damage shield so shader parameters and health are dirty before despawn.
	first_shield.take_damage(25, imp.global_position + Vector3.FORWARD)
	assert_eq(first_shield.current_health, imp.hex_shield_health - 25)

	# Expire/despawn shield and confirm detached state.
	imp._despawn_hex_shield()
	await wait_process_frames(1)

	assert_null(
		NodeQuery.find_first_child_of_type(imp, HexShieldSphere),
		"Despawned shield must be detached from imp."
	)
	assert_true(is_instance_valid(first_shield), "Cached shield must remain alive when detached.")
	for i: int in range(first_shield._tile_meshes.size()):
		assert_false(first_shield._tile_meshes[i].visible, "Deactivated tiles must be hidden.")
		assert_true(first_shield._tile_shapes[i].disabled, "Deactivated shapes must be disabled.")

	# Redeploy across multiple cycles and verify exact node/resource reuse and clean state reset.
	for cycle: int in range(3):
		imp._can_spawn_shield = true
		assert_true(imp._deploy_hex_shield(), "Redeploy cycle %d must succeed." % cycle)
		var reused: HexShieldSphere = (
			NodeQuery.find_first_child_of_type(imp, HexShieldSphere) as HexShieldSphere
		)
		assert_same(reused, first_shield, "Cycle %d must reuse the same HexShieldSphere." % cycle)
		assert_eq(reused.current_health, imp.hex_shield_health, "Health must reset on redeploy.")
		assert_false(reused._is_destroyed, "Destroyed flag must reset on redeploy.")
		for i: int in range(reused._tile_meshes.size()):
			assert_eq(
				reused._tile_meshes[i].get_instance_id(),
				initial_mesh_ids[i],
				"Redeploy must not allocate new MeshInstance3D nodes."
			)
			assert_eq(
				reused._tile_shapes[i].get_instance_id(),
				initial_shape_ids[i],
				"Redeploy must not allocate new CollisionShape3D nodes."
			)
			assert_almost_eq(
				float(
					reused._tile_meshes[i].get_instance_shader_parameter(
						HexShieldSphere.PARAM_DAMAGE_RATIO
					)
				),
				0.0,
				0.001
			)
			assert_almost_eq(
				float(
					reused._tile_meshes[i].get_instance_shader_parameter(
						HexShieldSphere.PARAM_OPACITY
					)
				),
				1.0,
				0.001
			)
		imp._despawn_hex_shield()
		await wait_process_frames(1)


## Verifies breaking a shield plays explosion, detaches cleanly, and redeploys with full health.
func test_broken_shield_detaches_and_redeploys_cleanly() -> void:
	var imp: EnemyImp = EnemyImp.new()
	_test_root.add_child(imp)
	assert_true(imp._deploy_hex_shield())

	var shield: HexShieldSphere = (
		NodeQuery.find_first_child_of_type(imp, HexShieldSphere) as HexShieldSphere
	)
	assert_not_null(shield)
	watch_signals(shield)

	# Break shield with lethal damage.
	shield.take_damage(imp.hex_shield_health + 10, imp.global_position + Vector3.FORWARD)
	assert_signal_emitted(shield, &"shield_destroyed")
	assert_true(shield._is_destroyed)
	assert_null(imp._active_shield, "Imp must clear _active_shield immediately on destruction.")

	# Complete explosion callback and confirm clean detachment without freeing.
	shield._finish_explode()
	await wait_process_frames(1)
	assert_true(is_instance_valid(shield), "Reusable shield must not be freed on explode.")
	assert_null(
		NodeQuery.find_first_child_of_type(imp, HexShieldSphere),
		"Shield must detach from imp after explosion finishes."
	)

	# Redeploy after cooldown and confirm full health and active state.
	imp._can_spawn_shield = true
	assert_true(imp._deploy_hex_shield())
	var redeployed: HexShieldSphere = (
		NodeQuery.find_first_child_of_type(imp, HexShieldSphere) as HexShieldSphere
	)
	assert_same(redeployed, shield, "Redeploy after break must reuse the same shield.")
	assert_eq(redeployed.current_health, imp.hex_shield_health)
	assert_false(redeployed._is_destroyed)


## Verifies generate_shield schedules animations on _master_tween without per-tile tweens.
func test_generate_shield_uses_single_master_tween_without_tile_tweens() -> void:
	var shield: HexShieldSphere = HEX_SHIELD_SCENE.instantiate() as HexShieldSphere
	assert_not_null(shield)
	assert_true(shield.free_on_explode, "Standalone shield must default free_on_explode=true.")
	assert_true(shield.auto_generate, "Standalone shield must default auto_generate=true.")
	shield.generation_duration = 0.1
	_test_root.add_child(shield)

	assert_not_null(shield._master_tween, "generate_shield must create _master_tween.")
	assert_true(is_instance_valid(shield._master_tween))

	await wait_seconds(0.15)
	for i: int in range(shield._tile_tweens.size()):
		assert_null(
			shield._tile_tweens[i],
			"generate_shield must not allocate per-tile Tween at index %d." % i
		)
	assert_true(shield._tile_meshes[0].visible, "Seed tile must become visible during generation.")


## Verifies imp death and tree exit free detached cached shields with zero orphan leaks.
func test_imp_death_and_exit_tree_free_detached_cached_shield() -> void:
	var imp_die: EnemyImp = EnemyImp.new()
	_test_root.add_child(imp_die)
	assert_true(imp_die._deploy_hex_shield())
	var detached_shield_a: HexShieldSphere = imp_die._cached_shield
	imp_die._despawn_hex_shield()
	assert_null(detached_shield_a.get_parent())

	imp_die.health_component.take_damage(imp_die.health_component.current_health)
	await wait_process_frames(2)
	assert_false(
		is_instance_valid(detached_shield_a), "Imp death must free detached _cached_shield."
	)

	var imp_exit: EnemyImp = EnemyImp.new()
	_test_root.add_child(imp_exit)
	assert_true(imp_exit._deploy_hex_shield())
	var detached_shield_b: HexShieldSphere = imp_exit._cached_shield
	imp_exit._despawn_hex_shield()
	assert_null(detached_shield_b.get_parent())

	imp_exit.queue_free()
	await wait_process_frames(2)
	assert_false(
		is_instance_valid(detached_shield_b), "Imp _exit_tree must free detached _cached_shield."
	)
