## Unit tests for [DeathScreen] interactive recovery menu, multi-device skip, and visual safety.
class_name TestDeathScreen
extends GutTest

const DEATH_SCREEN_SCENE: PackedScene = preload("res://ui/death_screen.tscn")

var _saved_photosensitivity: bool = false
var _saved_reduce_motion: bool = false
var _saved_global_main: Node = null
var _created_save_ids: Array[String] = []


## Resets [VisualSafetyManager] and [Global.main] state before each test.
func before_each() -> void:
	_saved_photosensitivity = VisualSafetyManager.is_photosensitivity_active()
	_saved_reduce_motion = VisualSafetyManager.is_reduce_motion_active()
	_saved_global_main = Global.main
	_created_save_ids.clear()
	VisualSafetyManager.set_photosensitivity_enabled(false)
	VisualSafetyManager.set_reduce_motion_enabled(false)


## Restores [VisualSafetyManager] and [Global.main] state after each test.
func after_each() -> void:
	for save_id: String in _created_save_ids:
		SaveManager.delete_save(save_id)
	_created_save_ids.clear()
	VisualSafetyManager.set_photosensitivity_enabled(_saved_photosensitivity)
	VisualSafetyManager.set_reduce_motion_enabled(_saved_reduce_motion)
	Global.main = _saved_global_main


## Writes an encrypted save triplet for testing and registers it for cleanup.
func _write_test_save(
	save_id: String,
	timestamp: String,
	state_data: Dictionary,
	level_path: String = "",
	tamper_checksum: bool = false
) -> String:
	_created_save_ids.append(save_id)
	var base_path: String = SaveManager.SAVES_DIR + "save_" + save_id
	var dat_path: String = base_path + ".dat"
	var meta_path: String = base_path + ".meta"

	var dat_file: FileAccess = FileAccess.open_encrypted_with_pass(
		dat_path, FileAccess.WRITE, SaveManager.ENCRYPTION_KEY
	)
	assert_not_null(dat_file, "Test save .dat file must open for writing.")
	dat_file.store_var(state_data)
	dat_file.close()

	var checksum: String = SaveManager.compute_file_sha256(dat_path)
	if tamper_checksum:
		checksum = "0000000000000000000000000000000000000000000000000000000000000000"

	var meta_file: FileAccess = FileAccess.open(meta_path, FileAccess.WRITE)
	assert_not_null(meta_file, "Test save .meta file must open for writing.")
	(
		meta_file
		. store_string(
			(
				JSON
				. stringify(
					{
						"name": save_id,
						"timestamp": timestamp,
						"is_favorite": false,
						"level_path": level_path,
						"checksum": checksum,
					}
				)
			)
		)
	)
	meta_file.close()
	return base_path


## Builds a lightweight [Player] hierarchy with health, stats, locomotion, and state machine.
func _create_test_player() -> Player:
	var player: Player = Player.new()
	player.name = "TestDeathRevivalPlayer"

	var components_root: Node = Node.new()
	components_root.name = "Components"
	player.add_child(components_root)

	var health_comp: HealthComponent = HealthComponent.new()
	health_comp.name = "HealthComponent"
	health_comp.max_health = 100
	health_comp.current_health = 100
	health_comp.use_pooling = false
	health_comp.is_player_health = true
	components_root.add_child(health_comp)

	var stats_comp: PlayerStatsComponent = PlayerStatsComponent.new()
	stats_comp.name = "StatsComponent"
	stats_comp.health_component = health_comp
	components_root.add_child(stats_comp)
	player.stats_component = stats_comp

	var loco_comp: PlayerLocomotionComponent = PlayerLocomotionComponent.new()
	loco_comp.name = "LocomotionComponent"
	components_root.add_child(loco_comp)
	player.locomotion_component = loco_comp

	var interaction_comp: PlayerInteractionComponent = PlayerInteractionComponent.new()
	interaction_comp.name = "InteractionComponent"
	components_root.add_child(interaction_comp)
	player.interaction_component = interaction_comp

	var env_comp: PlayerEnvironmentComponent = PlayerEnvironmentComponent.new()
	env_comp.name = "EnvironmentComponent"
	components_root.add_child(env_comp)
	player.environment_component = env_comp

	var cam_ctrl: CameraController = CameraController.new()
	cam_ctrl.name = "CameraController"
	player.add_child(cam_ctrl)
	player.camera_controller = cam_ctrl

	var sm: StateMachine = StateMachine.new()
	sm.name = "StateMachine"
	player.add_child(sm)
	player.state_machine = sm

	add_child_autofree(player)
	return player


## Instantiates a fresh [DeathScreen] attached to the test scene tree.
func _create_death_screen() -> DeathScreen:
	var screen: DeathScreen = DEATH_SCREEN_SCENE.instantiate() as DeathScreen
	assert_not_null(screen)
	add_child_autofree(screen)
	return screen


## Verifies recovery menu nodes exist, are focusable, start hidden, and use localized labels.
func test_recovery_menu_controls_exist_and_localized() -> void:
	var screen: DeathScreen = _create_death_screen()

	assert_not_null(screen.recovery_menu)
	assert_not_null(screen.retry_button)
	assert_not_null(screen.load_last_save_button)
	assert_not_null(screen.main_menu_button)
	assert_not_null(screen.skip_prompt_label)

	assert_false(screen.visible)
	assert_false(screen.recovery_menu.visible)
	assert_false(screen.skip_prompt_label.visible)

	assert_eq(screen.retry_button.focus_mode, Control.FOCUS_ALL)
	assert_eq(screen.load_last_save_button.focus_mode, Control.FOCUS_ALL)
	assert_eq(screen.main_menu_button.focus_mode, Control.FOCUS_ALL)

	assert_eq(screen.retry_button.text, tr(DeathScreen.TEXT_RETRY))
	assert_eq(screen.load_last_save_button.text, tr(DeathScreen.TEXT_LOAD_LAST_SAVE))
	assert_eq(screen.main_menu_button.text, tr(DeathScreen.TEXT_MAIN_MENU))
	assert_eq(screen.skip_prompt_label.text, tr(DeathScreen.TEXT_SKIP_PROMPT))


## Verifies death sequence schedules skip and reveal timers without an auto main menu timer.
func test_play_death_sequence_schedules_recovery_not_auto_main_menu() -> void:
	var screen: DeathScreen = _create_death_screen()
	screen.play_death_sequence(DeathScreen.DeathState.WALKING)

	assert_true(screen.visible)
	assert_false(screen.recovery_menu.visible)
	assert_false(screen.skip_prompt_label.visible)

	var timers: Array = screen.get(&"_active_timers") as Array
	assert_eq(timers.size(), 2)
	for entry_var: Variant in timers:
		var entry: Dictionary = entry_var as Dictionary
		var cb: Callable = entry.get("callable", Callable()) as Callable
		assert_ne(cb.get_method(), &"_return_to_main_menu")


## Verifies mouse, keyboard ui_accept/ui_cancel, and gamepad inputs skip to focused recovery menu.
func test_multi_device_skip_reveals_and_focuses_recovery_menu() -> void:
	var events_to_test: Array[InputEvent] = []

	var mouse_ev: InputEventMouseButton = InputEventMouseButton.new()
	mouse_ev.button_index = MOUSE_BUTTON_LEFT
	mouse_ev.pressed = true
	events_to_test.append(mouse_ev)

	var accept_ev: InputEventAction = InputEventAction.new()
	accept_ev.action = &"ui_accept"
	accept_ev.pressed = true
	events_to_test.append(accept_ev)

	var cancel_ev: InputEventAction = InputEventAction.new()
	cancel_ev.action = &"ui_cancel"
	cancel_ev.pressed = true
	events_to_test.append(cancel_ev)

	var joy_ev: InputEventJoypadButton = InputEventJoypadButton.new()
	joy_ev.button_index = JOY_BUTTON_A
	joy_ev.pressed = true
	events_to_test.append(joy_ev)

	for ev: InputEvent in events_to_test:
		var screen: DeathScreen = _create_death_screen()
		screen.play_death_sequence(DeathScreen.DeathState.WALKING)

		# Input before _skip_allowed must be ignored.
		screen._input(ev)
		assert_false(screen.recovery_menu.visible)

		# Unlock skipping and verify skip prompt appears.
		screen.call(&"_allow_skipping")
		assert_true(screen.skip_prompt_label.visible)

		# Input after _skip_allowed must skip animation, reveal menu, and focus primary button.
		screen._input(ev)
		assert_true(screen.recovery_menu.visible)
		assert_false(screen.skip_prompt_label.visible)
		assert_true(screen.retry_button.has_focus())


## Verifies most recent save selection picks highest numeric ID despite favorite-first sorting.
func test_select_most_recent_save_picks_highest_numeric_id() -> void:
	var screen: DeathScreen = _create_death_screen()
	var saves: Array[Dictionary] = [
		{"id": "1000", "is_favorite": true, "base_path": "user://saves/save_1000"},
		{"id": "5000", "is_favorite": false, "base_path": "user://saves/save_5000"},
		{"id": "3000", "is_favorite": false, "base_path": "user://saves/save_3000"},
	]

	var selected: Dictionary = screen.call(&"_select_most_recent_save", saves) as Dictionary
	assert_eq(str(selected.get("id", "")), "5000")
	assert_eq(str(selected.get("base_path", "")), "user://saves/save_5000")

	var empty_list: Array[Dictionary] = []
	var empty_result: Dictionary = (
		screen.call(&"_select_most_recent_save", empty_list) as Dictionary
	)
	assert_true(empty_result.is_empty())


## Verifies retry path resolves active playable level or falls back to main menu.
func test_resolve_retry_scene_path_level_and_fallback() -> void:
	var screen: DeathScreen = _create_death_screen()

	var fake_level: Node = Node.new()
	fake_level.scene_file_path = "res://levels/sdk_starter.tscn"
	add_child_autofree(fake_level)
	Global.main = fake_level
	assert_eq(str(screen.call(&"_resolve_retry_scene_path")), "res://levels/sdk_starter.tscn")

	var fake_menu: Node = Node.new()
	fake_menu.scene_file_path = DeathScreen.MAIN_MENU_SCENE_PATH
	add_child_autofree(fake_menu)
	Global.main = fake_menu
	assert_eq(str(screen.call(&"_resolve_retry_scene_path")), DeathScreen.MAIN_MENU_SCENE_PATH)

	Global.main = null
	assert_eq(str(screen.call(&"_resolve_retry_scene_path")), DeathScreen.MAIN_MENU_SCENE_PATH)


## Verifies pain_overlay stays hidden when photosensitivity or reduce-motion mode is active.
func test_pain_overlay_guarded_by_visual_safety() -> void:
	var screen: DeathScreen = _create_death_screen()

	screen.call(&"_trigger_pain_overlay")
	assert_true(screen.pain_overlay.visible)
	assert_almost_eq(screen.pain_overlay.color.a, 0.6, 0.001)

	VisualSafetyManager.set_photosensitivity_enabled(true)
	screen.call(&"_trigger_pain_overlay")
	assert_false(screen.pain_overlay.visible)
	assert_almost_eq(screen.pain_overlay.color.a, 0.0, 0.001)

	VisualSafetyManager.set_photosensitivity_enabled(false)
	VisualSafetyManager.set_reduce_motion_enabled(true)
	screen.call(&"_trigger_pain_overlay")
	assert_false(screen.pain_overlay.visible)
	assert_almost_eq(screen.pain_overlay.color.a, 0.0, 0.001)


## Verifies all 7 death effects respect photosensitivity mode via VisualSafetyManager.
func test_all_effects_guarded_under_photosensitivity() -> void:
	var screen: DeathScreen = _create_death_screen()
	VisualSafetyManager.set_photosensitivity_enabled(true)
	var expected_scale: float = VisualSafetyManager.get_screen_effect_scale()

	# JITTER, CAVE_TUNNEL, and TV_STATIC must be replaced by calm dark fade.
	screen.call(&"_start_effect", DeathScreen.EffectType.JITTER)
	assert_false(screen.jitter_overlay.visible)

	screen.call(&"_start_effect", DeathScreen.EffectType.CAVE_TUNNEL)
	assert_false(screen.cave_tunnel_overlay.visible)
	var cave_mat: ShaderMaterial = screen.cave_tunnel_overlay.material as ShaderMaterial
	assert_almost_eq(float(cave_mat.get_shader_parameter(DeathScreen.PARAM_SPEED)), 0.0, 0.001)

	screen.call(&"_start_effect", DeathScreen.EffectType.TV_STATIC)
	assert_false(screen.tv_static_overlay.visible)
	var tv_mat: ShaderMaterial = screen.tv_static_overlay.material as ShaderMaterial
	assert_almost_eq(
		float(tv_mat.get_shader_parameter(DeathScreen.PARAM_STATIC_INTENSITY)), 0.0, 0.001
	)

	# GLASS, LAVA, BURN, and ECG must scale via VisualSafetyManager.get_screen_effect_scale().
	screen.call(&"_start_effect", DeathScreen.EffectType.GLASS)
	var glass_mat: ShaderMaterial = screen.glass_overlay.material as ShaderMaterial
	assert_almost_eq(
		float(glass_mat.get_shader_parameter(DeathScreen.PARAM_LENS_CURVE)),
		0.15 * expected_scale,
		0.001
	)

	screen.call(&"_start_effect", DeathScreen.EffectType.LAVA)
	var lava_mat: ShaderMaterial = screen.lava_overlay.material as ShaderMaterial
	assert_almost_eq(
		float(lava_mat.get_shader_parameter(DeathScreen.PARAM_SPEED)),
		DeathScreen.DEFAULT_LAVA_SPEED * expected_scale,
		0.001
	)

	screen.call(&"_start_effect", DeathScreen.EffectType.BURN)
	assert_almost_eq(screen.burn_overlay.modulate.a, expected_scale, 0.001)

	screen.call(&"_start_effect", DeathScreen.EffectType.ECG, DeathScreen.DeathState.WALKING)
	assert_almost_eq(float(screen.get(&"_target_speed")), 2.0 * expected_scale, 0.001)


## Verifies all 7 death effects fall back to calm dark fade when reduce-motion is enabled.
func test_all_effects_guarded_under_reduce_motion() -> void:
	var screen: DeathScreen = _create_death_screen()
	VisualSafetyManager.set_reduce_motion_enabled(true)

	for effect_val: int in DeathScreen.EffectType.values():
		screen.call(&"_start_effect", effect_val as DeathScreen.EffectType)
		assert_false(screen.ecg_monitor.visible)
		assert_false(screen.lava_overlay.visible)
		assert_false(screen.cave_tunnel_overlay.visible)
		assert_false(screen.tv_static_overlay.visible)
		assert_false(screen.glass_overlay.visible)
		assert_false(screen.jitter_overlay.visible)
		assert_false(screen.burn_overlay.visible)
		assert_false(screen.is_processing())


## Verifies recovery transition cleanup cancels timers, kills tweens, stops audio, and blocks dupes.
func test_prepare_for_recovery_transition_cleans_up_resources() -> void:
	var screen: DeathScreen = _create_death_screen()
	screen.play_death_sequence(DeathScreen.DeathState.WALKING)
	screen.call(&"_play_static_audio")

	var timers_before: Array = screen.get(&"_active_timers") as Array
	var tweens_before: Array = screen.get(&"_active_tweens") as Array
	assert_gt(timers_before.size(), 0)
	assert_gt(tweens_before.size(), 0)

	screen.call(&"_prepare_for_recovery_transition")

	var timers_after: Array = screen.get(&"_active_timers") as Array
	var tweens_after: Array = screen.get(&"_active_tweens") as Array
	assert_eq(timers_after.size(), 0)
	assert_eq(tweens_after.size(), 0)
	assert_null(screen.get(&"_active_loop_player"))
	assert_true(bool(screen.get(&"_transition_started")))
	assert_true(screen.retry_button.disabled)
	assert_true(screen.load_last_save_button.disabled)
	assert_true(screen.main_menu_button.disabled)


## Verifies killing a player emits Events.player_died once with the matching DeathState.
func test_player_death_emits_single_event_with_matching_death_state() -> void:
	var player: Player = _create_test_player()
	player.locomotion_component.crouching = true

	var received_states: Array[int] = []
	var on_player_died: Callable = func(death_state: int = -1) -> void:
		received_states.append(death_state)
	Events.player_died.connect(on_player_died)

	player.health_component.take_damage(100)

	Events.player_died.disconnect(on_player_died)

	assert_eq(received_states.size(), 1, "Events.player_died must emit exactly once per death.")
	assert_eq(
		received_states[0],
		DeathScreen.DeathState.CROUCHING,
		"Events.player_died must carry the player's matching DeathState."
	)
	assert_true(player.is_dead, "Player.is_dead must be true after fatal damage.")
	assert_false(
		player.locomotion_component.is_active,
		"Locomotion physics must be disabled after player death."
	)


## Verifies same-level load revives a dead player and preserves is_dead for zero-health saves.
func test_post_death_same_level_load_revives_player() -> void:
	var screen: DeathScreen = _create_death_screen()
	var player: Player = _create_test_player()

	var current_scene: Node = get_tree().current_scene
	var same_level_path: String = (
		current_scene.scene_file_path if is_instance_valid(current_scene) else ""
	)

	var save_id: String = "revive_test_" + str(Time.get_ticks_usec())
	var player_path: String = str(player.get_path())
	var state_data: Dictionary = {
		player_path:
		{
			"health": 85,
			"pos_x": 3.0,
			"pos_y": 1.5,
			"pos_z": -2.0,
			"rot_y": 0.5,
		}
	}
	var base_path: String = _write_test_save(
		save_id, "2099-12-30T12:00:00", state_data, same_level_path
	)

	# Kill the player and simulate a physics frame disabling the state machine.
	player.health_component.take_damage(100)
	player._physics_process(0.016)
	assert_true(player.is_dead, "Player must be dead before loading save.")
	assert_false(player.locomotion_component.is_active, "Locomotion must be inactive while dead.")
	assert_eq(
		player.state_machine.process_mode,
		Node.PROCESS_MODE_DISABLED,
		"State machine must be disabled while player is dead."
	)
	assert_true(
		bool(player.call(&"_is_input_blocked")), "Input must be blocked while player is dead."
	)

	# Load the same-level save in place via SaveManager.
	var load_ok: bool = await SaveManager.load_save_game(base_path)
	assert_true(load_ok, "Valid same-level save load must return true.")
	assert_false(player.is_dead, "Same-level living save load must clear Player.is_dead.")
	assert_true(
		player.locomotion_component.is_active,
		"Same-level living save load must re-enable locomotion physics."
	)
	assert_eq(
		player.state_machine.process_mode,
		Node.PROCESS_MODE_INHERIT,
		"Same-level living save load must restore state machine process_mode."
	)
	assert_false(
		bool(player.call(&"_is_input_blocked")),
		"Player input must be unblocked immediately after revival."
	)
	assert_eq(player.health_component.current_health, 85, "Saved health must be restored.")

	# Explicitly zero-health save data must NOT clear is_dead.
	player.is_dead = true
	player.load_save_data({"health": 0})
	assert_true(player.is_dead, "Save with explicit zero health must not clear Player.is_dead.")

	# Ensure DeathScreen hides cleanly when load succeeds via button handler.
	screen.play_death_sequence(DeathScreen.DeathState.WALKING)
	screen.call(&"_skip_to_recovery_menu")
	await screen.call(&"_on_load_last_save_pressed")
	assert_false(screen.visible, "DeathScreen must hide after a successful same-level load.")


## Verifies corrupt save keeps DeathScreen visible, unlocks buttons, and displays error notice.
func test_corrupt_save_keeps_death_menu_open_and_interactive() -> void:
	var screen: DeathScreen = _create_death_screen()
	var corrupt_id: String = "corrupt_death_" + str(Time.get_ticks_usec())
	_write_test_save(corrupt_id, "2099-12-31T23:59:59", {}, "", true)

	screen.play_death_sequence(DeathScreen.DeathState.WALKING)
	screen.call(&"_skip_to_recovery_menu")
	assert_true(screen.visible)
	assert_true(screen.recovery_menu.visible)

	await screen.call(&"_on_load_last_save_pressed")
	assert_push_warning("Checksum mismatch", "Tampered save must emit checksum warning.")

	assert_true(screen.visible, "DeathScreen must remain visible when loading a corrupt save.")
	assert_true(
		screen.recovery_menu.visible,
		"Recovery menu must remain visible when loading a corrupt save."
	)
	assert_false(
		bool(screen.get(&"_transition_started")),
		"_transition_started must reset after a failed save load."
	)
	assert_false(screen.retry_button.disabled, "Retry button must be re-enabled on load failure.")
	assert_false(
		screen.load_last_save_button.disabled,
		"Load Last Save button must be re-enabled on load failure."
	)
	assert_false(
		screen.main_menu_button.disabled, "Main Menu button must be re-enabled on load failure."
	)
	assert_not_null(screen.load_error_label, "LoadErrorLabel node must exist on DeathScreen.")
	assert_true(
		screen.load_error_label.visible,
		"LoadErrorLabel must become visible when loading a corrupt save fails."
	)
	assert_eq(
		screen.load_error_label.text,
		tr(DeathScreen.TEXT_LOAD_FAILED),
		"LoadErrorLabel must display the localized load failure notice."
	)


## Verifies quicksaves newer than manual numeric saves sort first in SaveManager and DeathScreen.
func test_quicksave_recency_selection() -> void:
	var screen: DeathScreen = _create_death_screen()

	var synthetic_saves: Array[Dictionary] = [
		{
			"id": "5000",
			"timestamp": "2026-12-25T10:00:00",
			"is_favorite": true,
			"base_path": "user://saves/save_5000",
		},
		{
			"id": SaveManager.QUICKSAVE_ID,
			"timestamp": "2026-12-25T10:05:00",
			"is_favorite": false,
			"base_path": "user://saves/save_quicksave",
		},
	]
	var selected: Dictionary = (
		screen.call(&"_select_most_recent_save", synthetic_saves) as Dictionary
	)
	assert_eq(
		str(selected.get("id", "")),
		SaveManager.QUICKSAVE_ID,
		"DeathScreen must pick the newer quicksave over an older numeric save."
	)

	# Verify real on-disk sorting through SaveManager.get_all_saves().
	var manual_id: String = "999999999"
	_write_test_save(manual_id, "2099-06-01T10:00:00", {})
	_write_test_save(SaveManager.QUICKSAVE_ID, "2099-06-01T10:05:00", {})

	var all_saves: Array[Dictionary] = SaveManager.get_all_saves()
	var quicksave_idx: int = -1
	var manual_idx: int = -1
	for i: int in range(all_saves.size()):
		var entry_id: String = str(all_saves[i].get("id", ""))
		if entry_id == SaveManager.QUICKSAVE_ID:
			quicksave_idx = i
		elif entry_id == manual_id:
			manual_idx = i

	assert_ne(quicksave_idx, -1, "Quicksave must be returned by SaveManager.get_all_saves().")
	assert_ne(manual_idx, -1, "Manual save must be returned by SaveManager.get_all_saves().")
	assert_lt(
		quicksave_idx,
		manual_idx,
		"Newer quicksave must sort before older numeric manual save in SaveManager.get_all_saves()."
	)

	var newest_on_disk: Dictionary = (
		screen.call(&"_select_most_recent_save", all_saves) as Dictionary
	)
	assert_eq(
		str(newest_on_disk.get("id", "")),
		SaveManager.QUICKSAVE_ID,
		"DeathScreen._select_most_recent_save must select the newer on-disk quicksave."
	)


## Verifies ui_cancel and exit are consumed across all active DeathScreen phases.
func test_ui_cancel_consumed_across_all_active_death_screen_phases() -> void:
	var saved_mouse_mode: Input.MouseMode = Input.mouse_mode
	var saved_exit_events: Array[InputEvent] = InputMap.action_get_events(&"exit").duplicate()
	var screen: DeathScreen = _create_death_screen()

	var menu_controller: SystemMenuController = SystemMenuController.new()
	var stub_menu: CanvasLayer = CanvasLayer.new()
	stub_menu.hide()
	add_child_autofree(stub_menu)
	menu_controller.menu_instance = stub_menu
	add_child_autofree(menu_controller)

	var esc_ev: InputEventKey = InputEventKey.new()
	esc_ev.physical_keycode = KEY_ESCAPE
	esc_ev.keycode = KEY_ESCAPE
	esc_ev.pressed = true

	var cancel_action_ev: InputEventAction = InputEventAction.new()
	cancel_action_ev.action = &"ui_cancel"
	cancel_action_ev.pressed = true

	var exit_action_ev: InputEventAction = InputEventAction.new()
	exit_action_ev.action = &"exit"
	exit_action_ev.pressed = true

	var joy_start_ev: InputEventJoypadButton = InputEventJoypadButton.new()
	joy_start_ev.button_index = JOY_BUTTON_START
	joy_start_ev.pressed = true

	# Phase 1: Unskippable intro.
	screen.play_death_sequence(DeathScreen.DeathState.WALKING)
	get_viewport().push_input(esc_ev)
	assert_false(screen.recovery_menu.visible, "Unskippable intro must not skip on Escape.")
	assert_false(
		menu_controller.is_paused, "Escape during unskippable death intro must not open pause menu."
	)
	assert_false(get_tree().paused, "Tree must stay unpaused during unskippable death intro.")

	get_viewport().push_input(cancel_action_ev)
	assert_false(
		menu_controller.is_paused,
		"ui_cancel action during unskippable death intro must not open pause menu."
	)
	get_viewport().push_input(exit_action_ev)
	assert_false(
		menu_controller.is_paused,
		"exit action during unskippable death intro must not open pause menu."
	)
	get_viewport().push_input(joy_start_ev)
	assert_false(
		menu_controller.is_paused,
		"Gamepad Start during unskippable death intro must not open pause menu."
	)

	# Phase 2: Recovery menu shown.
	screen.call(&"_show_recovery_menu")
	assert_true(screen.recovery_menu.visible, "Recovery menu should be visible.")
	get_viewport().push_input(esc_ev)
	assert_false(menu_controller.is_paused, "Escape on recovery menu must not open pause menu.")
	get_viewport().push_input(cancel_action_ev)
	assert_false(
		menu_controller.is_paused, "ui_cancel action on recovery menu must not open pause menu."
	)
	get_viewport().push_input(exit_action_ev)
	assert_false(
		menu_controller.is_paused, "exit action on recovery menu must not open pause menu."
	)
	get_viewport().push_input(joy_start_ev)
	assert_false(
		menu_controller.is_paused, "Gamepad Start on recovery menu must not open pause menu."
	)

	# Custom remapped exit key must also stay blocked during death recovery menu.
	InputMap.action_erase_events(&"exit")
	var custom_key: InputEventKey = InputEventKey.new()
	custom_key.physical_keycode = KEY_P
	custom_key.keycode = KEY_P
	InputMap.action_add_event(&"exit", custom_key)
	var custom_press: InputEventKey = InputEventKey.new()
	custom_press.physical_keycode = KEY_P
	custom_press.keycode = KEY_P
	custom_press.pressed = true
	get_viewport().push_input(custom_press)
	assert_false(
		menu_controller.is_paused, "Custom remapped exit key on recovery menu must not open pause."
	)

	InputMap.action_erase_events(&"exit")
	for ev: InputEvent in saved_exit_events:
		InputMap.action_add_event(&"exit", ev)

	# Phase 3: Recovery transition started.
	screen.call(&"_prepare_for_recovery_transition")
	get_viewport().push_input(esc_ev)
	assert_false(
		menu_controller.is_paused,
		"Escape during death recovery transition must not open pause menu."
	)
	get_viewport().push_input(exit_action_ev)
	assert_false(
		menu_controller.is_paused,
		"exit action during death recovery transition must not open pause menu."
	)

	# Inactive: After DeathScreen hides, normal pause via exit must work again.
	screen.call(&"_hide_death_screen")
	get_viewport().push_input(esc_ev)
	assert_true(
		menu_controller.is_paused, "Escape must open pause menu again once DeathScreen is inactive."
	)
	get_viewport().push_input(esc_ev)
	assert_false(menu_controller.is_paused, "Second Escape must close pause menu.")
	assert_false(get_tree().paused, "Tree must be unpaused at end of test.")
	Input.mouse_mode = saved_mouse_mode


## Verifies F9 quickload and direct SaveManager load dismiss DeathScreen and restore ui_cancel.
func test_quickload_and_console_load_dismiss_death_screen_and_restore_ui_cancel() -> void:
	var saved_mouse_mode: Input.MouseMode = Input.mouse_mode
	GlobalSettings.ensure_default_actions()

	var screen: DeathScreen = _create_death_screen()
	var player: Player = _create_test_player()

	var menu_controller: SystemMenuController = SystemMenuController.new()
	var stub_menu: CanvasLayer = CanvasLayer.new()
	stub_menu.hide()
	add_child_autofree(stub_menu)
	menu_controller.menu_instance = stub_menu
	menu_controller.player_body = player
	player.system_menu = menu_controller
	add_child_autofree(menu_controller)

	var current_scene: Node = get_tree().current_scene
	var same_level_path: String = (
		current_scene.scene_file_path if is_instance_valid(current_scene) else ""
	)
	var player_path: String = str(player.get_path())
	var state_data: Dictionary = {
		player_path:
		{
			"health": 90,
			"pos_x": 1.0,
			"pos_y": 2.0,
			"pos_z": 3.0,
			"rot_y": 0.0,
		}
	}
	_write_test_save(SaveManager.QUICKSAVE_ID, "2099-12-30T15:00:00", state_data, same_level_path)

	# 1. Kill player, show DeathScreen, and trigger F9 quickload.
	player.health_component.take_damage(100)
	player._physics_process(0.016)
	screen.play_death_sequence(DeathScreen.DeathState.WALKING)
	assert_true(screen.visible, "DeathScreen must be visible after player death.")
	assert_true(player.is_dead, "Player must be dead before F9 quickload.")

	var f9_ev: InputEventAction = InputEventAction.new()
	f9_ev.action = &"quickload"
	f9_ev.pressed = true
	menu_controller.call(&"_unhandled_input", f9_ev)
	await SaveManager.load_completed

	assert_false(player.is_dead, "F9 quickload must revive the player.")
	assert_eq(
		player.health_component.current_health, 90, "F9 quickload must restore player health."
	)
	assert_false(screen.visible, "F9 quickload must dismiss DeathScreen.")
	assert_false(bool(screen.get(&"_is_dead")), "DeathScreen _is_dead must be cleared.")
	assert_false(
		bool(screen.get(&"_recovery_menu_shown")), "DeathScreen _recovery_menu_shown must clear."
	)
	assert_eq(
		player.state_machine.process_mode,
		Node.PROCESS_MODE_INHERIT,
		"Player state_machine must be active after F9 quickload."
	)

	# ui_cancel must open pause menu again now that DeathScreen is hidden.
	var esc_ev: InputEventKey = InputEventKey.new()
	esc_ev.physical_keycode = KEY_ESCAPE
	esc_ev.keycode = KEY_ESCAPE
	esc_ev.pressed = true
	get_viewport().push_input(esc_ev)
	assert_true(
		menu_controller.is_paused, "ui_cancel must open pause menu after F9 dismisses DeathScreen."
	)
	get_viewport().push_input(esc_ev)
	assert_false(menu_controller.is_paused, "Second ui_cancel must close pause menu.")

	# 2. Console load path (direct SaveManager.load_save_game) while dead also dismisses DeathScreen.
	var console_save_id: String = "console_revive_" + str(Time.get_ticks_usec())
	var console_base: String = _write_test_save(
		console_save_id, "2099-12-30T15:05:00", state_data, same_level_path
	)
	player.health_component.take_damage(100)
	screen.play_death_sequence(DeathScreen.DeathState.WALKING)
	screen.call(&"_skip_to_recovery_menu")
	assert_true(screen.visible, "DeathScreen must be visible before console load.")

	var console_ok: bool = await SaveManager.load_save_game(console_base)
	assert_true(console_ok, "Console save load must succeed.")
	assert_false(player.is_dead, "Console save load must revive the player.")
	assert_false(screen.visible, "Console save load must dismiss DeathScreen.")

	assert_false(get_tree().paused, "Tree must be unpaused at end of test.")
	Input.mouse_mode = saved_mouse_mode


## Verifies corrupt save load does not emit load_completed and keeps DeathScreen open.
func test_corrupt_load_does_not_emit_load_completed_or_hide_death_screen() -> void:
	var screen: DeathScreen = _create_death_screen()
	var corrupt_id: String = "corrupt_sig_" + str(Time.get_ticks_usec())
	var corrupt_base: String = _write_test_save(corrupt_id, "2099-12-31T23:58:00", {}, "", true)

	var completed_calls: Array[Array] = []
	var on_completed: Callable = func(path: String, same_lvl: bool) -> void:
		completed_calls.append([path, same_lvl])
	SaveManager.load_completed.connect(on_completed)

	screen.play_death_sequence(DeathScreen.DeathState.WALKING)
	screen.call(&"_skip_to_recovery_menu")
	assert_true(screen.visible, "DeathScreen must be visible before corrupt load.")

	var load_ok: bool = await SaveManager.load_save_game(corrupt_base)
	assert_push_warning("Checksum mismatch", "Corrupt save must warn on checksum mismatch.")
	assert_false(load_ok, "Corrupt save load must return false.")
	assert_true(
		completed_calls.is_empty(), "load_completed must not emit when loading a corrupt save."
	)
	assert_true(screen.visible, "DeathScreen must stay visible after corrupt save load fails.")
	assert_true(
		screen.recovery_menu.visible,
		"Recovery menu must stay visible after corrupt save load fails."
	)

	SaveManager.load_completed.disconnect(on_completed)
