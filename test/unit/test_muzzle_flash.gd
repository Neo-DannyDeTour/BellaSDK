## Unit tests for [MuzzleFlash] scenes, Volumetric Render Layer 10, and weapon wiring.
extends GutTest

const REVOLVER_SCENE_PATH: String = "res://assets/weapons/revolver.tscn"
const SHOTGUN_SCENE_PATH: String = "res://assets/weapons/shotgun.tscn"


## Loads a real weapon scene if present locally; returns null when excluded or stubbed.
func _try_instantiate_weapon(scene_path: String) -> Node3D:
	if not ResourceLoader.exists(scene_path):
		return null
	var packed: PackedScene = load(scene_path) as PackedScene
	if packed == null:
		return null
	var inst: Node = packed.instantiate()
	if not (inst is Node3D) or not inst.has_method(&"shoot"):
		if is_instance_valid(inst):
			inst.free()
		return null
	return inst as Node3D


## Builds a lightweight programmatic [MuzzleFlash] node hierarchy matching weapon presets.
func _build_programmatic_muzzle_flash(
	duration: float, energy: float, light_range_m: float, spark_count: int, smoke_count: int
) -> MuzzleFlash:
	var flash: MuzzleFlash = MuzzleFlash.new()
	flash.flash_duration = duration
	flash.light_energy_peak = energy
	flash.light_range = light_range_m

	var rig: Node3D = Node3D.new()
	rig.name = "FlashRig"
	for quad_name: String in ["FrontStar", "SideJetA", "SideJetB"]:
		var quad: MeshInstance3D = MeshInstance3D.new()
		quad.name = quad_name
		quad.mesh = QuadMesh.new()
		rig.add_child(quad)
	flash.add_child(rig)

	var light: OmniLight3D = OmniLight3D.new()
	light.name = "FlashLight"
	flash.add_child(light)

	var sparks: GPUParticles3D = GPUParticles3D.new()
	sparks.name = "PowderSparks"
	sparks.amount = spark_count
	flash.add_child(sparks)

	var smoke: GPUParticles3D = GPUParticles3D.new()
	smoke.name = "BarrelSmoke"
	smoke.amount = smoke_count
	flash.add_child(smoke)

	return flash


## Verifies programmatic revolver and shotgun MuzzleFlash presets, layers, and trigger().
func test_programmatic_muzzle_flash_invariants_and_trigger() -> void:
	var rev_flash: MuzzleFlash = _build_programmatic_muzzle_flash(0.048, 4.8, 5.5, 8, 3)
	add_child_autofree(rev_flash)
	_assert_muzzle_flash_invariants(rev_flash, 0.048, 4.8, 5.5, 8, 3)
	rev_flash.trigger()
	_assert_triggered_state(rev_flash)

	var sg_flash: MuzzleFlash = _build_programmatic_muzzle_flash(0.070, 8.5, 9.0, 22, 7)
	add_child_autofree(sg_flash)
	_assert_muzzle_flash_invariants(sg_flash, 0.070, 8.5, 9.0, 22, 7)
	sg_flash.trigger()
	_assert_triggered_state(sg_flash)


## Verifies Revolver mounts MuzzleFlash under MuzzlePoint with intact 5-mesh model when present.
func test_revolver_mounts_muzzle_flash_and_keeps_five_meshes() -> void:
	var rev: Node3D = _try_instantiate_weapon(REVOLVER_SCENE_PATH)
	if rev == null:
		pass_test(
			"Skipped real revolver flash mount: excluded assets/weapons/revolver.tscn absent."
		)
		return
	add_child_autofree(rev)

	var mesh_arr: Array = rev.get(&"_mesh_instances") as Array
	assert_eq(mesh_arr.size(), 5, "RevolverModel must retain exactly 5 MeshInstance3D parts.")
	var flash: MuzzleFlash = rev.get_node_or_null("MuzzlePoint/MuzzleFlash") as MuzzleFlash
	assert_not_null(flash, "Revolver must mount MuzzleFlash under MuzzlePoint.")
	assert_eq(rev.get(&"muzzle_flash"), flash, "HitscanWeapon.muzzle_flash must cache MuzzleFlash.")
	_assert_muzzle_flash_invariants(flash, 0.048, 4.8, 5.5, 8, 3)


## Verifies Shotgun mounts MuzzleFlash under MuzzlePoint with heavy blast settings when present.
func test_shotgun_mounts_muzzle_flash_and_render_layers() -> void:
	var sg: Node3D = _try_instantiate_weapon(SHOTGUN_SCENE_PATH)
	if sg == null:
		pass_test("Skipped real shotgun flash mount: excluded assets/weapons/shotgun.tscn absent.")
		return
	add_child_autofree(sg)

	var flash: MuzzleFlash = sg.get_node_or_null("MuzzlePoint/MuzzleFlash") as MuzzleFlash
	assert_not_null(flash, "Shotgun must mount MuzzleFlash under MuzzlePoint.")
	assert_eq(sg.get(&"muzzle_flash"), flash, "HitscanWeapon.muzzle_flash must cache MuzzleFlash.")
	_assert_muzzle_flash_invariants(flash, 0.070, 8.5, 9.0, 22, 7)


## Verifies firing Revolver and Shotgun triggers MuzzleFlash quads, light, and particles.
func test_firing_weapons_triggers_muzzle_flash() -> void:
	var cam: Camera3D = Camera3D.new()
	add_child_autofree(cam)

	var rev: Node3D = _try_instantiate_weapon(REVOLVER_SCENE_PATH)
	var sg: Node3D = _try_instantiate_weapon(SHOTGUN_SCENE_PATH)
	if rev == null or sg == null:
		if is_instance_valid(rev):
			rev.free()
		if is_instance_valid(sg):
			sg.free()
		pass_test("Skipped real weapon firing flash check: excluded assets/weapons scenes absent.")
		return

	add_child_autofree(rev)
	rev.set(&"is_equipped", true)
	var rev_fired: bool = bool(rev.call(&"shoot", cam))
	assert_true(rev_fired, "Equipped Revolver should fire cleanly.")
	_assert_triggered_state(rev.get(&"muzzle_flash") as MuzzleFlash)

	add_child_autofree(sg)
	sg.set(&"is_equipped", true)
	var sg_fired: bool = bool(sg.call(&"shoot", cam))
	assert_true(sg_fired, "Equipped Shotgun should fire cleanly.")
	_assert_triggered_state(sg.get(&"muzzle_flash") as MuzzleFlash)


## Verifies bare MuzzleFlash.new() remains safe without child FlashRig/FlashLight/particle nodes.
func test_bare_new_muzzle_flash_remains_safe_without_children() -> void:
	var bare_flash: MuzzleFlash = MuzzleFlash.new()
	add_child_autofree(bare_flash)
	assert_false(bare_flash.is_processing(), "Bare MuzzleFlash _process must be disabled.")
	assert_false(
		bare_flash.is_physics_processing(), "Bare MuzzleFlash _physics_process must be disabled."
	)
	bare_flash.trigger()
	assert_true(is_instance_valid(bare_flash), "Bare MuzzleFlash.trigger() must not error.")


## Checks Render Layer 10, disabled processing, hidden idle state, and particle counts.
func _assert_muzzle_flash_invariants(
	flash: MuzzleFlash,
	expected_duration: float,
	expected_energy: float,
	expected_range: float,
	expected_sparks: int,
	expected_smoke: int
) -> void:
	assert_false(flash.is_processing(), "MuzzleFlash _process must be disabled.")
	assert_false(flash.is_physics_processing(), "MuzzleFlash _physics_process must be disabled.")
	assert_almost_eq(flash.flash_duration, expected_duration, 0.001, "flash_duration mismatch.")
	assert_almost_eq(flash.light_energy_peak, expected_energy, 0.01, "light_energy_peak mismatch.")
	assert_almost_eq(flash.light_range, expected_range, 0.01, "light_range mismatch.")

	var rig: Node3D = flash.get_node_or_null("FlashRig") as Node3D
	assert_not_null(rig, "FlashRig child must exist.")
	assert_false(rig.visible, "FlashRig must start hidden.")
	assert_eq(rig.get_child_count(), 3, "FlashRig must hold 1 star + 2 crossed side jets.")
	for child: Node in rig.get_children():
		assert_true(child is MeshInstance3D, "FlashRig children must be MeshInstance3D.")
		var mesh: MeshInstance3D = child as MeshInstance3D
		assert_eq(
			mesh.layers,
			CollisionLayers.RENDER_MASK_VOLUMETRICS,
			"Flash quad must use Volumetric Render Layer 10 (512)."
		)

	var light: OmniLight3D = flash.get_node_or_null("FlashLight") as OmniLight3D
	assert_not_null(light, "FlashLight OmniLight3D must exist.")
	assert_false(light.shadow_enabled, "FlashLight must disable shadows.")
	assert_eq(light.light_energy, 0.0, "FlashLight must start zeroed.")

	var sparks: GPUParticles3D = flash.get_node_or_null("PowderSparks") as GPUParticles3D
	assert_not_null(sparks, "PowderSparks GPUParticles3D must exist.")
	assert_eq(sparks.layers, CollisionLayers.RENDER_MASK_VOLUMETRICS, "Sparks must use Layer 10.")
	assert_true(sparks.one_shot, "PowderSparks must be one_shot.")
	assert_eq(sparks.amount, expected_sparks, "PowderSparks particle amount mismatch.")

	var smoke: GPUParticles3D = flash.get_node_or_null("BarrelSmoke") as GPUParticles3D
	assert_not_null(smoke, "BarrelSmoke GPUParticles3D must exist.")
	assert_eq(smoke.layers, CollisionLayers.RENDER_MASK_VOLUMETRICS, "Smoke must use Layer 10.")
	assert_false(smoke.local_coords, "BarrelSmoke must use local_coords = false.")
	assert_true(smoke.one_shot, "BarrelSmoke must be one_shot.")
	assert_eq(smoke.amount, expected_smoke, "BarrelSmoke particle amount mismatch.")


## Checks post-trigger active state on FlashRig, FlashLight, and particle emitters.
func _assert_triggered_state(flash: MuzzleFlash) -> void:
	var rig: Node3D = flash.get_node("FlashRig") as Node3D
	var light: OmniLight3D = flash.get_node("FlashLight") as OmniLight3D
	assert_true(rig.visible, "FlashRig should become visible immediately on trigger().")
	assert_gt(light.light_energy, 0.0, "FlashLight energy should spike on trigger().")
