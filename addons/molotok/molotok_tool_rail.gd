@tool
class_name MolotokToolRail
extends VBoxContainer
## Vertically centered left-side 3D viewport icon rail for Molotok modeling and primitive tools.

## Emitted when the user selects a modeling or primitive tool mode.
signal tool_selected(mode: int)

## Emitted when the user clicks the Convert to Editable Brush button.
signal convert_to_brush_requested

## Emitted when the user clicks the Pick Work Plane button on the tool rail.
signal pick_work_plane_requested

## Preloaded 20x20 monochrome icons for all rail tools.
const ICON_SELECT: Texture2D = preload("res://addons/molotok/icons/select.svg")
const ICON_VERTEX: Texture2D = preload("res://addons/molotok/icons/vertex.svg")
const ICON_EDGE: Texture2D = preload("res://addons/molotok/icons/edge.svg")
const ICON_FACE: Texture2D = preload("res://addons/molotok/icons/face_push.svg")
const ICON_CUT: Texture2D = preload("res://addons/molotok/icons/cut.svg")
const ICON_CLIP: Texture2D = preload("res://addons/molotok/icons/clip.svg")
const ICON_ARC: Texture2D = preload("res://addons/molotok/icons/arc.svg")
const ICON_MIRROR_PLANE: Texture2D = preload("res://addons/molotok/icons/mirror_plane.svg")
const ICON_PIVOT_SHIFT: Texture2D = preload("res://addons/molotok/icons/pivot_shift.svg")
const ICON_WALL: Texture2D = preload("res://addons/molotok/icons/wall.svg")
const ICON_FLOOR: Texture2D = preload("res://addons/molotok/icons/floor.svg")
const ICON_BOX: Texture2D = preload("res://addons/molotok/icons/box.svg")
const ICON_WEDGE: Texture2D = preload("res://addons/molotok/icons/wedge.svg")
const ICON_CYLINDER: Texture2D = preload("res://addons/molotok/icons/cylinder.svg")
const ICON_ARCH_PRIMITIVE: Texture2D = preload("res://addons/molotok/icons/arch_primitive.svg")
const ICON_SPHERE: Texture2D = preload("res://addons/molotok/icons/sphere.svg")
const ICON_STAIRS: Texture2D = preload("res://addons/molotok/icons/stairs.svg")
const ICON_PIPE: Texture2D = preload("res://addons/molotok/icons/pipe.svg")
const ICON_CONVERT: Texture2D = preload("res://addons/molotok/icons/convert_brush.svg")
const ICON_WORK_PLANE: Texture2D = preload("res://addons/molotok/icons/work_plane.svg")

## Width in pixels of each square icon button in the rail.
const BUTTON_SIZE_PX: float = 34.0

## Width in pixels of each tool button when compact text labels are shown.
const LABELED_BUTTON_WIDTH_PX: float = 104.0

## Accent tint applied to the active tool button icon/background.
const ACTIVE_MODULATE: Color = Color(0.45, 0.85, 1.0, 1.0)

## Default tint for inactive tool buttons.
const IDLE_MODULATE: Color = Color(1.0, 1.0, 1.0, 1.0)

## Muted tint applied to Edit / Primitives section header labels.
const SECTION_LABEL_MODULATE: Color = Color(0.75, 0.8, 0.85, 0.9)

var _panel: PanelContainer = null
var _tool_vbox: VBoxContainer = null
var _header_bar: HBoxContainer = null
var _collapse_btn: Button = null
var _labels_btn: Button = null
var _tools_container: VBoxContainer = null
var _edit_header_label: Label = null
var _primitives_header_label: Label = null
var _buttons_by_mode: Dictionary[int, Button] = {}
var _labels_by_mode: Dictionary[int, String] = {}
var _base_tooltips_by_mode: Dictionary[int, String] = {}
var _shortcut_actions_by_mode: Dictionary[int, StringName] = {}
var _convert_btn: Button = null
var _active_mode: int = 0
var _can_convert: bool = false
var _collapsed: bool = false
var _labels_visible: bool = false


## Builds the vertically centered spacer-wrapped icon rail on tree entry.
func _ready() -> void:
	custom_minimum_size = Vector2(42.0, 0.0)
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	var top_spacer: Control = Control.new()
	top_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	top_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(top_spacer)

	_panel = PanelContainer.new()
	_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_panel)

	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override(&"margin_left", 3)
	margin.add_theme_constant_override(&"margin_right", 3)
	margin.add_theme_constant_override(&"margin_top", 4)
	margin.add_theme_constant_override(&"margin_bottom", 4)
	_panel.add_child(margin)

	_tool_vbox = VBoxContainer.new()
	_tool_vbox.add_theme_constant_override(&"separation", 2)
	margin.add_child(_tool_vbox)

	_build_rail_header()

	_tools_container = VBoxContainer.new()
	_tools_container.add_theme_constant_override(&"separation", 2)
	_tool_vbox.add_child(_tools_container)

	_populate_buttons()

	var bottom_spacer: Control = Control.new()
	bottom_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bottom_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bottom_spacer)

	set_active_mode(_active_mode)
	_apply_convert_button_state()
	_apply_layout_state()


## Collapses or expands the tool rail body while keeping the toggle handle accessible.
func set_collapsed(collapsed: bool) -> void:
	_collapsed = collapsed
	_apply_layout_state()


## Returns true when the tool rail body is collapsed.
func is_collapsed() -> bool:
	return _collapsed


## Shows or hides compact text labels beside tool icons in the rail.
func set_labels_visible(visible_labels: bool) -> void:
	_labels_visible = visible_labels
	_apply_layout_state()


## Returns true when compact text labels are shown beside tool icons.
func are_labels_visible() -> bool:
	return _labels_visible


## Highlights the button matching [param mode] without emitting [signal tool_selected].
func set_active_mode(mode: int) -> void:
	_active_mode = mode
	for btn_mode: int in _buttons_by_mode.keys():
		var btn: Button = _buttons_by_mode[btn_mode]
		if not is_instance_valid(btn):
			continue
		var is_active: bool = btn_mode == mode
		btn.set_pressed_no_signal(is_active)
		btn.modulate = ACTIVE_MODULATE if is_active else IDLE_MODULATE


## Updates tool button tooltips using live keybindings from [param shortcuts].
func update_shortcut_tooltips(shortcuts: MolotokShortcuts) -> void:
	if not is_instance_valid(shortcuts):
		return
	for btn_mode: int in _buttons_by_mode.keys():
		var btn: Button = _buttons_by_mode[btn_mode]
		if not is_instance_valid(btn):
			continue
		var base_tip: String = _base_tooltips_by_mode.get(btn_mode, "")
		var action_name: StringName = _shortcut_actions_by_mode.get(btn_mode, &"")
		if action_name != &"":
			var sc_str: String = shortcuts.format_shortcut(action_name)
			if not sc_str.is_empty():
				btn.tooltip_text = "%s (%s)" % [base_tip, sc_str]
				continue
		btn.tooltip_text = base_tip


## Updates Convert-to-Brush button availability from current EditorSelection nodes.
func sync_selection(selected_nodes: Array[Node]) -> void:
	var convertible: bool = false
	for node: Node in selected_nodes:
		if not is_instance_valid(node):
			continue
		if node is MeshInstance3D or node is CSGShape3D:
			convertible = true
			break
		if node is StaticBody3D and not (node is MolotokBrush):
			if _has_mesh_descendant(node):
				convertible = true
				break
	_can_convert = convertible
	_apply_convert_button_state()


## Builds the top header bar with collapse and compact-label mode toggles.
func _build_rail_header() -> void:
	_header_bar = HBoxContainer.new()
	_header_bar.add_theme_constant_override(&"separation", 2)
	_header_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	_tool_vbox.add_child(_header_bar)

	_collapse_btn = Button.new()
	_collapse_btn.name = &"CollapseRailButton"
	_collapse_btn.custom_minimum_size = Vector2(22.0, 22.0)
	_collapse_btn.add_theme_font_size_override(&"font_size", 11)
	_collapse_btn.pressed.connect(_on_collapse_pressed)
	_header_bar.add_child(_collapse_btn)

	_labels_btn = Button.new()
	_labels_btn.name = &"ToggleLabelsButton"
	_labels_btn.toggle_mode = true
	_labels_btn.text = "Aa"
	_labels_btn.custom_minimum_size = Vector2(24.0, 22.0)
	_labels_btn.add_theme_font_size_override(&"font_size", 10)
	_labels_btn.tooltip_text = "Show or hide compact text labels on tool buttons"
	_labels_btn.toggled.connect(_on_labels_toggled)
	_header_bar.add_child(_labels_btn)


## Creates a muted section header label inside [_tools_container].
func _create_section_header(text_val: String) -> Label:
	var lbl: Label = Label.new()
	lbl.text = text_val
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.modulate = SECTION_LABEL_MODULATE
	lbl.add_theme_font_size_override(&"font_size", 10)
	_tools_container.add_child(lbl)
	return lbl


## Populates modeling tools, primitive generators, and convert action into [_tools_container].
func _populate_buttons() -> void:
	_edit_header_label = _create_section_header("Edit")
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.SELECT),
		ICON_SELECT,
		"Select",
		"Select / Pick Brush",
		&"tool_select",
	)
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.VERTEX),
		ICON_VERTEX,
		"Vertex",
		"Vertex Edit",
		&"tool_vertex",
	)
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.EDGE),
		ICON_EDGE,
		"Edge",
		"Edge Edit",
		&"tool_edge",
	)
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.FACE_PUSH_PULL),
		ICON_FACE,
		"Face",
		"Face Push/Pull",
		&"tool_face",
	)
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.CUT),
		ICON_CUT,
		"Cut",
		"Cut Opening on Face",
		&"tool_cut",
	)
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.CLIP),
		ICON_CLIP,
		"Clip",
		"Clip / Bisect Brush",
		&"tool_clip",
	)
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.ARC),
		ICON_ARC,
		"Arc",
		"Arc Edge / Cut Top",
		&"tool_arc",
	)
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.MIRROR_PLANE),
		ICON_MIRROR_PLANE,
		"Mirror",
		"Mirror Plane",
		&"tool_mirror",
	)
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.PIVOT_SHIFT),
		ICON_PIVOT_SHIFT,
		"Pivot",
		"Pivot Shift / Sweep",
		&"tool_pivot",
	)

	_tools_container.add_child(HSeparator.new())
	_primitives_header_label = _create_section_header("Prim")

	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.WALL),
		ICON_WALL,
		"Wall",
		"Draw Wall Brush",
		&"tool_wall",
	)
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.FLOOR),
		ICON_FLOOR,
		"Floor",
		"Draw Floor / Ceiling Slab",
		&"",
	)
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.BOX),
		ICON_BOX,
		"Box",
		"Draw Box Brush",
		&"",
	)
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.WEDGE),
		ICON_WEDGE,
		"Wedge",
		"Draw Wedge / Ramp Brush",
		&"",
	)
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.CYLINDER),
		ICON_CYLINDER,
		"Cylinder",
		"Draw Cylinder Brush",
		&"",
	)
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.ARCH_PRIMITIVE),
		ICON_ARCH_PRIMITIVE,
		"Arch",
		"Draw Arch Block Primitive",
		&"",
	)
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.SPHERE),
		ICON_SPHERE,
		"Sphere",
		"Draw Sphere / Dome Brush",
		&"",
	)
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.STAIRS),
		ICON_STAIRS,
		"Stairs",
		"Draw Stairs Brush",
		&"",
	)
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.PIPE),
		ICON_PIPE,
		"Pipe",
		"Draw Pipe Path",
		&"tool_pipe",
	)

	_tools_container.add_child(HSeparator.new())

	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.PICK_WORK_PLANE),
		ICON_WORK_PLANE,
		"Plane",
		"Pick Work Plane",
		&"pick_work_plane",
	)

	_convert_btn = Button.new()
	_convert_btn.icon = ICON_CONVERT
	_convert_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_convert_btn.expand_icon = false
	_convert_btn.custom_minimum_size = Vector2(BUTTON_SIZE_PX, BUTTON_SIZE_PX)
	_convert_btn.tooltip_text = "Convert Selected Mesh / Wall to Editable MolotokBrush"
	_convert_btn.pressed.connect(_on_convert_pressed)
	_tools_container.add_child(_convert_btn)


## Creates one tool toggle button in [_tools_container] bound to [param mode].
func _add_tool_btn(
	mode: int,
	icon_tex: Texture2D,
	compact_label: String,
	tooltip_label: String,
	shortcut_action: StringName,
) -> void:
	var btn: Button = Button.new()
	btn.icon = icon_tex
	btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	btn.expand_icon = false
	btn.toggle_mode = true
	btn.custom_minimum_size = Vector2(BUTTON_SIZE_PX, BUTTON_SIZE_PX)
	btn.tooltip_text = tooltip_label
	btn.toggled.connect(_on_tool_btn_toggled.bind(mode))
	_tools_container.add_child(btn)
	_buttons_by_mode[mode] = btn
	_labels_by_mode[mode] = compact_label
	_base_tooltips_by_mode[mode] = tooltip_label
	if shortcut_action != &"":
		_shortcut_actions_by_mode[mode] = shortcut_action


## Applies collapsed and compact-label state across rail headers and tool buttons.
func _apply_layout_state() -> void:
	if is_instance_valid(_tools_container):
		_tools_container.visible = not _collapsed
	if is_instance_valid(_collapse_btn):
		_collapse_btn.text = "▶" if _collapsed else "◀"
		_collapse_btn.tooltip_text = (
			"Expand Molotok Tool Rail" if _collapsed else "Collapse Molotok Tool Rail"
		)
	if is_instance_valid(_labels_btn):
		_labels_btn.visible = not _collapsed
		_labels_btn.set_pressed_no_signal(_labels_visible)
		_labels_btn.text = "Labels" if _labels_visible else "Aa"
	if is_instance_valid(_edit_header_label):
		_edit_header_label.text = "Edit Tools" if _labels_visible else "Edit"
	if is_instance_valid(_primitives_header_label):
		_primitives_header_label.text = "Primitives" if _labels_visible else "Prim"

	var btn_width: float = LABELED_BUTTON_WIDTH_PX if _labels_visible else BUTTON_SIZE_PX
	var icon_align: HorizontalAlignment = (
		HORIZONTAL_ALIGNMENT_LEFT if _labels_visible else HORIZONTAL_ALIGNMENT_CENTER
	)
	for btn_mode: int in _buttons_by_mode.keys():
		var btn: Button = _buttons_by_mode[btn_mode]
		if not is_instance_valid(btn):
			continue
		btn.text = _labels_by_mode.get(btn_mode, "") if _labels_visible else ""
		btn.icon_alignment = icon_align
		btn.alignment = icon_align
		btn.custom_minimum_size = Vector2(btn_width, BUTTON_SIZE_PX)

	if is_instance_valid(_convert_btn):
		_convert_btn.text = "Convert" if _labels_visible else ""
		_convert_btn.icon_alignment = icon_align
		_convert_btn.alignment = icon_align
		_convert_btn.custom_minimum_size = Vector2(btn_width, BUTTON_SIZE_PX)

	if _collapsed:
		custom_minimum_size = Vector2(30.0, 0.0)
	elif _labels_visible:
		custom_minimum_size = Vector2(LABELED_BUTTON_WIDTH_PX + 12.0, 0.0)
	else:
		custom_minimum_size = Vector2(42.0, 0.0)


## Updates the Convert button disabled state and tooltip from [_can_convert].
func _apply_convert_button_state() -> void:
	if not is_instance_valid(_convert_btn):
		return
	_convert_btn.disabled = not _can_convert


## Returns true if [param node] or any descendant is a MeshInstance3D or CSGShape3D.
func _has_mesh_descendant(node: Node) -> bool:
	for child: Node in node.get_children():
		if child is MeshInstance3D or child is CSGShape3D:
			return true
		if _has_mesh_descendant(child):
			return true
	return false


func _on_collapse_pressed() -> void:
	set_collapsed(not _collapsed)


func _on_labels_toggled(toggled_on: bool) -> void:
	set_labels_visible(toggled_on)


func _on_tool_btn_toggled(toggled_on: bool, mode: int) -> void:
	if mode == int(MolotokBrushTool.ToolMode.PICK_WORK_PLANE):
		set_active_mode(mode if toggled_on else int(MolotokBrushTool.ToolMode.NONE))
		pick_work_plane_requested.emit()
		return
	var next_mode: int = mode if toggled_on else int(MolotokBrushTool.ToolMode.NONE)
	set_active_mode(next_mode)
	tool_selected.emit(next_mode)


func _on_convert_pressed() -> void:
	convert_to_brush_requested.emit()
