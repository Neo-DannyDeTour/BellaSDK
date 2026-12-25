## Asset integration tests for vertical episode GLB-backed destructible props.
class_name TestVerticalEpisodeAssets
extends GutTest

## Preloaded tall breakable crate scene.
const TALL_CRATE_SCENE: PackedScene = preload(
	"res://props/breakable_tall_crate/breakable_tall_crate.tscn"
)


## Verifies [BreakableTallCrate.break_crate] marks the crate broken and emits broken.
func test_breakable_tall_crate_break_crate_emits_broken() -> void:
	var crate: RigidBody3D = TALL_CRATE_SCENE.instantiate() as RigidBody3D
	assert_not_null(crate, "BreakableTallCrate scene should instantiate.")
	add_child_autofree(crate)
	watch_signals(crate)

	crate.call(&"break_crate")
	assert_true(
		bool(crate.get(&"_is_broken")),
		"break_crate() should mark _is_broken immediately.",
	)
	await get_tree().process_frame
	assert_signal_emitted(crate, "broken", "break_crate() should emit broken signal.")
