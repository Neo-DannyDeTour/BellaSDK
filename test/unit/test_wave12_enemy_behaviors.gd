## Behavioral unit tests for Wave 12 enemies (DroneSwarm, SensorTurret, TentacleEnemy, TripMine).
class_name TestWave12EnemyBehaviors
extends GutTest

const ELF_DRONE_SCENE: PackedScene = preload("res://enemies/elf_drone.tscn")
const SENSOR_TURRET_SCENE: PackedScene = preload("res://enemies/sensor_turret.tscn")
const TENTACLE_ENEMY_SCENE: PackedScene = preload("res://enemies/tentacle_enemy.tscn")
const TRIPMINE_SCENE: PackedScene = preload("res://enemies/tripmine.tscn")

# ==============================================================================
# DroneSwarmController Behavioral Tests
# ==============================================================================


## Verifies DroneSwarmController spawns drones, adopts solo drones once, and computes formations.
func test_drone_swarm_spawning_adoption_and_formations() -> void:
	var swarm: DroneSwarmController = DroneSwarmController.new()
	swarm.drone_scene = ELF_DRONE_SCENE
	swarm.drone_count = 4
	swarm.formation_radius = 4.0
	add_child_autofree(swarm)

	assert_eq(swarm.drones.size(), 4, "Swarm must instantiate drone_count ElfDrone children.")

	var solo: ElfDrone = ELF_DRONE_SCENE.instantiate() as ElfDrone
	add_child_autofree(solo)
	swarm.adopt_drone(solo)
	swarm.adopt_drone(solo)
	assert_eq(swarm.drones.size(), 5, "adopt_drone must add solo drone once and ignore duplicates.")
	assert_eq(solo.task_state, ElfDrone.TaskState.FOLLOW_SWARM)

	# Verify SQUARE and CROSS formations produce non-zero, distinct slot geometry
	swarm.set_formation(DroneSwarmController.Formation.SQUARE)
	var sq0: Vector3 = swarm.calculate_slot_offset(0, 4)
	var sq1: Vector3 = swarm.calculate_slot_offset(1, 4)
	assert_ne(sq0, sq1, "Distinct square slots must have distinct offsets.")

	swarm.set_formation(DroneSwarmController.Formation.CROSS)
	var cr0: Vector3 = swarm.calculate_slot_offset(0, 4)
	var cr2: Vector3 = swarm.calculate_slot_offset(2, 4)
	assert_almost_eq(cr0.z, 0.0, 0.001, "First half of cross slots lie on X axis.")
	assert_almost_eq(cr2.x, 0.0, 0.001, "Second half of cross slots lie on Z axis.")

	# Auto-cycling advances formation after cycle_interval
	swarm.set_formation(DroneSwarmController.Formation.CIRCLE)
	swarm.cycle_interval = 1.0
	swarm.cycle_timer = 0.0
	swarm.call(&"_process_auto_cycling", 1.1)
	assert_eq(swarm.formation, DroneSwarmController.Formation.SQUARE)


## Verifies DroneSwarmController heals damaged player, emits signals, and restores prior mode.
func test_drone_swarm_player_healing_lifecycle() -> void:
	var player: CharacterBody3D = CharacterBody3D.new()
	player.name = "SwarmHealPlayer"
	player.add_to_group(&"player")
	var hc: HealthComponent = HealthComponent.new()
	hc.is_player_health = true
	hc.max_health = 100
	player.add_child(hc)
	add_child_autofree(player)
	hc.current_health = 60
	player.global_position = Vector3(2.0, 0.0, 0.0)

	var swarm: DroneSwarmController = DroneSwarmController.new()
	swarm.drone_scene = ELF_DRONE_SCENE
	swarm.drone_count = 2
	swarm.mode = DroneSwarmController.Mode.FORMATION
	swarm.formation = DroneSwarmController.Formation.CROSS
	swarm.player_target = player
	swarm.heal_rate_per_sec = 50.0
	swarm.detection_radius = 20.0
	add_child_autofree(swarm)

	watch_signals(swarm)

	# First check detects damaged player -> enters HEAL_PLAYER and emits healing_started
	swarm.call(&"_check_player_health_and_state", 0.1)
	assert_eq(swarm.mode, DroneSwarmController.Mode.HEAL_PLAYER)
	assert_eq(swarm.formation, DroneSwarmController.Formation.CIRCLE)
	assert_signal_emitted_with_parameters(swarm, &"healing_started", [player])

	# Subsequent ticks dispense health points until player reaches max_health
	swarm.call(&"_check_player_health_and_state", 0.5)
	assert_eq(hc.current_health, 85, "0.5s at 50 HP/s should restore 25 HP.")

	swarm.call(&"_check_player_health_and_state", 0.5)
	assert_eq(hc.current_health, 100, "Player health should cap at max_health.")

	# Next check sees full health -> stops healing, emits healing_completed, restores prior mode
	swarm.call(&"_check_player_health_and_state", 0.1)
	assert_eq(swarm.mode, DroneSwarmController.Mode.FORMATION)
	assert_eq(swarm.formation, DroneSwarmController.Formation.CROSS)
	assert_signal_emitted_with_parameters(swarm, &"healing_completed", [player])


## Verifies DroneSwarmController delegates distance wake checks to VisibilityGateComponent.
func test_drone_swarm_distance_only_wake_null_camera_and_heal_override() -> void:
	# Without an active Camera3D, swarm must sleep immediately on _ready().
	var swarm: DroneSwarmController = DroneSwarmController.new()
	swarm.drone_scene = ELF_DRONE_SCENE
	swarm.drone_count = 2
	swarm.mode = DroneSwarmController.Mode.FORMATION
	add_child_autofree(swarm)
	swarm.global_position = Vector3.ZERO

	var gate: VisibilityGateComponent = swarm.get(&"_vis_gate") as VisibilityGateComponent
	assert_not_null(gate, "DroneSwarmController must attach a VisibilityGateComponent.")
	assert_false(gate.require_on_screen, "DroneSwarmController must use distance-only mode.")
	assert_null(gate.get_notifier(), "Distance-only swarm gate must not spawn a notifier.")
	var timer: Timer = gate.get_distance_timer()
	assert_not_null(timer, "Swarm gate must create an internal distance Timer.")
	assert_almost_eq(timer.wait_time, DroneSwarmController.WAKE_CHECK_INTERVAL, 0.001)
	assert_false(swarm.is_physics_processing(), "Swarm must sleep when no Camera3D is active.")
	assert_false(
		swarm.drones[0].is_physics_processing(),
		"Child drones must sleep when swarm sleeps on null Camera3D.",
	)

	# Mode.HEAL_PLAYER force-wakes even without an active Camera3D.
	swarm.mode = DroneSwarmController.Mode.HEAL_PLAYER
	timer.timeout.emit()
	assert_true(
		swarm.is_physics_processing(),
		"Mode.HEAL_PLAYER must force-wake swarm even when no Camera3D exists.",
	)
	assert_true(
		swarm.drones[0].is_physics_processing(),
		"Mode.HEAL_PLAYER must wake child drones.",
	)

	# Returning to FORMATION with an active Camera3D gates by MAX_ACTIVE_DIST_SQ (65m).
	swarm.mode = DroneSwarmController.Mode.FORMATION
	var cam: Camera3D = Camera3D.new()
	add_child_autofree(cam)
	cam.current = true
	cam.global_position = Vector3(0.0, 0.0, 100.0)
	timer.timeout.emit()
	assert_false(swarm.is_physics_processing(), "Swarm beyond 65m must sleep.")
	assert_false(swarm.drones[0].is_physics_processing(), "Child drones beyond 65m must sleep.")

	cam.global_position = Vector3(0.0, 0.0, 20.0)
	timer.timeout.emit()
	assert_true(swarm.is_physics_processing(), "Swarm within 65m must wake.")
	assert_true(swarm.drones[0].is_physics_processing(), "Child drones within 65m must wake.")

	# Immediate wake on _ready() when a nearby Camera3D already exists.
	var near_swarm: DroneSwarmController = DroneSwarmController.new()
	near_swarm.drone_scene = ELF_DRONE_SCENE
	near_swarm.drone_count = 1
	add_child_autofree(near_swarm)
	near_swarm.global_position = Vector3(0.0, 0.0, 25.0)
	assert_true(
		near_swarm.is_physics_processing(),
		"Swarm spawned within 65m of active Camera3D must wake immediately in _ready().",
	)


# ==============================================================================
# SensorTurret Behavioral Tests
# ==============================================================================


## Verifies SensorTurret range gating, distance bands, and elevation bands.
func test_sensor_turret_range_distance_and_elevation_readouts() -> void:
	var player: Node3D = Node3D.new()
	player.name = "SensorPlayer"
	player.add_to_group(&"player")
	add_child_autofree(player)

	var turret: Node3D = SENSOR_TURRET_SCENE.instantiate() as Node3D
	turret.set(&"player", player)
	turret.set(&"detection_range", 20.0)
	add_child_autofree(turret)
	turret.global_position = Vector3.ZERO

	var label: Label3D = turret.get_node("Label3D") as Label3D

	# Close & level
	player.global_position = Vector3(0.0, 0.0, -3.0)
	turret.call(&"_on_scan_timer_timeout")
	assert_true(turret.is_physics_processing(), "Player in range must enable head tracking.")
	assert_true(label.text.contains("close"), "3m distance must classify as close.")
	assert_true(label.text.contains("level"), "0m vertical delta must classify as level.")

	# Medium & above
	player.global_position = Vector3(0.0, 3.0, -10.0)
	turret.call(&"_on_scan_timer_timeout")
	assert_true(label.text.contains("medium"), "10.4m distance must classify as medium.")
	assert_true(label.text.contains("above"), "+3m delta must classify as above.")

	# Far away & below
	player.global_position = Vector3(0.0, -3.0, -17.0)
	turret.call(&"_on_scan_timer_timeout")
	assert_true(label.text.contains("far away"), "17.3m distance must classify as far away.")
	assert_true(label.text.contains("below"), "-3m delta must classify as below.")

	# Out of range disables physics tracking and updates readout
	player.global_position = Vector3(0.0, 0.0, -40.0)
	turret.call(&"_on_scan_timer_timeout")
	assert_false(turret.is_physics_processing(), "Out-of-range player must disable tracking.")
	assert_eq(label.text, "Out of range")


## Verifies SensorTurret dual-ray cover classification: exposed, partial cover, and full cover.
func test_sensor_turret_dual_ray_cover_detection() -> void:
	var player: Node3D = Node3D.new()
	player.name = "CoverPlayer"
	player.add_to_group(&"player")
	add_child_autofree(player)
	player.global_position = Vector3(0.0, 0.0, -8.0)

	var turret: Node3D = SENSOR_TURRET_SCENE.instantiate() as Node3D
	turret.set(&"player", player)
	turret.set(&"detection_range", 25.0)
	add_child_autofree(turret)
	turret.global_position = Vector3.ZERO

	await get_tree().physics_frame
	var label: Label3D = turret.get_node("Label3D") as Label3D

	# Clear line of sight -> exposed
	turret.call(&"_on_scan_timer_timeout")
	assert_true(label.text.contains("exposed"), "Unobstructed player must report exposed.")

	# Add a low waist-high crate blocking pelvis (y=0.7) but not head (y=1.6)
	var low_crate: StaticBody3D = StaticBody3D.new()
	low_crate.collision_layer = CollisionLayers.MASK_ENVIRONMENT
	low_crate.set_meta(&"prop_tag", &"crate")
	var low_col: CollisionShape3D = CollisionShape3D.new()
	var low_box: BoxShape3D = BoxShape3D.new()
	low_box.size = Vector3(4.0, 1.0, 0.5)
	low_col.shape = low_box
	low_crate.add_child(low_col)
	add_child_autofree(low_crate)
	low_crate.global_position = Vector3(0.0, 0.5, -5.0)

	await get_tree().physics_frame
	await get_tree().physics_frame

	turret.call(&"_on_scan_timer_timeout")
	assert_true(
		label.text.contains("partially behind") and label.text.contains("crate"),
		"Low tagged crate blocking pelvis only must report partial cover behind crate."
	)

	# Raise a tall wall blocking both pelvis and head -> full cover
	var tall_wall: StaticBody3D = StaticBody3D.new()
	tall_wall.collision_layer = CollisionLayers.MASK_ENVIRONMENT
	tall_wall.set_meta(&"prop_tag", &"pillar")
	var tall_col: CollisionShape3D = CollisionShape3D.new()
	var tall_box: BoxShape3D = BoxShape3D.new()
	tall_box.size = Vector3(4.0, 4.0, 0.5)
	tall_col.shape = tall_box
	tall_wall.add_child(tall_col)
	add_child_autofree(tall_wall)
	tall_wall.global_position = Vector3(0.0, 2.0, -4.0)

	await get_tree().physics_frame
	await get_tree().physics_frame

	turret.call(&"_on_scan_timer_timeout")
	assert_true(
		label.text.contains("behind") and label.text.contains("pillar"),
		"Tall tagged obstacle blocking pelvis and head must report full cover behind pillar."
	)


# ==============================================================================
# TentacleEnemy Behavioral Tests
# ==============================================================================


## Verifies TentacleEnemy prop PLAYING, HOLDING, drop, and player SPOTTED -> ATTACKING throw.
func test_tentacle_enemy_prop_play_hold_and_throw_attack() -> void:
	var tentacle: TentacleEnemy = TENTACLE_ENEMY_SCENE.instantiate() as TentacleEnemy
	tentacle.hold_duration = 0.5
	tentacle.charge_delay = 0.2
	add_child_autofree(tentacle)
	tentacle.global_position = Vector3.ZERO

	var prop: RigidBody3D = RigidBody3D.new()
	prop.name = "ToyCrate"
	add_child_autofree(prop)
	prop.global_position = Vector3(2.0, 1.0, 0.0)

	# IDLE -> PLAYING when prop enters detection area
	tentacle.call(&"_on_detection_area_body_entered", prop)
	assert_eq(tentacle.current_state, TentacleEnemy.State.PLAYING)
	assert_eq(tentacle.target_toy, prop)

	# grab_object -> HOLDING and freezes prop
	tentacle.grab_object(prop)
	assert_eq(tentacle.current_state, TentacleEnemy.State.HOLDING)
	assert_eq(tentacle.held_object, prop)

	# Holding past hold_duration drops object and returns to PLAYING
	tentacle.call(&"_process_holding", 0.6)
	assert_null(tentacle.held_object, "Exceeding hold_duration must drop held_object.")
	assert_eq(tentacle.current_state, TentacleEnemy.State.PLAYING)

	# Re-grab prop, then player enters -> immediate ATTACKING + throw_object_at_player
	tentacle.grab_object(prop)
	var player: CharacterBody3D = CharacterBody3D.new()
	player.name = "TentacleVictim"
	player.add_to_group(&"player")
	add_child_autofree(player)
	player.global_position = Vector3(0.0, 0.0, -5.0)

	tentacle.call(&"_on_detection_area_body_entered", player)
	assert_eq(tentacle.current_state, TentacleEnemy.State.ATTACKING)
	assert_null(tentacle.held_object, "Throwing prop at player must release held_object.")
	assert_gt(
		prop.linear_velocity.length(),
		1.0,
		"Thrown prop must receive linear_velocity toward player."
	)


## Verifies TentacleEnemy SPOTTED charge -> strike_player damage and _on_died prop release.
func test_tentacle_enemy_spotted_charge_strike_and_death() -> void:
	var tentacle: TentacleEnemy = TENTACLE_ENEMY_SCENE.instantiate() as TentacleEnemy
	tentacle.charge_delay = 0.15
	tentacle.throw_attack_chance = 0.0
	tentacle.strike_damage = 20
	add_child_autofree(tentacle)

	var player: CharacterBody3D = CharacterBody3D.new()
	player.name = "StrikeVictim"
	player.add_to_group(&"player")
	var hc: HealthComponent = HealthComponent.new()
	hc.max_health = 100
	hc.current_health = 100
	player.add_child(hc)
	add_child_autofree(player)
	player.global_position = Vector3(0.0, 0.0, -3.0)

	tentacle.call(&"_on_detection_area_body_entered", player)
	assert_eq(tentacle.current_state, TentacleEnemy.State.SPOTTED)

	# Advance charge past charge_delay -> transitions to ATTACKING and starts strike_player
	tentacle.call(&"_process_spotted", 0.2)
	assert_eq(tentacle.current_state, TentacleEnemy.State.ATTACKING)
	assert_true(bool(tentacle.get(&"_is_striking")))

	# Let strike tween impact callback fire (~0.15s)
	await wait_seconds(0.25)
	assert_eq(hc.current_health, 80, "Tentacle strike_player must deal strike_damage to player.")

	# Verify _on_died stops physics and drops held prop
	var prop: RigidBody3D = RigidBody3D.new()
	add_child_autofree(prop)
	tentacle.grab_object(prop)
	tentacle.health_component.take_damage(tentacle.health_component.max_health)
	assert_false(tentacle.is_physics_processing(), "Dead TentacleEnemy must stop physics.")
	assert_null(tentacle.held_object, "Dead TentacleEnemy must drop held prop.")


# ==============================================================================
# TripMine Behavioral Tests
# ==============================================================================


## Verifies TripMine motion modes compute expected swivel sweep angles and distance damage slope.
func test_tripmine_sweep_patterns_and_damage_falloff() -> void:
	var mine: TripMine = TRIPMINE_SCENE.instantiate() as TripMine
	add_child_autofree(mine)

	# STATIC keeps swivel at zero
	mine.set_motion_mode(TripMine.MotionMode.STATIC)
	mine.call(&"_update_laser_trajectory", 0.5)
	assert_eq(mine.swivel_pivot.rotation, Vector3.ZERO)

	# VERTICAL pitches X only; HORIZONTAL yaws Y only
	mine.set_motion_mode(TripMine.MotionMode.VERTICAL)
	mine.call(&"_update_laser_trajectory", 0.4)
	assert_ne(mine.swivel_pivot.rotation.x, 0.0)
	assert_almost_eq(mine.swivel_pivot.rotation.y, 0.0, 0.001)

	mine.set_motion_mode(TripMine.MotionMode.HORIZONTAL)
	mine.call(&"_update_laser_trajectory", 0.4)
	assert_almost_eq(mine.swivel_pivot.rotation.x, 0.0, 0.001)
	assert_ne(mine.swivel_pivot.rotation.y, 0.0)

	# CIRCLE, PYRAMID, and SQUARE produce bounded finite angles
	for mode: TripMine.MotionMode in [
		TripMine.MotionMode.CIRCLE,
		TripMine.MotionMode.PYRAMID,
		TripMine.MotionMode.SQUARE,
	]:
		mine.set_motion_mode(mode)
		mine.call(&"_update_laser_trajectory", 0.35)
		assert_true(mine.swivel_pivot.rotation.is_finite())

	# Distance-calibrated damage slope: 0m -> 400, 3m -> 200, >= blast_radius -> 0
	assert_eq(int(mine.call(&"_calculate_damage", 0.0)), 400)
	assert_eq(int(mine.call(&"_calculate_damage", 3.0)), 200)
	assert_eq(int(mine.call(&"_calculate_damage", mine.blast_radius)), 0)


## Verifies TripMine detonation signals, blast damage, terrain occlusion, and double-detonate guard.
func test_tripmine_detonation_blast_occlusion_and_lod() -> void:
	var mine: TripMine = TRIPMINE_SCENE.instantiate() as TripMine
	mine.blast_radius = 8.0
	mine.lod_max_distance = 15.0
	add_child_autofree(mine)
	mine.global_position = Vector3.ZERO

	# Unoccluded victim inside blast radius
	var exposed_victim: CharacterBody3D = CharacterBody3D.new()
	exposed_victim.name = "ExposedVictim"
	exposed_victim.add_to_group(&"player")
	var exposed_hc: HealthComponent = HealthComponent.new()
	exposed_hc.max_health = 500
	exposed_hc.current_health = 500
	exposed_victim.add_child(exposed_hc)
	add_child_autofree(exposed_victim)
	exposed_victim.global_position = Vector3(0.0, 0.0, -3.0)

	# Occluded victim behind an environment wall
	var wall: StaticBody3D = StaticBody3D.new()
	wall.collision_layer = CollisionLayers.MASK_ENVIRONMENT
	var wall_col: CollisionShape3D = CollisionShape3D.new()
	var wall_box: BoxShape3D = BoxShape3D.new()
	wall_box.size = Vector3(4.0, 4.0, 0.5)
	wall_col.shape = wall_box
	wall.add_child(wall_col)
	add_child_autofree(wall)
	wall.global_position = Vector3(0.0, 0.0, 1.5)

	var hidden_victim: CharacterBody3D = CharacterBody3D.new()
	hidden_victim.name = "HiddenVictim"
	var hidden_hc: HealthComponent = HealthComponent.new()
	hidden_hc.max_health = 500
	hidden_hc.current_health = 500
	hidden_victim.add_child(hidden_hc)
	add_child_autofree(hidden_victim)
	hidden_victim.global_position = Vector3(0.0, 0.0, 3.0)

	await get_tree().physics_frame
	await get_tree().physics_frame

	# Verify _is_player_target recognizes player group
	assert_true(bool(mine.call(&"_is_player_target", exposed_victim)))
	assert_false(bool(mine.call(&"_is_player_target", wall)))

	# Verify direct damage receiver applies damage to exposed victim and blocks behind wall
	var processed: Array[Node] = []
	mine.call(&"_process_damage_receiver", exposed_victim, processed)
	mine.call(&"_process_damage_receiver", hidden_victim, processed)
	assert_eq(exposed_hc.current_health, 300, "Exposed victim at 3m must take 200 blast damage.")
	assert_eq(hidden_hc.current_health, 500, "Wall-occluded victim must take zero blast damage.")

	# Verify LOD distance check disables laser ray when player is beyond lod_max_distance
	exposed_victim.global_position = Vector3(0.0, 0.0, -30.0)
	mine.call(&"_update_distance_lod")
	assert_false(mine.laser_ray_cast.enabled, "TripMine beyond LOD distance must disable laser.")

	# Verify detonate() emits signals/events once and hides mine meshes
	watch_signals(mine)
	watch_signals(Events)
	mine.detonate()
	mine.detonate()

	assert_eq(get_signal_emit_count(mine, &"detonated"), 1, "detonate() must be idempotent.")
	assert_signal_emitted_with_parameters(mine, &"laser_state_changed", [false])
	assert_signal_emitted(Events, &"screenshake_requested")
	assert_signal_emitted(Events, &"shockwave_requested")
	assert_false(mine.base_mesh.visible)
	assert_false(mine.laser_beam_mesh.visible)
	assert_false(mine.is_physics_processing())
