## Unit tests verifying [ShephardWrench] melee damage dispatch and [CombatUtils] signatures.
class_name TestShephardWrench
extends GutTest

## The wrench instance under test.
var wrench: ShephardWrench = null


## Mock 3-argument `take_damage(amount, hit_pos, direction)` enemy (e.g. EvilGoon).
class ThreeArgEnemy:
	extends CharacterBody3D

	var health: int = 100
	var last_hit_pos: Vector3 = Vector3.ZERO
	var last_direction: Vector3 = Vector3.ZERO

	func take_damage(amount: int, hit_pos: Vector3, direction: Vector3) -> void:
		health -= amount
		last_hit_pos = hit_pos
		last_direction = direction


## Mock 1-argument `take_damage(amount)` target.
class OneArgTarget:
	extends CharacterBody3D

	var health: int = 100

	func take_damage(amount: int) -> void:
		health -= amount


## Mock 2-argument `take_damage(amount, source_position)` target (e.g. Player).
class TwoArgTarget:
	extends CharacterBody3D

	var health: int = 100
	var last_source_pos: Vector3 = Vector3.ZERO

	func take_damage(amount: int, source_position: Vector3 = Vector3.INF) -> void:
		health -= amount
		last_source_pos = source_position


## Mock `apply_damage(amount)` target (e.g. TacticalAgent).
class ApplyDamageTarget:
	extends CharacterBody3D

	var health: float = 100.0

	func apply_damage(amount: float) -> void:
		health -= amount


## Mock [HealthComponent]-only target exposing a `health_component` property.
class PropertyHealthTarget:
	extends CharacterBody3D

	var health_component: HealthComponent = null


## Sets up a fresh [ShephardWrench] before each test case.
func before_each() -> void:
	wrench = ShephardWrench.new()
	add_child_autofree(wrench)


## Verifies 3-arg `take_damage` targets receive damage, hit_pos, direction, and enemy flag.
func test_melee_damage_three_arg_take_damage_enemy() -> void:
	var enemy: ThreeArgEnemy = ThreeArgEnemy.new()
	enemy.collision_layer = CollisionLayers.MASK_ENEMIES
	add_child_autofree(enemy)

	var hit_pos: Vector3 = Vector3(1.0, 2.0, 3.0)
	var hit_dir: Vector3 = Vector3.FORWARD
	var hit_enemy: bool = wrench._apply_melee_damage(enemy, 25, hit_pos, hit_dir)

	assert_eq(enemy.health, 75, "3-arg take_damage enemy should lose health.")
	assert_eq(enemy.last_hit_pos, hit_pos, "3-arg take_damage should receive hit position.")
	assert_eq(enemy.last_direction, hit_dir, "3-arg take_damage should receive direction.")
	assert_true(hit_enemy, "Enemy collision layer should return true for flesh audio.")


## Verifies 1-argument `take_damage` targets receive damage without argument-count mismatch.
func test_melee_damage_one_arg_take_damage_target() -> void:
	var target: OneArgTarget = OneArgTarget.new()
	add_child_autofree(target)

	var hit_enemy: bool = wrench._apply_melee_damage(target, 30, Vector3.ONE, Vector3.RIGHT)

	assert_eq(target.health, 70, "1-arg take_damage target should lose health cleanly.")
	assert_false(hit_enemy, "Non-enemy collision layer should return false.")


## Verifies 2-argument `take_damage(amount, source_position)` targets receive damage and origin.
func test_melee_damage_two_arg_take_damage_target() -> void:
	var target: TwoArgTarget = TwoArgTarget.new()
	add_child_autofree(target)

	var hit_pos: Vector3 = Vector3(4.0, 1.0, -2.0)
	wrench._apply_melee_damage(target, 20, hit_pos, Vector3.BACK)

	assert_eq(target.health, 80, "2-arg take_damage target should lose health.")
	assert_eq(target.last_source_pos, hit_pos, "2-arg take_damage should receive hit position.")


## Verifies `apply_damage(amount: float)` targets receive melee damage.
func test_melee_damage_apply_damage_target() -> void:
	var target: ApplyDamageTarget = ApplyDamageTarget.new()
	target.collision_layer = CollisionLayers.MASK_ENEMIES
	add_child_autofree(target)

	var hit_enemy: bool = wrench._apply_melee_damage(target, 15, Vector3.ZERO, Vector3.FORWARD)

	assert_almost_eq(target.health, 85.0, 0.01, "apply_damage target should lose health.")
	assert_true(hit_enemy, "Enemy apply_damage target should return true.")


## Verifies SpearDrone-style `Components/HealthComponent` enemies take melee damage and return true.
func test_melee_damage_nested_components_health_component_enemy() -> void:
	var drone: CharacterBody3D = CharacterBody3D.new()
	drone.collision_layer = CollisionLayers.MASK_ENEMIES
	add_child_autofree(drone)

	var components_node: Node = Node.new()
	components_node.name = "Components"
	drone.add_child(components_node)

	var health_comp: HealthComponent = HealthComponent.new()
	health_comp.name = "HealthComponent"
	health_comp.max_health = 100
	components_node.add_child(health_comp)
	health_comp.current_health = 100

	var hit_enemy: bool = wrench._apply_melee_damage(drone, 25, Vector3.ZERO, Vector3.FORWARD)

	assert_eq(
		health_comp.current_health,
		75,
		"Nested Components/HealthComponent enemy should take melee damage."
	)
	assert_true(hit_enemy, "Enemy collision layer should trigger flesh audio return flag.")


## Verifies TentacleEnemy-style direct `$HealthComponent` enemies take melee damage.
func test_melee_damage_direct_child_health_component_enemy() -> void:
	var tentacle: PropertyHealthTarget = PropertyHealthTarget.new()
	tentacle.collision_layer = CollisionLayers.MASK_ENEMIES
	add_child_autofree(tentacle)

	var health_comp: HealthComponent = HealthComponent.new()
	health_comp.name = "HealthComponent"
	health_comp.max_health = 100
	tentacle.add_child(health_comp)
	tentacle.health_component = health_comp
	health_comp.current_health = 100

	var hit_enemy: bool = wrench._apply_melee_damage(tentacle, 40, Vector3.ZERO, Vector3.FORWARD)

	assert_eq(
		health_comp.current_health, 60, "Direct HealthComponent enemy should take melee damage."
	)
	assert_true(hit_enemy, "Enemy collision layer should return true.")


## Verifies child collider hits forward damage to a parent owning `Components/HealthComponent`.
func test_melee_damage_child_collider_forwards_to_parent_health_component() -> void:
	var drone: CharacterBody3D = CharacterBody3D.new()
	drone.collision_layer = CollisionLayers.MASK_ENEMIES
	add_child_autofree(drone)

	var components_node: Node = Node.new()
	components_node.name = "Components"
	drone.add_child(components_node)

	var health_comp: HealthComponent = HealthComponent.new()
	health_comp.name = "HealthComponent"
	health_comp.max_health = 100
	components_node.add_child(health_comp)
	health_comp.current_health = 100

	var hitbox: StaticBody3D = StaticBody3D.new()
	drone.add_child(hitbox)

	var hit_enemy: bool = wrench._apply_melee_damage(hitbox, 35, Vector3.ZERO, Vector3.FORWARD)

	assert_eq(
		health_comp.current_health,
		65,
		"Child collider should forward melee damage to parent Components/HealthComponent."
	)
	assert_true(hit_enemy, "Parent enemy collision layer should return true.")


## Verifies hitting a non-damageable wall does not damage sibling enemies under the same parent.
func test_melee_damage_wall_does_not_damage_sibling_enemy() -> void:
	var level_root: Node3D = Node3D.new()
	add_child_autofree(level_root)

	var wall: StaticBody3D = StaticBody3D.new()
	wall.collision_layer = CollisionLayers.MASK_ENVIRONMENT
	level_root.add_child(wall)

	var sibling_enemy: CharacterBody3D = CharacterBody3D.new()
	sibling_enemy.collision_layer = CollisionLayers.MASK_ENEMIES
	level_root.add_child(sibling_enemy)

	var health_comp: HealthComponent = HealthComponent.new()
	health_comp.name = "HealthComponent"
	health_comp.max_health = 100
	sibling_enemy.add_child(health_comp)
	health_comp.current_health = 100

	var hit_enemy: bool = wrench._apply_melee_damage(wall, 50, Vector3.ZERO, Vector3.FORWARD)

	assert_false(hit_enemy, "Environment wall should not report enemy hit.")
	assert_eq(
		health_comp.current_health,
		100,
		"Hitting a wall must not damage sibling enemies under the same parent."
	)
