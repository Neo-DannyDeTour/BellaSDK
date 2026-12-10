## Minimal overlay HUD for the Asset Zoo showcase level.
class_name AssetZooHud
extends CanvasLayer

## Emitted when the user selects a zone button to teleport.
signal teleport_requested(zone_name: String)

## Emitted when the user toggles fly / speed-boost mode.
signal fly_toggled(enabled: bool)

## Canvas layer order placing the zoo overlay above gameplay UI.
const HUD_LAYER: int = 10

## Default ordered zone names displayed in the teleport panel.
const ZONE_ORDER: Array[String] = [
	"Prefabs",
	"NPCs",
	"Enemies",
	"Props",
	"Interactables",
	"Weapons",
	"Raw Models",
]

## Tracks whether the zone teleport panel is currently open.
var _is_panel_open: bool = false

## Tracks whether fly / speed-boost mode is currently active.
var _is_fly_enabled: bool = false

## Total assets reported across ready zones before completion.
var _loaded_items: int = 0

## Number of zones that have reported ready.
var _loaded_zones: int = 0

## True once [AssetZooBuilder] signals build completion.
var _is_build_complete: bool = false

## Cached item counts keyed by zone name.
var _zone_counts: Dictionary[String, int] = {}

## Cached teleport [Button] instances keyed by zone name.
var _zone_buttons: Dictionary[String, Button] = {}

## Top-left status bar [Label] displaying loading progress and counts.
var _status_label: Label = null

## Top-left controls hint [Label] showing panel and fly hotkeys.
var _hint_label: Label = null

## Toggleable zone teleport and controls [PanelContainer].
var _panel: PanelContainer = null

## Vertical list container holding zone teleport buttons.
var _zone_list: VBoxContainer = null

## Toggle [Button] controlling fly / speed-boost mode.
var _fly_button: Button = null


## Initializes the HUD layout and disables per-frame processing.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	layer = HUD_LAYER
	_build_ui()
	_refresh_status_text()
	_refresh_hint_text()


## Releases external menu lock if the HUD exits the tree while open.
func _exit_tree() -> void:
	if _is_panel_open:
		_is_panel_open = false
		if is_instance_valid(Events):
			Events.debug_menu_toggled.emit(false)


## Handles Tab/F1 menu toggle, F2/V fly toggle, and Escape panel close.
func _unhandled_input(event: InputEvent) -> void:
	if not is_inside_tree() or get_tree().paused:
		return

	var key_event: InputEventKey = event as InputEventKey
	if not is_instance_valid(key_event) or not key_event.pressed or key_event.echo:
		return

	if key_event.keycode == KEY_TAB or key_event.keycode == KEY_F1:
		set_panel_open(not _is_panel_open)
		get_viewport().set_input_as_handled()
		return

	if key_event.keycode == KEY_F2 or key_event.keycode == KEY_V:
		_toggle_fly_and_emit(not _is_fly_enabled)
		get_viewport().set_input_as_handled()
		return

	if key_event.keycode == KEY_ESCAPE and _is_panel_open:
		set_panel_open(false)
		get_viewport().set_input_as_handled()


## Updates loading progress and enables the teleport button for [param zone_name].
func set_zone_ready(zone_name: String, item_count: int) -> void:
	var previous_count: int = _zone_counts.get(zone_name, -1)
	if previous_count < 0:
		_loaded_zones += 1
		_loaded_items += item_count
	else:
		_loaded_items += item_count - previous_count

	_zone_counts[zone_name] = item_count
	var btn: Button = _get_or_create_zone_button(zone_name)
	btn.text = "%s (%d)" % [zone_name, item_count]
	btn.disabled = item_count <= 0
	_refresh_status_text()


## Marks the showcase build as complete with [param total_items] loaded assets.
func set_build_completed(total_items: int) -> void:
	_is_build_complete = true
	_loaded_items = total_items
	_refresh_status_text()


## Synchronizes fly mode UI state without re-emitting [signal fly_toggled].
func set_fly_enabled(enabled: bool) -> void:
	_is_fly_enabled = enabled
	if is_instance_valid(_fly_button):
		_fly_button.set_pressed_no_signal(enabled)
		_fly_button.text = _format_fly_button_text(enabled)
	_refresh_hint_text()


## Opens or closes the teleport panel and updates mouse capture cleanly.
func set_panel_open(open: bool) -> void:
	if _is_panel_open == open:
		return
	_is_panel_open = open
	print("AssetZooHud: Teleport panel -> ", open)
	if is_instance_valid(_panel):
		_panel.visible = open
	if is_inside_tree():
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if open else Input.MOUSE_MODE_CAPTURED
	if is_instance_valid(Events):
		Events.debug_menu_toggled.emit(open)


## Returns true if the zone teleport panel is currently visible.
func is_panel_open() -> bool:
	return _is_panel_open


## Builds the minimal status bar and toggleable teleport panel controls.
func _build_ui() -> void:
	var root_margin: MarginContainer = MarginContainer.new()
	root_margin.name = "RootMargin"
	root_margin.set_anchors_preset(Control.PRESET_TOP_LEFT)
	root_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_margin.add_theme_constant_override("margin_left", 16)
	root_margin.add_theme_constant_override("margin_top", 16)
	add_child(root_margin)

	var layout_box: VBoxContainer = VBoxContainer.new()
	layout_box.name = "LayoutBox"
	layout_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout_box.add_theme_constant_override("separation", 10)
	root_margin.add_child(layout_box)

	var status_panel: PanelContainer = _create_styled_panel(Color(0.08, 0.09, 0.11, 0.78))
	status_panel.name = "StatusPanel"
	status_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout_box.add_child(status_panel)

	var status_box: VBoxContainer = VBoxContainer.new()
	status_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_box.add_theme_constant_override("separation", 2)
	status_panel.add_child(status_box)

	_status_label = Label.new()
	_status_label.name = "StatusLabel"
	_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_box.add_child(_status_label)

	_hint_label = Label.new()
	_hint_label.name = "HintLabel"
	_hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_label.modulate = Color(0.78, 0.84, 0.92, 0.9)
	status_box.add_child(_hint_label)

	_panel = _create_styled_panel(Color(0.08, 0.09, 0.12, 0.9))
	_panel.name = "TeleportPanel"
	_panel.visible = false
	_panel.custom_minimum_size = Vector2(250.0, 0.0)
	layout_box.add_child(_panel)

	var panel_box: VBoxContainer = VBoxContainer.new()
	panel_box.add_theme_constant_override("separation", 6)
	_panel.add_child(panel_box)

	var title_label: Label = Label.new()
	title_label.text = "Asset Zoo Zones"
	panel_box.add_child(title_label)

	var top_sep: HSeparator = HSeparator.new()
	panel_box.add_child(top_sep)

	_zone_list = VBoxContainer.new()
	_zone_list.name = "ZoneList"
	_zone_list.add_theme_constant_override("separation", 4)
	panel_box.add_child(_zone_list)

	for zone_name: String in ZONE_ORDER:
		_get_or_create_zone_button(zone_name)

	var bottom_sep: HSeparator = HSeparator.new()
	panel_box.add_child(bottom_sep)

	_fly_button = Button.new()
	_fly_button.name = "FlyToggleButton"
	_fly_button.toggle_mode = true
	_fly_button.text = _format_fly_button_text(false)
	_fly_button.toggled.connect(_on_fly_button_toggled)
	panel_box.add_child(_fly_button)

	var close_button: Button = Button.new()
	close_button.name = "CloseButton"
	close_button.text = "Close [Tab / F1]"
	close_button.pressed.connect(_on_close_pressed)
	panel_box.add_child(close_button)


## Creates a flat dark [PanelContainer] with subtle padding and border.
func _create_styled_panel(bg_color: Color) -> PanelContainer:
	var panel: PanelContainer = PanelContainer.new()
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = bg_color
	style.border_color = Color(0.35, 0.42, 0.52, 0.75)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 12.0
	style.content_margin_right = 12.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 8.0
	panel.add_theme_stylebox_override("panel", style)
	return panel


## Returns an existing zone [Button] or creates and registers a new one.
func _get_or_create_zone_button(zone_name: String) -> Button:
	if _zone_buttons.has(zone_name):
		return _zone_buttons[zone_name]

	var btn: Button = Button.new()
	btn.name = "ZoneBtn_%s" % zone_name.replace(" ", "_")
	btn.text = "%s (0)" % zone_name
	btn.disabled = true
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.pressed.connect(_on_zone_button_pressed.bind(zone_name))
	if is_instance_valid(_zone_list):
		_zone_list.add_child(btn)
	_zone_buttons[zone_name] = btn
	return btn


## Refreshes the top-left loading progress or completion summary text.
func _refresh_status_text() -> void:
	if not is_instance_valid(_status_label):
		return
	if _is_build_complete:
		_status_label.text = "Asset Zoo | Ready (%d assets)" % _loaded_items
	else:
		_status_label.text = (
			"Asset Zoo | Loading zones %d/%d (%d assets)..."
			% [_loaded_zones, ZONE_ORDER.size(), _loaded_items]
		)


## Refreshes the top-left hotkey hint line.
func _refresh_hint_text() -> void:
	if not is_instance_valid(_hint_label):
		return
	var fly_state: String = "ON" if _is_fly_enabled else "OFF"
	_hint_label.text = "[Tab/F1] Zones  |  [F2/V] Fly: %s  |  [Wheel] Fly Speed" % fly_state


## Formats label text for the fly toggle button.
func _format_fly_button_text(enabled: bool) -> String:
	var state_str: String = "ON" if enabled else "OFF"
	return "Fly / Speed Boost: %s [F2/V]" % state_str


## Updates fly state and broadcasts [signal fly_toggled].
func _toggle_fly_and_emit(enabled: bool) -> void:
	set_fly_enabled(enabled)
	print("AssetZooHud: Fly toggled -> ", enabled)
	fly_toggled.emit(enabled)


## Handles teleport button activation for [param zone_name].
func _on_zone_button_pressed(zone_name: String) -> void:
	print("AssetZooHud: Teleport requested -> ", zone_name)
	teleport_requested.emit(zone_name)
	set_panel_open(false)


## Handles fly button press in the teleport panel.
func _on_fly_button_toggled(toggled_on: bool) -> void:
	_toggle_fly_and_emit(toggled_on)


## Closes the teleport panel when the close button is clicked.
func _on_close_pressed() -> void:
	set_panel_open(false)
