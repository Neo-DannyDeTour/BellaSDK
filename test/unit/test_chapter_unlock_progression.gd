## Unit tests verifying chapter unlock progression, EnvChapterTrigger persistence,
## ChapterScreen locked-card gating, sv_unlockedchapters console override, and clean-clone parity.
class_name TestChapterUnlockProgression
extends GutTest

const CHAPTER_SCREEN_SCENE: PackedScene = preload("res://ui/menu_chapter_screen.tscn")
const STARTER_LEVEL_PATH: String = "res://levels/sdk_starter.tscn"
const BLOCKOUT_LEVEL_PATH: String = "res://levels/fallback_blockout.tscn"

var _had_saved_unlocked: bool = false
var _saved_unlocked: Variant = null


func before_each() -> void:
	_had_saved_unlocked = GlobalSettings.config.has_section_key(
		SettingsSchema.SECTION_PROGRESSION, SettingsSchema.KEY_UNLOCKED_CHAPTERS
	)
	if _had_saved_unlocked:
		_saved_unlocked = GlobalSettings.config.get_value(
			SettingsSchema.SECTION_PROGRESSION, SettingsSchema.KEY_UNLOCKED_CHAPTERS
		)
	else:
		_saved_unlocked = null
	GlobalSettings.set_unlocked_chapters(1, true)


func after_each() -> void:
	if _had_saved_unlocked:
		GlobalSettings.save_setting(
			SettingsSchema.SECTION_PROGRESSION,
			SettingsSchema.KEY_UNLOCKED_CHAPTERS,
			_saved_unlocked,
			true
		)
	else:
		if GlobalSettings.config.has_section_key(
			SettingsSchema.SECTION_PROGRESSION, SettingsSchema.KEY_UNLOCKED_CHAPTERS
		):
			GlobalSettings.config.erase_section_key(
				SettingsSchema.SECTION_PROGRESSION, SettingsSchema.KEY_UNLOCKED_CHAPTERS
			)
			GlobalSettings._is_dirty = true
			GlobalSettings.flush_to_disk()


func _make_chapter(
	title: String,
	desc: String,
	path: String,
	idx: int,
	dev_flag: bool = false,
	always_open: bool = false
) -> ChapterData:
	var ch: ChapterData = ChapterData.new()
	ch.chapter_name = title
	ch.description = desc
	ch.scene_path = path
	ch.chapter_index = idx
	ch.dev_only = dev_flag
	ch.always_unlocked = always_open
	ch.requires_full_production_assets = false
	return ch


## Verifies default unlock value 1, malformed/zero clamping, and accessibility reset immunity.
func test_default_unlocked_chapters_clamping_and_reset_preservation() -> void:
	# Erase key to verify schema default.
	if GlobalSettings.config.has_section_key(
		SettingsSchema.SECTION_PROGRESSION, SettingsSchema.KEY_UNLOCKED_CHAPTERS
	):
		GlobalSettings.config.erase_section_key(
			SettingsSchema.SECTION_PROGRESSION, SettingsSchema.KEY_UNLOCKED_CHAPTERS
		)

	assert_eq(
		GlobalSettings.get_unlocked_chapters(),
		1,
		"Default unlocked_chapters must be 1 when key is absent."
	)

	# Malformed and non-positive values must clamp safely to 1.
	GlobalSettings.config.set_value(
		SettingsSchema.SECTION_PROGRESSION, SettingsSchema.KEY_UNLOCKED_CHAPTERS, 0
	)
	assert_eq(GlobalSettings.get_unlocked_chapters(), 1, "Zero unlocked_chapters must clamp to 1.")

	GlobalSettings.config.set_value(
		SettingsSchema.SECTION_PROGRESSION, SettingsSchema.KEY_UNLOCKED_CHAPTERS, -4
	)
	assert_eq(
		GlobalSettings.get_unlocked_chapters(), 1, "Negative unlocked_chapters must clamp to 1."
	)

	GlobalSettings.config.set_value(
		SettingsSchema.SECTION_PROGRESSION, SettingsSchema.KEY_UNLOCKED_CHAPTERS, "corrupt"
	)
	assert_eq(
		GlobalSettings.get_unlocked_chapters(),
		1,
		"Malformed unlocked_chapters must fall back to 1."
	)

	assert_eq(
		GlobalSettings.set_unlocked_chapters(0, true),
		1,
		"set_unlocked_chapters(0) must clamp to 1."
	)

	# Accessibility reset must never erase campaign progression.
	GlobalSettings.set_unlocked_chapters(4, true)
	GlobalSettings.reset_accessibility_defaults(true)
	assert_eq(
		GlobalSettings.get_unlocked_chapters(),
		4,
		"reset_accessibility_defaults() must preserve unlocked_chapters progression."
	)


## Verifies EnvChapterTrigger unlocks monotonically and ignores chapter_index <= 0.
func test_env_chapter_trigger_unlocks_monotonically() -> void:
	var dummy_player: Node3D = Node3D.new()
	add_child_autofree(dummy_player)

	var noop_trigger: EnvChapterTrigger = EnvChapterTrigger.new()
	noop_trigger.autosave_on_enter = false
	noop_trigger.chapter_index = 0
	add_child_autofree(noop_trigger)
	noop_trigger._on_player_entered(dummy_player)
	assert_eq(
		GlobalSettings.get_unlocked_chapters(),
		1,
		"EnvChapterTrigger with chapter_index = 0 must leave progression unchanged."
	)

	var ch3_trigger: EnvChapterTrigger = EnvChapterTrigger.new()
	ch3_trigger.autosave_on_enter = false
	ch3_trigger.chapter_name = "Chapter 3"
	ch3_trigger.chapter_index = 3
	add_child_autofree(ch3_trigger)
	ch3_trigger._on_player_entered(dummy_player)
	assert_eq(
		GlobalSettings.get_unlocked_chapters(),
		3,
		"EnvChapterTrigger with chapter_index = 3 must advance unlocked_chapters to 3."
	)

	# Entering an earlier chapter trigger must not regress progression.
	var ch2_trigger: EnvChapterTrigger = EnvChapterTrigger.new()
	ch2_trigger.autosave_on_enter = false
	ch2_trigger.chapter_name = "Chapter 2"
	ch2_trigger.chapter_index = 2
	add_child_autofree(ch2_trigger)
	ch2_trigger._on_player_entered(dummy_player)
	assert_eq(
		GlobalSettings.get_unlocked_chapters(),
		3,
		"Entering a lower chapter_index trigger must not regress unlocked_chapters."
	)


## Verifies ChapterScreen dims locked cards, hides spoiler descriptions, and blocks launch.
func test_chapter_screen_gates_locked_chapters_and_blocks_launch() -> void:
	var screen: ChapterScreen = CHAPTER_SCREEN_SCENE.instantiate() as ChapterScreen
	assert_not_null(screen)
	if screen == null:
		return

	var ch1: ChapterData = _make_chapter("Act I", "Opening act.", STARTER_LEVEL_PATH, 1)
	var ch2: ChapterData = _make_chapter("Act II", "Secret twist!", BLOCKOUT_LEVEL_PATH, 2)
	var dev_ch: ChapterData = _make_chapter(
		"Dev Room", "Debug sandbox.", STARTER_LEVEL_PATH, 9, true
	)
	var always_ch: ChapterData = _make_chapter(
		"Bonus Arena", "Always open.", STARTER_LEVEL_PATH, 10, false, true
	)
	screen.chapters = Array([ch1, ch2, dev_ch, always_ch], TYPE_OBJECT, &"Resource", ChapterData)
	add_child_autofree(screen)
	await get_tree().process_frame

	assert_true(screen.is_chapter_unlocked(ch1, false), "Chapter 1 must be unlocked by default.")
	assert_false(screen.is_chapter_unlocked(ch2, false), "Chapter 2 must be locked at progress 1.")
	assert_true(
		screen.is_chapter_unlocked(dev_ch, true), "dev_only chapter must be unlocked in debug."
	)
	assert_false(
		screen.is_chapter_unlocked(dev_ch, false),
		"dev_only chapter must remain locked when include_dev_only is false."
	)
	assert_true(
		screen.is_chapter_unlocked(always_ch, false),
		"always_unlocked chapter must always be playable."
	)

	# Initial selection should be unlocked Act I.
	assert_eq(screen.selected_chapter, ch1)
	assert_false(screen.play_button.disabled)
	assert_eq(screen.desc_text.text, "Opening act.")

	# Card 1 (Act II) should be visually locked.
	assert_gte(screen._card_buttons.size(), 2)
	var ch2_btn: HorrorButton = screen._card_buttons[1]
	assert_true(ch2_btn.is_chapter_locked, "Locked chapter HorrorButton must have locked state.")
	assert_eq(
		ch2_btn.modulate,
		HorrorButton.LOCKED_CHAPTER_MODULATE,
		"Locked chapter card must be dimmed."
	)

	# Hovering and selecting locked Act II must hide its spoiler description and disable Play.
	screen._on_chapter_hovered(ch2)
	assert_eq(
		screen.desc_text.text,
		ChapterScreen.LOCKED_CHAPTER_HINT,
		"Hovering a locked chapter must display the spoiler-safe locked hint."
	)
	screen._on_chapter_selected(ch2)
	assert_true(screen.play_button.disabled, "Selecting a locked chapter must disable Play.")
	assert_eq(
		screen.desc_text.text,
		ChapterScreen.LOCKED_CHAPTER_HINT,
		"Selecting a locked chapter must display the spoiler-safe locked hint."
	)

	# Attempting to play or double-click a locked chapter must not start a transition.
	screen._on_play_pressed()
	assert_false(
		screen._is_transitioning,
		"_on_play_pressed() must not initiate transition for a locked chapter."
	)

	var dbl_click: InputEventMouseButton = InputEventMouseButton.new()
	dbl_click.button_index = MOUSE_BUTTON_LEFT
	dbl_click.double_click = true
	dbl_click.pressed = true
	screen._on_image_gui_input(dbl_click, ch2, ch2_btn)
	assert_false(
		screen._is_transitioning,
		"Double-clicking a locked chapter card must not initiate a transition."
	)


## Verifies sv_unlockedchapters works without sv_cheats and refreshes ChapterScreen live.
func test_sv_unlockedchapters_console_override_refreshes_chapter_screen_live() -> void:
	var console_node: Node = get_node_or_null("/root/InGameConsole")
	assert_not_null(console_node, "InGameConsole autoload must be available.")
	if console_node == null:
		return

	var reg: ConsoleCommandRegistry = console_node.get("registry") as ConsoleCommandRegistry
	assert_not_null(reg)
	if reg == null:
		return

	var prev_cheats: bool = reg.is_cheats_enabled()
	reg.set_cheats_enabled(false)

	var screen: ChapterScreen = CHAPTER_SCREEN_SCENE.instantiate() as ChapterScreen
	var ch1: ChapterData = _make_chapter("Chapter 1", "First chapter.", STARTER_LEVEL_PATH, 1)
	var ch2: ChapterData = _make_chapter("Chapter 2", "Second chapter.", BLOCKOUT_LEVEL_PATH, 2)
	screen.chapters = Array([ch1, ch2], TYPE_OBJECT, &"Resource", ChapterData)
	add_child_autofree(screen)
	await get_tree().process_frame

	screen._on_chapter_selected(ch2)
	assert_true(screen.play_button.disabled, "Chapter 2 should start locked.")

	# sv_unlockedchapters must work even while sv_cheats is 0.
	console_node.call("execute_command_string", "sv_unlockedchapters 2")
	assert_eq(
		GlobalSettings.get_unlocked_chapters(),
		2,
		"sv_unlockedchapters 2 must update GlobalSettings without requiring sv_cheats 1."
	)
	assert_false(
		screen.play_button.disabled,
		"ChapterScreen must enable Play live when sv_unlockedchapters unlocks selected chapter."
	)
	assert_eq(
		screen.desc_text.text,
		"Second chapter.",
		"ChapterScreen must reveal real description live upon unlock."
	)
	assert_false(
		screen._card_buttons[1].is_chapter_locked,
		"Chapter 2 card must clear its locked visual state live."
	)

	# Invalid argument leaves progression unchanged.
	console_node.call("execute_command_string", "sv_unlockedchapters not_a_number")
	assert_eq(GlobalSettings.get_unlocked_chapters(), 2)

	# Clamping to 1 re-locks Chapter 2 live.
	console_node.call("execute_command_string", "sv_unlockedchapters 0")
	assert_eq(GlobalSettings.get_unlocked_chapters(), 1)
	assert_true(screen.play_button.disabled)
	assert_eq(screen.desc_text.text, ChapterScreen.LOCKED_CHAPTER_HINT)

	reg.set_cheats_enabled(prev_cheats)


## Verifies clean-clone visibility counts and starter arena availability remain intact.
func test_clean_clone_chapter_screen_compatibility() -> void:
	var screen: ChapterScreen = CHAPTER_SCREEN_SCENE.instantiate() as ChapterScreen
	assert_not_null(screen)
	if screen == null:
		return

	var clean_chapters: Array[ChapterData] = screen.get_visible_chapters(true, false)
	var full_chapters: Array[ChapterData] = screen.get_visible_chapters(true, true)
	assert_eq(clean_chapters.size(), 2, "Clean-clone visible chapter count must stay 2.")
	assert_eq(full_chapters.size(), 7, "Full-asset visible chapter count must stay 7.")

	var starter: ChapterData = clean_chapters[0]
	var blockout: ChapterData = clean_chapters[1]
	assert_eq(starter.scene_path, STARTER_LEVEL_PATH)
	assert_eq(blockout.scene_path, BLOCKOUT_LEVEL_PATH)
	assert_true(
		screen.is_chapter_unlocked(starter, false),
		"SDK Starter Arena must be unlocked out of the box on a clean clone."
	)
	assert_false(
		screen.is_chapter_unlocked(blockout, false),
		"Fallback Blockout must be locked at default progression 1."
	)

	GlobalSettings.set_unlocked_chapters(blockout.chapter_index, true)
	assert_true(
		screen.is_chapter_unlocked(blockout, false),
		"Fallback Blockout must unlock once progression reaches its chapter_index."
	)

	screen.free()
