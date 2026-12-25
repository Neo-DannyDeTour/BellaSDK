## Asset integration tests for EnemyImp GLB animation bindings.
class_name TestImpEnemyAssets
extends GutTest

const IMP_SCENE: PackedScene = preload("res://enemies/imp/imp.tscn")


## Verifies imp.tscn binds AnimationPlayer from imp_rigged.glb with all 8 expected clips.
func test_imp_scene_animations_loaded() -> void:
	var scene_imp: EnemyImp = IMP_SCENE.instantiate() as EnemyImp
	add_child_autofree(scene_imp)
	assert_not_null(scene_imp.animation_player, "imp.tscn must bind AnimationPlayer.")
	var expected: Array[StringName] = [
		&"idle",
		&"run",
		&"jump",
		&"charge_lightning",
		&"stack_mount",
		&"dive_bomb",
		&"hit_react",
		&"death",
	]
	for anim_name: StringName in expected:
		assert_true(
			scene_imp.animation_player.has_animation(anim_name),
			"Missing animation clip: %s" % String(anim_name)
		)
