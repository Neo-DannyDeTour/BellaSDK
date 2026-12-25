## Asset integration characterization tests for Wave 11 GLB-backed scenes.
class_name TestWave11Assets
extends GutTest

const DARK_MAN_SCENE: PackedScene = preload("res://enemies/dark_man/dark_man.tscn")
const DUMPSTER_SCENE: PackedScene = preload("res://interactables/dumpster/dumpster.tscn")


## Verifies [DarkManVisuals] constants, exports, collision layers, and uniform helpers.
func test_dark_man_visuals_contracts() -> void:
	assert_eq(DarkManVisuals.PARAM_WEAR, &"wear_amount")
	assert_eq(DarkManVisuals.PARAM_TINT, &"tint_shift")
	assert_eq(DarkManVisuals.ANIM_IDLE_AXE, &"Idle_Hold_Axe")
	assert_false(DarkManVisuals.MAT_BODY_PATH.is_empty())
	assert_false(DarkManVisuals.MAT_AXE_PATH.is_empty())

	var dark_man: DarkManVisuals = DARK_MAN_SCENE.instantiate() as DarkManVisuals
	assert_not_null(dark_man)
	add_child_autofree(dark_man)

	assert_false(dark_man.is_processing())
	assert_false(dark_man.is_physics_processing())
	assert_eq(dark_man.collision_layer, CollisionLayers.MASK_ENEMIES)
	assert_almost_eq(dark_man.wear_amount, 0.15, 0.001)
	assert_eq(dark_man.tint_shift, Color(1.0, 1.0, 1.0, 1.0))
	assert_true(dark_man.auto_play_idle)

	var custom_tint: Color = Color(0.5, 0.6, 0.7, 1.0)
	dark_man.apply_instance_look(0.65, custom_tint)
	assert_almost_eq(dark_man.wear_amount, 0.65, 0.001)
	assert_eq(dark_man.tint_shift, custom_tint)

	dark_man.apply_instance_look(2.5, Color.WHITE)
	assert_almost_eq(dark_man.wear_amount, 1.0, 0.001)

	dark_man.play_idle_hold_axe()
	dark_man.set_axe_hitbox_active(true)
	dark_man.set_axe_hitbox_active(false)


## Verifies [Dumpster] constants, signals, exports, and open/close state contracts.
func test_dumpster_contracts() -> void:
	assert_eq(Dumpster.NODE_LID, &"Dumpster_Body/Dumpster_Lid")
	assert_eq(Dumpster.NODE_BODY, &"Dumpster_Body")

	var dumpster: Dumpster = DUMPSTER_SCENE.instantiate() as Dumpster
	assert_not_null(dumpster)
	add_child_autofree(dumpster)

	assert_has_signal(dumpster, &"state_changed")
	assert_has_signal(dumpster, &"opened")
	assert_has_signal(dumpster, &"closed")
	assert_false(dumpster.is_processing())
	assert_false(dumpster.is_physics_processing())
	assert_eq(dumpster.open_angle_deg, -110.0)
	assert_eq(dumpster.swing_duration, 0.55)
	assert_true(dumpster.allow_player_interact)
	assert_false(dumpster.is_open)
	assert_false(dumpster.is_character_standing_inside())

	dumpster.open()
	assert_true(dumpster.is_open)
	dumpster.close()
	assert_false(dumpster.is_open)
	dumpster.toggle_open()
	assert_true(dumpster.is_open)
	dumpster.interact()
	assert_false(dumpster.is_open)
