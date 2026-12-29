extends GutTest

## The component being tested.
var component: PlayerEnvironmentComponent

## A mock player character body to pass into the component.
var player: CharacterBody3D


func before_each() -> void:
	print("test_environment_component: before_each() - Setup.")
	component = PlayerEnvironmentComponent.new()
	player = CharacterBody3D.new()
	add_child_autofree(component)
	add_child_autofree(player)


func test_initialize() -> void:
	print("test_environment_component: test_initialize().")
	component.initialize(player)
	assert_eq(component.player, player, "Player reference should be cached.")


func test_start_zipline_cooldown() -> void:
	print("test_environment_component: test_start_zipline_cooldown().")
	component.start_zipline_cooldown(1.5)
	assert_eq(component.zipline_cooldown, 1.5, "Cooldown duration should be applied.")


func test_enter_updraft() -> void:
	print("test_environment_component: test_enter_updraft().")
	component.enter_updraft(15.0, 50.0)
	assert_true(component.in_updraft, "Should flag as being in updraft.")
	assert_eq(component.updraft_strength, 15.0, "Updraft strength should be cached.")
	assert_eq(component.updraft_top_y, 50.0, "Updraft top Y should be cached.")


## Mock VFX manager recording waterfall overlay enter/exit invocations.
class MockWaterfallVfxManager:
	extends Node

	## Number of times [method enter_waterfall] was called.
	var enter_waterfall_calls: int = 0

	## Number of times [method exit_waterfall] was called.
	var exit_waterfall_calls: int = 0

	## Records entering a waterfall overlay.
	func enter_waterfall() -> void:
		enter_waterfall_calls += 1

	## Records exiting a waterfall overlay.
	func exit_waterfall() -> void:
		exit_waterfall_calls += 1

	## Stubs per-frame VFX processing.
	func process_vfx(_delta: float, _pitch: float) -> void:
		return


func test_exit_updraft() -> void:
	print("test_environment_component: test_exit_updraft().")
	component.enter_updraft(15.0, 50.0)
	component.exit_updraft()
	assert_false(component.in_updraft, "Should unflag updraft presence.")
	assert_eq(component.updraft_strength, 0.0, "Updraft strength should reset.")


## Verifies process_environment_physics clears freed current_water_node and emits once.
func test_process_environment_physics_clears_freed_water_node_once() -> void:
	var surface_events: Array[bool] = []
	var on_surface_toggled: Callable = func(enabled: bool) -> void: surface_events.append(enabled)
	Events.swim_surface_toggled.connect(on_surface_toggled)

	component.process_environment_physics(0.016)
	assert_eq(
		surface_events.size(),
		0,
		"Null current_water_node must not emit swim_surface_toggled(false)."
	)

	var temp_water: Node3D = Node3D.new()
	add_child(temp_water)
	component.current_water_node = temp_water
	temp_water.free()

	component.process_environment_physics(0.016)
	component.process_environment_physics(0.016)

	Events.swim_surface_toggled.disconnect(on_surface_toggled)

	assert_null(component.current_water_node, "Freed current_water_node must reset to null.")
	assert_eq(
		typeof(component.current_water_node),
		TYPE_NIL,
		"Cleared current_water_node must be TYPE_NIL rather than a freed object."
	)
	assert_eq(
		surface_events,
		[false],
		"Freed current_water_node must emit swim_surface_toggled(false) once."
	)


## Verifies repeated _connect_waterfall_group calls do not duplicate signal bindings.
func test_connect_waterfall_group_deduplicates_connections() -> void:
	var waterfall: Area3D = Area3D.new()
	waterfall.add_to_group(PlayerEnvironmentComponent.GROUP_WATERFALL)
	add_child_autofree(waterfall)

	component.initialize(player)
	component._connect_waterfall_group()

	assert_eq(
		waterfall.body_entered.get_connections().size(),
		1,
		"Repeated waterfall group scan must keep one body_entered connection."
	)
	assert_eq(
		waterfall.body_exited.get_connections().size(),
		1,
		"Repeated waterfall group scan must keep one body_exited connection."
	)


## Verifies removing PlayerEnvironmentComponent from the tree disconnects waterfall signals.
func test_exit_tree_disconnects_bound_waterfall_callables() -> void:
	var waterfall: Area3D = Area3D.new()
	waterfall.add_to_group(PlayerEnvironmentComponent.GROUP_WATERFALL)
	add_child_autofree(waterfall)

	var temp_comp: PlayerEnvironmentComponent = PlayerEnvironmentComponent.new()
	add_child(temp_comp)
	temp_comp.initialize(player)

	assert_eq(
		waterfall.body_entered.get_connections().size(),
		1,
		"Precondition: waterfall body_entered should be connected."
	)
	assert_eq(
		waterfall.body_exited.get_connections().size(),
		1,
		"Precondition: waterfall body_exited should be connected."
	)

	remove_child(temp_comp)
	temp_comp.free()

	assert_eq(
		waterfall.body_entered.get_connections().size(),
		0,
		"Teardown must disconnect all bound body_entered callables."
	)
	assert_eq(
		waterfall.body_exited.get_connections().size(),
		0,
		"Teardown must disconnect all bound body_exited callables."
	)


## Verifies freed waterfall areas are pruned in physics and exit VFX when none remain.
func test_freed_waterfall_pruned_in_physics_and_exits_vfx() -> void:
	var vfx: MockWaterfallVfxManager = MockWaterfallVfxManager.new()
	add_child_autofree(vfx)
	component.vfx_manager = vfx
	component.initialize(player)

	var wf_a: Area3D = Area3D.new()
	var wf_b: Area3D = Area3D.new()
	add_child(wf_a)
	add_child(wf_b)

	component._on_waterfall_entered(player, wf_a)
	component._on_waterfall_entered(player, wf_b)
	assert_eq(vfx.enter_waterfall_calls, 1, "Entering waterfalls should trigger enter once.")
	assert_eq(component.overlapping_waterfall_areas.size(), 2)

	wf_a.free()
	component.process_environment_physics(0.016)
	assert_eq(
		component.overlapping_waterfall_areas,
		[wf_b],
		"Freed waterfall area must be pruned while valid area remains."
	)
	assert_eq(
		vfx.exit_waterfall_calls, 0, "VFX must stay active while another valid waterfall overlaps."
	)

	wf_b.free()
	component.process_environment_physics(0.016)
	component.process_environment_physics(0.016)
	assert_true(
		component.overlapping_waterfall_areas.is_empty(),
		"Freeing last waterfall must clear overlapping_waterfall_areas."
	)
	assert_eq(
		vfx.exit_waterfall_calls, 1, "Freeing last waterfall must trigger exit_waterfall once."
	)


## Verifies _on_waterfall_exited prunes freed areas and exits VFX when none remain.
func test_waterfall_exit_handler_prunes_freed_areas_and_exits_vfx() -> void:
	var vfx: MockWaterfallVfxManager = MockWaterfallVfxManager.new()
	add_child_autofree(vfx)
	component.vfx_manager = vfx
	component.initialize(player)

	var wf_freed: Area3D = Area3D.new()
	var wf_active: Area3D = Area3D.new()
	add_child(wf_freed)
	add_child_autofree(wf_active)

	component._on_waterfall_entered(player, wf_freed)
	component._on_waterfall_entered(player, wf_active)
	wf_freed.free()

	component._on_waterfall_exited(player, wf_active)
	assert_true(
		component.overlapping_waterfall_areas.is_empty(),
		"Exiting last valid waterfall must prune freed entries."
	)
	assert_eq(
		vfx.exit_waterfall_calls,
		1,
		"Exiting last valid waterfall after another freed must trigger exit_waterfall."
	)
