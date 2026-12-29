## Unit tests verifying rolling autosaves across SaveManager, transitions, triggers, and UI.
class_name TestRollingAutosave
extends GutTest

const SAVE_LOAD_PANEL_SCENE: PackedScene = preload("res://ui/save_load_panel.tscn")
const SAVE_SLOT_SCENE: PackedScene = preload("res://ui/save_slot.tscn")
const DEATH_SCREEN_SCENE: PackedScene = preload("res://ui/death_screen.tscn")
const TRIGGER_AUTOSAVE_SCENE: PackedScene = preload("res://triggers/trigger_autosave.tscn")


## Minimal player double with configurable alive state and HealthComponent.
class MockAutosavePlayer:
	extends Node3D

	## Mirrors Player.is_dead flag.
	var is_dead: bool = false
	## Mirrors Player.health_component reference.
	var health_component: HealthComponent = null


## Save IDs created during each test to clean up in after_each.
var _created_save_ids: Array[String] = []
## Original checkpoint position restored after each test.
var _orig_checkpoint_pos: Vector3 = Vector3.ZERO
## Original rolling autosave limit restored after each test.
var _orig_max_autosaves: int = 3


## Captures baseline SaveManager state and removes pre-existing autosaves for deterministic tests.
func before_each() -> void:
	_created_save_ids.clear()
	_orig_checkpoint_pos = SaveManager.last_checkpoint_pos
	_orig_max_autosaves = SaveManager.max_autosave_slots
	SaveManager.max_autosave_slots = SaveManager.AUTOSAVE_MAX_SLOTS
	_cleanup_all_autosaves()


## Restores SaveManager state and removes all saves created during the test.
func after_each() -> void:
	_cleanup_all_autosaves()
	for sid: String in _created_save_ids:
		SaveManager.delete_save(sid)
	_created_save_ids.clear()
	SaveManager.last_checkpoint_pos = _orig_checkpoint_pos
	SaveManager.max_autosave_slots = _orig_max_autosaves


## Deletes all rolling autosave slots currently on disk.
func _cleanup_all_autosaves() -> void:
	for entry: Dictionary in SaveManager.get_autosaves():
		var sid: String = str(entry.get("id", ""))
		if not sid.is_empty():
			SaveManager.delete_save(sid)


## Writes a synthetic encrypted .dat and .meta save pair for testing.
func _create_manual_save(
	save_id: String,
	display_name: String,
	timestamp: String = "2026-01-01T00:00:00",
	level_path: String = ""
) -> String:
	_created_save_ids.append(save_id)
	var base_path: String = SaveManager.SAVES_DIR + "save_" + save_id
	var dat_path: String = base_path + ".dat"
	var meta_path: String = base_path + ".meta"

	var dat_file: FileAccess = FileAccess.open_encrypted_with_pass(
		dat_path, FileAccess.WRITE, SaveManager.ENCRYPTION_KEY
	)
	assert_not_null(dat_file, "Manual save .dat should open for writing.")
	dat_file.store_var({})
	dat_file.close()

	var checksum: String = SaveManager.compute_file_sha256(dat_path)
	var meta_file: FileAccess = FileAccess.open(meta_path, FileAccess.WRITE)
	assert_not_null(meta_file, "Manual save .meta should open for writing.")
	(
		meta_file
		. store_string(
			(
				JSON
				. stringify(
					{
						"name": display_name,
						"timestamp": timestamp,
						"is_favorite": false,
						"level_path": level_path,
						"checksum": checksum,
					}
				)
			)
		)
	)
	meta_file.close()
	return base_path


## Verifies 4 consecutive autosaves keep only the newest 3 on disk with valid SHA-256 checksums.
func test_rolling_autosave_rotates_and_prunes_oldest_slot() -> void:
	var hints: Array[String] = []
	var on_hint: Callable = func(msg: String, _dur: float) -> void: hints.append(msg)
	Events.hint_requested.connect(on_hint)

	for i: int in range(1, 5):
		var started: bool = SaveManager.autosave("Auto Step " + str(i), false, true)
		assert_true(started, "Autosave %d must queue cleanly." % i)
		await SaveManager.save_completed

	Events.hint_requested.disconnect(on_hint)

	assert_eq(hints.size(), 4, "Each autosave should emit a brief HUD notice.")

	var autosaves: Array[Dictionary] = SaveManager.get_autosaves()
	assert_eq(autosaves.size(), 3, "Rolling autosave history must keep only the newest 3 slots.")

	var names: Array[String] = []
	for entry: Dictionary in autosaves:
		names.append(str(entry.get("name", "")))
		assert_true(
			bool(entry.get("is_autosave", false)), "Autosave .meta must set is_autosave = true."
		)
		var base_path: String = str(entry.get("base_path", ""))
		assert_true(FileAccess.file_exists(base_path + ".dat"), ".dat file must exist.")
		assert_true(FileAccess.file_exists(base_path + ".meta"), ".meta file must exist.")
		var expected_sha: String = str(entry.get("checksum", ""))
		var actual_sha: String = SaveManager.compute_file_sha256(base_path + ".dat")
		assert_eq(actual_sha.length(), 64, "Checksum must be a 64-char SHA-256 hex digest.")
		assert_eq(actual_sha, expected_sha, "Autosave SHA-256 checksum must match .dat bytes.")

	assert_eq(names, ["Auto Step 4", "Auto Step 3", "Auto Step 2"])


## Verifies playable level eligibility rejects menus/settings and accepts playable levels.
func test_autosave_level_eligibility_and_transition_hook() -> void:
	assert_false(SaveManager.is_autosave_eligible_level(""), "Empty path must not autosave.")
	assert_false(
		SaveManager.is_autosave_eligible_level("res://ui/main_menu.tscn"),
		"Main menu must not autosave."
	)
	assert_false(
		SaveManager.is_autosave_eligible_level("res://player/settings_level.tscn"),
		"Settings scene must not autosave."
	)
	assert_true(
		SaveManager.is_autosave_eligible_level("res://levels/level_01.tscn"),
		"Playable level under res://levels/ must be eligible."
	)

	# Non-playable transition must not write an autosave.
	SceneTransition._trigger_transition_autosave("res://ui/main_menu.tscn")
	SceneTransition._trigger_transition_autosave("res://player/settings_level.tscn")
	assert_eq(SaveManager.get_autosaves().size(), 0, "Non-playable scenes must not autosave.")

	# Playable transition writes a verified autosave.
	SceneTransition._trigger_transition_autosave("res://levels/level_01.tscn")
	await SaveManager.save_completed
	var autosaves: Array[Dictionary] = SaveManager.get_autosaves()
	assert_eq(autosaves.size(), 1, "Playable level transition must write an autosave.")
	assert_eq(str(autosaves[0].get("name", "")), "Level 01")


## Verifies load_save_game guards against redundant autosaves and does not rotate existing slots.
func test_loading_existing_save_suppresses_autosave() -> void:
	var manual_base: String = _create_manual_save("manual_guard_test", "Manual Slot")
	SaveManager.autosave("Pre-Load Auto", false, false)
	await SaveManager.save_completed
	var before_ids: Array[String] = []
	for entry: Dictionary in SaveManager.get_autosaves():
		before_ids.append(str(entry.get("id", "")))

	# Simulate a load-in-progress guard directly and via SceneTransition hook.
	SaveManager._load_in_progress_count += 1
	assert_true(SaveManager.is_loading_save(), "Load guard flag must report true while active.")
	assert_false(
		SaveManager.autosave("Blocked Auto", false, false),
		"SaveManager.autosave() must return false while loading a save."
	)
	SceneTransition._trigger_transition_autosave("res://levels/level_02.tscn")
	SaveManager._load_in_progress_count -= 1
	assert_false(SaveManager.is_loading_save(), "Load guard flag must reset cleanly.")

	# Real load_save_game call must leave autosaves untouched and reset guard on completion.
	var loaded: bool = await SaveManager.load_save_game(manual_base)
	assert_true(loaded, "Valid manual save should load cleanly.")
	assert_false(SaveManager.is_loading_save(), "Load guard must reset after load_save_game().")

	var after_ids: Array[String] = []
	for entry: Dictionary in SaveManager.get_autosaves():
		after_ids.append(str(entry.get("id", "")))
	assert_eq(after_ids, before_ids, "Loading a save must not write or rotate autosaves.")


## Verifies EnvChapterTrigger writes a labeled autosave, updates checkpoint pos, and honors flag.
func test_env_chapter_trigger_autosave_and_checkpoint() -> void:
	var player_node: Node3D = Node3D.new()
	player_node.name = "Player"
	add_child_autofree(player_node)

	var disabled_trigger: EnvChapterTrigger = EnvChapterTrigger.new()
	disabled_trigger.chapter_name = "Chapter Skipped"
	disabled_trigger.autosave_on_enter = false
	add_child_autofree(disabled_trigger)
	disabled_trigger.global_position = Vector3(1.0, 2.0, 3.0)
	disabled_trigger._on_player_entered(player_node)
	assert_eq(
		SaveManager.get_autosaves().size(),
		0,
		"EnvChapterTrigger with autosave_on_enter=false must not write an autosave."
	)

	var trigger: EnvChapterTrigger = EnvChapterTrigger.new()
	trigger.chapter_name = "Chapter 1"
	add_child_autofree(trigger)
	trigger.global_position = Vector3(12.0, 4.0, -8.0)
	assert_true(trigger.autosave_on_enter, "autosave_on_enter must default to true.")

	trigger._on_player_entered(player_node)
	await SaveManager.save_completed

	assert_eq(
		SaveManager.last_checkpoint_pos,
		Vector3(12.0, 4.0, -8.0),
		"EnvChapterTrigger must update SaveManager.last_checkpoint_pos."
	)
	var autosaves: Array[Dictionary] = SaveManager.get_autosaves()
	assert_eq(autosaves.size(), 1, "EnvChapterTrigger must write a rolling autosave.")
	assert_eq(str(autosaves[0].get("name", "")), "Chapter 1")


## Verifies TriggerAutosave checks alive/min-health, updates checkpoint, and writes autosave.
func test_trigger_autosave_health_threshold_and_checkpoint() -> void:
	var trigger: TriggerAutosave = TRIGGER_AUTOSAVE_SCENE.instantiate() as TriggerAutosave
	assert_not_null(trigger, "TriggerAutosave scene must instantiate cleanly.")
	trigger.checkpoint_name = "Reactor Bridge"
	trigger.minimum_health = 30
	add_child_autofree(trigger)
	trigger.global_position = Vector3(-5.0, 2.5, 14.0)

	var player: MockAutosavePlayer = MockAutosavePlayer.new()
	player.name = "Player"
	var health: HealthComponent = HealthComponent.new()
	health.max_health = 100
	player.add_child(health)
	player.health_component = health
	add_child_autofree(player)

	# 1. Dead player is rejected and does not consume trigger_once.
	player.is_dead = true
	health.current_health = 100
	trigger._on_body_entered(player)
	assert_eq(SaveManager.get_autosaves().size(), 0, "Dead player must not trigger autosave.")
	assert_false(trigger._has_triggered, "Failed alive check must not consume trigger.")

	# 2. Alive player below minimum_health is rejected and does not consume trigger_once.
	player.is_dead = false
	health.current_health = 20
	trigger._on_body_entered(player)
	assert_eq(
		SaveManager.get_autosaves().size(), 0, "Player below minimum_health must not autosave."
	)
	assert_false(trigger._has_triggered, "Failed health check must not consume trigger.")

	# 3. Healthy alive player succeeds, updates checkpoint, writes autosave, and consumes trigger.
	health.current_health = 65
	trigger._on_body_entered(player)
	await SaveManager.save_completed

	assert_true(trigger._has_triggered, "Successful trigger_once autosave must consume trigger.")
	assert_eq(
		SaveManager.last_checkpoint_pos,
		Vector3(-5.0, 2.5, 14.0),
		"TriggerAutosave must update SaveManager.last_checkpoint_pos."
	)
	var autosaves: Array[Dictionary] = SaveManager.get_autosaves()
	assert_eq(autosaves.size(), 1, "TriggerAutosave must write a rolling autosave.")
	assert_eq(str(autosaves[0].get("name", "")), "Reactor Bridge")


## Verifies DeathScreen selects the newest rolling autosave for Load Last Save.
func test_death_screen_selects_newest_autosave() -> void:
	_create_manual_save("older_manual_save", "Old Manual", "2025-01-01T00:00:00")

	SaveManager.autosave("Auto Older", false, false)
	await SaveManager.save_completed
	SaveManager.autosave("Auto Newest", false, false)
	await SaveManager.save_completed

	var death_screen: CanvasLayer = DEATH_SCREEN_SCENE.instantiate() as CanvasLayer
	assert_not_null(death_screen, "DeathScreen scene must instantiate.")
	add_child_autofree(death_screen)

	var selected_path: String = str(death_screen.call(&"_get_most_recent_save_base_path"))
	var newest_autosave: Dictionary = SaveManager.get_autosaves()[0]
	assert_eq(
		selected_path,
		str(newest_autosave.get("base_path", "")),
		"DeathScreen Load Last Save must select the newest rolling autosave."
	)


## Verifies SaveSlot and SaveLoadPanel show Autosave label and block manual overwrite in Save mode.
func test_save_slot_and_panel_autosave_label_and_overwrite_guard() -> void:
	SaveManager.autosave("Bridge Auto", false, false)
	await SaveManager.save_completed
	var auto_entry: Dictionary = SaveManager.get_autosaves()[0]

	# Direct SaveSlot unit checks in Save vs Load mode.
	var slot: SaveSlot = SAVE_SLOT_SCENE.instantiate() as SaveSlot
	add_child_autofree(slot)
	slot.setup(auto_entry, true)

	assert_true(slot.is_autosave_slot(), "SaveSlot must identify autosave entries.")
	assert_true(slot.autosave_label.visible, "AutosaveBadge label must be visible for autosaves.")
	assert_eq(slot.autosave_label.text, "Autosave", "AutosaveBadge must read 'Autosave'.")
	assert_true(
		slot.action_button.disabled, "Action button must be disabled in Save mode for autosaves."
	)
	assert_false(
		slot.delete_button.disabled, "Delete button must remain enabled for autosave slots."
	)

	watch_signals(slot)
	slot._on_action_button_pressed()
	assert_signal_not_emitted(
		slot, "action_pressed", "Save mode must not emit action_pressed for autosaves."
	)

	slot.setup(auto_entry, false)
	assert_false(slot.action_button.disabled, "Load mode must enable loading autosave slots.")
	assert_eq(slot.action_button.text, "Load", "Load mode action button must read 'Load'.")
	slot.action_button.pressed.emit()
	assert_signal_emitted_with_parameters(
		slot, "action_pressed", [str(auto_entry.get("base_path", ""))]
	)

	# SaveLoadPanel integration check in Save mode: overwrite dialog must never open for autosave.
	var panel: Panel = SAVE_LOAD_PANEL_SCENE.instantiate() as Panel
	add_child_autofree(panel)
	panel.call(&"set_mode", true)
	panel.visible = true

	var list_container: VBoxContainer = panel.get_node("%SaveListContainer") as VBoxContainer
	var found_auto_slot: SaveSlot = null
	for child: Node in list_container.get_children():
		var candidate: SaveSlot = child as SaveSlot
		if is_instance_valid(candidate) and candidate.is_autosave_slot():
			found_auto_slot = candidate
			break

	assert_not_null(found_auto_slot, "SaveLoadPanel must list the autosave slot.")
	assert_true(found_auto_slot.autosave_label.visible, "Autosave label must be visible in panel.")
	assert_true(
		found_auto_slot.action_button.disabled,
		"Overwrite button must be disabled for autosave in SaveLoadPanel."
	)

	panel.call(
		&"_on_slot_action_pressed",
		str(auto_entry.get("base_path", "")),
		found_auto_slot,
		str(auto_entry.get("id", ""))
	)
	assert_false(
		bool(panel.call(&"has_open_dialog")),
		"SaveLoadPanel must not open overwrite dialog for an autosave slot."
	)
