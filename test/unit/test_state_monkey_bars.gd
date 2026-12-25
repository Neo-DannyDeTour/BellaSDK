## Behavioral unit tests for [StateMonkeyBars] payload fallback, magnetism, and dismounts.
class_name TestStateMonkeyBars
extends GutTest

## The monkey bars state under test.
var state_bars: StateMonkeyBars = null
## Mock player character.
var mock_player: MockPlayer = null
## State machine managing transitions.
var sm: PlayerStateMachine = null
## Target air state for dismount and fallback verification.
var air_state: StubAirState = null


## Minimal air state tracking enter() invocations.
class StubAirState:
	extends PlayerState

	## Whether enter() was called.
	var entered: bool = false

	func enter(_msg: Dictionary = {}) -> void:
		entered = true


## Sets up mock player, state machine, and [StateMonkeyBars] before each test.
func before_each() -> void:
	mock_player = MockPlayer.new()
	add_child_autofree(mock_player)

	sm = PlayerStateMachine.new()
	mock_player.add_child(sm)

	state_bars = StateMonkeyBars.new()
	state_bars.name = "MonkeyBars"
	sm.add_child(state_bars)

	air_state = StubAirState.new()
	air_state.name = "Air"
	sm.add_child(air_state)

	sm.owner = mock_player
	sm._collect_states()
	state_bars.player = mock_player
	air_state.player = mock_player


## Verifies missing volume_node in enter() triggers queued re-entrant fallback to Air.
func test_enter_missing_volume_transitions_to_air() -> void:
	var idle_state: StubAirState = StubAirState.new()
	idle_state.name = "Idle"
	sm.add_child(idle_state)
	sm._collect_states()
	sm.current_state = idle_state

	var transitions: Array[Array] = []
	sm.state_changed.connect(
		func(old_s: State, new_s: State) -> void: transitions.append([old_s, new_s])
	)

	sm.transition_to(&"MonkeyBars", {})
	assert_true(air_state.entered, "Missing volume_node must transition to Air.")
	assert_eq(sm.get_current_state(), air_state, "State machine must settle in Air.")
	assert_eq(transitions.size(), 2, "Queued re-entrant fallback must emit 2 ordered signals.")
	assert_eq(transitions[0][1], state_bars, "First signal must report MonkeyBars.")
	assert_eq(transitions[1][0], state_bars, "Second signal old_state must be MonkeyBars.")
	assert_eq(transitions[1][1], air_state, "Second signal new_state must be Air.")


## Verifies physics_update transitions to Air when available_monkey_bar is null.
func test_physics_update_without_available_bar_transitions_to_air() -> void:
	var vol: MonkeyBarVolume = MonkeyBarVolume.new()
	add_child_autofree(vol)
	sm.current_state = state_bars
	state_bars.enter({&"volume_node": vol})
	mock_player.environment_component.available_monkey_bar = null

	state_bars.physics_update(0.016)
	assert_true(air_state.entered, "Null available_monkey_bar must transition to Air.")
	assert_eq(sm.get_current_state(), air_state)


## Verifies physics_update applies vertical magnetism toward hang offset and exit() sets cooldown.
func test_physics_update_vertical_magnetism_and_exit_cooldown() -> void:
	var vol: MonkeyBarVolume = MonkeyBarVolume.new()
	vol.size = Vector3(4.0, 1.0, 4.0)
	add_child_autofree(vol)
	vol.global_position = Vector3(0.0, 5.0, 0.0)

	mock_player.global_position = Vector3(0.0, 1.5, 0.0)
	mock_player.environment_component.available_monkey_bar = vol
	sm.current_state = state_bars
	state_bars.enter({&"volume_node": vol})

	assert_true(
		mock_player.camera_controller.disable_sprint_fov, "enter() must disable sprint FOV scaling."
	)
	state_bars.physics_update(0.016)
	assert_gt(
		mock_player.velocity.y,
		0.0,
		"Player below hang target must receive upward magnetism velocity."
	)

	state_bars.exit()
	assert_null(state_bars.current_monkey_bar_volume, "exit() must clear active volume.")
	assert_almost_eq(
		mock_player.environment_component.monkey_bar_cooldown,
		0.5,
		0.001,
		"exit() must set monkey_bar_cooldown to 0.5."
	)
	assert_false(
		mock_player.camera_controller.disable_sprint_fov,
		"exit() must re-enable sprint FOV scaling."
	)


## Verifies excessive vertical distance from bar triggers dismount into Air.
func test_excessive_vertical_distance_dismounts_to_air() -> void:
	var vol: MonkeyBarVolume = MonkeyBarVolume.new()
	vol.size = Vector3(4.0, 1.0, 4.0)
	add_child_autofree(vol)
	vol.global_position = Vector3(0.0, 20.0, 0.0)

	mock_player.global_position = Vector3(0.0, 0.0, 0.0)
	mock_player.environment_component.available_monkey_bar = vol
	sm.current_state = state_bars
	state_bars.enter({&"volume_node": vol})

	state_bars.physics_update(0.016)
	assert_true(air_state.entered, "Exceeding 4m hang distance must dismount to Air.")
	assert_almost_eq(mock_player.velocity.y, -2.0, 0.001, "Dismount must apply -2.0 downward push.")
