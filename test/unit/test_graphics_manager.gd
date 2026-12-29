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
	var tonemap_mode: Variant = graphics.call("get_setting", "tonemap_mode", "")
	var motion_blur: Variant = graphics.call("get_setting", "motion_blur", -1.0)
	var dof_enabled: Variant = graphics.call("get_setting", "dof_enabled", true)
	var lens_dirt_enabled: Variant = graphics.call("get_setting", "lens_dirt_enabled", false)
	var lens_dirt_intensity: Variant = graphics.call("get_setting", "lens_dirt_intensity", -1.0)
	var contact_shadows: Variant = graphics.call("get_setting", "contact_shadows", false)

	assert_eq(preset, "High", "Default preset should be High.")
	assert_eq(sdfgi, "Medium", "High preset SDFGI should default to Medium for 60 FPS.")
	assert_eq(ssao, "Medium", "High preset SSAO should default to Medium for 60 FPS.")
	assert_eq(ssi, "Off", "High preset SSIL should default to Off when SDFGI is active.")
	assert_eq(fog, "Medium", "High preset Volumetric Fog should default to Medium for 60 FPS.")
	assert_eq(clouds, "Medium", "High preset Clouds should default to Medium for 60 FPS.")
	assert_eq(aa_mode, "SMAA (Balanced)", "Default AA mode should be SMAA (Balanced).")
	assert_eq(tonemap_mode, "AgX", "Default tonemap mode should be AgX.")
	assert_eq(motion_blur, 0.0, "Default motion blur should be 0.0.")
	assert_eq(dof_enabled, false, "Default DoF should be disabled.")
	assert_eq(lens_dirt_enabled, true, "Default lens dirt should be enabled.")
	assert_eq(lens_dirt_intensity, 0.01, "Default lens dirt intensity should be 0.01.")
	assert_eq(contact_shadows, true, "High preset Contact Shadows should default to true.")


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


## Verifies that applying the "Low" preset disables lens dirt while "High" defaults stay enabled.
func test_apply_low_preset_disables_lens_dirt() -> void:
	print("TestGraphicsManager: test_apply_low_preset_disables_lens_dirt() called.")
	assert_eq(
		graphics.call("get_setting", "lens_dirt_enabled", false),
		true,
		"High default lens_dirt_enabled should remain true."
	)
	assert_almost_eq(
		float(graphics.call("get_setting", "lens_dirt_intensity", -1.0)),
		0.01,
		0.0001,
		"High default lens_dirt_intensity should remain 0.01."
	)

	graphics.call("apply_preset", "Low")

	assert_eq(graphics.call("get_setting", "preset", ""), "Low", "Preset should update to Low.")
	assert_eq(
		graphics.call("get_setting", "lens_dirt_enabled", true),
		false,
		"Low preset must disable lens_dirt_enabled."
	)
	assert_almost_eq(
		float(graphics.call("get_setting", "lens_dirt_intensity", -1.0)),
		0.0,
		0.0001,
		"Low preset must set lens_dirt_intensity to 0.0."
	)


## Verifies that every master preset in [VideoConfig] defines the expected "clouds" tier.
func test_all_presets_contain_clouds_key() -> void:
	print("TestGraphicsManager: test_all_presets_contain_clouds_key() called.")
	var expected_map: Dictionary[String, String] = {
		"Low": "Off",
		"Medium": "Off",
		"High": "Medium",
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


## Verifies that every master preset in [VideoConfig] defines the expected "contact_shadows" flag.
func test_all_presets_contain_contact_shadows_key() -> void:
	print("TestGraphicsManager: test_all_presets_contain_contact_shadows_key() called.")
	var expected_map: Dictionary[String, bool] = {
		"Low": false,
		"Medium": false,
		"High": true,
		"Ultra": true,
	}
	for preset_name: String in expected_map.keys():
		assert_true(VideoConfig.PRESETS.has(preset_name), "PRESETS must contain " + preset_name)
		var raw_preset: Variant = VideoConfig.PRESETS[preset_name]
		assert_true(raw_preset is Dictionary, "Preset " + preset_name + " must be a Dictionary.")
		if raw_preset is Dictionary:
			var preset_dict: Dictionary = raw_preset
			assert_true(
				preset_dict.has("contact_shadows"),
				"Preset " + preset_name + " must contain 'contact_shadows' key."
			)
			var raw_val: Variant = preset_dict["contact_shadows"]
			assert_eq(
				raw_val,
				expected_map[preset_name],
				"Preset " + preset_name + " contact_shadows should match spec."
			)


## Verifies [method VideoApplier.apply_to_light] toggles contact shadows on [DirectionalLight3D].
func test_apply_to_light_toggles_contact_shadows() -> void:
	print("TestGraphicsManager: test_apply_to_light_toggles_contact_shadows() called.")
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	add_child_autofree(sun)

	var cfg_on: Dictionary = {
		"shadow_quality": "High (Smooth)",
		"dynamic_light_shadows": true,
		"contact_shadows": true,
	}
	VideoApplier.apply_to_light(sun, cfg_on, false)
	assert_true(
		sun.shadow_contact_shadows_allow,
		"Gameplay directional light should enable contact shadows when both flags are true."
	)

	var cfg_off: Dictionary = {
		"shadow_quality": "High (Smooth)",
		"dynamic_light_shadows": true,
		"contact_shadows": false,
	}
	VideoApplier.apply_to_light(sun, cfg_off, false)
	assert_false(
		sun.shadow_contact_shadows_allow,
		"Gameplay directional light should disable contact shadows when contact_shadows is false."
	)

	var cfg_no_dyn: Dictionary = {
		"shadow_quality": "High (Smooth)",
		"dynamic_light_shadows": false,
		"contact_shadows": true,
	}
	VideoApplier.apply_to_light(sun, cfg_no_dyn, false)
	assert_false(
		sun.shadow_contact_shadows_allow,
		"Contact shadows must disable when dynamic_light_shadows is false."
	)

	VideoApplier.apply_to_light(sun, cfg_on, true)
	assert_true(
		sun.shadow_contact_shadows_allow,
		"Diorama directional light should also enable contact shadows when enabled."
	)


## Verifies contact shadows toggle on OmniLight3D and SpotLight3D and survive Low->High.
func test_positional_light_contact_shadows_and_low_high_restore() -> void:
	var omni: OmniLight3D = OmniLight3D.new()
	omni.shadow_enabled = true
	add_child_autofree(omni)

	var spot: SpotLight3D = SpotLight3D.new()
	spot.shadow_enabled = true
	add_child_autofree(spot)

	var non_shadow_omni: OmniLight3D = OmniLight3D.new()
	non_shadow_omni.shadow_enabled = false
	add_child_autofree(non_shadow_omni)

	var cfg_med: Dictionary = VideoConfig.PRESETS["Medium"] as Dictionary
	VideoApplier.apply_to_light(omni, cfg_med, false)
	VideoApplier.apply_to_light(spot, cfg_med, false)
	VideoApplier.apply_to_light(non_shadow_omni, cfg_med, false)
	assert_false(
		omni.shadow_contact_shadows_allow,
		"Medium preset must disable contact shadows on OmniLight3D."
	)
	assert_false(
		spot.shadow_contact_shadows_allow,
		"Medium preset must disable contact shadows on SpotLight3D."
	)
	assert_false(
		non_shadow_omni.shadow_contact_shadows_allow,
		"Non-shadow OmniLight3D must disable contact shadows."
	)

	var cfg_low: Dictionary = VideoConfig.PRESETS["Low"] as Dictionary
	VideoApplier.apply_to_light(omni, cfg_low, false)
	VideoApplier.apply_to_light(spot, cfg_low, false)
	assert_false(omni.shadow_enabled, "Low preset disables positional shadows.")
	assert_false(spot.shadow_enabled, "Low preset disables spot shadows.")

	var cfg_high: Dictionary = VideoConfig.PRESETS["High"] as Dictionary
	VideoApplier.apply_to_light(omni, cfg_high, false)
	VideoApplier.apply_to_light(spot, cfg_high, false)
	assert_true(
		omni.shadow_enabled,
		"Switching Low->High must restore authored shadow_enabled on OmniLight3D."
	)
	assert_true(
		spot.shadow_enabled,
		"Switching Low->High must restore authored shadow_enabled on SpotLight3D."
	)
	assert_true(
		omni.shadow_contact_shadows_allow,
		"High preset must enable contact shadows on shadow-casting OmniLight3D."
	)
	assert_true(
		spot.shadow_contact_shadows_allow,
		"High preset must enable contact shadows on shadow-casting SpotLight3D."
	)


## Verifies Godot 4.8 upgrades: SMAA, FSR 1.0, AgX contrast, PSSM splits, and iGPU detection.
func test_godot_48_upgrades_and_preset_consistency() -> void:
	assert_true(VideoConfig.AA_MODES.has("SMAA (Balanced)"), "AA_MODES must expose SMAA.")
	assert_eq(
		VideoConfig.resolve_scaling_3d_mode("FSR 1.0 Quality"),
		Viewport.SCALING_3D_MODE_FSR,
		"FSR 1.0 label must map to SCALING_3D_MODE_FSR."
	)
	assert_eq(
		VideoConfig.resolve_scaling_3d_mode("Quality"),
		Viewport.SCALING_3D_MODE_FSR2,
		"FSR 2.2 label must map to SCALING_3D_MODE_FSR2."
	)
	assert_eq(
		VideoConfig.detect_recommended_preset("AMD Radeon 780M Phoenix"),
		"Medium",
		"Phoenix iGPU should recommend Medium preset."
	)
	assert_eq(
		VideoConfig.detect_recommended_preset("Intel(R) UHD Graphics 770"),
		"Medium",
		"Intel UHD iGPU should recommend Medium preset."
	)
	assert_eq(
		VideoConfig.detect_recommended_preset("NVIDIA GeForce RTX 4070 Laptop GPU"),
		"High",
		"Discrete RTX 4070 Laptop GPU should recommend High preset."
	)

	var med_preset: Dictionary = VideoConfig.PRESETS["Medium"] as Dictionary
	assert_eq(
		float(med_preset["motion_blur"]), 0.0, "Medium preset must not enable stray motion blur."
	)
	var ultra_preset: Dictionary = VideoConfig.PRESETS["Ultra"] as Dictionary
	assert_eq(
		str(ultra_preset["ssi"]), "Off", "Ultra preset must keep SSIL Off while SDFGI is active."
	)

	var sun: DirectionalLight3D = DirectionalLight3D.new()
	add_child_autofree(sun)
	var cfg_med_sun: Dictionary = med_preset.duplicate()
	cfg_med_sun["preset"] = "Medium"
	VideoApplier.apply_to_light(sun, cfg_med_sun, false)
	assert_eq(
		sun.directional_shadow_mode,
		DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS,
		"Medium preset should use 2-split PSSM."
	)
	assert_false(sun.directional_shadow_blend_splits, "Medium preset disables split blending.")

	var cfg_high_sun: Dictionary = (VideoConfig.PRESETS["High"] as Dictionary).duplicate()
	cfg_high_sun["preset"] = "High"
	VideoApplier.apply_to_light(sun, cfg_high_sun, false)
	assert_eq(
		sun.directional_shadow_mode,
		DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS,
		"High preset should use 4-split PSSM."
	)
	assert_true(sun.directional_shadow_blend_splits, "High preset enables split blending.")

	var we: WorldEnvironment = WorldEnvironment.new()
	var env: Environment = Environment.new()
	env.volumetric_fog_density = 0.02
	env.volumetric_fog_temporal_reprojection_amount = 0.9
	we.environment = env
	add_child_autofree(we)
	VideoApplier.apply_to_world_environment(we, {"tonemap_mode": "AgX", "volumetric_fog": "High"})
	assert_eq(we.environment.tonemap_mode, Environment.TONE_MAPPER_AGX)
	assert_almost_eq(we.environment.tonemap_agx_contrast, 1.25, 0.001)
	assert_almost_eq(
		we.environment.volumetric_fog_temporal_reprojection_amount,
		0.55,
		0.001,
		"Volumetric fog temporal reprojection must be capped at 0.55."
	)


## Verifies VideoApplier keeps volumetric fog enabled on zero-density envs during active smoke.
func test_volumetric_fog_stays_enabled_during_active_smoke() -> void:
	var smoke_mgr: Node = get_tree().root.get_node_or_null("SmokeManager")
	if not is_instance_valid(smoke_mgr) or not smoke_mgr.has_method(&"has_active_volumetric_smoke"):
		return
	smoke_mgr.call(&"clear_all")

	var we: WorldEnvironment = WorldEnvironment.new()
	var env: Environment = Environment.new()
	env.volumetric_fog_density = 0.0
	we.environment = env
	add_child_autofree(we)

	var fog_zone: FogVolume = FogVolume.new()
	add_child_autofree(fog_zone)
	smoke_mgr.call(&"register_zone", fog_zone)
	assert_true(
		bool(smoke_mgr.call(&"has_active_volumetric_smoke")),
		"SmokeManager must report active volumetric smoke after register_zone."
	)

	VideoApplier.apply_to_world_environment(we, {"volumetric_fog": "Off"})
	assert_true(
		we.environment.volumetric_fog_enabled,
		"Active smoke must keep volumetric_fog_enabled=true even on zero-density env / fog Off."
	)

	smoke_mgr.call(&"unregister_zone", fog_zone)
	smoke_mgr.call(&"clear_all")
	VideoApplier.apply_to_world_environment(we, {"volumetric_fog": "Off"})
	assert_false(
		we.environment.volumetric_fog_enabled, "Volumetric fog should turn off once smoke clears."
	)


## Verifies capture_display_snapshot records all 9 display transaction keys.
func test_capture_display_snapshot_contains_all_required_keys() -> void:
	var raw_snapshot: Variant = graphics.call("capture_display_snapshot")
	assert_true(raw_snapshot is Dictionary, "Snapshot must be a Dictionary.")
	var snapshot: Dictionary = raw_snapshot as Dictionary
	var expected_keys: Array[String] = [
		"display_mode",
		"display_mode_user_set",
		"screen_index",
		"resolution_x",
		"resolution_y",
		"resolution_user_set",
		"vsync_mode",
		"fps_limit",
		"ui_scale",
	]
	for key: String in expected_keys:
		assert_true(snapshot.has(key), "Display snapshot must contain key: " + key)


## Verifies begin_display_transaction applies live without saving until confirm_display_transaction.
func test_display_transaction_confirm_persists_only_on_confirm() -> void:
	var saved_mode_before: int = GlobalSettings.get_setting_int(
		"Settings", "display_mode", VideoConfig.DEFAULT_DISPLAY
	)
	var saved_scale_before: float = GlobalSettings.get_setting_float(
		"Settings", "ui_scale", VideoConfig.DEFAULT_UI_SCALE
	)

	var started_seconds: Array[int] = []
	var confirmed_count: Array[int] = [0]
	Signal(graphics, &"display_revert_started").connect(
		func(secs: int) -> void: started_seconds.append(secs)
	)
	Signal(graphics, &"display_transaction_confirmed").connect(
		func() -> void: confirmed_count[0] += 1
	)

	var pending_tx: Dictionary = {
		"display_mode": DisplayServer.WINDOW_MODE_WINDOWED,
		"screen_index": 1,
		"resolution_x": 1280,
		"resolution_y": 720,
		"vsync_mode": DisplayServer.VSYNC_ENABLED,
		"fps_limit": 120,
		"ui_scale": 1.5,
	}
	graphics.call("begin_display_transaction", pending_tx)

	assert_true(
		bool(graphics.call("has_pending_display_transaction")),
		"Pending display transaction should be active after begin_display_transaction."
	)
	assert_eq(started_seconds, [15], "display_revert_started should emit 15 seconds.")
	assert_eq(
		graphics.call("get_setting", "display_mode", -1),
		DisplayServer.WINDOW_MODE_WINDOWED,
		"Active config should reflect candidate display_mode live."
	)
	assert_almost_eq(
		float(graphics.call("get_setting", "ui_scale", 0.0)),
		1.5,
		0.001,
		"Active config should reflect candidate ui_scale live."
	)
	assert_eq(
		GlobalSettings.get_setting_int("Settings", "display_mode", VideoConfig.DEFAULT_DISPLAY),
		saved_mode_before,
		"GlobalSettings must not persist unconfirmed display_mode before confirm."
	)
	assert_almost_eq(
		GlobalSettings.get_setting_float("Settings", "ui_scale", VideoConfig.DEFAULT_UI_SCALE),
		saved_scale_before,
		0.001,
		"GlobalSettings must not persist unconfirmed ui_scale before confirm."
	)

	graphics.call("confirm_display_transaction")

	assert_false(
		bool(graphics.call("has_pending_display_transaction")),
		"Transaction should clear after confirm."
	)
	assert_eq(confirmed_count[0], 1, "display_transaction_confirmed should emit once.")
	assert_eq(
		GlobalSettings.get_setting_int("Settings", "display_mode", -1),
		DisplayServer.WINDOW_MODE_WINDOWED,
		"Confirmed display_mode must be persisted to GlobalSettings."
	)
	assert_eq(
		GlobalSettings.get_setting_int("Settings", "resolution_x", -1),
		1280,
		"Confirmed resolution_x must be persisted to GlobalSettings."
	)
	assert_almost_eq(
		GlobalSettings.get_setting_float("Settings", "ui_scale", 0.0),
		1.5,
		0.001,
		"Confirmed ui_scale must be persisted to GlobalSettings."
	)

	graphics.call("reset_to_defaults")


## Verifies rollback_display_transaction restores prior snapshot and leaves GlobalSettings intact.
func test_display_transaction_cancel_rollback_restores_snapshot() -> void:
	var orig_mode: int = int(graphics.call("get_setting", "display_mode", -1))
	var orig_res_x: int = int(graphics.call("get_setting", "resolution_x", -1))
	var orig_res_y: int = int(graphics.call("get_setting", "resolution_y", -1))
	var orig_scale: float = float(graphics.call("get_setting", "ui_scale", 1.0))

	var reverted_count: Array[int] = [0]
	Signal(graphics, &"display_transaction_reverted").connect(
		func() -> void: reverted_count[0] += 1
	)

	(
		graphics
		. call(
			"begin_display_transaction",
			{
				"display_mode": DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN,
				"screen_index": 2,
				"resolution_x": 640,
				"resolution_y": 480,
				"ui_scale": 2.5,
			}
		)
	)
	graphics.call("rollback_display_transaction")

	assert_false(
		bool(graphics.call("has_pending_display_transaction")),
		"Transaction should clear after rollback."
	)
	assert_eq(reverted_count[0], 1, "display_transaction_reverted should emit once.")
	assert_eq(
		int(graphics.call("get_setting", "display_mode", -1)),
		orig_mode,
		"Rollback must restore original display_mode."
	)
	assert_eq(
		int(graphics.call("get_setting", "resolution_x", -1)),
		orig_res_x,
		"Rollback must restore original resolution_x."
	)
	assert_eq(
		int(graphics.call("get_setting", "resolution_y", -1)),
		orig_res_y,
		"Rollback must restore original resolution_y."
	)
	assert_almost_eq(
		float(graphics.call("get_setting", "ui_scale", 0.0)),
		orig_scale,
		0.001,
		"Rollback must restore original ui_scale."
	)
	assert_almost_eq(
		GlobalSettings.get_setting_float("Settings", "ui_scale", 0.0),
		orig_scale,
		0.001,
		"GlobalSettings must remain unchanged after rollback."
	)


## Verifies revert timer uses PROCESS_MODE_ALWAYS, emits ticks, and auto-reverts on expiry.
func test_display_transaction_timeout_auto_reverts() -> void:
	var orig_res_x: int = int(graphics.call("get_setting", "resolution_x", -1))
	var ticks: Array[int] = []
	var reverted_count: Array[int] = [0]
	Signal(graphics, &"display_revert_tick").connect(func(secs: int) -> void: ticks.append(secs))
	Signal(graphics, &"display_transaction_reverted").connect(
		func() -> void: reverted_count[0] += 1
	)

	(
		graphics
		. call(
			"begin_display_transaction",
			{
				"resolution_x": 800,
				"resolution_y": 600,
				"ui_scale": 2.0,
			}
		)
	)

	var timer_node: Timer = graphics.get_node_or_null("DisplayRevertTimer") as Timer
	assert_not_null(timer_node, "DisplayRevertTimer must exist on GraphicsManager.")
	assert_eq(
		timer_node.process_mode,
		Node.PROCESS_MODE_ALWAYS,
		"DisplayRevertTimer must run with PROCESS_MODE_ALWAYS."
	)

	for _i: int in range(15):
		graphics.call("_on_display_revert_timer_tick")

	assert_eq(ticks.size(), 14, "Countdown should emit ticks for seconds 14 down to 1.")
	assert_eq(ticks[0], 14, "First tick should report 14 seconds left.")
	assert_eq(ticks[ticks.size() - 1], 1, "Last tick before rollback should report 1 second left.")
	assert_eq(reverted_count[0], 1, "Expiry at 0 seconds must trigger automatic rollback.")
	assert_false(
		bool(graphics.call("has_pending_display_transaction")),
		"Transaction must be inactive after timeout auto-rollback."
	)
	assert_eq(
		int(graphics.call("get_setting", "resolution_x", -1)),
		orig_res_x,
		"Timeout auto-rollback must restore original resolution_x."
	)


## Verifies CLI safe-mode display overrides update active_config without mutating GlobalSettings.
func test_apply_display_cli_overrides_does_not_overwrite_saved_config() -> void:
	(
		GlobalSettings
		. save_settings_bulk(
			"Settings",
			{
				"display_mode": DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN,
				"display_mode_user_set": true,
				"screen_index": 2,
				"resolution_x": 2560,
				"resolution_y": 1440,
				"resolution_user_set": true,
				"ui_scale": 2.5,
			},
			false
		)
	)
	graphics.call("load_from_disk")
	graphics.call("apply_display_cli_overrides", PackedStringArray(["--safe-display"]))

	assert_eq(
		int(graphics.call("get_setting", "display_mode", -1)),
		DisplayServer.WINDOW_MODE_WINDOWED,
		"--safe-display must force windowed mode in active_config."
	)
	assert_eq(
		int(graphics.call("get_setting", "screen_index", -1)),
		0,
		"--safe-display must force Monitor 1 (screen_index 0)."
	)
	assert_eq(
		int(graphics.call("get_setting", "resolution_x", -1)),
		1280,
		"--safe-display must force 1280 width."
	)
	assert_eq(
		int(graphics.call("get_setting", "resolution_y", -1)),
		720,
		"--safe-display must force 720 height."
	)
	assert_almost_eq(
		float(graphics.call("get_setting", "ui_scale", 0.0)),
		1.0,
		0.001,
		"--safe-display must force 1.0 ui_scale."
	)
	assert_eq(
		GlobalSettings.get_setting_int("Settings", "screen_index", -1),
		2,
		"CLI overrides must not overwrite persisted GlobalSettings values."
	)

	graphics.call("reset_to_defaults")


## Verifies VideoApplier.apply_to_light enables distance fade on non-shadow local lights
## derived from positional_shadow_distance without turning on shadow_enabled.
func test_apply_to_light_fades_non_shadow_local_lights_without_enabling_shadows() -> void:
	var omni: OmniLight3D = OmniLight3D.new()
	omni.shadow_enabled = false
	omni.distance_fade_enabled = false
	add_child_autofree(omni)

	var spot: SpotLight3D = SpotLight3D.new()
	spot.shadow_enabled = false
	spot.distance_fade_enabled = false
	add_child_autofree(spot)

	var config: Dictionary = {
		"shadow_quality": "High (Smooth)",
		"dynamic_light_shadows": true,
		"contact_shadows": true,
		"positional_shadow_distance": 36.0,
	}
	VideoApplier.apply_to_light(omni, config, false)
	VideoApplier.apply_to_light(spot, config, false)

	assert_false(omni.shadow_enabled, "Non-shadow OmniLight3D must not enable shadows.")
	assert_true(
		omni.distance_fade_enabled,
		"Non-shadow OmniLight3D must enable distance_fade_enabled at runtime."
	)
	assert_almost_eq(
		omni.distance_fade_begin,
		32.0,
		0.001,
		"Non-shadow OmniLight3D distance_fade_begin should derive from positional_shadow_distance."
	)
	assert_almost_eq(
		omni.distance_fade_length, 4.0, 0.001, "Non-shadow OmniLight3D fade length should be 4m."
	)

	assert_false(spot.shadow_enabled, "Non-shadow SpotLight3D must not enable shadows.")
	assert_true(
		spot.distance_fade_enabled,
		"Non-shadow SpotLight3D must enable distance_fade_enabled at runtime."
	)
	assert_almost_eq(
		spot.distance_fade_begin,
		32.0,
		0.001,
		"Non-shadow SpotLight3D distance_fade_begin should derive from positional_shadow_distance."
	)


## Verifies VideoApplier.apply_to_light leaves lights in ignore_global_video_settings untouched.
func test_apply_to_light_respects_ignore_global_video_settings() -> void:
	var omni: OmniLight3D = OmniLight3D.new()
	omni.shadow_enabled = false
	omni.distance_fade_enabled = false
	omni.distance_fade_begin = 15.0
	omni.add_to_group(&"ignore_global_video_settings")
	add_child_autofree(omni)

	var config: Dictionary = {
		"shadow_quality": "High (Smooth)",
		"dynamic_light_shadows": true,
		"positional_shadow_distance": 32.0,
	}
	VideoApplier.apply_to_light(omni, config, false)

	assert_false(
		omni.distance_fade_enabled, "Opted-out light must not have distance_fade_enabled modified."
	)
	assert_almost_eq(
		omni.distance_fade_begin,
		15.0,
		0.001,
		"Opted-out light must preserve its authored distance_fade_begin."
	)
	assert_false(omni.shadow_enabled, "Opted-out light must preserve shadow_enabled.")
