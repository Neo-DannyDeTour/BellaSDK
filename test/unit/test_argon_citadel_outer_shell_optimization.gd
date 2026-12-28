## Unit tests for Argon Citadel OuterShell noise-texture shader and distance cutoff.
class_name TestArgonCitadelOuterShellOptimization
extends GutTest

## Directory containing the Argon Citadel core scene and shaders.
const CORE_DIR: String = "res://environment/argon_citadel_core/"

## Path to the Argon Citadel outer shell spatial shader.
const OUTER_SHELL_SHADER_PATH: String = CORE_DIR + "argon_citadel_outer_shell.gdshader"

## Path to the Argon Citadel core scene.
const CORE_SCENE_PATH: String = CORE_DIR + "argon_citadel_core.tscn"

## Expected public uniforms on the optimized outer shell shader.
const REQUIRED_UNIFORMS: Array[String] = [
	"wobble_amplitude",
	"wobble_frequency",
	"pulse_inflation",
	"fluid_noise",
	"flow_speed_primary",
	"flow_speed_secondary",
	"fluid_scale",
	"distortion_strength",
	"lens_refraction",
	"orange_fluid_color",
	"cyan_fluid_color",
	"haze_intensity",
	"depth_softness",
]

## Forbidden procedural noise symbols that must not appear in the optimized shader.
const FORBIDDEN_SYMBOLS: Array[String] = [
	"hash31",
	"noise3d",
	"fbm3d",
	"fluid_gradient",
	"filter_linear_mipmap",
	"textureLod(screen_texture",
]


## Verifies argon_citadel_outer_shell.gdshader compiles and uses texture lookups without 3D hashes.
func test_outer_shell_shader_invariants() -> void:
	var shader: Shader = load(OUTER_SHELL_SHADER_PATH) as Shader
	assert_not_null(shader, "argon_citadel_outer_shell.gdshader must load cleanly.")
	if shader == null:
		return

	assert_eq(
		shader.get_mode(),
		Shader.MODE_SPATIAL,
		"argon_citadel_outer_shell.gdshader must be MODE_SPATIAL."
	)

	var uniform_names: Array[String] = _collect_uniform_names(shader)
	for expected_name: String in REQUIRED_UNIFORMS:
		assert_true(
			uniform_names.has(expected_name),
			"argon_citadel_outer_shell.gdshader must expose uniform '%s'." % expected_name
		)

	var code: String = shader.code
	assert_true(
		code.contains("instance uniform float pulse_phase"),
		"argon_citadel_outer_shell.gdshader must preserve instance uniform pulse_phase."
	)
	assert_true(
		code.contains("uniform sampler3D fluid_noise"),
		"argon_citadel_outer_shell.gdshader must declare sampler3D fluid_noise."
	)
	assert_true(
		code.contains("hint_screen_texture, repeat_disable, filter_linear;"),
		"screen_texture must use filter_linear without mipmaps."
	)
	assert_eq(
		code.count("texture(screen_texture"),
		1,
		"argon_citadel_outer_shell.gdshader must issue exactly one screen_texture sample."
	)

	for forbidden: String in FORBIDDEN_SYMBOLS:
		assert_false(
			code.contains(forbidden),
			"argon_citadel_outer_shell.gdshader must not contain '%s'." % forbidden
		)


## Verifies OuterShell binds a seamless NoiseTexture3D and configures 100m distance culling.
func test_outer_shell_scene_noise_texture_and_distance_cutoff() -> void:
	var packed: PackedScene = load(CORE_SCENE_PATH) as PackedScene
	assert_not_null(packed, "argon_citadel_core.tscn must load cleanly.")
	if packed == null:
		return

	var instance: Node3D = packed.instantiate() as Node3D
	assert_not_null(instance, "argon_citadel_core.tscn must instantiate as Node3D.")
	if instance == null:
		return

	var outer_shell: MeshInstance3D = instance.get_node_or_null("OuterShell") as MeshInstance3D
	assert_not_null(outer_shell, "OuterShell MeshInstance3D must exist in argon_citadel_core.tscn.")
	if outer_shell != null:
		assert_almost_eq(
			outer_shell.visibility_range_end,
			100.0,
			0.001,
			"OuterShell visibility_range_end must be 100.0."
		)
		assert_almost_eq(
			outer_shell.visibility_range_end_margin,
			12.0,
			0.001,
			"OuterShell visibility_range_end_margin must be 12.0."
		)
		assert_eq(
			outer_shell.visibility_range_fade_mode,
			GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF,
			"OuterShell visibility_range_fade_mode must be VISIBILITY_RANGE_FADE_SELF (1)."
		)

		var mesh: SphereMesh = outer_shell.mesh as SphereMesh
		assert_not_null(mesh, "OuterShell mesh must be a SphereMesh.")
		if mesh != null:
			var mat: ShaderMaterial = mesh.material as ShaderMaterial
			assert_not_null(mat, "OuterShell mesh material must be a ShaderMaterial.")
			if mat != null:
				var noise_tex: NoiseTexture3D = (
					mat.get_shader_parameter(&"fluid_noise") as NoiseTexture3D
				)
				assert_not_null(
					noise_tex, "ShaderMaterial_outer_shell must bind a NoiseTexture3D fluid_noise."
				)
				if noise_tex != null:
					assert_true(noise_tex.seamless, "OuterShell fluid_noise must be seamless.")

	instance.free()


func _collect_uniform_names(shader: Shader) -> Array[String]:
	var names: Array[String] = []
	for item: Dictionary in shader.get_shader_uniform_list(true):
		var uniform_name: String = str(item.get("name", ""))
		if not uniform_name.is_empty():
			names.append(uniform_name)
	return names
