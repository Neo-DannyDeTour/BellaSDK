## Unit tests for [DynamicFogZone] shader early-exit ordering, uniform contract,
## dense ray-buffer compaction, shortest-timer eviction, and exact active_ray_count uploads.
class_name TestDynamicFogZoneOptimization
extends GutTest

## Packed scene for [DynamicFogZone].
const DYNAMIC_FOG_SCENE: PackedScene = preload("res://environment/DynamicFog/dynamic_fog_zone.tscn")

## Path to the volumetric dynamic fog shader source.
const DYNAMIC_FOG_SHADER_PATH: String = "res://environment/DynamicFog/dynamic_fog.gdshader"


## Verifies dynamic_fog.gdshader preserves MODE_FOG, all uniforms, and early-exit ordering.
func test_shader_early_exit_order_and_uniform_contract() -> void:
	var shader: Shader = load(DYNAMIC_FOG_SHADER_PATH) as Shader
	assert_not_null(shader, "Dynamic fog shader must load cleanly.")
	if shader == null:
		return

	var code: String = shader.code
	assert_eq(shader.get_mode(), Shader.MODE_FOG, "Shader must remain MODE_FOG.")

	var expected_uniforms: Array[String] = [
		"uniform vec4 base_color",
		"uniform vec4 emission_color",
		"uniform float base_density",
		"uniform float height_falloff",
		"uniform float ground_hugging_height",
		"uniform float edge_fade",
		"uniform float wave_speed",
		"uniform float wave_scale",
		"uniform float clump_scale",
		"uniform float clump_contrast",
		"uniform float curl_advection_strength",
		"uniform int active_ray_count",
		"uniform vec4 ray_starts[8]",
		"uniform vec4 ray_ends[8]",
		"uniform int active_actor_count",
		"uniform vec4 actor_positions[8]",
		"uniform vec4 actor_velocities[8]",
	]
	for uniform_decl: String in expected_uniforms:
		assert_true(
			code.find(uniform_decl) != -1,
			"Expected shader uniform declaration missing: %s" % uniform_decl
		)

	var uniform_list: Array = shader.get_shader_uniform_list()
	assert_gt(uniform_list.size(), 0, "Dynamic fog shader must compile and expose uniforms.")

	var fog_idx: int = code.find("void fog()")
	assert_gt(fog_idx, -1, "Shader must define void fog().")
	var fog_body: String = code.substr(fog_idx)

	var idx_base_density: int = fog_body.find("base_density > 0.001")
	var idx_bounds: int = fog_body.find("bounds_mask > 0.001")
	var idx_envelope: int = fog_body.find("base_envelope > 0.001")
	var idx_ray_core_gate: int = fog_body.find("if (active_ray_count > 0)")
	var idx_ray_core_dist: int = fog_body.find("dist <= active_r * 0.25")
	var idx_curl: int = fog_body.find("sample_curl(")
	var idx_carve_exit: int = fog_body.find("carve_transmittance > 0.001")
	var idx_fbm: int = fog_body.find("fbm3(")

	assert_gt(idx_base_density, -1, "Missing base_density early-exit guard.")
	assert_gt(idx_bounds, -1, "Missing bounds_mask early-exit guard.")
	assert_gt(idx_envelope, -1, "Missing base_envelope early-exit guard.")
	assert_gt(idx_ray_core_gate, -1, "Missing active_ray_count pre-curl core check.")
	assert_gt(idx_ray_core_dist, -1, "Missing dist <= active_r * 0.25 core early-exit guard.")
	assert_gt(idx_curl, -1, "Missing sample_curl call.")
	assert_gt(idx_carve_exit, -1, "Missing carve_transmittance early-exit guard.")
	assert_gt(idx_fbm, -1, "Missing fbm3 call.")

	assert_lt(idx_base_density, idx_curl, "base_density guard must precede sample_curl.")
	assert_lt(idx_bounds, idx_curl, "bounds_mask guard must precede sample_curl.")
	assert_lt(idx_envelope, idx_curl, "base_envelope guard must precede sample_curl.")
	assert_lt(idx_ray_core_gate, idx_ray_core_dist, "active_ray_count gate must guard core check.")
	assert_lt(idx_ray_core_dist, idx_curl, "Ray core early exit must precede sample_curl.")
	assert_lt(idx_curl, idx_carve_exit, "carve_transmittance exit must follow ray/actor loops.")
	assert_lt(idx_carve_exit, idx_fbm, "carve_transmittance exit must precede fbm3.")


## Verifies DynamicFogZone uploads exact _live_ray_count and compacts decaying slots contiguously.
func test_carve_coalesce_compaction_and_expiration() -> void:
	var fog: DynamicFogZone = DYNAMIC_FOG_SCENE.instantiate() as DynamicFogZone
	assert_not_null(fog)
	fog.hole_regen_time = 1.0
	add_child_autofree(fog)

	var mat: ShaderMaterial = fog._shader_mat
	assert_not_null(mat, "DynamicFogZone must initialize a ShaderMaterial.")

	# Carve 1 bullet ray: active_ray_count must equal 1 (not MAX_RAYS).
	fog.carve_bullet_ray(Vector3(0.0, 0.5, 0.0), Vector3(0.0, 0.5, 4.0), 0.85)
	assert_eq(fog._live_ray_count, 1)
	assert_eq(int(mat.get_shader_parameter(DynamicFogZone.PARAM_ACTIVE_RAYS)), 1)
	var ends_initial: PackedVector4Array = (
		mat.get_shader_parameter(DynamicFogZone.PARAM_RAY_ENDS) as PackedVector4Array
	)
	var radius_before_coalesce: float = ends_initial[0].w

	# Coalesce a matching fresh shot: count stays 1 and radius grows.
	fog.carve_bullet_ray(Vector3(0.05, 0.5, 0.0), Vector3(0.05, 0.5, 4.0), 0.85)
	assert_eq(fog._live_ray_count, 1)
	assert_eq(int(mat.get_shader_parameter(DynamicFogZone.PARAM_ACTIVE_RAYS)), 1)
	var ends_coalesced: PackedVector4Array = (
		mat.get_shader_parameter(DynamicFogZone.PARAM_RAY_ENDS) as PackedVector4Array
	)
	assert_gt(ends_coalesced[0].w, radius_before_coalesce)

	# Carve a second distinct ray (explosion sphere with 3.0s duration).
	var blast_center: Vector3 = Vector3(12.0, 1.0, -5.0)
	fog.carve_explosion_sphere(blast_center, 3.0, 3.0)
	assert_eq(fog._live_ray_count, 2)
	assert_eq(int(mat.get_shader_parameter(DynamicFogZone.PARAM_ACTIVE_RAYS)), 2)

	# Advance 1.1s so slot 0 (1.0s bullet) expires while slot 1 (3.0s blast) survives.
	fog._physics_process(1.1)
	assert_eq(fog._live_ray_count, 1)
	assert_eq(int(mat.get_shader_parameter(DynamicFogZone.PARAM_ACTIVE_RAYS)), 1)

	# Surviving explosion must be compacted into slot 0 with both starts and ends synced.
	var starts_compacted: PackedVector4Array = (
		mat.get_shader_parameter(DynamicFogZone.PARAM_RAY_STARTS) as PackedVector4Array
	)
	var ends_compacted: PackedVector4Array = (
		mat.get_shader_parameter(DynamicFogZone.PARAM_RAY_ENDS) as PackedVector4Array
	)
	assert_almost_eq(starts_compacted[0].x, blast_center.x, 0.001)
	assert_almost_eq(starts_compacted[0].z, blast_center.z, 0.001)
	assert_gt(starts_compacted[0].w, 0.0)
	assert_almost_eq(ends_compacted[0].x, blast_center.x, 0.001)
	assert_almost_eq(ends_compacted[0].z, blast_center.z, 0.001)
	assert_almost_eq(ends_compacted[0].w, 2.7, 0.001)

	# Vacated tail slot 1 must be zeroed.
	assert_eq(starts_compacted[1], Vector4.ZERO)
	assert_eq(ends_compacted[1], Vector4.ZERO)

	# Advance past remaining duration so all rays expire cleanly.
	fog._physics_process(2.5)
	assert_eq(fog._live_ray_count, 0)
	assert_eq(int(mat.get_shader_parameter(DynamicFogZone.PARAM_ACTIVE_RAYS)), 0)
	var starts_expired: PackedVector4Array = (
		mat.get_shader_parameter(DynamicFogZone.PARAM_RAY_STARTS) as PackedVector4Array
	)
	var ends_expired: PackedVector4Array = (
		mat.get_shader_parameter(DynamicFogZone.PARAM_RAY_ENDS) as PackedVector4Array
	)
	assert_eq(starts_expired[0], Vector4.ZERO)
	assert_eq(ends_expired[0], Vector4.ZERO)


## Verifies full-buffer insertion evicts the slot with the smallest remaining timer.
func test_full_buffer_evicts_smallest_remaining_timer() -> void:
	var fog: DynamicFogZone = DYNAMIC_FOG_SCENE.instantiate() as DynamicFogZone
	assert_not_null(fog)
	add_child_autofree(fog)

	var mat: ShaderMaterial = fog._shader_mat
	assert_not_null(mat)

	# Fill all 8 slots with distinct positions; slot 3 has the shortest duration (0.5s).
	var durations: Array[float] = [4.0, 3.5, 3.0, 0.5, 2.5, 2.0, 1.5, 1.0]
	for i: int in range(DynamicFogZone.MAX_RAYS):
		var center: Vector3 = Vector3(float(i) * 10.0, 1.0, 0.0)
		fog.carve_explosion_sphere(center, 2.0, durations[i])
		assert_eq(fog._live_ray_count, i + 1)
		assert_eq(int(mat.get_shader_parameter(DynamicFogZone.PARAM_ACTIVE_RAYS)), i + 1)

	# Carve a 9th distinct ray: must evict slot 3 (smallest remaining timer) and keep count at 8.
	var ninth_center: Vector3 = Vector3(150.0, 2.0, 5.0)
	fog.carve_explosion_sphere(ninth_center, 2.5, 4.5)
	assert_eq(fog._live_ray_count, DynamicFogZone.MAX_RAYS)
	assert_eq(
		int(mat.get_shader_parameter(DynamicFogZone.PARAM_ACTIVE_RAYS)), DynamicFogZone.MAX_RAYS
	)

	var starts: PackedVector4Array = (
		mat.get_shader_parameter(DynamicFogZone.PARAM_RAY_STARTS) as PackedVector4Array
	)
	var ends: PackedVector4Array = (
		mat.get_shader_parameter(DynamicFogZone.PARAM_RAY_ENDS) as PackedVector4Array
	)
	assert_almost_eq(starts[3].x, ninth_center.x, 0.001)
	assert_almost_eq(starts[3].w, 1.0, 0.001)
	assert_almost_eq(ends[3].x, ninth_center.x, 0.001)
	assert_almost_eq(ends[3].w, 2.25, 0.001)
	# Fresher slot 0 must remain intact.
	assert_almost_eq(starts[0].x, 0.0, 0.001)
