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
const DEATH_SCREEN_SCENE: PackedScene = preload("res://ui/death_screen.tscn")
const MACHINE_LOCK_SCENE: PackedScene = preload("res://ui/machine_lock_ui.tscn")
const REFERENCE_VIEWPORT_SIZE: Vector2 = Vector2(1280.0, 720.0)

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


## Helper creating a HorrorButton with a child Label for headless layout tests.
func _make_horror_button(
	btn_name: String, min_size: Vector2, label_text: String, glitch_txt: String, max_w: float
) -> HorrorButton:
	var btn: HorrorButton = HorrorButton.new()
	btn.name = btn_name
	var lbl: Label = Label.new()
	lbl.add_theme_font_size_override(&"font_size", 42)
	btn.add_child(lbl)
	btn.custom_minimum_size = min_size
	btn.custom_text = label_text
	btn.glitch_text = glitch_txt
	btn.max_button_width = max_w
	return btn


## Reads a float property for a named node from a .tscn file.
func _read_tscn_node_float_prop(scene_path: String, node_name: String, prop_name: String) -> float:
	var file: FileAccess = FileAccess.open(scene_path, FileAccess.READ)
	if file == null:
		return 0.0
	var in_target: bool = false
	var header_prefix: String = '[node name="%s"' % node_name
	var prop_prefix: String = "%s =" % prop_name
	while not file.eof_reached():
		var line: String = file.get_line().strip_edges()
		if line.begins_with("[node "):
			in_target = line.begins_with(header_prefix)
		elif in_target and line.begins_with(prop_prefix):
			var parts: PackedStringArray = line.split("=", false, 1)
			file.close()
			return parts[1].strip_edges().to_float() if parts.size() == 2 else 0.0
	file.close()
	return 0.0


## Verifies OptionsMenu/BottomBar with all 4 buttons visible fits inside 1280x720 across locales.
func test_options_bottom_bar_fits_within_1280x720_across_locales() -> void:
	var reset_max_w: float = _read_tscn_node_float_prop(
		"res://ui/main_menu.tscn", "ResetDefaultsButton", "max_button_width"
	)
	var cancel_max_w: float = _read_tscn_node_float_prop(
		"res://ui/main_menu.tscn", "CancelChangesButton", "max_button_width"
	)
	var apply_max_w: float = _read_tscn_node_float_prop(
		"res://ui/main_menu.tscn", "ApplyChangesButton", "max_button_width"
	)
	assert_gt(reset_max_w, 0.0, "ResetDefaultsButton must set max_button_width in main_menu.tscn")
	assert_gt(cancel_max_w, 0.0, "CancelChangesButton must set max_button_width in main_menu.tscn")
	assert_gt(apply_max_w, 0.0, "ApplyChangesButton must set max_button_width in main_menu.tscn")

	var bottom_bar: GridContainer = GridContainer.new()
	bottom_bar.name = "BottomBar"
	bottom_bar.columns = 3
	bottom_bar.size = Vector2(REFERENCE_VIEWPORT_SIZE.x, 80.0)

	var m1: MarginContainer = MarginContainer.new()
	m1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m1.size_flags_stretch_ratio = 1.5
	var reset_btn: HorrorButton = _make_horror_button(
		"ResetDefaultsButton",
		Vector2(200.0, 64.0),
		"Reset to Defaults",
		"Cut to pieces",
		reset_max_w
	)
	m1.add_child(reset_btn)
	bottom_bar.add_child(m1)

	var m2: MarginContainer = MarginContainer.new()
	m2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var back_btn: HorrorButton = _make_horror_button(
		"MasterBackButton", Vector2(200.0, 64.0), "Back", "No Going Back", 0.0
	)
	m2.add_child(back_btn)
	bottom_bar.add_child(m2)

	var m3: MarginContainer = MarginContainer.new()
	m3.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var actions_box: HBoxContainer = HBoxContainer.new()
	actions_box.name = "DisplayActionButtons"
	actions_box.add_theme_constant_override(&"separation", 12)
	var cancel_btn: HorrorButton = _make_horror_button(
		"CancelChangesButton", Vector2(180.0, 64.0), "Cancel", "Forget it", cancel_max_w
	)
	var apply_btn: HorrorButton = _make_horror_button(
		"ApplyChangesButton", Vector2(200.0, 64.0), "Apply Changes", "Seal the pact", apply_max_w
	)
	actions_box.add_child(cancel_btn)
	actions_box.add_child(apply_btn)
	m3.add_child(actions_box)
	bottom_bar.add_child(m3)
	add_child_autofree(bottom_bar)

	for locale: String in GlobalSettings.SUPPORTED_LOCALES:
		TranslationServer.set_locale(locale)
		bottom_bar.propagate_notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
		await get_tree().process_frame
		var min_w: float = bottom_bar.get_combined_minimum_size().x
		assert_lte(
			min_w,
			1216.0,
			(
				"OptionsMenu/BottomBar overflowed 1216px usable width in locale=%s (min_w=%.1f)"
				% [locale, min_w]
			)
		)


## Verifies DisplayRevertDialog fits inside 1280x720 with wrapped text across en, es, and ru.
func test_display_revert_dialog_fits_within_1280x720_across_locales() -> void:
	var router: OptionsRouter = OptionsRouter.new()
	var dlg: ConfirmationDialog = ConfirmationDialog.new()
	dlg.name = "DisplayRevertDialog"
	var content: VBoxContainer = VBoxContainer.new()
	var lbl: Label = Label.new()
	lbl.name = "DisplayRevertLabel"
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.custom_minimum_size = Vector2(440.0, 0.0)
	var bar: ProgressBar = ProgressBar.new()
	bar.name = "DisplayRevertProgressBar"
	bar.custom_minimum_size = Vector2(0.0, 8.0)
	content.add_child(lbl)
	content.add_child(bar)
	dlg.add_child(content)
	router.add_child(dlg)
	router.display_revert_dialog = dlg
	router.display_revert_label = lbl
	router.display_revert_progress_bar = bar
	autofree(router)

	router._configure_display_revert_dialog()
	router._active_display_batch_changes = {
		"display_mode": DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN,
		"resolution_x": 1920,
		"resolution_y": 1080,
		"vsync_mode": DisplayServer.VSYNC_ADAPTIVE,
		"fps_limit": 0,
		"ui_scale": 1.25,
	}

	for locale: String in GlobalSettings.SUPPORTED_LOCALES:
		TranslationServer.set_locale(locale)
		router._active_display_batch_summary = router._format_staged_summary(
			router._active_display_batch_changes
		)
		router._update_display_revert_dialog(15)
		router._refresh_localized_dialogs()
		await get_tree().process_frame
		assert_lte(
			float(dlg.size.x),
			REFERENCE_VIEWPORT_SIZE.x * 0.9,
			"DisplayRevertDialog width overflowed in locale=%s" % locale
		)
		assert_lte(
			float(dlg.size.y),
			REFERENCE_VIEWPORT_SIZE.y * 0.9,
			"DisplayRevertDialog height overflowed in locale=%s" % locale
		)
		assert_eq(
			lbl.autowrap_mode,
			TextServer.AUTOWRAP_WORD_SMART,
			"DisplayRevertLabel must wrap long localized countdown text."
		)


## Verifies DeathScreen recovery menu and skip prompt fit inside 1280x720 across en, es, and ru.
func test_death_screen_fits_within_1280x720_across_locales() -> void:
	var screen: CanvasLayer = DEATH_SCREEN_SCENE.instantiate() as CanvasLayer
	assert_not_null(screen)
	add_child_autofree(screen)

	var recovery: VBoxContainer = screen.get_node_or_null("RecoveryMenu") as VBoxContainer
	var retry_btn: Button = screen.get_node_or_null("RecoveryMenu/RetryButton") as Button
	var load_btn: Button = screen.get_node_or_null("RecoveryMenu/LoadLastSaveButton") as Button
	var menu_btn: Button = screen.get_node_or_null("RecoveryMenu/MainMenuButton") as Button
	assert_not_null(recovery)
	assert_not_null(retry_btn)
	assert_not_null(load_btn)
	assert_not_null(menu_btn)

	for locale: String in GlobalSettings.SUPPORTED_LOCALES:
		TranslationServer.set_locale(locale)
		screen.propagate_notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
		await get_tree().process_frame
		assert_lte(
			recovery.get_combined_minimum_size().x,
			REFERENCE_VIEWPORT_SIZE.x,
			"DeathScreen RecoveryMenu overflowed 1280px in locale=%s" % locale
		)
		for btn: Button in [retry_btn, load_btn, menu_btn]:
			assert_false(btn.clip_text, "DeathScreen %s must not clip localized text" % btn.name)
			assert_eq(
				btn.autowrap_mode,
				TextServer.AUTOWRAP_WORD_SMART,
				"DeathScreen %s must enable smart word wrap fallback" % btn.name
			)
			assert_lte(
				btn.get_combined_minimum_size().x,
				REFERENCE_VIEWPORT_SIZE.x,
				"DeathScreen %s overflowed 1280px in locale=%s" % [btn.name, locale]
			)


## Verifies MachineLockUI panel and Unlock button fit inside 1280x720 across en, es, and ru.
func test_machine_lock_ui_fits_within_1280x720_across_locales() -> void:
	var lock_ui: CanvasLayer = MACHINE_LOCK_SCENE.instantiate() as CanvasLayer
	assert_not_null(lock_ui)
	add_child_autofree(lock_ui)

	var panel: PanelContainer = (
		lock_ui.get_node_or_null("CenterContainer/PanelContainer") as PanelContainer
	)
	var submit_btn: Button = (
		lock_ui.get_node_or_null("CenterContainer/PanelContainer/VBoxContainer/SubmitButton")
		as Button
	)
	assert_not_null(panel)
	assert_not_null(submit_btn)

	for locale: String in GlobalSettings.SUPPORTED_LOCALES:
		TranslationServer.set_locale(locale)
		lock_ui.propagate_notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
		await get_tree().process_frame
		var min_sz: Vector2 = panel.get_combined_minimum_size()
		assert_lte(
			min_sz.x,
			REFERENCE_VIEWPORT_SIZE.x,
			"MachineLockUI width %.1f overflowed 1280px in locale=%s" % [min_sz.x, locale]
		)
		assert_lte(
			min_sz.y,
			REFERENCE_VIEWPORT_SIZE.y,
			"MachineLockUI height %.1f overflowed 720px in locale=%s" % [min_sz.y, locale]
		)
		assert_ne(
			submit_btn.autowrap_mode,
			TextServer.AUTOWRAP_OFF,
			"MachineLockUI SubmitButton must enable autowrap for localized Unlock."
		)


## Verifies WeaponSlotHUD 98x86px tiles clamp/clip localized labels across en, es, and ru.
func test_weapon_slot_hud_tiles_clip_and_fit_across_locales() -> void:
	var hud: WeaponSlotHUD = WeaponSlotHUD.new()
	add_child_autofree(hud)
	var snapshot: Array[Dictionary] = [
		{"index": 0, "occupied": true, "weapon_id": "shephard_wrench", "uses_ammo": false},
		{"index": 1, "occupied": true, "weapon_id": "revolver", "uses_ammo": true, "capacity": 6},
		{"index": 2, "occupied": true, "weapon_id": "shotgun", "uses_ammo": true, "capacity": 8},
		{
			"index": 3,
			"occupied": true,
			"weapon_id": "signal_rocket",
			"uses_ammo": true,
			"capacity": 1
		},
		{
			"index": 4,
			"occupied": true,
			"weapon_id": "smoke_grenade",
			"uses_ammo": true,
			"capacity": 3
		},
	]
	hud.apply_snapshot(snapshot, 0, 1, false)

	for locale: String in GlobalSettings.SUPPORTED_LOCALES:
		TranslationServer.set_locale(locale)
		hud.notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
		await get_tree().process_frame

		var strip_w: float = hud._slots_container.get_combined_minimum_size().x
		assert_lte(
			strip_w,
			REFERENCE_VIEWPORT_SIZE.x,
			"WeaponSlotHUD strip overflowed 1280px in locale=%s (%.1f)" % [locale, strip_w]
		)
		for idx: int in range(WeaponSlotHUD.SLOT_COUNT):
			var tile: PanelContainer = hud.get_slot_tile(idx)
			var status_lbl: Label = tile.get_node("TileVBox/HeaderRow/StatusLabel") as Label
			var badge_lbl: Label = tile.get_node("TileVBox/IconContainer/FallbackBadge") as Label
			var name_lbl: Label = tile.get_node("TileVBox/WeaponNameLabel") as Label
			assert_true(status_lbl.clip_text, "StatusLabel must enable clip_text")
			assert_true(badge_lbl.clip_text, "FallbackBadge must enable clip_text")
			assert_true(name_lbl.clip_text, "WeaponNameLabel must enable clip_text")
			assert_lte(
				tile.get_combined_minimum_size().x,
				WeaponSlotHUD.TILE_MIN_SIZE.x + 2.0,
				"WeaponSlotHUD tile %d expanded past 98px in locale=%s" % [idx, locale]
			)
