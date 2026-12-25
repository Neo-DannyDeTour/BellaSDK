## Behavioral unit tests for [StateFastRope] momentum reset, stair lock, and camera updates.
class_name TestStateFastRope
extends GutTest

## The fast-rope state under test.
var state_fast_rope: StateFastRope = null
## Mock player character.
var mock_player: MockPlayer = null


## Minimal stub stair controller tracking is_enabled mutations.
class StubStairController:
	extends StairController

	func _ready() -> void:
		set_physics_process(false)
		set_process(false)


## Minimal stub interaction scanner tracking heavy-object drops.
class StubScanner:
	extends InteractionScanner

	## Counts calls to drop_heavy_object_safely().
	var drop_count: int = 0

	func _init() -> void:
		is_heavy_lifting = true

	func _ready() -> void:
		set_physics_process(false)
		set_process(false)

	func drop_heavy_object_safely() -> void:
		drop_count += 1
		is_heavy_lifting = false


## Minimal camera controller recording update_camera() invocations.
class SpyCameraController:
	extends CameraController

	## Number of times update_camera() was called.
	var update_calls: int = 0
	## Last sprint flag passed to update_camera().
	var last_is_sprinting: bool = false
	## Last speed scalar passed to update_camera().
	var last_speed: float = 0.0

	func update_camera(
		_delta: float,
		_input_dir: Vector2,
		is_sprinting: bool,
		_is_crouching: bool,
		_is_on_floor: bool,
		current_speed: float = 0.0
	) -> void:
		update_calls += 1
		last_is_sprinting = is_sprinting
		last_speed = current_speed


## Sets up mock player and [StateFastRope] before each test.
func before_each() -> void:
	mock_player = MockPlayer.new()
	add_child_autofree(mock_player)

	state_fast_rope = StateFastRope.new()
	state_fast_rope.name = "FastRope"
	state_fast_rope.player = mock_player
	add_child_autofree(state_fast_rope)


## Verifies enter() zeroes velocity, disables stairs, drops heavy items, and exit() restores stairs.
func test_enter_and_exit_manage_momentum_stairs_and_heavy_items() -> void:
	var stair_ctrl: StubStairController = StubStairController.new()
	autofree(stair_ctrl)
	mock_player.locomotion_component.stair_controller = stair_ctrl

	var scanner: StubScanner = StubScanner.new()
	autofree(scanner)
	mock_player.interaction_component.interaction_scanner = scanner

	mock_player.velocity = Vector3(2.0, -5.0, 3.0)
	mock_player.locomotion_component.direction = Vector3(1.0, 0.0, 0.0)

	state_fast_rope.enter()
	assert_eq(mock_player.velocity, Vector3.ZERO, "enter() must zero player velocity.")
	assert_eq(
		mock_player.locomotion_component.direction,
		Vector3.ZERO,
		"enter() must zero locomotion direction."
	)
	assert_false(stair_ctrl.is_enabled, "enter() must disable stair controller.")
	assert_eq(scanner.drop_count, 1, "enter() must drop heavy lifted objects.")

	state_fast_rope.exit()
	assert_true(stair_ctrl.is_enabled, "exit() must re-enable stair controller.")


## Verifies physics_update() drives camera headbob update with sprint parameters.
func test_physics_update_updates_camera_controller() -> void:
	var spy_cam: SpyCameraController = SpyCameraController.new()
	mock_player.add_child(spy_cam)
	mock_player.camera_controller = spy_cam

	state_fast_rope.physics_update(0.016)
	assert_eq(spy_cam.update_calls, 1, "physics_update() must invoke camera update.")
	assert_true(spy_cam.last_is_sprinting, "Fast-rope camera update must simulate sprinting.")
	assert_almost_eq(spy_cam.last_speed, 20.0, 0.001, "Fast-rope camera speed must be 20.0.")
