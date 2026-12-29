## Unit tests for MenuStatusBanner and its integration in SaveLoadPanel, SettingsSearch,
## and ChapterScreen.
class_name TestMenuStatusBanner
extends GutTest

const SAVE_LOAD_PANEL_SCENE: PackedScene = preload("res://ui/save_load_panel.tscn")
const CHAPTER_SCREEN_SCENE: PackedScene = preload("res://ui/menu_chapter_screen.tscn")

## Saved locale restored after each test.
var _initial_locale: String = "en"

## Temporary backup of any existing saves if needed.
var _created_save_ids: Array[String] = []


## Subclass of [ChapterScreen] allowing deterministic testing of asset gating and loader errors.
class MockChapterScreen:
	extends ChapterScreen

	var simulate_full_assets: bool = false
	var simulate_loader_failure: bool = false

	func _has_full_production_assets() -> bool:
		return simulate_full_assets

	func _is_fast_level_loader_available() -> bool:
		if simulate_loader_failure:
			return false
		return super._is_fast_level_loader_available()


func before_each() -> void:
	_initial_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("en")
	_created_save_ids.clear()
	if is_instance_valid(UIFocusManager):
		UIFocusManager.clear_history()
		UIFocusManager.set_input_modality(UIFocusManager.InputModality.MOUSE)


func after_each() -> void:
	TranslationServer.set_locale(_initial_locale)
	for sid: String in _created_save_ids:
		SaveManager.delete_save(sid)
	_created_save_ids.clear()
	if is_instance_valid(UIFocusManager):
		UIFocusManager.clear_history()
	await get_tree().process_frame


## Removes all save files from user://saves/ for empty-list tests.
func _clear_all_saves() -> void:
	for entry: Dictionary in SaveManager.get_all_saves():
		var sid: String = str(entry.get("id", ""))
		if not sid.is_empty():
			SaveManager.delete_save(sid)


## Builds a lightweight SettingsSearch hierarchy matching main_menu.tscn.
func _create_settings_search() -> SettingsSearch:
	var search: SettingsSearch = SettingsSearch.new()

	var edit: LineEdit = LineEdit.new()
	edit.name = "SettingsSearchEdit"
	edit.unique_name_in_owner = true
	search.add_child(edit)
	edit.owner = search

	var anchor: Control = Control.new()
	anchor.name = "SearchDropdownAnchor"
	search.add_child(anchor)
	anchor.owner = search

	var panel: Panel = Panel.new()
	panel.name = "SearchResultsPanel"
	panel.unique_name_in_owner = true
	anchor.add_child(panel)
	panel.owner = search

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.name = "ScrollContainer"
	scroll.follow_focus = true
	panel.add_child(scroll)
	scroll.owner = search

	var list: VBoxContainer = VBoxContainer.new()
	list.name = "SearchResultsList"
	list.unique_name_in_owner = true
	scroll.add_child(list)
	list.owner = search

	add_child_autofree(search)
	return search


## Verifies MenuStatusBanner supports all 5 tones, format args, clear_status, and live locale swaps.
func test_menu_status_banner_tones_and_live_translation_updates() -> void:
	var banner: MenuStatusBanner = MenuStatusBanner.new()
	add_child_autofree(banner)

	assert_false(banner.visible, "Banner must start hidden with no message.")
	assert_eq(banner.focus_mode, Control.FOCUS_NONE, "Banner must never steal focus.")

	banner.show_info(
		"Some chapters require the optional full production asset pack (%d hidden).", [5]
	)
	assert_true(banner.visible)
	assert_eq(banner.get_tone(), MenuStatusBanner.Tone.INFO)
	assert_true(banner.get_message_text().contains("5"))

	TranslationServer.set_locale("es")
	assert_true(
		banner.get_message_text().contains("ocultos") or banner.get_message_text().contains("5"),
		"Banner must re-translate immediately to Spanish on locale change."
	)
	assert_ne(
		banner.get_message_text(),
		"Some chapters require the optional full production asset pack (5 hidden).",
		"Spanish banner text must differ from English."
	)

	TranslationServer.set_locale("ru")
	assert_true(
		banner.get_message_text().contains("5"),
		"Russian banner text must preserve format arguments."
	)
	assert_ne(
		banner.get_message_text(),
		"Some chapters require the optional full production asset pack (5 hidden).",
		"Russian banner text must differ from English."
	)

	TranslationServer.set_locale("en")
	banner.show_empty("No matching settings found.")
	assert_eq(banner.get_tone(), MenuStatusBanner.Tone.EMPTY)
	assert_eq(banner.get_message_text(), "No matching settings found.")

	banner.show_loading("Saving game...")
	assert_eq(banner.get_tone(), MenuStatusBanner.Tone.LOADING)
	assert_eq(banner.get_message_text(), "Saving game...")

	banner.show_success("Game saved.")
	assert_eq(banner.get_tone(), MenuStatusBanner.Tone.SUCCESS)
	assert_eq(banner.get_message_text(), "Game saved.")

	banner.show_error("Unable to launch chapter: scene path is not configured.")
	assert_eq(banner.get_tone(), MenuStatusBanner.Tone.ERROR)

	banner.clear_status()
	assert_false(banner.visible, "clear_status() must hide the banner.")
	assert_eq(banner.get_message_key(), "", "clear_status() must clear the stored key.")


## Verifies SaveLoadPanel shows mode-specific empty banners and sets safe focus when empty.
func test_save_load_panel_empty_state_and_focus_in_save_and_load_modes() -> void:
	_clear_all_saves()

	var panel: Panel = SAVE_LOAD_PANEL_SCENE.instantiate() as Panel
	assert_not_null(panel)
	add_child_autofree(panel)

	var banner: MenuStatusBanner = panel.get_node("%StatusBanner") as MenuStatusBanner
	var list_container: VBoxContainer = panel.get_node("%SaveListContainer") as VBoxContainer
	var create_btn: Button = panel.get_node("%CreateNewSaveButton") as Button
	var close_btn: Button = panel.get_node("%CloseSaveMenuButton") as Button

	assert_not_null(banner, "SaveLoadPanel must mount %StatusBanner.")
	assert_ne(
		banner.get_parent(),
		list_container,
		"StatusBanner must live outside SaveListContainer so slot helpers stay accurate."
	)

	# Save mode with zero saves
	panel.call(&"set_mode", true)
	panel.visible = true
	await get_tree().process_frame
	assert_eq(list_container.get_child_count(), 0)
	assert_true(banner.visible, "Empty Save mode must show status banner.")
	assert_eq(banner.get_tone(), MenuStatusBanner.Tone.EMPTY)
	assert_eq(
		banner.get_message_key(), "No saves yet. Use '+ CREATE NEW SAVE' to create your first save."
	)
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		create_btn,
		"Empty Save mode must focus CreateNewSaveButton."
	)

	# Live locale switch updates empty banner immediately
	TranslationServer.set_locale("es")
	assert_ne(
		banner.get_message_text(),
		"No saves yet. Use '+ CREATE NEW SAVE' to create your first save."
	)
	TranslationServer.set_locale("ru")
	assert_ne(
		banner.get_message_text(),
		"No saves yet. Use '+ CREATE NEW SAVE' to create your first save."
	)
	TranslationServer.set_locale("en")

	# Load mode with zero saves
	panel.call(&"set_mode", false)
	assert_true(banner.visible, "Empty Load mode must show status banner.")
	assert_eq(banner.get_tone(), MenuStatusBanner.Tone.EMPTY)
	assert_eq(
		banner.get_message_key(), "No saved games found. Save your progress during gameplay first."
	)
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		close_btn,
		"Empty Load mode must focus CloseSaveMenuButton."
	)


## Verifies SaveLoadPanel disables create button while saving, blocks rapid clicks, and resets.
func test_save_load_panel_save_in_progress_guard_and_failure_recovery() -> void:
	_clear_all_saves()

	var panel: Panel = SAVE_LOAD_PANEL_SCENE.instantiate() as Panel
	assert_not_null(panel)
	add_child_autofree(panel)

	var banner: MenuStatusBanner = panel.get_node("%StatusBanner") as MenuStatusBanner
	var create_btn: Button = panel.get_node("%CreateNewSaveButton") as Button

	panel.call(&"set_mode", true)
	panel.visible = true

	# Simulate active save-in-progress state and verify double-click guard + failure reset
	panel.call(&"_set_save_in_progress", true)
	banner.show_loading("Saving game...")
	assert_true(create_btn.disabled, "CreateNewSaveButton must disable while saving.")
	assert_eq(create_btn.text, "Saving...", "CreateNewSaveButton must show saving label.")
	assert_eq(banner.get_tone(), MenuStatusBanner.Tone.LOADING)

	# Calling _on_create_new_save_pressed while _save_in_progress is true must be a no-op
	var saves_before: int = SaveManager.get_all_saves().size()
	panel.call(&"_on_create_new_save_pressed")
	assert_eq(
		SaveManager.get_all_saves().size(),
		saves_before,
		"Rapid click while save is in progress must not start another save."
	)

	# save_failed must re-enable CreateNewSaveButton and restore empty banner
	SaveManager.save_failed.emit("Disk full.")
	assert_false(create_btn.disabled, "save_failed must re-enable CreateNewSaveButton.")
	assert_eq(create_btn.text, "+ CREATE NEW SAVE")
	assert_eq(banner.get_tone(), MenuStatusBanner.Tone.EMPTY)
	assert_true(bool(panel.call(&"close_active_dialog")))

	# save_completed after saving shows confirmation banner and re-enables button
	panel.call(&"_set_save_in_progress", true)
	banner.show_loading("Saving game...")
	SaveManager.save_completed.emit()
	assert_false(create_btn.disabled, "save_completed must re-enable CreateNewSaveButton.")
	assert_true(banner.visible, "save_completed must display confirmation banner.")
	assert_eq(banner.get_tone(), MenuStatusBanner.Tone.SUCCESS)
	assert_eq(banner.get_message_key(), "Game saved.")

	# Panel hide resets save-in-progress guard and hides banner
	panel.call(&"_set_save_in_progress", true)
	panel.visible = false
	assert_false(create_btn.disabled, "Hiding panel must reset save-in-progress guard.")
	assert_false(banner.visible, "Hiding panel must clear status banner.")


## Verifies SettingsSearch keeps dropdown open with empty banner on zero matches and keeps focus.
func test_settings_search_zero_match_shows_empty_banner_and_keeps_focus() -> void:
	var search: SettingsSearch = _create_settings_search()

	var mock_panel: VBoxContainer = VBoxContainer.new()
	var row: HBoxContainer = HBoxContainer.new()
	var lbl: Label = Label.new()
	lbl.text = "Master Volume"
	var slider: HSlider = HSlider.new()
	row.add_child(lbl)
	row.add_child(slider)
	mock_panel.add_child(row)
	add_child_autofree(mock_panel)

	var tab_btn: Button = Button.new()
	tab_btn.text = "Audio"
	add_child_autofree(tab_btn)

	search.build_index([mock_panel], [tab_btn])
	search.search_bar.grab_focus()

	search.search_bar.text = "zzzz_unmatched_setting"
	search.search_bar.text_changed.emit("zzzz_unmatched_setting")

	assert_true(
		search.search_results_panel.visible,
		"SearchResultsPanel must remain visible for unmatched non-empty queries."
	)
	assert_not_null(search.search_empty_banner, "SettingsSearch must have SearchEmptyBanner.")
	assert_true(search.search_empty_banner.visible, "Empty banner must be visible on zero matches.")
	assert_eq(search.search_empty_banner.get_tone(), MenuStatusBanner.Tone.EMPTY)
	assert_eq(search.search_empty_banner.get_message_key(), "No matching settings found.")
	assert_eq(
		search.search_bar.focus_neighbor_bottom,
		NodePath(""),
		"Zero-match state must not leave stale focus_neighbor_bottom."
	)
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		search.search_bar,
		"Focus must stay safely on search_bar when zero settings match."
	)

	# Live locale switch updates empty banner immediately
	TranslationServer.set_locale("es")
	assert_ne(search.search_empty_banner.get_message_text(), "No matching settings found.")
	TranslationServer.set_locale("ru")
	assert_ne(search.search_empty_banner.get_message_text(), "No matching settings found.")
	TranslationServer.set_locale("en")

	# Clearing query hides SearchResultsPanel and empty banner
	search.search_bar.text = ""
	search.search_bar.text_changed.emit("")
	assert_false(
		search.search_results_panel.visible,
		"Clearing the search query must hide SearchResultsPanel."
	)
	assert_false(search.search_empty_banner.visible, "Clearing query must hide empty banner.")


## Verifies ChapterScreen shows clean-clone notice, empty state, and pre-loader errors.
func test_chapter_screen_clean_clone_notice_empty_state_and_preloader_errors() -> void:
	# 1. Clean-clone notice when production chapters are filtered out
	var screen: ChapterScreen = CHAPTER_SCREEN_SCENE.instantiate() as ChapterScreen
	assert_not_null(screen)
	add_child_autofree(screen)

	var banner: MenuStatusBanner = screen.get_node("%StatusBanner") as MenuStatusBanner
	assert_not_null(banner, "ChapterScreen must mount %StatusBanner.")
	if not AssetAvailability.has_full_production_assets():
		assert_true(banner.visible, "Clean-clone ChapterScreen must show asset-pack info banner.")
		assert_eq(banner.get_tone(), MenuStatusBanner.Tone.INFO)
		assert_eq(
			banner.get_message_key(),
			"Some chapters require the optional full production asset pack (%d hidden)."
		)

		TranslationServer.set_locale("es")
		assert_ne(
			banner.get_message_text(),
			"Some chapters require the optional full production asset pack (5 hidden)."
		)
		TranslationServer.set_locale("en")

	# 2. Empty chapter list disables PlayButton and shows empty-state banner
	var empty_screen: ChapterScreen = CHAPTER_SCREEN_SCENE.instantiate() as ChapterScreen
	empty_screen.chapters = []
	add_child_autofree(empty_screen)

	var empty_banner: MenuStatusBanner = empty_screen.get_node("%StatusBanner") as MenuStatusBanner
	assert_true(empty_screen.play_button.disabled, "PlayButton must disable when list is empty.")
	assert_true(empty_banner.visible, "Empty chapter list must display empty-state banner.")
	assert_eq(empty_banner.get_tone(), MenuStatusBanner.Tone.EMPTY)
	assert_eq(empty_banner.get_message_key(), "No chapters are currently available.")

	# 3. Pre-loader failure: empty scene_path shows inline error notice
	var bad_chapter: ChapterData = ChapterData.new()
	bad_chapter.chapter_name = "Broken Chapter"
	bad_chapter.description = "Missing scene path."
	bad_chapter.scene_path = ""
	empty_screen.selected_chapter = bad_chapter
	empty_screen.play_button.disabled = false
	empty_screen.call(&"_on_play_pressed")
	assert_push_warning("No valid scene path assigned", "Empty scene_path should warn.")
	assert_true(empty_banner.visible)
	assert_eq(empty_banner.get_tone(), MenuStatusBanner.Tone.ERROR)
	assert_eq(
		empty_banner.get_message_key(), "Unable to launch chapter: scene path is not configured."
	)

	# 4. Pre-loader failure: LoadingScreen instantiation failure restores controls and shows error
	var loader_fail_screen: MockChapterScreen = MockChapterScreen.new()
	loader_fail_screen.simulate_loader_failure = true
	var play_btn: Button = Button.new()
	play_btn.name = "PlayButton"
	play_btn.unique_name_in_owner = true
	var back_btn: Button = Button.new()
	back_btn.name = "BackButton"
	back_btn.unique_name_in_owner = true
	var list_box: HBoxContainer = HBoxContainer.new()
	list_box.name = "ChapterList"
	list_box.unique_name_in_owner = true
	var tpl: VBoxContainer = VBoxContainer.new()
	tpl.name = "ChapterButtonTemplate"
	tpl.unique_name_in_owner = true
	list_box.add_child(tpl)
	var d_title: Label = Label.new()
	d_title.name = "DescTitle"
	d_title.unique_name_in_owner = true
	var d_text: RichTextLabel = RichTextLabel.new()
	d_text.name = "DescText"
	d_text.unique_name_in_owner = true
	var bg: TextureRect = TextureRect.new()
	bg.name = "Background"
	bg.unique_name_in_owner = true
	var mock_banner: MenuStatusBanner = MenuStatusBanner.new()
	mock_banner.name = "StatusBanner"
	mock_banner.unique_name_in_owner = true

	for node: Node in [play_btn, back_btn, list_box, d_title, d_text, bg, mock_banner]:
		loader_fail_screen.add_child(node)
		node.owner = loader_fail_screen
	tpl.owner = loader_fail_screen

	var valid_chapter: ChapterData = ChapterData.new()
	valid_chapter.chapter_name = "Starter"
	valid_chapter.scene_path = "res://levels/sdk_starter.tscn"
	loader_fail_screen.chapters = [valid_chapter]
	add_child_autofree(loader_fail_screen)

	await loader_fail_screen._on_play_pressed()
	assert_false(
		loader_fail_screen.play_button.disabled,
		"Pre-loader instantiation failure must restore PlayButton."
	)
	assert_true(mock_banner.visible)
	assert_eq(mock_banner.get_tone(), MenuStatusBanner.Tone.ERROR)
	assert_eq(
		mock_banner.get_message_key(),
		"Unable to launch chapter: loading screen could not be initialized."
	)

	# 5. Post-loader failure does not duplicate error UI on ChapterScreen's status banner
	mock_banner.clear_status()
	loader_fail_screen._on_loading_transition_failed("res://levels/sdk_starter.tscn", "Aborted")
	assert_false(
		mock_banner.visible,
		"Post-loader transition_failed must leave error UI to LoadingScreen RecoveryOverlay."
	)
