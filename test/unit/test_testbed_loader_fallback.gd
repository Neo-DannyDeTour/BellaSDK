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
