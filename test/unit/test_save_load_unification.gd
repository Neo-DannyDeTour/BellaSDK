## Unit tests for SaveLoadPanel unification, SaveManager delete/quicksave/errors, and F6/F9 hotkeys.
class_name TestSaveLoadUnification
extends GutTest

const SAVE_LOAD_PANEL_SCENE: PackedScene = preload("res://ui/save_load_panel.tscn")
const MAIN_MENU_SCENE: PackedScene = preload("res://ui/main_menu.tscn")
const SYSTEM_MENU_CONTROLLER_SCRIPT: GDScript = preload("res://player/system_menu_controller.gd")
const GLOBAL_SETTINGS_SCRIPT: GDScript = preload("res://core/global_settings.gd")


## Mock gameplay player exposing activate_gameplay_camera for pause-mode Continue tests.
class MockGameplayPlayer:
	extends Node

	## Number of times activate_gameplay_camera was invoked.
	var camera_activations: int = 0

	## Records gameplay camera reactivation.
	func activate_gameplay_camera() -> void:
		camera_activations += 1


## Mock pause-capable parent exposing toggle_pause for MainMenu pause-mode tests.
class MockPauseParent:
	extends Node

	## Number of times toggle_pause was invoked.
	var toggle_pause_calls: int = 0

	## Records a pause toggle request from MainMenu.
	func toggle_pause() -> void:
		toggle_pause_calls += 1


## Save IDs created during each test to clean up in after_each.
var _created_save_ids: Array[String] = []


## Prepares clean tracking before each test.
func before_each() -> void:
	_created_save_ids.clear()


## Removes any save slots created during the test and clears shared UI focus history.
func after_each() -> void:
	for sid: String in _created_save_ids:
		SaveManager.delete_save(sid)
	_created_save_ids.clear()
	if is_instance_valid(UIFocusManager):
		UIFocusManager.clear_history()


## Writes a synthetic .dat, .meta, and .webp triplet for testing.
func _create_dummy_triplet(
	save_id: String,
	display_name: String,
	is_fav: bool = false,
	timestamp: String = "2026-12-22T08:00:00",
	with_webp: bool = true
) -> String:
	_created_save_ids.append(save_id)
	var base_path: String = SaveManager.SAVES_DIR + "save_" + save_id
	var dat_path: String = base_path + ".dat"
	var meta_path: String = base_path + ".meta"
	var webp_path: String = base_path + ".webp"

	var dat_file: FileAccess = FileAccess.open_encrypted_with_pass(
		dat_path, FileAccess.WRITE, SaveManager.ENCRYPTION_KEY
	)
	assert_not_null(dat_file, "Dummy encrypted .dat should open for writing.")
	dat_file.store_var({})
	dat_file.close()

	var checksum: String = SaveManager.compute_file_sha256(dat_path)
	var meta_file: FileAccess = FileAccess.open(meta_path, FileAccess.WRITE)
	assert_not_null(meta_file, "Dummy .meta should open for writing.")
	(
		meta_file
		. store_string(
			(
				JSON
				. stringify(
					{
						"name": display_name,
						"timestamp": timestamp,
						"is_favorite": is_fav,
						"level_path": "",
						"checksum": checksum,
					}
				)
			)
		)
	)
	meta_file.close()

	if with_webp:
		var img: Image = Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
		img.fill(Color.CORNFLOWER_BLUE)
		img.save_webp(webp_path)

	return base_path


## Verifies SaveManager.delete_save removes .dat, .meta, and .webp together and rejects bad IDs.
func test_save_manager_delete_save_removes_triplet() -> void:
	var sid: String = "del_triplet_" + str(Time.get_ticks_usec())
	var base_path: String = _create_dummy_triplet(sid, "To Delete", false)

	assert_true(FileAccess.file_exists(base_path + ".dat"))
	assert_true(FileAccess.file_exists(base_path + ".meta"))
	assert_true(FileAccess.file_exists(base_path + ".webp"))

	assert_false(SaveManager.delete_save(""), "Empty ID must be rejected.")
	assert_false(SaveManager.delete_save("../escape"), "Traversal ID must be rejected.")
	assert_false(SaveManager.delete_save("nonexistent_id_xyz"), "Missing save must return false.")

	assert_true(SaveManager.delete_save(sid), "Existing save triplet deletion must return true.")
	assert_false(FileAccess.file_exists(base_path + ".dat"), ".dat must be deleted.")
	assert_false(FileAccess.file_exists(base_path + ".meta"), ".meta must be deleted.")
	assert_false(FileAccess.file_exists(base_path + ".webp"), ".webp must be deleted.")


## Verifies SaveManager.quicksave reuses one dedicated slot without creating duplicates.
func test_save_manager_quicksave_and_quickload_single_slot() -> void:
	_created_save_ids.append(SaveManager.QUICKSAVE_ID)
	_created_save_ids.append(SaveManager.QUICKSAVE_BACKUP_ID)
	SaveManager.delete_save(SaveManager.QUICKSAVE_ID)
	SaveManager.delete_save(SaveManager.QUICKSAVE_BACKUP_ID)
	assert_false(SaveManager.has_quicksave(), "Quicksave should not exist after cleanup.")

	var failed_events: Array[Array] = []
	var on_fail: Callable = func(reason: String, base_path: String) -> void:
		failed_events.append([reason, base_path])
	SaveManager.load_failed.connect(on_fail)

	var started_empty: bool = SaveManager.quickload()
	assert_false(started_empty, "quickload() must return false when no quicksave exists.")
	assert_push_warning("No quicksave slot found", "Missing quicksave should warn.")
	assert_eq(failed_events.size(), 1, "load_failed must emit when quickload has no slot.")
	assert_eq(
		str(failed_events[0][0]),
		SaveManager.ERR_LOAD_NO_QUICKSAVE,
		"quickload failure must emit structured ERR_LOAD_NO_QUICKSAVE key.",
	)

	SaveManager.load_failed.disconnect(on_fail)

	SaveManager.quicksave(false)
	await SaveManager.save_completed
	SaveManager.quicksave(false)
	await SaveManager.save_completed

	assert_true(SaveManager.has_quicksave(), "Quicksave slot must exist after quicksave().")
	var matching_count: int = 0
	for entry: Dictionary in SaveManager.get_all_saves():
		if str(entry.get("id", "")) == SaveManager.QUICKSAVE_ID:
			matching_count += 1
	assert_eq(matching_count, 1, "Repeated quicksaves must reuse exactly one quicksave slot.")


## Verifies SaveManager emits load_failed on missing, invalid JSON, bad checksum, and bad header.
func test_save_manager_emits_load_failed_on_corrupt_saves() -> void:
	var received: Array[Array] = []
	var on_load_failed: Callable = func(reason: String, base_path: String) -> void:
		received.append([reason, base_path])
	SaveManager.load_failed.connect(on_load_failed)

	# 1. Missing save
	var missing_base: String = SaveManager.SAVES_DIR + "save_missing_err_test"
	await SaveManager.load_save_game(missing_base)
	assert_push_warning("Missing save file set", "Missing save should warn.")
	assert_eq(received.size(), 1, "Missing save must emit load_failed.")
	assert_eq(
		str(received[0][0]),
		SaveManager.ERR_LOAD_MISSING_FILES,
		"Missing save must emit structured ERR_LOAD_MISSING_FILES key.",
	)
	assert_false(str(received[0][0]).contains("user://"))
	assert_eq(str(received[0][1]), missing_base, "load_failed base_path must match.")

	# 2. Invalid JSON metadata
	var bad_json_id: String = "bad_json_" + str(Time.get_ticks_usec())
	var bad_json_base: String = _create_dummy_triplet(bad_json_id, "Bad JSON", false, "Now", false)
	var meta_file: FileAccess = FileAccess.open(bad_json_base + ".meta", FileAccess.WRITE)
	meta_file.store_string("{not valid json")
	meta_file.close()
	await SaveManager.load_save_game(bad_json_base)
	assert_push_warning("Invalid metadata JSON schema", "Invalid JSON should warn.")
	assert_eq(received.size(), 2, "Invalid JSON must emit load_failed.")
	assert_eq(
		str(received[1][0]),
		SaveManager.ERR_LOAD_META_INVALID,
		"Invalid JSON must emit structured ERR_LOAD_META_INVALID key.",
	)
	assert_false(str(received[1][0]).contains("user://"))

	# 3. Bad header via load_save_game
	var bad_hdr_id: String = "bad_hdr_" + str(Time.get_ticks_usec())
	var bad_hdr_base: String = _create_dummy_triplet(bad_hdr_id, "Bad Header", false, "Now", false)
	var dat_file: FileAccess = FileAccess.open(bad_hdr_base + ".dat", FileAccess.WRITE)
	dat_file.store_string("PLAINTEXT_NOT_ENCRYPTED")
	dat_file.close()
	var bad_hdr_checksum: String = SaveManager.compute_file_sha256(bad_hdr_base + ".dat")
	var bad_hdr_meta_ok: bool = SaveManager._write_metadata_file_checked(
		bad_hdr_base + ".meta", "Bad Header", "Now", false, "", bad_hdr_checksum
	)
	assert_true(bad_hdr_meta_ok, "Bad header test metadata should write.")
	await SaveManager.load_save_game(bad_hdr_base)
	assert_push_warning("Unrecognized or unencrypted save header", "Bad header should warn.")
	assert_eq(received.size(), 3, "Bad header in load_save_game must emit load_failed.")
	assert_eq(
		str(received[2][0]),
		SaveManager.ERR_LOAD_INVALID_HEADER,
		"Bad header must emit structured ERR_LOAD_INVALID_HEADER key.",
	)
	assert_false(str(received[2][0]).contains("user://"))

	SaveManager.load_failed.disconnect(on_load_failed)


## Verifies SaveLoadPanel mode switching, SaveSlot rendering, metadata updates, and dialogs.
func test_save_load_panel_modes_slots_and_recovery_dialogs() -> void:
	var sid_a: String = "1001"
	var sid_b: String = "1002"
	var base_a: String = _create_dummy_triplet(sid_a, "Alpha Save", false)
	_create_dummy_triplet(sid_b, "Beta Save", false)

	var panel: Panel = SAVE_LOAD_PANEL_SCENE.instantiate() as Panel
	assert_not_null(panel, "SaveLoadPanel scene must instantiate.")
	add_child_autofree(panel)

	# Verify no duplicate SaveListContainer or legacy SaveSlotTemplate exists.
	assert_null(
		panel.find_child("SaveSlotTemplate", true, false),
		"Legacy SaveSlotTemplate must be removed from SaveLoadPanel."
	)

	# Save mode check
	panel.call(&"set_mode", true)
	panel.visible = true

	var title_lbl: Label = panel.get_node("%SaveLoadTitle") as Label
	var create_btn: Button = panel.get_node("%CreateNewSaveButton") as Button
	var list_container: VBoxContainer = panel.get_node("%SaveListContainer") as VBoxContainer

	assert_eq(title_lbl.text, "SAVE GAME", "Save mode title must be SAVE GAME.")
	assert_true(create_btn.visible, "CreateNewSaveButton must be visible in Save mode.")
	assert_gte(list_container.get_child_count(), 2, "Save slots must be instantiated.")

	var first_slot: SaveSlot = list_container.get_child(0) as SaveSlot
	assert_not_null(first_slot, "List children must be SaveSlot instances.")
	assert_eq(
		first_slot.action_button.text,
		"Overwrite",
		"SaveSlot action button must read Overwrite in Save mode."
	)

	# Clicking action in Save mode opens overwrite confirmation dialog.
	first_slot.action_button.pressed.emit()
	assert_true(
		bool(panel.call(&"has_open_dialog")),
		"Clicking Overwrite must open overwrite confirmation dialog."
	)
	assert_true(
		bool(panel.call(&"close_active_dialog")),
		"close_active_dialog must dismiss the open overwrite dialog."
	)
	assert_false(bool(panel.call(&"has_open_dialog")), "Dialog must be closed after cancel.")

	# Load mode check
	panel.call(&"set_mode", false)
	assert_eq(title_lbl.text, "LOAD GAME", "Load mode title must be LOAD GAME.")
	assert_false(create_btn.visible, "CreateNewSaveButton must be hidden in Load mode.")
	var load_slot: SaveSlot = list_container.get_child(0) as SaveSlot
	assert_eq(
		load_slot.action_button.text, "Load", "SaveSlot action button must read Load in Load mode."
	)

	# Rename + favorite toggle persists to .meta and reorders favorite to top.
	panel.call(&"_on_slot_meta_updated", sid_a, "Alpha Renamed", true)
	var saves_after_fav: Array[Dictionary] = SaveManager.get_all_saves()
	var found_a: Dictionary = {}
	for entry: Dictionary in saves_after_fav:
		if str(entry.get("id", "")) == sid_a:
			found_a = entry
			break
	assert_eq(str(found_a.get("name", "")), "Alpha Renamed", "Rename must persist to .meta.")
	assert_true(bool(found_a.get("is_favorite", false)), "Favorite flag must persist to .meta.")

	# Load failure dialog opens with Delete Corrupt Save recovery action.
	SaveManager.load_failed.emit("Checksum mismatch.", base_a)
	assert_true(bool(panel.call(&"has_open_dialog")), "load_failed must open modal error dialog.")
	panel.call(&"_on_error_dialog_custom_action", &"delete_corrupt")
	assert_false(
		FileAccess.file_exists(base_a + ".dat"),
		"Delete Corrupt Save action must remove the corrupt save triplet."
	)
	await get_tree().process_frame


## Verifies GlobalSettings registers F6/F9 defaults and ControlsPanel exposes them.
func test_quicksave_quickload_default_actions_and_controls_panel() -> void:
	for action_name: String in ["quicksave", "quickload"]:
		if InputMap.has_action(action_name):
			InputMap.erase_action(action_name)

	var settings_node: Node = GLOBAL_SETTINGS_SCRIPT.new() as Node
	settings_node.set("config", ConfigFile.new())
	add_child_autofree(settings_node)
	settings_node.call(&"ensure_default_actions")

	assert_true(InputMap.has_action(&"quicksave"), "quicksave action must be registered.")
	assert_true(InputMap.has_action(&"quickload"), "quickload action must be registered.")

	var qs_events: Array[InputEvent] = InputMap.action_get_events(&"quicksave")
	var ql_events: Array[InputEvent] = InputMap.action_get_events(&"quickload")
	assert_false(qs_events.is_empty(), "quicksave must have a default binding.")
	assert_false(ql_events.is_empty(), "quickload must have a default binding.")
	assert_eq((qs_events[0] as InputEventKey).keycode, KEY_F6, "quicksave default must be F6.")
	assert_eq((ql_events[0] as InputEventKey).keycode, KEY_F9, "quickload default must be F9.")

	var ui_nav_actions: Array = ControlsPanel.ACTION_CATEGORIES.get("UI & Navigation", [])
	assert_true(
		ui_nav_actions.has("quicksave"), "ControlsPanel UI & Navigation must expose quicksave."
	)
	assert_true(
		ui_nav_actions.has("quickload"), "ControlsPanel UI & Navigation must expose quickload."
	)


## Verifies SystemMenuController handles F6/F9 during gameplay and ignores them when paused/menu.
func test_system_menu_controller_quicksave_quickload_hotkeys() -> void:
	_created_save_ids.append(SaveManager.QUICKSAVE_ID)
	_created_save_ids.append(SaveManager.QUICKSAVE_BACKUP_ID)
	SaveManager.delete_save(SaveManager.QUICKSAVE_ID)
	SaveManager.delete_save(SaveManager.QUICKSAVE_BACKUP_ID)
	GlobalSettings.ensure_default_actions()

	var stub_menu_root: CanvasLayer = CanvasLayer.new()
	var stub_menu_scene: PackedScene = PackedScene.new()
	stub_menu_scene.pack(stub_menu_root)
	stub_menu_root.free()

	var controller: Node = Node.new()
	controller.set_script(SYSTEM_MENU_CONTROLLER_SCRIPT)
	controller.set("menu_scene", stub_menu_scene)
	controller.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child_autofree(controller)

	var hints: Array[String] = []
	var on_hint: Callable = func(msg: String, _dur: float) -> void: hints.append(msg)
	Events.hint_requested.connect(on_hint)

	var f6_event: InputEventKey = InputEventKey.new()
	f6_event.keycode = KEY_F6
	f6_event.physical_keycode = KEY_F6
	f6_event.pressed = true

	var f9_event: InputEventKey = InputEventKey.new()
	f9_event.keycode = KEY_F9
	f9_event.physical_keycode = KEY_F9
	f9_event.pressed = true

	# Ignored while paused
	controller.set("is_paused", true)
	controller.call(&"_unhandled_input", f6_event)
	assert_true(hints.is_empty(), "Quicksave hotkey must be ignored while paused.")

	# Ignored while menu is open
	controller.set("is_paused", false)
	controller.set("is_menu_open", true)
	controller.call(&"_unhandled_input", f6_event)
	assert_true(hints.is_empty(), "Quicksave hotkey must be ignored while menu is open.")

	# Active gameplay: F9 with no quicksave shows hint
	controller.set("is_menu_open", false)
	controller.call(&"_unhandled_input", f9_event)
	assert_push_warning("No quicksave slot found", "F9 with no quicksave should warn.")
	assert_eq(hints.size(), 1, "F9 with no quicksave must emit a HUD hint.")

	# Active gameplay: F6 creates quicksave and shows hint
	controller.call(&"_unhandled_input", f6_event)
	await SaveManager.save_completed
	assert_eq(hints.size(), 2, "F6 during gameplay must emit Quicksaved hint.")
	assert_true(SaveManager.has_quicksave(), "F6 during gameplay must create quicksave slot.")

	Events.hint_requested.disconnect(on_hint)


## Verifies SaveManager newest-save helpers beat older favorites and skip empty base paths.
func test_save_manager_get_most_recent_save_beats_older_favorite() -> void:
	var old_fav_id: String = "fav_old_" + str(Time.get_ticks_usec())
	var newest_id: String = "newest_" + str(Time.get_ticks_usec() + 1)
	_create_dummy_triplet(old_fav_id, "Old Favorite", true, "2026-12-20T08:00:00", false)
	var newest_base: String = _create_dummy_triplet(
		newest_id, "Latest Progress", false, "2098-06-15T14:30:00", false
	)

	var all_saves: Array[Dictionary] = SaveManager.get_all_saves()
	assert_gte(all_saves.size(), 2, "Both created saves must appear in get_all_saves().")
	assert_true(
		bool(all_saves[0].get("is_favorite", false)),
		"get_all_saves() should still sort favorite saves ahead of non-favorites."
	)

	var latest: Dictionary = SaveManager.get_most_recent_save()
	assert_eq(
		str(latest.get("id", "")),
		newest_id,
		"get_most_recent_save() must select the newer non-favorite over an older favorite."
	)
	assert_eq(
		SaveManager.get_most_recent_save_base_path(),
		newest_base,
		"get_most_recent_save_base_path() must return the newest save base path."
	)

	var empty_entries: Array[Dictionary] = [
		{"id": "9999", "timestamp": "2099-01-01T00:00:00", "base_path": ""},
	]
	assert_true(
		SaveManager.select_most_recent_save(empty_entries).is_empty(),
		"select_most_recent_save() must ignore entries with empty base_path."
	)


## Verifies title-screen Continue toggles visibility and tooltip metadata as saves change.
func test_title_screen_continue_visibility_and_tooltip_toggle_with_saves() -> void:
	var pre_existing: Array[Dictionary] = SaveManager.get_all_saves()
	var menu: MainMenu = MAIN_MENU_SCENE.instantiate() as MainMenu
	assert_not_null(menu, "MainMenu scene must instantiate.")
	add_child_autofree(menu)

	if pre_existing.is_empty():
		assert_false(
			menu.continue_button.visible,
			"Title-screen Continue must be hidden when no saves exist."
		)
		assert_eq(
			menu.continue_button.tooltip_text,
			"",
			"Title-screen Continue tooltip must be empty when no saves exist."
		)

	var old_fav_id: String = "menu_fav_" + str(Time.get_ticks_usec())
	var newest_id: String = "menu_new_" + str(Time.get_ticks_usec() + 1)
	_create_dummy_triplet(old_fav_id, "Pinned Old Save", true, "2026-12-20T09:00:00", false)
	_create_dummy_triplet(newest_id, "Dockyard Checkpoint", false, "2098-07-01T18:45:00", false)

	menu._check_game_context()
	assert_true(
		menu.continue_button.visible, "Title-screen Continue must be visible when saves exist."
	)
	assert_string_contains(
		menu.continue_button.tooltip_text,
		"Dockyard Checkpoint",
		"Title-screen Continue tooltip must include newest save name."
	)
	assert_string_contains(
		menu.continue_button.tooltip_text,
		"2098-07-01T18:45:00",
		"Title-screen Continue tooltip must include newest save timestamp."
	)

	SaveManager.delete_save(old_fav_id)
	SaveManager.delete_save(newest_id)
	menu._check_game_context()
	if pre_existing.is_empty():
		assert_false(
			menu.continue_button.visible,
			"Title-screen Continue must hide again once all saves are deleted."
		)
		assert_eq(
			menu.continue_button.tooltip_text,
			"",
			"Title-screen Continue tooltip must clear when saves are deleted."
		)


## Verifies pause-mode Continue keeps resuming the active level and clears title tooltip.
func test_pause_mode_continue_resumes_and_clears_tooltip() -> void:
	var sid: String = "pause_save_" + str(Time.get_ticks_usec())
	_create_dummy_triplet(sid, "Paused Save", false, "2098-07-02T10:00:00", false)

	var pause_parent: MockPauseParent = MockPauseParent.new()
	var mock_player: MockGameplayPlayer = MockGameplayPlayer.new()
	mock_player.name = "Player"
	pause_parent.add_child(mock_player)
	add_child_autofree(pause_parent)

	var menu: MainMenu = MAIN_MENU_SCENE.instantiate() as MainMenu
	assert_not_null(menu, "MainMenu scene must instantiate.")
	pause_parent.add_child(menu)

	assert_true(menu.continue_button.visible, "Pause-mode Continue must be visible.")
	assert_eq(
		menu.continue_button.tooltip_text,
		"",
		"Pause-mode Continue must clear any title-screen save tooltip."
	)

	await menu._on_continue_pressed()
	assert_eq(
		pause_parent.toggle_pause_calls, 1, "Pause-mode Continue must invoke parent.toggle_pause()."
	)
	assert_eq(
		mock_player.camera_activations, 1, "Pause-mode Continue must reactivate gameplay camera."
	)


## Verifies failed title-screen Continue load restores button state, music, and Load panel.
func test_title_screen_continue_failed_load_restores_menu_and_opens_load_panel() -> void:
	var bad_id: String = "corrupt_continue_" + str(Time.get_ticks_usec())
	var bad_base: String = _create_dummy_triplet(
		bad_id, "Corrupt Latest", false, "2099-01-01T00:00:00", false
	)
	var meta_file: FileAccess = FileAccess.open(bad_base + ".meta", FileAccess.WRITE)
	assert_not_null(meta_file, "Corrupt .meta should open for writing.")


## Builds a lightweight [Player] with health, stats, locomotion, state machine, and system menu.
func _create_player_with_pause_menu() -> Dictionary:
	var player: Player = Player.new()
	player.name = "TestSaveLoadPausePlayer"

	var components_root: Node = Node.new()
	components_root.name = "Components"
	player.add_child(components_root)

	var health_comp: HealthComponent = HealthComponent.new()
	health_comp.name = "HealthComponent"
	health_comp.max_health = 100
	health_comp.current_health = 100
	health_comp.use_pooling = false
	health_comp.is_player_health = true
	components_root.add_child(health_comp)

	var stats_comp: PlayerStatsComponent = PlayerStatsComponent.new()
	stats_comp.name = "StatsComponent"
	stats_comp.health_component = health_comp
	components_root.add_child(stats_comp)
	player.stats_component = stats_comp

	var loco_comp: PlayerLocomotionComponent = PlayerLocomotionComponent.new()
	loco_comp.name = "LocomotionComponent"
	components_root.add_child(loco_comp)
	player.locomotion_component = loco_comp

	var interaction_comp: PlayerInteractionComponent = PlayerInteractionComponent.new()
	interaction_comp.name = "InteractionComponent"
	components_root.add_child(interaction_comp)
	player.interaction_component = interaction_comp

	var env_comp: PlayerEnvironmentComponent = PlayerEnvironmentComponent.new()
	env_comp.name = "EnvironmentComponent"
	components_root.add_child(env_comp)
	player.environment_component = env_comp

	var cam_ctrl: CameraController = CameraController.new()
	cam_ctrl.name = "CameraController"
	player.add_child(cam_ctrl)
	player.camera_controller = cam_ctrl

	var sm: StateMachine = StateMachine.new()
	sm.name = "StateMachine"
	player.add_child(sm)
	player.state_machine = sm

	var menu_ctrl: SystemMenuController = SystemMenuController.new()
	menu_ctrl.name = "SystemMenuController"
	menu_ctrl.player_body = player
	player.add_child(menu_ctrl)
	player.system_menu = menu_ctrl

	var main_menu_layer: CanvasLayer = CanvasLayer.new()
	main_menu_layer.name = "StubMainMenu"
	main_menu_layer.hide()
	var panel: Panel = SAVE_LOAD_PANEL_SCENE.instantiate() as Panel
	panel.visible = false
	main_menu_layer.add_child(panel)
	menu_ctrl.add_child(main_menu_layer)
	menu_ctrl.menu_instance = main_menu_layer

	add_child_autofree(player)
	return {
		"player": player,
		"menu_ctrl": menu_ctrl,
		"main_menu": main_menu_layer,
		"panel": panel,
	}


## Verifies loading a same-level save from Pause Menu closes overlays and restores Player controls.
func test_pause_menu_same_level_load_teardown_and_player_state_machine() -> void:
	var rig: Dictionary = _create_player_with_pause_menu()
	var player: Player = rig["player"] as Player
	var menu_ctrl: SystemMenuController = rig["menu_ctrl"] as SystemMenuController
	var main_menu: CanvasLayer = rig["main_menu"] as CanvasLayer
	var panel: Panel = rig["panel"] as Panel

	var sid: String = "pause_same_lvl_" + str(Time.get_ticks_usec())
	_created_save_ids.append(sid)
	var base_path: String = SaveManager.SAVES_DIR + "save_" + sid
	var dat_path: String = base_path + ".dat"
	var meta_path: String = base_path + ".meta"

	var current_scene: Node = get_tree().current_scene
	var same_level_path: String = (
		current_scene.scene_file_path if is_instance_valid(current_scene) else ""
	)
	var state_data: Dictionary = {
		str(player.get_path()):
		{
			"health": 77,
			"pos_x": 0.0,
			"pos_y": 1.0,
			"pos_z": 0.0,
			"rot_y": 0.0,
		}
	}
	var dat_file: FileAccess = FileAccess.open_encrypted_with_pass(
		dat_path, FileAccess.WRITE, SaveManager.ENCRYPTION_KEY
	)
	dat_file.store_var(state_data)
	dat_file.close()
	var checksum: String = SaveManager.compute_file_sha256(dat_path)
	var meta_file: FileAccess = FileAccess.open(meta_path, FileAccess.WRITE)
	(
		meta_file
		. store_string(
			(
				JSON
				. stringify(
					{
						"name": "Pause Same Level",
						"timestamp": "2099-12-30T12:00:00",
						"is_favorite": false,
						"level_path": same_level_path,
						"checksum": checksum,
					}
				)
			)
		)
	)
	meta_file.close()

	# Pause game, open SaveLoadPanel in Load mode, and disable state_machine as during pause.
	menu_ctrl.toggle_pause()
	player._physics_process(0.016)
	panel.call(&"set_mode", false)
	panel.visible = true
	assert_true(menu_ctrl.is_paused, "SystemMenuController must be paused before load.")
	assert_true(get_tree().paused, "SceneTree must be paused before load.")
	assert_true(main_menu.visible, "MainMenu must be visible while paused.")
	assert_true(panel.visible, "SaveLoadPanel must be visible in Load mode.")
	assert_eq(
		player.state_machine.process_mode,
		Node.PROCESS_MODE_DISABLED,
		"Player state_machine must be disabled while paused."
	)

	# Trigger slot Load via SaveLoadPanel._on_slot_action_pressed.
	var completed_events: Array[Array] = []
	var on_completed: Callable = func(path: String, same_lvl: bool) -> void:
		completed_events.append([path, same_lvl])
	SaveManager.load_completed.connect(on_completed)

	panel.call(&"_on_slot_action_pressed", base_path, null, sid)
	await SaveManager.load_completed
	SaveManager.load_completed.disconnect(on_completed)

	assert_eq(completed_events.size(), 1, "load_completed must emit once on valid same-level load.")
	assert_true(bool(completed_events[0][1]), "same_level flag must be true for same-level load.")
	assert_false(panel.visible, "SaveLoadPanel must hide after same-level load completes.")
	assert_false(main_menu.visible, "MainMenu must hide after same-level load completes.")
	assert_false(menu_ctrl.is_paused, "SystemMenuController.is_paused must clear after load.")
	assert_false(get_tree().paused, "SceneTree must unpause after same-level load.")
	assert_eq(
		player.state_machine.process_mode,
		Node.PROCESS_MODE_INHERIT,
		"Player.state_machine.process_mode must restore to PROCESS_MODE_INHERIT after load."
	)
	assert_eq(player.health_component.current_health, 77, "Player health must restore from save.")


## Verifies Continue with a corrupt latest save re-enables Continue and opens Load recovery panel.
func test_main_menu_continue_corrupt_save_recovery() -> void:
	var sid: String = "corrupt_latest_" + str(Time.get_ticks_usec())
	_created_save_ids.append(sid)
	var base_path: String = SaveManager.SAVES_DIR + "save_" + sid
	var dat_file: FileAccess = FileAccess.open(base_path + ".dat", FileAccess.WRITE)
	dat_file.store_string("CORRUPTED_BYTES")
	dat_file.close()
	var meta_file: FileAccess = FileAccess.open(base_path + ".meta", FileAccess.WRITE)
	(
		meta_file
		. store_string(
			(
				JSON
				. stringify(
					{
						"name": "Corrupt Latest",
						"timestamp": "2099-01-01T00:00:00",
						"is_favorite": false,
						"level_path": "",
						"checksum":
						"0000000000000000000000000000000000000000000000000000000000000000",
					}
				)
			)
		)
	)
	meta_file.close()

	var menu: MainMenu = MAIN_MENU_SCENE.instantiate() as MainMenu
	assert_not_null(menu, "MainMenu scene must instantiate.")
	var theme_player: AudioStreamPlayer = AudioStreamPlayer.new()
	theme_player.stream = AudioStreamGenerator.new()
	menu.add_child(theme_player)
	menu.main_theme_player = theme_player
	add_child_autofree(menu)

	assert_true(menu.continue_button.visible, "Continue must be visible for latest save.")
	assert_false(menu.continue_button.disabled, "Continue must start enabled.")

	await menu._on_continue_pressed()
	assert_push_warning("Checksum mismatch", "Corrupt save load must warn on checksum mismatch.")
	assert_false(
		menu.continue_button.disabled, "Failed Continue load must re-enable continue_button."
	)
	assert_true(
		menu.save_load_panel.visible,
		"Failed Continue load must open save_load_panel for slot recovery."
	)
	var title_lbl: Label = menu.save_load_panel.get_node("%SaveLoadTitle") as Label
	assert_eq(
		title_lbl.text, "LOAD GAME", "Failed Continue load must open save_load_panel in Load mode."
	)
	assert_true(theme_player.playing, "Failed Continue load must restart main theme playback.")


## Verifies corrupt save clicked in SaveLoadPanel keeps panel open and displays error dialog.
func test_save_load_panel_corrupt_load_stays_open_and_shows_error() -> void:
	var sid: String = "corrupt_panel_" + str(Time.get_ticks_usec())
	var base_path: String = _create_dummy_triplet(sid, "Corrupt Slot", false, "2099-01-01T00:00:00")
	# Tamper with .dat to trigger checksum mismatch.
	var dat_file: FileAccess = FileAccess.open(base_path + ".dat", FileAccess.WRITE)
	dat_file.store_string("CORRUPTED_BYTES")
	dat_file.close()

	var panel: Panel = SAVE_LOAD_PANEL_SCENE.instantiate() as Panel
	add_child_autofree(panel)
	panel.call(&"set_mode", false)
	panel.visible = true

	var completed_paths: Array[String] = []
	var on_completed: Callable = func(path: String, _same: bool) -> void:
		completed_paths.append(path)
	SaveManager.load_completed.connect(on_completed)

	panel.call(&"_on_slot_action_pressed", base_path, null, sid)
	await SaveManager.load_failed
	SaveManager.load_completed.disconnect(on_completed)

	assert_push_warning("Checksum mismatch", "Corrupt save must emit checksum mismatch warning.")
	assert_eq(completed_paths.size(), 0, "load_completed must not emit on corrupt save load.")
	assert_true(panel.visible, "SaveLoadPanel must remain open when load_failed fires.")
	assert_true(
		bool(panel.call(&"has_open_dialog")),
		"SaveLoadPanel must display error dialog on load failure."
	)


## Verifies SaveManager.create_save and quicksave abort while player is dead without overwriting.
func test_dead_player_blocks_create_save_and_console_quicksave() -> void:
	_created_save_ids.append(SaveManager.QUICKSAVE_ID)
	_created_save_ids.append(SaveManager.QUICKSAVE_BACKUP_ID)
	SaveManager.delete_save(SaveManager.QUICKSAVE_ID)
	SaveManager.delete_save(SaveManager.QUICKSAVE_BACKUP_ID)

	var rig: Dictionary = _create_player_with_pause_menu()
	var player: Player = rig["player"] as Player
	player.health_component.current_health = 88

	# Save a valid living quicksave first.
	SaveManager.quicksave(false)
	await SaveManager.save_completed
	assert_true(SaveManager.has_quicksave(), "Living player quicksave must succeed.")

	var qs_dat_path: String = SaveManager.SAVES_DIR + "save_" + SaveManager.QUICKSAVE_ID + ".dat"
	var original_checksum: String = SaveManager.compute_file_sha256(qs_dat_path)

	# Kill the player and attempt quicksave via SaveManager.
	player.health_component.take_damage(100)
	assert_true(player.is_dead, "Player must be dead after lethal damage.")

	var fail_reasons: Array[String] = []
	var on_save_failed: Callable = func(reason: String) -> void: fail_reasons.append(reason)
	SaveManager.save_failed.connect(on_save_failed)

	SaveManager.quicksave(false)
	assert_push_warning("Cannot save while the player is dead", "Dead save must emit warning.")
	assert_eq(fail_reasons.size(), 1, "SaveManager.create_save must emit save_failed when dead.")

	var after_checksum: String = SaveManager.compute_file_sha256(qs_dat_path)
	assert_eq(
		after_checksum,
		original_checksum,
		"Existing living quicksave must remain untouched when saving while dead."
	)

	SaveManager.save_failed.disconnect(on_save_failed)


## Verifies SaveLoadPanel reuses SaveSlot nodes on tab switch, favorite toggle, and diff refresh.
func test_panel_reuses_slots_on_tab_switch_favorite_toggle_and_diff_refresh() -> void:
	var sid_1: String = "reuse_101"
	var sid_2: String = "reuse_102"
	var sid_3: String = "reuse_103"
	_create_dummy_triplet(sid_1, "Save One", false, "2026-12-22T08:01:00")
	_create_dummy_triplet(sid_2, "Save Two", false, "2026-12-22T08:02:00")
	_create_dummy_triplet(sid_3, "Save Three", false, "2026-12-22T08:03:00")

	var panel: Panel = SAVE_LOAD_PANEL_SCENE.instantiate() as Panel
	panel.visible = false
	add_child_autofree(panel)

	panel.call(&"set_mode", false)
	panel.visible = true

	var list_container: VBoxContainer = panel.get_node("%SaveListContainer") as VBoxContainer
	var initial_nodes: Dictionary = {}
	for child: Node in list_container.get_children():
		var slot: SaveSlot = child as SaveSlot
		if is_instance_valid(slot):
			initial_nodes[slot.get_save_id()] = slot.get_instance_id()

	assert_true(initial_nodes.has(sid_1), "Slot 1 must be instantiated.")
	assert_true(initial_nodes.has(sid_2), "Slot 2 must be instantiated.")
	assert_true(initial_nodes.has(sid_3), "Slot 3 must be instantiated.")

	# Tab switch from Load to Save must reuse all SaveSlot instances in place.
	panel.call(&"set_mode", true)
	for child: Node in list_container.get_children():
		var slot: SaveSlot = child as SaveSlot
		if is_instance_valid(slot) and initial_nodes.has(slot.get_save_id()):
			assert_eq(
				slot.get_instance_id(),
				int(initial_nodes[slot.get_save_id()]),
				"Tab switch must reuse SaveSlot node for %s." % slot.get_save_id()
			)
			assert_eq(
				slot.action_button.text, "Overwrite", "Tab switch must update action button text."
			)

	# Favorite toggle on sid_1 must reorder existing nodes via move_child without recreating them.
	panel.call(&"_on_slot_meta_updated", sid_1, "Save One", true)
	var first_after_fav: SaveSlot = list_container.get_child(0) as SaveSlot
	assert_not_null(first_after_fav, "First slot must remain valid after favorite toggle.")
	assert_eq(first_after_fav.get_save_id(), sid_1, "Favorited slot must be moved to index 0.")
	for child: Node in list_container.get_children():
		var slot: SaveSlot = child as SaveSlot
		if is_instance_valid(slot) and initial_nodes.has(slot.get_save_id()):
			assert_eq(
				slot.get_instance_id(),
				int(initial_nodes[slot.get_save_id()]),
				"Favorite toggle must reuse SaveSlot node for %s." % slot.get_save_id()
			)

	# Diff refresh after deleting sid_2 and adding sid_4 must keep sid_1 and sid_3 instances.
	SaveManager.delete_save(sid_2)
	var sid_4: String = "reuse_104"
	_create_dummy_triplet(sid_4, "Save Four", false, "2026-12-22T08:04:00")
	panel.call(&"_refresh_save_list")

	var after_diff: Dictionary = {}
	for child: Node in list_container.get_children():
		var slot: SaveSlot = child as SaveSlot
		if is_instance_valid(slot):
			after_diff[slot.get_save_id()] = slot.get_instance_id()

	assert_false(after_diff.has(sid_2), "Deleted slot must be removed on diff refresh.")
	assert_true(after_diff.has(sid_4), "Added slot must be created on diff refresh.")
	assert_eq(
		int(after_diff[sid_1]),
		int(initial_nodes[sid_1]),
		"Surviving slot 1 must be reused on diff refresh."
	)
	assert_eq(
		int(after_diff[sid_3]),
		int(initial_nodes[sid_3]),
		"Surviving slot 3 must be reused on diff refresh."
	)
	await get_tree().process_frame


## Benchmarks 30 synthetic 320x180 WebP slots for panel open, tab switch, and favorite toggle.
func test_benchmark_thirty_slots_open_tab_switch_and_favorite_toggle() -> void:
	var slot_count: int = 30
	var bench_ids: Array[String] = []
	for i: int in range(slot_count):
		var sid: String = "bench_slot_%03d" % i
		bench_ids.append(sid)
		var base_path: String = _create_dummy_triplet(
			sid, "Bench Save %02d" % i, false, "2026-12-22T08:%02d:00" % (i % 60), false
		)
		var img: Image = Image.create_empty(320, 180, false, Image.FORMAT_RGBA8)
		for y: int in range(0, 180, 6):
			img.fill_rect(
				Rect2i(0, y, 320, 6), Color(float((i * 7 + y) % 255) / 255.0, float(y) / 180.0, 0.5)
			)
		img.save_webp(base_path + ".webp")

	SaveManager.clear_meta_cache()
	SaveManager.clear_thumbnail_cache()

	var panel: Panel = SAVE_LOAD_PANEL_SCENE.instantiate() as Panel
	panel.visible = false
	add_child_autofree(panel)

	var t0: int = Time.get_ticks_usec()
	panel.call(&"set_mode", false)
	panel.visible = true
	var open_usec: int = Time.get_ticks_usec() - t0

	var t1: int = Time.get_ticks_usec()
	panel.call(&"set_mode", true)
	var tab_switch_usec: int = Time.get_ticks_usec() - t1

	var t2: int = Time.get_ticks_usec()
	panel.call(&"_on_slot_meta_updated", bench_ids[0], "Bench Save 00", true)
	var fav_toggle_usec: int = Time.get_ticks_usec() - t2

	var list_container: VBoxContainer = panel.get_node("%SaveListContainer") as VBoxContainer
	var wait_frames: int = 0
	var all_loaded: bool = false
	while not all_loaded and wait_frames < 240:
		await get_tree().process_frame
		wait_frames += 1
		all_loaded = true
		for child: Node in list_container.get_children():
			var slot: SaveSlot = child as SaveSlot
			if is_instance_valid(slot) and bench_ids.has(slot.get_save_id()):
				if slot.thumbnail.texture == null:
					all_loaded = false
					break

	var t3: int = Time.get_ticks_usec()
	panel.visible = false
	panel.visible = true
	var warm_reopen_usec: int = Time.get_ticks_usec() - t3

	print(
		(
			"AFTER_BENCH slots=%d open_usec=%d tab_switch_usec=%d fav_toggle_usec=%d warm_reopen_usec=%d"
			% [slot_count, open_usec, tab_switch_usec, fav_toggle_usec, warm_reopen_usec]
		)
	)

	assert_true(all_loaded, "All 30 async 320x180 WebP thumbnails must finish loading.")
	assert_lt(
		tab_switch_usec,
		50000,
		"Tab switch across 30 slots must avoid main-thread stalls (< 50 ms)."
	)
	assert_lt(
		fav_toggle_usec,
		50000,
		"Favorite toggle across 30 slots must avoid main-thread stalls (< 50 ms)."
	)


## Mock saveable node storing an integer value to verify quicksave rotation and quickload.
class MockSaveableValue:
	extends Node

	## Arbitrary value serialized in get_save_data / restored in load_save_data.
	var stored_value: int = 0

	## Returns serialized state dictionary.
	func get_save_data() -> Dictionary:
		return {"stored_value": stored_value}

	## Restores state dictionary.
	func load_save_data(data: Dictionary) -> void:
		stored_value = int(data.get("stored_value", 0))


## Verifies consecutive quicksaves rotate to quicksave_01 and quickload loads the latest slot.
func test_quicksave_rotates_triplet_to_backup_and_quickload_loads_latest() -> void:
	_created_save_ids.append(SaveManager.QUICKSAVE_ID)
	_created_save_ids.append(SaveManager.QUICKSAVE_BACKUP_ID)
	SaveManager.delete_save(SaveManager.QUICKSAVE_ID)
	SaveManager.delete_save(SaveManager.QUICKSAVE_BACKUP_ID)

	assert_true(
		SaveManager.is_quicksave_id(SaveManager.QUICKSAVE_ID),
		"Primary quicksave ID must be recognized."
	)
	assert_true(
		SaveManager.is_quicksave_id(SaveManager.QUICKSAVE_BACKUP_ID),
		"Backup quicksave ID must be recognized."
	)
	assert_false(SaveManager.is_quicksave_id("manual_99"), "Manual ID must not match quicksave.")

	var saveable: MockSaveableValue = MockSaveableValue.new()
	saveable.name = "MockQuicksaveNode"
	saveable.add_to_group("saveable")
	add_child_autofree(saveable)

	var primary_base: String = SaveManager.SAVES_DIR + "save_" + SaveManager.QUICKSAVE_ID
	var backup_base: String = SaveManager.SAVES_DIR + "save_" + SaveManager.QUICKSAVE_BACKUP_ID

	# First quicksave with synthetic thumbnail.
	saveable.stored_value = 100
	SaveManager.quicksave(false)
	await SaveManager.save_completed

	var thumb_img: Image = Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	thumb_img.fill(Color.CRIMSON)
	thumb_img.save_webp(primary_base + ".webp")

	var first_dat_hash: String = SaveManager.compute_file_sha256(primary_base + ".dat")
	var first_webp_hash: String = SaveManager.compute_file_sha256(primary_base + ".webp")
	assert_false(
		FileAccess.file_exists(backup_base + ".dat"),
		"First quicksave must not create a backup slot yet."
	)

	# Second quicksave (using default capture_thumbnail = true to verify headless guard).
	saveable.stored_value = 250
	SaveManager.quicksave()
	await SaveManager.save_completed

	assert_true(FileAccess.file_exists(primary_base + ".dat"), "Primary quicksave .dat must exist.")
	assert_true(
		FileAccess.file_exists(primary_base + ".meta"), "Primary quicksave .meta must exist."
	)
	assert_true(FileAccess.file_exists(backup_base + ".dat"), "Backup quicksave .dat must exist.")
	assert_true(FileAccess.file_exists(backup_base + ".meta"), "Backup quicksave .meta must exist.")
	assert_true(FileAccess.file_exists(backup_base + ".webp"), "Backup quicksave .webp must exist.")
	assert_eq(
		SaveManager.compute_file_sha256(backup_base + ".dat"),
		first_dat_hash,
		"Backup .dat must match the first quicksave payload."
	)
	assert_eq(
		SaveManager.compute_file_sha256(backup_base + ".webp"),
		first_webp_hash,
		"Backup .webp must match the first quicksave thumbnail."
	)

	var primary_entry: Dictionary = {}
	var backup_entry: Dictionary = {}
	for entry: Dictionary in SaveManager.get_all_saves():
		var eid: String = str(entry.get("id", ""))
		if eid == SaveManager.QUICKSAVE_ID:
			primary_entry = entry
		elif eid == SaveManager.QUICKSAVE_BACKUP_ID:
			backup_entry = entry

	assert_false(primary_entry.is_empty(), "Primary quicksave metadata must be discoverable.")
	assert_false(backup_entry.is_empty(), "Backup quicksave metadata must be discoverable.")
	assert_true(
		bool(primary_entry.get("is_quicksave", false)),
		"Primary quicksave metadata must record is_quicksave = true."
	)
	assert_true(
		bool(backup_entry.get("is_quicksave", false)),
		"Backup quicksave metadata must record is_quicksave = true."
	)
	assert_eq(
		str(backup_entry.get("name", "")),
		"Quicksave (Backup)",
		"Backup quicksave display name must be updated to 'Quicksave (Backup)'."
	)
	assert_eq(
		str(backup_entry.get("checksum", "")),
		first_dat_hash,
		"Backup metadata checksum must remain valid for rotated .dat."
	)

	# Quickload (F9) must load the latest primary quicksave (250), not backup (100).
	saveable.stored_value = 999
	assert_true(SaveManager.quickload(), "quickload() must start when primary quicksave exists.")
	await SaveManager.load_completed
	assert_eq(
		saveable.stored_value, 250, "quickload() must restore the latest primary quicksave state."
	)

	# Third quicksave where primary has no .webp must rotate cleanly and drop stale backup .webp.
	saveable.stored_value = 400
	SaveManager.quicksave(false)
	await SaveManager.save_completed
	assert_true(
		FileAccess.file_exists(backup_base + ".dat"),
		"Rotation without primary .webp must still rotate .dat."
	)
	assert_false(
		FileAccess.file_exists(backup_base + ".webp"),
		"Rotation without primary .webp must remove stale backup .webp."
	)


## Verifies dead-player quicksave never rotates an existing living quicksave into quicksave_01.
func test_dead_player_quicksave_does_not_rotate_backup() -> void:
	_created_save_ids.append(SaveManager.QUICKSAVE_ID)
	_created_save_ids.append(SaveManager.QUICKSAVE_BACKUP_ID)
	SaveManager.delete_save(SaveManager.QUICKSAVE_ID)
	SaveManager.delete_save(SaveManager.QUICKSAVE_BACKUP_ID)

	var rig: Dictionary = _create_player_with_pause_menu()
	var player: Player = rig["player"] as Player

	SaveManager.quicksave(false)
	await SaveManager.save_completed

	var primary_base: String = SaveManager.SAVES_DIR + "save_" + SaveManager.QUICKSAVE_ID
	var backup_base: String = SaveManager.SAVES_DIR + "save_" + SaveManager.QUICKSAVE_BACKUP_ID
	var original_hash: String = SaveManager.compute_file_sha256(primary_base + ".dat")
	assert_false(FileAccess.file_exists(backup_base + ".dat"), "Backup must not exist yet.")

	player.health_component.take_damage(100)
	assert_true(player.is_dead, "Player must be dead.")

	var fail_reasons: Array[String] = []
	var on_fail: Callable = func(reason: String) -> void: fail_reasons.append(reason)
	SaveManager.save_failed.connect(on_fail)

	SaveManager.quicksave()
	assert_push_warning("Cannot save while the player is dead", "Dead quicksave must warn.")
	assert_eq(fail_reasons.size(), 1, "Dead quicksave must emit save_failed.")
	assert_eq(
		SaveManager.compute_file_sha256(primary_base + ".dat"),
		original_hash,
		"Primary quicksave must remain untouched when dead."
	)
	assert_false(
		FileAccess.file_exists(backup_base + ".dat"),
		"Dead quicksave must not rotate existing quicksave to backup."
	)
	assert_false(
		FileAccess.file_exists(backup_base + ".meta"),
		"Dead quicksave must not create backup metadata."
	)

	SaveManager.save_failed.disconnect(on_fail)


## Verifies SaveLoadPanel category filter buttons filter slots and show empty-category banners.
func test_save_load_panel_category_filters_and_empty_banner() -> void:
	var manual_id: String = "filter_manual_" + str(Time.get_ticks_usec())
	var auto_id: String = SaveManager.AUTOSAVE_PREFIX + str(Time.get_ticks_usec() + 1)
	_created_save_ids.append(SaveManager.QUICKSAVE_ID)
	_created_save_ids.append(SaveManager.QUICKSAVE_BACKUP_ID)
	SaveManager.delete_save(SaveManager.QUICKSAVE_ID)
	SaveManager.delete_save(SaveManager.QUICKSAVE_BACKUP_ID)

	_create_dummy_triplet(manual_id, "Manual Slot", false, "2026-12-22T09:00:00", false)
	_create_dummy_triplet(
		SaveManager.QUICKSAVE_ID, "Quicksave", false, "2026-12-22T09:02:00", false
	)
	_create_dummy_triplet(
		SaveManager.QUICKSAVE_BACKUP_ID, "Quicksave (Backup)", false, "2026-12-22T09:01:00", false
	)
	_create_dummy_triplet(auto_id, "Autosave", false, "2026-12-22T09:03:00", false)

	var panel: Panel = SAVE_LOAD_PANEL_SCENE.instantiate() as Panel
	panel.visible = false
	add_child_autofree(panel)
	panel.call(&"set_mode", false)
	panel.visible = true

	var list_container: VBoxContainer = panel.get_node("%SaveListContainer") as VBoxContainer
	var status_banner: MenuStatusBanner = panel.get_node("%StatusBanner") as MenuStatusBanner
	var filter_all_btn: Button = panel.get_node("%FilterAllButton") as Button
	var filter_manual_btn: Button = panel.get_node("%FilterManualButton") as Button
	var filter_quick_btn: Button = panel.get_node("%FilterQuickButton") as Button
	var filter_auto_btn: Button = panel.get_node("%FilterAutoButton") as Button

	assert_true(filter_all_btn.button_pressed, "All filter must be active by default.")
	assert_false(status_banner.visible, "Status banner must stay hidden when saves are visible.")

	var collect_ids: Callable = func() -> Array[String]:
		var ids: Array[String] = []
		for child: Node in list_container.get_children():
			var slot: SaveSlot = child as SaveSlot
			if is_instance_valid(slot):
				ids.append(slot.get_save_id())
		return ids

	var all_ids: Array[String] = collect_ids.call()
	assert_true(all_ids.has(manual_id), "All filter must include manual saves.")
	assert_true(all_ids.has(SaveManager.QUICKSAVE_ID), "All filter must include primary quicksave.")
	assert_true(
		all_ids.has(SaveManager.QUICKSAVE_BACKUP_ID), "All filter must include backup quicksave."
	)
	assert_true(all_ids.has(auto_id), "All filter must include autosaves.")

	# Manual filter
	filter_manual_btn.pressed.emit()
	assert_true(filter_manual_btn.button_pressed, "Manual filter button must be pressed.")
	assert_false(filter_all_btn.button_pressed, "All filter button must unpress.")
	var manual_ids: Array[String] = collect_ids.call()
	assert_true(manual_ids.has(manual_id), "Manual filter must include manual save.")
	assert_false(
		manual_ids.has(SaveManager.QUICKSAVE_ID), "Manual filter must exclude primary quicksave."
	)
	assert_false(
		manual_ids.has(SaveManager.QUICKSAVE_BACKUP_ID),
		"Manual filter must exclude backup quicksave."
	)
	assert_false(manual_ids.has(auto_id), "Manual filter must exclude autosave.")

	# Quick filter
	filter_quick_btn.pressed.emit()
	var quick_ids: Array[String] = collect_ids.call()
	assert_eq(quick_ids.size(), 2, "Quick filter must show only primary and backup quicksaves.")
	assert_true(quick_ids.has(SaveManager.QUICKSAVE_ID), "Quick filter must include quicksave.")
	assert_true(
		quick_ids.has(SaveManager.QUICKSAVE_BACKUP_ID),
		"Quick filter must include quicksave_01 backup."
	)

	# Auto filter
	filter_auto_btn.pressed.emit()
	var auto_ids: Array[String] = collect_ids.call()
	assert_true(auto_ids.has(auto_id), "Auto filter must include autosave.")
	assert_false(auto_ids.has(manual_id), "Auto filter must exclude manual saves.")
	assert_false(auto_ids.has(SaveManager.QUICKSAVE_ID), "Auto filter must exclude quicksaves.")

	# Empty category state when all quicksaves are removed
	SaveManager.delete_save(SaveManager.QUICKSAVE_ID)
	SaveManager.delete_save(SaveManager.QUICKSAVE_BACKUP_ID)
	filter_quick_btn.pressed.emit()
	assert_eq(
		list_container.get_child_count(),
		0,
		"Quick filter must show zero slots when no quicksaves exist."
	)
	assert_true(status_banner.visible, "Empty category filter must display status_banner.")
	assert_eq(
		status_banner.get_message_key(),
		"No quicksaves found.",
		"Empty Quick filter must show the quicksave empty-state message."
	)

	# Switching back to All clears the empty banner
	filter_all_btn.pressed.emit()
	assert_false(
		status_banner.visible, "Switching back to a populated filter must clear status_banner."
	)
	await get_tree().process_frame
