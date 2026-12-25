## Behavioral unit tests for [StateTube] crouch lock, velocity clamping, and stance restoration.
class_name TestStateTube
extends GutTest

## The pneumatic tube state under test.
var state_tube: StateTube = null
## Mock player character.
var mock_player: MockPlayer = null
## Standing collision shape stub.
var standing_col: CollisionShape3D = null
## Crouching collision shape stub.
var crouching_col: CollisionShape3D = null
## Head pivot stub.
var head_node: Node3D = null


## Sets up player, collision shapes, head pivot, and [StateTube] before each test.
func before_each() -> void:
	mock_player = MockPlayer.new()
	add_child_autofree(mock_player)

	standing_col = CollisionShape3D.new()
	crouching_col = CollisionShape3D.new()
	crouching_col.disabled = true
	head_node = Node3D.new()
	head_node.position.y = PlayerLocomotionComponent.STANDING_HEIGHT

	mock_player.add_child(standing_col)
	mock_player.add_child(crouching_col)
	mock_player.add_child(head_node)
	mock_player.locomotion_component.standing_collision = standing_col
	mock_player.locomotion_component.crouching_collision = crouching_col
	mock_player.locomotion_component.head = head_node

	state_tube = StateTube.new()
	state_tube.name = "Tube"
	state_tube.player = mock_player
	add_child_autofree(state_tube)


## Verifies enter() forces crouch, physics_update() zeroes velocity, and exit() restores stance.
func test_enter_physics_update_and_exit_restore_standing_stance() -> void:
	var tube_node: Node3D = Node3D.new()
	add_child_autofree(tube_node)

	mock_player.locomotion_component.crouching = false
	state_tube.enter({&"tube": tube_node})

	assert_eq(state_tube.active_tube, tube_node, "enter() must cache active_tube.")
	assert_true(mock_player.locomotion_component.crouching, "enter() must force crouch stance.")
	assert_true(standing_col.disabled, "Standing collision must be disabled inside tube.")
	assert_false(crouching_col.disabled, "Crouching collision must be enabled inside tube.")
	assert_almost_eq(
		head_node.position.y,
		PlayerLocomotionComponent.CROUCHING_HEIGHT,
		0.001,
		"Head height must drop to CROUCHING_HEIGHT."
	)
	assert_false(
		mock_player.locomotion_component.is_active, "enter() must suspend locomotion physics."
	)

	mock_player.velocity = Vector3(5.0, -3.0, 2.0)
	state_tube.physics_update(0.016)
	assert_eq(mock_player.velocity, Vector3.ZERO, "physics_update() must lock velocity to zero.")

	state_tube.exit()
	assert_null(state_tube.active_tube, "exit() must clear active_tube.")
	assert_false(mock_player.locomotion_component.crouching, "exit() must restore standing stance.")
	assert_false(standing_col.disabled, "Standing collision must be re-enabled on exit.")
	assert_true(crouching_col.disabled, "Crouching collision must be disabled on exit.")
	assert_almost_eq(
		head_node.position.y,
		PlayerLocomotionComponent.STANDING_HEIGHT,
		0.001,
		"Head height must return to STANDING_HEIGHT."
	)
	assert_true(
		mock_player.locomotion_component.is_active, "exit() must re-enable locomotion physics."
	)


## Verifies exit() preserves crouched stance if the player entered the tube while already crouching.
func test_exit_preserves_prior_crouched_stance() -> void:
	mock_player.locomotion_component.crouching = true
	standing_col.disabled = true
	crouching_col.disabled = false

	state_tube.enter({})
	state_tube.exit()

	assert_true(
		mock_player.locomotion_component.crouching,
		"exit() must keep crouching true if player was crouched prior to entry."
	)
	assert_true(standing_col.disabled)
	assert_false(crouching_col.disabled)
	assert_almost_eq(head_node.position.y, PlayerLocomotionComponent.CROUCHING_HEIGHT, 0.001)
