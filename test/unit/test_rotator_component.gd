class_name TestRotatorComponent
extends GutTest

## The rotator component under test.
var rotator: RotatorComponent


func before_each() -> void:
	print("TestRotatorComponent: before_each() setup starting.")
	rotator = RotatorComponent.new()
	add_child_autofree(rotator)
	print("TestRotatorComponent: before_each() setup completed.")


func test_process_x_axis() -> void:
	print("TestRotatorComponent: test_process_x_axis() running.")
	rotator.axis = 0
	rotator.speed = 1.0

	var initial_rotation: Vector3 = rotator.rotation
	rotator._process(1.0)
	var final_rotation: Vector3 = rotator.rotation

	assert_ne(final_rotation.x, initial_rotation.x, "Rotation X should change.")
	assert_eq(final_rotation.y, initial_rotation.y, "Rotation Y should not change.")
	assert_eq(final_rotation.z, initial_rotation.z, "Rotation Z should not change.")


func test_process_y_axis() -> void:
	print("TestRotatorComponent: test_process_y_axis() running.")
	rotator.axis = 1
	rotator.speed = 1.0

	var initial_rotation: Vector3 = rotator.rotation
	rotator._process(1.0)
	var final_rotation: Vector3 = rotator.rotation

	assert_eq(final_rotation.x, initial_rotation.x, "Rotation X should not change.")
	assert_ne(final_rotation.y, initial_rotation.y, "Rotation Y should change.")
	assert_eq(final_rotation.z, initial_rotation.z, "Rotation Z should not change.")


func test_process_z_axis() -> void:
	print("TestRotatorComponent: test_process_z_axis() running.")
	rotator.axis = 2
	rotator.speed = 1.0

	var initial_rotation: Vector3 = rotator.rotation
	rotator._process(1.0)
	var final_rotation: Vector3 = rotator.rotation

	assert_eq(final_rotation.x, initial_rotation.x, "Rotation X should not change.")
	assert_eq(final_rotation.y, initial_rotation.y, "Rotation Y should not change.")
	assert_ne(final_rotation.z, initial_rotation.z, "Rotation Z should change.")


func test_stop_rotation_and_power_toggle() -> void:
	rotator.axis = 0
	rotator.speed = 6.5
	rotator.is_running = true
	watch_signals(rotator)

	rotator.stop_rotation(0.08)
	assert_false(rotator.is_running, "stop_rotation must set is_running to false.")
	await wait_seconds(0.15)

	assert_almost_eq(rotator.speed, 0.0, 0.01, "Rotator speed must decelerate to zero.")
	assert_false(rotator.is_processing(), "Rotator _process must disable after stopping.")
	assert_signal_emitted(rotator, &"rotation_stopped", "rotation_stopped must emit on stop.")

	rotator._on_screen_entered()
	assert_false(
		rotator.is_processing(),
		"_on_screen_entered must not resume processing while is_running is false."
	)

	rotator.power_on()
	assert_true(rotator.is_running, "power_on must restore is_running.")
	assert_almost_eq(rotator.speed, 6.5, 0.01, "power_on must restore initial speed.")

	rotator.power_off()
	assert_false(rotator.is_running, "power_off must stop rotator.")
