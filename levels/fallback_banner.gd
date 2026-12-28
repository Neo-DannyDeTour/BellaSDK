## Displays a compact status banner in fallback mode linking to the full asset archive.
class_name FallbackStarterBanner
extends CanvasLayer

## URL to the optional full project asset archive on Google Drive.
const FULL_ASSETS_URL: String = AssetAvailability.FULL_ASSETS_URL

## CanvasLayer order placed above gameplay HUD and below MainMenu (layer 100).
const BANNER_LAYER: int = 10

## Keyboard key that toggles banner dismissal while unpaused.
@export var dismiss_key: Key = KEY_H:
	set(value):
		dismiss_key = value
		if _controls_label != null:
			refresh_controls_hint()

## Action label shown next to the ui_cancel binding (e.g. "Pause" or "Cursor").
@export var cancel_action_label: String = "Pause":
	set(value):
		cancel_action_label = value
		if _controls_label != null:
			refresh_controls_hint()

## Optional hint shown while action buttons are hidden (e.g. directing creators to the pause menu).
@export var pause_download_hint: String = "":
	set(value):
		pause_download_hint = value
		if _hint_label != null:
			_hint_label.text = pause_download_hint
			update_actions_visibility(Input.mouse_mode)

var _dismissed: bool = false
var _was_paused: bool = false
var _banner_margin: MarginContainer = null
var _controls_label: Label = null
var _hint_label: Label = null
var _actions_row: HBoxContainer = null


## Builds the lightweight HUD banner with dynamic controls hints and optional archive link.
func _ready() -> void:
	layer = BANNER_LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS

	var margin: MarginContainer = MarginContainer.new()
	margin.name = "BannerMargin"
	margin.anchor_left = 0.0
	margin.anchor_top = 0.0
	margin.anchor_right = 0.0
	margin.anchor_bottom = 0.0
	margin.offset_left = 16.0
	margin.offset_top = 16.0
	margin.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(margin)
	_banner_margin = margin

	var panel: PanelContainer = PanelContainer.new()
	panel.name = "BannerPanel"
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.1, 0.14, 0.84)
	style.border_color = Color(0.35, 0.55, 0.85, 0.8)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(10)
	panel.add_theme_stylebox_override(&"panel", style)
	margin.add_child(panel)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override(&"separation", 4)
	panel.add_child(vbox)

	var title_label: Label = Label.new()
	title_label.name = "TitleLabel"
	title_label.text = "BellaSDK Starter Greybox (Full Asset Pack Not Installed)"
	vbox.add_child(title_label)

	var controls_label: Label = Label.new()
	controls_label.name = "ControlsLabel"
	vbox.add_child(controls_label)
	_controls_label = controls_label

	var hint_label: Label = Label.new()
	hint_label.name = "PauseDownloadHintLabel"
	hint_label.text = pause_download_hint
	hint_label.visible = false
	vbox.add_child(hint_label)
	_hint_label = hint_label

	var actions_row: HBoxContainer = HBoxContainer.new()
	actions_row.name = "ActionsRow"
	actions_row.add_theme_constant_override(&"separation", 12)
	vbox.add_child(actions_row)
	_actions_row = actions_row

	var link_button: LinkButton = LinkButton.new()
	link_button.text = "Download Optional Full Asset Pack (>4GB)"
	link_button.uri = FULL_ASSETS_URL
	actions_row.add_child(link_button)

	var dismiss_button: Button = Button.new()
	dismiss_button.text = "Hide"
	dismiss_button.pressed.connect(_on_dismiss_pressed)
	actions_row.add_child(dismiss_button)

	_connect_input_helper()
	_was_paused = _is_tree_paused()
	refresh_controls_hint()
	_sync_banner_visibility()
	update_actions_visibility(Input.mouse_mode)


## Disconnects active device notifications when leaving the scene tree.
func _exit_tree() -> void:
	_disconnect_input_helper()


## Keeps banner visibility synced with pause state and gates action buttons on cursor visibility.
func _process(_delta: float) -> void:
	var is_paused: bool = _is_tree_paused()
	if _was_paused and not is_paused:
		refresh_controls_hint()
	_was_paused = is_paused
	_sync_banner_visibility()
	update_actions_visibility(Input.mouse_mode)


## Toggles banner dismissal on [member dismiss_key] while gameplay is unpaused.
func _unhandled_input(event: InputEvent) -> void:
	if dismiss_key == KEY_NONE or _is_tree_paused():
		return
	if not (event is InputEventKey):
		return
	var key_event: InputEventKey = event as InputEventKey
	if not key_event.pressed or key_event.echo:
		return
	if key_event.ctrl_pressed or key_event.alt_pressed or key_event.meta_pressed:
		return
	if key_event.keycode == dismiss_key or key_event.physical_keycode == dismiss_key:
		_dismissed = not _dismissed
		_sync_banner_visibility()
		var viewport: Viewport = get_viewport()
		if viewport != null:
			viewport.set_input_as_handled()


## Refreshes the control hint text from [InputHelper] or default fallback labels.
func refresh_controls_hint() -> void:
	if _controls_label == null:
		return
	_controls_label.text = build_controls_hint(_get_input_helper())


## Builds the formatted control hint string using [param helper] or safe default labels.
func build_controls_hint(helper: Object = null) -> String:
	var fwd: String = _resolve_action_label(helper, &"forward", "W")
	var left: String = _resolve_action_label(helper, &"left", "A")
	var back: String = _resolve_action_label(helper, &"backward", "S")
	var right: String = _resolve_action_label(helper, &"right", "D")
	var move_hint: String = _format_movement_hint(fwd, left, back, right)
	var jump_hint: String = _resolve_action_label(helper, &"jump", "Space")
	var sprint_hint: String = _resolve_action_label(helper, &"sprint", "Shift")
	var crouch_hint: String = _resolve_action_label(helper, &"crouch", "Ctrl")
	var cancel_key: String = _resolve_action_label(helper, &"ui_cancel", "Esc")
	var cancel_name: String = cancel_action_label.strip_edges()
	if cancel_name.is_empty():
		cancel_name = "Pause"

	var segments: PackedStringArray = PackedStringArray(
		[
			"Move: %s" % move_hint,
			"Jump: %s" % jump_hint,
			"Sprint: %s" % sprint_hint,
			"Crouch: %s" % crouch_hint,
			"Look: Mouse",
			"%s: %s" % [cancel_name, cancel_key],
		]
	)
	if dismiss_key != KEY_NONE:
		var dismiss_name: String = OS.get_keycode_string(dismiss_key).strip_edges()
		if not dismiss_name.is_empty():
			segments.append("Hide: %s" % dismiss_name)
	return " | ".join(segments)


## Shows interactive banner buttons only when the mouse cursor is visible.
func update_actions_visibility(mouse_mode: Input.MouseMode = Input.mouse_mode) -> void:
	var cursor_visible: bool = mouse_mode == Input.MOUSE_MODE_VISIBLE
	if _actions_row != null:
		_actions_row.visible = cursor_visible
	if _hint_label != null:
		_hint_label.visible = (
			(not cursor_visible) and (not pause_download_hint.strip_edges().is_empty())
		)


## Returns whether the user has dismissed the banner.
func is_dismissed() -> bool:
	return _dismissed


## Hides the status banner when the user clicks the Hide button.
func _on_dismiss_pressed() -> void:
	_dismissed = true
	_sync_banner_visibility()


func _on_active_device_changed(_device_type: int, _joypad_id: int) -> void:
	refresh_controls_hint()


func _sync_banner_visibility() -> void:
	if _banner_margin == null:
		return
	_banner_margin.visible = (not _dismissed) and (not _is_tree_paused())


func _is_tree_paused() -> bool:
	if not is_inside_tree():
		return false
	var tree: SceneTree = get_tree()
	return tree != null and tree.paused


func _get_input_helper() -> Node:
	if not is_inside_tree():
		return null
	return get_node_or_null("/root/InputHelper")


func _connect_input_helper() -> void:
	var helper: Node = _get_input_helper()
	if is_instance_valid(helper) and helper.has_signal(&"active_device_changed"):
		var device_signal: Signal = Signal(helper, &"active_device_changed")
		if not device_signal.is_connected(_on_active_device_changed):
			device_signal.connect(_on_active_device_changed)


func _disconnect_input_helper() -> void:
	var helper: Node = _get_input_helper()
	if is_instance_valid(helper) and helper.has_signal(&"active_device_changed"):
		var device_signal: Signal = Signal(helper, &"active_device_changed")
		if device_signal.is_connected(_on_active_device_changed):
			device_signal.disconnect(_on_active_device_changed)


static func _resolve_action_label(helper: Object, action: StringName, fallback: String) -> String:
	if is_instance_valid(helper) and helper.has_method(&"get_action_key_label"):
		var raw_label: String = str(helper.call(&"get_action_key_label", action, fallback))
		var clean_label: String = raw_label.strip_edges()
		if not clean_label.is_empty():
			return clean_label
	return fallback


static func _format_movement_hint(fwd: String, left: String, back: String, right: String) -> String:
	if fwd.length() == 1 and left.length() == 1 and back.length() == 1 and right.length() == 1:
		return fwd + left + back + right
	if fwd == left and left == back and back == right:
		return fwd
	return "/".join(PackedStringArray([fwd, left, back, right]))
