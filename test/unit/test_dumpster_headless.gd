## Headless unit tests for [Dumpster] lid toggling, collision layers, and interaction routing.
class_name TestDumpsterHeadless
extends GutTest

## Active headless [Dumpster] instance under test.
var _dumpster: Dumpster = null


## Builds a fresh headless [Dumpster] before each test.
func before_each() -> void:
	_dumpster = HeadlessGameplayFixtures.build_dumpster()
	add_child_autofree(_dumpster)


## Clears signal watchers and fixture references after each test.
func after_each() -> void:
	clear_signal_watcher()
	_dumpster = null


## Verifies collision layer assignment on body/lid static bodies and interior area setup.
func test_collision_layers_and_interior_area() -> void:
	assert_eq(_dumpster.scale, Vector3.ONE)
	assert_false(_dumpster.is_processing())
	assert_false(_dumpster.is_physics_processing())

	var front_col: StaticBody3D = (
		_dumpster.find_child("Dumpster_Col_Front", true, false) as StaticBody3D
	)
	assert_not_null(front_col)
	assert_eq(
		front_col.collision_layer,
		CollisionLayers.MASK_ENVIRONMENT | CollisionLayers.MASK_INTERACTIVE,
	)
	assert_eq(NodeQuery.resolve_interactable_root(front_col), _dumpster)

	var lid_col: StaticBody3D = (
		_dumpster.find_child("Dumpster_Col_Lid", true, false) as StaticBody3D
	)
	assert_not_null(lid_col)
	assert_eq(lid_col.collision_layer, CollisionLayers.MASK_INTERACTIVE)

	var interior_area: Area3D = _dumpster.get_node_or_null("InteriorArea") as Area3D
	assert_not_null(interior_area)
	assert_eq(interior_area.collision_layer, 0)
	assert_eq(interior_area.collision_mask, CollisionLayers.MASK_PLAYER)


## Verifies player direct interaction, allow_player_interact guard, and signals.
func test_interact_toggle_and_signals() -> void:
	watch_signals(_dumpster)
	var dummy_char: CharacterBody3D = CharacterBody3D.new()
	dummy_char.name = "TestPlayer"
	add_child_autofree(dummy_char)

	assert_false(_dumpster.is_open)
	_dumpster.allow_player_interact = false
	_dumpster.interact_with(dummy_char)
	assert_false(_dumpster.is_open, "Disabled allow_player_interact must block opening.")

	_dumpster.allow_player_interact = true
	_dumpster.interact_with(dummy_char)
	assert_true(_dumpster.is_open)
	await wait_seconds(0.10)
	assert_signal_emitted(_dumpster, "opened")
	assert_signal_emitted_with_parameters(_dumpster, "state_changed", [true])

	_dumpster.interact_with(dummy_char)
	assert_false(_dumpster.is_open)
	await wait_seconds(0.10)
	assert_signal_emitted(_dumpster, "closed")
	assert_signal_emitted_with_parameters(_dumpster, "state_changed", [false])


## Verifies [InteractComponent] forwards interaction to [Dumpster] without double-toggling.
func test_interact_component_single_toggle() -> void:
	var interact_comp: InteractComponent = (
		_dumpster.get_node_or_null("InteractComponent") as InteractComponent
	)
	assert_not_null(interact_comp)

	var dummy_char: CharacterBody3D = CharacterBody3D.new()
	dummy_char.name = "TestPlayer"
	add_child_autofree(dummy_char)

	interact_comp.interact_with(dummy_char)
	assert_true(_dumpster.is_open, "InteractComponent must open Dumpster once.")

	interact_comp.interact_with(dummy_char)
	assert_false(_dumpster.is_open, "Second InteractComponent call must close Dumpster.")
