## Unit tests for [GraphicsManager] verifying defaults, preset application, and diorama isolation.
class_name TestGraphicsManager
extends GutTest

const GRAPHICS_MANAGER_SCRIPT: GDScript = preload("res://core/graphics_manager.gd")

## The [Node] autoload instance under test.
var graphics: Node = null


## Sets up a clean test instance and resets video settings to defaults before each test.
func before_each() -> void:
	print("TestGraphicsManager: before_each() setup.")
	@warning_ignore("unsafe_method_access")
	graphics = GRAPHICS_MANAGER_SCRIPT.new()
	add_child_autofree(graphics)
	graphics.call("reset_to_defaults")


## Verifies that resetting to defaults initializes the canonical "High" preset.
func test_reset_to_defaults_loads_high_preset() -> void:
	print("TestGraphicsManager: test_reset_to_defaults_loads_high_preset() called.")
	var preset: Variant = graphics.call("get_setting", "preset", "")
	var sdfgi: Variant = graphics.call("get_setting", "sdfgi", "")
	var ssao: Variant = graphics.call("get_setting", "ssao", "")
	var ssi: Variant = graphics.call("get_setting", "ssi", "")
	var fog: Variant = graphics.call("get_setting", "volumetric_fog", "")
	var clouds: Variant = graphics.call("get_setting", "clouds", "")
	var aa_mode: Variant = graphics.call("get_setting", "aa_mode", "")
	var motion_blur: Variant = graphics.call("get_setting", "motion_blur", -1.0)
	var dof_enabled: Variant = graphics.call("get_setting", "dof_enabled", true)
	var lens_dirt_enabled: Variant = graphics.call("get_setting", "lens_dirt_enabled", false)
	var lens_dirt_intensity: Variant = graphics.call("get_setting", "lens_dirt_intensity", -1.0)

	assert_eq(preset, "High", "Default preset should be High.")
	assert_eq(sdfgi, "High", "High preset SDFGI should default to High.")
	assert_eq(ssao, "High", "High preset SSAO should default to High.")
	assert_eq(ssi, "Off", "High preset SSIL should default to Off when SDFGI is active.")
	assert_eq(fog, "High", "High preset Volumetric Fog should default to High.")
	assert_eq(clouds, "High", "High preset Clouds should default to High.")
	assert_eq(aa_mode, "TAA (Smooth)", "Default AA mode should be TAA (Smooth).")
	assert_eq(motion_blur, 0.0, "Default motion blur should be 0.0.")
	assert_eq(dof_enabled, false, "Default DoF should be disabled.")
	assert_eq(lens_dirt_enabled, true, "Default lens dirt should be enabled.")
	assert_eq(lens_dirt_intensity, 0.01, "Default lens dirt intensity should be 0.01.")


## Verifies that applying a preset updates the active configuration cache and persists it.
func test_apply_preset_updates_active_config() -> void:
	print("TestGraphicsManager: test_apply_preset_updates_active_config() called.")
	graphics.call("apply_preset", "Ultra")

	assert_eq(graphics.call("get_setting", "preset", ""), "Ultra", "Preset should update to Ultra.")
	assert_eq(graphics.call("get_setting", "sdfgi", ""), "High", "Ultra SDFGI should be High.")
	assert_eq(
		graphics.call("get_setting", "volumetric_fog", ""),
		"High",
		"Ultra Volumetric Fog should be High."
	)
	assert_eq(graphics.call("get_setting", "clouds", ""), "High", "Ultra Clouds should be High.")
	assert_eq(
		graphics.call("get_setting", "motion_blur", -1.0), 0.0, "Ultra Motion Blur should be 0.0."
	)
	assert_eq(
		graphics.call("get_setting", "dof_enabled", true), false, "Ultra DoF should be disabled."
	)


## Verifies that every master preset in [VideoConfig] defines the expected "clouds" tier.
func test_all_presets_contain_clouds_key() -> void:
	print("TestGraphicsManager: test_all_presets_contain_clouds_key() called.")
	var expected_map: Dictionary[String, String] = {
		"Low": "Off",
		"Medium": "Off",
		"High": "High",
		"Ultra": "High",
	}
	for preset_name: String in expected_map.keys():
		assert_true(VideoConfig.PRESETS.has(preset_name), "PRESETS must contain " + preset_name)
		var preset_dict: Dictionary = VideoConfig.PRESETS[preset_name] as Dictionary
		assert_true(
			preset_dict.has("clouds"), "Preset " + preset_name + " must contain 'clouds' key."
		)
		assert_eq(
			str(preset_dict["clouds"]),
			expected_map[preset_name],
			"Preset " + preset_name + " clouds tier should match spec."
		)


## Verifies that toggling diorama mode updates the isolation state flag.
func test_set_diorama_mode_toggles_isolation() -> void:
	print("TestGraphicsManager: test_set_diorama_mode_toggles_isolation() called.")
	graphics.call("set_diorama_mode", true)
	@warning_ignore("unsafe_call_argument")
	assert_true(graphics.get("is_diorama_active"), "Diorama mode should be active.")

	graphics.call("set_diorama_mode", false)
	@warning_ignore("unsafe_call_argument")
	assert_false(graphics.get("is_diorama_active"), "Diorama mode should be inactive.")


## Verifies zero-density environments force volumetric fog off while positive density honors config.
func test_volumetric_fog_disables_zero_density_environments() -> void:
	print("TestGraphicsManager: test_volumetric_fog_disables_zero_density_environments() called.")
	var we: WorldEnvironment = WorldEnvironment.new()
	var env: Environment = Environment.new()
	env.volumetric_fog_density = 0.0
	env.volumetric_fog_enabled = true
	we.environment = env
	add_child_autofree(we)

	var config: Dictionary = {
		"volumetric_fog": "High",
	}
	VideoApplier.apply_to_world_environment(we, config)

	assert_false(
		we.environment.volumetric_fog_enabled,
		"Zero-density environment must force volumetric fog off to avoid wasted GPU compute."
	)
	assert_eq(
		we.environment.volumetric_fog_density, 0.0, "Authored zero fog density must be preserved."
	)

	we.environment.volumetric_fog_density = 0.02
	VideoApplier.apply_to_world_environment(we, config)
	assert_true(
		we.environment.volumetric_fog_enabled,
		"Positive-density environment should enable volumetric fog when setting is High."
	)

	config["volumetric_fog"] = "Off"
	VideoApplier.apply_to_world_environment(we, config)
	assert_false(
		we.environment.volumetric_fog_enabled,
		"Volumetric fog should be disabled when setting is Off."
	)


## Verifies that resolution scale can be set independently and applied to viewport.
func test_resolution_scale_applies_correctly() -> void:
	print("TestGraphicsManager: test_resolution_scale_applies_correctly() called.")
	graphics.call("set_setting", "fsr_mode", "Disabled (Native)")
	graphics.call("set_setting", "resolution_scale", 0.7)

	var sub_vp: SubViewport = SubViewport.new()
	add_child_autofree(sub_vp)

	var active_cfg: Variant = graphics.get("active_config")
	if active_cfg is Dictionary:
		VideoApplier.apply_diorama_preview(sub_vp, active_cfg)
		assert_eq(
			sub_vp.scaling_3d_mode,
			Viewport.SCALING_3D_MODE_BILINEAR,
			"Scaling mode should be Bilinear when FSR is Disabled."
		)
		assert_almost_eq(
			sub_vp.scaling_3d_scale, 0.7, 0.001, "Scaling scale should match resolution scale."
		)


## Verifies that a SubViewport Camera3D without a compositor gets an empty compositor assigned.
func test_subviewport_camera_gets_empty_compositor() -> void:
	print("TestGraphicsManager: test_subviewport_camera_gets_empty_compositor() called.")
	var sub_vp: SubViewport = SubViewport.new()
	add_child_autofree(sub_vp)

	var cam: Camera3D = Camera3D.new()
	sub_vp.add_child(cam)

	assert_not_null(cam.compositor, "SubViewport camera should receive a non-null Compositor.")
	assert_eq(
		cam.compositor.compositor_effects.size(),
		0,
		"Assigned SubViewport camera compositor must have zero effects."
	)


## Verifies that a SubViewport Camera3D with its own compositor is left untouched.
func test_subviewport_camera_with_custom_compositor_is_untouched() -> void:
	print(
		"TestGraphicsManager: test_subviewport_camera_with_custom_compositor_is_untouched() called."
	)
	var sub_vp: SubViewport = SubViewport.new()
	add_child_autofree(sub_vp)

	var custom_comp: Compositor = Compositor.new()
	var cam: Camera3D = Camera3D.new()
	cam.compositor = custom_comp
	sub_vp.add_child(cam)

	assert_same(
		cam.compositor,
		custom_comp,
		"Camera with an existing custom Compositor must not be overwritten."
	)
