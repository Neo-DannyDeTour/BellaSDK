## Manages developer debug overlays, noclip status alerts,
## fullbright, wireframe, and collision visualizers.
class_name DebugOverlay
extends CanvasLayer

## Baseline minimum width of the debug drawer panel in pixels.
const DEBUG_PANEL_MIN_WIDTH: float = 220.0

## Horizontal safety margin kept between the debug drawer and viewport edge.
const DEBUG_PANEL_VIEWPORT_MARGIN: float = 32.0

## Extra horizontal padding inside debug buttons to prevent clipping across font metrics.
const DEBUG_BUTTON_EXTRA_PADDING: float = 12.0

## Container managing the layout of the noclip warning alert.
@onready var noclip_alert_container: MarginContainer = $NoclipAlertContainer

## Panel background for the noclip alert message.
@onready var noclip_message_container: PanelContainer = $NoclipAlertContainer/NoclipMessageContainer

## Label displaying the current noclip speed or status.
@onready
var noclip_label_message: Label = $NoclipAlertContainer/NoclipMessageContainer/NoclipLabelMessage

## Panel containing the developer debug buttons.
@onready var debug_panel: PanelContainer = $DebugPanel/PanelContainer

## Button to toggle noclip mode.
@onready var noclip_button: Button = $DebugPanel/PanelContainer/VBoxContainer/NoclipButton

## Button to toggle the performance metrics window.
@onready var metrics_button: Button = $DebugPanel/PanelContainer/VBoxContainer/MetricsButton

## Button to toggle visibility of collision shapes.
@onready var collision_button: Button = $DebugPanel/PanelContainer/VBoxContainer/CollisionButton

## Button to toggle fullbright rendering mode.
@onready var fullbright_button: Button = $DebugPanel/PanelContainer/VBoxContainer/FullbrightButton

## Button to toggle wireframe rendering mode.
@onready var wireframe_button: Button = $DebugPanel/PanelContainer/VBoxContainer/WireframeButton

## Button used to toggle the green wireframe material overlay.
@onready var wireframe_overlay_button: Button = %WireframeOverlayButton

## Button to hide the main user interface.
@onready var hide_ui_button: Button = $DebugPanel/PanelContainer/VBoxContainer/HideUIButton

## Button used to toggle the render diagnostic panel.
@onready var render_diagnostic_button: Button = %RenderDiagnosticButton

## Indicates if the environment is rendering without lighting.
var is_fullbright: bool = false

## Indicates if the game world is rendering as a wireframe.
var is_wireframe: bool = false

## Indicates if a wireframe overlay is applied to all meshes.
var is_wireframe_overlay: bool = false

## Indicates if physics collision shapes are drawn on screen.
var is_collision_visible: bool = false

## Indicates if noclip fly mode is currently active.
var is_noclip: bool = false

## Last reported noclip speed scalar for locale refreshes.
var _noclip_speed: float = 1.0

## Security variable: Indicates if debug commands are allowed via input or events.
var is_debug_allowed: bool = OS.has_feature("debug")

## Material used to draw the green wireframe debug overlay.
var green_wireframe_material: ShaderMaterial

## Cached original [member GeometryInstance3D.material_overlay] values keyed by node ID.
var _cached_overlays: Dictionary[int, Material] = {}


## Lifecycle method called when the node enters the scene tree.
## Builds dynamic debug materials and binds debug UI button signals.
func _ready() -> void:
	print("DebugOverlay: _ready() called. Initializing debug tools.")
	_build_wireframe_material()
	_initialize_button_states()
	_connect_signals()

	if is_instance_valid(debug_panel):
		debug_panel.hide()
	if is_instance_valid(noclip_message_container):
		noclip_message_container.hide()


## Disconnects global [Events] signals when removed from the scene tree.
func _exit_tree() -> void:
	if not is_instance_valid(Events):
		return
	if Events.noclip_toggled.is_connected(_on_noclip_toggled):
		Events.noclip_toggled.disconnect(_on_noclip_toggled)
	if Events.noclip_speed_changed.is_connected(_on_noclip_speed_changed):
		Events.noclip_speed_changed.disconnect(_on_noclip_speed_changed)
	if Events.debug_menu_toggled.is_connected(_on_debug_menu_toggled):
		Events.debug_menu_toggled.disconnect(_on_debug_menu_toggled)
	if Events.console_toggled.is_connected(_on_console_toggled):
		Events.console_toggled.disconnect(_on_console_toggled)
	if Events.font_scale_changed.is_connected(_on_font_scale_changed):
		Events.font_scale_changed.disconnect(_on_font_scale_changed)

	if is_wireframe_overlay:
		var tree: SceneTree = get_tree()
		if is_instance_valid(tree) and is_instance_valid(tree.current_scene):
			_apply_wireframe_to_node(tree.current_scene, false)
	_cached_overlays.clear()


## Compiles the runtime spatial green wireframe debug shader material.
func _build_wireframe_material() -> void:
	print("DebugOverlay: Compiling green wireframe shader material.")
	green_wireframe_material = ShaderMaterial.new()
	var shader: Shader = Shader.new()
	shader.code = """
    shader_type spatial;
    render_mode wireframe, unshaded, cull_disabled;

    void fragment() {
        ALBEDO = vec3(0.0, 1.0, 0.0);
    }
    """
	green_wireframe_material.shader = shader


## Refreshes localized debug toggle labels when the active locale changes.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		_refresh_button_labels()


## Initializes default text labels across all debug panel buttons.
func _initialize_button_states() -> void:
	print("DebugOverlay: Synchronizing debug button labels.")
	_refresh_button_labels()
	if is_instance_valid(render_diagnostic_button):
		var diag_text: String = tr("Render Diagnostics")
		render_diagnostic_button.text = diag_text
		render_diagnostic_button.tooltip_text = diag_text
	if is_instance_valid(hide_ui_button):
		var hide_text: String = tr("Hide UI")
		hide_ui_button.text = hide_text
		hide_ui_button.tooltip_text = hide_text
	refresh_panel_layout()


## Updates DebugOverlay-owned toggle button texts and tooltips for the active locale.
func _refresh_button_labels() -> void:
	if is_instance_valid(noclip_button):
		var noclip_text: String = tr("Noclip ON") if is_noclip else tr("Noclip OFF")
		noclip_button.text = noclip_text
		noclip_button.tooltip_text = noclip_text
	if is_instance_valid(fullbright_button):
		var fb_text: String = tr("Fullbright ON") if is_fullbright else tr("Fullbright OFF")
		fullbright_button.text = fb_text
		fullbright_button.tooltip_text = fb_text
	if is_instance_valid(wireframe_button):
		var wf_text: String = tr("Wireframe ON") if is_wireframe else tr("Wireframe OFF")
		wireframe_button.text = wf_text
		wireframe_button.tooltip_text = wf_text
	if is_instance_valid(wireframe_overlay_button):
		var wfo_text: String = (
			tr("Wireframe Overlay ON") if is_wireframe_overlay else tr("Wireframe Overlay OFF")
		)
		wireframe_overlay_button.text = wfo_text
		wireframe_overlay_button.tooltip_text = wfo_text
	if is_instance_valid(collision_button):
		var col_text: String = tr("Collisions ON") if is_collision_visible else tr("Collisions OFF")
		collision_button.text = col_text
		collision_button.tooltip_text = col_text
	if is_noclip and is_instance_valid(noclip_label_message):
		noclip_label_message.text = tr("Noclip ON: %.1fx speed") % _noclip_speed
	refresh_panel_layout()


## Expands [member debug_panel] horizontally to fit the longest localized toggle button
## without clipping while staying within a viewport-safe maximum width.
func refresh_panel_layout() -> void:
	if not is_instance_valid(debug_panel):
		return
	var viewport_width: float = 1280.0
	var vp: Viewport = get_viewport()
	if is_instance_valid(vp):
		var visible_w: float = vp.get_visible_rect().size.x
		if visible_w > 0.0:
			viewport_width = visible_w
	var max_panel_width: float = maxf(
		DEBUG_PANEL_MIN_WIDTH, viewport_width - DEBUG_PANEL_VIEWPORT_MARGIN
	)

	var panel_style: StyleBox = debug_panel.get_theme_stylebox(&"panel")
	var panel_pad_x: float = panel_style.get_minimum_size().x if panel_style != null else 20.0

	var buttons: Array[Button] = [
		fullbright_button,
		wireframe_button,
		wireframe_overlay_button,
		noclip_button,
		metrics_button,
		collision_button,
		hide_ui_button,
		render_diagnostic_button,
	]
	var max_button_width: float = 0.0
	for btn: Button in buttons:
		if not is_instance_valid(btn):
			continue
		var font: Font = btn.get_theme_font(&"font")
		var font_size: int = btn.get_theme_font_size(&"font_size")
		var btn_style: StyleBox = btn.get_theme_stylebox(&"normal")
		var btn_pad_x: float = btn_style.get_minimum_size().x if btn_style != null else 16.0
		var text_width: float = 0.0
		if font != null:
			text_width = font.get_string_size(btn.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var needed_w: float = ceilf(text_width + btn_pad_x + DEBUG_BUTTON_EXTRA_PADDING)
		max_button_width = maxf(max_button_width, needed_w)

	var target_width: float = clampf(
		max_button_width + panel_pad_x, DEBUG_PANEL_MIN_WIDTH, max_panel_width
	)
	debug_panel.custom_minimum_size.x = target_width
	debug_panel.offset_right = debug_panel.offset_left + target_width
	debug_panel.reset_size()


## Refreshes debug panel layout after global font scaling updates.
func _on_font_scale_changed(_scale_factor: float) -> void:
	refresh_panel_layout()


## Connects debug button callbacks and listens for event bus state changes.
func _connect_signals() -> void:
	print("DebugOverlay: Connecting button and debug bus signals.")
	if not noclip_button.pressed.is_connected(_on_noclip_button_pressed):
		noclip_button.pressed.connect(_on_noclip_button_pressed)
	if not metrics_button.pressed.is_connected(_on_metrics_button_pressed):
		metrics_button.pressed.connect(_on_metrics_button_pressed)
	if not fullbright_button.pressed.is_connected(_on_fullbright_button_pressed):
		fullbright_button.pressed.connect(_on_fullbright_button_pressed)
	if not wireframe_button.pressed.is_connected(_on_wireframe_button_pressed):
		wireframe_button.pressed.connect(_on_wireframe_button_pressed)
	if not wireframe_overlay_button.pressed.is_connected(_on_wireframe_overlay_button_pressed):
		wireframe_overlay_button.pressed.connect(_on_wireframe_overlay_button_pressed)
	if not collision_button.pressed.is_connected(_on_collision_button_pressed):
		collision_button.pressed.connect(_on_collision_button_pressed)
	if not hide_ui_button.pressed.is_connected(_on_hide_ui_button_pressed):
		hide_ui_button.pressed.connect(_on_hide_ui_button_pressed)

	if (
		render_diagnostic_button
		and not render_diagnostic_button.pressed.is_connected(_on_render_diagnostic_button_pressed)
	):
		render_diagnostic_button.pressed.connect(_on_render_diagnostic_button_pressed)

	if not Events.noclip_toggled.is_connected(_on_noclip_toggled):
		Events.noclip_toggled.connect(_on_noclip_toggled)
	if not Events.noclip_speed_changed.is_connected(_on_noclip_speed_changed):
		Events.noclip_speed_changed.connect(_on_noclip_speed_changed)
	if not Events.debug_menu_toggled.is_connected(_on_debug_menu_toggled):
		Events.debug_menu_toggled.connect(_on_debug_menu_toggled)
	if not Events.console_toggled.is_connected(_on_console_toggled):
		Events.console_toggled.connect(_on_console_toggled)
	if not Events.font_scale_changed.is_connected(_on_font_scale_changed):
		Events.font_scale_changed.connect(_on_font_scale_changed)
	if (
		is_instance_valid(debug_panel)
		and not debug_panel.theme_changed.is_connected(refresh_panel_layout)
	):
		debug_panel.theme_changed.connect(refresh_panel_layout)


## Emits global noclip button toggle event.
func _on_noclip_button_pressed() -> void:
	print("DebugOverlay: Noclip button pressed.")
	Events.noclip_ui_button_pressed.emit()


## Toggles on-screen noclip badge text when fly mode changes.
## [param is_flying] True if noclip is actively engaged.
func _on_noclip_toggled(is_flying: bool) -> void:
	print("DebugOverlay: Noclip state changed -> ", is_flying)
	is_noclip = is_flying
	if is_flying:
		noclip_message_container.show()
		var noclip_on: String = tr("Noclip ON")
		noclip_button.text = noclip_on
		noclip_button.tooltip_text = noclip_on
	else:
		noclip_message_container.hide()
		var noclip_off: String = tr("Noclip OFF")
		noclip_button.text = noclip_off
		noclip_button.tooltip_text = noclip_off
	refresh_panel_layout()


## Updates the noclip indicator badge label to display current speed scalar.
## [param speed] The updated flight velocity multiplier.
func _on_noclip_speed_changed(speed: float) -> void:
	_noclip_speed = speed
	noclip_label_message.text = tr("Noclip ON: %.1fx speed") % speed


## Toggles fullbright unshaded rendering mode across the scene.
func _on_fullbright_button_pressed() -> void:
	is_fullbright = !is_fullbright
	print("DebugOverlay: Fullbright toggled -> ", is_fullbright)
	var fb_text: String = tr("Fullbright ON") if is_fullbright else tr("Fullbright OFF")
	fullbright_button.text = fb_text
	fullbright_button.tooltip_text = fb_text
	refresh_panel_layout()
	Events.fullbright_toggled.emit(is_fullbright)


## Toggles world wireframe debug view mode.
func _on_wireframe_button_pressed() -> void:
	is_wireframe = !is_wireframe
	print("DebugOverlay: Wireframe toggled -> ", is_wireframe)
	var wf_text: String = tr("Wireframe ON") if is_wireframe else tr("Wireframe OFF")
	wireframe_button.text = wf_text
	wireframe_button.tooltip_text = wf_text
	refresh_panel_layout()
	Events.wireframe_toggled.emit(is_wireframe)


## Toggles the green wireframe material overlay across all scene geometry.
func _on_wireframe_overlay_button_pressed() -> void:
	is_wireframe_overlay = !is_wireframe_overlay
	print("DebugOverlay: Wireframe overlay toggled -> ", is_wireframe_overlay)
	var wfo_text: String = (
		tr("Wireframe Overlay ON") if is_wireframe_overlay else tr("Wireframe Overlay OFF")
	)
	wireframe_overlay_button.text = wfo_text
	wireframe_overlay_button.tooltip_text = wfo_text
	refresh_panel_layout()
	Events.wireframe_overlay_toggled.emit(is_wireframe_overlay)

	var root_node: Node = get_tree().current_scene
	if root_node:
		_apply_wireframe_to_node(root_node, is_wireframe_overlay)
	if not is_wireframe_overlay:
		_cached_overlays.clear()


## Recursively applies or restores the green wireframe shader overlay on mesh nodes.
## [param node] Target [Node] branch to process.
## [param is_overlay] True to assign [member green_wireframe_material], false to restore.
func _apply_wireframe_to_node(node: Node, is_overlay: bool) -> void:
	if node is MeshInstance3D or node is CSGShape3D:
		var geom: GeometryInstance3D = node as GeometryInstance3D
		var nid: int = node.get_instance_id()
		if is_overlay:
			if not _cached_overlays.has(nid):
				_cached_overlays[nid] = geom.material_overlay
			geom.material_overlay = green_wireframe_material
		else:
			var prev_raw: Variant = _cached_overlays.get(nid, null)
			var prev_mat: Material = prev_raw as Material if prev_raw is Material else null
			geom.material_overlay = prev_mat
			_cached_overlays.erase(nid)

	for child: Node in node.get_children():
		_apply_wireframe_to_node(child, is_overlay)


## Handles runtime physics collision shape rendering toggle.
func _on_collision_button_pressed() -> void:
	is_collision_visible = !is_collision_visible
	print("DebugOverlay: Collision visibility toggled -> ", is_collision_visible)
	get_tree().debug_collisions_hint = is_collision_visible
	var col_text: String = tr("Collisions ON") if is_collision_visible else tr("Collisions OFF")
	collision_button.text = col_text
	collision_button.tooltip_text = col_text
	refresh_panel_layout()

	var root_node: Node = get_tree().current_scene
	if root_node:
		_force_collision_redraw(root_node, is_collision_visible)


## Forces collision visualizers to refresh their debug shape representations.
## [param node] Target [Node] branch to process.
## [param show_collisions] Target visibility state for debug collisions.
func _force_collision_redraw(node: Node, show_collisions: bool) -> void:
	if node is CollisionShape3D:
		var col_shape: CollisionShape3D = node
		if col_shape.shape:
			var temp_shape: Shape3D = col_shape.shape
			col_shape.shape = null
			col_shape.shape = temp_shape
		col_shape.visible = show_collisions
	elif node is ShapeCast3D:
		var shape_cast: ShapeCast3D = node
		if shape_cast.shape:
			var temp_shape: Shape3D = shape_cast.shape
			shape_cast.shape = null
			shape_cast.shape = temp_shape
		shape_cast.visible = show_collisions
	elif node is RayCast3D:
		var ray_cast: RayCast3D = node
		var temp_target: Vector3 = ray_cast.target_position
		ray_cast.target_position = Vector3.ZERO
		ray_cast.target_position = temp_target
		ray_cast.visible = show_collisions

	for child: Node in node.get_children():
		_force_collision_redraw(child, show_collisions)


## Handles hide UI button press by emitting the visibility event.
func _on_hide_ui_button_pressed() -> void:
	print("DebugOverlay: Hide UI button pressed.")
	hide_ui_button.release_focus()
	Events.ui_visibility_toggle_requested.emit()


## Toggles metrics profiling panel visibility.
func _on_metrics_button_pressed() -> void:
	print("DebugOverlay: Metrics button pressed.")
	Events.metrics_panel_toggle_requested.emit()


## Toggles diagnostics panel visibility.
func _on_render_diagnostic_button_pressed() -> void:
	print("DebugOverlay: Diagnostics button pressed.")
	Events.render_diagnostics_toggle_requested.emit()


## Synchronizes debug drawer visibility state from global events in debug builds.
## [param is_open] Target visibility state for the debug menu.
func _on_debug_menu_toggled(is_open: bool) -> void:
	if not OS.is_debug_build():
		return
	if is_instance_valid(debug_panel) and debug_panel.visible != is_open:
		print("DebugOverlay: Syncing debug panel visibility -> ", is_open)
		debug_panel.visible = is_open
		if is_open:
			refresh_panel_layout()


## Synchronizes debug drawer panel visibility when console visibility changes.
## [param is_open] Target visibility state of the developer console.
func _on_console_toggled(is_open: bool) -> void:
	if not OS.is_debug_build():
		return
	if is_instance_valid(debug_panel):
		print("DebugOverlay: Syncing debug panel with console state -> ", is_open)
		debug_panel.visible = is_open
		if is_open:
			refresh_panel_layout()
