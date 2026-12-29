## Volumetric CS2-style smoke cloud using a wall-conforming multi-lobe [FogVolume] SDF.
class_name SmokeGrenadeCloud
extends FogVolume

## Render layer bitmask for Layer 10 (Volumetrics).
const LAYER_VOLUMETRICS: int = 1 << 9

## Maximum simultaneous bullet and explosion carve slots in the shader ring buffer.
const MAX_RAYS: int = VolumetricRayCarveBuffer.MAX_RAYS

## Total number of raycasted wall-conforming SDF lobes forming the cloud volume.
const LOBE_COUNT: int = 10

## Minimum tunnel radius in meters carved by bullets through the smoke plume.
const DEFAULT_MIN_BULLET_RADIUS: float = 1.15

## Vertical flattening factor matching smoke_grenade_cloud.gdshader (delta_p.y *= 1.18).
const VERTICAL_FLATTEN: float = 1.18

## Inverse vertical flattening factor converting SDF vertical distance to world meters.
const INV_VERTICAL_FLATTEN: float = 1.0 / VERTICAL_FLATTEN

## Smooth-min blend radius multiplier matching smoke_grenade_cloud.gdshader (0.75 * expand).
const SMIN_K_FACTOR: float = 0.75

## Smooth-min outer blend padding factor (polynomial smin maximum reduction k / 4).
const SMIN_PAD_FACTOR: float = 0.25

## UVW box_fade margin on each side matching smoothstep(0.0, 0.08, UVW) in the fog shader.
const BOX_FADE_MARGIN: float = 0.08

## Scale factor applied to tight lobe span so the full shell lies inside [0.08, 0.92] UVW.
const INV_BOX_FADE_SPAN: float = 1.0 / (1.0 - 2.0 * BOX_FADE_MARGIN)

## Fast fade-out duration in seconds when evicted by [SmokeManager] active cloud cap.
const FAST_DISSIPATION_DURATION: float = 0.45

## Minimum effective density delta before re-syncing smoke occluders during transitions.
const SUNSHINE_SYNC_EPSILON: float = 0.06

## Fallback fog shader resource applied when no material is assigned in the scene.
const SMOKE_SHADER: Shader = preload("res://weapons/smoke_grenade/smoke_grenade_cloud.gdshader")

## Pre-allocated uniform [StringName] for bloom expansion progress.
const PARAM_EXPANSION: StringName = &"expansion_progress"

## Pre-allocated uniform [StringName] for cloud fade-out alpha.
const PARAM_DISSIPATION: StringName = &"dissipation_alpha"

## Pre-allocated uniform [StringName] for the 10 wall-conforming lobe spheres.
const PARAM_LOBES: StringName = &"lobe_spheres"

## Pre-allocated uniform [StringName] for active bullet or blast ray count.
const PARAM_ACTIVE_RAYS: StringName = VolumetricRayCarveBuffer.PARAM_ACTIVE_RAYS

## Pre-allocated uniform [StringName] for ray start coordinates and normalized life.
const PARAM_RAY_STARTS: StringName = VolumetricRayCarveBuffer.PARAM_RAY_STARTS

## Pre-allocated uniform [StringName] for ray end coordinates and carve radius.
const PARAM_RAY_ENDS: StringName = VolumetricRayCarveBuffer.PARAM_RAY_ENDS

## Pre-allocated uniform [StringName] for the shared tileable 3D curl+FBM noise LUT.
const PARAM_NOISE_LUT: StringName = &"noise_lut"

## Cubic resolution of the shared RGBA8 3D noise LUT (32^3 * 4 bytes = 128 KiB VRAM).
const NOISE_LUT_SIZE: int = 32

## Maximum curl vector magnitude encoded into RGB [0, 1] channels of the 3D LUT.
const NOISE_LUT_CURL_RANGE: float = 1.5

## Process-wide cached tileable 32x32x32 RGBA8 3D noise LUT shared across all smoke clouds.
static var _shared_noise_lut: ImageTexture3D = null

## Unit directions sampled during detonation to conform smoke lobes against walls.
const LOBE_DIRS: Array[Vector3] = [
	Vector3.ZERO,
	Vector3.RIGHT,
	Vector3.LEFT,
	Vector3.FORWARD,
	Vector3.BACK,
	Vector3.UP,
	Vector3(0.707107, 0.0, -0.707107),
	Vector3(-0.707107, 0.0, -0.707107),
	Vector3(0.707107, 0.0, 0.707107),
	Vector3(-0.707107, 0.0, 0.707107),
]

## Maximum outer radius of the smoke plume in meters.
@export var max_radius: float = 4.4

## Total active hold duration in seconds before dissipation begins.
@export var smoke_duration: float = 15.0

## Duration in seconds for a carved bullet tunnel to stay open and swirl shut.
@export var hole_regen_time: float = 4.2

## Minimum carve radius in meters applied to hitscan shots piercing the cloud.
@export var min_bullet_radius: float = DEFAULT_MIN_BULLET_RADIUS

## Unique [ShaderMaterial] instance driving this volumetric smoke cloud.
var _shader_mat: ShaderMaterial

## World-space bounding box used for fast raycast and AABB overlap checks.
var _world_aabb: AABB = AABB()

## Original world-space detonation point kept independent of centered [FogVolume] bounds.
var _detonation_origin: Vector3 = Vector3.ZERO

## Pre-allocated minimum corner scratch vector for zero-allocation bounds fitting.
var _bounds_min: Vector3 = Vector3.ZERO

## Pre-allocated maximum corner scratch vector for zero-allocation bounds fitting.
var _bounds_max: Vector3 = Vector3.ZERO

## Pre-allocated fitted bounds center scratch vector.
var _bounds_center: Vector3 = Vector3.ZERO

## Pre-allocated fitted [FogVolume] size scratch vector.
var _bounds_size: Vector3 = Vector3.ZERO

## Pre-allocated fitted half-extent scratch vector.
var _bounds_half_ext: Vector3 = Vector3.ZERO

## Pre-allocated local-space notifier AABB scratch value.
var _notifier_aabb: AABB = AABB()

## Pre-allocated uniform array storing world lobe centers (XYZ) and radii (W).
var _lobe_spheres: PackedVector4Array = PackedVector4Array()

## Composable 8-slot ray carving ring buffer for bullet tunnels and blast cavities.
var _ray_buffer: VolumetricRayCarveBuffer = VolumetricRayCarveBuffer.new(0.14, 2.35)

## Number of currently decaying bullet or explosion cavities.
var _live_ray_count: int:
	get:
		return _ray_buffer.live_ray_count

## Current expansion scale multiplier cached for AI line-of-sight checks.
var _current_expansion: float = 0.05

## Current dissipation alpha cached for AI line-of-sight checks.
var _current_dissipation: float = 1.0

## Last expansion * dissipation density factor synced to [SmokeManager].
var _last_synced_density_factor: float = -1.0

## True when [member _notifier] reports this cloud is inside the camera frustum.
var _is_on_screen: bool = true

## True once fast dissipation has been triggered (e.g. by [SmokeManager] cap eviction).
var _is_fast_dissipating: bool = false

## Active tween driving expansion bloom and final dissipation.
var _lifecycle_tween: Tween

## Visibility notifier gating off-screen shader parameter updates.
@onready var _notifier: VisibleOnScreenNotifier3D = (
	get_node_or_null("VisibleOnScreenNotifier3D") as VisibleOnScreenNotifier3D
)


## Initializes buffers, raycasts wall-conforming lobes, registers with [SmokeManager], and blooms.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	assert(is_instance_valid(_notifier), "SmokeGrenadeCloud requires VisibleOnScreenNotifier3D.")

	_init_buffers()
	_detonation_origin = global_position
	layers = LAYER_VOLUMETRICS

	# shortcut: FogVolume is not a GeometryInstance3D, so instance uniforms are unavailable.
	if material is ShaderMaterial:
		_shader_mat = material.duplicate() as ShaderMaterial
	else:
		_shader_mat = ShaderMaterial.new()
		_shader_mat.shader = SMOKE_SHADER
	material = _shader_mat

	_build_conforming_lobes()

	_notifier.screen_entered.connect(_on_screen_entered)
	_notifier.screen_exited.connect(_on_screen_exited)
	_is_on_screen = _notifier.is_on_screen()

	_shader_mat.set_shader_parameter(PARAM_EXPANSION, _current_expansion)
	_shader_mat.set_shader_parameter(PARAM_DISSIPATION, _current_dissipation)
	_shader_mat.set_shader_parameter(PARAM_ACTIVE_RAYS, 0)
	_shader_mat.set_shader_parameter(PARAM_NOISE_LUT, get_shared_noise_lut())

	if is_instance_valid(SmokeManager):
		SmokeManager.register_cloud(self)
	_last_synced_density_factor = get_effective_density_factor()

	_start_lifecycle()
	print("[SmokeGrenadeCloud] Volumetric plume spawned at: ", _detonation_origin)


## Unregisters from [SmokeManager] and cleans up signals and tweens on tree exit.
func _exit_tree() -> void:
	if is_instance_valid(_notifier):
		if _notifier.screen_entered.is_connected(_on_screen_entered):
			_notifier.screen_entered.disconnect(_on_screen_entered)
		if _notifier.screen_exited.is_connected(_on_screen_exited):
			_notifier.screen_exited.disconnect(_on_screen_exited)

	if is_instance_valid(SmokeManager):
		SmokeManager.unregister_cloud(self)

	Utilities.safe_kill_tween(_lifecycle_tween)


## Steps bullet and blast cavity regeneration while active and visible.
func _physics_process(delta: float) -> void:
	if _ray_buffer.live_ray_count > 0:
		_ray_buffer.step_decay(_shader_mat, delta)

	if _ray_buffer.live_ray_count == 0:
		set_physics_process(false)


## Returns the world-space detonation origin independent of centered [FogVolume] bounds.
func get_detonation_origin() -> Vector3:
	return _detonation_origin


## Returns effective smoke density factor (expansion * dissipation) in [0.0, 1.0].
func get_effective_density_factor() -> float:
	return clampf(_current_expansion * _current_dissipation, 0.0, 1.0)


## Returns active world-space smoke lobe spheres (XYZ center, W scaled radius).
func get_active_lobe_spheres() -> Array[Vector4]:
	var active_lobes: Array[Vector4] = []
	var expand: float = maxf(_current_expansion, 0.05)
	for i: int in range(LOBE_COUNT):
		var lobe: Vector4 = _lobe_spheres[i]
		var scaled_r: float = lobe.w * expand
		if scaled_r > 0.01:
			active_lobes.append(Vector4(lobe.x, lobe.y, lobe.z, scaled_r))
	return active_lobes


## Returns true if this cloud is currently fast-dissipating due to cap eviction.
func is_fast_dissipating() -> bool:
	return _is_fast_dissipating


## Cancels normal hold duration and smoothly fast-dissipates this cloud before freeing it.
func begin_fast_dissipation(duration: float = FAST_DISSIPATION_DURATION) -> void:
	if _is_fast_dissipating or is_queued_for_deletion():
		return
	_is_fast_dissipating = true
	var fade_time: float = maxf(duration, 0.05)
	_lifecycle_tween = Utilities.reset_tween_ext(
		self, _lifecycle_tween, Tween.TRANS_SINE, Tween.EASE_IN
	)
	if not is_instance_valid(_lifecycle_tween):
		queue_free()
		return
	_lifecycle_tween.tween_method(_set_dissipation_alpha, _current_dissipation, 0.0, fade_time)
	_lifecycle_tween.tween_callback(queue_free)


## Returns true if [param query_aabb] overlaps this smoke cloud's world bounds.
func intersects_world_aabb(query_aabb: AABB) -> bool:
	return _world_aabb.intersects(query_aabb)


## Returns true if this active smoke cloud blocks AI vision along ray [param from] to [param to].
func is_line_of_sight_obscured(from: Vector3, to: Vector3) -> bool:
	if not visible or _current_dissipation <= 0.2:
		return false
	var closest_pt: Vector3 = Geometry3D.get_closest_point_to_segment(_detonation_origin, from, to)
	var effective_radius: float = max_radius * _current_expansion * 0.88
	return (
		_detonation_origin.distance_squared_to(closest_pt) <= (effective_radius * effective_radius)
	)


## Carves a wide, long-lasting CS2-style bullet tunnel through the volumetric smoke cloud.
func carve_bullet_ray(start_pos: Vector3, end_pos: Vector3, radius: float = 0.55) -> void:
	if not is_instance_valid(_shader_mat):
		return

	var closest_pt: Vector3 = Geometry3D.get_closest_point_to_segment(
		_detonation_origin, start_pos, end_pos
	)
	var scaled_r: float = clampf(maxf(radius * 2.1, min_bullet_radius), min_bullet_radius, 2.2)
	var max_reach: float = (max_radius * 1.35) + scaled_r
	if _detonation_origin.distance_squared_to(closest_pt) > (max_reach * max_reach):
		return

	if _ray_buffer.record_segment(_shader_mat, start_pos, end_pos, scaled_r, hole_regen_time):
		_refresh_processing_state()
	print("[SmokeGrenadeCloud] Carved bullet tunnel in slot: ", _ray_buffer.next_ray_slot)


## Carves a radial shockwave blast cavity through the cloud when caught in an explosion.
func carve_explosion_sphere(center: Vector3, radius: float, duration: float = 4.5) -> void:
	if not is_instance_valid(_shader_mat):
		return
	var max_reach: float = (max_radius * 1.35) + radius
	if _detonation_origin.distance_squared_to(center) > (max_reach * max_reach):
		return

	var blast_r: float = clampf(radius * 0.95, 1.8, 5.0)
	if _ray_buffer.record_sphere(_shader_mat, center, blast_r, maxf(duration, 0.5)):
		_refresh_processing_state()
	print("[SmokeGrenadeCloud] Carved explosion shockwave in slot: ", _ray_buffer.next_ray_slot)


## Pre-allocates fixed-size uniform buffers once on startup to guarantee zero frame allocations.
func _init_buffers() -> void:
	_ray_buffer.reset()
	_lobe_spheres.resize(LOBE_COUNT)

	for i: int in range(LOBE_COUNT):
		_lobe_spheres[i] = Vector4.ZERO


## Raycasts 10 directions against solid world geometry so smoke lobes deflect off walls/floors.
func _build_conforming_lobes() -> void:
	var space_state: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var origin: Vector3 = _detonation_origin + Vector3(0.0, 0.5, 0.0)

	for i: int in range(LOBE_COUNT):
		var dir: Vector3 = LOBE_DIRS[i]
		var lobe_pos: Vector3 = origin
		var lobe_rad: float = max_radius * 0.64

		if dir != Vector3.ZERO:
			var max_dist: float = max_radius * 0.74
			var target: Vector3 = origin + dir * max_dist
			var hit: Dictionary = Utilities.raycast_3d(
				space_state, origin, target, CollisionLayers.MASK_SOLID_WORLD
			)
			var clear_dist: float = max_dist
			if not hit.is_empty():
				var raw_pos: Variant = hit.get("position", target)
				var hit_pos: Vector3 = raw_pos if raw_pos is Vector3 else target
				clear_dist = maxf(0.35, sqrt(origin.distance_squared_to(hit_pos)) - 0.35)

			lobe_pos = origin + dir * (clear_dist * 0.6)
			lobe_rad = clampf(clear_dist * 0.65, 1.05, max_radius * 0.58)

		_lobe_spheres[i] = Vector4(lobe_pos.x, lobe_pos.y, lobe_pos.z, lobe_rad)

	if is_instance_valid(_shader_mat):
		_shader_mat.set_shader_parameter(PARAM_LOBES, _lobe_spheres)

	_update_fog_bounds(_current_expansion)


## Fits [FogVolume] position, size, [_world_aabb], and [_notifier] tightly to lobes.
func _update_fog_bounds(expand_val: float) -> void:
	var expand: float = maxf(expand_val, 0.05)
	var shell_margin: float = 0.35 + 0.425 * expand
	var smin_pad: float = SMIN_PAD_FACTOR * SMIN_K_FACTOR * expand
	var xz_pad: float = shell_margin + smin_pad
	var y_pad: float = xz_pad * INV_VERTICAL_FLATTEN

	var has_lobe: bool = false
	for i: int in range(LOBE_COUNT):
		var sphere: Vector4 = _lobe_spheres[i]
		var lobe_r: float = sphere.w * expand
		if lobe_r <= 0.01:
			continue
		var rxz: float = lobe_r + xz_pad
		var ry: float = lobe_r * INV_VERTICAL_FLATTEN + y_pad
		var min_x: float = sphere.x - rxz
		var max_x: float = sphere.x + rxz
		var min_y: float = sphere.y - ry
		var max_y: float = sphere.y + ry
		var min_z: float = sphere.z - rxz
		var max_z: float = sphere.z + rxz
		if not has_lobe:
			_bounds_min.x = min_x
			_bounds_min.y = min_y
			_bounds_min.z = min_z
			_bounds_max.x = max_x
			_bounds_max.y = max_y
			_bounds_max.z = max_z
			has_lobe = true
		else:
			_bounds_min.x = minf(_bounds_min.x, min_x)
			_bounds_min.y = minf(_bounds_min.y, min_y)
			_bounds_min.z = minf(_bounds_min.z, min_z)
			_bounds_max.x = maxf(_bounds_max.x, max_x)
			_bounds_max.y = maxf(_bounds_max.y, max_y)
			_bounds_max.z = maxf(_bounds_max.z, max_z)

	if not has_lobe:
		_bounds_center = _detonation_origin
		_bounds_size.x = xz_pad * 2.0 * INV_BOX_FADE_SPAN
		_bounds_size.y = y_pad * 2.0 * INV_BOX_FADE_SPAN
		_bounds_size.z = xz_pad * 2.0 * INV_BOX_FADE_SPAN
	else:
		_bounds_center.x = (_bounds_min.x + _bounds_max.x) * 0.5
		_bounds_center.y = (_bounds_min.y + _bounds_max.y) * 0.5
		_bounds_center.z = (_bounds_min.z + _bounds_max.z) * 0.5
		_bounds_size.x = (_bounds_max.x - _bounds_min.x) * INV_BOX_FADE_SPAN
		_bounds_size.y = (_bounds_max.y - _bounds_min.y) * INV_BOX_FADE_SPAN
		_bounds_size.z = (_bounds_max.z - _bounds_min.z) * INV_BOX_FADE_SPAN

	_bounds_half_ext.x = _bounds_size.x * 0.5
	_bounds_half_ext.y = _bounds_size.y * 0.5
	_bounds_half_ext.z = _bounds_size.z * 0.5

	if is_inside_tree():
		global_position = _bounds_center
	else:
		position = _bounds_center
	size = _bounds_size

	_world_aabb.position = _bounds_center - _bounds_half_ext
	_world_aabb.size = _bounds_size

	if is_instance_valid(_notifier):
		_notifier_aabb.position = -_bounds_half_ext
		_notifier_aabb.size = _bounds_size
		_notifier.aabb = _notifier_aabb


## Animates fast CS2-style expansion, hold duration, and final dissipation.
func _start_lifecycle() -> void:
	_lifecycle_tween = Utilities.reset_tween_ext(
		self, _lifecycle_tween, Tween.TRANS_EXPO, Tween.EASE_OUT
	)
	if not is_instance_valid(_lifecycle_tween):
		return

	_lifecycle_tween.tween_method(_set_expansion_progress, 0.05, 1.0, 0.8)
	_lifecycle_tween.tween_interval(smoke_duration)
	_lifecycle_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	_lifecycle_tween.tween_method(_set_dissipation_alpha, 1.0, 0.0, 2.2)
	_lifecycle_tween.tween_callback(queue_free)


## Updates expansion progress uniform, cached radius scale, and tight [FogVolume] bounds.
func _set_expansion_progress(val: float) -> void:
	_current_expansion = val
	_update_fog_bounds(val)
	if is_instance_valid(_shader_mat):
		_shader_mat.set_shader_parameter(PARAM_EXPANSION, val)
	_notify_sunshine_sync_if_dirty()


## Updates dissipation alpha uniform and cached visibility state.
func _set_dissipation_alpha(val: float) -> void:
	_current_dissipation = val
	if is_instance_valid(_shader_mat):
		_shader_mat.set_shader_parameter(PARAM_DISSIPATION, val)
	_notify_sunshine_sync_if_dirty()


## Notifies [SmokeManager] when transition density shifts enough to update cloud occlusion.
func _notify_sunshine_sync_if_dirty() -> void:
	var factor: float = get_effective_density_factor()
	var at_endpoint: bool = factor <= 0.001 or factor >= 0.999
	if (
		not at_endpoint
		and _last_synced_density_factor >= 0.0
		and absf(factor - _last_synced_density_factor) < SUNSHINE_SYNC_EPSILON
	):
		return
	if is_equal_approx(factor, _last_synced_density_factor):
		return
	_last_synced_density_factor = factor
	if not is_inside_tree():
		return
	var smoke_mgr: Node = get_node_or_null("/root/SmokeManager")
	if is_instance_valid(smoke_mgr) and smoke_mgr.has_method(&"sync_clouds_with_sunshine"):
		smoke_mgr.call(&"sync_clouds_with_sunshine")


## Enables or disables [_physics_process] based on visibility and active holes.
func _refresh_processing_state() -> void:
	var should_process: bool = _is_on_screen and _live_ray_count > 0
	set_physics_process(should_process)


## Resumes physics processing when the smoke cloud enters the camera frustum.
func _on_screen_entered() -> void:
	_is_on_screen = true
	_refresh_processing_state()


## Suspends physics processing when the smoke cloud leaves the camera frustum.
func _on_screen_exited() -> void:
	_is_on_screen = false
	set_physics_process(false)


## Returns the process-wide cached tileable 32x32x32 RGBA8 3D noise LUT (curl RGB + FBM A).
static func get_shared_noise_lut() -> ImageTexture3D:
	if _shared_noise_lut == null:
		_shared_noise_lut = _build_noise_lut_3d()
	return _shared_noise_lut


## Builds a tileable 32x32x32 RGBA8 [ImageTexture3D] packing periodic divergence-free curl
## vectors in RGB and periodic 3-octave FBM density in A (128 KiB VRAM, no mipmaps).
static func _build_noise_lut_3d() -> ImageTexture3D:
	var n: int = NOISE_LUT_SIZE
	var slices: Array[Image] = _build_noise_lut_slices()
	var tex: ImageTexture3D = ImageTexture3D.new()
	tex.create(Image.FORMAT_RGBA8, n, n, n, false, slices)
	return tex


## Generates the 32 RGBA8 depth slices for the tileable 3D curl+FBM noise LUT.
static func _build_noise_lut_slices() -> Array[Image]:
	var n: int = NOISE_LUT_SIZE
	var n2: int = n * n
	var mask: int = n - 1

	# Build two independent period-4 scalar 3D fields for divergence-free curl = grad(A) x grad(B).
	var field_a: PackedFloat32Array = _sample_periodic_field(n, 4, Vector3.ZERO)
	var field_b: PackedFloat32Array = _sample_periodic_field(n, 4, Vector3(31.4, 47.2, 19.8))

	# Build periodic 3-octave FBM in [0.0, 0.908875] using periods 4, 8, and 16.
	var oct0: PackedFloat32Array = _sample_periodic_field(n, 4, Vector3(5.3, 11.7, 2.9))
	var oct1: PackedFloat32Array = _sample_periodic_field(n, 8, Vector3(13.7, 29.3, 7.1))
	var oct2: PackedFloat32Array = _sample_periodic_field(n, 16, Vector3(27.4, 58.6, 14.2))

	# Central finite difference divisor: 2 * (period / n) = 2 * (4 / 32) = 0.25 -> inv = 4.0.
	var inv_two_dx: float = float(n) / 8.0
	var inv_curl_range: float = 0.5 / NOISE_LUT_CURL_RANGE
	var slices: Array[Image] = []
	slices.resize(n)

	for z: int in range(n):
		var slice_bytes: PackedByteArray = PackedByteArray()
		slice_bytes.resize(n2 * 4)
		var zm: int = ((z - 1) & mask) * n2
		var zp: int = ((z + 1) & mask) * n2
		var z0: int = z * n2
		var byte_idx: int = 0

		for y: int in range(n):
			var ym: int = ((y - 1) & mask) * n
			var yp: int = ((y + 1) & mask) * n
			var y0: int = y * n

			for x: int in range(n):
				var xm: int = (x - 1) & mask
				var xp: int = (x + 1) & mask
				var idx: int = z0 + y0 + x

				var gax: float = (field_a[z0 + y0 + xp] - field_a[z0 + y0 + xm]) * inv_two_dx
				var gay: float = (field_a[z0 + yp + x] - field_a[z0 + ym + x]) * inv_two_dx
				var gaz: float = (field_a[zp + y0 + x] - field_a[zm + y0 + x]) * inv_two_dx

				var gbx: float = (field_b[z0 + y0 + xp] - field_b[z0 + y0 + xm]) * inv_two_dx
				var gby: float = (field_b[z0 + yp + x] - field_b[z0 + ym + x]) * inv_two_dx
				var gbz: float = (field_b[zp + y0 + x] - field_b[zm + y0 + x]) * inv_two_dx

				var cx: float = gay * gbz - gaz * gby
				var cy: float = gaz * gbx - gax * gbz
				var cz: float = gax * gby - gay * gbx

				var fbm: float = oct0[idx] * 0.55 + oct1[idx] * 0.2475 + oct2[idx] * 0.111375

				slice_bytes[byte_idx] = clampi(
					int(roundf((cx * inv_curl_range + 0.5) * 255.0)), 0, 255
				)
				slice_bytes[byte_idx + 1] = clampi(
					int(roundf((cy * inv_curl_range + 0.5) * 255.0)), 0, 255
				)
				slice_bytes[byte_idx + 2] = clampi(
					int(roundf((cz * inv_curl_range + 0.5) * 255.0)), 0, 255
				)
				slice_bytes[byte_idx + 3] = clampi(int(roundf(fbm * 255.0)), 0, 255)
				byte_idx += 4

		slices[z] = Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, slice_bytes)

	return slices


## Samples a periodic trilinear smoothstep 3D value-noise lattice of [param period] onto an
## [param grid_size]^3 grid with zero boundary seams.
static func _sample_periodic_field(
	grid_size: int, period: int, seed_offset: Vector3
) -> PackedFloat32Array:
	var p2: int = period * period
	var lattice: PackedFloat32Array = PackedFloat32Array()
	lattice.resize(p2 * period)
	for lz: int in range(period):
		for ly: int in range(period):
			var row_base: int = lz * p2 + ly * period
			for lx: int in range(period):
				lattice[row_base + lx] = _periodic_hash31(lx, ly, lz, seed_offset)

	var idx0: PackedInt32Array = PackedInt32Array()
	var idx1: PackedInt32Array = PackedInt32Array()
	var frac: PackedFloat32Array = PackedFloat32Array()
	idx0.resize(grid_size)
	idx1.resize(grid_size)
	frac.resize(grid_size)

	var step_scale: float = float(period) / float(grid_size)
	for i: int in range(grid_size):
		var pos: float = float(i) * step_scale
		var i0: int = int(floorf(pos)) % period
		var f: float = pos - floorf(pos)
		idx0[i] = i0
		idx1[i] = (i0 + 1) % period
		frac[i] = f * f * (3.0 - 2.0 * f)

	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(grid_size * grid_size * grid_size)
	var out_idx: int = 0
	for z: int in range(grid_size):
		var z0_off: int = idx0[z] * p2
		var z1_off: int = idx1[z] * p2
		var fz: float = frac[z]
		for y: int in range(grid_size):
			var y0_off: int = idx0[y] * period
			var y1_off: int = idx1[y] * period
			var fy: float = frac[y]
			var zy00: int = z0_off + y0_off
			var zy10: int = z0_off + y1_off
			var zy01: int = z1_off + y0_off
			var zy11: int = z1_off + y1_off
			for x: int in range(grid_size):
				var x0: int = idx0[x]
				var x1: int = idx1[x]
				var fx: float = frac[x]
				var nx00: float = lerpf(lattice[zy00 + x0], lattice[zy00 + x1], fx)
				var nx10: float = lerpf(lattice[zy10 + x0], lattice[zy10 + x1], fx)
				var nx01: float = lerpf(lattice[zy01 + x0], lattice[zy01 + x1], fx)
				var nx11: float = lerpf(lattice[zy11 + x0], lattice[zy11 + x1], fx)
				var nxy0: float = lerpf(nx00, nx10, fy)
				var nxy1: float = lerpf(nx01, nx11, fy)
				out[out_idx] = lerpf(nxy0, nxy1, fz)
				out_idx += 1
	return out


## Deterministic 3D lattice hash returning a value in [0.0, 1.0).
static func _periodic_hash31(ix: int, iy: int, iz: int, seed_offset: Vector3) -> float:
	var px: float = fposmod((float(ix) + seed_offset.x) * 443.897, 1.0)
	var py: float = fposmod((float(iy) + seed_offset.y) * 441.423, 1.0)
	var pz: float = fposmod((float(iz) + seed_offset.z) * 437.195, 1.0)
	var d: float = px * (py + 19.19) + py * (pz + 19.19) + pz * (px + 19.19)
	px += d
	py += d
	pz += d
	return fposmod((px + py) * pz, 1.0)
