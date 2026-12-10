## Unit tests for vertical episode mechanics: [HintTrigger] MOVE_HEAVY,
## [BreakableTallCrate.break_crate], and [BreakableVent.trigger_collapse].
class_name TestVerticalEpisodeMechanics
extends GutTest

## Preloaded breakable vent script.
const BREAKABLE_VENT_SCRIPT: GDScript = preload("res://props/breakable_vent/breakable_vent.gd")
## Preloaded tall breakable crate scene.
const TALL_CRATE_SCENE: PackedScene = preload(
	"res://props/breakable_tall_crate/breakable_tall_crate.tscn"
)


## Verifies [HintTrigger] MOVE_HEAVY formats [interact] into the expected prompt.
func test_hint_trigger_move_heavy_formats_interact() -> void:
	var hint: HintTrigger = HintTrigger.new()
	hint.hint_type = HintTrigger.HintType.MOVE_HEAVY
	add_child_autofree(hint)

	var raw_msg: String = hint._get_raw_message()
	assert_eq(
		raw_msg,
		"Press [interact] to move heavy objects.",
		"Raw MOVE_HEAVY message should match expected template.",
	)

	var formatted: String = hint._format_message_with_keys(raw_msg)
	assert_false(
		formatted.contains("[interact]"),
		"Formatted MOVE_HEAVY message should replace [interact] token.",
	)
	assert_true(
		formatted.begins_with("Press ") and formatted.ends_with(" to move heavy objects."),
		"Formatted MOVE_HEAVY message should read 'Press <key> to move heavy objects.'.",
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


## Verifies [BreakableVent.trigger_collapse] emits [signal Events.screenshake_requested].
func test_breakable_vent_trigger_collapse_emits_screenshake() -> void:
	var vent: Node3D = BREAKABLE_VENT_SCRIPT.new() as Node3D
	assert_not_null(vent, "BreakableVent script should instantiate.")
	vent.set(&"bend_delay_sec", 0.05)
	vent.set(&"fall_duration_sec", 0.05)

	var body: StaticBody3D = StaticBody3D.new()
	body.name = "VentBody"
	var col: CollisionShape3D = CollisionShape3D.new()
	col.shape = BoxShape3D.new()
	body.add_child(col)
	vent.add_child(body)
	add_child_autofree(vent)

	watch_signals(Events)
	vent.call(&"trigger_collapse")

	assert_signal_emitted(
		Events,
		"screenshake_requested",
		"trigger_collapse() should emit Events.screenshake_requested.",
	)
