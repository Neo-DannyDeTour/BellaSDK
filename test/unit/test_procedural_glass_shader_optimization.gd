## Unit tests for procedural glass shader analytical gradients, uniforms, and preview scenes.
class_name TestProceduralGlassShaderOptimization
extends GutTest

## Path to the heavy rain glass spatial shader.
const HEAVY_RAIN_SHADER_PATH: String = "res://shaders/heavy_rain_glass.gdshader"

## Path to the textured glass spatial shader.
const TEXTURED_GLASS_SHADER_PATH: String = "res://shaders/textured_glass.gdshader"

## Path to the heavy rain glass preview scene.
const HEAVY_RAIN_PREVIEW_PATH: String = "res://scenes/heavy_rain_glass_preview.tscn"

## Path to the textured glass preview scene.
const TEXTURED_GLASS_PREVIEW_PATH: String = "res://scenes/textured_glass_preview.tscn"

## All public uniforms required by heavy_rain_glass.gdshader materials.
const HEAVY_RAIN_UNIFORMS: Array[String] = [
	"speed",
	"zoom",
	"blur",
	"fluctuations",
	"size",
	"refraction",
	"density",
	"uv_aspect",
	"tint_color",
	"roughness",
	"specular",
	"normal_strength",
]

## All public uniforms required by textured_glass.gdshader materials.
const TEXTURED_GLASS_UNIFORMS: Array[String] = [
	"pattern_scale",
	"voronoi_mix",
	"normal_strength",
	"smudge_scale",
	"smudge_strength",
	"refraction_strength",
	"chromatic_aberration",
	"frost_blur",
	"base_roughness",
	"specular",
	"fresnel_power",
	"fresnel_strength",
	"glass_tint",
	"fresnel_color",
]


## Verifies heavy_rain_glass.gdshader compiles cleanly and uses single-pass analytical gradients.
func test_heavy_rain_glass_shader_compilation_and_invariants() -> void:
	var shader: Shader = load(HEAVY_RAIN_SHADER_PATH) as Shader
	assert_not_null(shader, "heavy_rain_glass.gdshader must load cleanly.")
	assert_eq(
		shader.get_mode(), Shader.MODE_SPATIAL, "heavy_rain_glass.gdshader must be MODE_SPATIAL."
	)

	var uniform_names: Array[String] = _collect_uniform_names(shader)
	for expected_name: String in HEAVY_RAIN_UNIFORMS:
		assert_true(
			uniform_names.has(expected_name),
			"heavy_rain_glass.gdshader must preserve uniform '%s'." % expected_name
		)

	var code: String = shader.code
	assert_true(
		code.contains("vec3 voronoi_noise_deriv("),
		"heavy_rain_glass.gdshader must define analytical voronoi_noise_deriv() helper."
	)
	assert_true(
		code.contains("if (time == 0.0)"),
		"heavy_rain_glass.gdshader must keep loop-free static fast path for time == 0.0."
	)
	assert_true(
		code.contains("max(min_dist, 0.0001)"),
		"heavy_rain_glass.gdshader must guard min_dist against division by zero."
	)
	assert_true(
		code.contains("textureLod(screen_texture, refracted_uv, blur * 1.5)"),
		"heavy_rain_glass.gdshader must preserve non-zero textureLod blur sampling."
	)
	assert_false(
		code.contains("float layers("),
		"heavy_rain_glass.gdshader must not use legacy multi-tap layers() helper."
	)
	assert_false(
		code.contains("layers(uv + vec2("),
		"heavy_rain_glass.gdshader must not compute 4-tap finite differences."
	)


## Verifies textured_glass.gdshader compiles cleanly and uses single-pass analytical gradients.
func test_textured_glass_shader_compilation_and_invariants() -> void:
	var shader: Shader = load(TEXTURED_GLASS_SHADER_PATH) as Shader
	assert_not_null(shader, "textured_glass.gdshader must load cleanly.")
	assert_eq(
		shader.get_mode(), Shader.MODE_SPATIAL, "textured_glass.gdshader must be MODE_SPATIAL."
	)

	var uniform_names: Array[String] = _collect_uniform_names(shader)
	for expected_name: String in TEXTURED_GLASS_UNIFORMS:
		assert_true(
			uniform_names.has(expected_name),
			"textured_glass.gdshader must preserve uniform '%s'." % expected_name
		)

	var code: String = shader.code
	assert_true(
		code.contains("vec3 value_noise("),
		"textured_glass.gdshader must compute analytical value_noise() derivatives."
	)
	assert_true(
		code.contains("vec3 fbm("),
		"textured_glass.gdshader must compute analytical fbm() derivatives."
	)
	assert_true(
		code.contains("vec3 smooth_voronoi("),
		"textured_glass.gdshader must compute analytical smooth_voronoi() derivatives."
	)
	assert_true(
		code.contains("vec3 sample_glass_height("),
		"textured_glass.gdshader must return height and analytical gradient in sample_glass_height()."
	)
	assert_true(
		code.contains("max(res, 0.0001)"),
		"textured_glass.gdshader must guard smooth_voronoi() denominator with max(res, 0.0001)."
	)
	assert_true(
		code.contains("textureLod(screen_texture, uv_r, blur_lod)"),
		"textured_glass.gdshader must preserve non-zero textureLod blur sampling."
	)
	assert_false(
		code.contains("float eps = 0.0025;"),
		"textured_glass.gdshader must not use 3-tap finite differences."
	)
	assert_false(
		code.contains("sample_glass_height(UV + vec2("),
		"textured_glass.gdshader must not evaluate multi-tap height offsets."
	)


## Verifies both glass preview scenes instantiate with valid ShaderMaterial overrides.
func test_glass_preview_scenes_preserve_shader_materials() -> void:
	var rain_packed: PackedScene = load(HEAVY_RAIN_PREVIEW_PATH) as PackedScene
	assert_not_null(rain_packed, "heavy_rain_glass_preview.tscn must load cleanly.")
	var rain_root: Node3D = rain_packed.instantiate() as Node3D
	add_child_autofree(rain_root)
	var rain_mesh: MeshInstance3D = rain_root.get_node("RainWindowMesh") as MeshInstance3D
	var brick_mesh: MeshInstance3D = rain_root.get_node("GlassBrickMesh") as MeshInstance3D
	assert_not_null(rain_mesh, "RainWindowMesh must exist in heavy_rain_glass_preview.tscn.")
	assert_not_null(brick_mesh, "GlassBrickMesh must exist in heavy_rain_glass_preview.tscn.")
	var brick_mat: ShaderMaterial = brick_mesh.get_surface_override_material(0) as ShaderMaterial
	assert_not_null(brick_mat, "GlassBrickMesh must keep its ShaderMaterial override.")
	assert_almost_eq(
		float(brick_mat.get_shader_parameter(&"speed")),
		0.0,
		0.0001,
		"GlassBrickMesh speed parameter must remain 0.0 for static fast path."
	)

	var textured_packed: PackedScene = load(TEXTURED_GLASS_PREVIEW_PATH) as PackedScene
	assert_not_null(textured_packed, "textured_glass_preview.tscn must load cleanly.")
	var textured_root: Node3D = textured_packed.instantiate() as Node3D
	add_child_autofree(textured_root)
	var rippled_mesh: MeshInstance3D = textured_root.get_node("RippledGlassPane") as MeshInstance3D
	var frosted_mesh: MeshInstance3D = textured_root.get_node("FrostedGlassPane") as MeshInstance3D
	assert_not_null(rippled_mesh, "RippledGlassPane must exist in textured_glass_preview.tscn.")
	assert_not_null(frosted_mesh, "FrostedGlassPane must exist in textured_glass_preview.tscn.")
	var frosted_mat: ShaderMaterial = (
		frosted_mesh.get_surface_override_material(0) as ShaderMaterial
	)
	assert_not_null(frosted_mat, "FrostedGlassPane must keep its ShaderMaterial override.")
	assert_almost_eq(
		float(frosted_mat.get_shader_parameter(&"frost_blur")),
		1.6,
		0.0001,
		"FrostedGlassPane frost_blur parameter must remain 1.6."
	)


func _collect_uniform_names(shader: Shader) -> Array[String]:
	var uniforms: Array = shader.get_shader_uniform_list(true)
	var names: Array[String] = []
	for entry: Variant in uniforms:
		if entry is Dictionary:
			var info: Dictionary = entry as Dictionary
			names.append(str(info.get("name", "")))
	return names
