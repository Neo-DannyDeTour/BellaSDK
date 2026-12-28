class_name TestSystemMenuController
extends GutTest

## The system menu controller under test.
var controller: Node

## A mock camera used for testing fullbright mode.
var mock_camera: Camera3D

## A mock player body used for testing noclip.
var mock_player: CharacterBody3D


func before_each() -> void:
	print("TestSystemMenuController: before_each() setup starting.")
	var script: Script = load("res://player/system_menu_controller.gd")
	controller = Node.new()
	controller.set_script(script)
	controller.set("menu_scene", null)

	mock_camera = Camera3D.new()
	var initial_env: Environment = Environment.new()
	mock_camera.environment = initial_env
	controller.set("camera", mock_camera)

	mock_player = CharacterBody3D.new()
	controller.set("player_body", mock_player)

	add_child_autofree(mock_camera)
	add_child_autofree(mock_player)

	# Setting process mode manually to bypass an implicit _ready call when added to tree
	controller.process_mode = Node.PROCESS_MODE_ALWAYS
	controller.call("_setup_fullbright_environment")

	add_child_autofree(controller)
	print("TestSystemMenuController: before_each() setup completed.")


func test_toggle_pause() -> void:
	print("TestSystemMenuController: test_toggle_pause() running.")
	var initial_pause: bool = controller.get("is_paused")
	assert_false(initial_pause, "Controller should start unpaused.")

	controller.call("toggle_pause")
	var paused_state: bool = controller.get("is_paused")
	assert_true(paused_state, "Controller should be paused after toggle_pause().")
	assert_true(get_tree().paused, "Scene tree should be paused.")

	controller.call("toggle_pause")
	var unpaused_state: bool = controller.get("is_paused")
	assert_false(unpaused_state, "Controller should be unpaused after second toggle.")
	assert_false(get_tree().paused, "Scene tree should be unpaused.")


func test_toggle_noclip() -> void:
	print("TestSystemMenuController: test_toggle_noclip() running.")
	controller.set("is_debug_allowed", true)

	var initial_flying: bool = controller.get("flying")
	assert_false(initial_flying, "Controller should start not flying.")

	controller.call("toggle_noclip")
	var flying_state: bool = controller.get("flying")
	assert_true(flying_state, "Controller should be flying after toggle_noclip().")

	controller.call("toggle_noclip")
	var not_flying_state: bool = controller.get("flying")
	assert_false(not_flying_state, "Controller should not be flying after second toggle.")


func test_fullbright_toggled() -> void:
	print("TestSystemMenuController: test_fullbright_toggled() running.")
	var initial_env: Environment = mock_camera.environment

	controller.call("_on_fullbright_toggled", true)
	var env_after_true: Environment = mock_camera.environment
	assert_ne(
		env_after_true,
		initial_env,
		"Camera environment should change after fullbright toggled true."
	)
	assert_eq(
		env_after_true,
		controller.get("fullbright_env"),
		"Camera environment should be fullbright_env."
	)

	controller.call("_on_fullbright_toggled", false)
	var env_after_false: Environment = mock_camera.environment
	assert_eq(
		env_after_false, initial_env, "Camera environment should revert to initial environment."
	)


func test_noclip_wheel_speed_scaling() -> void:
	print("TestSystemMenuController: test_noclip_wheel_speed_scaling() running.")
	controller.set("is_debug_allowed", true)
	controller.call("toggle_noclip")
	assert_true(controller.get("flying"), "Controller should be flying.")

	var raw_init: Variant = controller.get("noclip_speed_multiplier")
	var initial_mult: float = raw_init if raw_init is float else 1.0
	var wheel_up_event: InputEventMouseButton = InputEventMouseButton.new()
	wheel_up_event.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel_up_event.pressed = true

	controller.call("_unhandled_input", wheel_up_event)
	var raw_new: Variant = controller.get("noclip_speed_multiplier")
	var new_mult: float = raw_new if raw_new is float else 1.0
	assert_gt(new_mult, initial_mult, "Wheel up should increase speed multiplier.")

	var wheel_down_event: InputEventMouseButton = InputEventMouseButton.new()
	wheel_down_event.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel_down_event.pressed = true

	controller.call("_unhandled_input", wheel_down_event)
	var raw_rev: Variant = controller.get("noclip_speed_multiplier")
	var reverted_mult: float = raw_rev if raw_rev is float else 1.0
	assert_lt(reverted_mult, new_mult, "Wheel down should decrease speed multiplier.")


func test_noclip_sprint_velocity_scaling() -> void:
	print("TestSystemMenuController: test_noclip_sprint_velocity_scaling() running.")
	controller.set("is_debug_allowed", true)
	controller.call("toggle_noclip")

	Input.action_press(&"forward")
	controller.call("process_noclip", 0.016)
	var base_vel: Vector3 = mock_player.velocity

	Input.action_press(&"sprint")
	controller.call("process_noclip", 0.016)
	var sprint_vel: Vector3 = mock_player.velocity

	assert_gt(
		sprint_vel.length(),
		base_vel.length(),
		"Sprinting in noclip should produce higher velocity."
	)
	assert_almost_eq(
		sprint_vel.length(),
		base_vel.length() * 2.0,
		0.01,
		"Sprinting velocity should be exactly double base noclip speed."
	)

	Input.action_release(&"sprint")
	Input.action_release(&"forward")


func test_exit_blocked_when_player_is_dead() -> void:
	print("TestSystemMenuController: test_exit_blocked_when_player_is_dead() running.")
	var player: Player = Player.new()
	player.is_dead = true
	autofree(player)
	controller.set("player_body", player)

	var exit_event: InputEventAction = InputEventAction.new()
	exit_event.action = &"exit"
	exit_event.pressed = true

	controller.call("_unhandled_input", exit_event)
	assert_false(
		bool(controller.get("is_paused")), "exit must not open pause menu while player is dead."
	)
	assert_false(get_tree().paused, "Scene tree must remain unpaused while player is dead.")

	player.is_dead = false
	controller.call("_unhandled_input", exit_event)
	assert_true(
		bool(controller.get("is_paused")), "exit must open pause menu when player is alive."
	)
	assert_true(get_tree().paused, "Scene tree must pause when player is alive.")

	controller.call("_unhandled_input", exit_event)
	assert_false(
		bool(controller.get("is_paused")), "Second exit must resume gameplay when player is alive."
	)
	assert_false(get_tree().paused, "Scene tree must unpause on second exit.")


func test_gamepad_b_crouch_does_not_open_pause_and_start_toggles_pause() -> void:
	var joy_b: InputEventJoypadButton = InputEventJoypadButton.new()
	joy_b.button_index = JOY_BUTTON_B
	joy_b.pressed = true

	controller.call("_unhandled_input", joy_b)
	assert_false(
		bool(controller.get("is_paused")),
		"Gamepad B crouch press must not open pause menu during ground movement."
	)
	assert_false(get_tree().paused, "Scene tree must stay unpaused on Gamepad B.")

	var cancel_event: InputEventAction = InputEventAction.new()
	cancel_event.action = &"ui_cancel"
	cancel_event.pressed = true
	controller.call("_unhandled_input", cancel_event)
	assert_false(
		bool(controller.get("is_paused")),
		"ui_cancel action must not open pause menu during gameplay."
	)

	controller.set("is_debug_allowed", true)
	controller.call("toggle_noclip")
	controller.call("_unhandled_input", joy_b)
	assert_false(
		bool(controller.get("is_paused")),
		"Gamepad B descent press must not open pause menu during noclip flight."
	)

	var joy_start: InputEventJoypadButton = InputEventJoypadButton.new()
	joy_start.button_index = JOY_BUTTON_START
	joy_start.pressed = true
	controller.call("_unhandled_input", joy_start)
	assert_true(
		bool(controller.get("is_paused")),
		"Gamepad Start (exit) must open pause menu during gameplay."
	)
	assert_true(get_tree().paused, "Scene tree must pause on Gamepad Start.")

	controller.call("_unhandled_input", joy_start)
	assert_false(bool(controller.get("is_paused")), "Second Gamepad Start must resume gameplay.")
	assert_false(get_tree().paused, "Scene tree must unpause on second Gamepad Start.")


func test_remapped_exit_action_controls_pause() -> void:
	var saved_exit_events: Array[InputEvent] = InputMap.action_get_events(&"exit").duplicate()
	InputMap.action_erase_events(&"exit")
	var custom_key: InputEventKey = InputEventKey.new()
	custom_key.physical_keycode = KEY_P
	custom_key.keycode = KEY_P
	InputMap.action_add_event(&"exit", custom_key)

	var esc_event: InputEventKey = InputEventKey.new()
	esc_event.physical_keycode = KEY_ESCAPE
	esc_event.keycode = KEY_ESCAPE
	esc_event.pressed = true
	controller.call("_unhandled_input", esc_event)
	assert_false(
		bool(controller.get("is_paused")),
		"Unbound Escape must not pause after exit is remapped to another key."
	)

	var custom_press: InputEventKey = InputEventKey.new()
	custom_press.physical_keycode = KEY_P
	custom_press.keycode = KEY_P
	custom_press.pressed = true
	controller.call("_unhandled_input", custom_press)
	assert_true(bool(controller.get("is_paused")), "Custom remapped exit key must open pause menu.")
	assert_true(get_tree().paused, "Scene tree must pause on custom remapped exit key.")

	controller.call("_unhandled_input", custom_press)
	assert_false(
		bool(controller.get("is_paused")), "Second custom remapped exit key must resume gameplay."
	)
	assert_false(get_tree().paused, "Scene tree must unpause on second custom exit key.")

	InputMap.action_erase_events(&"exit")
	for ev: InputEvent in saved_exit_events:
		InputMap.action_add_event(&"exit", ev)
