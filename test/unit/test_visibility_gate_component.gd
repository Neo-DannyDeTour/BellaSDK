## GUT unit tests for [VisibilityGateComponent] notifier resolution, distance polling, and cleanup.
class_name TestVisibilityGateComponent
extends GutTest


## Verifies fallback notifier and component both attach with INTERNAL_MODE_BACK.
func test_fallback_notifier_creation_and_internal_mode() -> void:
	var owner_node: Node3D = Node3D.new()
	add_child_autofree(owner_node)

	var expected_aabb: AABB = AABB(Vector3(-3.0, -2.0, -1.0), Vector3(6.0, 4.0, 2.0))
	var gate: VisibilityGateComponent = (
		VisibilityGateComponent
		. attach(
			owner_node,
			expected_aabb,
			&"CustomFallbackNotifier",
		)
	)

	assert_not_null(gate, "attach() must return a VisibilityGateComponent instance.")
	assert_eq(
		owner_node.get_children().size(),
		0,
		"Component and fallback notifier must stay hidden from normal get_children().",
	)
	assert_eq(
		owner_node.get_children(true).size(),
		2,
		"Owner must have component and fallback notifier as internal children.",
	)

	var notifier: VisibleOnScreenNotifier3D = gate.get_notifier()
	assert_not_null(notifier, "Fallback VisibleOnScreenNotifier3D must be created.")
	assert_eq(notifier.name, &"CustomFallbackNotifier", "Fallback notifier name must match.")
	assert_eq(notifier.aabb, expected_aabb, "Fallback notifier AABB must match caller AABB.")
	assert_null(gate.get_distance_timer(), "Frustum-only mode must not create a distance Timer.")
	assert_false(gate.is_on_screen, "Default frustum-only gate initializes from notifier state.")
	assert_false(gate.is_active, "Active state must match visibility in frustum-only mode.")


## Verifies an existing child notifier is reused without spawning a duplicate.
func test_reuses_existing_child_notifier() -> void:
	var owner_node: Node3D = Node3D.new()
	var existing_notifier: VisibleOnScreenNotifier3D = VisibleOnScreenNotifier3D.new()
	existing_notifier.name = &"ScenePlacedNotifier"
	owner_node.add_child(existing_notifier)
	add_child_autofree(owner_node)

	var gate: VisibilityGateComponent = (
		VisibilityGateComponent
		. attach(
			owner_node,
			AABB(Vector3(-5.0, -5.0, -5.0), Vector3(10.0, 10.0, 10.0)),
			&"ShouldNotSpawn",
		)
	)

	assert_same(
		gate.get_notifier(),
		existing_notifier,
		"VisibilityGateComponent must reuse existing child VisibleOnScreenNotifier3D.",
	)
	assert_eq(
		owner_node.get_children().size(),
		1,
		"Only the scene-placed notifier should appear in normal children.",
	)
	assert_eq(
		owner_node.get_children(true).size(),
		2,
		"No duplicate fallback notifier should be spawned.",
	)


## Verifies explicit notifier binding with default_on_screen and no fallback creation.
func test_explicit_notifier_and_default_on_screen() -> void:
	var container: Node3D = Node3D.new()
	add_child_autofree(container)

	var external_notifier: VisibleOnScreenNotifier3D = VisibleOnScreenNotifier3D.new()
	container.add_child(external_notifier)

	var controller: Node = Node.new()
	container.add_child(controller)

	var gate: VisibilityGateComponent = (
		VisibilityGateComponent
		. attach(
			controller,
			AABB(),
			&"",
			0.0,
			0.25,
			external_notifier,
			false,
			true,
		)
	)

	assert_same(gate.get_notifier(), external_notifier, "Explicit notifier must be bound.")
	assert_true(gate.is_on_screen, "default_on_screen=true must start is_on_screen as true.")
	assert_true(gate.is_active, "default_on_screen=true must start is_active as true.")

	watch_signals(gate)
	external_notifier.screen_exited.emit()
	assert_false(gate.is_on_screen, "screen_exited must set is_on_screen to false.")
	assert_false(gate.is_active, "screen_exited must set is_active to false.")
	assert_signal_emitted_with_parameters(gate, &"visibility_changed", [false])
	assert_signal_emitted_with_parameters(gate, &"active_state_changed", [false])

	external_notifier.screen_entered.emit()
	assert_true(gate.is_on_screen, "screen_entered must set is_on_screen to true.")
	assert_true(gate.is_active, "screen_entered must set is_active to true.")
	assert_signal_emitted_with_parameters(gate, &"visibility_changed", [true])
	assert_signal_emitted_with_parameters(gate, &"active_state_changed", [true])


## Verifies no fallback notifier is created when allow_create_fallback is false.
func test_no_fallback_when_disallowed() -> void:
	var owner_node: Node = Node.new()
	add_child_autofree(owner_node)

	var gate: VisibilityGateComponent = (
		VisibilityGateComponent
		. attach(
			owner_node,
			AABB(),
			&"",
			0.0,
			0.25,
			null,
			false,
			true,
		)
	)

	assert_null(gate.get_notifier(), "No notifier should be spawned when fallback is disabled.")
	assert_true(gate.is_on_screen, "default_on_screen=true must still initialize on screen.")
	assert_true(gate.is_active, "default_on_screen=true must still initialize active.")


## Verifies distance-timer lifecycle and active Camera3D range gating.
func test_distance_polling_timer_and_camera_range_gating() -> void:
	var cam: Camera3D = Camera3D.new()
	add_child_autofree(cam)
	cam.current = true
	cam.global_position = Vector3.ZERO

	var owner_node: Node3D = Node3D.new()
	add_child_autofree(owner_node)
	owner_node.global_position = Vector3(0.0, 0.0, 10.0)

	# Threshold: 20m squared = 400.0
	var gate: VisibilityGateComponent = (
		VisibilityGateComponent
		. attach(
			owner_node,
			AABB(Vector3(-2.0, -2.0, -2.0), Vector3(4.0, 4.0, 4.0)),
			&"DistTestNotifier",
			400.0,
			0.25,
		)
	)

	var timer: Timer = gate.get_distance_timer()
	assert_not_null(timer, "Distance polling mode must create an internal Timer.")
	assert_almost_eq(timer.wait_time, 0.25, 0.001, "Distance timer interval must match 0.25s.")
	assert_eq(gate.get_children().size(), 0, "Distance timer must attach with INTERNAL_MODE_BACK.")
	assert_eq(gate.get_children(true).size(), 1, "Distance timer must exist as internal child.")
	assert_true(timer.is_stopped(), "Distance timer must remain stopped while off-screen.")

	var notifier: VisibleOnScreenNotifier3D = gate.get_notifier()
	watch_signals(gate)

	# Enter screen within 20m (10m <= 20m) -> timer starts and active becomes true.
	notifier.screen_entered.emit()
	assert_true(gate.is_on_screen, "screen_entered must mark gate on screen.")
	assert_false(timer.is_stopped(), "Distance timer must start on screen_entered.")
	assert_true(gate.is_active, "Entity within camera range must become active.")
	assert_signal_emitted_with_parameters(gate, &"active_state_changed", [true])

	# Move camera beyond 20m (50m > 20m) and trigger timeout -> active becomes false.
	cam.global_position = Vector3(0.0, 0.0, 60.0)
	timer.timeout.emit()
	assert_false(gate.is_active, "Entity beyond max_active_dist_sq must deactivate.")
	assert_signal_emitted_with_parameters(gate, &"active_state_changed", [false])

	# Move camera back within 20m -> active becomes true again.
	cam.global_position = Vector3(0.0, 0.0, 15.0)
	timer.timeout.emit()
	assert_true(gate.is_active, "Entity returning within range must reactivate.")

	# Exit screen -> timer stops and active becomes false.
	notifier.screen_exited.emit()
	assert_false(gate.is_on_screen, "screen_exited must mark gate off screen.")
	assert_true(timer.is_stopped(), "Distance timer must stop on screen_exited.")
	assert_false(gate.is_active, "Entity leaving frustum must deactivate.")


## Verifies external notifier signals disconnect cleanly on tree exit.
func test_signal_cleanup_on_exit_tree() -> void:
	var external_notifier: VisibleOnScreenNotifier3D = VisibleOnScreenNotifier3D.new()
	add_child_autofree(external_notifier)

	var owner_node: Node = Node.new()
	add_child_autofree(owner_node)

	var gate: VisibilityGateComponent = (
		VisibilityGateComponent
		. attach(
			owner_node,
			AABB(),
			&"",
			0.0,
			0.25,
			external_notifier,
			false,
			true,
		)
	)

	assert_gt(
		external_notifier.screen_entered.get_connections().size(),
		0,
		"screen_entered must be connected while gate is in tree.",
	)
	assert_gt(
		external_notifier.screen_exited.get_connections().size(),
		0,
		"screen_exited must be connected while gate is in tree.",
	)

	owner_node.remove_child(gate)
	assert_eq(
		external_notifier.screen_entered.get_connections().size(),
		0,
		"screen_entered must disconnect on _exit_tree().",
	)
	assert_eq(
		external_notifier.screen_exited.get_connections().size(),
		0,
		"screen_exited must disconnect on _exit_tree().",
	)

	# Re-attaching should cleanly reconnect signals (e.g. after reparent()).
	owner_node.add_child(gate, false, Node.INTERNAL_MODE_BACK)
	assert_gt(
		external_notifier.screen_entered.get_connections().size(),
		0,
		"screen_entered must reconnect on _enter_tree().",
	)
	assert_gt(
		external_notifier.screen_exited.get_connections().size(),
		0,
		"screen_exited must reconnect on _enter_tree().",
	)


## Verifies distance-only mode skips notifier discovery/creation and polls camera distance.
func test_distance_only_mode_skips_notifier_and_polls_continuously() -> void:
	var owner_node: Node3D = Node3D.new()
	var existing_notifier: VisibleOnScreenNotifier3D = VisibleOnScreenNotifier3D.new()
	owner_node.add_child(existing_notifier)
	add_child_autofree(owner_node)
	owner_node.global_position = Vector3(0.0, 0.0, 10.0)

	# No active Camera3D -> sleeps immediately on attach.
	var gate: VisibilityGateComponent = (
		VisibilityGateComponent
		. attach_distance_only(
			owner_node,
			400.0,
			0.35,
		)
	)

	assert_not_null(gate, "attach_distance_only() must return a VisibilityGateComponent.")
	assert_false(gate.require_on_screen, "Distance-only mode must set require_on_screen=false.")
	assert_null(gate.get_notifier(), "Distance-only mode must not bind or spawn a notifier.")
	assert_eq(
		owner_node.get_children().size(),
		1,
		"Gate must attach with INTERNAL_MODE_BACK so normal get_children() stays unchanged.",
	)
	assert_eq(
		owner_node.get_children(true).size(),
		2,
		"Owner must have only the existing notifier and the internal gate.",
	)

	var timer: Timer = gate.get_distance_timer()
	assert_not_null(timer, "Distance-only mode must create an internal distance Timer.")
	assert_almost_eq(timer.wait_time, 0.35, 0.001, "Timer interval must match check_interval.")
	assert_false(timer.is_stopped(), "Distance-only timer must run continuously in tree.")
	assert_false(gate.is_active, "Distance-only gate must sleep when no Camera3D is active.")

	# Add active Camera3D within 20m (10m <= 20m) -> wakes on next tick.
	var cam: Camera3D = Camera3D.new()
	add_child_autofree(cam)
	cam.current = true
	cam.global_position = Vector3.ZERO

	watch_signals(gate)
	timer.timeout.emit()
	assert_true(gate.is_active, "Entity within distance limit must wake even off-screen.")
	assert_signal_emitted_with_parameters(gate, &"active_state_changed", [true])

	# Move camera beyond 20m (50m > 20m) -> sleeps on next tick.
	cam.global_position = Vector3(0.0, 0.0, 60.0)
	timer.timeout.emit()
	assert_false(gate.is_active, "Entity beyond distance limit must sleep.")
	assert_signal_emitted_with_parameters(gate, &"active_state_changed", [false])


## Verifies dynamic dist_sq_provider and force_active_predicate hooks on each evaluation.
func test_distance_only_dynamic_provider_and_force_active_predicate() -> void:
	var owner_node: Node3D = Node3D.new()
	add_child_autofree(owner_node)
	owner_node.global_position = Vector3(0.0, 0.0, 30.0)

	var dynamic_state: Dictionary = {"limit_sq": 400.0, "force_active": false}
	var provider: Callable = func() -> float: return float(dynamic_state["limit_sq"])
	var predicate: Callable = func() -> bool: return bool(dynamic_state["force_active"])

	var gate: VisibilityGateComponent = (
		VisibilityGateComponent
		. attach_distance_only(
			owner_node,
			0.0,
			0.25,
			provider,
			predicate,
		)
	)
	var timer: Timer = gate.get_distance_timer()
	assert_not_null(timer)
	assert_false(gate.is_active, "Without a camera or force-active override, gate must sleep.")

	# Force-active predicate wakes even with null Camera3D.
	dynamic_state["force_active"] = true
	timer.timeout.emit()
	assert_true(gate.is_active, "force_active_predicate=true must wake even with null camera.")

	# Disable force-active and add camera at origin (distance 30m -> 900.0 sq).
	dynamic_state["force_active"] = false
	var cam: Camera3D = Camera3D.new()
	add_child_autofree(cam)
	cam.current = true
	cam.global_position = Vector3.ZERO

	# Dynamic limit 20m (400.0) < 900.0 -> sleeps.
	timer.timeout.emit()
	assert_false(gate.is_active, "30m distance must sleep when dynamic limit is 20m.")

	# Expand dynamic limit to 35m (1225.0) >= 900.0 -> wakes.
	dynamic_state["limit_sq"] = 1225.0
	timer.timeout.emit()
	assert_true(gate.is_active, "30m distance must wake when dynamic limit expands to 35m.")


## Verifies set_polling_enabled(false) persists across _exit_tree()/_enter_tree() and cleans up.
func test_distance_only_polling_toggle_and_exit_tree_cleanup() -> void:
	var owner_node: Node3D = Node3D.new()
	add_child_autofree(owner_node)

	var gate: VisibilityGateComponent = (
		VisibilityGateComponent
		. attach_distance_only(
			owner_node,
			400.0,
			0.25,
		)
	)
	var timer: Timer = gate.get_distance_timer()
	assert_not_null(timer)
	assert_false(timer.is_stopped(), "Timer must start automatically in distance-only mode.")
	assert_gt(
		timer.timeout.get_connections().size(),
		0,
		"Timer timeout must be connected while gate is in tree.",
	)

	gate.set_polling_enabled(false)
	assert_true(timer.is_stopped(), "set_polling_enabled(false) must stop distance timer.")

	# Exit tree disconnects timer signal.
	owner_node.remove_child(gate)
	assert_eq(
		timer.timeout.get_connections().size(),
		0,
		"Timer timeout must disconnect on _exit_tree().",
	)

	# Re-entering tree reconnects signal but respects set_polling_enabled(false).
	owner_node.add_child(gate, false, Node.INTERNAL_MODE_BACK)
	assert_gt(
		timer.timeout.get_connections().size(),
		0,
		"Timer timeout must reconnect on _enter_tree().",
	)
	assert_true(
		timer.is_stopped(),
		"_enter_tree() must not restart timer while polling is disabled.",
	)

	# Re-enabling polling resumes timer.
	gate.set_polling_enabled(true)
	assert_false(timer.is_stopped(), "set_polling_enabled(true) must resume distance timer.")
