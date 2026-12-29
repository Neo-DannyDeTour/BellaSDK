## Unit test suite validating [Turret] targeting, state progression, and hostility.
class_name TestTurret
extends GutTest

## Preloaded packed scene reference for the turret under test.
const TURRET_SCENE: PackedScene = preload("res://enemies/turret.tscn")

## The Turret node instance under test.
var turret: Turret = null

## Dummy node for target tracking.
var dummy_target: Node3D = null

## Health component for damage testing.
var health_comp: HealthComponent = null


## Prepares turret instance, mock target, and components before each test run.
func before_each() -> void:
	print("TestTurret: before_each() setup.")

	var raw_instance: Variant = TURRET_SCENE.instantiate()
	if raw_instance is Turret:
		turret = raw_instance
	add_child_autofree(turret)

	dummy_target = Node3D.new()
	dummy_target.name = "DummyTarget"

	var components_node: Node = Node.new()
	components_node.name = "Components"
	dummy_target.add_child(components_node)

	health_comp = HealthComponent.new()
	health_comp.name = "HealthComponent"
	health_comp.max_health = 100
	components_node.add_child(health_comp)

	add_child_autofree(dummy_target)
	dummy_target.set("health_component", health_comp)
	health_comp._ready()


## Validates target assignment and internal health component caching.
func test_set_target() -> void:
	print("TestTurret: test_set_target() called.")
	turret.call("_set_target", dummy_target)

	assert_eq(turret.target, dummy_target, "Turret should correctly assign the target.")
	assert_eq(
		turret.target_health_comp,
		health_comp,
		"Turret should correctly cache the target's HealthComponent."
	)


## Validates transition into engagement state.
func test_change_state() -> void:
	print("TestTurret: test_change_state() called.")
	turret.call("_change_state", Turret.TurretState.ENGAGING)

	assert_eq(
		turret.current_state, Turret.TurretState.ENGAGING, "Turret state should update to ENGAGING."
	)


## Validates target damage application against cached health component.
func test_damage_player() -> void:
	print("TestTurret: test_damage_player() called.")
	turret.call("_set_target", dummy_target)
	turret.damage = 15

	turret.call("_damage_target")

	assert_eq(
		health_comp.current_health,
		85,
		"Turret should deal correct damage to the target's HealthComponent."
	)


## Validates hostile target discrimination based on faction alignment.
func test_is_hostile() -> void:
	print("TestTurret: test_is_hostile() called.")

	var mock_enemy: Node3D = Node3D.new()
	var enemy_faction: FactionComponent = FactionComponent.new()
	enemy_faction.faction = Types.Faction.ENEMY
	mock_enemy.add_child(enemy_faction)

	var mock_player: Node3D = Node3D.new()
	var player_faction: FactionComponent = FactionComponent.new()
	player_faction.faction = Types.Faction.PLAYER
	mock_player.add_child(player_faction)

	var enemy_result: Variant = turret.call("_is_hostile", mock_enemy)
	var enemy_hostile: bool = false
	if enemy_result is bool:
		enemy_hostile = enemy_result

	var player_result: Variant = turret.call("_is_hostile", mock_player)
	var player_hostile: bool = false
	if player_result is bool:
		player_hostile = player_result

	assert_false(enemy_hostile, "Should not identify same faction as hostile.")
	assert_true(player_hostile, "Should identify player faction as hostile.")

	mock_enemy.free()
	mock_player.free()


## Validates _aim_at_target() keeps a valid orthonormal basis when target is at head position.
func test_aim_at_target_same_position() -> void:
	print("TestTurret: test_aim_at_target_same_position() called.")
	turret.aim_offset = Vector3.ZERO
	turret.call("_set_target", dummy_target)
	dummy_target.global_position = turret.head.global_position
	var initial_basis: Basis = turret.head.global_transform.basis

	turret.call("_aim_at_target", 0.1)

	var result_basis: Basis = turret.head.global_transform.basis
	assert_true(result_basis.is_finite(), "Zero-distance aim must keep a finite basis.")
	assert_almost_eq(
		result_basis.determinant(), 1.0, 0.01, "Zero-distance aim must keep an orthonormal basis."
	)
	assert_true(
		result_basis.is_equal_approx(initial_basis.orthonormalized()),
		"Zero-distance aim should preserve existing head orientation."
	)


## Validates _aim_at_target() safely aims directly overhead without collinearity errors.
func test_aim_at_target_directly_overhead() -> void:
	print("TestTurret: test_aim_at_target_directly_overhead() called.")
	turret.aim_offset = Vector3.ZERO
	turret.call("_set_target", dummy_target)
	dummy_target.global_position = turret.head.global_position + Vector3(0.0, 5.0, 0.0)

	turret.call("_aim_at_target", 1.0)

	var result_basis: Basis = turret.head.global_transform.basis
	assert_true(result_basis.is_finite(), "Overhead aim must produce a finite basis.")
	assert_almost_eq(
		result_basis.determinant(), 1.0, 0.01, "Overhead aim must produce an orthonormal basis."
	)
	assert_almost_eq(
		result_basis.z.normalized().dot(Vector3.UP),
		1.0,
		0.01,
		"Overhead aim should point model front (+Z) straight up."
	)


## Validates _aim_at_target() clamps slerp weight on large delta spikes without overshooting.
func test_aim_at_target_large_delta_no_overshoot() -> void:
	print("TestTurret: test_aim_at_target_large_delta_no_overshoot() called.")
	turret.aim_offset = Vector3.ZERO
	turret.turn_speed = 8.0
	turret.call("_set_target", dummy_target)
	dummy_target.global_position = turret.head.global_position + Vector3(5.0, 0.0, 0.0)

	turret.call("_aim_at_target", 5.0)

	var result_basis: Basis = turret.head.global_transform.basis
	assert_true(result_basis.is_finite(), "Large-delta aim must produce a finite basis.")
	assert_almost_eq(
		result_basis.determinant(), 1.0, 0.01, "Large-delta aim must produce an orthonormal basis."
	)
	assert_almost_eq(
		result_basis.z.normalized().dot(Vector3.RIGHT),
		1.0,
		0.001,
		"Large-delta aim should clamp weight to 1.0 and align with target without overshoot."
	)
