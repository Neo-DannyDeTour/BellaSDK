## Unit test suite validating SaveSlot UI state initialization and signal handling.
extends GutTest

const SAVE_SLOT_SCENE: PackedScene = preload("res://ui/save_slot.tscn")

## Instance of the SaveSlot UI component under test.
var _save_slot: SaveSlot


## Instantiates and adds a fresh SaveSlot node before each test case runs.
func before_each() -> void:
	print("Setting up SaveSlot instance for test execution.")
	_save_slot = SAVE_SLOT_SCENE.instantiate() as SaveSlot
	add_child_autofree(_save_slot)


## Cleans up the SaveSlot instance after test completion.
func after_each() -> void:
	print("Tearing down SaveSlot test instance.")
	_save_slot = null


## Verifies correct slot text and favorite state configuration on setup.
func test_setup_load_mode() -> void:
	print("Testing SaveSlot setup in Load mode.")
	var test_data: Dictionary = {
		"base_path": "user://saves/save_001",
		"id": "save_001",
		"name": "Hero Save",
		"timestamp": "2026-01-01 10:00",
		"is_favorite": false
	}
	_save_slot.setup(test_data, false)

	assert_eq(
		_save_slot.name_input.text, "Hero Save", "Name input should reflect save metadata name."
	)
	assert_eq(_save_slot.date_label.text, "2026-01-01 10:00", "Date label should match timestamp.")
	assert_eq(
		_save_slot.action_button.text,
		"Load",
		"Action button text should be 'Load' when is_saving is false."
	)
	assert_false(_save_slot.fav_button.button_pressed, "Favorite button should not be pressed.")


## Verifies action button text in overwrite/saving mode.
func test_setup_save_mode() -> void:
	print("Testing SaveSlot setup in Save mode.")
	var test_data: Dictionary = {
		"base_path": "user://saves/save_002",
		"id": "save_002",
		"name": "Checkpoint Save",
		"timestamp": "2026-01-02 14:30",
		"is_favorite": true
	}
	_save_slot.setup(test_data, true)

	assert_eq(
		_save_slot.action_button.text,
		"Overwrite",
		"Action button text should be 'Overwrite' when is_saving is true."
	)
	assert_true(
		_save_slot.fav_button.button_pressed,
		"Favorite button should be pressed when is_favorite is true."
	)


## Verifies signal emission when action button is pressed.
func test_action_button_pressed_signal() -> void:
	print("Testing SaveSlot action_pressed signal emission.")
	var test_data: Dictionary = {
		"base_path": "user://saves/slot_01",
		"id": "slot_01",
		"name": "Slot 1",
		"timestamp": "Now",
		"is_favorite": false
	}
	_save_slot.setup(test_data, false)
	watch_signals(_save_slot)

	_save_slot.action_button.pressed.emit()

	assert_signal_emitted_with_parameters(_save_slot, "action_pressed", ["user://saves/slot_01"])


## Verifies signal emission when favorite status is toggled.
func test_favorite_toggled_signal() -> void:
	print("Testing SaveSlot favorite button toggle signal emission.")
	var test_data: Dictionary = {
		"base_path": "user://saves/slot_02",
		"id": "slot_02",
		"name": "Slot 2",
		"timestamp": "Now",
		"is_favorite": false
	}
	_save_slot.setup(test_data, false)
	watch_signals(_save_slot)

	_save_slot.fav_button.toggled.emit(true)

	assert_signal_emitted_with_parameters(_save_slot, "meta_updated", ["slot_02", "Slot 2", true])


## Verifies signal emission when delete button is pressed.
func test_delete_button_pressed_signal() -> void:
	print("Testing SaveSlot delete_pressed signal emission.")
	var test_data: Dictionary = {
		"base_path": "user://saves/slot_03",
		"id": "slot_03",
		"name": "Slot 3",
		"timestamp": "Now",
		"is_favorite": false
	}
	_save_slot.setup(test_data, false)
	watch_signals(_save_slot)

	_save_slot.delete_button.pressed.emit()

	assert_signal_emitted_with_parameters(
		_save_slot, "delete_pressed", ["slot_03", "user://saves/slot_03"]
	)


## Verifies async thumbnail decode populates texture and subsequent slots hit cache synchronously.
func test_thumbnail_async_decode_and_cache_hit() -> void:
	var sid: String = "slot_thumb_" + str(Time.get_ticks_usec())
	var base_path: String = SaveManager.SAVES_DIR + "save_" + sid
	var img: Image = Image.create_empty(320, 180, false, Image.FORMAT_RGBA8)
	img.fill(Color.TEAL)
	img.save_webp(base_path + ".webp")
	SaveManager.clear_thumbnail_cache()

	var test_data: Dictionary = {
		"base_path": base_path,
		"id": sid,
		"name": "Thumb Slot",
		"timestamp": "2026-06-03 10:00",
		"is_favorite": false,
	}
	_save_slot.setup(test_data, false)
	assert_null(
		_save_slot.thumbnail.texture, "Uncached thumbnail must not decode synchronously in setup()."
	)

	var wait_frames: int = 0
	while _save_slot.thumbnail.texture == null and wait_frames < 120:
		await get_tree().process_frame
		wait_frames += 1

	assert_not_null(
		_save_slot.thumbnail.texture, "Async thumbnail decode must populate thumbnail.texture."
	)
	var first_tex: Texture2D = _save_slot.thumbnail.texture

	var second_slot: SaveSlot = SAVE_SLOT_SCENE.instantiate() as SaveSlot
	add_child_autofree(second_slot)
	second_slot.setup(test_data, false)
	assert_same(
		second_slot.thumbnail.texture,
		first_tex,
		"Cache hit must assign the cached ImageTexture immediately in setup()."
	)

	SaveManager.delete_save(sid)


## Verifies missing or corrupt WebP thumbnails leave thumbnail.texture cleared without errors.
func test_corrupt_and_missing_thumbnail_clears_texture() -> void:
	var sid: String = "slot_corrupt_" + str(Time.get_ticks_usec())
	var base_path: String = SaveManager.SAVES_DIR + "save_" + sid
	var missing_data: Dictionary = {
		"base_path": base_path,
		"id": sid,
		"name": "Missing Thumb",
		"timestamp": "Now",
		"is_favorite": false,
	}
	_save_slot.setup(missing_data, false)
	assert_null(_save_slot.thumbnail.texture, "Missing WebP must leave thumbnail.texture null.")

	var bad_file: FileAccess = FileAccess.open(base_path + ".webp", FileAccess.WRITE)
	bad_file.store_string("NOT_WEBP_BYTES")
	bad_file.close()
	SaveManager.clear_thumbnail_cache()

	_save_slot.setup(missing_data, false)
	for _i: int in range(5):
		await get_tree().process_frame
	assert_null(_save_slot.thumbnail.texture, "Corrupt WebP must leave thumbnail.texture null.")

	SaveManager.delete_save(sid)


## Verifies stale async callbacks are ignored when a slot is reused or freed mid-decode.
func test_stale_async_callback_ignored_on_reuse_and_free() -> void:
	var sid_a: String = "slot_stale_a_" + str(Time.get_ticks_usec())
	var base_a: String = SaveManager.SAVES_DIR + "save_" + sid_a
	var img_a: Image = Image.create_empty(320, 180, false, Image.FORMAT_RGBA8)
	img_a.fill(Color.ORANGE)
	img_a.save_webp(base_a + ".webp")
	SaveManager.clear_thumbnail_cache()

	(
		_save_slot
		. setup(
			{
				"base_path": base_a,
				"id": sid_a,
				"name": "Slot A",
				"timestamp": "Now",
				"is_favorite": false,
			},
			false
		)
	)
	var stale_token: int = _save_slot._thumbnail_request_token

	# Immediately reuse the slot for a save with no thumbnail before A's decode finishes.
	(
		_save_slot
		. setup(
			{
				"base_path": SaveManager.SAVES_DIR + "save_nonexistent_b",
				"id": "nonexistent_b",
				"name": "Slot B",
				"timestamp": "Now",
				"is_favorite": false,
			},
			false
		)
	)

	var dummy_img: Image = Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
	var dummy_tex: ImageTexture = ImageTexture.create_from_image(dummy_img)
	_save_slot._on_thumbnail_loaded(dummy_tex, stale_token, base_a + ".webp")
	assert_null(
		_save_slot.thumbnail.texture,
		"Callback with stale request token must be ignored after slot reuse."
	)

	# Also verify freeing a slot mid-decode causes no errors.
	SaveManager.clear_thumbnail_cache()
	var transient_slot: SaveSlot = SAVE_SLOT_SCENE.instantiate() as SaveSlot
	add_child(transient_slot)
	(
		transient_slot
		. setup(
			{
				"base_path": base_a,
				"id": sid_a,
				"name": "Transient",
				"timestamp": "Now",
				"is_favorite": false,
			},
			false
		)
	)
	transient_slot.queue_free()

	for _i: int in range(10):
		await get_tree().process_frame

	assert_null(
		_save_slot.thumbnail.texture,
		"Reused slot must remain cleared after late worker completion for Slot A."
	)
	SaveManager.delete_save(sid_a)


## Verifies set_saving_mode toggles action text without reloading the thumbnail.
func test_set_saving_mode_does_not_reload_thumbnail() -> void:
	var sid: String = "slot_mode_" + str(Time.get_ticks_usec())
	var base_path: String = SaveManager.SAVES_DIR + "save_" + sid
	var img: Image = Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	img.fill(Color.MEDIUM_PURPLE)
	img.save_webp(base_path + ".webp")
	SaveManager.clear_thumbnail_cache()

	(
		_save_slot
		. setup(
			{
				"base_path": base_path,
				"id": sid,
				"name": "Mode Slot",
				"timestamp": "Now",
				"is_favorite": false,
			},
			false
		)
	)
	var wait_frames: int = 0
	while _save_slot.thumbnail.texture == null and wait_frames < 120:
		await get_tree().process_frame
		wait_frames += 1

	var original_tex: Texture2D = _save_slot.thumbnail.texture
	var original_token: int = _save_slot._thumbnail_request_token
	assert_not_null(original_tex, "Thumbnail should be loaded before mode toggle.")

	_save_slot.set_saving_mode(true)
	assert_eq(_save_slot.action_button.text, "Overwrite", "Action text must switch to Overwrite.")
	assert_same(
		_save_slot.thumbnail.texture, original_tex, "set_saving_mode must keep thumbnail texture."
	)
	assert_eq(
		_save_slot._thumbnail_request_token,
		original_token,
		"set_saving_mode must not schedule a new thumbnail load."
	)

	_save_slot.set_saving_mode(false)
	assert_eq(_save_slot.action_button.text, "Load", "Action text must switch back to Load.")
	assert_same(
		_save_slot.thumbnail.texture, original_tex, "Thumbnail texture must remain unchanged."
	)

	SaveManager.delete_save(sid)


## Verifies SaveSlot renders localized Quicksave, Quicksave Backup, and Autosave badges properly.
func test_quicksave_and_backup_badges() -> void:
	(
		_save_slot
		. setup(
			{
				"base_path": "user://saves/save_" + SaveManager.QUICKSAVE_ID,
				"id": SaveManager.QUICKSAVE_ID,
				"name": "Quicksave",
				"timestamp": "2026-12-22 10:00",
				"is_favorite": false,
				"is_quicksave": true,
			},
			false
		)
	)
	assert_true(_save_slot.is_quicksave_slot(), "Primary quicksave must set is_quicksave_slot().")
	assert_false(_save_slot.is_autosave_slot(), "Quicksave must not be marked as autosave.")
	assert_true(
		_save_slot.autosave_label.visible, "Badge label must be visible for primary quicksave slot."
	)
	assert_eq(
		_save_slot.autosave_label.text,
		"Quicksave",
		"Primary quicksave badge must read 'Quicksave'."
	)

	(
		_save_slot
		. setup(
			{
				"base_path": "user://saves/save_" + SaveManager.QUICKSAVE_BACKUP_ID,
				"id": SaveManager.QUICKSAVE_BACKUP_ID,
				"name": "Quicksave (Backup)",
				"timestamp": "2026-12-22 09:55",
				"is_favorite": false,
				"is_quicksave": true,
			},
			false
		)
	)
	assert_true(_save_slot.is_quicksave_slot(), "Backup quicksave must set is_quicksave_slot().")
	assert_true(
		_save_slot.autosave_label.visible, "Badge label must be visible for backup quicksave slot."
	)
	assert_eq(
		_save_slot.autosave_label.text,
		"Quicksave Backup",
		"Backup quicksave badge must read 'Quicksave Backup'."
	)

	(
		_save_slot
		. setup(
			{
				"base_path": "user://saves/save_manual_01",
				"id": "manual_01",
				"name": "Manual Save",
				"timestamp": "2026-12-22 09:50",
				"is_favorite": false,
			},
			false
		)
	)
	assert_false(_save_slot.is_quicksave_slot(), "Manual save must not set is_quicksave_slot().")
	assert_false(_save_slot.is_autosave_slot(), "Manual save must not set is_autosave_slot().")
	assert_false(_save_slot.autosave_label.visible, "Manual save must hide category badge.")
