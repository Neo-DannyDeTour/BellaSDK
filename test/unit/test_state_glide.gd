## Behavioral unit tests for [StateGlide] aerodynamics, enter/exit cleanup, and floor transition.
class_name TestStateGlide
extends GutTest

## The glide state under test.
var state_glide: StateGlide = null
## Mock player tracking glider visibility toggles.
var mock_player: GliderMockPlayer = null
## State machine coordinating glide transitions.
var sm: PlayerStateMachine = null
## Target ground state for landing verification.
var ground_state: StubTargetState = null
## Target air state for cancel verification.
var air_state: StubTargetState = null


## Mock player tracking glider visibility toggles.
class GliderMockPlayer:
	extends MockPlayer

	## Tracks last glider visibility toggle.
	var glider_visible: bool = false

	func set_glider_visible(visible_flag: bool) -> void:
		glider_visible = visible_flag


## Minimal target state tracking enter() invocations.
class StubTargetState:
	extends PlayerState

	## Whether enter() was called.
	var entered: bool = false

	func enter(_msg: Dictionary = {}) -> void:
		entered = true


## Sets up player, state machine, and [StateGlide] before each test.
func before_each() -> void:
	mock_player = GliderMockPlayer.new()
	var col: CollisionShape3D = CollisionShape3D.new()
	var cap: CapsuleShape3D = CapsuleShape3D.new()
	cap.radius = 0.4
	cap.height = 1.8
	col.shape = cap
	col.position = Vector3(0.0, 0.9, 0.0)
	mock_player.add_child(col)
	add_child_autofree(mock_player)

	sm = PlayerStateMachine.new()
	mock_player.add_child(sm)

	state_glide = StateGlide.new()
	state_glide.name = "Glide"
	sm.add_child(state_glide)

	ground_state = StubTargetState.new()
	ground_state.name = "Ground"
	sm.add_child(ground_state)

	air_state = StubTargetState.new()
	air_state.name = "Air"
	sm.add_child(air_state)

	sm.owner = mock_player
	sm._collect_states()
	state_glide.player = mock_player
	ground_state.player = mock_player
	air_state.player = mock_player
	sm.current_state = state_glide


## Verifies enter() deploys glider and locks heavy lifting, and exit() stows and resets state.
func test_enter_and_exit_toggle_glider_and_heavy_lifting() -> void:
	state_glide.enter()
	assert_true(mock_player.glider_visible, "enter() must make glider visible.")
	assert_true(
		mock_player.interaction_component.is_heavy_lifting,
		"enter() must lock heavy lifting during glide."
	)

	state_glide.exit()
	assert_false(mock_player.glider_visible, "exit() must stow glider visuals.")
	assert_false(
		mock_player.interaction_component.is_heavy_lifting, "exit() must unlock heavy lifting."
	)


## Verifies airborne physics_update caps fall speed at -max_fall_speed and accelerates forward.
func test_physics_update_applies_glide_descent_and_forward_velocity() -> void:
	mock_player.global_position = Vector3(0.0, 20.0, 0.0)
	mock_player.velocity = Vector3(0.0, -10.0, 0.0)
	state_glide.enter()

	state_glide.physics_update(0.2)
	assert_gt(
		mock_player.velocity.y,
		-10.0,
		"Glide descent must decelerate fast fall toward -max_fall_speed."
	)
	assert_lt(mock_player.velocity.z, 0.0, "Glide must accelerate along forward (-Z) direction.")
	assert_eq(sm.get_current_state(), state_glide, "Airborne glide must stay in Glide state.")


## Verifies touching floor during physics_update transitions from Glide to Ground.
func test_physics_update_transitions_to_ground_on_floor_contact() -> void:
	var floor_body: StaticBody3D = StaticBody3D.new()
	var floor_col: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(20.0, 1.0, 20.0)
	floor_col.shape = box
	floor_body.add_child(floor_col)
	add_child_autofree(floor_body)
	floor_body.global_position = Vector3(0.0, -0.5, 0.0)

	mock_player.global_position = Vector3(0.0, 0.02, 0.0)
	mock_player.velocity = Vector3(0.0, -2.5, 0.0)
	await wait_physics_frames(2)

	state_glide.enter()
	state_glide.physics_update(0.05)
	assert_true(ground_state.entered, "Floor contact during glide must transition to Ground.")
	assert_eq(sm.get_current_state(), ground_state, "Current state must become Ground.")
