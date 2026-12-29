## Unit tests for [BakeLevelCulling] verifying AABB tiering, shadow gating, fade, and idempotency.
class_name TestBakeLevelCulling
extends GutTest


## Verifies small, medium, large, and landmark meshes receive deterministic visibility tiers.
func test_mesh_aabb_tiers_and_small_shadow_gating() -> void:
	var root: Node3D = Node3D.new()
	autofree(root)

	var small_mesh: MeshInstance3D = _make_box_mesh("CrateSmall", Vector3(0.8, 0.8, 0.8))
	var med_mesh: MeshInstance3D = _make_box_mesh("CabinetMedium", Vector3(2.5, 2.0, 1.0))
	var large_mesh: MeshInstance3D = _make_box_mesh("CraneLarge", Vector3(8.0, 4.0, 3.0))
	var landmark_mesh: MeshInstance3D = _make_box_mesh("TowerLandmark", Vector3(18.0, 10.0, 6.0))
	root.add_child(small_mesh)
	root.add_child(med_mesh)
	root.add_child(large_mesh)
	root.add_child(landmark_mesh)

	var stats: Dictionary[StringName, int] = BakeLevelCulling.bake_scene_root(root)

	assert_almost_eq(small_mesh.visibility_range_end, 30.0, 0.01, "Small prop should cull at 30m.")
	assert_almost_eq(
		small_mesh.visibility_range_end_margin, 5.0, 0.01, "Small prop margin should be 5m."
	)
	assert_eq(
		small_mesh.visibility_range_fade_mode,
		GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF,
		"Small prop should use VISIBILITY_RANGE_FADE_SELF."
	)
	assert_eq(
		small_mesh.cast_shadow,
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		"Small decorative prop should disable shadow casting."
	)

	assert_almost_eq(med_mesh.visibility_range_end, 55.0, 0.01, "Medium prop should cull at 55m.")
	assert_eq(
		med_mesh.cast_shadow,
		GeometryInstance3D.SHADOW_CASTING_SETTING_ON,
		"Medium prop must retain shadow casting."
	)

	assert_almost_eq(
		large_mesh.visibility_range_end, 100.0, 0.01, "Large prop should cull at 100m."
	)
	assert_eq(
		large_mesh.cast_shadow,
		GeometryInstance3D.SHADOW_CASTING_SETTING_ON,
		"Large prop must retain shadow casting."
	)

	assert_almost_eq(
		landmark_mesh.visibility_range_end,
		0.0,
		0.01,
		"Landmark mesh above 12m must not be auto-culled."
	)
	assert_eq(
		landmark_mesh.cast_shadow,
		GeometryInstance3D.SHADOW_CASTING_SETTING_ON,
		"Landmark mesh must retain shadow casting."
	)
	assert_eq(stats[&"meshes_culled"], 3, "Three non-landmark meshes should be culled.")
	assert_eq(stats[&"shadows_disabled"], 1, "Only the small prop should disable shadows.")


## Verifies author-set visibility_range_end, opt-out groups/meta, and structural meshes are kept.
func test_preserves_author_overrides_structural_and_opt_outs() -> void:
	var root: Node3D = Node3D.new()
	autofree(root)

	var authored: MeshInstance3D = _make_box_mesh("CustomProp", Vector3(0.5, 0.5, 0.5))
	authored.visibility_range_end = 77.0
	authored.add_to_group(&"keep_shadows")
	root.add_child(authored)

	var exempt_group: MeshInstance3D = _make_box_mesh("HeroBadge", Vector3(0.4, 0.4, 0.4))
	exempt_group.add_to_group(&"no_auto_cull")
	root.add_child(exempt_group)

	var exempt_meta: MeshInstance3D = _make_box_mesh("SpecialProp", Vector3(0.4, 0.4, 0.4))
	exempt_meta.set_meta(&"no_auto_cull", true)
	root.add_child(exempt_meta)

	var wall_mesh: MeshInstance3D = _make_box_mesh("ConcreteWallSegment", Vector3(1.0, 1.0, 0.2))
	root.add_child(wall_mesh)

	var stats: Dictionary[StringName, int] = BakeLevelCulling.bake_scene_root(root)

	assert_almost_eq(
		authored.visibility_range_end, 77.0, 0.01, "Author-set visibility_range_end must stay."
	)
	assert_eq(
		authored.cast_shadow,
		GeometryInstance3D.SHADOW_CASTING_SETTING_ON,
		"keep_shadows group must preserve shadow casting."
	)
	assert_almost_eq(
		exempt_group.visibility_range_end, 0.0, 0.01, "no_auto_cull group must not be culled."
	)
	assert_almost_eq(
		exempt_meta.visibility_range_end, 0.0, 0.01, "no_auto_cull metadata must not be culled."
	)
	assert_almost_eq(
		wall_mesh.visibility_range_end, 0.0, 0.01, "Structural wall mesh must not be culled."
	)
	assert_eq(
		wall_mesh.cast_shadow,
		GeometryInstance3D.SHADOW_CASTING_SETTING_ON,
		"Structural wall mesh must retain shadows."
	)
	assert_eq(stats[&"total_modified"], 0, "No exempt or authored nodes should be modified.")


## Verifies decals and local lights fade while DirectionalLight3D and opt-outs skip.
func test_decals_and_local_lights_fade_and_idempotency() -> void:
	var root: Node3D = Node3D.new()
	autofree(root)

	var decal: Decal = Decal.new()
	decal.name = "WallGrime"
	decal.size = Vector3(2.0, 1.0, 2.0)
	root.add_child(decal)

	var omni: OmniLight3D = OmniLight3D.new()
	omni.name = "RoomLamp"
	omni.omni_range = 8.0
	root.add_child(omni)

	var spot: SpotLight3D = SpotLight3D.new()
	spot.name = "HallSpot"
	spot.spot_range = 60.0
	spot.shadow_enabled = true
	root.add_child(spot)

	var ignored_omni: OmniLight3D = OmniLight3D.new()
	ignored_omni.name = "IgnoredLight"
	ignored_omni.add_to_group(&"ignore_global_video_settings")
	root.add_child(ignored_omni)

	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.name = "Sun"
	root.add_child(sun)

	var first: Dictionary[StringName, int] = BakeLevelCulling.bake_scene_root(root)
	assert_true(decal.distance_fade_enabled, "Decal must enable distance_fade_enabled.")
	assert_almost_eq(decal.distance_fade_begin, 30.0, 0.01, "Medium decal fades at 30m.")
	assert_true(omni.distance_fade_enabled, "OmniLight3D must enable distance_fade_enabled.")
	assert_almost_eq(omni.distance_fade_begin, 25.0, 0.01, "Small OmniLight3D fades at 25m.")
	assert_true(spot.distance_fade_enabled, "SpotLight3D must enable distance_fade_enabled.")
	assert_almost_eq(spot.distance_fade_begin, 60.0, 0.01, "60m SpotLight3D fades at 60m.")
	assert_false(
		ignored_omni.distance_fade_enabled,
		"ignore_global_video_settings light must not be modified."
	)
	assert_false(sun.distance_fade_enabled, "DirectionalLight3D must not be modified.")
	assert_eq(first[&"decals_faded"], 1, "One decal should be faded.")
	assert_eq(first[&"lights_faded"], 2, "Two local lights should be faded.")

	var second: Dictionary[StringName, int] = BakeLevelCulling.bake_scene_root(root)
	assert_eq(second[&"total_modified"], 0, "Second bake pass must be strictly idempotent.")


## Creates a [MeshInstance3D] backed by a [BoxMesh] of [param box_size].
func _make_box_mesh(node_name: String, box_size: Vector3) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = node_name
	var box: BoxMesh = BoxMesh.new()
	box.size = box_size
	mi.mesh = box
	return mi
