## Headless unit tests for [MannequinRagdoll] 17-bone setup, damage relay, and reset.
class_name TestMannequinRagdollHeadless
extends GutTest

## Active headless [MannequinRagdoll] instance under test.
var _ragdoll: MannequinRagdoll = null


## Builds a fresh headless [MannequinRagdoll] before each test.
func before_each() -> void:
	_ragdoll = HeadlessGameplayFixtures.build_mannequin_ragdoll()
	add_child_autofree(_ragdoll)


## Clears signal watchers and fixture references after each test.
func after_each() -> void:
	clear_signal_watcher()
	_ragdoll = null


## Verifies event-driven tick gating, damageable group, and 17 physical bone layers.
func test_setup_invariants_and_physical_bone_layers() -> void:
	assert_false(_ragdoll.is_processing(), "Process must stay disabled in _ready().")
	assert_false(_ragdoll.is_physics_processing(), "Physics process must stay disabled.")
	assert_false(_ragdoll.is_ragdoll_active, "Mannequin must start standing in A-pose.")
	assert_true(_ragdoll.is_in_group(MannequinRagdoll.GROUP_DAMAGEABLE))

	var skel: Skeleton3D = _ragdoll.get_skeleton()
	assert_not_null(skel, "Skeleton3D must be present.")
	assert_eq(skel.get_bone_count(), 17, "Mannequin armature must have 17 bones.")
	assert_eq(_ragdoll.get_physical_bone_count(), 17, "Simulator must build 17 PhysicalBone3Ds.")

	var chest_bone: PhysicalBone3D = _ragdoll.get_physical_bone(MannequinRagdoll.BONE_CHEST)
	assert_not_null(chest_bone, "Chest PhysicalBone3D must exist.")
	assert_eq(chest_bone.collision_layer, CollisionLayers.MASK_INTERACTIVE)
	assert_eq(chest_bone.collision_mask, MannequinRagdoll.DEFAULT_RAGDOLL_MASK)


## Verifies take_damage relays to [HealthComponent], activates ragdoll, and reset restores pose.
func test_damage_activation_and_reset() -> void:
	watch_signals(_ragdoll)
	_ragdoll.take_damage(30.0, Vector3(0.0, 1.4, 0.0), Vector3.BACK)
	assert_eq(_ragdoll.health_component.current_health, 70, "Damage must forward to health.")

	var attempts: int = 0
	while not _ragdoll.is_ragdoll_active and attempts < 15:
		await get_tree().physics_frame
		attempts += 1

	assert_true(_ragdoll.is_ragdoll_active, "Ragdoll simulation must activate after damage.")
	assert_signal_emitted(_ragdoll, "ragdoll_activated")

	_ragdoll.reset_ragdoll()
	await get_tree().process_frame
	await get_tree().physics_frame
	assert_false(_ragdoll.is_ragdoll_active, "reset_ragdoll must return to standing A-pose.")
