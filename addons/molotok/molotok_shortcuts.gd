@tool
class_name MolotokShortcuts
extends RefCounted
## Shortcut registry, ConfigFile persistence, and rebind dialog builder for Molotok.

## Ordered list of registered Molotok shortcut action identifiers.
const ACTION_ORDER: Array[StringName] = [
	&"toggle_molotok_mode",
	&"grid_smaller",
	&"grid_larger",
	&"tool_select",
	&"tool_vertex",
	&"tool_edge",
	&"tool_face",
	&"tool_cut",
	&"tool_clip",
	&"tool_arc",
	&"tool_wall",
	&"tool_pipe",
	&"delete_element",
	&"dissolve_edge",
	&"detach_faces",
	&"merge_brushes",
	&"connect_or_loop_cut",
	&"bridge_edges",
	&"flip_normals",
	&"quick_thicken",
	&"repeat_last_action",
	&"select_edge_ring",
	&"invert_selection",
	&"object_to_faces",
	&"grow_selection",
	&"shrink_selection",
	&"apply_material",
	&"toggle_texture_lock",
	&"save_prefab",
	&"isolate_selected",
	&"hide_selected",
	&"unhide_all",
	&"nudge_left",
	&"nudge_right",
	&"nudge_up",
	&"nudge_down",
	&"viewport_maximize",
	&"view_top",
	&"view_front",
	&"view_right",
	&"view_perspective",
	&"toggle_game_view",
	&"toggle_wireframe_overlay",
	&"drop_to_floor",
	&"pick_work_plane",
	&"reset_work_plane",
	&"play_from_camera",
]

## Default configuration file path for persisted shortcut bindings.
const DEFAULT_CONFIG_PATH: String = "user://molotok_shortcuts.cfg"

## ConfigFile section name storing Molotok shortcut entries.
const CONFIG_SECTION: String = "shortcuts"

var _bindings: Dictionary[StringName, Dictionary] = {}


## Initializes shortcut bindings to built-in defaults.
func _init() -> void:
	reset_defaults()


## Returns true if [param event] is a fresh key press matching [param action] and its modifiers.
func matches_event(action: StringName, event: InputEventKey) -> bool:
	if not is_instance_valid(event) or not _bindings.has(action):
		return false
	if not event.pressed or event.echo:
		return false
	var binding: Dictionary = _bindings[action]
	var keycode: int = MolotokGeometryUtils.get_int(binding, "keycode", int(KEY_NONE))
	if keycode == int(KEY_NONE):
		return false
	var need_ctrl: bool = MolotokGeometryUtils.get_bool(binding, "ctrl", false)
	var need_shift: bool = MolotokGeometryUtils.get_bool(binding, "shift", false)
	var need_alt: bool = MolotokGeometryUtils.get_bool(binding, "alt", false)
	if event.ctrl_pressed != need_ctrl or event.alt_pressed != need_alt or event.meta_pressed:
		return false
	var ev_kc: int = int(event.keycode)
	if keycode == int(KEY_PLUS) and not need_ctrl and not need_alt:
		if ev_kc == int(KEY_PLUS):
			return true
		if ev_kc == int(KEY_KP_ADD) and not event.shift_pressed:
			return true
		if ev_kc == int(KEY_EQUAL) and event.shift_pressed:
			return true
		return false
	if keycode == int(KEY_MINUS) and not need_ctrl and not need_shift and not need_alt:
		return (
			(ev_kc == int(KEY_MINUS) or ev_kc == int(KEY_KP_SUBTRACT)) and not event.shift_pressed
		)
	if ev_kc != keycode:
		return false
	return event.shift_pressed == need_shift


## Formats the shortcut binding for [param action] as a human-readable string.
func format_shortcut(action: StringName) -> String:
	if not _bindings.has(action):
		return ""
	var binding: Dictionary = _bindings[action]
	var keycode: int = MolotokGeometryUtils.get_int(binding, "keycode", int(KEY_NONE))
	if keycode == int(KEY_NONE):
		return "Unbound"
	var parts: Array[String] = []
	if MolotokGeometryUtils.get_bool(binding, "ctrl", false):
		parts.append("Ctrl")
	if MolotokGeometryUtils.get_bool(binding, "shift", false):
		parts.append("Shift")
	if MolotokGeometryUtils.get_bool(binding, "alt", false):
		parts.append("Alt")
	parts.append(_keycode_to_label(keycode))
	return "+".join(parts)


## Returns a duplicate of the binding dictionary for [param action], or empty if unknown.
func get_binding(action: StringName) -> Dictionary:
	if not _bindings.has(action):
		return {}
	var entry: Dictionary = _bindings[action]
	return entry.duplicate(true)


## Updates the keycode and modifier flags for [param action].
func set_binding(action: StringName, keycode: int, ctrl: bool, shift: bool, alt: bool) -> void:
	if not _bindings.has(action):
		return
	if keycode == int(KEY_ESCAPE):
		return
	var existing: Dictionary = _bindings[action]
	var label: String = MolotokGeometryUtils.get_str(existing, "label", String(action))
	_bindings[action] = {
		"label": label,
		"keycode": keycode,
		"ctrl": ctrl,
		"shift": shift,
		"alt": alt,
	}


## Returns the human-readable label for [param action], falling back to its identifier.
func get_action_label(action: StringName) -> String:
	if not _bindings.has(action):
		return String(action)
	return MolotokGeometryUtils.get_str(_bindings[action], "label", String(action))


## Returns the first other action bound to [param keycode] and modifiers, or &"" if none.
func find_conflict(
	action: StringName,
	keycode: int,
	ctrl: bool,
	shift: bool,
	alt: bool,
) -> StringName:
	if keycode == int(KEY_NONE):
		return &""
	for other: StringName in ACTION_ORDER:
		if other == action or not _bindings.has(other):
			continue
		var binding: Dictionary = _bindings[other]
		if (
			MolotokGeometryUtils.get_int(binding, "keycode", int(KEY_NONE)) == keycode
			and MolotokGeometryUtils.get_bool(binding, "ctrl", false) == ctrl
			and MolotokGeometryUtils.get_bool(binding, "shift", false) == shift
			and MolotokGeometryUtils.get_bool(binding, "alt", false) == alt
		):
			return other
	return &""


## Restores all shortcut bindings to their built-in Molotok defaults.
## Single-key tool/grid shortcuts apply only while a Molotok tool is active, a placer is armed,
## or a MolotokBrush is selected; use toggle_molotok_mode (Ctrl+Shift+M) to enter from idle.
func reset_defaults() -> void:
	_bindings = {
		&"toggle_molotok_mode":
		{
			"label": "Enter / Exit Molotok Mode",
			"keycode": int(KEY_M),
			"ctrl": true,
			"shift": true,
			"alt": false,
		},
		&"grid_smaller":
		{
			"label": "Smaller Grid",
			"keycode": int(KEY_BRACKETLEFT),
			"ctrl": false,
			"shift": false,
			"alt": false,
		},
		&"grid_larger":
		{
			"label": "Larger Grid",
			"keycode": int(KEY_BRACKETRIGHT),
			"ctrl": false,
			"shift": false,
			"alt": false,
		},
		&"tool_select":
		{
			"label": "Select Tool",
			"keycode": int(KEY_1),
			"ctrl": false,
			"shift": false,
			"alt": false,
		},
		&"tool_vertex":
		{
			"label": "Vertex Tool",
			"keycode": int(KEY_2),
			"ctrl": false,
			"shift": false,
			"alt": false,
		},
		&"tool_edge":
		{
			"label": "Edge Tool",
			"keycode": int(KEY_3),
			"ctrl": false,
			"shift": false,
			"alt": false,
		},
		&"tool_face":
		{
			"label": "Face / Push-Pull Tool",
			"keycode": int(KEY_4),
			"ctrl": false,
			"shift": false,
			"alt": false,
		},
		&"tool_cut":
		{
			"label": "Cut Tool",
			"keycode": int(KEY_C),
			"ctrl": false,
			"shift": false,
			"alt": false,
		},
		&"tool_clip":
		{
			"label": "Clip / Bisect Tool",
			"keycode": int(KEY_X),
			"ctrl": false,
			"shift": false,
			"alt": false,
		},
		&"tool_arc":
		{
			"label": "Arc Tool",
			"keycode": int(KEY_A),
			"ctrl": false,
			"shift": true,
			"alt": false,
		},
		&"tool_wall":
		{
			"label": "Wall Tool",
			"keycode": int(KEY_B),
			"ctrl": false,
			"shift": true,
			"alt": false,
		},
		&"tool_pipe":
		{
			"label": "Pipe Tool",
			"keycode": int(KEY_I),
			"ctrl": false,
			"shift": false,
			"alt": false,
		},
		&"delete_element":
		{
			"label": "Delete Face / Cut",
			"keycode": int(KEY_DELETE),
			"ctrl": false,
			"shift": false,
			"alt": false,
		},
		&"dissolve_edge":
		{
			"label": "Dissolve Edge",
			"keycode": int(KEY_BACKSPACE),
			"ctrl": false,
			"shift": false,
			"alt": false,
		},
		&"detach_faces":
		{
			"label": "Detach Faces",
			"keycode": int(KEY_N),
			"ctrl": false,
			"shift": false,
			"alt": true,
		},
		&"merge_brushes":
		{
			"label": "Merge Brushes",
			"keycode": int(KEY_M),
			"ctrl": false,
			"shift": false,
			"alt": false,
		},
		&"connect_or_loop_cut":
		{
			"label": "Connect / Loop Cut",
			"keycode": int(KEY_V),
			"ctrl": false,
			"shift": false,
			"alt": false,
		},
		&"bridge_edges":
		{
			"label": "Bridge Edges",
			"keycode": int(KEY_B),
			"ctrl": false,
			"shift": false,
			"alt": false,
		},
		&"flip_normals":
		{
			"label": "Flip Normals",
			"keycode": int(KEY_F),
			"ctrl": false,
			"shift": false,
			"alt": false,
		},
		&"quick_thicken":
		{
			"label": "Quick Thicken",
			"keycode": int(KEY_G),
			"ctrl": false,
			"shift": false,
			"alt": false,
		},
		&"repeat_last_action":
		{
			"label": "Repeat Last Action",
			"keycode": int(KEY_G),
			"ctrl": false,
			"shift": true,
			"alt": false,
		},
		&"select_edge_ring":
		{
			"label": "Select Edge Ring",
			"keycode": int(KEY_G),
			"ctrl": false,
			"shift": false,
			"alt": true,
		},
		&"invert_selection":
		{
			"label": "Invert Selection",
			"keycode": int(KEY_I),
			"ctrl": true,
			"shift": false,
			"alt": false,
		},
		&"object_to_faces":
		{
			"label": "Object to Faces",
			"keycode": int(KEY_3),
			"ctrl": false,
			"shift": true,
			"alt": false,
		},
		&"grow_selection":
		{
			"label": "Grow Selection",
			"keycode": int(KEY_PLUS),
			"ctrl": false,
			"shift": false,
			"alt": false,
		},
		&"shrink_selection":
		{
			"label": "Shrink Selection",
			"keycode": int(KEY_MINUS),
			"ctrl": false,
			"shift": false,
			"alt": false,
		},
		&"apply_material":
		{
			"label": "Apply Material",
			"keycode": int(KEY_T),
			"ctrl": false,
			"shift": true,
			"alt": false,
		},
		&"toggle_texture_lock":
		{
			"label": "Toggle Texture Lock",
			"keycode": int(KEY_L),
			"ctrl": false,
			"shift": true,
			"alt": false,
		},
		&"save_prefab":
		{
			"label": "Save Selection as Prefab",
			"keycode": int(KEY_P),
			"ctrl": true,
			"shift": true,
			"alt": false,
		},
		&"isolate_selected":
		{
			"label": "Isolate Selected",
			"keycode": int(KEY_H),
			"ctrl": true,
			"shift": false,
			"alt": false,
		},
		&"hide_selected":
		{
			"label": "Hide Selected",
			"keycode": int(KEY_H),
			"ctrl": false,
			"shift": false,
			"alt": false,
		},
		&"unhide_all":
		{
			"label": "Unhide All",
			"keycode": int(KEY_U),
			"ctrl": false,
			"shift": false,
			"alt": false,
		},
		&"nudge_left":
		{
			"label": "Nudge Left (Grid)",
			"keycode": int(KEY_LEFT),
			"ctrl": false,
			"shift": true,
			"alt": false,
		},
		&"nudge_right":
		{
			"label": "Nudge Right (Grid)",
			"keycode": int(KEY_RIGHT),
			"ctrl": false,
			"shift": true,
			"alt": false,
		},
		&"nudge_up":
		{
			"label": "Nudge Up (Grid)",
			"keycode": int(KEY_UP),
			"ctrl": false,
			"shift": true,
			"alt": false,
		},
		&"nudge_down":
		{
			"label": "Nudge Down (Grid)",
			"keycode": int(KEY_DOWN),
			"ctrl": false,
			"shift": true,
			"alt": false,
		},
		&"viewport_maximize":
		{
			"label": "Maximize / 4-View Toggle",
			"keycode": int(KEY_Z),
			"ctrl": false,
			"shift": true,
			"alt": false,
		},
		&"view_top":
		{
			"label": "Top View",
			"keycode": int(KEY_F2),
			"ctrl": false,
			"shift": false,
			"alt": false,
		},
		&"view_front":
		{
			"label": "Front View",
			"keycode": int(KEY_F3),
			"ctrl": false,
			"shift": false,
			"alt": false,
		},
		&"view_right":
		{
			"label": "Right View",
			"keycode": int(KEY_F4),
			"ctrl": false,
			"shift": false,
			"alt": false,
		},
		&"view_perspective":
		{
			"label": "Perspective View",
			"keycode": int(KEY_F5),
			"ctrl": false,
			"shift": false,
			"alt": false,
		},
		&"toggle_game_view":
		{
			"label": "Toggle Game View",
			"keycode": int(KEY_O),
			"ctrl": false,
			"shift": true,
			"alt": false,
		},
		&"toggle_wireframe_overlay":
		{
			"label": "Toggle Wireframe Overlay",
			"keycode": int(KEY_F8),
			"ctrl": false,
			"shift": false,
			"alt": false,
		},
		&"drop_to_floor":
		{
			"label": "Drop to Floor",
			"keycode": int(KEY_D),
			"ctrl": true,
			"shift": true,
			"alt": false,
		},
		&"pick_work_plane":
		{
			"label": "Pick Work Plane",
			"keycode": int(KEY_Q),
			"ctrl": false,
			"shift": true,
			"alt": false,
		},
		&"reset_work_plane":
		{
			"label": "Reset Work Plane",
			"keycode": int(KEY_Q),
			"ctrl": false,
			"shift": true,
			"alt": true,
		},
		&"play_from_camera":
		{
			"label": "Play from Camera",
			"keycode": int(KEY_F9),
			"ctrl": false,
			"shift": false,
			"alt": false,
		},
	}


## Saves current shortcut bindings to [param path] via ConfigFile.
func save_to_config(path: String = DEFAULT_CONFIG_PATH) -> Error:
	var cfg: ConfigFile = ConfigFile.new()
	for action: StringName in ACTION_ORDER:
		if not _bindings.has(action):
			continue
		var binding: Dictionary = _bindings[action]
		var action_key: String = String(action)
		cfg.set_value(
			CONFIG_SECTION,
			"%s_keycode" % action_key,
			MolotokGeometryUtils.get_int(binding, "keycode", 0)
		)
		cfg.set_value(
			CONFIG_SECTION,
			"%s_ctrl" % action_key,
			MolotokGeometryUtils.get_bool(binding, "ctrl", false)
		)
		cfg.set_value(
			CONFIG_SECTION,
			"%s_shift" % action_key,
			MolotokGeometryUtils.get_bool(binding, "shift", false)
		)
		cfg.set_value(
			CONFIG_SECTION,
			"%s_alt" % action_key,
			MolotokGeometryUtils.get_bool(binding, "alt", false)
		)
	return cfg.save(path)


## Loads shortcut bindings from [param path], keeping defaults for missing keys.
func load_from_config(path: String = DEFAULT_CONFIG_PATH) -> Error:
	var cfg: ConfigFile = ConfigFile.new()
	var err: Error = cfg.load(path)
	if err != OK:
		return err
	for action: StringName in ACTION_ORDER:
		var action_key: String = String(action)
		var kc_key: String = "%s_keycode" % action_key
		if not cfg.has_section_key(CONFIG_SECTION, kc_key):
			continue
		var existing: Dictionary = get_binding(action)
		var def_kc: int = MolotokGeometryUtils.get_int(existing, "keycode", int(KEY_NONE))
		var def_ctrl: bool = MolotokGeometryUtils.get_bool(existing, "ctrl", false)
		var def_shift: bool = MolotokGeometryUtils.get_bool(existing, "shift", false)
		var def_alt: bool = MolotokGeometryUtils.get_bool(existing, "alt", false)
		var raw_kc: Variant = cfg.get_value(CONFIG_SECTION, kc_key, def_kc)
		var raw_ctrl: Variant = cfg.get_value(CONFIG_SECTION, "%s_ctrl" % action_key, def_ctrl)
		var raw_shift: Variant = cfg.get_value(CONFIG_SECTION, "%s_shift" % action_key, def_shift)
		var raw_alt: Variant = cfg.get_value(CONFIG_SECTION, "%s_alt" % action_key, def_alt)
		var kc: int = raw_kc if raw_kc is int else def_kc
		var ctrl: bool = raw_ctrl if raw_ctrl is bool else def_ctrl
		var shift: bool = raw_shift if raw_shift is bool else def_shift
		var alt: bool = raw_alt if raw_alt is bool else def_alt
		set_binding(action, kc, ctrl, shift, alt)
	return OK


## Builds an AcceptDialog listing all shortcuts with interactive Rebind and Reset Defaults.
func build_shortcuts_dialog(on_changed: Callable) -> AcceptDialog:
	var dialog: AcceptDialog = AcceptDialog.new()
	dialog.title = "Molotok Shortcuts"
	dialog.min_size = Vector2i(560, 380)
	dialog.add_button("Reset Defaults", false, &"reset_defaults")

	var root_vbox: VBoxContainer = VBoxContainer.new()
	root_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dialog.add_child(root_vbox)

	var hint_label: Label = Label.new()
	hint_label.text = ShortcutDialogController.DEFAULT_HINT_TEXT
	root_vbox.add_child(hint_label)

	var scope_label: Label = Label.new()
	scope_label.name = &"ScopeInfoLabel"
	scope_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	scope_label.text = _format_scope_hint()
	root_vbox.add_child(scope_label)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vbox.add_child(scroll)

	var grid: GridContainer = GridContainer.new()
	grid.columns = 4
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)

	var controller: ShortcutDialogController = ShortcutDialogController.new()
	controller.setup(self, dialog, hint_label, scope_label, on_changed)
	dialog.add_child(controller)

	for action: StringName in ACTION_ORDER:
		var binding: Dictionary = get_binding(action)
		var action_lbl: Label = Label.new()
		action_lbl.text = MolotokGeometryUtils.get_str(binding, "label", String(action))
		action_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(action_lbl)

		var key_lbl: Label = Label.new()
		key_lbl.text = format_shortcut(action)
		key_lbl.custom_minimum_size = Vector2(140.0, 0.0)
		grid.add_child(key_lbl)

		var rebind_btn: Button = Button.new()
		rebind_btn.text = "Rebind"
		rebind_btn.pressed.connect(controller.begin_rebind.bind(action))
		grid.add_child(rebind_btn)

		var clear_btn: Button = Button.new()
		clear_btn.text = "Clear"
		clear_btn.tooltip_text = "Unbind shortcut"
		clear_btn.pressed.connect(controller.clear_binding.bind(action))
		grid.add_child(clear_btn)

		controller.register_row(action, key_lbl, rebind_btn, clear_btn)

	var nav_hint: Label = Label.new()
	nav_hint.text = ("Viewport Controls: RMB Drag (Ortho) = 1:1 Pan | Esc / Short RMB = Cancel Tool")
	nav_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root_vbox.add_child(nav_hint)

	return dialog


## Returns plain-language active-context scoping guidance for the shortcuts dialog.
func _format_scope_hint() -> String:
	var toggle_key: String = format_shortcut(&"toggle_molotok_mode")
	return (
		"Active-context scoping: Single-key Molotok shortcuts only run when a Molotok tool is "
		+ "active, a prefab placer is armed, or a MolotokBrush is selected. Native Godot 3D "
		+ (
			"shortcuts work normally when idle. Press %s to enter or exit Molotok mode from idle."
			% toggle_key
		)
	)


## Converts a keycode into a concise display label, preserving [ and ] literals.
func _keycode_to_label(keycode: int) -> String:
	if keycode == int(KEY_BRACKETLEFT):
		return "["
	if keycode == int(KEY_BRACKETRIGHT):
		return "]"
	if keycode == int(KEY_DELETE):
		return "Delete"
	if keycode == int(KEY_BACKSPACE):
		return "Backspace"
	if keycode == int(KEY_PLUS):
		return "+"
	if keycode == int(KEY_MINUS):
		return "-"
	if keycode >= int(KEY_KP_0) and keycode <= int(KEY_KP_9):
		return "Numpad %d" % (keycode - int(KEY_KP_0))
	var key_enum: Key = keycode as Key
	return OS.get_keycode_string(key_enum)


class ShortcutDialogController:
	extends Node
	## Child controller handling key capture, UI refresh, and Reset Defaults inside the dialog.

	const DEFAULT_HINT_TEXT: String = (
		"Click Rebind, then press a new key combination. " + "Press Esc to cancel."
	)

	var _shortcuts: MolotokShortcuts = null
	var _dialog: AcceptDialog = null
	var _hint_label: Label = null
	var _scope_label: Label = null
	var _on_changed: Callable = Callable()
	var _capturing_action: StringName = &""
	var _key_labels: Dictionary[StringName, Label] = {}
	var _rebind_buttons: Dictionary[StringName, Button] = {}
	var _clear_buttons: Dictionary[StringName, Button] = {}
	var _reset_confirm_dialog: ConfirmationDialog = null

	## Initializes references and connects AcceptDialog signals.
	func setup(
		shortcuts: MolotokShortcuts,
		dialog: AcceptDialog,
		hint_label: Label,
		scope_label: Label,
		on_changed: Callable,
	) -> void:
		_shortcuts = shortcuts
		_dialog = dialog
		_hint_label = hint_label
		_scope_label = scope_label
		_on_changed = on_changed
		_dialog.window_input.connect(_on_window_input)
		_dialog.custom_action.connect(_on_custom_action)

	## Registers the key display label, Rebind button, and optional Clear button for [param action].
	func register_row(
		action: StringName,
		key_lbl: Label,
		rebind_btn: Button,
		clear_btn: Button = null,
	) -> void:
		_key_labels[action] = key_lbl
		_rebind_buttons[action] = rebind_btn
		if is_instance_valid(clear_btn):
			_clear_buttons[action] = clear_btn

	## Enters key-capture mode for [param action].
	func begin_rebind(action: StringName) -> void:
		_capturing_action = action
		_refresh_rows()
		if is_instance_valid(_hint_label) and is_instance_valid(_shortcuts):
			var action_name: String = _shortcuts.get_action_label(action)
			_hint_label.text = ("Press new key combination for: %s (Esc to cancel)" % action_name)

	## Unbinds [param action] by setting its keycode to KEY_NONE.
	func clear_binding(action: StringName) -> void:
		if not is_instance_valid(_shortcuts):
			return
		_capturing_action = &""
		_shortcuts.set_binding(action, int(KEY_NONE), false, false, false)
		if is_instance_valid(_hint_label):
			_hint_label.text = DEFAULT_HINT_TEXT
		_refresh_rows()
		if _on_changed.is_valid():
			_on_changed.call()

	## Refreshes all shortcut labels and Rebind button captions.
	func _refresh_rows() -> void:
		if not is_instance_valid(_shortcuts):
			return
		for action: StringName in MolotokShortcuts.ACTION_ORDER:
			if _key_labels.has(action):
				var lbl: Label = _key_labels[action]
				if is_instance_valid(lbl):
					lbl.text = (
						"Press key..."
						if action == _capturing_action
						else _shortcuts.format_shortcut(action)
					)
			if _rebind_buttons.has(action):
				var btn: Button = _rebind_buttons[action]
				if is_instance_valid(btn):
					btn.text = "Listening..." if action == _capturing_action else "Rebind"
		if is_instance_valid(_scope_label):
			_scope_label.text = _shortcuts._format_scope_hint()

	## Captures the next non-modifier key press when rebinding an action.
	func _on_window_input(event: InputEvent) -> void:
		if _capturing_action == &"" or not is_instance_valid(_shortcuts):
			return
		if not (event is InputEventKey):
			return
		var key_event: InputEventKey = event as InputEventKey
		if not key_event.pressed or key_event.echo:
			return
		var kc: int = int(key_event.keycode)
		if kc == int(KEY_ESCAPE):
			_capturing_action = &""
			if is_instance_valid(_hint_label):
				_hint_label.text = DEFAULT_HINT_TEXT
			_refresh_rows()
			if is_instance_valid(_dialog):
				_dialog.set_input_as_handled()
			return
		if (
			kc == int(KEY_SHIFT)
			or kc == int(KEY_CTRL)
			or kc == int(KEY_ALT)
			or kc == int(KEY_META)
			or kc == int(KEY_NONE)
		):
			return

		var conflict_action: StringName = (
			_shortcuts
			. find_conflict(
				_capturing_action,
				kc,
				key_event.ctrl_pressed,
				key_event.shift_pressed,
				key_event.alt_pressed,
			)
		)
		if conflict_action != &"":
			if is_instance_valid(_hint_label):
				var conflict_label: String = _shortcuts.get_action_label(conflict_action)
				_hint_label.text = (
					"Shortcut already used by '%s'. Press another key or Esc to cancel."
					% conflict_label
				)
			if is_instance_valid(_dialog):
				_dialog.set_input_as_handled()
			return

		(
			_shortcuts
			. set_binding(
				_capturing_action,
				kc,
				key_event.ctrl_pressed,
				key_event.shift_pressed,
				key_event.alt_pressed,
			)
		)
		_capturing_action = &""
		if is_instance_valid(_hint_label):
			_hint_label.text = DEFAULT_HINT_TEXT
		_refresh_rows()
		if _on_changed.is_valid():
			_on_changed.call()
		if is_instance_valid(_dialog):
			_dialog.set_input_as_handled()

	## Handles custom AcceptDialog actions such as confirming Reset Defaults.
	func _on_custom_action(action_name: StringName) -> void:
		if action_name != &"reset_defaults" or not is_instance_valid(_shortcuts):
			return
		if _capturing_action != &"":
			_capturing_action = &""
			if is_instance_valid(_hint_label):
				_hint_label.text = DEFAULT_HINT_TEXT
			_refresh_rows()
		if not is_instance_valid(_reset_confirm_dialog):
			_reset_confirm_dialog = ConfirmationDialog.new()
			_reset_confirm_dialog.name = &"ResetConfirmDialog"
			_reset_confirm_dialog.title = "Reset Shortcuts"
			_reset_confirm_dialog.dialog_text = ("Reset all Molotok shortcuts to their default bindings?")
			_reset_confirm_dialog.ok_button_text = "Reset"
			_reset_confirm_dialog.confirmed.connect(_on_reset_confirmed)
			if is_instance_valid(_dialog):
				_dialog.add_child(_reset_confirm_dialog)
		if _reset_confirm_dialog.is_inside_tree():
			_reset_confirm_dialog.popup_centered()

	## Resets all shortcut bindings to defaults after confirmation.
	func _on_reset_confirmed() -> void:
		if not is_instance_valid(_shortcuts):
			return
		_capturing_action = &""
		_shortcuts.reset_defaults()
		if is_instance_valid(_hint_label):
			_hint_label.text = DEFAULT_HINT_TEXT
		_refresh_rows()
		if _on_changed.is_valid():
			_on_changed.call()
