@tool
## Behavioral unit tests for [StateRope] payload fallback, chain/swing physics, and dismount.
class_name TestStateRope
extends GutTest

## The rope state under test.
var state_rope: StateRope = null
## Mock player character.
var mock_player: MockPlayer = null
## State machine managing transitions.
var sm: PlayerStateMachine = null
## Target air state for fallback and dismount verification.
var air_state: StubAirState = null


## Minimal air state tracking enter() invocations.
class StubAirState:
	extends PlayerState

	## Whether enter() was called.
	var entered: bool = false

	func enter(_msg: Dictionary = {}) -> void:
		entered = true


## Lightweight [ClimbRope3D] subclass bypassing scene-only mesh assertions in unit tests.
class StubClimbRope:
	extends ClimbRope3D

	func _ready() -> void:
		set_physics_process(false)
		set_process(false)


## Sets up player, state machine, and [StateRope] before each test.
func before_each() -> void:
	mock_player = MockPlayer.new()
	add_child_autofree(mock_player)

	sm = PlayerStateMachine.new()
	mock_player.add_child(sm)

	state_rope = StateRope.new()
	state_rope.name = "Rope"
	sm.add_child(state_rope)

	air_state = StubAirState.new()
	air_state.name = "Air"
	sm.add_child(air_state)

	sm.owner = mock_player
	sm._collect_states()
	state_rope.player = mock_player
	air_state.player = mock_player


## Verifies missing rope payload in enter() triggers queued re-entrant fallback to Air.
func test_enter_missing_rope_transitions_to_air() -> void:
	var idle_state: StubAirState = StubAirState.new()
	idle_state.name = "Idle"
	sm.add_child(idle_state)
	sm._collect_states()
	sm.current_state = idle_state

	var transitions: Array[Array] = []
	sm.state_changed.connect(
		func(old_s: State, new_s: State) -> void: transitions.append([old_s, new_s])
	)

	sm.transition_to(&"Rope", {})
	assert_true(air_state.entered, "Missing rope payload must trigger fallback to Air.")
	assert_eq(sm.get_current_state(), air_state, "State machine must settle in Air.")
	assert_eq(transitions.size(), 2, "Queued fallback must emit two ordered signals.")
	assert_eq(transitions[0][1], state_rope)
	assert_eq(transitions[1][0], state_rope)
	assert_eq(transitions[1][1], air_state)


## Verifies chain-mode enter(), physics_update(), and exit() release lifecycle.
func test_chain_mode_physics_update_and_exit() -> void:
	var rope: StubClimbRope = StubClimbRope.new()
	rope.mode = ClimbRope3D.Mode.CHAIN
	rope.length = 6.0
	add_child_autofree(rope)
	rope.global_position = Vector3(0.0, 10.0, 0.0)

	mock_player.global_position = Vector3(1.0, 6.0, 0.0)
	mock_player.velocity = Vector3(3.0, -4.0, 2.0)
	sm.current_state = state_rope

	state_rope.enter({StateRope.KEY_ROPE: rope, StateRope.KEY_GRAB_DISTANCE: 2.5})
	assert_eq(mock_player.velocity, Vector3.ZERO, "Chain mount must zero velocity.")

	var start_dist_from_axis: float = (
		Vector2(
			mock_player.global_position.x - rope.global_position.x,
			mock_player.global_position.z - rope.global_position.z
		)
		. length()
	)
	state_rope.physics_update(0.1)
	var after_dist_from_axis: float = (
		Vector2(
			mock_player.global_position.x - rope.global_position.x,
			mock_player.global_position.z - rope.global_position.z
		)
		. length()
	)

	assert_lt(
		after_dist_from_axis,
		start_dist_from_axis,
		"Chain physics_update must pull player toward chain standoff radius."
	)
	assert_false(air_state.entered, "Valid chain mount must remain in Rope state.")

	state_rope.exit()
	assert_gt(rope._cooldown_remaining, 0.0, "exit() must apply regrab cooldown on rope.")


## Verifies dead player during physics_update immediately transitions to Air.
func test_physics_update_transitions_to_air_when_player_dies() -> void:
	var rope: StubClimbRope = StubClimbRope.new()
	rope.mode = ClimbRope3D.Mode.SWING
	rope.length = 6.0
	add_child_autofree(rope)
	rope.global_position = Vector3(0.0, 10.0, 0.0)

	mock_player.global_position = Vector3(0.5, 6.0, 0.0)
	sm.current_state = state_rope
	state_rope.enter({StateRope.KEY_ROPE: rope})

	state_rope.physics_update(0.05)
	assert_false(air_state.entered, "Alive player on valid swing rope stays mounted.")

	mock_player.is_dead = true
	state_rope.physics_update(0.05)
	assert_true(air_state.entered, "Dead player must transition immediately to Air.")
	assert_eq(sm.get_current_state(), air_state)
