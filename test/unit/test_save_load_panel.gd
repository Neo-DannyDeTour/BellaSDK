## Unit tests verifying [SaveLoadPanel] wiring with [SaveSlot] and [SaveManager].
class_name TestSaveLoadPanel
extends GutTest

## Preloaded SaveLoadPanel scene under test.
const SAVE_LOAD_PANEL_SCENE: PackedScene = preload("res://ui/save_load_panel.tscn")


## Minimal parent node simulating MainMenu._check_game_context() callback.
class MockMainMenuParent:
	extends Node

	## Count of times _check_game_context was invoked.
	var check_context_calls: int = 0

	## Tracks game context refreshes triggered by SaveLoadPanel.
	func _check_game_context() -> void:
		check_context_calls += 1


## SaveLoadPanel instance under test.
var _panel: Panel = null

## Mock parent tracking MainMenu context refresh calls.
var _mock_parent: MockMainMenuParent = null

## Save IDs created during each test for clean teardown.
var _created_save_ids: Array[String] = []

## Snapshot of pre-existing save files in user://saves/ before test isolation.
var _backup_dir: String = ""


## Isolates user://saves/ and instantiates a fresh SaveLoadPanel before each test.
func before_each() -> void:
	_created_save_ids.clear()
	_backup_existing_saves()
	_mock_parent = MockMainMenuParent.new()
	add_child_autofree(_mock_parent)
	_panel = SAVE_LOAD_PANEL_SCENE.instantiate() as Panel
	_mock_parent.add_child(_panel)
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Cleans up created saves and restores any pre-existing user saves.
func after_each() -> void:
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await get_tree().process_frame
	_clear_saves_dir()
	_restore_existing_saves()
	_panel = null
	_mock_parent = null


## Moves pre-existing user://saves/ files into a temporary backup folder.
func _backup_existing_saves() -> void:
	_backup_dir = "user://saves_backup_" + str(Time.get_ticks_usec()) + "/"
	var user_dir: DirAccess = DirAccess.open("user://")
	if not user_dir:
		return
	if not user_dir.dir_exists("saves"):
		user_dir.make_dir("saves")
	user_dir.make_dir(_backup_dir.replace("user://", "").trim_suffix("/"))
	var saves_dir: DirAccess = DirAccess.open(SaveManager.SAVES_DIR)
	if not saves_dir:
		return
	saves_dir.list_dir_begin()
	var fname: String = saves_dir.get_next()
	while fname != "":
		if not saves_dir.current_is_dir():
			DirAccess.rename_absolute(SaveManager.SAVES_DIR + fname, _backup_dir + fname)
		fname = saves_dir.get_next()
	saves_dir.list_dir_end()


## Deletes all files currently inside user://saves/.
func _clear_saves_dir() -> void:
	var saves_dir: DirAccess = DirAccess.open(SaveManager.SAVES_DIR)
	if not saves_dir:
		return
	saves_dir.list_dir_begin()
	var fname: String = saves_dir.get_next()
	while fname != "":
		if not saves_dir.current_is_dir():
			saves_dir.remove(fname)
		fname = saves_dir.get_next()
	saves_dir.list_dir_end()


## Restores pre-existing user://saves/ files from the backup folder.
func _restore_existing_saves() -> void:
	if _backup_dir.is_empty():
		return
	var bdir: DirAccess = DirAccess.open(_backup_dir)
	if bdir:
		bdir.list_dir_begin()
		var fname: String = bdir.get_next()
		while fname != "":
			if not bdir.current_is_dir():
				DirAccess.rename_absolute(_backup_dir + fname, SaveManager.SAVES_DIR + fname)
			fname = bdir.get_next()
		bdir.list_dir_end()
		DirAccess.remove_absolute(_backup_dir)
	_backup_dir = ""


## Helper creating a valid encrypted save slot on disk via SaveManager.
func _create_disk_save(save_id: String, display_name: String, is_fav: bool) -> String:
	_created_save_ids.append(save_id)
	SaveManager.create_save(display_name, is_fav, save_id, false)
	await SaveManager.save_completed
	return SaveManager.SAVES_DIR + "save_" + save_id


## Verifies open_save_mode displays SAVE GAME, + CREATE NEW SAVE, and Overwrite slots.
func test_open_save_mode_shows_header_create_button_and_overwrite_slots() -> void:
	await _create_disk_save("1001", "Generator Room", false)

	_panel.call(&"open_save_mode")

	var title_lbl: Label = _panel.get_node("%SaveLoadTitle") as Label
	var create_btn: Button = _panel.get_node("%CreateNewSaveButton") as Button
	var list_box: VBoxContainer = _panel.get_node("%SaveListContainer") as VBoxContainer

	assert_true(_panel.visible, "Panel should become visible in save mode.")
	assert_eq(title_lbl.text, "SAVE GAME", "Title must be SAVE GAME in save mode.")
	assert_true(create_btn.visible, "+ CREATE NEW SAVE button must be visible in save mode.")
	assert_eq(list_box.get_child_count(), 1, "Should instantiate 1 SaveSlot.")

	var slot: SaveSlot = list_box.get_child(0) as SaveSlot
	assert_not_null(slot, "Child should be a SaveSlot instance.")
	assert_eq(slot.action_button.text, "Overwrite", "Action button must read Overwrite.")


## Verifies open_load_mode displays LOAD GAME, hides create button, and shows Load slots.
func test_open_load_mode_shows_header_hides_create_button_and_shows_load_slots() -> void:
	await _create_disk_save("1002", "Lobby Checkpoint", true)

	_panel.call(&"open_load_mode")

	var title_lbl: Label = _panel.get_node("%SaveLoadTitle") as Label
	var create_btn: Button = _panel.get_node("%CreateNewSaveButton") as Button
	var list_box: VBoxContainer = _panel.get_node("%SaveListContainer") as VBoxContainer

	assert_true(_panel.visible, "Panel should become visible in load mode.")
	assert_eq(title_lbl.text, "LOAD GAME", "Title must be LOAD GAME in load mode.")
	assert_false(create_btn.visible, "+ CREATE NEW SAVE button must be hidden in load mode.")
	assert_eq(list_box.get_child_count(), 1, "Should instantiate 1 SaveSlot.")

	var slot: SaveSlot = list_box.get_child(0) as SaveSlot
	assert_not_null(slot, "Child should be a SaveSlot instance.")
	assert_eq(slot.action_button.text, "Load", "Action button must read Load.")
	assert_true(slot.fav_button.button_pressed, "Favorite state must be preserved.")


## Verifies renaming and toggling favorite persists via SaveManager and reorders favorites.
func test_rename_and_favorite_persist_and_reorder_favorites_to_top() -> void:
	await _create_disk_save("2001", "Older Slot", false)
	await _create_disk_save("2002", "Newer Slot", false)

	_panel.call(&"open_load_mode")
	var list_box: VBoxContainer = _panel.get_node("%SaveListContainer") as VBoxContainer
	assert_eq(list_box.get_child_count(), 2)

	# Newer Slot (2002) is first; Older Slot (2001) is second.
	var second_slot: SaveSlot = list_box.get_child(1) as SaveSlot
	assert_eq(second_slot.name_input.text, "Older Slot")

	# Rename and favorite the older slot.
	second_slot.meta_updated.emit("2001", "Renamed Favorite", true)

	# Favorites must reorder to index 0 and persist to disk.
	var reordered_first: SaveSlot = list_box.get_child(0) as SaveSlot
	assert_eq(
		reordered_first.name_input.text,
		"Renamed Favorite",
		"Favorited slot must move to the top with updated name."
	)
	assert_true(reordered_first.fav_button.button_pressed, "Top slot must remain favorited.")

	var disk_saves: Array[Dictionary] = SaveManager.get_all_saves()
	assert_eq(str(disk_saves[0].get("name", "")), "Renamed Favorite")
	assert_true(bool(disk_saves[0].get("is_favorite", false)))


## Verifies clicking Delete opens confirmation, cancel keeps files, and confirm deletes all files.
func test_delete_requires_confirmation_and_cancel_leaves_files_untouched() -> void:
	var base_path: String = await _create_disk_save("3001", "Delete Me", false)
	var thumb_img: Image = Image.create(4, 4, false, Image.FORMAT_RGBA8)
	thumb_img.fill(Color(0.2, 0.1, 0.1, 1.0))
	assert_eq(thumb_img.save_webp(base_path + ".webp"), OK, "Test WebP thumbnail should save.")

	_panel.call(&"open_load_mode")
	var list_box: VBoxContainer = _panel.get_node("%SaveListContainer") as VBoxContainer
	var dialog: ConfirmationDialog = _panel.get_node("%ConfirmActionDialog") as ConfirmationDialog
	var empty_lbl: Label = _panel.get_node("%EmptyStateLabel") as Label
	var slot: SaveSlot = list_box.get_child(0) as SaveSlot
	assert_not_null(slot.thumbnail.texture, "SaveSlot should load the WebP thumbnail texture.")

	# Trigger delete -> must show dialog and NOT delete files yet.
	slot.delete_button.pressed.emit()
	assert_true(dialog.visible, "Confirmation dialog must open before deleting.")
	assert_true(FileAccess.file_exists(base_path + ".dat"), "File must remain before confirm.")

	# Cancel -> files stay untouched.
	dialog.canceled.emit()
	dialog.hide()
	assert_true(FileAccess.file_exists(base_path + ".dat"), "Cancel must leave .dat untouched.")
	assert_true(FileAccess.file_exists(base_path + ".meta"), "Cancel must leave .meta untouched.")

	# Trigger delete again and confirm -> removes .dat, .meta, .webp, shows empty state, notifies menu.
	slot.delete_button.pressed.emit()
	dialog.confirmed.emit()
	dialog.hide()

	assert_false(FileAccess.file_exists(base_path + ".dat"), "Confirm must delete .dat.")
	assert_false(FileAccess.file_exists(base_path + ".meta"), "Confirm must delete .meta.")
	assert_false(FileAccess.file_exists(base_path + ".webp"), "Confirm must delete .webp.")
	assert_eq(list_box.get_child_count(), 0, "Slot list must be empty after deleting last save.")
	assert_true(empty_lbl.visible, "Empty-state label must be shown when no saves remain.")
	assert_gt(
		_mock_parent.check_context_calls,
		0,
		"MainMenu._check_game_context must be called after deleting a save."
	)


## Verifies Overwrite in save mode requires confirmation and cancel leaves disk untouched.
func test_overwrite_requires_confirmation_and_cancel_leaves_files_untouched() -> void:
	var base_path: String = await _create_disk_save("4001", "Original Slot", false)
	var before_hash: String = SaveManager.compute_file_sha256(base_path + ".dat")

	_panel.call(&"open_save_mode")
	var list_box: VBoxContainer = _panel.get_node("%SaveListContainer") as VBoxContainer
	var dialog: ConfirmationDialog = _panel.get_node("%ConfirmActionDialog") as ConfirmationDialog
	var slot: SaveSlot = list_box.get_child(0) as SaveSlot

	slot.action_button.pressed.emit()
	assert_true(dialog.visible, "Confirmation dialog must open before overwriting.")
	assert_true(
		dialog.dialog_text.contains("Original Slot"),
		"Confirmation dialog should name the target save."
	)

	dialog.canceled.emit()
	dialog.hide()
	var after_hash: String = SaveManager.compute_file_sha256(base_path + ".dat")
	assert_eq(after_hash, before_hash, "Canceling overwrite must leave .dat file untouched.")


## Verifies tampered .dat triggers load_failed, keeps paused & cursor visible, and shows banner.
func test_corrupted_dat_shows_error_banner_and_keeps_paused_and_cursor_visible() -> void:
	var base_path: String = await _create_disk_save("5001", "Corrupted Slot", false)

	# Tamper with .dat file bytes.
	var dat_path: String = base_path + ".dat"
	var rf: FileAccess = FileAccess.open(dat_path, FileAccess.READ)
	var bytes: PackedByteArray = rf.get_buffer(rf.get_length())
	rf.close()
	bytes[bytes.size() - 1] = bytes[bytes.size() - 1] ^ 0xFF
	var wf: FileAccess = FileAccess.open(dat_path, FileAccess.WRITE)
	wf.store_buffer(bytes)
	wf.close()

	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_panel.call(&"open_load_mode")

	watch_signals(SaveManager)
	var list_box: VBoxContainer = _panel.get_node("%SaveListContainer") as VBoxContainer
	var slot: SaveSlot = list_box.get_child(0) as SaveSlot
	slot.action_button.pressed.emit()
	await SaveManager.load_failed

	assert_push_warning("Checksum mismatch", "Tampered save must log checksum warning.")
	assert_signal_emitted(SaveManager, "load_failed")
	assert_true(_panel.visible, "SaveLoadPanel must remain visible after load failure.")
	assert_true(get_tree().paused, "Game must remain paused after load failure.")
	assert_eq(
		Input.mouse_mode,
		Input.MOUSE_MODE_VISIBLE,
		"Mouse cursor must remain visible after load failure."
	)

	var banner: Control = _panel.get_node("%StatusBanner") as Control
	var status_lbl: Label = _panel.get_node("%StatusLabel") as Label
	assert_true(banner.visible, "Error banner must be visible on load_failed.")
	assert_false(status_lbl.text.is_empty(), "Error banner must contain actionable text.")


## Verifies CreateNewSaveButton disables while saving and recovers on save_failed/save_completed.
func test_create_new_save_button_disables_while_saving_and_handles_failure() -> void:
	_panel.call(&"open_save_mode")
	var create_btn: Button = _panel.get_node("%CreateNewSaveButton") as Button
	var banner: Control = _panel.get_node("%StatusBanner") as Control
	assert_false(create_btn.disabled, "Create button should start enabled.")

	_panel.call(&"_set_save_in_progress", true)
	assert_true(create_btn.disabled, "Create button must disable while save is in progress.")

	SaveManager.save_failed.emit("Disk full.")
	assert_false(create_btn.disabled, "Create button must re-enable after save_failed.")
	assert_true(banner.visible, "Error banner must be shown when save_failed fires.")

	SaveManager.save_completed.emit()
	assert_false(banner.visible, "Error banner must clear after save_completed fires.")
