## Unit tests for CombinationLock puzzle interactable.
class_name TestCombinationLock
extends GutTest

## Target combination lock instance being tested.
var _lock: CombinationLock = null


## Sets up clean CombinationLock test instance.
func before_each() -> void:
	print("TestCombinationLock: before_each() setup started.")
	_lock = CombinationLock.new()
	_lock.secret_code = "4567"
	add_child_autofree(_lock)


## Tears down test references.
func after_each() -> void:
	print("TestCombinationLock: after_each() cleanup.")
	_lock = null


## Verifies that secret code is clamped to 3 characters and converted to uppercase on ready.
func test_secret_code_formatting() -> void:
	print("TestCombinationLock: test_secret_code_formatting() called.")
	_lock.secret_code = "abc12"
	_lock._ready()
	assert_eq(_lock.secret_code, "ABC", "Secret code should be trimmed to 3 uppercase characters.")


## Verifies submitting code matching secret code emits unlocked and frees lock.
func test_code_submission_correct() -> void:
	print("TestCombinationLock: test_code_submission_correct() called.")
	_lock.secret_code = "789"
	_lock._ready()
	watch_signals(_lock)

	_lock._on_code_submitted("789")
	assert_signal_emitted(_lock, "unlocked", "Lock must emit unlocked signal on correct code.")
	assert_true(
		_lock.is_queued_for_deletion(),
		"Lock should be queued for deletion upon correct code submission."
	)


## Verifies shackle lifts and rotates open before lock frees when Model/Shackle exists.
func test_shackle_open_animation_and_signal() -> void:
	print("TestCombinationLock: test_shackle_open_animation_and_signal() called.")
	var model: Node3D = Node3D.new()
	model.name = "Model"
	var shackle: MeshInstance3D = MeshInstance3D.new()
	shackle.name = "Shackle"
	model.add_child(shackle)

	var anim_lock: CombinationLock = CombinationLock.new()
	anim_lock.secret_code = "451"
	anim_lock.add_child(model)
	add_child_autofree(anim_lock)
	watch_signals(anim_lock)

	var start_y: float = shackle.position.y
	anim_lock._on_code_submitted("451")
	assert_signal_emitted(anim_lock, "unlocked", "unlocked must emit immediately on match.")
	await wait_seconds(0.3)

	assert_true(is_instance_valid(shackle), "Shackle must still exist during open animation.")
	assert_gt(shackle.position.y, start_y + 0.03, "Shackle must lift upward on unlock.")
	assert_gt(rad_to_deg(shackle.rotation.y), 10.0, "Shackle must swing open on unlock.")

	await wait_seconds(0.3)
	assert_false(
		is_instance_valid(anim_lock), "Lock must be freed after unlock animation finishes."
	)


## Verifies camera focus detaches via top_level and produces zero world roll from angled parent.
func test_camera_focus_zero_roll_from_angle() -> void:
	print("TestCombinationLock: test_camera_focus_zero_roll_from_angle() called.")
	var parent_pivot: Node3D = Node3D.new()
	parent_pivot.rotation_degrees = Vector3(-25.0, 40.0, 0.0)
	add_child_autofree(parent_pivot)

	var cam: Camera3D = Camera3D.new()
	cam.current = true
	parent_pivot.add_child(cam)

	var vp_marker: Marker3D = Marker3D.new()
	vp_marker.position = Vector3(0.0, 0.0, 0.5)
	_lock.add_child(vp_marker)
	_lock.camera_view_point = vp_marker

	_lock._focus_camera_and_ui()
	assert_true(cam.top_level, "Camera must detach with top_level during lock focus.")
	await wait_seconds(0.45)

	assert_almost_eq(
		cam.global_rotation_degrees.z,
		0.0,
		0.5,
		"Focused camera must have zero world roll even when attached from an angle."
	)
	_lock._release_player()
	await wait_seconds(0.45)
	assert_false(cam.top_level, "Camera must restore top_level = false after release.")


## Verifies submitting incorrect code keeps lock active.
func test_code_submission_incorrect() -> void:
	print("TestCombinationLock: test_code_submission_incorrect() called.")
	_lock.secret_code = "789"
	_lock._ready()

	_lock._on_code_submitted("111")
	assert_false(
		_lock.is_queued_for_deletion(),
		"Lock should remain active when incorrect code is submitted."
	)
