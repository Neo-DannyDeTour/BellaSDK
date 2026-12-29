## Headless unit tests for [GodivaFollower], [GodivaIKController], and shelf props.
class_name TestGodivaFollowerHeadless
extends GutTest

## Active headless [GodivaFollower] instance under test.
var _godiva: GodivaFollower = null


## Builds a fresh headless [GodivaFollower] before each test.
func before_each() -> void:
	_godiva = HeadlessGameplayFixtures.build_godiva_follower()
	add_child_autofree(_godiva)


## Clears GUT signal watchers and fixture references after each test.
func after_each() -> void:
	clear_signal_watcher()
	_godiva = null


## Verifies [NavigationAgent3D] setup, capsule defaults, repath timer, and idle sleep.
func test_navigation_defaults_and_idle_sleep() -> void:
	assert_not_null(_godiva.nav_agent, "GodivaFollower must expose NavigationAgent3D.")
	assert_almost_eq(_godiva.nav_agent.radius, 0.24, 0.005, "Agent radius must be 0.24m.")
	assert_almost_eq(_godiva.nav_agent.height, 1.64, 0.005, "Agent height must be 1.64m.")
	assert_false(_godiva.is_following(), "Follower must start idle unless auto_start is set.")
	assert_false(_godiva.is_physics_processing(), "Physics process must sleep while idle.")

	var repath_timer: Timer = _godiva.get_node_or_null(^"FollowRepathTimer") as Timer
	assert_not_null(repath_timer, "FollowRepathTimer must exist.")
	assert_almost_eq(repath_timer.wait_time, 0.25, 0.005, "Repath timer must use 0.25s interval.")
	assert_true(repath_timer.is_stopped(), "Repath timer must stay stopped until following.")


## Verifies start_following, stop_following, and [EventSequenceTrigger] NPC_FOLLOW dispatch.
func test_start_stop_following_and_sequencer_dispatch() -> void:
	watch_signals(_godiva)
	_godiva.start_following("")
	assert_true(_godiva.is_following(), "start_following must enable following.")
	assert_true(_godiva.is_physics_processing(), "Physics process must run while following.")
	assert_signal_emitted_with_parameters(_godiva, "follow_state_changed", [true])

	var repath_timer: Timer = _godiva.get_node_or_null(^"FollowRepathTimer") as Timer
	assert_false(repath_timer.is_stopped(), "Repath timer must run while following.")

	_godiva.stop_following("")
	assert_false(_godiva.is_following(), "stop_following must disable following.")
	assert_signal_emitted_with_parameters(_godiva, "follow_state_changed", [false])
	assert_true(repath_timer.is_stopped(), "Repath timer must stop when following stops.")

	var container: Node3D = Node3D.new()
	add_child_autofree(container)
	var follower: GodivaFollower = HeadlessGameplayFixtures.build_godiva_follower("SeqGodiva")
	container.add_child(follower)

	var trigger: EventSequenceTrigger = EventSequenceTrigger.new()
	trigger.name = "FollowTrigger"
	container.add_child(trigger)

	var start_step: EventStep = EventStep.new()
	start_step.step_type = EventStep.StepType.NPC_FOLLOW
	start_step.exec_mode = EventStep.ExecMode.SEQUENTIAL
	start_step.target_path = trigger.get_path_to(follower)
	start_step.parameter = "true"
	trigger.steps = [start_step]
	trigger.trigger_sequence(null)
	await get_tree().process_frame
	assert_true(follower.is_following(), "NPC_FOLLOW true must start following.")

	var stop_step: EventStep = EventStep.new()
	stop_step.step_type = EventStep.StepType.NPC_FOLLOW
	stop_step.exec_mode = EventStep.ExecMode.SEQUENTIAL
	stop_step.target_path = trigger.get_path_to(follower)
	stop_step.parameter = "false"
	trigger.steps = [stop_step]
	trigger.trigger_sequence(null)
	await get_tree().process_frame
	assert_false(follower.is_following(), "NPC_FOLLOW false must stop following.")


## Verifies walk/run/stop distance thresholds and off-screen follow persistence.
func test_walk_run_stop_distances_and_offscreen_follow() -> void:
	var player_stub: Node3D = Node3D.new()
	player_stub.add_to_group(&"player")
	add_child_autofree(player_stub)

	player_stub.global_position = Vector3(0.0, 0.0, -8.0)
	_godiva.start_following()
	_godiva._on_screen_exited()
	assert_true(
		_godiva.is_physics_processing(), "Follower must keep physics active when off-screen."
	)
	assert_eq(_godiva._select_move_clip(), &"run", "Distance >= 6.0m must select run clip.")
	assert_almost_eq(_godiva._select_move_speed(), _godiva.run_speed, 0.01)

	player_stub.global_position = Vector3(0.0, 0.0, -4.0)
	_godiva._update_follow_target()
	assert_eq(_godiva._select_move_clip(), &"walk", "Distance < 6.0m must select walk clip.")
	assert_almost_eq(_godiva._select_move_speed(), _godiva.walk_speed, 0.01)

	player_stub.global_position = Vector3(0.0, 0.0, -1.5)
	_godiva._update_follow_target()
	assert_true(
		_godiva._should_stop_following(), "Follower must stop within stop_distance of player."
	)


## Verifies [GodivaIKController] FootIK/HandIK setup, hand targets, and suppression gating.
func test_godiva_ik_controller_modifiers_and_gating() -> void:
	var ik: GodivaIKController = _godiva.ik_controller
	assert_not_null(ik, "GodivaIKController must be attached.")
	assert_not_null(ik.get_foot_ik(), "FootIK TwoBoneIK3D modifier must be initialized.")
	assert_not_null(ik.get_hand_ik(), "HandIK TwoBoneIK3D modifier must be initialized.")
	assert_false(ik.is_hand_ik_active(), "HandIK should start inactive.")
	assert_false(ik.is_foot_ik_suppressed(), "FootIK should start unsuppressed.")

	ik.set_hand_targets(Vector3(-0.3, 1.2, -0.5), Vector3(0.3, 1.2, -0.5), 0.9)
	assert_true(ik.is_hand_ik_active(), "set_hand_targets must activate HandIK.")
	ik.clear_hand_targets()
	assert_false(ik.is_hand_ik_active(), "clear_hand_targets must deactivate HandIK.")

	ik.set_visible_on_screen(false)
	assert_false(ik.is_physics_processing(), "Off-screen IK controller must disable physics.")
	ik.set_foot_ik_suppressed(true)
	assert_true(ik.is_foot_ik_suppressed(), "set_foot_ik_suppressed(true) must record state.")
	assert_almost_eq(ik.get_foot_ik().influence, 0.0, 0.001)


## Verifies [InteractiveShelf] push_aside and topple state, signals, and nav link disabling.
func test_interactive_shelf_push_aside_and_topple() -> void:
	var container: Node3D = Node3D.new()
	add_child_autofree(container)

	var nav_link: NavigationLink3D = NavigationLink3D.new()
	nav_link.name = "ShelfLink"
	nav_link.enabled = true
	container.add_child(nav_link)

	var push_shelf: InteractiveShelf = HeadlessGameplayFixtures.build_interactive_shelf("PushShelf")
	container.add_child(push_shelf)
	push_shelf.linked_nav_link = push_shelf.get_path_to(nav_link)
	assert_true(push_shelf.can_manipulate())
	assert_false(push_shelf.is_cleared())

	watch_signals(push_shelf)
	push_shelf.push_aside(Vector3.RIGHT, 0.0)
	assert_true(push_shelf.is_cleared(), "push_aside must mark shelf cleared.")
	assert_false(push_shelf.can_manipulate(), "Cleared shelf must not allow repeat manipulation.")
	assert_false(nav_link.enabled, "Cleared shelf must disable linked NavigationLink3D.")
	assert_signal_emitted_with_parameters(
		push_shelf, "shelf_manipulated", [InteractiveShelf.ACTION_PUSH_ASIDE]
	)

	var topple_shelf: InteractiveShelf = HeadlessGameplayFixtures.build_interactive_shelf(
		"ToppleShelf"
	)
	container.add_child(topple_shelf)
	watch_signals(topple_shelf)
	topple_shelf.topple(Vector3.FORWARD, 0.0)
	assert_true(topple_shelf.is_cleared(), "topple must mark shelf cleared.")
	assert_signal_emitted_with_parameters(
		topple_shelf, "shelf_manipulated", [InteractiveShelf.ACTION_TOPPLE]
	)


## Verifies [ThrowableShelf] grab windup, throw impulse release, and nav link disabling.
func test_throwable_shelf_grab_and_release_throw() -> void:
	var container: Node3D = Node3D.new()
	add_child_autofree(container)

	var nav_link: NavigationLink3D = NavigationLink3D.new()
	nav_link.name = "ThrowShelfLink"
	nav_link.enabled = true
	container.add_child(nav_link)

	var shelf: ThrowableShelf = HeadlessGameplayFixtures.build_throwable_shelf()
	container.add_child(shelf)
	shelf.linked_nav_link = shelf.get_path_to(nav_link)

	assert_true(shelf.freeze, "ThrowableShelf must start kinematically frozen.")
	assert_true(shelf.can_throw(), "ThrowableShelf must start throwable.")
	assert_false(shelf.is_cleared())

	shelf.begin_grab(Vector3.FORWARD, 0.0)
	assert_false(shelf.can_throw(), "Grabbed shelf must report can_throw() == false.")

	watch_signals(shelf)
	shelf.release_throw(Vector3.RIGHT, _godiva)
	assert_true(shelf.is_cleared(), "release_throw must mark shelf cleared.")
	assert_false(shelf.freeze, "release_throw must unfreeze RigidBody3D.")
	assert_false(nav_link.enabled, "release_throw must disable linked NavigationLink3D.")
	assert_signal_emitted(shelf, "shelf_thrown")
