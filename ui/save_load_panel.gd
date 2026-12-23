## Manages save slot listing, creation, overwriting, metadata edits, loading, and deletion.
extends Panel

# --------------------------------------
# CONSTANTS
# --------------------------------------
## Path to user filesystem directory containing persistent save files.
const SAVES_DIR: String = "user://saves/"
## Scene instantiated for each discovered save slot entry.
const SAVE_SLOT_SCENE: PackedScene = preload("res://ui/save_slot.tscn")

# --------------------------------------
# VARIABLES
# --------------------------------------
## Tracks whether the panel is currently in save mode (true) or load mode (false).
var is_saving_mode: bool = false

# --------------------------------------
# NODE REFERENCES
# --------------------------------------
## Header label reflecting the active save or load mode.
@onready var save_load_title: Label = get_node_or_null("%SaveLoadTitle") as Label

## Button creating a new save slot when in save mode.
@onready var create_new_save_button: Button = get_node_or_null("%CreateNewSaveButton") as Button

## Container holding dynamically instantiated [SaveSlot] controls.
@onready
var save_list_container: VBoxContainer = get_node_or_null("%SaveListContainer") as VBoxContainer

## Button closing the save/load overlay and returning to the parent menu.
@onready var close_save_menu_button: Button = get_node_or_null("%CloseSaveMenuButton") as Button


## Connects UI buttons, visibility updates, and [SaveManager] completion signals.
func _ready() -> void:
	print("UI: Save/Load Panel initialized.")
	if not is_instance_valid(save_load_title):
		save_load_title = find_child("SaveLoadTitle", true, false) as Label
	if not is_instance_valid(create_new_save_button):
		create_new_save_button = find_child("CreateNewSaveButton", true, false) as Button
	if not is_instance_valid(save_list_container):
		save_list_container = find_child("SaveListContainer", true, false) as VBoxContainer
	if not is_instance_valid(close_save_menu_button):
		close_save_menu_button = find_child("CloseSaveMenuButton", true, false) as Button

	if is_instance_valid(create_new_save_button):
		create_new_save_button.pressed.connect(_on_create_new_save_pressed)

	visibility_changed.connect(_on_visibility_changed)

	if is_instance_valid(SaveManager) and SaveManager.has_signal(&"save_completed"):
		if not SaveManager.save_completed.is_connected(_on_save_completed):
			SaveManager.save_completed.connect(_on_save_completed)

	_update_mode_ui()


## Disconnects autoload signals cleanly when the panel exits the scene tree.
func _exit_tree() -> void:
	if is_instance_valid(SaveManager) and SaveManager.has_signal(&"save_completed"):
		if SaveManager.save_completed.is_connected(_on_save_completed):
			SaveManager.save_completed.disconnect(_on_save_completed)


## Refreshes localized header text when the active locale changes.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_update_mode_ui()


## Configures the panel for save mode ([param is_saving] = true) or load mode (false).
func set_mode(is_saving: bool) -> void:
	is_saving_mode = is_saving
	_update_mode_ui()
	if visible:
		_refresh_save_list()
		_focus_after_refresh(-1)


## Updates header title and Create New Save button visibility for the active mode.
func _update_mode_ui() -> void:
	if is_instance_valid(save_load_title):
		save_load_title.text = tr("SAVE GAME") if is_saving_mode else tr("LOAD GAME")
	if is_instance_valid(create_new_save_button):
		create_new_save_button.visible = is_saving_mode


## Refreshes displayed save files whenever panel visibility changes to true.
func _on_visibility_changed() -> void:
	if visible:
		_update_mode_ui()
		_refresh_save_list()
		_focus_after_refresh(-1)


## Queries [SaveManager] for all valid saves and populates [SaveSlot] widgets.
func _refresh_save_list() -> void:
	print("System: Refreshing save slots from SaveManager.")

	if not is_instance_valid(save_list_container):
		return

	for child: Node in save_list_container.get_children():
		save_list_container.remove_child(child)
		child.queue_free()

	if not is_instance_valid(SaveManager) or not SaveManager.has_method(&"get_all_saves"):
		return

	var saves: Array[Dictionary] = SaveManager.get_all_saves()
	for save_data: Dictionary in saves:
		_create_save_slot(save_data)


## Instantiates a [SaveSlot] control, configures it with [param save_data], and binds signals.
func _create_save_slot(save_data: Dictionary) -> void:
	if not is_instance_valid(save_list_container):
		return

	var slot: SaveSlot = SAVE_SLOT_SCENE.instantiate() as SaveSlot
	if not is_instance_valid(slot):
		return

	save_list_container.add_child(slot)
	slot.setup(save_data, is_saving_mode)

	var save_id: String = str(save_data.get("id", ""))
	var base_path: String = str(save_data.get("base_path", ""))
	slot.set_meta(&"base_path", base_path)

	slot.action_pressed.connect(_on_slot_action_pressed.bind(save_id, slot))
	slot.meta_updated.connect(_on_slot_meta_updated)
	slot.delete_pressed.connect(_on_slot_delete_pressed)


## Triggers creation of a new save slot via [SaveManager].
func _on_create_new_save_pressed() -> void:
	print("Player clicked Create New Save.")
	if is_instance_valid(SaveManager) and SaveManager.has_method(&"create_save"):
		SaveManager.create_save()


## Refreshes the visible save list and parent menu context once a save completes.
func _on_save_completed() -> void:
	_notify_main_menu_context()
	if visible:
		_refresh_save_list()
		_focus_after_refresh(0)


## Routes primary [SaveSlot] action to overwrite in save mode or load in load mode.
func _on_slot_action_pressed(base_path: String, save_id: String, slot: SaveSlot) -> void:
	if not is_instance_valid(SaveManager):
		return

	if is_saving_mode:
		print("Player clicked Overwrite for save: ", base_path)
		var custom_name: String = ""
		var is_fav: bool = false
		if is_instance_valid(slot):
			if is_instance_valid(slot.name_input):
				custom_name = slot.name_input.text.strip_edges()
			if is_instance_valid(slot.fav_button):
				is_fav = slot.fav_button.button_pressed
		if SaveManager.has_method(&"create_save"):
			SaveManager.create_save(custom_name, is_fav, save_id)
	else:
		print("Player clicked Load for save: ", base_path)
		if SaveManager.has_method(&"load_save_game"):
			SaveManager.load_save_game(base_path)


## Persists inline slot name and favorite updates via [SaveManager].
func _on_slot_meta_updated(save_id: String, new_name: String, is_favorite: bool) -> void:
	if save_id.is_empty():
		return
	if is_instance_valid(SaveManager) and SaveManager.has_method(&"update_save_meta"):
		SaveManager.update_save_meta(save_id, new_name, is_favorite)


## Deletes all files for a save slot via [SaveManager] and updates menu state.
func _on_slot_delete_pressed(_save_id: String, base_path: String) -> void:
	print("Player clicked Delete for save: ", base_path)
	var deleted_index: int = _get_slot_index_for_path(base_path)

	if not is_instance_valid(SaveManager) or not SaveManager.has_method(&"delete_save"):
		return

	var deleted: bool = await SaveManager.delete_save(base_path)
	if not is_instance_valid(self) or not is_inside_tree():
		return

	if deleted:
		print("System: Successfully deleted save slot: ", base_path)
		_refresh_save_list()
		_focus_after_refresh(deleted_index)
		_notify_main_menu_context()
	else:
		print("Error: Failed to delete save slot: ", base_path)


## Notifies parent [MainMenu] to refresh context-dependent button visibility.
func _notify_main_menu_context() -> void:
	var main_menu: Node = get_parent()
	if is_instance_valid(main_menu) and main_menu.has_method(&"_check_game_context"):
		main_menu.call(&"_check_game_context")


## Returns the index of the dynamic save slot corresponding to [param base_path].
func _get_slot_index_for_path(base_path: String) -> int:
	var slots: Array[Control] = _get_dynamic_save_slots()
	for i: int in range(slots.size()):
		if str(slots[i].get_meta(&"base_path", "")) == base_path:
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


## Focuses an adjacent remaining save slot or falls back to Create New Save / Close.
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
		var slot_widget: SaveSlot = target_slot as SaveSlot
		if is_instance_valid(slot_widget) and is_instance_valid(slot_widget.action_button):
			slot_widget.action_button.grab_focus()
			return

	if (
		is_saving_mode
		and is_instance_valid(create_new_save_button)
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
