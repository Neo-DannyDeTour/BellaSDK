@tool
## Unit tests verifying WaterBody shader optimization uniforms, ripple lifecycle, and invariants.
class_name TestWaterBodyShaderOptimization
extends GutTest

## Preloaded WaterBody packed scene.
const WATER_BODY_SCENE: PackedScene = preload("res://environment/water_body.tscn")

## Preloaded ArgonWaterBody packed scene.
const ARGON_WATER_BODY_SCENE: PackedScene = preload(
	"res://environment/argon_water_body/argon_water_body.tscn"
)

## Path to the WaterBody spatial shader.
const WATER_SHADER_PATH: String = "res://environment/water_body.gdshader"


## Test subclass recording all shader parameter uploads while delegating to WaterBody.
class RecordingWaterBody:
	extends WaterBody

	## Recorded shader parameter values keyed by uniform StringName.
	var recorded_params: Dictionary = {}

	## Initializes ripple buffer and shader parameters without requiring scene child nodes.
	func _ready() -> void:
		_init_ripple_buffer()
		_cache_material_rid()
		_sync_all_shader_parameters()

	## Records every shader parameter upload before forwarding to RenderingServer.
	func _set_shader_param(param: StringName, value: Variant) -> void:
		recorded_params[param] = value
		super._set_shader_param(param, value)


## Instance of WaterBody under test.
var _water: WaterBody = null


## Instantiates a fresh WaterBody with a unique ShaderMaterial before each test.
func before_each() -> void:
	_water = WATER_BODY_SCENE.instantiate() as WaterBody
	if _water.material_override is ShaderMaterial:
		var duplicated_mat: ShaderMaterial = (
			(_water.material_override as ShaderMaterial).duplicate() as ShaderMaterial
		)
		_water.material_override = duplicated_mat
	add_child_autofree(_water)


## Cleans up test WaterBody reference after each test.
func after_each() -> void:
	if is_instance_valid(_water) and not _water.is_queued_for_deletion():
		_water.queue_free()
	_water = null


## Creates a RecordingWaterBody with a fresh ShaderMaterial bound to water_body.gdshader.
func _create_recording_water_body() -> RecordingWaterBody:
	var spy: RecordingWaterBody = RecordingWaterBody.new()
	var shader: Shader = load(WATER_SHADER_PATH) as Shader
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = shader
	spy.material_override = mat
	spy._init_ripple_buffer()
	spy._sync_all_shader_parameters()
	add_child_autofree(spy)
	return spy


## Verifies PARAM_ACTIVE_RIPPLE_COUNT constant and initial zeroed state after _ready().
func test_active_ripple_count_constant_and_initial_state() -> void:
	assert_eq(
		WaterBody.PARAM_ACTIVE_RIPPLE_COUNT,
		&"active_ripple_count",
		"PARAM_ACTIVE_RIPPLE_COUNT must match shader uniform name."
	)
	assert_eq(_water._active_ripple_count, 0, "Initial _active_ripple_count must be 0.")
	assert_eq(_water._ripple_write_index, 0, "Initial _ripple_write_index must be 0.")
	assert_false(_water._has_active_ripples, "Initial _has_active_ripples must be false.")

	var spy: RecordingWaterBody = _create_recording_water_body()
	assert_true(
		spy.recorded_params.has(WaterBody.PARAM_ACTIVE_RIPPLE_COUNT),
		"_sync_all_shader_parameters must upload active_ripple_count."
	)
	assert_eq(
		int(spy.recorded_params[WaterBody.PARAM_ACTIVE_RIPPLE_COUNT]),
		0,
		"Initial shader active_ripple_count uniform must be 0."
	)


## Verifies spawn_ripple increments _active_ripple_count, clamps at MAX_RIPPLES, and syncs GPU.
func test_spawn_ripple_increments_and_clamps_active_count() -> void:
	var spy: RecordingWaterBody = _create_recording_water_body()
	for i: int in range(1, 5):
		spy.spawn_ripple(Vector3(float(i), 0.0, float(i)), 1.0)
		assert_eq(
			spy._active_ripple_count,
			i,
			"Spawning ripple #%d should set _active_ripple_count to %d." % [i, i]
		)
		assert_eq(
			int(spy.recorded_params[WaterBody.PARAM_ACTIVE_RIPPLE_COUNT]),
			i,
			"Shader active_ripple_count uniform must sync to %d." % i
		)

	for i: int in range(5, WaterBody.MAX_RIPPLES + 6):
		spy.spawn_ripple(Vector3(float(i), 0.0, 0.0), 1.2)

	assert_eq(
		spy._active_ripple_count,
		WaterBody.MAX_RIPPLES,
		"_active_ripple_count must clamp at MAX_RIPPLES after wrap-around."
	)
	assert_eq(
		int(spy.recorded_params[WaterBody.PARAM_ACTIVE_RIPPLE_COUNT]),
		WaterBody.MAX_RIPPLES,
		"Shader active_ripple_count uniform must clamp at MAX_RIPPLES."
	)


## Verifies _clear_expired_ripples resets active count, write index, and shader uniform to 0.
func test_clear_expired_ripples_resets_count_and_write_index() -> void:
	var spy: RecordingWaterBody = _create_recording_water_body()
	spy.spawn_ripple(Vector3(1.0, 0.0, 2.0), 1.0)
	spy.spawn_ripple(Vector3(3.0, 0.0, 4.0), 1.5)
	assert_eq(spy._active_ripple_count, 2)
	assert_eq(spy._ripple_write_index, 2)

	spy._clear_expired_ripples()

	assert_eq(spy._active_ripple_count, 0, "_active_ripple_count must reset to 0 on expiry.")
	assert_eq(spy._ripple_write_index, 0, "_ripple_write_index must reset to 0 on expiry.")
	assert_false(spy._has_active_ripples, "_has_active_ripples must be false after clear.")
	assert_eq(
		int(spy.recorded_params[WaterBody.PARAM_ACTIVE_RIPPLE_COUNT]),
		0,
		"Shader active_ripple_count uniform must reset to 0 on expiry."
	)

	spy.spawn_ripple(Vector3.ZERO, 0.8)
	assert_eq(spy._active_ripple_count, 1, "Next ripple after clear should set count to 1.")
	assert_eq(spy._ripple_write_index, 1, "Next ripple after clear should write to slot 0.")


## Verifies _sync_all_shader_parameters initializes active_ripple_count on a legacy ShaderMaterial.
func test_sync_all_shader_parameters_pushes_active_ripple_count() -> void:
	var spy: RecordingWaterBody = _create_recording_water_body()
	spy.spawn_ripple(Vector3(2.0, 0.0, 2.0), 1.0)
	spy.spawn_ripple(Vector3(4.0, 0.0, 4.0), 1.0)
	spy.recorded_params.clear()

	var shader: Shader = load(WATER_SHADER_PATH) as Shader
	var legacy_mat: ShaderMaterial = ShaderMaterial.new()
	legacy_mat.shader = shader
	spy.material_override = legacy_mat
	spy._sync_all_shader_parameters()

	assert_true(
		spy.recorded_params.has(WaterBody.PARAM_ACTIVE_RIPPLE_COUNT),
		"_sync_all_shader_parameters must push active_ripple_count."
	)
	assert_eq(
		int(spy.recorded_params[WaterBody.PARAM_ACTIVE_RIPPLE_COUNT]),
		2,
		"_sync_all_shader_parameters must upload current _active_ripple_count."
	)


## Verifies water_body.gdshader compiles cleanly and maintains optimization invariants.
func test_water_body_shader_compilation_and_invariants() -> void:
	var shader: Shader = load(WATER_SHADER_PATH) as Shader
	assert_not_null(shader, "water_body.gdshader must load cleanly.")
	assert_eq(shader.get_mode(), Shader.MODE_SPATIAL, "WaterBody shader must be a spatial shader.")

	var uniforms: Array = shader.get_shader_uniform_list(true)
	var uniform_names: Array[String] = []
	for entry: Variant in uniforms:
		if entry is Dictionary:
			var info: Dictionary = entry as Dictionary
			uniform_names.append(str(info.get("name", "")))

	assert_true(
		uniform_names.has("active_ripple_count"),
		"Shader must expose uniform int active_ripple_count."
	)
	assert_true(uniform_names.has("ripples"), "Shader must preserve uniform ripples[16].")
	assert_true(uniform_names.has("enable_ssr"), "Shader must preserve uniform enable_ssr.")
	assert_true(uniform_names.has("foam_color"), "Shader must preserve uniform foam_color.")
	assert_true(uniform_names.has("foam_distance"), "Shader must preserve uniform foam_distance.")
	assert_true(
		uniform_names.has("crest_foam_threshold"),
		"Shader must preserve uniform crest_foam_threshold."
	)

	var code: String = shader.code
	assert_true(
		code.contains("uniform int active_ripple_count = 0;"),
		"Shader must default active_ripple_count to 0 for legacy materials."
	)
	assert_true(
		code.contains("vec3 evaluate_macro_waves("),
		"Shader must split macro wave evaluation into evaluate_macro_waves()."
	)
	assert_true(
		code.contains("vec3 evaluate_ripples("),
		"Shader must split ripple evaluation into evaluate_ripples()."
	)
	assert_false(
		code.contains("for (int i = 0; i < 16; i++)"),
		"Ripple loop must be bounded by active_ripple_count rather than iterating 16 times."
	)
	assert_true(
		code.contains("vec3 gradient_noise_deriv("),
		"Shader must define analytical gradient_noise_deriv() helper."
	)
	assert_true(
		code.contains("float linearize_depth("),
		"Shader must define scalar linearize_depth() helper."
	)
	assert_true(
		code.contains("const int SSR_STEPS = 8;"), "SSR raymarch must be capped at 8 steps."
	)
	assert_true(
		code.contains("smoothstep(10.0, 45.0, dist_to_cam)"),
		"Micro-normal fade must use a finite smoothstep cutoff ending around 45m."
	)
	assert_true(
		code.contains("v_fresnel > 0.15"),
		"SSR Fresnel gate must be raised above the 0.09 floor from fresnel_base = 0.12."
	)


## Verifies both base water scenes disable shadow casting and configure bounded visibility ranges.
func test_base_water_scenes_disable_shadows_and_set_visibility_ranges() -> void:
	assert_eq(
		_water.cast_shadow,
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		"water_body.tscn must disable shadow casting."
	)
	assert_gt(
		_water.visibility_range_end,
		0.0,
		"water_body.tscn must set a positive visibility_range_end."
	)
	assert_almost_eq(
		_water.visibility_range_end,
		55.0,
		0.001,
		"water_body.tscn visibility_range_end should match 55.0m."
	)
	assert_almost_eq(
		_water.visibility_range_end_margin,
		8.0,
		0.001,
		"water_body.tscn visibility_range_end_margin should be 8.0m."
	)
	assert_eq(
		_water.visibility_range_fade_mode,
		GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF,
		"water_body.tscn must set visibility_range_fade_mode to SELF (1)."
	)
	assert_true(
		_water.is_in_group(WaterBody.GROUP_WATER_BODIES),
		"WaterBody must join the 'water_bodies' group when entering the tree."
	)

	var argon: ArgonWaterBody = ARGON_WATER_BODY_SCENE.instantiate() as ArgonWaterBody
	add_child_autofree(argon)
	assert_eq(
		argon.cast_shadow,
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		"argon_water_body.tscn must disable shadow casting."
	)
	assert_gt(
		argon.visibility_range_end,
		0.0,
		"argon_water_body.tscn must set a positive visibility_range_end."
	)
	assert_almost_eq(
		argon.visibility_range_end,
		80.0,
		0.001,
		"argon_water_body.tscn visibility_range_end should match 80.0m pause radius."
	)
	assert_almost_eq(
		argon.visibility_range_end_margin,
		10.0,
		0.001,
		"argon_water_body.tscn visibility_range_end_margin should be 10.0m."
	)
	assert_eq(
		argon.visibility_range_fade_mode,
		GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF,
		"argon_water_body.tscn must set visibility_range_fade_mode to SELF (1)."
	)


## Verifies VideoApplier scales and restores enable_ssr and chromatic_aberration across SSR tiers.
func test_video_applier_scales_water_ssr_and_chromatic_aberration() -> void:
	var spy: RecordingWaterBody = _create_recording_water_body()
	spy.enable_ssr = true
	spy.chromatic_aberration = 0.035

	var disabled_spy: RecordingWaterBody = _create_recording_water_body()
	disabled_spy.enable_ssr = false
	disabled_spy.chromatic_aberration = 0.025

	var tree: SceneTree = get_tree()
	assert_true(
		spy.is_in_group(WaterBody.GROUP_WATER_BODIES),
		"RecordingWaterBody must belong to 'water_bodies' group."
	)

	VideoApplier._apply_gameplay_water(tree, {"ssr": "Off"})
	assert_false(
		bool(spy.recorded_params[WaterBody.PARAM_ENABLE_SSR]),
		"SSR 'Off' tier must disable enable_ssr."
	)
	assert_almost_eq(
		float(spy.recorded_params[WaterBody.PARAM_CHROMATIC_ABERRATION]),
		0.0,
		0.0001,
		"SSR 'Off' tier must zero chromatic_aberration."
	)
	assert_false(
		bool(disabled_spy.recorded_params[WaterBody.PARAM_ENABLE_SSR]),
		"SSR 'Off' tier must keep authored-off enable_ssr disabled."
	)

	VideoApplier._apply_gameplay_water(tree, {"ssr": "Low"})
	assert_true(
		bool(spy.recorded_params[WaterBody.PARAM_ENABLE_SSR]),
		"SSR 'Low' tier must preserve authored enable_ssr = true."
	)
	assert_almost_eq(
		float(spy.recorded_params[WaterBody.PARAM_CHROMATIC_ABERRATION]),
		0.0,
		0.0001,
		"SSR 'Low' tier must zero chromatic_aberration."
	)
	assert_false(
		bool(disabled_spy.recorded_params[WaterBody.PARAM_ENABLE_SSR]),
		"SSR 'Low' tier must preserve authored enable_ssr = false."
	)

	VideoApplier._apply_gameplay_water(tree, {"ssr": "Medium"})
	assert_true(
		bool(spy.recorded_params[WaterBody.PARAM_ENABLE_SSR]),
		"SSR 'Medium' tier must restore authored enable_ssr = true."
	)
	assert_almost_eq(
		float(spy.recorded_params[WaterBody.PARAM_CHROMATIC_ABERRATION]),
		0.035,
		0.0001,
		"SSR 'Medium' tier must restore authored chromatic_aberration."
	)
	assert_false(
		bool(disabled_spy.recorded_params[WaterBody.PARAM_ENABLE_SSR]),
		"SSR 'Medium' tier must preserve authored enable_ssr = false."
	)

	VideoApplier._apply_gameplay_water(tree, {"ssr": "High"})
	assert_true(
		bool(spy.recorded_params[WaterBody.PARAM_ENABLE_SSR]),
		"SSR 'High' tier must restore authored enable_ssr = true."
	)
	assert_almost_eq(
		float(spy.recorded_params[WaterBody.PARAM_CHROMATIC_ABERRATION]),
		0.035,
		0.0001,
		"SSR 'High' tier must restore authored chromatic_aberration."
	)
	assert_almost_eq(
		float(disabled_spy.recorded_params[WaterBody.PARAM_CHROMATIC_ABERRATION]),
		0.025,
		0.0001,
		"SSR 'High' tier must restore authored chromatic_aberration independently per instance."
	)


## Verifies instantiating water_body.tscn gives each instance a distinct ShaderMaterial.
func test_water_body_scene_instances_do_not_share_shader_material() -> void:
	var second: WaterBody = WATER_BODY_SCENE.instantiate() as WaterBody
	add_child_autofree(second)
	assert_ne(
		_water.material_override,
		second.material_override,
		"WaterBody instances must not mutate a shared ShaderMaterial resource."
	)
