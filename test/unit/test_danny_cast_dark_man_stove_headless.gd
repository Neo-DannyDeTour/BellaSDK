## Headless unit tests for [DannyCastScreen], [DarkManVisuals], and [code]gas_stove.gd[/code].
class_name TestDannyCastDarkManStoveHeadless
extends GutTest


## Verifies [DannyCastScreen] playback control, frustum culling, and distance gating.
func test_danny_cast_screen_playback_and_visibility_gating() -> void:
	var screen: DannyCastScreen = HeadlessGameplayFixtures.build_danny_cast_screen()
	add_child_autofree(screen)

	assert_true(screen.auto_play)
	assert_almost_eq(screen.max_view_distance, 10.0, 0.001)
	assert_not_null(screen.video_player)
	assert_not_null(screen.viewport)
	assert_not_null(screen.monitor_mesh)
	assert_not_null(screen.visibility_notifier)
	assert_true(screen.is_physics_processing(), "auto_play screen must tick when visible.")

	screen.stop_video()
	assert_false(screen.is_physics_processing(), "stop_video() must halt physics ticks.")
	assert_eq(screen.viewport.render_target_update_mode, SubViewport.UPDATE_DISABLED)

	screen.play_video()
	assert_true(screen.is_physics_processing(), "play_video() must resume physics ticks.")

	screen._on_visibility_notifier_screen_exited()
	assert_false(screen.is_physics_processing(), "Off-screen notifier must halt physics ticks.")
	assert_true(screen.video_player.paused)

	screen._on_visibility_notifier_screen_entered()
	assert_true(screen.is_physics_processing(), "On-screen notifier must resume physics ticks.")


## Verifies [DarkManVisuals] collision layers, instance uniforms, animation, and hitbox toggle.
func test_dark_man_visuals_layers_uniforms_and_hitbox() -> void:
	var visuals: DarkManVisuals = HeadlessGameplayFixtures.build_dark_man_visuals()
	add_child_autofree(visuals)

	assert_false(visuals.is_processing())
	assert_false(visuals.is_physics_processing())
	assert_eq(visuals.collision_layer, CollisionLayers.MASK_ENEMIES)
	assert_eq(
		visuals.collision_mask,
		CollisionLayers.MASK_SOLID_WORLD | CollisionLayers.MASK_PLAYER,
	)

	visuals.apply_instance_look(0.75, Color(0.8, 0.7, 0.6, 1.0))
	assert_almost_eq(visuals.wear_amount, 0.75, 0.001)
	assert_eq(visuals.tint_shift, Color(0.8, 0.7, 0.6, 1.0))

	visuals.apply_instance_look(2.5, Color.WHITE)
	assert_almost_eq(visuals.wear_amount, 1.0, 0.001, "wear_amount must clamp to 1.0.")

	var hitbox: Area3D = (
		visuals.get_node("DarkManModel/DarkManRig/Skeleton3D/RightHandSocket/FireAxe/AxeHitbox")
		as Area3D
	)
	await get_tree().process_frame
	assert_false(hitbox.monitoring, "AxeHitbox must start inactive.")

	visuals.set_axe_hitbox_active(true)
	await get_tree().process_frame
	assert_true(hitbox.monitoring, "set_axe_hitbox_active(true) must enable monitoring.")

	visuals.set_axe_hitbox_active(false)
	await get_tree().process_frame
	assert_false(hitbox.monitoring, "set_axe_hitbox_active(false) must disable monitoring.")


## Verifies [code]interactables/gas_stove.gd[/code] mass, debris layer, shader, and collider.
func test_gas_stove_physics_material_and_collider_fallback() -> void:
	var stove: RigidBody3D = HeadlessGameplayFixtures.build_gas_stove()
	add_child_autofree(stove)

	assert_false(stove.is_processing())
	assert_false(stove.is_physics_processing())
	assert_almost_eq(stove.mass, 45.0, 0.01)
	assert_eq(stove.collision_layer, CollisionLayers.MASK_DEBRIS)
	assert_true(stove.can_sleep)

	var mesh_inst: MeshInstance3D = stove.get_node("StoveMesh") as MeshInstance3D
	assert_eq(mesh_inst.layers, CollisionLayers.RENDER_MASK_ENVIRONMENT)
	assert_true(mesh_inst.material_override is ShaderMaterial)

	stove.set(&"grime_amount", 0.9)
	assert_almost_eq(float(stove.get(&"grime_amount")), 0.9, 0.001)

	var col: CollisionShape3D = stove.get_node_or_null("StoveCollision") as CollisionShape3D
	assert_not_null(col, "GasStove must auto-create fallback BoxShape3D collider.")
	assert_true(col.shape is BoxShape3D)
