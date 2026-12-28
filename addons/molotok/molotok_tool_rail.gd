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
const ICON_WALL: Texture2D = preload("res://addons/molotok/icons/wall.svg")
const ICON_FLOOR: Texture2D = preload("res://addons/molotok/icons/floor.svg")
const ICON_BOX: Texture2D = preload("res://addons/molotok/icons/box.svg")
const ICON_WEDGE: Texture2D = preload("res://addons/molotok/icons/wedge.svg")
const ICON_CYLINDER: Texture2D = preload("res://addons/molotok/icons/cylinder.svg")
const ICON_SPHERE: Texture2D = preload("res://addons/molotok/icons/sphere.svg")
const ICON_STAIRS: Texture2D = preload("res://addons/molotok/icons/stairs.svg")
const ICON_PIPE: Texture2D = preload("res://addons/molotok/icons/pipe.svg")
const ICON_CONVERT: Texture2D = preload("res://addons/molotok/icons/convert_brush.svg")
const ICON_WORK_PLANE: Texture2D = preload("res://addons/molotok/icons/work_plane.svg")

## Width in pixels of each square icon button in the rail.
const BUTTON_SIZE_PX: float = 34.0

## Accent tint applied to the active tool button icon/background.
const ACTIVE_MODULATE: Color = Color(0.45, 0.85, 1.0, 1.0)

## Default tint for inactive tool buttons.
const IDLE_MODULATE: Color = Color(1.0, 1.0, 1.0, 1.0)

var _panel: PanelContainer = null
var _tool_vbox: VBoxContainer = null
var _buttons_by_mode: Dictionary[int, Button] = {}
var _base_tooltips_by_mode: Dictionary[int, String] = {}
var _shortcut_actions_by_mode: Dictionary[int, StringName] = {}
var _convert_btn: Button = null
var _active_mode: int = 0
var _can_convert: bool = false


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

	_populate_buttons()

	var bottom_spacer: Control = Control.new()
	bottom_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bottom_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bottom_spacer)

	set_active_mode(_active_mode)
	_apply_convert_button_state()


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


## Populates modeling tools, primitive generators, and convert action into [_tool_vbox].
func _populate_buttons() -> void:
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.SELECT),
		ICON_SELECT,
		"Select / Pick Brush",
		&"tool_select",
	)
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.VERTEX),
		ICON_VERTEX,
		"Vertex Edit",
		&"tool_vertex",
	)
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.EDGE),
		ICON_EDGE,
		"Edge Edit",
		&"tool_edge",
	)
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.FACE_PUSH_PULL),
		ICON_FACE,
		"Face Push/Pull",
		&"tool_face",
	)
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.CUT),
		ICON_CUT,
		"Cut Opening on Face",
		&"tool_cut",
	)
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.CLIP),
		ICON_CLIP,
		"Clip / Bisect Brush",
		&"tool_clip",
	)
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.ARC),
		ICON_ARC,
		"Arc Edge / Cut Top",
		&"tool_arc",
	)

	_tool_vbox.add_child(HSeparator.new())

	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.WALL),
		ICON_WALL,
		"Draw Wall Brush",
		&"tool_wall",
	)
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.FLOOR),
		ICON_FLOOR,
		"Draw Floor / Ceiling Slab",
		&"",
	)
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.BOX),
		ICON_BOX,
		"Draw Box Brush",
		&"",
	)
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.WEDGE),
		ICON_WEDGE,
		"Draw Wedge / Ramp Brush",
		&"",
	)
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.CYLINDER),
		ICON_CYLINDER,
		"Draw Cylinder Brush",
		&"",
	)
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.ARCH_PRIMITIVE),
		ICON_ARC,
		"Draw Arch Block Primitive",
		&"",
	)
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.SPHERE),
		ICON_SPHERE,
		"Draw Sphere / Dome Brush",
		&"",
	)
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.STAIRS),
		ICON_STAIRS,
		"Draw Stairs Brush",
		&"",
	)
	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.PIPE),
		ICON_PIPE,
		"Pipe (draw path)",
		&"tool_pipe",
	)

	_tool_vbox.add_child(HSeparator.new())

	_add_tool_btn(
		int(MolotokBrushTool.ToolMode.PICK_WORK_PLANE),
		ICON_WORK_PLANE,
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
	_tool_vbox.add_child(_convert_btn)


## Creates one square icon toggle button in [_tool_vbox] bound to [param mode].
func _add_tool_btn(
	mode: int,
	icon_tex: Texture2D,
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
	_tool_vbox.add_child(btn)
	_buttons_by_mode[mode] = btn
	_base_tooltips_by_mode[mode] = tooltip_label
	if shortcut_action != &"":
		_shortcut_actions_by_mode[mode] = shortcut_action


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
