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


## Verifies should_register_debug_addons only enables debug addons in editor or debug builds.
func test_should_register_debug_addons_respects_editor_and_debug_flags() -> void:
	assert_false(
		OptionalAddonBootstrapper.should_register_debug_addons(false, false),
		"Release builds outside the editor must not register debug-only addons.",
	)
	assert_true(
		OptionalAddonBootstrapper.should_register_debug_addons(true, false),
		"Editor sessions should register debug-only addons.",
	)
	assert_true(
		OptionalAddonBootstrapper.should_register_debug_addons(false, true),
		"Debug builds should register debug-only addons.",
	)
	assert_true(
		OptionalAddonBootstrapper.should_register_debug_addons(true, true),
		"Editor debug sessions should register debug-only addons.",
	)


## Verifies release-mode bootstrap skips debug-only addons including GodotAntigravityRuntime.
func test_bootstrap_skips_debug_addons_when_disabled() -> void:
	var release_bootstrapper: OptionalAddonBootstrapper = OptionalAddonBootstrapper.new()
	autofree(release_bootstrapper)

	release_bootstrapper.bootstrap_optional_addons(mock_root, false)
	await get_tree().process_frame

	assert_false(
		release_bootstrapper.is_addon_registered(&"GodotAntigravityRuntime"),
		"Release bootstrap must not register GodotAntigravityRuntime.",
	)
	assert_false(
		release_bootstrapper.is_addon_registered(&"ARKitSingleton"),
		"Release bootstrap must not register ARKitSingleton.",
	)
	assert_false(
		mock_root.has_node("GodotAntigravityRuntime"),
		"Release bootstrap must not mount GodotAntigravityRuntime under root.",
	)


## Verifies debug-mode bootstrap mounts GodotAntigravityRuntime when its script exists on disk.
func test_bootstrap_mounts_antigravity_runtime_when_debug_enabled() -> void:
	assert_true(
		OptionalAddonBootstrapper.GODOT_ANTIGRAVITY_RUNTIME_PATHS.has(
			"res://addons/godot_antigravity_mcp/runtime/runtime_bridge.gd"
		),
		"OptionalAddonBootstrapper must target runtime_bridge.gd for GodotAntigravityRuntime.",
	)

	var debug_bootstrapper: OptionalAddonBootstrapper = OptionalAddonBootstrapper.new()
	autofree(debug_bootstrapper)

	debug_bootstrapper.bootstrap_optional_addons(mock_root, true)
	assert_true(
		debug_bootstrapper.is_addon_registered(&"GodotAntigravityRuntime"),
		"Debug bootstrap should register GodotAntigravityRuntime when the addon script exists.",
	)
	# Wait two frames so deferred add_child and runtime_bridge self-cleanup finish with 0 orphans.
	await get_tree().process_frame
	await get_tree().process_frame
