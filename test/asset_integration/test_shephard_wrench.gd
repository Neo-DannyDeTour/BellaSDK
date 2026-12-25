## Unit tests for [ShephardWrench] melee weapon, animations, Slot 1 equip, and combat hooks.
extends GutTest

## Preloaded playable wrench scene under test.
const WRENCH_SCENE: PackedScene = preload("res://weapons/shephard_wrench/shephard_wrench.tscn")


## Verifies scene instantiation, metadata, and all 4 required GLB animations.
func test_shephard_wrench_scene_and_animations() -> void:
	var wrench: ShephardWrench = WRENCH_SCENE.instantiate() as ShephardWrench
	assert_not_null(wrench, "ShephardWrench scene should instantiate")
	add_child_autofree(wrench)

	assert_eq(wrench.weapon_tag, "shephard_wrench", "weapon_tag should match slug")
	assert_eq(wrench.default_slot, 1, "ShephardWrench should default to Slot 1")
	assert_false(wrench.is_equipped, "Standalone wrench should start unequipped as pickup")
	assert_not_null(wrench.anim_player, "Embedded GLB AnimationPlayer should exist")

	assert_true(
		wrench.anim_player.has_animation(ShephardWrench.ANIM_IDLE),
		"idle animation must exist",
	)
	assert_true(
		wrench.anim_player.has_animation(ShephardWrench.ANIM_SWING_LIGHT),
		"swing_light animation must exist",
	)
	assert_true(
		wrench.anim_player.has_animation(ShephardWrench.ANIM_SWING_HEAVY),
		"swing_heavy animation must exist",
	)
	assert_true(
		wrench.anim_player.has_animation(ShephardWrench.ANIM_HIT_IMPACT),
		"hit_impact animation must exist",
	)

	var idle_anim: Animation = wrench.anim_player.get_animation(ShephardWrench.ANIM_IDLE)
	assert_eq(
		idle_anim.loop_mode,
		Animation.LOOP_LINEAR,
		"idle animation must be configured for seamless linear looping",
	)


## Verifies viewmodel auto-equip, light/heavy swing triggers, and cooldown gating.
func test_shephard_wrench_light_and_heavy_swings() -> void:
	var holder: Node3D = Node3D.new()
	holder.name = &"WeaponHolder"
	add_child_autofree(holder)

	var cam: Camera3D = Camera3D.new()
	add_child_autofree(cam)

	var wrench: ShephardWrench = WRENCH_SCENE.instantiate() as ShephardWrench
	holder.add_child(wrench)

	assert_true(wrench.is_equipped, "Wrench mounted under WeaponHolder must auto-equip")
	assert_true(wrench.shoot(cam), "Light swing should succeed when off cooldown")
	assert_false(wrench.shoot(cam), "Immediate second light swing must be gated by cooldown")
	assert_false(
		wrench.secondary_fire(cam),
		"Heavy swing during light swing cooldown must be gated",
	)

	# Reset cooldown and verify heavy swing triggers cleanly
	wrench.set(&"_next_swing_ready_msec", 0.0)
	assert_true(wrench.secondary_fire(cam), "Heavy swing should succeed once cooldown elapses")
	assert_eq(
		wrench.anim_player.current_animation,
		String(ShephardWrench.ANIM_SWING_HEAVY),
		"Heavy swing should play swing_heavy animation",
	)
