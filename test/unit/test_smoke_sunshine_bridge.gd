## Unit tests verifying the [SmokeManager] <-> [SunshineCloudsDriverGD] occlusion bridge,
## active volumetric smoke tracking, unconditional sky affect, and distinct smoke materials.
class_name TestSmokeSunshineBridge
extends GutTest

## Packed scene for [SmokeGrenadeCloud].
const SMOKE_CLOUD_SCENE: PackedScene = preload(
	"res://weapons/smoke_grenade/smoke_grenade_cloud.tscn"
)

## Packed scene for [DynamicFogZone].
const DYNAMIC_FOG_SCENE: PackedScene = preload("res://environment/DynamicFog/dynamic_fog_zone.tscn")


## Lightweight mock overriding RD compute lifecycle methods for headless unit testing.
class MockSunshineClouds:
	extends SunshineCloudsGD

	func initialize_compute() -> void:
		pass

	func clear_compute() -> void:
		pass


var _driver: SunshineCloudsDriverGD = null
var _mock_clouds: MockSunshineClouds = null


## Creates a fresh SunshineClouds driver and resets SmokeManager before each test.
func before_each() -> void:
	var smoke_mgr: Node = get_tree().root.get_node_or_null("SmokeManager")
	if is_instance_valid(smoke_mgr) and smoke_mgr.has_method(&"clear_all"):
		smoke_mgr.call(&"clear_all")

	_mock_clouds = MockSunshineClouds.new()
	_driver = SunshineCloudsDriverGD.new()
	_driver.clouds_resource = _mock_clouds
	add_child_autofree(_driver)


## Cleans up any registered smoke clouds or zones after each test.
func after_each() -> void:
	var smoke_mgr: Node = get_tree().root.get_node_or_null("SmokeManager")
	if is_instance_valid(smoke_mgr) and smoke_mgr.has_method(&"clear_all"):
		smoke_mgr.call(&"clear_all")


## Verifies SmokeManager pushes active cloud lobe spheres to driver.set_smoke_occluders()
## and updates/clears them on expansion, dissipation, and unregister.
func test_smoke_manager_pushes_occluders_to_sunshine_driver() -> void:
	var smoke_mgr: Node = get_tree().root.get_node_or_null("SmokeManager")
	assert_not_null(smoke_mgr, "SmokeManager autoload must be present.")
	if not is_instance_valid(smoke_mgr):
		return

	var cloud: SmokeGrenadeCloud = SMOKE_CLOUD_SCENE.instantiate() as SmokeGrenadeCloud
	assert_not_null(cloud)
	cloud.transform = Transform3D(Basis.IDENTITY, Vector3(4.0, 1.0, -6.0))
	add_child_autofree(cloud)

	var initial_count: int = _mock_clouds.point_effector_data.size()
	assert_gt(initial_count, 0, "Registering a smoke cloud must push occluder data to driver.")
	assert_eq(initial_count % 2, 0, "Occluder data must be paired (pos/radius, power) Vector4s.")
	assert_lt(
		_mock_clouds.point_effector_data[1].x,
		0.0,
		"Smoke occluder power must be negative for sampleSmokeExtinction."
	)

	cloud._set_expansion_progress(1.0)
	var expanded_power: float = _mock_clouds.point_effector_data[1].x
	assert_almost_eq(
		expanded_power,
		-4.5,
		0.05,
		"Fully expanded smoke cloud must sync full negative occluder power."
	)

	cloud._set_dissipation_alpha(0.0)
	assert_eq(
		_mock_clouds.point_effector_data.size(),
		0,
		"Fully dissipated smoke cloud must clear occluder data."
	)


## Verifies SunshineCloudsDriverGD.retrieve_texture_data() preserves smoke occluders alongside
## tracked effectors and enforces the 64-effector UBO cap.
func test_retrieve_texture_data_preserves_smoke_occluders() -> void:
	var tracked_effector: SunshineCloudsEffector = SunshineCloudsEffector.new()
	tracked_effector.Radius = 250.0
	tracked_effector.Power = 2.0
	tracked_effector.position = Vector3(10.0, 2000.0, 10.0)
	add_child_autofree(tracked_effector)
	_driver.tracked_point_effectors = [tracked_effector]

	var smoke_data: Array[Vector4] = [
		Vector4(1.0, 2.0, 3.0, 2.5),
		Vector4(-4.5, 0.0, 0.0, 0.0),
		Vector4(4.0, 2.0, 3.0, 2.0),
		Vector4(-3.0, 0.0, 0.0, 0.0),
	]
	_driver.set_smoke_occluders(smoke_data)
	_driver.retrieve_texture_data()

	assert_eq(
		_mock_clouds.point_effector_data.size(),
		6,
		"retrieve_texture_data() must merge 1 tracked effector + 2 smoke occluders (6 Vector4s)."
	)
	assert_almost_eq(_mock_clouds.point_effector_data[1].x, 2.0, 0.001)
	assert_almost_eq(_mock_clouds.point_effector_data[3].x, -4.5, 0.001)
	assert_almost_eq(_mock_clouds.point_effector_data[5].x, -3.0, 0.001)

	# Verify 64-effector cap (128 Vector4s) is enforced when overfilled.
	var oversized: Array[Vector4] = []
	for i: int in range(70):
		oversized.append(Vector4(float(i), 0.0, 0.0, 2.0))
		oversized.append(Vector4(-4.5, 0.0, 0.0, 0.0))
	_driver.set_smoke_occluders(oversized)
	_driver.retrieve_texture_data()
	assert_eq(
		_mock_clouds.point_effector_data.size(),
		SunshineCloudsDriverGD.MAX_EFFECTOR_SLOTS * 2,
		"Merged effector array must stay capped at MAX_EFFECTOR_SLOTS * 2."
	)


## Verifies SmokeManager.has_active_volumetric_smoke() accurately reflects clouds and zones.
func test_has_active_volumetric_smoke_tracks_clouds_and_zones() -> void:
	var smoke_mgr: Node = get_tree().root.get_node_or_null("SmokeManager")
	assert_not_null(smoke_mgr)
	if not is_instance_valid(smoke_mgr):
		return

	assert_false(
		bool(smoke_mgr.call(&"has_active_volumetric_smoke")),
		"Should be false when no clouds or zones are registered."
	)

	var cloud: SmokeGrenadeCloud = SMOKE_CLOUD_SCENE.instantiate() as SmokeGrenadeCloud
	add_child_autofree(cloud)
	assert_true(
		bool(smoke_mgr.call(&"has_active_volumetric_smoke")),
		"Should be true while a visible SmokeGrenadeCloud is registered."
	)

	smoke_mgr.call(&"unregister_cloud", cloud)
	assert_false(
		bool(smoke_mgr.call(&"has_active_volumetric_smoke")),
		"Should return to false after cloud unregisters."
	)

	var zone: DynamicFogZone = DYNAMIC_FOG_SCENE.instantiate() as DynamicFogZone
	add_child_autofree(zone)
	assert_true(
		bool(smoke_mgr.call(&"has_active_volumetric_smoke")),
		"Should be true while a visible DynamicFogZone is registered."
	)

	smoke_mgr.call(&"unregister_zone", zone)
	assert_false(
		bool(smoke_mgr.call(&"has_active_volumetric_smoke")),
		"Should return to false after zone unregisters."
	)


## Verifies multiple SmokeGrenadeCloud instances always receive distinct ShaderMaterial instances.
func test_smoke_clouds_receive_distinct_shader_materials() -> void:
	var mats: Array[ShaderMaterial] = []
	for i: int in range(10):
		var cloud: SmokeGrenadeCloud = SMOKE_CLOUD_SCENE.instantiate() as SmokeGrenadeCloud
		cloud.transform = Transform3D(Basis.IDENTITY, Vector3(float(i) * 12.0, 0.0, 0.0))
		add_child_autofree(cloud)
		var mat: ShaderMaterial = cloud.material as ShaderMaterial
		assert_not_null(mat, "Cloud %d must have a valid ShaderMaterial." % i)
		for prev_mat: ShaderMaterial in mats:
			assert_ne(
				mat,
				prev_mat,
				"Cloud %d must not share a ShaderMaterial instance with another cloud." % i
			)
		mats.append(mat)


## Verifies _ensure_sky_affect_for_local_fog enforces sky_affect = 1.0 even on non-zero density env.
func test_ensure_sky_affect_enforced_for_nonzero_density_environment() -> void:
	var smoke_mgr: Node = get_tree().root.get_node_or_null("SmokeManager")
	assert_not_null(smoke_mgr)
	if not is_instance_valid(smoke_mgr):
		return

	var world_env: WorldEnvironment = WorldEnvironment.new()
	var env: Environment = Environment.new()
	env.volumetric_fog_enabled = false
	env.volumetric_fog_density = 0.008
	env.volumetric_fog_sky_affect = 0.25
	world_env.environment = env
	add_child_autofree(world_env)

	var cloud: SmokeGrenadeCloud = SMOKE_CLOUD_SCENE.instantiate() as SmokeGrenadeCloud
	add_child_autofree(cloud)

	assert_true(env.volumetric_fog_enabled, "SmokeManager must enable volumetric fog.")
	assert_almost_eq(
		env.volumetric_fog_sky_affect,
		1.0,
		0.001,
		"SmokeManager must enforce volumetric_fog_sky_affect = 1.0 even when density > 0."
	)
