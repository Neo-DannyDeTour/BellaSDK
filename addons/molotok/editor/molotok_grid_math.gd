@tool
class_name MolotokGridMath
extends RefCounted
## Pure grid snapping, ray-plane intersection, and adaptive grid math for Molotok.

## Available grid snap step presets in meters.
const GRID_PRESETS: Array[float] = [0.25, 0.5, 1.0, 2.0, 4.0]

## Default grid snap step in meters.
const DEFAULT_GRID_STEP: float = 0.25


## Snaps a scalar [param value] to [param step]; returns [param value] if [param step] <= 0.
static func snap_scalar(value: float, step: float) -> float:
	if step <= 0.0:
		return value
	return snappedf(value, step)


## Snaps a 3D [param pos] to [param step] on XZ, and optionally Y when [param snap_y] is true.
static func snap_vector3(pos: Vector3, step: float, snap_y: bool = true) -> Vector3:
	if step <= 0.0:
		return pos
	var snapped_x: float = snap_scalar(pos.x, step)
	var snapped_y: float = snap_scalar(pos.y, step) if snap_y else pos.y
	var snapped_z: float = snap_scalar(pos.z, step)
	return Vector3(snapped_x, snapped_y, snapped_z)


## Steps from [param current_step] by [param delta] within [constant GRID_PRESETS], clamped.
static func step_grid_preset(current_step: float, delta: int) -> float:
	var count: int = GRID_PRESETS.size()
	if count == 0:
		return DEFAULT_GRID_STEP
	var best_idx: int = 0
	var best_dist: float = absf(current_step - GRID_PRESETS[0])
	for idx: int in range(1, count):
		var dist: float = absf(current_step - GRID_PRESETS[idx])
		if dist < best_dist:
			best_dist = dist
			best_idx = idx
	var target_idx: int = clampi(best_idx + delta, 0, count - 1)
	return GRID_PRESETS[target_idx]


## Intersects ray ([param ray_origin], [param ray_dir]) with plane normal.dot(p) = plane_d.
static func intersect_plane(
	ray_origin: Vector3,
	ray_dir: Vector3,
	plane_normal: Vector3,
	plane_d: float,
) -> Dictionary:
	var denom: float = plane_normal.dot(ray_dir)
	if absf(denom) < 0.00001:
		return {"hit": false, "point": Vector3.ZERO}
	var t_val: float = (plane_d - plane_normal.dot(ray_origin)) / denom
	if t_val < 0.0:
		return {"hit": false, "point": Vector3.ZERO}
	var hit_point: Vector3 = ray_origin + ray_dir * t_val
	return {"hit": true, "point": hit_point}


## Doubles [param base_step] until pixel gap meets [param min_pixel_gap], capped at 64 steps.
static func compute_adaptive_step(
	base_step: float,
	pixels_per_meter: float,
	min_pixel_gap: float = 10.0,
) -> float:
	if base_step <= 0.0 or pixels_per_meter <= 0.0:
		return base_step
	var step: float = base_step
	var iterations: int = 0
	while step * pixels_per_meter < min_pixel_gap and iterations < 64:
		step *= 2.0
		iterations += 1
	return step


## Snaps a 2D XZ drag direction [param raw_delta] to [param angle_step_deg] increments.
static func snap_direction_xz(raw_delta: Vector2, angle_step_deg: float = 90.0) -> Vector2:
	if raw_delta.length_squared() < 1e-8:
		return Vector2.RIGHT
	if angle_step_deg <= 0.0:
		return raw_delta.normalized()
	var step_rad: float = deg_to_rad(angle_step_deg)
	var angle: float = atan2(raw_delta.y, raw_delta.x)
	var snapped_angle: float = snappedf(angle, step_rad)
	var dir_x: float = cos(snapped_angle)
	var dir_y: float = sin(snapped_angle)
	if absf(dir_x) < 1e-6:
		dir_x = 0.0
	if absf(dir_y) < 1e-6:
		dir_y = 0.0
	var dir: Vector2 = Vector2(dir_x, dir_y)
	if dir.length_squared() < 1e-8:
		return Vector2.RIGHT
	return dir.normalized()


## Computes grid-edge-aligned wall width, center, yaw, and snapped end point on XZ.
static func compute_edge_aligned_wall_pose(
	start_pt: Vector3,
	end_pt: Vector3,
	wall_depth: float,
	grid_step: float,
	angle_step_deg: float = 90.0,
) -> Dictionary:
	var delta_xz: Vector2 = Vector2(end_pt.x - start_pt.x, end_pt.z - start_pt.z)
	var dir_xz: Vector2 = snap_direction_xz(delta_xz, angle_step_deg)
	var proj_len: float = maxf(0.0, delta_xz.dot(dir_xz))
	var snapped_w: float = snap_scalar(proj_len, grid_step) if grid_step > 0.0 else proj_len
	var yaw: float = atan2(-dir_xz.y, dir_xz.x)
	var dir_3d: Vector3 = Vector3(dir_xz.x, 0.0, dir_xz.y)
	var snapped_end: Vector3 = start_pt + dir_3d * snapped_w
	var mid: Vector3 = (start_pt + snapped_end) * 0.5
	var local_z: Vector3 = Vector3(-dir_xz.y, 0.0, dir_xz.x).normalized()
	var center: Vector3 = mid + local_z * (wall_depth * 0.5)
	return {
		"width": snapped_w,
		"center": center,
		"yaw": yaw,
		"dir_xz": dir_xz,
		"end_pt": snapped_end,
	}


## Computes 1:1 world camera pan delta matching pixel drag [param rel_px] in ortho view.
static func compute_ortho_pan_delta(rel_px: Vector2, cam: Camera3D, vp_size: Vector2) -> Vector3:
	if not is_instance_valid(cam):
		return Vector3.ZERO
	if vp_size.x <= 0.0 or vp_size.y <= 0.0:
		return Vector3.ZERO
	var denom: float = vp_size.x if cam.keep_aspect == Camera3D.KEEP_WIDTH else vp_size.y
	if denom <= 0.0:
		return Vector3.ZERO
	var world_per_px: float = cam.size / denom
	var cam_basis: Basis = cam.global_transform.basis
	var cam_right: Vector3 = cam_basis.x.normalized()
	var cam_up: Vector3 = cam_basis.y.normalized()
	return (-cam_right * rel_px.x + cam_up * rel_px.y) * world_per_px


## Snaps a camera-relative [param screen_dir] (+X right, +Y up) to the closest cardinal world axis.
static func compute_camera_nudge_vector(
	screen_dir: Vector2,
	cam_basis: Basis,
	grid_step: float,
) -> Vector3:
	if grid_step <= 0.0 or screen_dir.length_squared() < 1e-8:
		return Vector3.ZERO
	var raw_world: Vector3 = cam_basis.x * screen_dir.x + cam_basis.y * screen_dir.y
	if raw_world.length_squared() < 1e-8:
		return Vector3.ZERO
	var ax: float = absf(raw_world.x)
	var ay: float = absf(raw_world.y)
	var az: float = absf(raw_world.z)
	if ax >= ay and ax >= az:
		return Vector3(signf(raw_world.x), 0.0, 0.0) * grid_step
	if ay >= ax and ay >= az:
		return Vector3(0.0, signf(raw_world.y), 0.0) * grid_step
	return Vector3(0.0, 0.0, signf(raw_world.z)) * grid_step


## Computes an orthonormal Basis with +Y aligned to [param surface_normal] and local yaw applied.
static func compute_surface_aligned_basis(surface_normal: Vector3, yaw_deg: float) -> Basis:
	var up: Vector3 = surface_normal.normalized()
	if up.length_squared() < 1e-6:
		up = Vector3.UP
	var ref: Vector3 = Vector3.FORWARD if absf(up.dot(Vector3.UP)) > 0.999 else Vector3.UP
	var x_axis: Vector3 = ref.cross(up).normalized()
	var z_axis: Vector3 = x_axis.cross(up).normalized()
	var base_basis: Basis = Basis(x_axis, up, z_axis).orthonormalized()
	var yaw_rad: float = deg_to_rad(yaw_deg)
	return (base_basis * Basis(Vector3.UP, yaw_rad)).orthonormalized()


## Returns true if [param work_plane] is exact [constant Transform3D.IDENTITY].
static func is_identity_work_plane(work_plane: Transform3D) -> bool:
	return work_plane == Transform3D.IDENTITY


## Converts a world-space point [param world_pos] into [param work_plane] local coordinates.
static func world_to_work_plane(world_pos: Vector3, work_plane: Transform3D) -> Vector3:
	if work_plane == Transform3D.IDENTITY:
		return world_pos
	return work_plane.affine_inverse() * world_pos


## Converts a [param work_plane]-local point [param plane_pos] back into world coordinates.
static func work_plane_to_world(plane_pos: Vector3, work_plane: Transform3D) -> Vector3:
	if work_plane == Transform3D.IDENTITY:
		return plane_pos
	return work_plane * plane_pos


## Snaps a world-space point [param world_pos] to [param step] in [param work_plane] coordinates.
static func snap_vector3_on_plane(
	world_pos: Vector3,
	step: float,
	work_plane: Transform3D,
	snap_y: bool = true,
) -> Vector3:
	if step <= 0.0:
		return world_pos
	if work_plane == Transform3D.IDENTITY:
		return snap_vector3(world_pos, step, snap_y)
	var local_pos: Vector3 = world_to_work_plane(world_pos, work_plane)
	var snapped_local: Vector3 = snap_vector3(local_pos, step, snap_y)
	return work_plane_to_world(snapped_local, work_plane)


## Snaps a world-space delta vector [param world_delta] to [param step] along [param work_plane].
static func snap_delta_on_plane(
	world_delta: Vector3,
	step: float,
	work_plane: Transform3D,
	snap_y: bool = true,
) -> Vector3:
	if step <= 0.0:
		return world_delta
	if work_plane == Transform3D.IDENTITY:
		return snap_vector3(world_delta, step, snap_y)
	var local_delta: Vector3 = work_plane.basis.inverse() * world_delta
	var snapped_local: Vector3 = snap_vector3(local_delta, step, snap_y)
	return work_plane.basis * snapped_local


## Builds an orthonormal work plane at [param hit_pos] with +Y along [param face_normal].
static func build_work_plane_from_face(
	hit_pos: Vector3,
	face_normal: Vector3,
	ref_axis: Vector3 = Vector3.ZERO,
) -> Transform3D:
	var up: Vector3 = face_normal.normalized()
	if up.length_squared() < 1e-6:
		up = Vector3.UP
	var x_axis: Vector3 = Vector3.ZERO
	if ref_axis.length_squared() >= 1e-6:
		var proj: Vector3 = ref_axis - up * ref_axis.dot(up)
		if proj.length_squared() >= 1e-6:
			x_axis = proj.normalized()
	if x_axis.length_squared() < 1e-6:
		var ref: Vector3 = Vector3.FORWARD if absf(up.dot(Vector3.UP)) > 0.999 else Vector3.UP
		x_axis = ref.cross(up).normalized()
	var z_axis: Vector3 = x_axis.cross(up).normalized()
	var plane_basis: Basis = Basis(x_axis, up, z_axis).orthonormalized()
	return Transform3D(plane_basis, hit_pos)


## Computes edge-aligned wall pose (width, center, yaw, basis, end_pt) on [param work_plane].
static func compute_edge_aligned_wall_pose_on_plane(
	start_pt: Vector3,
	end_pt: Vector3,
	wall_depth: float,
	grid_step: float,
	work_plane: Transform3D,
	angle_step_deg: float = 90.0,
) -> Dictionary:
	if work_plane == Transform3D.IDENTITY:
		var id_pose: Dictionary = compute_edge_aligned_wall_pose(
			start_pt, end_pt, wall_depth, grid_step, angle_step_deg
		)
		var raw_id_yaw: Variant = id_pose.get("yaw", 0.0)
		var id_yaw: float = raw_id_yaw if raw_id_yaw is float else 0.0
		id_pose["basis"] = Basis(Vector3.UP, id_yaw)
		return id_pose
	var local_start: Vector3 = world_to_work_plane(start_pt, work_plane)
	var local_end: Vector3 = world_to_work_plane(end_pt, work_plane)
	var local_pose: Dictionary = compute_edge_aligned_wall_pose(
		local_start, local_end, wall_depth, grid_step, angle_step_deg
	)
	var raw_center: Variant = local_pose.get("center", local_start)
	var local_center: Vector3 = raw_center if raw_center is Vector3 else local_start
	var raw_end: Variant = local_pose.get("end_pt", local_start)
	var local_snapped_end: Vector3 = raw_end if raw_end is Vector3 else local_start
	var raw_yaw: Variant = local_pose.get("yaw", 0.0)
	var local_yaw: float = raw_yaw if raw_yaw is float else 0.0
	var world_basis: Basis = (work_plane.basis * Basis(Vector3.UP, local_yaw)).orthonormalized()
	return {
		"width": local_pose.get("width", 0.0),
		"center": work_plane_to_world(local_center, work_plane),
		"yaw": local_yaw,
		"basis": world_basis,
		"dir_xz": local_pose.get("dir_xz", Vector2.RIGHT),
		"end_pt": work_plane_to_world(local_snapped_end, work_plane),
	}
