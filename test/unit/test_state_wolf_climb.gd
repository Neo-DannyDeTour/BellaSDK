@tool
## Behavioral unit tests for [StateWolfClimb] wall clinging, grace timeout, and dismount jump.
class_name TestStateWolfClimb
extends GutTest

## The wolf climb state under test.
var state_climb: StateWolfClimb = null
## Mock player character.
var mock_player: MockPlayer = null
## State machine coordinating climb transitions.
var sm: PlayerStateMachine = null
## Target air state for dismount verification.
var air_state: StubTargetState = null
## Target ground state for floor exit verification.
var ground_state: StubTargetState = null


## Minimal target state recording enter() invocations and payload.
class StubTargetState:
	extends PlayerState

	## Whether enter() was called.
	var entered: bool = false
	## Last transition payload received.
	var last_msg: Dictionary = {}

	func enter(msg: Dictionary = {}) -> void:
		entered = true
		last_msg = msg.duplicate()


## Stub climbable surface with controllable bounds check and cooldown tracking.
class StubClimbSurface:
	extends WolfClimbSurface

	## Controls return value of is_character_on_surface().
	var character_on_surface: bool = true
	## Counts calls to set_dismount_cooldown().
	var cooldown_calls: int = 0

	func is_character_on_surface(_body: Node3D) -> bool:
		return character_on_surface

	func set_dismount_cooldown(_body: Node3D, _duration_ms: int = 500) -> void:
		cooldown_calls += 1


## Sets up player, state machine, and [StateWolfClimb] before each test.
func before_each() -> void:
	mock_player = MockPlayer.new()
	add_child_autofree(mock_player)

	sm = PlayerStateMachine.new()
	mock_player.add_child(sm)

	state_climb = StateWolfClimb.new()
	state_climb.name = "WolfClimb"
	sm.add_child(state_climb)

	air_state = StubTargetState.new()
	air_state.name = "Air"
	sm.add_child(air_state)

	ground_state = StubTargetState.new()
	ground_state.name = "Ground"
	sm.add_child(ground_state)

	sm.owner = mock_player
	sm._collect_states()
	state_climb.player = mock_player
	air_state.player = mock_player
	ground_state.player = mock_player
	sm.current_state = state_climb


## Verifies enter() caches wall normal, hang mode, and zeroes velocity.
func test_enter_initializes_wall_normal_hang_and_velocity() -> void:
	mock_player.velocity = Vector3(3.0, 4.0, 5.0)
	state_climb.enter({&"wall_normal": Vector3.BACK, &"hang_mode": true})

	assert_eq(state_climb.wall_normal, Vector3.BACK, "wall_normal must match payload.")
	assert_true(state_climb.is_hanging, "hang_mode payload must set is_hanging.")
	assert_eq(mock_player.velocity, Vector3.ZERO, "enter() must zero player velocity.")


## Verifies leaving climb surface bounds transitions to Air and sets dismount cooldown.
func test_physics_update_exits_to_air_when_past_surface_bounds() -> void:
	var surface: StubClimbSurface = StubClimbSurface.new()
	add_child_autofree(surface)
	surface.character_on_surface = false

	state_climb.enter({&"wall_normal": Vector3.BACK, &"climb_surface": surface})
	state_climb.physics_update(0.016)

	assert_eq(surface.cooldown_calls, 1, "Leaving surface bounds must apply dismount cooldown.")
	assert_true(air_state.entered, "Leaving surface bounds must transition to Air.")
	assert_eq(sm.get_current_state(), air_state)


## Verifies physics_update applies inward wall cling velocity and falls to Air after grace period.
func test_physics_update_wall_cling_and_grace_timeout_to_air() -> void:
	state_climb.enter({&"wall_normal": Vector3.BACK, &"hang_mode": true})

	state_climb.physics_update(0.05)
	assert_lt(mock_player.velocity.z, 0.0, "Wall cling must push player inward along -wall_normal.")
	assert_false(air_state.entered, "Within wall-lost grace window, player remains in WolfClimb.")

	state_climb.physics_update(0.3)
	assert_true(air_state.entered, "Exceeding wall-lost grace window must transition to Air.")


## Verifies _perform_dismount_jump launches player away from wall into Air with jump flag.
func test_perform_dismount_jump_transitions_to_air_with_impulse() -> void:
	state_climb.enter({&"wall_normal": Vector3.RIGHT})
	state_climb._perform_dismount_jump(mock_player)

	assert_almost_eq(mock_player.velocity.x, 6.5, 0.001, "Dismount jump pushes along wall_normal.")
	assert_almost_eq(mock_player.velocity.y, 5.0, 0.001, "Dismount jump adds upward velocity.")
	assert_true(air_state.entered, "Dismount jump must transition to Air.")
	assert_true(air_state.last_msg.get(&"jump", false), "Air payload must include jump=true.")
