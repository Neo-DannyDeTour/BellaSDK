## Regression tests for diorama sleep/wake reuse, single-pass indexing, and incremental node caches.
class_name TestDioramaSleepAndNodeCache
extends GutTest

const GRAPHICS_MANAGER_SCRIPT: GDScript = preload("res://core/graphics_manager.gd")


## Lightweight [OptionsRouter] subclass that builds a synthetic diorama in-memory for testing
## sleep, wake, purge, and single-pass indexing without requiring external production assets.
class TestableOptionsRouter:
	extends OptionsRouter

	var rebuild_count: int = 0
	var synthetic_diorama_factory: Callable = Callable()

	func is_diorama_available() -> bool:
		return true

	func _rebuild_diorama() -> void:
		if not is_instance_valid(diorama_viewport):
			return
		if is_instance_valid(_instantiated_diorama):
			_wake_diorama()
			return
		rebuild_count += 1
		if not diorama_viewport.is_in_group(&"diorama_viewport"):
			diorama_viewport.add_to_group(&"diorama_viewport")
		if not is_instance_valid(diorama_viewport.world_3d):
			diorama_viewport.world_3d = World3D.new()
		diorama_viewport.own_world_3d = true
		VideoApplier.configure_diorama_sandbox(diorama_viewport)
		if synthetic_diorama_factory.is_valid():
			_instantiated_diorama = synthetic_diorama_factory.call() as Node3D
			diorama_viewport.add_child(_instantiated_diorama)
		_neutralize_diorama_hotspots()
		_bind_diorama_textures()
		_is_diorama_sleeping = false
		diorama_viewport.disable_3d = false
		diorama_viewport.process_mode = Node.PROCESS_MODE_ALWAYS
		diorama_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE


## Minimal accessibility panel double tracking [_setup_diorama_cameras] calls on wake.
class MockAccessibilityPanel:
	extends Panel

	var setup_camera_calls: int = 0
	var routed_camera: Camera3D = null

	func _setup_diorama_cameras() -> void:
		setup_camera_calls += 1
		if is_instance_valid(routed_camera):
			routed_camera.process_mode = Node.PROCESS_MODE_ALWAYS
			routed_camera.make_current()


func _build_synthetic_diorama() -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "SettingsLevel"

	var we: WorldEnvironment = WorldEnvironment.new()
	we.name = "DioramaWorldEnv"
	var env: Environment = Environment.new()
	env.sdfgi_enabled = true
	env.volumetric_fog_enabled = true
	we.environment = env
	root.add_child(we)

	var body: StaticBody3D = StaticBody3D.new()
	body.name = "FloorBody"
	body.collision_layer = 3
	body.collision_mask = 5
	root.add_child(body)

	var light: DirectionalLight3D = DirectionalLight3D.new()
	light.name = "DioramaSun"
	root.add_child(light)

	var fog: FogVolume = FogVolume.new()
	fog.name = "DioramaFog"
	root.add_child(fog)

	var prop_mesh: MeshInstance3D = MeshInstance3D.new()
	prop_mesh.name = "PropMesh"
	root.add_child(prop_mesh)

	var cam_graphics: Camera3D = Camera3D.new()
	cam_graphics.name = "Camera_graphics"
	root.add_child(cam_graphics)

	var cam_default: Camera3D = Camera3D.new()
	cam_default.name = "Camera_default"
	var vision_mesh: MeshInstance3D = MeshInstance3D.new()
	vision_mesh.name = "VisionAssistMesh"
	cam_default.add_child(vision_mesh)
	root.add_child(cam_default)

	return root


func _add_owned_unique(router: Node, child: Node, node_name: String) -> void:
	child.name = node_name
	router.add_child(child)
	child.owner = router
	child.unique_name_in_owner = true


func _build_router_fixture() -> Dictionary:
	var router: TestableOptionsRouter = TestableOptionsRouter.new()
	router.synthetic_diorama_factory = _build_synthetic_diorama

	var video_panel: Panel = Panel.new()
	_add_owned_unique(router, video_panel, "VideoOptionsPanel")
	var video_disp: TextureRect = TextureRect.new()
	video_disp.name = "VideoDioramaDisplay"
	video_panel.add_child(video_disp)

	var audio_panel: Panel = Panel.new()
	_add_owned_unique(router, audio_panel, "AudioPanel")

	var gameplay_panel: Panel = Panel.new()
	_add_owned_unique(router, gameplay_panel, "GameplayPanel")

	var controls_panel: Panel = Panel.new()
	_add_owned_unique(router, controls_panel, "ControlsPanel")

	var access_panel: MockAccessibilityPanel = MockAccessibilityPanel.new()
	_add_owned_unique(router, access_panel, "AccessibilityPanel")
	var access_disp: TextureRect = TextureRect.new()
	access_disp.name = "AccessDioramaDisplay"
	access_panel.add_child(access_disp)

	for btn_name: String in [
		"VideoButton",
		"AudioButton",
		"GameplayButton",
		"ControlsButton",
		"AccessibilityButton",
		"MasterBackButton",
		"ResetDefaultsButton",
	]:
		_add_owned_unique(router, Button.new(), btn_name)

	var dio_vp: SubViewport = SubViewport.new()
	dio_vp.name = "DioramaViewport"
	var preview_layer: CanvasLayer = CanvasLayer.new()
	preview_layer.name = "PreviewShaderLayer"
	dio_vp.add_child(preview_layer)
	router.add_child(dio_vp)

	add_child_autofree(router)

	return {
		"router": router,
		"video_panel": video_panel,
		"audio_panel": audio_panel,
		"gameplay_panel": gameplay_panel,
		"controls_panel": controls_panel,
		"access_panel": access_panel,
		"diorama_viewport": dio_vp,
		"preview_layer": preview_layer,
	}


## Verifies switching Video -> Audio -> Gameplay -> Controls -> Video reuses the same diorama
## instance with zero reloads and zero SceneTree.node_added callbacks.
func test_tab_switches_sleep_and_wake_without_rebuilds_or_node_added_bursts() -> void:
	var fx: Dictionary = _build_router_fixture()
	var router: TestableOptionsRouter = fx["router"] as TestableOptionsRouter
	var dio_vp: SubViewport = fx["diorama_viewport"] as SubViewport
	var preview_layer: CanvasLayer = fx["preview_layer"] as CanvasLayer
	var initial_diorama: Node3D = router._instantiated_diorama

	assert_not_null(initial_diorama, "Initial diorama should be instantiated on Video tab.")
	assert_eq(router.rebuild_count, 1, "Initial Video tab should build diorama once.")
	assert_false(router.is_diorama_sleeping(), "Diorama should be awake on Video tab.")
	assert_true(preview_layer.visible, "Preview shader layer should be active on Video tab.")

	var node_added_count: Array[int] = [0]
	var on_added: Callable = func(_n: Node) -> void: node_added_count[0] += 1
	get_tree().node_added.connect(on_added)

	var t0_usec: int = Time.get_ticks_usec()
	# Switch to Audio -> diorama sleeps
	router.select_tab_by_index(1)
	assert_same(
		router._instantiated_diorama,
		initial_diorama,
		"Switching to Audio must keep the same diorama instance alive."
	)
	assert_true(router.is_diorama_sleeping(), "Diorama should enter sleep state on Audio tab.")
	assert_eq(
		dio_vp.render_target_update_mode,
		SubViewport.UPDATE_DISABLED,
		"Sleeping diorama viewport must set UPDATE_DISABLED."
	)
	assert_eq(
		dio_vp.process_mode,
		Node.PROCESS_MODE_DISABLED,
		"Sleeping diorama viewport must set PROCESS_MODE_DISABLED."
	)
	assert_true(dio_vp.disable_3d, "Sleeping diorama viewport must set disable_3d = true.")
	assert_false(preview_layer.visible, "Preview shader layer must be hidden while sleeping.")
	for cam: Camera3D in router._all_diorama_cameras:
		assert_false(cam.current, "All diorama cameras must be deactivated while sleeping.")

	# Switch through Gameplay and Controls while staying asleep
	router.select_tab_by_index(2)
	router.select_tab_by_index(3)
	assert_same(
		router._instantiated_diorama,
		initial_diorama,
		"Switching across non-preview tabs must keep diorama asleep without rebuild."
	)

	# Switch back to Video -> diorama wakes
	router.select_tab_by_index(0)
	var elapsed_usec: int = Time.get_ticks_usec() - t0_usec
	get_tree().node_added.disconnect(on_added)

	assert_same(
		router._instantiated_diorama,
		initial_diorama,
		"Returning to Video must reuse the exact same diorama instance."
	)
	assert_eq(
		router.rebuild_count, 1, "Tab switches must trigger zero additional diorama rebuilds."
	)
	assert_eq(
		node_added_count[0], 0, "Tab switches must trigger zero SceneTree.node_added callbacks."
	)
	assert_false(router.is_diorama_sleeping(), "Diorama should be awake after returning to Video.")
	assert_false(dio_vp.disable_3d, "Woken diorama viewport must re-enable 3D rendering.")
	assert_eq(
		dio_vp.render_target_update_mode,
		SubViewport.UPDATE_WHEN_VISIBLE,
		"Woken diorama viewport must restore UPDATE_WHEN_VISIBLE."
	)
	var dio_world: World3D = dio_vp.find_world_3d()
	assert_not_null(dio_world, "Diorama World3D must remain valid on wake.")
	assert_not_null(
		dio_world.environment, "Waking sleeping diorama must restore dio_world.environment."
	)
	assert_true(
		router._graphics_camera.current,
		"Waking on Video tab must reactivate the graphics preview camera."
	)
	print("Benchmark: 4-tab sleep/wake cycle elapsed = ", elapsed_usec, " usec (0 node_added)")

	router.teardown_diorama()


## Verifies single-pass indexing configures all diorama node types and populates the cache.
func test_single_pass_diorama_indexing_configures_and_caches_all_nodes() -> void:
	var fx: Dictionary = _build_router_fixture()
	var router: TestableOptionsRouter = fx["router"] as TestableOptionsRouter
	var dio_vp: SubViewport = fx["diorama_viewport"] as SubViewport
	var diorama: Node3D = router._instantiated_diorama

	var cache: Dictionary = router.get_diorama_node_cache()
	var vp_cache: Dictionary = VideoApplier.get_diorama_node_cache(dio_vp)

	assert_eq((cache["world_environments"] as Array).size(), 1, "Should cache 1 WorldEnvironment.")
	assert_eq((cache["lights"] as Array).size(), 1, "Should cache 1 Light3D.")
	assert_eq((cache["cameras"] as Array).size(), 2, "Should cache 2 Camera3D nodes.")
	assert_eq((cache["vision_meshes"] as Array).size(), 1, "Should cache 1 VisionAssistMesh.")
	assert_eq(
		(vp_cache["cameras"] as Array).size(),
		2,
		"Viewport metadata cache should expose cached cameras."
	)

	var body: StaticBody3D = diorama.get_node("FloorBody") as StaticBody3D
	assert_eq(body.collision_layer, CollisionLayers.MASK_NONE, "Diorama collision layer disabled.")
	assert_eq(body.collision_mask, CollisionLayers.MASK_NONE, "Diorama collision mask disabled.")
	assert_eq(body.process_mode, Node.PROCESS_MODE_DISABLED, "Diorama physics node disabled.")

	var light: DirectionalLight3D = diorama.get_node("DioramaSun") as DirectionalLight3D
	assert_eq(light.layers, OptionsRouter.PREVIEW_LAYER_MASK, "Light assigned to Layer 11.")
	assert_eq(
		light.light_cull_mask,
		OptionsRouter.PREVIEW_LAYER_MASK | OptionsRouter.VOLUMETRIC_LAYER_MASK,
		"Light cull mask includes Layer 11 and volumetrics."
	)

	var fog: FogVolume = diorama.get_node("DioramaFog") as FogVolume
	assert_eq(
		fog.layers, OptionsRouter.VOLUMETRIC_LAYER_MASK, "FogVolume assigned volumetric mask."
	)

	var prop: MeshInstance3D = diorama.get_node("PropMesh") as MeshInstance3D
	assert_eq(prop.layers, OptionsRouter.PREVIEW_LAYER_MASK, "Mesh assigned to Layer 11.")

	router.teardown_diorama()


## Verifies waking a sleeping diorama on Accessibility tab routes accessibility cameras.
func test_wake_on_accessibility_tab_routes_accessibility_camera() -> void:
	var fx: Dictionary = _build_router_fixture()
	var router: TestableOptionsRouter = fx["router"] as TestableOptionsRouter
	var access_panel: MockAccessibilityPanel = fx["access_panel"] as MockAccessibilityPanel
	var cam_default: Camera3D = router._instantiated_diorama.get_node("Camera_default") as Camera3D
	access_panel.routed_camera = cam_default

	# Sleep on Audio tab
	router.select_tab_by_index(1)
	assert_true(router.is_diorama_sleeping(), "Diorama should sleep on Audio tab.")
	assert_false(cam_default.current, "Accessibility camera must be inactive while sleeping.")

	# Wake on Accessibility tab
	var calls_before: int = access_panel.setup_camera_calls
	router.select_tab_by_index(4)
	assert_false(router.is_diorama_sleeping(), "Diorama should wake on Accessibility tab.")
	assert_gt(
		access_panel.setup_camera_calls,
		calls_before,
		"Waking on Accessibility tab must invoke _setup_diorama_cameras()."
	)
	assert_true(cam_default.current, "Accessibility camera must be active after waking.")

	router.teardown_diorama()


## Verifies closing the options menu (hiding) or calling teardown_diorama frees the diorama,
## clears cached arrays, and nulls dio_w.environment.
func test_hide_and_teardown_purge_diorama_and_clear_caches() -> void:
	var fx: Dictionary = _build_router_fixture()
	var router: TestableOptionsRouter = fx["router"] as TestableOptionsRouter
	var dio_vp: SubViewport = fx["diorama_viewport"] as SubViewport
	var diorama_ref: Node3D = router._instantiated_diorama

	router.hide()
	router._on_visibility_changed()

	assert_null(router._instantiated_diorama, "Hiding options must null _instantiated_diorama.")
	assert_true(
		diorama_ref.is_queued_for_deletion(), "Hiding options must queue_free the diorama instance."
	)
	assert_false(router.is_diorama_sleeping(), "Purged diorama must not report sleeping.")
	var cache: Dictionary = router.get_diorama_node_cache()
	assert_eq((cache["world_environments"] as Array).size(), 0, "Env cache cleared on purge.")
	assert_eq((cache["lights"] as Array).size(), 0, "Light cache cleared on purge.")
	assert_eq((cache["cameras"] as Array).size(), 0, "Camera cache cleared on purge.")
	assert_eq((cache["vision_meshes"] as Array).size(), 0, "Vision mesh cache cleared on purge.")
	var dio_w: World3D = dio_vp.find_world_3d()
	assert_null(dio_w.environment, "Purge must null dio_w.environment.")


## Verifies VideoApplier.apply_diorama_preview and GraphicsManager.set_diorama_mode(false)
## operate exclusively on cached diorama arrays without falling back to find_children().
func test_diorama_preview_and_exit_use_cache_without_subtree_scan() -> void:
	var graphics: Node = GRAPHICS_MANAGER_SCRIPT.new()
	add_child_autofree(graphics)
	graphics.call("reset_to_defaults")

	var dio_vp: SubViewport = SubViewport.new()
	dio_vp.name = "DioramaViewport"
	dio_vp.add_to_group(&"diorama_viewport")
	dio_vp.world_3d = World3D.new()
	dio_vp.own_world_3d = true
	add_child_autofree(dio_vp)

	var cached_we: WorldEnvironment = WorldEnvironment.new()
	cached_we.environment = Environment.new()
	cached_we.environment.tonemap_exposure = 0.5
	dio_vp.add_child(cached_we)

	var uncached_decoy_we: WorldEnvironment = WorldEnvironment.new()
	uncached_decoy_we.environment = Environment.new()
	uncached_decoy_we.environment.tonemap_exposure = 0.5
	dio_vp.add_child(uncached_decoy_we)

	var cached_light: DirectionalLight3D = DirectionalLight3D.new()
	dio_vp.add_child(cached_light)
	cached_light.shadow_enabled = false

	var uncached_decoy_light: DirectionalLight3D = DirectionalLight3D.new()
	dio_vp.add_child(uncached_decoy_light)
	uncached_decoy_light.shadow_enabled = false

	var cached_cam: Camera3D = Camera3D.new()
	dio_vp.add_child(cached_cam)
	cached_cam.attributes = null
	cached_cam.current = true

	var uncached_decoy_cam: Camera3D = Camera3D.new()
	dio_vp.add_child(uncached_decoy_cam)
	uncached_decoy_cam.attributes = null
	uncached_decoy_cam.current = true

	(
		dio_vp
		. set_meta(
			VideoApplier.DIORAMA_CACHE_META,
			{
				"world_environments": [cached_we],
				"lights": [cached_light],
				"cameras": [cached_cam],
			}
		)
	)

	var cfg: Dictionary = {
		"exposure": 1.75,
		"shadow_quality": "High (Smooth)",
		"dynamic_light_shadows": true,
		"dof_enabled": true,
		"dof_amount": 0.4,
		"sdfgi": "High",
	}
	VideoApplier.apply_diorama_preview(dio_vp, cfg)

	assert_almost_eq(
		cached_we.environment.tonemap_exposure,
		1.75,
		0.001,
		"Cached diorama WorldEnvironment must be updated."
	)
	assert_almost_eq(
		uncached_decoy_we.environment.tonemap_exposure,
		0.5,
		0.001,
		"Uncached decoy WorldEnvironment must not be touched (proves zero find_children scan)."
	)
	assert_true(cached_light.shadow_enabled, "Cached diorama Light3D must be updated.")
	assert_false(
		uncached_decoy_light.shadow_enabled,
		"Uncached decoy Light3D must not be touched (proves zero find_children scan)."
	)
	assert_not_null(cached_cam.attributes, "Cached diorama Camera3D must be updated.")
	assert_null(
		uncached_decoy_cam.attributes,
		"Uncached decoy Camera3D must not be touched (proves zero find_children scan)."
	)

	# Activate then deactivate diorama mode -> cached cam deactivated & cached GI disabled without scan
	graphics.call("set_diorama_mode", true)
	cached_cam.current = true
	uncached_decoy_cam.current = true
	graphics.call("set_diorama_mode", false)

	assert_false(cached_we.environment.sdfgi_enabled, "Cached diorama SDFGI must be disabled.")
	assert_false(cached_cam.current, "Cached diorama camera must be deactivated on exit.")
	assert_true(
		uncached_decoy_cam.current,
		"Uncached decoy camera must remain untouched (proves zero find_children scan on exit)."
	)


## Verifies GraphicsManager incrementally tracks gameplay WorldEnvironment, Light3D, and Camera3D,
## applies gameplay pipeline without tree.root scans, enforces single-SDFGI, and prunes freed nodes.
func test_gameplay_node_cache_tracks_updates_and_prunes_safely() -> void:
	var graphics: Node = GRAPHICS_MANAGER_SCRIPT.new()
	add_child_autofree(graphics)
	graphics.call("reset_to_defaults")

	var level_we: WorldEnvironment = WorldEnvironment.new()
	level_we.environment = Environment.new()
	level_we.environment.sdfgi_enabled = true
	level_we.environment.tonemap_exposure = 0.4
	add_child_autofree(level_we)

	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.shadow_enabled = false
	add_child_autofree(sun)

	var player_cam: Camera3D = Camera3D.new()
	player_cam.add_to_group(&"player_camera")
	add_child_autofree(player_cam)

	var cache: Dictionary = graphics.call("get_gameplay_node_cache") as Dictionary
	assert_true(
		(cache["world_environments"] as Array).has(level_we),
		"Gameplay WorldEnvironment must be incrementally registered."
	)
	assert_true(
		(cache["lights"] as Array).has(sun), "Gameplay Light3D must be incrementally registered."
	)
	assert_true(
		(cache["cameras"] as Array).has(player_cam),
		"Gameplay player Camera3D must be incrementally registered."
	)

	# Verify diorama nodes are excluded from gameplay caches
	var dio_vp: SubViewport = SubViewport.new()
	dio_vp.name = "DioramaViewport"
	add_child_autofree(dio_vp)
	var dio_light: DirectionalLight3D = DirectionalLight3D.new()
	dio_vp.add_child(dio_light)
	var cache_after_dio: Dictionary = graphics.call("get_gameplay_node_cache") as Dictionary
	assert_false(
		(cache_after_dio["lights"] as Array).has(dio_light),
		"Diorama Light3D must never be registered in gameplay cache."
	)

	# Verify apply_gameplay_pipeline uses supplied cache without scanning tree.root
	var decoy_light: DirectionalLight3D = DirectionalLight3D.new()
	add_child_autofree(decoy_light)
	decoy_light.shadow_enabled = false
	sun.shadow_enabled = false

	var custom_cfg: Dictionary = {
		"exposure": 1.6,
		"shadow_quality": "High (Smooth)",
		"dynamic_light_shadows": true,
		"dof_enabled": true,
		"dof_amount": 0.35,
		"sdfgi": "High",
	}
	(
		VideoApplier
		. apply_gameplay_pipeline(
			get_tree(),
			get_tree().root,
			custom_cfg,
			{
				"world_environments": [level_we],
				"lights": [sun],
				"cameras": [player_cam],
			}
		)
	)
	assert_almost_eq(
		level_we.environment.tonemap_exposure,
		1.6,
		0.001,
		"Cached gameplay WorldEnvironment must be updated."
	)
	assert_true(sun.shadow_enabled, "Cached gameplay Light3D must be updated.")
	assert_false(
		decoy_light.shadow_enabled,
		"Uncached decoy Light3D must remain untouched (proves zero tree.root.find_children scan)."
	)
	assert_not_null(player_cam.attributes, "Cached player Camera3D must be updated.")

	# Verify set_diorama_mode(true) suspends cached gameplay SDFGI without scanning tree.root
	graphics.call("set_diorama_mode", true)
	assert_false(
		level_we.environment.sdfgi_enabled,
		"Entering diorama mode must suspend cached gameplay SDFGI."
	)
	graphics.call("set_diorama_mode", false)

	# Verify freed nodes are pruned cleanly via tree_exiting / is_instance_valid
	var env_count_before: int = (cache_after_dio["world_environments"] as Array).size()
	var light_count_before: int = (cache_after_dio["lights"] as Array).size()
	var cam_count_before: int = (cache_after_dio["cameras"] as Array).size()

	level_we.free()
	sun.free()
	player_cam.free()

	var pruned_cache: Dictionary = graphics.call("get_gameplay_node_cache") as Dictionary
	var pruned_envs: Array = pruned_cache["world_environments"] as Array
	var pruned_lights: Array = pruned_cache["lights"] as Array
	var pruned_cams: Array = pruned_cache["cameras"] as Array
	assert_eq(
		pruned_envs.size(),
		env_count_before - 1,
		"Freed WorldEnvironment must be pruned from gameplay cache."
	)
	assert_eq(
		pruned_lights.size(),
		light_count_before - 1,
		"Freed Light3D must be pruned from gameplay cache."
	)
	assert_eq(
		pruned_cams.size(),
		cam_count_before - 1,
		"Freed Camera3D must be pruned from gameplay cache."
	)
	for entry: Variant in pruned_envs + pruned_lights + pruned_cams:
		assert_true(is_instance_valid(entry), "All remaining cached gameplay nodes must be valid.")
	graphics.call("commit_gameplay_pipeline")
