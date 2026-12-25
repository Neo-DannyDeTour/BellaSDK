## End-to-end GUT tests verifying SaveLoadPanel, SaveSlot, SaveManager disk I/O,
## and saveable autoload persistence/reset across loads.
class_name TestSaveLoadE2E
extends GutTest

const SAVE_LOAD_PANEL_SCENE: PackedScene = preload("res://ui/save_load_panel.tscn")


## Minimal saveable scene node for verifying state restoration alongside autoloads.
class MockSceneNode:
	extends Node

	## Arbitrary serialized integer value.
	var hp: int = 100

	## Returns serialized state dictionary.
	func get_save_data() -> Dictionary:
		return {"hp": hp}

	## Restores serialized state dictionary.
	func load_save_data(data: Dictionary) -> void:
		hp = int(data.get("hp", 100))


## Mock parent menu tracking whether SaveLoadPanel refreshes LoadGame visibility.
class MockMainMenuParent:
	extends Control

	## Count of _check_game_context invocations.
	var context_check_count: int = 0
	## Simulated LoadGame button visibility based on SaveManager.has_saves().
	var load_button_visible: bool = true

	## Mirrors MainMenu._check_game_context() save availability check.
	func _check_game_context() -> void:
		context_check_count += 1
		load_button_visible = SaveManager.has_saves()


## Clears save files and resets persistent autoload state before each test.
func before_each() -> void:
	_clear_saves_directory()
	KeycardSystem.reset_inventory()
	SaveManager.last_checkpoint_pos = Vector3.ZERO
	Global.clear_cache()


## Cleans up save files and resets persistent autoload state after each test.
func after_each() -> void:
	_clear_saves_directory()
	KeycardSystem.reset_inventory()
	SaveManager.last_checkpoint_pos = Vector3.ZERO
	Global.clear_cache()


## Removes all files inside SaveManager.SAVES_DIR for deterministic test isolation.
func _clear_saves_directory() -> void:
	if not DirAccess.dir_exists_absolute(SaveManager.SAVES_DIR):
		DirAccess.make_dir_absolute(SaveManager.SAVES_DIR)
		return
	var dir: DirAccess = DirAccess.open(SaveManager.SAVES_DIR)
	if not dir:
		return
	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		if not dir.current_is_dir():
			DirAccess.remove_absolute(SaveManager.SAVES_DIR + file_name)
		file_name = dir.get_next()
	dir.list_dir_end()


## Instantiates SaveLoadPanel under a parent node and registers autofree cleanup.
func _create_panel(parent_node: Node = null) -> Panel:
	var panel: Panel = SAVE_LOAD_PANEL_SCENE.instantiate() as Panel
	assert_not_null(panel, "SaveLoadPanel scene must instantiate cleanly.")
	if is_instance_valid(parent_node):
		parent_node.add_child(panel)
	else:
		add_child_autofree(panel)
	return panel


## Verifies SaveLoadPanel lists .dat/.meta saves via SaveSlot sorted by favorite and timestamp.
func test_panel_lists_saves_sorted_by_favorite_and_timestamp() -> void:
	SaveManager.create_save("Older Normal", false, "1001", false)
	await SaveManager.save_completed
	SaveManager.create_save("Newer Normal", false, "1002", false)
	await SaveManager.save_completed
	SaveManager.create_save("Favorite Slot", true, "1000", false)
	await SaveManager.save_completed

	# Set deterministic timestamps on disk while preserving valid checksums.
	_rewrite_meta_timestamp("1001", "2026-01-01T10:00:00")
	_rewrite_meta_timestamp("1002", "2026-01-02T10:00:00")
	_rewrite_meta_timestamp("1000", "2025-12-31T10:00:00")

	var panel: Panel = _create_panel()
	panel.call(&"set_mode", false)
	panel.visible = true

	var title_lbl: Label = panel.get_node("%SaveLoadTitle") as Label
	var create_btn: Button = panel.get_node("%CreateNewSaveButton") as Button
	var list_box: VBoxContainer = panel.get_node("%SaveListContainer") as VBoxContainer

	assert_eq(title_lbl.text, "LOAD GAME", "Load mode must set LOAD GAME title.")
	assert_false(create_btn.visible, "Load mode must hide CreateNewSaveButton.")
	assert_eq(list_box.get_child_count(), 3, "Panel must render one SaveSlot per .dat/.meta save.")

	var slot0: SaveSlot = list_box.get_child(0) as SaveSlot
	var slot1: SaveSlot = list_box.get_child(1) as SaveSlot
	var slot2: SaveSlot = list_box.get_child(2) as SaveSlot
	assert_not_null(slot0)
	assert_not_null(slot1)
	assert_not_null(slot2)

	assert_eq(slot0.name_input.text, "Favorite Slot", "Favorite slot must sort first.")
	assert_eq(slot1.name_input.text, "Newer Normal", "Newer timestamp must sort before older.")
	assert_eq(slot2.name_input.text, "Older Normal", "Older timestamp must sort last.")
	assert_eq(slot0.action_button.text, "Load", "Load mode slots must show Load button.")


## Verifies CreateNewSaveButton writes a .dat/.meta save and refreshes the list on save_completed.
func test_create_new_save_button_persists_and_refreshes_list() -> void:
	var parent_menu: MockMainMenuParent = MockMainMenuParent.new()
	add_child_autofree(parent_menu)
	var panel: Panel = _create_panel(parent_menu)

	panel.call(&"set_mode", true)
	panel.visible = true

	var title_lbl: Label = panel.get_node("%SaveLoadTitle") as Label
	var create_btn: Button = panel.get_node("%CreateNewSaveButton") as Button
	var list_box: VBoxContainer = panel.get_node("%SaveListContainer") as VBoxContainer

	assert_eq(title_lbl.text, "SAVE GAME", "Save mode must set SAVE GAME title.")
	assert_true(create_btn.visible, "Save mode must show CreateNewSaveButton.")
	assert_eq(list_box.get_child_count(), 0, "Initially no save slots should exist.")

	create_btn.pressed.emit()
	await SaveManager.save_completed

	assert_true(SaveManager.has_saves(), "CreateNewSaveButton must create a .dat save on disk.")
	assert_eq(list_box.get_child_count(), 1, "Panel must refresh and show the new SaveSlot.")
	var created_slot: SaveSlot = list_box.get_child(0) as SaveSlot
	assert_not_null(created_slot)
	assert_eq(
		created_slot.action_button.text,
		"Overwrite",
		"Save mode slots must display Overwrite action."
	)
	assert_gt(
		parent_menu.context_check_count, 0, "Parent menu context should refresh on save_completed."
	)


## Verifies renaming, favoriting, and overwriting a slot via SaveSlot signals.
func test_slot_rename_favorite_and_overwrite() -> void:
	var node: MockSceneNode = MockSceneNode.new()
	node.name = "OverwriteNode"
	node.hp = 50
	node.add_to_group("saveable")
	add_child_autofree(node)

	SaveManager.create_save("Initial Name", false, "slot_edit", false)
	await SaveManager.save_completed

	var meta_path: String = SaveManager.SAVES_DIR + "save_slot_edit.meta"
	var before_meta: Dictionary = _read_json_file(meta_path)
	var original_checksum: String = str(before_meta.get("checksum", ""))
	var original_level: String = str(before_meta.get("level_path", ""))

	var panel: Panel = _create_panel()
	panel.call(&"set_mode", true)
	panel.visible = true

	var list_box: VBoxContainer = panel.get_node("%SaveListContainer") as VBoxContainer
	assert_eq(list_box.get_child_count(), 1)
	var slot: SaveSlot = list_box.get_child(0) as SaveSlot
	assert_not_null(slot)

	# Rename and favorite via SaveSlot UI signals.
	slot.name_input.text = "Boss Room"
	slot.fav_button.button_pressed = true
	slot.fav_button.toggled.emit(true)

	var after_meta: Dictionary = _read_json_file(meta_path)
	assert_eq(str(after_meta.get("name", "")), "Boss Room")
	assert_true(bool(after_meta.get("is_favorite", false)))
	assert_eq(
		str(after_meta.get("checksum", "")),
		original_checksum,
		"Renaming/favoriting must preserve checksum."
	)
	assert_eq(
		str(after_meta.get("level_path", "")),
		original_level,
		"Renaming/favoriting must preserve level_path."
	)

	# Overwrite the slot with updated node state (confirming the overwrite dialog).
	slot = list_box.get_child(0) as SaveSlot
	assert_not_null(slot)
	node.hp = 88
	slot.action_button.pressed.emit()
	assert_true(bool(panel.call(&"has_open_dialog")), "Overwrite must open confirmation dialog.")
	panel.call(&"_on_overwrite_confirmed")
	await SaveManager.save_completed

	assert_eq(SaveManager.get_all_saves().size(), 1, "Overwrite must not create a duplicate slot.")
	node.hp = 10
	await SaveManager.load_save_game(SaveManager.SAVES_DIR + "save_slot_edit")
	assert_eq(node.hp, 88, "Overwritten slot must persist updated node state.")


## Verifies deleting a slot removes .dat, .meta, and .webp and hides LoadGame when empty.
func test_delete_slot_removes_all_files_and_updates_menu_context() -> void:
	SaveManager.create_save("Delete Me", false, "slot_del", false)
	await SaveManager.save_completed

	var base_path: String = SaveManager.SAVES_DIR + "save_slot_del"
	var thumb: Image = Image.create(4, 4, false, Image.FORMAT_RGBA8)
	thumb.fill(Color(0.2, 0.4, 0.8, 1.0))
	assert_eq(thumb.save_webp(base_path + ".webp"), OK, "Test thumbnail .webp must save cleanly.")

	var parent_menu: MockMainMenuParent = MockMainMenuParent.new()
	add_child_autofree(parent_menu)
	var panel: Panel = _create_panel(parent_menu)
	panel.call(&"set_mode", false)
	panel.visible = true

	var list_box: VBoxContainer = panel.get_node("%SaveListContainer") as VBoxContainer
	assert_eq(list_box.get_child_count(), 1)
	var slot: SaveSlot = list_box.get_child(0) as SaveSlot
	assert_not_null(slot)
	assert_not_null(slot.thumbnail.texture, "SaveSlot must load the companion .webp thumbnail.")

	slot.delete_button.pressed.emit()
	assert_true(bool(panel.call(&"has_open_dialog")), "Delete must open confirmation dialog.")
	panel.call(&"_on_delete_confirmed")
	await get_tree().process_frame

	assert_false(FileAccess.file_exists(base_path + ".dat"), ".dat must be deleted.")
	assert_false(FileAccess.file_exists(base_path + ".meta"), ".meta must be deleted.")
	assert_false(FileAccess.file_exists(base_path + ".webp"), ".webp must be deleted.")
	assert_eq(list_box.get_child_count(), 0, "Deleted slot must be removed from SaveListContainer.")
	assert_false(SaveManager.has_saves(), "No saves should remain after deleting the last slot.")
	assert_false(
		parent_menu.load_button_visible,
		"MainMenu context must hide LoadGame when the last save is deleted."
	)


## Verifies SaveManager.delete_save awaits an in-flight write before removing slot files.
func test_delete_save_awaits_in_flight_write() -> void:
	var sid: String = "inflight_del_" + str(Time.get_ticks_usec())
	var base_path: String = SaveManager.SAVES_DIR + "save_" + sid

	SaveManager.create_save("Inflight", false, sid, false)
	var deleted: bool = SaveManager.delete_save(base_path)

	assert_true(deleted, "delete_save should succeed after awaiting the active write.")
	assert_false(FileAccess.file_exists(base_path + ".dat"), ".dat must not remain after delete.")
	assert_false(FileAccess.file_exists(base_path + ".meta"), ".meta must not remain after delete.")


## Verifies autoload state (KeycardSystem, SaveManager.last_checkpoint_pos, Global.cached_data)
## persists across saves, clears stale values on load, and notifies keycard HUD listeners.
func test_autoload_persistence_and_stale_state_reset_on_load() -> void:
	assert_true(KeycardSystem.is_in_group("saveable"), "KeycardSystem must be in saveable group.")
	assert_true(SaveManager.is_in_group("saveable"), "SaveManager must be in saveable group.")

	KeycardSystem.add_card(&"blue_card")
	SaveManager.last_checkpoint_pos = Vector3(12.5, 3.0, -7.25)
	SaveManager.create_save("Earlier Slot", false, "slot_earlier", false)
	await SaveManager.save_completed

	# Mutate runtime autoloads with stale post-save progress.
	KeycardSystem.add_card(&"red_card")
	SaveManager.last_checkpoint_pos = Vector3(99.0, 88.0, 77.0)
	Global.cache_value(&"stale_flag", "should_be_cleared")

	var used_cards: Array[StringName] = []
	var picked_cards: Array[StringName] = []
	var on_used: Callable = func(card_id: StringName) -> void: used_cards.append(card_id)
	var on_picked: Callable = func(card_id: StringName) -> void: picked_cards.append(card_id)
	KeycardSystem.card_used.connect(on_used)
	KeycardSystem.card_picked_up.connect(on_picked)

	await SaveManager.load_save_game(SaveManager.SAVES_DIR + "save_slot_earlier")

	KeycardSystem.card_used.disconnect(on_used)
	KeycardSystem.card_picked_up.disconnect(on_picked)

	assert_true(
		KeycardSystem.has_card(&"blue_card"), "Earlier slot keycard must be restored on load."
	)
	assert_false(
		KeycardSystem.has_card(&"red_card"),
		"Stale keycard acquired after save must be cleared on load."
	)
	assert_true(
		used_cards.has(&"red_card"),
		"KeycardSystem must emit card_used for cleared stale cards so HUD updates."
	)
	assert_true(
		picked_cards.has(&"blue_card"),
		"KeycardSystem must emit card_picked_up for restored cards so HUD updates."
	)
	assert_eq(
		SaveManager.last_checkpoint_pos,
		Vector3(12.5, 3.0, -7.25),
		"SaveManager.last_checkpoint_pos must be restored from the loaded slot."
	)
	assert_true(Global.cached_data.is_empty(), "Global.cached_data must be cleared on save load.")
	assert_null(Global.get_cached_value(&"stale_flag"))


## Verifies loading a legacy save without /root/KeycardSystem or /root/SaveManager entries
## resets autoload state to clean defaults while still restoring scene nodes.
func test_legacy_save_without_autoload_keys_resets_autoloads() -> void:
	var scene_node: MockSceneNode = MockSceneNode.new()
	scene_node.name = "LegacySceneNode"
	scene_node.hp = 100
	add_child_autofree(scene_node)

	var base_path: String = SaveManager.SAVES_DIR + "save_legacy_01"
	var dat_path: String = base_path + ".dat"
	var meta_path: String = base_path + ".meta"

	var legacy_state: Dictionary = {str(scene_node.get_path()): {"hp": 42}}
	var enc_file: FileAccess = FileAccess.open_encrypted_with_pass(
		dat_path, FileAccess.WRITE, SaveManager.ENCRYPTION_KEY
	)
	assert_not_null(enc_file)
	enc_file.store_var(legacy_state)
	enc_file.close()

	var checksum: String = SaveManager.compute_file_sha256(dat_path)
	var meta_file: FileAccess = FileAccess.open(meta_path, FileAccess.WRITE)
	assert_not_null(meta_file)
	(
		meta_file
		. store_string(
			(
				JSON
				. stringify(
					{
						"name": "Legacy Save",
						"timestamp": "2025-01-01T00:00:00",
						"is_favorite": false,
						"level_path": "",
						"checksum": checksum,
					}
				)
			)
		)
	)
	meta_file.close()

	# Seed dirty autoload state before loading the legacy save.
	KeycardSystem.add_card(&"stale_legacy_card")
	SaveManager.last_checkpoint_pos = Vector3(5.0, 6.0, 7.0)
	Global.cache_value(&"legacy_stale_cache", 999)

	await SaveManager.load_save_game(base_path)

	assert_eq(scene_node.hp, 42, "Legacy save must still restore scene node state.")
	assert_true(
		KeycardSystem.get_inventory().is_empty(),
		"Loading a legacy save without KeycardSystem entry must clear _inventory."
	)
	assert_eq(
		SaveManager.last_checkpoint_pos,
		Vector3.ZERO,
		"Loading a legacy save without SaveManager entry must reset last_checkpoint_pos."
	)
	assert_true(
		Global.cached_data.is_empty(), "Loading a legacy save must clear Global.cached_data."
	)


## Helper to read a JSON file into a Dictionary.
func _read_json_file(path: String) -> Dictionary:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if not file:
		return {}
	var text: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	return parsed if parsed is Dictionary else {}


## Helper to rewrite the timestamp field in an existing save .meta file.
func _rewrite_meta_timestamp(save_id: String, new_timestamp: String) -> void:
	var meta_path: String = SaveManager.SAVES_DIR + "save_" + save_id + ".meta"
	var data: Dictionary = _read_json_file(meta_path)
	data["timestamp"] = new_timestamp
	var file: FileAccess = FileAccess.open(meta_path, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(data))
		file.close()
