## Unit tests for [SmokeGrenadeCloud] SDF early-exit shader ordering, tight [FogVolume]
## bounds fitting, detonation-origin anchoring, and [SmokeManager] active cloud cap.
class_name TestSmokeGrenadeCloudOptimization
extends GutTest

## Packed scene for [SmokeGrenadeCloud].
const SMOKE_CLOUD_SCENE: PackedScene = preload(
	"res://weapons/smoke_grenade/smoke_grenade_cloud.tscn"
)

## Path to the volumetric smoke cloud shader source.
const SMOKE_SHADER_PATH: String = "res://weapons/smoke_grenade/smoke_grenade_cloud.gdshader"

## Legacy fixed FogVolume dimensions prior to tight lobe-fitted bounds.
const LEGACY_FIXED_SIZE: Vector3 = Vector3(11.0, 7.26, 11.0)

## Saved SmokeManager cloud cap restored after each test.
var _saved_max_active_clouds: int = 4


## Saves SmokeManager configuration and clears any leftover clouds before each test.
func before_each() -> void:
	var smoke_mgr: Node = get_tree().root.get_node_or_null("SmokeManager")
	if is_instance_valid(smoke_mgr):
		var raw_cap: Variant = smoke_mgr.get(&"max_active_clouds")
		if raw_cap is int:
			_saved_max_active_clouds = raw_cap
		if smoke_mgr.has_method(&"clear_all"):
			smoke_mgr.call(&"clear_all")


## Restores SmokeManager configuration and cleans up clouds after each test.
func after_each() -> void:
	var smoke_mgr: Node = get_tree().root.get_node_or_null("SmokeManager")
	if is_instance_valid(smoke_mgr):
		smoke_mgr.set(&"max_active_clouds", _saved_max_active_clouds)
		if smoke_mgr.has_method(&"clear_all"):
			smoke_mgr.call(&"clear_all")


## Verifies shader rejects empty froxels before sample_curl/fbm3 and skips core billow fbm3.
func test_shader_early_exit_order_and_uniform_contract() -> void:
	var shader: Shader = load(SMOKE_SHADER_PATH) as Shader
	assert_not_null(shader, "Smoke grenade shader must load cleanly.")
	if shader == null:
		return

	var code: String = shader.code
	assert_eq(shader.get_mode(), Shader.MODE_FOG, "Shader must remain MODE_FOG.")

	# Verify existing uniform contract is preserved.
	var expected_uniforms: Array[String] = [
		"uniform vec4 smoke_albedo",
		"uniform vec4 emission_color",
		"uniform float base_density",
		"uniform float clump_scale",
		"uniform float clump_contrast",
		"uniform float wave_speed",
		"uniform float curl_advection_strength",
		"uniform float expansion_progress",
		"uniform float dissipation_alpha",
		"uniform vec4 lobe_spheres[10]",
		"uniform int active_ray_count",
		"uniform vec4 ray_starts[8]",
		"uniform vec4 ray_ends[8]",
		"uniform int active_actor_count",
		"uniform vec4 actor_positions[8]",
		"uniform vec4 actor_velocities[8]",
	]
	for uniform_decl: String in expected_uniforms:
		assert_true(
			code.find(uniform_decl) != -1,
			"Expected shader uniform declaration missing: %s" % uniform_decl
		)

	var fog_idx: int = code.find("void fog()")
	assert_gt(fog_idx, -1, "Shader must define void fog().")
	var fog_body: String = code.substr(fog_idx)

	var idx_dissip: int = fog_body.find("dissipation_alpha > 0.001")
	var idx_bounds: int = fog_body.find("bounds_mask > 0.001")
	var idx_sdf_loop: int = fog_body.find("lobe_spheres[i].w * expand")
	var idx_sdf_exit: int = fog_body.find("sdf_dist < 0.35 + 0.425 * expand")
	var idx_curl: int = fog_body.find("sample_curl(")
	var idx_core_guard: int = fog_body.find("sdf_dist > -0.35 - 0.35 * expand")
	var idx_billow_fbm: int = fog_body.find("fbm3(advected_pos")
	var idx_clumps_fbm: int = fog_body.find("fbm3(sample_uvw)")

	assert_gt(idx_dissip, -1, "Missing dissipation_alpha early-exit check.")
	assert_gt(idx_bounds, -1, "Missing bounds_mask early-exit check.")
	assert_gt(idx_sdf_loop, -1, "Missing 10-lobe SDF loop.")
	assert_gt(idx_sdf_exit, -1, "Missing SDF outer early-exit check.")
	assert_gt(idx_curl, -1, "Missing sample_curl call.")
	assert_gt(idx_core_guard, -1, "Missing core plume_shell bypass guard.")
	assert_gt(idx_billow_fbm, -1, "Missing billow_disp fbm3 call.")
	assert_gt(idx_clumps_fbm, -1, "Missing raw_clumps fbm3 call.")

	assert_lt(idx_dissip, idx_sdf_loop, "dissipation_alpha guard must precede SDF loop.")
	assert_lt(idx_bounds, idx_sdf_loop, "bounds_mask guard must precede SDF loop.")
	assert_lt(idx_sdf_loop, idx_sdf_exit, "SDF loop must precede SDF outer exit check.")
	assert_lt(idx_sdf_exit, idx_curl, "SDF outer exit must precede sample_curl.")
	assert_lt(idx_curl, idx_core_guard, "sample_curl must precede core billow guard.")
	assert_lt(idx_core_guard, idx_billow_fbm, "Core guard must gate billow_disp fbm3.")
	assert_lt(idx_billow_fbm, idx_clumps_fbm, "billow_disp fbm3 must precede raw_clumps fbm3.")


## Verifies smoke shader samples the 3D LUT with linear repeat filtering and zero hash31 calls.
func test_shader_uses_3d_lut_without_procedural_noise_calls() -> void:
	var shader: Shader = load(SMOKE_SHADER_PATH) as Shader
	assert_not_null(shader, "Smoke grenade shader must load cleanly.")
	if shader == null:
		return

	var code: String = shader.code
	assert_true(
		code.find("uniform sampler3D noise_lut : filter_linear, repeat_enable;") != -1,
		"Shader must declare tileable linear-filtered sampler3D noise_lut uniform."
	)
	assert_true(
		code.find("texture(noise_lut,") != -1, "Shader must sample noise_lut via texture()."
	)
	assert_eq(
		code.find("volumetric_fbm3("), -1, "Shader must not call procedural volumetric_fbm3()."
	)
	assert_eq(
		code.find("volumetric_sample_curl("),
		-1,
		"Shader must not call procedural volumetric_sample_curl()."
	)
	assert_eq(code.find("value_noise("), -1, "Shader must not call procedural value_noise().")
	assert_eq(code.find("hash31("), -1, "Shader must not call procedural hash31().")

	var found_lut_uniform: bool = false
	for entry_raw: Variant in shader.get_shader_uniform_list():
		if entry_raw is Dictionary:
			var entry: Dictionary = entry_raw
			if str(entry.get("name", "")) == "noise_lut":
				found_lut_uniform = true
				break
	assert_true(found_lut_uniform, "Compiled shader uniform list must expose noise_lut.")


## Verifies shared 32x32x32 RGBA8 LUT is cached once per process and bound on _ready().
func test_shared_noise_lut_caching_format_and_binding() -> void:
	var lut_a: ImageTexture3D = SmokeGrenadeCloud.get_shared_noise_lut()
	var lut_b: ImageTexture3D = SmokeGrenadeCloud.get_shared_noise_lut()
	assert_not_null(lut_a, "Shared 3D noise LUT must be created.")
	assert_same(lut_a, lut_b, "Shared 3D noise LUT must be cached and reused.")
	if lut_a == null:
		return

	assert_eq(lut_a.get_width(), 32, "LUT width must be 32.")
	assert_eq(lut_a.get_height(), 32, "LUT height must be 32.")
	assert_eq(lut_a.get_depth(), 32, "LUT depth must be 32.")
	assert_eq(lut_a.get_format(), Image.FORMAT_RGBA8, "LUT format must be RGBA8.")
	assert_false(lut_a.has_mipmaps(), "LUT must not allocate mipmaps (<= 128 KiB VRAM).")

	var slices: Array[Image] = SmokeGrenadeCloud._build_noise_lut_slices()
	assert_eq(slices.size(), 32, "LUT must contain 32 depth slices.")
	if slices.size() == 32:
		var min_a: float = 1.0
		var max_a: float = 0.0
		var min_r: float = 1.0
		var max_r: float = 0.0
		for z: int in range(0, 32, 4):
			var img: Image = slices[z]
			assert_eq(img.get_width(), 32)
			assert_eq(img.get_height(), 32)
			assert_eq(img.get_format(), Image.FORMAT_RGBA8)
			for y: int in range(0, 32, 4):
				for x: int in range(0, 32, 4):
					var px: Color = img.get_pixel(x, y)
					min_a = minf(min_a, px.a)
					max_a = maxf(max_a, px.a)
					min_r = minf(min_r, px.r)
					max_r = maxf(max_r, px.r)
		assert_gt(max_a - min_a, 0.15, "LUT alpha FBM channel must have non-trivial variation.")
		assert_lte(max_a, 0.92, "LUT alpha FBM channel must stay within shader early-exit ceiling.")
		assert_gt(max_r - min_r, 0.15, "LUT RGB curl channels must have non-trivial variation.")

	var cloud_1: SmokeGrenadeCloud = SMOKE_CLOUD_SCENE.instantiate() as SmokeGrenadeCloud
	var cloud_2: SmokeGrenadeCloud = SMOKE_CLOUD_SCENE.instantiate() as SmokeGrenadeCloud
	assert_not_null(cloud_1)
	assert_not_null(cloud_2)
	add_child_autofree(cloud_1)
	add_child_autofree(cloud_2)

	var bound_1: Variant = cloud_1._shader_mat.get_shader_parameter(
		SmokeGrenadeCloud.PARAM_NOISE_LUT
	)
	var bound_2: Variant = cloud_2._shader_mat.get_shader_parameter(
		SmokeGrenadeCloud.PARAM_NOISE_LUT
	)
	assert_same(bound_1, lut_a, "Cloud 1 must bind the shared 3D noise LUT.")
	assert_same(bound_2, lut_a, "Cloud 2 must share the exact same 3D noise LUT instance.")


## Verifies corner-compressed lobes shrink FogVolume below legacy bounds and grow without clipping.
func test_corner_compressed_bounds_and_smooth_expansion_growth() -> void:
	var room_origin: Vector3 = Vector3(120.0, 0.0, 120.0)
	_spawn_solid_wall(room_origin + Vector3(1.1, 1.5, 0.0), Vector3(0.2, 4.0, 6.0))
	_spawn_solid_wall(room_origin + Vector3(-1.1, 1.5, 0.0), Vector3(0.2, 4.0, 6.0))
	_spawn_solid_wall(room_origin + Vector3(0.0, 1.5, 1.1), Vector3(6.0, 4.0, 0.2))
	_spawn_solid_wall(room_origin + Vector3(0.0, 1.5, -1.1), Vector3(6.0, 4.0, 0.2))
	_spawn_solid_wall(room_origin + Vector3(0.0, 2.2, 0.0), Vector3(6.0, 0.2, 6.0))
	await get_tree().physics_frame
	await get_tree().physics_frame

	var cloud: SmokeGrenadeCloud = SMOKE_CLOUD_SCENE.instantiate() as SmokeGrenadeCloud
	assert_not_null(cloud)
	cloud.transform = Transform3D(Basis.IDENTITY, room_origin)
	add_child_autofree(cloud)

	var legacy_volume: float = LEGACY_FIXED_SIZE.x * LEGACY_FIXED_SIZE.y * LEGACY_FIXED_SIZE.z
	var initial_size: Vector3 = cloud.size
	assert_lt(initial_size.x, LEGACY_FIXED_SIZE.x, "Initial X size must shrink below 11.0m.")
	assert_lt(initial_size.y, LEGACY_FIXED_SIZE.y, "Initial Y size must shrink below 7.26m.")
	assert_lt(initial_size.z, LEGACY_FIXED_SIZE.z, "Initial Z size must shrink below 11.0m.")
	_assert_lobes_unclipped(cloud, 0.05)

	cloud._set_expansion_progress(0.5)
	var mid_size: Vector3 = cloud.size
	assert_gt(mid_size.x, initial_size.x, "X size must grow smoothly at 0.5 expansion.")
	assert_gt(mid_size.y, initial_size.y, "Y size must grow smoothly at 0.5 expansion.")
	assert_gt(mid_size.z, initial_size.z, "Z size must grow smoothly at 0.5 expansion.")
	_assert_lobes_unclipped(cloud, 0.5)

	cloud._set_expansion_progress(1.0)
	var full_size: Vector3 = cloud.size
	assert_gt(full_size.x, mid_size.x, "X size must grow smoothly at 1.0 expansion.")
	assert_gt(full_size.y, mid_size.y, "Y size must grow smoothly at 1.0 expansion.")
	assert_gt(full_size.z, mid_size.z, "Z size must grow smoothly at 1.0 expansion.")
	assert_lt(full_size.x, LEGACY_FIXED_SIZE.x, "Corner-compressed X size must stay under 11.0m.")
	assert_lt(full_size.z, LEGACY_FIXED_SIZE.z, "Corner-compressed Z size must stay under 11.0m.")

	var full_volume: float = full_size.x * full_size.y * full_size.z
	assert_lt(full_volume, legacy_volume, "Corner-compressed volume must stay below 878.46 m^3.")
	_assert_lobes_unclipped(cloud, 1.0)

	# Verify detonation origin anchoring remains independent of centered FogVolume position.
	assert_almost_eq(
		cloud.get_detonation_origin().distance_to(room_origin),
		0.0,
		0.001,
		"Detonation origin must remain anchored to spawn position."
	)
	assert_true(
		cloud.is_line_of_sight_obscured(
			room_origin + Vector3(-2.0, 0.0, 0.0), room_origin + Vector3(2.0, 0.0, 0.0)
		),
		"LoS ray through detonation origin must be obscured."
	)
	assert_true(
		cloud.intersects_world_aabb(AABB(room_origin - Vector3.ONE, Vector3.ONE * 2.0)),
		"World AABB must contain detonation origin."
	)


## Verifies SmokeManager enforces active cloud cap by fast-dissipating the oldest active clouds.
func test_smoke_manager_enforces_active_cloud_cap() -> void:
	var smoke_mgr: Node = get_tree().root.get_node_or_null("SmokeManager")
	assert_not_null(smoke_mgr, "SmokeManager autoload must be present.")
	if not is_instance_valid(smoke_mgr):
		return

	assert_eq(
		int(smoke_mgr.get(&"DEFAULT_MAX_ACTIVE_CLOUDS")), 4, "Default active cloud cap must be 4."
	)
	smoke_mgr.set(&"max_active_clouds", 3)

	var clouds: Array[SmokeGrenadeCloud] = []
	for i: int in range(5):
		var cloud: SmokeGrenadeCloud = SMOKE_CLOUD_SCENE.instantiate() as SmokeGrenadeCloud
		assert_not_null(cloud)
		cloud.transform = Transform3D(Basis.IDENTITY, Vector3(float(i) * 15.0, 0.0, 0.0))
		add_child_autofree(cloud)
		clouds.append(cloud)

	assert_eq(
		int(smoke_mgr.call(&"get_active_cloud_count")),
		3,
		"Active non-dissipating cloud count must stay within configured cap of 3."
	)
	assert_true(clouds[0].is_fast_dissipating(), "Oldest cloud (0) must fast-dissipate.")
	assert_true(clouds[1].is_fast_dissipating(), "Second oldest cloud (1) must fast-dissipate.")
	assert_false(clouds[2].is_fast_dissipating(), "Cloud 2 must remain active.")
	assert_false(clouds[3].is_fast_dissipating(), "Cloud 3 must remain active.")
	assert_false(clouds[4].is_fast_dissipating(), "Newest cloud (4) must remain active.")


## Spawns a static solid-world box collider for wall-compression tests.
func _spawn_solid_wall(wall_pos: Vector3, wall_size: Vector3) -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	body.collision_layer = CollisionLayers.MASK_SOLID_WORLD
	body.collision_mask = 0
	var shape_node: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = wall_size
	shape_node.shape = box
	body.add_child(shape_node)
	body.transform = Transform3D(Basis.IDENTITY, wall_pos)
	add_child_autofree(body)
	return body


## Asserts every lobe's outer billow shell lies inside [0.08, 0.92] UVW so box_fade never clips.
func _assert_lobes_unclipped(cloud: SmokeGrenadeCloud, expand_val: float) -> void:
	var expand: float = maxf(expand_val, 0.05)
	var shell_margin: float = 0.35 + 0.425 * expand
	var smin_pad: float = (
		SmokeGrenadeCloud.SMIN_PAD_FACTOR * SmokeGrenadeCloud.SMIN_K_FACTOR * expand
	)
	var xz_pad: float = shell_margin + smin_pad
	var y_pad: float = xz_pad * SmokeGrenadeCloud.INV_VERTICAL_FLATTEN

	var box_min: Vector3 = cloud.global_position - cloud.size * 0.5
	var box_size: Vector3 = cloud.size
	var eps: float = 0.001

	for i: int in range(SmokeGrenadeCloud.LOBE_COUNT):
		var sphere: Vector4 = cloud._lobe_spheres[i]
		var lobe_r: float = sphere.w * expand
		if lobe_r <= 0.01:
			continue
		var rxz: float = lobe_r + xz_pad
		var ry: float = lobe_r * SmokeGrenadeCloud.INV_VERTICAL_FLATTEN + y_pad
		var lobe_min: Vector3 = Vector3(sphere.x - rxz, sphere.y - ry, sphere.z - rxz)
		var lobe_max: Vector3 = Vector3(sphere.x + rxz, sphere.y + ry, sphere.z + rxz)
		var uvw_min: Vector3 = (lobe_min - box_min) / box_size
		var uvw_max: Vector3 = (lobe_max - box_min) / box_size

		assert_gte(uvw_min.x, 0.08 - eps, "Lobe %d min X must not clip box_fade." % i)
		assert_gte(uvw_min.y, 0.08 - eps, "Lobe %d min Y must not clip box_fade." % i)
		assert_gte(uvw_min.z, 0.08 - eps, "Lobe %d min Z must not clip box_fade." % i)
		assert_lte(uvw_max.x, 0.92 + eps, "Lobe %d max X must not clip box_fade." % i)
		assert_lte(uvw_max.y, 0.92 + eps, "Lobe %d max Y must not clip box_fade." % i)
		assert_lte(uvw_max.z, 0.92 + eps, "Lobe %d max Z must not clip box_fade." % i)
