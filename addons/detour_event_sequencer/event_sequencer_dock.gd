## Bottom panel UI for zero-code configuration of [EventSequenceTrigger] conditions and steps.
@tool
class_name EventSequencerDock
extends PanelContainer

## Node picker destination mode.
enum PickerMode {
	STEP_TARGET,
	STEP_PARAM_NODE,
	COND_TARGET,
	SIGNAL_SOURCE,
}

## Bitmask constant for Layer 2 (Player).
const MASK_PLAYER: int = 2
## Bitmask constant for Layer 3 (Interactive / Box).
const MASK_INTERACTIVE: int = 4
## Bitmask constant for Layer 4 (Debris).
const MASK_DEBRIS: int = 8
## Bitmask constant for Layer 5 (Enemies / NPC).
const MASK_ENEMIES: int = 16
## Combined mask for all standard activator layers.
const MASK_ALL: int = 30

## Display labels for [enum EventStep.StepType] rows in the sequence table.
const STEP_TYPE_LABELS: Dictionary[int, String] = {
	EventStep.StepType.CALL_METHOD: "CALL",
	EventStep.StepType.SET_PROPERTY: "SET",
	EventStep.StepType.PLAYER_LOCK: "LOCK",
	EventStep.StepType.LOOK_AT: "LOOK AT",
	EventStep.StepType.MOVE_TOWARDS: "MOVE TO",
	EventStep.StepType.MOVE_OFFSET: "OFFSET",
	EventStep.StepType.CAMERA_TILT: "TILT",
	EventStep.StepType.CAMERA_FOV: "FOV",
	EventStep.StepType.SCREEN_DRUNK: "DRUNK",
	EventStep.StepType.SCREEN_ROAR: "ROAR",
	EventStep.StepType.SCREEN_FADE: "FADE",
	EventStep.StepType.PLAY_AUDIO: "AUDIO",
	EventStep.StepType.TELEPORT_PLAYER: "TELEPORT",
	EventStep.StepType.NPC_FOLLOW: "NPC FOLLOW",
	EventStep.StepType.PUSH_PLAYER: "PUSH PLAYER",
}

## Text color used to highlight broken links, missing members, and I/O errors.
const COLOR_ERROR: Color = Color(1.0, 0.35, 0.35, 1.0)
## Subtle background tint applied to broken rows in conditions and steps trees.
const COLOR_ERROR_BG: Color = Color(0.45, 0.1, 0.1, 0.32)
## Text color used to indicate clean I/O check results.
const COLOR_OK: Color = Color(0.35, 0.9, 0.45, 1.0)
## Text color used for inline Use Selected guidance hints.
const COLOR_HINT: Color = Color(1.0, 0.8, 0.35, 1.0)
## Tab index for the trigger Sequence (Conditions + Steps) editor.
const TAB_SEQUENCE: int = 0
## Tab index for the incoming connections Inputs view.
const TAB_INPUTS: int = 1
## Tab index for the scene-wide I/O Check results list.
const TAB_IO_CHECK: int = 2

## Currently inspected trigger instance.
var current_trigger: EventSequenceTrigger = null

## Currently inspected 3D node (trigger or target entity for Inputs view).
var current_node: Node3D = null

## Currently selected condition index.
var active_cond_idx: int = -1

## Currently selected step index.
var active_editing_idx: int = -1

## Undo/Redo manager injected by [EditorPlugin] (or [UndoRedo] in unit tests).
var _undo_redo: Object = null

## Active 3D gizmo plugin updated when incoming links change.
var _gizmo_plugin: EventSequencerGizmoPlugin = null

## Cached incoming connection descriptors for [member current_node].
var _incoming_links: Array[Dictionary] = []

## Cached scene-wide I/O check issue descriptors.
var _io_check_issues: Array[Dictionary] = []

## Active target mode for the scene node picker dialog.
var _picker_mode: PickerMode = PickerMode.STEP_TARGET

## Guard preventing feedback loops during UI population.
var _updating_ui: bool = false

## Whether the dock is currently pinned to [member _pinned_trigger].
var _is_pinned: bool = false

## Trigger locked into the dock while Pin is active.
var _pinned_trigger: EventSequenceTrigger = null

## Optional callback returning selected nodes for headless unit tests.
var _selected_nodes_provider: Callable = Callable()

## Top bar label showing active trigger or node name.
var _header_label: Label = null
## Toggle button keeping the inspected trigger locked while selecting target nodes.
var _pin_trigger_btn: Button = null
## Inline status label showing guidance when Use Selected has no valid non-trigger target.
var _status_hint_label: Label = null
## Container holding trigger-only toolbar controls (hidden for non-trigger nodes).
var _trigger_controls_box: HBoxContainer = null
## Button running the scene-wide I/O validation scan.
var _check_io_btn: Button = null
## Main tabbed workspace holding Sequence, Inputs, and I/O Check views.
var _tabs: TabContainer = null
## Label summarizing the target node shown in the Inputs tab.
var _inputs_header_label: Label = null
## Button selecting the source node of the highlighted incoming connection.
var _inputs_select_btn: Button = null
## Tree displaying incoming [EventSequenceTrigger] and [OutputTransmitter3D] links.
var _inputs_tree: Tree = null
## Label displaying summary status of the last Check Scene I/O scan.
var _io_check_status_label: Label = null
## Button jumping to the source node of the highlighted I/O Check issue.
var _io_check_select_btn: Button = null
## Tree displaying broken links and incompatible transmitter targets from Check Scene I/O.
var _io_check_tree: Tree = null
## Dropdown selecting [enum EventSequenceTrigger.TriggerMode].
var _trigger_mode_opt: OptionButton = null
## Container holding volume activator layer checkboxes.
var _volume_filter_box: HBoxContainer = null
## Container holding signal source picker and signal dropdown.
var _signal_filter_box: HBoxContainer = null
## Button opening node picker for trigger signal source.
var _signal_source_btn: Button = null
## Button assigning currently selected editor node to trigger signal source.
var _use_selected_source_btn: Button = null
## Dropdown listing signals available on the trigger signal source node.
var _trigger_sig_opt: OptionButton = null
## Activator layer checkbox for Player (L2).
var _chk_player: CheckBox = null
## Activator layer checkbox for Interactive (L3).
var _chk_interactive: CheckBox = null
## Activator layer checkbox for Debris (L4).
var _chk_debris: CheckBox = null
## Activator layer checkbox for Enemies (L5).
var _chk_enemies: CheckBox = null
## Activator layer checkbox toggling all layers.
var _chk_any: CheckBox = null
## Checkbox toggling trigger_once on the active trigger.
var _chk_trigger_once: CheckBox = null

## Tree displaying pre-trigger [EventCondition] rows.
var _cond_tree: Tree = null
## Button deleting the currently selected condition row.
var _del_cond_btn: Button = null
## Scroll wrapper bounding horizontal width of condition editor controls.
var _cond_editor_scroll: ScrollContainer = null
## Container holding condition editor controls.
var _cond_editor_box: HBoxContainer = null
## Dropdown selecting [enum EventCondition.CondType].
var _cond_type_opt: OptionButton = null
## Dropdown selecting required physics layer for VOLUME_HAS_LAYER.
var _cond_layer_opt: OptionButton = null
## Checkbox targeting entering body for PROPERTY_COMPARE.
var _cond_act_chk: CheckBox = null
## Button opening node picker for condition target.
var _cond_target_btn: Button = null
## Button assigning currently selected editor node to condition target.
var _use_selected_cond_btn: Button = null
## Dropdown listing target properties for PROPERTY_COMPARE.
var _cond_prop_opt: OptionButton = null
## Dropdown selecting comparison operator for PROPERTY_COMPARE.
var _cond_op_opt: OptionButton = null
## Text field for expected condition comparison value.
var _cond_val_edit: LineEdit = null

## Tree displaying [EventStep] sequence rows.
var _tree_view: Tree = null
## Button deleting the currently selected step row.
var _del_step_btn: Button = null
## Scroll wrapper bounding horizontal width of step property editor controls.
var _detail_scroll: ScrollContainer = null
## Container holding step property editor controls.
var _detail_box: VBoxContainer = null
## Dropdown selecting [enum EventStep.ExecMode].
var _mode_opt: OptionButton = null
## Dropdown selecting [enum EventStep.StepType].
var _type_opt: OptionButton = null
## Checkbox targeting entering activator body for step execution.
var _step_act_chk: CheckBox = null
## Button opening node picker for step target.
var _target_btn: Button = null
## Button assigning currently selected editor node to step target.
var _use_selected_target_btn: Button = null
## Checkbox toggling built-in engine methods in action dropdown.
var _engine_chk: CheckBox = null
## Checkbox toggling fire_once on step.
var _fire_once_chk: CheckBox = null
## Label preceding action dropdown.
var _action_label: Label = null
## Dropdown listing script methods or properties on step target.
var _action_opt: OptionButton = null
## Label preceding active parameter input control.
var _param_label: Label = null
## String fallback input for step parameter.
var _param_edit: LineEdit = null
## Boolean checkbox input for step parameter.
var _param_bool_chk: CheckBox = null
## Enum dropdown input for step parameter.
var _param_enum_opt: OptionButton = null
## Numeric SpinBox input for step parameter.
var _param_num_spin: SpinBox = null
## Node picker button input for Object/Node step parameter.
var _param_node_btn: Button = null
## Button assigning currently selected editor node to step parameter.
var _use_selected_param_btn: Button = null

## Label preceding distance spinbox.
var _dist_label: Label = null
## SpinBox configuring MOVE_TOWARDS distance in meters.
var _dist_spin: SpinBox = null
## Label preceding Vector3 offset spinboxes.
var _offset_label: Label = null
## SpinBox configuring X offset in meters.
var _offset_x_spin: SpinBox = null
## SpinBox configuring Y offset in meters.
var _offset_y_spin: SpinBox = null
## SpinBox configuring Z offset in meters.
var _offset_z_spin: SpinBox = null
## Label preceding angle spinbox.
var _angle_label: Label = null
## SpinBox configuring CAMERA_TILT or CAMERA_FOV angle in degrees.
var _angle_spin: SpinBox = null
## Label preceding effect intensity spinbox.
var _intensity_label: Label = null
## SpinBox configuring SCREEN_DRUNK normalized intensity.
var _intensity_spin: SpinBox = null
## Label preceding audio picker button.
var _audio_label: Label = null
## Button opening audio file dialog.
var _audio_btn: Button = null
## Label preceding audio start offset spinbox.
var _audio_offset_label: Label = null
## SpinBox configuring PLAY_AUDIO seek offset in seconds.
var _audio_offset_spin: SpinBox = null
## Label preceding step duration spinbox.
var _duration_label: Label = null
## SpinBox configuring step tween or effect duration in seconds.
var _duration_spin: SpinBox = null
## Label preceding fade hold duration spinbox.
var _fade_hold_label: Label = null
## SpinBox configuring SCREEN_FADE hold duration in seconds.
var _fade_hold_spin: SpinBox = null
## Label preceding fade out duration spinbox.
var _fade_out_label: Label = null
## SpinBox configuring SCREEN_FADE fade-out duration in seconds.
var _fade_out_spin: SpinBox = null
## ColorPickerButton configuring SCREEN_FADE color.
var _fade_color_btn: ColorPickerButton = null

## Label preceding wait signal dropdown.
var _wait_sig_label: Label = null
## Dropdown listing signals on target when mode is WAIT_SIGNAL.
var _wait_sig_opt: OptionButton = null
## Label preceding wait look duration spinbox.
var _look_time_label: Label = null
## SpinBox configuring required look duration.
var _look_time_spin: SpinBox = null
## Label preceding look tolerance spinbox.
var _look_tol_label: Label = null
## SpinBox configuring look tolerance cosine threshold.
var _look_tol_spin: SpinBox = null
## SpinBox configuring step delay in seconds.
var _delay_spin: SpinBox = null

## Modal dialog for selecting scene tree nodes.
var _node_picker_dialog: ConfirmationDialog = null
## Filter search bar inside node picker dialog.
var _node_search_edit: LineEdit = null
## Tree inside modal dialog displaying current edited scene hierarchy.
var _node_picker_tree: Tree = null
## Modal file dialog for selecting [AudioStream] assets.
var _audio_file_dialog: FileDialog = null

## Split container hosting conditions and action steps panes.
var _content_split: HSplitContainer = null
## Guided onboarding panel shown when no [EventSequenceTrigger] is selected.
var _empty_state_panel: CenterContainer = null


## Builds dock layout and disables per-frame processing.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	clip_contents = true
	custom_minimum_size = Vector2(0, 220)
	_build_ui()
	_build_picker_dialog()
	_build_audio_file_dialog()
	_cond_editor_scroll.visible = false
	_detail_scroll.visible = false
	_signal_filter_box.visible = false
	refresh_view()


## Disconnects any pinned trigger signal listeners when dock exits the tree.
func _exit_tree() -> void:
	_disconnect_pinned_trigger()


## Assigns the [EditorUndoRedoManager] (or [UndoRedo] in tests) used for all dock edits.
func set_undo_redo(undo_redo: Object) -> void:
	_undo_redo = undo_redo


## Assigns the [EventSequencerGizmoPlugin] synchronized with incoming link queries.
func set_gizmo_plugin(gizmo_plugin: EventSequencerGizmoPlugin) -> void:
	_gizmo_plugin = gizmo_plugin


## Overrides editor selection lookup for headless unit tests (pass empty Callable to clear).
func set_selected_nodes_provider(provider: Callable) -> void:
	_selected_nodes_provider = provider


## Returns true when Pin is active on a valid in-tree trigger.
func is_pinned() -> bool:
	_validate_pin_state()
	return _is_pinned


## Pins or unpins [member current_trigger] so selecting other nodes preserves Sequence editing.
func set_pinned(pinned: bool) -> void:
	if pinned:
		if not is_instance_valid(current_trigger) or not current_trigger.is_inside_tree():
			_clear_pin_state()
			_sync_pin_button_ui()
			return
		if _pinned_trigger != current_trigger:
			_disconnect_pinned_trigger()
			_pinned_trigger = current_trigger
			if not _pinned_trigger.tree_exiting.is_connected(_on_pinned_trigger_tree_exiting):
				_pinned_trigger.tree_exiting.connect(_on_pinned_trigger_tree_exiting)
		_is_pinned = true
		_clear_status_hint()
		_sync_pin_button_ui()
	else:
		_clear_pin_state()
		_clear_status_hint()
		_sync_pin_button_ui()


## Clears pin state when the edited scene changes or closes and the pinned trigger is outside it.
func on_edited_scene_changed(scene_root: Node) -> void:
	var trigger_in_scene: bool = (
		is_instance_valid(current_trigger)
		and current_trigger.is_inside_tree()
		and is_instance_valid(scene_root)
		and (current_trigger == scene_root or scene_root.is_ancestor_of(current_trigger))
	)
	if _is_pinned:
		var pinned_in_scene: bool = (
			is_instance_valid(_pinned_trigger)
			and _pinned_trigger.is_inside_tree()
			and is_instance_valid(scene_root)
			and (_pinned_trigger == scene_root or scene_root.is_ancestor_of(_pinned_trigger))
		)
		if not pinned_in_scene:
			_clear_pin_state()
	if not trigger_in_scene and is_instance_valid(current_trigger):
		inspect_node(null)
	else:
		_sync_pin_button_ui()


## Returns true when the dock should auto-open for the current selection.
func should_auto_show() -> bool:
	return is_pinned() or is_instance_valid(current_trigger) or not _incoming_links.is_empty()


## Returns the number of cached incoming links targeting [member current_node].
func get_incoming_link_count() -> int:
	return _incoming_links.size()


## Binds dock to [param trigger] and refreshes tables and incoming links.
func inspect_trigger(trigger: EventSequenceTrigger, scene_root_override: Node = null) -> void:
	if is_pinned():
		return
	_clear_status_hint()
	current_trigger = trigger
	current_node = trigger
	active_cond_idx = 0 if (is_instance_valid(trigger) and trigger.conditions.size() > 0) else -1
	active_editing_idx = 0 if (is_instance_valid(trigger) and trigger.steps.size() > 0) else -1
	refresh_view()
	_refresh_incoming_links(scene_root_override)
	if is_instance_valid(_tabs) and is_instance_valid(trigger):
		_tabs.current_tab = TAB_SEQUENCE


## Binds dock to any selected [Node3D] (trigger or target entity) and refreshes incoming links.
func inspect_node(node: Node3D, scene_root_override: Node = null) -> void:
	if is_pinned():
		return
	if node is EventSequenceTrigger:
		inspect_trigger(node as EventSequenceTrigger, scene_root_override)
		return
	_clear_status_hint()
	current_trigger = null
	current_node = node
	active_cond_idx = -1
	active_editing_idx = -1
	refresh_view()
	_refresh_incoming_links(scene_root_override)
	if is_instance_valid(_tabs) and is_instance_valid(node):
		_tabs.current_tab = TAB_INPUTS


## Rebuilds toolbar, conditions table, steps table, detail drawers, and 3D gizmos.
func refresh_view() -> void:
	if not is_instance_valid(_tree_view):
		return

	_validate_pin_state()
	_updating_ui = true
	_cond_tree.clear()
	_tree_view.clear()

	if not is_instance_valid(current_trigger) or not current_trigger.is_inside_tree():
		if is_instance_valid(current_node) and current_node.is_inside_tree():
			_header_label.text = "Node: " + current_node.name
		else:
			_header_label.text = "Trigger: (None Selected)"
		if is_instance_valid(_pin_trigger_btn):
			_pin_trigger_btn.visible = false
			_pin_trigger_btn.button_pressed = false
			_pin_trigger_btn.text = "Pin"
		if is_instance_valid(_trigger_controls_box):
			_trigger_controls_box.visible = false
		if is_instance_valid(_content_split):
			_content_split.visible = false
		if is_instance_valid(_empty_state_panel):
			_empty_state_panel.visible = true
		_detail_scroll.visible = false
		_cond_editor_scroll.visible = false
		_volume_filter_box.visible = false
		_signal_filter_box.visible = false
		_update_delete_button_states()
		_updating_ui = false
		return

	if is_instance_valid(_content_split):
		_content_split.visible = true
	if is_instance_valid(_empty_state_panel):
		_empty_state_panel.visible = false

	_header_label.text = "Trigger: " + current_trigger.name + (" [Pinned]" if _is_pinned else "")
	if is_instance_valid(_pin_trigger_btn):
		_pin_trigger_btn.visible = true
		_pin_trigger_btn.button_pressed = _is_pinned
		_pin_trigger_btn.text = "Pinned" if _is_pinned else "Pin"
	if is_instance_valid(_trigger_controls_box):
		_trigger_controls_box.visible = true
	var is_signal_mode: bool = (
		current_trigger.trigger_mode == EventSequenceTrigger.TriggerMode.NODE_SIGNAL
	)
	_trigger_mode_opt.selected = int(current_trigger.trigger_mode)
	_volume_filter_box.visible = not is_signal_mode
	_signal_filter_box.visible = is_signal_mode

	var mask: int = current_trigger.activator_mask
	_chk_player.button_pressed = (mask & MASK_PLAYER) != 0
	_chk_interactive.button_pressed = (mask & MASK_INTERACTIVE) != 0
	_chk_debris.button_pressed = (mask & MASK_DEBRIS) != 0
	_chk_enemies.button_pressed = (mask & MASK_ENEMIES) != 0
	_chk_any.button_pressed = (mask & MASK_ALL) == MASK_ALL
	_chk_trigger_once.button_pressed = current_trigger.trigger_once

	if is_signal_mode:
		_refresh_signal_source_controls()

	_refresh_conditions_tree()
	_refresh_steps_tree()
	_update_delete_button_states()
	current_trigger.update_gizmos()
	_updating_ui = false


## Constructs root vertical layout, top toolbar, and tabbed Sequence / Inputs / I/O Check workspace.
func _build_ui() -> void:
	var root_vbox: VBoxContainer = VBoxContainer.new()
	root_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(root_vbox)

	_build_top_toolbar(root_vbox)

	var sep: HSeparator = HSeparator.new()
	root_vbox.add_child(sep)

	_status_hint_label = Label.new()
	_status_hint_label.name = &"StatusHintLabel"
	_status_hint_label.visible = false
	_status_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_hint_label.add_theme_color_override(&"font_color", COLOR_HINT)
	root_vbox.add_child(_status_hint_label)

	_tabs = TabContainer.new()
	_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vbox.add_child(_tabs)

	var sequence_tab: VBoxContainer = VBoxContainer.new()
	sequence_tab.name = "Sequence"
	sequence_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sequence_tab.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tabs.add_child(sequence_tab)

	_build_empty_state(sequence_tab)

	_content_split = HSplitContainer.new()
	_content_split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content_split.split_offset = 300
	sequence_tab.add_child(_content_split)

	_build_conditions_pane(_content_split)
	_build_steps_pane(_content_split)
	_build_inputs_tab(_tabs)
	_build_io_check_tab(_tabs)


## Builds guided empty-state panel shown when no [EventSequenceTrigger] is selected.
func _build_empty_state(parent: VBoxContainer) -> void:
	_empty_state_panel = CenterContainer.new()
	_empty_state_panel.name = &"EmptyStatePanel"
	_empty_state_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_empty_state_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(_empty_state_panel)

	var content_box: VBoxContainer = VBoxContainer.new()
	content_box.custom_minimum_size = Vector2(520.0, 0.0)
	content_box.add_theme_constant_override(&"separation", 6)
	_empty_state_panel.add_child(content_box)

	var title_lbl: Label = Label.new()
	title_lbl.name = &"EmptyStateTitle"
	title_lbl.text = "No EventSequenceTrigger Selected"
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_size_override(&"font_size", 15)
	content_box.add_child(title_lbl)

	var guide_lbl: Label = Label.new()
	guide_lbl.name = &"EmptyStateGuide"
	guide_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	guide_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	guide_lbl.text = (
		"Select an EventSequenceTrigger node in the Scene tree to edit its conditions and "
		+ "action steps.\n\n"
		+ "To create a new sequence:\n"
		+ "1. Click '+' in the Scene dock and add an EventSequenceTrigger node.\n"
		+ "2. Add a CollisionShape3D child for Volume Entry, or switch Mode to Node Signal.\n"
		+ "3. Keep the trigger selected to add conditions and sequence steps here."
	)
	content_box.add_child(guide_lbl)


## Builds mode selector, activator filter bar, signal source bar, trigger-once toggle, and Check I/O.
func _build_top_toolbar(parent: VBoxContainer) -> void:
	var bar_scroll: ScrollContainer = _create_horizontal_scroll(34)
	parent.add_child(bar_scroll)

	var bar: HBoxContainer = HBoxContainer.new()
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar_scroll.add_child(bar)

	_header_label = Label.new()
	_header_label.text = "Trigger: (None Selected)"
	bar.add_child(_header_label)

	_pin_trigger_btn = Button.new()
	_pin_trigger_btn.name = &"PinTriggerButton"
	_pin_trigger_btn.toggle_mode = true
	_pin_trigger_btn.text = "Pin"
	_pin_trigger_btn.tooltip_text = ("Pin this trigger so Sequence stays open while selecting target nodes")
	_pin_trigger_btn.visible = false
	_pin_trigger_btn.toggled.connect(_on_pin_trigger_toggled)
	bar.add_child(_pin_trigger_btn)

	_trigger_controls_box = HBoxContainer.new()
	_trigger_controls_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(_trigger_controls_box)

	var sep1: VSeparator = VSeparator.new()
	_trigger_controls_box.add_child(sep1)

	_add_label(_trigger_controls_box, "Mode:")
	_trigger_mode_opt = OptionButton.new()
	_trigger_mode_opt.add_item("Volume Entry", int(EventSequenceTrigger.TriggerMode.VOLUME_ENTRY))
	_trigger_mode_opt.add_item("Node Signal", int(EventSequenceTrigger.TriggerMode.NODE_SIGNAL))
	_trigger_mode_opt.item_selected.connect(_on_trigger_mode_selected)
	_trigger_controls_box.add_child(_trigger_mode_opt)

	var sep2: VSeparator = VSeparator.new()
	_trigger_controls_box.add_child(sep2)

	_volume_filter_box = HBoxContainer.new()
	_trigger_controls_box.add_child(_volume_filter_box)

	var who_lbl: Label = Label.new()
	who_lbl.text = "Who Triggers:"
	_volume_filter_box.add_child(who_lbl)

	_chk_player = _create_mask_check(_volume_filter_box, "Player (L2)", MASK_PLAYER)
	_chk_interactive = _create_mask_check(
		_volume_filter_box, "Box/Interactive (L3)", MASK_INTERACTIVE
	)
	_chk_debris = _create_mask_check(_volume_filter_box, "Debris (L4)", MASK_DEBRIS)
	_chk_enemies = _create_mask_check(_volume_filter_box, "NPC/Enemy (L5)", MASK_ENEMIES)

	_chk_any = CheckBox.new()
	_chk_any.text = "Any"
	_chk_any.toggled.connect(_on_any_mask_toggled)
	_volume_filter_box.add_child(_chk_any)

	_signal_filter_box = HBoxContainer.new()
	_trigger_controls_box.add_child(_signal_filter_box)

	_add_label(_signal_filter_box, "Source:")
	_signal_source_btn = Button.new()
	_signal_source_btn.text = "[Pick Source...]"
	_signal_source_btn.clip_text = true
	_signal_source_btn.custom_minimum_size = Vector2(140, 0)
	_signal_source_btn.pressed.connect(_open_node_picker.bind(PickerMode.SIGNAL_SOURCE))
	_signal_filter_box.add_child(_signal_source_btn)

	_use_selected_source_btn = Button.new()
	_use_selected_source_btn.text = "Use Selected"
	_use_selected_source_btn.tooltip_text = "Assign selected node as signal trigger source"
	_use_selected_source_btn.pressed.connect(_on_use_selected_source_pressed)
	_signal_filter_box.add_child(_use_selected_source_btn)

	_add_label(_signal_filter_box, "Signal:")
	_trigger_sig_opt = OptionButton.new()
	_trigger_sig_opt.custom_minimum_size = Vector2(150, 0)
	_trigger_sig_opt.item_selected.connect(_on_trigger_sig_selected)
	_signal_filter_box.add_child(_trigger_sig_opt)

	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_trigger_controls_box.add_child(spacer)

	_chk_trigger_once = CheckBox.new()
	_chk_trigger_once.text = "Trigger Once"
	_chk_trigger_once.toggled.connect(_on_trigger_once_toggled)
	_trigger_controls_box.add_child(_chk_trigger_once)

	var sep3: VSeparator = VSeparator.new()
	bar.add_child(sep3)

	_check_io_btn = Button.new()
	_check_io_btn.text = "Check Scene I/O"
	_check_io_btn.tooltip_text = ("Scan all EventSequenceTrigger and OutputTransmitter3D links in the edited scene")
	_check_io_btn.pressed.connect(_on_check_scene_io_pressed)
	bar.add_child(_check_io_btn)


## Builds the Inputs tab showing incoming triggers and transmitters targeting the selected node.
func _build_inputs_tab(parent: TabContainer) -> void:
	var box: VBoxContainer = VBoxContainer.new()
	box.name = "Inputs"
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(box)

	var bar: HBoxContainer = HBoxContainer.new()
	box.add_child(bar)

	_inputs_header_label = Label.new()
	_inputs_header_label.text = "Incoming Connections: (No Node Selected)"
	_inputs_header_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(_inputs_header_label)

	_inputs_select_btn = Button.new()
	_inputs_select_btn.text = "Select Source"
	_inputs_select_btn.disabled = true
	_inputs_select_btn.tooltip_text = "Focus the source trigger or transmitter in the Scene Tree"
	_inputs_select_btn.pressed.connect(_on_inputs_select_source_pressed)
	bar.add_child(_inputs_select_btn)

	var refresh_btn: Button = Button.new()
	refresh_btn.text = "Refresh"
	refresh_btn.pressed.connect(_on_inputs_refresh_pressed)
	bar.add_child(refresh_btn)

	_inputs_tree = Tree.new()
	_inputs_tree.columns = 3
	_inputs_tree.set_column_title(0, "Source")
	_inputs_tree.set_column_title(1, "Type")
	_inputs_tree.set_column_title(2, "Action / Link")
	_inputs_tree.column_titles_visible = true
	_inputs_tree.hide_root = true
	_inputs_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_inputs_tree.custom_minimum_size = Vector2(0, 120)
	_inputs_tree.item_selected.connect(_on_inputs_row_selected)
	_inputs_tree.item_activated.connect(_on_inputs_select_source_pressed)
	box.add_child(_inputs_tree)


## Builds the I/O Check tab displaying broken links and incompatible targets across the scene.
func _build_io_check_tab(parent: TabContainer) -> void:
	var box: VBoxContainer = VBoxContainer.new()
	box.name = "I/O Check"
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(box)

	var bar: HBoxContainer = HBoxContainer.new()
	box.add_child(bar)

	_io_check_status_label = Label.new()
	_io_check_status_label.text = "Click 'Check Scene I/O' to validate all links in the scene."
	_io_check_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(_io_check_status_label)

	_io_check_select_btn = Button.new()
	_io_check_select_btn.text = "Select Source"
	_io_check_select_btn.disabled = true
	_io_check_select_btn.tooltip_text = "Select the node containing the broken link"
	_io_check_select_btn.pressed.connect(_on_io_check_select_source_pressed)
	bar.add_child(_io_check_select_btn)

	var rescan_btn: Button = Button.new()
	rescan_btn.text = "Rescan"
	rescan_btn.pressed.connect(_on_check_scene_io_pressed)
	bar.add_child(rescan_btn)

	_io_check_tree = Tree.new()
	_io_check_tree.columns = 3
	_io_check_tree.set_column_title(0, "Source")
	_io_check_tree.set_column_title(1, "Kind")
	_io_check_tree.set_column_title(2, "Issue")
	_io_check_tree.column_titles_visible = true
	_io_check_tree.hide_root = true
	_io_check_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_io_check_tree.custom_minimum_size = Vector2(0, 120)
	_io_check_tree.item_selected.connect(_on_io_check_row_selected)
	_io_check_tree.item_activated.connect(_on_io_check_select_source_pressed)
	box.add_child(_io_check_tree)


## Creates a horizontal-only [ScrollContainer] so wide controls never stretch the editor window.
func _create_horizontal_scroll(min_height: int) -> ScrollContainer:
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(0, min_height)
	return scroll


## Helper creating an activator layer bitmask checkbox.
func _create_mask_check(parent: HBoxContainer, label_text: String, bit: int) -> CheckBox:
	var chk: CheckBox = CheckBox.new()
	chk.text = label_text
	chk.toggled.connect(_on_layer_mask_toggled.bind(bit))
	parent.add_child(chk)
	return chk


## Builds left pane hosting gate conditions table and inline editor.
func _build_conditions_pane(parent: HSplitContainer) -> void:
	var box: VBoxContainer = VBoxContainer.new()
	box.custom_minimum_size = Vector2(200, 0)
	parent.add_child(box)

	var bar: HBoxContainer = HBoxContainer.new()
	box.add_child(bar)

	var title: Label = Label.new()
	title.text = "Conditions (All Must Pass)"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(title)

	var add_c: Button = Button.new()
	add_c.text = "+ Cond"
	add_c.pressed.connect(_on_add_condition_pressed)
	bar.add_child(add_c)

	var cond_sep: VSeparator = VSeparator.new()
	bar.add_child(cond_sep)

	_del_cond_btn = Button.new()
	_del_cond_btn.text = "- Del"
	_del_cond_btn.disabled = true
	_del_cond_btn.pressed.connect(_on_del_condition_pressed)
	bar.add_child(_del_cond_btn)

	_cond_tree = Tree.new()
	_cond_tree.columns = 3
	_cond_tree.set_column_title(0, "#")
	_cond_tree.set_column_title(1, "Check")
	_cond_tree.set_column_title(2, "Rule")
	_cond_tree.set_column_expand(0, false)
	_cond_tree.set_column_custom_minimum_width(0, 28)
	_cond_tree.column_titles_visible = true
	_cond_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_cond_tree.custom_minimum_size = Vector2(0, 110)
	_cond_tree.item_selected.connect(_on_cond_row_selected)
	_cond_tree.nothing_selected.connect(_on_cond_nothing_selected)
	box.add_child(_cond_tree)

	_cond_editor_scroll = _create_horizontal_scroll(36)
	box.add_child(_cond_editor_scroll)

	_cond_editor_box = HBoxContainer.new()
	_cond_editor_scroll.add_child(_cond_editor_box)

	_cond_type_opt = OptionButton.new()
	_cond_type_opt.add_item("Has Layer", int(EventCondition.CondType.VOLUME_HAS_LAYER))
	_cond_type_opt.add_item("Has Node", int(EventCondition.CondType.VOLUME_HAS_NODE))
	_cond_type_opt.add_item("Property", int(EventCondition.CondType.PROPERTY_COMPARE))
	_cond_type_opt.item_selected.connect(_on_cond_type_selected)
	_cond_editor_box.add_child(_cond_type_opt)

	_cond_layer_opt = OptionButton.new()
	_cond_layer_opt.add_item("L3: Box/Interactive", MASK_INTERACTIVE)
	_cond_layer_opt.add_item("L2: Player", MASK_PLAYER)
	_cond_layer_opt.add_item("L4: Debris", MASK_DEBRIS)
	_cond_layer_opt.add_item("L5: NPC/Enemy", MASK_ENEMIES)
	_cond_layer_opt.item_selected.connect(_on_cond_layer_selected)
	_cond_editor_box.add_child(_cond_layer_opt)

	_cond_act_chk = CheckBox.new()
	_cond_act_chk.text = "Activator"
	_cond_act_chk.toggled.connect(_on_cond_activator_toggled)
	_cond_editor_box.add_child(_cond_act_chk)

	_cond_target_btn = Button.new()
	_cond_target_btn.text = "[Pick Node]"
	_cond_target_btn.clip_text = true
	_cond_target_btn.custom_minimum_size = Vector2(120, 0)
	_cond_target_btn.pressed.connect(_open_node_picker.bind(PickerMode.COND_TARGET))
	_cond_editor_box.add_child(_cond_target_btn)

	_use_selected_cond_btn = Button.new()
	_use_selected_cond_btn.text = "Use Selected"
	_use_selected_cond_btn.tooltip_text = "Assign selected node from editor scene or viewport"
	_use_selected_cond_btn.pressed.connect(_on_use_selected_cond_pressed)
	_cond_editor_box.add_child(_use_selected_cond_btn)

	_cond_prop_opt = OptionButton.new()
	_cond_prop_opt.item_selected.connect(_on_cond_prop_selected)
	_cond_editor_box.add_child(_cond_prop_opt)

	_cond_op_opt = OptionButton.new()
	_cond_op_opt.add_item("==", int(EventCondition.CompareOp.EQUAL))
	_cond_op_opt.add_item("!=", int(EventCondition.CompareOp.NOT_EQUAL))
	_cond_op_opt.add_item(">", int(EventCondition.CompareOp.GREATER))
	_cond_op_opt.add_item("<", int(EventCondition.CompareOp.LESS))
	_cond_op_opt.item_selected.connect(_on_cond_op_selected)
	_cond_editor_box.add_child(_cond_op_opt)

	_cond_val_edit = LineEdit.new()
	_cond_val_edit.custom_minimum_size = Vector2(60, 0)
	_cond_val_edit.text_changed.connect(_on_cond_val_changed)
	_cond_editor_box.add_child(_cond_val_edit)


## Builds right pane hosting action steps table, reorder buttons, and detail drawer.
func _build_steps_pane(parent: HSplitContainer) -> void:
	var box: VBoxContainer = VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(box)

	var bar: HBoxContainer = HBoxContainer.new()
	box.add_child(bar)

	var title: Label = Label.new()
	title.text = "Action Steps (Executed When Conditions Pass)"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(title)

	var up_btn: Button = Button.new()
	up_btn.text = "▲ Up"
	up_btn.pressed.connect(_on_move_step_pressed.bind(-1))
	bar.add_child(up_btn)

	var dn_btn: Button = Button.new()
	dn_btn.text = "▼ Down"
	dn_btn.pressed.connect(_on_move_step_pressed.bind(1))
	bar.add_child(dn_btn)

	var add_btn: Button = Button.new()
	add_btn.text = "+ Add Step"
	add_btn.pressed.connect(_on_add_sequence_pressed)
	bar.add_child(add_btn)

	var step_sep: VSeparator = VSeparator.new()
	bar.add_child(step_sep)

	_del_step_btn = Button.new()
	_del_step_btn.text = "- Delete"
	_del_step_btn.disabled = true
	_del_step_btn.pressed.connect(_on_delete_step_pressed)
	bar.add_child(_del_step_btn)

	_tree_view = Tree.new()
	_tree_view.columns = 6
	_tree_view.set_column_title(0, "#")
	_tree_view.set_column_title(1, "Flow")
	_tree_view.set_column_title(2, "Type")
	_tree_view.set_column_title(3, "Target")
	_tree_view.set_column_title(4, "Action / Value")
	_tree_view.set_column_title(5, "Delay (s)")
	_tree_view.set_column_expand(0, false)
	_tree_view.set_column_custom_minimum_width(0, 28)
	_tree_view.column_titles_visible = true
	_tree_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tree_view.custom_minimum_size = Vector2(0, 110)
	_tree_view.item_selected.connect(_on_step_row_selected)
	_tree_view.nothing_selected.connect(_on_step_nothing_selected)
	box.add_child(_tree_view)

	_build_step_detail_editor(box)


## Builds bottom step editor with auto-swapping typed parameter widgets.
func _build_step_detail_editor(parent: VBoxContainer) -> void:
	_detail_scroll = _create_horizontal_scroll(72)
	parent.add_child(_detail_scroll)

	_detail_box = VBoxContainer.new()
	_detail_scroll.add_child(_detail_box)

	var row1: HBoxContainer = HBoxContainer.new()
	_detail_box.add_child(row1)

	_add_label(row1, "Flow:")
	_mode_opt = OptionButton.new()
	_mode_opt.add_item("Sequential", int(EventStep.ExecMode.SEQUENTIAL))
	_mode_opt.add_item("Parallel (No Wait)", int(EventStep.ExecMode.PARALLEL))
	_mode_opt.add_item("Wait Signal", int(EventStep.ExecMode.WAIT_SIGNAL))
	_mode_opt.add_item("Wait Look", int(EventStep.ExecMode.WAIT_LOOK))
	_mode_opt.item_selected.connect(_on_mode_opt_selected)
	row1.add_child(_mode_opt)

	_add_label(row1, "Type:")
	_type_opt = OptionButton.new()
	_type_opt.add_item("Call Method", int(EventStep.StepType.CALL_METHOD))
	_type_opt.add_item("Set Property", int(EventStep.StepType.SET_PROPERTY))
	_type_opt.add_item("Player Lock", int(EventStep.StepType.PLAYER_LOCK))
	_type_opt.add_item("Look At", int(EventStep.StepType.LOOK_AT))
	_type_opt.add_item("Move Towards", int(EventStep.StepType.MOVE_TOWARDS))
	_type_opt.add_item("Move Offset", int(EventStep.StepType.MOVE_OFFSET))
	_type_opt.add_item("Camera Tilt (Dutch)", int(EventStep.StepType.CAMERA_TILT))
	_type_opt.add_item("Camera FOV (Jaws)", int(EventStep.StepType.CAMERA_FOV))
	_type_opt.add_item("Screen Drunk", int(EventStep.StepType.SCREEN_DRUNK))
	_type_opt.add_item("Screen Roar", int(EventStep.StepType.SCREEN_ROAR))
	_type_opt.add_item("Screen Fade", int(EventStep.StepType.SCREEN_FADE))
	_type_opt.add_item("Play Audio", int(EventStep.StepType.PLAY_AUDIO))
	_type_opt.add_item("Teleport Player", int(EventStep.StepType.TELEPORT_PLAYER))
	_type_opt.add_item("NPC Follow", int(EventStep.StepType.NPC_FOLLOW))
	_type_opt.add_item("Push Player", int(EventStep.StepType.PUSH_PLAYER))
	_type_opt.item_selected.connect(_on_type_opt_selected)
	row1.add_child(_type_opt)

	_step_act_chk = CheckBox.new()
	_step_act_chk.text = "Target Activator"
	_step_act_chk.toggled.connect(_on_step_activator_toggled)
	row1.add_child(_step_act_chk)

	_target_btn = Button.new()
	_target_btn.text = "[Pick Target...]"
	_target_btn.clip_text = true
	_target_btn.custom_minimum_size = Vector2(130, 0)
	_target_btn.pressed.connect(_open_node_picker.bind(PickerMode.STEP_TARGET))
	row1.add_child(_target_btn)

	_use_selected_target_btn = Button.new()
	_use_selected_target_btn.text = "Use Selected"
	_use_selected_target_btn.tooltip_text = "Assign selected node from editor scene or viewport"
	_use_selected_target_btn.pressed.connect(_on_use_selected_target_pressed)
	row1.add_child(_use_selected_target_btn)

	_engine_chk = CheckBox.new()
	_engine_chk.text = "Engine Methods"
	_engine_chk.toggled.connect(_on_engine_methods_toggled)
	row1.add_child(_engine_chk)

	_fire_once_chk = CheckBox.new()
	_fire_once_chk.text = "Fire Once"
	_fire_once_chk.toggled.connect(_on_fire_once_toggled)
	row1.add_child(_fire_once_chk)

	var row2: HBoxContainer = HBoxContainer.new()
	_detail_box.add_child(row2)

	_action_label = _add_label(row2, "Action:")
	_action_opt = OptionButton.new()
	_action_opt.custom_minimum_size = Vector2(180, 0)
	_action_opt.item_selected.connect(_on_action_opt_selected)
	row2.add_child(_action_opt)

	_param_label = _add_label(row2, "Value:")

	_param_edit = LineEdit.new()
	_param_edit.custom_minimum_size = Vector2(110, 0)
	_param_edit.text_changed.connect(_on_param_string_changed)
	row2.add_child(_param_edit)

	_param_bool_chk = CheckBox.new()
	_param_bool_chk.text = "Enabled"
	_param_bool_chk.toggled.connect(_on_param_bool_toggled)
	row2.add_child(_param_bool_chk)

	_param_enum_opt = OptionButton.new()
	_param_enum_opt.item_selected.connect(_on_param_enum_selected)
	row2.add_child(_param_enum_opt)

	_param_num_spin = SpinBox.new()
	_param_num_spin.min_value = -99999.0
	_param_num_spin.max_value = 99999.0
	_param_num_spin.step = 0.1
	_param_num_spin.value_changed.connect(_on_param_num_changed)
	row2.add_child(_param_num_spin)

	_param_node_btn = Button.new()
	_param_node_btn.text = "[Pick Node...]"
	_param_node_btn.clip_text = true
	_param_node_btn.custom_minimum_size = Vector2(120, 0)
	_param_node_btn.pressed.connect(_open_node_picker.bind(PickerMode.STEP_PARAM_NODE))
	row2.add_child(_param_node_btn)

	_use_selected_param_btn = Button.new()
	_use_selected_param_btn.text = "Use Selected"
	_use_selected_param_btn.tooltip_text = "Assign selected node from editor scene or viewport"
	_use_selected_param_btn.pressed.connect(_on_use_selected_param_pressed)
	row2.add_child(_use_selected_param_btn)

	_build_cinematic_step_widgets(row2)
	_build_timing_step_widgets(row2)


## Builds specialized parameter controls for cinematic step types on [param row].
func _build_cinematic_step_widgets(row: HBoxContainer) -> void:
	_dist_label = _add_label(row, "Dist (m):")
	_dist_spin = SpinBox.new()
	_dist_spin.min_value = -500.0
	_dist_spin.max_value = 500.0
	_dist_spin.step = 0.1
	_dist_spin.value_changed.connect(_on_dist_changed)
	row.add_child(_dist_spin)

	_offset_label = _add_label(row, "Offset (X/Y/Z):")
	_offset_x_spin = _create_offset_spin(row, 0)
	_offset_y_spin = _create_offset_spin(row, 1)
	_offset_z_spin = _create_offset_spin(row, 2)

	_angle_label = _add_label(row, "Deg:")
	_angle_spin = SpinBox.new()
	_angle_spin.min_value = -180.0
	_angle_spin.max_value = 180.0
	_angle_spin.step = 0.5
	_angle_spin.value_changed.connect(_on_angle_changed)
	row.add_child(_angle_spin)

	_intensity_label = _add_label(row, "Intensity:")
	_intensity_spin = SpinBox.new()
	_intensity_spin.min_value = 0.0
	_intensity_spin.max_value = 1.0
	_intensity_spin.step = 0.05
	_intensity_spin.value_changed.connect(_on_intensity_changed)
	row.add_child(_intensity_spin)

	_audio_label = _add_label(row, "Stream:")
	_audio_btn = Button.new()
	_audio_btn.text = "[Pick Audio...]"
	_audio_btn.pressed.connect(_on_pick_audio_pressed)
	row.add_child(_audio_btn)

	_audio_offset_label = _add_label(row, "Seek (s):")
	_audio_offset_spin = SpinBox.new()
	_audio_offset_spin.min_value = 0.0
	_audio_offset_spin.max_value = 600.0
	_audio_offset_spin.step = 0.1
	_audio_offset_spin.value_changed.connect(_on_audio_offset_changed)
	row.add_child(_audio_offset_spin)

	_duration_label = _add_label(row, "Dur (s):")
	_duration_spin = SpinBox.new()
	_duration_spin.min_value = 0.0
	_duration_spin.max_value = 600.0
	_duration_spin.step = 0.05
	_duration_spin.value_changed.connect(_on_duration_changed)
	row.add_child(_duration_spin)

	_fade_hold_label = _add_label(row, "Hold (s):")
	_fade_hold_spin = SpinBox.new()
	_fade_hold_spin.min_value = 0.0
	_fade_hold_spin.max_value = 120.0
	_fade_hold_spin.step = 0.1
	_fade_hold_spin.value_changed.connect(_on_fade_hold_changed)
	row.add_child(_fade_hold_spin)

	_fade_out_label = _add_label(row, "Out (s):")
	_fade_out_spin = SpinBox.new()
	_fade_out_spin.min_value = 0.0
	_fade_out_spin.max_value = 120.0
	_fade_out_spin.step = 0.1
	_fade_out_spin.value_changed.connect(_on_fade_out_changed)
	row.add_child(_fade_out_spin)

	_fade_color_btn = ColorPickerButton.new()
	_fade_color_btn.custom_minimum_size = Vector2(36, 0)
	_fade_color_btn.color_changed.connect(_on_fade_color_changed)
	row.add_child(_fade_color_btn)


## Builds wait-signal, wait-look, and delay spinboxes on [param row].
func _build_timing_step_widgets(row: HBoxContainer) -> void:
	_wait_sig_label = _add_label(row, "Await Signal:")
	_wait_sig_opt = OptionButton.new()
	_wait_sig_opt.item_selected.connect(_on_wait_sig_selected)
	row.add_child(_wait_sig_opt)

	_look_time_label = _add_label(row, "Look (s):")
	_look_time_spin = SpinBox.new()
	_look_time_spin.min_value = 0.1
	_look_time_spin.max_value = 60.0
	_look_time_spin.step = 0.1
	_look_time_spin.value_changed.connect(_on_look_time_changed)
	row.add_child(_look_time_spin)

	_look_tol_label = _add_label(row, "Tol:")
	_look_tol_spin = SpinBox.new()
	_look_tol_spin.min_value = 0.0
	_look_tol_spin.max_value = 1.0
	_look_tol_spin.step = 0.01
	_look_tol_spin.value_changed.connect(_on_look_tol_changed)
	row.add_child(_look_tol_spin)

	_add_label(row, "Delay (s):")
	_delay_spin = SpinBox.new()
	_delay_spin.min_value = 0.0
	_delay_spin.max_value = 999.0
	_delay_spin.step = 0.05
	_delay_spin.value_changed.connect(_on_delay_changed)
	row.add_child(_delay_spin)


## Helper creating a single axis [SpinBox] for [member EventStep.offset_vector].
func _create_offset_spin(parent: HBoxContainer, axis: int) -> SpinBox:
	var spin: SpinBox = SpinBox.new()
	spin.min_value = -1000.0
	spin.max_value = 1000.0
	spin.step = 0.1
	spin.value_changed.connect(_on_offset_axis_changed.bind(axis))
	parent.add_child(spin)
	return spin


## Helper adding a [Label] to [param parent] and returning it.
func _add_label(parent: Container, text_val: String) -> Label:
	var lbl: Label = Label.new()
	lbl.text = text_val
	parent.add_child(lbl)
	return lbl


## Builds reusable scene hierarchy node picker modal dialog with instant search filtering.
func _build_picker_dialog() -> void:
	_node_picker_dialog = ConfirmationDialog.new()
	_node_picker_dialog.title = "Select Scene Node"
	_node_picker_dialog.confirmed.connect(_on_node_picker_confirmed)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.custom_minimum_size = Vector2(400, 460)
	_node_picker_dialog.add_child(vbox)

	_node_search_edit = LineEdit.new()
	_node_search_edit.placeholder_text = "Filter nodes by name..."
	_node_search_edit.clear_button_enabled = true
	_node_search_edit.text_changed.connect(_on_node_search_changed)
	vbox.add_child(_node_search_edit)

	_node_picker_tree = Tree.new()
	_node_picker_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_node_picker_tree.custom_minimum_size = Vector2(360, 420)
	_node_picker_tree.item_activated.connect(_on_node_picker_item_activated)
	vbox.add_child(_node_picker_tree)

	add_child(_node_picker_dialog)


## Builds modal [FileDialog] for selecting audio assets in `res://`.
func _build_audio_file_dialog() -> void:
	_audio_file_dialog = FileDialog.new()
	_audio_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_audio_file_dialog.access = FileDialog.ACCESS_RESOURCES
	_audio_file_dialog.filters = PackedStringArray(["*.mp3, *.wav, *.ogg ; Audio Files"])
	_audio_file_dialog.file_selected.connect(_on_audio_file_selected)
	add_child(_audio_file_dialog)


## Populates conditions tree with live link validation and loads active condition into inline editor.
func _refresh_conditions_tree() -> void:
	var root: TreeItem = _cond_tree.create_item()
	for i: int in range(current_trigger.conditions.size()):
		var cond: EventCondition = current_trigger.conditions[i]
		if cond == null:
			continue
		var item: TreeItem = _cond_tree.create_item(root)
		item.set_metadata(0, i)
		item.set_text(0, str(i + 1))

		match cond.cond_type:
			EventCondition.CondType.VOLUME_HAS_LAYER:
				item.set_text(1, "Layer Inside")
				item.set_text(2, "Mask " + str(cond.required_layer_mask))
			EventCondition.CondType.VOLUME_HAS_NODE:
				item.set_text(1, "Node Inside")
				item.set_text(2, str(cond.target_path))
			EventCondition.CondType.PROPERTY_COMPARE:
				item.set_text(1, "Property")
				var tgt: String = (
					"[Activator]" if cond.target_is_activator else str(cond.target_path)
				)
				item.set_text(
					2, tgt + "." + String(cond.property_name) + " ? " + cond.compare_value
				)

		var err_msg: String = validate_condition(current_trigger, cond)
		if not err_msg.is_empty():
			_mark_tree_item_error(item, 3, err_msg)

	if active_cond_idx >= 0 and active_cond_idx < current_trigger.conditions.size():
		_load_condition_into_editor(active_cond_idx)
	else:
		_cond_editor_scroll.visible = false


## Loads condition at [param idx] into left-pane controls.
func _load_condition_into_editor(idx: int) -> void:
	var cond: EventCondition = current_trigger.conditions[idx]
	_cond_editor_scroll.visible = true
	_cond_type_opt.selected = int(cond.cond_type)

	var is_layer: bool = cond.cond_type == EventCondition.CondType.VOLUME_HAS_LAYER
	var is_node: bool = cond.cond_type == EventCondition.CondType.VOLUME_HAS_NODE
	var is_prop: bool = cond.cond_type == EventCondition.CondType.PROPERTY_COMPARE

	_cond_layer_opt.visible = is_layer
	_cond_act_chk.visible = is_prop
	var target_vis: bool = is_node or (is_prop and not cond.target_is_activator)
	_cond_target_btn.visible = target_vis
	_use_selected_cond_btn.visible = target_vis
	_cond_prop_opt.visible = is_prop
	_cond_op_opt.visible = is_prop
	_cond_val_edit.visible = is_prop

	if is_layer:
		var layer_idx: int = _cond_layer_opt.get_item_index(cond.required_layer_mask)
		_cond_layer_opt.selected = maxi(0, layer_idx)
	elif is_node or is_prop:
		_cond_act_chk.button_pressed = cond.target_is_activator
		_cond_target_btn.text = (
			str(cond.target_path) if not cond.target_path.is_empty() else "[Pick Node]"
		)
		var cond_target_missing: bool = (
			target_vis
			and (
				cond.target_path.is_empty()
				or not is_instance_valid(current_trigger.get_node_or_null(cond.target_path))
			)
		)
		_set_control_error_state(
			_cond_target_btn,
			cond_target_missing,
			(
				"Missing condition target node path."
				if cond.target_path.is_empty()
				else "Condition target node '%s' not found." % cond.target_path
			),
			"Pick scene node for condition target"
		)
		_cond_op_opt.selected = int(cond.compare_op)
		if _cond_val_edit.text != cond.compare_value:
			_cond_val_edit.text = cond.compare_value
		if is_prop:
			_populate_cond_properties(cond)


## Populates property dropdown for condition target node with missing-property indicator.
func _populate_cond_properties(cond: EventCondition) -> void:
	_cond_prop_opt.clear()
	if cond.target_is_activator:
		_cond_prop_opt.add_item(
			String(cond.property_name) if not cond.property_name.is_empty() else "(Activator Prop)"
		)
		_set_control_error_state(
			_cond_prop_opt,
			cond.property_name.is_empty(),
			"No property selected for activator comparison.",
			""
		)
		return
	var target: Node = current_trigger.get_node_or_null(cond.target_path)
	if not is_instance_valid(target):
		_cond_prop_opt.add_item("(Pick Target)")
		_set_control_error_state(_cond_prop_opt, true, "Condition target node not found.", "")
		return

	var id: int = 0
	var matched_idx: int = -1
	for p: Dictionary in target.get_property_list():
		var usage: int = p.get("usage", 0)
		var p_name: String = p.get("name", "")
		if (usage & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0 and not p_name.begins_with("_"):
			_cond_prop_opt.add_item(p_name, id)
			_cond_prop_opt.set_item_metadata(id, p_name)
			if p_name == String(cond.property_name):
				matched_idx = id
			id += 1

	if matched_idx >= 0:
		_cond_prop_opt.selected = matched_idx
		_set_control_error_state(_cond_prop_opt, false, "", "")
	elif (
		not cond.property_name.is_empty()
		and not EventStep._target_has_property(target, cond.property_name)
	):
		_cond_prop_opt.add_item("[Missing: %s]" % cond.property_name, id)
		_cond_prop_opt.set_item_metadata(id, String(cond.property_name))
		_cond_prop_opt.selected = id
		_set_control_error_state(
			_cond_prop_opt,
			true,
			"Property '%s' not found on '%s'." % [cond.property_name, target.name],
			""
		)
	else:
		_set_control_error_state(
			_cond_prop_opt, cond.property_name.is_empty(), "No property selected.", ""
		)


## Populates steps tree with live link validation and loads active step into bottom detail drawer.
func _refresh_steps_tree() -> void:
	var root: TreeItem = _tree_view.create_item()
	for i: int in range(current_trigger.steps.size()):
		var step: EventStep = current_trigger.steps[i]
		if step == null:
			continue
		var item: TreeItem = _tree_view.create_item(root)
		item.set_metadata(0, i)
		item.set_text(0, str(i + 1))

		var flow_txt: String = "SEQ"
		if step.exec_mode == EventStep.ExecMode.PARALLEL:
			flow_txt = "PARALLEL"
		elif step.exec_mode == EventStep.ExecMode.WAIT_SIGNAL:
			flow_txt = "WAIT:" + String(step.signal_name)
		elif step.exec_mode == EventStep.ExecMode.WAIT_LOOK:
			flow_txt = "LOOK(" + str(step.look_time) + "s)"
		item.set_text(1, flow_txt)

		item.set_text(2, STEP_TYPE_LABELS.get(step.step_type, "STEP"))
		item.set_text(3, _format_step_target_cell(step))
		item.set_text(4, _format_step_action_cell(step))
		item.set_text(5, str(step.delay))

		var err_msg: String = validate_step(current_trigger, step)
		if not err_msg.is_empty():
			_mark_tree_item_error(item, 6, err_msg)

	if active_editing_idx >= 0 and active_editing_idx < current_trigger.steps.size():
		_load_step_into_editor(active_editing_idx)
	else:
		_detail_scroll.visible = false


## Formats the Target column string for [param step] in the steps table.
func _format_step_target_cell(step: EventStep) -> String:
	match step.step_type:
		EventStep.StepType.PLAYER_LOCK, EventStep.StepType.CAMERA_TILT, EventStep.StepType.CAMERA_FOV:
			return "[Player]"
		EventStep.StepType.SCREEN_DRUNK, EventStep.StepType.SCREEN_ROAR, EventStep.StepType.SCREEN_FADE:
			return "[Screen]"
		EventStep.StepType.TELEPORT_PLAYER:
			return "[Trigger Start]" if step.target_path.is_empty() else str(step.target_path)
		EventStep.StepType.PLAY_AUDIO:
			return "2D Global" if step.target_path.is_empty() else str(step.target_path)
		_:
			return "[Activator]" if step.target_is_activator else str(step.target_path)


## Formats the Action / Value column string for [param step] in the steps table.
func _format_step_action_cell(step: EventStep) -> String:
	match step.step_type:
		EventStep.StepType.CALL_METHOD, EventStep.StepType.SET_PROPERTY:
			var act_str: String = String(step.method_name)
			if not step.parameter.is_empty():
				act_str += "(" + _format_step_param_display(step) + ")"
			return act_str
		EventStep.StepType.PLAYER_LOCK:
			var locked: bool = step.parameter.strip_edges().to_lower() != "false"
			return "Lock Controls" if locked else "Unlock Controls"
		EventStep.StepType.LOOK_AT:
			return "Look (" + str(step.duration) + "s)"
		EventStep.StepType.MOVE_TOWARDS:
			return str(step.distance) + "m (" + str(step.duration) + "s)"
		EventStep.StepType.MOVE_OFFSET:
			return str(step.offset_vector) + " (" + str(step.duration) + "s)"
		EventStep.StepType.CAMERA_TILT:
			return str(step.angle_deg) + "° (" + str(step.duration) + "s)"
		EventStep.StepType.CAMERA_FOV:
			return "FOV " + str(step.angle_deg) + "° (" + str(step.duration) + "s)"
		EventStep.StepType.SCREEN_DRUNK:
			return "Int " + str(step.effect_intensity) + " (" + str(step.duration) + "s)"
		EventStep.StepType.SCREEN_ROAR:
			return "Roar (" + str(step.duration) + "s)"
		EventStep.StepType.SCREEN_FADE:
			return (
				"In:"
				+ str(step.duration)
				+ "s Hold:"
				+ str(step.fade_hold_duration)
				+ "s Out:"
				+ str(step.fade_out_duration)
				+ "s"
			)
		EventStep.StepType.PLAY_AUDIO:
			var stream_name: String = (
				step.audio_stream.resource_path.get_file()
				if is_instance_valid(step.audio_stream)
				else "(None)"
			)
			return stream_name + " @" + str(step.audio_start_offset) + "s"
		EventStep.StepType.TELEPORT_PLAYER:
			return "Teleport"
		EventStep.StepType.NPC_FOLLOW:
			return step.get_npc_follow_summary()
		EventStep.StepType.PUSH_PLAYER:
			var dutch: float = step.angle_deg if not is_zero_approx(step.angle_deg) else 22.0
			return (
				"Arc:"
				+ str(step.distance)
				+ "m Tilt:"
				+ str(dutch)
				+ "° ("
				+ str(step.duration)
				+ "s)"
			)
	return ""


## Populates bottom editor controls from step at [param idx].
func _load_step_into_editor(idx: int) -> void:
	var step: EventStep = current_trigger.steps[idx]
	_detail_scroll.visible = true
	_mode_opt.selected = int(step.exec_mode)
	_type_opt.selected = int(step.step_type)

	var is_call_or_set: bool = (
		step.step_type == EventStep.StepType.CALL_METHOD
		or step.step_type == EventStep.StepType.SET_PROPERTY
	)
	var uses_target_node: bool = (
		is_call_or_set
		or step.step_type == EventStep.StepType.LOOK_AT
		or step.step_type == EventStep.StepType.MOVE_TOWARDS
		or step.step_type == EventStep.StepType.MOVE_OFFSET
		or step.step_type == EventStep.StepType.PLAY_AUDIO
		or step.step_type == EventStep.StepType.TELEPORT_PLAYER
		or step.step_type == EventStep.StepType.NPC_FOLLOW
		or step.step_type == EventStep.StepType.PUSH_PLAYER
	)

	_step_act_chk.visible = is_call_or_set or step.step_type == EventStep.StepType.MOVE_OFFSET
	_step_act_chk.button_pressed = step.target_is_activator
	var show_target_pick: bool = uses_target_node and not step.target_is_activator
	_target_btn.visible = show_target_pick
	_use_selected_target_btn.visible = show_target_pick
	_target_btn.text = (
		str(step.target_path) if not step.target_path.is_empty() else "[Pick Target...]"
	)
	var step_needs_target: bool = EventSequencerGizmoPlugin._step_requires_target(step)
	var step_target_invalid: bool = (
		show_target_pick
		and (
			(step_needs_target and step.target_path.is_empty())
			or (
				not step.target_path.is_empty()
				and step.resolve_targets(current_trigger, null).is_empty()
			)
		)
	)
	_set_control_error_state(
		_target_btn,
		step_target_invalid,
		(
			"Missing step target node path."
			if step.target_path.is_empty()
			else "Target node '%s' not found." % step.target_path
		),
		"Pick target scene node for this step"
	)
	_engine_chk.visible = is_call_or_set
	_fire_once_chk.button_pressed = step.fire_once
	_delay_spin.value = step.delay

	var wait_vis: bool = step.exec_mode == EventStep.ExecMode.WAIT_SIGNAL
	_wait_sig_label.visible = wait_vis
	_wait_sig_opt.visible = wait_vis

	var wait_look_vis: bool = step.exec_mode == EventStep.ExecMode.WAIT_LOOK
	_look_time_label.visible = wait_look_vis
	_look_time_spin.visible = wait_look_vis
	_look_time_spin.value = step.look_time
	_look_tol_label.visible = wait_look_vis
	_look_tol_spin.visible = wait_look_vis
	_look_tol_spin.value = step.look_tolerance

	_hide_all_step_type_widgets()

	if is_call_or_set:
		_action_label.visible = true
		_action_opt.visible = true
		_populate_step_actions_and_signals(step)
	else:
		_configure_cinematic_widgets(step)


## Hides all step-specific row2 parameter widgets prior to reconfiguring.
func _hide_all_step_type_widgets() -> void:
	_action_label.visible = false
	_action_opt.visible = false
	_param_label.visible = false
	_param_label.text = "Value:"
	_param_edit.visible = false
	_param_bool_chk.visible = false
	_param_enum_opt.visible = false
	_param_num_spin.visible = false
	_param_node_btn.visible = false
	_use_selected_param_btn.visible = false
	_dist_label.visible = false
	_dist_label.text = "Dist (m):"
	_dist_spin.visible = false
	_offset_label.visible = false
	_offset_x_spin.visible = false
	_offset_y_spin.visible = false
	_offset_z_spin.visible = false
	_angle_label.visible = false
	_angle_label.text = "Deg:"
	_angle_spin.visible = false
	_intensity_label.visible = false
	_intensity_spin.visible = false
	_audio_label.visible = false
	_audio_btn.visible = false
	_audio_offset_label.visible = false
	_audio_offset_spin.visible = false
	_duration_label.visible = false
	_duration_spin.visible = false
	_fade_hold_label.visible = false
	_fade_hold_label.text = "Hold (s):"
	_fade_hold_spin.visible = false
	_fade_out_label.visible = false
	_fade_out_spin.visible = false
	_fade_color_btn.visible = false


## Displays and populates controls for built-in cinematic [enum EventStep.StepType]s.
func _configure_cinematic_widgets(step: EventStep) -> void:
	match step.step_type:
		EventStep.StepType.PLAYER_LOCK:
			_param_label.visible = true
			_param_bool_chk.visible = true
			_param_bool_chk.text = "Lock Player"
			if step.parameter.is_empty():
				step.parameter = "true"
			_param_bool_chk.button_pressed = (step.parameter.to_lower() != "false")
		EventStep.StepType.LOOK_AT:
			_duration_label.visible = true
			_duration_spin.visible = true
			_duration_spin.value = step.duration
		EventStep.StepType.MOVE_TOWARDS:
			_dist_label.visible = true
			_dist_spin.visible = true
			_dist_spin.value = step.distance
			_duration_label.visible = true
			_duration_spin.visible = true
			_duration_spin.value = step.duration
		EventStep.StepType.MOVE_OFFSET:
			_offset_label.visible = true
			_offset_x_spin.visible = true
			_offset_y_spin.visible = true
			_offset_z_spin.visible = true
			_offset_x_spin.value = step.offset_vector.x
			_offset_y_spin.value = step.offset_vector.y
			_offset_z_spin.value = step.offset_vector.z
			_duration_label.visible = true
			_duration_spin.visible = true
			_duration_spin.value = step.duration
		EventStep.StepType.CAMERA_TILT:
			_angle_label.text = "Tilt (deg):"
			_angle_label.visible = true
			_angle_spin.visible = true
			_angle_spin.value = step.angle_deg
			_duration_label.visible = true
			_duration_spin.visible = true
			_duration_spin.value = step.duration
		EventStep.StepType.CAMERA_FOV:
			_angle_label.text = "FOV (deg):"
			_angle_label.visible = true
			_angle_spin.visible = true
			_angle_spin.value = step.angle_deg
			_duration_label.visible = true
			_duration_spin.visible = true
			_duration_spin.value = step.duration
		EventStep.StepType.SCREEN_DRUNK:
			_intensity_label.visible = true
			_intensity_spin.visible = true
			_intensity_spin.value = step.effect_intensity
			_duration_label.visible = true
			_duration_spin.visible = true
			_duration_spin.value = step.duration
		EventStep.StepType.SCREEN_ROAR:
			_duration_label.text = "Sustain (s):"
			_duration_label.visible = true
			_duration_spin.visible = true
			_duration_spin.value = step.duration
		EventStep.StepType.SCREEN_FADE:
			_duration_label.text = "Fade In (s):"
			_duration_label.visible = true
			_duration_spin.visible = true
			_duration_spin.value = step.duration
			_fade_hold_label.visible = true
			_fade_hold_spin.visible = true
			_fade_hold_spin.value = step.fade_hold_duration
			_fade_out_label.visible = true
			_fade_out_spin.visible = true
			_fade_out_spin.value = step.fade_out_duration
			_fade_color_btn.visible = true
			_fade_color_btn.color = step.fade_color
		EventStep.StepType.PLAY_AUDIO:
			_audio_label.visible = true
			_audio_btn.visible = true
			_audio_btn.text = (
				step.audio_stream.resource_path.get_file()
				if is_instance_valid(step.audio_stream)
				else "[Pick Audio...]"
			)
			_audio_offset_label.visible = true
			_audio_offset_spin.visible = true
			_audio_offset_spin.value = step.audio_start_offset
			_duration_label.text = "Wait (s):"
			_duration_label.visible = true
			_duration_spin.visible = true
			_duration_spin.value = step.duration
		EventStep.StepType.TELEPORT_PLAYER:
			pass
		EventStep.StepType.NPC_FOLLOW:
			_param_label.visible = true
			_param_bool_chk.visible = true
			_param_bool_chk.text = "Follow Player"
			if step.parameter.is_empty():
				step.parameter = "true"
			_param_bool_chk.button_pressed = step.is_follow_enabled()
		EventStep.StepType.PUSH_PLAYER:
			_param_label.text = "Caster:"
			_param_label.visible = true
			_param_node_btn.visible = true
			_use_selected_param_btn.visible = true
			_param_node_btn.text = (
				step.parameter if not step.parameter.is_empty() else "[Optional Caster...]"
			)
			_dist_label.text = "Arc H (m):"
			_dist_label.visible = true
			_dist_spin.visible = true
			_dist_spin.value = step.distance
			_angle_label.text = "Tilt (deg):"
			_angle_label.visible = true
			_angle_spin.visible = true
			_angle_spin.value = step.angle_deg
			_duration_label.visible = true
			_duration_spin.visible = true
			_duration_spin.value = step.duration
			_fade_hold_label.text = "Lock (s):"
			_fade_hold_label.visible = true
			_fade_hold_spin.visible = true
			_fade_hold_spin.value = step.fade_hold_duration

	if (
		step.step_type != EventStep.StepType.SCREEN_ROAR
		and step.step_type != EventStep.StepType.SCREEN_FADE
		and step.step_type != EventStep.StepType.PLAY_AUDIO
	):
		_duration_label.text = "Dur (s):"


## Inspects step target script to populate methods/properties, signals, and typed parameter input.
func _populate_step_actions_and_signals(step: EventStep) -> void:
	_action_opt.clear()
	_wait_sig_opt.clear()

	var target: Node = step.resolve_target(current_trigger, null)
	if not is_instance_valid(target):
		_action_opt.add_item("(Select Target Node)")
		_configure_param_widget({}, null)
		return

	var id: int = 0
	var selected_meta: Dictionary = {}
	var scr: Script = target.get_script() as Script

	if step.step_type == EventStep.StepType.CALL_METHOD:
		var methods: Array[Dictionary] = []
		if is_instance_valid(scr):
			methods.append_array(scr.get_script_method_list())
		if _engine_chk.button_pressed:
			methods.append_array(target.get_method_list())

		var seen: Dictionary = {}
		for m: Dictionary in methods:
			var m_name: String = m.get("name", "")
			if m_name.begins_with("_") or m_name.begins_with("@") or seen.has(m_name):
				continue
			seen[m_name] = true
			_action_opt.add_item(m_name, id)
			var args: Array = m.get("args", [])
			var first_arg: Dictionary = args[0] if args.size() > 0 else {}
			_action_opt.set_item_metadata(id, {"name": m_name, "arg": first_arg})
			if m_name == String(step.method_name):
				_action_opt.selected = id
				selected_meta = first_arg
			id += 1
	else:
		var props: Array[Dictionary] = target.get_property_list()
		for p: Dictionary in props:
			var usage: int = p.get("usage", 0)
			var p_name: String = p.get("name", "")
			var is_scr_var: bool = (usage & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0
			if (is_scr_var or _engine_chk.button_pressed) and not p_name.begins_with("_"):
				_action_opt.add_item(p_name, id)
				_action_opt.set_item_metadata(id, {"name": p_name, "arg": p})
				if p_name == String(step.method_name):
					_action_opt.selected = id
					selected_meta = p
				id += 1

	if _action_opt.item_count > 0 and step.method_name.is_empty():
		var first_meta: Dictionary = _action_opt.get_item_metadata(0)
		step.method_name = StringName(first_meta.get("name", ""))
		selected_meta = first_meta.get("arg", {})

	var member_missing: bool = false
	var member_err: String = ""
	if step.step_type == EventStep.StepType.CALL_METHOD:
		if not step.method_name.is_empty() and not target.has_method(step.method_name):
			member_missing = true
			member_err = "Method '%s' not found on '%s'." % [step.method_name, target.name]
	elif step.step_type == EventStep.StepType.SET_PROPERTY:
		if (
			not step.method_name.is_empty()
			and not EventStep._target_has_property(target, step.method_name)
		):
			member_missing = true
			member_err = "Property '%s' not found on '%s'." % [step.method_name, target.name]

	if member_missing:
		_action_opt.add_item("[Missing: %s]" % step.method_name, id)
		_action_opt.set_item_metadata(id, {"name": String(step.method_name), "arg": {}})
		_action_opt.selected = id
	_set_control_error_state(_action_opt, member_missing, member_err, "")

	_configure_param_widget(selected_meta, target)

	var sig_id: int = 0
	var matched_sig_idx: int = -1
	for s: Dictionary in target.get_signal_list():
		var s_name: String = s.get("name", "")
		if not s_name.begins_with("@"):
			_wait_sig_opt.add_item(s_name, sig_id)
			_wait_sig_opt.set_item_metadata(sig_id, s_name)
			if s_name == String(step.signal_name):
				matched_sig_idx = sig_id
			sig_id += 1

	var wait_sig_missing: bool = (
		step.exec_mode == EventStep.ExecMode.WAIT_SIGNAL
		and (step.signal_name.is_empty() or matched_sig_idx < 0)
	)
	if matched_sig_idx >= 0:
		_wait_sig_opt.selected = matched_sig_idx
	elif wait_sig_missing and not step.signal_name.is_empty():
		_wait_sig_opt.add_item("[Missing: %s]" % step.signal_name, sig_id)
		_wait_sig_opt.set_item_metadata(sig_id, String(step.signal_name))
		_wait_sig_opt.selected = sig_id
	_set_control_error_state(
		_wait_sig_opt,
		wait_sig_missing,
		(
			"No signal selected for WAIT_SIGNAL step."
			if step.signal_name.is_empty()
			else "Signal '%s' not found on '%s'." % [step.signal_name, target.name]
		),
		""
	)


## Swaps parameter input widget to match the selected method argument or property type.
func _configure_param_widget(arg_meta: Dictionary, target: Node = null) -> void:
	_param_label.visible = false
	_param_edit.visible = false
	_param_bool_chk.visible = false
	_param_enum_opt.visible = false
	_param_num_spin.visible = false
	_param_node_btn.visible = false
	_use_selected_param_btn.visible = false

	if arg_meta.is_empty() or active_editing_idx < 0:
		return

	var step: EventStep = current_trigger.steps[active_editing_idx]
	var v_type: int = int(arg_meta.get("type", TYPE_NIL))

	_param_label.visible = true

	var target_node: Node = target
	if not is_instance_valid(target_node) and is_instance_valid(current_trigger):
		target_node = step.resolve_target(current_trigger, null)

	var enum_opts: Dictionary[int, String] = _get_enum_options(target_node, arg_meta)
	if not enum_opts.is_empty():
		_param_enum_opt.visible = true
		_param_enum_opt.clear()
		var sorted_keys: Array[int] = []
		for val_key: int in enum_opts.keys():
			sorted_keys.append(val_key)
		sorted_keys.sort()

		var current_val: int = -1
		if step.parameter.is_valid_int():
			current_val = step.parameter.to_int()
		elif step.parameter.is_valid_float():
			current_val = int(step.parameter.to_float())

		var selected_opt_idx: int = 0
		for i: int in range(sorted_keys.size()):
			var val_int: int = sorted_keys[i]
			var key_name: String = enum_opts[val_int]
			_param_enum_opt.add_item(key_name, val_int)
			if current_val == val_int or step.parameter.to_lower() == key_name.to_lower():
				selected_opt_idx = i

		if not sorted_keys.is_empty():
			_param_enum_opt.selected = selected_opt_idx
			if step.parameter.is_empty():
				step.parameter = str(sorted_keys[selected_opt_idx])
		return

	match v_type:
		TYPE_BOOL:
			_param_bool_chk.text = "Enabled"
			_param_bool_chk.visible = true
			_param_bool_chk.button_pressed = (step.parameter.to_lower() == "true")
		TYPE_INT, TYPE_FLOAT:
			_param_num_spin.visible = true
			_param_num_spin.step = 1.0 if v_type == TYPE_INT else 0.1
			_param_num_spin.value = step.parameter.to_float()
		TYPE_OBJECT:
			_param_node_btn.visible = true
			_use_selected_param_btn.visible = true
			_param_node_btn.text = (
				step.parameter if not step.parameter.is_empty() else "[Pick Node...]"
			)
		_:
			_param_edit.visible = true
			if _param_edit.text != step.parameter:
				_param_edit.text = step.parameter


## Resolves method parameter or property metadata dictionary for the given step action.
func _resolve_step_arg_meta(target: Node, step: EventStep) -> Dictionary:
	if not is_instance_valid(target) or step.method_name.is_empty():
		return {}

	if step.step_type == EventStep.StepType.CALL_METHOD:
		var scr: GDScript = target.get_script() as GDScript
		if is_instance_valid(scr):
			for m: Dictionary in scr.get_script_method_list():
				var raw_name: Variant = m.get("name")
				if raw_name is String and StringName(str(raw_name)) == step.method_name:
					var raw_args: Variant = m.get("args")
					if raw_args is Array and not (raw_args as Array).is_empty():
						var args_arr: Array = raw_args as Array
						var first_arg: Variant = args_arr[0]
						if first_arg is Dictionary:
							return first_arg as Dictionary
					return {}
		for m: Dictionary in target.get_method_list():
			var raw_name: Variant = m.get("name")
			if raw_name is String and StringName(str(raw_name)) == step.method_name:
				var raw_args: Variant = m.get("args")
				if raw_args is Array and not (raw_args as Array).is_empty():
					var args_arr: Array = raw_args as Array
					var first_arg: Variant = args_arr[0]
					if first_arg is Dictionary:
						return first_arg as Dictionary
				return {}
	else:
		for p: Dictionary in target.get_property_list():
			var raw_name: Variant = p.get("name")
			if raw_name is String and StringName(str(raw_name)) == step.method_name:
				return p
	return {}


## Extracts enum integer to display label mapping from property hint or script class enum.
func _get_enum_options(target: Node, arg_meta: Dictionary) -> Dictionary[int, String]:
	var result: Dictionary[int, String] = {}
	if arg_meta.is_empty():
		return result

	var hint: int = int(arg_meta.get("hint", PROPERTY_HINT_NONE))
	var hint_str: String = str(arg_meta.get("hint_string", ""))

	if hint == PROPERTY_HINT_ENUM and not hint_str.is_empty():
		var parts: PackedStringArray = hint_str.split(",")
		for i: int in range(parts.size()):
			var kv: PackedStringArray = parts[i].split(":")
			var key_name: String = kv[0]
			var val_int: int = kv[1].to_int() if kv.size() > 1 else i
			result[val_int] = key_name
		return result

	var raw_class_name: Variant = arg_meta.get("class_name")
	var c_name: String = str(raw_class_name) if raw_class_name != null else ""
	if c_name.is_empty() or not is_instance_valid(target):
		return result

	var enum_name: String = c_name
	if "." in enum_name:
		var dot_parts: PackedStringArray = enum_name.split(".")
		enum_name = dot_parts[dot_parts.size() - 1]

	var scr: GDScript = target.get_script() as GDScript
	if not is_instance_valid(scr):
		return result

	var constants: Dictionary = scr.get_script_constant_map()
	var raw_enum: Variant = constants.get(StringName(enum_name))
	if raw_enum is Dictionary:
		var enum_dict: Dictionary = raw_enum as Dictionary
		for key: Variant in enum_dict.keys():
			var val_int: int = int(enum_dict.get(key, 0))
			result[val_int] = str(key).capitalize()

	return result


## Formats step parameter for tree display, resolving enum names when applicable.
func _format_step_param_display(step: EventStep) -> String:
	if not is_instance_valid(current_trigger) or step.parameter.is_empty():
		return step.parameter

	var target: Node = step.resolve_target(current_trigger, null)
	if not is_instance_valid(target):
		return step.parameter

	var arg_meta: Dictionary = _resolve_step_arg_meta(target, step)
	if arg_meta.is_empty():
		return step.parameter

	var enum_opts: Dictionary[int, String] = _get_enum_options(target, arg_meta)
	if enum_opts.is_empty():
		return step.parameter

	var param_int: int = -1
	if step.parameter.is_valid_int():
		param_int = step.parameter.to_int()
	elif step.parameter.is_valid_float():
		param_int = int(step.parameter.to_float())

	if enum_opts.has(param_int):
		return enum_opts[param_int]

	for opt_val: int in enum_opts.keys():
		var opt_name: String = enum_opts[opt_val]
		if step.parameter.to_lower() == opt_name.to_lower():
			return opt_name

	return step.parameter


## Opens scene tree node picker dialog for [param mode].
func _open_node_picker(mode: PickerMode) -> void:
	_picker_mode = mode
	if is_instance_valid(_node_search_edit):
		_node_search_edit.text = ""
	_node_picker_tree.clear()
	var scene_root: Node = EditorInterface.get_edited_scene_root()
	if not is_instance_valid(scene_root):
		return
	var root_item: TreeItem = _node_picker_tree.create_item()
	_populate_node_tree(scene_root, root_item)
	_node_picker_dialog.popup_centered(Vector2i(460, 520))
	if is_instance_valid(_node_search_edit):
		_node_search_edit.grab_focus()


## Opens audio file picker modal dialog.
func _on_pick_audio_pressed() -> void:
	if is_instance_valid(_audio_file_dialog):
		_audio_file_dialog.popup_centered(Vector2i(600, 460))


## Assigns selected audio file resource to active step.
func _on_audio_file_selected(path: String) -> void:
	if not is_instance_valid(current_trigger) or active_editing_idx < 0:
		return
	var res: Resource = ResourceLoader.load(path)
	if res is AudioStream:
		_commit_property_change(
			"Set Step Audio Stream",
			current_trigger.steps[active_editing_idx],
			&"audio_stream",
			res as AudioStream
		)


## Filters node picker tree based on user search input.
func _on_node_search_changed(query: String) -> void:
	var root_item: TreeItem = _node_picker_tree.get_root()
	if root_item == null:
		return
	var clean_query: String = query.strip_edges().to_lower()
	_filter_tree_item(root_item, clean_query)


## Recursively filters tree items and auto-expands branches matching [param query].
func _filter_tree_item(item: TreeItem, query: String) -> bool:
	if item == null:
		return false

	var node_text: String = item.get_text(0).to_lower()
	var self_matches: bool = query.is_empty() or node_text.contains(query)
	var any_child_matches: bool = false

	for child: TreeItem in item.get_children():
		if _filter_tree_item(child, query):
			any_child_matches = true

	var should_show: bool = self_matches or any_child_matches
	item.visible = should_show
	if any_child_matches and not query.is_empty():
		item.collapsed = false

	return should_show


## Confirms selection when user double-clicks an item in the node picker tree.
func _on_node_picker_item_activated() -> void:
	_on_node_picker_confirmed()
	_node_picker_dialog.hide()


## Assigns currently selected editor node to active step target.
func _on_use_selected_target_pressed() -> void:
	if not is_instance_valid(current_trigger) or active_editing_idx < 0:
		return
	var picked: Node = _get_first_editor_selected_node()
	if not is_instance_valid(picked) or picked == current_trigger:
		_show_use_selected_hint()
		return
	_clear_status_hint()
	var rel_path: NodePath = current_trigger.get_path_to(picked)
	_commit_property_change(
		"Set Step Target", current_trigger.steps[active_editing_idx], &"target_path", rel_path
	)


## Assigns currently selected editor node to active condition target.
func _on_use_selected_cond_pressed() -> void:
	if not is_instance_valid(current_trigger) or active_cond_idx < 0:
		return
	var picked: Node = _get_first_editor_selected_node()
	if not is_instance_valid(picked) or picked == current_trigger:
		_show_use_selected_hint()
		return
	_clear_status_hint()
	var rel_path: NodePath = current_trigger.get_path_to(picked)
	_commit_property_change(
		"Set Condition Target",
		current_trigger.conditions[active_cond_idx],
		&"target_path",
		rel_path
	)


## Assigns currently selected editor node to active step parameter.
func _on_use_selected_param_pressed() -> void:
	if not is_instance_valid(current_trigger) or active_editing_idx < 0:
		return
	var picked: Node = _get_first_editor_selected_node()
	if not is_instance_valid(picked) or picked == current_trigger:
		_show_use_selected_hint()
		return
	_clear_status_hint()
	var rel_path: NodePath = current_trigger.get_path_to(picked)
	_commit_property_change(
		"Set Step Node Parameter",
		current_trigger.steps[active_editing_idx],
		&"parameter",
		str(rel_path)
	)


## Recursively populates scene tree nodes into picker dialog.
func _populate_node_tree(node: Node, parent_item: TreeItem) -> void:
	var item: TreeItem = _node_picker_tree.create_item(parent_item)
	item.set_text(0, node.name + " (" + node.get_class() + ")")
	item.set_metadata(0, node)
	for child: Node in node.get_children():
		_populate_node_tree(child, item)


## Assigns selected scene node path to active step target, parameter, or condition target.
func _on_node_picker_confirmed() -> void:
	var item: TreeItem = _node_picker_tree.get_selected()
	if item == null or not is_instance_valid(current_trigger):
		return
	var picked: Node = item.get_metadata(0) as Node
	if not is_instance_valid(picked):
		return

	var rel_path: NodePath = current_trigger.get_path_to(picked)
	match _picker_mode:
		PickerMode.STEP_TARGET:
			if active_editing_idx >= 0:
				_commit_property_change(
					"Pick Step Target",
					current_trigger.steps[active_editing_idx],
					&"target_path",
					rel_path
				)
		PickerMode.STEP_PARAM_NODE:
			if active_editing_idx >= 0:
				_commit_property_change(
					"Pick Step Node Parameter",
					current_trigger.steps[active_editing_idx],
					&"parameter",
					str(rel_path)
				)
		PickerMode.COND_TARGET:
			if active_cond_idx >= 0:
				_commit_property_change(
					"Pick Condition Target",
					current_trigger.conditions[active_cond_idx],
					&"target_path",
					rel_path
				)
		PickerMode.SIGNAL_SOURCE:
			_commit_multi_property_change(
				"Pick Signal Source",
				current_trigger,
				{
					&"signal_source_path": rel_path,
					&"trigger_signal_name": &"",
				}
			)


## Populates source button label and signal dropdown for NODE_SIGNAL trigger mode with validation.
func _refresh_signal_source_controls() -> void:
	_trigger_sig_opt.clear()
	var src_path: NodePath = current_trigger.signal_source_path
	_signal_source_btn.text = str(src_path) if not src_path.is_empty() else "[Pick Source...]"
	var source: Node = current_trigger.get_node_or_null(src_path)
	if not is_instance_valid(source):
		var src_err: String = (
			"Missing signal source node path."
			if src_path.is_empty()
			else "Signal source node '%s' not found." % src_path
		)
		_set_control_error_state(_signal_source_btn, true, src_err, "Pick signal source node")
		_trigger_sig_opt.add_item("(Pick Source Node)")
		_set_control_error_state(_trigger_sig_opt, true, src_err, "")
		return

	_set_control_error_state(_signal_source_btn, false, "", "Pick signal source node")

	var scr: Script = source.get_script() as Script
	var seen: Dictionary = {}
	var sig_id: int = 0
	var selected_idx: int = -1

	if is_instance_valid(scr):
		for s: Dictionary in scr.get_script_signal_list():
			var s_name: String = str(s.get("name", ""))
			if s_name.is_empty() or s_name.begins_with("@") or seen.has(s_name):
				continue
			seen[s_name] = true
			_trigger_sig_opt.add_item(s_name, sig_id)
			_trigger_sig_opt.set_item_metadata(sig_id, s_name)
			if s_name == String(current_trigger.trigger_signal_name):
				selected_idx = sig_id
			sig_id += 1

	for s: Dictionary in source.get_signal_list():
		var s_name: String = str(s.get("name", ""))
		if s_name.is_empty() or s_name.begins_with("@") or seen.has(s_name):
			continue
		seen[s_name] = true
		_trigger_sig_opt.add_item(s_name, sig_id)
		_trigger_sig_opt.set_item_metadata(sig_id, s_name)
		if s_name == String(current_trigger.trigger_signal_name):
			selected_idx = sig_id
		sig_id += 1

	if selected_idx >= 0:
		_trigger_sig_opt.selected = selected_idx
		_set_control_error_state(_trigger_sig_opt, false, "", "")
	elif not current_trigger.trigger_signal_name.is_empty():
		var missing_sig: String = String(current_trigger.trigger_signal_name)
		_trigger_sig_opt.add_item("[Missing: %s]" % missing_sig, sig_id)
		_trigger_sig_opt.set_item_metadata(sig_id, missing_sig)
		_trigger_sig_opt.selected = sig_id
		_set_control_error_state(
			_trigger_sig_opt,
			true,
			"Signal '%s' not found on '%s'." % [missing_sig, source.name],
			""
		)
	elif _trigger_sig_opt.item_count > 0:
		_trigger_sig_opt.selected = 0
		var first_sig: String = str(_trigger_sig_opt.get_item_metadata(0))
		current_trigger.trigger_signal_name = StringName(first_sig)
		_set_control_error_state(_trigger_sig_opt, false, "", "")
	else:
		_set_control_error_state(
			_trigger_sig_opt, true, "No signals available on '%s'." % source.name, ""
		)


## Updates [member EventSequenceTrigger.trigger_mode] from top toolbar dropdown.
func _on_trigger_mode_selected(idx: int) -> void:
	if _updating_ui or not is_instance_valid(current_trigger):
		return
	_commit_property_change(
		"Set Trigger Mode",
		current_trigger,
		&"trigger_mode",
		idx as EventSequenceTrigger.TriggerMode
	)


## Assigns currently selected editor node as external signal trigger source.
func _on_use_selected_source_pressed() -> void:
	if not is_instance_valid(current_trigger):
		return
	var picked: Node = _get_first_editor_selected_node()
	if not is_instance_valid(picked) or picked == current_trigger:
		_show_use_selected_hint()
		return
	_clear_status_hint()
	_commit_multi_property_change(
		"Set Signal Source",
		current_trigger,
		{
			&"signal_source_path": current_trigger.get_path_to(picked),
			&"trigger_signal_name": &"",
		}
	)


## Updates [member EventSequenceTrigger.trigger_signal_name] from signal dropdown.
func _on_trigger_sig_selected(idx: int) -> void:
	if _updating_ui or not is_instance_valid(current_trigger):
		return
	var sig_meta: Variant = _trigger_sig_opt.get_item_metadata(idx)
	var sig_name: String = sig_meta if sig_meta is String else ""
	_commit_property_change(
		"Set Trigger Signal", current_trigger, &"trigger_signal_name", StringName(sig_name)
	)


## Updates activator collision mask bit when a layer checkbox is toggled.
func _on_layer_mask_toggled(pressed: bool, bit: int) -> void:
	if _updating_ui or not is_instance_valid(current_trigger):
		return
	var new_mask: int = (
		(current_trigger.activator_mask | bit)
		if pressed
		else (current_trigger.activator_mask & ~bit)
	)
	_commit_property_change("Toggle Activator Layer", current_trigger, &"activator_mask", new_mask)


## Toggles all standard activator layers on or off.
func _on_any_mask_toggled(pressed: bool) -> void:
	if _updating_ui or not is_instance_valid(current_trigger):
		return
	_commit_property_change(
		"Toggle Any Activator Layer",
		current_trigger,
		&"activator_mask",
		MASK_ALL if pressed else MASK_PLAYER
	)


## Updates trigger_once property on inspected trigger.
func _on_trigger_once_toggled(pressed: bool) -> void:
	if _updating_ui or not is_instance_valid(current_trigger):
		return
	_commit_property_change("Toggle Trigger Once", current_trigger, &"trigger_once", pressed)


## Appends a new [EventCondition] to the current trigger.
func _on_add_condition_pressed() -> void:
	if not is_instance_valid(current_trigger):
		return
	var new_conditions: Array[EventCondition] = current_trigger.conditions.duplicate()
	new_conditions.append(EventCondition.new())
	_commit_conditions_change("Add Condition", new_conditions, new_conditions.size() - 1)


## Removes the selected [EventCondition] from the current trigger.
func _on_del_condition_pressed() -> void:
	if not is_instance_valid(current_trigger) or active_cond_idx < 0:
		return
	if active_cond_idx >= current_trigger.conditions.size():
		return
	var new_conditions: Array[EventCondition] = current_trigger.conditions.duplicate()
	new_conditions.remove_at(active_cond_idx)
	var next_idx: int = mini(active_cond_idx, new_conditions.size() - 1)
	_commit_conditions_change("Delete Condition", new_conditions, next_idx)


## Selects a condition row for editing.
func _on_cond_row_selected() -> void:
	var item: TreeItem = _cond_tree.get_selected()
	if item == null:
		return
	active_cond_idx = item.get_metadata(0)
	_load_condition_into_editor(active_cond_idx)
	_update_delete_button_states()


## Clears active condition selection when clicking empty tree space.
func _on_cond_nothing_selected() -> void:
	if _updating_ui:
		return
	active_cond_idx = -1
	if is_instance_valid(_cond_editor_scroll):
		_cond_editor_scroll.visible = false
	_update_delete_button_states()


## Updates condition type from dropdown.
func _on_cond_type_selected(idx: int) -> void:
	if _updating_ui or not is_instance_valid(current_trigger) or active_cond_idx < 0:
		return
	_commit_property_change(
		"Set Condition Type",
		current_trigger.conditions[active_cond_idx],
		&"cond_type",
		idx as EventCondition.CondType
	)


## Updates required physics layer mask on active condition.
func _on_cond_layer_selected(idx: int) -> void:
	if _updating_ui or not is_instance_valid(current_trigger) or active_cond_idx < 0:
		return
	var mask: int = _cond_layer_opt.get_item_id(idx)
	_commit_property_change(
		"Set Condition Layer Mask",
		current_trigger.conditions[active_cond_idx],
		&"required_layer_mask",
		mask
	)


## Updates target_is_activator flag on active condition.
func _on_cond_activator_toggled(pressed: bool) -> void:
	if _updating_ui or not is_instance_valid(current_trigger) or active_cond_idx < 0:
		return
	_commit_property_change(
		"Toggle Condition Activator Target",
		current_trigger.conditions[active_cond_idx],
		&"target_is_activator",
		pressed
	)


## Updates property_name on active condition.
func _on_cond_prop_selected(idx: int) -> void:
	if _updating_ui or not is_instance_valid(current_trigger) or active_cond_idx < 0:
		return
	var prop: String = str(_cond_prop_opt.get_item_metadata(idx))
	_commit_property_change(
		"Set Condition Property",
		current_trigger.conditions[active_cond_idx],
		&"property_name",
		StringName(prop)
	)


## Updates comparison operator on active condition.
func _on_cond_op_selected(idx: int) -> void:
	if _updating_ui or not is_instance_valid(current_trigger) or active_cond_idx < 0:
		return
	_commit_property_change(
		"Set Condition Operator",
		current_trigger.conditions[active_cond_idx],
		&"compare_op",
		idx as EventCondition.CompareOp
	)


## Updates comparison value string on active condition.
func _on_cond_val_changed(new_text: String) -> void:
	if _updating_ui or not is_instance_valid(current_trigger) or active_cond_idx < 0:
		return
	_commit_property_change(
		"Set Condition Value",
		current_trigger.conditions[active_cond_idx],
		&"compare_value",
		new_text,
		UndoRedo.MERGE_ENDS
	)


## Moves selected step up or down in execution order.
func _on_move_step_pressed(dir: int) -> void:
	if not is_instance_valid(current_trigger) or active_editing_idx < 0:
		return
	var new_idx: int = active_editing_idx + dir
	if new_idx < 0 or new_idx >= current_trigger.steps.size():
		return
	var new_steps: Array[EventStep] = current_trigger.steps.duplicate()
	var tmp: EventStep = new_steps[active_editing_idx]
	new_steps[active_editing_idx] = new_steps[new_idx]
	new_steps[new_idx] = tmp
	_commit_steps_change("Reorder Step", new_steps, new_idx)


## Appends a new blank [EventStep] to the current trigger.
func _on_add_sequence_pressed() -> void:
	if not is_instance_valid(current_trigger):
		return
	var new_steps: Array[EventStep] = current_trigger.steps.duplicate()
	new_steps.append(EventStep.new())
	_commit_steps_change("Add Step", new_steps, new_steps.size() - 1)


## Deletes the currently selected [EventStep].
func _on_delete_step_pressed() -> void:
	if not is_instance_valid(current_trigger) or active_editing_idx < 0:
		return
	if active_editing_idx >= current_trigger.steps.size():
		return
	var new_steps: Array[EventStep] = current_trigger.steps.duplicate()
	new_steps.remove_at(active_editing_idx)
	var next_idx: int = mini(active_editing_idx, new_steps.size() - 1)
	_commit_steps_change("Delete Step", new_steps, next_idx)


## Selects a step row in the table for editing.
func _on_step_row_selected() -> void:
	var item: TreeItem = _tree_view.get_selected()
	if item == null:
		return
	active_editing_idx = item.get_metadata(0)
	_load_step_into_editor(active_editing_idx)
	_update_delete_button_states()


## Clears active step selection when clicking empty tree space.
func _on_step_nothing_selected() -> void:
	if _updating_ui:
		return
	active_editing_idx = -1
	if is_instance_valid(_detail_scroll):
		_detail_scroll.visible = false
	_update_delete_button_states()


## Synchronizes enabled state of condition and step delete buttons with active row selection.
func _update_delete_button_states() -> void:
	var has_trigger: bool = is_instance_valid(current_trigger) and current_trigger.is_inside_tree()
	if is_instance_valid(_del_cond_btn):
		_del_cond_btn.disabled = not (
			has_trigger
			and active_cond_idx >= 0
			and active_cond_idx < current_trigger.conditions.size()
		)
	if is_instance_valid(_del_step_btn):
		_del_step_btn.disabled = not (
			has_trigger
			and active_editing_idx >= 0
			and active_editing_idx < current_trigger.steps.size()
		)


## Updates execution flow mode on active step.
func _on_mode_opt_selected(idx: int) -> void:
	if _updating_ui or not is_instance_valid(current_trigger) or active_editing_idx < 0:
		return
	_commit_property_change(
		"Set Step Exec Mode",
		current_trigger.steps[active_editing_idx],
		&"exec_mode",
		idx as EventStep.ExecMode
	)


## Updates step action type and resets default parameters when switching modes.
func _on_type_opt_selected(idx: int) -> void:
	if _updating_ui or not is_instance_valid(current_trigger) or active_editing_idx < 0:
		return
	var step: EventStep = current_trigger.steps[active_editing_idx]
	var new_type: EventStep.StepType = idx as EventStep.StepType
	var has_bool_default: bool = (
		new_type == EventStep.StepType.PLAYER_LOCK or new_type == EventStep.StepType.NPC_FOLLOW
	)
	var changes: Dictionary = {
		&"step_type": new_type,
		&"method_name": &"",
		&"parameter": "true" if has_bool_default else "",
	}
	if new_type == EventStep.StepType.CAMERA_FOV:
		changes[&"angle_deg"] = 110.0
	elif new_type == EventStep.StepType.CAMERA_TILT:
		changes[&"angle_deg"] = 20.0
	elif new_type == EventStep.StepType.PUSH_PLAYER:
		changes[&"angle_deg"] = 22.0
		changes[&"distance"] = 1.2
		changes[&"duration"] = 0.65
		changes[&"fade_hold_duration"] = 2.0
	_commit_multi_property_change("Set Step Type", step, changes)


## Updates target_is_activator flag on active step.
func _on_step_activator_toggled(pressed: bool) -> void:
	if _updating_ui or not is_instance_valid(current_trigger) or active_editing_idx < 0:
		return
	_commit_property_change(
		"Toggle Step Activator Target",
		current_trigger.steps[active_editing_idx],
		&"target_is_activator",
		pressed
	)


## Refreshes action dropdown when built-in engine methods toggle changes.
func _on_engine_methods_toggled(_pressed: bool) -> void:
	if _updating_ui or not is_instance_valid(current_trigger) or active_editing_idx < 0:
		return
	_load_step_into_editor(active_editing_idx)


## Updates fire_once flag on active step.
func _on_fire_once_toggled(pressed: bool) -> void:
	if _updating_ui or not is_instance_valid(current_trigger) or active_editing_idx < 0:
		return
	_commit_property_change(
		"Toggle Step Fire Once", current_trigger.steps[active_editing_idx], &"fire_once", pressed
	)


## Updates selected method or property name and reconfigures typed parameter widget.
func _on_action_opt_selected(idx: int) -> void:
	if _updating_ui or not is_instance_valid(current_trigger) or active_editing_idx < 0:
		return
	var meta: Dictionary = _action_opt.get_item_metadata(idx)
	var step: EventStep = current_trigger.steps[active_editing_idx]
	_commit_multi_property_change(
		"Set Step Action",
		step,
		{
			&"method_name": StringName(meta.get("name", "")),
			&"parameter": "",
		}
	)


## Updates string parameter on active step.
func _on_param_string_changed(new_text: String) -> void:
	if _updating_ui or not is_instance_valid(current_trigger) or active_editing_idx < 0:
		return
	_commit_property_change(
		"Set Step Parameter",
		current_trigger.steps[active_editing_idx],
		&"parameter",
		new_text,
		UndoRedo.MERGE_ENDS
	)


## Updates boolean parameter on active step.
func _on_param_bool_toggled(pressed: bool) -> void:
	if _updating_ui or not is_instance_valid(current_trigger) or active_editing_idx < 0:
		return
	_commit_property_change(
		"Toggle Step Boolean Parameter",
		current_trigger.steps[active_editing_idx],
		&"parameter",
		"true" if pressed else "false"
	)


## Updates enum integer parameter on active step.
func _on_param_enum_selected(idx: int) -> void:
	if _updating_ui or not is_instance_valid(current_trigger) or active_editing_idx < 0:
		return
	var enum_val: int = _param_enum_opt.get_item_id(idx)
	_commit_property_change(
		"Set Step Enum Parameter",
		current_trigger.steps[active_editing_idx],
		&"parameter",
		str(enum_val)
	)


## Updates numeric parameter on active step.
func _on_param_num_changed(value: float) -> void:
	if _updating_ui or not is_instance_valid(current_trigger) or active_editing_idx < 0:
		return
	_commit_property_change(
		"Set Step Numeric Parameter",
		current_trigger.steps[active_editing_idx],
		&"parameter",
		str(value),
		UndoRedo.MERGE_ENDS
	)


## Updates distance value on active step.
func _on_dist_changed(value: float) -> void:
	if _updating_ui or not is_instance_valid(current_trigger) or active_editing_idx < 0:
		return
	_commit_property_change(
		"Set Step Distance",
		current_trigger.steps[active_editing_idx],
		&"distance",
		value,
		UndoRedo.MERGE_ENDS
	)


## Updates single axis of offset_vector on active step.
func _on_offset_axis_changed(value: float, axis: int) -> void:
	if _updating_ui or not is_instance_valid(current_trigger) or active_editing_idx < 0:
		return
	var vec: Vector3 = current_trigger.steps[active_editing_idx].offset_vector
	if axis == 0:
		vec.x = value
	elif axis == 1:
		vec.y = value
	else:
		vec.z = value
	_commit_property_change(
		"Set Step Offset",
		current_trigger.steps[active_editing_idx],
		&"offset_vector",
		vec,
		UndoRedo.MERGE_ENDS
	)


## Updates angle_deg value on active step.
func _on_angle_changed(value: float) -> void:
	if _updating_ui or not is_instance_valid(current_trigger) or active_editing_idx < 0:
		return
	_commit_property_change(
		"Set Step Angle",
		current_trigger.steps[active_editing_idx],
		&"angle_deg",
		value,
		UndoRedo.MERGE_ENDS
	)


## Updates effect_intensity value on active step.
func _on_intensity_changed(value: float) -> void:
	if _updating_ui or not is_instance_valid(current_trigger) or active_editing_idx < 0:
		return
	_commit_property_change(
		"Set Step Intensity",
		current_trigger.steps[active_editing_idx],
		&"effect_intensity",
		value,
		UndoRedo.MERGE_ENDS
	)


## Updates audio_start_offset value on active step.
func _on_audio_offset_changed(value: float) -> void:
	if _updating_ui or not is_instance_valid(current_trigger) or active_editing_idx < 0:
		return
	_commit_property_change(
		"Set Step Audio Offset",
		current_trigger.steps[active_editing_idx],
		&"audio_start_offset",
		value,
		UndoRedo.MERGE_ENDS
	)


## Updates duration value on active step.
func _on_duration_changed(value: float) -> void:
	if _updating_ui or not is_instance_valid(current_trigger) or active_editing_idx < 0:
		return
	_commit_property_change(
		"Set Step Duration",
		current_trigger.steps[active_editing_idx],
		&"duration",
		value,
		UndoRedo.MERGE_ENDS
	)


## Updates fade_hold_duration value on active step.
func _on_fade_hold_changed(value: float) -> void:
	if _updating_ui or not is_instance_valid(current_trigger) or active_editing_idx < 0:
		return
	_commit_property_change(
		"Set Step Fade Hold",
		current_trigger.steps[active_editing_idx],
		&"fade_hold_duration",
		value,
		UndoRedo.MERGE_ENDS
	)


## Updates fade_out_duration value on active step.
func _on_fade_out_changed(value: float) -> void:
	if _updating_ui or not is_instance_valid(current_trigger) or active_editing_idx < 0:
		return
	_commit_property_change(
		"Set Step Fade Out",
		current_trigger.steps[active_editing_idx],
		&"fade_out_duration",
		value,
		UndoRedo.MERGE_ENDS
	)


## Updates fade_color value on active step.
func _on_fade_color_changed(color: Color) -> void:
	if _updating_ui or not is_instance_valid(current_trigger) or active_editing_idx < 0:
		return
	_commit_property_change(
		"Set Step Fade Color",
		current_trigger.steps[active_editing_idx],
		&"fade_color",
		color,
		UndoRedo.MERGE_ENDS
	)


## Updates awaited signal name on active step.
func _on_wait_sig_selected(idx: int) -> void:
	if _updating_ui or not is_instance_valid(current_trigger) or active_editing_idx < 0:
		return
	var sig_name: String = str(_wait_sig_opt.get_item_metadata(idx))
	_commit_property_change(
		"Set Step Wait Signal",
		current_trigger.steps[active_editing_idx],
		&"signal_name",
		StringName(sig_name)
	)


## Updates required continuous gaze duration on active step.
func _on_look_time_changed(val: float) -> void:
	if _updating_ui or not is_instance_valid(current_trigger) or active_editing_idx < 0:
		return
	_commit_property_change(
		"Set Step Look Time",
		current_trigger.steps[active_editing_idx],
		&"look_time",
		val,
		UndoRedo.MERGE_ENDS
	)


## Updates look tolerance threshold on active step.
func _on_look_tol_changed(val: float) -> void:
	if _updating_ui or not is_instance_valid(current_trigger) or active_editing_idx < 0:
		return
	_commit_property_change(
		"Set Step Look Tolerance",
		current_trigger.steps[active_editing_idx],
		&"look_tolerance",
		val,
		UndoRedo.MERGE_ENDS
	)


## Updates delay duration on active step.
func _on_delay_changed(value: float) -> void:
	if _updating_ui or not is_instance_valid(current_trigger) or active_editing_idx < 0:
		return
	_commit_property_change(
		"Set Step Delay",
		current_trigger.steps[active_editing_idx],
		&"delay",
		value,
		UndoRedo.MERGE_ENDS
	)


## Creates an undoable action for a single property change on [param target_obj].
func _commit_property_change(
	action_name: String,
	target_obj: Object,
	prop: StringName,
	new_value: Variant,
	merge_mode: int = UndoRedo.MERGE_DISABLE
) -> void:
	if not is_instance_valid(target_obj):
		return
	var old_value: Variant = target_obj.get(prop)
	if old_value == new_value:
		return

	if _has_undo_redo():
		_create_undo_action(action_name, merge_mode)
		_undo_redo.call(&"add_do_property", target_obj, prop, new_value)
		_undo_redo.call(&"add_undo_property", target_obj, prop, old_value)
		_add_do_applied_callback(current_trigger, active_cond_idx, active_editing_idx)
		_add_undo_applied_callback(current_trigger, active_cond_idx, active_editing_idx)
		_undo_redo.call(&"commit_action")
	else:
		target_obj.set(prop, new_value)
		_on_undo_redo_applied(current_trigger, active_cond_idx, active_editing_idx)


## Creates an undoable action mutating multiple properties atomically on [param target_obj].
func _commit_multi_property_change(
	action_name: String, target_obj: Object, changes: Dictionary
) -> void:
	if not is_instance_valid(target_obj) or changes.is_empty():
		return
	var old_values: Dictionary = {}
	var has_diff: bool = false
	for prop_key: Variant in changes.keys():
		var prop_name: StringName = StringName(prop_key)
		var old_val: Variant = target_obj.get(prop_name)
		old_values[prop_name] = old_val
		if old_val != changes[prop_key]:
			has_diff = true
	if not has_diff:
		return

	if _has_undo_redo():
		_create_undo_action(action_name, UndoRedo.MERGE_DISABLE)
		for prop_key: Variant in changes.keys():
			var prop_name: StringName = StringName(prop_key)
			_undo_redo.call(&"add_do_property", target_obj, prop_name, changes[prop_key])
			_undo_redo.call(&"add_undo_property", target_obj, prop_name, old_values[prop_name])
		_add_do_applied_callback(current_trigger, active_cond_idx, active_editing_idx)
		_add_undo_applied_callback(current_trigger, active_cond_idx, active_editing_idx)
		_undo_redo.call(&"commit_action")
	else:
		for prop_key: Variant in changes.keys():
			target_obj.set(StringName(prop_key), changes[prop_key])
		_on_undo_redo_applied(current_trigger, active_cond_idx, active_editing_idx)


## Creates an undoable action replacing [member EventSequenceTrigger.conditions].
func _commit_conditions_change(
	action_name: String, new_conditions: Array[EventCondition], new_cond_idx: int
) -> void:
	if not is_instance_valid(current_trigger):
		return
	var old_conditions: Array[EventCondition] = current_trigger.conditions.duplicate()
	var old_cond_idx: int = active_cond_idx

	if _has_undo_redo():
		_create_undo_action(action_name, UndoRedo.MERGE_DISABLE)
		_undo_redo.call(&"add_do_property", current_trigger, &"conditions", new_conditions)
		_undo_redo.call(&"add_undo_property", current_trigger, &"conditions", old_conditions)
		_add_do_applied_callback(current_trigger, new_cond_idx, active_editing_idx)
		_add_undo_applied_callback(current_trigger, old_cond_idx, active_editing_idx)
		_undo_redo.call(&"commit_action")
	else:
		current_trigger.conditions = new_conditions
		_on_undo_redo_applied(current_trigger, new_cond_idx, active_editing_idx)


## Creates an undoable action replacing [member EventSequenceTrigger.steps].
func _commit_steps_change(
	action_name: String, new_steps: Array[EventStep], new_step_idx: int
) -> void:
	if not is_instance_valid(current_trigger):
		return
	var old_steps: Array[EventStep] = current_trigger.steps.duplicate()
	var old_step_idx: int = active_editing_idx

	if _has_undo_redo():
		_create_undo_action(action_name, UndoRedo.MERGE_DISABLE)
		_undo_redo.call(&"add_do_property", current_trigger, &"steps", new_steps)
		_undo_redo.call(&"add_undo_property", current_trigger, &"steps", old_steps)
		_add_do_applied_callback(current_trigger, active_cond_idx, new_step_idx)
		_add_undo_applied_callback(current_trigger, active_cond_idx, old_step_idx)
		_undo_redo.call(&"commit_action")
	else:
		current_trigger.steps = new_steps
		_on_undo_redo_applied(current_trigger, active_cond_idx, new_step_idx)


## Restores selection indices and refreshes UI and 3D gizmos after do/undo.
func _on_undo_redo_applied(trigger: EventSequenceTrigger, cond_idx: int, step_idx: int) -> void:
	if is_instance_valid(trigger):
		trigger.update_gizmos()
	if not (_undo_redo is EditorUndoRedoManager):
		_mark_scene_unsaved()
	if current_trigger == trigger and is_instance_valid(trigger):
		active_cond_idx = (
			clampi(cond_idx, 0, trigger.conditions.size() - 1)
			if cond_idx >= 0 and not trigger.conditions.is_empty()
			else -1
		)
		active_editing_idx = (
			clampi(step_idx, 0, trigger.steps.size() - 1)
			if step_idx >= 0 and not trigger.steps.is_empty()
			else -1
		)
		refresh_view()


## Returns true if a valid [EditorUndoRedoManager] or [UndoRedo] instance is attached.
func _has_undo_redo() -> bool:
	return is_instance_valid(_undo_redo) and _undo_redo.has_method(&"create_action")


## Begins an undoable action on [EditorUndoRedoManager] (scoped to trigger) or [UndoRedo].
func _create_undo_action(action_name: String, merge_mode: int) -> void:
	if _undo_redo is EditorUndoRedoManager:
		(_undo_redo as EditorUndoRedoManager).create_action(
			action_name, merge_mode as UndoRedo.MergeMode, current_trigger
		)
	else:
		_undo_redo.call(&"create_action", action_name, merge_mode)


## Registers the post-do UI/gizmo refresh callback on [EditorUndoRedoManager] or [UndoRedo].
func _add_do_applied_callback(trigger: EventSequenceTrigger, cond_idx: int, step_idx: int) -> void:
	if _undo_redo is EditorUndoRedoManager:
		(_undo_redo as EditorUndoRedoManager).add_do_method(
			self, &"_on_undo_redo_applied", trigger, cond_idx, step_idx
		)
	elif _undo_redo is UndoRedo:
		(_undo_redo as UndoRedo).add_do_method(
			_on_undo_redo_applied.bind(trigger, cond_idx, step_idx)
		)


## Registers the post-undo UI/gizmo refresh callback on [EditorUndoRedoManager] or [UndoRedo].
func _add_undo_applied_callback(
	trigger: EventSequenceTrigger, cond_idx: int, step_idx: int
) -> void:
	if _undo_redo is EditorUndoRedoManager:
		(_undo_redo as EditorUndoRedoManager).add_undo_method(
			self, &"_on_undo_redo_applied", trigger, cond_idx, step_idx
		)
	elif _undo_redo is UndoRedo:
		(_undo_redo as UndoRedo).add_undo_method(
			_on_undo_redo_applied.bind(trigger, cond_idx, step_idx)
		)


## Marks the edited scene unsaved when running inside the Godot editor.
func _mark_scene_unsaved() -> void:
	if Engine.is_editor_hint():
		EditorInterface.mark_scene_as_unsaved()


## Returns the first valid selected node that is not [member current_trigger], or null.
func _get_first_editor_selected_node() -> Node:
	var nodes: Array[Node] = _get_editor_selected_nodes()
	return resolve_selected_target_node(nodes, current_trigger)


## Returns currently selected editor nodes, or test-injected nodes when configured.
func _get_editor_selected_nodes() -> Array[Node]:
	if _selected_nodes_provider.is_valid():
		var provided: Variant = _selected_nodes_provider.call()
		var out: Array[Node] = []
		if provided is Array:
			for entry: Variant in provided:
				if entry is Node:
					out.append(entry as Node)
		return out
	if not Engine.is_editor_hint():
		return []
	var selection: EditorSelection = EditorInterface.get_selection()
	if not is_instance_valid(selection):
		return []
	return selection.get_selected_nodes()


## Scans [param nodes] and returns the first valid in-tree node that is not [param excluded_node].
static func resolve_selected_target_node(nodes: Array[Node], excluded_node: Node) -> Node:
	for node: Node in nodes:
		if not is_instance_valid(node) or not node.is_inside_tree():
			continue
		if node == excluded_node:
			continue
		return node
	return null


## Toggles pinned trigger state from the top toolbar Pin button.
func _on_pin_trigger_toggled(pressed: bool) -> void:
	if _updating_ui:
		return
	set_pinned(pressed)


## Clears pin state and resets inspection if the pinned trigger leaves the scene tree.
func _on_pinned_trigger_tree_exiting() -> void:
	var exited_trigger: EventSequenceTrigger = _pinned_trigger
	_clear_pin_state()
	_clear_status_hint()
	if current_trigger == exited_trigger:
		current_trigger = null
		current_node = null
		active_cond_idx = -1
		active_editing_idx = -1
	refresh_view()


## Validates that a pinned trigger is still valid and inside the scene tree.
func _validate_pin_state() -> void:
	if not _is_pinned:
		return
	if not is_instance_valid(_pinned_trigger) or not _pinned_trigger.is_inside_tree():
		_clear_pin_state()


## Disconnects [member _pinned_trigger] tree_exiting listener and clears pin flags.
func _clear_pin_state() -> void:
	_disconnect_pinned_trigger()
	_is_pinned = false
	_pinned_trigger = null


## Safely disconnects [signal Node.tree_exiting] on [member _pinned_trigger].
func _disconnect_pinned_trigger() -> void:
	if is_instance_valid(_pinned_trigger):
		if _pinned_trigger.tree_exiting.is_connected(_on_pinned_trigger_tree_exiting):
			_pinned_trigger.tree_exiting.disconnect(_on_pinned_trigger_tree_exiting)


## Synchronizes header label and Pin button state without re-triggering signal handlers.
func _sync_pin_button_ui() -> void:
	var prev_updating: bool = _updating_ui
	_updating_ui = true
	var has_trigger: bool = is_instance_valid(current_trigger) and current_trigger.is_inside_tree()
	if is_instance_valid(_pin_trigger_btn):
		_pin_trigger_btn.visible = has_trigger
		_pin_trigger_btn.button_pressed = _is_pinned and has_trigger
		_pin_trigger_btn.text = "Pinned" if (_is_pinned and has_trigger) else "Pin"
	if is_instance_valid(_header_label) and has_trigger:
		_header_label.text = (
			"Trigger: " + current_trigger.name + (" [Pinned]" if _is_pinned else "")
		)
	_updating_ui = prev_updating


## Shows an inline guidance hint when Use Selected has no valid non-trigger node selected.
func _show_use_selected_hint() -> void:
	if not is_instance_valid(_status_hint_label):
		return
	if is_pinned():
		_status_hint_label.text = (
			"Select a target node in the Scene tree or 3D viewport (other than this trigger), "
			+ "then click Use Selected."
		)
	else:
		_status_hint_label.text = ("Pin the trigger or Ctrl-select another target node, then click Use Selected.")
	_status_hint_label.visible = true


## Clears and hides the inline Use Selected guidance hint.
func _clear_status_hint() -> void:
	if is_instance_valid(_status_hint_label):
		_status_hint_label.text = ""
		_status_hint_label.visible = false


## Selects [param target_node] in the Godot editor Scene Tree when running inside the editor.
func _select_node_in_editor(target_node: Node) -> void:
	if not is_instance_valid(target_node):
		return
	if is_pinned() and target_node != current_trigger:
		set_pinned(false)
	if Engine.is_editor_hint():
		var selection: EditorSelection = EditorInterface.get_selection()
		if is_instance_valid(selection):
			selection.clear()
			selection.add_node(target_node)
	if target_node is EventSequenceTrigger:
		inspect_trigger(target_node as EventSequenceTrigger)
	elif target_node is Node3D:
		inspect_node(target_node as Node3D)


## Resolves the active scene root from [param override_root], [EditorInterface], or node tree.
func _get_scene_root(reference_node: Node = null, override_root: Node = null) -> Node:
	if is_instance_valid(override_root):
		return override_root
	if Engine.is_editor_hint():
		var edited_root: Node = EditorInterface.get_edited_scene_root()
		if is_instance_valid(edited_root):
			return edited_root
	if is_instance_valid(reference_node):
		if is_instance_valid(reference_node.owner):
			return reference_node.owner
		if reference_node.is_inside_tree():
			var cur: Node = reference_node.get_tree().current_scene
			if is_instance_valid(cur):
				return cur
		var top: Node = reference_node
		while is_instance_valid(top.get_parent()):
			top = top.get_parent()
		return top
	return null


## Applies red error color, tinted background, and tooltip across [param col_count] columns.
func _mark_tree_item_error(item: TreeItem, col_count: int, err_msg: String) -> void:
	for col: int in range(col_count):
		item.set_custom_color(col, COLOR_ERROR)
		item.set_custom_bg_color(col, COLOR_ERROR_BG)
		item.set_tooltip_text(col, err_msg)


## Toggles red error font color and descriptive tooltip on a toolbar or drawer control.
func _set_control_error_state(
	ctrl: Control, is_error: bool, error_tooltip: String, normal_tooltip: String
) -> void:
	if not is_instance_valid(ctrl):
		return
	if is_error:
		ctrl.add_theme_color_override(&"font_color", COLOR_ERROR)
		ctrl.tooltip_text = error_tooltip
	else:
		ctrl.remove_theme_color_override(&"font_color")
		ctrl.tooltip_text = normal_tooltip


## Validates [param cond] against [param trigger], returning an error message or empty string.
static func validate_condition(trigger: EventSequenceTrigger, cond: EventCondition) -> String:
	if not is_instance_valid(trigger) or cond == null:
		return ""
	match cond.cond_type:
		EventCondition.CondType.VOLUME_HAS_LAYER:
			return ""
		EventCondition.CondType.VOLUME_HAS_NODE:
			if cond.target_path.is_empty():
				return "Condition has no target node path assigned."
			var target: Node = trigger.get_node_or_null(cond.target_path)
			if not is_instance_valid(target):
				return "Condition target node '%s' not found." % cond.target_path
			return ""
		EventCondition.CondType.PROPERTY_COMPARE:
			if cond.target_is_activator:
				if cond.property_name.is_empty():
					return "Activator property condition has no property selected."
				return ""
			if cond.target_path.is_empty():
				return "Property condition has no target node path assigned."
			var target: Node = trigger.get_node_or_null(cond.target_path)
			if not is_instance_valid(target):
				return "Condition target node '%s' not found." % cond.target_path
			if cond.property_name.is_empty():
				return "Property condition has no property selected."
			if not EventStep._target_has_property(target, cond.property_name):
				return "Property '%s' not found on '%s'." % [cond.property_name, target.name]
			return ""
	return ""


## Validates [param step] against [param trigger], returning an error message or empty string.
static func validate_step(trigger: EventSequenceTrigger, step: EventStep) -> String:
	if not is_instance_valid(trigger) or step == null:
		return ""

	var requires_target: bool = EventSequencerGizmoPlugin._step_requires_target(step)
	var resolved: Array[Node] = []

	if not step.target_is_activator:
		if requires_target and step.target_path.is_empty():
			return "Step has no target node path assigned."
		if not step.target_path.is_empty():
			resolved = step.resolve_targets(trigger, null)
			if resolved.is_empty():
				return "Target node '%s' not found." % step.target_path
			if step.step_type == EventStep.StepType.CALL_METHOD:
				if step.method_name.is_empty():
					return "CALL_METHOD step has no method selected."
				for t: Node in resolved:
					if is_instance_valid(t) and not t.has_method(step.method_name):
						return "Method '%s' not found on '%s'." % [step.method_name, t.name]
			elif step.step_type == EventStep.StepType.SET_PROPERTY:
				if step.method_name.is_empty():
					return "SET_PROPERTY step has no property selected."
				for t: Node in resolved:
					if (
						is_instance_valid(t)
						and not EventStep._target_has_property(t, step.method_name)
					):
						return "Property '%s' not found on '%s'." % [step.method_name, t.name]
			if step.exec_mode == EventStep.ExecMode.WAIT_SIGNAL:
				if step.signal_name.is_empty():
					return "WAIT_SIGNAL step has no signal selected."
				if not resolved[0].has_signal(step.signal_name):
					return "Signal '%s' not found on '%s'." % [step.signal_name, resolved[0].name]
	else:
		if (
			(
				step.step_type == EventStep.StepType.CALL_METHOD
				or step.step_type == EventStep.StepType.SET_PROPERTY
			)
			and step.method_name.is_empty()
		):
			return "Step targeting activator has no method or property selected."
		if step.exec_mode == EventStep.ExecMode.WAIT_SIGNAL and step.signal_name.is_empty():
			return "WAIT_SIGNAL step has no signal selected."

	var clean_param: String = step.parameter.strip_edges()
	if not clean_param.is_empty() and clean_param.contains("/"):
		var param_node: Node = trigger.get_node_or_null(NodePath(clean_param))
		if not is_instance_valid(param_node):
			return "Parameter node '%s' not found." % clean_param

	return ""


## Validates NODE_SIGNAL configuration on [param trigger], returning error text or empty string.
static func validate_signal_source(trigger: EventSequenceTrigger) -> String:
	if not is_instance_valid(trigger):
		return ""
	if trigger.trigger_mode != EventSequenceTrigger.TriggerMode.NODE_SIGNAL:
		return ""
	if trigger.signal_source_path.is_empty():
		return "NODE_SIGNAL trigger has no signal source node assigned."
	var source: Node = trigger.get_node_or_null(trigger.signal_source_path)
	if not is_instance_valid(source):
		return "Signal source node '%s' not found." % trigger.signal_source_path
	if trigger.trigger_signal_name.is_empty():
		return "NODE_SIGNAL trigger has no signal selected on '%s'." % source.name
	if not source.has_signal(trigger.trigger_signal_name):
		return "Signal '%s' not found on '%s'." % [trigger.trigger_signal_name, source.name]
	return ""


## Scans all [EventSequenceTrigger] and [OutputTransmitter3D] nodes under [param scene_root].
static func scan_scene_io(scene_root: Node) -> Array[Dictionary]:
	var issues: Array[Dictionary] = []
	if not is_instance_valid(scene_root):
		return issues
	_collect_scene_io_issues(scene_root, issues)
	return issues


## Recursively inspects [param node] and its descendants for broken links or incompatible targets.
static func _collect_scene_io_issues(node: Node, out: Array[Dictionary]) -> void:
	if node is EventSequenceTrigger:
		var trigger: EventSequenceTrigger = node as EventSequenceTrigger
		var sig_err: String = validate_signal_source(trigger)
		if not sig_err.is_empty():
			(
				out
				. append(
					{
						"source": trigger,
						"source_name": str(trigger.name),
						"kind": "Trigger Signal",
						"issue": sig_err,
						"cond_idx": -1,
						"step_idx": -1,
					}
				)
			)
		for i: int in range(trigger.conditions.size()):
			var cond_err: String = validate_condition(trigger, trigger.conditions[i])
			if not cond_err.is_empty():
				(
					out
					. append(
						{
							"source": trigger,
							"source_name": str(trigger.name),
							"kind": "Condition #%d" % (i + 1),
							"issue": cond_err,
							"cond_idx": i,
							"step_idx": -1,
						}
					)
				)
		for i: int in range(trigger.steps.size()):
			var step_err: String = validate_step(trigger, trigger.steps[i])
			if not step_err.is_empty():
				(
					out
					. append(
						{
							"source": trigger,
							"source_name": str(trigger.name),
							"kind": "Step #%d" % (i + 1),
							"issue": step_err,
							"cond_idx": -1,
							"step_idx": i,
						}
					)
				)
	elif node is OutputTransmitter3D:
		var tx: OutputTransmitter3D = node as OutputTransmitter3D
		var tx_label: String = _format_transmitter_label(tx)
		for i: int in range(tx.targets.size()):
			var target: Node3D = tx.targets[i]
			if not is_instance_valid(target):
				(
					out
					. append(
						{
							"source": tx,
							"source_name": tx_label,
							"kind": "Transmitter",
							"issue": "Target slot #%d is null or freed." % (i + 1),
							"cond_idx": -1,
							"step_idx": -1,
						}
					)
				)
			elif not OutputTransmitter3D.is_target_compatible(target):
				(
					out
					. append(
						{
							"source": tx,
							"source_name": tx_label,
							"kind": "Transmitter",
							"issue":
							(
								(
									"Incompatible target '%s': missing PowerComponent, "
									+ "power_on()/power_off(), or set_progress()."
								)
								% target.name
							),
							"cond_idx": -1,
							"step_idx": -1,
						}
					)
				)

	for child: Node in node.get_children():
		_collect_scene_io_issues(child, out)


## Finds all [EventSequenceTrigger] and [OutputTransmitter3D] nodes targeting [param target_node].
static func find_incoming_links(target_node: Node, scene_root: Node) -> Array[Dictionary]:
	var links: Array[Dictionary] = []
	if not is_instance_valid(target_node) or not is_instance_valid(scene_root):
		return links
	_collect_incoming_links(scene_root, target_node, links)
	return links


## Recursively collects incoming trigger and transmitter links pointing to [param target_node].
static func _collect_incoming_links(node: Node, target_node: Node, out: Array[Dictionary]) -> void:
	if node is EventSequenceTrigger:
		var trigger: EventSequenceTrigger = node as EventSequenceTrigger
		for i: int in range(trigger.conditions.size()):
			var cond: EventCondition = trigger.conditions[i]
			if cond == null or cond.target_is_activator or cond.target_path.is_empty():
				continue
			if trigger.get_node_or_null(cond.target_path) == target_node:
				var cond_desc: String = (
					"Condition #%d: %s" % [i + 1, String(cond.property_name)]
					if cond.cond_type == EventCondition.CondType.PROPERTY_COMPARE
					else "Condition #%d: Node Inside" % (i + 1)
				)
				(
					out
					. append(
						{
							"source": trigger,
							"source_name": str(trigger.name),
							"kind": "EventSequenceTrigger",
							"detail": cond_desc,
						}
					)
				)
		for i: int in range(trigger.steps.size()):
			var step: EventStep = trigger.steps[i]
			if step == null:
				continue
			if not step.target_is_activator and not step.target_path.is_empty():
				var resolved: Array[Node] = step.resolve_targets(trigger, null)
				if resolved.has(target_node):
					var step_label: String = STEP_TYPE_LABELS.get(step.step_type, "STEP")
					var member_str: String = (
						": " + String(step.method_name) if not step.method_name.is_empty() else ""
					)
					(
						out
						. append(
							{
								"source": trigger,
								"source_name": str(trigger.name),
								"kind": "EventSequenceTrigger",
								"detail": "Step #%d (%s%s)" % [i + 1, step_label, member_str],
							}
						)
					)
			var clean_param: String = step.parameter.strip_edges()
			if not clean_param.is_empty() and clean_param.contains("/"):
				if trigger.get_node_or_null(NodePath(clean_param)) == target_node:
					(
						out
						. append(
							{
								"source": trigger,
								"source_name": str(trigger.name),
								"kind": "EventSequenceTrigger",
								"detail": "Step #%d Param (%s)" % [i + 1, String(step.method_name)],
							}
						)
					)
	elif node is OutputTransmitter3D:
		var tx: OutputTransmitter3D = node as OutputTransmitter3D
		if tx.targets.has(target_node):
			(
				out
				. append(
					{
						"source": tx,
						"source_name": _format_transmitter_label(tx),
						"kind": "OutputTransmitter3D",
						"detail": "power_on / power_off",
					}
				)
			)

	for child: Node in node.get_children():
		_collect_incoming_links(child, target_node, out)


## Formats a readable label for an [OutputTransmitter3D] combining parent and node name.
static func _format_transmitter_label(tx: OutputTransmitter3D) -> String:
	var parent_node: Node = tx.get_parent()
	if is_instance_valid(parent_node):
		return "%s/%s" % [parent_node.name, tx.name]
	return str(tx.name)


## Runs the scene-wide I/O validation scan and populates the I/O Check tab.
func run_scene_io_check(scene_root_override: Node = null) -> Array[Dictionary]:
	var scene_root: Node = _get_scene_root(current_node, scene_root_override)
	_io_check_issues = scan_scene_io(scene_root)
	if is_instance_valid(_io_check_tree):
		_io_check_tree.clear()
		var root: TreeItem = _io_check_tree.create_item()
		for i: int in range(_io_check_issues.size()):
			var entry: Dictionary = _io_check_issues[i]
			var item: TreeItem = _io_check_tree.create_item(root)
			item.set_metadata(0, i)
			item.set_text(0, str(entry.get("source_name", "")))
			item.set_text(1, str(entry.get("kind", "")))
			item.set_text(2, str(entry.get("issue", "")))
			_mark_tree_item_error(item, 3, str(entry.get("issue", "")))
	if is_instance_valid(_io_check_select_btn):
		_io_check_select_btn.disabled = true
	if is_instance_valid(_io_check_status_label):
		if _io_check_issues.is_empty():
			_io_check_status_label.text = "Scene I/O Check: No broken links found."
			_io_check_status_label.add_theme_color_override(&"font_color", COLOR_OK)
		else:
			_io_check_status_label.text = (
				"Scene I/O Check: Found %d issue(s)." % _io_check_issues.size()
			)
			_io_check_status_label.add_theme_color_override(&"font_color", COLOR_ERROR)
	if is_instance_valid(_tabs):
		_tabs.set_tab_title(
			TAB_IO_CHECK,
			(
				"I/O Check (%d)" % _io_check_issues.size()
				if not _io_check_issues.is_empty()
				else "I/O Check"
			)
		)
		_tabs.current_tab = TAB_IO_CHECK
	return _io_check_issues


## Refreshes the Inputs tab and 3D gizmo incoming arrows for [member current_node].
func _refresh_incoming_links(scene_root_override: Node = null) -> void:
	_incoming_links.clear()
	if is_instance_valid(_inputs_tree):
		_inputs_tree.clear()
	if is_instance_valid(_inputs_select_btn):
		_inputs_select_btn.disabled = true

	if not is_instance_valid(current_node) or not current_node.is_inside_tree():
		if is_instance_valid(_inputs_header_label):
			_inputs_header_label.text = "Incoming Connections: (No Node Selected)"
		if is_instance_valid(_tabs):
			_tabs.set_tab_title(TAB_INPUTS, "Inputs")
		if is_instance_valid(_gizmo_plugin):
			_gizmo_plugin.set_selected_target_links(null, [])
		return

	var scene_root: Node = _get_scene_root(current_node, scene_root_override)
	_incoming_links = find_incoming_links(current_node, scene_root)

	if is_instance_valid(_inputs_header_label):
		_inputs_header_label.text = (
			"Incoming Connections to '%s': %d" % [current_node.name, _incoming_links.size()]
		)
	if is_instance_valid(_tabs):
		_tabs.set_tab_title(
			TAB_INPUTS,
			"Inputs (%d)" % _incoming_links.size() if not _incoming_links.is_empty() else "Inputs"
		)

	var source_nodes: Array[Node3D] = []
	if is_instance_valid(_inputs_tree):
		var root: TreeItem = _inputs_tree.create_item()
		for i: int in range(_incoming_links.size()):
			var entry: Dictionary = _incoming_links[i]
			var item: TreeItem = _inputs_tree.create_item(root)
			item.set_metadata(0, i)
			item.set_text(0, str(entry.get("source_name", "")))
			item.set_text(1, str(entry.get("kind", "")))
			item.set_text(2, str(entry.get("detail", "")))
			var src_obj: Variant = entry.get("source")
			if src_obj is Node3D and not source_nodes.has(src_obj):
				source_nodes.append(src_obj as Node3D)
	else:
		for entry: Dictionary in _incoming_links:
			var src_obj: Variant = entry.get("source")
			if src_obj is Node3D and not source_nodes.has(src_obj):
				source_nodes.append(src_obj as Node3D)

	if is_instance_valid(_gizmo_plugin):
		_gizmo_plugin.set_selected_target_links(current_node, source_nodes)


## Toolbar callback running the scene-wide I/O validation scan.
func _on_check_scene_io_pressed() -> void:
	run_scene_io_check()


## Enables the Select Source button when an incoming link row is highlighted.
func _on_inputs_row_selected() -> void:
	if is_instance_valid(_inputs_select_btn):
		_inputs_select_btn.disabled = _inputs_tree.get_selected() == null


## Selects the source trigger or transmitter of the active Inputs row.
func _on_inputs_select_source_pressed() -> void:
	if not is_instance_valid(_inputs_tree):
		return
	var item: TreeItem = _inputs_tree.get_selected()
	if item == null:
		return
	var idx: int = int(item.get_metadata(0))
	if idx < 0 or idx >= _incoming_links.size():
		return
	var src_node: Node = _incoming_links[idx].get("source") as Node
	_select_node_in_editor(src_node)


## Manually refreshes incoming links for [member current_node].
func _on_inputs_refresh_pressed() -> void:
	_refresh_incoming_links()


## Enables the Select Source button when an I/O Check issue row is highlighted.
func _on_io_check_row_selected() -> void:
	if is_instance_valid(_io_check_select_btn):
		_io_check_select_btn.disabled = _io_check_tree.get_selected() == null


## Jumps to the source node (and broken condition/step row) of the highlighted I/O Check issue.
func _on_io_check_select_source_pressed() -> void:
	if not is_instance_valid(_io_check_tree):
		return
	var item: TreeItem = _io_check_tree.get_selected()
	if item == null:
		return
	var idx: int = int(item.get_metadata(0))
	if idx < 0 or idx >= _io_check_issues.size():
		return
	var entry: Dictionary = _io_check_issues[idx]
	var src_node: Node = entry.get("source") as Node
	_select_node_in_editor(src_node)
	if src_node is EventSequenceTrigger:
		var cond_idx: int = int(entry.get("cond_idx", -1))
		var step_idx: int = int(entry.get("step_idx", -1))
		if cond_idx >= 0:
			active_cond_idx = cond_idx
		if step_idx >= 0:
			active_editing_idx = step_idx
		refresh_view()
