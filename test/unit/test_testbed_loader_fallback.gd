## Unit tests verifying [DevTestbedLoader] asset detection and fallback scene routing.
class_name TestTestbedLoaderFallback
extends GutTest


## Verifies missing sentinel paths cause has_full_production_assets() to return false.
func test_has_full_production_assets_false_when_missing() -> void:
	var missing_sentinels: PackedStringArray = [
		"res://assets/nonexistent_sentinel_file.wav",
	]
	assert_false(
		DevTestbedLoader.has_full_production_assets(missing_sentinels),
		"has_full_production_assets() should return false when any sentinel file is missing.",
	)


## Verifies present sentinel paths cause has_full_production_assets() to return true.
func test_has_full_production_assets_true_when_present() -> void:
	var present_sentinels: PackedStringArray = [
		"res://assets/Bella_SDK_Logo.svg",
		"res://levels/fallback_blockout.tscn",
	]
	assert_true(
		DevTestbedLoader.has_full_production_assets(present_sentinels),
		"has_full_production_assets() should return true when all sentinel files exist.",
	)


## Verifies has_full_production_assets() returns false when a sentinel is an active stub in ledger.
func test_has_full_production_assets_false_when_sentinel_in_stub_ledger() -> void:
	var sentinel: String = "res://assets/Bella_SDK_Logo.svg"
	var present_sentinels: PackedStringArray = [sentinel]
	var ledger_path: String = "user://test_bellasdk_stub_state.json"
	var actual_sha256: String = FileAccess.get_sha256(sentinel)

	var matching_ledger: Dictionary = {
		"version": 1,
		"mode": "stubs",
		"files":
		{
			"assets/Bella_SDK_Logo.svg": {"sha256": actual_sha256, "kind": "stub"},
		},
	}
	var ledger_file: FileAccess = FileAccess.open(ledger_path, FileAccess.WRITE)
	assert_not_null(ledger_file, "Should be able to write temporary stub ledger in user://.")
	if ledger_file == null:
		return
	ledger_file.store_string(JSON.stringify(matching_ledger))
	ledger_file.close()

	assert_false(
		DevTestbedLoader.has_full_production_assets(present_sentinels, ledger_path),
		"has_full_production_assets() must return false when a sentinel is an active stub.",
	)

	var replaced_ledger: Dictionary = {
		"version": 1,
		"mode": "stubs",
		"files":
		{
			"assets/Bella_SDK_Logo.svg": {"sha256": "0".repeat(64), "kind": "stub"},
		},
	}
	var replaced_file: FileAccess = FileAccess.open(ledger_path, FileAccess.WRITE)
	if replaced_file != null:
		replaced_file.store_string(JSON.stringify(replaced_ledger))
		replaced_file.close()

	assert_true(
		DevTestbedLoader.has_full_production_assets(present_sentinels, ledger_path),
		"has_full_production_assets() should return true if a stub was replaced by a real asset.",
	)

	DirAccess.remove_absolute(ProjectSettings.globalize_path(ledger_path))


## Verifies dummy stub payloads return false even when no stub ledger exists on disk.
func test_has_full_production_assets_false_for_dummy_stub_payload_without_ledger() -> void:
	var missing_ledger: String = "user://nonexistent_bellasdk_stub_state.json"
	var dummy_scene_path: String = "user://test_dummy_sentinel.tscn"
	var scene_file: FileAccess = FileAccess.open(dummy_scene_path, FileAccess.WRITE)
	assert_not_null(scene_file, "Should be able to write temporary dummy scene in user://.")
	if scene_file == null:
		return
	scene_file.store_string('[gd_scene format=3]\n[node name="DummySubScene" type="Node3D"]\n')
	scene_file.close()

	assert_false(
		(
			DevTestbedLoader
			. has_full_production_assets(
				PackedStringArray([dummy_scene_path]),
				missing_ledger,
			)
		),
		"Dummy .tscn stub payload must return false even when the stub ledger is absent.",
	)

	var real_scene_file: FileAccess = FileAccess.open(dummy_scene_path, FileAccess.WRITE)
	if real_scene_file != null:
		real_scene_file.store_string('[gd_scene format=3]\n[node name="RealAsset" type="Node3D"]\n')
		real_scene_file.close()

	assert_true(
		(
			DevTestbedLoader
			. has_full_production_assets(
				PackedStringArray([dummy_scene_path]),
				missing_ledger,
			)
		),
		"Non-dummy .tscn sentinel should return true when the stub ledger is absent.",
	)

	DirAccess.remove_absolute(ProjectSettings.globalize_path(dummy_scene_path))


## Verifies fallback blockout scene loads and spawns a FallbackPlayer with ProceduralSkyMaterial.
func test_fallback_blockout_scene_is_self_contained() -> void:
	var packed: PackedScene = load("res://levels/fallback_blockout.tscn") as PackedScene
	assert_not_null(packed, "levels/fallback_blockout.tscn should load cleanly.")
	if packed == null:
		return

	var instance: Node = packed.instantiate()
	assert_not_null(instance, "levels/fallback_blockout.tscn should instantiate cleanly.")
	if instance == null:
		return
	add_child_autofree(instance)

	var player_node: Node = instance.get_node_or_null("Player")
	assert_true(
		player_node is FallbackPlayer,
		"Fallback blockout should contain a self-contained FallbackPlayer node.",
	)

	var env_node: WorldEnvironment = (
		instance.get_node_or_null("WorldEnvironment") as WorldEnvironment
	)
	assert_not_null(env_node, "Fallback blockout should contain a WorldEnvironment node.")
	if env_node != null and env_node.environment != null and env_node.environment.sky != null:
		assert_true(
			env_node.environment.sky.sky_material is ProceduralSkyMaterial,
			"Fallback blockout sky should use ProceduralSkyMaterial.",
		)


## Helper loading levels/testbed_loader.tscn once to satisfy gdlint duplicated-load.
func _load_testbed_loader_scene() -> PackedScene:
	return load("res://levels/testbed_loader.tscn") as PackedScene


## Verifies testbed_loader.tscn defaults to levels/sdk_starter.tscn when full assets are absent.
func test_testbed_loader_routes_to_sdk_starter_on_clean_clone() -> void:
	var loader_packed: PackedScene = _load_testbed_loader_scene()
	assert_not_null(loader_packed, "levels/testbed_loader.tscn should load cleanly.")
	if loader_packed == null:
		return

	var loader_node: Node = loader_packed.instantiate()
	assert_true(loader_node is DevTestbedLoader)
	if not (loader_node is DevTestbedLoader):
		if is_instance_valid(loader_node):
			loader_node.free()
		return

	var loader: DevTestbedLoader = loader_node as DevTestbedLoader
	assert_eq(
		loader.fallback_scene_path,
		"res://levels/sdk_starter.tscn",
		"testbed_loader.tscn should configure levels/sdk_starter.tscn as fallback_scene_path.",
	)
	if FileAccess.file_exists(DevTestbedLoader.STUB_LEDGER_PATH):
		assert_false(
			DevTestbedLoader.has_full_production_assets(),
			"Stubbed checkout must not report full production assets present.",
		)
		assert_eq(
			loader.resolve_launch_scene_path(),
			"res://levels/sdk_starter.tscn",
			"Stubbed checkout should resolve launch path to levels/sdk_starter.tscn.",
		)
	elif not DevTestbedLoader.has_full_production_assets():
		assert_eq(
			loader.resolve_launch_scene_path(),
			"res://levels/sdk_starter.tscn",
			"Clean clone should resolve launch path to levels/sdk_starter.tscn.",
		)
	loader.free()


## Verifies DevTestbedLoader routes exported release builds to ui/main_menu.tscn.
func test_testbed_loader_routes_release_builds_to_main_menu() -> void:
	var loader_packed: PackedScene = _load_testbed_loader_scene()
	assert_not_null(loader_packed, "levels/testbed_loader.tscn should load cleanly.")
	if loader_packed == null:
		return

	var loader_node: Node = loader_packed.instantiate()
	assert_true(loader_node is DevTestbedLoader)
	if not (loader_node is DevTestbedLoader):
		if is_instance_valid(loader_node):
			loader_node.free()
		return

	var loader: DevTestbedLoader = loader_node as DevTestbedLoader
	assert_eq(
		DevTestbedLoader.DEFAULT_RELEASE_SCENE_PATH,
		"res://ui/main_menu.tscn",
		"DEFAULT_RELEASE_SCENE_PATH should target res://ui/main_menu.tscn.",
	)
	assert_eq(
		loader.release_scene_path,
		"res://ui/main_menu.tscn",
		"testbed_loader.tscn should default release_scene_path to res://ui/main_menu.tscn.",
	)
	assert_eq(
		loader.resolve_boot_scene_path(false),
		"res://ui/main_menu.tscn",
		"Exported release builds should route to res://ui/main_menu.tscn.",
	)
	assert_eq(
		loader.resolve_boot_scene_path(true),
		loader.resolve_launch_scene_path(),
		"Debug builds should preserve testbed/starter launch routing.",
	)
	loader.free()


## Verifies ui/main_menu.tscn loads cleanly without hard references to gitignored textures.
func test_main_menu_scene_loads_without_gitignored_textures() -> void:
	var menu_path: String = "res://ui/main_menu.tscn"
	var deps: PackedStringArray = ResourceLoader.get_dependencies(menu_path)
	for dep: String in deps:
		assert_false(
			dep.contains("Key_art.PNG"),
			"ui/main_menu.tscn must not hard-reference gitignored Key_art.PNG.",
		)
		assert_false(
			dep.contains("MainMenuPlate.png"),
			"ui/main_menu.tscn must not hard-reference gitignored MainMenuPlate.png.",
		)

	var menu_packed: PackedScene = load(menu_path) as PackedScene
	assert_not_null(menu_packed, "res://ui/main_menu.tscn should load cleanly.")
	if menu_packed == null:
		return

	var menu_node: Node = menu_packed.instantiate()
	assert_not_null(menu_node, "res://ui/main_menu.tscn should instantiate cleanly.")
	if menu_node == null:
		return
	add_child_autofree(menu_node)

	var bg_panel: Panel = menu_node.get_node_or_null("Background") as Panel
	assert_not_null(bg_panel, "ui/main_menu.tscn should contain a Background Panel.")
	if bg_panel != null:
		assert_not_null(
			bg_panel.get_theme_stylebox(&"panel"),
			"Background Panel should have a valid stylebox.",
		)

	var plate: TextureRect = (
		menu_node.get_node_or_null("PlateCenterContainer/MarginContainer/PlateContainer/MetalPlate")
		as TextureRect
	)
	assert_not_null(plate, "ui/main_menu.tscn should contain a MetalPlate TextureRect.")
	if plate != null:
		assert_not_null(
			plate.texture,
			"MetalPlate should resolve either MainMenuPlate.png or a cached fallback texture.",
		)


## Verifies ARKitSingleton is absent from global autoloads and gated to editor/debug runs.
func test_arkit_singleton_absent_from_global_autoloads() -> void:
	assert_false(
		ProjectSettings.has_setting("autoload/ARKitSingleton"),
		"ARKitSingleton must not be registered as a global autoload in project.godot.",
	)
	assert_false(
		OptionalAddonBootstrapper.should_register_debug_addons(false, false),
		"Release builds must not register debug/editor-only addons such as ARKitSingleton.",
	)
	assert_true(
		OptionalAddonBootstrapper.should_register_debug_addons(false, true),
		"Debug builds should register debug/editor-only addons such as ARKitSingleton.",
	)
	assert_true(
		OptionalAddonBootstrapper.should_register_debug_addons(true, false),
		"Editor runs should register debug/editor-only addons such as ARKitSingleton.",
	)


## Verifies DevTestbedLoader._exit_tree() cancels pending deferred launches cleanly.
func test_testbed_loader_exit_tree_cancels_deferred_launch() -> void:
	var loader: DevTestbedLoader = DevTestbedLoader.new()
	loader.auto_launch_in_debug = false
	add_child(loader)
	assert_false(loader._launch_cancelled, "Fresh mounted loader should not be cancelled.")

	remove_child(loader)
	assert_true(
		loader._launch_cancelled,
		"Exiting the scene tree must mark pending deferred launches as cancelled.",
	)
	assert_eq(
		loader.get_threaded_load_paths().size(),
		0,
		"Loader without an active LoadingScreen should report no threaded load paths.",
	)
	loader.free()
