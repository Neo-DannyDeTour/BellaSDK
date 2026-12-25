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
