## Headless unit tests for [HumanizerBridge] optional-addon safety and contract checks.
class_name TestHumanizerBridgeHeadless
extends GutTest


## Verifies [HumanizerBridge] constants and non-crashing availability probes.
func test_availability_and_path_constants() -> void:
	assert_eq(HumanizerBridge.ADDON_ROOT, "res://addons/humanizer/")
	assert_true(HumanizerBridge.API_SCENE_PATH.begins_with(HumanizerBridge.ADDON_ROOT))
	var available: bool = HumanizerBridge.is_available()
	var has_scene: bool = HumanizerBridge.has_api_scene()
	if not available:
		assert_false(has_scene, "has_api_scene() must be false when Humanizer is unavailable.")
		assert_null(HumanizerBridge.load_api_scene())
		assert_false(HumanizerBridge.load_rigs())
		assert_false(HumanizerBridge.ensure_registry_loaded("age", "Body-Default"))
		assert_true(HumanizerBridge.get_rigs().is_empty())
		assert_true(HumanizerBridge.get_equipment().is_empty())
		assert_true(HumanizerBridge.get_targets().is_empty())
		assert_false(HumanizerBridge.has_rig("default-RETARGETED"))
		assert_false(HumanizerBridge.has_equipment("Body-Default"))
		assert_false(HumanizerBridge.has_target("age"))
	else:
		assert_true(HumanizerBridge.load_rigs())
		assert_true(HumanizerBridge.get_rigs() is Dictionary)


## Verifies [HumanizerBridge] factory and type-guard fallbacks when inputs are invalid or absent.
func test_factory_fallbacks_and_type_guards() -> void:
	assert_false(HumanizerBridge.is_rig_instance(null))
	assert_false(HumanizerBridge.is_rig_instance(42))
	assert_false(HumanizerBridge.is_rig_instance("not_a_rig"))
	assert_false(HumanizerBridge.is_rig_instance(RefCounted.new()))

	assert_null(
		HumanizerBridge.load_script(&"NonExistentHumanizerClass", "res://addons/humanizer/nope.gd")
	)
	assert_null(HumanizerBridge.build_character_body_sync(null))
	var async_body: CharacterBody3D = await HumanizerBridge.build_character_body_async(null)
	assert_null(async_body)

	if not HumanizerBridge.is_available():
		var empty_equip: Array[String] = []
		assert_null(
			HumanizerBridge.create_config(
				"default-RETARGETED", Color.WHITE, Color.BLACK, {}, "default", empty_equip
			)
		)
		assert_null(HumanizerBridge.create_humanizer())
		assert_null(HumanizerBridge.create_mhclo())
		assert_null(HumanizerBridge.create_equipment_type())

		var skel: Skeleton3D = Skeleton3D.new()
		add_child_autofree(skel)
		assert_null(HumanizerBridge.create_physical_skeleton(skel, [], 1, 1))
