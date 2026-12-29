## A UI component representing a single save file slot.
##
## [SaveSlot] handles loading the WebP thumbnail, displaying metadata,
## and emitting signals when the user interacts with its load, save, or delete buttons.
class_name SaveSlot
extends Control

## Emitted when the primary action (Load or Overwrite) is pressed.
## [param base_path] The absolute file path to the save without the extension.
signal action_pressed(base_path: String)

## Emitted when the user changes the custom name or toggles the favorite status.
## [param save_id] The unique string ID of the save file.
## [param new_name] The updated string name input by the user.
## [param is_favorite] The updated favorite boolean status.
signal meta_updated(save_id: String, new_name: String, is_favorite: bool)

## Emitted when the delete button is pressed.
## [param save_id] The unique string ID of the save file.
## [param base_path] The absolute file path to the save without the extension.
signal delete_pressed(save_id: String, base_path: String)

## Displays the captured `.webp` screenshot of the save.
@onready var thumbnail: TextureRect = %Thumbnail
## Badge label displayed when this slot represents a rolling autosave.
@onready var autosave_label: Label = get_node_or_null("%AutosaveBadge") as Label
## Allows the user to rename the save file inline.
@onready var name_input: LineEdit = %NameInput
## Displays the system time when the save was created.
@onready var date_label: Label = %DateLabel
## Toggles the favorite status of the save file.
@onready var fav_button: Button = %FavButton
## The main context-sensitive button (reads "Load" or "Overwrite").
@onready var action_button: Button = %ActionButton
## Triggers the deletion prompt for the save file.
@onready var delete_button: Button = %DeleteButton

## A visual border shown when the save is marked as a favorite.
@onready var highlight_border: Control = %HighlightBorder

## The raw system file path to the `.dat` file, without the extension.
var _base_path: String = ""
## The extracted unique identifier for this save.
var _save_id: String = ""
## Tracks whether this slot is in save (Overwrite) or load (Load) mode.
var _is_saving: bool = false
## Tracks whether this slot is currently marked as favorite.
var _is_favorite: bool = false
## Tracks whether this slot represents a rolling autosave entry.
var _is_autosave: bool = false
## Tracks whether the slot displays the default localized unknown save name.
var _uses_default_name: bool = false
## Tracks whether the slot displays the default localized unknown date.
var _uses_default_date: bool = false
## Monotonic per-slot token invalidating stale async thumbnail callbacks after reuse or teardown.
var _thumbnail_request_token: int = 0


## Refreshes localized slot labels when the active language changes.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_refresh_localized_texts()


## Called when the node enters the scene tree. Connects UI signals.
func _ready() -> void:
	action_button.pressed.connect(_on_action_button_pressed)
	name_input.text_submitted.connect(_on_name_submitted)
	name_input.focus_exited.connect(_on_name_focus_exited)
	name_input.gui_input.connect(_on_name_gui_input)
	fav_button.toggled.connect(_on_fav_toggled)
	delete_button.pressed.connect(_on_delete_button_pressed)


## Initializes the slot with metadata dictionary from the [SaveManager].
## [param data] The parsed metadata JSON.
## [param is_saving] Determines if the action button says 'Load' or 'Overwrite'.
func setup(data: Dictionary, is_saving: bool) -> void:
	_base_path = str(data.get("base_path", ""))
	_save_id = str(data.get("id", ""))
	_is_saving = is_saving
	_is_autosave = SaveManager.is_autosave_entry(data)

	if is_instance_valid(autosave_label):
		autosave_label.visible = _is_autosave
		autosave_label.text = tr("Autosave")

	_uses_default_name = not data.has("name") or str(data.get("name", "")).is_empty()
	_uses_default_date = not data.has("timestamp") or str(data.get("timestamp", "")).is_empty()
	name_input.text = tr("Unknown Save") if _uses_default_name else str(data.get("name", ""))
	date_label.text = tr("Unknown Date") if _uses_default_date else str(data.get("timestamp", ""))

	var raw_fav: Variant = data.get("is_favorite", false)
	var is_fav: bool = raw_fav == true
	_is_favorite = is_fav
	fav_button.set_pressed_no_signal(is_fav)

	_update_visuals(is_fav)
	_refresh_action_button_text()
	_load_thumbnail_async()


## Updates the save/load mode of this slot without reloading its thumbnail.
func set_saving_mode(is_saving: bool) -> void:
	_is_saving = is_saving
	_refresh_action_button_text()


## Returns the unique save identifier bound to this slot.
func get_save_id() -> String:
	return _save_id


## Invalidates any pending thumbnail callback when leaving the scene tree.
func _exit_tree() -> void:
	_thumbnail_request_token += 1


## Resolves the save thumbnail from cache or schedules an off-thread WebP decode.
func _load_thumbnail_async() -> void:
	_thumbnail_request_token += 1
	var token: int = _thumbnail_request_token

	if not is_instance_valid(thumbnail):
		return

	var img_path: String = _base_path + ".webp"
	if _base_path.is_empty() or not FileAccess.file_exists(img_path):
		thumbnail.texture = null
		return

	if is_instance_valid(SaveManager):
		var cached_tex: ImageTexture = SaveManager.get_cached_thumbnail(img_path)
		if cached_tex != null:
			thumbnail.texture = cached_tex
			return
		thumbnail.texture = null
		SaveManager.request_thumbnail_async(img_path, _on_thumbnail_loaded.bind(token, img_path))
		return

	thumbnail.texture = null


## Applies an asynchronously decoded thumbnail texture when this slot and token are still current.
func _on_thumbnail_loaded(texture: ImageTexture, token: int, img_path: String) -> void:
	if not is_instance_valid(self) or not is_instance_valid(thumbnail):
		return
	if token != _thumbnail_request_token:
		return
	if img_path != _base_path + ".webp":
		return
	thumbnail.texture = texture


## Returns true if this slot represents a rolling autosave entry.
func is_autosave_slot() -> bool:
	return _is_autosave


## Updates localized action, favorite, and fallback texts for the current locale.
func _refresh_localized_texts() -> void:
	if is_instance_valid(autosave_label):
		autosave_label.text = tr("Autosave")
	if _uses_default_name and is_instance_valid(name_input):
		name_input.text = tr("Unknown Save")
	if _uses_default_date and is_instance_valid(date_label):
		date_label.text = tr("Unknown Date")
	_update_visuals(_is_favorite)
	_refresh_action_button_text()


## Updates the primary action button text and enabled state for the current save/load mode.
func _refresh_action_button_text() -> void:
	if not is_instance_valid(action_button):
		return
	if _is_saving:
		action_button.text = tr("Overwrite")
		action_button.disabled = _is_autosave
		action_button.tooltip_text = (
			tr("Autosave slots cannot be overwritten manually.")
			if _is_autosave
			else tr("Overwrite")
		)
	else:
		action_button.disabled = false
		action_button.text = tr("Load")
		action_button.tooltip_text = tr("Load")


## Returns the preferred non-text control to focus on this slot.
## Prefers [member action_button] when enabled, falling back to [member fav_button]
## or [member delete_button] when Overwrite is disabled on autosave slots.
func get_primary_focus_control() -> Control:
	var candidates: Array[Control] = [action_button, fav_button, delete_button]
	for ctrl: Control in candidates:
		if not is_instance_valid(ctrl) or not ctrl.is_inside_tree():
			continue
		if is_instance_valid(UIFocusManager):
			if UIFocusManager.is_control_focusable(ctrl):
				return ctrl
		elif ctrl.is_visible_in_tree() and ctrl.focus_mode != Control.FOCUS_NONE:
			if ctrl is BaseButton and (ctrl as BaseButton).disabled:
				continue
			return ctrl
	return null


## Transfers focus to this slot's primary non-text control and returns true if focus was granted.
func focus_primary_control() -> bool:
	var target: Control = get_primary_focus_control()
	if is_instance_valid(target):
		target.grab_focus()
		return true
	return false


## Emits the primary action signal unless manual overwrite is blocked on an autosave slot.
func _on_action_button_pressed() -> void:
	if _is_saving and _is_autosave:
		return
	action_pressed.emit(_base_path)


## Triggers a metadata update and moves focus to the slot's primary button on 'Enter'.
## [param _new_text] Unused text payload from LineEdit submission.
func _on_name_submitted(_new_text: String) -> void:
	_emit_meta_update(fav_button.button_pressed)
	focus_primary_control()


## Moves focus out of [member name_input] to the slot's primary button on Cancel or Gamepad B.
func _on_name_gui_input(event: InputEvent) -> void:
	if not is_instance_valid(name_input):
		return
	var is_escape: bool = false
	if event is InputEventKey:
		var key_event: InputEventKey = event as InputEventKey
		is_escape = (
			key_event.is_pressed()
			and not key_event.is_echo()
			and (key_event.keycode == KEY_ESCAPE or key_event.physical_keycode == KEY_ESCAPE)
		)
	var is_joy_b: bool = false
	if event is InputEventJoypadButton:
		var joy_btn: InputEventJoypadButton = event as InputEventJoypadButton
		is_joy_b = joy_btn.is_pressed() and joy_btn.button_index == JOY_BUTTON_B
	if event.is_action_pressed(&"ui_cancel") or is_escape or is_joy_b:
		if focus_primary_control():
			name_input.accept_event()


## Triggers a metadata update when the user clicks away from the line edit.
func _on_name_focus_exited() -> void:
	_emit_meta_update(fav_button.button_pressed)


## Triggers a metadata update and visual refresh when the favorite button is clicked.
## [param toggled_on] The new boolean state of the toggle button.
func _on_fav_toggled(toggled_on: bool) -> void:
	_update_visuals(toggled_on)
	_emit_meta_update(toggled_on)


## Internal helper to extract current name and emit the update signal with target state.
## [param target_favorite_state] Explicit boolean favorite state.
func _emit_meta_update(target_favorite_state: bool) -> void:
	var current_name: String = name_input.text.strip_edges()
	meta_updated.emit(_save_id, current_name, target_favorite_state)


## Emits the deletion signal containing the ID and file path.
func _on_delete_button_pressed() -> void:
	delete_pressed.emit(_save_id, _base_path)


## Intercepts raw GUI input to detect double-click events on the panel.
## [param event] The generic [InputEvent] entering the control node.
func _gui_input(event: InputEvent) -> void:
	var mouse_event: InputEventMouseButton = event as InputEventMouseButton
	if mouse_event and mouse_event.button_index == MOUSE_BUTTON_LEFT and mouse_event.double_click:
		accept_event()
		if _is_saving and _is_autosave:
			return
		action_pressed.emit(_base_path)


## Toggles the favorite outline and updates the favorite button text.
## [param is_fav] The state determining if the visuals should be highlighted.
func _update_visuals(is_fav: bool) -> void:
	_is_favorite = is_fav
	if highlight_border:
		highlight_border.visible = is_fav

	if fav_button:
		if is_fav:
			fav_button.text = tr("un-FAV")
		else:
			fav_button.text = tr("FAV")
