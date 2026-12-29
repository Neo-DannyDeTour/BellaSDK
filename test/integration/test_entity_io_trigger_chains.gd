## Cross-system integration tests for Entity I/O, [OutputTransmitter3D], and sequencer chains.
class_name TestEntityIOTriggerChains
extends GutTest


## Powered relay target bridging [OutputTransmitter3D] power_on/off into [EventSequenceTrigger].
class MockPoweredRelay:
	extends Node3D

	## Number of times [method power_on] was received.
	var power_on_count: int = 0
	## Number of times [method power_off] was received.
	var power_off_count: int = 0
	## Optional [EventSequenceTrigger] fired when powered on.
	var chained_sequencer: EventSequenceTrigger = null

	## Receives transmitter power and triggers any chained [EventSequenceTrigger].
	func power_on() -> void:
		power_on_count += 1
		if is_instance_valid(chained_sequencer):
			chained_sequencer.trigger_sequence(null)

	## Receives transmitter power cut.
	func power_off() -> void:
		power_off_count += 1


## Downstream target verifying multi-step sequencer completion.
class MockChainCompletionTarget:
	extends Node3D

	## Number of times [method mark_complete] was invoked.
	var completed_count: int = 0

	## Callback invoked by the final step of an [EventSequenceTrigger] chain.
	func mark_complete() -> void:
		completed_count += 1


## Clears signal watchers after each test.
func after_each() -> void:
	clear_signal_watcher()


## Verifies LogicButton -> OutputTransmitter3D -> EventSequenceTrigger -> FenceDoor + DropLadder.
func test_button_transmitter_to_sequencer_door_and_ladder_chain() -> void:
	var root_arena: Node3D = Node3D.new()
	root_arena.name = "EntityIOArena"
	add_child_autofree(root_arena)

	var door: FenceDoor = HeadlessGameplayFixtures.build_fence_door("ChainDoor")
	door.is_locked = true
	root_arena.add_child(door)

	var ladder: DropLadder = HeadlessGameplayFixtures.build_drop_ladder("ChainLadder")
	ladder.drop_duration = 0.25
	root_arena.add_child(ladder)

	var completion: MockChainCompletionTarget = MockChainCompletionTarget.new()
	completion.name = "CompletionTarget"
	root_arena.add_child(completion)

	var seq: EventSequenceTrigger = EventSequenceTrigger.new()
	seq.name = "ChainSequencer"
	var seq_col: CollisionShape3D = CollisionShape3D.new()
	seq_col.name = "CollisionShape3D"
	seq_col.shape = BoxShape3D.new()
	seq.add_child(seq_col)
	root_arena.add_child(seq)

	var step_unlock: EventStep = EventStep.new()
	step_unlock.step_type = EventStep.StepType.CALL_METHOD
	step_unlock.exec_mode = EventStep.ExecMode.SEQUENTIAL
	step_unlock.target_path = seq.get_path_to(door)
	step_unlock.method_name = &"unlock_door"

	var step_open: EventStep = EventStep.new()
	step_open.step_type = EventStep.StepType.CALL_METHOD
	step_open.exec_mode = EventStep.ExecMode.SEQUENTIAL
	step_open.target_path = seq.get_path_to(door)
	step_open.method_name = &"open_door"

	var step_drop: EventStep = EventStep.new()
	step_drop.step_type = EventStep.StepType.CALL_METHOD
	step_drop.exec_mode = EventStep.ExecMode.WAIT_SIGNAL
	step_drop.target_path = seq.get_path_to(ladder)
	step_drop.method_name = &"extend"
	step_drop.signal_name = &"extended"

	var step_done: EventStep = EventStep.new()
	step_done.step_type = EventStep.StepType.CALL_METHOD
	step_done.exec_mode = EventStep.ExecMode.SEQUENTIAL
	step_done.target_path = seq.get_path_to(completion)
	step_done.method_name = &"mark_complete"
	seq.steps = [step_unlock, step_open, step_drop, step_done]

	var relay: MockPoweredRelay = MockPoweredRelay.new()
	relay.name = "PoweredRelay"
	relay.chained_sequencer = seq
	root_arena.add_child(relay)

	var tx: OutputTransmitter3D = OutputTransmitter3D.new()
	tx.name = "ButtonTransmitter"
	var btn: LogicButton = LogicButton.new()
	btn.name = "TriggerButton"
	var cap: Node3D = Node3D.new()
	cap.name = "PressableCap"
	btn.add_child(cap)
	btn.pressable_part = cap
	var interact_comp: InteractComponent = InteractComponent.new()
	interact_comp.name = "InteractComponent"
	btn.add_child(interact_comp)
	btn.add_child(tx)
	btn.transmitter = tx
	btn.targets = [relay]
	root_arena.add_child(btn)

	watch_signals(tx)
	watch_signals(door)

	var dummy_player: CharacterBody3D = CharacterBody3D.new()
	add_child_autofree(dummy_player)
	interact_comp.interact_with(dummy_player)

	await get_tree().process_frame
	assert_signal_emitted(tx, "activated")
	assert_eq(relay.power_on_count, 1, "Transmitter must energize relay once.")
	assert_false(door.is_locked, "Sequencer must unlock FenceDoor.")
	assert_true(door.is_open, "Sequencer must open FenceDoor.")
	assert_eq(completion.completed_count, 0, "Final step must wait for DropLadder.extended.")

	await wait_seconds(0.50)
	assert_true(ladder.is_extended(), "DropLadder must finish extending.")
	assert_eq(completion.completed_count, 1, "Final step must fire after DropLadder extends.")


## Verifies LogicButton global event broadcast and blocked-state suppression.
func test_button_global_event_and_blocked_state_guard() -> void:
	var tx: OutputTransmitter3D = OutputTransmitter3D.new()
	tx.name = "Transmitter"
	var relay: MockPoweredRelay = MockPoweredRelay.new()
	add_child_autofree(relay)

	var btn: LogicButton = LogicButton.new()
	btn.name = "GlobalEventButton"
	btn.global_event_name = "sector_power_restored"
	var cap: Node3D = Node3D.new()
	cap.name = "PressableCap"
	btn.add_child(cap)
	btn.pressable_part = cap
	var interact_comp: InteractComponent = InteractComponent.new()
	interact_comp.name = "InteractComponent"
	btn.add_child(interact_comp)
	btn.add_child(tx)
	btn.transmitter = tx
	btn.targets = [relay]
	add_child_autofree(btn)

	watch_signals(Events)

	var dummy_player: CharacterBody3D = CharacterBody3D.new()
	add_child_autofree(dummy_player)

	btn.button_state = LogicButton.ButtonState.BLOCKED
	interact_comp.interact_with(dummy_player)
	assert_eq(relay.power_on_count, 0, "Blocked button must not fire transmitter.")
	assert_signal_not_emitted(Events, "level_event_triggered")

	btn.can_press = true
	btn.button_state = LogicButton.ButtonState.READY
	interact_comp.interact_with(dummy_player)
	assert_eq(relay.power_on_count, 1, "Ready button must energize relay.")
	assert_signal_emitted_with_parameters(
		Events, "level_event_triggered", ["sector_power_restored", true]
	)
