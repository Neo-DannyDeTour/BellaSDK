## Unit tests for [EventSequenceTrigger] validating sequential, parallel, and WAIT_LOOK steps.
class_name TestEventSequenceTrigger
extends GutTest


## Mock target class recording method invocations.
class MockSequenceTarget:
	extends Node3D

	## Emitted to test NODE_SIGNAL trigger activation with zero arguments.
	signal unlocked

	## Emitted to test NODE_SIGNAL trigger activation with signal payload arguments.
	signal state_changed(new_state: bool)

	## Number of times test_action was called.
	var action_calls: int = 0

	## Receives dispatched step action.
	func test_action() -> void:
		action_calls += 1


## Mock NPC target exposing [method start_following] and [method stop_following].
class MockFollowerNpc:
	extends Node3D

	## Number of times [method start_following] was called.
	var start_calls: int = 0

	## Number of times [method stop_following] was called.
	var stop_calls: int = 0

	## Current mock follow state.
	var following: bool = false

	## Last parameter string passed to follow methods.
	var last_param: String = "unset"

	## Starts following player.
	func start_following(param: String = "") -> void:
		start_calls += 1
		following = true
		last_param = param

	## Stops following player.
	func stop_following(param: String = "") -> void:
		stop_calls += 1
		following = false
		last_param = param


## Mock breakable crate target recording break calls.
class MockBreakableCrate:
	extends Node3D

	## Number of times [method break_crate] was invoked.
	var break_calls: int = 0

	## Simulates crate shatter.
	func break_crate() -> void:
		break_calls += 1


## Mock player exposing psychic brace, pulse, and cinematic lock state.
class MockPushPlayer:
	extends CharacterBody3D

	## Cinematic lock flag toggled by PUSH_PLAYER.
	var is_cinematic_locked: bool = false

	## Number of times psychic pulse was triggered.
	var pulse_calls: int = 0

	## Recorded caster passed to [method trigger_psychic_pulse_from].
	var last_caster: Node3D = null

	## Sequence of brace states set via [method set_psychic_brace_active].
	var brace_history: Array[bool] = []

	## Records pulse anchored to caster.
	func trigger_psychic_pulse_from(caster: Node3D) -> void:
		pulse_calls += 1
		last_caster = caster

	## Records fallback pulse without caster.
	func trigger_psychic_pulse() -> void:
		pulse_calls += 1

	## Records stretched-hands brace state transitions.
	func set_psychic_brace_active(active: bool) -> void:
		brace_history.append(active)


## The [EventSequenceTrigger] instance under test.
var _trigger: EventSequenceTrigger = null

## The mock player activator node.
var _player: CharacterBody3D = null

## The camera simulating viewport gaze.
var _camera: Camera3D = null

## The look target node.
var _look_marker: Marker3D = null

## The action target node.
var _action_target: MockSequenceTarget = null


## Prepares test nodes and wiring before each test execution.
func before_each() -> void:
	print("TestEventSequenceTrigger: Setting up test environment.")
	_trigger = EventSequenceTrigger.new()

	var col: CollisionShape3D = CollisionShape3D.new()
	col.name = "CollisionShape3D"
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(10.0, 10.0, 10.0)
	col.shape = box
	_trigger.add_child(col)

	_look_marker = Marker3D.new()
	_look_marker.name = "LookMarker"
	_look_marker.position = Vector3(0.0, 0.0, -10.0)
	_trigger.add_child(_look_marker)

	_action_target = MockSequenceTarget.new()
	_action_target.name = "ActionTarget"
	_trigger.add_child(_action_target)

	add_child_autoqfree(_trigger)

	_player = CharacterBody3D.new()
	_player.name = "Player"
	_player.collision_layer = 2
	_player.position = Vector3(0.0, 0.0, 0.0)
	add_child_autoqfree(_player)

	_camera = Camera3D.new()
	_camera.name = "Camera3D"
	_camera.position = Vector3(0.0, 0.0, 0.0)
	_camera.current = true
	add_child_autoqfree(_camera)


## Clears local instance references after each test execution.
func after_each() -> void:
	print("TestEventSequenceTrigger: Tearing down test environment.")
	_trigger = null
	_player = null
	_camera = null
	_look_marker = null
	_action_target = null


## Verifies WAIT_LOOK step holds sequence progression until gaze threshold is met.
func test_wait_look_step_execution() -> void:
	print("TestEventSequenceTrigger: test_wait_look_step_execution() executing.")
	var look_step: EventStep = EventStep.new()
	look_step.step_type = EventStep.StepType.CALL_METHOD
	look_step.exec_mode = EventStep.ExecMode.WAIT_LOOK
	look_step.target_path = NodePath("LookMarker")
	look_step.look_time = 0.1
	look_step.look_tolerance = 0.9

	var action_step: EventStep = EventStep.new()
	action_step.step_type = EventStep.StepType.CALL_METHOD
	action_step.exec_mode = EventStep.ExecMode.SEQUENTIAL
	action_step.target_path = NodePath("ActionTarget")
	action_step.method_name = &"test_action"

	_trigger.steps = [look_step, action_step]

	# Point camera away initially
	_camera.look_at(Vector3(10.0, 0.0, 0.0), Vector3.UP)

	# Start sequence in background
	_trigger.trigger_sequence(_player)
	await wait_process_frames(2)

	assert_eq(_action_target.action_calls, 0, "Action step must not run while looking away.")

	# Turn camera to face look marker
	_camera.look_at(Vector3(0.0, 0.0, -10.0), Vector3.UP)

	# Await duration to satisfy look duration (0.1s)
	await wait_seconds(0.25)

	assert_eq(
		_action_target.action_calls,
		1,
		"Action step must execute once gaze duration threshold is met."
	)


## Verifies trigger volume properties sync to collision shape and visualizer.
func test_inspector_bounds_and_visualizer_synchronization() -> void:
	print("TestEventSequenceTrigger: test_inspector_bounds_and_visualizer_synchronization().")
	assert_true(
		_trigger is BaseTriggerArea3D, "EventSequenceTrigger must inherit BaseTriggerArea3D."
	)
	_trigger.trigger_size = Vector3(4.0, 5.0, 6.0)
	_trigger.trigger_offset = Vector3(1.0, 2.0, 3.0)

	var col: CollisionShape3D = _trigger.get_node_or_null("CollisionShape3D") as CollisionShape3D
	assert_not_null(col, "CollisionShape3D must be present.")
	assert_true(col.shape is BoxShape3D, "Shape must be BoxShape3D.")
	var box: BoxShape3D = col.shape as BoxShape3D
	assert_eq(box.size, Vector3(4.0, 5.0, 6.0), "BoxShape3D size must match trigger_size.")
	assert_eq(col.position, Vector3(1.0, 2.0, 3.0), "CollisionShape3D position must match offset.")

	var visual: EditorTriggerVisualizer = (
		_trigger.get_node_or_null("EditorTriggerVisualizer") as EditorTriggerVisualizer
	)
	assert_not_null(visual, "EditorTriggerVisualizer must be present.")
	assert_eq(visual.trigger_size, Vector3(4.0, 5.0, 6.0), "Visualizer size must match.")
	assert_eq(visual.position, Vector3(1.0, 2.0, 3.0), "Visualizer position must match.")


## Verifies cutscene step types (LOOK_AT, MOVE_TOWARDS, MOVE_OFFSET, CAMERA_TILT, CAMERA_FOV).
func test_cutscene_steps_execution() -> void:
	print("TestEventSequenceTrigger: test_cutscene_steps_execution() executing.")
	_player.position = Vector3(10.0, 0.0, 0.0)
	_camera.position = Vector3(10.0, 1.5, 0.0)
	_look_marker.position = Vector3(0.0, 1.5, 0.0)
	_action_target.position = Vector3(0.0, -3.7, 0.0)

	var step_look: EventStep = EventStep.new()
	step_look.step_type = EventStep.StepType.LOOK_AT
	step_look.exec_mode = EventStep.ExecMode.PARALLEL
	step_look.target_path = NodePath("LookMarker")
	step_look.duration = 0.0

	var step_move: EventStep = EventStep.new()
	step_move.step_type = EventStep.StepType.MOVE_TOWARDS
	step_move.exec_mode = EventStep.ExecMode.SEQUENTIAL
	step_move.target_path = NodePath("LookMarker")
	step_move.distance = 3.0
	step_move.duration = 0.05

	var step_raise: EventStep = EventStep.new()
	step_raise.step_type = EventStep.StepType.MOVE_OFFSET
	step_raise.exec_mode = EventStep.ExecMode.SEQUENTIAL
	step_raise.target_path = NodePath("ActionTarget")
	step_raise.offset_vector = Vector3(0.0, 3.7, 0.0)
	step_raise.duration = 0.05

	var step_tilt: EventStep = EventStep.new()
	step_tilt.step_type = EventStep.StepType.CAMERA_TILT
	step_tilt.exec_mode = EventStep.ExecMode.PARALLEL
	step_tilt.angle_deg = 20.0
	step_tilt.duration = 0.0

	var step_fov: EventStep = EventStep.new()
	step_fov.step_type = EventStep.StepType.CAMERA_FOV
	step_fov.exec_mode = EventStep.ExecMode.PARALLEL
	step_fov.angle_deg = 110.0
	step_fov.duration = 0.0

	var step_tp: EventStep = EventStep.new()
	step_tp.step_type = EventStep.StepType.TELEPORT_PLAYER
	step_tp.exec_mode = EventStep.ExecMode.SEQUENTIAL
	step_tp.target_path = NodePath("")
	step_tp.delay = 0.05

	_trigger.steps = [step_look, step_move, step_raise, step_tilt, step_fov, step_tp]
	_trigger.trigger_sequence(_player)

	await wait_seconds(0.08)
	assert_almost_eq(
		_player.global_position.x, 7.0, 0.2, "Player must move 3m towards LookMarker along -X."
	)

	await wait_seconds(0.15)
	assert_almost_eq(
		_action_target.global_position.y, 0.0, 0.1, "ActionTarget must raise by +3.7m on Y axis."
	)
	assert_almost_eq(
		rad_to_deg(_camera.rotation.z), 20.0, 0.5, "Camera must tilt to 20 degrees Dutch angle."
	)
	assert_almost_eq(_camera.fov, 110.0, 0.5, "Camera FOV must expand to 110 degrees.")
	assert_almost_eq(
		_player.global_position.x,
		10.0,
		0.1,
		"Player must teleport back to entry position (10, 0, 0)."
	)


## Verifies StepType.NPC_FOLLOW enum index and start/stop following dispatch.
func test_npc_follow_step_execution() -> void:
	print("TestEventSequenceTrigger: test_npc_follow_step_execution() executing.")
	assert_eq(
		int(EventStep.StepType.NPC_FOLLOW),
		13,
		"NPC_FOLLOW must be appended at end of EventStep.StepType (index 13)."
	)

	var npc: MockFollowerNpc = MockFollowerNpc.new()
	npc.name = "FollowerNpc"
	_trigger.add_child(npc)

	var start_step: EventStep = EventStep.new()
	start_step.step_type = EventStep.StepType.NPC_FOLLOW
	start_step.exec_mode = EventStep.ExecMode.SEQUENTIAL
	start_step.target_path = NodePath("FollowerNpc")
	start_step.parameter = "true"
	assert_true(start_step.is_follow_enabled(), "parameter='true' must enable follow.")
	assert_eq(start_step.get_npc_follow_summary(), "Follow Player")

	_trigger.steps = [start_step]
	_trigger.trigger_sequence(_player)
	await wait_process_frames(2)

	assert_eq(npc.start_calls, 1, "NPC_FOLLOW(true) must call start_following once.")
	assert_eq(npc.stop_calls, 0, "NPC_FOLLOW(true) must not call stop_following.")
	assert_true(npc.following, "Mock NPC must be following after start_step.")
	assert_eq(npc.last_param, "", "start_following must receive empty string argument.")

	var stop_step: EventStep = EventStep.new()
	stop_step.step_type = EventStep.StepType.NPC_FOLLOW
	stop_step.exec_mode = EventStep.ExecMode.SEQUENTIAL
	stop_step.target_path = NodePath("FollowerNpc")
	stop_step.parameter = "false"
	assert_false(stop_step.is_follow_enabled(), "parameter='false' must disable follow.")
	assert_eq(stop_step.get_npc_follow_summary(), "Stop Following")

	_trigger.steps = [stop_step]
	_trigger.trigger_sequence(_player)
	await wait_process_frames(2)

	assert_eq(npc.start_calls, 1, "NPC_FOLLOW(false) must not call start_following again.")
	assert_eq(npc.stop_calls, 1, "NPC_FOLLOW(false) must call stop_following once.")
	assert_false(npc.following, "Mock NPC must stop following after stop_step.")
	assert_eq(npc.last_param, "", "stop_following must receive empty string argument.")


## Verifies NODE_SIGNAL mode fires sequence on 0-arg and 1-arg source signals.
func test_node_signal_trigger_mode() -> void:
	print("TestEventSequenceTrigger: test_node_signal_trigger_mode() executing.")
	var source: MockSequenceTarget = MockSequenceTarget.new()
	source.name = "SignalSource"
	_trigger.add_child(source)

	var step: EventStep = EventStep.new()
	step.step_type = EventStep.StepType.CALL_METHOD
	step.exec_mode = EventStep.ExecMode.SEQUENTIAL
	step.target_path = NodePath("ActionTarget")
	step.method_name = &"test_action"

	_trigger.steps = [step]
	_trigger.trigger_once = false
	_trigger.signal_source_path = NodePath("SignalSource")
	_trigger.trigger_signal_name = &"unlocked"
	_trigger.trigger_mode = EventSequenceTrigger.TriggerMode.NODE_SIGNAL
	await wait_process_frames(1)

	assert_false(_trigger.monitoring, "NODE_SIGNAL mode must disable Area3D monitoring.")
	source.unlocked.emit()
	await wait_process_frames(2)
	assert_eq(_action_target.action_calls, 1, "0-arg signal must execute sequence step once.")

	_trigger.trigger_signal_name = &"state_changed"
	source.state_changed.emit(true)
	await wait_process_frames(2)
	assert_eq(_action_target.action_calls, 2, "1-arg signal must execute sequence step via unbind.")


## Verifies StepType.PUSH_PLAYER parabolic flight, target break, Dutch tilt, and recovery unlock.
func test_push_player_step_execution() -> void:
	assert_eq(
		int(EventStep.StepType.PUSH_PLAYER),
		14,
		"PUSH_PLAYER must be appended at end of EventStep.StepType (index 14)."
	)

	var push_player: MockPushPlayer = MockPushPlayer.new()
	push_player.name = "PushPlayer"
	push_player.position = Vector3(0.0, 0.0, 0.0)
	var push_cam: Camera3D = Camera3D.new()
	push_cam.name = "Camera3D"
	push_player.add_child(push_cam)
	add_child_autoqfree(push_player)

	var crate_a: MockBreakableCrate = MockBreakableCrate.new()
	crate_a.name = "LowerCrateA"
	crate_a.position = Vector3(0.0, 0.0, 4.0)
	_trigger.add_child(crate_a)

	var crate_b: MockBreakableCrate = MockBreakableCrate.new()
	crate_b.name = "LowerCrateB"
	crate_b.position = Vector3(0.0, 0.0, 6.0)
	_trigger.add_child(crate_b)

	var caster: Marker3D = Marker3D.new()
	caster.name = "PsychicCaster"
	caster.position = Vector3(0.0, 1.5, -5.0)
	_trigger.add_child(caster)

	var push_step: EventStep = EventStep.new()
	push_step.step_type = EventStep.StepType.PUSH_PLAYER
	push_step.exec_mode = EventStep.ExecMode.SEQUENTIAL
	push_step.target_path = NodePath("LowerCrate*")
	push_step.parameter = "PsychicCaster"
	push_step.duration = 0.25
	push_step.distance = 1.0
	push_step.angle_deg = 22.0
	push_step.fade_hold_duration = 0.15

	_trigger.steps = [push_step]
	_trigger.trigger_sequence(push_player)

	await wait_seconds(0.12)
	assert_true(push_player.is_cinematic_locked, "Player must stay locked during parabolic push.")
	assert_eq(push_player.pulse_calls, 1, "Psychic pulse must trigger once at push start.")
	assert_eq(push_player.last_caster, caster, "Caster node must forward to pulse.")
	assert_true(
		push_player.global_position.y > 0.2, "Parabolic flight must lift player along Y arc."
	)

	await wait_seconds(0.22)
	assert_eq(crate_a.break_calls, 1, "LowerCrateA must break on impact.")
	assert_eq(crate_b.break_calls, 1, "LowerCrateB must break on impact.")
	assert_almost_eq(
		push_player.global_position.z, 4.55, 0.15, "Player must land 0.45m before centroid (z=5.0)."
	)

	await wait_seconds(0.20)
	assert_false(push_player.is_cinematic_locked, "Player must unlock after recovery hold.")
	assert_almost_eq(
		rad_to_deg(push_cam.rotation.z), 0.0, 1.0, "Camera roll must ease back to zero."
	)
	assert_eq(
		push_player.brace_history,
		[true, false],
		"Psychic brace must toggle true on launch and false after recovery."
	)


## Verifies disable_trigger() disables future fires without aborting an active PUSH_PLAYER.
func test_disable_trigger_does_not_abort_active_push_player() -> void:
	var push_player: MockPushPlayer = MockPushPlayer.new()
	push_player.name = "DisabledPushPlayer"
	push_player.position = Vector3(0.0, 0.0, 0.0)
	var push_cam: Camera3D = Camera3D.new()
	push_cam.name = "Camera3D"
	push_player.add_child(push_cam)
	add_child_autoqfree(push_player)

	var crate: MockBreakableCrate = MockBreakableCrate.new()
	crate.name = "LowerCrate"
	crate.position = Vector3(0.0, 0.0, 5.0)
	_trigger.add_child(crate)

	var caster: Marker3D = Marker3D.new()
	caster.name = "PsychicCaster"
	caster.position = Vector3(0.0, 1.5, -5.0)
	_trigger.add_child(caster)

	var push_step: EventStep = EventStep.new()
	push_step.step_type = EventStep.StepType.PUSH_PLAYER
	push_step.exec_mode = EventStep.ExecMode.SEQUENTIAL
	push_step.target_path = NodePath("LowerCrate*")
	push_step.parameter = "PsychicCaster"
	push_step.duration = 0.25
	push_step.distance = 1.0
	push_step.angle_deg = 22.0
	push_step.fade_hold_duration = 0.15

	_trigger.trigger_once = true
	_trigger.steps = [push_step]
	_trigger.trigger_sequence(push_player)

	await wait_seconds(0.10)
	_trigger.disable_trigger()
	await wait_process_frames(2)

	assert_false(_trigger.is_queued_for_deletion(), "disable_trigger must not queue_free trigger.")
	assert_false(_trigger.monitoring, "disable_trigger must turn off monitoring.")
	assert_true(push_player.is_cinematic_locked, "Active PUSH_PLAYER flight must continue.")

	await wait_seconds(0.40)
	assert_eq(crate.break_calls, 1, "Target crate must still break after disable_trigger().")
	assert_false(push_player.is_cinematic_locked, "Player must unlock after recovery completes.")
	assert_eq(
		push_player.brace_history,
		[true, false],
		"Psychic brace must complete full [true, false] cycle."
	)

	_trigger._on_body_entered(push_player)
	await wait_process_frames(2)
	assert_eq(push_player.pulse_calls, 1, "Disabled trigger must not re-fire PUSH_PLAYER.")


## Verifies EventSequencerDock hides blank trees and shows onboarding guidance with no trigger.
func test_event_sequencer_dock_empty_state_guidance() -> void:
	var dock: EventSequencerDock = EventSequencerDock.new()
	add_child_autoqfree(dock)

	var empty_panel: Control = dock.find_child("EmptyStatePanel", true, false) as Control
	var guide_label: Label = dock.find_child("EmptyStateGuide", true, false) as Label
	assert_not_null(empty_panel, "Dock should create an EmptyStatePanel.")
	assert_not_null(guide_label, "Dock should create an EmptyStateGuide label.")
	if is_instance_valid(empty_panel):
		assert_true(
			empty_panel.visible, "Empty state panel should be visible when no trigger is selected."
		)
	if is_instance_valid(guide_label):
		assert_true(
			guide_label.text.contains("EventSequenceTrigger"),
			"Empty state guidance should explain how to select or add an EventSequenceTrigger."
		)
	assert_false(
		dock._content_split.visible,
		"Split conditions/steps trees should be hidden when no trigger is selected."
	)

	dock.inspect_trigger(_trigger)
	if is_instance_valid(empty_panel):
		assert_false(
			empty_panel.visible,
			"Empty state panel should hide when a valid EventSequenceTrigger is inspected."
		)
	assert_true(
		dock._content_split.visible,
		"Split conditions/steps trees should show when a valid EventSequenceTrigger is inspected."
	)

	dock.inspect_trigger(null)
	if is_instance_valid(empty_panel):
		assert_true(
			empty_panel.visible,
			"Empty state panel should reappear when trigger selection is cleared."
		)
	assert_false(
		dock._content_split.visible,
		"Split trees should hide again when trigger selection is cleared."
	)
