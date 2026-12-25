## Manages save slot listing, creation, overwriting, metadata updates, deletion,
## and structured error feedback in the save/load menu.
extends Panel

# --------------------------------------
# CONSTANTS
# --------------------------------------
## Preloaded [SaveSlot] scene instantiated dynamically for each save entry.
const SAVE_SLOT_SCENE: PackedScene = preload("res://ui/save_slot.tscn")

## Custom action identifier on the error dialog to remove a corrupt save slot.
const ACTION_DELETE_CORRUPT: StringName = &"delete_corrupt"

# --------------------------------------
# VARIABLES
# --------------------------------------
## Tracks whether the panel is currently in save mode (true) or load mode (false).
var _is_saving: bool = false

## Tracks whether a save write is currently in progress.
var _is_save_in_progress: bool = false

## Maps save base_path strings to their latest metadata dictionaries.
var _slot_meta_by_base_path: Dictionary = {}

## Maps save IDs to their latest metadata dictionaries.
var _slot_meta_by_id: Dictionary = {}

## Pending destructive confirmation action type ("", "delete", or "overwrite").
var _pending_action_type: String = ""

## Pending save ID for the active confirmation dialog.
var _pending_save_id: String = ""

## Pending base path for the active confirmation dialog.
var _pending_base_path: String = ""

## Pending display name for the active confirmation dialog.
var _pending_save_name: String = ""

## Pending favorite flag for the active confirmation dialog.
var _pending_is_favorite: bool = false

## Preferred slot index to restore focus to after deleting a slot.
var _pending_slot_index: int = -1

## Save ID associated with the most recent load failure for optional deletion.
var _pending_corrupt_save_id: String = ""

## Modal error dialog reporting load failures with optional corrupt-slot deletion.
var _error_dialog: AcceptDialog = null

## Reference to the optional "Delete Corrupt Save" action button on [_error_dialog].
var _delete_corrupt_button: Button = null

# --------------------------------------
# NODE REFERENCES
# --------------------------------------
## Title label switching between "SAVE GAME" and "LOAD GAME".
@onready var save_load_title: Label = get_node_or_null("%SaveLoadTitle") as Label

## Button triggering creation of a brand-new save slot in save mode.
@onready var create_new_save_button: Button = get_node_or_null("%CreateNewSaveButton") as Button

## Inline banner displaying save/load/delete error feedback.
@onready var status_banner: Control = get_node_or_null("%StatusBanner") as Control

## Label inside [member status_banner] showing plain-language status or error text.
@onready var status_label: Label = get_node_or_null("%StatusLabel") as Label

## Dismiss button hiding the inline error banner.
@onready var dismiss_status_button: Button = get_node_or_null("%DismissStatusButton") as Button

## Centered empty-state label displayed when no saves exist.
@onready var empty_state_label: Label = get_node_or_null("%EmptyStateLabel") as Label

## Scroll container wrapping the dynamic save slot list.
@onready
var scroll_container: ScrollContainer = get_node_or_null("%ScrollContainer") as ScrollContainer

## Container holding dynamically instantiated [SaveSlot] controls.
@onready
var save_list_container: VBoxContainer = get_node_or_null("%SaveListContainer") as VBoxContainer

## Button closing the save/load overlay and returning to the parent menu.
@onready var close_save_menu_button: Button = get_node_or_null("%CloseSaveMenuButton") as Button

## Modal confirmation dialog gating destructive delete and overwrite actions.
@onready var confirm_action_dialog: ConfirmationDialog = (
	get_node_or_null("%ConfirmActionDialog") as ConfirmationDialog
)


## Connects UI controls, modal dialogs, and [SaveManager] signals.
func _ready() -> void:
	print("UI: Save/Load Panel initialized.")
	if not is_instance_valid(save_load_title):
		save_load_title = find_child("SaveLoadTitle", true, false) as Label
	if not is_instance_valid(create_new_save_button):
		create_new_save_button = find_child("CreateNewSaveButton", true, false) as Button
	if not is_instance_valid(close_save_menu_button):
		close_save_menu_button = find_child("CloseSaveMenuButton", true, false) as Button
	if is_instance_valid(create_new_save_button):
		create_new_save_button.pressed.connect(_on_create_new_save_pressed)
	if is_instance_valid(dismiss_status_button):
		dismiss_status_button.pressed.connect(_clear_status_message)
	if is_instance_valid(confirm_action_dialog):
		confirm_action_dialog.confirmed.connect(_on_confirm_dialog_confirmed)
		confirm_action_dialog.canceled.connect(_on_confirm_dialog_canceled)

	_setup_error_dialog()
	_connect_save_manager_signals()
	visibility_changed.connect(_on_visibility_changed)
	_apply_mode_ui()
	_clear_status_message()


## Disconnects autoload signals cleanly when the panel exits the scene tree.
func _exit_tree() -> void:
	_disconnect_save_manager_signals()


## Updates localized titles and button labels when the active locale changes.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_apply_mode_ui()


## Configures the panel for Save mode ([param is_saving] = true) or Load mode (false).
func set_mode(is_saving: bool) -> void:
	_is_saving = is_saving
	_apply_mode_ui()
	if visible:
		_refresh_save_list()
		_focus_after_refresh(-1)


## Returns whether the panel is currently in Save mode.
func is_saving_mode() -> bool:
	return _is_saving


## Opens the panel in save mode with the SAVE GAME header and create button visible.
func open_save_mode() -> void:
	_is_saving = true
	_clear_status_message()
	_apply_mode_ui()
	if not visible:
		visible = true
	else:
		_refresh_save_list()
		_focus_after_refresh(-1)


## Opens the panel in load mode with the LOAD GAME header and create button hidden.
func open_load_mode() -> void:
	_is_saving = false
	_clear_status_message()
	_apply_mode_ui()
	if not visible:
		visible = true
	else:
		_refresh_save_list()
		_focus_after_refresh(-1)


## Returns true if any modal confirmation or error dialog owned by this panel is visible.
func has_open_dialog() -> bool:
	return (
		(is_instance_valid(_error_dialog) and _error_dialog.visible)
		or (is_instance_valid(confirm_action_dialog) and confirm_action_dialog.visible)
	)


## Closes the topmost active confirmation or error dialog, returning true if one was open.
func close_active_dialog() -> bool:
	if is_instance_valid(_error_dialog) and _error_dialog.visible:
		_error_dialog.hide()
		_pending_corrupt_save_id = ""
		_focus_after_refresh(-1)
		return true
	if is_instance_valid(confirm_action_dialog) and confirm_action_dialog.visible:
		var slot_index: int = _pending_slot_index
		confirm_action_dialog.hide()
		_reset_pending_action()
		_focus_after_refresh(slot_index)
		return true
	return false


## Creates and attaches the owned error dialog with optional corrupt-save deletion.
func _setup_error_dialog() -> void:
	_error_dialog = AcceptDialog.new()
	_error_dialog.name = "SaveErrorDialog"
	_error_dialog.title = tr("Save/Load Error")
	_error_dialog.ok_button_text = tr("Dismiss")
	_delete_corrupt_button = _error_dialog.add_button(
		tr("Delete Corrupt Save"), false, String(ACTION_DELETE_CORRUPT)
	)
	if is_instance_valid(_delete_corrupt_button):
		_delete_corrupt_button.hide()
	_error_dialog.custom_action.connect(_on_error_dialog_custom_action)
	_error_dialog.confirmed.connect(_on_error_dialog_dismissed)
	_error_dialog.canceled.connect(_on_error_dialog_dismissed)
	add_child(_error_dialog)


## Connects to [SaveManager] result and error signals.
func _connect_save_manager_signals() -> void:
	if not is_instance_valid(SaveManager):
		return
	if not SaveManager.save_completed.is_connected(_on_save_completed):
		SaveManager.save_completed.connect(_on_save_completed)
	if not SaveManager.save_failed.is_connected(_on_save_failed):
		SaveManager.save_failed.connect(_on_save_failed)
	if not SaveManager.load_completed.is_connected(_on_load_completed):
		SaveManager.load_completed.connect(_on_load_completed)
	if not SaveManager.load_failed.is_connected(_on_load_failed):
		SaveManager.load_failed.connect(_on_load_failed)
	if not SaveManager.save_deleted.is_connected(_on_save_deleted):
		SaveManager.save_deleted.connect(_on_save_deleted)
	if not SaveManager.delete_failed.is_connected(_on_delete_failed):
		SaveManager.delete_failed.connect(_on_delete_failed)


## Disconnects from [SaveManager] signals to avoid dangling callbacks.
func _disconnect_save_manager_signals() -> void:
	if not is_instance_valid(SaveManager):
		return
	if SaveManager.save_completed.is_connected(_on_save_completed):
		SaveManager.save_completed.disconnect(_on_save_completed)
	if SaveManager.save_failed.is_connected(_on_save_failed):
		SaveManager.save_failed.disconnect(_on_save_failed)
	if SaveManager.load_completed.is_connected(_on_load_completed):
		SaveManager.load_completed.disconnect(_on_load_completed)
	if SaveManager.load_failed.is_connected(_on_load_failed):
		SaveManager.load_failed.disconnect(_on_load_failed)
	if SaveManager.save_deleted.is_connected(_on_save_deleted):
		SaveManager.save_deleted.disconnect(_on_save_deleted)
	if SaveManager.delete_failed.is_connected(_on_delete_failed):
		SaveManager.delete_failed.disconnect(_on_delete_failed)


## Updates header text and create-button visibility for the current save/load mode.
func _apply_mode_ui() -> void:
	if is_instance_valid(save_load_title):
		save_load_title.text = tr("SAVE GAME") if _is_saving else tr("LOAD GAME")
	if is_instance_valid(create_new_save_button):
		create_new_save_button.visible = _is_saving
		create_new_save_button.disabled = _is_save_in_progress
		create_new_save_button.text = (
			tr("SAVING...") if _is_save_in_progress else tr("+ CREATE NEW SAVE")
		)


## Refreshes displayed save slots when shown, and hides dialogs when closed.
func _on_visibility_changed() -> void:
	if visible:
		_apply_mode_ui()
		_refresh_save_list()
		_focus_after_refresh(-1)
	else:
		_hide_all_dialogs()


## Hides all owned dialogs and clears pending confirmation payloads.
func _hide_all_dialogs() -> void:
	if is_instance_valid(confirm_action_dialog) and confirm_action_dialog.visible:
		confirm_action_dialog.hide()
	if is_instance_valid(_error_dialog) and _error_dialog.visible:
		_error_dialog.hide()
	_reset_pending_action()
	_pending_corrupt_save_id = ""


## Populates the save list with dynamic [SaveSlot] instances from [SaveManager].
## Set [param defer_free] to true when called synchronously from a [SaveSlot] signal.
func _refresh_save_list(defer_free: bool = false) -> void:
	if not is_instance_valid(save_list_container):
		return

	for child: Node in save_list_container.get_children():
		save_list_container.remove_child(child)
		if defer_free:
			child.queue_free()
		else:
			child.free()

	_slot_meta_by_base_path.clear()
	_slot_meta_by_id.clear()

	var saves: Array[Dictionary] = []
	if is_instance_valid(SaveManager) and SaveManager.has_method(&"get_all_saves"):
		saves = SaveManager.get_all_saves()

	for save_data: Dictionary in saves:
		var base_path: String = str(save_data.get("base_path", ""))
		var save_id: String = str(save_data.get("id", ""))
		_slot_meta_by_base_path[base_path] = save_data
		_slot_meta_by_id[save_id] = save_data
		_create_save_slot(save_data)

	var is_empty: bool = saves.is_empty()
	if is_instance_valid(empty_state_label):
		empty_state_label.visible = is_empty
		if is_empty:
			empty_state_label.text = (
				tr("No saved games yet. Click '+ CREATE NEW SAVE' to save your progress.")
				if _is_saving
				else tr("No saved games found.")
			)
	if is_instance_valid(scroll_container):
		scroll_container.visible = not is_empty


## Instantiates a [SaveSlot], populates it with [param save_data], and connects its signals.
func _create_save_slot(save_data: Dictionary) -> void:
	if not is_instance_valid(save_list_container):
		return

	var raw_instance: Node = SAVE_SLOT_SCENE.instantiate()
	var slot: SaveSlot = raw_instance as SaveSlot
	if not is_instance_valid(slot):
		if is_instance_valid(raw_instance):
			raw_instance.queue_free()
		return

	save_list_container.add_child(slot)
	slot.setup(save_data, _is_saving)
	slot.action_pressed.connect(_on_slot_action_pressed)
	slot.meta_updated.connect(_on_slot_meta_updated)
	slot.delete_pressed.connect(_on_slot_delete_pressed)


## Displays an inline error message in the status banner.
func show_error_message(message: String) -> void:
	if is_instance_valid(status_label):
		status_label.text = message
	if is_instance_valid(status_banner):
		status_banner.visible = not message.is_empty()


## Clears and hides the inline status banner.
func _clear_status_message() -> void:
	if is_instance_valid(status_label):
		status_label.text = ""
	if is_instance_valid(status_banner):
		status_banner.visible = false


## Sets in-progress state and disables/re-enables the create button.
func _set_save_in_progress(in_progress: bool) -> void:
	_is_save_in_progress = in_progress
	if is_instance_valid(create_new_save_button):
		create_new_save_button.disabled = in_progress
		create_new_save_button.text = tr("SAVING...") if in_progress else tr("+ CREATE NEW SAVE")


## Triggers creation of a brand-new save slot via [SaveManager].
func _on_create_new_save_pressed() -> void:
	if _is_save_in_progress:
		return
	if not is_instance_valid(SaveManager):
		return

	_clear_status_message()
	_set_save_in_progress(true)
	SaveManager.create_save()


## Handles primary slot action: loads in load mode or confirms overwrite in save mode.
func _on_slot_action_pressed(base_path: String) -> void:
	if _is_save_in_progress:
		return
	if not is_instance_valid(SaveManager):
		return

	if _is_saving:
		var raw_meta: Variant = _slot_meta_by_base_path.get(base_path, {})
		var meta: Dictionary = raw_meta if raw_meta is Dictionary else {}
		var save_id: String = str(meta.get("id", ""))
		var save_name: String = str(meta.get("name", base_path.get_file()))
		var is_fav: bool = bool(meta.get("is_favorite", false))
		_open_confirm_dialog(
			"overwrite",
			save_id,
			base_path,
			save_name,
			is_fav,
			_get_slot_index_for_base_path(base_path)
		)
		return

	_clear_status_message()
	SaveManager.load_save_game(base_path)


## Persists rename or favorite changes and reorders list when favorite state toggles.
func _on_slot_meta_updated(save_id: String, new_name: String, is_favorite: bool) -> void:
	if save_id.is_empty() or not is_instance_valid(SaveManager):
		return

	var raw_meta: Variant = _slot_meta_by_id.get(save_id, {})
	var existing_meta: Dictionary = raw_meta if raw_meta is Dictionary else {}
	var old_name: String = str(existing_meta.get("name", ""))
	var old_fav: bool = bool(existing_meta.get("is_favorite", false))
	var effective_name: String = new_name if not new_name.is_empty() else old_name

	if effective_name == old_name and is_favorite == old_fav:
		return

	SaveManager.update_save_meta(save_id, effective_name, is_favorite)
	existing_meta["name"] = effective_name
	existing_meta["is_favorite"] = is_favorite
	_slot_meta_by_id[save_id] = existing_meta

	var base_path: String = str(existing_meta.get("base_path", ""))
	if not base_path.is_empty():
		_slot_meta_by_base_path[base_path] = existing_meta

	if is_favorite != old_fav:
		_refresh_save_list(true)


## Opens modal confirmation dialog before deleting the requested save slot.
func _on_slot_delete_pressed(save_id: String, base_path: String) -> void:
	if _is_save_in_progress:
		return

	var raw_meta: Variant = _slot_meta_by_base_path.get(base_path, {})
	var meta: Dictionary = raw_meta if raw_meta is Dictionary else {}
	var save_name: String = str(meta.get("name", save_id))
	_open_confirm_dialog(
		"delete",
		save_id,
		base_path,
		save_name,
		bool(meta.get("is_favorite", false)),
		_get_slot_index_for_base_path(base_path)
	)


## Configures and displays the modal confirmation dialog for delete or overwrite.
func _open_confirm_dialog(
	action_type: String,
	save_id: String,
	base_path: String,
	save_name: String,
	is_favorite: bool,
	slot_index: int
) -> void:
	_pending_action_type = action_type
	_pending_save_id = save_id
	_pending_base_path = base_path
	_pending_save_name = save_name
	_pending_is_favorite = is_favorite
	_pending_slot_index = slot_index

	if not is_instance_valid(confirm_action_dialog):
		return

	if action_type == "delete":
		confirm_action_dialog.title = tr("Delete Save")
		confirm_action_dialog.ok_button_text = tr("Delete")
		confirm_action_dialog.dialog_text = (
			tr("Are you sure you want to delete '%s'? This action cannot be undone.") % save_name
		)
	else:
		confirm_action_dialog.title = tr("Overwrite Save")
		confirm_action_dialog.ok_button_text = tr("Overwrite")
		confirm_action_dialog.dialog_text = (
			tr("Are you sure you want to overwrite '%s'?") % save_name
		)

	confirm_action_dialog.popup_centered()


## Executes the confirmed delete or overwrite operation.
func _on_confirm_dialog_confirmed() -> void:
	var action_type: String = _pending_action_type
	var save_id: String = _pending_save_id
	var base_path: String = _pending_base_path
	var save_name: String = _pending_save_name
	var is_fav: bool = _pending_is_favorite
	var slot_index: int = _pending_slot_index
	_reset_pending_action()

	if not is_instance_valid(SaveManager):
		return

	if action_type == "delete":
		_pending_slot_index = slot_index
		_clear_status_message()
		SaveManager.delete_save(base_path)
	elif action_type == "overwrite":
		_clear_status_message()
		_set_save_in_progress(true)
		SaveManager.create_save(save_name, is_fav, save_id)


## Clears pending confirmation state and restores focus when dialog is canceled.
func _on_confirm_dialog_canceled() -> void:
	var slot_index: int = _pending_slot_index
	_reset_pending_action()
	_focus_after_refresh(slot_index)


## Resets pending confirmation fields.
func _reset_pending_action() -> void:
	_pending_action_type = ""
	_pending_save_id = ""
	_pending_base_path = ""
	_pending_save_name = ""
	_pending_is_favorite = false
	_pending_slot_index = -1


## Re-enables saving, refreshes the list, and updates parent menu state on save success.
func _on_save_completed() -> void:
	_set_save_in_progress(false)
	_clear_status_message()
	_notify_parent_game_context()
	if visible:
		_refresh_save_list()
		_focus_after_refresh(0)


## Re-enables saving and displays an actionable error banner when saving fails.
func _on_save_failed(reason: String) -> void:
	_set_save_in_progress(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	show_error_message(tr("Unable to save game: %s Please retry or free disk space.") % reason)


## Clears any error banner when a save finishes loading cleanly.
func _on_load_completed(_base_path: String) -> void:
	_clear_status_message()


## Keeps the panel visible with cursor unlocked and displays error feedback on load failure.
func _on_load_failed(reason: String, base_path: String = "") -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	show_error_message(tr("Unable to load save: %s Please retry or select another slot.") % reason)

	if not visible or not is_instance_valid(_error_dialog):
		return

	_pending_corrupt_save_id = _extract_save_id_from_base_path(base_path)
	if is_instance_valid(_delete_corrupt_button):
		_delete_corrupt_button.visible = not _pending_corrupt_save_id.is_empty()

	_error_dialog.title = tr("Load Failed")
	_error_dialog.dialog_text = reason
	_error_dialog.popup_centered()


## Handles custom recovery actions on the error dialog (deleting a corrupt save slot).
func _on_error_dialog_custom_action(action: StringName) -> void:
	if action == ACTION_DELETE_CORRUPT and not _pending_corrupt_save_id.is_empty():
		var corrupt_id: String = _pending_corrupt_save_id
		_pending_corrupt_save_id = ""
		if is_instance_valid(_error_dialog):
			_error_dialog.hide()
		var deleted: bool = false
		if is_instance_valid(SaveManager) and SaveManager.has_method(&"delete_save"):
			deleted = SaveManager.delete_save(corrupt_id)
		if not deleted:
			_refresh_save_list()
			_focus_after_refresh(0)
			_notify_parent_game_context()


## Clears pending corrupt save state when the error dialog is dismissed.
func _on_error_dialog_dismissed() -> void:
	_pending_corrupt_save_id = ""
	_focus_after_refresh(-1)


## Refreshes slots, restores focus, and updates parent menu context after a save is deleted.
func _on_save_deleted(_base_path: String) -> void:
	var deleted_index: int = _pending_slot_index
	_pending_slot_index = -1
	_clear_status_message()
	if visible:
		_refresh_save_list()
		_focus_after_refresh(deleted_index)
	_notify_parent_game_context()


## Displays an inline error banner when deleting a save fails.
func _on_delete_failed(reason: String) -> void:
	_pending_slot_index = -1
	show_error_message(tr("Unable to delete save: %s") % reason)


## Extracts the save ID from a [SaveManager] base path such as `user://saves/save_<id>`.
func _extract_save_id_from_base_path(base_path: String) -> String:
	var prefix: String = SaveManager.SAVES_DIR + "save_"
	if base_path.begins_with(prefix):
		var candidate: String = base_path.trim_prefix(prefix)
		if (
			not candidate.is_empty()
			and not candidate.contains("/")
			and not candidate.contains("..")
		):
			return candidate
	return ""


## Notifies parent MainMenu to re-evaluate LoadGame visibility.
func _notify_parent_game_context() -> void:
	var main_menu: Node = get_parent()
	if is_instance_valid(main_menu) and main_menu.has_method(&"_check_game_context"):
		main_menu.call(&"_check_game_context")


## Returns the index of the dynamic [SaveSlot] corresponding to [param base_path].
func _get_slot_index_for_base_path(base_path: String) -> int:
	var slots: Array[Control] = _get_dynamic_save_slots()
	for i: int in range(slots.size()):
		var slot: SaveSlot = slots[i] as SaveSlot
		if is_instance_valid(slot) and slot._base_path == base_path:
			return i
	return 0


## Returns all currently instantiated dynamic save slot controls.
func _get_dynamic_save_slots() -> Array[Control]:
	var slots: Array[Control] = []
	if not is_instance_valid(save_list_container):
		return slots
	for child: Node in save_list_container.get_children():
		if child is Control:
			slots.append(child as Control)
	return slots


## Focuses an adjacent remaining save slot or falls back to create/close buttons.
func _focus_after_refresh(preferred_index: int) -> void:
	var slots: Array[Control] = _get_dynamic_save_slots()
	if not slots.is_empty():
		var target_idx: int = 0
		if preferred_index >= 0:
			target_idx = clampi(preferred_index, 0, slots.size() - 1)
		var target_slot: Control = slots[target_idx]
		if is_instance_valid(UIFocusManager):
			var focused: Control = UIFocusManager.focus_first_valid(target_slot)
			if is_instance_valid(focused):
				return
		var action_btn: Button = target_slot.find_child("ActionButton", true, false) as Button
		if is_instance_valid(action_btn):
			action_btn.grab_focus()
			return

	if (
		_is_saving
		and is_instance_valid(create_new_save_button)
		and create_new_save_button.is_visible_in_tree()
		and not create_new_save_button.disabled
	):
		if is_instance_valid(UIFocusManager):
			UIFocusManager.push_menu_layer(self, create_new_save_button)
		else:
			create_new_save_button.grab_focus()
		return

	var close_btn: Button = close_save_menu_button
	if not is_instance_valid(close_btn):
		close_btn = find_child("CloseSaveMenuButton", true, false) as Button
	if is_instance_valid(close_btn) and close_btn.is_visible_in_tree():
		if is_instance_valid(UIFocusManager):
			UIFocusManager.push_menu_layer(self, close_btn)
		else:
			close_btn.grab_focus()
	elif is_instance_valid(UIFocusManager):
		UIFocusManager.focus_first_valid(self)
