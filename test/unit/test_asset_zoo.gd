## Unit tests for the Asset Zoo catalog discovery, entity freezing, and showcase scene boot.
class_name TestAssetZoo
extends GutTest

## Expected showcase scene path verified by the scene instantiation test.
const ASSET_ZOO_SCENE_PATH: String = "res://levels/asset_zoo.tscn"

## Excluded raw model prefix that must never appear in the Raw Models zone.
const EXCLUDED_PREFAB_MODELS_PREFIX: String = "res://assets/models/prefabs/"


## Verifies [AssetZooCatalog] discovers all 7 zones in order and each zone is non-empty.
func test_catalog_discovers_non_empty_zones() -> void:
	var zones: Array[AssetZooCatalog.ZoneData] = AssetZooCatalog.build_catalog()
	var expected_order: Array[String] = AssetZooCatalog.ZONE_ORDER
	assert_eq(
		zones.size(),
		expected_order.size(),
		"Catalog must return exactly %d zones." % expected_order.size(),
	)

	for idx: int in range(mini(zones.size(), expected_order.size())):
		var zone: AssetZooCatalog.ZoneData = zones[idx]
		assert_eq(
			zone.name,
			expected_order[idx],
			"Zone %d must be named '%s'." % [idx, expected_order[idx]],
		)
		assert_gt(
			zone.paths.size(),
			0,
			"Zone '%s' must contain at least one asset." % zone.name,
		)


## Verifies Raw Models excludes prefab sources and contains no duplicate paths globally.
func test_raw_models_excludes_prefabs_and_has_no_duplicates() -> void:
	var zones: Array[AssetZooCatalog.ZoneData] = AssetZooCatalog.build_catalog()
	var seen_global: Dictionary[String, bool] = {}
	var raw_zone: AssetZooCatalog.ZoneData = null

	for zone: AssetZooCatalog.ZoneData in zones:
		if zone.name == AssetZooCatalog.RAW_MODELS_ZONE:
			raw_zone = zone
		for asset_path: String in zone.paths:
			var key: String = asset_path.to_lower()
			assert_false(
				seen_global.has(key),
				"Duplicate catalog path detected: '%s'." % asset_path,
			)
			seen_global[key] = true

	assert_not_null(raw_zone, "Raw Models zone must be present in catalog.")
	if raw_zone == null:
		return

	var excluded_lower: String = EXCLUDED_PREFAB_MODELS_PREFIX.to_lower()
	for raw_path: String in raw_zone.paths:
		assert_false(
			raw_path.to_lower().begins_with(excluded_lower),
			(
				"Raw Models must exclude '%s' (found '%s')."
				% [EXCLUDED_PREFAB_MODELS_PREFIX, raw_path]
			),
		)


## Verifies [method AssetZooBuilder.freeze_entity_tree] disables physics, areas, cameras, and AI.
func test_freeze_entity_tree_disables_physics_and_processing() -> void:
	AssetZooBuilder.freeze_entity_tree(null)

	var root: Node3D = Node3D.new()
	root.process_mode = Node.PROCESS_MODE_INHERIT

	var rigid_body: RigidBody3D = RigidBody3D.new()
	rigid_body.freeze = false
	rigid_body.sleeping = false
	root.add_child(rigid_body)

	var area: Area3D = Area3D.new()
	area.monitoring = true
	area.monitorable = true
	root.add_child(area)

	var cam: Camera3D = Camera3D.new()
	cam.current = true
	root.add_child(cam)

	var timer: Timer = Timer.new()
	timer.autostart = true
	root.add_child(timer)

	AssetZooBuilder.freeze_entity_tree(root)

	assert_eq(
		root.process_mode,
		Node.PROCESS_MODE_DISABLED,
		"Root node process_mode must be PROCESS_MODE_DISABLED.",
	)
	assert_true(rigid_body.freeze, "RigidBody3D.freeze must be true after freezing.")
	assert_eq(
		rigid_body.process_mode,
		Node.PROCESS_MODE_DISABLED,
		"RigidBody3D process_mode must be PROCESS_MODE_DISABLED.",
	)
	assert_false(area.monitoring, "Area3D.monitoring must be false after freezing.")
	assert_false(area.monitorable, "Area3D.monitorable must be false after freezing.")
	assert_false(cam.current, "Camera3D.current must be false after freezing.")
	assert_false(timer.autostart, "Timer.autostart must be false after freezing.")

	root.free()


## Verifies [code]levels/asset_zoo.tscn[/code] loads and instantiates cleanly without errors.
func test_asset_zoo_scene_loads_and_instantiates() -> void:
	assert_true(
		ResourceLoader.exists(ASSET_ZOO_SCENE_PATH),
		"Scene '%s' must exist." % ASSET_ZOO_SCENE_PATH,
	)
	var packed: PackedScene = load(ASSET_ZOO_SCENE_PATH) as PackedScene
	assert_not_null(packed, "Scene '%s' must load as PackedScene." % ASSET_ZOO_SCENE_PATH)
	if packed == null:
		return

	var root: Node = packed.instantiate()
	assert_not_null(root, "Scene '%s' must instantiate cleanly." % ASSET_ZOO_SCENE_PATH)
	if root == null:
		return

	assert_true(root is Node3D, "AssetZoo root must be a Node3D.")
	var builder: AssetZooBuilder = null
	var hud: AssetZooHud = null
	for child: Node in root.get_children():
		if child is AssetZooBuilder:
			builder = child as AssetZooBuilder
		elif child is AssetZooHud:
			hud = child as AssetZooHud

	assert_not_null(builder, "AssetZoo scene must include an AssetZooBuilder child.")
	assert_not_null(hud, "AssetZoo scene must include an AssetZooHud child.")
	root.free()
