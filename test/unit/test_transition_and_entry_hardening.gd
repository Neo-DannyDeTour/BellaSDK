## Unit tests verifying transition failure recovery, atomic loading, and entry screen continuity.
class_name TestTransitionAndEntryHardening
extends GutTest


## Subclass returning an empty PackedScene so instantiate() deterministically fails.
class FailingInstantiateLoadingScreen:
	extends LoadingScreen

	var test_packed_scene: PackedScene = PackedScene.new()

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		set_process(false)

	func _retrieve_loaded_scene() -> PackedScene:
		return test_packed_scene


## Subclass isolating MainMenu cursor checks from GraphicsManager diorama pipeline.
class TestableMainMenu:
	extends MainMenu

	func _set_diorama_mode(_active: bool) -> void:
		pass


var _initial_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_VISIBLE


func before_each() -> void:
	_initial_mouse_mode = Input.mouse_mode
	SceneTransition.dismiss_error_overlay()
	LoadingScreen.is_transition_active = false


func after_each() -> void:
	SceneTransition.dismiss_error_overlay()
	LoadingScreen.is_transition_active = false
	Input.mouse_mode = _initial_mouse_mode


## Verifies SceneTransition recovers from missing paths without blackouts or transition_completed.
func test_scene_transition_missing_path_recovers_with_error_overlay() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	watch_signals(SceneTransition)

	var bad_path: String = "res://ui/does_not_exist_scene_hardening_test.tscn"
	SceneTransition.change_scene_to_file(bad_path, 0.1)
	assert_push_error_count(1)

	assert_eq(SceneTransition.get_state(), SceneTransition.TransitionState.ERROR)
	assert_signal_emitted(SceneTransition, &"transition_failed")
	assert_signal_not_emitted(SceneTransition, &"transition_completed")
	assert_eq(Input.mouse_mode, Input.MOUSE_MODE_VISIBLE)

	var params: Array = get_signal_parameters(SceneTransition, &"transition_failed")
	assert_eq(params[0], bad_path)
	var user_reason: String = str(params[1])
	assert_false(user_reason.is_empty())
	assert_false(user_reason.contains("res://"))
	assert_false(user_reason.contains("ERR_"))

	var overlay: ColorRect = SceneTransition.get_node_or_null("TransitionOverlay") as ColorRect
	assert_not_null(overlay)
	assert_almost_eq(overlay.color.a, 0.0, 0.001)
	assert_eq(overlay.mouse_filter, Control.MOUSE_FILTER_IGNORE)

	var recovery: Control = SceneTransition.get_node_or_null("ErrorRecoveryOverlay") as Control
	assert_not_null(recovery)
	assert_true(recovery.visible)
	assert_not_null(recovery.find_child("RetryButton", true, false) as Button)
	assert_not_null(recovery.find_child("ReturnToMenuButton", true, false) as Button)


## Verifies SceneTransition rejects duplicate transition requests during FADING_OUT.
func test_scene_transition_rejects_duplicate_calls_during_fade_out() -> void:
	watch_signals(SceneTransition)

	SceneTransition.change_scene_to_file("res://ui/splash_screen.tscn", 1.0)
	assert_eq(SceneTransition.get_state(), SceneTransition.TransitionState.FADING_OUT)

	SceneTransition.change_scene_to_file("res://ui/nonexistent_duplicate.tscn", 0.1)
	assert_eq(SceneTransition.get_state(), SceneTransition.TransitionState.FADING_OUT)
	assert_signal_not_emitted(SceneTransition, &"transition_failed")

	SceneTransition.dismiss_error_overlay()
	assert_eq(SceneTransition.get_state(), SceneTransition.TransitionState.IDLE)


## Verifies SceneTransition clears an opaque blackout on threaded load invalid resource error.
func test_scene_transition_clears_opaque_blackout_on_threaded_load_error() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	watch_signals(SceneTransition)

	var overlay: ColorRect = SceneTransition.get_node_or_null("TransitionOverlay") as ColorRect
	assert_not_null(overlay)
	overlay.color.a = 1.0
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP

	SceneTransition.set(&"_state", SceneTransition.TransitionState.LOADING)
	SceneTransition.set(&"_loading_target_path", "res://ui/unrequested_invalid_scene.tscn")
	SceneTransition._process(0.016)
	assert_push_error_count(1)

	assert_eq(SceneTransition.get_state(), SceneTransition.TransitionState.ERROR)
	assert_signal_emitted(SceneTransition, &"transition_failed")
	assert_signal_not_emitted(SceneTransition, &"transition_completed")
	assert_eq(Input.mouse_mode, Input.MOUSE_MODE_VISIBLE)
	assert_eq(overlay.mouse_filter, Control.MOUSE_FILTER_IGNORE)

	var recovery: Control = SceneTransition.get_node_or_null("ErrorRecoveryOverlay") as Control
	assert_not_null(recovery)
	assert_true(recovery.visible)


## Verifies LoadingScreen instantiates before evicting old scenes and shows recovery UI on failure.
func test_loading_screen_instantiates_before_evict_and_shows_recovery_on_failure() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	var existing_scene: Node = Node.new()
	existing_scene.name = "ExistingSceneSentinel"
	get_tree().root.add_child(existing_scene)

	var loader: FailingInstantiateLoadingScreen = _build_failing_loading_screen()
	loader.level_scene_path = "res://levels/mock_broken_level.tscn"
	get_tree().root.add_child(loader)
	watch_signals(loader)

	await loader._finalize_scene_transition()
	assert_engine_error_count(1)
	assert_push_error_count(1)

	assert_true(is_instance_valid(existing_scene))
	assert_false(existing_scene.is_queued_for_deletion())
	assert_eq(existing_scene.get_parent(), get_tree().root)

	assert_false(LoadingScreen.is_transition_active)
	assert_eq(Input.mouse_mode, Input.MOUSE_MODE_VISIBLE)
	assert_signal_emitted(loader, &"transition_failed")

	var recovery: Control = loader.get_node_or_null("RecoveryOverlay") as Control
	assert_not_null(recovery)
	assert_true(recovery.visible)
	assert_not_null(recovery.find_child("RetryButton", true, false) as Button)
	assert_not_null(recovery.find_child("ReturnToMenuButton", true, false) as Button)

	loader.queue_free()
	existing_scene.queue_free()
	await get_tree().process_frame


## Verifies ChapterScreen unlocks controls when LoadingScreen reports transition_failed.
func test_chapter_screen_resets_lock_on_loading_screen_failure() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var screen: ChapterScreen = _build_minimal_chapter_screen()
	add_child_autofree(screen)

	screen.set(&"_is_transitioning", true)
	screen.play_button.disabled = true
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE

	screen.call(
		&"_on_loading_transition_failed",
		"res://levels/broken.tscn",
		"We couldn't load this level right now."
	)

	assert_false(bool(screen.get(&"_is_transitioning")))
	assert_false(screen.play_button.disabled)
	assert_eq(screen.mouse_filter, Control.MOUSE_FILTER_STOP)
	assert_eq(Input.mouse_mode, Input.MOUSE_MODE_VISIBLE)


## Verifies SplashScreen targets res://ui/main_menu.tscn and skips once on input.
func test_splash_screen_default_target_and_input_skip_guard() -> void:
	var splash: SplashScreen = SplashScreen.new()
	var tex_rect: TextureRect = TextureRect.new()
	tex_rect.name = "TextureRect"
	splash.add_child(tex_rect)
	splash.display_duration = 10.0
	add_child_autofree(splash)

	assert_eq(splash.next_scene_path, "res://ui/main_menu.tscn")
	assert_false(bool(splash.get(&"_has_transitioned")))

	# Point to a missing path so SceneTransition enters ERROR synchronously without swapping scenes.
	splash.next_scene_path = "res://ui/missing_splash_target_test.tscn"
	watch_signals(SceneTransition)

	var key_event: InputEventKey = InputEventKey.new()
	key_event.pressed = true
	key_event.keycode = KEY_SPACE
	splash._unhandled_input(key_event)
	assert_push_error_count(1)

	assert_true(bool(splash.get(&"_has_transitioned")))
	assert_signal_emit_count(SceneTransition, &"transition_failed", 1)

	# Second key press must be ignored by single-fire guard.
	SceneTransition.dismiss_error_overlay()
	splash._unhandled_input(key_event)
	assert_signal_emit_count(SceneTransition, &"transition_failed", 1)


## Verifies StartScreen keeps cursor visible, validates paths, and guards against double triggers.
func test_start_screen_visible_cursor_and_validation() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	var screen: StartScreen = StartScreen.new()
	var center: CenterContainer = CenterContainer.new()
	center.name = "CenterContainer"
	var btn: Button = Button.new()
	btn.name = "StartButton"
	center.add_child(btn)
	screen.add_child(center)
	add_child_autofree(screen)

	assert_eq(Input.mouse_mode, Input.MOUSE_MODE_VISIBLE)
	assert_eq(screen.main_game_scene_path, "res://ui/main_menu.tscn")

	# Invalid path should fail validation, keep cursor visible, and re-enable the button.
	screen.main_game_scene_path = "res://ui/missing_start_target_test.tscn"
	screen.call(&"_activate_and_start")
	assert_push_error_count(1)

	assert_eq(Input.mouse_mode, Input.MOUSE_MODE_VISIBLE)
	assert_false(bool(screen.get(&"_has_activated")))
	assert_false(screen.start_button.disabled)


## Verifies MainMenu immediately restores Input.MOUSE_MODE_VISIBLE from captured state.
func test_main_menu_restores_visible_cursor_on_ready_and_return() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	var menu: TestableMainMenu = _build_minimal_main_menu()
	add_child_autofree(menu)
	assert_eq(Input.mouse_mode, Input.MOUSE_MODE_VISIBLE)

	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	menu.call(&"_return_to_main_buttons")
	assert_eq(Input.mouse_mode, Input.MOUSE_MODE_VISIBLE)


func _build_failing_loading_screen() -> FailingInstantiateLoadingScreen:
	var loader: FailingInstantiateLoadingScreen = FailingInstantiateLoadingScreen.new()
	var visual_root: Control = Control.new()
	visual_root.name = "VisualRoot"
	loader.add_child(visual_root)

	var static_splash: TextureRect = TextureRect.new()
	static_splash.name = "StaticSplash"
	visual_root.add_child(static_splash)

	var center: CenterContainer = CenterContainer.new()
	center.name = "CenterContainer"
	visual_root.add_child(center)

	var anchor: Control = Control.new()
	anchor.name = "SpriteAnchor"
	center.add_child(anchor)

	var anim: AnimatedSprite2D = AnimatedSprite2D.new()
	anim.name = "AnimatedSprite2D"
	anchor.add_child(anim)

	var pbar: ProgressBar = ProgressBar.new()
	pbar.name = "ProgressBar"
	anchor.add_child(pbar)

	var audio: AudioStreamPlayer = AudioStreamPlayer.new()
	audio.name = "AudioStreamPlayer"
	visual_root.add_child(audio)

	loader.visual_root = visual_root
	loader.static_splash = static_splash
	loader.animation = anim
	loader.progress_bar = pbar
	loader.audio_player = audio
	return loader


func _build_minimal_chapter_screen() -> ChapterScreen:
	var screen: ChapterScreen = ChapterScreen.new()

	var chapter_list: HBoxContainer = HBoxContainer.new()
	chapter_list.name = "ChapterList"
	screen.add_child(chapter_list)
	chapter_list.owner = screen
	chapter_list.unique_name_in_owner = true

	var template: VBoxContainer = VBoxContainer.new()
	template.name = "ChapterButtonTemplate"
	screen.add_child(template)
	template.owner = screen
	template.unique_name_in_owner = true

	var desc_title: Label = Label.new()
	desc_title.name = "DescTitle"
	screen.add_child(desc_title)
	desc_title.owner = screen
	desc_title.unique_name_in_owner = true

	var desc_text: RichTextLabel = RichTextLabel.new()
	desc_text.name = "DescText"
	screen.add_child(desc_text)
	desc_text.owner = screen
	desc_text.unique_name_in_owner = true

	var play_btn: Button = Button.new()
	play_btn.name = "PlayButton"
	screen.add_child(play_btn)
	play_btn.owner = screen
	play_btn.unique_name_in_owner = true

	var back_btn: Button = Button.new()
	back_btn.name = "BackButton"
	screen.add_child(back_btn)
	back_btn.owner = screen
	back_btn.unique_name_in_owner = true

	var bg: TextureRect = TextureRect.new()
	bg.name = "Background"
	screen.add_child(bg)
	bg.owner = screen
	bg.unique_name_in_owner = true

	return screen


func _build_minimal_main_menu() -> TestableMainMenu:
	var menu: TestableMainMenu = TestableMainMenu.new()

	var node_specs: Array[Array] = [
		["GameNameLabel", Label.new(), true],
		["PlateCenterContainer", CenterContainer.new(), true],
		["MainButtons", VBoxContainer.new(), true],
		["CenterContainer", Control.new(), true],
		["SaveLoadPanel", Panel.new(), false],
		["Continue", Button.new(), true],
		["NewGame", Button.new(), true],
		["RestartGame", Button.new(), true],
		["SaveGame", Button.new(), true],
		["LoadGame", Button.new(), true],
		["Options", Button.new(), true],
		["Exit", Button.new(), true],
	]

	for spec: Array in node_specs:
		var node_name: String = str(spec[0])
		var child: Node = spec[1] as Node
		var is_unique: bool = bool(spec[2])
		child.name = node_name
		menu.add_child(child)
		child.owner = menu
		if is_unique:
			child.unique_name_in_owner = true

	return menu
