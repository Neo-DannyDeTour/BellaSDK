## Asset integration characterization tests for Wave 15 OGV-backed media scenes.
class_name TestWave15Assets
extends GutTest

const DANNY_CAST_SCENE: PackedScene = preload("res://ui/danny_cast_screen.tscn")


## Verifies [DannyCastScreen] scene instantiation, exports, and physics gating.
func test_danny_cast_screen_contracts() -> void:
	var screen: DannyCastScreen = DANNY_CAST_SCENE.instantiate() as DannyCastScreen
	assert_not_null(screen)
	add_child_autofree(screen)

	assert_true(screen.auto_play)
	assert_almost_eq(screen.max_view_distance, 10.0, 0.001)
	assert_not_null(screen.video_player)
	assert_not_null(screen.viewport)
	assert_not_null(screen.monitor_mesh)
	assert_not_null(screen.visibility_notifier)

	screen.stop_video()
	assert_false(screen.is_physics_processing())
	screen.play_video()
	assert_true(screen.is_physics_processing())
	screen.stop_video()
	assert_false(screen.is_physics_processing())
