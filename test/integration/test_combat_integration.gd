## Cross-system combat integration tests verifying weapons, factions, health, and real enemies.
class_name TestCombatIntegration
extends GutTest

const EVIL_GOON_SCENE: PackedScene = preload("res://enemies/evil_goon.tscn")
const ENEMY_SQUID_SCENE: PackedScene = preload("res://enemies/squid/enemy_squid.tscn")
const SPEAR_DRONE_SCENE: PackedScene = preload("res://enemies/spear_drone.tscn")
const HEX_SHIELD_SCENE: PackedScene = preload("res://enemies/hex_shield_sphere.tscn")

## Active headless arena instance for the current test.
var arena: CombatArenaHelper = null


## Builds a fresh combat arena before each integration test.
func before_each() -> void:
	arena = CombatArenaHelper.create_in_test(self)


## Cleans up world-spawned projectiles and smoke volumes after each test.
func after_each() -> void:
	if is_instance_valid(arena):
		arena.cleanup_world_spawns()
	await get_tree().process_frame


## Verifies arena helper pairs MockPlayer with HealthComponent and FactionComponent cleanly.
func test_arena_pairs_mock_player_with_health_and_faction() -> void:
	assert_not_null(arena.player, "Arena must create MockPlayer.")
	assert_not_null(arena.player_health, "MockPlayer must expose HealthComponent.")
	assert_not_null(arena.player_faction, "MockPlayer must expose FactionComponent.")
	assert_true(arena.player.is_in_group(&"player"), "MockPlayer must be in 'player' group.")
	assert_eq(arena.player_faction.faction, Types.Faction.PLAYER)
	assert_eq(
		FactionComponent.get_faction_component(arena.player),
		arena.player_faction,
		"FactionComponent lookup must resolve arena player's faction."
	)


## Verifies hitscan fire damages hostile EnemySquid, emits health_changed/died, and enemy_killed.
func test_hitscan_kills_hostile_enemy_squid_and_emits_signals() -> void:
	var squid: EnemySquid = ENEMY_SQUID_SCENE.instantiate() as EnemySquid
	arena.add_child(squid)
	squid.global_position = Vector3(0.0, 0.0, -6.0)
	squid.health_component.max_health = 50
	squid.health_component.current_health = 50

	await get_tree().physics_frame
	await get_tree().physics_frame

	assert_true(
		arena.player_faction.is_hostile_to(squid.faction_component),
		"Player faction must be hostile to EnemySquid."
	)
	assert_true(
		squid.faction_component.is_hostile_to(arena.player_faction),
		"EnemySquid faction must be hostile to Player."
	)

	watch_signals(squid.health_component)
	watch_signals(Events)

	arena.aim_player_at(squid.global_position + Vector3(0.0, 0.55, 0.0))
	var first_hit: Dictionary = arena.fire_hitscan_ray(25)
	assert_false(first_hit.is_empty(), "Hitscan ray must hit EnemySquid collider.")
	assert_true(bool(first_hit.get("damaged", false)), "Hostile squid must receive hitscan damage.")
	assert_eq(squid.health_component.current_health, 25, "Squid HP should drop from 50 to 25.")
	assert_signal_emitted_with_parameters(squid.health_component, &"health_changed", [25])
	assert_signal_not_emitted(squid.health_component, &"died")

	var lethal_hit: Dictionary = arena.fire_hitscan_ray(25)
	assert_true(bool(lethal_hit.get("damaged", false)), "Second hitscan ray should finish squid.")
	assert_eq(squid.health_component.current_health, 0, "Squid HP should reach 0.")
	assert_signal_emitted(squid.health_component, &"died")
	assert_signal_emitted(Events, &"enemy_killed")


## Verifies FactionComponent passive and friendly masks block hitscan damage on real enemies.
func test_faction_hostility_blocks_damage_to_passive_or_friendly_enemy() -> void:
	var goon: EvilGoon = EVIL_GOON_SCENE.instantiate() as EvilGoon
	arena.add_child(goon)
	goon.global_position = Vector3(0.0, 1.0, -5.0)
	goon.freeze = true
	goon.health_component.max_health = 100
	goon.health_component.current_health = 100

	await get_tree().physics_frame
	await get_tree().physics_frame

	goon.faction_component.is_passive = true
	assert_false(
		arena.player_faction.is_hostile_to(goon.faction_component),
		"Passive target must not be evaluated as hostile."
	)

	arena.aim_player_at(goon.global_position)
	var passive_hit: Dictionary = arena.fire_hitscan_ray(30, 50.0, true)
	assert_false(passive_hit.is_empty(), "Ray should still collide with passive body.")
	assert_false(
		bool(passive_hit.get("damaged", true)), "Passive enemy must not take hostile-gated damage."
	)
	assert_eq(goon.health_component.current_health, 100, "Passive enemy health must stay intact.")

	goon.faction_component.is_passive = false
	goon.faction_component.set_faction(Types.Faction.CIVILIAN)
	var friendly_hit: Dictionary = arena.fire_hitscan_ray(30, 50.0, true)
	assert_false(
		bool(friendly_hit.get("damaged", true)),
		"Non-hostile civilian faction must not take damage."
	)
	assert_eq(goon.health_component.current_health, 100)


## Verifies multi-pellet shotgun spread accumulates damage across hits and shatters HexShieldSphere.
func test_shotgun_spread_accumulates_damage_and_destroys_hex_shield() -> void:
	var shield: HexShieldSphere = HEX_SHIELD_SCENE.instantiate() as HexShieldSphere
	shield.auto_generate = false
	shield.free_on_explode = false
	shield.max_health = 60
	arena.add_child(shield)
	shield.global_position = Vector3(0.0, 1.6, -6.0)

	await get_tree().physics_frame
	await get_tree().physics_frame

	watch_signals(shield)
	arena.aim_player_at(shield.global_position)

	var hits: Array[Dictionary] = arena.fire_shotgun_spread(8, 10, 2.0)
	assert_gt(hits.size(), 5, "Close-range shotgun blast should land multiple pellets on shield.")
	assert_eq(shield.current_health, 0, "8x10 pellet burst should deplete 60 HP HexShieldSphere.")
	assert_signal_emitted(shield, &"shield_hit")
	assert_signal_emitted(shield, &"shield_destroyed")

	shield.deactivate_for_reuse()
	if shield.get_parent() == null:
		arena.add_child(shield)


## Verifies ShephardWrench melee light and heavy attacks hit and kill real EvilGoon.
func test_melee_wrench_hits_and_kills_evil_goon() -> void:
	var goon: EvilGoon = EVIL_GOON_SCENE.instantiate() as EvilGoon
	arena.add_child(goon)
	goon.global_position = Vector3(0.0, 1.4, -1.6)
	goon.freeze = true
	goon.health_component.max_health = 80
	goon.health_component.current_health = 80

	var wrench: ShephardWrench = arena.equip_melee_wrench()
	await get_tree().physics_frame
	await get_tree().physics_frame

	watch_signals(wrench)
	watch_signals(goon.health_component)
	arena.aim_player_at(goon.global_position)

	assert_true(wrench.shoot(arena.camera), "Equipped wrench should start light swing.")
	wrench.call(&"_perform_melee_hit")
	assert_signal_emitted(wrench, &"melee_hit")
	assert_eq(
		goon.health_component.current_health,
		80 - wrench.light_damage,
		"Light wrench strike must reduce EvilGoon health by light_damage."
	)

	wrench.set(&"_next_swing_ready_msec", 0.0)
	assert_true(wrench.secondary_fire(arena.camera), "Heavy wrench swing should start.")
	wrench.call(&"_perform_melee_hit")
	assert_eq(
		goon.health_component.current_health,
		0,
		"Follow-up heavy wrench strike must reduce EvilGoon health to 0."
	)
	assert_signal_emitted(goon.health_component, &"died")


## Verifies throwable weapons launch projectiles toward real enemies and decrement ammo.
func test_throwable_weapons_launch_projectiles_toward_enemy() -> void:
	var squid: EnemySquid = ENEMY_SQUID_SCENE.instantiate() as EnemySquid
	arena.add_child(squid)
	squid.global_position = Vector3(0.0, 0.0, -8.0)

	var smoke_weapon: ThrowableWeapon = arena.equip_smoke_grenade(2)
	var rocket_weapon: ThrowableWeapon = arena.equip_signal_rocket(2)
	await get_tree().physics_frame

	arena.aim_player_at(squid.global_position + Vector3(0.0, 0.8, 0.0))

	assert_true(smoke_weapon.shoot(arena.camera), "SmokeGrenadeWeapon should throw toward enemy.")
	assert_eq(smoke_weapon.current_ammo, 1, "Throwing smoke grenade must consume 1 ammo.")

	assert_true(rocket_weapon.shoot(arena.camera), "SignalRocketWeapon should throw toward enemy.")
	assert_eq(
		rocket_weapon.current_ammo,
		0,
		"Throwing single-stack signal rocket must expend its remaining ammo."
	)

	var root: Window = get_tree().root
	var smoke_projs: Array[Node] = root.find_children("*", "SmokeGrenadeProjectile", true, false)
	var rocket_projs: Array[Node] = root.find_children("*", "SignalRocketProjectile", true, false)
	assert_gt(smoke_projs.size(), 0, "Smoke grenade throw must spawn SmokeGrenadeProjectile.")
	assert_gt(rocket_projs.size(), 0, "Signal rocket throw must spawn SignalRocketProjectile.")

	var launched_smoke: RigidBody3D = smoke_projs[0] as RigidBody3D
	assert_lt(
		launched_smoke.linear_velocity.z,
		-1.0,
		"Thrown projectile must travel forward (-Z) toward the aimed enemy."
	)


## Verifies integrated hitscan kill triggers HealthComponent death pooling and pool reset.
func test_weapon_kill_triggers_spear_drone_death_pooling_and_reset() -> void:
	var drone: SpearDrone = SPEAR_DRONE_SCENE.instantiate() as SpearDrone
	arena.add_child(drone)
	drone.global_position = Vector3(0.0, 1.6, -5.0)

	var drone_health: HealthComponent = (
		drone.get_node("Components/HealthComponent") as HealthComponent
	)
	assert_not_null(drone_health, "SpearDrone must contain Components/HealthComponent.")
	drone_health.use_pooling = true
	drone_health.max_health = 50
	drone_health.current_health = 50

	await get_tree().physics_frame
	await get_tree().physics_frame

	watch_signals(drone_health)
	arena.aim_player_at(drone.global_position)

	var kill_hit: Dictionary = arena.fire_hitscan_ray(50)
	assert_false(kill_hit.is_empty(), "Hitscan ray must strike SpearDrone.")
	assert_true(bool(kill_hit.get("damaged", false)), "SpearDrone must receive lethal damage.")
	assert_eq(drone_health.current_health, 0)
	assert_signal_emitted(drone_health, &"died")
	assert_false(drone.visible, "Pooled dead SpearDrone must be hidden.")
	assert_eq(
		drone.global_position,
		Vector3(0.0, -10000.0, 0.0),
		"Pooled dead SpearDrone must be teleported to pool park position."
	)
	assert_eq(
		drone.process_mode,
		Node.PROCESS_MODE_DISABLED,
		"Pooled dead SpearDrone must have processing disabled."
	)
	assert_false(drone.is_physics_processing(), "SpearDrone _on_died must disable physics.")

	# HealthComponent.reset() restores health state and allows taking damage again
	drone_health.reset()
	assert_eq(drone_health.current_health, 50, "Reset must restore max health.")
	drone_health.take_damage(10)
	assert_eq(
		drone_health.current_health, 40, "Reset must allow HealthComponent to receive damage again."
	)

	# Direct-parent pooled enemy (EvilGoon) also restores visibility & process_mode on reset()
	var goon: EvilGoon = EVIL_GOON_SCENE.instantiate() as EvilGoon
	arena.add_child(goon)
	goon.global_position = Vector3(0.0, 1.4, -4.0)
	goon.freeze = true
	goon.health_component.use_pooling = true
	goon.health_component.max_health = 40
	goon.health_component.current_health = 40
	goon.health_component.take_damage(40)
	assert_false(goon.visible, "Pooled dead EvilGoon must be hidden.")
	assert_eq(goon.process_mode, Node.PROCESS_MODE_DISABLED)

	goon.health_component.reset()
	assert_eq(goon.health_component.current_health, 40, "Reset must restore EvilGoon max health.")
	assert_true(goon.visible, "Reset must restore visibility on direct-parent Node3D actor.")
	assert_eq(
		goon.process_mode,
		Node.PROCESS_MODE_INHERIT,
		"Reset must restore process mode on direct-parent Node3D actor."
	)
