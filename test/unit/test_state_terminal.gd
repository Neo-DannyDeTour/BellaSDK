## Behavioral unit tests for [StateTerminal] lifecycle, horizontal lock, and downward gravity.
class_name TestStateTerminal
extends GutTest

## The terminal state under test.
var state_terminal: StateTerminal = null
## Mock player character controlled by [member state_terminal].
var mock_player: MockPlayer = null


## Sets up an isolated player and [StateTerminal] before each test.
func before_each() -> void:
	mock_player = MockPlayer.new()
	var col: CollisionShape3D = CollisionShape3D.new()
	var cap: CapsuleShape3D = CapsuleShape3D.new()
	cap.radius = 0.4
	cap.height = 1.8
	col.shape = cap
	col.position = Vector3(0.0, 0.9, 0.0)
	mock_player.add_child(col)
	add_child_autofree(mock_player)

	state_terminal = StateTerminal.new()
	state_terminal.name = "Terminal"
	state_terminal.player = mock_player
	add_child_autofree(state_terminal)


## Verifies enter() zeroes velocity, caches terminal, suspends locomotion, and exit() restores it.
func test_enter_and_exit_lifecycle() -> void:
	mock_player.velocity = Vector3(5.0, 2.0, -3.0)
	var terminal_node: Node3D = Node3D.new()
	add_child_autofree(terminal_node)

	state_terminal.enter({&"terminal": terminal_node})
	assert_eq(mock_player.velocity, Vector3.ZERO, "enter() must zero player velocity.")
	assert_eq(state_terminal.active_terminal, terminal_node, "enter() must cache terminal node.")
	assert_false(
		mock_player.locomotion_component.is_active, "enter() must disable locomotion physics."
	)

	state_terminal.exit()
	assert_null(state_terminal.active_terminal, "exit() must clear active_terminal.")
	assert_true(
		mock_player.locomotion_component.is_active, "exit() must re-enable locomotion physics."
	)


## Verifies airborne physics_update locks XZ velocity and accelerates downward monotonically.
func test_airborne_physics_update_applies_downward_gravity() -> void:
	mock_player.global_position = Vector3(0.0, 10.0, 0.0)
	state_terminal.enter()

	mock_player.velocity = Vector3(4.0, 0.0, -6.0)
	var prev_y: float = mock_player.velocity.y

	for _step: int in range(5):
		state_terminal.physics_update(0.1)
		assert_almost_eq(mock_player.velocity.x, 0.0, 0.001, "Horizontal X velocity must stay 0.")
		assert_almost_eq(mock_player.velocity.z, 0.0, 0.001, "Horizontal Z velocity must stay 0.")
		assert_lt(
			mock_player.velocity.y,
			prev_y,
			"Airborne velocity.y must decrease monotonically (downward gravity)."
		)
		prev_y = mock_player.velocity.y

	assert_lt(mock_player.velocity.y, -4.0, "After 0.5s airborne, downward velocity must be < -4.")


## Verifies grounded physics_update zeroes horizontal velocity and applies floor stick velocity.
func test_grounded_physics_update_holds_floor_contact() -> void:
	var floor_body: StaticBody3D = StaticBody3D.new()
	var floor_col: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(20.0, 1.0, 20.0)
	floor_col.shape = box
	floor_body.add_child(floor_col)
	add_child_autofree(floor_body)
	floor_body.global_position = Vector3(0.0, -0.5, 0.0)

	mock_player.global_position = Vector3(0.0, 0.02, 0.0)
	await wait_physics_frames(2)

	state_terminal.enter()
	mock_player.velocity = Vector3(0.0, -2.0, 0.0)
	mock_player.move_and_slide()
	assert_true(mock_player.is_on_floor(), "Precondition: player should be on floor.")

	mock_player.velocity = Vector3(3.0, 2.0, 3.0)
	state_terminal.physics_update(0.016)

	assert_almost_eq(mock_player.velocity.x, 0.0, 0.001, "Horizontal X velocity must be zeroed.")
	assert_almost_eq(mock_player.velocity.z, 0.0, 0.001, "Horizontal Z velocity must be zeroed.")
	assert_lte(mock_player.velocity.y, 0.0, "Grounded terminal velocity.y must not float upward.")
