## Reusable load-error recovery overlay shared by SceneTransition and LoadingScreen.
class_name SceneLoadRecoveryOverlay
extends Control

## Emitted when the player activates the Retry button.
signal retry_requested

## Emitted when the player activates the Return to Main Menu button.
signal return_to_menu_requested

## Default dark semi-transparent backdrop color used when backdrop rendering is enabled.
const BACKDROP_COLOR: Color = Color(0.05, 0.05, 0.07, 0.85)

## Minimum size applied to the centered recovery modal panel.
const PANEL_MIN_SIZE: Vector2 = Vector2(460.0, 0.0)

## Uniform inner padding (in pixels) around the recovery modal contents.
const PANEL_MARGIN: int = 24

## Vertical separation (in pixels) between title, message, and button row.
const CONTENT_SEPARATION: int = 16

## Horizontal separation (in pixels) between Retry and Return to Main Menu buttons.
const BUTTON_ROW_SEPARATION: int = 12

## Optional full-rect backdrop ColorRect (null when backdrop is disabled).
var backdrop_rect: ColorRect = null

## Centered title label inside the recovery modal.
var title_label: Label = null

## Word-wrapped message label inside the recovery modal.
var message_label: Label = null

## Retry action button inside the recovery modal.
var retry_button: Button = null

## Return to Main Menu action button inside the recovery modal.
var return_to_menu_button: Button = null

## Canonical translation key for the modal title.
var _title_key: String = "Unable to Load Scene"

## Canonical translation key (or fallback message text) for the modal body.
var _message_key: String = ""

## Optional custom translator Callable(message_key: String) -> String for the modal body.
var _message_translator: Callable = Callable()

## Tracks whether this overlay currently owns an active [UIFocusManager] menu layer.
var _focus_layer_active: bool = false


## Builds the recovery overlay hierarchy with configurable node names, title key, and backdrop.
func _init(
	p_title_key: String = "Unable to Load Scene",
	p_show_backdrop: bool = true,
	p_overlay_name: String = "ErrorRecoveryOverlay",
	p_title_node_name: String = "ErrorTitleLabel",
	p_message_node_name: String = "ErrorMessageLabel"
) -> void:
	_title_key = p_title_key
	name = p_overlay_name
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false

	if p_show_backdrop:
		var backdrop: ColorRect = ColorRect.new()
		backdrop.name = "Backdrop"
		backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		backdrop.color = BACKDROP_COLOR
		backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(backdrop)
		backdrop_rect = backdrop

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = PANEL_MIN_SIZE
	center.add_child(panel)

	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", PANEL_MARGIN)
	margin.add_theme_constant_override("margin_top", PANEL_MARGIN)
	margin.add_theme_constant_override("margin_right", PANEL_MARGIN)
	margin.add_theme_constant_override("margin_bottom", PANEL_MARGIN)
	panel.add_child(margin)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", CONTENT_SEPARATION)
	margin.add_child(vbox)

	title_label = Label.new()
	title_label.name = p_title_node_name
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title_label)

	message_label = Label.new()
	message_label.name = p_message_node_name
	message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(message_label)

	var buttons_row: HBoxContainer = HBoxContainer.new()
	buttons_row.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons_row.add_theme_constant_override("separation", BUTTON_ROW_SEPARATION)
	vbox.add_child(buttons_row)

	retry_button = Button.new()
	retry_button.name = "RetryButton"
	retry_button.focus_mode = Control.FOCUS_ALL
	retry_button.pressed.connect(_on_retry_button_pressed)
	buttons_row.add_child(retry_button)

	return_to_menu_button = Button.new()
	return_to_menu_button.name = "ReturnToMenuButton"
	return_to_menu_button.focus_mode = Control.FOCUS_ALL
	return_to_menu_button.pressed.connect(_on_return_to_menu_button_pressed)
	buttons_row.add_child(return_to_menu_button)

	refresh_translations()


## Wires focus neighbors on tree entry, refreshes strings on locale changes,
## and unregisters any active focus layer on tree exit.
func _notification(what: int) -> void:
	if what == NOTIFICATION_ENTER_TREE:
		_wire_focus_neighbors()
	elif what == NOTIFICATION_EXIT_TREE:
		if _focus_layer_active:
			_focus_layer_active = false
			if is_instance_valid(UIFocusManager):
				UIFocusManager.pop_menu_layer(self, false)
	elif what == NOTIFICATION_TRANSLATION_CHANGED:
		refresh_translations()


## Displays the recovery overlay with [param message_key] and focuses the Retry button.
func present(message_key: String, translator: Callable = Callable()) -> void:
	_message_key = message_key
	_message_translator = translator
	refresh_translations()
	if is_inside_tree():
		_wire_focus_neighbors()
	visible = true
	if is_instance_valid(UIFocusManager):
		if not _focus_layer_active:
			UIFocusManager.push_menu_layer(self, retry_button)
			_focus_layer_active = true
		elif is_instance_valid(retry_button) and UIFocusManager.is_control_focusable(retry_button):
			retry_button.grab_focus()
	elif is_instance_valid(retry_button):
		retry_button.grab_focus()


## Hides the recovery overlay and pops its [UIFocusManager] menu layer when active.
func dismiss(restore_focus: bool = true) -> void:
	visible = false
	if _focus_layer_active:
		_focus_layer_active = false
		if is_instance_valid(UIFocusManager):
			UIFocusManager.pop_menu_layer(self, restore_focus)


## Updates the stored message key and optional translator, then refreshes displayed strings.
func set_message_key(message_key: String, translator: Callable = Callable()) -> void:
	_message_key = message_key
	if translator.is_valid():
		_message_translator = translator
	refresh_translations()


## Re-translates the title, message, Retry, and Return to Main Menu controls for the active locale.
func refresh_translations() -> void:
	if is_instance_valid(title_label):
		title_label.text = tr(_title_key)
	if is_instance_valid(message_label):
		message_label.text = _resolve_message_text()
	if is_instance_valid(retry_button):
		retry_button.text = tr("Retry")
	if is_instance_valid(return_to_menu_button):
		return_to_menu_button.text = tr("Return to Main Menu")


## Resolves the localized body text using the optional translator callable or direct tr().
func _resolve_message_text() -> String:
	if _message_key.is_empty():
		return ""
	if _message_translator.is_valid():
		var translated: Variant = _message_translator.call(_message_key)
		if translated is String:
			return translated as String
		return str(translated)
	return tr(_message_key)


## Wires bidirectional horizontal and tab focus navigation between the two action buttons.
func _wire_focus_neighbors() -> void:
	if not is_instance_valid(retry_button) or not is_instance_valid(return_to_menu_button):
		return
	var to_menu: NodePath = retry_button.get_path_to(return_to_menu_button)
	var to_retry: NodePath = return_to_menu_button.get_path_to(retry_button)
	retry_button.focus_neighbor_left = to_menu
	retry_button.focus_neighbor_right = to_menu
	retry_button.focus_next = to_menu
	retry_button.focus_previous = to_menu
	return_to_menu_button.focus_neighbor_left = to_retry
	return_to_menu_button.focus_neighbor_right = to_retry
	return_to_menu_button.focus_next = to_retry
	return_to_menu_button.focus_previous = to_retry


## Forwards Retry button presses to [signal retry_requested].
func _on_retry_button_pressed() -> void:
	retry_requested.emit()


## Forwards Return to Main Menu button presses to [signal return_to_menu_requested].
func _on_return_to_menu_button_pressed() -> void:
	return_to_menu_requested.emit()
