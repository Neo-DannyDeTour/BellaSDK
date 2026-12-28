## Unit tests for Two-Tier Hybrid Dynamic Squad Tactical AI.
class_name TestTacticalAI
extends GutTest

var _coordinator: SquadCoordinator = null
var _created_nodes: Array[Node] = []


## Creates a fresh [SquadCoordinator] before each test.
func before_each() -> void:
	_coordinator = SquadCoordinator.new()
	_created_nodes.append(_coordinator)


## Frees all allocated test nodes after each test.
func after_each() -> void:
	for node: Node in _created_nodes:
		if is_instance_valid(node):
			node.free()
	_created_nodes.clear()
	_coordinator = null


func _make_agent(pos: Vector3, hp: float = 100.0, aggro: bool = true) -> TacticalAgent:
	var agent: TacticalAgent = TacticalAgent.new()
	agent.use_position_override = true
	agent.position_override = pos
	agent.max_hp = 100.0
	agent.current_hp = hp
	agent.is_alive = true
	agent.set_aggro(aggro, Vector3(20.0, 0.0, 0.0))
	_created_nodes.append(agent)
	_coordinator.register_agent(agent)
	return agent


## Verifies clustering within R_form=12m, hard cap=3 overflow, and dissolution rules.
func test_clustering_cap_and_dissolution() -> void:
	var a1: TacticalAgent = _make_agent(Vector3(0.0, 0.0, 0.0))
	var a2: TacticalAgent = _make_agent(Vector3(4.0, 0.0, 0.0))
	var a3: TacticalAgent = _make_agent(Vector3(8.0, 0.0, 0.0))
	var a4: TacticalAgent = _make_agent(Vector3(10.0, 0.0, 0.0))
	var a5: TacticalAgent = _make_agent(Vector3(11.0, 0.0, 0.0))

	_coordinator.update_squads(0.1)
	assert_eq(_coordinator.get_squad_count(), 2, "5 nearby agents should form 3 + 2 squads.")

	var sq1: SquadCoordinator.SquadData = _coordinator.get_agent_squad(a1)
	var sq2: SquadCoordinator.SquadData = _coordinator.get_agent_squad(a4)
	assert_not_null(sq1, "First agent should belong to a squad.")
	assert_not_null(sq2, "Overflow agent should belong to parallel squad.")
	assert_ne(sq1.id, sq2.id, "Overflow squad must have distinct ID.")
	assert_eq(sq1.members.size(), 3, "First squad must respect hard cap of 3.")
	assert_eq(sq2.members.size(), 2, "Parallel squad should hold remaining 2 agents.")
	assert_eq(_coordinator.get_agent_squad(a2).id, sq1.id)
	assert_eq(_coordinator.get_agent_squad(a3).id, sq1.id)
	assert_eq(_coordinator.get_agent_squad(a5).id, sq2.id)

	# Spread > 24m dissolves squad 2
	a5.position_override = Vector3(50.0, 0.0, 0.0)
	_coordinator.update_squads(0.1)
	assert_eq(_coordinator.get_squad_count(), 1, "Spread > 24m should dissolve squad 2.")
	assert_eq(a4.squad_id, -1, "Dissolved member should have squad_id = -1.")

	# Dropping below 2 living members dissolves remaining squad
	a2.apply_damage(100.0)
	a3.apply_damage(100.0)
	a4.apply_damage(100.0)
	_coordinator.update_squads(0.1)
	assert_eq(_coordinator.get_squad_count(), 0, "Squad with <2 living members must dissolve.")


## Verifies morale deltas, out-of-LoS recovery, and PUSH/CONSERVATIVE/FLEE transitions.
func test_morale_and_mood_transitions() -> void:
	var a1: TacticalAgent = _make_agent(Vector3(0.0, 0.0, 0.0))
	var a2: TacticalAgent = _make_agent(Vector3(3.0, 0.0, 0.0))
	a1.has_los_to_target = false
	a2.has_los_to_target = false
	_coordinator.update_squads(0.1)

	var sq: SquadCoordinator.SquadData = _coordinator.get_agent_squad(a1)
	assert_not_null(sq)
	# Default morale 0.75 + 0.03 * 0.1 = 0.753
	assert_almost_eq(sq.morale, 0.753, 0.005, "Out-of-LoS should recover morale at +0.03/s.")
	assert_eq(sq.mood, TacticalTypes.MoodState.PUSH, "Full HP + 0.75 morale should be PUSH.")

	# Ally downed (-0.15) -> ~0.603 -> CONSERVATIVE
	a2.apply_damage(85.0, 20.0)
	assert_almost_eq(sq.morale, 0.603, 0.01, "Ally downed should reduce morale by 0.15.")
	assert_eq(sq.mood, TacticalTypes.MoodState.CONSERVATIVE)

	# Target damaged (+0.15)
	a1.report_target_damaged(25.0)
	assert_almost_eq(sq.morale, 0.753, 0.01, "Target damaged should raise morale by 0.15.")

	# Ally killed (-0.35) -> ~0.403; with low HP -> FLEE
	a1.current_hp = 20.0
	var a3: TacticalAgent = _make_agent(Vector3(2.0, 0.0, 0.0), 20.0)
	sq.members.append(a3)
	a3.squad_id = sq.id
	a3.apply_damage(100.0)
	assert_almost_eq(sq.morale, 0.403, 0.01, "Ally killed should reduce morale by 0.35.")
	var expected_eff: float = SquadCoordinator.compute_effective_mood(sq.morale, 0.175)
	assert_lt(expected_eff, SquadCoordinator.MOOD_FLEE_THRESHOLD)
	assert_eq(sq.mood, TacticalTypes.MoodState.FLEE, "Low morale + low HP should trigger FLEE.")


## Verifies greedy role auction, +0.25 hysteresis, elevation climb, and 3-imp StackSlam.
func test_role_auction_hysteresis_climb_and_stack_slam() -> void:
	var a1: TacticalAgent = _make_agent(Vector3(0.0, 0.0, 0.0))
	var a2: TacticalAgent = _make_agent(Vector3(2.0, 0.0, 0.0))
	var a3: TacticalAgent = _make_agent(Vector3(4.0, 0.0, 0.0))
	a1.last_known_target_pos = Vector3(10.0, 0.0, 0.0)
	a2.last_known_target_pos = Vector3(10.0, 0.0, 0.0)
	a3.last_known_target_pos = Vector3(10.0, 0.0, 0.0)

	watch_signals(_coordinator)
	_coordinator.update_squads(0.1)
	assert_signal_emitted(_coordinator, "stack_slam_triggered", "3 close PUSH imps trigger slam.")
	assert_eq(a1.current_role, TacticalTypes.Role.STACK_SLAM)
	assert_eq(a2.current_role, TacticalTypes.Role.STACK_SLAM)
	assert_eq(a3.current_role, TacticalTypes.Role.STACK_SLAM)

	# Spread one beyond 6m from centroid so STACK_SLAM stops and greedy auction + CLIMB runs
	a3.position_override = Vector3(12.0, 0.0, 0.0)
	a1.last_known_target_pos = Vector3(10.0, 5.0, 0.0)
	a2.last_known_target_pos = Vector3(10.0, 5.0, 0.0)
	a3.last_known_target_pos = Vector3(10.0, 5.0, 0.0)

	var link: NavigationLink3D = NavigationLink3D.new()
	link.start_position = Vector3(5.0, 0.0, 0.0)
	link.end_position = Vector3(8.0, 5.0, 0.0)
	_created_nodes.append(link)
	_coordinator.register_nav_link(link)

	var sq: SquadCoordinator.SquadData = _coordinator.get_agent_squad(a1)
	_coordinator.run_role_auction(sq)
	var has_climb: bool = (
		a1.current_role == TacticalTypes.Role.CLIMB
		or a2.current_role == TacticalTypes.Role.CLIMB
		or a3.current_role == TacticalTypes.Role.CLIMB
	)
	assert_true(has_climb, "Elevation > 2m with nearby NavigationLink3D should assign CLIMB.")

	# Hysteresis (+0.25) keeps current role over slight utility changes
	var prev_role_a1: TacticalTypes.Role = a1.current_role
	_coordinator.run_role_auction(sq)
	assert_eq(a1.current_role, prev_role_a1, "Hysteresis should prevent role oscillation.")


## Verifies SmartObject reservation exclusivity and release on death.
func test_smart_object_reservation() -> void:
	var a1: TacticalAgent = _make_agent(Vector3.ZERO)
	var a2: TacticalAgent = _make_agent(Vector3(1.0, 0.0, 0.0))
	var prop: RigidBody3D = RigidBody3D.new()
	prop.add_to_group(TacticalTypes.GROUP_THROWABLE)
	_created_nodes.append(prop)

	assert_true(a1.claim_smart_object(prop), "First agent should claim available prop.")
	assert_false(a2.claim_smart_object(prop), "Second agent cannot claim already-claimed prop.")
	a1.apply_damage(100.0)
	assert_true(a2.claim_smart_object(prop), "Prop should become available after claimer dies.")


## Verifies direct chest ballistic mode vs high-arc balcony-clearing ballistic mode.
func test_ballistic_solver_dual_mode() -> void:
	var origin: Vector3 = Vector3(0.0, 1.0, 0.0)
	var target: Vector3 = Vector3(12.0, 1.0, 0.0)

	var direct: TacticalTypes.BallisticSolution = TacticalAgent.solve_ballistic_throw(
		origin, target, 1.0, true
	)
	assert_true(direct.valid, "Direct ballistic solution should be valid.")
	assert_false(direct.is_high_arc, "Direct LoS should select direct chest mode.")
	assert_gt(direct.velocity.x, 0.0, "Direct velocity should point toward target X.")

	var obstacle_y: float = 4.0
	var high_arc: TacticalTypes.BallisticSolution = TacticalAgent.solve_ballistic_throw(
		origin, target, obstacle_y, false
	)
	assert_true(high_arc.valid, "High-arc ballistic solution should be valid.")
	assert_true(high_arc.is_high_arc, "Obstructed LoS should select high-arc mode.")
	assert_almost_eq(
		high_arc.apex_y,
		obstacle_y + TacticalAgent.HIGH_ARC_CLEARANCE,
		0.01,
		"High-arc apex must clear max_obstacle_y + 1.2m."
	)

	# Verify kinematic landing position at flight_time reaches LKP + 0.5m
	var t: float = high_arc.flight_time
	var end_pos: Vector3 = (
		origin
		+ high_arc.velocity * t
		+ Vector3(0.0, -0.5 * TacticalAgent.DEFAULT_GRAVITY * t * t, 0.0)
	)
	var expected_dest: Vector3 = target + Vector3(0.0, TacticalAgent.HIGH_ARC_LKP_Y_OFFSET, 0.0)
	assert_almost_eq(end_pos.x, expected_dest.x, 0.05)
	assert_almost_eq(end_pos.y, expected_dest.y, 0.05)
	assert_almost_eq(end_pos.z, expected_dest.z, 0.05)


## Verifies 8-point dynamic cover ring generation and LoS-breaking selection.
func test_eight_point_cover_probe() -> void:
	var pillar_center: Vector3 = Vector3(5.0, 0.0, 0.0)
	var ring: Array[Vector3] = TacticalAgent.generate_cover_ring_points(pillar_center, 1.2)
	assert_eq(ring.size(), 8, "Cover probe must generate 8 points around collider.")

	var agent_pos: Vector3 = Vector3(0.0, 0.0, 0.0)
	var threat_pos: Vector3 = Vector3(12.0, 0.0, 0.0)
	var res: TacticalTypes.CoverProbeResult = TacticalAgent.probe_best_cover(
		agent_pos, threat_pos, [pillar_center]
	)
	assert_true(res.found, "Cover probe should find a valid point.")
	assert_true(res.breaks_los, "Selected cover point should break LoS to threat.")
	assert_lt(res.position.x, pillar_center.x, "Cover point should be on shielded side of pillar.")


## Verifies unregister_agent() disconnects all five signals and prevents _process() wake-up.
func test_unregister_agent_disconnects_signals_and_stops_process() -> void:
	add_child(_coordinator)
	var a1: TacticalAgent = _make_agent(Vector3.ZERO, 100.0, true)

	assert_true(_coordinator.is_processing(), "Aggroed agent in tree should enable _process().")
	assert_true(a1.aggro_changed.is_connected(_coordinator._on_agent_aggro_changed))
	assert_true(a1.agent_died.is_connected(_coordinator._on_agent_died))
	assert_true(a1.agent_downed.is_connected(_coordinator._on_agent_downed))
	assert_true(a1.link_blocked.is_connected(_coordinator._on_agent_link_blocked))
	assert_true(a1.target_damaged.is_connected(_coordinator._on_agent_target_damaged))

	_coordinator.unregister_agent(a1)

	assert_false(a1.aggro_changed.is_connected(_coordinator._on_agent_aggro_changed))
	assert_false(a1.agent_died.is_connected(_coordinator._on_agent_died))
	assert_false(a1.agent_downed.is_connected(_coordinator._on_agent_downed))
	assert_false(a1.link_blocked.is_connected(_coordinator._on_agent_link_blocked))
	assert_false(a1.target_damaged.is_connected(_coordinator._on_agent_target_damaged))
	assert_false(
		_coordinator.is_processing(), "Unregistering last active agent should disable _process()."
	)

	# Repeated unregistration remains idempotent and aggro toggling cannot reactivate _process().
	_coordinator.unregister_agent(a1)
	a1.set_aggro(false)
	a1.set_aggro(true, Vector3(15.0, 0.0, 0.0))
	assert_false(
		_coordinator.is_processing(),
		"Unregistered agent set_aggro(true) must not re-enable _process()."
	)
	remove_child(_coordinator)


## Verifies _exit_tree() disconnects all agents, resets squad IDs, and clears internal lists.
func test_exit_tree_disconnects_signals_resets_squad_ids_and_clears_state() -> void:
	add_child(_coordinator)
	var a1: TacticalAgent = _make_agent(Vector3(0.0, 0.0, 0.0), 100.0, true)
	var a2: TacticalAgent = _make_agent(Vector3(3.0, 0.0, 0.0), 100.0, true)
	var link: NavigationLink3D = NavigationLink3D.new()
	link.start_position = Vector3(1.0, 0.0, 0.0)
	_created_nodes.append(link)
	_coordinator.register_nav_link(link)

	_coordinator.update_squads(0.1)
	assert_eq(_coordinator.get_squad_count(), 1, "Two nearby aggroed agents should form a squad.")
	assert_ne(a1.squad_id, -1)
	assert_ne(a2.squad_id, -1)
	assert_true(_coordinator.is_processing())

	remove_child(_coordinator)

	for agent: TacticalAgent in [a1, a2]:
		assert_false(agent.aggro_changed.is_connected(_coordinator._on_agent_aggro_changed))
		assert_false(agent.agent_died.is_connected(_coordinator._on_agent_died))
		assert_false(agent.agent_downed.is_connected(_coordinator._on_agent_downed))
		assert_false(agent.link_blocked.is_connected(_coordinator._on_agent_link_blocked))
		assert_false(agent.target_damaged.is_connected(_coordinator._on_agent_target_damaged))
		assert_eq(agent.squad_id, -1, "_exit_tree() must reset tracked agent squad_id to -1.")

	assert_eq(_coordinator.get_squad_count(), 0, "_exit_tree() must clear _squads.")
	assert_true(_coordinator._agents.is_empty(), "_exit_tree() must clear _agents.")
	assert_true(_coordinator._squads.is_empty(), "_exit_tree() must empty _squads.")
	assert_true(_coordinator._nav_links.is_empty(), "_exit_tree() must clear _nav_links.")
	assert_false(_coordinator.is_processing(), "_exit_tree() must disable _process().")


## Verifies killing one member of a two-agent squad dissolves without lone-survivor auction.
func test_two_member_death_skips_lone_survivor_role_auction() -> void:
	var a1: TacticalAgent = _make_agent(Vector3(0.0, 0.0, 0.0), 100.0, true)
	var a2: TacticalAgent = _make_agent(Vector3(3.0, 0.0, 0.0), 100.0, true)
	_coordinator.update_squads(0.1)

	assert_eq(_coordinator.get_squad_count(), 1)
	assert_ne(a1.squad_id, -1)
	assert_ne(a2.squad_id, -1)

	# Drop survivor HP so a re-auction would flip mood to FLEE and emit role_changed.
	a1.current_hp = 20.0
	watch_signals(_coordinator)
	watch_signals(a1)

	a2.apply_damage(100.0)

	assert_signal_not_emitted(
		_coordinator,
		"roles_assigned",
		"Two-member death must not emit roles_assigned for lone survivor."
	)
	assert_signal_not_emitted(
		a1, "role_changed", "Two-member death must not emit role_changed for lone survivor."
	)
	assert_signal_emitted(
		_coordinator,
		"squad_dissolved",
		"Two-member death should dissolve the undersized squad immediately."
	)
	assert_eq(a1.squad_id, -1, "Lone survivor should have squad_id reset to -1.")
	assert_eq(_coordinator.get_squad_count(), 0, "Undersized squad should be removed.")


## Verifies run_role_auction() dissolves squads below SQUAD_MIN_MEMBERS without emitting roles.
func test_run_role_auction_dissolves_undersized_squad() -> void:
	var a1: TacticalAgent = _make_agent(Vector3(0.0, 0.0, 0.0), 100.0, true)
	var a2: TacticalAgent = _make_agent(Vector3(3.0, 0.0, 0.0), 100.0, true)
	_coordinator.update_squads(0.1)

	var sq: SquadCoordinator.SquadData = _coordinator.get_agent_squad(a1)
	assert_not_null(sq)
	sq.members.erase(a2)
	a1.current_hp = 20.0

	watch_signals(_coordinator)
	watch_signals(a1)
	_coordinator.run_role_auction(sq)

	assert_signal_not_emitted(
		_coordinator,
		"roles_assigned",
		"run_role_auction() must not emit roles_assigned below SQUAD_MIN_MEMBERS."
	)
	assert_signal_not_emitted(
		a1, "role_changed", "run_role_auction() must not emit role_changed below SQUAD_MIN_MEMBERS."
	)
	assert_signal_emitted(_coordinator, "squad_dissolved")
	assert_eq(a1.squad_id, -1)
	assert_eq(_coordinator.get_squad_count(), 0)


class _CountingCoordinator:
	extends SquadCoordinator

	var update_calls: int = 0
	var total_delta: float = 0.0

	func update_squads(delta: float) -> void:
		update_calls += 1
		total_delta += delta
		super.update_squads(delta)


## Verifies coordinator sleeps after de-aggro + dissolution and wakes with reset accumulator.
func test_sleep_on_deaggro_and_wake_on_reaggro() -> void:
	add_child(_coordinator)
	assert_false(_coordinator.is_processing(), "Coordinator should start asleep when idle.")

	var a1: TacticalAgent = _make_agent(Vector3(0.0, 0.0, 0.0), 100.0, false)
	var a2: TacticalAgent = _make_agent(Vector3(3.0, 0.0, 0.0), 100.0, false)
	assert_false(
		_coordinator.is_processing(), "Unaggroed registered agents should not wake coordinator."
	)

	a1.set_aggro(true, Vector3(20.0, 0.0, 0.0))
	a2.set_aggro(true, Vector3(20.0, 0.0, 0.0))
	assert_true(_coordinator.is_processing(), "Aggroed agents should wake coordinator.")

	_coordinator._process(0.1)
	assert_eq(
		_coordinator.get_squad_count(), 0, "Squad should not form before UPDATE_INTERVAL elapses."
	)
	_coordinator._process(0.15)
	assert_eq(_coordinator.get_squad_count(), 1, "Squad should form on throttled tick.")

	a1.set_aggro(false)
	a2.set_aggro(false)
	_coordinator._process(SquadCoordinator.UPDATE_INTERVAL)
	assert_eq(_coordinator.get_squad_count(), 0, "De-aggroed squad should dissolve.")
	assert_false(
		_coordinator.is_processing(),
		"Coordinator should sleep after all agents de-aggro and squads dissolve."
	)

	# Re-aggro should wake coordinator and reset tick accumulator
	a1.set_aggro(true, Vector3(20.0, 0.0, 0.0))
	a2.set_aggro(true, Vector3(20.0, 0.0, 0.0))
	assert_true(_coordinator.is_processing(), "Re-aggroing agents should wake coordinator.")
	_coordinator._process(0.05)
	assert_eq(
		_coordinator.get_squad_count(),
		0,
		"Fresh wake should reset accumulator and wait for full UPDATE_INTERVAL."
	)
	_coordinator._process(0.20)
	assert_eq(
		_coordinator.get_squad_count(),
		1,
		"Re-aggroed agents should form squad on next throttled tick."
	)


## Verifies coordinator sleeps when all alerted agents die and squads dissolve.
func test_sleep_when_all_alerted_agents_killed() -> void:
	add_child(_coordinator)
	var a1: TacticalAgent = _make_agent(Vector3(0.0, 0.0, 0.0))
	var a2: TacticalAgent = _make_agent(Vector3(3.0, 0.0, 0.0))
	assert_true(_coordinator.is_processing(), "Aggroed agents should wake coordinator.")

	_coordinator._process(SquadCoordinator.UPDATE_INTERVAL)
	assert_eq(_coordinator.get_squad_count(), 1, "Squad should form on first throttled tick.")

	a1.apply_damage(100.0)
	a2.apply_damage(100.0)
	_coordinator._process(SquadCoordinator.UPDATE_INTERVAL)
	assert_eq(_coordinator.get_squad_count(), 0, "Squad with dead agents must dissolve.")
	assert_false(
		_coordinator.is_processing(),
		"Coordinator should sleep after all alerted agents die and squads dissolve."
	)

	# Solo aggroed agent dying without a squad should sleep immediately
	var solo: TacticalAgent = _make_agent(Vector3(30.0, 0.0, 0.0))
	assert_true(_coordinator.is_processing(), "Solo aggroed agent should wake coordinator.")
	solo.apply_damage(100.0)
	assert_false(
		_coordinator.is_processing(),
		"Coordinator should sleep immediately when solo aggroed agent dies."
	)


## Verifies 4 Hz _process throttling, accumulated morale recovery, and auction cadence.
func test_throttled_process_accumulation_morale_and_auctions() -> void:
	var coord: _CountingCoordinator = _CountingCoordinator.new()
	_created_nodes.append(coord)
	add_child(coord)

	var a1: TacticalAgent = TacticalAgent.new()
	a1.use_position_override = true
	a1.position_override = Vector3(0.0, 0.0, 0.0)
	a1.has_los_to_target = false
	a1.set_aggro(true, Vector3(20.0, 0.0, 0.0))
	_created_nodes.append(a1)
	coord.register_agent(a1)

	var a2: TacticalAgent = TacticalAgent.new()
	a2.use_position_override = true
	a2.position_override = Vector3(3.0, 0.0, 0.0)
	a2.has_los_to_target = false
	a2.set_aggro(true, Vector3(20.0, 0.0, 0.0))
	_created_nodes.append(a2)
	coord.register_agent(a2)

	# 60 frames at 60 FPS (1.0s) should execute 4 throttled ticks
	var dt_60fps: float = 1.0 / 60.0
	for _i: int in range(60):
		coord._process(dt_60fps)
	assert_eq(coord.update_calls, 4, "60 frames at 60 FPS should execute 4 throttled ticks.")

	var sq: SquadCoordinator.SquadData = coord.get_agent_squad(a1)
	assert_not_null(sq, "Squad should be active after throttled ticks.")
	var expected_morale: float = (
		SquadCoordinator.DEFAULT_MORALE
		+ SquadCoordinator.MORALE_LOS_RECOVERY_PER_SEC * coord.total_delta
	)
	assert_almost_eq(
		sq.morale,
		expected_morale,
		0.001,
		"Out-of-LoS morale recovery must match MORALE_LOS_RECOVERY_PER_SEC * elapsed_time."
	)

	# 60 frames at 0.016s (0.96s) should execute 3 throttled ticks instead of 60
	var calls_before: int = coord.update_calls
	var delta_before: float = coord.total_delta
	var morale_before: float = sq.morale
	for _i: int in range(60):
		coord._process(0.016)
	var calls_delta: int = coord.update_calls - calls_before
	var elapsed_016: float = coord.total_delta - delta_before
	assert_eq(calls_delta, 3, "60 frames of 0.016s (0.96s) should execute 3 throttled ticks.")
	assert_almost_eq(
		sq.morale,
		morale_before + SquadCoordinator.MORALE_LOS_RECOVERY_PER_SEC * elapsed_016,
		0.001,
		"Morale recovery should remain accurate across accumulated 0.016s frames."
	)

	# Periodic role auction should fire on schedule with AUCTION_INTERVAL (1.5s)
	watch_signals(coord)
	for _i: int in range(95):
		coord._process(dt_60fps)
	assert_signal_emitted(
		coord, "roles_assigned", "Throttled updates should still trigger periodic role auctions."
	)


## Verifies squad.members is filtered in place without reallocating on steady-state ticks.
func test_scratch_buffers_reused_in_place() -> void:
	var a1: TacticalAgent = _make_agent(Vector3(0.0, 0.0, 0.0))
	var a2: TacticalAgent = _make_agent(Vector3(2.0, 0.0, 0.0))
	var a3: TacticalAgent = _make_agent(Vector3(4.0, 0.0, 0.0))
	var solo: TacticalAgent = _make_agent(Vector3(40.0, 0.0, 0.0))

	_coordinator.update_squads(SquadCoordinator.UPDATE_INTERVAL)
	var sq: SquadCoordinator.SquadData = _coordinator.get_agent_squad(a1)
	assert_not_null(sq)
	assert_eq(solo.squad_id, -1)
	var members_ref: Array[TacticalAgent] = sq.members

	for _i: int in range(10):
		_coordinator.update_squads(SquadCoordinator.UPDATE_INTERVAL)
	assert_true(
		is_same(sq.members, members_ref),
		"Steady-state ticks should filter squad.members in place without reallocating."
	)
	assert_eq(sq.members.size(), 3)

	a3.set_aggro(false)
	_coordinator.update_squads(SquadCoordinator.UPDATE_INTERVAL)
	assert_true(
		is_same(sq.members, members_ref),
		"Removing a de-aggroed member should still filter squad.members in place."
	)
	assert_eq(sq.members.size(), 2)
	assert_eq(a3.squad_id, -1)
	assert_eq(sq.members[0], a1)
	assert_eq(sq.members[1], a2)
