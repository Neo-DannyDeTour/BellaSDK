## Unit tests verifying main menu boot, MapLoader gating, ChapterScreen filtering,
## fallback thumbnails, PreviewHUD exit controls, and SceneTransition global escape guard.
class_name TestBootChaptersEscapeGuard
extends GutTest

const MAP_LOADER_PATH: String = "res://levels/map_loader.tscn"
const CHAPTER_SCREEN_SCENE: PackedScene = preload("res://ui/menu_chapter_screen.tscn")
const HORROR_BUTTON_SCENE: PackedScene = preload("res://ui/HorrorButton.tscn")
const FACE_PREVIEW_SCENE: PackedScene = preload("res://scenes/ghost_girl_face_preview.tscn")

var _initial_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_VISIBLE
var _initial_paused: bool = false
var _initial_current_scene: Node = null
var _root_test_nodes: Array[Node] = []


func before_each() -> void:
	_initial_mouse_mode = Input.mouse_mode
	_initial_paused = get_tree().paused
	_initial_current_scene = get_tree().current_scene
	_root_test_nodes.clear()
	SceneTransition.dismiss_error_overlay()
	SceneTransition.dismiss_escape_overlay(false)
	LoadingScreen.is_transition_active = false
	get_tree().paused = false


func after_each() -> void:
	SceneTransition.dismiss_error_overlay()
	SceneTransition.dismiss_escape_overlay(false)
	LoadingScreen.is_transition_active = false
	get_tree().paused = _initial_paused
	get_tree().current_scene = _initial_current_scene
	for node: Node in _root_test_nodes:
		if is_instance_valid(node):
			node.queue_free()
	_root_test_nodes.clear()
	Input.mouse_mode = _initial_mouse_mode


func _mount_as_current_scene(node: Node) -> void:
	get_tree().root.add_child(node)
	_root_test_nodes.append(node)
	get_tree().current_scene = node


## Verifies project.godot boots through levels/map_loader.tscn for debug/release routing.
func test_project_main_scene_is_map_loader() -> void:
	var main_scene: String = String(ProjectSettings.get_setting("application/run/main_scene", ""))
	var is_valid_boot: bool = main_scene == MAP_LOADER_PATH
	if not is_valid_boot and main_scene.begins_with("uid://"):
		var uid_id: int = ResourceUID.text_to_id(main_scene)
		if uid_id != ResourceUID.INVALID_ID and ResourceUID.has_id(uid_id):
			is_valid_boot = ResourceUID.get_id_path(uid_id) == MAP_LOADER_PATH
	assert_true(
		is_valid_boot,
		"application/run/main_scene should point to levels/map_loader.tscn.",
	)


## Verifies MapLoader never auto-launches in release and gates debug on direct/flag opt-in.
func test_map_loader_auto_launch_gating() -> void:
	var loader: MapLoader = MapLoader.new()
	loader.auto_launch_in_debug = true

	# Release builds must NEVER auto-launch regardless of direct launch or CLI flags.
	assert_false(
		loader.should_auto_launch(false, true, true),
		"Release build must never auto-launch even if direct launch and flag are true.",
	)
	assert_false(
		loader.should_auto_launch(false, true, false),
		"Release build must never auto-launch on direct launch.",
	)
	assert_false(
		loader.should_auto_launch(false, false, true),
		"Release build must never auto-launch on CLI flag.",
	)

	# Debug builds auto-launch only when direct launch or opt-in CLI flag is set.
	assert_false(
		loader.should_auto_launch(true, false, false),
		"Debug build without direct launch or opt-in flag should not auto-launch.",
	)
	assert_true(
		loader.should_auto_launch(true, true, false),
		"Debug build should auto-launch when map_loader.tscn is launched directly.",
	)
	assert_true(
		loader.should_auto_launch(true, false, true),
		"Debug build should auto-launch when opt-in CLI flag is provided.",
	)

	loader.auto_launch_in_debug = false
	assert_false(
		loader.should_auto_launch(true, true, true),
		"Disabled auto_launch_in_debug must block auto-launch even in debug mode.",
	)

	# Verify CLI flag parser helper.
	assert_false(
		AssetAvailability.has_debug_auto_launch_flag(
			PackedStringArray(["--headless"]), PackedStringArray([])
		),
		"Unrelated CLI args should not trigger testbed auto-launch.",
	)
	assert_true(
		AssetAvailability.has_debug_auto_launch_flag(
			PackedStringArray(["--testbed"]), PackedStringArray([])
		),
		"--testbed in cmdline args should trigger auto-launch.",
	)
	assert_true(
		AssetAvailability.has_debug_auto_launch_flag(
			PackedStringArray([]), PackedStringArray(["--auto-launch-testbed"])
		),
		"--auto-launch-testbed in user args should trigger auto-launch.",
	)

	loader.free()


## Verifies ChapterData.dev_only filtering and clean curated chapter metadata.
func test_chapter_screen_filters_dev_only_in_release_builds() -> void:
	var screen: ChapterScreen = CHAPTER_SCREEN_SCENE.instantiate() as ChapterScreen
	assert_not_null(screen, "menu_chapter_screen.tscn should instantiate as ChapterScreen.")
	if screen == null:
		return

	var release_chapters: Array[ChapterData] = screen.get_visible_chapters(false, true)
	var debug_chapters: Array[ChapterData] = screen.get_visible_chapters(true, true)

	assert_gt(release_chapters.size(), 0, "Release builds should show curated player chapters.")
	assert_gt(
		debug_chapters.size(),
		release_chapters.size(),
		"Debug builds should include additional dev_only chapters.",
	)

	for chapter: ChapterData in release_chapters:
		assert_false(chapter.dev_only, "Release chapter list must exclude dev_only entries.")
		assert_false(chapter.chapter_name.is_empty(), "Player chapter must have a non-empty name.")
		assert_false(
			chapter.chapter_name.contains("TESTBed") or chapter.chapter_name.contains("TESTVis"),
			"Player chapter names must not contain scratchpad TESTBed/TESTVis labels.",
		)
		assert_false(
			chapter.scene_path.ends_with("ghost_girl_face_preview.tscn"),
			"Release chapter list must not expose ghost_girl_face_preview.tscn.",
		)
		assert_not_null(
			screen.resolve_chapter_texture(chapter),
			"Every release chapter must resolve to a valid thumbnail texture.",
		)

	screen.free()


## Verifies ChapterScreen and HorrorButton supply a non-null fallback thumbnail when image is null.
func test_null_chapter_image_uses_fallback_thumbnail() -> void:
	var chapter: ChapterData = ChapterData.new()
	chapter.chapter_name = "No Thumbnail Test"
	chapter.description = "Chapter without an explicit image."
	chapter.image = null
	chapter.dev_only = true

	var screen: ChapterScreen = ChapterScreen.new()
	var resolved: Texture2D = screen.resolve_chapter_texture(chapter)
	assert_not_null(resolved, "ChapterScreen.resolve_chapter_texture() must return fallback.")
	assert_eq(resolved, ChapterScreen.FALLBACK_CHAPTER_THUMBNAIL)
	screen.free()

	var btn: HorrorButton = HORROR_BUTTON_SCENE.instantiate() as HorrorButton
	assert_not_null(btn)
	add_child_autofree(btn)
	await get_tree().process_frame

	await btn.setup_chapter_card(chapter)
	assert_not_null(btn.bg_material)
	var bound_tex: Variant = btn.bg_material.get_shader_parameter("blood_texture")
	assert_eq(
		bound_tex,
		HorrorButton.FALLBACK_CARD_THUMBNAIL,
		"HorrorButton should bind FALLBACK_CARD_THUMBNAIL when chapter.image is null.",
	)


## Verifies SceneTransition global escape guard opens on non-player scenes and restores on dismiss.
func test_global_escape_guard_triggers_and_resumes_in_non_player_scene() -> void:
	var dummy_scene: Node3D = Node3D.new()
	dummy_scene.name = "NonPlayerPreviewScene"
	_mount_as_current_scene(dummy_scene)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var pre_overlay_mouse_mode: Input.MouseMode = Input.mouse_mode

	assert_true(
		SceneTransition.can_trigger_escape_guard(),
		"Non-player scene without SystemMenuController should allow global escape guard.",
	)

	var esc_event: InputEventAction = InputEventAction.new()
	esc_event.action = &"ui_cancel"
	esc_event.pressed = true
	SceneTransition._unhandled_input(esc_event)

	assert_true(
		SceneTransition.is_escape_overlay_visible(),
		"Pressing ui_cancel should show EscapeFallbackOverlay.",
	)
	assert_true(get_tree().paused, "Showing EscapeFallbackOverlay should pause the SceneTree.")
	assert_eq(
		Input.mouse_mode,
		Input.MOUSE_MODE_VISIBLE,
		"Showing EscapeFallbackOverlay should restore visible cursor.",
	)

	var overlay: Control = SceneTransition.get_node_or_null("EscapeFallbackOverlay") as Control
	assert_not_null(overlay)
	assert_not_null(overlay.find_child("ResumeButton", true, false) as Button)
	assert_not_null(overlay.find_child("ReturnToMenuButton", true, false) as Button)

	# Second ui_cancel dismisses the overlay and restores prior pause/cursor state.
	SceneTransition._unhandled_input(esc_event)
	assert_false(
		SceneTransition.is_escape_overlay_visible(),
		"Second ui_cancel should dismiss EscapeFallbackOverlay.",
	)
	assert_false(get_tree().paused, "Dismissing EscapeFallbackOverlay should unpause SceneTree.")
	assert_eq(
		Input.mouse_mode,
		pre_overlay_mouse_mode,
		"Dismissing EscapeFallbackOverlay should restore prior mouse mode.",
	)


## Verifies global escape guard does not intercept ui_cancel on MainMenu or player scenes.
func test_global_escape_guard_respects_exempt_and_player_scenes() -> void:
	# 1. MainMenu scene must be exempt.
	var menu: Node = Node.new()
	menu.scene_file_path = "res://ui/main_menu.tscn"
	_mount_as_current_scene(menu)
	assert_false(
		SceneTransition.can_trigger_escape_guard(),
		"Global escape guard must not trigger on MainMenu.",
	)

	# 2. Scene containing a SystemMenuController must be exempt.
	var gameplay_scene: Node3D = Node3D.new()
	var sys_ctrl: SystemMenuController = SystemMenuController.new()
	gameplay_scene.add_child(sys_ctrl)
	_mount_as_current_scene(gameplay_scene)
	assert_false(
		SceneTransition.can_trigger_escape_guard(),
		"Global escape guard must not trigger when SystemMenuController is present.",
	)

	# 3. Active InGameConsole must block the global escape guard.
	var non_player: Node3D = Node3D.new()
	_mount_as_current_scene(non_player)
	var console_layer: CanvasLayer = get_node_or_null("/root/InGameConsole") as CanvasLayer
	if is_instance_valid(console_layer):
		var prev_console_vis: bool = console_layer.visible
		console_layer.visible = true
		assert_false(
			SceneTransition.can_trigger_escape_guard(),
			"Global escape guard must not trigger while InGameConsole is visible.",
		)
		console_layer.visible = prev_console_vis


## Verifies GhostGirlFacePreview exposes an Exit to Main Menu button and Escape key hint.
func test_ghost_girl_face_preview_hud_has_exit_button_and_hint() -> void:
	var preview: Node = FACE_PREVIEW_SCENE.instantiate()
	assert_not_null(preview, "ghost_girl_face_preview.tscn should instantiate cleanly.")
	if preview == null:
		return

	var exit_btn: Button = preview.get_node_or_null("PreviewHUD/ExitButton") as Button
	assert_not_null(exit_btn, "PreviewHUD must contain an explicit ExitButton.")
	if exit_btn != null:
		assert_true(
			exit_btn.text.contains("Exit") or exit_btn.text.contains("Main Menu"),
			"ExitButton should clearly indicate returning to the Main Menu.",
		)

	var hud_label: Label = (
		preview.get_node_or_null("PreviewHUD/HudPanel/HudMargin/HudStack/HudLabel") as Label
	)
	assert_not_null(hud_label, "PreviewHUD must contain HudLabel.")
	if hud_label != null:
		assert_true(
			hud_label.text.contains("Esc"),
			"PreviewHUD HudLabel should include an Escape key hint.",
		)

	preview.free()
