## Headless unit tests for [DropLadder] state transitions, trigger gating, and sequencer wiring.
class_name TestDropLadderHeadless
extends GutTest


## Mock downstream target counting chained [EventSequenceTrigger] invocations.
class MockAfterDropTarget:
	extends Node3D

	## Number of times [method on_ladder_ready] was invoked.
	var call_count: int = 0

	## Callback triggered after ladder extension completes.
	func on_ladder_ready() -> void:
		call_count += 1


## Active headless [DropLadder] instance under test.
var _ladder: DropLadder = null


## Builds a fresh headless [DropLadder] before each test.
func before_each() -> void:
	_ladder = HeadlessGameplayFixtures.build_drop_ladder()
	add_child_autofree(_ladder)


## Clears signal watchers and cached references after each test.
func after_each() -> void:
	clear_signal_watcher()
	_ladder = null


## Verifies initial retracted state, disabled ladder trigger, and Render Layer 3 setup.
func test_initial_retracted_state_and_layers() -> void:
	assert_false(_ladder.is_extended(), "DropLadder must start retracted.")
	assert_false(_ladder.is_animating(), "DropLadder must not animate at ready.")

	var trigger: Ladder = _ladder.get_node_or_null("LadderTrigger") as Ladder
	assert_not_null(trigger, "LadderTrigger child must exist.")
	await wait_process_frames(2)
	assert_false(trigger.monitoring, "LadderTrigger must not monitor while retracted.")

	var mesh_root: Node3D = _ladder.get_node_or_null("LadderMesh") as Node3D
	var lower: MeshInstance3D = mesh_root.find_child("LowerSection", true, false) as MeshInstance3D
	assert_not_null(lower, "LowerSection MeshInstance3D must exist.")
	assert_eq(lower.layers, CollisionLayers.RENDER_MASK_INTERACTIVE)


## Verifies extend and retract animate lower section/body, toggle trigger, and emit signals.
func test_extend_and_retract_lifecycle() -> void:
	watch_signals(_ladder)

	var mesh_root: Node3D = _ladder.get_node_or_null("LadderMesh") as Node3D
	var lower: Node3D = mesh_root.find_child("LowerSection", true, false) as Node3D
	var lower_body: StaticBody3D = _ladder.get_node_or_null("LowerBody") as StaticBody3D
	var trigger: Ladder = _ladder.get_node_or_null("LadderTrigger") as Ladder

	var start_mesh_y: float = lower.position.y
	var start_body_y: float = lower_body.position.y

	_ladder.extend()
	assert_true(_ladder.is_animating(), "extend() must enter animating state.")
	await wait_seconds(0.30)

	assert_false(_ladder.is_animating(), "Animation must complete after drop + bounce.")
	assert_true(_ladder.is_extended(), "is_extended() must be true after extend().")
	assert_signal_emitted(_ladder, "extended")
	assert_almost_eq(lower.position.y, start_mesh_y - _ladder.slide_distance, 0.01)
	assert_almost_eq(lower_body.position.y, start_body_y - _ladder.slide_distance, 0.01)
	assert_true(trigger.monitoring, "LadderTrigger must enable after extend completes.")

	_ladder.retract()
	await wait_process_frames(2)
	assert_false(trigger.monitoring, "LadderTrigger must disable immediately on retract().")
	await wait_seconds(0.15)
	assert_false(_ladder.is_animating(), "Retract animation must complete.")
	assert_false(_ladder.is_extended(), "is_extended() must be false after retract().")
	assert_signal_emitted(_ladder, "retracted")
	assert_almost_eq(lower.position.y, start_mesh_y, 0.01)


## Verifies [EventSequenceTrigger] CALL_METHOD + WAIT_SIGNAL awaits ladder extension.
func test_event_sequence_trigger_wait_signal() -> void:
	var seq: EventSequenceTrigger = EventSequenceTrigger.new()
	var col: CollisionShape3D = CollisionShape3D.new()
	col.name = "CollisionShape3D"
	col.shape = BoxShape3D.new()
	seq.add_child(col)

	var after_target: MockAfterDropTarget = MockAfterDropTarget.new()
	after_target.name = "AfterDropTarget"
	seq.add_child(after_target)
	add_child_autofree(seq)

	var step_drop: EventStep = EventStep.new()
	step_drop.step_type = EventStep.StepType.CALL_METHOD
	step_drop.exec_mode = EventStep.ExecMode.WAIT_SIGNAL
	step_drop.target_path = seq.get_path_to(_ladder)
	step_drop.method_name = &"extend"
	step_drop.signal_name = &"extended"

	var step_after: EventStep = EventStep.new()
	step_after.step_type = EventStep.StepType.CALL_METHOD
	step_after.exec_mode = EventStep.ExecMode.SEQUENTIAL
	step_after.target_path = NodePath("AfterDropTarget")
	step_after.method_name = &"on_ladder_ready"

	seq.steps = [step_drop, step_after]
	seq.trigger_sequence(null)

	await wait_process_frames(2)
	assert_eq(after_target.call_count, 0, "Follow-up step must wait for extended signal.")

	await wait_seconds(0.30)
	assert_true(_ladder.is_extended())
	assert_eq(after_target.call_count, 1, "Follow-up step must run once extended emits.")
