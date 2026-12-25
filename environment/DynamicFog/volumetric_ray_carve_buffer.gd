## Composable 8-slot volumetric ray carving ring buffer, coalescing, decay, and shader helper.
@tool
class_name VolumetricRayCarveBuffer
extends RefCounted

## Maximum simultaneous bullet or explosion trajectories tracked in the ring buffer.
const MAX_RAYS: int = 8

## Pre-allocated uniform [StringName] for active bullet or blast ray count.
const PARAM_ACTIVE_RAYS: StringName = &"active_ray_count"

## Pre-allocated uniform [StringName] for ray start coordinates and normalized life.
const PARAM_RAY_STARTS: StringName = &"ray_starts"

## Pre-allocated uniform [StringName] for ray end coordinates and carve radius.
const PARAM_RAY_ENDS: StringName = &"ray_ends"

## Ring-buffer write index for incoming bullet or explosion trajectories.
var next_ray_slot: int = 0

## Count of bullet or explosion trajectories currently decaying.
var live_ray_count: int = 0

## Radius increment added when coalescing a fresh shot along a matching trajectory.
var _coalesce_radius_step: float = 0.12

## Maximum tunnel radius allowed when coalescing repeated shots along the same trajectory.
var _coalesce_radius_cap: float = 2.0

## Pre-allocated uniform array storing bullet/blast starts (XYZ) and normalized life (W).
var _ray_starts: PackedVector4Array = PackedVector4Array()

## Pre-allocated uniform array storing bullet/blast ends (XYZ) and tunnel radius (W).
var _ray_ends: PackedVector4Array = PackedVector4Array()

## Remaining seconds for each of the 8 bullet/blast ray slots.
var _ray_timers: PackedFloat32Array = PackedFloat32Array()

## Initial duration for each of the 8 ray slots used to normalize decay progress.
var _ray_durations: PackedFloat32Array = PackedFloat32Array()


## Pre-allocates fixed-size 8-slot packed arrays once and resets all slots to idle defaults.
func _init(coalesce_radius_step: float = 0.12, coalesce_radius_cap: float = 2.0) -> void:
	_coalesce_radius_step = coalesce_radius_step
	_coalesce_radius_cap = coalesce_radius_cap
	_ray_starts.resize(MAX_RAYS)
	_ray_ends.resize(MAX_RAYS)
	_ray_timers.resize(MAX_RAYS)
	_ray_durations.resize(MAX_RAYS)
	reset()


## Resets all 8 slots in place without reallocating the packed uniform buffers.
func reset() -> void:
	for i: int in range(MAX_RAYS):
		_ray_starts[i] = Vector4.ZERO
		_ray_ends[i] = Vector4.ZERO
		_ray_timers[i] = 0.0
		_ray_durations[i] = 1.0
	next_ray_slot = 0
	live_ray_count = 0


## Writes or coalesces a carve segment in the dense live-ray buffer and uploads to
## [param shader_mat]. Returns true when a new slot was allocated, or false when coalesced.
func record_segment(
	shader_mat: ShaderMaterial,
	start_pos: Vector3,
	end_pos: Vector3,
	radius: float,
	duration: float,
) -> bool:
	for i: int in range(live_ray_count):
		if _is_fresh_matching_ray(i, start_pos, end_pos):
			var cur_end: Vector4 = _ray_ends[i]
			cur_end.w = minf(cur_end.w + _coalesce_radius_step, _coalesce_radius_cap)
			_ray_ends[i] = cur_end
			_ray_timers[i] = maxf(_ray_timers[i], duration)
			if is_instance_valid(shader_mat):
				shader_mat.set_shader_parameter(PARAM_RAY_ENDS, _ray_ends)
			return false

	var slot: int = live_ray_count
	if live_ray_count < MAX_RAYS:
		live_ray_count += 1
	else:
		slot = 0
		var min_timer: float = _ray_timers[0]
		for i: int in range(1, MAX_RAYS):
			if _ray_timers[i] < min_timer:
				min_timer = _ray_timers[i]
				slot = i

	next_ray_slot = (slot + 1) % MAX_RAYS

	_ray_durations[slot] = maxf(duration, 0.1)
	_ray_timers[slot] = _ray_durations[slot]
	_ray_starts[slot] = Vector4(start_pos.x, start_pos.y, start_pos.z, 1.0)
	_ray_ends[slot] = Vector4(end_pos.x, end_pos.y, end_pos.z, radius)

	if is_instance_valid(shader_mat):
		shader_mat.set_shader_parameter(PARAM_ACTIVE_RAYS, live_ray_count)
		shader_mat.set_shader_parameter(PARAM_RAY_STARTS, _ray_starts)
		shader_mat.set_shader_parameter(PARAM_RAY_ENDS, _ray_ends)
	return true


## Records a spherical blast cavity as a 0.1m vertical segment centered on [param center].
func record_sphere(
	shader_mat: ShaderMaterial,
	center: Vector3,
	radius: float,
	duration: float,
) -> bool:
	var blast_start: Vector3 = center - Vector3(0.0, 0.05, 0.0)
	var blast_end: Vector3 = center + Vector3(0.0, 0.05, 0.0)
	return record_segment(shader_mat, blast_start, blast_end, radius, duration)


## Steps ray timers by [param delta], compacts live slots in place, uploads normalized life
## to [param shader_mat], and returns the remaining active ray count.
func step_decay(shader_mat: ShaderMaterial, delta: float) -> int:
	var prev_count: int = live_ray_count
	var write_idx: int = 0
	var compacted: bool = false

	for i: int in range(prev_count):
		var remaining: float = maxf(0.0, _ray_timers[i] - delta)
		if remaining <= 0.0:
			compacted = true
			continue

		var start_vec: Vector4 = _ray_starts[i]
		start_vec.w = remaining / _ray_durations[i]
		if write_idx != i:
			_ray_starts[write_idx] = start_vec
			_ray_ends[write_idx] = _ray_ends[i]
			_ray_timers[write_idx] = remaining
			_ray_durations[write_idx] = _ray_durations[i]
			compacted = true
		else:
			_ray_starts[i] = start_vec
			_ray_timers[i] = remaining
		write_idx += 1

	for i: int in range(write_idx, prev_count):
		_ray_starts[i] = Vector4.ZERO
		_ray_ends[i] = Vector4.ZERO
		_ray_timers[i] = 0.0
		_ray_durations[i] = 1.0

	live_ray_count = write_idx
	next_ray_slot = live_ray_count % MAX_RAYS
	if is_instance_valid(shader_mat):
		shader_mat.set_shader_parameter(PARAM_ACTIVE_RAYS, live_ray_count)
		shader_mat.set_shader_parameter(PARAM_RAY_STARTS, _ray_starts)
		if compacted:
			shader_mat.set_shader_parameter(PARAM_RAY_ENDS, _ray_ends)
	return live_ray_count


## Returns true if slot [param idx] was carved freshly along a near-identical trajectory.
func _is_fresh_matching_ray(idx: int, start_pos: Vector3, end_pos: Vector3) -> bool:
	var start_vec: Vector4 = _ray_starts[idx]
	if start_vec.w < 0.96:
		return false
	var existing_start: Vector3 = Vector3(start_vec.x, start_vec.y, start_vec.z)
	if existing_start.distance_squared_to(start_pos) > 0.25:
		return false
	var end_vec: Vector4 = _ray_ends[idx]
	var existing_end: Vector3 = Vector3(end_vec.x, end_vec.y, end_vec.z)
	var closest: Vector3 = Geometry3D.get_closest_point_to_segment(existing_end, start_pos, end_pos)
	return existing_end.distance_squared_to(closest) <= 0.65
