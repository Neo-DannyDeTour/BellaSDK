## Unit tests verifying [OptionalAddonBootstrapper] graceful optional addon mounting.
class_name TestOptionalAddonBootstrap
extends GutTest

## Instance of [OptionalAddonBootstrapper] under test.
var bootstrapper: OptionalAddonBootstrapper = null

## Isolated parent node acting as a mock scene root.
var mock_root: Node = null


## Sets up an isolated bootstrapper and mock root before each test.
func before_each() -> void:
	mock_root = Node.new()
	mock_root.name = "MockRoot"
	add_child_autofree(mock_root)

	bootstrapper = OptionalAddonBootstrapper.new()
	add_child_autofree(bootstrapper)


## Flushes deferred scene-tree additions and queue_free calls so no orphan nodes remain.
func after_each() -> void:
	await get_tree().process_frame
	await get_tree().process_frame


## Verifies missing optional addon paths return null without errors.
func test_missing_optional_addon_returns_null_gracefully() -> void:
	var missing_paths: PackedStringArray = [
		"res://addons/nonexistent_addon/does_not_exist.tscn",
		"res://addons/nonexistent_addon/does_not_exist.gd",
	]
	var mounted: Node = (
		bootstrapper
		. register_optional_addon(
			&"MissingAddon",
			missing_paths,
			mock_root,
		)
	)
	assert_null(mounted, "Missing optional addon should return null without crashing.")
	assert_false(
		bootstrapper.is_addon_registered(&"MissingAddon"),
		"Missing optional addon should not be marked registered.",
	)


## Verifies existing scene/script path is instantiated and mounted under target root.
func test_existing_optional_addon_mounts_under_target_root() -> void:
	var existing_paths: PackedStringArray = [
		"res://core/global.gd",
	]
	var mounted: Node = (
		bootstrapper
		. register_optional_addon(
			&"MockOptionalSingleton",
			existing_paths,
			mock_root,
		)
	)
	assert_not_null(mounted, "Existing script path should instantiate an optional singleton.")
	assert_true(
		bootstrapper.is_addon_registered(&"MockOptionalSingleton"),
		"Mounted optional singleton should be marked registered.",
	)
	await get_tree().process_frame
	assert_true(
		mock_root.has_node("MockOptionalSingleton"),
		"Mounted singleton should be attached to target root with its configured name.",
	)


## Verifies debug-only addon gating enables mounting in editor or debug builds only.
func test_should_register_debug_addons_gates_release_builds() -> void:
	assert_false(
		OptionalAddonBootstrapper.should_register_debug_addons(false, false),
		"Release non-editor builds must not register debug-only optional addons.",
	)
	assert_true(
		OptionalAddonBootstrapper.should_register_debug_addons(false, true),
		"Debug builds should register debug-only optional addons.",
	)
	assert_true(
		OptionalAddonBootstrapper.should_register_debug_addons(true, false),
		"Editor runs should register debug-only optional addons.",
	)
	assert_true(
		OptionalAddonBootstrapper.should_register_debug_addons(true, true),
		"Debug editor runs should register debug-only optional addons.",
	)


## Verifies GodotAntigravityRuntime is skipped in release builds and mounted in debug builds.
func test_godot_antigravity_runtime_mounts_only_in_debug_builds() -> void:
	var release_bootstrapper: OptionalAddonBootstrapper = OptionalAddonBootstrapper.new()
	autofree(release_bootstrapper)
	release_bootstrapper.bootstrap_optional_addons(mock_root, false, false)
	assert_false(
		release_bootstrapper.is_addon_registered(&"GodotAntigravityRuntime"),
		"GodotAntigravityRuntime must not be mounted in release builds.",
	)
	await get_tree().process_frame
	assert_false(
		mock_root.has_node("GodotAntigravityRuntime"),
		"Release bootstrap must not attach GodotAntigravityRuntime under target root.",
	)

	var debug_bootstrapper: OptionalAddonBootstrapper = OptionalAddonBootstrapper.new()
	autofree(debug_bootstrapper)
	debug_bootstrapper.bootstrap_optional_addons(mock_root, false, true)
	var runtime_path: String = OptionalAddonBootstrapper.GODOT_ANTIGRAVITY_RUNTIME_PATHS[0]
	if FileAccess.file_exists(runtime_path):
		assert_true(
			debug_bootstrapper.is_addon_registered(&"GodotAntigravityRuntime"),
			"Debug bootstrap should register GodotAntigravityRuntime when present on disk.",
		)
	else:
		assert_false(
			debug_bootstrapper.is_addon_registered(&"GodotAntigravityRuntime"),
			"Debug bootstrap should skip GodotAntigravityRuntime gracefully when absent.",
		)
