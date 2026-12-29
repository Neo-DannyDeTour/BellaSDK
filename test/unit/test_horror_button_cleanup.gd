## Unit tests verifying [HorrorButton] teardown cleanup in [method HorrorButton._exit_tree].
class_name TestHorrorButtonCleanup
extends GutTest

## Preloaded HorrorButton scene for lifecycle cleanup verification.
const HORROR_BUTTON_SCENE: PackedScene = preload("res://ui/HorrorButton.tscn")


## Verifies HorrorButton._exit_tree() decrements active_horror_buttons, kills shine_tween,
## disconnects runtime signals, and releases MaterialCache variants cleanly.
func test_horror_button_exit_tree_cleans_counter_tween_signals_and_materials() -> void:
	var count_before: int = HorrorButton.active_horror_buttons
	var btn: HorrorButton = HORROR_BUTTON_SCENE.instantiate() as HorrorButton
	assert_not_null(btn, "ui/HorrorButton.tscn should instantiate as HorrorButton.")
	if btn == null:
		return

	add_child(btn)
	assert_eq(
		HorrorButton.active_horror_buttons,
		count_before + 1,
		"Mounting HorrorButton must increment active_horror_buttons.",
	)
	assert_true(btn.button_down.is_connected(btn._on_button_down))
	assert_true(btn.button_up.is_connected(btn._on_button_up))
	assert_true(btn.mouse_entered.is_connected(btn._on_mouse_entered))
	assert_true(btn.mouse_exited.is_connected(btn._on_mouse_exited))
	assert_true(btn.focus_entered.is_connected(btn._on_focus_entered))
	assert_true(btn.focus_exited.is_connected(btn._on_focus_exited))

	# Trigger hover so shine_tween is created and active.
	btn._on_mouse_entered()
	var active_tween: Tween = btn.shine_tween
	assert_true(
		is_instance_valid(active_tween) and active_tween.is_running(),
		"Hovering HorrorButton should start an active shine_tween.",
	)

	var variant_key: String = btn._material_variant_key
	assert_false(variant_key.is_empty(), "HorrorButton should register a MaterialCache key.")

	remove_child(btn)

	assert_eq(
		HorrorButton.active_horror_buttons,
		count_before,
		"HorrorButton._exit_tree() must decrement active_horror_buttons back to baseline.",
	)
	assert_null(btn.shine_tween, "HorrorButton._exit_tree() must kill and clear shine_tween.")
	assert_false(
		is_instance_valid(active_tween) and active_tween.is_running(),
		"Previous shine_tween must not continue running after _exit_tree().",
	)
	assert_false(btn.button_down.is_connected(btn._on_button_down))
	assert_false(btn.button_up.is_connected(btn._on_button_up))
	assert_false(btn.mouse_entered.is_connected(btn._on_mouse_entered))
	assert_false(btn.mouse_exited.is_connected(btn._on_mouse_exited))
	assert_false(btn.focus_entered.is_connected(btn._on_focus_entered))
	assert_false(btn.focus_exited.is_connected(btn._on_focus_exited))
	assert_eq(
		btn._material_variant_key,
		"",
		"HorrorButton._exit_tree() must release cached material variants.",
	)
	assert_false(btn.is_processing(), "HorrorButton._exit_tree() must disable _process().")

	btn.free()
