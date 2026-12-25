## Behavioral unit tests for [StatePathSlide] stick anchoring, input release, and locomotion.
class_name TestStatePathSlide
extends GutTest

## The path-slide state under test.
var state_slide: StatePathSlide = null
## Mock player recording exit_path_slide() calls.
var mock_player: PathSlideMockPlayer = null
## Mock path stick recording release_player() calls.
var mock_stick: StubPathStick = null


## Mock player tracking exit_path_slide() invocations.
class PathSlideMockPlayer:
	extends MockPlayer

	## Counts calls to exit_path_slide().
	var exit_slide_calls: int = 0

	func exit_path_slide() -> void:
		exit_slide_calls += 1


## Stub [PathStick] tracking release_player() calls.
class StubPathStick:
	extends PathStick

	## Counts calls to release_player().
	var release_calls: int = 0

	func release_player() -> void:
		release_calls += 1


## Sets up player, stick, and [StatePathSlide] before each test.
func before_each() -> void:
	mock_player = PathSlideMockPlayer.new()
	add_child_autofree(mock_player)

	mock_stick = StubPathStick.new()
	add_child_autofree(mock_stick)

	state_slide = StatePathSlide.new()
	state_slide.name = "PathSlide"
	state_slide.player = mock_player
	add_child_autofree(state_slide)


## Verifies enter() suspends locomotion, physics_update() anchors, and exit() releases stick.
func test_enter_physics_update_and_exit_behavior() -> void:
	mock_stick.global_position = Vector3(3.0, 8.0, -4.0)

	state_slide.enter({&"stick": mock_stick})
	assert_eq(state_slide.active_stick, mock_stick, "enter() must cache active PathStick.")
	assert_false(
		mock_player.locomotion_component.is_active, "enter() must disable locomotion physics."
	)

	state_slide.physics_update(0.016)
	var expected_pos: Vector3 = mock_stick.global_position + state_slide.hold_offset
	assert_almost_eq(mock_player.global_position.x, expected_pos.x, 0.001)
	assert_almost_eq(mock_player.global_position.y, expected_pos.y, 0.001)
	assert_almost_eq(mock_player.global_position.z, expected_pos.z, 0.001)

	state_slide.exit()
	assert_true(
		mock_player.locomotion_component.is_active, "exit() must re-enable locomotion physics."
	)
	assert_eq(mock_stick.release_calls, 1, "exit() must release player from active stick.")
	assert_null(state_slide.active_stick, "exit() must clear active_stick.")


## Verifies pressing jump or crouch in handle_input() requests exit_path_slide() on player.
func test_handle_input_triggers_manual_release() -> void:
	state_slide.enter({&"stick": mock_stick})

	var jump_event: InputEventAction = InputEventAction.new()
	jump_event.action = &"jump"
	jump_event.pressed = true
	state_slide.handle_input(jump_event)
	assert_eq(mock_player.exit_slide_calls, 1, "Jump input must call player.exit_path_slide().")

	var crouch_event: InputEventAction = InputEventAction.new()
	crouch_event.action = &"crouch"
	crouch_event.pressed = true
	state_slide.handle_input(crouch_event)
	assert_eq(mock_player.exit_slide_calls, 2, "Crouch input must call player.exit_path_slide().")
