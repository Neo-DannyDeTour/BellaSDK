## Unit tests for [VolumetricRayCarveBuffer] ring wraparound, coalescing, decay, and uniforms.
class_name TestVolumetricRayCarveBuffer
extends GutTest


## Verifies shared constants and pre-allocated zeroed buffer state after initialization.
func test_constants_and_initial_state() -> void:
	assert_eq(VolumetricRayCarveBuffer.MAX_RAYS, 8)
	assert_eq(VolumetricRayCarveBuffer.PARAM_ACTIVE_RAYS, &"active_ray_count")
	assert_eq(VolumetricRayCarveBuffer.PARAM_RAY_STARTS, &"ray_starts")
	assert_eq(VolumetricRayCarveBuffer.PARAM_RAY_ENDS, &"ray_ends")

	var buf: VolumetricRayCarveBuffer = VolumetricRayCarveBuffer.new()
	assert_eq(buf.live_ray_count, 0)
	assert_eq(buf.next_ray_slot, 0)


## Verifies DynamicFogZone coalescing profile (0.12 step, 2.0 cap) and staleness cutoff.
func test_coalescing_dynamic_fog_profile() -> void:
	var buf: VolumetricRayCarveBuffer = VolumetricRayCarveBuffer.new(0.12, 2.0)
	var mat: ShaderMaterial = ShaderMaterial.new()

	var allocated: bool = buf.record_segment(
		mat, Vector3(0.0, 1.0, 0.0), Vector3(0.0, 1.0, 5.0), 1.85, 2.0
	)
	assert_true(allocated)
	assert_eq(buf.live_ray_count, 1)
	assert_eq(buf.next_ray_slot, 1)

	# Matching fresh shot coalesces: +0.12 -> 1.97, does not consume a new slot.
	var coalesced_first: bool = buf.record_segment(
		mat, Vector3(0.1, 1.0, 0.0), Vector3(0.1, 1.0, 6.0), 1.0, 3.5
	)
	assert_false(coalesced_first)
	assert_eq(buf.live_ray_count, 1)
	assert_eq(buf.next_ray_slot, 1)

	var ends_raw: Variant = mat.get_shader_parameter(VolumetricRayCarveBuffer.PARAM_RAY_ENDS)
	assert_true(ends_raw is PackedVector4Array)
	var ends: PackedVector4Array = ends_raw as PackedVector4Array
	assert_almost_eq(ends[0].w, 1.97, 0.001)

	# Second matching fresh shot clamps at 2.0 cap.
	var coalesced_second: bool = buf.record_segment(
		mat, Vector3(0.0, 1.0, 0.0), Vector3(0.0, 1.0, 5.0), 1.0, 2.0
	)
	assert_false(coalesced_second)
	var ends_capped: PackedVector4Array = (
		mat.get_shader_parameter(VolumetricRayCarveBuffer.PARAM_RAY_ENDS) as PackedVector4Array
	)
	assert_almost_eq(ends_capped[0].w, 2.0, 0.001)

	# Coalescing extended the timer to 3.5s (vs initial 2.0s duration), so 0.2s decay stays fresh.
	buf.step_decay(mat, 0.2)
	var extended_starts: PackedVector4Array = (
		mat.get_shader_parameter(VolumetricRayCarveBuffer.PARAM_RAY_STARTS) as PackedVector4Array
	)
	assert_gt(extended_starts[0].w, 0.96)

	# Decay past 0.96 normalized life (remaining 1.7 / 2.0 = 0.85) so a new slot is allocated.
	buf.step_decay(mat, 1.6)
	var after_stale: bool = buf.record_segment(
		mat, Vector3(0.0, 1.0, 0.0), Vector3(0.0, 1.0, 5.0), 1.0, 2.0
	)
	assert_true(after_stale)
	assert_eq(buf.live_ray_count, 2)
	assert_eq(buf.next_ray_slot, 2)


## Verifies SmokeGrenadeCloud coalescing profile (0.14 step, 2.35 cap).
func test_coalescing_smoke_cloud_profile() -> void:
	var buf: VolumetricRayCarveBuffer = VolumetricRayCarveBuffer.new(0.14, 2.35)
	var mat: ShaderMaterial = ShaderMaterial.new()

	assert_true(buf.record_segment(mat, Vector3.ZERO, Vector3(4.0, 0.0, 0.0), 2.15, 4.0))
	assert_false(buf.record_segment(mat, Vector3(0.1, 0.0, 0.0), Vector3(4.0, 0.0, 0.0), 1.2, 4.0))
	var ends_step1: PackedVector4Array = (
		mat.get_shader_parameter(VolumetricRayCarveBuffer.PARAM_RAY_ENDS) as PackedVector4Array
	)
	assert_almost_eq(ends_step1[0].w, 2.29, 0.001)

	assert_false(buf.record_segment(mat, Vector3.ZERO, Vector3(4.0, 0.0, 0.0), 1.2, 4.0))
	var ends_step2: PackedVector4Array = (
		mat.get_shader_parameter(VolumetricRayCarveBuffer.PARAM_RAY_ENDS) as PackedVector4Array
	)
	assert_almost_eq(ends_step2[0].w, 2.35, 0.001)
	assert_eq(buf.live_ray_count, 1)


## Verifies 8-slot ring buffer wraparound overwrites slot 0 on the 9th distinct ray.
func test_ring_buffer_wraparound() -> void:
	var buf: VolumetricRayCarveBuffer = VolumetricRayCarveBuffer.new(0.12, 2.0)
	var mat: ShaderMaterial = ShaderMaterial.new()

	for i: int in range(VolumetricRayCarveBuffer.MAX_RAYS):
		var origin: Vector3 = Vector3(float(i) * 10.0, 0.0, 0.0)
		var target: Vector3 = origin + Vector3(0.0, 0.0, 5.0)
		assert_true(buf.record_segment(mat, origin, target, 1.0 + float(i) * 0.1, 2.0))

	assert_eq(buf.live_ray_count, VolumetricRayCarveBuffer.MAX_RAYS)
	assert_eq(buf.next_ray_slot, 0)

	var ninth_start: Vector3 = Vector3(100.0, 2.0, 3.0)
	var ninth_end: Vector3 = Vector3(100.0, 2.0, 8.0)
	assert_true(buf.record_segment(mat, ninth_start, ninth_end, 1.75, 2.5))
	assert_eq(buf.live_ray_count, VolumetricRayCarveBuffer.MAX_RAYS)
	assert_eq(buf.next_ray_slot, 1)

	var starts: PackedVector4Array = (
		mat.get_shader_parameter(VolumetricRayCarveBuffer.PARAM_RAY_STARTS) as PackedVector4Array
	)
	var ends: PackedVector4Array = (
		mat.get_shader_parameter(VolumetricRayCarveBuffer.PARAM_RAY_ENDS) as PackedVector4Array
	)
	assert_almost_eq(starts[0].x, 100.0, 0.001)
	assert_almost_eq(starts[0].w, 1.0, 0.001)
	assert_almost_eq(ends[0].z, 8.0, 0.001)
	assert_almost_eq(ends[0].w, 1.75, 0.001)


## Verifies spherical blast helper builds a 0.1m vertical segment and clamps short durations.
func test_record_sphere_and_duration_clamping() -> void:
	var buf: VolumetricRayCarveBuffer = VolumetricRayCarveBuffer.new()
	var mat: ShaderMaterial = ShaderMaterial.new()

	var center: Vector3 = Vector3(3.0, 4.0, 5.0)
	assert_true(buf.record_sphere(mat, center, 2.5, 0.01))
	assert_eq(buf.live_ray_count, 1)

	var starts: PackedVector4Array = (
		mat.get_shader_parameter(VolumetricRayCarveBuffer.PARAM_RAY_STARTS) as PackedVector4Array
	)
	var ends: PackedVector4Array = (
		mat.get_shader_parameter(VolumetricRayCarveBuffer.PARAM_RAY_ENDS) as PackedVector4Array
	)
	assert_almost_eq(starts[0].y, 3.95, 0.0001)
	assert_almost_eq(ends[0].y, 4.05, 0.0001)
	assert_almost_eq(ends[0].w, 2.5, 0.0001)

	# Duration was clamped to 0.1s, so stepping 0.05s leaves normalized life at 0.5.
	var remaining_active: int = buf.step_decay(mat, 0.05)
	assert_eq(remaining_active, 1)
	var decayed_starts: PackedVector4Array = (
		mat.get_shader_parameter(VolumetricRayCarveBuffer.PARAM_RAY_STARTS) as PackedVector4Array
	)
	assert_almost_eq(decayed_starts[0].w, 0.5, 0.001)


## Verifies decay normalization, in-place compaction, and exact active_ray_count uniforms.
func test_step_decay_to_zero_and_shader_uniforms() -> void:
	var buf: VolumetricRayCarveBuffer = VolumetricRayCarveBuffer.new()
	var mat: ShaderMaterial = ShaderMaterial.new()

	assert_true(buf.record_segment(mat, Vector3.ZERO, Vector3(0.0, 0.0, 4.0), 1.0, 1.0))
	assert_eq(int(mat.get_shader_parameter(VolumetricRayCarveBuffer.PARAM_ACTIVE_RAYS)), 1)
	assert_true(buf.record_segment(mat, Vector3(20.0, 0.0, 0.0), Vector3(20.0, 0.0, 4.0), 1.5, 2.0))
	assert_eq(int(mat.get_shader_parameter(VolumetricRayCarveBuffer.PARAM_ACTIVE_RAYS)), 2)

	# After 1.0s, slot 0 expires and slot 1 compacts into slot 0 at half life (0.5).
	assert_eq(buf.step_decay(mat, 1.0), 1)
	assert_eq(buf.live_ray_count, 1)
	assert_eq(int(mat.get_shader_parameter(VolumetricRayCarveBuffer.PARAM_ACTIVE_RAYS)), 1)
	var mid_starts: PackedVector4Array = (
		mat.get_shader_parameter(VolumetricRayCarveBuffer.PARAM_RAY_STARTS) as PackedVector4Array
	)
	var mid_ends: PackedVector4Array = (
		mat.get_shader_parameter(VolumetricRayCarveBuffer.PARAM_RAY_ENDS) as PackedVector4Array
	)
	assert_almost_eq(mid_starts[0].x, 20.0, 0.0001)
	assert_almost_eq(mid_starts[0].w, 0.5, 0.001)
	assert_almost_eq(mid_ends[0].x, 20.0, 0.0001)
	assert_almost_eq(mid_ends[0].w, 1.5, 0.001)
	assert_eq(mid_starts[1], Vector4.ZERO)
	assert_eq(mid_ends[1], Vector4.ZERO)

	# After another 1.0s, the compacted slot expires and active_ray_count drops to 0.
	assert_eq(buf.step_decay(mat, 1.0), 0)
	assert_eq(buf.live_ray_count, 0)
	assert_eq(int(mat.get_shader_parameter(VolumetricRayCarveBuffer.PARAM_ACTIVE_RAYS)), 0)
	var final_starts: PackedVector4Array = (
		mat.get_shader_parameter(VolumetricRayCarveBuffer.PARAM_RAY_STARTS) as PackedVector4Array
	)
	assert_eq(final_starts[0], Vector4.ZERO)
