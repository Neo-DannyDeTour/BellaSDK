## Asset integration tests for Molotok thumbnail framing against full GLB factory shell geometry.
class_name TestMolotokAssets
extends GutTest


## Verifies thumbnail AABB calculation against the real wall_3m.glb scene geometry.
func test_thumbnail_renderer_wall_3m_glb_aabb() -> void:
	var packed: PackedScene = (
		ResourceLoader.load("res://environment/factory_shells/wall_3m.tscn") as PackedScene
	)
	assert_not_null(packed, "wall_3m.tscn should load for thumbnail framing test.")
	if packed == null:
		return

	var instance: Node = packed.instantiate()
	assert_not_null(instance, "wall_3m.tscn should instantiate for thumbnail framing test.")
	if instance == null:
		return

	var aabb_info: Dictionary = MolotokThumbnailRenderer.compute_node_aabb(instance)
	instance.free()

	var raw_valid: Variant = aabb_info.get("valid", false)
	var is_valid: bool = raw_valid if raw_valid is bool else false
	assert_true(is_valid, "compute_node_aabb should detect wall_3m visual geometry.")

	var raw_aabb: Variant = aabb_info.get("aabb", AABB())
	var bounds: AABB = raw_aabb if raw_aabb is AABB else AABB()
	assert_almost_eq(bounds.size.x, 3.0, 0.05, "wall_3m AABB width should be ~3.0m.")
	assert_almost_eq(bounds.size.y, 4.0, 0.05, "wall_3m AABB height should be ~4.0m.")
	assert_almost_eq(bounds.size.z, 0.5, 0.05, "wall_3m AABB depth should be ~0.5m.")
