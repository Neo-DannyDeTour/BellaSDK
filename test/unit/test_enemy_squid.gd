## Tests EnemySquid initialization, state transitions, puddle pool, and pool reset.
class_name TestEnemySquid
extends GutTest

## The [EnemySquid] instance under test.
var squid: EnemySquid = null


## Prepares fresh squid instance before each test.
func before_each() -> void:
	squid = EnemySquid.new()
	add_child_autofree(squid)


## Verifies squid initializes with correct collision layers, visual root, and components.
func test_squid_initialization() -> void:
	assert_not_null(squid.faction_component)
	assert_not_null(squid.health_component)
	assert_eq(squid.collision_layer, CollisionLayers.MASK_ENEMIES)
	assert_eq(squid.motion_mode, CharacterBody3D.MOTION_MODE_GROUNDED)


## Verifies reset_squid re-anchors home position and clears velocity and target.
func test_squid_reset() -> void:
	var reset_pos: Vector3 = Vector3(10.0, 2.0, -5.0)
	squid.reset_squid(reset_pos)
	assert_eq(squid.global_position, reset_pos)
	assert_eq(squid.velocity, Vector3.ZERO)


## Verifies squid is registered in mandatory enemy and damageable groups.
func test_squid_groups() -> void:
	assert_true(squid.is_in_group(&"enemy"), "Squid must be in 'enemy' group.")
	assert_true(squid.is_in_group(&"damageable"), "Squid must be in 'damageable' group.")


## Verifies take_damage reduces health and applies directional flinch impulse.
func test_squid_take_damage_and_flinch() -> void:
	var init_hp: int = squid.health_component.current_health
	var shot_dir: Vector3 = Vector3(0.0, 0.0, -1.0)
	squid.take_damage(20, squid.global_position, shot_dir)

	assert_eq(
		squid.health_component.current_health,
		init_hp - 20,
		"Squid health should decrease by damage amount."
	)
	assert_almost_eq(squid.velocity.z, -2.5, 0.1, "Squid should flinch along shot direction.")


## Verifies IDLE transitions to PATROL when skitter timer expires and returns to IDLE on arrival.
func test_squid_idle_to_patrol_and_arrival_cycle() -> void:
	assert_eq(squid.get(&"_state"), EnemySquid.SquidState.IDLE)

	squid.set(&"_skitter_timer", 0.0)
	squid.call(&"_process_idle_state", 0.05)
	assert_eq(
		squid.get(&"_state"),
		EnemySquid.SquidState.PATROL,
		"Expired idle skitter timer must transition squid to PATROL."
	)

	# Snap patrol target onto current position to trigger arrival back to IDLE
	squid.set(&"_patrol_target", squid.global_position)
	squid.call(&"_process_patrol_state", 0.05)
	assert_eq(
		squid.get(&"_state"),
		EnemySquid.SquidState.IDLE,
		"Reaching patrol target must return squid to IDLE."
	)


## Verifies hostile detection enters CHASE and exceeding deaggro distance returns to IDLE.
func test_squid_detection_chase_and_deaggro() -> void:
	var player: CharacterBody3D = CharacterBody3D.new()
	player.name = "SquidTestPlayer"
	player.add_to_group(&"player")
	player.collision_layer = CollisionLayers.MASK_PLAYER
	var fc: FactionComponent = FactionComponent.new()
	fc.faction = Types.Faction.PLAYER
	fc.hostile_mask = int(Types.Faction.ENEMY)
	player.add_child(fc)
	add_child_autofree(player)
	player.global_position = Vector3(0.0, 0.0, -5.0)

	squid.call(&"_on_detection_body_entered", player)
	assert_eq(
		squid.get(&"_state"),
		EnemySquid.SquidState.CHASE,
		"Hostile player entering detection area must transition squid to CHASE."
	)
	assert_true(squid.is_physics_processing(), "Entering CHASE must wake physics processing.")

	# Move target beyond deaggro_dist_sq (484.0 => 22m)
	player.global_position = Vector3(0.0, 0.0, -30.0)
	squid.call(&"_process_chase_state", 0.05)
	assert_eq(
		squid.get(&"_state"),
		EnemySquid.SquidState.IDLE,
		"Exceeding deaggro distance must drop target and return to IDLE."
	)
	assert_false(squid.is_physics_processing(), "Deaggro must put squid physics back to sleep.")


## Verifies WINDUP -> LEAP -> RECOVER -> CHASE state transitions, leap hitbox damage, and cooldown.
func test_squid_windup_leap_hitbox_and_recover_cycle() -> void:
	await get_tree().process_frame

	var player: CharacterBody3D = CharacterBody3D.new()
	player.name = "LeapVictim"
	player.add_to_group(&"player")
	var hc: HealthComponent = HealthComponent.new()
	hc.max_health = 100
	hc.current_health = 100
	player.add_child(hc)
	add_child_autofree(player)
	player.global_position = Vector3(0.0, 0.0, -4.0)

	squid.set(&"_target", player)
	watch_signals(Events)

	# CHASE -> WINDUP
	squid.call(&"_start_leap_windup")
	assert_eq(squid.get(&"_state"), EnemySquid.SquidState.WINDUP)
	assert_false(bool(squid.get(&"_can_leap")), "Starting windup must consume leap readiness.")
	assert_signal_emitted(Events, &"monster_roared")

	# WINDUP -> LEAP
	squid.call(&"_execute_headcrab_leap")
	assert_eq(squid.get(&"_state"), EnemySquid.SquidState.LEAP)
	assert_gt(squid.velocity.y, 0.0, "Headcrab leap must apply upward launch velocity.")
	assert_lt(squid.velocity.z, 0.0, "Headcrab leap must propel squid horizontally toward target.")

	# Leap hitbox contact deals damage exactly once per leap
	squid.call(&"_on_attack_hitbox_body_entered", player)
	assert_eq(
		hc.current_health,
		100 - squid.leap_damage,
		"Leap hitbox contact must deal leap_damage to player."
	)
	squid.call(&"_on_attack_hitbox_body_entered", player)
	assert_eq(
		hc.current_health,
		100 - squid.leap_damage,
		"Duplicate hitbox contact during same leap must not double-damage."
	)

	# LEAP -> RECOVER -> CHASE + cooldown token guard
	squid.call(&"_enter_recover_state")
	assert_eq(squid.get(&"_state"), EnemySquid.SquidState.RECOVER)
	var active_token: int = int(squid.get(&"_state_token"))

	# Stale token must be ignored
	squid.call(&"_on_recover_finished", active_token - 1)
	assert_eq(
		squid.get(&"_state"),
		EnemySquid.SquidState.RECOVER,
		"Stale recovery token must not transition out of RECOVER."
	)

	# Matching token transitions RECOVER -> CHASE and restores leap cooldown
	squid.call(&"_on_recover_finished", active_token)
	assert_eq(
		squid.get(&"_state"),
		EnemySquid.SquidState.CHASE,
		"Valid recovery callback must return squid to CHASE."
	)
	squid.call(&"_on_leap_cooldown_ready", active_token)
	assert_true(bool(squid.get(&"_can_leap")), "Valid cooldown callback must restore _can_leap.")


## Verifies floor puddle spill modes (NO_SPRINT, SLIPPERY, ALTERNATING), ring buffer, and death.
func test_squid_floor_puddle_spill_modes_and_death_spill() -> void:
	await get_tree().process_frame

	var pool: Array = squid.get(&"_puddle_pool") as Array
	assert_eq(
		pool.size(),
		EnemySquid.PUDDLE_POOL_SIZE,
		"Deferred puddle pool must pre-allocate PUDDLE_POOL_SIZE puddles."
	)

	# ALTERNATING mode alternates NO_SPRINT -> SLIPPERY -> NO_SPRINT
	squid.spill_mode = EnemySquid.SpillMode.ALTERNATING
	squid.call(&"_spill_puddle")
	var p0: SquidPuddle = pool[0] as SquidPuddle
	assert_eq(p0.get(&"_committed_type"), SquidPuddle.PuddleType.NO_SPRINT)
	assert_true(p0.visible, "Spilled puddle must become visible.")

	squid.call(&"_spill_puddle")
	var p1: SquidPuddle = pool[1] as SquidPuddle
	assert_eq(p1.get(&"_committed_type"), SquidPuddle.PuddleType.SLIPPERY)

	# Explicit SLIPPERY and NO_SPRINT modes
	squid.spill_mode = EnemySquid.SpillMode.SLIPPERY
	squid.call(&"_spill_puddle")
	assert_eq((pool[2] as SquidPuddle).get(&"_committed_type"), SquidPuddle.PuddleType.SLIPPERY)

	squid.spill_mode = EnemySquid.SpillMode.NO_SPRINT
	squid.call(&"_spill_puddle")
	assert_eq((pool[3] as SquidPuddle).get(&"_committed_type"), SquidPuddle.PuddleType.NO_SPRINT)

	# Ring buffer wraps back to index 0
	assert_eq(
		int(squid.get(&"_puddle_pool_index")),
		0,
		"Spilling PUDDLE_POOL_SIZE times must wrap ring buffer index back to 0."
	)

	# Lethal damage triggers _on_died -> spills puddle and emits Events.enemy_killed
	watch_signals(Events)
	squid.take_damage(squid.health_component.current_health + 10)
	assert_signal_emitted(Events, &"enemy_killed")
	assert_eq(squid.get(&"_state"), EnemySquid.SquidState.IDLE)
	assert_false(squid.is_physics_processing())
