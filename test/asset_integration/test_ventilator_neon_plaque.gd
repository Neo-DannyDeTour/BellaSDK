## Asset integration test for VentilatorNeonPlaque GLB hierarchy and material toggling.
class_name TestVentilatorNeonPlaqueAssets
extends GutTest

## Resource path to the ventilator neon status plaque scene.
const PLAQUE_PATH: String = "res://props/ventilator_neon_plaque/ventilator_neon_plaque.tscn"


## Verifies VentilatorNeonPlaque attaches its script, materials, and toggles state cleanly.
func test_ventilator_neon_plaque_script_and_toggle() -> void:
	var packed: Resource = ResourceLoader.load(PLAQUE_PATH)
	assert_not_null(packed, "ventilator_neon_plaque.tscn must load.")
	assert_true(packed is PackedScene, "Plaque resource must be a PackedScene.")

	var plaque: VentilatorNeonPlaque = (packed as PackedScene).instantiate() as VentilatorNeonPlaque
	assert_not_null(plaque, "Plaque root must instantiate as VentilatorNeonPlaque.")
	add_child_autoqfree(plaque)
	await wait_process_frames(2)

	assert_not_null(plaque.sign_face, "Plaque must resolve SignFace mesh.")
	assert_not_null(plaque.glow_light, "Plaque must resolve GlowLight.")
	assert_not_null(plaque.on_material, "Plaque must have on_material assigned.")
	assert_not_null(plaque.off_material, "Plaque must have off_material assigned.")
	assert_true(plaque.is_ventilator_on, "Plaque must default to ON.")
	assert_true(plaque.on_light_color.g > plaque.on_light_color.r, "ON glow must be green.")
	assert_true(plaque.off_light_color.r > plaque.off_light_color.g, "OFF glow must be red.")

	plaque.power_off()
	assert_false(plaque.is_ventilator_on, "power_off must set is_ventilator_on false.")
	assert_eq(plaque.sign_face.material_override, plaque.off_material, "Must swap to off_material.")

	plaque.power_on()
	assert_true(plaque.is_ventilator_on, "power_on must restore is_ventilator_on true.")
	assert_eq(plaque.sign_face.material_override, plaque.on_material, "Must swap to on_material.")
