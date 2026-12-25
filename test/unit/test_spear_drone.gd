## Behavioral unit tests for [SpearDrone] covering states, LOS, dash impact, and death cleanup.
class_name TestSpearDrone
extends GutTest

const SPEAR_DRONE_SCENE: PackedScene = preload("res://enemies/spear_drone.tscn")

## Active SpearDrone instance under test.
var drone: SpearDrone = null


## Instantiates a fresh SpearDrone before each test.
func before_each() -> void:
	drone = SPEAR_DRONE_SCENE.instantiate() as SpearDrone
	add_child_autofree(drone)
	drone.global_position = Vector3(0.0, 2.0, 0.0)


## Creates a combat target body with optional FactionComponent and HealthComponent.
func _make_actor(
	pos: Vector3, faction_type: Types.Faction, is_passive: bool = false, hp: int = 100
) -> CharacterBody3D:
	var actor: CharacterBody3D = CharacterBody3D.new()
	actor.name = "TestActor"
	actor.collision_layer = CollisionLayers.MASK_PLAYER
	actor.collision_mask = CollisionLayers.MASK_NONE

	var col: CollisionShape3D = CollisionShape3D.new()
	var sphere: SphereShape3D = SphereShape3D.new()
	sphere.radius = 0.6
	col.shape = sphere
	actor.add_child(col)

	var components: Node = Node.new()
	components.name = "Components"
	actor.add_child(components)

	var fc: FactionComponent = FactionComponent.new()
	fc.name = "FactionComponent"
	fc.faction = faction_type
	fc.hostile_mask = int(Types.Faction.ENEMY)
	fc.is_passive = is_passive
	components.add_child(fc)

	var hc: HealthComponent = HealthComponent.new()
	hc.name = "HealthComponent"
	hc.max_health = hp
	hc.current_health = hp
	hc.use_pooling = true
	components.add_child(hc)

	add_child_autofree(actor)
	actor.global_position = pos
	return actor


## Verifies candidate registration filters by FactionComponent hostility and updates physics gate.
func test_candidate_registration_and_exit_gating() -> void:
	var hostile: CharacterBody3D = _make_actor(Vector3(0.0, 2.0, -5.0), Types.Faction.PLAYER)
	var friendly: CharacterBody3D = _make_actor(Vector3(2.0, 2.0, -5.0), Types.Faction.ENEMY)
	var passive: CharacterBody3D = _make_actor(Vector3(-2.0, 2.0, -5.0), Types.Faction.PLAYER, true)

	drone.call(&"_on_aggro_body_entered", friendly)
	drone.call(&"_on_aggro_body_entered", passive)
	var candidates_after_non_hostile: Array = drone.get(&"_candidates") as Array
	assert_eq(
		candidates_after_non_hostile.size(), 0, "Friendly and passive actors must be ignored."
	)
	assert_false(drone.is_physics_processing(), "Physics should stay idle without hostile targets.")

	drone.call(&"_on_aggro_body_entered", hostile)
	var candidates_after_hostile: Array = drone.get(&"_candidates") as Array
	assert_eq(candidates_after_hostile.size(), 1, "Hostile player must be registered as candidate.")
	assert_true(drone.is_physics_processing(), "Physics should wake once a hostile enters aggro.")

	drone.call(&"_on_aggro_body_exited", hostile)
	assert_eq(
		candidates_after_hostile.size(), 0, "Exiting hostile must be removed from candidates."
	)
	assert_false(drone.is_physics_processing(), "Physics should sleep once aggro candidates empty.")


## Verifies line-of-sight returns true when clear and false when occluded by environment wall.
func test_line_of_sight_clear_and_occluded() -> void:
	var target: CharacterBody3D = _make_actor(Vector3(0.0, 1.0, -8.0), Types.Faction.PLAYER)
	await get_tree().physics_frame

	assert_true(
		bool(drone.call(&"_has_line_of_sight", target)),
		"Clear path to hostile target must report valid line of sight."
	)

	var wall: StaticBody3D = StaticBody3D.new()
	wall.collision_layer = CollisionLayers.MASK_ENVIRONMENT
	wall.collision_mask = CollisionLayers.MASK_NONE
	var col: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(6.0, 6.0, 0.5)
	col.shape = box
	wall.add_child(col)
	add_child_autofree(wall)
	wall.global_position = Vector3(0.0, 2.0, -4.0)

	await get_tree().physics_frame
	await get_tree().physics_frame

	assert_false(
		bool(drone.call(&"_has_line_of_sight", target)),
		"Environment wall between drone and target must block line of sight."
	)


## Verifies full 5-state combat cycle: IDLE -> CHARGING -> LOCKED -> DASHING -> RECOVERING -> IDLE.
func test_five_state_cycle_and_signals() -> void:
	drone.charge_duration = 0.2
	drone.lock_duration = 0.15
	drone.recovery_duration = 0.2
	drone.dash_speed = 20.0
	drone.max_dash_distance = 5.0

	var target: CharacterBody3D = _make_actor(Vector3(0.0, 1.0, -12.0), Types.Faction.PLAYER)
	await get_tree().physics_frame

	watch_signals(drone)
	var beam: MeshInstance3D = drone.get_node("VisualRoot/TelegraphBeam") as MeshInstance3D

	# IDLE -> CHARGING
	drone.call(&"_on_aggro_body_entered", target)
	drone.set(&"_los_timer", 0.0)
	drone.call(&"_physics_process", 0.05)
	assert_eq(drone.get(&"_state"), SpearDrone.DroneState.CHARGING)
	assert_signal_emitted_with_parameters(
		drone, &"state_changed", [SpearDrone.DroneState.IDLE, SpearDrone.DroneState.CHARGING]
	)
	assert_false(beam.visible, "Telegraph beam stays hidden during CHARGING.")

	# CHARGING -> LOCKED
	drone.call(&"_physics_process", 0.25)
	assert_eq(drone.get(&"_state"), SpearDrone.DroneState.LOCKED)
	assert_signal_emitted_with_parameters(
		drone, &"state_changed", [SpearDrone.DroneState.CHARGING, SpearDrone.DroneState.LOCKED]
	)
	assert_true(beam.visible, "Telegraph beam must become visible during LOCKED dodge window.")

	# LOCKED -> DASHING
	drone.call(&"_physics_process", 0.2)
	assert_eq(drone.get(&"_state"), SpearDrone.DroneState.DASHING)
	assert_signal_emitted_with_parameters(
		drone, &"state_changed", [SpearDrone.DroneState.LOCKED, SpearDrone.DroneState.DASHING]
	)
	assert_false(beam.visible, "Telegraph beam must hide once DASHING launches.")

	# DASHING -> RECOVERING via max_dash_distance abort
	drone.call(&"_physics_process", 0.3)
	assert_eq(drone.get(&"_state"), SpearDrone.DroneState.RECOVERING)
	assert_signal_emitted_with_parameters(
		drone, &"state_changed", [SpearDrone.DroneState.DASHING, SpearDrone.DroneState.RECOVERING]
	)

	# RECOVERING -> IDLE
	drone.call(&"_physics_process", 0.25)
	assert_eq(drone.get(&"_state"), SpearDrone.DroneState.IDLE)
	assert_signal_emitted_with_parameters(
		drone, &"state_changed", [SpearDrone.DroneState.RECOVERING, SpearDrone.DroneState.IDLE]
	)


## Verifies dash impact deals dash_damage to hostile HealthComponent and spares non-hostiles.
func test_dash_impact_respects_faction_and_deals_damage() -> void:
	var hostile: CharacterBody3D = _make_actor(
		Vector3(0.0, 2.0, -3.0), Types.Faction.PLAYER, false, 100
	)
	var friendly: CharacterBody3D = _make_actor(
		Vector3(3.0, 2.0, -3.0), Types.Faction.ENEMY, false, 100
	)

	var hostile_hc: HealthComponent = (
		hostile.get_node("Components/HealthComponent") as HealthComponent
	)
	var friendly_hc: HealthComponent = (
		friendly.get_node("Components/HealthComponent") as HealthComponent
	)

	drone.dash_damage = 30
	drone.call(&"_handle_dash_impact", hostile)
	assert_eq(
		hostile_hc.current_health,
		70,
		"Dash impact must subtract dash_damage from hostile HealthComponent."
	)

	drone.call(&"_handle_dash_impact", friendly)
	assert_eq(
		friendly_hc.current_health, 100, "Dash impact must not damage friendly faction actors."
	)


## Verifies death cleanup stops physics, hides telegraph beam, and clears target/candidates.
func test_death_cleanup_halts_ai_and_clears_state() -> void:
	var target: CharacterBody3D = _make_actor(Vector3(0.0, 2.0, -5.0), Types.Faction.PLAYER)
	var beam: MeshInstance3D = drone.get_node("VisualRoot/TelegraphBeam") as MeshInstance3D
	var hc: HealthComponent = drone.get_node("Components/HealthComponent") as HealthComponent
	hc.use_pooling = true

	drone.call(&"_on_aggro_body_entered", target)
	drone.set(&"_target", target)
	drone.call(&"_enter_state", SpearDrone.DroneState.LOCKED)
	assert_true(beam.visible, "Beam should be visible in LOCKED state prior to death.")

	hc.take_damage(hc.max_health)

	assert_false(drone.is_physics_processing(), "Death must disable physics processing.")
	assert_false(beam.visible, "Death must hide telegraph beam.")
	assert_null(drone.get(&"_target"), "Death must clear active target reference.")
	assert_eq((drone.get(&"_candidates") as Array).size(), 0, "Death must clear candidate list.")
