## Asset integration characterization tests for Wave 9 GLB-backed interactables.
class_name TestWave9Assets
extends GutTest

const BREAKABLE_CRATE_SCENE: PackedScene = preload("res://interactables/breakable_crate.tscn")
const GAS_STOVE_SCENE: PackedScene = preload("res://interactables/gas_stove.tscn")
const GAS_STOVE_SCRIPT: GDScript = preload("res://interactables/gas_stove.gd")
const MANNEQUIN_RAGDOLL_SCENE: PackedScene = preload("res://interactables/mannequin_ragdoll.tscn")


## Verifies [BreakableCrate] constants, signals, exports, and damage-to-break contract.
func test_breakable_crate_contracts() -> void:
	assert_eq(BreakableCrate.PARAM_FADE, &"fade")
	assert_eq(BreakableCrate.DEBRIS_MASS, 1.8)
	assert_eq(BreakableCrate.RADIAL_BLAST_STRENGTH, 3.5)
	assert_eq(BreakableCrate.HIT_IMPULSE_TRANSFER, 0.35)
	assert_eq(BreakableCrate.DEBRIS_LIFETIME, 6.0)
	assert_eq(BreakableCrate.DEBRIS_FADE_DURATION, 1.0)
	assert_eq(BreakableCrate.DEBRIS_TORQUE_STRENGTH, 1.5)
	assert_eq(BreakableCrate.SELF_DAMAGE_SPEED_RATIO, 1.5)
	assert_eq(BreakableCrate.PLAYER_STOMP_SPEED_THRESHOLD, -7.0)
	assert_eq(BreakableCrate.CRATE_FALL_SPEED_THRESHOLD, -6.0)
	assert_eq(BreakableCrate.FALL_DAMAGE_RATIO, 4.0)

	var crate: BreakableCrate = BREAKABLE_CRATE_SCENE.instantiate() as BreakableCrate
	assert_not_null(crate)
	add_child_autofree(crate)
	assert_has_signal(crate, &"broken")
	assert_eq(crate.max_health, 25.0)
	assert_not_null(crate.intact_mesh)
	assert_not_null(crate.intact_collision)
	assert_not_null(crate.debris_root)

	watch_signals(crate)
	crate.take_damage(100, Vector3.ZERO, Vector3.FORWARD)
	assert_signal_emitted(crate, &"broken")


## Verifies GasStove constants, physics layers, idle processing, and grime export.
func test_gas_stove_contracts() -> void:
	assert_eq(GAS_STOVE_SCRIPT.get(&"STOVE_SIZE"), Vector3(0.85, 0.78, 0.55))
	assert_eq(GAS_STOVE_SCRIPT.get(&"STOVE_MASS"), 45.0)
	assert_eq(GAS_STOVE_SCRIPT.get(&"PARAM_GRIME"), &"grime_amount")

	var stove: RigidBody3D = GAS_STOVE_SCENE.instantiate() as RigidBody3D
	assert_not_null(stove)
	add_child_autofree(stove)

	assert_almost_eq(stove.mass, 45.0, 0.01)
	assert_eq(stove.collision_layer, CollisionLayers.MASK_DEBRIS)
	assert_true(stove.can_sleep)
	assert_false(stove.is_processing())
	assert_false(stove.is_physics_processing())


## Verifies [MannequinRagdoll] constants, signals, skeleton, and physical bone queries.
func test_mannequin_ragdoll_contracts() -> void:
	assert_eq(MannequinRagdoll.GROUP_DAMAGEABLE, &"damageable")
	assert_eq(MannequinRagdoll.BONE_PELVIS, &"Pelvis")
	assert_eq(MannequinRagdoll.BONE_CHEST, &"Chest")
	assert_almost_eq(MannequinRagdoll.DEFAULT_LINEAR_DAMP, 0.45, 0.001)
	assert_almost_eq(MannequinRagdoll.DEFAULT_ANGULAR_DAMP, 2.20, 0.001)

	var ragdoll: MannequinRagdoll = MANNEQUIN_RAGDOLL_SCENE.instantiate() as MannequinRagdoll
	assert_not_null(ragdoll)
	add_child_autofree(ragdoll)

	assert_has_signal(ragdoll, &"ragdoll_activated")
	assert_not_null(ragdoll.get_skeleton())
	assert_gt(ragdoll.get_physical_bone_count(), 0)
	assert_not_null(ragdoll.get_physical_bone(MannequinRagdoll.BONE_PELVIS))
