@tool
## Handles the compute pipeline for wave spectra generation and inverse FFT.
class_name WaveGenerator
extends Node

## Emitted when GPU resources and cascade textures have been fully allocated.
signal textures_created(displacement_rid: RID, normal_rid: RID)

## Gravitational acceleration constant used in wave dispersion mathematics.
const G: float = 9.81
## Assumed water depth in meters for finite-depth dispersion calculations.
const DEPTH: float = 20.0

## Pre-allocated compute pipeline and descriptor keys.
const KEY_SPECTRUM: StringName = &"spectrum"
const KEY_BUTTERFLY: StringName = &"butterfly_factors"
const KEY_FFT_BUFFER: StringName = &"fft_buffer"
const KEY_DISPLACEMENT: StringName = &"displacement_map"
const KEY_NORMAL: StringName = &"normal_map"
const KEY_DOWNSAMPLED: StringName = &"downsampled_map"

const PIPE_SPECTRUM_COMPUTE: StringName = &"spectrum_compute"
const PIPE_SPECTRUM_MODULATE: StringName = &"spectrum_modulate"
const PIPE_FFT_BUTTERFLY: StringName = &"fft_butterfly"
const PIPE_FFT_COMPUTE: StringName = &"fft_compute"
const PIPE_TRANSPOSE: StringName = &"transpose"
const PIPE_FFT_UNPACK: StringName = &"fft_unpack"
const PIPE_DOWNSAMPLE: StringName = &"downsample"

## Resolution of the generated wave maps.
var map_size: int
## Resolution of the downsampled CPU map used for buoyancy queries.
var cpu_map_size: int = 128
## Compute rendering context wrapping [RenderingDevice] operations.
var context: RenderingContext
## Cache holding compiled compute pipelines.
var pipelines: Dictionary[StringName, Callable] = {}
## Cache holding texture and buffer descriptors.
var descriptors: Dictionary[StringName, RenderingContext.Descriptor] = {}
## Cached cascade parameters passed down from the parent ocean simulation.
var pass_parameters: Array[WaveCascadeParameters] = []
## Tracks whether the compute context and descriptors are allocated and ready.
var is_initialized: bool = false

## Pre-built static push-constant buffers for FFT and transpose stages per cascade.
var _fft_push_constants: Array[PackedByteArray] = []
## Pre-built static push-constant buffers for downsample passes per cascade.
var _downsample_push_constants: Array[PackedByteArray] = []
## Reusable 64-byte scratch push-constant buffer for PIPE_SPECTRUM_COMPUTE.
var _pc_spectrum_compute: PackedByteArray = PackedByteArray()
## Reusable 32-byte scratch push-constant buffer for PIPE_SPECTRUM_MODULATE.
var _pc_spectrum_modulate: PackedByteArray = PackedByteArray()
## Reusable 16-byte scratch push-constant buffer for PIPE_FFT_UNPACK.
var _pc_fft_unpack: PackedByteArray = PackedByteArray()
## Cached map_size / cpu_map_size ratio used to build _downsample_push_constants.
var _cached_downsample_ratio: float = -1.0
## Reusable scratch array storing valid non-null cascade indices for a frame.
var _active_indices: PackedInt32Array = PackedInt32Array()
## Reusable scratch array storing validated cascade indices requested for downsampling.
var _downsample_targets: PackedInt32Array = PackedInt32Array()


## Disables per-frame node polling in favor of parent-driven lockstep updates.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)


## Releases GPU resources and defers rendering context disposal onto the render thread.
func release_gpu_resources() -> void:
	is_initialized = false
	pipelines.clear()
	descriptors.clear()
	if is_instance_valid(context):
		var old_context: RenderingContext = context
		context = null
		if RenderingServer.get_rendering_device():
			RenderingServer.call_on_render_thread(old_context.free)
		else:
			old_context.free()
	else:
		context = null


## Returns the downsampled CPU displacement texture [RID], or an invalid [RID] if unavailable.
func get_downsampled_texture_rid() -> RID:
	if not descriptors.has(KEY_DOWNSAMPLED):
		return RID()
	var desc: RenderingContext.Descriptor = descriptors[KEY_DOWNSAMPLED]
	if not is_instance_valid(desc):
		return RID()
	return desc.rid


## Releases GPU resources after tree_exiting and cleans up remaining context on predelete.
func _notification(what: int) -> void:
	if what == NOTIFICATION_EXIT_TREE:
		release_gpu_resources()
	elif what == NOTIFICATION_PREDELETE:
		if is_instance_valid(context):
			context.free()
		context = null


## Allocates GPU textures, buffers, and compute pipelines for the wave system.
func init_gpu(num_cascades: int) -> void:
	release_gpu_resources()

	var rd: RenderingDevice = RenderingServer.get_rendering_device()
	if not rd:
		return

	context = RenderingContext.create(rd)
	var spectrum_compute_shader: RID = context.load_shader(
		"res://environment/dynamic_ocean/shaders/compute/spectrum_compute.glsl"
	)
	var fft_butterfly_shader: RID = context.load_shader(
		"res://environment/dynamic_ocean/shaders/compute/fft_butterfly.glsl"
	)
	var spectrum_modulate_shader: RID = context.load_shader(
		"res://environment/dynamic_ocean/shaders/compute/spectrum_modulate.glsl"
	)
	var fft_compute_shader: RID = context.load_shader(
		"res://environment/dynamic_ocean/shaders/compute/fft_compute.glsl"
	)
	var transpose_shader: RID = context.load_shader(
		"res://environment/dynamic_ocean/shaders/compute/transpose.glsl"
	)
	var fft_unpack_shader: RID = context.load_shader(
		"res://environment/dynamic_ocean/shaders/compute/fft_unpack.glsl"
	)
	var downsample_shader: RID = context.load_shader(
		"res://environment/dynamic_ocean/shaders/compute/downsample_compute.glsl"
	)

	var dims: Vector2i = Vector2i(map_size, map_size)
	var num_fft_stages: int = int(log(float(map_size)) / log(2.0))
	var cpu_dims: Vector2i = Vector2i(cpu_map_size, cpu_map_size)

	descriptors[KEY_SPECTRUM] = context.create_texture(
		dims,
		RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
		RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT,
		num_cascades
	)
	descriptors[KEY_BUTTERFLY] = context.create_storage_buffer(num_fft_stages * map_size * 4 * 4)
	descriptors[KEY_FFT_BUFFER] = context.create_storage_buffer(
		num_cascades * map_size * map_size * 4 * 2 * 2 * 4
	)
	descriptors[KEY_DISPLACEMENT] = context.create_texture(
		dims,
		RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
		(
			RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
			| RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
			| RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
			| RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
		),
		num_cascades
	)
	descriptors[KEY_NORMAL] = context.create_texture(
		dims,
		RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
		(
			RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
			| RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
			| RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
		),
		num_cascades
	)
	descriptors[KEY_DOWNSAMPLED] = context.create_texture(
		cpu_dims,
		RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
		RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT,
		num_cascades
	)

	var spectrum_set: RID = context.create_descriptor_set(
		[descriptors[KEY_SPECTRUM]], spectrum_compute_shader, 0
	)
	var spectrum_modulate_set_0: RID = context.create_descriptor_set(
		[descriptors[KEY_SPECTRUM]], spectrum_modulate_shader, 0
	)
	var spectrum_modulate_set_1: RID = context.create_descriptor_set(
		[descriptors[KEY_FFT_BUFFER]], spectrum_modulate_shader, 1
	)
	var fft_butterfly_set: RID = context.create_descriptor_set(
		[descriptors[KEY_BUTTERFLY]], fft_butterfly_shader, 0
	)
	var fft_compute_set: RID = context.create_descriptor_set(
		[descriptors[KEY_BUTTERFLY], descriptors[KEY_FFT_BUFFER]], fft_compute_shader, 0
	)
	var transpose_set: RID = context.create_descriptor_set(
		[descriptors[KEY_BUTTERFLY], descriptors[KEY_FFT_BUFFER]], transpose_shader, 0
	)
	var unpack_set_0: RID = context.create_descriptor_set(
		[descriptors[KEY_DISPLACEMENT], descriptors[KEY_NORMAL]], fft_unpack_shader, 0
	)
	var unpack_set_1: RID = context.create_descriptor_set(
		[descriptors[KEY_FFT_BUFFER]], fft_unpack_shader, 1
	)
	var downsample_set: RID = context.create_descriptor_set(
		[descriptors[KEY_DISPLACEMENT], descriptors[KEY_DOWNSAMPLED]], downsample_shader, 0
	)

	var group_16: int = int(map_size / 16.0)
	var group_32: int = int(map_size / 32.0)
	var group_butterfly: int = maxi(1, int(map_size / 2.0 / 64.0))
	var group_cpu: int = int(cpu_map_size / 16.0)

	pipelines[PIPE_SPECTRUM_COMPUTE] = context.create_pipeline(
		[group_16, group_16, 1], [spectrum_set], spectrum_compute_shader
	)
	pipelines[PIPE_SPECTRUM_MODULATE] = context.create_pipeline(
		[group_16, group_16, 1],
		[spectrum_modulate_set_0, spectrum_modulate_set_1],
		spectrum_modulate_shader
	)
	pipelines[PIPE_FFT_BUTTERFLY] = context.create_pipeline(
		[group_butterfly, num_fft_stages, 1], [fft_butterfly_set], fft_butterfly_shader
	)
	pipelines[PIPE_FFT_COMPUTE] = context.create_pipeline(
		[1, map_size, 4], [fft_compute_set], fft_compute_shader
	)
	pipelines[PIPE_TRANSPOSE] = context.create_pipeline(
		[group_32, group_32, 4], [transpose_set], transpose_shader
	)
	pipelines[PIPE_FFT_UNPACK] = context.create_pipeline(
		[group_16, group_16, 1], [unpack_set_0, unpack_set_1], fft_unpack_shader
	)
	pipelines[PIPE_DOWNSAMPLE] = context.create_pipeline(
		[group_cpu, group_cpu, 1], [downsample_set], downsample_shader
	)

	var compute_list: int = context.compute_list_begin()
	pipelines[PIPE_FFT_BUTTERFLY].call(context, compute_list)
	context.compute_list_end()

	_cached_downsample_ratio = -1.0
	_ensure_push_constant_caches(num_cascades)

	is_initialized = true
	var disp_desc: RenderingContext.Descriptor = descriptors[KEY_DISPLACEMENT]
	var norm_desc: RenderingContext.Descriptor = descriptors[KEY_NORMAL]
	textures_created.emit(disp_desc.rid, norm_desc.rid)


## Updates cascade timing and dispatches all cascades stage-batched in a single compute list.
func update(
	delta: float,
	parameters: Array[WaveCascadeParameters],
	downsample_indices: PackedInt32Array = PackedInt32Array(),
	downsample_all: bool = true
) -> void:
	if parameters.is_empty():
		return

	if not is_initialized or pipelines.is_empty():
		init_gpu(maxi(2, parameters.size()))
		return

	pass_parameters = parameters
	_active_indices.clear()
	for i: int in range(parameters.size()):
		var params: WaveCascadeParameters = parameters[i]
		if params == null:
			continue

		var f_amount: float = float(params.foam_amount)
		params.time += delta
		params.foam_grow_rate = delta * f_amount * 7.5
		params.foam_decay_rate = delta * maxf(0.5, 10.0 - f_amount) * 1.15
		_active_indices.append(i)

	if _active_indices.is_empty():
		return

	_ensure_push_constant_caches(parameters.size())
	var compute_list: int = context.compute_list_begin()

	var ran_spectrum: bool = false
	for idx: int in _active_indices:
		var params: WaveCascadeParameters = parameters[idx]
		if params.should_generate_spectrum:
			_encode_spectrum_compute_push_constant(idx, params)
			pipelines[PIPE_SPECTRUM_COMPUTE].call(context, compute_list, _pc_spectrum_compute)
			params.should_generate_spectrum = false
			ran_spectrum = true
	if ran_spectrum:
		context.compute_list_add_barrier(compute_list)

	for idx: int in _active_indices:
		_encode_spectrum_modulate_push_constant(idx, parameters[idx])
		pipelines[PIPE_SPECTRUM_MODULATE].call(context, compute_list, _pc_spectrum_modulate)
	context.compute_list_add_barrier(compute_list)

	for idx: int in _active_indices:
		pipelines[PIPE_FFT_COMPUTE].call(context, compute_list, _fft_push_constants[idx])
	context.compute_list_add_barrier(compute_list)

	for idx: int in _active_indices:
		pipelines[PIPE_TRANSPOSE].call(context, compute_list, _fft_push_constants[idx])
	context.compute_list_add_barrier(compute_list)

	for idx: int in _active_indices:
		pipelines[PIPE_FFT_COMPUTE].call(context, compute_list, _fft_push_constants[idx])
	context.compute_list_add_barrier(compute_list)

	for idx: int in _active_indices:
		_encode_fft_unpack_push_constant(idx, parameters[idx])
		pipelines[PIPE_FFT_UNPACK].call(context, compute_list, _pc_fft_unpack)

	_collect_downsample_targets(parameters, downsample_indices, downsample_all)
	if not _downsample_targets.is_empty():
		context.compute_list_add_barrier(compute_list)
		for idx: int in _downsample_targets:
			pipelines[PIPE_DOWNSAMPLE].call(context, compute_list, _downsample_push_constants[idx])

	context.compute_list_end()


## Calculates the JONSWAP wave energy scale factor.
func jonswap_alpha(wind_speed: float = 20.0, fetch_length: float = 550e3) -> float:
	return 0.076 * pow(pow(wind_speed, 2.0) / (fetch_length * G), 0.22)


## Calculates the JONSWAP peak angular frequency.
func jonswap_peak_angular_frequency(wind_speed: float = 20.0, fetch_length: float = 550e3) -> float:
	return 22.0 * pow((G * G) / (wind_speed * fetch_length), 1.0 / 3.0)


## Allocates or grows cached push-constant buffers to cover [param cascade_count] cascades.
func _ensure_push_constant_caches(cascade_count: int) -> void:
	if _pc_spectrum_compute.size() != 64:
		_pc_spectrum_compute.resize(64)
		_pc_spectrum_compute.fill(0)
	if _pc_spectrum_modulate.size() != 32:
		_pc_spectrum_modulate.resize(32)
		_pc_spectrum_modulate.fill(0)
	if _pc_fft_unpack.size() != 16:
		_pc_fft_unpack.resize(16)
		_pc_fft_unpack.fill(0)

	var target_count: int = maxi(0, cascade_count)
	var ratio: float = float(map_size) / float(cpu_map_size) if cpu_map_size > 0 else 1.0
	var ratio_changed: bool = not is_equal_approx(_cached_downsample_ratio, ratio)

	if ratio_changed:
		_downsample_push_constants.clear()
		_cached_downsample_ratio = ratio

	while _fft_push_constants.size() < target_count:
		var idx: int = _fft_push_constants.size()
		var buf: PackedByteArray = PackedByteArray()
		buf.resize(16)
		buf.fill(0)
		buf.encode_s32(0, idx)
		_fft_push_constants.append(buf)

	while _downsample_push_constants.size() < target_count:
		var idx: int = _downsample_push_constants.size()
		var buf: PackedByteArray = PackedByteArray()
		buf.resize(16)
		buf.fill(0)
		buf.encode_s32(0, idx)
		buf.encode_float(4, ratio)
		_downsample_push_constants.append(buf)


## Encodes PIPE_SPECTRUM_COMPUTE push constants into the reusable 64-byte scratch buffer.
func _encode_spectrum_compute_push_constant(
	cascade_index: int, params: WaveCascadeParameters
) -> void:
	var alpha: float = jonswap_alpha(float(params.wind_speed), float(params.fetch_length) * 1e3)
	var omega: float = jonswap_peak_angular_frequency(
		float(params.wind_speed), float(params.fetch_length) * 1e3
	)
	_pc_spectrum_compute.encode_s32(0, int(params.spectrum_seed.x))
	_pc_spectrum_compute.encode_s32(4, int(params.spectrum_seed.y))
	_pc_spectrum_compute.encode_float(8, float(params.tile_length.x))
	_pc_spectrum_compute.encode_float(12, float(params.tile_length.y))
	_pc_spectrum_compute.encode_float(16, alpha)
	_pc_spectrum_compute.encode_float(20, omega)
	_pc_spectrum_compute.encode_float(24, float(params.wind_speed))
	_pc_spectrum_compute.encode_float(28, float(deg_to_rad(float(params.wind_direction))))
	_pc_spectrum_compute.encode_float(32, float(DEPTH))
	_pc_spectrum_compute.encode_float(36, float(params.swell))
	_pc_spectrum_compute.encode_float(40, float(params.detail))
	_pc_spectrum_compute.encode_float(44, float(params.spread))
	_pc_spectrum_compute.encode_s32(48, cascade_index)


## Encodes PIPE_SPECTRUM_MODULATE push constants into the reusable 32-byte scratch buffer.
func _encode_spectrum_modulate_push_constant(
	cascade_index: int, params: WaveCascadeParameters
) -> void:
	_pc_spectrum_modulate.encode_float(0, float(params.tile_length.x))
	_pc_spectrum_modulate.encode_float(4, float(params.tile_length.y))
	_pc_spectrum_modulate.encode_float(8, float(DEPTH))
	_pc_spectrum_modulate.encode_float(12, float(params.time))
	_pc_spectrum_modulate.encode_s32(16, cascade_index)
	_pc_spectrum_modulate.encode_float(20, float(params.loop_period))


## Encodes PIPE_FFT_UNPACK push constants into the reusable 16-byte scratch buffer.
func _encode_fft_unpack_push_constant(cascade_index: int, params: WaveCascadeParameters) -> void:
	_pc_fft_unpack.encode_s32(0, cascade_index)
	_pc_fft_unpack.encode_float(4, float(params.whitecap))
	_pc_fft_unpack.encode_float(8, float(params.foam_grow_rate))
	_pc_fft_unpack.encode_float(12, float(params.foam_decay_rate))


## Populates _downsample_targets with deduplicated valid cascade indices to downsample.
func _collect_downsample_targets(
	parameters: Array[WaveCascadeParameters],
	downsample_indices: PackedInt32Array,
	downsample_all: bool
) -> void:
	_downsample_targets.clear()
	if downsample_all and downsample_indices.is_empty():
		for idx: int in _active_indices:
			_downsample_targets.append(idx)
		return

	var param_count: int = parameters.size()
	for idx: int in downsample_indices:
		if idx < 0 or idx >= param_count:
			continue
		if parameters[idx] == null:
			continue
		if not _downsample_targets.has(idx):
			_downsample_targets.append(idx)
