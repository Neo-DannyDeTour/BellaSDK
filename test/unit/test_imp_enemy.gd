## Tests EnemyImp components, mood weights, HexShield cadence, aim-freeze,
## homing orbs, direct-steering fallback, stack slam, lights, and water dive.
class_name TestImpEnemy
extends GutTest

## The [EnemyImp] scene under test.
const IMP_SCENE: PackedScene = preload("res://enemies/imp/imp.tscn")

## The [ImpHomingOrb] scene under test.
const HOMING_ORB_SCENE: PackedScene = preload("res://enemies/imp/imp_homing_orb.tscn")

## The [EnemyImp] instance under test.
var imp: EnemyImp = null

## Isolated container for imp and spawned world VFX nodes.
var _test_root: Node3D = null


## Creates a fresh [EnemyImp] before each test.
func before_each() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	_test_root = Node3D.new()
	add_child_autofree(_test_root)
	imp = EnemyImp.new()
	_test_root.add_child(imp)


## Restores global timing state after each test.
func after_each() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0


## Verifies mandatory components, groups, and collision layers on initialization.
func test_imp_initialization_and_components() -> void:
	assert_not_null(imp.health_component, "EnemyImp must have HealthComponent.")
	assert_not_null(imp.faction_component, "EnemyImp must have FactionComponent.")
	assert_eq(imp.faction_component.faction, Types.Faction.ENEMY)
	assert_not_null(imp.tactical_agent, "EnemyImp must have TacticalAgent.")
	assert_not_null(imp.nav_agent, "EnemyImp must have NavigationAgent3D.")
	assert_not_null(imp.visibility_notifier, "EnemyImp must have VisibleOnScreenNotifier3D.")
	assert_not_null(imp.mood_component, "EnemyImp must have ImpMoodComponent.")
	assert_eq(imp.collision_layer, CollisionLayers.MASK_ENEMIES)
	assert_true(imp.is_in_group(&"enemy"))
	assert_true(imp.is_in_group(&"damageable"))
	assert_true(imp.is_in_group(&"tactical_agent"))


## Verifies ImpMoodComponent percentage normalization and personality behavior multipliers.
func test_imp_mood_component_normalization_and_multipliers() -> void:
	var mood: ImpMoodComponent = ImpMoodComponent.new()
	add_child_autofree(mood)

	var default_w: Vector3 = mood.get_normalized_weights()
	assert_almost_eq(default_w.x + default_w.y + default_w.z, 1.0, 0.001)
	assert_almost_eq(default_w.x, 0.5, 0.001)
	assert_almost_eq(default_w.y, 0.25, 0.001)
	assert_almost_eq(default_w.z, 0.25, 0.001)

	# Zeroed percentages must safely normalize to equal thirds.
	mood.aggressive_pct = 0
	mood.evasive_pct = 0
	mood.playful_pct = 0
	var zero_w: Vector3 = mood.get_normalized_weights()
	assert_almost_eq(zero_w.x + zero_w.y + zero_w.z, 1.0, 0.001)

	# Compare 100% Aggressive vs 100% Evasive vs 100% Playful.
	mood.aggressive_pct = 100
	mood.evasive_pct = 0
	mood.playful_pct = 0
	var agg_cd: float = mood.get_attack_cooldown_multiplier()
	var agg_speed: float = mood.get_speed_multiplier()
	var agg_slam: float = mood.get_stack_slam_bias()
	var agg_dodge: float = mood.get_dodge_probability()

	mood.aggressive_pct = 0
	mood.evasive_pct = 100
	mood.playful_pct = 0
	var eva_dodge: float = mood.get_dodge_probability()
	var eva_shield: float = mood.get_shield_bias()
	var eva_shield_cd: float = mood.get_shield_cooldown_multiplier()

	mood.aggressive_pct = 0
	mood.evasive_pct = 0
	mood.playful_pct = 100
	var ply_cd: float = mood.get_attack_cooldown_multiplier()
	var ply_hop: float = mood.get_hop_taunt_frequency()
	var ply_laugh_mult: float = mood.get_laugh_interval_multiplier()

	assert_lt(agg_cd, ply_cd, "Aggressive imps must attack faster than playful imps.")
	assert_gt(agg_speed, 1.0, "Aggressive imps must move faster.")
	assert_gt(agg_slam, eva_shield * 0.5)
	assert_gt(eva_dodge, agg_dodge, "Evasive imps must dodge more than aggressive imps.")
	assert_gt(eva_shield, 0.8, "Evasive imps must have high shield bias.")
	assert_lt(eva_shield_cd, 0.8, "Evasive imps must refresh shields faster.")
	assert_gt(ply_hop, 0.7, "Playful imps must hop/taunt frequently.")
	assert_lt(ply_laugh_mult, 0.6, "Playful imps must laugh more frequently.")


## Verifies leap traversal sets LEAP state and upward/horizontal velocity.
func test_imp_leap_traversal() -> void:
	imp.perform_leap(Vector3(10.0, 0.0, 0.0))
	assert_eq(imp.current_state, EnemyImp.ImpState.LEAP)
	assert_gt(imp.velocity.y, 0.0)
	assert_gt(imp.velocity.x, 0.0)


## Verifies HexShieldSphere spawns proactively on timer and by every 3rd hit without HP lockout.
func test_imp_proactive_and_hit_cadence_hex_shield() -> void:
	imp.hex_shield_min_chance = 0.0
	imp.hex_shield_max_chance = 0.0
	imp.shield_hit_cadence = 3

	var start_hp: int = imp.health_component.current_health
	imp.take_damage(5, imp.global_position, Vector3.FORWARD)
	imp.take_damage(5, imp.global_position, Vector3.FORWARD)
	assert_eq(imp.health_component.current_health, start_hp - 10)

	var before_third: HexShieldSphere = (
		NodeQuery.find_first_child_of_type(imp, HexShieldSphere) as HexShieldSphere
	)
	assert_null(before_third, "With 0 random chance, shield waits for 3rd hit.")

	# 3rd hit guarantees shield deployment even while HP is still above 50%.
	imp.take_damage(5, imp.global_position, Vector3.FORWARD)
	var shield: HexShieldSphere = (
		NodeQuery.find_first_child_of_type(imp, HexShieldSphere) as HexShieldSphere
	)
	assert_not_null(shield, "3rd hit must guarantee HexShieldSphere above 50% HP.")

	var hp_before_shield_hit: int = imp.health_component.current_health
	var shield_hp_before: int = shield.current_health
	imp.take_damage(20, imp.global_position, Vector3.FORWARD)
	assert_eq(
		imp.health_component.current_health,
		hp_before_shield_hit,
		"Active HexShieldSphere must absorb damage before imp health."
	)
	assert_lt(shield.current_health, shield_hp_before)

	# Verify proactive shield deployment on combat timer without taking any hit.
	var proactive_imp: EnemyImp = EnemyImp.new()
	_test_root.add_child(proactive_imp)
	proactive_imp.current_state = EnemyImp.ImpState.CHASE
	proactive_imp._tick_proactive_shield(20.0)
	var proactive_shield: HexShieldSphere = (
		NodeQuery.find_first_child_of_type(proactive_imp, HexShieldSphere) as HexShieldSphere
	)
	assert_not_null(proactive_shield, "Proactive timer must deploy shield even without hits.")


## Verifies direct line lightning enters telegraph charge and emits attack signals.
func test_imp_line_lightning_telegraph_and_fire() -> void:
	watch_signals(imp)
	imp.line_charge_duration = 0.05
	imp.start_line_lightning_attack()
	assert_eq(imp.current_state, EnemyImp.ImpState.CHARGE_LINE)
	assert_signal_emitted_with_parameters(imp, "telegraph_started", [&"line_lightning"])

	await wait_for_signal(imp.electricity_attack_fired, 0.5)
	assert_signal_emitted(imp, "electricity_attack_fired")


## Verifies line lightning freezes _locked_aim_point so dodging sideways avoids the beam.
func test_imp_line_lightning_aim_freeze_dodge() -> void:
	var player: CharacterBody3D = _create_mock_player(Vector3(0.0, 0.0, -8.0))
	var player_hc: HealthComponent = (
		NodeQuery.find_first_child_of_type(player, HealthComponent) as HealthComponent
	)
	var start_hp: int = player_hc.current_health

	imp.target = player
	imp.line_charge_duration = 0.20
	imp.aim_freeze_duration = 0.08
	watch_signals(imp)
	imp.start_line_lightning_attack()
	assert_false(imp.is_aim_locked(), "Aim must track before freeze window.")

	await wait_for_signal(imp.line_aim_locked, 0.5)
	assert_true(imp.is_aim_locked(), "Aim must freeze before firing.")
	var frozen_pt: Vector3 = imp.get_locked_aim_point()

	# Player sidesteps 10m sideways during the frozen dodge window.
	player.position = Vector3(10.0, 0.0, -8.0)

	await wait_for_signal(imp.electricity_attack_fired, 0.5)
	assert_almost_eq(imp.get_locked_aim_point().x, frozen_pt.x, 0.05)
	assert_eq(player_hc.current_health, start_hp, "Dodging after aim-lock must avoid damage.")


## Verifies ImpHomingOrb smooth steering curves toward target and Imp orb volley fires.
func test_imp_homing_orb_steering_and_attack() -> void:
	var orb: ImpHomingOrb = HOMING_ORB_SCENE.instantiate() as ImpHomingOrb
	_test_root.add_child(orb)
	orb.global_position = Vector3(0.0, 1.0, 0.0)
	var target_node: Node3D = Node3D.new()
	target_node.position = Vector3(0.0, 0.0, -10.0)
	_test_root.add_child(target_node)

	orb.turn_rate_deg = 95.0
	orb.speed = 11.0
	orb.launch(target_node, Vector3.RIGHT)
	var initial_z: float = orb.velocity_dir.z
	orb.step_steering(0.25)
	assert_lt(orb.velocity_dir.z, initial_z, "Orb steering must curve velocity toward -Z target.")
	assert_gt(orb.global_position.length(), 1.0)

	watch_signals(imp)
	imp.target = target_node
	imp.orb_charge_duration = 0.06
	imp.orb_count = 2
	imp.start_homing_orbs_attack()
	assert_eq(imp.current_state, EnemyImp.ImpState.CHARGE_ORBS)
	await wait_for_signal(imp.electricity_attack_fired, 0.5)
	assert_signal_emitted_with_parameters(
		imp, "electricity_attack_fired", [&"homing_orbs", target_node.global_position]
	)


## Verifies direct-steering fallback moves toward target when no NavigationMesh exists.
func test_imp_direct_steering_fallback_without_navmesh() -> void:
	var player: CharacterBody3D = _create_mock_player(Vector3(9.0, 0.0, 0.0))
	imp.target = player
	imp._can_attack = false
	imp._set_state(EnemyImp.ImpState.CHASE)
	imp.mood_component.aggressive_pct = 100
	imp.mood_component.evasive_pct = 0
	imp.mood_component.playful_pct = 0

	imp._process_chase(0.05)
	assert_gt(imp.velocity.x, 1.0, "Without a navmesh path, imp must steer directly toward target.")


## Verifies 10m expanding circle AoE damages player within 5m radius and spares outside.
func test_imp_aoe_circle_damage_radius() -> void:
	var near_player: CharacterBody3D = _create_mock_player(Vector3(4.0, 0.0, 0.0))
	var far_player: CharacterBody3D = _create_mock_player(Vector3(7.0, 0.0, 0.0))
	var near_hc: HealthComponent = (
		NodeQuery.find_first_child_of_type(near_player, HealthComponent) as HealthComponent
	)
	var far_hc: HealthComponent = (
		NodeQuery.find_first_child_of_type(far_player, HealthComponent) as HealthComponent
	)
	var near_start: int = near_hc.current_health
	var far_start: int = far_hc.current_health

	imp.aoe_charge_duration = 0.05
	imp.start_aoe_circle_attack()
	assert_eq(imp.current_state, EnemyImp.ImpState.CHARGE_AOE)

	await wait_for_signal(imp.electricity_attack_fired, 0.5)
	assert_eq(near_hc.current_health, near_start - imp.aoe_lightning_damage)
	assert_eq(far_hc.current_health, far_start)


## Verifies 3-imp stack slam mounts imps into totem slots and launches slam.
func test_imp_three_stack_slam() -> void:
	var ally1: EnemyImp = EnemyImp.new()
	var ally2: EnemyImp = EnemyImp.new()
	_test_root.add_child(ally1)
	_test_root.add_child(ally2)

	var target_pos: Vector3 = Vector3(5.0, 0.0, 0.0)
	imp.begin_stack_slam(0, imp, target_pos)
	ally1.begin_stack_slam(1, imp, target_pos)
	ally2.begin_stack_slam(2, imp, target_pos)

	assert_eq(imp.current_state, EnemyImp.ImpState.STACK_MOUNT)
	assert_eq(ally1.current_state, EnemyImp.ImpState.STACK_MOUNT)
	assert_eq(ally2.current_state, EnemyImp.ImpState.STACK_MOUNT)

	ally1.execute_stack_slam(target_pos)
	assert_eq(ally1.current_state, EnemyImp.ImpState.STACK_SLAM)


## Verifies autonomous 3-imp stack slam triggers when 3 living imps gather within 12m.
func test_imp_autonomous_stack_slam_without_coordinator() -> void:
	var floor_body: StaticBody3D = StaticBody3D.new()
	floor_body.collision_layer = CollisionLayers.MASK_ENVIRONMENT
	var floor_col: CollisionShape3D = CollisionShape3D.new()
	var floor_box: BoxShape3D = BoxShape3D.new()
	floor_box.size = Vector3(40.0, 1.0, 40.0)
	floor_col.shape = floor_box
	floor_col.position = Vector3(0.0, -0.5, 0.0)
	floor_body.add_child(floor_col)
	_test_root.add_child(floor_body)

	var ally1: EnemyImp = EnemyImp.new()
	var ally2: EnemyImp = EnemyImp.new()
	ally1.position = Vector3(3.0, 0.0, 0.0)
	ally2.position = Vector3(-3.0, 0.0, 0.0)
	_test_root.add_child(ally1)
	_test_root.add_child(ally2)

	var player: CharacterBody3D = _create_mock_player(Vector3(0.0, 0.0, -18.0))
	imp.target = player
	ally1.target = player
	ally2.target = player
	imp._set_state(EnemyImp.ImpState.CHASE)
	ally1._set_state(EnemyImp.ImpState.CHASE)
	ally2._set_state(EnemyImp.ImpState.CHASE)
	# Prevent random playful/evasive hops into LEAP while settling onto the floor.
	imp._leap_cooldown_timer = 10.0
	ally1._leap_cooldown_timer = 10.0
	ally2._leap_cooldown_timer = 10.0
	imp.set_physics_process(true)
	ally1.set_physics_process(true)
	ally2.set_physics_process(true)

	await wait_physics_frames(3)
	var triggered: bool = imp.try_autonomous_stack_slam(true)
	assert_true(triggered, "3 imps within 12m must autonomously initiate stack slam.")
	assert_eq(imp.current_state, EnemyImp.ImpState.STACK_MOUNT)
	assert_eq(ally1.current_state, EnemyImp.ImpState.STACK_MOUNT)
	assert_eq(ally2.current_state, EnemyImp.ImpState.STACK_MOUNT)


## Verifies PoweredLight3D flickers when imp is within radius and restores on death.
func test_imp_powered_light_flicker_and_restore() -> void:
	var light_rig: PoweredLight3D = _create_mock_powered_light(Vector3(2.0, 0.0, 0.0))
	assert_eq(light_rig.flicker_preset, PoweredLight3D.FlickerPreset.NORMAL)

	imp._update_nearby_lights()
	assert_ne(
		light_rig.flicker_preset,
		PoweredLight3D.FlickerPreset.NORMAL,
		"Nearby PoweredLight3D should switch to a random flicker preset."
	)

	imp.health_component.take_damage(imp.health_component.current_health)
	assert_eq(
		light_rig.flicker_preset,
		PoweredLight3D.FlickerPreset.NORMAL,
		"PoweredLight3D must restore its original preset when the imp dies."
	)


## Verifies PoweredLight3D joins GROUP_POWERED_LIGHT and restores on range exit and tree exit.
func test_imp_powered_light_group_membership_and_restore_on_exit() -> void:
	assert_eq(PoweredLight3D.GROUP_POWERED_LIGHT, &"powered_lights")
	assert_false(
		imp.has_method(&"_gather_powered_lights"),
		"EnemyImp must not retain full-tree DFS helper _gather_powered_lights."
	)

	var light_rig: PoweredLight3D = _create_mock_powered_light(Vector3(2.0, 0.0, 0.0))
	assert_true(
		light_rig.is_in_group(PoweredLight3D.GROUP_POWERED_LIGHT),
		"Runtime PoweredLight3D must register in PoweredLight3D.GROUP_POWERED_LIGHT."
	)

	imp._update_nearby_lights()
	assert_true(
		EnemyImp.FLICKER_CHOICES.has(int(light_rig.flicker_preset)),
		"Nearby PoweredLight3D should switch to a preset from FLICKER_CHOICES."
	)

	# Moving outside light_flicker_radius must restore the original preset.
	imp.position = Vector3(imp.light_flicker_radius + 5.0, 0.0, 0.0)
	imp._update_nearby_lights()
	assert_eq(
		light_rig.flicker_preset,
		PoweredLight3D.FlickerPreset.NORMAL,
		"PoweredLight3D must restore its original preset when imp leaves radius."
	)

	# Re-entering range flickers again, and removing imp from tree restores it.
	imp.position = Vector3.ZERO
	imp._update_nearby_lights()
	assert_ne(light_rig.flicker_preset, PoweredLight3D.FlickerPreset.NORMAL)

	_test_root.remove_child(imp)
	assert_eq(
		light_rig.flicker_preset,
		PoweredLight3D.FlickerPreset.NORMAL,
		"PoweredLight3D must restore its original preset when imp exits the tree."
	)
	imp.free()
	imp = null


## Verifies group-based light lookup stays fast on a 1820-node scene with 3 active Imps.
func test_imp_update_nearby_lights_scales_with_group_not_tree_size() -> void:
	var near_light_a: PoweredLight3D = _create_mock_powered_light(Vector3(2.0, 0.0, 0.0))
	var near_light_b: PoweredLight3D = _create_mock_powered_light(Vector3(-2.0, 0.0, 0.0))
	var far_light_a: PoweredLight3D = _create_mock_powered_light(Vector3(50.0, 0.0, 0.0))
	var far_light_b: PoweredLight3D = _create_mock_powered_light(Vector3(-50.0, 0.0, 0.0))

	var ally1: EnemyImp = EnemyImp.new()
	var ally2: EnemyImp = EnemyImp.new()
	ally1.position = Vector3(1.0, 0.0, 0.0)
	ally2.position = Vector3(-1.0, 0.0, 0.0)
	_test_root.add_child(ally1)
	_test_root.add_child(ally2)

	var filler_root: Node3D = Node3D.new()
	_test_root.add_child(filler_root)
	for _i: int in range(1800):
		filler_root.add_child(Node3D.new())

	var imps: Array[EnemyImp] = [imp, ally1, ally2]
	for actor: EnemyImp in imps:
		actor._update_nearby_lights()

	assert_ne(near_light_a.flicker_preset, PoweredLight3D.FlickerPreset.NORMAL)
	assert_ne(near_light_b.flicker_preset, PoweredLight3D.FlickerPreset.NORMAL)
	assert_eq(far_light_a.flicker_preset, PoweredLight3D.FlickerPreset.NORMAL)
	assert_eq(far_light_b.flicker_preset, PoweredLight3D.FlickerPreset.NORMAL)

	var iterations: int = 50
	var start_usec: int = Time.get_ticks_usec()
	for _iter: int in range(iterations):
		for actor: EnemyImp in imps:
			actor._update_nearby_lights()
	var elapsed_usec: int = Time.get_ticks_usec() - start_usec
	var avg_tick_usec: float = float(elapsed_usec) / float(iterations)
	assert_lt(
		avg_tick_usec,
		1000.0,
		"Group-based _update_nearby_lights for 3 Imps on 1800+ filler nodes must stay under 1 ms."
	)


## Verifies water dive-bomb explodes, electrifies submerged player, and kills the imp.
func test_imp_water_dive_bomb_electrifies_and_dies() -> void:
	var water_node: Node3D = Node3D.new()
	water_node.name = "MockWaterBody"
	_test_root.add_child(water_node)

	var swim_area: Area3D = Area3D.new()
	swim_area.name = "SwimmableArea3D"
	swim_area.add_to_group(&"water_area")
	swim_area.collision_layer = 0
	swim_area.collision_mask = CollisionLayers.MASK_PLAYER
	var col: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(10.0, 4.0, 10.0)
	col.shape = box
	swim_area.add_child(col)
	water_node.add_child(swim_area)

	var player: CharacterBody3D = _create_mock_player(Vector3(0.0, 0.0, 0.0))
	var player_hc: HealthComponent = (
		NodeQuery.find_first_child_of_type(player, HealthComponent) as HealthComponent
	)
	var start_hp: int = player_hc.current_health

	# Wait physics frames for Area3D overlap registration before dive-bomb detonation.
	await wait_physics_frames(2)
	var dive_exploded: Array[bool] = [false]
	imp.water_dive_exploded.connect(
		func(_water: Node3D, _pos: Vector3) -> void: dive_exploded[0] = true
	)
	imp.begin_water_dive(water_node)
	assert_eq(imp.current_state, EnemyImp.ImpState.WATER_DIVE)
	imp._detonate_water_dive()

	assert_true(dive_exploded[0], "Water dive-bomb should emit water_dive_exploded.")
	assert_lt(player_hc.current_health, start_hp)


## Verifies imp.tscn instantiates with rigged model, MoodComponent, TacticalAgent, and components.
func test_imp_scene_instantiation() -> void:
	var inst: Node = IMP_SCENE.instantiate()
	_test_root.add_child(inst)
	assert_true(inst is EnemyImp, "imp.tscn root must be EnemyImp.")
	var scene_imp: EnemyImp = inst as EnemyImp
	assert_not_null(scene_imp.tactical_agent)
	assert_not_null(scene_imp.health_component)
	assert_not_null(scene_imp.faction_component)
	assert_not_null(scene_imp.mood_component)


## Counting subclass used to measure [method EnemyImp._should_leap_obstacle] invocations.
class CountingImp:
	extends EnemyImp

	var obstacle_probe_count: int = 0

	func _should_leap_obstacle() -> bool:
		obstacle_probe_count += 1
		return super._should_leap_obstacle()


## Verifies chase repathing updates nav_agent.target_position at most 5 times over 60 ticks (1.0s).
func test_imp_chase_repath_throttled_over_one_second() -> void:
	var player: CharacterBody3D = _create_mock_player(Vector3(8.0, 0.0, 0.0))
	imp.target = player
	imp._can_attack = false
	imp.mood_component.aggressive_pct = 100
	imp.mood_component.evasive_pct = 0
	imp.mood_component.playful_pct = 0
	imp._set_state(EnemyImp.ImpState.CHASE)

	var tick_dt: float = 1.0 / 60.0
	var repath_updates: int = 0
	for tick: int in range(60):
		player.position = Vector3(8.0 + float(tick) * 0.2, 0.0, 0.0)
		var prev_nav_target: Vector3 = imp.nav_agent.target_position
		imp._process_chase(tick_dt)
		if imp.nav_agent.target_position != prev_nav_target:
			repath_updates += 1

	assert_gt(repath_updates, 0, "Initial chase tick must update nav_agent.target_position.")
	assert_lte(
		repath_updates,
		5,
		"60 chase ticks over 1.0s must update nav_agent.target_position at most 5 times."
	)
	assert_gt(imp.velocity.x, 1.0, "Throttled repathing must preserve chase steering velocity.")

	# Stationary target after initial dirty update must not trigger extra repaths.
	imp._set_state(EnemyImp.ImpState.CHASE)
	player.position = Vector3(12.0, 0.0, 0.0)
	var stationary_updates: int = 0
	for _tick: int in range(60):
		var prev_target: Vector3 = imp.nav_agent.target_position
		imp._process_chase(tick_dt)
		if imp.nav_agent.target_position != prev_target:
			stationary_updates += 1
	assert_eq(
		stationary_updates,
		1,
		"Stationary target should only assign nav_agent.target_position on the initial dirty tick."
	)


## Verifies obstacle raycast probes run at most 11 times in 1.0s while preserving obstacle leaps.
func test_imp_obstacle_raycast_throttled_and_preserves_leap() -> void:
	_create_mock_floor()
	var probe_imp: CountingImp = CountingImp.new()
	_test_root.add_child(probe_imp)
	probe_imp._can_attack = false
	probe_imp.mood_component.aggressive_pct = 100
	probe_imp.mood_component.evasive_pct = 0
	probe_imp.mood_component.playful_pct = 0

	var player: CharacterBody3D = _create_mock_player(Vector3(0.0, 0.0, -14.0))
	probe_imp.target = player
	probe_imp._set_state(EnemyImp.ImpState.CHASE)
	# Prevent random playful/evasive hops into LEAP while settling onto the floor.
	probe_imp._leap_cooldown_timer = 10.0
	probe_imp.set_physics_process(true)
	await wait_physics_frames(3)
	probe_imp.set_physics_process(false)

	assert_true(probe_imp.is_on_floor(), "CountingImp must be grounded before obstacle probe loop.")
	probe_imp._leap_cooldown_timer = 0.0
	probe_imp.obstacle_probe_count = 0
	probe_imp._set_state(EnemyImp.ImpState.IDLE)
	probe_imp._set_state(EnemyImp.ImpState.CHASE)

	var tick_dt: float = 1.0 / 60.0
	for _tick: int in range(60):
		probe_imp._process_chase(tick_dt)

	assert_gt(probe_imp.obstacle_probe_count, 0, "Obstacle check must run at least once.")
	assert_lte(
		probe_imp.obstacle_probe_count,
		11,
		"60 grounded chase ticks over 1.0s must call _should_leap_obstacle at most 11 times."
	)
	assert_lt(probe_imp.velocity.z, -1.0, "Chase steering toward -Z must remain intact.")

	# Place a jumpable low crate in front of the imp (-Z) and verify obstacle leap still triggers.
	var crate: StaticBody3D = StaticBody3D.new()
	crate.collision_layer = CollisionLayers.MASK_SOLID_WORLD
	var crate_col: CollisionShape3D = CollisionShape3D.new()
	var crate_box: BoxShape3D = BoxShape3D.new()
	crate_box.size = Vector3(2.0, 0.5, 0.4)
	crate_col.shape = crate_box
	crate.add_child(crate_col)
	crate.position = probe_imp.global_position + Vector3(0.0, 0.25, -0.85)
	_test_root.add_child(crate)
	await wait_physics_frames(2)

	probe_imp.rotation = Vector3.ZERO
	probe_imp._leap_cooldown_timer = 0.0
	probe_imp._obstacle_check_accum = EnemyImp.OBSTACLE_CHECK_INTERVAL_SEC
	probe_imp._process_chase(tick_dt)
	assert_eq(
		probe_imp.current_state,
		EnemyImp.ImpState.LEAP,
		"Throttled obstacle probe must still trigger leap over a low obstacle."
	)
	assert_gt(probe_imp.velocity.y, 0.0)


## Verifies grounded deaggroed imp disables physics processing, clears aggro, and restores lights.
func test_imp_grounded_deaggro_sleeps_physics_and_restores_lights() -> void:
	_create_mock_floor()
	var light_rig: PoweredLight3D = _create_mock_powered_light(Vector3(2.0, 0.0, 0.0))
	var player: CharacterBody3D = _create_mock_player(Vector3(6.0, 0.0, 0.0))
	imp._can_attack = false
	# Prevent random playful/evasive hops into LEAP while settling onto the floor.
	imp._leap_cooldown_timer = 10.0
	imp._on_detection_body_entered(player)
	assert_true(imp.is_physics_processing(), "Aggro must enable physics processing.")
	assert_true(imp.tactical_agent.is_aggroed, "Aggro must activate tactical_agent.")

	await wait_physics_frames(3)
	assert_true(imp.is_on_floor(), "Imp must be grounded on floor.")
	imp._update_nearby_lights()
	assert_ne(
		light_rig.flicker_preset,
		PoweredLight3D.FlickerPreset.NORMAL,
		"Active imp should flicker nearby PoweredLight3D."
	)

	# Move target beyond deaggro radius and let grounded imp settle to sleep.
	player.position = Vector3(50.0, 0.0, 0.0)
	for _frame: int in range(30):
		await wait_physics_frames(1)
		if not imp.is_physics_processing():
			break

	assert_eq(imp.current_state, EnemyImp.ImpState.IDLE, "Deaggro must transition to IDLE.")
	assert_false(imp.tactical_agent.is_aggroed, "Deaggro must clear tactical_agent aggro.")
	assert_false(
		imp.is_physics_processing(),
		"Grounded deaggroed imp must disable _physics_process once settled."
	)
	assert_eq(imp.velocity, Vector3.ZERO)
	assert_eq(
		light_rig.flicker_preset,
		PoweredLight3D.FlickerPreset.NORMAL,
		"Sleeping idle imp must restore flickered PoweredLight3D presets."
	)


## Verifies airborne deaggro lands before sleeping and re-aggro / perform_leap wake physics.
func test_imp_airborne_deaggro_lands_then_sleeps_and_reaggro_wakes() -> void:
	_create_mock_floor()
	imp.position = Vector3(0.0, 2.5, 0.0)
	var player: CharacterBody3D = _create_mock_player(Vector3(6.0, 0.0, 0.0))
	imp._can_attack = false
	imp._on_detection_body_entered(player)
	assert_true(imp.is_physics_processing())

	# Deaggro while still airborne.
	player.position = Vector3(50.0, 0.0, 0.0)
	await wait_physics_frames(2)
	assert_eq(imp.current_state, EnemyImp.ImpState.IDLE)
	assert_false(imp.is_on_floor(), "Imp must still be airborne right after deaggro.")
	assert_true(
		imp.is_physics_processing(),
		"Airborne deaggroed imp must stay active until landing on the floor."
	)

	for _frame: int in range(90):
		await wait_physics_frames(1)
		if not imp.is_physics_processing():
			break

	assert_true(imp.is_on_floor(), "Airborne deaggroed imp must land on the floor.")
	assert_false(
		imp.is_physics_processing(), "Imp must disable physics after landing and settling."
	)

	# Reactive leap while sleeping must wake physics processing.
	imp.perform_leap(Vector3(2.0, 0.0, 0.0))
	assert_true(imp.is_physics_processing(), "perform_leap must wake a sleeping imp.")
	assert_eq(imp.current_state, EnemyImp.ImpState.LEAP)
	for _frame: int in range(120):
		await wait_physics_frames(1)
		if not imp.is_physics_processing():
			break
	assert_false(imp.is_physics_processing(), "Imp without target must return to sleep after leap.")

	# Re-aggro via detection area must wake physics and mark nav target dirty.
	player.position = Vector3(5.0, 0.0, 0.0)
	imp._on_detection_body_entered(player)
	assert_eq(imp.current_state, EnemyImp.ImpState.CHASE)
	assert_true(imp.is_physics_processing(), "Re-aggro must re-enable physics processing.")
	assert_true(imp.tactical_agent.is_aggroed, "Re-aggro must re-activate tactical_agent.")


## Microbenchmarks 3 chasing imps over 60 ticks and 3 deaggroed sleeping imps over 60 idle frames.
func test_imp_chase_and_idle_sleep_microbenchmark() -> void:
	_create_mock_floor()
	var ally1: EnemyImp = EnemyImp.new()
	var ally2: EnemyImp = EnemyImp.new()
	ally1.position = Vector3(2.0, 0.0, 0.0)
	ally2.position = Vector3(-2.0, 0.0, 0.0)
	_test_root.add_child(ally1)
	_test_root.add_child(ally2)

	var imps: Array[EnemyImp] = [imp, ally1, ally2]
	var player: CharacterBody3D = _create_mock_player(Vector3(0.0, 0.0, -12.0))
	for actor: EnemyImp in imps:
		actor._can_attack = false
		actor._stack_slam_cooldown_timer = 99.0
		actor.mood_component.aggressive_pct = 100
		actor.mood_component.evasive_pct = 0
		actor.mood_component.playful_pct = 0
		actor._on_detection_body_entered(player)

	await wait_physics_frames(3)
	for actor: EnemyImp in imps:
		actor.set_physics_process(false)

	var tick_dt: float = 1.0 / 60.0
	var chase_start_usec: int = Time.get_ticks_usec()
	for tick: int in range(60):
		player.position = Vector3(float(tick) * 0.1, 0.0, -12.0)
		for actor: EnemyImp in imps:
			actor._process_chase(tick_dt)
	var chase_elapsed_usec: int = Time.get_ticks_usec() - chase_start_usec
	print("Benchmark 3 chasing imps (60 ticks): %d usec" % chase_elapsed_usec)
	assert_lt(chase_elapsed_usec, 50000, "3 chasing imps over 60 ticks must stay under 50 ms.")

	# Deaggro all 3 imps and verify sleeping idle frames execute zero physics work.
	player.position = Vector3(60.0, 0.0, 0.0)
	for actor: EnemyImp in imps:
		actor.set_physics_process(true)
	for _frame: int in range(150):
		await wait_physics_frames(1)
		var any_active: bool = false
		for actor: EnemyImp in imps:
			if actor.is_physics_processing():
				any_active = true
				break
		if not any_active:
			break

	for actor: EnemyImp in imps:
		assert_false(actor.is_physics_processing(), "Deaggroed imp must be sleeping.")

	var idle_start_usec: int = Time.get_ticks_usec()
	var active_idle_ticks: int = 0
	for _frame: int in range(60):
		for actor: EnemyImp in imps:
			if actor.is_physics_processing():
				active_idle_ticks += 1
				actor._physics_process(tick_dt)
	var idle_elapsed_usec: int = Time.get_ticks_usec() - idle_start_usec
	print("Benchmark 3 deaggroed sleeping imps (60 idle frames): %d usec" % idle_elapsed_usec)
	assert_eq(active_idle_ticks, 0, "Sleeping deaggroed imps must execute 0 physics ticks.")
	assert_lt(idle_elapsed_usec, 5000, "60 idle frames for 3 sleeping imps must stay under 5 ms.")


## Verifies pausing SceneTree mid-telegraph freezes line, AoE, and orb attack callbacks.
func test_imp_pause_freezes_telegraph_timers_until_unpaused() -> void:
	Engine.time_scale = 5.0
	var player: CharacterBody3D = _create_mock_player(Vector3(0.0, 0.0, -8.0))
	imp.target = player

	# 1. Line lightning aim-lock and charge-finish timers must freeze while paused.
	watch_signals(imp)
	imp.line_charge_duration = 0.08
	imp.aim_freeze_duration = 0.03
	imp.start_line_lightning_attack()
	get_tree().paused = true
	await get_tree().create_timer(0.15, true).timeout
	assert_false(imp.is_aim_locked(), "Line aim-lock must not fire while SceneTree is paused.")
	assert_eq(
		imp.current_state,
		EnemyImp.ImpState.CHARGE_LINE,
		"Line charge must not finish while SceneTree is paused."
	)
	assert_signal_not_emitted(imp, "line_aim_locked")
	assert_signal_not_emitted(imp, "electricity_attack_fired")

	get_tree().paused = false
	await wait_for_signal(imp.electricity_attack_fired, 0.5)
	assert_signal_emit_count(imp, "line_aim_locked", 1)
	assert_signal_emit_count(imp, "electricity_attack_fired", 1)

	# 2. AoE circle charge timer must freeze while paused.
	imp._can_attack = true
	imp.aoe_charge_duration = 0.06
	imp.start_aoe_circle_attack()
	get_tree().paused = true
	await get_tree().create_timer(0.12, true).timeout
	assert_eq(
		imp.current_state,
		EnemyImp.ImpState.CHARGE_AOE,
		"AoE charge must not finish while SceneTree is paused."
	)
	assert_signal_emit_count(imp, "electricity_attack_fired", 1)

	get_tree().paused = false
	await wait_for_signal(imp.electricity_attack_fired, 0.5)
	assert_signal_emit_count(imp, "electricity_attack_fired", 2)

	# 3. Homing orbs charge timer must freeze while paused.
	imp._can_attack = true
	imp.orb_charge_duration = 0.06
	imp.orb_count = 2
	imp.start_homing_orbs_attack()
	get_tree().paused = true
	await get_tree().create_timer(0.12, true).timeout
	assert_eq(
		imp.current_state,
		EnemyImp.ImpState.CHARGE_ORBS,
		"Orb charge must not finish while SceneTree is paused."
	)
	assert_signal_emit_count(imp, "electricity_attack_fired", 2)

	get_tree().paused = false
	await wait_for_signal(imp.electricity_attack_fired, 0.5)
	assert_signal_emit_count(imp, "electricity_attack_fired", 3)


## Verifies starting attacks while HexShield is active never cancels shield expiry or cooldown.
func test_imp_hex_shield_token_isolated_from_attacks() -> void:
	Engine.time_scale = 10.0
	var player: CharacterBody3D = _create_mock_player(Vector3(0.0, 0.0, -8.0))
	imp.target = player
	imp.hex_shield_duration = 0.25
	imp.hex_shield_cooldown = 0.5
	imp.line_charge_duration = 0.05
	imp.aoe_charge_duration = 0.05
	imp.orb_charge_duration = 0.05

	assert_true(imp._deploy_hex_shield(), "Initial HexShieldSphere deployment should succeed.")
	assert_not_null(imp._active_shield, "HexShieldSphere should be active after deployment.")
	assert_false(imp._can_spawn_shield, "Shield cooldown must lock immediate redeployment.")
	var shield_token_before: int = imp._shield_token

	# Start all three electricity attacks while the hex shield is active.
	imp._can_attack = true
	imp.start_line_lightning_attack()
	imp._can_attack = true
	imp.start_aoe_circle_attack()
	imp._can_attack = true
	imp.start_homing_orbs_attack()

	assert_eq(
		imp._shield_token, shield_token_before, "Starting attacks must not increment _shield_token."
	)

	# Wait for shield duration to expire.
	await get_tree().create_timer(0.35).timeout
	await get_tree().process_frame
	assert_null(
		imp._active_shield,
		"HexShieldSphere must still expire after duration even when attacks started."
	)

	# Wait for shield cooldown to finish and verify shield can deploy again.
	await get_tree().create_timer(0.35).timeout
	await get_tree().process_frame
	assert_true(
		imp._can_spawn_shield,
		"HexShieldSphere cooldown must still recover even when attacks started."
	)
	assert_true(
		imp._deploy_hex_shield(),
		"Imp must be able to deploy a new HexShieldSphere after cooldown recovery."
	)


## Verifies EnemyImp caches and reuses a single ImpChargeVFX child across all attack types.
func test_imp_charge_vfx_cached_and_reused_across_attacks() -> void:
	await get_tree().process_frame
	var cached_vfx: ImpChargeVFX = imp.get(&"_cached_charge_vfx") as ImpChargeVFX
	assert_not_null(cached_vfx, "EnemyImp must pre-allocate a cached ImpChargeVFX child.")
	assert_false(cached_vfx.visible, "Cached ImpChargeVFX must start hidden.")
	var cached_id: int = cached_vfx.get_instance_id()

	# Line lightning attack reuses cached charge VFX without freeing it.
	imp.line_charge_duration = 0.05
	imp.start_line_lightning_attack()
	assert_true(cached_vfx.visible, "Line telegraph must activate cached ImpChargeVFX.")
	assert_false(cached_vfx.is_queued_for_deletion())
	await wait_for_signal(imp.electricity_attack_fired, 0.5)
	assert_false(cached_vfx.visible, "Completed line attack must stop cached ImpChargeVFX.")
	assert_false(cached_vfx.is_queued_for_deletion())

	# AoE circle attack reuses the exact same ImpChargeVFX instance.
	imp._can_attack = true
	imp.aoe_charge_duration = 0.05
	imp.start_aoe_circle_attack()
	var aoe_vfx: ImpChargeVFX = imp.get(&"_cached_charge_vfx") as ImpChargeVFX
	assert_eq(aoe_vfx.get_instance_id(), cached_id)
	assert_true(cached_vfx.visible, "AoE telegraph must reuse cached ImpChargeVFX.")
	await wait_for_signal(imp.electricity_attack_fired, 0.5)
	assert_false(cached_vfx.visible)
	assert_false(cached_vfx.is_queued_for_deletion())

	# Homing orb attack also reuses the exact same ImpChargeVFX without instantiating a new one.
	imp.charge_vfx_scene = null
	imp._can_attack = true
	imp.orb_charge_duration = 0.05
	imp.start_homing_orbs_attack()
	var orb_vfx: ImpChargeVFX = imp.get(&"_cached_charge_vfx") as ImpChargeVFX
	assert_eq(orb_vfx.get_instance_id(), cached_id)
	assert_true(cached_vfx.visible, "Orb telegraph must reuse cached ImpChargeVFX without scene.")
	await wait_for_signal(imp.electricity_attack_fired, 0.5)
	assert_false(cached_vfx.visible)
	assert_false(cached_vfx.is_queued_for_deletion())

	var charge_vfx_children: int = 0
	for child: Node in imp.get_children():
		if child is ImpChargeVFX:
			charge_vfx_children += 1
	assert_eq(charge_vfx_children, 1, "EnemyImp must keep exactly one cached ImpChargeVFX child.")


## Verifies repeated orb volleys (3 and 5 orbs) and VFX reuse pooled nodes with zero instantiation.
func test_imp_pooled_orbs_and_vfx_reuse_without_runtime_instantiation() -> void:
	await get_tree().process_frame
	var orb_pool: Array = imp.get(&"_orb_pool") as Array
	var exp_pool: Array = imp.get(&"_explosion_vfx_pool") as Array
	var line_pool: Array = imp.get(&"_line_vfx_pool") as Array
	var circle_pool: Array = imp.get(&"_circle_vfx_pool") as Array

	assert_eq(orb_pool.size(), EnemyImp.ORB_POOL_SIZE)
	assert_eq(exp_pool.size(), EnemyImp.EXPLOSION_VFX_POOL_SIZE)
	assert_eq(line_pool.size(), EnemyImp.LINE_VFX_POOL_SIZE)
	assert_eq(circle_pool.size(), EnemyImp.CIRCLE_VFX_POOL_SIZE)

	var orb_ids: Dictionary[int, bool] = {}
	for node: Variant in orb_pool:
		var orb: ImpHomingOrb = node as ImpHomingOrb
		assert_not_null(orb)
		assert_false(orb.is_active(), "Pooled orbs must start inactive.")
		assert_false(orb.visible, "Pooled orbs must start hidden.")
		orb_ids[orb.get_instance_id()] = true

	var exp_ids: Dictionary[int, bool] = {}
	for node: Variant in exp_pool:
		var exp_vfx: ImpExplosionVFX = node as ImpExplosionVFX
		assert_not_null(exp_vfx)
		assert_false(exp_vfx.is_active())
		assert_false(exp_vfx.visible)
		exp_ids[exp_vfx.get_instance_id()] = true

	var line_ids: Dictionary[int, bool] = {}
	for node: Variant in line_pool:
		var line_vfx: ImpLightningLine = node as ImpLightningLine
		assert_not_null(line_vfx)
		assert_false(line_vfx.is_active())
		line_ids[line_vfx.get_instance_id()] = true

	var circle_ids: Dictionary[int, bool] = {}
	for node: Variant in circle_pool:
		var circle_vfx: ImpLightningCircle = node as ImpLightningCircle
		assert_not_null(circle_vfx)
		assert_false(circle_vfx.is_active())
		circle_ids[circle_vfx.get_instance_id()] = true

	var baseline_children: int = _test_root.get_child_count()

	# Clear VFX scenes after warm-up to prove no runtime instantiate() calls occur.
	imp.explosion_vfx_scene = null
	imp.lightning_line_vfx_scene = null
	imp.lightning_circle_vfx_scene = null

	# Volley 1: default orb_count = 3.
	imp.orb_count = 3
	imp.orb_charge_duration = 0.05
	imp._spawn_orbiting_orbs()
	var volley1_orbs: Array[ImpHomingOrb] = (
		(imp.get(&"_orbiting_orbs") as Array[ImpHomingOrb]).duplicate()
	)
	assert_eq(volley1_orbs.size(), 3)
	var volley1_ids: Dictionary[int, bool] = {}
	for orb: ImpHomingOrb in volley1_orbs:
		assert_true(orb_ids.has(orb.get_instance_id()), "Orb must come from pre-allocated pool.")
		volley1_ids[orb.get_instance_id()] = true
		orb.launch(null, Vector3.FORWARD)
		orb._detonate(null)
		assert_false(orb.is_queued_for_deletion(), "Pooled orb must not call queue_free on impact.")
		assert_false(orb.is_active(), "Detonated pooled orb must deactivate.")
		assert_false(orb.visible, "Detonated pooled orb must hide.")
	assert_eq(
		_test_root.get_child_count(),
		baseline_children,
		"Detonating pooled orbs must not add new explosion or orb nodes."
	)

	# Volley 2 & 3: max orb_count = 5 across repeated volleys must reuse pooled orbs.
	imp.orb_count = 5
	imp._spawn_orbiting_orbs()
	var volley2_orbs: Array[ImpHomingOrb] = (
		(imp.get(&"_orbiting_orbs") as Array[ImpHomingOrb]).duplicate()
	)
	assert_eq(volley2_orbs.size(), 5)
	for orb: ImpHomingOrb in volley2_orbs:
		assert_true(orb_ids.has(orb.get_instance_id()))
		orb.launch(null, Vector3.FORWARD)
		orb._detonate(null)
		assert_false(orb.is_queued_for_deletion())

	imp._spawn_orbiting_orbs()
	var volley3_orbs: Array[ImpHomingOrb] = (
		(imp.get(&"_orbiting_orbs") as Array[ImpHomingOrb]).duplicate()
	)
	assert_eq(volley3_orbs.size(), 5)
	var reused_from_volley1: bool = false
	for orb: ImpHomingOrb in volley3_orbs:
		assert_true(orb_ids.has(orb.get_instance_id()))
		if volley1_ids.has(orb.get_instance_id()):
			reused_from_volley1 = true
		orb.cancel_orb()
		assert_false(orb.is_queued_for_deletion())
	assert_true(reused_from_volley1, "Repeated volleys must reuse earlier pooled orb instances.")

	# Line, circle, and explosion VFX reuse pooled instances with zero new world nodes.
	for _i: int in range(4):
		imp._spawn_line_vfx(Vector3.ZERO, Vector3(0.0, 0.0, -5.0))
		imp._spawn_circle_vfx(Vector3.ZERO, 5.0)
		imp._spawn_explosion_vfx(Vector3.ZERO)

	assert_eq(
		_test_root.get_child_count(),
		baseline_children,
		"Repeated line, circle, and explosion attacks must create zero new nodes after warm-up."
	)
	for node: Variant in exp_pool:
		var exp_vfx: ImpExplosionVFX = node as ImpExplosionVFX
		assert_true(exp_ids.has(exp_vfx.get_instance_id()))
		assert_false(exp_vfx.is_queued_for_deletion())
	for node: Variant in line_pool:
		var line_vfx: ImpLightningLine = node as ImpLightningLine
		assert_true(line_ids.has(line_vfx.get_instance_id()))
		assert_false(line_vfx.is_queued_for_deletion())
	for node: Variant in circle_pool:
		var circle_vfx: ImpLightningCircle = node as ImpLightningCircle
		assert_true(circle_ids.has(circle_vfx.get_instance_id()))
		assert_false(circle_vfx.is_queued_for_deletion())


## Verifies mid-telegraph death cancels charge/orbs cleanly and freeing imp leaves zero orphans.
func test_imp_mid_telegraph_death_and_free_leave_zero_orphans() -> void:
	var doomed_imp: EnemyImp = EnemyImp.new()
	_test_root.add_child(doomed_imp)
	await get_tree().process_frame

	var cached_charge: ImpChargeVFX = doomed_imp.get(&"_cached_charge_vfx") as ImpChargeVFX
	var owned_nodes: Array[Node] = []
	for pool_name: StringName in [
		&"_orb_pool",
		&"_explosion_vfx_pool",
		&"_line_vfx_pool",
		&"_circle_vfx_pool",
	]:
		var pool_arr: Array = doomed_imp.get(pool_name) as Array
		for entry: Variant in pool_arr:
			if entry is Node:
				owned_nodes.append(entry as Node)
	assert_gt(owned_nodes.size(), 0, "Doomed imp must pre-allocate pooled world nodes.")

	doomed_imp.orb_count = 5
	doomed_imp.orb_charge_duration = 1.0
	doomed_imp.start_homing_orbs_attack()
	assert_true(cached_charge.visible, "Charge VFX must be active during telegraph.")
	var active_orbs: Array[ImpHomingOrb] = (
		(doomed_imp.get(&"_orbiting_orbs") as Array[ImpHomingOrb]).duplicate()
	)
	assert_eq(active_orbs.size(), 5)

	# Kill imp mid-telegraph.
	doomed_imp.health_component.take_damage(doomed_imp.health_component.current_health)
	assert_false(cached_charge.visible, "Charge VFX must stop immediately on death.")
	for orb: ImpHomingOrb in active_orbs:
		assert_false(orb.is_orbiting, "Orbiting orb must cancel immediately on death.")
		assert_false(orb.is_active(), "Cancelled pooled orb must deactivate.")
		assert_false(orb.visible, "Cancelled pooled orb must hide.")
		assert_false(orb.is_queued_for_deletion(), "Cancelled pooled orb stays in pool until exit.")

	# Freeing the imp must clean up all owned world nodes without orphans.
	doomed_imp.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	for node: Node in owned_nodes:
		assert_false(
			is_instance_valid(node),
			"All imp-owned pooled world nodes must be freed when EnemyImp exits the tree."
		)


## Builds a static ground plane for grounded locomotion, leap, and settling tests.
func _create_mock_floor() -> StaticBody3D:
	var floor_body: StaticBody3D = StaticBody3D.new()
	floor_body.collision_layer = CollisionLayers.MASK_ENVIRONMENT
	var floor_col: CollisionShape3D = CollisionShape3D.new()
	var floor_box: BoxShape3D = BoxShape3D.new()
	floor_box.size = Vector3(60.0, 1.0, 60.0)
	floor_col.shape = floor_box
	floor_col.position = Vector3(0.0, -0.5, 0.0)
	floor_body.add_child(floor_col)
	_test_root.add_child(floor_body)
	return floor_body


## Builds a minimal player CharacterBody3D with HealthComponent and FactionComponent.
func _create_mock_player(pos: Vector3) -> CharacterBody3D:
	var player: CharacterBody3D = CharacterBody3D.new()
	player.add_to_group(&"player")
	player.collision_layer = CollisionLayers.MASK_PLAYER
	player.position = pos

	var col: CollisionShape3D = CollisionShape3D.new()
	var cap: CapsuleShape3D = CapsuleShape3D.new()
	col.shape = cap
	player.add_child(col)

	var fc: FactionComponent = FactionComponent.new()
	fc.name = "FactionComponent"
	fc.faction = Types.Faction.PLAYER
	player.add_child(fc)

	var hc: HealthComponent = HealthComponent.new()
	hc.name = "HealthComponent"
	hc.max_health = 100
	hc.use_pooling = false
	player.add_child(hc)

	_test_root.add_child(player)
	return player


## Builds a minimal PoweredLight3D with required Light3D and PowerComponent children.
func _create_mock_powered_light(pos: Vector3) -> PoweredLight3D:
	var light_rig: PoweredLight3D = PoweredLight3D.new()
	light_rig.position = pos
	light_rig.flicker_preset = PoweredLight3D.FlickerPreset.NORMAL

	var spot: SpotLight3D = SpotLight3D.new()
	spot.name = "SpotLight3D"
	light_rig.add_child(spot)

	var pc: PowerComponent = PowerComponent.new()
	pc.name = "PowerComponent"
	light_rig.add_child(pc)

	_test_root.add_child(light_rig)
	return light_rig
