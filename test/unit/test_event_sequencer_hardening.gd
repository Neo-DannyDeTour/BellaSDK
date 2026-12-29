## Unit tests for Event Sequencer hardening, undo/redo, I/O checks, and door power hooks.
class_name TestEventSequencerHardening
extends GutTest

const DOOR_SLIDE_SCENE: PackedScene = preload("res://interactables/door_slide.tscn")
const DOUBLE_SLIDING_DOORS_SCENE: PackedScene = preload(
	"res://interactables/double_sliding_doors.tscn"
)


## Mock target node exposing a single method and property for validation tests.
class MockIoTarget:
	extends Node3D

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


## Verifies VSeparators sit between add/delete buttons and delete buttons disable without selection.
func test_dock_toolbar_separators_and_delete_button_states() -> void:
	var trigger: EventSequenceTrigger = EventSequenceTrigger.new()
	trigger.name = "ToolbarTrigger"
	_scene_root.add_child(trigger)

	var dock: EventSequencerDock = EventSequencerDock.new()
	add_child_autofree(dock)

	var ur: UndoRedo = UndoRedo.new()
	dock.set_undo_redo(ur)

	# Both delete buttons start disabled before any trigger or row is selected.
	assert_true(
		dock._del_cond_btn.disabled,
		"Condition delete button must start disabled with no trigger selected."
	)
	assert_true(
		dock._del_step_btn.disabled,
		"Step delete button must start disabled with no trigger selected."
	)

	# Verify a VSeparator directly separates + Cond from - Del and + Add Step from - Delete.
	var cond_bar: Node = dock._del_cond_btn.get_parent()
	var del_cond_idx: int = dock._del_cond_btn.get_index()
	assert_true(
		del_cond_idx >= 2, "Condition toolbar must have + Cond and a separator before - Del."
	)
	var cond_sep: Node = cond_bar.get_child(del_cond_idx - 1)
	var add_cond_btn: Button = cond_bar.get_child(del_cond_idx - 2) as Button
	assert_true(cond_sep is VSeparator, "VSeparator must sit between + Cond and - Del.")
	assert_not_null(add_cond_btn, "+ Cond button must precede the condition separator.")
	assert_eq(add_cond_btn.text, "+ Cond", "Button before condition separator must be + Cond.")

	var step_bar: Node = dock._del_step_btn.get_parent()
	var del_step_idx: int = dock._del_step_btn.get_index()
	assert_true(
		del_step_idx >= 2, "Steps toolbar must have + Add Step and a separator before - Delete."
	)
	var step_sep: Node = step_bar.get_child(del_step_idx - 1)
	var add_step_btn: Button = step_bar.get_child(del_step_idx - 2) as Button
	assert_true(step_sep is VSeparator, "VSeparator must sit between + Add Step and - Delete.")
	assert_not_null(add_step_btn, "+ Add Step button must precede the step separator.")
	assert_eq(add_step_btn.text, "+ Add Step", "Button before step separator must be + Add Step.")

	# Empty trigger keeps both delete buttons disabled.
	dock.inspect_trigger(trigger, _scene_root)
	assert_true(
		dock._del_cond_btn.disabled,
		"Condition delete button must stay disabled when trigger has no conditions."
	)
	assert_true(
		dock._del_step_btn.disabled,
		"Step delete button must stay disabled when trigger has no steps."
	)

	# Adding rows selects them and enables both delete buttons.
	dock._on_add_condition_pressed()
	dock._on_add_sequence_pressed()
	assert_false(
		dock._del_cond_btn.disabled,
		"Condition delete button must enable when a condition row is selected."
	)
	assert_false(
		dock._del_step_btn.disabled, "Step delete button must enable when a step row is selected."
	)

	# Clicking empty tree space clears selection and disables delete buttons.
	dock._on_cond_nothing_selected()
	dock._on_step_nothing_selected()
	assert_eq(dock.active_cond_idx, -1, "nothing_selected must clear active_cond_idx.")
	assert_eq(dock.active_editing_idx, -1, "nothing_selected must clear active_editing_idx.")
	assert_true(
		dock._del_cond_btn.disabled,
		"Condition delete button must disable when condition selection is cleared."
	)
	assert_true(
		dock._del_step_btn.disabled,
		"Step delete button must disable when step selection is cleared."
	)

	# Re-inspecting selects row 0; deleting removes it and disables; undo restores and re-enables.
	dock.inspect_trigger(trigger, _scene_root)
	assert_false(dock._del_step_btn.disabled, "Inspecting populated trigger must enable - Delete.")
	dock._on_delete_step_pressed()
	assert_true(
		dock._del_step_btn.disabled, "Step delete button must disable after deleting the last step."
	)
	ur.undo()
	assert_false(
		dock._del_step_btn.disabled,
		"Undo restoring the step must re-enable the step delete button."
	)
	ur.free()


## Verifies compound dropdown changes restore all overwritten fields in a single undo step.
func test_dock_compound_undo_restores_all_overwritten_fields() -> void:
	var trigger: EventSequenceTrigger = EventSequenceTrigger.new()
	trigger.name = "CompoundTrigger"
	_scene_root.add_child(trigger)

	var target: MockIoTarget = MockIoTarget.new()
	target.name = "TargetNode"
	_scene_root.add_child(target)

	var step: EventStep = EventStep.new()
	step.step_type = EventStep.StepType.CALL_METHOD
	step.target_path = NodePath("../TargetNode")
	step.method_name = &"ping"
	step.parameter = "custom_arg"
	step.angle_deg = 45.0
	step.distance = 9.5
	step.duration = 3.25
	step.fade_hold_duration = 4.5
	trigger.steps = [step]

	var dock: EventSequencerDock = EventSequencerDock.new()
	add_child_autofree(dock)

	var ur: UndoRedo = UndoRedo.new()
	dock.set_undo_redo(ur)
	dock.inspect_trigger(trigger, _scene_root)

	# Switching step type to PUSH_PLAYER overwrites method_name, parameter, and numeric fields.
	dock._on_type_opt_selected(int(EventStep.StepType.PUSH_PLAYER))
	assert_eq(step.step_type, EventStep.StepType.PUSH_PLAYER, "Step type must switch.")
	assert_eq(step.method_name, &"", "Step type change must clear method_name.")
	assert_eq(step.parameter, "", "Step type change must clear parameter.")
	assert_almost_eq(step.angle_deg, 22.0, 0.001, "PUSH_PLAYER must set default angle_deg.")
	assert_almost_eq(step.distance, 1.2, 0.001, "PUSH_PLAYER must set default distance.")

	# One undo must restore every overwritten field atomically.
	ur.undo()
	assert_eq(
		step.step_type, EventStep.StepType.CALL_METHOD, "One undo must restore prior step_type."
	)
	assert_eq(step.method_name, &"ping", "One undo must restore cleared method_name.")
	assert_eq(step.parameter, "custom_arg", "One undo must restore cleared parameter.")
	assert_almost_eq(step.angle_deg, 45.0, 0.001, "One undo must restore angle_deg.")
	assert_almost_eq(step.distance, 9.5, 0.001, "One undo must restore distance.")
	assert_almost_eq(step.duration, 3.25, 0.001, "One undo must restore duration.")
	assert_almost_eq(
		step.fade_hold_duration, 4.5, 0.001, "One undo must restore fade_hold_duration."
	)

	# Changing action dropdown clears parameter; one undo must restore both method and parameter.
	dock._action_opt.clear()
	dock._action_opt.add_item("other_method", 0)
	dock._action_opt.set_item_metadata(0, {"name": "other_method"})
	dock._on_action_opt_selected(0)
	assert_eq(step.method_name, &"other_method", "Action dropdown must update method_name.")
	assert_eq(step.parameter, "", "Action dropdown must clear parameter.")

	ur.undo()
	assert_eq(step.method_name, &"ping", "One undo must restore prior method_name.")
	assert_eq(step.parameter, "custom_arg", "One undo must restore cleared parameter.")
	ur.free()


## Verifies MERGE_ENDS coalesces consecutive text and numeric edits into one undo step.
func test_dock_merge_ends_coalesces_consecutive_text_and_numeric_edits() -> void:
	var trigger: EventSequenceTrigger = EventSequenceTrigger.new()
	trigger.name = "MergeTrigger"
	_scene_root.add_child(trigger)

	var cond: EventCondition = EventCondition.new()
	cond.compare_value = "start"
	trigger.conditions = [cond]

	var step: EventStep = EventStep.new()
	step.parameter = "init"
	step.delay = 0.0
	trigger.steps = [step]

	var dock: EventSequencerDock = EventSequencerDock.new()
	add_child_autofree(dock)

	var ur: UndoRedo = UndoRedo.new()
	dock.set_undo_redo(ur)
	dock.inspect_trigger(trigger, _scene_root)

	# Rapid LineEdit typing on step parameter should merge into a single undo entry.
	dock._on_param_string_changed("h")
	dock._on_param_string_changed("he")
	dock._on_param_string_changed("hello")
	assert_eq(step.parameter, "hello", "Final typed parameter must be applied.")
	ur.undo()
	assert_eq(
		step.parameter, "init", "One undo must revert all consecutive MERGE_ENDS parameter edits."
	)

	# Rapid SpinBox scrubbing on delay should merge into a single undo entry.
	dock._on_delay_changed(0.5)
	dock._on_delay_changed(1.0)
	dock._on_delay_changed(2.75)
	assert_almost_eq(step.delay, 2.75, 0.001, "Final scrubbed delay must be applied.")
	ur.undo()
	assert_almost_eq(
		step.delay, 0.0, 0.001, "One undo must revert all consecutive MERGE_ENDS delay edits."
	)

	# Rapid LineEdit typing on condition compare_value should merge into a single undo entry.
	dock._on_cond_val_changed("1")
	dock._on_cond_val_changed("12")
	dock._on_cond_val_changed("123")
	assert_eq(cond.compare_value, "123", "Final condition value must be applied.")
	ur.undo()
	assert_eq(
		cond.compare_value,
		"start",
		"One undo must revert all consecutive MERGE_ENDS condition value edits."
	)
	ur.free()


## Verifies reorder and delete preserve resource instances and null undo manager works safely.
func test_dock_reorder_and_delete_preserve_instances_and_null_undo_fallback() -> void:
	var trigger: EventSequenceTrigger = EventSequenceTrigger.new()
	trigger.name = "InstanceTrigger"
	_scene_root.add_child(trigger)

	var step_a: EventStep = EventStep.new()
	step_a.parameter = "A"
	var step_b: EventStep = EventStep.new()
	step_b.parameter = "B"
	trigger.steps = [step_a, step_b]

	var cond_a: EventCondition = EventCondition.new()
	cond_a.compare_value = "CA"
	trigger.conditions = [cond_a]

	var dock: EventSequencerDock = EventSequencerDock.new()
	add_child_autofree(dock)

	var ur: UndoRedo = UndoRedo.new()
	dock.set_undo_redo(ur)
	dock.inspect_trigger(trigger, _scene_root)

	# Reorder step 0 down to index 1, then undo and verify exact instances are preserved.
	dock._on_move_step_pressed(1)
	assert_same(trigger.steps[0], step_b, "Step B must move to index 0.")
	assert_same(trigger.steps[1], step_a, "Step A must move to index 1.")
	assert_eq(dock.active_editing_idx, 1, "Selection must follow moved step.")

	ur.undo()
	assert_same(trigger.steps[0], step_a, "Undo reorder must preserve exact Step A instance.")
	assert_same(trigger.steps[1], step_b, "Undo reorder must preserve exact Step B instance.")
	assert_eq(dock.active_editing_idx, 0, "Undo reorder must restore prior selection index.")

	# Delete condition and undo must preserve exact EventCondition instance.
	dock._on_del_condition_pressed()
	assert_eq(trigger.conditions.size(), 0, "Delete must remove condition.")
	ur.undo()
	assert_eq(trigger.conditions.size(), 1, "Undo must restore deleted condition.")
	assert_same(
		trigger.conditions[0], cond_a, "Undo delete must preserve exact EventCondition instance."
	)
	ur.free()

	# Null undo manager fallback must apply edits safely without errors.
	dock.set_undo_redo(null)
	dock._on_delay_changed(3.5)
	assert_almost_eq(
		step_a.delay, 3.5, 0.001, "Null undo manager fallback must still apply property edits."
	)
	dock._on_add_sequence_pressed()
	assert_eq(trigger.steps.size(), 3, "Null undo manager fallback must still append steps.")


## Verifies Pin keeps the trigger, selections, and Sequence tab open across node selections.
func test_dock_pin_keeps_trigger_and_sequence_open_across_selections() -> void:
	var trigger: EventSequenceTrigger = EventSequenceTrigger.new()
	trigger.name = "PinnedTrigger"
	var cond_a: EventCondition = EventCondition.new()
	var cond_b: EventCondition = EventCondition.new()
	trigger.conditions = [cond_a, cond_b]
	var step_a: EventStep = EventStep.new()
	var step_b: EventStep = EventStep.new()
	trigger.steps = [step_a, step_b]
	_scene_root.add_child(trigger)

	var other_trigger: EventSequenceTrigger = EventSequenceTrigger.new()
	other_trigger.name = "OtherTrigger"
	_scene_root.add_child(other_trigger)

	var target_node: MockIoTarget = MockIoTarget.new()
	target_node.name = "TargetDoor"
	_scene_root.add_child(target_node)

	var dock: EventSequencerDock = EventSequencerDock.new()
	add_child_autofree(dock)

	assert_false(
		dock._pin_trigger_btn.visible, "Pin button must be hidden before any trigger is inspected."
	)

	dock.inspect_trigger(trigger, _scene_root)
	dock.active_cond_idx = 1
	dock.active_editing_idx = 1
	assert_true(
		dock._pin_trigger_btn.visible, "Pin button must be visible when a trigger is inspected."
	)
	assert_false(dock.is_pinned(), "Pin must start off.")

	dock._pin_trigger_btn.button_pressed = true
	assert_true(dock.is_pinned(), "Toggling Pin button must pin current_trigger.")

	# Selecting a non-trigger Node3D, another trigger, or null must keep Sequence state intact.
	dock.inspect_node(target_node, _scene_root)
	assert_same(
		dock.current_trigger, trigger, "Pinned dock must keep current_trigger on Node3D select."
	)
	assert_eq(dock.active_cond_idx, 1, "Pinned dock must preserve active_cond_idx.")
	assert_eq(dock.active_editing_idx, 1, "Pinned dock must preserve active_editing_idx.")
	assert_eq(
		dock._tabs.current_tab,
		EventSequencerDock.TAB_SEQUENCE,
		"Pinned dock must stay on TAB_SEQUENCE."
	)
	assert_true(dock._content_split.visible, "Pinned dock must keep editing panes visible.")
	assert_true(dock.should_auto_show(), "Pinned dock must keep should_auto_show() == true.")
	assert_true(dock._pin_trigger_btn.visible, "Pin button must stay visible while pinned.")

	dock.inspect_trigger(other_trigger, _scene_root)
	assert_same(
		dock.current_trigger, trigger, "Pinned dock must keep current_trigger on trigger select."
	)

	dock.inspect_node(null, _scene_root)
	assert_same(
		dock.current_trigger, trigger, "Pinned dock must keep current_trigger on null select."
	)

	# Unpinning must restore normal non-trigger Inputs tab behavior.
	dock._pin_trigger_btn.button_pressed = false
	assert_false(dock.is_pinned(), "Toggling Pin button off must unpin.")
	dock.inspect_node(target_node, _scene_root)
	assert_null(
		dock.current_trigger,
		"Unpinned dock must clear current_trigger when inspecting a non-trigger Node3D."
	)
	assert_eq(
		dock._tabs.current_tab,
		EventSequencerDock.TAB_INPUTS,
		"Unpinned dock must switch to TAB_INPUTS for a non-trigger Node3D."
	)
	assert_false(
		dock._pin_trigger_btn.visible,
		"Pin button must hide when no trigger is inspected or pinned."
	)


## Verifies multi-select filtering and Undo/Redo across all four Use Selected handlers.
func test_dock_use_selected_multi_select_and_undo_redo() -> void:
	var trigger: EventSequenceTrigger = EventSequenceTrigger.new()
	trigger.name = "MultiSelectTrigger"
	trigger.trigger_mode = EventSequenceTrigger.TriggerMode.NODE_SIGNAL
	var cond: EventCondition = EventCondition.new()
	trigger.conditions = [cond]
	var step: EventStep = EventStep.new()
	trigger.steps = [step]
	_scene_root.add_child(trigger)

	var door: MockIoTarget = MockIoTarget.new()
	door.name = "TargetDoor"
	_scene_root.add_child(door)

	var light: MockIoTarget = MockIoTarget.new()
	light.name = "TargetLight"
	_scene_root.add_child(light)

	var unparented: Node3D = Node3D.new()
	unparented.name = "DetachedNode"
	assert_same(
		EventSequencerDock.resolve_selected_target_node([unparented, trigger, door], trigger),
		door,
		"resolve_selected_target_node must skip out-of-tree nodes and current_trigger."
	)
	assert_same(
		EventSequencerDock.resolve_selected_target_node([door, trigger], trigger),
		door,
		"resolve_selected_target_node must return first valid non-trigger node."
	)
	unparented.free()

	var dock: EventSequencerDock = EventSequencerDock.new()
	add_child_autofree(dock)
	var ur: UndoRedo = UndoRedo.new()
	dock.set_undo_redo(ur)
	dock.inspect_trigger(trigger, _scene_root)

	# Pin OFF + Ctrl-select [trigger, door]: all four Use Selected handlers must bind ../TargetDoor.
	var selected_nodes: Array[Node] = [trigger, door]
	dock.set_selected_nodes_provider(func() -> Array[Node]: return selected_nodes)

	dock._on_use_selected_source_pressed()
	assert_eq(
		trigger.signal_source_path,
		NodePath("../TargetDoor"),
		"Use Selected source must bind non-trigger node from multi-select."
	)
	ur.undo()
	assert_eq(trigger.signal_source_path, NodePath(""), "Undo must restore signal_source_path.")
	ur.redo()
	assert_eq(
		trigger.signal_source_path, NodePath("../TargetDoor"), "Redo must reapply signal source."
	)

	dock._on_use_selected_cond_pressed()
	assert_eq(
		cond.target_path,
		NodePath("../TargetDoor"),
		"Use Selected condition target must bind non-trigger node from multi-select."
	)
	ur.undo()
	assert_eq(cond.target_path, NodePath(""), "Undo must restore condition target_path.")
	ur.redo()
	assert_eq(cond.target_path, NodePath("../TargetDoor"), "Redo must reapply condition target.")

	dock._on_use_selected_target_pressed()
	assert_eq(
		step.target_path,
		NodePath("../TargetDoor"),
		"Use Selected step target must bind non-trigger node from multi-select."
	)
	ur.undo()
	assert_eq(step.target_path, NodePath(""), "Undo must restore step target_path.")
	ur.redo()
	assert_eq(step.target_path, NodePath("../TargetDoor"), "Redo must reapply step target.")

	dock._on_use_selected_param_pressed()
	assert_eq(
		step.parameter,
		"../TargetDoor",
		"Use Selected step parameter must bind non-trigger node from multi-select."
	)
	ur.undo()
	assert_eq(step.parameter, "", "Undo must restore step parameter.")
	ur.redo()
	assert_eq(step.parameter, "../TargetDoor", "Redo must reapply step parameter.")

	# Pin ON + single selection [light]: all four handlers must bind ../TargetLight.
	dock.set_pinned(true)
	selected_nodes.assign([light])
	dock.inspect_node(light, _scene_root)

	dock._on_use_selected_source_pressed()
	dock._on_use_selected_cond_pressed()
	dock._on_use_selected_target_pressed()
	dock._on_use_selected_param_pressed()
	assert_eq(
		trigger.signal_source_path,
		NodePath("../TargetLight"),
		"Pinned Use Selected source must bind newly selected target."
	)
	assert_eq(
		cond.target_path,
		NodePath("../TargetLight"),
		"Pinned Use Selected condition target must bind newly selected target."
	)
	assert_eq(
		step.target_path,
		NodePath("../TargetLight"),
		"Pinned Use Selected step target must bind newly selected target."
	)
	assert_eq(
		step.parameter,
		"../TargetLight",
		"Pinned Use Selected step param must bind newly selected target."
	)
	ur.free()


## Verifies all four Use Selected handlers reject self-selection, never write ".", and show a hint.
func test_dock_use_selected_rejects_self_selection_and_shows_hint() -> void:
	var trigger: EventSequenceTrigger = EventSequenceTrigger.new()
	trigger.name = "SelfGuardTrigger"
	trigger.trigger_mode = EventSequenceTrigger.TriggerMode.NODE_SIGNAL
	trigger.signal_source_path = NodePath("../ExistingSource")
	var cond: EventCondition = EventCondition.new()
	cond.target_path = NodePath("../ExistingCond")
	trigger.conditions = [cond]
	var step: EventStep = EventStep.new()
	step.target_path = NodePath("../ExistingStep")
	step.parameter = "existing_param"
	trigger.steps = [step]
	_scene_root.add_child(trigger)

	var valid_target: MockIoTarget = MockIoTarget.new()
	valid_target.name = "ValidTarget"
	_scene_root.add_child(valid_target)

	var dock: EventSequencerDock = EventSequencerDock.new()
	add_child_autofree(dock)
	var ur: UndoRedo = UndoRedo.new()
	dock.set_undo_redo(ur)
	dock.inspect_trigger(trigger, _scene_root)

	var selected_nodes: Array[Node] = [trigger]
	dock.set_selected_nodes_provider(func() -> Array[Node]: return selected_nodes)

	dock._on_use_selected_source_pressed()
	assert_eq(
		trigger.signal_source_path,
		NodePath("../ExistingSource"),
		"Signal source Use Selected must reject self-selection and never write '.'."
	)
	assert_true(
		dock._status_hint_label.visible,
		"Signal source self-selection must show inline status hint."
	)

	dock._clear_status_hint()
	dock._on_use_selected_cond_pressed()
	assert_eq(
		cond.target_path,
		NodePath("../ExistingCond"),
		"Condition target Use Selected must reject self-selection and never write '.'."
	)
	assert_true(
		dock._status_hint_label.visible,
		"Condition target self-selection must show inline status hint."
	)

	dock._clear_status_hint()
	dock._on_use_selected_target_pressed()
	assert_eq(
		step.target_path,
		NodePath("../ExistingStep"),
		"Step target Use Selected must reject self-selection and never write '.'."
	)
	assert_true(
		dock._status_hint_label.visible, "Step target self-selection must show inline status hint."
	)

	dock._clear_status_hint()
	dock._on_use_selected_param_pressed()
	assert_eq(
		step.parameter,
		"existing_param",
		"Step parameter Use Selected must reject self-selection and never write '.'."
	)
	assert_true(
		dock._status_hint_label.visible,
		"Step parameter self-selection must show inline status hint."
	)
	assert_eq(
		ur.get_history_count(), 0, "Rejected Use Selected clicks must not commit UndoRedo actions."
	)

	# Empty selection must also show guidance without mutating properties.
	dock._clear_status_hint()
	selected_nodes.clear()
	dock._on_use_selected_param_pressed()
	assert_eq(step.parameter, "existing_param", "Empty selection must leave step.parameter intact.")
	assert_true(
		dock._status_hint_label.visible and not dock._status_hint_label.text.is_empty(),
		"Empty selection must show non-empty inline guidance."
	)

	# Successful assignment must clear the inline hint.
	selected_nodes.assign([valid_target])
	dock._on_use_selected_param_pressed()
	assert_eq(step.parameter, "../ValidTarget", "Valid selection must bind step.parameter.")
	assert_false(
		dock._status_hint_label.visible,
		"Successful Use Selected assignment must clear the inline status hint."
	)
	ur.free()


## Verifies Pin clears automatically when the pinned trigger leaves the tree or scene changes.
func test_dock_pin_clears_on_trigger_removal_and_scene_switch() -> void:
	var trigger_a: EventSequenceTrigger = EventSequenceTrigger.new()
	trigger_a.name = "RemovableTrigger"
	_scene_root.add_child(trigger_a)

	var trigger_b: EventSequenceTrigger = EventSequenceTrigger.new()
	trigger_b.name = "SceneSwitchTrigger"
	_scene_root.add_child(trigger_b)

	var other_scene_root: Node3D = Node3D.new()
	other_scene_root.name = "OtherSceneRoot"
	add_child_autofree(other_scene_root)

	var dock: EventSequencerDock = EventSequencerDock.new()
	add_child_autofree(dock)
	dock.inspect_trigger(trigger_a, _scene_root)
	dock.set_pinned(true)
	assert_true(dock.is_pinned(), "Trigger A must be pinned.")

	# Removing and freeing Trigger A must clear Pin and current_trigger cleanly.
	_scene_root.remove_child(trigger_a)
	trigger_a.free()
	assert_false(dock.is_pinned(), "Removing pinned trigger must clear Pin state.")
	assert_null(dock.current_trigger, "Removing pinned trigger must clear current_trigger.")
	assert_false(
		dock._pin_trigger_btn.visible, "Pin button must hide after pinned trigger is removed."
	)
	assert_false(
		dock._pin_trigger_btn.button_pressed,
		"Pin button pressed state must reset after pinned trigger is removed."
	)

	# Switching edited scenes must clear Pin cleanly.
	dock.inspect_trigger(trigger_b, _scene_root)
	dock.set_pinned(true)
	assert_true(dock.is_pinned(), "Trigger B must be pinned.")
	dock.on_edited_scene_changed(other_scene_root)
	assert_false(dock.is_pinned(), "Switching edited scene must clear Pin state.")
	assert_null(dock.current_trigger, "Switching edited scene must clear stale current_trigger.")

	# Closing the edited scene (null root) must also clear Pin cleanly.
	dock.inspect_trigger(trigger_b, _scene_root)
	dock.set_pinned(true)
	dock.on_edited_scene_changed(null)
	assert_false(dock.is_pinned(), "Closing edited scene must clear Pin state.")
	assert_null(dock.current_trigger, "Closing edited scene must clear current_trigger.")
