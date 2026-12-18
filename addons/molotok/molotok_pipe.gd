@tool
class_name MolotokPipe
extends StaticBody3D
## Procedural swept pipe brush along a local-space polyline with rounded bends.

## Default grid material assigned when [member pipe_material] is null.
const DEFAULT_PIPE_MATERIAL: Material = preload("res://prefabs/materials/prefab_grid_grey.tres")

## Minimum distance in meters between consecutive points; closer duplicates are skipped.
const MIN_POINT_DIST: float = 0.001

## Minimum corner turning angle in radians (1 degree) required to generate a rounded bend.
const MIN_BEND_ANGLE_RAD: float = 0.017453292519943295

## Turning angle threshold in radians (179 degrees) treated as a 180-degree reversal hard stop.
const MAX_BEND_ANGLE_RAD: float = 3.12413936106985

## Radius multiplier for flange rings relative to pipe [member radius].
const FLANGE_RADIUS_MULT: float = 1.25

## Axial thickness in meters of each flange ring.
const FLANGE_THICKNESS: float = 0.04

## Local-space polyline control points defining the pipe path.
@export var points: PackedVector3Array = PackedVector3Array():
	set(value):
		points = value
		if is_inside_tree():
			rebuild_mesh()

## Pipe outer tube radius in meters.
@export_range(0.01, 4.0) var radius: float = 0.15:
	set(value):
		radius = maxf(value, 0.01)
		if is_inside_tree():
			rebuild_mesh()

## Radial cross-section subdivision count around the pipe circumference.
@export_range(3, 64) var sides: int = 12:
	set(value):
		sides = clampi(value, 3, 64)
		if is_inside_tree():
			rebuild_mesh()

## Target corner fillet radius in meters; clamped per corner to avoid segment overlap.
@export_range(0.0, 8.0) var bend_radius: float = 0.4:
	set(value):
		bend_radius = maxf(value, 0.0)
		if is_inside_tree():
			rebuild_mesh()

## Number of arc segments sampled along each rounded corner bend.
@export_range(1, 32) var bend_steps: int = 6:
	set(value):
		bend_steps = clampi(value, 1, 32)
		if is_inside_tree():
			rebuild_mesh()

## When true, flat circular end caps close the start and end openings of the pipe.
@export var end_caps: bool = true:
	set(value):
		end_caps = value
		if is_inside_tree():
			rebuild_mesh()

## When true, raised flange collar rings are emitted into the pipe mesh at each control point.
@export var flanges: bool = false:
	set(value):
		flanges = value
		if is_inside_tree():
			rebuild_mesh()

## When true, generates one [CylinderShape3D] collision child per straight pipe run.
@export var collision_enabled: bool = true:
	set(value):
		collision_enabled = value
		if is_inside_tree():
			rebuild_mesh()

## Optional material override for the pipe mesh; defaults to [constant DEFAULT_PIPE_MATERIAL].
@export var pipe_material: Material = null:
	set(value):
		pipe_material = value
		if is_inside_tree():
			rebuild_mesh()

var _cached_tri_mesh: TriangleMesh = null


## Internal data container for one continuous swept pipe run.
class _PipeRun:
	var positions: PackedVector3Array = PackedVector3Array()
	var tangents: PackedVector3Array = PackedVector3Array()
	var arc_lengths: PackedFloat32Array = PackedFloat32Array()
	var flange_indices: PackedInt32Array = PackedInt32Array()
	var cap_start: bool = false
	var cap_end: bool = false


## Internal data container for parallel-transport frames along a single run.
class _FrameSet:
	var normals: PackedVector3Array = PackedVector3Array()
	var binormals: PackedVector3Array = PackedVector3Array()


## Internal data container holding all swept runs and straight collision spans.
class _PathData:
	var runs: Array[_PipeRun] = []
	var straight_starts: PackedVector3Array = PackedVector3Array()
	var straight_ends: PackedVector3Array = PackedVector3Array()


## Initializes physics layer conventions for environment pipe geometry.
func _init() -> void:
	collision_layer = 1
	collision_mask = 0


## Ensures collision layers and builds initial pipe mesh and collisions on tree entry.
func _ready() -> void:
	collision_layer = 1
	collision_mask = 0
	rebuild_mesh()


## Rebuilds the procedural [MeshInstance3D], cylinder [CollisionShape3D]s, and TriangleMesh cache.
func rebuild_mesh() -> void:
	var mesh_inst: MeshInstance3D = _ensure_mesh_instance()
	var path_data: _PathData = _build_centerline(true)

	if path_data.runs.is_empty():
		mesh_inst.mesh = null
		mesh_inst.layers = 1
		_rebuild_collisions(path_data)
		_sync_child_owners()
		_cached_tri_mesh = null
		update_gizmos()
		return

	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mat: Material = pipe_material if is_instance_valid(pipe_material) else DEFAULT_PIPE_MATERIAL
	if is_instance_valid(mat):
		st.set_material(mat)

	var vert_cursor: int = 0
	for run: _PipeRun in path_data.runs:
		if run.positions.size() < 2:
			continue
		var frames: _FrameSet = _build_frames(run)
		vert_cursor = _emit_tube(st, run, frames, vert_cursor)
		if end_caps:
			if run.cap_start:
				vert_cursor = _emit_cap(
					st,
					run.positions[0],
					run.tangents[0],
					frames.normals[0],
					frames.binormals[0],
					true,
					vert_cursor,
				)
			if run.cap_end:
				var end_idx: int = run.positions.size() - 1
				vert_cursor = _emit_cap(
					st,
					run.positions[end_idx],
					run.tangents[end_idx],
					frames.normals[end_idx],
					frames.binormals[end_idx],
					false,
					vert_cursor,
				)
		if flanges:
			var run_len: float = run.arc_lengths[run.arc_lengths.size() - 1]
			var last_ring: int = run.positions.size() - 1
			for f_ring: int in run.flange_indices:
				var f_tan: Vector3 = run.tangents[f_ring]
				var f_pos: Vector3 = run.positions[f_ring]
				if run_len >= FLANGE_THICKNESS:
					if f_ring == 0 and run.cap_start:
						f_pos += f_tan * (FLANGE_THICKNESS * 0.5)
					elif f_ring == last_ring and run.cap_end:
						f_pos -= f_tan * (FLANGE_THICKNESS * 0.5)
				vert_cursor = _emit_flange(
					st,
					f_pos,
					f_tan,
					frames.normals[f_ring],
					frames.binormals[f_ring],
					vert_cursor,
				)

	var array_mesh: ArrayMesh = st.commit()
	mesh_inst.mesh = array_mesh
	mesh_inst.layers = 1
	_rebuild_collisions(path_data)
	_sync_child_owners()

	if is_instance_valid(array_mesh) and array_mesh.get_surface_count() > 0:
		_cached_tri_mesh = array_mesh.generate_triangle_mesh()
	else:
		_cached_tri_mesh = null
	update_gizmos()


## Appends [param local_pos] to [member points], rebuilds geometry, and returns its new index.
func add_point(local_pos: Vector3) -> int:
	points.append(local_pos)
	rebuild_mesh()
	return points.size() - 1


## Inserts [param local_pos] at [param idx] in [member points] and rebuilds geometry.
func insert_point(idx: int, local_pos: Vector3) -> void:
	var clamped_idx: int = clampi(idx, 0, points.size())
	points.insert(clamped_idx, local_pos)
	rebuild_mesh()


## Updates control point at [param idx] to [param local_pos] and rebuilds geometry.
func set_point(idx: int, local_pos: Vector3) -> void:
	if idx < 0 or idx >= points.size():
		return
	points[idx] = local_pos
	rebuild_mesh()


## Removes control point at [param idx] and rebuilds geometry; returns true if removed.
func remove_point(idx: int) -> bool:
	if idx < 0 or idx >= points.size():
		return false
	points.remove_at(idx)
	rebuild_mesh()
	return true


## Returns the sampled local-space centerline including rounded bend arc points.
func get_centerline() -> PackedVector3Array:
	var path_data: _PathData = _build_centerline(false)
	var result: PackedVector3Array = PackedVector3Array()
	var dedup_sq: float = 1e-10
	for run: _PipeRun in path_data.runs:
		for pt: Vector3 in run.positions:
			if result.is_empty():
				result.append(pt)
			elif result[result.size() - 1].distance_squared_to(pt) > dedup_sq:
				result.append(pt)
	return result


## Returns the cached [TriangleMesh] for editor viewport click picking.
func get_mesh_triangle_mesh() -> TriangleMesh:
	if not is_instance_valid(_cached_tri_mesh):
		var mesh_inst: MeshInstance3D = get_node_or_null("PipeMesh") as MeshInstance3D
		if is_instance_valid(mesh_inst) and is_instance_valid(mesh_inst.mesh):
			if mesh_inst.mesh.get_surface_count() > 0:
				_cached_tri_mesh = mesh_inst.mesh.generate_triangle_mesh()
	return _cached_tri_mesh


## Ensures child MeshInstance3D "PipeMesh" exists and returns it.
func _ensure_mesh_instance() -> MeshInstance3D:
	var existing: Node = get_node_or_null("PipeMesh")
	if existing is MeshInstance3D:
		return existing as MeshInstance3D
	var mesh_inst: MeshInstance3D = MeshInstance3D.new()
	mesh_inst.name = &"PipeMesh"
	mesh_inst.layers = 1
	add_child(mesh_inst)
	return mesh_inst


## Keeps generated PipeMesh and PipeCol_* children unowned so scenes stay clean and regenerate.
func _sync_child_owners() -> void:
	for child: Node in get_children():
		if child.name == &"PipeMesh" or String(child.name).begins_with("PipeCol_"):
			child.owner = null


## Removes consecutive duplicate control points closer than [constant MIN_POINT_DIST].
func _filter_points() -> PackedVector3Array:
	var clean: PackedVector3Array = PackedVector3Array()
	var min_dist_sq: float = MIN_POINT_DIST * MIN_POINT_DIST
	for pt: Vector3 in points:
		if clean.is_empty():
			clean.append(pt)
		elif clean[clean.size() - 1].distance_squared_to(pt) >= min_dist_sq:
			clean.append(pt)
	return clean


## Computes sampled centerline runs with clamped corner fillets and straight collision spans.
func _build_centerline(warn_reversals: bool) -> _PathData:
	var data: _PathData = _PathData.new()
	var clean: PackedVector3Array = _filter_points()
	var pt_count: int = clean.size()
	if pt_count < 2:
		return data

	var seg_count: int = pt_count - 1
	var seg_dirs: PackedVector3Array = PackedVector3Array()
	var seg_lens: PackedFloat32Array = PackedFloat32Array()
	seg_dirs.resize(seg_count)
	seg_lens.resize(seg_count)
	for seg_idx: int in range(seg_count):
		var delta: Vector3 = clean[seg_idx + 1] - clean[seg_idx]
		var seg_len: float = delta.length()
		seg_lens[seg_idx] = seg_len
		seg_dirs[seg_idx] = delta / seg_len

	var corner_types: PackedInt32Array = PackedInt32Array()
	var corner_offsets: PackedFloat32Array = PackedFloat32Array()
	var corner_radii: PackedFloat32Array = PackedFloat32Array()
	var corner_angles: PackedFloat32Array = PackedFloat32Array()
	corner_types.resize(pt_count)
	corner_offsets.resize(pt_count)
	corner_radii.resize(pt_count)
	corner_angles.resize(pt_count)

	for corner_idx: int in range(1, pt_count - 1):
		var d_in: Vector3 = seg_dirs[corner_idx - 1]
		var d_out: Vector3 = seg_dirs[corner_idx]
		var dot_val: float = clampf(d_in.dot(d_out), -1.0, 1.0)
		var turn_angle: float = acos(dot_val)
		if turn_angle < MIN_BEND_ANGLE_RAD:
			corner_types[corner_idx] = 0
		elif turn_angle > MAX_BEND_ANGLE_RAD:
			corner_types[corner_idx] = 2
			if warn_reversals:
				push_warning(
					(
						"MolotokPipe: 180-degree reversal at point %d; treating as hard stop."
						% corner_idx
					)
				)
		elif bend_radius > 0.0:
			var tan_half: float = tan(turn_angle * 0.5)
			var min_adj: float = minf(seg_lens[corner_idx - 1], seg_lens[corner_idx])
			var max_r: float = (0.5 * min_adj) / tan_half
			var eff_r: float = minf(bend_radius, max_r)
			var tan_off: float = eff_r * tan_half
			if eff_r > MIN_POINT_DIST * 0.1 and tan_off > MIN_POINT_DIST * 0.1:
				corner_types[corner_idx] = 1
				corner_offsets[corner_idx] = tan_off
				corner_radii[corner_idx] = eff_r
				corner_angles[corner_idx] = turn_angle

	for seg_idx: int in range(seg_count):
		var start_off: float = corner_offsets[seg_idx]
		var end_off: float = corner_offsets[seg_idx + 1]
		var run_len: float = seg_lens[seg_idx] - start_off - end_off
		if run_len > MIN_POINT_DIST:
			data.straight_starts.append(clean[seg_idx] + seg_dirs[seg_idx] * start_off)
			data.straight_ends.append(clean[seg_idx + 1] - seg_dirs[seg_idx] * end_off)

	var cur_run: _PipeRun = _PipeRun.new()
	cur_run.cap_start = true
	var start_ring: int = _append_run_sample(cur_run, clean[0], seg_dirs[0])
	cur_run.flange_indices.append(start_ring)

	for corner_idx: int in range(1, pt_count - 1):
		var c_type: int = corner_types[corner_idx]
		var d_in: Vector3 = seg_dirs[corner_idx - 1]
		var d_out: Vector3 = seg_dirs[corner_idx]
		if c_type == 2:
			_append_run_sample(cur_run, clean[corner_idx], d_in)
			cur_run.cap_end = false
			if cur_run.positions.size() >= 2:
				data.runs.append(cur_run)
			cur_run = _PipeRun.new()
			cur_run.cap_start = false
			_append_run_sample(cur_run, clean[corner_idx], d_out)
		elif c_type == 1:
			var tan_off: float = corner_offsets[corner_idx]
			var eff_r: float = corner_radii[corner_idx]
			var turn_angle: float = corner_angles[corner_idx]
			var t_in: Vector3 = clean[corner_idx] - d_in * tan_off
			var bisector: Vector3 = (d_out - d_in).normalized()
			var center_dist: float = eff_r / cos(turn_angle * 0.5)
			var arc_center: Vector3 = clean[corner_idx] + bisector * center_dist
			var radial_start: Vector3 = (t_in - arc_center).normalized()
			var mid_step: int = bend_steps >> 1
			var flange_ring: int = -1
			for step: int in range(bend_steps + 1):
				var frac: float = float(step) / float(bend_steps)
				var alpha: float = turn_angle * frac
				var cos_a: float = cos(alpha)
				var sin_a: float = sin(alpha)
				var sample_pos: Vector3 = arc_center + (radial_start * cos_a + d_in * sin_a) * eff_r
				var sample_tan: Vector3 = (d_in * cos_a - radial_start * sin_a).normalized()
				var ring_idx: int = _append_run_sample(cur_run, sample_pos, sample_tan)
				if step == mid_step:
					flange_ring = ring_idx
			if flange_ring >= 0:
				cur_run.flange_indices.append(flange_ring)
		else:
			var miter_tan: Vector3 = (d_in + d_out).normalized()
			if miter_tan.length_squared() < 1e-6:
				miter_tan = d_in
			var corner_ring: int = _append_run_sample(cur_run, clean[corner_idx], miter_tan)
			cur_run.flange_indices.append(corner_ring)

	var end_ring: int = _append_run_sample(cur_run, clean[pt_count - 1], seg_dirs[seg_count - 1])
	cur_run.flange_indices.append(end_ring)
	cur_run.cap_end = true
	if cur_run.positions.size() >= 2:
		data.runs.append(cur_run)

	return data


## Appends a centerline sample to [param run], deduplicating coincident points; returns ring index.
func _append_run_sample(run: _PipeRun, pos: Vector3, tan_dir: Vector3) -> int:
	var count: int = run.positions.size()
	if count > 0 and run.positions[count - 1].distance_squared_to(pos) < 1e-10:
		return count - 1
	var arc_s: float = 0.0
	if count > 0:
		arc_s = run.arc_lengths[count - 1] + run.positions[count - 1].distance_to(pos)
	run.positions.append(pos)
	run.tangents.append(tan_dir.normalized())
	run.arc_lengths.append(arc_s)
	return count


## Computes twist-free parallel-transport (Bishop) frames along [param run].
func _build_frames(run: _PipeRun) -> _FrameSet:
	var frames: _FrameSet = _FrameSet.new()
	var count: int = run.positions.size()
	if count == 0:
		return frames

	frames.normals.resize(count)
	frames.binormals.resize(count)

	var t0: Vector3 = run.tangents[0]
	var ref_vec: Vector3 = Vector3.UP if absf(t0.dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
	var prev_n: Vector3 = (ref_vec - t0 * ref_vec.dot(t0)).normalized()
	var prev_b: Vector3 = t0.cross(prev_n).normalized()
	frames.normals[0] = prev_n
	frames.binormals[0] = prev_b

	var prev_t: Vector3 = t0
	for idx: int in range(1, count):
		var cur_t: Vector3 = run.tangents[idx]
		var dot_t: float = clampf(prev_t.dot(cur_t), -1.0, 1.0)
		var cur_n: Vector3 = prev_n
		if dot_t < 0.999999:
			var rot_axis: Vector3 = prev_t.cross(cur_t)
			if rot_axis.length_squared() > 1e-12:
				cur_n = prev_n.rotated(rot_axis.normalized(), acos(dot_t))
		cur_n = (cur_n - cur_t * cur_n.dot(cur_t)).normalized()
		var cur_b: Vector3 = cur_t.cross(cur_n).normalized()
		frames.normals[idx] = cur_n
		frames.binormals[idx] = cur_b
		prev_t = cur_t
		prev_n = cur_n

	return frames


## Emits indexed swept tube quads with metric UVs into [param st]; returns updated vertex cursor.
func _emit_tube(st: SurfaceTool, run: _PipeRun, frames: _FrameSet, base_vert: int) -> int:
	var ring_count: int = run.positions.size()
	var ring_stride: int = sides + 1
	var circumference: float = TAU * radius

	for r_idx: int in range(ring_count):
		var center: Vector3 = run.positions[r_idx]
		var norm_vec: Vector3 = frames.normals[r_idx]
		var binorm_vec: Vector3 = frames.binormals[r_idx]
		var v_coord: float = run.arc_lengths[r_idx]
		for s_idx: int in range(ring_stride):
			var frac: float = float(s_idx) / float(sides)
			var angle: float = TAU * frac
			var radial: Vector3 = (norm_vec * cos(angle) + binorm_vec * sin(angle)).normalized()
			st.set_normal(radial)
			st.set_uv(Vector2(circumference * frac, v_coord))
			st.add_vertex(center + radial * radius)

	for r_idx: int in range(ring_count - 1):
		var row0: int = base_vert + r_idx * ring_stride
		var row1: int = base_vert + (r_idx + 1) * ring_stride
		for s_idx: int in range(sides):
			var i00: int = row0 + s_idx
			var i10: int = row1 + s_idx
			var i01: int = row0 + s_idx + 1
			var i11: int = row1 + s_idx + 1
			st.add_index(i00)
			st.add_index(i10)
			st.add_index(i11)
			st.add_index(i00)
			st.add_index(i11)
			st.add_index(i01)

	return base_vert + ring_count * ring_stride


## Emits an indexed flat end cap disk into [param st]; returns updated vertex cursor.
func _emit_cap(
	st: SurfaceTool,
	center: Vector3,
	tangent: Vector3,
	norm_vec: Vector3,
	binorm_vec: Vector3,
	is_start: bool,
	base_vert: int,
) -> int:
	var cap_normal: Vector3 = -tangent if is_start else tangent
	st.set_normal(cap_normal)
	st.set_uv(Vector2.ZERO)
	st.add_vertex(center)

	var rim_base: int = base_vert + 1
	for s_idx: int in range(sides):
		var angle: float = TAU * (float(s_idx) / float(sides))
		var cos_a: float = cos(angle)
		var sin_a: float = sin(angle)
		var radial: Vector3 = norm_vec * cos_a + binorm_vec * sin_a
		st.set_normal(cap_normal)
		st.set_uv(Vector2(radius * cos_a, radius * sin_a))
		st.add_vertex(center + radial * radius)

	for s_idx: int in range(sides):
		var next_s: int = (s_idx + 1) % sides
		if is_start:
			st.add_index(base_vert)
			st.add_index(rim_base + s_idx)
			st.add_index(rim_base + next_s)
		else:
			st.add_index(base_vert)
			st.add_index(rim_base + next_s)
			st.add_index(rim_base + s_idx)

	return rim_base + sides


## Emits an indexed raised flange collar ring into [param st]; returns updated vertex cursor.
func _emit_flange(
	st: SurfaceTool,
	center: Vector3,
	tangent: Vector3,
	norm_vec: Vector3,
	binorm_vec: Vector3,
	base_vert: int,
) -> int:
	var outer_r: float = radius * FLANGE_RADIUS_MULT
	var half_t: float = FLANGE_THICKNESS * 0.5
	var back_c: Vector3 = center - tangent * half_t
	var front_c: Vector3 = center + tangent * half_t
	var cursor: int = base_vert

	cursor = _emit_flange_annulus(st, back_c, -tangent, norm_vec, binorm_vec, outer_r, true, cursor)
	cursor = _emit_flange_annulus(
		st, front_c, tangent, norm_vec, binorm_vec, outer_r, false, cursor
	)

	var ring_stride: int = sides + 1
	var circumference: float = TAU * outer_r
	var back_row: int = cursor
	var front_row: int = cursor + ring_stride
	for s_idx: int in range(ring_stride):
		var frac: float = float(s_idx) / float(sides)
		var angle: float = TAU * frac
		var radial: Vector3 = (norm_vec * cos(angle) + binorm_vec * sin(angle)).normalized()
		st.set_normal(radial)
		st.set_uv(Vector2(circumference * frac, 0.0))
		st.add_vertex(back_c + radial * outer_r)
	for s_idx: int in range(ring_stride):
		var frac: float = float(s_idx) / float(sides)
		var angle: float = TAU * frac
		var radial: Vector3 = (norm_vec * cos(angle) + binorm_vec * sin(angle)).normalized()
		st.set_normal(radial)
		st.set_uv(Vector2(circumference * frac, FLANGE_THICKNESS))
		st.add_vertex(front_c + radial * outer_r)

	for s_idx: int in range(sides):
		var i00: int = back_row + s_idx
		var i10: int = front_row + s_idx
		var i01: int = back_row + s_idx + 1
		var i11: int = front_row + s_idx + 1
		st.add_index(i00)
		st.add_index(i10)
		st.add_index(i11)
		st.add_index(i00)
		st.add_index(i11)
		st.add_index(i01)

	return cursor + ring_stride * 2


## Emits one flat annular face of a flange collar into [param st]; returns updated vertex cursor.
func _emit_flange_annulus(
	st: SurfaceTool,
	face_center: Vector3,
	face_normal: Vector3,
	norm_vec: Vector3,
	binorm_vec: Vector3,
	outer_r: float,
	is_back: bool,
	base_vert: int,
) -> int:
	var in_base: int = base_vert
	var out_base: int = base_vert + sides
	for s_idx: int in range(sides):
		var angle: float = TAU * (float(s_idx) / float(sides))
		var cos_a: float = cos(angle)
		var sin_a: float = sin(angle)
		var radial: Vector3 = norm_vec * cos_a + binorm_vec * sin_a
		st.set_normal(face_normal)
		st.set_uv(Vector2(radius * cos_a, radius * sin_a))
		st.add_vertex(face_center + radial * radius)
	for s_idx: int in range(sides):
		var angle: float = TAU * (float(s_idx) / float(sides))
		var cos_a: float = cos(angle)
		var sin_a: float = sin(angle)
		var radial: Vector3 = norm_vec * cos_a + binorm_vec * sin_a
		st.set_normal(face_normal)
		st.set_uv(Vector2(outer_r * cos_a, outer_r * sin_a))
		st.add_vertex(face_center + radial * outer_r)

	for s_idx: int in range(sides):
		var next_s: int = (s_idx + 1) % sides
		var in_a: int = in_base + s_idx
		var in_b: int = in_base + next_s
		var out_a: int = out_base + s_idx
		var out_b: int = out_base + next_s
		if is_back:
			st.add_index(in_a)
			st.add_index(out_a)
			st.add_index(in_b)
			st.add_index(in_b)
			st.add_index(out_a)
			st.add_index(out_b)
		else:
			st.add_index(in_a)
			st.add_index(in_b)
			st.add_index(out_a)
			st.add_index(in_b)
			st.add_index(out_b)
			st.add_index(out_a)

	return base_vert + sides * 2


## Rebuilds PipeCol_0..N [CollisionShape3D] cylinder children along straight pipe runs.
func _rebuild_collisions(path_data: _PathData) -> void:
	var run_count: int = path_data.straight_starts.size() if collision_enabled else 0
	for idx: int in range(run_count):
		var p0: Vector3 = path_data.straight_starts[idx]
		var p1: Vector3 = path_data.straight_ends[idx]
		var delta: Vector3 = p1 - p0
		var run_len: float = delta.length()
		var up_axis: Vector3 = delta / run_len
		var ref_vec: Vector3 = Vector3.UP if absf(up_axis.dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
		var x_axis: Vector3 = ref_vec.cross(up_axis).normalized()
		var z_axis: Vector3 = x_axis.cross(up_axis).normalized()

		var col_name: String = "PipeCol_%d" % idx
		var col_node: CollisionShape3D = get_node_or_null(col_name) as CollisionShape3D
		if not is_instance_valid(col_node):
			col_node = CollisionShape3D.new()
			col_node.name = StringName(col_name)
			add_child(col_node)

		var cyl: CylinderShape3D = CylinderShape3D.new()
		cyl.radius = radius
		cyl.height = run_len
		col_node.shape = cyl
		col_node.transform = Transform3D(Basis(x_axis, up_axis, z_axis), (p0 + p1) * 0.5)

	var stale_idx: int = run_count
	while true:
		var stale_name: String = "PipeCol_%d" % stale_idx
		var stale_node: Node = get_node_or_null(stale_name)
		if not is_instance_valid(stale_node):
			break
		remove_child(stale_node)
		stale_node.free()
		stale_idx += 1
