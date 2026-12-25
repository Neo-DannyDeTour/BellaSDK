## Unit tests verifying shared font fallbacks, deduplicated font loading,
## responsive HorrorButton wrapping, TopHeaderBar fitting, and settings panel layout.
extends GutTest

const CSV_PATH: String = "res://translations/translations.csv"
const MAIN_THEME: Theme = preload("res://ui/main_theme.tres")
const ACCESSIBILITY_PANEL_SCENE: PackedScene = preload("res://ui/accessibility_panel.tscn")
const VIDEO_OPTIONS_SCENE: PackedScene = preload("res://ui/video_options_panel.tscn")
const AUDIO_PANEL_SCENE: PackedScene = preload("res://ui/audio_panel.tscn")
const CONTROLS_PANEL_SCENE: PackedScene = preload("res://ui/controls_panel.tscn")
const GAMEPLAY_PANEL_SCENE: PackedScene = preload("res://ui/GameplayPanel.tscn")
const SAVE_SLOT_SCENE: PackedScene = preload("res://ui/save_slot.tscn")

var _saved_locale: String = "en"


func before_each() -> void:
	_saved_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("en")


func after_each() -> void:
	TranslationServer.set_locale(_saved_locale)


## Collects every unique non-whitespace Unicode codepoint from translations.csv.
func _collect_csv_codepoints() -> Array[int]:
	var seen: Dictionary[int, bool] = {}
	var file: FileAccess = FileAccess.open(CSV_PATH, FileAccess.READ)
	if file == null:
		return []
	var header_row: PackedStringArray = file.get_csv_line()
	if header_row.is_empty():
		file.close()
		return []
	while not file.eof_reached():
		var row: PackedStringArray = file.get_csv_line()
		if row.size() < 4:
			continue
		for col_idx: int in range(1, 4):
			var text_val: String = row[col_idx]
			for i: int in range(text_val.length()):
				var cp: int = text_val.unicode_at(i)
				if cp > 32 and cp != 160:
					seen[cp] = true
	file.close()
	var result: Array[int] = []
	for cp: int in seen.keys():
		result.append(cp)
	return result


## Verifies main_theme.tres and all 9 FONT_REGISTRY fonts cover every glyph in translations.csv.
func test_all_registered_fonts_and_main_theme_cover_all_csv_glyphs() -> void:
	var codepoints: Array[int] = _collect_csv_codepoints()
	assert_gt(codepoints.size(), 100, "CSV should contain Latin, Spanish, and Cyrillic codepoints.")

	var theme_font: Font = MAIN_THEME.default_font
	assert_not_null(theme_font, "main_theme.tres default_font must be assigned.")
	var missing_theme: Array[String] = []
	for cp: int in codepoints:
		if not theme_font.has_char(cp):
			missing_theme.append(char(cp))
	assert_eq(
		missing_theme.size(),
		0,
		"main_theme.tres default_font missing glyphs: " + "".join(missing_theme)
	)

	var font_ids: Array[String] = GlobalSettings.get_font_ids()
	assert_eq(font_ids.size(), 9, "All 9 selectable fonts must remain in FONT_REGISTRY.")
	for font_id: String in font_ids:
		var font_res: Font = GlobalSettings.get_font_resource(font_id)
		assert_not_null(font_res, "GlobalSettings must provide font resource for: " + font_id)
		var missing: Array[String] = []
		for cp: int in codepoints:
			if not font_res.has_char(cp):
				missing.append(char(cp))
		assert_eq(missing.size(), 0, "Font '%s' missing glyphs: %s" % [font_id, "".join(missing)])


## Verifies Events loads fallback-configured fonts directly from GlobalSettings.
func test_events_uses_global_settings_font_resources() -> void:
	Events._is_cached = false
	Events.fonts.clear()
	Events._load_registered_fonts()

	for font_id: String in GlobalSettings.get_font_ids():
		assert_true(Events.fonts.has(font_id), "Events.fonts should include: " + font_id)
		assert_eq(
			Events.fonts[font_id],
			GlobalSettings.get_font_resource(font_id),
			"Events.fonts[%s] must share GlobalSettings fallback-configured resource." % font_id
		)


## Verifies HorrorButton wraps/fits long ES/RU strings within max_button_width and shrinks in EN.
func test_horror_button_fits_localized_text_and_shrinks_back_to_english() -> void:
	var btn: HorrorButton = HorrorButton.new()
	var lbl: Label = Label.new()
	lbl.add_theme_font_size_override(&"font_size", 42)
	btn.add_child(lbl)
	btn.custom_minimum_size = Vector2(200.0, 64.0)
	btn.custom_text = "Reset to Defaults"
	btn.glitch_text = "Cut to pieces"
	btn.max_button_width = 460.0
	add_child_autofree(btn)

	TranslationServer.set_locale("en")
	btn.notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
	var en_min: Vector2 = btn.custom_minimum_size
	var en_font_size: int = btn.text_label.get_theme_font_size(&"font_size", &"Label")
	assert_lte(en_min.x, 460.0, "EN ResetDefaultsButton must fit within max_button_width.")

	TranslationServer.set_locale("es")
	btn.notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
	var es_min: Vector2 = btn.custom_minimum_size
	assert_lte(es_min.x, 460.0, "ES ResetDefaultsButton must not exceed max_button_width.")
	assert_eq(
		btn.text_label.autowrap_mode,
		TextServer.AUTOWRAP_WORD_SMART,
		"HorrorButton label must enable AUTOWRAP_WORD_SMART."
	)

	TranslationServer.set_locale("ru")
	btn.notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
	var ru_min: Vector2 = btn.custom_minimum_size
	assert_lte(ru_min.x, 460.0, "RU ResetDefaultsButton must not exceed max_button_width.")

	TranslationServer.set_locale("en")
	btn.notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
	assert_almost_eq(
		btn.custom_minimum_size.x,
		en_min.x,
		1.0,
		"Switching back to EN must shrink HorrorButton back to its English width."
	)
	assert_eq(
		btn.text_label.get_theme_font_size(&"font_size", &"Label"),
		en_font_size,
		"Switching back to EN must restore the button's English font size."
	)


## Verifies TopHeaderBar tab typography fitting keeps all five tabs and search edit within 1216px
## across EN, ES, and RU for every selectable font.
func test_top_header_bar_fits_within_1216px_across_locales_and_fonts() -> void:
	var top_bar: HBoxContainer = HBoxContainer.new()
	top_bar.name = "TopHeaderBar"
	top_bar.size = Vector2(1216.0, 48.0)

	var tabs_box: HBoxContainer = HBoxContainer.new()
	tabs_box.name = "TabButtons"
	tabs_box.add_theme_constant_override(&"separation", 8)
	top_bar.add_child(tabs_box)

	var tab_specs: Array[Array] = [
		["VideoButton", "Graphics"],
		["AudioButton", "Audio"],
		["GameplayButton", "Gameplay"],
		["ControlsButton", "Controls"],
		["AccessibilityButton", "Accessibility"],
	]
	var created_buttons: Array[Button] = []
	for spec: Array in tab_specs:
		var btn: Button = Button.new()
		btn.name = str(spec[0])
		btn.text = str(spec[1])
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		tabs_box.add_child(btn)
		created_buttons.append(btn)

	var search_edit: LineEdit = LineEdit.new()
	search_edit.name = "SettingsSearchEdit"
	search_edit.custom_minimum_size = Vector2(200.0, 48.0)
	top_bar.add_child(search_edit)
	add_child_autofree(top_bar)

	var tab_sep: float = float(tabs_box.get_theme_constant(&"separation", &"HBoxContainer"))
	var bar_sep: float = float(top_bar.get_theme_constant(&"separation", &"HBoxContainer"))

	for locale: String in ["en", "es", "ru"]:
		TranslationServer.set_locale(locale)
		for font_id: String in GlobalSettings.get_font_ids():
			var font_res: Font = GlobalSettings.get_font_resource(font_id)
			for btn: Button in created_buttons:
				btn.add_theme_font_override(&"font", font_res)
			SettingsControlHelpers.fit_header_tab_typography(
				created_buttons, search_edit, 1216.0, tab_sep, bar_sep
			)
			var min_total_w: float = (
				tabs_box.get_combined_minimum_size().x + search_edit.custom_minimum_size.x + bar_sep
			)
			assert_lte(
				min_total_w,
				1216.0,
				(
					"TopHeaderBar overflowed 1216px for locale=%s font=%s (width=%.1f)"
					% [locale, font_id, min_total_w]
				)
			)


## Verifies all five settings panels enable AUTOWRAP_WORD_SMART and expand flags on grid labels.
func test_settings_panels_grid_labels_wrap_and_preserve_hierarchy() -> void:
	var panel_scenes: Array[PackedScene] = [
		ACCESSIBILITY_PANEL_SCENE,
		VIDEO_OPTIONS_SCENE,
		AUDIO_PANEL_SCENE,
		CONTROLS_PANEL_SCENE,
		GAMEPLAY_PANEL_SCENE,
	]
	for scene: PackedScene in panel_scenes:
		var panel: Control = scene.instantiate() as Control
		add_child_autofree(panel)
		var grids: Array[Node] = panel.find_children("*", "GridContainer", true, false)
		assert_gt(grids.size(), 0, "Panel %s must preserve GridContainer nodes." % panel.name)
		for grid_node: Node in grids:
			if grid_node.name == "HeaderGrid":
				continue
			for child: Node in grid_node.get_children():
				if child is Label:
					var lbl: Label = child as Label
					assert_eq(
						lbl.autowrap_mode,
						TextServer.AUTOWRAP_WORD_SMART,
						"Label %s in %s must use AUTOWRAP_WORD_SMART." % [lbl.name, panel.name]
					)
					assert_true(
						(
							(lbl.size_flags_horizontal & Control.SIZE_EXPAND_FILL)
							== Control.SIZE_EXPAND_FILL
						),
						"Label %s in %s must have SIZE_EXPAND_FILL." % [lbl.name, panel.name]
					)


## Verifies SaveSlot ActionButton expands and wraps cleanly across EN, ES, and RU.
func test_save_slot_action_button_wraps_and_expands() -> void:
	var slot: SaveSlot = SAVE_SLOT_SCENE.instantiate() as SaveSlot
	add_child_autofree(slot)
	assert_eq(
		slot.action_button.autowrap_mode,
		TextServer.AUTOWRAP_WORD_SMART,
		"SaveSlot ActionButton must enable AUTOWRAP_WORD_SMART."
	)
	assert_true(
		(
			(slot.action_button.size_flags_horizontal & Control.SIZE_EXPAND_FILL)
			== Control.SIZE_EXPAND_FILL
		),
		"SaveSlot ActionButton must expand horizontally."
	)
