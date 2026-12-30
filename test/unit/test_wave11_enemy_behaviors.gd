## Behavioral unit tests for Wave 11 enemies ([ElfDrone] and [HexShieldSphere]).
class_name TestWave11EnemyBehaviors
extends GutTest

const ELF_DRONE_SCENE: PackedScene = preload("res://enemies/elf_drone.tscn")
const HEX_SHIELD_SPHERE_SCENE: PackedScene = preload("res://enemies/hex_shield_sphere.tscn")


## Helper obstacle node exposing an 'open' boolean property like DoorInteract.
class MockDoorObstacle:
	extends Node3D

	var open: bool = false


## Verifies ElfDrone follows a waypoint chain and emits reached_waypoint at the end.
func test_elf_drone_waypoint_chain_and_wait_transition() -> void:
	var wp1: Waypoint3D = Waypoint3D.new()
	wp1.name = "WP1"
	wp1.arrival_radius = 1.5
	add_child_autofree(wp1)
	wp1.global_position = Vector3(0.0, 2.0, 0.0)

	var wp2: Waypoint3D = Waypoint3D.new()
	wp2.name = "WP2"
	wp2.arrival_radius = 1.5
	add_child_autofree(wp2)
	wp2.global_position = Vector3(5.0, 2.0, 0.0)
	wp1.next_waypoint = wp2

	var drone: ElfDrone = ELF_DRONE_SCENE.instantiate() as ElfDrone
	add_child_autofree(drone)
	drone.global_position = Vector3(0.0, 2.0, 0.0)
	drone.set_swarm_awake(true)
	drone.navigate_to_waypoint(wp1)

	assert_eq(drone.task_state, ElfDrone.TaskState.FLY_TO_WAYPOINT)
	watch_signals(drone)

	# Reaching wp1 advances chain to wp2 without emitting reached_waypoint yet
	drone.call(&"_process_fly_to_waypoint")
	assert_eq(drone.target_waypoint, wp2, "Drone must advance to next_waypoint in chain.")
	assert_eq(drone.target_position, wp2.global_position)
	assert_signal_not_emitted(drone, &"reached_waypoint")

	# Reaching terminal wp2 transitions to WAIT_AT_WAYPOINT and emits reached_waypoint
	drone.global_position = wp2.global_position
	drone.call(&"_process_fly_to_waypoint")
	assert_eq(drone.task_state, ElfDrone.TaskState.WAIT_AT_WAYPOINT)
	assert_signal_emitted(drone, &"reached_waypoint")


## Verifies ElfDrone auto-joins flock on player proximity and merges into DroneSwarmController.
func test_elf_drone_player_proximity_auto_join_and_flock_adoption() -> void:
	var wp: Waypoint3D = Waypoint3D.new()
	wp.arrival_radius = 1.0
	add_child_autofree(wp)
	wp.global_position = Vector3(0.0, 2.0, 0.0)

	var swarm: DroneSwarmController = DroneSwarmController.new()
	add_child_autofree(swarm)
	swarm.global_position = Vector3(1.0, 2.0, 0.0)

	var player: Node3D = Node3D.new()
	player.add_to_group(&"player")
	add_child_autofree(player)
	player.global_position = Vector3(0.5, 2.0, 0.0)

	var drone: ElfDrone = ELF_DRONE_SCENE.instantiate() as ElfDrone
	drone.target_waypoint = wp
	drone.flock_controller = swarm
	drone.auto_join_on_player_proximity = true
	drone.player_waypoint_trigger_distance = 3.0
	drone.task_state = ElfDrone.TaskState.WAIT_AT_WAYPOINT
	add_child_autofree(drone)
	drone.global_position = Vector3(0.0, 2.0, 0.0)
	drone.cached_player = player
	drone.set_swarm_awake(true)

	watch_signals(drone)
	drone.call(&"_process_wait_at_waypoint")
	assert_eq(
		drone.task_state,
		ElfDrone.TaskState.JOIN_FLOCK,
		"Player within trigger distance must transition waiting drone to JOIN_FLOCK."
	)

	drone.call(&"_process_join_flock")
	assert_eq(
		drone.task_state,
		ElfDrone.TaskState.FOLLOW_SWARM,
		"Reaching swarm center must transition drone to FOLLOW_SWARM."
	)
	assert_signal_emitted(drone, &"joined_flock")
	assert_true(swarm.drones.has(drone), "DroneSwarmController must adopt arriving ElfDrone.")


## Verifies ElfDrone obstacle bashing oscillates target and resumes flight when obstacle opens.
func test_elf_drone_obstacle_bashing_and_clearance_recovery() -> void:
	var door: MockDoorObstacle = MockDoorObstacle.new()
	add_child_autofree(door)

	var drone: ElfDrone = ELF_DRONE_SCENE.instantiate() as ElfDrone
	add_child_autofree(drone)
	drone.global_position = Vector3(0.0, 2.0, 0.0)
	drone.set_swarm_awake(true)

	drone.start_bashing_obstacle(door)
	assert_eq(drone.task_state, ElfDrone.TaskState.BASH_OBSTACLE)
	assert_eq(drone.hit_obstacle_node, door)

	# Tick below 0.25s check interval -> stays bashing and oscillates target_position
	drone.call(&"_process_bash_obstacle", 0.1)
	assert_eq(drone.task_state, ElfDrone.TaskState.BASH_OBSTACLE)
	assert_ne(drone.target_position, drone.bash_anchor)

	# Mark obstacle open and advance past 0.25s check interval -> resumes FLY_TO_WAYPOINT
	door.open = true
	drone.call(&"_process_bash_obstacle", 0.2)
	assert_eq(
		drone.task_state,
		ElfDrone.TaskState.FLY_TO_WAYPOINT,
		"Opened obstacle must release drone back to FLY_TO_WAYPOINT."
	)
	assert_null(drone.hit_obstacle_node)


## Verifies ElfDrone explore retargeting, healing beam range gating, and swarm wake gating.
func test_elf_drone_explore_healing_beam_and_wake_gating() -> void:
	var drone: ElfDrone = ELF_DRONE_SCENE.instantiate() as ElfDrone
	add_child_autofree(drone)
	drone.global_position = Vector3.ZERO
	drone.explore_anchor = Vector3.ZERO
	drone.explore_radius = 12.0
	drone.explore_interval = 1.0
	drone.heal_range = 8.0

	# Swarm wake gating toggles physics processing
	drone.set_swarm_awake(false)
	assert_false(drone.is_physics_processing(), "Sleeping swarm drone must disable physics.")
	drone.set_swarm_awake(true)
	assert_true(drone.is_physics_processing(), "Awake exploring drone must enable physics.")

	# Explore retargeting picks a point within explore_radius
	drone.explore_timer = 1.0
	drone.call(&"_process_explore", 0.1)
	assert_almost_eq(drone.explore_timer, 0.0, 0.001)
	assert_lte(
		drone.target_position.distance_to(drone.explore_anchor),
		drone.explore_radius + 0.01,
		"Explore target must stay within explore_radius."
	)

	# Healing beam activates within heal_range and hides outside heal_range
	var patient: Node3D = Node3D.new()
	add_child_autofree(patient)
	patient.global_position = Vector3(0.0, 0.0, -4.0)

	drone.set_healing_target(patient)
	drone.call(&"_update_beam_transform")
	if is_instance_valid(drone.healing_beam):
		assert_true(drone.healing_beam.visible, "Healing beam must be visible within heal_range.")
		assert_almost_eq(drone.healing_beam.scale.z, 4.0, 0.05)

	patient.global_position = Vector3(0.0, 0.0, -25.0)
	drone.call(&"_update_beam_transform")
	if is_instance_valid(drone.healing_beam):
		assert_false(drone.healing_beam.visible, "Healing beam must hide outside heal_range.")

	drone.set_healing_target(null)
	assert_null(drone.current_healing_target)


## Verifies standalone ElfDrone polls camera distance and stops polling when swarm-managed.
func test_elf_drone_standalone_distance_wake_and_swarm_suppression() -> void:
	# Standalone drone with no Camera3D must sleep immediately on _ready().
	var solo_no_cam: ElfDrone = ELF_DRONE_SCENE.instantiate() as ElfDrone
	solo_no_cam.task_state = ElfDrone.TaskState.EXPLORE
	add_child_autofree(solo_no_cam)

	var gate_no_cam: VisibilityGateComponent = (
		solo_no_cam.get(&"_vis_gate") as VisibilityGateComponent
	)
	assert_not_null(gate_no_cam, "Standalone ElfDrone must attach a VisibilityGateComponent.")
	assert_false(gate_no_cam.require_on_screen, "ElfDrone must use distance-only mode.")
	assert_null(gate_no_cam.get_notifier(), "Distance-only ElfDrone must not spawn a notifier.")
	var timer_no_cam: Timer = gate_no_cam.get_distance_timer()
	assert_not_null(timer_no_cam)
	assert_almost_eq(timer_no_cam.wait_time, ElfDrone.WAKE_CHECK_INTERVAL, 0.001)
	assert_false(
		solo_no_cam.is_physics_processing(),
		"Standalone ElfDrone must sleep when no Camera3D is active.",
	)

	# Add active Camera3D within 65m -> wakes on tick; moves beyond 65m -> sleeps.
	var cam: Camera3D = Camera3D.new()
	add_child_autofree(cam)
	cam.current = true
	cam.global_position = Vector3(0.0, 0.0, 10.0)
	timer_no_cam.timeout.emit()
	assert_true(
		solo_no_cam.is_physics_processing(),
		"Standalone ElfDrone within 65m must wake on timer tick.",
	)

	cam.global_position = Vector3(0.0, 0.0, 100.0)
	timer_no_cam.timeout.emit()
	assert_false(
		solo_no_cam.is_physics_processing(),
		"Standalone ElfDrone beyond 65m must sleep on timer tick.",
	)

	# Adoption via set_swarm_awake() stops solo polling permanently even across tree re-entry.
	cam.global_position = Vector3(0.0, 0.0, 5.0)
	solo_no_cam.set_swarm_awake(false)
	assert_true(
		timer_no_cam.is_stopped(),
		"set_swarm_awake() must stop the standalone distance polling timer.",
	)
	assert_false(solo_no_cam.is_physics_processing())

	# Even if gate evaluates while camera is near, swarm-managed drone ignores solo updates.
	gate_no_cam.evaluate_active_state()
	assert_false(
		solo_no_cam.is_physics_processing(),
		"Swarm-managed ElfDrone must not wake from standalone visibility gate events.",
	)

	# Re-entering tree must not restart polling timer.
	var parent_node: Node = solo_no_cam.get_parent()
	parent_node.remove_child(solo_no_cam)
	parent_node.add_child(solo_no_cam)
	assert_true(
		timer_no_cam.is_stopped(),
		"Swarm-managed ElfDrone must keep solo timer stopped after _enter_tree().",
	)


## Verifies HexShieldSphere coverage toggles active tiles and closest-tile hit detection works.
func test_hex_shield_sphere_coverage_and_damage_guards() -> void:
	var shield: HexShieldSphere = HEX_SHIELD_SPHERE_SCENE.instantiate() as HexShieldSphere
	shield.auto_generate = false
	shield.free_on_explode = false
	shield.max_health = 100
	add_child_autofree(shield)

	var meshes: Array = shield.get(&"_tile_meshes") as Array
	assert_gt(meshes.size(), 0, "HexShieldSphere must generate geodesic tiles.")

	shield.set_coverage(0.5)
	var visible_half: int = 0
	for m: MeshInstance3D in meshes:
		if m.visible:
			visible_half += 1
	assert_eq(
		visible_half,
		roundi(float(meshes.size()) * 0.5),
		"Half coverage must display half of the generated tiles."
	)

	watch_signals(shield)
	# Zero and negative damage must be ignored
	shield.take_damage(0, Vector3.FORWARD)
	shield.take_damage(-10, Vector3.FORWARD)
	assert_eq(shield.current_health, 100)
	assert_signal_not_emitted(shield, &"shield_hit")

	# Valid damage reduces health and updates shader damage_ratio on closest tile
	var hit_pt: Vector3 = Vector3(0.0, 0.0, -shield.radius)
	var closest_idx: int = int(shield.call(&"_find_closest_active_tile", hit_pt))
	assert_gte(closest_idx, 0, "Must resolve a visible tile index for hit point.")

	shield.take_damage(40, hit_pt)
	assert_eq(shield.current_health, 60)
	assert_signal_emitted_with_parameters(shield, &"shield_hit", [60, 100, hit_pt])
	var hit_mesh: MeshInstance3D = meshes[closest_idx] as MeshInstance3D
	assert_almost_eq(
		float(hit_mesh.get_instance_shader_parameter(HexShieldSphere.PARAM_DAMAGE_RATIO)),
		0.4,
		0.01,
		"Impacted tile shader damage_ratio must reflect 40% damage taken."
	)


## Verifies HexShieldSphere destruction, post-destruction damage guard, and reuse reset cycle.
func test_hex_shield_sphere_destruction_and_reuse_cycle() -> void:
	var shield: HexShieldSphere = HEX_SHIELD_SPHERE_SCENE.instantiate() as HexShieldSphere
	shield.auto_generate = false
	shield.free_on_explode = false
	shield.max_health = 50
	add_child_autofree(shield)

	watch_signals(shield)
	shield.take_damage(50, Vector3.FORWARD)
	assert_eq(shield.current_health, 0)
	assert_true(bool(shield.get(&"_is_destroyed")))
	assert_signal_emitted(shield, &"shield_destroyed")

	# Further damage after destruction must be ignored
	shield.take_damage(25, Vector3.FORWARD)
	assert_eq(get_signal_emit_count(shield, &"shield_hit"), 1)
	assert_eq(get_signal_emit_count(shield, &"shield_destroyed"), 1)

	# Reset for reuse restores health, clears destroyed flag, and re-enables coverage
	shield.reset_for_reuse(120)
	assert_eq(shield.max_health, 120)
	assert_eq(shield.current_health, 120)
	assert_false(bool(shield.get(&"_is_destroyed")))

	shield.set_coverage(1.0)
	shield.take_damage(20, Vector3.FORWARD)
	assert_eq(shield.current_health, 100, "Reset shield must accept damage again.")
