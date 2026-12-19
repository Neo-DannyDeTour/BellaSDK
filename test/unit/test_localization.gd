## Unit tests for localization boot sync, CSV integrity, dropdown metadata decoupling,
## and reactive UI refresh on NOTIFICATION_TRANSLATION_CHANGED.
extends GutTest

const CSV_PATH: String = "res://translations/translations.csv"
const VIDEO_OPTIONS_SCENE: PackedScene = preload("res://ui/video_options_panel.tscn")
const SAVE_SLOT_SCENE: PackedScene = preload("res://ui/save_slot.tscn")

var _orig_locale: String = "en"
var _orig_lang_setting: Variant = 0


func before_each() -> void:
	_orig_locale = TranslationServer.get_locale()
	_orig_lang_setting = GlobalSettings.get_setting("Gameplay", "language", 0)
	TranslationServer.set_locale("en")


func after_each() -> void:
	GlobalSettings.config.set_value("Gameplay", "language", _orig_lang_setting)
	TranslationServer.set_locale(_orig_locale)


## Verifies GlobalSettings centralizes SUPPORTED_LOCALES and restores saved locale on boot.
func test_boot_locale_restoration() -> void:
	var expected_locales: Array[String] = ["en", "es", "ru"]
	assert_eq(GlobalSettings.SUPPORTED_LOCALES, expected_locales)

	GlobalSettings.config.set_value("Gameplay", "language", 1)
	GlobalSettings.apply_saved_locale()
	assert_eq(TranslationServer.get_locale(), "es")

	GlobalSettings.config.set_value("Gameplay", "language", 2)
	GlobalSettings.apply_saved_locale()
	assert_eq(TranslationServer.get_locale(), "ru")

	GlobalSettings.config.set_value("Gameplay", "language", 0)
	GlobalSettings.apply_saved_locale()
	assert_eq(TranslationServer.get_locale(), "en")


## Verifies translations.csv has no trailing-newline mismatches, zero-width spaces,
## duplicate keys, or Cyrillic leaks in Spanish, and contains key repaired entries.
func test_translations_csv_integrity() -> void:
	var file: FileAccess = FileAccess.open(CSV_PATH, FileAccess.READ)
	assert_not_null(file, "translations.csv should be readable")
	if file == null:
		return

	var header: PackedStringArray = file.get_csv_line()
	assert_eq(header.size(), 4, "CSV header should have 4 columns")
	assert_eq(header[0], "id")
	assert_eq(header[1], "en")
	assert_eq(header[2], "es")
	assert_eq(header[3], "ru")

	var seen_keys: Dictionary = {}
	var cyrillic_regex: RegEx = RegEx.new()
	cyrillic_regex.compile("[\\x{0400}-\\x{04FF}]")
	var zwsp_chars: Array[String] = ["\u200b", "\u200c", "\u200d", "\ufeff"]

	while not file.eof_reached():
		var row: PackedStringArray = file.get_csv_line()
		if row.size() == 1 and row[0].is_empty():
			continue
		assert_eq(row.size(), 4, "Each CSV row must have 4 columns: " + str(row))
		if row.size() != 4:
			continue
		var key: String = row[0]
		var en_val: String = row[1]
		var es_val: String = row[2]
		var ru_val: String = row[3]

		assert_false(seen_keys.has(key), "Duplicate CSV key: " + key)
		seen_keys[key] = row

		assert_false(key.ends_with("\n"), "Key must not end with trailing newline: " + key)
		assert_false(en_val.ends_with("\n"), "EN value must not end with trailing newline: " + key)
		assert_false(es_val.ends_with("\n"), "ES value must not end with trailing newline: " + key)
		assert_false(ru_val.ends_with("\n"), "RU value must not end with trailing newline: " + key)

		for zw: String in zwsp_chars:
			assert_false(en_val.contains(zw), "Zero-width char in EN for key: " + key)
			assert_false(es_val.contains(zw), "Zero-width char in ES for key: " + key)
			assert_false(ru_val.contains(zw), "Zero-width char in RU for key: " + key)

		assert_null(
			cyrillic_regex.search(es_val),
			"Cyrillic text leaked into Spanish for key: " + key + " -> " + es_val
		)

	file.close()

	assert_true(seen_keys.has("Load"), "CSV must contain clean 'Load' key")
	assert_true(seen_keys.has("Overwrite"), "CSV must contain 'Overwrite' key")
	assert_true(seen_keys.has("DisplaySection"), "CSV must contain 'DisplaySection' tab key")
	assert_true(seen_keys.has("Vision & Contrast"), "CSV must contain 'Vision & Contrast' tab key")
	assert_eq(seen_keys["Reset"][2], "Restablecer")
	assert_eq(seen_keys["Restart"][2], "Reiniciar")
	assert_eq(seen_keys["VSync"][2], "Sincronización vertical")


## Verifies HorrorButton recalculates minimum width using tr() on NOTIFICATION_TRANSLATION_CHANGED.
func test_horror_button_refreshes_width_on_locale_change() -> void:
	var btn: HorrorButton = HorrorButton.new()
	var lbl: Label = Label.new()
	btn.add_child(lbl)
	btn.custom_text = "Options"
	btn.glitch_text = "No Options"
	add_child_autofree(btn)

	TranslationServer.set_locale("en")
	btn.notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
	var en_min: Vector2 = btn._get_minimum_size()

	TranslationServer.set_locale("ru")
	btn.notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
	var ru_min: Vector2 = btn._get_minimum_size()

	assert_gt(
		ru_min.x,
		en_min.x,
		"Russian HorrorButton minimum width should exceed shorter English label width"
	)
	assert_gte(btn.custom_minimum_size.x, ru_min.x)


## Verifies SettingsSearch rebuilds its index on NOTIFICATION_TRANSLATION_CHANGED
## and matches localized Spanish and Russian queries immediately.
func test_settings_search_rebuilds_catalog_on_locale_change() -> void:
	var search: SettingsSearch = SettingsSearch.new()
	var bar: LineEdit = LineEdit.new()
	bar.name = "SettingsSearchEdit"
	search.add_child(bar)
	bar.owner = search
	bar.unique_name_in_owner = true

	var results_panel: PanelContainer = PanelContainer.new()
	results_panel.name = "SearchResultsPanel"
	search.add_child(results_panel)
	results_panel.owner = search
	results_panel.unique_name_in_owner = true

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.name = "ScrollContainer"
	results_panel.add_child(scroll)
	scroll.owner = search

	var list: VBoxContainer = VBoxContainer.new()
	list.name = "SearchResultsList"
	scroll.add_child(list)
	list.owner = search
	list.unique_name_in_owner = true
	add_child_autofree(search)

	var dummy_panel: Control = Control.new()
	dummy_panel.name = "VideoPanel"
	var row: HBoxContainer = HBoxContainer.new()
	var lbl: Label = Label.new()
	lbl.text = "Resolution"
	var opt: OptionButton = OptionButton.new()
	row.add_child(lbl)
	row.add_child(opt)
	dummy_panel.add_child(row)
	add_child_autofree(dummy_panel)

	var tab_btn: Button = Button.new()
	tab_btn.text = "Graphics"
	add_child_autofree(tab_btn)

	var panels: Array[Control] = [dummy_panel]
	var tabs: Array[Button] = [tab_btn]
	search.build_index(panels, tabs)

	assert_eq(search._search_index.size(), 1)
	assert_eq(search._search_index[0]["title"], "Resolution")

	TranslationServer.set_locale("es")
	search.notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(search._search_index[0]["title"], "Resolución")
	assert_eq(search._search_index[0]["tab_name"], "Gráficos")
	search._on_search_text_changed("resolución")
	assert_eq(search.search_results_list.get_child_count(), 1)

	TranslationServer.set_locale("ru")
	search.notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(search._search_index[0]["title"], "Разрешение")
	assert_eq(search._search_index[0]["tab_name"], "Графика")
	search._on_search_text_changed("разрешение")
	assert_eq(search.search_results_list.get_child_count(), 1)


## Verifies SaveSlot localizes dynamic action/favorite text and refreshes on locale change.
func test_save_slot_refreshes_on_locale_change() -> void:
	TranslationServer.set_locale("en")
	var slot: SaveSlot = SAVE_SLOT_SCENE.instantiate() as SaveSlot
	assert_not_null(slot)
	add_child_autofree(slot)
	slot.setup({"id": "slot_1", "base_path": "/tmp/fake"}, true)
	assert_eq(slot.action_button.text, "Overwrite")

	TranslationServer.set_locale("es")
	slot.notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(slot.action_button.text, "Sobrescribir")
	assert_eq(slot.name_input.text, "Guardado desconocido")

	TranslationServer.set_locale("ru")
	slot.notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(slot.action_button.text, "Перезаписать")


## Verifies dropdowns in QualitySection, EffectsSection, DisplaySection, and ControlsPanel
## persist and restore canonical English IDs while displaying localized labels in ES/RU.
func test_dropdown_metadata_persists_canonical_values_in_non_english_locales() -> void:
	TranslationServer.set_locale("ru")

	var video_panel: VideoOptions = VIDEO_OPTIONS_SCENE.instantiate() as VideoOptions
	assert_not_null(video_panel)
	add_child_autofree(video_panel)

	var quality: QualitySection = video_panel.quality_section
	var effects: EffectsSection = video_panel.effects_section
	var display: DisplaySection = video_panel.display_section

	# QualitySection: VRS Texture
	SettingsControlHelpers.select_dropdown_text(quality.vrs_options, "Texture")
	var vrs_idx: int = quality.vrs_options.selected
	assert_eq(quality.vrs_options.get_item_text(vrs_idx), "Текстура")
	assert_eq(
		SettingsControlHelpers.get_dropdown_canonical_value(quality.vrs_options, vrs_idx), "Texture"
	)

	# EffectsSection: Tonemap Filmic
	SettingsControlHelpers.select_dropdown_text(effects.tonemap_options, "Filmic")
	var tm_idx: int = effects.tonemap_options.selected
	assert_eq(effects.tonemap_options.get_item_text(tm_idx), "Кинематографичный")
	assert_eq(
		SettingsControlHelpers.get_dropdown_canonical_value(effects.tonemap_options, tm_idx),
		"Filmic"
	)

	# DisplaySection: FPS Unlimited
	SettingsControlHelpers.select_dropdown_text(display.fps_options, "Unlimited")
	var fps_idx: int = display.fps_options.selected
	assert_eq(display.fps_options.get_item_text(fps_idx), "Без ограничений")
	assert_eq(
		SettingsControlHelpers.get_dropdown_canonical_value(display.fps_options, fps_idx),
		"Unlimited"
	)

	# ControlsPanel: Crouch Mode Toggle & Valve Mode Rapid Mash
	var controls: ControlsPanel = autofree(ControlsPanel.new())
	var crouch_opt: OptionButton = OptionButton.new()
	var sprint_opt: OptionButton = OptionButton.new()
	var valve_opt: OptionButton = OptionButton.new()
	controls.add_child(crouch_opt)
	controls.add_child(sprint_opt)
	controls.add_child(valve_opt)
	controls.crouch_mode_option = crouch_opt
	controls.sprint_mode_option = sprint_opt
	controls.valve_mode_option = valve_opt
	controls._setup_behavior_controls()

	SettingsControlHelpers.select_dropdown_text(controls.crouch_mode_option, "Toggle")
	var crouch_idx: int = controls.crouch_mode_option.selected
	assert_eq(controls.crouch_mode_option.get_item_text(crouch_idx), "Переключать")
	assert_eq(
		SettingsControlHelpers.get_dropdown_canonical_value(
			controls.crouch_mode_option, crouch_idx
		),
		"Toggle"
	)

	SettingsControlHelpers.select_dropdown_text(controls.valve_mode_option, "Rapid Mash")
	var valve_idx: int = controls.valve_mode_option.selected
	assert_eq(controls.valve_mode_option.get_item_text(valve_idx), "Быстрое нажатие")
	assert_eq(
		SettingsControlHelpers.get_dropdown_canonical_value(controls.valve_mode_option, valve_idx),
		"Rapid Mash"
	)
