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
		"uniform sampler3D noise_lut : filter_linear, repeat_enable;",
	]
	for uniform_decl: String in expected_uniforms:
		assert_true(
			code.find(uniform_decl) != -1,
			"Expected shader uniform declaration missing: %s" % uniform_decl
		)

	assert_true(
		code.find("texture(noise_lut,") != -1, "Shader must sample noise_lut via texture()."
	)
	assert_eq(
		code.find("volumetric_fbm3("), -1, "Shader must not call procedural volumetric_fbm3()."
	)
	assert_eq(
		code.find("volumetric_sample_curl("),
		-1,
		"Shader must not call procedural volumetric_sample_curl()."
	)
	assert_eq(code.find("value_noise3d("), -1, "Shader must not call procedural value_noise3d().")
	assert_eq(code.find("hash31("), -1, "Shader must not call procedural hash31().")

	var uniform_list: Array = shader.get_shader_uniform_list()
	assert_gt(uniform_list.size(), 0, "Dynamic fog shader must compile and expose uniforms.")
	var found_lut_uniform: bool = false
	for entry_raw: Variant in uniform_list:
		if entry_raw is Dictionary:
			var entry: Dictionary = entry_raw
			if str(entry.get("name", "")) == "noise_lut":
				found_lut_uniform = true
				break
	assert_true(found_lut_uniform, "Compiled shader uniform list must expose noise_lut.")

	var fog_idx: int = code.find("void fog()")
	assert_gt(fog_idx, -1, "Shader must define void fog().")
	var fog_body: String = code.substr(fog_idx)

	var idx_base_density: int = fog_body.find("base_density > 0.001")
	var idx_bounds: int = fog_body.find("bounds_mask > 0.001")
	var idx_envelope: int = fog_body.find("base_envelope > 0.001")
	var idx_curl: int = fog_body.find("sample_curl(")
	var idx_ray_gate: int = fog_body.find("if (active_ray_count > 0)")
	var idx_ray_core_dist: int = fog_body.find("dist <= active_r * 0.25")
	var idx_carve_exit: int = fog_body.find("carve_transmittance > 0.001")
	var idx_actor_loop: int = fog_body.find("active_actor_count")
	var idx_fbm: int = fog_body.find("fbm3(")

	assert_gt(idx_base_density, -1, "Missing base_density early-exit guard.")
	assert_gt(idx_bounds, -1, "Missing bounds_mask early-exit guard.")
	assert_gt(idx_envelope, -1, "Missing base_envelope early-exit guard.")
	assert_gt(idx_curl, -1, "Missing sample_curl call.")
	assert_eq(
		fog_body.count("sample_curl("), 1, "sample_curl() must be evaluated once per active froxel."
	)
	assert_gt(idx_ray_gate, -1, "Missing active_ray_count gate.")
	assert_gt(idx_ray_core_dist, -1, "Missing dist <= active_r * 0.25 core early-exit guard.")
	assert_gt(idx_carve_exit, -1, "Missing carve_transmittance early-exit guard.")
	assert_gt(idx_actor_loop, -1, "Missing actor wake loop.")
	assert_gt(idx_fbm, -1, "Missing fbm3 call.")

	# Verify a single ray closest_point_on_segment() loop (1 ray loop + 1 actor wake loop = 2 total).
	var actor_section_start: int = fog_body.find("active_actor_count")
	var ray_section: String = fog_body.substr(idx_ray_gate, actor_section_start - idx_ray_gate)
	assert_eq(
		ray_section.count("closest_point_on_segment("),
		1,
		"Ray carve pass must run a single closest_point_on_segment() loop."
	)
	assert_eq(
		fog_body.count("closest_point_on_segment("),
		2,
		"Shader must have only one ray loop and one actor wake loop calling closest_point_on_segment()."
	)

	assert_lt(idx_base_density, idx_curl, "base_density guard must precede sample_curl.")
	assert_lt(idx_bounds, idx_curl, "bounds_mask guard must precede sample_curl.")
	assert_lt(idx_envelope, idx_curl, "base_envelope guard must precede sample_curl.")
	assert_lt(idx_curl, idx_ray_gate, "sample_curl must precede ray carve loop.")
	assert_lt(idx_ray_gate, idx_ray_core_dist, "active_ray_count gate must guard core check.")
	assert_lt(
		idx_ray_core_dist, idx_carve_exit, "Ray carve loop must precede carve_transmittance guard."
	)
	assert_lt(
		idx_carve_exit, idx_actor_loop, "carve_transmittance guard must gate actor wake loop."
	)
	assert_lt(idx_carve_exit, idx_fbm, "carve_transmittance guard must precede fbm3.")


## Verifies DynamicFogZone binds the exact same cached 32x32x32 RGBA8 LUT as SmokeGrenadeCloud.
func test_shared_noise_lut_binding_matches_smoke_grenade_cloud() -> void:
	var shared_lut: ImageTexture3D = SmokeGrenadeCloud.get_shared_noise_lut()
	assert_not_null(shared_lut, "Shared 3D noise LUT must be created.")
	if shared_lut == null:
		return

	assert_same(
		VolumetricNoiseLut.get_shared_noise_lut(),
		shared_lut,
		"VolumetricNoiseLut and SmokeGrenadeCloud must return the exact same cached LUT."
	)
	assert_eq(shared_lut.get_width(), 32, "Shared LUT width must be 32.")
	assert_eq(shared_lut.get_height(), 32, "Shared LUT height must be 32.")
	assert_eq(shared_lut.get_depth(), 32, "Shared LUT depth must be 32.")
	assert_eq(shared_lut.get_format(), Image.FORMAT_RGBA8, "Shared LUT format must be RGBA8.")
	assert_false(shared_lut.has_mipmaps(), "Shared LUT must not allocate mipmaps.")

	var fog: DynamicFogZone = DYNAMIC_FOG_SCENE.instantiate() as DynamicFogZone
	assert_not_null(fog)
	add_child_autofree(fog)

	var mat: ShaderMaterial = fog._shader_mat
	assert_not_null(mat, "DynamicFogZone must initialize a ShaderMaterial.")
	if mat == null:
		return

	var bound_lut: Variant = mat.get_shader_parameter(DynamicFogZone.PARAM_NOISE_LUT)
	assert_same(
		bound_lut,
		shared_lut,
		"DynamicFogZone must bind the exact same ImageTexture3D instance as SmokeGrenadeCloud."
	)

	# Updating static uniforms (as triggered by @tool property edits) must keep noise_lut bound.
	fog.base_density = 2.0
	var bound_after_sync: Variant = mat.get_shader_parameter(DynamicFogZone.PARAM_NOISE_LUT)
	assert_same(
		bound_after_sync,
		shared_lut,
		"_sync_static_uniforms() must keep the shared noise_lut bound."
	)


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
