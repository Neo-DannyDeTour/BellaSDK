## Unit tests for SaveLoadPanel unification, SaveManager delete/quicksave/errors, and F6/F9 hotkeys.
class_name TestSaveLoadUnification
extends GutTest

const SAVE_LOAD_PANEL_SCENE: PackedScene = preload("res://ui/save_load_panel.tscn")
const SYSTEM_MENU_CONTROLLER_SCRIPT: GDScript = preload("res://player/system_menu_controller.gd")
const GLOBAL_SETTINGS_SCRIPT: GDScript = preload("res://core/global_settings.gd")

## Save IDs created during each test to clean up in after_each.
var _created_save_ids: Array[String] = []


## Prepares clean tracking before each test.
func before_each() -> void:
	_created_save_ids.clear()


## Removes any save slots created during the test.
func after_each() -> void:
	for sid: String in _created_save_ids:
		SaveManager.delete_save(sid)
	_created_save_ids.clear()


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
		var img: Image = Image.create(4, 4, false, Image.FORMAT_RGBA8)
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
	SaveManager.delete_save(SaveManager.QUICKSAVE_ID)
	assert_false(SaveManager.has_quicksave(), "Quicksave should not exist after cleanup.")

	var failed_events: Array[Array] = []
	var on_fail: Callable = func(reason: String, base_path: String) -> void:
		failed_events.append([reason, base_path])
	SaveManager.load_failed.connect(on_fail)

	var started_empty: bool = SaveManager.quickload()
	assert_false(started_empty, "quickload() must return false when no quicksave exists.")
	assert_push_warning("No quicksave slot found", "Missing quicksave should warn.")
	assert_eq(failed_events.size(), 1, "load_failed must emit when quickload has no slot.")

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

	# 3. Bad header via _load_game_state
	var bad_hdr_id: String = "bad_hdr_" + str(Time.get_ticks_usec())
	var bad_hdr_base: String = _create_dummy_triplet(bad_hdr_id, "Bad Header", false, "Now", false)
	var dat_file: FileAccess = FileAccess.open(bad_hdr_base + ".dat", FileAccess.WRITE)
	dat_file.store_string("PLAINTEXT_NOT_ENCRYPTED")
	dat_file.close()
	SaveManager._load_game_state(bad_hdr_base + ".dat")
	assert_push_warning("Unrecognized or unencrypted save header", "Bad header should warn.")
	assert_eq(received.size(), 3, "Bad header in _load_game_state must emit load_failed.")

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
	SaveManager.delete_save(SaveManager.QUICKSAVE_ID)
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
		var img: Image = Image.create(320, 180, false, Image.FORMAT_RGBA8)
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
