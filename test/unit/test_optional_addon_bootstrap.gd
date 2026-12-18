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
