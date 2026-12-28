## Unit tests verifying lazy SystemMenuController instantiation, clean-clone ChapterScreen
## filtering, OptionsRouter diorama gating, and LoadingScreen clean-clone completion.
class_name TestCleanCloneMenuGating
extends GutTest

const MAIN_MENU_PATH: String = "res://ui/main_menu.tscn"
const CHAPTER_SCREEN_PATH: String = "res://ui/menu_chapter_screen.tscn"
const LOADING_SCREEN_PATH: String = "res://ui/loading_screen_anim.tscn"
const STARTER_LEVEL_PATH: String = "res://levels/sdk_starter.tscn"
const BLOCKOUT_LEVEL_PATH: String = "res://levels/fallback_blockout.tscn"

var _initial_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_VISIBLE
var _initial_paused: bool = false


## Subclass of [OptionsRouter] allowing tests to override full-asset availability deterministically.
class MockAssetOptionsRouter:
	extends OptionsRouter

	var simulate_full_assets: bool = false

	func _has_full_production_assets() -> bool:
		return simulate_full_assets


## Subclass of [LoadingScreen] simulating clean-clone mode deterministically.
class CleanCloneLoadingScreen:
	extends LoadingScreen

	var simulate_full_assets: bool = false

	func _has_full_production_assets() -> bool:
		return simulate_full_assets


func before_each() -> void:
	_initial_mouse_mode = Input.mouse_mode
	_initial_paused = get_tree().paused
	LoadingScreen.is_transition_active = false
	LoadingScreen.reset_session_warmup()
	get_tree().paused = false


func after_each() -> void:
	if is_instance_valid(UIFocusManager):
		UIFocusManager.clear_history()
	LoadingScreen.is_transition_active = false
	LoadingScreen.reset_session_warmup()
	get_tree().paused = _initial_paused
	Input.mouse_mode = _initial_mouse_mode


## Verifies SystemMenuController defers MainMenu instantiation until toggle_pause() opens pause.
func test_system_menu_controller_lazily_instantiates_menu_on_first_pause() -> void:
	var ctrl: SystemMenuController = SystemMenuController.new()
	add_child_autofree(ctrl)

	assert_null(
		ctrl.menu_instance,
		"SystemMenuController._ready() must not eagerly instantiate MainMenu.",
	)
	assert_null(
		ctrl.menu_scene,
		"SystemMenuController._ready() must not eagerly load menu_scene.",
	)

	# First pause lazily loads and shows MainMenu.
	ctrl.toggle_pause()
	assert_true(ctrl.is_paused, "First toggle_pause() should pause gameplay.")
	assert_true(get_tree().paused, "SceneTree should be paused.")
	assert_not_null(
		ctrl.menu_instance,
		"First toggle_pause() must lazily instantiate MainMenu.",
	)
	assert_true(
		ctrl.menu_instance is MainMenu,
		"Lazily instantiated menu_instance must be a MainMenu.",
	)
	assert_true(ctrl.menu_instance.visible, "MainMenu should be visible while paused.")
	assert_eq(Input.mouse_mode, Input.MOUSE_MODE_VISIBLE)

	var first_instance: CanvasLayer = ctrl.menu_instance

	# Resuming hides MainMenu and recaptures mouse focus when a display server is present.
	ctrl.toggle_pause()
	assert_false(ctrl.is_paused, "Second toggle_pause() should resume gameplay.")
	assert_false(get_tree().paused, "SceneTree should be unpaused.")
	assert_false(ctrl.menu_instance.visible, "MainMenu should be hidden after resume.")
	if DisplayServer.get_name() != "headless":
		assert_eq(Input.mouse_mode, Input.MOUSE_MODE_CAPTURED)

	# Re-pausing reuses the existing MainMenu instance without duplicating it.
	ctrl.toggle_pause()
	assert_eq(
		ctrl.menu_instance,
		first_instance,
		"Subsequent pauses must reuse the lazily instantiated MainMenu.",
	)
	assert_true(ctrl.menu_instance.visible)

	# Clean up pause state before exiting test.
	ctrl.toggle_pause()


## Verifies first pause leaves hidden Options and SaveLoad panels uninstantiated until opened,
## and that opening Options, switching tabs, searching, and Save/Load create them on demand.
func test_first_pause_preloads_and_lazily_instantiates_hidden_panels() -> void:
	var ctrl: SystemMenuController = SystemMenuController.new()
	add_child_autofree(ctrl)

	assert_eq(
		ctrl._threaded_menu_load_path,
		SystemMenuController.DEFAULT_MENU_SCENE_PATH,
		"SystemMenuController._ready() must start a background threaded load for MainMenu.",
	)
	assert_null(ctrl.menu_scene, "menu_scene must stay null until first pause.")
	assert_null(ctrl.menu_instance, "menu_instance must stay null until first pause.")

	# First pause instantiates MainMenu with zero hidden Options panels and no SaveLoadPanel.
	ctrl.toggle_pause()
	var menu: MainMenu = ctrl.menu_instance as MainMenu
	assert_not_null(menu, "First toggle_pause() must instantiate MainMenu.")
	if menu == null:
		return

	var router: OptionsRouter = menu.options_router
	assert_not_null(router, "MainMenu must expose OptionsRouter.")
	var settings_area: Node = router.find_child("SettingsArea", true, false)
	assert_not_null(settings_area, "OptionsRouter must retain SettingsArea container.")
	assert_eq(
		settings_area.get_child_count(),
		0,
		"First pause must not instantiate any Options panels under SettingsArea.",
	)
	assert_eq(
		router.get_instantiated_panels().size(),
		0,
		"OptionsRouter must report zero instantiated panels on first pause.",
	)
	assert_null(
		menu.get_node_or_null("SaveLoadPanel"),
		"First pause must not instantiate SaveLoadPanel.",
	)
	assert_null(menu.save_load_panel, "MainMenu.save_load_panel must stay null until opened.")
	assert_false(
		menu._is_search_index_built,
		"SettingsSearch index must not be eagerly built during first pause.",
	)
	assert_eq(
		menu.highlighter._registered_panels.size(),
		0,
		"UniversalSettingHighlighter must not scan hidden panels during first pause.",
	)
	assert_false(
		router.is_controls_remapping(),
		"is_controls_remapping() must return false without instantiating ControlsPanel.",
	)
	assert_eq(
		settings_area.get_child_count(),
		0,
		"Checking is_controls_remapping() must not instantiate ControlsPanel.",
	)

	# Opening Options lazily builds only the active Video tab and registers it with highlighter.
	menu._on_options_pressed()
	assert_eq(
		settings_area.get_child_count(),
		1,
		"Opening Options must lazily instantiate only the active Video panel.",
	)
	assert_true(
		menu.highlighter._registered_panels.has(router._video_panel),
		"Instantiating Video panel must register it with UniversalSettingHighlighter.",
	)

	# Switching to Controls tab lazily instantiates and registers ControlsPanel.
	router.select_tab_by_index(3)
	assert_eq(
		settings_area.get_child_count(),
		2,
		"Switching to Controls tab must lazily instantiate ControlsPanel.",
	)
	assert_not_null(router._controls_panel, "ControlsPanel backing reference must be populated.")
	assert_true(
		menu.highlighter._registered_panels.has(router._controls_panel),
		"Instantiating Controls panel must register it with UniversalSettingHighlighter.",
	)

	# Focusing SettingsSearchEdit ensures remaining panels exist and builds the search index once.
	menu.settings_search.search_bar.focus_entered.emit()
	assert_true(
		menu._is_search_index_built,
		"Focusing SettingsSearchEdit must build the SettingsSearch index lazily.",
	)
	assert_eq(
		settings_area.get_child_count(),
		5,
		"Building SettingsSearch index must lazily ensure all 5 Options panels exist.",
	)
	assert_gt(
		menu.settings_search._search_index.size(),
		0,
		"SettingsSearch index must be populated after focusing SettingsSearchEdit.",
	)

	# Opening Save/Load lazily instantiates SaveLoadPanel and wires CloseSaveMenuButton.
	menu._on_save_pressed()
	assert_not_null(
		menu.save_load_panel,
		"Clicking Save Game must lazily instantiate SaveLoadPanel.",
	)
	assert_not_null(
		menu.get_node_or_null("SaveLoadPanel"),
		"SaveLoadPanel must be attached as a child of MainMenu.",
	)
	assert_true(menu.save_load_panel.visible, "SaveLoadPanel must become visible when opened.")
	assert_true(
		menu._is_save_load_close_connected,
		"CloseSaveMenuButton must be connected once when SaveLoadPanel is opened.",
	)

	ctrl.toggle_pause()


## Verifies ChapterScreen hides production-only chapters on clean clones and shows starter levels.
func test_chapter_screen_filters_production_chapters_on_clean_clone() -> void:
	var packed: PackedScene = ResourceLoader.load(CHAPTER_SCREEN_PATH) as PackedScene
	assert_not_null(packed, "menu_chapter_screen.tscn must load cleanly.")
	if packed == null:
		return

	var screen: ChapterScreen = packed.instantiate() as ChapterScreen
	assert_not_null(screen, "menu_chapter_screen.tscn must instantiate as ChapterScreen.")
	if screen == null:
		return

	var clean_chapters: Array[ChapterData] = screen.get_visible_chapters(true, false)
	var clean_paths: PackedStringArray = PackedStringArray()
	for chapter: ChapterData in clean_chapters:
		assert_false(
			chapter.requires_full_production_assets,
			"Clean-clone chapter list must exclude requires_full_production_assets entries.",
		)
		clean_paths.append(chapter.scene_path)

	assert_eq(
		clean_chapters.size(),
		2,
		"Clean-clone ChapterScreen should expose exactly the two self-contained starter levels.",
	)
	assert_true(
		clean_paths.has(STARTER_LEVEL_PATH),
		"Clean-clone chapters must include res://levels/sdk_starter.tscn.",
	)
	assert_true(
		clean_paths.has(BLOCKOUT_LEVEL_PATH),
		"Clean-clone chapters must include res://levels/fallback_blockout.tscn.",
	)

	# Full-asset installs retain all 5 production chapters plus the 2 starter levels.
	var full_chapters: Array[ChapterData] = screen.get_visible_chapters(true, true)
	assert_eq(
		full_chapters.size(),
		7,
		"Full-asset ChapterScreen should include all 5 production chapters plus starter levels.",
	)

	# dev_only gate composes cleanly with requires_full_production_assets.
	var dev_chapter: ChapterData = ChapterData.new()
	dev_chapter.chapter_name = "Dev Only Clean Chapter"
	dev_chapter.scene_path = STARTER_LEVEL_PATH
	dev_chapter.dev_only = true
	dev_chapter.requires_full_production_assets = false
	screen.chapters.append(dev_chapter)

	var release_clean: Array[ChapterData] = screen.get_visible_chapters(false, false)
	var debug_clean: Array[ChapterData] = screen.get_visible_chapters(true, false)
	assert_eq(
		release_clean.size(),
		2,
		"Release clean-clone filter must exclude dev_only chapters.",
	)
	assert_eq(
		debug_clean.size(),
		3,
		"Debug clean-clone filter must include dev_only clean chapters.",
	)

	# Fallback texture resolution via AssetResolver.get_texture() always returns a valid Texture2D.
	var fallback_tex: Texture2D = screen.resolve_chapter_texture(clean_chapters[0], false)
	assert_not_null(
		fallback_tex,
		"ChapterScreen.resolve_chapter_texture() must return a fallback Texture2D on clean clones.",
	)

	screen.free()


## Verifies OptionsRouter gates diorama on clean clones while keeping all 5 tabs functional.
func test_options_router_gates_diorama_on_clean_clone() -> void:
	var router: MockAssetOptionsRouter = MockAssetOptionsRouter.new()
	router.simulate_full_assets = false

	var video_panel: Panel = Panel.new()
	video_panel.name = "VideoOptionsPanel"
	var video_display: TextureRect = TextureRect.new()
	video_display.name = "VideoDioramaDisplay"
	video_panel.add_child(video_display)

	var audio_panel: Panel = Panel.new()
	audio_panel.name = "AudioPanel"
	var gameplay_panel: Panel = Panel.new()
	gameplay_panel.name = "GameplayPanel"
	var controls_panel: Panel = Panel.new()
	controls_panel.name = "ControlsPanel"

	var access_panel: Panel = Panel.new()
	access_panel.name = "AccessibilityPanel"
	var access_display: TextureRect = TextureRect.new()
	access_display.name = "AccessDioramaDisplay"
	access_panel.add_child(access_display)

	var viewport: SubViewport = SubViewport.new()
	viewport.name = "DioramaViewport"

	for panel: Panel in [video_panel, audio_panel, gameplay_panel, controls_panel, access_panel]:
		router.add_child(panel)
		panel.owner = router
		panel.unique_name_in_owner = true
	router.add_child(viewport)
	viewport.owner = router
	viewport.unique_name_in_owner = true

	var tab_names: Array[String] = [
		"VideoButton",
		"AudioButton",
		"GameplayButton",
		"ControlsButton",
		"AccessibilityButton",
		"MasterBackButton",
		"ResetDefaultsButton",
	]
	for btn_name: String in tab_names:
		var btn: Button = Button.new()
		btn.name = btn_name
		router.add_child(btn)
		btn.owner = router
		btn.unique_name_in_owner = true

	add_child_autofree(router)

	assert_false(
		router.is_diorama_available(),
		"OptionsRouter must report diorama unavailable on clean clones.",
	)

	# Switch across all five settings panels; diorama must stay disabled and uninstantiated.
	for tab_idx: int in range(5):
		router.select_tab_by_index(tab_idx)
		assert_null(
			router._instantiated_diorama,
			"Clean-clone OptionsRouter must never instantiate player/settings_level.tscn.",
		)
		assert_eq(
			viewport.render_target_update_mode,
			SubViewport.UPDATE_DISABLED,
			"Clean-clone DioramaViewport must stay UPDATE_DISABLED.",
		)
		assert_true(
			viewport.disable_3d,
			"Clean-clone DioramaViewport must keep disable_3d enabled.",
		)

	# Video and Accessibility display rects should receive a clean procedural fallback texture.
	router.select_tab_by_index(0)
	assert_not_null(
		video_display.texture,
		"VideoDioramaDisplay should receive a procedural fallback texture on clean clones.",
	)
	assert_not_null(
		access_display.texture,
		"AccessDioramaDisplay should receive a procedural fallback texture on clean clones.",
	)

	# Verify full-asset mode reports diorama available.
	router.simulate_full_assets = true
	assert_true(
		router.is_diorama_available(),
		"OptionsRouter must report diorama available when full production assets exist.",
	)


## Verifies LoadingScreen skips SpriteFrames, audio, splash, and shader warmup on clean clones.
func test_loading_screen_completes_clean_clone_without_production_assets() -> void:
	var loader: CleanCloneLoadingScreen = CleanCloneLoadingScreen.new()
	loader.simulate_full_assets = false
	loader.level_scene_path = BLOCKOUT_LEVEL_PATH
	_attach_loading_screen_children(loader)

	add_child_autofree(loader)

	assert_true(
		loader._is_frames_loaded,
		"Clean-clone LoadingScreen must mark SpriteFrames loaded immediately without requesting .tres.",
	)
	assert_true(
		loader._is_animation_finished,
		"Clean-clone LoadingScreen must skip the 24 FPS production animation cycle.",
	)
	assert_eq(
		loader._selected_frames_path,
		"",
		"Clean-clone LoadingScreen must never select bella_wrench or priestess_twoface frames.",
	)
	assert_null(
		loader.baked_shader_cache,
		"Clean-clone LoadingScreen must not load core/shader_cache.tres.",
	)
	assert_null(
		loader.audio_player.stream,
		"Clean-clone LoadingScreen must not attach missing audio streams.",
	)
	assert_false(
		loader.animation.visible,
		"Clean-clone LoadingScreen must hide the AnimatedSprite2D node.",
	)

	# Calling _start_shader_warmup() on a clean clone must complete immediately without SubViewport.
	var synthetic_cache: ShaderCache = ShaderCache.new()
	synthetic_cache.materials = [StandardMaterial3D.new()]
	loader.baked_shader_cache = synthetic_cache
	loader._start_shader_warmup()
	assert_true(
		loader._is_warmup_complete,
		"Clean-clone shader warmup must complete immediately.",
	)
	assert_null(
		loader._warmup_viewport,
		"Clean-clone shader warmup must not allocate a warmup SubViewport.",
	)
	assert_false(
		LoadingScreen.is_session_warmup_completed(),
		"Skipped clean-clone warmup must not mark session warmup completed.",
	)


## Builds the minimal child node hierarchy expected by [LoadingScreen] @onready fields.
func _attach_loading_screen_children(loader: LoadingScreen) -> void:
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
