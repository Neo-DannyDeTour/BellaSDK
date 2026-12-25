## Unit tests for [DeathScreen] interactive recovery menu, multi-device skip, and visual safety.
class_name TestDeathScreen
extends GutTest

const DEATH_SCREEN_SCENE: PackedScene = preload("res://ui/death_screen.tscn")

var _saved_photosensitivity: bool = false
var _saved_reduce_motion: bool = false
var _saved_global_main: Node = null


## Resets [VisualSafetyManager] and [Global.main] state before each test.
func before_each() -> void:
	_saved_photosensitivity = VisualSafetyManager.is_photosensitivity_active()
	_saved_reduce_motion = VisualSafetyManager.is_reduce_motion_active()
	_saved_global_main = Global.main
	VisualSafetyManager.set_photosensitivity_enabled(false)
	VisualSafetyManager.set_reduce_motion_enabled(false)


## Restores [VisualSafetyManager] and [Global.main] state after each test.
func after_each() -> void:
	VisualSafetyManager.set_photosensitivity_enabled(_saved_photosensitivity)
	VisualSafetyManager.set_reduce_motion_enabled(_saved_reduce_motion)
	Global.main = _saved_global_main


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
