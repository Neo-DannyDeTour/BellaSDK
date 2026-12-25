## Unit tests verifying StateMachine state transitions, registration, and frame updates.
class_name TestStateMachine
extends GutTest

## The [StateMachine] under test.
var state_machine: StateMachine = null


## A simple dummy state for test tracking.
class DummyState:
	extends State

	## Tracks if enter() was called.
	var enter_called: bool = false
	## Tracks if exit() was called.
	var exit_called: bool = false
	## Tracks if update() was called.
	var update_called: bool = false
	## Tracks if physics_update() was called.
	var physics_update_called: bool = false
	## Tracks if handle_input() was called.
	var input_handled: bool = false

	func enter(_message: Dictionary = {}) -> void:
		print("TestStateMachine: DummyState enter.")
		enter_called = true

	func exit() -> void:
		print("TestStateMachine: DummyState exit.")
		exit_called = true

	func update(_delta: float) -> void:
		update_called = true

	func physics_update(_delta: float) -> void:
		physics_update_called = true

	func handle_input(_event: InputEvent) -> void:
		input_handled = true

	func emit_transition(target: StringName, msg: Dictionary = {}) -> void:
		transition_requested.emit(target, msg)


## Sets up environment before each test.
func before_each() -> void:
	print("TestStateMachine: Setup test environment.")
	state_machine = StateMachine.new()
	state_machine.name = "TestStateMachine"
	add_child_autofree(state_machine)


## Verifies _ready initializes using the explicit initial_state.
func test_initialization_with_initial_state() -> void:
	print("TestStateMachine: Testing initialization with initial_state.")
	var state1: DummyState = DummyState.new()
	state1.name = "State1"
	var state2: DummyState = DummyState.new()
	state2.name = "State2"

	state_machine.add_child(state1)
	state_machine.add_child(state2)
	state_machine.initial_state = state2

	state_machine._ready()

	assert_eq(
		state_machine.get_current_state(), state2, "Should initialize into State2 as initial_state."
	)
	assert_true(state2.enter_called, "State2 enter() should be called.")


## Verifies fallback to first state when initial_state is not explicitly set.
func test_initialization_fallback() -> void:
	print("TestStateMachine: Testing initialization fallback.")
	var state1: DummyState = DummyState.new()
	state1.name = "State1"
	state_machine.add_child(state1)

	state_machine._ready()

	assert_eq(state_machine.get_current_state(), state1, "Should fallback to first child state.")
	assert_true(state1.enter_called, "State1 enter() should be called on fallback.")


## Verifies lifecycle update forwarding to the active state.
func test_state_lifecycle_updates() -> void:
	print("TestStateMachine: Testing process update forwarding.")
	var state: DummyState = DummyState.new()
	state.name = "ActiveState"
	state_machine.add_child(state)
	state_machine._ready()

	state_machine._process(0.1)
	assert_true(state.update_called, "Should forward _process to current_state.")

	state_machine._physics_process(0.1)
	assert_true(state.physics_update_called, "Should forward _physics_process to current_state.")

	var event: InputEventKey = InputEventKey.new()
	state_machine._unhandled_input(event)
	assert_true(state.input_handled, "Should forward _unhandled_input to current_state.")


## Verifies successful state transitions via change_state.
func test_change_state_success() -> void:
	print("TestStateMachine: Testing successful state change.")
	var state_a: DummyState = DummyState.new()
	state_a.name = "StateA"
	var state_b: DummyState = DummyState.new()
	state_b.name = "StateB"

	state_machine.add_child(state_a)
	state_machine.add_child(state_b)
	state_machine._ready()

	watch_signals(state_machine)
	var success: bool = state_machine.change_state("StateB")

	assert_true(success, "change_state should return true on success.")
	assert_true(state_a.exit_called, "Old state exit() should be called.")
	assert_true(state_b.enter_called, "New state enter() should be called.")
	assert_eq(
		state_machine.get_current_state(), state_b, "Current state should be updated to StateB."
	)
	assert_signal_emitted(state_machine, "state_changed", "state_changed signal should emit.")


## Verifies transitions are blocked when locked.
func test_change_state_locked() -> void:
	print("TestStateMachine: Testing locked state transition.")
	var state_a: DummyState = DummyState.new()
	state_a.name = "StateA"
	var state_b: DummyState = DummyState.new()
	state_b.name = "StateB"

	state_machine.add_child(state_a)
	state_machine.add_child(state_b)
	state_machine._ready()

	state_machine.is_locked = true
	var success: bool = state_machine.change_state("StateB")

	assert_false(success, "change_state should fail when locked.")
	assert_false(state_b.enter_called, "StateB should not be entered.")
	assert_eq(state_machine.get_current_state(), state_a, "Current state should remain StateA.")


## Verifies missing state transitions fail gracefully.
func test_change_state_not_found() -> void:
	print("TestStateMachine: Testing missing state transition.")
	var state_a: DummyState = DummyState.new()
	state_a.name = "StateA"

	state_machine.add_child(state_a)
	state_machine._ready()

	var success: bool = state_machine.change_state("NonExistentState")
	assert_false(success, "Transition to missing state should fail.")


## Verifies transition_requested signal binding triggers state change.
func test_transition_requested_signal() -> void:
	print("TestStateMachine: Testing transition_requested signal binding.")
	var state_a: DummyState = DummyState.new()
	state_a.name = "StateA"
	var state_b: DummyState = DummyState.new()
	state_b.name = "StateB"

	state_machine.add_child(state_a)
	state_machine.add_child(state_b)
	state_machine._ready()

	state_a.emit_transition("StateB")
	assert_eq(
		state_machine.get_current_state(),
		state_b,
		"Emitting transition_requested should change state."
	)


## State that triggers a nested transition during enter() or exit().
class ReentrantState:
	extends DummyState

	## Optional target state name triggered during enter().
	var enter_redirect_target: StringName = &""
	## Optional payload passed on enter() redirect.
	var enter_redirect_message: Dictionary = {}
	## Optional target state name triggered during exit().
	var exit_redirect_target: StringName = &""
	## Tracks number of times enter() was called.
	var enter_count: int = 0
	## Tracks number of times exit() was called.
	var exit_count: int = 0
	## Last message dictionary received by enter().
	var last_message: Dictionary = {}

	func enter(message: Dictionary = {}) -> void:
		super.enter(message)
		enter_count += 1
		last_message = message
		if enter_redirect_target != &"" and is_instance_valid(state_machine):
			state_machine.transition_to(enter_redirect_target, enter_redirect_message)

	func exit() -> void:
		super.exit()
		exit_count += 1
		if exit_redirect_target != &"" and is_instance_valid(state_machine):
			state_machine.transition_to(exit_redirect_target)


## Verifies nested transition_to() inside enter() queues FIFO and emits non-stale signals in order.
func test_reentrant_transition_from_enter_emits_ordered_signals() -> void:
	var state_a: ReentrantState = ReentrantState.new()
	state_a.name = "StateA"
	var state_b: ReentrantState = ReentrantState.new()
	state_b.name = "StateB"
	state_b.enter_redirect_target = &"StateC"
	state_b.enter_redirect_message = {&"reason": &"fallback"}
	var state_c: ReentrantState = ReentrantState.new()
	state_c.name = "StateC"

	state_machine.add_child(state_a)
	state_machine.add_child(state_b)
	state_machine.add_child(state_c)
	state_machine.initial_state = state_a
	state_machine._ready()

	var recorded: Array[Array] = []
	state_machine.state_changed.connect(
		func(old_s: State, new_s: State) -> void: recorded.append([old_s, new_s])
	)

	var ok: bool = state_machine.change_state(&"StateB")
	assert_true(ok, "Outer transition to StateB should succeed.")
	assert_eq(state_machine.get_current_state(), state_c, "Machine must settle in StateC.")
	assert_eq(state_b.exit_count, 1, "StateB.exit() must run before entering StateC.")
	assert_eq(state_c.enter_count, 1, "StateC.enter() must run once.")
	assert_eq(state_c.last_message.get(&"reason"), &"fallback", "Queued payload must be preserved.")
	assert_eq(recorded.size(), 2, "state_changed must emit once per completed transition step.")
	assert_eq(recorded[0][0], state_a, "First signal old_state must be StateA.")
	assert_eq(recorded[0][1], state_b, "First signal new_state must be StateB.")
	assert_eq(recorded[1][0], state_b, "Second signal old_state must be StateB.")
	assert_eq(recorded[1][1], state_c, "Second signal new_state must be StateC.")


## Verifies nested transition_to() inside exit() drains sequentially after active step completes.
func test_reentrant_transition_from_exit_drains_fifo() -> void:
	var state_a: ReentrantState = ReentrantState.new()
	state_a.name = "StateA"
	state_a.exit_redirect_target = &"StateC"
	var state_b: ReentrantState = ReentrantState.new()
	state_b.name = "StateB"
	var state_c: ReentrantState = ReentrantState.new()
	state_c.name = "StateC"

	state_machine.add_child(state_a)
	state_machine.add_child(state_b)
	state_machine.add_child(state_c)
	state_machine.initial_state = state_a
	state_machine._ready()

	var recorded: Array[Array] = []
	state_machine.state_changed.connect(
		func(old_s: State, new_s: State) -> void: recorded.append([old_s, new_s])
	)

	var ok: bool = state_machine.change_state(&"StateB")
	assert_true(ok, "Outer transition to StateB should succeed.")
	assert_eq(state_machine.get_current_state(), state_c, "Queued exit redirect must reach StateC.")
	assert_eq(recorded.size(), 2, "Expected two sequential state_changed emissions.")
	assert_eq(recorded[0][0], state_a, "Step 1 old_state must be StateA.")
	assert_eq(recorded[0][1], state_b, "Step 1 new_state must be StateB.")
	assert_eq(recorded[1][0], state_b, "Step 2 old_state must be StateB.")
	assert_eq(recorded[1][1], state_c, "Step 2 new_state must be StateC.")


## Verifies infinite re-entrant transition loops halt at max_transition_depth with a warning.
func test_reentrant_infinite_loop_halts_at_depth_cap() -> void:
	state_machine.max_transition_depth = 4
	var state_a: ReentrantState = ReentrantState.new()
	state_a.name = "StateA"
	var state_b: ReentrantState = ReentrantState.new()
	state_b.name = "StateB"
	var state_c: DummyState = DummyState.new()
	state_c.name = "StateC"

	state_machine.add_child(state_a)
	state_machine.add_child(state_b)
	state_machine.add_child(state_c)
	state_machine.initial_state = state_c
	state_machine._ready()

	state_a.enter_redirect_target = &"StateB"
	state_b.enter_redirect_target = &"StateA"

	var emissions: Array[State] = []
	state_machine.state_changed.connect(
		func(_old_s: State, new_s: State) -> void: emissions.append(new_s)
	)

	state_machine.change_state(&"StateA")
	assert_push_warning_count(1, "Infinite cycle must emit a depth-limit warning.")
	assert_eq(
		emissions.size(),
		state_machine.max_transition_depth + 1,
		"Machine must execute initial transition plus max_transition_depth drained steps."
	)

	# Verify state machine remains usable after breaking the cycle.
	state_a.enter_redirect_target = &""
	state_b.enter_redirect_target = &""
	assert_true(
		state_machine.change_state(&"StateC"),
		"Subsequent transitions must succeed after cycle abort resets guard."
	)
	assert_eq(state_machine.get_current_state(), state_c)
