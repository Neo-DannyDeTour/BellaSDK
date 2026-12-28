@tool
## Unit tests for [WaveGenerator] stage-batched compute dispatches, push-constant caching,
## and gated downsampling.
class_name TestWaveGeneratorDispatch
extends GutTest

## Path to the wave generator script checked for zero per-frame create_push_constant calls.
const WAVE_GENERATOR_SCRIPT_PATH: String = "res://environment/dynamic_ocean/wave_generator.gd"


## Lightweight fake [RenderingContext] recording compute list events, barriers, and dispatches.
class FakeRenderingContext:
	extends RenderingContext

	var compute_list_begins: int = 0
	var compute_list_ends: int = 0
	var barrier_count: int = 0
	var events: Array[StringName] = []
	var dispatches: Array[Dictionary] = []

	func compute_list_begin() -> int:
		compute_list_begins += 1
		return compute_list_begins

	func compute_list_end() -> void:
		compute_list_ends += 1

	func compute_list_add_barrier(_compute_list: int) -> void:
		barrier_count += 1
		events.append(&"BARRIER")

	func record_dispatch(pipe_name: StringName, push_constant: PackedByteArray) -> void:
		events.append(pipe_name)
		dispatches.append({"pipe": pipe_name, "bytes": push_constant.duplicate()})

	func reset_records() -> void:
		compute_list_begins = 0
		compute_list_ends = 0
		barrier_count = 0
		events.clear()
		dispatches.clear()

	func count_pipe(pipe_name: StringName) -> int:
		var total: int = 0
		for entry: Dictionary in dispatches:
			if entry["pipe"] == pipe_name:
				total += 1
		return total

	func get_dispatches_for(pipe_name: StringName) -> Array[Dictionary]:
		var result: Array[Dictionary] = []
		for entry: Dictionary in dispatches:
			if entry["pipe"] == pipe_name:
				result.append(entry)
		return result


## Builds a [WaveGenerator] wired to a [FakeRenderingContext] and recording pipeline callables.
func _make_generator(map_sz: int = 256, cpu_sz: int = 128) -> Dictionary:
	var fake_ctx: FakeRenderingContext = FakeRenderingContext.new()
	var wg: WaveGenerator = WaveGenerator.new()
	wg.map_size = map_sz
	wg.cpu_map_size = cpu_sz
	wg.context = fake_ctx
	wg.is_initialized = true
	var pipe_names: Array[StringName] = [
		WaveGenerator.PIPE_SPECTRUM_COMPUTE,
		WaveGenerator.PIPE_SPECTRUM_MODULATE,
		WaveGenerator.PIPE_FFT_COMPUTE,
		WaveGenerator.PIPE_TRANSPOSE,
		WaveGenerator.PIPE_FFT_UNPACK,
		WaveGenerator.PIPE_DOWNSAMPLE,
	]
	for pipe_name: StringName in pipe_names:
		wg.pipelines[pipe_name] = func(
			_ctx: RenderingContext, _list: int, pc: PackedByteArray = PackedByteArray()
		) -> void:
			fake_ctx.record_dispatch(pipe_name, pc)
	add_child_autofree(wg)
	return {"wg": wg, "ctx": fake_ctx}


## Creates a configured [WaveCascadeParameters] with distinct per-cascade values.
func _make_params(
	idx: int, should_regen: bool = false, tile_len: float = 64.0
) -> WaveCascadeParameters:
	var p: WaveCascadeParameters = WaveCascadeParameters.new()
	p.spectrum_seed = Vector2i(100 + idx * 7, -200 - idx * 13)
	p.tile_length = Vector2(tile_len, tile_len * 1.25)
	p.wind_speed = 12.0 + float(idx) * 4.5
	p.wind_direction = 30.0 * float(idx)
	p.fetch_length = 150.0 + float(idx) * 50.0
	p.swell = 0.25 + float(idx) * 0.2
	p.detail = 0.8 - float(idx) * 0.1
	p.spread = 0.3 + float(idx) * 0.15
	p.whitecap = 0.4 + float(idx) * 0.1
	p.foam_amount = 3.0 + float(idx) * 1.5
	p.loop_period = 0.0 if idx == 0 else float(idx) * 4.0
	p.time = 10.0 + float(idx) * 2.5
	p.should_generate_spectrum = should_regen
	return p


## Verifies 3-cascade idle update emits 4 barriers, 0 downsamples, and stage-batched order.
func test_idle_3_cascades_emits_4_barriers_and_0_downsamples() -> void:
	var harness: Dictionary = _make_generator()
	var wg: WaveGenerator = harness["wg"]
	var ctx: FakeRenderingContext = harness["ctx"]
	var params: Array[WaveCascadeParameters] = [
		_make_params(0, false, 256.0),
		_make_params(1, false, 67.0),
		_make_params(2, false, 17.0),
	]

	wg.update(0.016, params, PackedInt32Array(), false)

	assert_eq(ctx.compute_list_begins, 1)
	assert_eq(ctx.compute_list_ends, 1)
	assert_eq(ctx.barrier_count, 4, "Idle 3-cascade update must emit exactly 4 barriers.")
	assert_eq(
		ctx.count_pipe(WaveGenerator.PIPE_DOWNSAMPLE), 0, "Idle update must dispatch 0 downsamples."
	)
	assert_eq(ctx.count_pipe(WaveGenerator.PIPE_SPECTRUM_COMPUTE), 0)

	var expected_events: Array[StringName] = [
		WaveGenerator.PIPE_SPECTRUM_MODULATE,
		WaveGenerator.PIPE_SPECTRUM_MODULATE,
		WaveGenerator.PIPE_SPECTRUM_MODULATE,
		&"BARRIER",
		WaveGenerator.PIPE_FFT_COMPUTE,
		WaveGenerator.PIPE_FFT_COMPUTE,
		WaveGenerator.PIPE_FFT_COMPUTE,
		&"BARRIER",
		WaveGenerator.PIPE_TRANSPOSE,
		WaveGenerator.PIPE_TRANSPOSE,
		WaveGenerator.PIPE_TRANSPOSE,
		&"BARRIER",
		WaveGenerator.PIPE_FFT_COMPUTE,
		WaveGenerator.PIPE_FFT_COMPUTE,
		WaveGenerator.PIPE_FFT_COMPUTE,
		&"BARRIER",
		WaveGenerator.PIPE_FFT_UNPACK,
		WaveGenerator.PIPE_FFT_UNPACK,
		WaveGenerator.PIPE_FFT_UNPACK,
	]
	assert_eq(ctx.events, expected_events, "Stages must batch across cascades with 1 barrier each.")


## Verifies 3-cascade readback update emits 5 barriers and 1 downsample for the requested cascade.
func test_readback_3_cascades_emits_5_barriers_and_1_downsample() -> void:
	var harness: Dictionary = _make_generator(1024, 128)
	var wg: WaveGenerator = harness["wg"]
	var ctx: FakeRenderingContext = harness["ctx"]
	var params: Array[WaveCascadeParameters] = [
		_make_params(0, false),
		_make_params(1, false),
		_make_params(2, false),
	]

	wg.update(0.016, params, PackedInt32Array([1]), false)

	assert_eq(ctx.barrier_count, 5, "Readback update must emit 5 barriers.")
	assert_eq(
		ctx.count_pipe(WaveGenerator.PIPE_DOWNSAMPLE),
		1,
		"Readback update must dispatch exactly 1 downsample."
	)
	assert_eq(ctx.events[ctx.events.size() - 2], &"BARRIER")
	assert_eq(ctx.events[ctx.events.size() - 1], WaveGenerator.PIPE_DOWNSAMPLE)

	var ds_dispatches: Array[Dictionary] = ctx.get_dispatches_for(WaveGenerator.PIPE_DOWNSAMPLE)
	var ds_bytes: PackedByteArray = ds_dispatches[0]["bytes"]
	assert_eq(ds_bytes.decode_s32(0), 1, "Downsample must target cascade index 1.")
	assert_almost_eq(ds_bytes.decode_float(4), 8.0, 0.0001, "Downsample ratio must be 1024/128.")


## Verifies spectrum regeneration adds exactly 1 extra barrier and clears flags on all cascades.
func test_spectrum_regeneration_adds_1_barrier_and_clears_flags() -> void:
	var harness: Dictionary = _make_generator()
	var wg: WaveGenerator = harness["wg"]
	var ctx: FakeRenderingContext = harness["ctx"]
	var params: Array[WaveCascadeParameters] = [
		_make_params(0, true),
		_make_params(1, true),
		_make_params(2, true),
	]

	wg.update(0.016, params, PackedInt32Array(), false)

	assert_eq(ctx.barrier_count, 5, "Spectrum regen + idle must emit 5 barriers (4 + 1).")
	assert_eq(ctx.count_pipe(WaveGenerator.PIPE_SPECTRUM_COMPUTE), 3)
	assert_eq(ctx.count_pipe(WaveGenerator.PIPE_DOWNSAMPLE), 0)
	for p: WaveCascadeParameters in params:
		assert_false(
			p.should_generate_spectrum, "should_generate_spectrum must be cleared on every cascade."
		)

	# Partial spectrum regeneration + 1 downsample must emit 6 barriers (5 + 1).
	ctx.reset_records()
	params[2].should_generate_spectrum = true
	wg.update(0.016, params, PackedInt32Array([0]), false)

	assert_eq(ctx.barrier_count, 6, "Spectrum regen + readback must emit 6 barriers (5 + 1).")
	assert_eq(ctx.count_pipe(WaveGenerator.PIPE_SPECTRUM_COMPUTE), 1)
	assert_eq(ctx.count_pipe(WaveGenerator.PIPE_DOWNSAMPLE), 1)
	assert_false(params[2].should_generate_spectrum)


## Verifies direct callers omitting optional arguments keep full downsampling by default.
func test_default_update_downsamples_all_active_cascades() -> void:
	var harness: Dictionary = _make_generator()
	var wg: WaveGenerator = harness["wg"]
	var ctx: FakeRenderingContext = harness["ctx"]
	var params: Array[WaveCascadeParameters] = [
		_make_params(0, false),
		_make_params(1, false),
		_make_params(2, false),
	]

	wg.update(0.016, params)

	assert_eq(ctx.barrier_count, 5)
	assert_eq(ctx.count_pipe(WaveGenerator.PIPE_DOWNSAMPLE), 3)
	var ds_dispatches: Array[Dictionary] = ctx.get_dispatches_for(WaveGenerator.PIPE_DOWNSAMPLE)
	for i: int in range(3):
		var ds_bytes: PackedByteArray = ds_dispatches[i]["bytes"]
		assert_eq(ds_bytes.decode_s32(0), i)


## Verifies every stage's push-constant bytes match RenderingContext.create_push_constant().
func test_push_constant_byte_layouts_match_create_push_constant() -> void:
	var harness: Dictionary = _make_generator(512, 128)
	var wg: WaveGenerator = harness["wg"]
	var ctx: FakeRenderingContext = harness["ctx"]
	var params: Array[WaveCascadeParameters] = [
		_make_params(0, true, 256.0),
		_make_params(1, true, 67.0),
		_make_params(2, true, 17.0),
	]

	wg.update(0.025, params)

	var spec_dispatches: Array[Dictionary] = ctx.get_dispatches_for(
		WaveGenerator.PIPE_SPECTRUM_COMPUTE
	)
	var mod_dispatches: Array[Dictionary] = ctx.get_dispatches_for(
		WaveGenerator.PIPE_SPECTRUM_MODULATE
	)
	var fft_dispatches: Array[Dictionary] = ctx.get_dispatches_for(WaveGenerator.PIPE_FFT_COMPUTE)
	var trans_dispatches: Array[Dictionary] = ctx.get_dispatches_for(WaveGenerator.PIPE_TRANSPOSE)
	var unpack_dispatches: Array[Dictionary] = ctx.get_dispatches_for(WaveGenerator.PIPE_FFT_UNPACK)
	var ds_dispatches: Array[Dictionary] = ctx.get_dispatches_for(WaveGenerator.PIPE_DOWNSAMPLE)

	var ratio: float = float(wg.map_size) / float(wg.cpu_map_size)
	for i: int in range(3):
		var p: WaveCascadeParameters = params[i]
		var alpha: float = wg.jonswap_alpha(float(p.wind_speed), float(p.fetch_length) * 1e3)
		var omega: float = wg.jonswap_peak_angular_frequency(
			float(p.wind_speed), float(p.fetch_length) * 1e3
		)
		var expected_spec: PackedByteArray = (
			RenderingContext
			. create_push_constant(
				[
					int(p.spectrum_seed.x),
					int(p.spectrum_seed.y),
					float(p.tile_length.x),
					float(p.tile_length.y),
					float(alpha),
					float(omega),
					float(p.wind_speed),
					float(deg_to_rad(float(p.wind_direction))),
					float(WaveGenerator.DEPTH),
					float(p.swell),
					float(p.detail),
					float(p.spread),
					int(i),
					0.0,
					0.0,
					0.0,
				]
			)
		)
		assert_eq(spec_dispatches[i]["bytes"], expected_spec)

		var expected_mod: PackedByteArray = (
			RenderingContext
			. create_push_constant(
				[
					float(p.tile_length.x),
					float(p.tile_length.y),
					float(WaveGenerator.DEPTH),
					float(p.time),
					int(i),
					float(p.loop_period),
					0.0,
					0.0,
				]
			)
		)
		assert_eq(mod_dispatches[i]["bytes"], expected_mod)

		var expected_fft: PackedByteArray = RenderingContext.create_push_constant(
			[int(i), 0.0, 0.0, 0.0]
		)
		assert_eq(fft_dispatches[i]["bytes"], expected_fft)
		assert_eq(fft_dispatches[3 + i]["bytes"], expected_fft)
		assert_eq(trans_dispatches[i]["bytes"], expected_fft)

		var expected_unpack: PackedByteArray = (
			RenderingContext
			. create_push_constant(
				[
					int(i),
					float(p.whitecap),
					float(p.foam_grow_rate),
					float(p.foam_decay_rate),
				]
			)
		)
		assert_eq(unpack_dispatches[i]["bytes"], expected_unpack)

		var expected_ds: PackedByteArray = RenderingContext.create_push_constant(
			[int(i), float(ratio), 0.0, 0.0]
		)
		assert_eq(ds_dispatches[i]["bytes"], expected_ds)


## Verifies cached push-constant buffers are reused without calling create_push_constant().
func test_cached_push_constants_reuse_buffers_without_per_frame_allocations() -> void:
	var source: String = FileAccess.get_file_as_string(WAVE_GENERATOR_SCRIPT_PATH)
	assert_false(source.is_empty(), "wave_generator.gd must be readable.")
	assert_eq(
		source.find("create_push_constant("),
		-1,
		"WaveGenerator must not allocate push constants via create_push_constant()."
	)

	var harness: Dictionary = _make_generator(1024, 128)
	var wg: WaveGenerator = harness["wg"]
	wg._ensure_push_constant_caches(3)

	assert_eq(wg._pc_spectrum_compute.size(), 64)
	assert_eq(wg._pc_spectrum_modulate.size(), 32)
	assert_eq(wg._pc_fft_unpack.size(), 16)
	assert_eq(wg._fft_push_constants.size(), 3)
	assert_eq(wg._downsample_push_constants.size(), 3)

	var params: Array[WaveCascadeParameters] = [
		_make_params(0, false),
		_make_params(1, false),
		_make_params(2, false),
	]
	for _frame: int in range(5):
		wg.update(0.016, params, PackedInt32Array(), false)

	assert_eq(wg._fft_push_constants.size(), 3)
	assert_eq(wg._downsample_push_constants.size(), 3)
	assert_eq(wg._pc_spectrum_modulate.size(), 32)
	assert_eq(wg._pc_fft_unpack.size(), 16)


## Verifies out-of-bounds, duplicate, null-cascade, and cascade-count growth edge cases.
func test_edge_cases_bounds_duplicates_nulls_and_cascade_growth() -> void:
	var harness: Dictionary = _make_generator(256, 128)
	var wg: WaveGenerator = harness["wg"]
	var ctx: FakeRenderingContext = harness["ctx"]
	wg._ensure_push_constant_caches(2)

	var params: Array[WaveCascadeParameters] = [
		_make_params(0, false),
		null,
		_make_params(2, false),
		_make_params(3, false),
	]

	# Request out-of-bounds (-1, 99), null cascade (1), and duplicate valid index (2, 2).
	wg.update(0.016, params, PackedInt32Array([-1, 1, 2, 2, 99]), false)

	assert_eq(wg._fft_push_constants.size(), 4, "Caches must grow when parameters exceed initial.")
	assert_eq(wg._downsample_push_constants.size(), 4)
	assert_eq(ctx.count_pipe(WaveGenerator.PIPE_SPECTRUM_MODULATE), 3, "Null cascade skipped.")
	assert_eq(
		ctx.count_pipe(WaveGenerator.PIPE_DOWNSAMPLE),
		1,
		"Only unique valid non-null cascade 2 should be downsampled."
	)
	var ds_dispatches: Array[Dictionary] = ctx.get_dispatches_for(WaveGenerator.PIPE_DOWNSAMPLE)
	var ds_bytes: PackedByteArray = ds_dispatches[0]["bytes"]
	assert_eq(ds_bytes.decode_s32(0), 2)
