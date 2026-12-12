## Global coordinator routing weapon trajectories, blasts, and AI vision queries
## to volumetric fog zones and active smoke grenade clouds.
# class_name SmokeManager
extends Node

## Default bullet tunnel radius in meters when callers pass legacy duration values.
const DEFAULT_BULLET_RADIUS: float = 0.55

## Maximum radius accepted from generic hitscan calls before clamping to default.
const MAX_HITSCAN_RADIUS: float = 1.5

## Optical depth threshold above which AI line-of-sight rays are obstructed.
const LOS_OPTICAL_DEPTH_THRESHOLD: float = 1.15

## Default maximum number of concurrently active smoke grenade clouds.
const DEFAULT_MAX_ACTIVE_CLOUDS: int = 4

## Maximum number of concurrently active smoke grenade clouds before the oldest fast-dissipates.
@export var max_active_clouds: int = DEFAULT_MAX_ACTIVE_CLOUDS

## Active environmental fog and smoke volumes currently registered in the scene tree.
var _zones: Array[FogVolume] = []

## Active smoke grenade clouds currently registered in the scene tree.
var _grenade_clouds: Array[FogVolume] = []


## Disables per-frame processing on startup; runs strictly on weapon/zone events.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	print("[SmokeManager] Ready and listening for fog zone and grenade cloud registrations.")


## Force-clears all tracked references and frees orphaned clouds for test isolation.
func clear_all() -> void:
	for i: int in range(_grenade_clouds.size() - 1, -1, -1):
		var cloud: FogVolume = _grenade_clouds[i]
		if is_instance_valid(cloud) and not cloud.is_queued_for_deletion():
			cloud.queue_free()
	_grenade_clouds.clear()
	_zones.clear()
	_sync_clouds_with_sunshine()


## Registers an active [FogVolume] ([DynamicFogZone] or [SmokeHazard]) for carving and LoS.
func register_zone(zone: FogVolume) -> void:
	if not is_instance_valid(zone) or _zones.has(zone):
		return
	_zones.append(zone)
	_ensure_sky_affect_for_local_fog(zone)
	print("[SmokeManager] Registered volumetric zone: ", zone.name)


## Unregisters a [FogVolume] when it exits the scene tree.
func unregister_zone(zone: FogVolume) -> void:
	var idx: int = _zones.find(zone)
	if idx != -1:
		_zones.remove_at(idx)
		print("[SmokeManager] Unregistered volumetric zone: ", zone.name)


## Registers an active smoke grenade cloud [FogVolume] to receive bullet and blast carve events.
func register_cloud(cloud: FogVolume) -> void:
	if not is_instance_valid(cloud) or _grenade_clouds.has(cloud):
		return
	_grenade_clouds.append(cloud)
	_enforce_cloud_cap()
	_ensure_sky_affect_for_local_fog(cloud)
	_sync_clouds_with_sunshine()
	print("[SmokeManager] Registered SmokeGrenadeCloud: ", cloud.name)


## Returns the number of currently active (non-evicted) smoke grenade clouds.
func get_active_cloud_count() -> int:
	var count: int = 0
	for cloud: FogVolume in _grenade_clouds:
		if not is_instance_valid(cloud) or cloud.is_queued_for_deletion():
			continue
		if cloud.has_method(&"is_fast_dissipating") and cloud.call(&"is_fast_dissipating"):
			continue
		count += 1
	return count


## Triggers fast dissipation on oldest active clouds when count exceeds [member max_active_clouds].
func _enforce_cloud_cap() -> void:
	var cap: int = maxi(max_active_clouds, 1)
	var active_count: int = get_active_cloud_count()
	if active_count <= cap:
		return

	var excess: int = active_count - cap
	for cloud: FogVolume in _grenade_clouds:
		if excess <= 0:
			break
		if not is_instance_valid(cloud) or cloud.is_queued_for_deletion():
			continue
		if cloud.has_method(&"is_fast_dissipating") and cloud.call(&"is_fast_dissipating"):
			continue
		if cloud.has_method(&"begin_fast_dissipation"):
			cloud.call(&"begin_fast_dissipation")
		else:
			cloud.queue_free()
		excess -= 1


## Unregisters a smoke grenade cloud [FogVolume] when it expires or exits the scene tree.
func unregister_cloud(cloud: FogVolume) -> void:
	var idx: int = _grenade_clouds.find(cloud)
	if idx != -1:
		_grenade_clouds.remove_at(idx)
		_sync_clouds_with_sunshine()
		print("[SmokeManager] Unregistered SmokeGrenadeCloud: ", cloud.name)


## Legacy-compatible entrypoint called directly by [HitscanWeapon._execute_shot_rays].
func add_bullet_hole(
	origin: Vector3,
	direction: Vector3,
	max_range: float,
	radius_or_duration: float = DEFAULT_BULLET_RADIUS
) -> void:
	# shortcut: values above 1.5m from legacy HitscanWeapon calls are treated as default radius.
	var effective_radius: float = (
		radius_or_duration if radius_or_duration <= MAX_HITSCAN_RADIUS else DEFAULT_BULLET_RADIUS
	)
	var end_pos: Vector3 = origin + direction.normalized() * max_range
	carve_segment(origin, end_pos, effective_radius)


## Backward-compatibility entrypoint routing bullet trajectories to active zones and clouds.
func process_bullet_trajectory(
	start_pos: Vector3, end_pos: Vector3, hole_radius: float = DEFAULT_BULLET_RADIUS
) -> void:
	carve_segment(start_pos, end_pos, hole_radius)


## Carves a 3D cylindrical tunnel between [param start_pos] and [param end_pos] in matching zones.
func carve_segment(
	start_pos: Vector3, end_pos: Vector3, radius: float = DEFAULT_BULLET_RADIUS
) -> void:
	if _zones.is_empty() and _grenade_clouds.is_empty():
		return

	var seg_min: Vector3 = start_pos.min(end_pos) - Vector3(radius, radius, radius)
	var seg_max: Vector3 = start_pos.max(end_pos) + Vector3(radius, radius, radius)
	var seg_aabb: AABB = AABB(seg_min, seg_max - seg_min)

	for i: int in range(_zones.size() - 1, -1, -1):
		var zone: FogVolume = _zones[i]
		if not is_instance_valid(zone):
			_zones.remove_at(i)
			continue
		if (
			zone.has_method(&"intersects_world_aabb")
			and zone.call(&"intersects_world_aabb", seg_aabb)
		):
			if zone.has_method(&"carve_bullet_ray"):
				zone.call(&"carve_bullet_ray", start_pos, end_pos, radius)

	for i: int in range(_grenade_clouds.size() - 1, -1, -1):
		var cloud: FogVolume = _grenade_clouds[i]
		if not is_instance_valid(cloud):
			_grenade_clouds.remove_at(i)
			continue
		if (
			cloud.has_method(&"intersects_world_aabb")
			and cloud.call(&"intersects_world_aabb", seg_aabb)
		):
			if cloud.has_method(&"carve_bullet_ray"):
				cloud.call(&"carve_bullet_ray", start_pos, end_pos, radius)


## Carves a spherical explosion blast cavity in all overlapping volumetric zones and clouds.
func carve_explosion(center: Vector3, radius: float, duration: float = 3.5) -> void:
	if _zones.is_empty() and _grenade_clouds.is_empty():
		return

	var extent: Vector3 = Vector3(radius, radius, radius)
	var blast_aabb: AABB = AABB(center - extent, extent * 2.0)

	for i: int in range(_zones.size() - 1, -1, -1):
		var zone: FogVolume = _zones[i]
		if not is_instance_valid(zone):
			_zones.remove_at(i)
			continue
		if (
			zone.has_method(&"intersects_world_aabb")
			and zone.call(&"intersects_world_aabb", blast_aabb)
		):
			if zone.has_method(&"carve_explosion_sphere"):
				zone.call(&"carve_explosion_sphere", center, radius, duration)
			elif zone.has_method(&"carve_bullet_ray"):
				zone.call(
					&"carve_bullet_ray",
					center - Vector3(0.0, 0.05, 0.0),
					center + Vector3(0.0, 0.05, 0.0),
					radius
				)

	for i: int in range(_grenade_clouds.size() - 1, -1, -1):
		var cloud: FogVolume = _grenade_clouds[i]
		if not is_instance_valid(cloud):
			_grenade_clouds.remove_at(i)
			continue
		if (
			cloud.has_method(&"intersects_world_aabb")
			and cloud.call(&"intersects_world_aabb", blast_aabb)
		):
			if cloud.has_method(&"carve_explosion_sphere"):
				cloud.call(&"carve_explosion_sphere", center, radius, duration)
			elif cloud.has_method(&"carve_bullet_ray"):
				cloud.call(
					&"carve_bullet_ray",
					center - Vector3(0.0, 0.05, 0.0),
					center + Vector3(0.0, 0.05, 0.0),
					radius
				)


## Returns true if cumulative volumetric optical depth between [param from]
## and [param to] blocks AI sight.
func is_line_of_sight_obscured(from: Vector3, to: Vector3) -> bool:
	if _zones.is_empty() and _grenade_clouds.is_empty():
		return false

	var seg_min: Vector3 = from.min(to)
	var seg_max: Vector3 = from.max(to)
	var ray_aabb: AABB = AABB(seg_min, seg_max - seg_min)
	var total_optical_depth: float = 0.0

	for i: int in range(_zones.size() - 1, -1, -1):
		var zone: FogVolume = _zones[i]
		if not is_instance_valid(zone):
			_zones.remove_at(i)
			continue
		if not zone.visible:
			continue
		if zone.has_method(&"get_segment_optical_depth"):
			if (
				zone.has_method(&"intersects_world_aabb")
				and not zone.call(&"intersects_world_aabb", ray_aabb)
			):
				continue
			var depth_val: Variant = zone.call(&"get_segment_optical_depth", from, to)
			if depth_val is float:
				total_optical_depth += depth_val
				if total_optical_depth >= LOS_OPTICAL_DEPTH_THRESHOLD:
					return true

	for i: int in range(_grenade_clouds.size() - 1, -1, -1):
		var cloud: FogVolume = _grenade_clouds[i]
		if not is_instance_valid(cloud):
			_grenade_clouds.remove_at(i)
			continue
		if not cloud.visible:
			continue
		if (
			cloud.has_method(&"intersects_world_aabb")
			and cloud.call(&"intersects_world_aabb", ray_aabb)
		):
			if (
				cloud.has_method(&"is_line_of_sight_obscured")
				and cloud.call(&"is_line_of_sight_obscured", from, to)
			):
				return true

	return false


## Enforces volumetric fog and sky affect on zero-density environments so local
## [FogVolume] nodes occlude background and sky.
func _ensure_sky_affect_for_local_fog(volume: FogVolume) -> void:
	if not is_instance_valid(volume) or not volume.is_inside_tree():
		return
	var world: World3D = volume.get_world_3d()
	if not is_instance_valid(world) or not is_instance_valid(world.environment):
		return
	var env: Environment = world.environment
	if not env.volumetric_fog_enabled:
		env.volumetric_fog_enabled = true
		print("[SmokeManager] Enabled volumetric_fog_enabled for local FogVolume.")
	if is_zero_approx(env.volumetric_fog_density):
		if env.volumetric_fog_sky_affect < 1.0:
			env.volumetric_fog_sky_affect = 1.0
			print("[SmokeManager] Enforced volumetric_fog_sky_affect = 1.0 for zero-density env.")
		if env.volumetric_fog_ambient_inject < 1.0:
			env.volumetric_fog_ambient_inject = 1.0


## Synchronizes active smoke clouds with [SunshineCloudsDriverGD] effectors.
func _sync_clouds_with_sunshine() -> void:
	if not is_inside_tree():
		return
	var tree: SceneTree = get_tree()
	if not is_instance_valid(tree):
		return
	var drivers: Array[Node] = tree.get_nodes_in_group(&"sunshine_clouds")
	if drivers.is_empty():
		return

	var effector_data: Array[Vector4] = []
	for cloud: FogVolume in _grenade_clouds:
		if is_instance_valid(cloud) and cloud.is_inside_tree() and cloud.visible:
			var pos: Vector3 = cloud.global_position
			if cloud.has_method(&"get_detonation_origin"):
				var raw_origin: Variant = cloud.call(&"get_detonation_origin")
				if raw_origin is Vector3:
					pos = raw_origin
			var raw_radius: Variant = cloud.get(&"max_radius")
			var max_rad: float = raw_radius if raw_radius is float else 4.0
			var r: float = max_rad * 1.15
			effector_data.append(Vector4(pos.x, pos.y, pos.z, r))
			effector_data.append(Vector4(-4.5, 0.0, 0.0, 0.0))

	for driver_node: Node in drivers:
		var driver: SunshineCloudsDriverGD = driver_node as SunshineCloudsDriverGD
		if is_instance_valid(driver) and is_instance_valid(driver.clouds_resource):
			driver.clouds_resource.point_effector_data = effector_data
			driver.clouds_resource.lights_updated = true
