## Unit tests verifying shared [WolfWallTraversalState] contracts and subclass inheritance.
extends GutTest


## Verifies constants and inheritance hierarchy for [WolfWallTraversalState] and subclasses.
func test_wolf_wall_traversal_state_inheritance_and_constants() -> void:
	assert_eq(WolfWallTraversalState.GROUP_WOLF_CLIMBABLE, &"wolf_climbable")
	assert_almost_eq(WolfWallTraversalState.SURFACE_TRANSFER_REACH, 18.0, 0.001)
	assert_almost_eq(WolfWallTraversalState.SURFACE_TRANSFER_SPEED, 22.0, 0.001)
	assert_almost_eq(WolfWallTraversalState.WALL_LOST_GRACE_DURATION, 0.15, 0.001)

	var climb: StateWolfClimb = StateWolfClimb.new()
	var wall_run: StateWolfWallRun = StateWolfWallRun.new()
	add_child_autofree(climb)
	add_child_autofree(wall_run)

	assert_true(climb is WolfWallTraversalState)
	assert_true(climb is PlayerState)
	assert_true(wall_run is WolfWallTraversalState)
	assert_true(wall_run is PlayerState)


## Verifies [method WolfWallTraversalState._extract_climb_surface] and active_surface access.
func test_extract_climb_surface_and_active_surface_property() -> void:
	var surface: WolfClimbSurface = WolfClimbSurface.new()
	var climb: StateWolfClimb = StateWolfClimb.new()
	var wall_run: StateWolfWallRun = StateWolfWallRun.new()
	add_child_autofree(surface)
	add_child_autofree(climb)
	add_child_autofree(wall_run)

	assert_null(climb._extract_climb_surface({}))
	assert_null(climb._extract_climb_surface({&"climb_surface": "not_a_surface"}))
	assert_eq(climb._extract_climb_surface({&"climb_surface": surface}), surface)

	climb.active_surface = surface
	wall_run.active_surface = surface
	assert_eq(climb.get(&"active_surface"), surface)
	assert_eq(wall_run.get(&"active_surface"), surface)


## Verifies [method WolfWallTraversalState._update_wall_lost_time] threshold behavior.
func test_update_wall_lost_time_grace_threshold() -> void:
	var body: CharacterBody3D = CharacterBody3D.new()
	var state: WolfWallTraversalState = WolfWallTraversalState.new()
	add_child_autofree(body)
	add_child_autofree(state)

	assert_false(state._update_wall_lost_time(body, 0.07))
	assert_almost_eq(state._wall_lost_time, 0.07, 0.0001)
	assert_false(state._update_wall_lost_time(body, 0.07))
	assert_almost_eq(state._wall_lost_time, 0.14, 0.0001)
	assert_true(state._update_wall_lost_time(body, 0.02))
	assert_almost_eq(state._wall_lost_time, 0.16, 0.0001)


## Verifies [method WolfWallTraversalState._is_climbable_node] checks node and ancestors.
func test_is_climbable_node_checks_self_and_ancestors() -> void:
	var state: WolfWallTraversalState = WolfWallTraversalState.new()
	var root_node: Node3D = Node3D.new()
	var child_node: Node3D = Node3D.new()
	var unrelated_node: Node3D = Node3D.new()
	root_node.add_to_group(WolfWallTraversalState.GROUP_WOLF_CLIMBABLE)
	root_node.add_child(child_node)

	add_child_autofree(state)
	add_child_autofree(root_node)
	add_child_autofree(unrelated_node)

	assert_true(state._is_climbable_node(root_node))
	assert_true(state._is_climbable_node(child_node))
	assert_false(state._is_climbable_node(unrelated_node))
