## Unit tests for Event Sequencer hardening, undo/redo, I/O checks, and door power hooks.
class_name TestEventSequencerHardening
extends GutTest

const DOOR_SLIDE_SCENE: PackedScene = preload("res://interactables/door_slide.tscn")
const DOUBLE_SLIDING_DOORS_SCENE: PackedScene = preload(
	"res://interactables/double_sliding_doors.tscn"
)


## Mock target node exposing a single method, property, and signal for validation tests.
class MockIoTarget:
	extends Node3D

	## Emitted when target activates.
	signal triggered

	## Sample script property for PROPERTY_COMPARE and SET_PROPERTY tests.
	var is_ready: bool = false

	## Number of times [method ping] was called.
	var ping_calls: int = 0

	## Valid test method.
	func ping() -> void:
		ping_calls += 1


## Scene root container created fresh before each test.
var _scene_root: Node3D = null


## Creates a clean scene container before each test.
func before_each() -> void:
	_scene_root = Node3D.new()
	_scene_root.name = "TestSceneRoot"
	add_child_autofree(_scene_root)


## Clears references after each test.
func after_each() -> void:
	_scene_root = null


## Verifies OutputTransmitter3D opens and closes IndustrialDoor while keeping manual lock behavior.
func test_industrial_door_power_hooks() -> void:
	var door: IndustrialDoor = IndustrialDoor.new()
	door.name = "TestIndustrialDoor"
	door.is_locked = true
	_scene_root.add_child(door)

	var tx: OutputTransmitter3D = OutputTransmitter3D.new()
	tx.name = "DoorTransmitter"
	tx.targets = [door]
	_scene_root.add_child(tx)

	assert_true(
		OutputTransmitter3D.is_target_compatible(door),
		"IndustrialDoor must be recognized as compatible with OutputTransmitter3D."
	)
	assert_false(door.is_open, "IndustrialDoor should start closed.")

	# Manual interact on locked door must remain rejected.
	door.interact(null)
	assert_false(door.is_open, "Manual interact on locked IndustrialDoor must remain rejected.")

	# Transmitter power_on / power_off must open and close the door.
	tx.power_on()
	assert_true(door.is_open, "OutputTransmitter3D.power_on() must open IndustrialDoor.")

	tx.power_off()
	assert_false(door.is_open, "OutputTransmitter3D.power_off() must close IndustrialDoor.")


## Verifies OutputTransmitter3D opens and holds DoorSlide open until power_off().
func test_door_slide_power_hooks() -> void:
	var door: DoorSlide = DOOR_SLIDE_SCENE.instantiate() as DoorSlide
	door.name = "TestDoorSlide"
	_scene_root.add_child(door)

	var tx: OutputTransmitter3D = OutputTransmitter3D.new()
	tx.name = "SlideTransmitter"
	tx.targets = [door]
	_scene_root.add_child(tx)

	assert_true(
		OutputTransmitter3D.is_target_compatible(door),
		"DoorSlide must be recognized as compatible with OutputTransmitter3D."
	)
	assert_false(door.is_open, "DoorSlide should start closed.")

	tx.power_on()
	assert_true(door._is_powered, "DoorSlide must record powered state on power_on().")
	assert_true(
		door.is_moving or door.is_open,
		"DoorSlide must begin opening on OutputTransmitter3D power_on()."
	)

	tx.power_off()
	assert_false(door._is_powered, "DoorSlide must clear powered state on power_off().")


## Verifies OutputTransmitter3D opens and closes DoubleSlidingDoors cleanly.
func test_double_sliding_doors_power_hooks() -> void:
	var doors: DoubleSlidingDoors = DOUBLE_SLIDING_DOORS_SCENE.instantiate() as DoubleSlidingDoors
	doors.name = "TestDoubleSlidingDoors"
	_scene_root.add_child(doors)

	var tx: OutputTransmitter3D = OutputTransmitter3D.new()
	tx.name = "DoubleDoorTransmitter"
	tx.targets = [doors]
	_scene_root.add_child(tx)

	assert_true(
		OutputTransmitter3D.is_target_compatible(doors),
		"DoubleSlidingDoors must be recognized as compatible with OutputTransmitter3D."
	)
	assert_eq(
		doors.current_state,
		DoubleSlidingDoors.State.CLOSED,
		"DoubleSlidingDoors should start CLOSED."
	)

	tx.power_on()
	assert_eq(
		doors.current_state,
		DoubleSlidingDoors.State.RIGHT_OPEN,
		"OutputTransmitter3D.power_on() must open DoubleSlidingDoors."
	)

	tx.power_off()
	assert_eq(
		doors.current_state,
		DoubleSlidingDoors.State.CLOSED,
		"OutputTransmitter3D.power_off() must close DoubleSlidingDoors."
	)


## Verifies runtime hardening safely skips missing targets, methods, properties, and signals.
func test_runtime_hardening_guards_invalid_links() -> void:
	var trigger: EventSequenceTrigger = EventSequenceTrigger.new()
	trigger.name = "HardenedTrigger"
	_scene_root.add_child(trigger)

	var target: MockIoTarget = MockIoTarget.new()
	target.name = "MockTarget"
	_scene_root.add_child(target)

	# Unresolved target path must not crash or mark has_fired.
	var missing_target_step: EventStep = EventStep.new()
	missing_target_step.step_type = EventStep.StepType.CALL_METHOD
	missing_target_step.target_path = NodePath("../DoesNotExist")
	missing_target_step.method_name = &"ping"
	missing_target_step.execute(trigger, null)
	assert_false(
		missing_target_step.has_fired,
		"Step with unresolved target_path must return early without firing."
	)

	# Nonexistent method must not crash and must not invoke ping().
	var missing_method_step: EventStep = EventStep.new()
	missing_method_step.step_type = EventStep.StepType.CALL_METHOD
	missing_method_step.target_path = NodePath("../MockTarget")
	missing_method_step.method_name = &"nonexistent_method"
	missing_method_step.execute(trigger, null)
	assert_eq(target.ping_calls, 0, "Nonexistent method must not invoke unrelated methods.")

	# Nonexistent property must not crash or modify valid properties.
	var missing_prop_step: EventStep = EventStep.new()
	missing_prop_step.step_type = EventStep.StepType.SET_PROPERTY
	missing_prop_step.target_path = NodePath("../MockTarget")
	missing_prop_step.method_name = &"nonexistent_prop"
	missing_prop_step.parameter = "true"
	missing_prop_step.execute(trigger, null)
	assert_false(
		target.is_ready, "Setting nonexistent property must leave other properties intact."
	)

	# Invalid signal source and missing signal must not crash or connect.
	trigger.signal_source_path = NodePath("../MockTarget")
	trigger.trigger_signal_name = &"nonexistent_signal"
	trigger.trigger_mode = EventSequenceTrigger.TriggerMode.NODE_SIGNAL
	assert_null(
		trigger._connected_signal_source, "Missing signal must not leave a connected signal source."
	)

	# OutputTransmitter3D with an incompatible target + valid target still powers valid target.
	var plain_node: Node3D = Node3D.new()
	plain_node.name = "PlainProp"
	_scene_root.add_child(plain_node)
	assert_false(
		OutputTransmitter3D.is_target_compatible(plain_node),
		"Plain Node3D without power hooks must be reported incompatible."
	)

	var door: IndustrialDoor = IndustrialDoor.new()
	door.name = "ValidDoor"
	_scene_root.add_child(door)

	var tx: OutputTransmitter3D = OutputTransmitter3D.new()
	tx.name = "MixedTransmitter"
	tx.targets = [plain_node, door]
	_scene_root.add_child(tx)
	tx.power_on()
	assert_true(door.is_open, "Valid target must still energize alongside an incompatible target.")
	tx.power_off()
	assert_false(door.is_open, "Valid target must still de-energize cleanly.")


## Verifies EventSequencerDock routes edits through UndoRedo and restores data and UI state.
func test_dock_undo_redo_restores_data_and_ui() -> void:
	var trigger: EventSequenceTrigger = EventSequenceTrigger.new()
	trigger.name = "UndoTrigger"
	_scene_root.add_child(trigger)

	var dock: EventSequencerDock = EventSequencerDock.new()
	add_child_autofree(dock)

	var ur: UndoRedo = UndoRedo.new()
	dock.set_undo_redo(ur)
	dock.inspect_trigger(trigger, _scene_root)

	# Add a step and verify undo/redo.
	dock._on_add_sequence_pressed()
	assert_eq(trigger.steps.size(), 1, "Add Step must append a step.")
	assert_eq(dock.active_editing_idx, 0, "Add Step must select new step.")

	# Edit step delay and verify undo/redo.
	dock._on_delay_changed(2.5)
	assert_almost_eq(trigger.steps[0].delay, 2.5, 0.001, "Delay edit must update step.")

	ur.undo()
	assert_almost_eq(trigger.steps[0].delay, 0.0, 0.001, "Undo must restore previous delay.")

	ur.redo()
	assert_almost_eq(trigger.steps[0].delay, 2.5, 0.001, "Redo must reapply delay.")

	# Delete step and verify undo restores the deleted step.
	dock._on_delete_step_pressed()
	assert_eq(trigger.steps.size(), 0, "Delete Step must remove the step.")
	ur.undo()
	assert_eq(trigger.steps.size(), 1, "Undo must restore the deleted step.")
	assert_almost_eq(trigger.steps[0].delay, 2.5, 0.001, "Restored step must keep its delay.")

	# Add condition, edit value, and verify undo/redo.
	dock._on_add_condition_pressed()
	assert_eq(trigger.conditions.size(), 1, "Add Condition must append a condition.")
	dock._on_cond_val_changed("42")
	assert_eq(trigger.conditions[0].compare_value, "42", "Condition value edit must apply.")
	ur.undo()
	assert_eq(trigger.conditions[0].compare_value, "true", "Undo must restore condition value.")
	ur.undo()
	assert_eq(trigger.conditions.size(), 0, "Undo must remove added condition.")
	ur.redo()
	assert_eq(trigger.conditions.size(), 1, "Redo must restore added condition.")

	# Trigger-level toggle undo/redo.
	var initial_once: bool = trigger.trigger_once
	dock._on_trigger_once_toggled(not initial_once)
	assert_eq(trigger.trigger_once, not initial_once, "Trigger Once toggle must apply.")
	ur.undo()
	assert_eq(trigger.trigger_once, initial_once, "Undo must restore Trigger Once.")
	assert_eq(
		dock._chk_trigger_once.button_pressed,
		initial_once,
		"Undo must sync Trigger Once checkbox UI."
	)
	ur.free()


## Verifies live link validation highlights broken condition, step, and signal source rows in red.
func test_dock_live_validation_highlights_broken_links() -> void:
	var trigger: EventSequenceTrigger = EventSequenceTrigger.new()
	trigger.name = "ValidationTrigger"
	_scene_root.add_child(trigger)

	var target: MockIoTarget = MockIoTarget.new()
	target.name = "DoorTarget"
	_scene_root.add_child(target)

	var bad_cond: EventCondition = EventCondition.new()
	bad_cond.cond_type = EventCondition.CondType.PROPERTY_COMPARE
	bad_cond.target_path = NodePath("../DoorTarget")
	bad_cond.property_name = &"missing_prop"
	trigger.conditions = [bad_cond]

	var bad_step: EventStep = EventStep.new()
	bad_step.step_type = EventStep.StepType.CALL_METHOD
	bad_step.target_path = NodePath("../RenamedDoor")
	bad_step.method_name = &"power_on"
	trigger.steps = [bad_step]

	trigger.trigger_mode = EventSequenceTrigger.TriggerMode.NODE_SIGNAL
	trigger.signal_source_path = NodePath("../DoorTarget")
	trigger.trigger_signal_name = &"missing_signal"

	var dock: EventSequencerDock = EventSequencerDock.new()
	add_child_autofree(dock)
	dock.inspect_trigger(trigger, _scene_root)

	var cond_root: TreeItem = dock._cond_tree.get_root()
	assert_not_null(cond_root, "Conditions tree root must exist.")
	var cond_item: TreeItem = cond_root.get_first_child()
	assert_not_null(cond_item, "Condition row must exist.")
	assert_eq(
		cond_item.get_custom_color(0),
		EventSequencerDock.COLOR_ERROR,
		"Broken condition row must be highlighted in red."
	)
	assert_true(
		cond_item.get_tooltip_text(0).contains("missing_prop"),
		"Broken condition tooltip must name the missing property."
	)

	var step_root: TreeItem = dock._tree_view.get_root()
	assert_not_null(step_root, "Steps tree root must exist.")
	var step_item: TreeItem = step_root.get_first_child()
	assert_not_null(step_item, "Step row must exist.")
	assert_eq(
		step_item.get_custom_color(0),
		EventSequencerDock.COLOR_ERROR,
		"Broken step row must be highlighted in red."
	)
	assert_true(
		step_item.get_tooltip_text(0).contains("RenamedDoor"),
		"Broken step tooltip must name the missing target path."
	)

	assert_true(
		dock._trigger_sig_opt.has_theme_color_override(&"font_color"),
		"Missing trigger signal dropdown must be highlighted in red."
	)
	assert_true(
		dock._trigger_sig_opt.tooltip_text.contains("missing_signal"),
		"Missing trigger signal tooltip must name the missing signal."
	)


## Verifies Check Scene I/O detects broken triggers and incompatible transmitter targets.
func test_check_scene_io_detects_broken_triggers_and_incompatible_transmitters() -> void:
	var valid_door: IndustrialDoor = IndustrialDoor.new()
	valid_door.name = "ValidDoor"
	_scene_root.add_child(valid_door)

	var plain_mesh: Node3D = Node3D.new()
	plain_mesh.name = "StaticCrate"
	_scene_root.add_child(plain_mesh)

	var tx: OutputTransmitter3D = OutputTransmitter3D.new()
	tx.name = "LeverTransmitter"
	tx.targets = [valid_door, plain_mesh]
	_scene_root.add_child(tx)

	var trigger: EventSequenceTrigger = EventSequenceTrigger.new()
	trigger.name = "BrokenTrigger"
	var broken_step: EventStep = EventStep.new()
	broken_step.step_type = EventStep.StepType.CALL_METHOD
	broken_step.target_path = NodePath("../GhostNode")
	broken_step.method_name = &"open"
	trigger.steps = [broken_step]
	_scene_root.add_child(trigger)

	var dock: EventSequencerDock = EventSequencerDock.new()
	add_child_autofree(dock)

	var issues: Array[Dictionary] = dock.run_scene_io_check(_scene_root)
	assert_eq(
		issues.size(), 2, "Check Scene I/O must report 1 broken step and 1 incompatible target."
	)
	assert_eq(
		dock._tabs.current_tab,
		EventSequencerDock.TAB_IO_CHECK,
		"Running Check Scene I/O must switch to the I/O Check tab."
	)


## Verifies Inputs view lists incoming triggers and transmitters for a selected target.
func test_inputs_view_lists_incoming_triggers_and_transmitters() -> void:
	var door: IndustrialDoor = IndustrialDoor.new()
	door.name = "TargetDoor"
	_scene_root.add_child(door)

	var tx: OutputTransmitter3D = OutputTransmitter3D.new()
	tx.name = "WallLeverTx"
	tx.targets = [door]
	_scene_root.add_child(tx)

	var trigger: EventSequenceTrigger = EventSequenceTrigger.new()
	trigger.name = "DoorOpenTrigger"
	var step: EventStep = EventStep.new()
	step.step_type = EventStep.StepType.CALL_METHOD
	step.target_path = NodePath("../TargetDoor")
	step.method_name = &"power_on"
	trigger.steps = [step]
	_scene_root.add_child(trigger)

	var dock: EventSequencerDock = EventSequencerDock.new()
	add_child_autofree(dock)
	dock.inspect_node(door, _scene_root)

	assert_eq(
		dock.get_incoming_link_count(),
		2,
		"Inputs view must find both the EventSequenceTrigger and OutputTransmitter3D targeting the door."
	)
	assert_true(
		dock.should_auto_show(),
		"Selecting a node with incoming links must signal should_auto_show() == true."
	)
	assert_eq(
		dock._tabs.current_tab,
		EventSequencerDock.TAB_INPUTS,
		"Selecting a non-trigger Node3D must switch the dock to the Inputs tab."
	)
