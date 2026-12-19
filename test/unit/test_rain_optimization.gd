## Regression tests for rain particle budget cap, screen-copy removal, early discard,
## and zero-swirl vortex bypass in [RainController] and rain shaders.
class_name TestRainOptimization
extends GutTest

## Packed scene for [RainController].
const RAIN_CONTROLLER_SCENE: PackedScene = preload("res://environment/rain_controller.tscn")

## Path to the raindrop spatial shader.
const RAIN_DROP_SHADER_PATH: String = "res://shaders/rain_drop.gdshader"

## Path to the rain particle process shader.
const RAIN_PROCESS_SHADER_PATH: String = "res://shaders/rain_process.gdshader"

## Expected capped default particle count aligned to the 512 export step.
const EXPECTED_DEFAULT_PARTICLES: int = 3072


## Verifies RainController and RainParticles default to 3072 particles and preserve overrides.
func test_rain_controller_particle_budget_and_overrides() -> void:
	var rain: Node3D = RAIN_CONTROLLER_SCENE.instantiate() as Node3D
	assert_not_null(rain, "RainController scene must instantiate.")
	add_child_autofree(rain)

	assert_eq(
		int(rain.get(&"max_particles")),
		EXPECTED_DEFAULT_PARTICLES,
		"RainController default max_particles must be 3072."
	)

	var particles: GPUParticles3D = rain.get_node_or_null("RainParticles") as GPUParticles3D
	assert_not_null(particles, "RainParticles child node must exist.")
	if particles == null:
		return
	assert_eq(
		particles.amount,
		EXPECTED_DEFAULT_PARTICLES,
		"RainParticles.amount must match the 3072 default budget."
	)

	# Explicit Inspector/runtime overrides above minimum clamp must still apply.
	rain.set(&"max_particles", 4096)
	assert_eq(int(rain.get(&"max_particles")), 4096, "Custom max_particles override must apply.")
	assert_eq(particles.amount, 4096, "RainParticles.amount must reflect custom override.")

	# Lower clamp at 1024 must remain enforced.
	rain.set(&"max_particles", 256)
	assert_eq(int(rain.get(&"max_particles")), 1024, "max_particles must clamp at 1024 minimum.")
	assert_eq(particles.amount, 1024, "RainParticles.amount must reflect lower clamp.")


## Verifies rain_drop.gdshader omits hint_screen_texture and discards empty quad corners.
func test_rain_drop_shader_no_screen_texture_and_has_discard() -> void:
	var shader: Shader = load(RAIN_DROP_SHADER_PATH) as Shader
	assert_not_null(shader, "rain_drop.gdshader must load cleanly.")
	if shader == null:
		return

	assert_eq(shader.get_mode(), Shader.MODE_SPATIAL, "rain_drop.gdshader must remain spatial.")
	var code: String = shader.code
	assert_eq(
		code.find("hint_screen_texture"),
		-1,
		"rain_drop.gdshader must not declare hint_screen_texture."
	)
	assert_eq(
		code.find("refraction_strength"),
		-1,
		"rain_drop.gdshader must not declare refraction_strength."
	)
	assert_ne(code.find("discard"), -1, "rain_drop.gdshader must discard empty quad corners.")


## Verifies rain_process.gdshader guards vortex trigonometry behind swirl_intensity > 0.001.
func test_rain_process_shader_guards_vortex_on_swirl_intensity() -> void:
	var shader: Shader = load(RAIN_PROCESS_SHADER_PATH) as Shader
	assert_not_null(shader, "rain_process.gdshader must load cleanly.")
	if shader == null:
		return

	assert_eq(
		shader.get_mode(), Shader.MODE_PARTICLES, "rain_process.gdshader must remain particles."
	)
	var code: String = shader.code
	var process_idx: int = code.find("void process()")
	assert_gt(process_idx, -1, "rain_process.gdshader must define void process().")
	var process_body: String = code.substr(process_idx)

	var guard_idx: int = process_body.find("swirl_intensity > 0.001")
	var vortex_idx: int = process_body.find("get_storm_vortex(")
	assert_gt(guard_idx, -1, "process() must guard vortex math with swirl_intensity > 0.001.")
	assert_gt(vortex_idx, -1, "process() must still call get_storm_vortex() when swirling.")
	assert_lt(guard_idx, vortex_idx, "swirl_intensity guard must precede get_storm_vortex().")


## Verifies rain_controller.tscn does not keep the stale drop_color shader parameter.
func test_rain_controller_scene_removes_stale_drop_color_param() -> void:
	var scene_text: String = FileAccess.get_file_as_string("res://environment/rain_controller.tscn")
	assert_false(scene_text.is_empty(), "rain_controller.tscn must be readable.")
	assert_eq(
		scene_text.find("shader_parameter/drop_color"),
		-1,
		"Stale shader_parameter/drop_color must be removed from rain_controller.tscn."
	)
