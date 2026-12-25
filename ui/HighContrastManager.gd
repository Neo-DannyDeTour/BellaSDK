## Global autoload that manages high-contrast UI elements for accessibility.
#class_name HighContrastManager
extends Node

## High-contrast foreground text color (pure white on opaque black).
const HIGH_CONTRAST_TEXT_COLOR: Color = Color(1.0, 1.0, 1.0, 1.0)

## High-contrast hover/focus/pressed accent color (bright yellow on opaque black).
const HIGH_CONTRAST_ACCENT_COLOR: Color = Color(1.0, 1.0, 0.0, 1.0)

## High-contrast muted foreground color for disabled and placeholder text.
const HIGH_CONTRAST_MUTED_COLOR: Color = Color(0.82, 0.82, 0.82, 1.0)

## A reusable flat stylebox that creates a solid black background for text controls.
var high_contrast_style: StyleBoxFlat = StyleBoxFlat.new()

## A reusable flat stylebox for interactive controls in normal/disabled states.
var high_contrast_control_style: StyleBoxFlat = StyleBoxFlat.new()

## A reusable flat stylebox for interactive controls in hover/focus/pressed states.
var high_contrast_focus_style: StyleBoxFlat = StyleBoxFlat.new()

## Tracks the current state of the high contrast accessibility feature.
var is_active: bool = false

## Per-node theme override snapshots saved before High Contrast, keyed by instance ID.
var _saved_overrides: Dictionary[int, Dictionary] = {}


## Initializes styleboxes, loads saved setting, connects signals, and applies to existing nodes.
func _ready() -> void:
	print("System: High Contrast Manager initialized.")
	_setup_stylebox()
	_connect_to_events()

	var setting_val: Variant = GlobalSettings.get_setting(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_HIGH_CONTRAST_UI,
		SettingsSchema.DEFAULT_HIGH_CONTRAST_UI
	)
	is_active = setting_val if setting_val is bool else SettingsSchema.DEFAULT_HIGH_CONTRAST_UI
	var tree: SceneTree = get_tree()
	if tree != null:
		if not tree.node_added.is_connected(_on_scene_node_added):
			tree.node_added.connect(_on_scene_node_added)
		if is_active and tree.root != null:
			_process_all_nodes(tree.root)


## Disconnects global signals when leaving the scene tree.
func _exit_tree() -> void:
	if is_instance_valid(Events):
		if Events.high_contrast_toggled.is_connected(_on_high_contrast_toggled):
			Events.high_contrast_toggled.disconnect(_on_high_contrast_toggled)
	var tree: SceneTree = get_tree()
	if tree != null and tree.node_added.is_connected(_on_scene_node_added):
		tree.node_added.disconnect(_on_scene_node_added)


## Configures the dimensions and colors of the global high contrast styleboxes.
func _setup_stylebox() -> void:
	print("System: Configuring high contrast stylebox properties.")
	high_contrast_style.bg_color = Color(0.0, 0.0, 0.0, 1.0)
	high_contrast_style.content_margin_left = 6.0
	high_contrast_style.content_margin_right = 6.0
	high_contrast_style.content_margin_top = 4.0
	high_contrast_style.content_margin_bottom = 4.0

	high_contrast_control_style.bg_color = Color(0.0, 0.0, 0.0, 1.0)
	high_contrast_control_style.border_color = HIGH_CONTRAST_TEXT_COLOR
	high_contrast_control_style.set_border_width_all(2)
	high_contrast_control_style.content_margin_left = 8.0
	high_contrast_control_style.content_margin_right = 8.0
	high_contrast_control_style.content_margin_top = 4.0
	high_contrast_control_style.content_margin_bottom = 4.0

	high_contrast_focus_style.bg_color = Color(0.0, 0.0, 0.0, 1.0)
	high_contrast_focus_style.border_color = HIGH_CONTRAST_ACCENT_COLOR
	high_contrast_focus_style.set_border_width_all(3)
	high_contrast_focus_style.content_margin_left = 8.0
	high_contrast_focus_style.content_margin_right = 8.0
	high_contrast_focus_style.content_margin_top = 4.0
	high_contrast_focus_style.content_margin_bottom = 4.0


## Hooks into the global Events autoload to listen for setting toggles.
func _connect_to_events() -> void:
	if is_instance_valid(Events):
		if not Events.high_contrast_toggled.is_connected(_on_high_contrast_toggled):
			Events.high_contrast_toggled.connect(_on_high_contrast_toggled)


## Triggered when the player changes the high contrast setting or during boot restoration.
func _on_high_contrast_toggled(toggled_on: bool) -> void:
	print("System: High Contrast toggled globally to: ", toggled_on)
	is_active = toggled_on
	var tree: SceneTree = get_tree()
	if tree != null and tree.root != null:
		_process_all_nodes(tree.root)
	if not is_active:
		_restore_remaining_and_prune_overrides()


## Signal callback when any new node enters the scene tree.
func _on_scene_node_added(node: Node) -> void:
	if is_active:
		_apply_contrast_to_node(node)


## Recursively iterates through the entire scene tree to apply or restore styles.
func _process_all_nodes(parent: Node) -> void:
	_apply_contrast_to_node(parent)
	for child: Node in parent.get_children():
		_process_all_nodes(child)


## Applies high-contrast background and foreground overrides or restores saved originals.
func _apply_contrast_to_node(node: Node) -> void:
	if not (node is Control):
		return

	var ctrl: Control = node as Control
	var stylebox_map: Dictionary[StringName, StyleBox] = {}
	var color_map: Dictionary[StringName, Color] = {}

	if ctrl is Label:
		stylebox_map[&"normal"] = high_contrast_style
		color_map[&"font_color"] = HIGH_CONTRAST_TEXT_COLOR
	elif ctrl is RichTextLabel:
		stylebox_map[&"normal"] = high_contrast_style
		color_map[&"default_color"] = HIGH_CONTRAST_TEXT_COLOR
	elif ctrl is Button:
		stylebox_map[&"normal"] = high_contrast_control_style
		stylebox_map[&"hover"] = high_contrast_focus_style
		stylebox_map[&"pressed"] = high_contrast_focus_style
		stylebox_map[&"focus"] = high_contrast_focus_style
		stylebox_map[&"disabled"] = high_contrast_control_style
		color_map[&"font_color"] = HIGH_CONTRAST_TEXT_COLOR
		color_map[&"font_hover_color"] = HIGH_CONTRAST_ACCENT_COLOR
		color_map[&"font_pressed_color"] = HIGH_CONTRAST_ACCENT_COLOR
		color_map[&"font_focus_color"] = HIGH_CONTRAST_ACCENT_COLOR
		color_map[&"font_hover_pressed_color"] = HIGH_CONTRAST_ACCENT_COLOR
		color_map[&"font_disabled_color"] = HIGH_CONTRAST_MUTED_COLOR
	elif ctrl is LineEdit:
		stylebox_map[&"normal"] = high_contrast_control_style
		stylebox_map[&"focus"] = high_contrast_focus_style
		stylebox_map[&"read_only"] = high_contrast_control_style
		color_map[&"font_color"] = HIGH_CONTRAST_TEXT_COLOR
		color_map[&"font_placeholder_color"] = HIGH_CONTRAST_MUTED_COLOR
		color_map[&"font_uneditable_color"] = HIGH_CONTRAST_MUTED_COLOR
	elif ctrl is TextEdit:
		stylebox_map[&"normal"] = high_contrast_control_style
		stylebox_map[&"focus"] = high_contrast_focus_style
		stylebox_map[&"read_only"] = high_contrast_control_style
		color_map[&"font_color"] = HIGH_CONTRAST_TEXT_COLOR
		color_map[&"font_placeholder_color"] = HIGH_CONTRAST_MUTED_COLOR
		color_map[&"font_readonly_color"] = HIGH_CONTRAST_MUTED_COLOR
	elif ctrl is TabBar:
		stylebox_map[&"tab_unselected"] = high_contrast_control_style
		stylebox_map[&"tab_hovered"] = high_contrast_focus_style
		stylebox_map[&"tab_selected"] = high_contrast_focus_style
		stylebox_map[&"tab_focus"] = high_contrast_focus_style
		color_map[&"font_unselected_color"] = HIGH_CONTRAST_TEXT_COLOR
		color_map[&"font_hovered_color"] = HIGH_CONTRAST_ACCENT_COLOR
		color_map[&"font_selected_color"] = HIGH_CONTRAST_ACCENT_COLOR
	else:
		return

	var node_id: int = ctrl.get_instance_id()
	if is_active:
		if not _saved_overrides.has(node_id):
			_snapshot_control_overrides(ctrl, node_id, stylebox_map, color_map)
		for sb_name: StringName in stylebox_map.keys():
			ctrl.add_theme_stylebox_override(sb_name, stylebox_map[sb_name])
		for col_name: StringName in color_map.keys():
			ctrl.add_theme_color_override(col_name, color_map[col_name])
	else:
		_restore_control_overrides(ctrl, node_id)


## Captures existing per-node stylebox and color overrides before applying High Contrast.
func _snapshot_control_overrides(
	ctrl: Control,
	node_id: int,
	stylebox_map: Dictionary[StringName, StyleBox],
	color_map: Dictionary[StringName, Color]
) -> void:
	var saved_styleboxes: Dictionary = {}
	for sb_name: StringName in stylebox_map.keys():
		if ctrl.has_theme_stylebox_override(sb_name):
			saved_styleboxes[sb_name] = {"had": true, "value": ctrl.get_theme_stylebox(sb_name)}
		else:
			saved_styleboxes[sb_name] = {"had": false, "value": null}

	var saved_colors: Dictionary = {}
	for col_name: StringName in color_map.keys():
		if ctrl.has_theme_color_override(col_name):
			saved_colors[col_name] = {"had": true, "value": ctrl.get_theme_color(col_name)}
		else:
			saved_colors[col_name] = {"had": false, "value": Color()}

	_saved_overrides[node_id] = {
		"styleboxes": saved_styleboxes,
		"colors": saved_colors,
	}


## Restores a control's saved theme overrides and removes its snapshot entry.
func _restore_control_overrides(ctrl: Control, node_id: int) -> void:
	if not _saved_overrides.has(node_id):
		return

	var snapshot: Dictionary = _saved_overrides[node_id]
	var saved_styleboxes_raw: Variant = snapshot.get("styleboxes", {})
	if saved_styleboxes_raw is Dictionary:
		var saved_styleboxes: Dictionary = saved_styleboxes_raw
		for sb_key: Variant in saved_styleboxes.keys():
			if not (sb_key is StringName):
				continue
			var sb_name: StringName = sb_key
			var entry_raw: Variant = saved_styleboxes[sb_name]
			if not (entry_raw is Dictionary):
				continue
			var entry: Dictionary = entry_raw
			var had_raw: Variant = entry.get("had", false)
			var had_override: bool = had_raw if had_raw is bool else false
			var val_raw: Variant = entry.get("value", null)
			if had_override and val_raw is StyleBox:
				ctrl.add_theme_stylebox_override(sb_name, val_raw as StyleBox)
			else:
				ctrl.remove_theme_stylebox_override(sb_name)

	var saved_colors_raw: Variant = snapshot.get("colors", {})
	if saved_colors_raw is Dictionary:
		var saved_colors: Dictionary = saved_colors_raw
		for col_key: Variant in saved_colors.keys():
			if not (col_key is StringName):
				continue
			var col_name: StringName = col_key
			var entry_raw: Variant = saved_colors[col_name]
			if not (entry_raw is Dictionary):
				continue
			var entry: Dictionary = entry_raw
			var had_raw: Variant = entry.get("had", false)
			var had_override: bool = had_raw if had_raw is bool else false
			var val_raw: Variant = entry.get("value", Color())
			if had_override and val_raw is Color:
				ctrl.add_theme_color_override(col_name, val_raw as Color)
			else:
				ctrl.remove_theme_color_override(col_name)

	_saved_overrides.erase(node_id)


## Restores any valid detached controls still tracked and clears stale snapshot entries.
func _restore_remaining_and_prune_overrides() -> void:
	var remaining_ids: Array[int] = []
	for node_id: int in _saved_overrides.keys():
		remaining_ids.append(node_id)
	for node_id: int in remaining_ids:
		if is_instance_id_valid(node_id):
			var obj: Object = instance_from_id(node_id)
			if obj is Control:
				_restore_control_overrides(obj as Control, node_id)
				continue
		_saved_overrides.erase(node_id)
