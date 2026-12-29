@tool
## Regression and unit tests for asynchronous initial [Ocean] CPU displacement readbacks.
class_name TestOceanAsyncReadback
extends GutTest

## Path to the ocean script verified for non-blocking initial readbacks.
const OCEAN_SCRIPT_PATH: String = "res://environment/dynamic_ocean/ocean.gd"


## Creates a solid-color RGBAH byte array matching a square [param size] texture.
func _make_rgbah_bytes(size: int, color: Color) -> PackedByteArray:
	var img: Image = Image.create_empty(size, size, false, Image.FORMAT_RGBAH)
	img.fill(color)
	return img.get_data()


## Creates a cascade parameter resource with the given scale and tile length.
func _make_cascade(disp_scale: float, tile_len: float = 64.0) -> WaveCascadeParameters:
	var cascade: WaveCascadeParameters = WaveCascadeParameters.new()
	cascade.displacement_scale = disp_scale
	cascade.tile_length = Vector2(tile_len, tile_len)
	return cascade


## Extracts the source body of a function named [param func_name] from [param source].
func _extract_function_body(source: String, func_name: String) -> String:
	var lines: PackedStringArray = source.split("\n")
	var start_prefix: String = "func %s(" % func_name
	var collecting: bool = false
	var collected: PackedStringArray = PackedStringArray()
	for line: String in lines:
		if not collecting:
			if line.begins_with(start_prefix):
				collecting = true
				collected.append(line)
		else:
			if line.begins_with("func "):
				break
			collected.append(line)
	return "\n".join(collected)


## Regression guard ensuring _do_initial_texture_readback never uses synchronous texture_get_data().
func test_initial_readback_uses_async_api_and_no_sync_call() -> void:
	var source: String = FileAccess.get_file_as_string(OCEAN_SCRIPT_PATH)
	assert_false(source.is_empty(), "ocean.gd source must be readable.")

	var init_body: String = _extract_function_body(source, "_do_initial_texture_readback")
	assert_false(init_body.is_empty(), "_do_initial_texture_readback must exist in ocean.gd.")
	assert_string_contains(
		init_body,
		"texture_get_data_async(",
		"_do_initial_texture_readback must use device.texture_get_data_async()."
	)
	assert_eq(
		init_body.find("texture_get_data("),
		-1,
		"_do_initial_texture_readback must not call synchronous device.texture_get_data()."
	)

	var bake_body: String = _extract_function_body(source, "bake_waves_to_res_routine")
	assert_string_contains(
		bake_body,
		"RenderingServer.force_sync()",
		"Offline bake_waves_to_res_routine must remain intact."
	)


## Verifies cascade filtering, generation increment, cache clearing, and stale callback rejection.
func test_setup_and_generation_filtering() -> void:
	var ocean: Ocean = Ocean.new()
	add_child_autofree(ocean)

	var gen: WaveGenerator = WaveGenerator.new()
	gen.cpu_map_size = 4
	ocean.add_child(gen)
	ocean.wave_generator = gen

	ocean.parameters = [
		_make_cascade(1.0, 128.0),
		_make_cascade(0.0, 64.0),
		_make_cascade(0.5, 32.0),
	]

	var first_gen: int = ocean._readback_generation
	assert_gt(first_gen, 0, "Generation counter must increment when setting parameters.")
	assert_eq(
		ocean._active_readback_indices,
		PackedInt32Array([0, 2]),
		"Only cascades with displacement_scale > 0.001 should be queued."
	)
	assert_true(
		ocean._cpu_displacement_keys.is_empty(),
		"CPU displacement keys must be cleared until async callbacks arrive."
	)

	# Simulate stale callback from an earlier generation.
	var stale_bytes: PackedByteArray = _make_rgbah_bytes(4, Color(0.0, 9.0, 0.0, 1.0))
	ocean._on_texture_data_received(stale_bytes, 0, first_gen - 1, true)
	assert_false(
		ocean.cpu_displacement_textures.has(0),
		"Stale generation callback must not populate cpu_displacement_textures."
	)

	# Reassigning parameters bumps generation and invalidates first_gen callbacks.
	ocean.parameters = [_make_cascade(1.5, 96.0)]
	var second_gen: int = ocean._readback_generation
	assert_gt(second_gen, first_gen, "Reassigning parameters must increment generation.")
	assert_eq(ocean._active_readback_indices, PackedInt32Array([0]))

	ocean._on_texture_data_received(stale_bytes, 0, first_gen, true)
	assert_false(
		ocean.cpu_displacement_textures.has(0),
		"Callbacks from invalidated generation must be dropped."
	)

	var fresh_bytes: PackedByteArray = _make_rgbah_bytes(4, Color(0.0, 2.0, 0.0, 1.0))
	ocean._on_texture_data_received(fresh_bytes, 0, second_gen, true)
	assert_true(ocean.cpu_displacement_textures.has(0))
	assert_eq(ocean._cpu_displacement_keys, PackedInt32Array([0]))
	assert_eq(ocean._pending_initial_readbacks, 0)


## Verifies empty callback payload decrements pending counter so steady-state updates can retry.
func test_empty_payload_decrements_pending_and_gates_steady_state() -> void:
	var ocean: Ocean = Ocean.new()
	add_child_autofree(ocean)

	var gen: WaveGenerator = WaveGenerator.new()
	gen.cpu_map_size = 4
	ocean.add_child(gen)
	ocean.wave_generator = gen

	ocean.parameters = [_make_cascade(1.0, 128.0), _make_cascade(1.0, 64.0)]
	var current_gen: int = ocean._readback_generation
	ocean._pending_initial_readbacks = 2

	# While initial readbacks are pending, steady-state updates must not overlap.
	ocean._displacement_textures_update_time = 10.0
	var reserved: Vector2i = ocean._reserve_next_readback(0.1)
	assert_eq(
		reserved,
		Vector2i(-1, -1),
		"Steady-state readback must not reserve while initial readbacks are pending."
	)
	assert_false(
		ocean._is_reading_back,
		"Steady-state readback must not start while initial readbacks are pending."
	)

	# Empty PackedByteArray must cleanly decrement pending initial readbacks.
	ocean._on_texture_data_received(PackedByteArray(), 0, current_gen, true)
	assert_eq(ocean._pending_initial_readbacks, 1)
	assert_false(ocean.cpu_displacement_textures.has(0))

	ocean._on_texture_data_received(PackedByteArray(), 1, current_gen, true)
	assert_eq(ocean._pending_initial_readbacks, 0)

	# Steady-state empty payload must also clear _is_reading_back.
	ocean._is_reading_back = true
	ocean._on_texture_data_received(PackedByteArray(), 0, current_gen, false)
	assert_false(ocean._is_reading_back)


## Verifies get_height uses Gerstner fallback when empty, handles partial arrival, and uses maps.
func test_get_height_fallback_partial_and_complete_arrival() -> void:
	var ocean: Ocean = Ocean.new()
	add_child_autofree(ocean)

	var gen: WaveGenerator = WaveGenerator.new()
	gen.cpu_map_size = 4
	ocean.add_child(gen)
	ocean.wave_generator = gen

	var c0: WaveCascadeParameters = _make_cascade(1.0, 50.0)
	var c1: WaveCascadeParameters = _make_cascade(2.0, 25.0)
	ocean.parameters = [c0, c1]
	ocean.time = 1.25
	var current_gen: int = ocean._readback_generation
	var sample_pos: Vector3 = Vector3(3.5, 0.0, -2.0)

	var expected_g0: float = (
		MathUtils.gerstner_wave(sample_pos, Vector2(1.0, 0.2), 0.35, c0.tile_length.x, ocean.time).y
		* c0.displacement_scale
	)
	var expected_g1: float = (
		MathUtils.gerstner_wave(sample_pos, Vector2(1.0, 0.2), 0.35, c1.tile_length.x, ocean.time).y
		* c1.displacement_scale
	)

	# Before any callback completes, get_height returns pure Gerstner fallback.
	var h_empty: float = ocean.get_height(sample_pos)
	assert_almost_eq(h_empty, expected_g0 + expected_g1, 0.001)

	# Partial arrival: cascade 0 arrives with g=1.5; cascade 1 still uses Gerstner fallback.
	var bytes0: PackedByteArray = _make_rgbah_bytes(4, Color(0.0, 1.5, 0.0, 1.0))
	ocean._on_texture_data_received(bytes0, 0, current_gen, true)
	var h_partial: float = ocean.get_height(sample_pos)
	assert_almost_eq(h_partial, 1.5 * c0.displacement_scale + expected_g1, 0.01)

	# Full arrival: cascade 1 arrives with g=0.75; both cascades now sample CPU displacement maps.
	var bytes1: PackedByteArray = _make_rgbah_bytes(4, Color(0.0, 0.75, 0.0, 1.0))
	ocean._on_texture_data_received(bytes1, 1, current_gen, true)
	var h_full: float = ocean.get_height(sample_pos)
	assert_almost_eq(h_full, 1.5 * c0.displacement_scale + 0.75 * c1.displacement_scale, 0.01)


## Verifies _reserve_next_readback gates while busy/pending and cycles round-robin when due.
func test_reserve_next_readback_round_robin_and_gating() -> void:
	var ocean: Ocean = Ocean.new()
	add_child_autofree(ocean)

	var gen: WaveGenerator = WaveGenerator.new()
	gen.cpu_map_size = 4
	ocean.add_child(gen)
	ocean.wave_generator = gen

	ocean.parameters = [
		_make_cascade(1.0, 128.0),
		_make_cascade(0.0, 64.0),
		_make_cascade(0.5, 32.0),
	]
	var current_gen: int = ocean._readback_generation
	ocean._pending_initial_readbacks = 1
	ocean._displacement_textures_update_time = 10.0

	# Must not reserve while initial readbacks are still pending.
	assert_eq(ocean._reserve_next_readback(0.016), Vector2i(-1, -1))
	assert_false(ocean._is_reading_back)

	# Complete initial readbacks, but timer is below interval -> no reservation.
	ocean._pending_initial_readbacks = 0
	ocean._displacement_textures_update_time = 0.0
	assert_eq(ocean._reserve_next_readback(0.001), Vector2i(-1, -1))
	assert_false(ocean._is_reading_back)

	# Advance past time_per_tex -> reserves next active cascade in round-robin order (index 2).
	ocean._displacement_textures_update_time = 1.0
	var first_req: Vector2i = ocean._reserve_next_readback(0.016)
	assert_eq(first_req, Vector2i(2, current_gen))
	assert_true(ocean._is_reading_back)

	# While _is_reading_back is true, subsequent calls must not overlap.
	ocean._displacement_textures_update_time = 1.0
	assert_eq(ocean._reserve_next_readback(0.016), Vector2i(-1, -1))

	# Completing the readback allows reserving the next active cascade (wraps to index 0).
	ocean._is_reading_back = false
	ocean._displacement_textures_update_time = 1.0
	var second_req: Vector2i = ocean._reserve_next_readback(0.016)
	assert_eq(second_req, Vector2i(0, current_gen))
	assert_true(ocean._is_reading_back)


## Verifies Ocean coordinates downsample gating across _ready, _process, and baking.
func test_ocean_downsample_coordination_contracts() -> void:
	var source: String = FileAccess.get_file_as_string(OCEAN_SCRIPT_PATH)
	assert_false(source.is_empty(), "ocean.gd source must be readable.")

	var ready_body: String = _extract_function_body(source, "_ready")
	assert_string_contains(
		ready_body,
		"_update_water(0.016)",
		"_ready() must keep default full downsampling before initial readbacks."
	)

	var process_body: String = _extract_function_body(source, "_process")
	var reserve_pos: int = process_body.find("_reserve_next_readback(")
	var update_pos: int = process_body.find("_update_water(")
	assert_gt(reserve_pos, -1, "_process() must call _reserve_next_readback().")
	assert_gt(update_pos, reserve_pos, "_process() must reserve readback before _update_water().")
	assert_string_contains(
		process_body,
		"_update_water(sim_delta, _single_downsample_index, false)",
		"_process() must downsample only the selected cascade on readback frames."
	)
	assert_string_contains(
		process_body,
		"_update_water(sim_delta, _empty_downsample_indices, false)",
		"_process() must skip downsampling on idle frames."
	)

	var bake_body: String = _extract_function_body(source, "bake_waves_to_res_routine")
	assert_string_contains(
		bake_body,
		"_update_water(0.0, _empty_downsample_indices, false)",
		"bake_waves_to_res_routine() must skip downsampling on initial bake step."
	)
	assert_string_contains(
		bake_body,
		"_update_water(time_step, _empty_downsample_indices, false)",
		"bake_waves_to_res_routine() must skip downsampling during frame bake loop."
	)


## Subclass observing parent [Ocean] state when [WaveGenerator.release_gpu_resources] executes.
class _ExitOrderWaveGenerator:
	extends WaveGenerator

	var observed_ocean: Ocean = null
	var exit_generation: int = -1
	var exit_is_reading_back: bool = true
	var exit_pending_initial: int = -1
	var exit_downsampled_rid_valid: bool = true
	var exit_disp_rid_valid: bool = true
	var exit_norm_rid_valid: bool = true
	var release_called: bool = false

	func release_gpu_resources() -> void:
		release_called = true
		if is_instance_valid(observed_ocean):
			exit_generation = observed_ocean._readback_generation
			exit_is_reading_back = observed_ocean._is_reading_back
			exit_pending_initial = observed_ocean._pending_initial_readbacks
			exit_downsampled_rid_valid = observed_ocean._downsampled_texture_rid.is_valid()
			exit_disp_rid_valid = observed_ocean.displacement_maps.texture_rd_rid.is_valid()
			exit_norm_rid_valid = observed_ocean.normal_maps.texture_rd_rid.is_valid()
		super.release_gpu_resources()


## Verifies bottom-up Ocean tree exit invalidates readbacks before WaveGenerator releases GPU state.
func test_bottom_up_tree_exit_invalidates_ocean_before_wave_generator_exit() -> void:
	var ocean: Ocean = Ocean.new()
	add_child(ocean)

	var gen: _ExitOrderWaveGenerator = _ExitOrderWaveGenerator.new()
	gen.observed_ocean = ocean
	ocean.add_child(gen)
	ocean.wave_generator = gen
	ocean._connect_wave_generator_signals()

	var fake_ctx: RenderingContext = RenderingContext.create()
	gen.context = fake_ctx
	gen.is_initialized = true
	gen.descriptors[WaveGenerator.KEY_DOWNSAMPLED] = RenderingContext.Descriptor.new(
		RID(), RenderingDevice.UNIFORM_TYPE_IMAGE
	)
	ocean._is_reading_back = true
	ocean._pending_initial_readbacks = 2
	var gen_before_exit: int = ocean._readback_generation

	remove_child(ocean)

	assert_true(
		gen.release_called, "WaveGenerator.release_gpu_resources() must execute on tree exit."
	)
	assert_gt(
		gen.exit_generation,
		gen_before_exit,
		"Ocean must increment _readback_generation before WaveGenerator releases GPU resources."
	)
	assert_false(
		gen.exit_is_reading_back,
		"Ocean must clear _is_reading_back before WaveGenerator releases GPU resources."
	)
	assert_eq(
		gen.exit_pending_initial,
		0,
		"Ocean must reset _pending_initial_readbacks before WaveGenerator releases GPU resources."
	)
	assert_false(
		gen.exit_downsampled_rid_valid,
		"Ocean must clear _downsampled_texture_rid before WaveGenerator releases GPU resources."
	)
	assert_false(
		gen.exit_disp_rid_valid,
		"Ocean must unbind displacement_maps before WaveGenerator releases GPU resources."
	)
	assert_false(
		gen.exit_norm_rid_valid,
		"Ocean must unbind normal_maps before WaveGenerator releases GPU resources."
	)
	assert_false(gen.is_initialized, "WaveGenerator must reset is_initialized on exit.")
	assert_true(gen.pipelines.is_empty(), "WaveGenerator must clear pipelines on exit.")
	assert_true(gen.descriptors.is_empty(), "WaveGenerator must clear descriptors on exit.")
	assert_null(gen.context, "WaveGenerator must detach context on exit.")
	assert_false(
		is_instance_valid(fake_ctx),
		"Headless release_gpu_resources() must free detached RenderingContext directly."
	)

	ocean.free()


## Verifies map_size and parameters setters invalidate in-flight readbacks and reset CPU cache.
func test_map_size_and_parameters_reconfiguration_invalidation() -> void:
	var ocean: Ocean = Ocean.new()
	add_child_autofree(ocean)

	var gen: WaveGenerator = WaveGenerator.new()
	gen.cpu_map_size = 4
	ocean.add_child(gen)
	ocean.wave_generator = gen

	# Changing map_size with empty parameters should not queue readbacks.
	ocean.map_size = Ocean.WaveMapResolution.RES_512
	assert_eq(ocean._pending_initial_readbacks, 0)

	# Configure parameters and deliver a valid displacement map.
	ocean.parameters = [_make_cascade(1.0, 64.0)]
	var gen_after_params: int = ocean._readback_generation
	var bytes: PackedByteArray = _make_rgbah_bytes(4, Color(0.0, 1.25, 0.0, 1.0))
	ocean._on_texture_data_received(bytes, 0, gen_after_params, true)
	assert_true(ocean.cpu_displacement_textures.has(0))
	assert_eq(ocean._pending_initial_readbacks, 0)

	# Changing map_size while in tree with active parameters must invalidate and re-setup readbacks.
	ocean._is_reading_back = true
	ocean.map_size = Ocean.WaveMapResolution.RES_256
	var gen_after_map_size: int = ocean._readback_generation
	assert_gt(
		gen_after_map_size,
		gen_after_params,
		"map_size setter must increment _readback_generation when parameters are active."
	)
	assert_false(ocean._is_reading_back, "map_size setter must clear _is_reading_back.")
	assert_true(
		ocean.cpu_displacement_textures.is_empty(),
		"map_size setter must clear cached CPU displacement textures."
	)
	assert_true(
		ocean._cpu_displacement_keys.is_empty(),
		"map_size setter must clear cached CPU displacement keys."
	)
	assert_eq(
		ocean._pending_initial_readbacks,
		0,
		"Headless map_size initial readback must cleanly decrement pending count to zero."
	)
	assert_eq(ocean._active_readback_indices, PackedInt32Array([0]))

	# Stale callback from before map_size change must be dropped.
	ocean._on_texture_data_received(bytes, 0, gen_after_params, true)
	assert_false(
		ocean.cpu_displacement_textures.has(0),
		"Stale callback from before map_size change must be ignored."
	)

	# Reassigning parameters must invalidate map_size generation and reset active cascades.
	ocean._is_reading_back = true
	ocean.parameters = [_make_cascade(0.5, 32.0), _make_cascade(1.0, 128.0)]
	var gen_after_reparams: int = ocean._readback_generation
	assert_gt(
		gen_after_reparams,
		gen_after_map_size,
		"Reassigning parameters must increment _readback_generation."
	)
	assert_false(ocean._is_reading_back)
	assert_eq(ocean._pending_initial_readbacks, 0)
	assert_eq(ocean._active_readback_indices, PackedInt32Array([0, 1]))


## Verifies render-thread readbacks reject stale generations and clear flags on invalid RID.
func test_render_thread_readbacks_reject_stale_generation_and_handle_invalid_rid() -> void:
	var ocean: Ocean = Ocean.new()
	add_child_autofree(ocean)

	ocean.parameters = [_make_cascade(1.0, 64.0), _make_cascade(1.0, 32.0)]
	var current_gen: int = ocean._readback_generation

	# Stale steady-state readback must return without clearing current generation's flag.
	ocean._is_reading_back = true
	ocean._do_texture_readback(0, current_gen - 1)
	assert_true(
		ocean._is_reading_back,
		"Stale _do_texture_readback() must not clear _is_reading_back for current generation."
	)

	# Current generation steady-state readback with invalid RID/headless device must clear flag.
	ocean._do_texture_readback(0, current_gen)
	assert_false(
		ocean._is_reading_back,
		"Current _do_texture_readback() must clear _is_reading_back when RID or device is invalid."
	)

	# Stale initial readback must return without decrementing current generation's pending count.
	ocean._pending_initial_readbacks = 2
	ocean._do_initial_texture_readback([0, 1], current_gen - 1)
	assert_eq(
		ocean._pending_initial_readbacks,
		2,
		"Stale _do_initial_texture_readback() must not decrement current pending count."
	)

	# Current generation initial readback with invalid RID/headless device must decrement count.
	ocean._do_initial_texture_readback([0, 1], current_gen)
	assert_eq(
		ocean._pending_initial_readbacks,
		0,
		"Current _do_initial_texture_readback() must decrement pending count on invalid RID/device."
	)


## Verifies WaveGenerator.release_gpu_resources() and get_downsampled_texture_rid() contracts.
func test_wave_generator_release_gpu_resources_and_rid_snapshot_contracts() -> void:
	var gen: WaveGenerator = WaveGenerator.new()
	add_child_autofree(gen)

	assert_false(
		gen.get_downsampled_texture_rid().is_valid(),
		"get_downsampled_texture_rid() must return invalid RID when descriptors are empty."
	)

	var fake_ctx: RenderingContext = RenderingContext.create()
	gen.context = fake_ctx
	gen.is_initialized = true
	gen.descriptors[WaveGenerator.KEY_DOWNSAMPLED] = RenderingContext.Descriptor.new(
		RID(), RenderingDevice.UNIFORM_TYPE_IMAGE
	)
	gen.release_gpu_resources()

	assert_false(gen.is_initialized)
	assert_true(gen.pipelines.is_empty())
	assert_true(gen.descriptors.is_empty())
	assert_null(gen.context)
	assert_false(is_instance_valid(fake_ctx))

	var ocean_source: String = FileAccess.get_file_as_string(OCEAN_SCRIPT_PATH)
	var steady_body: String = _extract_function_body(ocean_source, "_do_texture_readback")
	var initial_body: String = _extract_function_body(ocean_source, "_do_initial_texture_readback")
	assert_eq(
		steady_body.find("wave_generator.descriptors"),
		-1,
		"_do_texture_readback() must not read wave_generator.descriptors directly."
	)
	assert_eq(
		initial_body.find("wave_generator.descriptors"),
		-1,
		"_do_initial_texture_readback() must not read wave_generator.descriptors directly."
	)
	assert_string_contains(
		steady_body,
		"_downsampled_texture_rid",
		"_do_texture_readback() must read the mutex-protected _downsampled_texture_rid snapshot."
	)
	assert_string_contains(
		initial_body,
		"_downsampled_texture_rid",
		"_do_initial_texture_readback() must read the mutex-protected _downsampled_texture_rid."
	)

	var setup_body: String = _extract_function_body(ocean_source, "_setup_wave_generator")
	var inv_pos: int = setup_body.find("_invalidate_readbacks()")
	var clear_pos: int = setup_body.find("_clear_rd_texture_refs()")
	var init_pos: int = setup_body.find("wave_generator.init_gpu(")
	assert_gt(inv_pos, -1, "_setup_wave_generator() must call _invalidate_readbacks().")
	assert_gt(
		clear_pos,
		inv_pos,
		"_setup_wave_generator() must call _invalidate_readbacks() before _clear_rd_texture_refs()."
	)
	assert_gt(
		init_pos,
		clear_pos,
		"_setup_wave_generator() must clear RD texture refs before calling init_gpu()."
	)

	var wg_source: String = FileAccess.get_file_as_string(
		"res://environment/dynamic_ocean/wave_generator.gd"
	)
	var release_body: String = _extract_function_body(wg_source, "release_gpu_resources")
	assert_string_contains(
		release_body,
		"RenderingServer.call_on_render_thread(",
		"release_gpu_resources() must defer context.free onto the render thread when RD is active."
	)
