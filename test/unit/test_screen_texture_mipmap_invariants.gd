## Unit tests verifying all 24 mip-0 screen-texture shaders compile and use filter_linear.
class_name TestScreenTextureMipmapInvariants
extends GutTest

## All 15 spatial shaders that sample hint_screen_texture at mip 0 only.
const SPATIAL_MIP0_SHADERS: Array[String] = [
	"res://environment/Citadel_TEST_2.gdshader",
	"res://environment/argon_water_body/argon_water.gdshader",
	"res://environment/dynamic_ocean/shaders/ocean_water.gdshader",
	"res://environment/water_body.gdshader",
	"res://environment/waterfall.gdshader",
	"res://ui/VisionAssist.gdshader",
	"res://vfx/3Dshockwave.gdshader",
	"res://vfx/CitadelCore_HeatDistortion.gdshader",
	"res://vfx/curtain.gdshader",
	"res://vfx/explosion_shockwave.gdshader",
	"res://vfx/glass_block.gdshader",
	"res://vfx/hex_shield_sphere.gdshader",
	"res://vfx/phys_magnet.gdshader",
	"res://vfx/shockwave_refract.gdshader",
	"res://vfx/unlit_outline_material.gdshader",
]

## All 9 canvas_item shaders that sample hint_screen_texture at mip 0 only.
const CANVAS_ITEM_MIP0_SHADERS: Array[String] = [
	"res://shaders/drunk_post.gdshader",
	"res://shaders/roar_distortion.gdshader",
	"res://ui/death_glass_screen.gdshader",
	"res://ui/death_screen_jitter.gdshader",
	"res://ui/wolf_vision.gdshader",
	"res://vfx/80sfantasy.gdshader",
	"res://vfx/advisor_psychic.gdshader",
	"res://vfx/diorama_post_process.gdshader",
	"res://vfx/harsh_contrast_transition.gdshader",
]


## Extracts all uniform declarations containing the given hint from shader source.
func _get_hint_texture_declarations(code: String, hint_name: String) -> Array[String]:
	var regex: RegEx = RegEx.new()
	regex.compile("uniform\\s+sampler2D\\s+[A-Za-z_][A-Za-z0-9_]*\\s*:[^;]+;")
	var matches: Array[RegExMatch] = regex.search_all(code)
	var decls: Array[String] = []
	for match_item: RegExMatch in matches:
		var decl: String = match_item.get_string()
		if decl.contains(hint_name):
			decls.append(decl)
	return decls


## Extracts all uniform declarations containing hint_screen_texture from shader source.
func _get_screen_texture_declarations(code: String) -> Array[String]:
	return _get_hint_texture_declarations(code, "hint_screen_texture")


## Verifies a single shader loads cleanly, matches expected mode, and avoids mipmap hints.
func _assert_mip0_shader_invariant(shader_path: String, expected_mode: Shader.Mode) -> void:
	var shader: Shader = load(shader_path) as Shader
	assert_not_null(shader, "%s must load cleanly." % shader_path)
	if shader == null:
		return

	assert_eq(shader.get_mode(), expected_mode, "%s must have expected Shader.Mode." % shader_path)

	var decls: Array[String] = _get_screen_texture_declarations(shader.code)
	assert_gt(decls.size(), 0, "%s must declare a hint_screen_texture uniform." % shader_path)

	for decl: String in decls:
		assert_false(
			decl.contains("filter_linear_mipmap"),
			"%s must not declare filter_linear_mipmap on hint_screen_texture." % shader_path
		)
		assert_true(
			decl.contains("filter_linear"),
			"%s must declare filter_linear on hint_screen_texture." % shader_path
		)


## Verifies all 15 spatial mip-0 shaders compile cleanly and use filter_linear.
func test_spatial_mip0_screen_texture_shaders() -> void:
	assert_eq(SPATIAL_MIP0_SHADERS.size(), 15, "Expected 15 spatial mip-0 shaders.")
	for shader_path: String in SPATIAL_MIP0_SHADERS:
		_assert_mip0_shader_invariant(shader_path, Shader.MODE_SPATIAL)


## Verifies all 9 canvas_item mip-0 shaders compile cleanly and use filter_linear.
func test_canvas_item_mip0_screen_texture_shaders() -> void:
	assert_eq(CANVAS_ITEM_MIP0_SHADERS.size(), 9, "Expected 9 canvas_item mip-0 shaders.")
	for shader_path: String in CANVAS_ITEM_MIP0_SHADERS:
		_assert_mip0_shader_invariant(shader_path, Shader.MODE_CANVAS_ITEM)


## Verifies non-screen texture uniforms retain filter_linear_mipmap.
func test_non_screen_textures_preserve_filter_linear_mipmap() -> void:
	var preserved_checks: Dictionary = {
		"res://vfx/unlit_outline_material.gdshader": "base_texture",
		"res://environment/dynamic_ocean/shaders/ocean_water.gdshader": "foam_noise_tex",
		"res://environment/water_body.gdshader": "normal_flow_map",
		"res://environment/argon_water_body/argon_water.gdshader": "normal_map_a",
	}
	for shader_path: Variant in preserved_checks.keys():
		var path_str: String = str(shader_path)
		var uniform_name: String = str(preserved_checks[shader_path])
		var shader: Shader = load(path_str) as Shader
		assert_not_null(shader, "%s must load cleanly." % path_str)
		if shader == null:
			continue
		var regex: RegEx = RegEx.new()
		regex.compile("uniform\\s+sampler2D\\s+" + uniform_name + "\\s*:[^;]+;")
		var found: RegExMatch = regex.search(shader.code)
		assert_not_null(found, "%s must still declare %s." % [path_str, uniform_name])
		if found != null:
			assert_true(
				found.get_string().contains("filter_linear_mipmap"),
				"%s:%s must preserve filter_linear_mipmap." % [path_str, uniform_name]
			)


## Verifies ocean_water.gdshader depth_texture avoids mipmaps and matches depth conventions.
func test_ocean_water_depth_texture_avoids_mipmaps() -> void:
	var shader_path: String = "res://environment/dynamic_ocean/shaders/ocean_water.gdshader"
	var shader: Shader = load(shader_path) as Shader
	assert_not_null(shader, "%s must load cleanly." % shader_path)
	if shader == null:
		return

	assert_eq(
		shader.get_mode(),
		Shader.MODE_SPATIAL,
		"%s must compile with Shader.MODE_SPATIAL." % shader_path
	)

	var decls: Array[String] = _get_hint_texture_declarations(shader.code, "hint_depth_texture")
	assert_gt(decls.size(), 0, "%s must declare a hint_depth_texture uniform." % shader_path)

	for decl: String in decls:
		assert_false(
			decl.contains("filter_linear_mipmap"),
			"%s must not declare filter_linear_mipmap on hint_depth_texture." % shader_path
		)
		assert_true(
			decl.contains("filter_nearest"),
			"%s must declare filter_nearest on hint_depth_texture." % shader_path
		)
		assert_true(
			decl.contains("repeat_disable"),
			"%s must declare repeat_disable on hint_depth_texture." % shader_path
		)
