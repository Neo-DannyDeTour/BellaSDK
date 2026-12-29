## Regression tests for weather particle shadow-casting disablement, visibility-range distance
## cutoffs, lightweight splash material, and depth-free weather particle shaders.
class_name TestWeatherParticlesOptimization
extends GutTest

## Packed scene for [WeatherVolume].
const WEATHER_VOLUME_SCENE: PackedScene = preload(
	"res://environment/weather_volume/weather_volume.tscn"
)

## Script for [RainController] used to test the dynamic fallback particle path.
const RAIN_CONTROLLER_SCRIPT: Script = preload("res://environment/rain_controller.gd")

## Packed scene for [RainController].
const RAIN_CONTROLLER_SCENE: PackedScene = preload("res://environment/rain_controller.tscn")

## Path to the snow particle spatial shader.
const SNOW_SHADER_PATH: String = "res://environment/weather_volume/snow_particle.gdshader"

## Path to the dust particle spatial shader.
const DUST_SHADER_PATH: String = "res://environment/weather_volume/dust_particle.gdshader"

## Forbidden heavy PBR/noise/discard tokens for snow and dust particle shaders.
const FORBIDDEN_WEATHER_SHADER_TOKENS: Array[String] = [
	"depth_draw_opaque",
	"diffuse_burley",
	"specular_schlick_ggx",
	"discard",
	"value_noise",
	"hash12",
	"atan(",
]


## Verifies SnowParticles and DustParticles disable shadows, configure visibility ranges,
## and respond to exported WeatherVolume inspector controls.
func test_weather_volume_particles_shadow_off_and_visibility_range() -> void:
	var volume: Node3D = WEATHER_VOLUME_SCENE.instantiate() as Node3D
	assert_not_null(volume, "WeatherVolume scene must instantiate.")
	add_child_autofree(volume)

	var snow: GPUParticles3D = volume.get_node_or_null("SnowParticles") as GPUParticles3D
	var dust: GPUParticles3D = volume.get_node_or_null("DustParticles") as GPUParticles3D
	var notifier: VisibleOnScreenNotifier3D = (
		volume.get_node_or_null("VisibleOnScreenNotifier3D") as VisibleOnScreenNotifier3D
	)
	assert_not_null(snow, "SnowParticles child node must exist.")
	assert_not_null(dust, "DustParticles child node must exist.")
	assert_not_null(notifier, "VisibleOnScreenNotifier3D child node must exist.")
	if snow == null or dust == null or notifier == null:
		return

	for particles: GPUParticles3D in [snow, dust]:
		assert_eq(
			particles.cast_shadow,
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
			"%s must disable shadow casting." % particles.name
		)
		assert_gt(
			particles.visibility_range_end,
			0.0,
			"%s must configure a positive visibility_range_end." % particles.name
		)
		assert_gt(
			particles.visibility_range_end_margin,
			0.0,
			"%s must configure a positive visibility_range_end_margin." % particles.name
		)
		assert_eq(
			particles.visibility_range_fade_mode,
			GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF,
			"%s must enable VISIBILITY_RANGE_FADE_SELF." % particles.name
		)

	# Exported visibility range tuning must propagate to both particle systems.
	volume.set(&"visibility_range_end", 85.0)
	volume.set(&"visibility_range_end_margin", 15.0)
	assert_almost_eq(snow.visibility_range_end, 85.0, 0.001)
	assert_almost_eq(dust.visibility_range_end, 85.0, 0.001)
	assert_almost_eq(snow.visibility_range_end_margin, 15.0, 0.001)
	assert_almost_eq(dust.visibility_range_end_margin, 15.0, 0.001)

	# Existing inspector controls and screen-culling behavior must remain intact.
	volume.set(&"snow_intensity", 0.5)
	volume.set(&"dust_intensity", 0.25)
	volume.set(&"volume_extents", Vector3(12.0, 8.0, 14.0))
	volume.set(&"wind_velocity", Vector3(1.0, 0.0, 0.5))
	assert_almost_eq(snow.amount_ratio, 0.5, 0.001)
	assert_almost_eq(dust.amount_ratio, 0.25, 0.001)
	assert_almost_eq(snow.visibility_aabb.size.x, 12.0, 0.001)
	assert_almost_eq(notifier.aabb.size.z, 14.0, 0.001)

	volume.call(&"_on_screen_exited")
	assert_false(snow.emitting, "SnowParticles must pause emission when off-screen.")
	assert_false(dust.emitting, "DustParticles must pause emission when off-screen.")
	volume.call(&"_on_screen_entered")
	assert_true(snow.emitting, "SnowParticles must resume emission when on-screen.")
	assert_true(dust.emitting, "DustParticles must resume emission when on-screen.")


## Verifies RainParticles and SplashParticles disable shadows, configure visibility ranges,
## and assign an unshaded transparent material to QuadMesh_splash.
func test_rain_controller_scene_shadows_visibility_and_splash_material() -> void:
	var rain: Node3D = RAIN_CONTROLLER_SCENE.instantiate() as Node3D
	assert_not_null(rain, "RainController scene must instantiate.")
	add_child_autofree(rain)

	var rain_particles: GPUParticles3D = rain.get_node_or_null("RainParticles") as GPUParticles3D
	var splash_particles: GPUParticles3D = (
		rain.get_node_or_null("SplashParticles") as GPUParticles3D
	)
	assert_not_null(rain_particles, "RainParticles child node must exist.")
	assert_not_null(splash_particles, "SplashParticles child node must exist.")
	if rain_particles == null or splash_particles == null:
		return

	for particles: GPUParticles3D in [rain_particles, splash_particles]:
		assert_eq(
			particles.cast_shadow,
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
			"%s must disable shadow casting." % particles.name
		)
		assert_gt(
			particles.visibility_range_end,
			0.0,
			"%s must configure a positive visibility_range_end." % particles.name
		)
		assert_gt(
			particles.visibility_range_end_margin,
			0.0,
			"%s must configure a positive visibility_range_end_margin." % particles.name
		)
		assert_eq(
			particles.visibility_range_fade_mode,
			GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF,
			"%s must enable VISIBILITY_RANGE_FADE_SELF." % particles.name
		)

	var splash_mesh: QuadMesh = splash_particles.draw_pass_1 as QuadMesh
	assert_not_null(splash_mesh, "SplashParticles draw_pass_1 must be a QuadMesh.")
	if splash_mesh == null:
		return

	var splash_mat: StandardMaterial3D = splash_mesh.material as StandardMaterial3D
	assert_not_null(splash_mat, "QuadMesh_splash must assign a lightweight StandardMaterial3D.")
	if splash_mat == null:
		return

	assert_eq(
		splash_mat.shading_mode,
		BaseMaterial3D.SHADING_MODE_UNSHADED,
		"Splash material must be unshaded."
	)
	assert_eq(
		splash_mat.transparency,
		BaseMaterial3D.TRANSPARENCY_ALPHA,
		"Splash material must use alpha transparency."
	)
	assert_eq(
		splash_mat.depth_draw_mode,
		BaseMaterial3D.DEPTH_DRAW_DISABLED,
		"Splash material must disable depth writes."
	)


## Verifies dynamic fallback RainParticles created in rain_controller.gd disables shadow casting
## and configures a positive visibility range.
func test_rain_controller_dynamic_fallback_disables_shadows_and_sets_range() -> void:
	var rain: Node3D = Node3D.new()
	rain.set_script(RAIN_CONTROLLER_SCRIPT)
	add_child_autofree(rain)

	var fallback_particles: GPUParticles3D = (
		rain.get_node_or_null("RainParticles") as GPUParticles3D
	)
	assert_not_null(fallback_particles, "Dynamic fallback RainParticles must be created.")
	if fallback_particles == null:
		return

	assert_eq(
		fallback_particles.cast_shadow,
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		"Dynamic fallback RainParticles must disable shadow casting."
	)
	assert_gt(
		fallback_particles.visibility_range_end,
		0.0,
		"Dynamic fallback RainParticles must set a positive visibility_range_end."
	)
	assert_gt(
		fallback_particles.visibility_range_end_margin,
		0.0,
		"Dynamic fallback RainParticles must set a positive visibility_range_end_margin."
	)
	assert_eq(
		fallback_particles.visibility_range_fade_mode,
		GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF,
		"Dynamic fallback RainParticles must enable VISIBILITY_RANGE_FADE_SELF."
	)


## Verifies snow_particle.gdshader uses depth_draw_never and vertex_lighting without PBR noise or
## discard, while preserving proximity fade and uniform contracts.
func test_snow_particle_shader_lightweight_render_modes() -> void:
	_assert_lightweight_weather_shader(
		SNOW_SHADER_PATH,
		["albedo_color", "flutter_speed", "flutter_amplitude", "proximity_fade_distance"]
	)


## Verifies dust_particle.gdshader uses depth_draw_never and vertex_lighting without PBR noise or
## discard, while preserving proximity fade and uniform contracts.
func test_dust_particle_shader_lightweight_render_modes() -> void:
	_assert_lightweight_weather_shader(
		DUST_SHADER_PATH, ["albedo_color", "drift_speed", "proximity_fade_distance"]
	)


## Shared shader contract assertions for snow and dust particle shaders.
func _assert_lightweight_weather_shader(
	shader_path: String, required_uniforms: Array[String]
) -> void:
	var shader: Shader = load(shader_path) as Shader
	assert_not_null(shader, "%s must load cleanly." % shader_path)
	if shader == null:
		return

	assert_eq(shader.get_mode(), Shader.MODE_SPATIAL, "%s must remain MODE_SPATIAL." % shader_path)

	var code: String = shader.code
	assert_true(
		code.contains("depth_draw_never"), "%s must declare depth_draw_never." % shader_path
	)
	assert_true(code.contains("vertex_lighting"), "%s must declare vertex_lighting." % shader_path)
	assert_true(code.contains("blend_mix"), "%s must preserve blend_mix." % shader_path)
	assert_true(
		code.contains("hint_depth_texture"),
		"%s must preserve hint_depth_texture for proximity fading." % shader_path
	)

	for token: String in FORBIDDEN_WEATHER_SHADER_TOKENS:
		assert_false(code.contains(token), "%s must not contain '%s'." % [shader_path, token])

	var uniform_names: Array[String] = []
	for item: Dictionary in shader.get_shader_uniform_list(true):
		var uniform_name: String = str(item.get("name", ""))
		if not uniform_name.is_empty():
			uniform_names.append(uniform_name)

	for expected_uniform: String in required_uniforms:
		assert_true(
			uniform_names.has(expected_uniform),
			"%s must preserve uniform '%s'." % [shader_path, expected_uniform]
		)
