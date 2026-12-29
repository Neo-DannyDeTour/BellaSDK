## Global autoload that manages high-contrast UI elements for accessibility.
#class_name HighContrastManager
extends Node

## High-contrast opaque background color.
const HIGH_CONTRAST_BG_COLOR: Color = Color(0.0, 0.0, 0.0, 1.0)

## High-contrast foreground text color (pure white on opaque black).
const HIGH_CONTRAST_TEXT_COLOR: Color = Color(1.0, 1.0, 1.0, 1.0)

## High-contrast hover/focus/pressed accent color (bright yellow on opaque black).
const HIGH_CONTRAST_ACCENT_COLOR: Color = Color(1.0, 1.0, 0.0, 1.0)

## High-contrast muted foreground color for disabled and placeholder text.
const HIGH_CONTRAST_MUTED_COLOR: Color = Color(0.82, 0.82, 0.82, 1.0)

## High-contrast informational accent color (bright cyan on opaque black).
const HIGH_CONTRAST_INFO_COLOR: Color = Color(0.50, 0.94, 1.0, 1.0)

## High-contrast success/ready accent color (bright green on opaque black).
const HIGH_CONTRAST_SUCCESS_COLOR: Color = Color(0.45, 1.0, 0.55, 1.0)

## High-contrast warning/low-resource accent color (bright yellow-amber on opaque black).
const HIGH_CONTRAST_WARNING_COLOR: Color = Color(1.0, 0.92, 0.25, 1.0)

## High-contrast alert/error accent color (bright coral-red on opaque black, WCAG AAA).
const HIGH_CONTRAST_ALERT_COLOR: Color = Color(1.0, 0.55, 0.55, 1.0)

## High-contrast dark track tint applied to TextureProgressBar.tint_under.
const HIGH_CONTRAST_PROGRESS_UNDER_TINT: Color = Color(0.08, 0.08, 0.08, 1.0)

## High-contrast fill tint applied to TextureProgressBar.tint_progress.
const HIGH_CONTRAST_PROGRESS_FILL_TINT: Color = HIGH_CONTRAST_ACCENT_COLOR

## High-contrast overlay tint applied to TextureProgressBar.tint_over.
const HIGH_CONTRAST_PROGRESS_OVER_TINT: Color = HIGH_CONTRAST_TEXT_COLOR

## Metadata key opting a Node and its entire subtree out of High Contrast overrides.
const HIGH_CONTRAST_OPT_OUT_META: StringName = &"_bella_high_contrast_opt_out"

## Semantic visual roles mapped to high-contrast colors while High Contrast mode is active.
enum SemanticRole {
	TEXT,
	MUTED,
	ACCENT,
	INFO,
	SUCCESS,
	WARNING,
	ALERT,
	BACKGROUND,
	BORDER,
}

## A reusable flat stylebox that creates a solid black background for text controls.
var high_contrast_style: StyleBoxFlat = StyleBoxFlat.new()

## A reusable flat stylebox for interactive controls in normal/disabled states.
var high_contrast_control_style: StyleBoxFlat = StyleBoxFlat.new()

## A reusable flat stylebox for interactive controls in hover/focus/pressed states.
var high_contrast_focus_style: StyleBoxFlat = StyleBoxFlat.new()

## A reusable flat stylebox for HSlider and VSlider track backgrounds.
var high_contrast_slider_style: StyleBoxFlat = StyleBoxFlat.new()

## A reusable flat stylebox for filled slider grabber areas.
var high_contrast_slider_fill_style: StyleBoxFlat = StyleBoxFlat.new()

## A reusable flat stylebox for hovered/focused slider grabber areas.
var high_contrast_slider_highlight_style: StyleBoxFlat = StyleBoxFlat.new()

## A reusable flat stylebox for ProgressBar track backgrounds.
var high_contrast_progress_bg_style: StyleBoxFlat = StyleBoxFlat.new()

## A reusable flat stylebox for ProgressBar fill bars.
var high_contrast_progress_fill_style: StyleBoxFlat = StyleBoxFlat.new()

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

	high_contrast_slider_style.bg_color = Color(0.0, 0.0, 0.0, 1.0)
	high_contrast_slider_style.border_color = HIGH_CONTRAST_TEXT_COLOR
	high_contrast_slider_style.set_border_width_all(2)
	high_contrast_slider_style.content_margin_left = 4.0
	high_contrast_slider_style.content_margin_right = 4.0
	high_contrast_slider_style.content_margin_top = 4.0
	high_contrast_slider_style.content_margin_bottom = 4.0

	high_contrast_slider_fill_style.bg_color = HIGH_CONTRAST_TEXT_COLOR
	high_contrast_slider_fill_style.content_margin_left = 2.0
	high_contrast_slider_fill_style.content_margin_right = 2.0
	high_contrast_slider_fill_style.content_margin_top = 2.0
	high_contrast_slider_fill_style.content_margin_bottom = 2.0

	high_contrast_slider_highlight_style.bg_color = HIGH_CONTRAST_ACCENT_COLOR
	high_contrast_slider_highlight_style.content_margin_left = 2.0
	high_contrast_slider_highlight_style.content_margin_right = 2.0
	high_contrast_slider_highlight_style.content_margin_top = 2.0
	high_contrast_slider_highlight_style.content_margin_bottom = 2.0

	high_contrast_progress_bg_style.bg_color = HIGH_CONTRAST_BG_COLOR
	high_contrast_progress_bg_style.border_color = HIGH_CONTRAST_TEXT_COLOR
	high_contrast_progress_bg_style.set_border_width_all(2)
	high_contrast_progress_bg_style.content_margin_left = 0.0
	high_contrast_progress_bg_style.content_margin_right = 0.0
	high_contrast_progress_bg_style.content_margin_top = 0.0
	high_contrast_progress_bg_style.content_margin_bottom = 0.0

	high_contrast_progress_fill_style.bg_color = HIGH_CONTRAST_TEXT_COLOR
	high_contrast_progress_fill_style.content_margin_left = 0.0
	high_contrast_progress_fill_style.content_margin_right = 0.0
	high_contrast_progress_fill_style.content_margin_top = 0.0
	high_contrast_progress_fill_style.content_margin_bottom = 0.0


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


## Returns the high-contrast palette color for semantic [param role].
func get_semantic_color(role: int) -> Color:
	match role:
		SemanticRole.MUTED:
			return HIGH_CONTRAST_MUTED_COLOR
		SemanticRole.ACCENT:
			return HIGH_CONTRAST_ACCENT_COLOR
		SemanticRole.INFO:
			return HIGH_CONTRAST_INFO_COLOR
		SemanticRole.SUCCESS:
			return HIGH_CONTRAST_SUCCESS_COLOR
		SemanticRole.WARNING:
			return HIGH_CONTRAST_WARNING_COLOR
		SemanticRole.ALERT:
			return HIGH_CONTRAST_ALERT_COLOR
		SemanticRole.BACKGROUND:
			return HIGH_CONTRAST_BG_COLOR
		SemanticRole.BORDER:
			return HIGH_CONTRAST_TEXT_COLOR
		_:
			return HIGH_CONTRAST_TEXT_COLOR


## Returns the high-contrast equivalent for [param role] when active, or [param default_color].
func resolve_color(default_color: Color, role: int = SemanticRole.TEXT) -> Color:
	if is_active:
		return get_semantic_color(role)
	return default_color


## Returns full-opacity [Color] when High Contrast is active, or [param default_modulate].
func resolve_modulate(default_modulate: Color, preserve_rgb: bool = false) -> Color:
	if not is_active:
		return default_modulate
	if preserve_rgb:
		return Color(default_modulate.r, default_modulate.g, default_modulate.b, 1.0)
	return Color(1.0, 1.0, 1.0, 1.0)


## Applies [param default_color] or its high-contrast semantic equivalent to [param control].
func apply_text_color_override(
	control: Control,
	default_color: Color,
	role: int = SemanticRole.TEXT,
	color_name: StringName = &"font_color"
) -> void:
	if not is_instance_valid(control):
		return
	var target_color: Color = (
		default_color if is_high_contrast_opted_out(control) else resolve_color(default_color, role)
	)
	control.add_theme_color_override(color_name, target_color)


## Preserves high-contrast text color while active, or removes the override when inactive.
func clear_or_preserve_text_color(
	control: Control, color_name: StringName = &"font_color", role: int = SemanticRole.TEXT
) -> void:
	if not is_instance_valid(control):
		return
	if is_active and not is_high_contrast_opted_out(control):
		control.add_theme_color_override(color_name, get_semantic_color(role))
	else:
		control.remove_theme_color_override(color_name)


## Returns true if [param node] directly carries the High Contrast opt-out metadata.
func _is_node_opted_out(node: Node) -> bool:
	if not is_instance_valid(node) or not node.has_meta(HIGH_CONTRAST_OPT_OUT_META):
		return false
	var raw_val: Variant = node.get_meta(HIGH_CONTRAST_OPT_OUT_META)
	return raw_val is bool and (raw_val as bool)


## Returns true if [param node] or any ancestor opts out of High Contrast overrides.
func is_high_contrast_opted_out(node: Node) -> bool:
	var curr: Node = node
	while is_instance_valid(curr):
		if _is_node_opted_out(curr):
			return true
		curr = curr.get_parent()
	return false


## Signal callback when any new node enters the scene tree.
func _on_scene_node_added(node: Node) -> void:
	if not is_active or is_high_contrast_opted_out(node):
		return
	_apply_contrast_to_node(node)


## Recursively iterates through the entire scene tree to apply or restore styles.
func _process_all_nodes(parent: Node) -> void:
	if not is_instance_valid(parent) or _is_node_opted_out(parent):
		return
	_apply_contrast_to_node(parent)
	for child: Node in parent.get_children():
		_process_all_nodes(child)


## Applies high-contrast background and foreground overrides or restores saved originals.
func _apply_contrast_to_node(node: Node) -> void:
	if not is_instance_valid(node) or is_high_contrast_opted_out(node):
		return
	if not (node is Control or node is PopupMenu):
		return

	var stylebox_map: Dictionary[StringName, StyleBox] = {}
	var color_map: Dictionary[StringName, Color] = {}
	var tint_map: Dictionary[StringName, Color] = {}
	var child_popup: PopupMenu = null

	if node is PopupMenu:
		stylebox_map[&"panel"] = high_contrast_control_style
		stylebox_map[&"hover"] = high_contrast_focus_style
		color_map[&"font_color"] = HIGH_CONTRAST_TEXT_COLOR
		color_map[&"font_hover_color"] = HIGH_CONTRAST_ACCENT_COLOR
		color_map[&"font_disabled_color"] = HIGH_CONTRAST_MUTED_COLOR
		color_map[&"font_accelerator_color"] = HIGH_CONTRAST_MUTED_COLOR
		color_map[&"font_separator_color"] = HIGH_CONTRAST_TEXT_COLOR
	elif node is Label:
		stylebox_map[&"normal"] = high_contrast_style
		color_map[&"font_color"] = HIGH_CONTRAST_TEXT_COLOR
	elif node is RichTextLabel:
		stylebox_map[&"normal"] = high_contrast_style
		color_map[&"default_color"] = HIGH_CONTRAST_TEXT_COLOR
	elif node is Button:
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
		if node is OptionButton:
			child_popup = (node as OptionButton).get_popup()
		elif node is MenuButton:
			child_popup = (node as MenuButton).get_popup()
	elif node is LineEdit:
		stylebox_map[&"normal"] = high_contrast_control_style
		stylebox_map[&"focus"] = high_contrast_focus_style
		stylebox_map[&"read_only"] = high_contrast_control_style
		color_map[&"font_color"] = HIGH_CONTRAST_TEXT_COLOR
		color_map[&"font_placeholder_color"] = HIGH_CONTRAST_MUTED_COLOR
		color_map[&"font_uneditable_color"] = HIGH_CONTRAST_MUTED_COLOR
	elif node is TextEdit:
		stylebox_map[&"normal"] = high_contrast_control_style
		stylebox_map[&"focus"] = high_contrast_focus_style
		stylebox_map[&"read_only"] = high_contrast_control_style
		color_map[&"font_color"] = HIGH_CONTRAST_TEXT_COLOR
		color_map[&"font_placeholder_color"] = HIGH_CONTRAST_MUTED_COLOR
		color_map[&"font_readonly_color"] = HIGH_CONTRAST_MUTED_COLOR
	elif node is TabBar:
		stylebox_map[&"tab_unselected"] = high_contrast_control_style
		stylebox_map[&"tab_hovered"] = high_contrast_focus_style
		stylebox_map[&"tab_selected"] = high_contrast_focus_style
		stylebox_map[&"tab_focus"] = high_contrast_focus_style
		color_map[&"font_unselected_color"] = HIGH_CONTRAST_TEXT_COLOR
		color_map[&"font_hovered_color"] = HIGH_CONTRAST_ACCENT_COLOR
		color_map[&"font_selected_color"] = HIGH_CONTRAST_ACCENT_COLOR
	elif node is HSlider or node is VSlider:
		stylebox_map[&"slider"] = high_contrast_slider_style
		stylebox_map[&"grabber_area"] = high_contrast_slider_fill_style
		stylebox_map[&"grabber_area_highlight"] = high_contrast_slider_highlight_style
	elif node is ProgressBar:
		stylebox_map[&"background"] = high_contrast_progress_bg_style
		stylebox_map[&"fill"] = high_contrast_progress_fill_style
	elif node is TextureProgressBar:
		tint_map[&"tint_under"] = HIGH_CONTRAST_PROGRESS_UNDER_TINT
		tint_map[&"tint_progress"] = HIGH_CONTRAST_PROGRESS_FILL_TINT
		tint_map[&"tint_over"] = HIGH_CONTRAST_PROGRESS_OVER_TINT
	elif node is PanelContainer:
		stylebox_map[&"panel"] = high_contrast_control_style
	elif node is ItemList:
		stylebox_map[&"panel"] = high_contrast_control_style
		stylebox_map[&"focus"] = high_contrast_focus_style
		stylebox_map[&"selected"] = high_contrast_focus_style
		stylebox_map[&"selected_focus"] = high_contrast_focus_style
		stylebox_map[&"hovered"] = high_contrast_focus_style
		stylebox_map[&"cursor"] = high_contrast_focus_style
		stylebox_map[&"cursor_unfocused"] = high_contrast_control_style
		color_map[&"font_color"] = HIGH_CONTRAST_TEXT_COLOR
		color_map[&"font_hovered_color"] = HIGH_CONTRAST_ACCENT_COLOR
		color_map[&"font_selected_color"] = HIGH_CONTRAST_ACCENT_COLOR
		color_map[&"font_hovered_selected_color"] = HIGH_CONTRAST_ACCENT_COLOR
		color_map[&"guide_color"] = HIGH_CONTRAST_MUTED_COLOR
	else:
		return

	var node_id: int = node.get_instance_id()
	if is_active:
		if not _saved_overrides.has(node_id):
			_snapshot_control_overrides(node, node_id, stylebox_map, color_map, tint_map)
		for sb_name: StringName in stylebox_map.keys():
			_set_stylebox_override(node, sb_name, stylebox_map[sb_name])
		for col_name: StringName in color_map.keys():
			_set_color_override(node, col_name, color_map[col_name])
		if node is TextureProgressBar and not tint_map.is_empty():
			var tpb: TextureProgressBar = node as TextureProgressBar
			tpb.tint_under = tint_map[&"tint_under"]
			tpb.tint_progress = tint_map[&"tint_progress"]
			tpb.tint_over = tint_map[&"tint_over"]
	else:
		_restore_control_overrides(node, node_id)

	if is_instance_valid(child_popup):
		_apply_contrast_to_node(child_popup)


## Checks whether [param node] ([Control] or [Window]) has a stylebox override for [param sb_name].
func _has_stylebox_override(node: Node, sb_name: StringName) -> bool:
	if node is Control:
		return (node as Control).has_theme_stylebox_override(sb_name)
	if node is Window:
		return (node as Window).has_theme_stylebox_override(sb_name)
	return false


## Returns the stylebox override for [param sb_name] on [param node] ([Control] or [Window]).
func _get_stylebox_override(node: Node, sb_name: StringName) -> StyleBox:
	if node is Control:
		return (node as Control).get_theme_stylebox(sb_name)
	if node is Window:
		return (node as Window).get_theme_stylebox(sb_name)
	return null


## Applies [param stylebox] override for [param sb_name] on [param node] ([Control] or [Window]).
func _set_stylebox_override(node: Node, sb_name: StringName, stylebox: StyleBox) -> void:
	if node is Control:
		(node as Control).add_theme_stylebox_override(sb_name, stylebox)
	elif node is Window:
		(node as Window).add_theme_stylebox_override(sb_name, stylebox)


## Removes the stylebox override for [param sb_name] on [param node] ([Control] or [Window]).
func _remove_stylebox_override(node: Node, sb_name: StringName) -> void:
	if node is Control:
		(node as Control).remove_theme_stylebox_override(sb_name)
	elif node is Window:
		(node as Window).remove_theme_stylebox_override(sb_name)


## Checks whether [param node] ([Control] or [Window]) has a color override for [param col_name].
func _has_color_override(node: Node, col_name: StringName) -> bool:
	if node is Control:
		return (node as Control).has_theme_color_override(col_name)
	if node is Window:
		return (node as Window).has_theme_color_override(col_name)
	return false


## Returns the color override for [param col_name] on [param node] ([Control] or [Window]).
func _get_color_override(node: Node, col_name: StringName) -> Color:
	if node is Control:
		return (node as Control).get_theme_color(col_name)
	if node is Window:
		return (node as Window).get_theme_color(col_name)
	return Color()


## Applies [param color] override for [param col_name] on [param node] ([Control] or [Window]).
func _set_color_override(node: Node, col_name: StringName, color: Color) -> void:
	if node is Control:
		(node as Control).add_theme_color_override(col_name, color)
	elif node is Window:
		(node as Window).add_theme_color_override(col_name, color)


## Removes the color override for [param col_name] on [param node] ([Control] or [Window]).
func _remove_color_override(node: Node, col_name: StringName) -> void:
	if node is Control:
		(node as Control).remove_theme_color_override(col_name)
	elif node is Window:
		(node as Window).remove_theme_color_override(col_name)


## Captures existing per-node stylebox, color, and tint overrides before applying High Contrast.
func _snapshot_control_overrides(
	node: Node,
	node_id: int,
	stylebox_map: Dictionary[StringName, StyleBox],
	color_map: Dictionary[StringName, Color],
	tint_map: Dictionary[StringName, Color]
) -> void:
	var saved_styleboxes: Dictionary = {}
	for sb_name: StringName in stylebox_map.keys():
		if _has_stylebox_override(node, sb_name):
			saved_styleboxes[sb_name] = {
				"had": true, "value": _get_stylebox_override(node, sb_name)
			}
		else:
			saved_styleboxes[sb_name] = {"had": false, "value": null}

	var saved_colors: Dictionary = {}
	for col_name: StringName in color_map.keys():
		if _has_color_override(node, col_name):
			saved_colors[col_name] = {"had": true, "value": _get_color_override(node, col_name)}
		else:
			saved_colors[col_name] = {"had": false, "value": Color()}

	var saved_tints: Dictionary = {}
	if node is TextureProgressBar and not tint_map.is_empty():
		var tpb: TextureProgressBar = node as TextureProgressBar
		saved_tints[&"tint_under"] = tpb.tint_under
		saved_tints[&"tint_progress"] = tpb.tint_progress
		saved_tints[&"tint_over"] = tpb.tint_over

	_saved_overrides[node_id] = {
		"styleboxes": saved_styleboxes,
		"colors": saved_colors,
		"tints": saved_tints,
	}


## Restores a Control or Window node's saved theme overrides and removes its snapshot entry.
func _restore_control_overrides(node: Node, node_id: int) -> void:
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
				_set_stylebox_override(node, sb_name, val_raw as StyleBox)
			else:
				_remove_stylebox_override(node, sb_name)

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
				_set_color_override(node, col_name, val_raw as Color)
			else:
				_remove_color_override(node, col_name)

	if node is TextureProgressBar:
		var saved_tints_raw: Variant = snapshot.get("tints", {})
		if saved_tints_raw is Dictionary:
			var saved_tints: Dictionary = saved_tints_raw
			var tpb: TextureProgressBar = node as TextureProgressBar
			var under_raw: Variant = saved_tints.get(&"tint_under", null)
			if under_raw is Color:
				tpb.tint_under = under_raw as Color
			var progress_raw: Variant = saved_tints.get(&"tint_progress", null)
			if progress_raw is Color:
				tpb.tint_progress = progress_raw as Color
			var over_raw: Variant = saved_tints.get(&"tint_over", null)
			if over_raw is Color:
				tpb.tint_over = over_raw as Color

	_saved_overrides.erase(node_id)


## Restores any valid detached controls or windows still tracked and clears stale snapshots.
func _restore_remaining_and_prune_overrides() -> void:
	var remaining_ids: Array[int] = []
	for node_id: int in _saved_overrides.keys():
		remaining_ids.append(node_id)
	for node_id: int in remaining_ids:
		if is_instance_id_valid(node_id):
			var obj: Object = instance_from_id(node_id)
			if obj is Control or obj is Window:
				_restore_control_overrides(obj as Node, node_id)
				continue
		_saved_overrides.erase(node_id)
