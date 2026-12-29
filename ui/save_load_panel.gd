## Manages save slot listing, creation, overwriting, metadata updates, deletion,
## and structured error dialogs in the save/load menu.
extends Panel

# --------------------------------------
# CONSTANTS
# --------------------------------------
## Preloaded [SaveSlot] row scene instantiated for each save entry.
const SAVE_SLOT_SCENE: PackedScene = preload("res://ui/save_slot.tscn")

## Custom action identifier on the error dialog to remove a corrupt save slot.
const ACTION_DELETE_CORRUPT: StringName = &"delete_corrupt"

## Duration in seconds for the post-save confirmation banner before auto-hiding.
const SAVE_CONFIRM_AUTO_HIDE_SEC: float = 3.0

## Category filter modes for the Save/Load slot list.
enum SaveFilter {
	ALL,
	MANUAL,
	QUICK,
	AUTO,
}

# --------------------------------------
# VARIABLES
# --------------------------------------
## Tracks whether the panel is currently in Save mode (true) or Load mode (false).
var _is_saving: bool = false

## Active category filter applied to the displayed save slot list.
var _active_filter: SaveFilter = SaveFilter.ALL

## Guards against duplicate save writes while an asynchronous save operation is active.
var _save_in_progress: bool = false

## Cached metadata per save ID used to detect actual renames or favorite toggles.
var _slot_meta_cache: Dictionary = {}

## Maps save ID to its currently instantiated [SaveSlot] node for in-place reuse.
var _slots_by_id: Dictionary = {}

## Tracks whether the slot list has been populated at least once.
var _has_populated_slots: bool = false

## Pending overwrite payload awaiting user confirmation.
var _pending_overwrite: Dictionary = {}

## Pending delete payload awaiting user confirmation.
var _pending_delete: Dictionary = {}

## Save ID associated with the most recent load failure for optional deletion.
var _pending_corrupt_save_id: String = ""

## Modal confirmation dialog guarding slot overwrites.
var _overwrite_dialog: ConfirmationDialog = null

## Modal confirmation dialog guarding permanent slot deletions.
var _delete_dialog: ConfirmationDialog = null

## Modal error dialog reporting save/load failures with optional corrupt-slot deletion.
var _error_dialog: AcceptDialog = null

## Reference to the optional "Delete Corrupt Save" action button on [_error_dialog].
var _delete_corrupt_button: Button = null

# --------------------------------------
# NODE REFERENCES
# --------------------------------------
## Header title label switching between "SAVE GAME" and "LOAD GAME".
@onready var save_load_title: Label = get_node_or_null("%SaveLoadTitle")

## Button creating a new save slot when in Save mode.
@onready var create_new_save_button: Button = get_node_or_null("%CreateNewSaveButton")

## Container holding dynamically instantiated [SaveSlot] controls.
@onready var save_list_container: VBoxContainer = %SaveListContainer

## Button closing the save/load overlay and returning to the parent menu.
@onready var close_save_menu_button: Button = get_node_or_null("%CloseSaveMenuButton")

## Shared inline status banner displaying empty-state guidance and async save feedback.
@onready var status_banner: MenuStatusBanner = get_node_or_null("%StatusBanner") as MenuStatusBanner

## Category filter toggle button displaying all save slots.
@onready var filter_all_button: Button = get_node_or_null("%FilterAllButton") as Button

## Category filter toggle button displaying only manual save slots.
@onready var filter_manual_button: Button = get_node_or_null("%FilterManualButton") as Button

## Category filter toggle button displaying only quicksave slots.
@onready var filter_quick_button: Button = get_node_or_null("%FilterQuickButton") as Button

## Category filter toggle button displaying only autosave slots.
@onready var filter_auto_button: Button = get_node_or_null("%FilterAutoButton") as Button


## Initializes node references, modal dialogs, and SaveManager signal bindings.
func _ready() -> void:
	print("UI: Save/Load Panel initialized.")
	if not is_instance_valid(save_load_title):
		save_load_title = find_child("SaveLoadTitle", true, false) as Label
	if not is_instance_valid(create_new_save_button):
		create_new_save_button = find_child("CreateNewSaveButton", true, false) as Button
	if not is_instance_valid(close_save_menu_button):
		close_save_menu_button = find_child("CloseSaveMenuButton", true, false) as Button
	if not is_instance_valid(status_banner):
		status_banner = find_child("StatusBanner", true, false) as MenuStatusBanner
	if not is_instance_valid(filter_all_button):
		filter_all_button = find_child("FilterAllButton", true, false) as Button
	if not is_instance_valid(filter_manual_button):
		filter_manual_button = find_child("FilterManualButton", true, false) as Button
	if not is_instance_valid(filter_quick_button):
		filter_quick_button = find_child("FilterQuickButton", true, false) as Button
	if not is_instance_valid(filter_auto_button):
		filter_auto_button = find_child("FilterAutoButton", true, false) as Button

	if is_instance_valid(create_new_save_button):
		create_new_save_button.pressed.connect(_on_create_new_save_pressed)
	if is_instance_valid(filter_all_button):
		filter_all_button.pressed.connect(set_filter.bind(SaveFilter.ALL))
	if is_instance_valid(filter_manual_button):
		filter_manual_button.pressed.connect(set_filter.bind(SaveFilter.MANUAL))
	if is_instance_valid(filter_quick_button):
		filter_quick_button.pressed.connect(set_filter.bind(SaveFilter.QUICK))
	if is_instance_valid(filter_auto_button):
		filter_auto_button.pressed.connect(set_filter.bind(SaveFilter.AUTO))

	_setup_dialogs()
	_connect_save_manager_signals()
	visibility_changed.connect(_on_visibility_changed)
	_update_mode_ui()
	_update_filter_buttons()


## Disconnects SaveManager signals when leaving the scene tree to prevent leaks.
func _exit_tree() -> void:
	_disconnect_save_manager_signals()


## Updates localized titles, button labels, and modal dialogs when the active locale changes.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_update_mode_ui()
		_update_filter_buttons()
		SettingsControlHelpers.refresh_localized_modals(
			[_overwrite_dialog, _delete_dialog, _error_dialog]
		)


## Configures the panel for Save mode ([param is_saving] = true) or Load mode (false).
func set_mode(is_saving: bool) -> void:
	_is_saving = is_saving
	_update_mode_ui()
	if visible:
		if _has_populated_slots and is_instance_valid(save_list_container):
			for child: Node in save_list_container.get_children():
				var slot: SaveSlot = child as SaveSlot
				if is_instance_valid(slot):
					slot.set_saving_mode(_is_saving)
			_update_empty_state_banner()
		else:
			_refresh_save_list()
		_focus_after_refresh(-1)


## Returns whether the panel is currently in Save mode.
func is_saving_mode() -> bool:
	return _is_saving


## Sets the active save category filter and refreshes the displayed slot list.
func set_filter(filter: SaveFilter) -> void:
	_active_filter = filter
	_update_filter_buttons()
	if is_node_ready():
		_refresh_save_list()


## Returns the currently active [enum SaveFilter].
func get_active_filter() -> SaveFilter:
	return _active_filter


## Updates filter toggle button pressed states and localized labels.
func _update_filter_buttons() -> void:
	if is_instance_valid(filter_all_button):
		filter_all_button.set_pressed_no_signal(_active_filter == SaveFilter.ALL)
		filter_all_button.text = tr("All")
		filter_all_button.tooltip_text = tr("All")
	if is_instance_valid(filter_manual_button):
		filter_manual_button.set_pressed_no_signal(_active_filter == SaveFilter.MANUAL)
		filter_manual_button.text = tr("Manual")
		filter_manual_button.tooltip_text = tr("Manual")
	if is_instance_valid(filter_quick_button):
		filter_quick_button.set_pressed_no_signal(_active_filter == SaveFilter.QUICK)
		filter_quick_button.text = tr("Quick")
		filter_quick_button.tooltip_text = tr("Quick")
	if is_instance_valid(filter_auto_button):
		filter_auto_button.set_pressed_no_signal(_active_filter == SaveFilter.AUTO)
		filter_auto_button.text = tr("Auto")
		filter_auto_button.tooltip_text = tr("Auto")


## Returns true when [param save_data] matches the active category filter.
func _matches_active_filter(save_data: Dictionary) -> bool:
	match _active_filter:
		SaveFilter.MANUAL:
			return (
				not SaveManager.is_autosave_entry(save_data)
				and not SaveManager.is_quicksave_entry(save_data)
			)
		SaveFilter.QUICK:
			return SaveManager.is_quicksave_entry(save_data)
		SaveFilter.AUTO:
			return SaveManager.is_autosave_entry(save_data)
		_:
			return true


## Returns saves from [SaveManager] filtered by [_active_filter].
func _get_filtered_saves() -> Array[Dictionary]:
	var filtered: Array[Dictionary] = []
	if not is_instance_valid(SaveManager):
		return filtered
	for save_data: Dictionary in SaveManager.get_all_saves():
		if _matches_active_filter(save_data):
			filtered.append(save_data)
	return filtered


## Closes the topmost active confirmation or error dialog, returning true if one was open.
func close_active_dialog() -> bool:
	if is_instance_valid(_error_dialog) and _error_dialog.visible:
		_error_dialog.hide()
		_pending_corrupt_save_id = ""
		_focus_after_refresh(-1)
		return true
	if is_instance_valid(_delete_dialog) and _delete_dialog.visible:
		_delete_dialog.hide()
		_pending_delete.clear()
		_focus_after_refresh(-1)
		return true
	if is_instance_valid(_overwrite_dialog) and _overwrite_dialog.visible:
		_overwrite_dialog.hide()
		_pending_overwrite.clear()
		_focus_after_refresh(-1)
		return true
	return false


## Returns true if any confirmation or error dialog owned by this panel is currently visible.
func has_open_dialog() -> bool:
	return (
		(is_instance_valid(_error_dialog) and _error_dialog.visible)
		or (is_instance_valid(_delete_dialog) and _delete_dialog.visible)
		or (is_instance_valid(_overwrite_dialog) and _overwrite_dialog.visible)
	)


## Creates and attaches modal confirmation and error dialogs as owned child nodes.
func _setup_dialogs() -> void:
	_overwrite_dialog = ConfirmationDialog.new()
	_overwrite_dialog.name = "OverwriteConfirmDialog"
	_overwrite_dialog.confirmed.connect(_on_overwrite_confirmed)
	_overwrite_dialog.canceled.connect(_on_overwrite_canceled)
	add_child(_overwrite_dialog)
	SettingsControlHelpers.register_localized_modal(
		_overwrite_dialog, "Overwrite Save", "Overwrite", "Cancel"
	)

	_delete_dialog = ConfirmationDialog.new()
	_delete_dialog.name = "DeleteConfirmDialog"
	_delete_dialog.confirmed.connect(_on_delete_confirmed)
	_delete_dialog.canceled.connect(_on_delete_canceled)
	add_child(_delete_dialog)
	SettingsControlHelpers.register_localized_modal(
		_delete_dialog, "Delete Save", "Delete", "Cancel"
	)

	_error_dialog = AcceptDialog.new()
	_error_dialog.name = "SaveErrorDialog"
	_delete_corrupt_button = _error_dialog.add_button(
		tr("Delete Corrupt Save"), false, String(ACTION_DELETE_CORRUPT)
	)
	if is_instance_valid(_delete_corrupt_button):
		_delete_corrupt_button.hide()
	_error_dialog.custom_action.connect(_on_error_dialog_custom_action)
	_error_dialog.confirmed.connect(_on_error_dialog_dismissed)
	_error_dialog.canceled.connect(_on_error_dialog_dismissed)
	add_child(_error_dialog)
	var error_custom_buttons: Array[Dictionary] = []
	if is_instance_valid(_delete_corrupt_button):
		error_custom_buttons.append(
			{"button": _delete_corrupt_button, "key": "Delete Corrupt Save"}
		)
	SettingsControlHelpers.register_localized_modal(
		_error_dialog, "Save/Load Error", "Dismiss", "", "", error_custom_buttons
	)


## Connects [SaveManager] lifecycle and error signals if not already bound.
func _connect_save_manager_signals() -> void:
	if not is_instance_valid(SaveManager):
		return
	if not SaveManager.save_completed.is_connected(_on_save_completed):
		SaveManager.save_completed.connect(_on_save_completed)
	if not SaveManager.load_failed.is_connected(_on_load_failed):
		SaveManager.load_failed.connect(_on_load_failed)
	if not SaveManager.save_failed.is_connected(_on_save_failed):
		SaveManager.save_failed.connect(_on_save_failed)
	if (
		SaveManager.has_signal(&"load_completed")
		and not SaveManager.load_completed.is_connected(_on_load_completed)
	):
		SaveManager.load_completed.connect(_on_load_completed)


## Disconnects [SaveManager] signals on teardown.
func _disconnect_save_manager_signals() -> void:
	if not is_instance_valid(SaveManager):
		return
	if SaveManager.save_completed.is_connected(_on_save_completed):
		SaveManager.save_completed.disconnect(_on_save_completed)
	if SaveManager.load_failed.is_connected(_on_load_failed):
		SaveManager.load_failed.disconnect(_on_load_failed)
	if SaveManager.save_failed.is_connected(_on_save_failed):
		SaveManager.save_failed.disconnect(_on_save_failed)
	if (
		SaveManager.has_signal(&"load_completed")
		and SaveManager.load_completed.is_connected(_on_load_completed)
	):
		SaveManager.load_completed.disconnect(_on_load_completed)


## Updates header title and create-button visibility for the active Save/Load mode.
func _update_mode_ui() -> void:
	if is_instance_valid(save_load_title):
		save_load_title.text = tr("SAVE GAME") if _is_saving else tr("LOAD GAME")
	if is_instance_valid(create_new_save_button):
		create_new_save_button.visible = _is_saving
		create_new_save_button.disabled = _save_in_progress
		create_new_save_button.text = (
			tr("Saving...") if _save_in_progress else tr("+ CREATE NEW SAVE")
		)


## Updates the save-in-progress guard and refreshes the create-save button state.
func _set_save_in_progress(in_progress: bool) -> void:
	_save_in_progress = in_progress
	_update_mode_ui()


## Updates the inline status banner for empty Save/Load states when no write is active.
func _update_empty_state_banner() -> void:
	if not is_instance_valid(status_banner):
		return
	if _save_in_progress:
		return
	if _get_dynamic_save_slots().is_empty():
		match _active_filter:
			SaveFilter.MANUAL:
				status_banner.show_empty("No manual saves found.")
			SaveFilter.QUICK:
				status_banner.show_empty("No quicksaves found.")
			SaveFilter.AUTO:
				status_banner.show_empty("No autosaves found.")
			_:
				if _is_saving:
					status_banner.show_empty(
						"No saves yet. Use '+ CREATE NEW SAVE' to create your first save."
					)
				else:
					status_banner.show_empty(
						"No saved games found. Save your progress during gameplay first."
					)
	else:
		status_banner.clear_status()


## Refreshes displayed save slots when shown, and closes dialogs when hidden.
func _on_visibility_changed() -> void:
	if visible:
		_update_mode_ui()
		_refresh_save_list()
		_focus_after_refresh.call_deferred(-1)
	else:
		_set_save_in_progress(false)
		if is_instance_valid(status_banner):
			status_banner.clear_status()
		_hide_all_dialogs()


## Hides all owned dialogs and clears pending confirmation payloads.
func _hide_all_dialogs() -> void:
	if is_instance_valid(_overwrite_dialog) and _overwrite_dialog.visible:
		_overwrite_dialog.hide()
	if is_instance_valid(_delete_dialog) and _delete_dialog.visible:
		_delete_dialog.hide()
	if is_instance_valid(_error_dialog) and _error_dialog.visible:
		_error_dialog.hide()
	_pending_overwrite.clear()
	_pending_delete.clear()
	_pending_corrupt_save_id = ""


## Reconciles the slot list from [method SaveManager.get_all_saves] by reusing existing nodes.
func _refresh_save_list() -> void:
	print("System: Refreshing save slots from SaveManager.")
	if not is_instance_valid(save_list_container):
		return

	if not is_instance_valid(SaveManager):
		_clear_all_save_slots()
		_has_populated_slots = true
		return

	var saves: Array[Dictionary] = _get_filtered_saves()
	var active_ids: Dictionary = {}
	for save_data: Dictionary in saves:
		var save_id: String = str(save_data.get("id", ""))
		active_ids[save_id] = true

	for child: Node in save_list_container.get_children():
		var existing_slot: SaveSlot = child as SaveSlot
		if not is_instance_valid(existing_slot) or not active_ids.has(existing_slot.get_save_id()):
			if is_instance_valid(existing_slot):
				_slots_by_id.erase(existing_slot.get_save_id())
			save_list_container.remove_child(child)
			child.queue_free()

	for cached_id: Variant in _slots_by_id.keys():
		if not active_ids.has(cached_id) or not is_instance_valid(_slots_by_id[cached_id]):
			_slots_by_id.erase(cached_id)

	var next_meta_cache: Dictionary = {}
	for idx: int in range(saves.size()):
		var save_data: Dictionary = saves[idx]
		var save_id: String = str(save_data.get("id", ""))
		var slot: SaveSlot = _slots_by_id.get(save_id, null) as SaveSlot
		if is_instance_valid(slot) and slot.get_parent() == save_list_container:
			slot.setup(save_data, _is_saving)
		else:
			slot = _create_save_slot(save_data)
		if is_instance_valid(slot):
			_slots_by_id[save_id] = slot
			if slot.get_index() != idx:
				save_list_container.move_child(slot, idx)
			var slot_name: String = str(save_data.get("name", ""))
			var is_fav: bool = save_data.get("is_favorite", false) == true
			next_meta_cache[save_id] = {"name": slot_name, "is_favorite": is_fav}

	_slot_meta_cache = next_meta_cache
	_has_populated_slots = true
	_update_empty_state_banner()


## Removes and frees all instantiated save slot children and clears tracking maps.
func _clear_all_save_slots() -> void:
	if is_instance_valid(save_list_container):
		for child: Node in save_list_container.get_children():
			save_list_container.remove_child(child)
			child.queue_free()
	_slots_by_id.clear()
	_slot_meta_cache.clear()


## Reorders existing [SaveSlot] children in place to match [method SaveManager.get_all_saves].
func _reorder_existing_slots() -> void:
	if not is_instance_valid(save_list_container):
		return
	if not is_instance_valid(SaveManager):
		return

	var saves: Array[Dictionary] = _get_filtered_saves()
	var target_idx: int = 0
	for save_data: Dictionary in saves:
		var save_id: String = str(save_data.get("id", ""))
		var slot: SaveSlot = _slots_by_id.get(save_id, null) as SaveSlot
		if is_instance_valid(slot) and slot.get_parent() == save_list_container:
			if slot.get_index() != target_idx:
				save_list_container.move_child(slot, target_idx)
			target_idx += 1

	_update_empty_state_banner()


## Instantiates a [SaveSlot] for [param save_data], configures it, and connects signals.
func _create_save_slot(save_data: Dictionary) -> SaveSlot:
	if not is_instance_valid(save_list_container):
		return null

	var raw_instance: Node = SAVE_SLOT_SCENE.instantiate()
	var slot: SaveSlot = raw_instance as SaveSlot
	if not is_instance_valid(slot):
		if is_instance_valid(raw_instance):
			raw_instance.queue_free()
		return null

	save_list_container.add_child(slot)
	slot.setup(save_data, _is_saving)

	var save_id: String = str(save_data.get("id", ""))
	var slot_name: String = str(save_data.get("name", ""))
	var is_fav: bool = save_data.get("is_favorite", false) == true
	_slot_meta_cache[save_id] = {"name": slot_name, "is_favorite": is_fav}

	slot.action_pressed.connect(_on_slot_action_pressed.bind(slot, save_id))
	slot.meta_updated.connect(_on_slot_meta_updated)
	slot.delete_pressed.connect(_on_slot_delete_pressed.bind(slot))
	return slot


## Creates a new save slot when "+ CREATE NEW SAVE" is pressed.
func _on_create_new_save_pressed() -> void:
	if _save_in_progress:
		return
	print("UI: Player clicked Create New Save.")
	if is_instance_valid(SaveManager):
		_set_save_in_progress(true)
		if is_instance_valid(status_banner):
			status_banner.show_loading("Saving game...")
		SaveManager.create_save()


## Refreshes the slot list and parent menu state after a save finishes writing.
func _on_save_completed() -> void:
	var was_saving: bool = _save_in_progress
	_set_save_in_progress(false)
	if visible:
		_refresh_save_list()
		if was_saving and is_instance_valid(status_banner):
			status_banner.show_success("Game saved.", [], SAVE_CONFIRM_AUTO_HIDE_SEC)
		_focus_after_refresh(0)
	_notify_parent_context_changed()


## Handles slot primary action: loads in Load mode or prompts to overwrite in Save mode.
func _on_slot_action_pressed(base_path: String, slot: SaveSlot, save_id: String) -> void:
	if not _is_saving:
		print("Player clicked Load for save: ", base_path)
		_hide_all_dialogs()
		if is_instance_valid(SaveManager):
			SaveManager.load_save_game(base_path)
		return

	if _save_in_progress:
		return

	var is_autosave_slot: bool = (
		(is_instance_valid(slot) and slot.is_autosave_slot()) or SaveManager.is_autosave_id(save_id)
	)
	if is_autosave_slot:
		return

	var cached: Dictionary = _slot_meta_cache.get(save_id, {})
	var slot_name: String = str(cached.get("name", save_id))
	var is_fav: bool = bool(cached.get("is_favorite", false))
	if is_instance_valid(slot):
		if is_instance_valid(slot.name_input):
			var edited: String = slot.name_input.text.strip_edges()
			if not edited.is_empty():
				slot_name = edited
		if is_instance_valid(slot.fav_button):
			is_fav = slot.fav_button.button_pressed

	_pending_overwrite = {
		"id": save_id,
		"name": slot_name,
		"is_favorite": is_fav,
	}
	if is_instance_valid(_overwrite_dialog):
		SettingsControlHelpers.set_localized_modal_body(
			_overwrite_dialog, "Overwrite save '%s'?", [slot_name]
		)
		_overwrite_dialog.popup_centered()


## Executes the confirmed slot overwrite while preserving slot name and favorite flag.
func _on_overwrite_confirmed() -> void:
	if _save_in_progress or _pending_overwrite.is_empty():
		return
	var save_id: String = str(_pending_overwrite.get("id", ""))
	var slot_name: String = str(_pending_overwrite.get("name", ""))
	var is_fav: bool = bool(_pending_overwrite.get("is_favorite", false))
	_pending_overwrite.clear()

	if save_id.is_empty() or SaveManager.is_autosave_id(save_id):
		return
	if is_instance_valid(SaveManager):
		_set_save_in_progress(true)
		if is_instance_valid(status_banner):
			status_banner.show_loading("Saving game...")
		SaveManager.create_save(slot_name, is_fav, save_id)


## Clears pending overwrite state when the overwrite dialog is canceled.
func _on_overwrite_canceled() -> void:
	_pending_overwrite.clear()
	_focus_after_refresh(-1)


## Persists inline renames and favorite toggles, refreshing ordering when favorite status changes.
func _on_slot_meta_updated(save_id: String, new_name: String, is_favorite: bool) -> void:
	if save_id.is_empty():
		return

	var cached_raw: Variant = _slot_meta_cache.get(save_id, {})
	var cached: Dictionary = cached_raw if cached_raw is Dictionary else {}
	var prev_name: String = str(cached.get("name", ""))
	var prev_fav: bool = bool(cached.get("is_favorite", false))

	if prev_name == new_name and prev_fav == is_favorite:
		return

	if is_instance_valid(SaveManager):
		SaveManager.update_save_meta(save_id, new_name, is_favorite)

	_slot_meta_cache[save_id] = {"name": new_name, "is_favorite": is_favorite}

	if prev_fav != is_favorite and visible:
		_reorder_existing_slots()


## Prompts the player to confirm deleting the selected save slot.
func _on_slot_delete_pressed(save_id: String, base_path: String, slot: SaveSlot) -> void:
	var slot_index: int = _get_slot_index(slot)
	var display_name: String = save_id
	if is_instance_valid(slot) and is_instance_valid(slot.name_input):
		var edited: String = slot.name_input.text.strip_edges()
		if not edited.is_empty():
			display_name = edited

	_pending_delete = {
		"id": save_id,
		"base_path": base_path,
		"index": slot_index,
	}
	if is_instance_valid(_delete_dialog):
		SettingsControlHelpers.set_localized_modal_body(
			_delete_dialog, "Delete save '%s'? This cannot be undone.", [display_name]
		)
		_delete_dialog.popup_centered()


## Deletes the confirmed save triplet via [SaveManager], refreshes the list, and updates MainMenu.
func _on_delete_confirmed() -> void:
	if _pending_delete.is_empty():
		return
	var save_id: String = str(_pending_delete.get("id", ""))
	var deleted_index: int = int(_pending_delete.get("index", 0))
	_pending_delete.clear()

	if save_id.is_empty():
		return
	if is_instance_valid(SaveManager):
		var removed: bool = SaveManager.delete_save(save_id)
		if removed:
			print("System: Successfully deleted save slot: ", save_id)
		else:
			push_warning("SaveLoadPanel: Failed deleting save slot: " + save_id)

	_refresh_save_list()
	_focus_after_refresh(deleted_index)
	_notify_parent_context_changed()


## Clears pending deletion state when the delete dialog is canceled.
func _on_delete_canceled() -> void:
	_pending_delete.clear()
	_focus_after_refresh(-1)


## Dismisses dialogs and hides the panel after [signal SaveManager.load_completed] fires.
func _on_load_completed(_base_path: String, _same_level: bool) -> void:
	_hide_all_dialogs()
	if visible:
		hide()


## Displays a modal error dialog when [signal SaveManager.load_failed] fires while visible.
func _on_load_failed(reason: String, base_path: String) -> void:
	if not visible or not is_instance_valid(_error_dialog):
		return

	_pending_corrupt_save_id = _extract_save_id_from_base_path(base_path)
	if is_instance_valid(_delete_corrupt_button):
		_delete_corrupt_button.visible = not _pending_corrupt_save_id.is_empty()

	var reason_key: String = _resolve_error_reason_key(reason, SaveManager.ERR_LOAD_FAILED)
	SettingsControlHelpers.set_localized_modal_title_key(_error_dialog, "Load Failed")
	SettingsControlHelpers.set_localized_modal_body(_error_dialog, reason_key)
	_error_dialog.popup_centered()


## Displays a modal error dialog when [signal SaveManager.save_failed] fires while visible.
func _on_save_failed(reason: String) -> void:
	_set_save_in_progress(false)
	if visible:
		_update_empty_state_banner()
	if not visible or not is_instance_valid(_error_dialog):
		return

	_pending_corrupt_save_id = ""
	if is_instance_valid(_delete_corrupt_button):
		_delete_corrupt_button.hide()

	var reason_key: String = _resolve_error_reason_key(reason, SaveManager.ERR_SAVE_FAILED)
	SettingsControlHelpers.set_localized_modal_title_key(_error_dialog, "Save Failed")
	SettingsControlHelpers.set_localized_modal_body(_error_dialog, reason_key)
	_error_dialog.popup_centered()


## Resolves [param reason] to a known SaveManager translation key or [param fallback_key].
func _resolve_error_reason_key(reason: String, fallback_key: String) -> String:
	if is_instance_valid(SaveManager) and SaveManager.is_known_error_key(reason):
		return reason
	return fallback_key


## Handles custom recovery actions on the error dialog (deleting a corrupt save slot).
func _on_error_dialog_custom_action(action: StringName) -> void:
	if action == ACTION_DELETE_CORRUPT and not _pending_corrupt_save_id.is_empty():
		var corrupt_id: String = _pending_corrupt_save_id
		_pending_corrupt_save_id = ""
		if is_instance_valid(_error_dialog):
			_error_dialog.hide()
		if is_instance_valid(SaveManager):
			SaveManager.delete_save(corrupt_id)
		_refresh_save_list()
		_focus_after_refresh(0)
		_notify_parent_context_changed()


## Clears pending corrupt save state when the error dialog is dismissed.
func _on_error_dialog_dismissed() -> void:
	_pending_corrupt_save_id = ""
	_focus_after_refresh(-1)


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


## Notifies parent [MainMenu] to refresh load button visibility after save/delete mutations.
func _notify_parent_context_changed() -> void:
	var main_menu: Node = get_parent()
	if is_instance_valid(main_menu) and main_menu.has_method(&"_check_game_context"):
		main_menu.call(&"_check_game_context")


## Returns the index of [param slot] among currently instantiated dynamic save slots.
func _get_slot_index(slot: SaveSlot) -> int:
	var slots: Array[Control] = _get_dynamic_save_slots()
	for i: int in range(slots.size()):
		if slots[i] == slot:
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
	if not visible or not is_inside_tree():
		return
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
		and not create_new_save_button.disabled
		and create_new_save_button.is_visible_in_tree()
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
