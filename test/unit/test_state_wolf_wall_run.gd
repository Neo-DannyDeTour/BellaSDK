@tool
## Behavioral unit tests for [StateWolfWallRun] tangent movement, roll, timeout, and wall jump.
class_name TestStateWolfWallRun
extends GutTest

## The wolf wall-run state under test.
var state_wall_run: StateWolfWallRun = null
## Mock player character.
var mock_player: MockPlayer = null
## State machine coordinating wall-run transitions.
var sm: PlayerStateMachine = null
## Target air state for timeout/dismount verification.
var air_state: StubTargetState = null


## Minimal target state recording enter() invocations and payload.
class StubTargetState:
	extends PlayerState

	## Whether enter() was called.
	var entered: bool = false
	## Last payload dictionary received.
	var last_msg: Dictionary = {}

	func enter(msg: Dictionary = {}) -> void:
		entered = true
		last_msg = msg.duplicate()


## Stub climbable surface with controllable bounds check.
class StubWallSurface:
	extends WolfClimbSurface

	## Controls return value of is_character_on_surface().
	var character_on_surface: bool = true

	func is_character_on_surface(_body: Node3D) -> bool:
		return character_on_surface


## Sets up player, camera eyes node, state machine, and [StateWolfWallRun] before each test.
func before_each() -> void:
	mock_player = MockPlayer.new()
	add_child_autofree(mock_player)

	var eyes: Node3D = Node3D.new()
	mock_player.camera_controller.add_child(eyes)
	mock_player.camera_controller.eyes = eyes
	var cam: Camera3D = Camera3D.new()
	eyes.add_child(cam)
	mock_player.camera_controller.camera = cam

	sm = PlayerStateMachine.new()
	mock_player.add_child(sm)

	state_wall_run = StateWolfWallRun.new()
	state_wall_run.name = "WolfWallRun"
	sm.add_child(state_wall_run)

	air_state = StubTargetState.new()
	air_state.name = "Air"
	sm.add_child(air_state)

	sm.owner = mock_player
	sm._collect_states()
	state_wall_run.player = mock_player
	air_state.player = mock_player
	sm.current_state = state_wall_run


## Verifies enter() initializes tangent direction and upward boost, and exit() resets camera roll.
func test_enter_and_exit_configure_wall_run_and_reset_roll() -> void:
	state_wall_run.enter({&"wall_normal": Vector3.LEFT})

	assert_almost_eq(mock_player.velocity.y, 1.5, 0.001, "enter() must set initial upward hop.")
	assert_almost_eq(
		state_wall_run.wall_run_dir.length(), 1.0, 0.001, "wall_run_dir must be normalized."
	)
	assert_almost_eq(
		state_wall_run.wall_run_dir.dot(Vector3.LEFT),
		0.0,
		0.001,
		"wall_run_dir must be orthogonal to wall_normal."
	)

	mock_player.camera_controller.eyes.rotation.z = 0.25
	state_wall_run.exit()
	assert_almost_eq(
		mock_player.camera_controller.eyes.rotation.z,
		0.0,
		0.001,
		"exit() must reset camera eyes roll to zero."
	)


## Verifies physics_update applies wall run speed, camera roll, and transitions to Air on timeout.
func test_physics_update_runs_along_wall_and_times_out_to_air() -> void:
	state_wall_run.enter({&"wall_normal": Vector3.LEFT})

	state_wall_run.physics_update(0.05)
	assert_gt(state_wall_run.wall_run_timer, 0.0, "wall_run_timer must advance.")
	assert_ne(
		mock_player.camera_controller.eyes.rotation.z, 0.0, "Camera roll must tilt during wall run."
	)
	assert_false(air_state.entered, "Should stay in WolfWallRun before timeout/grace expiry.")

	state_wall_run.physics_update(StateWolfWallRun.MAX_WALL_RUN_TIME)
	assert_true(air_state.entered, "Exceeding MAX_WALL_RUN_TIME must transition to Air.")
	assert_eq(sm.get_current_state(), air_state)


## Verifies running off climb surface edge transitions to Air with wall_coyote payload.
func test_physics_update_surface_edge_transitions_to_air_with_coyote() -> void:
	var surface: StubWallSurface = StubWallSurface.new()
	add_child_autofree(surface)
	surface.character_on_surface = false

	state_wall_run.enter({&"wall_normal": Vector3.LEFT, &"climb_surface": surface})
	state_wall_run.physics_update(0.016)

	assert_true(air_state.entered, "Running off surface edge must transition to Air.")
	assert_true(
		air_state.last_msg.get(&"wall_coyote", false), "Edge exit must pass wall_coyote=true."
	)


## Verifies _perform_wall_jump launches diagonally away from wall into Air with wall_jump_launch.
func test_perform_wall_jump_launches_to_air() -> void:
	state_wall_run.enter({&"wall_normal": Vector3.LEFT})
	state_wall_run._perform_wall_jump(mock_player)

	assert_almost_eq(
		mock_player.velocity.y, 7.5, 0.001, "Wall jump must set vertical velocity 7.5."
	)
	assert_true(air_state.entered, "Wall jump must transition to Air.")
	assert_true(
		air_state.last_msg.get(&"wall_jump_launch", false),
		"Wall jump payload must include wall_jump_launch=true."
	)
