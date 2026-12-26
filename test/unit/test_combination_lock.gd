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


## Verifies submitting incorrect code keeps lock active and emits code_rejected.
func test_code_submission_incorrect() -> void:
	print("TestCombinationLock: test_code_submission_incorrect() called.")
	_lock.secret_code = "789"
	_lock._ready()
	watch_signals(_lock)

	_lock._on_code_submitted("111")
	assert_signal_emitted(_lock, "code_rejected", "Lock must emit code_rejected on wrong code.")
	assert_false(
		_lock.is_queued_for_deletion(),
		"Lock should remain active when incorrect code is submitted."
	)


## Verifies wrong-code submission triggers red UI error text, preserves wheels, and clears on edit.
func test_wrong_code_triggers_ui_feedback_and_clears_on_wheel_adjust() -> void:
	var lock_ui_scene: PackedScene = load("res://ui/machine_lock_ui.tscn") as PackedScene
	assert_not_null(lock_ui_scene, "machine_lock_ui.tscn must load.")
	var lock_ui: MachineLockUI = lock_ui_scene.instantiate() as MachineLockUI
	add_child_autofree(lock_ui)
	lock_ui.setup(false)

	_lock.secret_code = "789"
	_lock._ready()
	_lock.active_ui = lock_ui
	watch_signals(_lock)

	lock_ui._on_button_pressed(0, 1)
	lock_ui._on_button_pressed(1, 2)
	assert_eq(lock_ui.wheel_indices, [1, 2, 0], "Wheels should hold entered digits before submit.")

	_lock._on_code_submitted("120")
	assert_signal_emitted(_lock, "code_rejected", "Wrong code must emit code_rejected.")
	assert_false(_lock.is_queued_for_deletion(), "Lock must remain active after wrong code.")
	assert_true(lock_ui.status_label.visible, "StatusLabel must become visible on wrong code.")
	assert_eq(
		lock_ui.status_label.text,
		tr("Incorrect code"),
		"StatusLabel must show localized incorrect code text."
	)
	assert_eq(
		lock_ui.status_label.get_theme_color("font_color"),
		Color.RED,
		"StatusLabel must render wrong-code feedback in red."
	)
	assert_eq(
		lock_ui.wheel_indices, [1, 2, 0], "Wrong-code feedback must not wipe entered wheel values."
	)

	lock_ui._on_button_pressed(2, 1)
	assert_false(
		lock_ui.status_label.visible,
		"Adjusting any wheel must clear wrong-code status feedback immediately."
	)
	assert_eq(lock_ui.status_label.text, "", "StatusLabel text must clear on wheel adjustment.")

	# Verify feedback also clears automatically after the 1.5s timer expires.
	_lock._on_code_submitted("121")
	assert_true(lock_ui.status_label.visible, "StatusLabel must reappear on repeated wrong code.")
	await wait_seconds(1.65)
	assert_false(
		lock_ui.status_label.visible,
		"Wrong-code feedback must clear automatically after 1.5 seconds."
	)
	_lock.active_ui = null


## Creates a minimal player with Ground and MachineLock states for lock interaction tests.
func _create_player_with_lock_states() -> Array:
	var player: MockPlayer = MockPlayer.new()
	add_child_autofree(player)

	var sm: PlayerStateMachine = PlayerStateMachine.new()
	sm.name = "StateMachine"
	player.add_child(sm)

	var ground: State = State.new()
	ground.name = "Ground"
	sm.add_child(ground)

	var lock_state: StateMachineLock = StateMachineLock.new()
	lock_state.name = "MachineLock"
	sm.add_child(lock_state)

	sm.owner = player
	sm._collect_states()
	lock_state.player = player
	sm.change_state(&"Ground")
	return [player, sm]


## Counts [MachineLockUI] instances currently attached directly under /root.
func _count_root_lock_uis() -> int:
	var count: int = 0
	for child: Node in get_tree().root.get_children():
		if child is MachineLockUI:
			count += 1
	return count


## Builds a [PackedScene] wrapping a [MachineLockUI] root node.
func _make_valid_lock_ui_scene() -> PackedScene:
	var ui_root: MachineLockUI = MachineLockUI.new()
	var packed: PackedScene = PackedScene.new()
	packed.pack(ui_root)
	ui_root.free()
	return packed


## Builds a [PackedScene] wrapping a plain [Node] (not a [MachineLockUI]).
func _make_invalid_lock_ui_scene() -> PackedScene:
	var bad_root: Node = Node.new()
	var packed: PackedScene = PackedScene.new()
	packed.pack(bad_root)
	bad_root.free()
	return packed


## Verifies null lock_ui_scene does not trap player in MachineLock or leak UI on /root.
func test_interacted_with_null_ui_scene_does_not_lock_player() -> void:
	var setup: Array = _create_player_with_lock_states()
	var player: MockPlayer = setup[0] as MockPlayer
	var sm: PlayerStateMachine = setup[1] as PlayerStateMachine
	var before_ui_count: int = _count_root_lock_uis()

	_lock.lock_ui_scene = null
	_lock._on_interacted(player)

	assert_push_warning_count(1, "Null lock_ui_scene must log a warning.")
	assert_eq(sm.get_current_state().name, &"Ground", "Player must remain in Ground.")
	assert_null(_lock.interacting_player, "interacting_player must remain null.")
	assert_null(_lock.active_ui, "active_ui must remain null.")
	assert_eq(_count_root_lock_uis(), before_ui_count, "No MachineLockUI should be added to /root.")


## Verifies invalid non-MachineLockUI scene frees instance and does not lock player.
func test_interacted_with_invalid_ui_scene_does_not_lock_player() -> void:
	var setup: Array = _create_player_with_lock_states()
	var player: MockPlayer = setup[0] as MockPlayer
	var sm: PlayerStateMachine = setup[1] as PlayerStateMachine
	var before_ui_count: int = _count_root_lock_uis()

	_lock.lock_ui_scene = _make_invalid_lock_ui_scene()
	_lock._on_interacted(player)

	assert_push_warning_count(1, "Invalid lock_ui_scene must log a warning.")
	assert_eq(sm.get_current_state().name, &"Ground", "Player must remain in Ground.")
	assert_null(_lock.interacting_player, "interacting_player must remain null.")
	assert_null(_lock.active_ui, "active_ui must remain null.")
	assert_eq(_count_root_lock_uis(), before_ui_count, "No MachineLockUI should be added to /root.")


## Verifies _exit_tree removes MachineLockUI from /root and returns player to Ground without tweens.
func test_exit_tree_cleans_up_ui_and_releases_player() -> void:
	var setup: Array = _create_player_with_lock_states()
	var player: MockPlayer = setup[0] as MockPlayer
	var sm: PlayerStateMachine = setup[1] as PlayerStateMachine
	var before_ui_count: int = _count_root_lock_uis()

	var temp_lock: CombinationLock = CombinationLock.new()
	temp_lock.lock_ui_scene = _make_valid_lock_ui_scene()
	add_child(temp_lock)

	temp_lock._on_interacted(player)
	assert_eq(sm.get_current_state().name, &"MachineLock", "Player should enter MachineLock.")
	var spawned_ui: MachineLockUI = temp_lock.active_ui
	assert_not_null(spawned_ui, "active_ui should be instantiated.")
	assert_eq(_count_root_lock_uis(), before_ui_count + 1, "MachineLockUI should be on /root.")

	remove_child(temp_lock)
	assert_eq(
		_count_root_lock_uis(), before_ui_count, "Zero MachineLockUI nodes may remain on /root."
	)
	assert_null(temp_lock.active_ui, "active_ui must be cleared on _exit_tree().")
	assert_null(temp_lock.interacting_player, "interacting_player must be cleared on _exit_tree().")
	assert_null(temp_lock.camera_tween, "No camera return tween may be spawned in _exit_tree().")
	assert_eq(
		sm.get_current_state().name,
		&"Ground",
		"Player must transition back to Ground on _exit_tree()."
	)
	temp_lock.free()
	await get_tree().process_frame
	assert_false(
		is_instance_valid(spawned_ui),
		"Detached MachineLockUI must be freed by the next frame with zero orphans."
	)
