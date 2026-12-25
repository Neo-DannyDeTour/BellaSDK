## Unit tests verifying state machine transitions, initialization, and error guards.
class_name TestPlayerStateMachine
extends GutTest

## The [PlayerStateMachine] instance under test.
var sm: PlayerStateMachine = null
## Mock [CharacterBody3D] player node reference.
var mock_player: CharacterBody3D = null
## Primary mock state reference.
var state1: MockState = null
## Secondary mock state reference.
var state2: MockState = null


## Mock state implementation tracking lifecycle calls for testing.
class MockState:
	extends PlayerState

	## Tracks if the state is active.
	var is_active: bool = false
	## Tracks if enter was executed.
	var enter_called: bool = false
	## Tracks if exit was executed.
	var exit_called: bool = false

	## Enters the mock state.
	## [param _msg] Optional parameters passed to state.
	func enter(_msg: Dictionary = {}) -> void:
		print("TestPlayerStateMachine: MockState enter() called. State: ", name)
		is_active = true
		enter_called = true

	## Exits the mock state.
	func exit() -> void:
		print("TestPlayerStateMachine: MockState exit() called. State: ", name)
		is_active = false
		exit_called = true


## Sets up mock hierarchy and states before each test run.
func before_each() -> void:
	print("TestPlayerStateMachine: before_each() setup started.")
	sm = PlayerStateMachine.new()
	mock_player = CharacterBody3D.new()

	state1 = MockState.new()
	state1.name = "State1"

	state2 = MockState.new()
	state2.name = "State2"

	var parent: Node = Node.new()
	parent.add_child(mock_player)
	mock_player.add_child(sm)
	sm.add_child(state1)
	sm.add_child(state2)

	sm.initial_state = state1
	sm.owner = mock_player
	sm.set("_states", {"State1": state1, "State2": state2})
	sm.current_state = state1

	state1.state_machine = sm
	state1.player = mock_player
	state2.state_machine = sm
	state2.player = mock_player

	add_child_autoqfree(parent)


## Verifies initial state assignment and dependency injection.
func test_initialization() -> void:
	print("TestPlayerStateMachine: test_initialization() called.")
	assert_not_null(sm.current_state, "State should be initialized to State1")
	assert_eq(sm.current_state.name, "State1")
	var current_player_state: PlayerState = sm.current_state as PlayerState
	assert_not_null(current_player_state, "Current state must be a PlayerState subtype.")
	if is_instance_valid(current_player_state):
		assert_eq(current_player_state.player, mock_player, "Player dependency should be injected.")
		assert_eq(
			current_player_state.state_machine, sm, "StateMachine dependency should be injected."
		)


## Verifies successful transition between valid states.
func test_transition_to_valid_state() -> void:
	print("TestPlayerStateMachine: test_transition_to_valid_state() called.")
	watch_signals(sm)

	state1.enter()

	sm.transition_to("State2")

	assert_true(state1.exit_called, "State1 exit() should have been called.")
	assert_false(state1.is_active, "State1 should not be active.")
	assert_true(state2.enter_called, "State2 enter() should have been called.")
	assert_true(state2.is_active, "State2 should be active.")
	assert_eq(sm.current_state, state2, "Current state should now be State2.")
	assert_signal_emitted_with_parameters(sm, "state_changed", [state1, state2])


## Verifies invalid state transitions abort cleanly and log a warning.
func test_transition_to_invalid_state() -> void:
	print("TestPlayerStateMachine: test_transition_to_invalid_state() called.")
	watch_signals(sm)

	state1.enter()

	sm.transition_to("State3")

	assert_push_warning_count(1, "Expected a push_warning for an invalid state transition.")
	assert_false(state1.exit_called, "State1 exit() should not be called if transition fails.")
	assert_eq(sm.current_state, state1, "Current state should remain State1.")
	assert_signal_not_emitted(sm, "state_changed")


## Mock player state redirecting to another state immediately inside enter().
class RedirectingPlayerState:
	extends PlayerState

	## Target state name redirected to inside enter().
	var redirect_target: StringName = &""
	## Number of times exit() was invoked.
	var exit_count: int = 0

	func enter(_msg: Dictionary = {}) -> void:
		if redirect_target != &"" and is_instance_valid(state_machine):
			state_machine.transition_to(redirect_target)

	func exit() -> void:
		exit_count += 1


## Verifies nested transition_to() inside enter() emits state_changed once per step in order.
func test_reentrant_enter_fallback_emits_ordered_signals() -> void:
	var mount_state: RedirectingPlayerState = RedirectingPlayerState.new()
	mount_state.name = "Mount"
	mount_state.redirect_target = &"Air"
	mount_state.state_machine = sm
	mount_state.player = mock_player

	var air_state: MockState = MockState.new()
	air_state.name = "Air"
	air_state.state_machine = sm
	air_state.player = mock_player

	sm.add_child(mount_state)
	sm.add_child(air_state)
	sm._collect_states()
	sm.current_state = state1

	var transitions: Array[Array] = []
	sm.state_changed.connect(
		func(old_s: State, new_s: State) -> void: transitions.append([old_s, new_s])
	)

	var ok: bool = sm.transition_to(&"Mount")
	assert_true(ok, "Transition to Mount should succeed.")
	assert_eq(sm.current_state, air_state, "Queued fallback must settle in Air.")
	assert_eq(mount_state.exit_count, 1, "Mount.exit() must run before Air.enter().")
	assert_true(air_state.enter_called, "Air.enter() must be invoked.")
	assert_eq(transitions.size(), 2, "state_changed must emit once per completed step.")
	assert_eq(transitions[0][0], state1, "First step old_state must be State1.")
	assert_eq(transitions[0][1], mount_state, "First step new_state must be Mount.")
	assert_eq(transitions[1][0], mount_state, "Second step old_state must be Mount.")
	assert_eq(transitions[1][1], air_state, "Second step new_state must be Air.")


## Verifies infinite re-entrant loop on PlayerStateMachine halts with warning at depth cap.
func test_reentrant_cycle_halts_with_warning() -> void:
	sm.max_transition_depth = 3
	var loop_a: RedirectingPlayerState = RedirectingPlayerState.new()
	loop_a.name = "LoopA"
	loop_a.redirect_target = &"LoopB"
	var loop_b: RedirectingPlayerState = RedirectingPlayerState.new()
	loop_b.name = "LoopB"
	loop_b.redirect_target = &"LoopA"

	sm.add_child(loop_a)
	sm.add_child(loop_b)
	sm._collect_states()
	sm.current_state = state1

	sm.transition_to(&"LoopA")
	assert_push_warning_count(1, "Infinite cycle must log a depth-limit warning.")
