## Centralized UI focus coordinator managing focus history stacks, input modality,
## and automatic focus recovery across menus and overlays.
extends Node

## Tracks the active player input modality driving UI navigation and highlights.
enum InputModality { MOUSE, KEYBOARD_OR_GAMEPAD }

## Emitted whenever the active [enum InputModality] changes.
signal input_modality_changed(modality: InputModality)

## Minimum single-event mouse delta in pixels treated as intentional cursor movement.
const MOUSE_MOTION_STEP_THRESHOLD: float = 4.0

## Minimum accumulated mouse travel in pixels required to switch modality to mouse.
const MOUSE_MOTION_ACCUM_THRESHOLD: float = 16.0

## Minimum joypad analog axis magnitude treated as intentional directional input.
const JOYPAD_AXIS_DEADZONE: float = 0.5

## UI navigation actions that switch modality to keyboard or gamepad.
const NAVIGATION_ACTIONS: Array[StringName] = [
	&"ui_up",
	&"ui_down",
	&"ui_left",
	&"ui_right",
	&"ui_focus_next",
	&"ui_focus_prev",
	&"ui_accept",
	&"ui_cancel",
	&"ui_page_up",
	&"ui_page_down",
]

## Directional actions that trigger focus recovery when no control is focused.
const DIRECTIONAL_ACTIONS: Array[StringName] = [
	&"ui_up",
	&"ui_down",
	&"ui_left",
	&"ui_right",
	&"ui_focus_next",
	&"ui_focus_prev",
]

## Current active input modality.
var current_modality: InputModality = InputModality.MOUSE

## Tracks whether the most recent non-mouse input came from a gamepad.
var _last_input_was_gamepad: bool = false

## Stack of previously focused controls across nested menu layers.
var _focus_stack: Array[Control] = []

## Stack of active menu root controls for automatic focus recovery.
var _active_roots: Array[Control] = []

## Maps active menu layer root instance IDs to the focus control pushed by push_menu_layer().
var _layer_pushed_focus: Dictionary = {}

## Currently focused control tracked for tree-exit recovery.
var _tracked_focus: Control = null

## Accumulated mouse movement distance since last non-mouse input.
var _mouse_motion_accum: float = 0.0

## Guards against scheduling duplicate deferred focus recovery calls.
var _recovery_queued: bool = false

## Guards against bound TabContainer focus recovery overwriting an explicit reveal_and_focus target.
var _is_revealing_focus: bool = false


## Configures pause-safe processing and binds viewport focus change notifications.
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var vp: Viewport = get_viewport()
	if is_instance_valid(vp) and not vp.gui_focus_changed.is_connected(_on_gui_focus_changed):
		vp.gui_focus_changed.connect(_on_gui_focus_changed)


## Cleans up viewport signal bindings on tree exit.
func _exit_tree() -> void:
	_disconnect_tracked_focus()
	var vp: Viewport = get_viewport()
	if is_instance_valid(vp) and vp.gui_focus_changed.is_connected(_on_gui_focus_changed):
		vp.gui_focus_changed.disconnect(_on_gui_focus_changed)


## Tracks intentional mouse versus keyboard/gamepad input to update modality and recover focus.
func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var motion: InputEventMouseMotion = event as InputEventMouseMotion
		var dist: float = motion.relative.length()
		if dist >= MOUSE_MOTION_STEP_THRESHOLD:
			_mouse_motion_accum += dist
			if _mouse_motion_accum >= MOUSE_MOTION_ACCUM_THRESHOLD:
				_mouse_motion_accum = 0.0
				_last_input_was_gamepad = false
				set_input_modality(InputModality.MOUSE)
		return

	if event is InputEventMouseButton:
		var mouse_btn: InputEventMouseButton = event as InputEventMouseButton
		if mouse_btn.pressed:
			_mouse_motion_accum = 0.0
			_last_input_was_gamepad = false
			set_input_modality(InputModality.MOUSE)
		return

	if _is_text_input_focused():
		return

	var is_gamepad_event: bool = _is_gamepad_input_event(event)
	var is_nav_event: bool = _is_navigation_event(event)
	if not is_nav_event:
		if is_gamepad_event:
			_mouse_motion_accum = 0.0
			_last_input_was_gamepad = true
			set_input_modality(InputModality.KEYBOARD_OR_GAMEPAD)
		elif event is InputEventKey and (event as InputEventKey).pressed:
			_last_input_was_gamepad = false
		return

	_mouse_motion_accum = 0.0
	var prev_gamepad: bool = _last_input_was_gamepad
	_last_input_was_gamepad = is_gamepad_event
	var prev_modality: InputModality = current_modality
	set_input_modality(InputModality.KEYBOARD_OR_GAMEPAD)
	if (
		prev_modality == InputModality.KEYBOARD_OR_GAMEPAD
		and prev_gamepad != _last_input_was_gamepad
	):
		input_modality_changed.emit(current_modality)

	if _is_directional_event(event):
		var vp: Viewport = get_viewport()
		if is_instance_valid(vp) and vp.gui_get_focus_owner() == null:
			var top_root: Control = _get_top_visible_root()
			if is_instance_valid(top_root):
				focus_first_valid(top_root)


## Updates active input modality and emits [signal input_modality_changed] on transitions.
func set_input_modality(modality: InputModality) -> void:
	if modality == InputModality.MOUSE:
		_last_input_was_gamepad = false
	if current_modality == modality:
		return
	current_modality = modality
	input_modality_changed.emit(current_modality)


## Returns true when keyboard or gamepad navigation is the active input modality.
func is_using_keyboard_or_gamepad() -> bool:
	return current_modality == InputModality.KEYBOARD_OR_GAMEPAD


## Returns true when the active non-mouse input modality was driven by a gamepad.
func is_using_gamepad() -> bool:
	return current_modality == InputModality.KEYBOARD_OR_GAMEPAD and _last_input_was_gamepad


## Returns true if [param ctrl] is valid, visible in tree, enabled, and focusable.
func is_control_focusable(ctrl: Control) -> bool:
	if not is_instance_valid(ctrl) or not ctrl.is_inside_tree():
		return false
	if not ctrl.is_visible_in_tree():
		return false
	if ctrl.focus_mode != Control.FOCUS_ALL and ctrl.focus_mode != Control.FOCUS_CLICK:
		return false
	if ctrl is BaseButton and (ctrl as BaseButton).disabled:
		return false
	if ctrl is LineEdit and not (ctrl as LineEdit).editable:
		return false
	if ctrl is Slider and not (ctrl as Slider).editable:
		return false
	return true


## Depth-first searches [param root] for the first visible, enabled, focusable control.
func find_first_valid_focusable(root: Node) -> Control:
	if not is_instance_valid(root) or not root.is_inside_tree():
		return null

	if root is CanvasItem and not (root as CanvasItem).visible:
		return null

	if root is TabContainer:
		var tabs: TabContainer = root as TabContainer
		var active_tab: Control = tabs.get_current_tab_control()
		if is_instance_valid(active_tab):
			var found_in_tab: Control = find_first_valid_focusable(active_tab)
			if is_instance_valid(found_in_tab):
				return found_in_tab

	if root is Control and not (root is TabContainer):
		var ctrl: Control = root as Control
		if is_control_focusable(ctrl):
			return ctrl

	for child: Node in root.get_children():
		var candidate: Control = find_first_valid_focusable(child)
		if is_instance_valid(candidate):
			return candidate

	if root is TabContainer and is_control_focusable(root as Control):
		return root as Control

	return null


## Focuses the first valid control under [param root] and registers [param root] as active.
func focus_first_valid(root: Control, push_current: bool = false) -> Control:
	if not is_instance_valid(root):
		return null

	if push_current:
		push_current_focus()

	_register_active_root(root)
	var target: Control = find_first_valid_focusable(root)
	if is_instance_valid(target):
		target.grab_focus()
		return target
	return null


## Reveals all ancestor [TabContainer] pages containing [param target] and focuses [param target].
## Falls back to [method focus_first_valid] on the active page if [param target] is non-focusable.
func reveal_and_focus(target: Control) -> bool:
	if not is_instance_valid(target) or not target.is_inside_tree():
		return false

	var ancestor_switches: Array[Dictionary] = []
	var child_branch: Node = target
	var parent_node: Node = target.get_parent()
	while is_instance_valid(parent_node):
		if parent_node is TabContainer and child_branch is Control:
			var tabs: TabContainer = parent_node as TabContainer
			var page_ctrl: Control = child_branch as Control
			var tab_idx: int = tabs.get_tab_idx_from_control(page_ctrl)
			if tab_idx >= 0:
				ancestor_switches.append({"tabs": tabs, "tab_idx": tab_idx, "page": page_ctrl})
		child_branch = parent_node
		parent_node = parent_node.get_parent()

	_is_revealing_focus = true
	for i: int in range(ancestor_switches.size() - 1, -1, -1):
		var entry: Dictionary = ancestor_switches[i]
		var tabs: TabContainer = entry["tabs"] as TabContainer
		var tab_idx: int = int(entry["tab_idx"])
		if is_instance_valid(tabs) and tabs.current_tab != tab_idx:
			tabs.current_tab = tab_idx
	_is_revealing_focus = false

	var fallback_root: Control = null
	if not ancestor_switches.is_empty():
		fallback_root = ancestor_switches[0]["page"] as Control
	elif target.get_parent() is Control:
		fallback_root = target.get_parent() as Control

	if is_control_focusable(target):
		if is_instance_valid(fallback_root):
			_register_active_root(fallback_root)
		target.grab_focus()
		return true

	if is_instance_valid(fallback_root):
		var fallback: Control = focus_first_valid(fallback_root)
		return is_instance_valid(fallback)
	return false


## Binds focus recovery on [signal TabContainer.tab_changed] and Down/Accept on its tab bar.
func bind_tab_container_focus(tabs: TabContainer) -> void:
	if not is_instance_valid(tabs):
		return

	var on_tab_changed: Callable = _on_bound_tab_changed.bind(tabs)
	if not tabs.tab_changed.is_connected(on_tab_changed):
		tabs.tab_changed.connect(on_tab_changed)

	var tab_bar: TabBar = tabs.get_tab_bar()
	if is_instance_valid(tab_bar):
		var on_tab_bar_input: Callable = _on_bound_tab_bar_gui_input.bind(tabs)
		if not tab_bar.gui_input.is_connected(on_tab_bar_input):
			tab_bar.gui_input.connect(on_tab_bar_input)


## Routes focus to the newly active page when focus is lost or hidden inside an inactive sub-tab.
func _on_bound_tab_changed(_tab_index: int, tabs: TabContainer) -> void:
	if _is_revealing_focus:
		return
	if not is_instance_valid(tabs) or not tabs.is_inside_tree() or not tabs.is_visible_in_tree():
		return

	var vp: Viewport = tabs.get_viewport()
	var focus_owner: Control = vp.gui_get_focus_owner() if is_instance_valid(vp) else null
	var tab_bar: TabBar = tabs.get_tab_bar()
	if is_instance_valid(focus_owner) and (focus_owner == tab_bar or focus_owner == tabs):
		return

	var active_page: Control = tabs.get_current_tab_control()
	if not is_instance_valid(active_page):
		return

	var focus_is_lost_or_hidden: bool = (
		not is_instance_valid(focus_owner)
		or not focus_owner.is_visible_in_tree()
		or (
			tabs.is_ancestor_of(focus_owner)
			and focus_owner != active_page
			and not active_page.is_ancestor_of(focus_owner)
		)
	)
	if focus_is_lost_or_hidden:
		focus_first_valid(active_page)


## Moves focus from a bound [TabBar] into the active sub-tab page on Down or Accept.
func _on_bound_tab_bar_gui_input(event: InputEvent, tabs: TabContainer) -> void:
	if not is_instance_valid(tabs) or not tabs.is_inside_tree() or not tabs.is_visible_in_tree():
		return
	if not (event.is_action_pressed(&"ui_down") or event.is_action_pressed(&"ui_accept")):
		return

	var active_page: Control = tabs.get_current_tab_control()
	if not is_instance_valid(active_page):
		return

	var focused: Control = focus_first_valid(active_page)
	if is_instance_valid(focused):
		var tab_bar: TabBar = tabs.get_tab_bar()
		if is_instance_valid(tab_bar):
			tab_bar.accept_event()


## Saves the current viewport focus owner onto the history stack if valid.
## Returns true when a new entry was appended to the stack.
func push_current_focus(explicit_control: Control = null) -> bool:
	var to_push: Control = explicit_control
	if not is_instance_valid(to_push):
		var vp: Viewport = get_viewport()
		if is_instance_valid(vp):
			to_push = vp.gui_get_focus_owner()
	if is_instance_valid(to_push):
		if _focus_stack.is_empty() or _focus_stack[_focus_stack.size() - 1] != to_push:
			_focus_stack.append(to_push)
			return true
	return false


## Removes a matching focus history entry without changing the current viewport focus owner.
func pop_focus_entry(expected_control: Control = null) -> Control:
	if _focus_stack.is_empty():
		return null

	if expected_control == null:
		while not _focus_stack.is_empty():
			var popped: Control = _focus_stack.pop_back()
			if is_instance_valid(popped):
				return popped
		return null

	if not is_instance_valid(expected_control):
		for i: int in range(_focus_stack.size() - 1, -1, -1):
			if not is_instance_valid(_focus_stack[i]):
				_focus_stack.remove_at(i)
		return null

	for i: int in range(_focus_stack.size() - 1, -1, -1):
		var entry: Control = _focus_stack[i]
		if entry == expected_control:
			_focus_stack.remove_at(i)
			return entry
	return null


## Pushes a new menu layer, records prior focus, and focuses [param fallback_focus] or first valid.
func push_menu_layer(
	root: Control, fallback_focus: Control = null, previous_focus: Control = null
) -> Control:
	var pushed: bool = push_current_focus(previous_focus)
	var pushed_entry: Control = (
		_focus_stack[_focus_stack.size() - 1] if pushed and not _focus_stack.is_empty() else null
	)
	if not is_instance_valid(root):
		return null
	var root_id: int = root.get_instance_id()
	if not _layer_pushed_focus.has(root_id) or pushed_entry != null:
		_layer_pushed_focus[root_id] = pushed_entry
	_register_active_root(root)
	if is_instance_valid(fallback_focus) and is_control_focusable(fallback_focus):
		fallback_focus.grab_focus()
		return fallback_focus
	return focus_first_valid(root)


## Pops a menu layer root and either restores previous focus or discards its pushed focus entry.
func pop_menu_layer(
	root: Control, restore_focus: bool = true, fallback_root: Control = null
) -> Control:
	var had_root: bool = false
	if is_instance_valid(root):
		var root_idx: int = _active_roots.rfind(root)
		while root_idx != -1:
			_active_roots.remove_at(root_idx)
			had_root = true
			root_idx = _active_roots.rfind(root)

	var has_tracked_push: bool = false
	var tracked_focus: Control = null
	if is_instance_valid(root):
		var root_id: int = root.get_instance_id()
		if _layer_pushed_focus.has(root_id):
			has_tracked_push = true
			var stored: Variant = _layer_pushed_focus[root_id]
			if stored is Control:
				tracked_focus = stored as Control
			_layer_pushed_focus.erase(root_id)

	_prune_hidden_roots()

	if restore_focus:
		return restore_previous_focus(fallback_root)

	if has_tracked_push:
		if tracked_focus != null:
			pop_focus_entry(tracked_focus)
	elif had_root:
		pop_focus_entry()
	return null


## Restores the most recent valid focus target from history, or falls back to [param fallback_root].
func restore_previous_focus(fallback_root: Control = null) -> Control:
	_prune_hidden_roots()

	while not _focus_stack.is_empty():
		var candidate: Control = _focus_stack.pop_back()
		if is_control_focusable(candidate):
			if (
				is_instance_valid(fallback_root)
				and fallback_root != candidate
				and not fallback_root.is_ancestor_of(candidate)
			):
				continue
			if is_instance_valid(fallback_root):
				_register_active_root(fallback_root)
			candidate.grab_focus()
			return candidate

	if is_instance_valid(fallback_root):
		return focus_first_valid(fallback_root)

	var top_root: Control = _get_top_visible_root()
	if is_instance_valid(top_root):
		return focus_first_valid(top_root)
	return null


## Clears focus history and active menu root tracking.
func clear_history() -> void:
	_disconnect_tracked_focus()
	_focus_stack.clear()
	_active_roots.clear()
	_layer_pushed_focus.clear()


## Tracks focus ownership changes to bind tree-exit recovery hooks.
func _on_gui_focus_changed(control: Control) -> void:
	_disconnect_tracked_focus()
	if is_instance_valid(control):
		_tracked_focus = control
		if not _tracked_focus.tree_exiting.is_connected(_on_tracked_focus_exiting):
			_tracked_focus.tree_exiting.connect(_on_tracked_focus_exiting)


## Disconnects tree-exit signal from the previously tracked focused control.
func _disconnect_tracked_focus() -> void:
	if is_instance_valid(_tracked_focus):
		if _tracked_focus.tree_exiting.is_connected(_on_tracked_focus_exiting):
			_tracked_focus.tree_exiting.disconnect(_on_tracked_focus_exiting)
	_tracked_focus = null


## Schedules deferred focus recovery when the currently focused control leaves the tree.
func _on_tracked_focus_exiting() -> void:
	_tracked_focus = null
	if _recovery_queued:
		return
	_recovery_queued = true
	_recover_focus_after_exit.call_deferred()


## Restores focus to a valid control in the top visible root if focus was dropped.
func _recover_focus_after_exit() -> void:
	_recovery_queued = false
	var vp: Viewport = get_viewport()
	if not is_instance_valid(vp):
		return
	var current_owner: Control = vp.gui_get_focus_owner()
	if is_instance_valid(current_owner) and is_control_focusable(current_owner):
		return

	var top_root: Control = _get_top_visible_root()
	if is_instance_valid(top_root):
		focus_first_valid(top_root)


## Registers [param root] at the top of the active roots stack without duplicates.
func _register_active_root(root: Control) -> void:
	if not is_instance_valid(root):
		return
	var existing_idx: int = _active_roots.find(root)
	if existing_idx != -1:
		_active_roots.remove_at(existing_idx)
	_active_roots.append(root)


## Removes freed or invisible menu roots from the top of the stack.
func _prune_hidden_roots() -> void:
	for i: int in range(_active_roots.size() - 1, -1, -1):
		var root: Control = _active_roots[i]
		if not is_instance_valid(root) or not root.is_inside_tree():
			if is_instance_valid(root):
				_layer_pushed_focus.erase(root.get_instance_id())
			_active_roots.remove_at(i)
	for raw_id: Variant in _layer_pushed_focus.keys():
		if raw_id is int and not is_instance_id_valid(raw_id as int):
			_layer_pushed_focus.erase(raw_id)


## Returns the topmost currently visible registered menu root, or null.
func _get_top_visible_root() -> Control:
	_prune_hidden_roots()
	for i: int in range(_active_roots.size() - 1, -1, -1):
		var root: Control = _active_roots[i]
		if is_instance_valid(root) and root.is_visible_in_tree():
			return root
	return null


## Returns true if a text entry control ([LineEdit] or [TextEdit]) currently owns focus.
func _is_text_input_focused() -> bool:
	var vp: Viewport = get_viewport()
	if not is_instance_valid(vp):
		return false
	var focus_owner: Control = vp.gui_get_focus_owner()
	if not is_instance_valid(focus_owner) or not focus_owner.is_visible_in_tree():
		return false
	return focus_owner is LineEdit or focus_owner is TextEdit


## Returns true when [param event] is an intentional joypad button or axis input.
func _is_gamepad_input_event(event: InputEvent) -> bool:
	if event is InputEventJoypadButton:
		return (event as InputEventJoypadButton).pressed
	if event is InputEventJoypadMotion:
		return absf((event as InputEventJoypadMotion).axis_value) >= JOYPAD_AXIS_DEADZONE
	return false


## Returns true when [param event] is a UI navigation key or joypad event.
func _is_navigation_event(event: InputEvent) -> bool:
	if event is InputEventJoypadButton:
		return (event as InputEventJoypadButton).pressed
	if event is InputEventJoypadMotion:
		return absf((event as InputEventJoypadMotion).axis_value) >= JOYPAD_AXIS_DEADZONE
	for action: StringName in NAVIGATION_ACTIONS:
		if event.is_action_pressed(action):
			return true
	return false


## Returns true when [param event] is a directional navigation input.
func _is_directional_event(event: InputEvent) -> bool:
	if event is InputEventJoypadMotion:
		return absf((event as InputEventJoypadMotion).axis_value) >= JOYPAD_AXIS_DEADZONE
	for action: StringName in DIRECTIONAL_ACTIONS:
		if event.is_action_pressed(action):
			return true
	return false
