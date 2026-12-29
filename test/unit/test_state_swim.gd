## Behavioral unit tests for [StateSwim] submersion, oxygen/drowning, and water exit transitions.
class_name TestStateSwim
extends GutTest

## The swim state under test.
var state_swim: StateSwim = null
## Mock player character.
var mock_player: MockPlayer = null
## State machine managing swim transitions.
var sm: PlayerStateMachine = null
## Target air state for water exit verification.
var air_state: StubTargetState = null
## Target ground state for shallow water exit verification.
var ground_state: StubTargetState = null
## Standing collision shape stub.
var standing_col: CollisionShape3D = null
## Crouching collision shape stub.
var crouching_col: CollisionShape3D = null


## Minimal target state tracking enter() invocations.
class StubTargetState:
	extends PlayerState

	## Whether enter() was called.
	var entered: bool = false

	func enter(_msg: Dictionary = {}) -> void:
		entered = true


## Mock water body exposing deterministic wave height.
class StubWaterBody:
	extends Node3D

	## Constant surface elevation returned by [method get_wave_height_at_pos].
	var surface_y: float = 5.0

	func get_wave_height_at_pos(_pos: Vector3) -> float:
		return surface_y


## Sets up player, collisions, camera, state machine, and [StateSwim] before each test.
func before_each() -> void:
	mock_player = MockPlayer.new()
	standing_col = CollisionShape3D.new()
	var cap: CapsuleShape3D = CapsuleShape3D.new()
	cap.radius = 0.4
	cap.height = 1.8
	standing_col.shape = cap
	standing_col.position = Vector3(0.0, 0.9, 0.0)
	crouching_col = CollisionShape3D.new()
	var head_node: Node3D = Node3D.new()
	mock_player.add_child(standing_col)
	mock_player.add_child(crouching_col)
	mock_player.add_child(head_node)
	mock_player.locomotion_component.standing_collision = standing_col
	mock_player.locomotion_component.crouching_collision = crouching_col
	mock_player.locomotion_component.head = head_node
	add_child_autofree(mock_player)

	var eyes: Node3D = Node3D.new()
	mock_player.camera_controller.add_child(eyes)
	mock_player.camera_controller.eyes = eyes
	var cam: Camera3D = Camera3D.new()
	eyes.add_child(cam)
	mock_player.camera_controller.camera = cam

	sm = PlayerStateMachine.new()
	mock_player.add_child(sm)

	state_swim = StateSwim.new()
	state_swim.name = "Swim"
	sm.add_child(state_swim)

	air_state = StubTargetState.new()
	air_state.name = "Air"
	sm.add_child(air_state)

	ground_state = StubTargetState.new()
	ground_state.name = "Ground"
	sm.add_child(ground_state)

	sm.owner = mock_player
	sm._collect_states()
	state_swim.player = mock_player
	air_state.player = mock_player
	ground_state.player = mock_player
	sm.current_state = state_swim


## Verifies enter() configures standing collision and resets submersion/oxygen timers.
func test_enter_and_exit_reset_collision_and_submersion_state() -> void:
	standing_col.disabled = true
	crouching_col.disabled = false
	state_swim.head_in_water = true
	state_swim.oxygen_timer = 4.0

	state_swim.enter()
	assert_false(standing_col.disabled, "enter() must enable standing collision.")
	assert_true(crouching_col.disabled, "enter() must disable crouching collision.")
	assert_false(state_swim.head_in_water, "enter() must reset head_in_water.")
	assert_almost_eq(state_swim.oxygen_timer, 0.0, 0.001, "enter() must zero oxygen_timer.")

	mock_player.camera_controller.eyes.rotation.z = 0.2
	state_swim.head_in_water = true
	state_swim.exit()
	assert_false(state_swim.head_in_water, "exit() must clear head_in_water.")
	assert_almost_eq(
		mock_player.camera_controller.eyes.rotation.z, 0.0, 0.001, "exit() must reset camera roll."
	)


## Verifies submerged physics_update detects water depth, drains oxygen, and deals drowning damage.
func test_physics_update_submerged_oxygen_depletion_and_drowning() -> void:
	var water: StubWaterBody = StubWaterBody.new()
	water.surface_y = 5.0
	add_child_autofree(water)

	mock_player.global_position = Vector3(0.0, 0.0, 0.0)
	mock_player.environment_component.current_water_node = water
	state_swim.max_swim_duration = 1.0
	state_swim.enter()
	state_swim.is_infinite_swim = false

	var start_hp: int = mock_player.health_component.current_health
	state_swim.physics_update(0.6)
	assert_true(state_swim.head_in_water, "Player below water surface must have head_in_water.")
	assert_true(state_swim.chest_in_water, "Player below water surface must have chest_in_water.")
	assert_eq(
		mock_player.health_component.current_health,
		start_hp,
		"No drowning damage before max_swim_duration expires."
	)

	state_swim.physics_update(0.5)
	state_swim.physics_update(StateSwim.DROWN_TICK_INTERVAL)
	assert_lt(
		mock_player.health_component.current_health,
		start_hp,
		"Drowning tick after oxygen expiry must reduce player health."
	)


## Verifies leaving water transitions to Air and shallow grounded water exits to Ground.
func test_physics_update_water_exit_transitions() -> void:
	state_swim.enter()
	mock_player.environment_component.current_water_node = null

	state_swim.physics_update(0.016)
	assert_true(air_state.entered, "Clearing current_water_node must transition to Air.")
	assert_eq(sm.get_current_state(), air_state)

	# Reset to Swim with shallow water below player feet while grounded on a floor.
	var floor_body: StaticBody3D = StaticBody3D.new()
	var floor_col: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(20.0, 1.0, 20.0)
	floor_col.shape = box
	floor_body.add_child(floor_col)
	add_child_autofree(floor_body)
	floor_body.global_position = Vector3(0.0, -0.5, 0.0)

	sm.current_state = state_swim
	var shallow_water: StubWaterBody = StubWaterBody.new()
	shallow_water.surface_y = -2.0
	add_child_autofree(shallow_water)
	mock_player.global_position = Vector3(0.0, 0.02, 0.0)
	mock_player.environment_component.current_water_node = shallow_water
	await wait_physics_frames(2)

	state_swim.enter()
	mock_player.velocity = Vector3(0.0, -2.0, 0.0)
	state_swim.physics_update(0.05)
	assert_true(ground_state.entered, "Grounded player above water surface must exit to Ground.")
	assert_eq(sm.get_current_state(), ground_state)


## Verifies freeing current_water_node transitions to Air, clears ref, and emits toggle once.
func test_freed_water_node_transitions_to_air_and_resets_surface_event_once() -> void:
	var temp_water: StubWaterBody = StubWaterBody.new()
	temp_water.surface_y = 5.0
	add_child(temp_water)

	var surface_events: Array[bool] = []
	var on_surface_toggled: Callable = func(enabled: bool) -> void: surface_events.append(enabled)
	Events.swim_surface_toggled.connect(on_surface_toggled)

	mock_player.environment_component.current_water_node = temp_water
	state_swim.enter()
	temp_water.free()

	state_swim.physics_update(0.016)
	mock_player.environment_component.process_environment_physics(0.016)
	state_swim._check_transitions()

	Events.swim_surface_toggled.disconnect(on_surface_toggled)

	assert_true(air_state.entered, "Freeing current_water_node must transition to Air.")
	assert_eq(sm.get_current_state(), air_state)
	assert_null(
		mock_player.environment_component.current_water_node,
		"Freeing current_water_node must reset reference to null."
	)
	assert_eq(
		typeof(mock_player.environment_component.current_water_node),
		TYPE_NIL,
		"Cleared current_water_node must be TYPE_NIL rather than a freed object."
	)
	assert_eq(
		surface_events,
		[false],
		"Freeing current_water_node must emit swim_surface_toggled(false) exactly once."
	)
