## Unit tests for localization boot sync, CSV integrity, dropdown metadata decoupling,
## and reactive UI refresh on NOTIFICATION_TRANSLATION_CHANGED.
extends GutTest

const CSV_PATH: String = "res://translations/translations.csv"
const VIDEO_OPTIONS_SCENE: PackedScene = preload("res://ui/video_options_panel.tscn")
const SAVE_SLOT_SCENE: PackedScene = preload("res://ui/save_slot.tscn")
const SAVE_LOAD_PANEL_SCENE: PackedScene = preload("res://ui/save_load_panel.tscn")
const CHAPTER_SCREEN_SCENE: PackedScene = preload("res://ui/menu_chapter_screen.tscn")
const UI_SCENE: PackedScene = preload("res://ui/ui.tscn")
const DEATH_SCREEN_SCENE: PackedScene = preload("res://ui/death_screen.tscn")
const CONTROLS_PANEL_SCENE: PackedScene = preload("res://ui/controls_panel.tscn")
const KRAMOLA_FONT_PATH: String = "res://assets/fonts/kramola/Kramola.otf"
const OPENDYSLEXIC_FONT_PATH: String = (
	"res://assets/fonts/opendyslexic-0.92/" + "OpenDyslexic-Regular.otf"
)
const REFERENCE_VIEWPORT_SIZE: Vector2 = Vector2(1280.0, 720.0)
const SETTINGS_PANEL_PATHS: Array[String] = [
	"res://ui/video_options_panel.tscn",
	"res://ui/accessibility_panel.tscn",
	"res://ui/audio_panel.tscn",
	"res://ui/controls_panel.tscn",
	"res://ui/GameplayPanel.tscn",
]

var _orig_locale: String = "en"
var _orig_lang_setting: Variant = 0
var _orig_font_scale: float = 1.0


func before_each() -> void:
	_orig_locale = TranslationServer.get_locale()
	_orig_lang_setting = GlobalSettings.get_setting("Gameplay", "language", 0)
	_orig_font_scale = Events.current_font_scale
	TranslationServer.set_locale("en")


func after_each() -> void:
	if not is_equal_approx(Events.current_font_scale, _orig_font_scale):
		Events.font_scale_changed.emit(_orig_font_scale)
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


## Loads translations.csv into a dictionary mapping key -> {"en", "es", "ru"}.
func _load_translation_catalog() -> Dictionary:
	var catalog: Dictionary = {}
	var file: FileAccess = FileAccess.open(CSV_PATH, FileAccess.READ)
	if file == null:
		return catalog
	file.get_csv_line()
	while not file.eof_reached():
		var row: PackedStringArray = file.get_csv_line()
		if row.size() >= 4:
			catalog[row[0]] = {"en": row[1], "es": row[2], "ru": row[3]}
	file.close()
	return catalog


## Parses a single .tscn file into an array of node dictionaries with name, type, and props.
func _parse_tscn_nodes(scene_path: String) -> Array[Dictionary]:
	var nodes: Array[Dictionary] = []
	var file: FileAccess = FileAccess.open(scene_path, FileAccess.READ)
	if file == null:
		return nodes

	var node_regex: RegEx = RegEx.new()
	node_regex.compile('^\\[node\\s+name="([^"]+)"\\s+type="([^"]+)"')
	var prop_regex: RegEx = RegEx.new()
	prop_regex.compile("^([a-zA-Z0-9_]+)\\s*=\\s*(.*)$")

	var current: Dictionary = {}
	while not file.eof_reached():
		var line: String = file.get_line().strip_edges()
		if line.begins_with("["):
			if not current.is_empty():
				nodes.append(current)
				current = {}
			var nm: RegExMatch = node_regex.search(line)
			if nm != null:
				current = {"name": nm.get_string(1), "type": nm.get_string(2), "props": {}}
		elif not current.is_empty():
			var pm: RegExMatch = prop_regex.search(line)
			if pm != null:
				var props: Dictionary = current["props"]
				props[pm.get_string(1)] = pm.get_string(2)
	if not current.is_empty():
		nodes.append(current)
	file.close()
	return nodes


## Verifies every translated ui/*.tscn node with ES or RU expansion >= 1.5x sets
## autowrap_mode, clip_text, or text_overrun_behavior.
func test_expanded_ui_nodes_have_wrapping_or_clipping() -> void:
	var catalog: Dictionary = _load_translation_catalog()
	assert_gt(catalog.size(), 0, "Translation catalog should not be empty")

	var ui_dir: DirAccess = DirAccess.open("res://ui")
	assert_not_null(ui_dir, "res://ui directory should be readable")
	if ui_dir == null:
		return

	var offenders: Array[String] = []
	var checked_count: int = 0
	var files: PackedStringArray = ui_dir.get_files()
	files.sort()

	for file_name: String in files:
		if not file_name.ends_with(".tscn"):
			continue
		var nodes: Array[Dictionary] = _parse_tscn_nodes("res://ui/" + file_name)
		for node_info: Dictionary in nodes:
			var props: Dictionary = node_info["props"]
			var raw_text: String = str(props.get("text", ""))
			if not (raw_text.begins_with('"') and raw_text.ends_with('"')):
				continue
			var text_key: String = raw_text.substr(1, raw_text.length() - 2).replace("\\n", "\n")
			if not catalog.has(text_key):
				continue

			var entry: Dictionary = catalog[text_key]
			var en_len: float = float(maxi(str(entry["en"]).length(), 1))
			var es_ratio: float = float(str(entry["es"]).length()) / en_len
			var ru_ratio: float = float(str(entry["ru"]).length()) / en_len
			var max_ratio: float = maxf(es_ratio, ru_ratio)
			if max_ratio < 1.5:
				continue

			checked_count += 1
			var has_wrap: bool = str(props.get("autowrap_mode", "0")) != "0"
			var has_clip: bool = str(props.get("clip_text", "false")) == "true"
			var has_overrun: bool = str(props.get("text_overrun_behavior", "0")) != "0"
			if not (has_wrap or has_clip or has_overrun):
				offenders.append(
					"%s:%s (%.2fx '%s')" % [file_name, str(node_info["name"]), max_ratio, text_key]
				)

	assert_gt(checked_count, 50, "Expected to audit at least 50 expanded translated UI nodes")
	assert_true(
		offenders.is_empty(),
		"Translated UI nodes >=1.5x missing wrapping/clipping: " + ", ".join(offenders)
	)


## Recursively collects all descendants matching a predicate class name.
func _collect_scroll_containers(root: Node, out: Array[ScrollContainer]) -> void:
	if root is ScrollContainer:
		out.append(root as ScrollContainer)
	for child: Node in root.get_children():
		_collect_scroll_containers(child, out)


## Recursively collects all visible interactive controls inside a container.
func _collect_interactive_controls(root: Node, out: Array[Control]) -> void:
	if root is Control:
		var ctrl: Control = root as Control
		if not ctrl.is_visible_in_tree():
			return
		if ctrl is BaseButton or ctrl is Range or ctrl is LineEdit:
			out.append(ctrl)
	for child: Node in root.get_children():
		_collect_interactive_controls(child, out)


## Collects all TabContainer descendants of a node.
func _collect_tab_containers(root: Node, out: Array[TabContainer]) -> void:
	if root is TabContainer:
		out.append(root as TabContainer)
	for child: Node in root.get_children():
		_collect_tab_containers(child, out)


## Asserts that every visible ScrollContainer in a panel stays within horizontal bounds.
func _assert_scroll_bounds_fit(
	panel_path: String, locale: String, scrolls: Array[ScrollContainer]
) -> void:
	for scroll: ScrollContainer in scrolls:
		assert_eq(
			scroll.horizontal_scroll_mode,
			ScrollContainer.SCROLL_MODE_DISABLED,
			"%s:%s must keep horizontal_scroll_mode = 0" % [panel_path, scroll.name]
		)
		if not scroll.is_visible_in_tree() or scroll.size.x <= 0.0:
			continue

		var max_right: float = scroll.global_position.x + scroll.size.x + 2.0
		for child: Node in scroll.get_children():
			if child is Control and (child as Control).is_visible_in_tree():
				var child_ctrl: Control = child as Control
				var min_w: float = child_ctrl.get_combined_minimum_size().x
				assert_lte(
					min_w,
					scroll.size.x + 2.0,
					(
						"%s [%s] %s min width %.1f exceeds ScrollContainer width %.1f"
						% [panel_path, locale, child_ctrl.name, min_w, scroll.size.x]
					)
				)
				var child_right: float = child_ctrl.global_position.x + child_ctrl.size.x
				assert_lte(
					child_right,
					max_right,
					(
						"%s [%s] %s right edge %.1f overflows ScrollContainer %.1f"
						% [panel_path, locale, child_ctrl.name, child_right, max_right]
					)
				)

		var interactives: Array[Control] = []
		_collect_interactive_controls(scroll, interactives)
		for ctrl: Control in interactives:
			var ctrl_right: float = ctrl.global_position.x + ctrl.size.x
			assert_lte(
				ctrl_right,
				max_right,
				(
					"%s [%s] interactive %s overflows ScrollContainer (%.1f > %.1f)"
					% [panel_path, locale, ctrl.name, ctrl_right, max_right]
				)
			)
			assert_gt(
				ctrl.size.x,
				0.0,
				"%s [%s] interactive %s collapsed to zero width" % [panel_path, locale, ctrl.name]
			)


## Verifies all instantiated settings panels fit inside their ScrollContainer horizontal bounds
## at the 1280x720 reference viewport across en, es, and ru locales without clipping controls.
func test_settings_panels_fit_within_scroll_container_bounds() -> void:
	for panel_path: String in SETTINGS_PANEL_PATHS:
		var packed: PackedScene = load(panel_path) as PackedScene
		assert_not_null(packed, "Should load settings panel: " + panel_path)
		if packed == null:
			continue

		var host: Control = Control.new()
		host.custom_minimum_size = REFERENCE_VIEWPORT_SIZE
		host.size = REFERENCE_VIEWPORT_SIZE
		add_child_autofree(host)

		var panel: Control = packed.instantiate() as Control
		assert_not_null(panel, "Should instantiate settings panel: " + panel_path)
		if panel == null:
			continue
		host.add_child(panel)
		panel.set_anchors_preset(Control.PRESET_FULL_RECT)

		var scrolls: Array[ScrollContainer] = []
		_collect_scroll_containers(panel, scrolls)
		assert_gt(scrolls.size(), 0, panel_path + " should contain at least one ScrollContainer")

		var tabs: Array[TabContainer] = []
		_collect_tab_containers(panel, tabs)

		for locale: String in GlobalSettings.SUPPORTED_LOCALES:
			TranslationServer.set_locale(locale)
			panel.propagate_notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
			if tabs.is_empty():
				await get_tree().process_frame
				_assert_scroll_bounds_fit(panel_path, locale, scrolls)
			else:
				for tab_container: TabContainer in tabs:
					for tab_idx: int in range(tab_container.get_tab_count()):
						tab_container.current_tab = tab_idx
						await get_tree().process_frame
						_assert_scroll_bounds_fit(panel_path, locale, scrolls)

		host.queue_free()
		await get_tree().process_frame


## Verifies ChapterScreen localizes chapter card titles and descriptions via tr()
## and updates immediately on NOTIFICATION_TRANSLATION_CHANGED.
func test_chapter_screen_localizes_and_refreshes_on_locale_change() -> void:
	TranslationServer.set_locale("en")
	var screen: ChapterScreen = CHAPTER_SCREEN_SCENE.instantiate() as ChapterScreen
	assert_not_null(screen)
	if screen == null:
		return
	if not screen.chapters.is_empty() and screen.chapters[0] != null:
		var sandbox: ChapterData = screen.chapters[0].duplicate() as ChapterData
		sandbox.requires_full_production_assets = false
		var updated_chapters: Array[ChapterData] = screen.chapters.duplicate()
		updated_chapters[0] = sandbox
		screen.chapters = updated_chapters
	add_child_autofree(screen)

	assert_eq(screen.desc_title.text, "Gameplay Sandbox")
	assert_gt(screen._card_labels.size(), 0)
	assert_eq(screen._card_labels[0].text, "1. Gameplay Sandbox")

	TranslationServer.set_locale("es")
	screen.notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(screen.desc_title.text, "Campo de pruebas")
	assert_eq(screen._card_labels[0].text, "1. Campo de pruebas")
	assert_true(screen.desc_text.text.begins_with("Explora el conjunto completo"))

	TranslationServer.set_locale("ru")
	screen.notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(screen.desc_title.text, "Игровая песочница")
	assert_eq(screen._card_labels[0].text, "1. Игровая песочница")
	assert_true(screen.desc_text.text.begins_with("Исследуйте полный набор"))


## Verifies ChapterDisplay translates chapter names via tr() before formatting BBCode.
func test_chapter_title_container_translates_bbcode_titles() -> void:
	var container: ChapterDisplay = ChapterDisplay.new()
	var effect_container: SubViewportContainer = SubViewportContainer.new()
	effect_container.name = "EffectContainer"
	var sub_viewport: SubViewport = SubViewport.new()
	sub_viewport.name = "ChapterLabelSubViewport"
	var label: RichTextLabel = RichTextLabel.new()
	label.name = "ChapterLabel"
	sub_viewport.add_child(label)
	effect_container.add_child(sub_viewport)
	container.add_child(effect_container)
	add_child_autofree(container)

	TranslationServer.set_locale("es")
	container._chapter_tween = container.create_tween()
	container._play_simple("TESTBED Level", 1.0)
	assert_eq(label.text, "[center]Nivel de pruebas[/center]")
	container._chapter_tween.kill()

	container._chapter_tween = container.create_tween()
	container._play_wave("TESTBED Level", 1.0)
	assert_true(label.text.contains("Nivel de pruebas"))
	assert_true(label.text.begins_with("[center][wave"))
	container._chapter_tween.kill()

	TranslationServer.set_locale("ru")
	container._chapter_tween = container.create_tween()
	container._play_typewriter("TESTBED Level", 1.0)
	assert_eq(label.text, "[center]Тестовый уровень[/center]")
	container._chapter_tween.kill()


## Verifies DebugOverlay and UIController localize debug toggle button labels via tr()
## and refresh dynamically on NOTIFICATION_TRANSLATION_CHANGED.
func test_debug_overlay_and_ui_controller_localize_toggle_labels() -> void:
	TranslationServer.set_locale("ru")
	var overlay: DebugOverlay = autofree(DebugOverlay.new())
	overlay.noclip_button = autofree(Button.new())
	overlay.fullbright_button = autofree(Button.new())
	overlay.wireframe_button = autofree(Button.new())
	overlay.wireframe_overlay_button = autofree(Button.new())
	overlay.collision_button = autofree(Button.new())
	overlay.render_diagnostic_button = autofree(Button.new())
	overlay.hide_ui_button = autofree(Button.new())
	overlay.metrics_button = autofree(Button.new())
	overlay.noclip_message_container = autofree(PanelContainer.new())
	overlay.noclip_label_message = autofree(Label.new())

	overlay._initialize_button_states()
	assert_eq(overlay.noclip_button.text, "Ноклип ВЫКЛ")
	assert_eq(overlay.fullbright_button.text, "Фулбрайт ВЫКЛ")
	assert_eq(overlay.hide_ui_button.text, "Скрыть пользовательский интерфейс")

	overlay._on_fullbright_button_pressed()
	assert_eq(overlay.fullbright_button.text, "Фулбрайт ВКЛ")

	TranslationServer.set_locale("es")
	overlay.notification(Node.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(overlay.fullbright_button.text, "Brillo total ACTIVADO")
	assert_eq(overlay.noclip_button.text, "Noclip DESACTIVADO")

	var ui_ctrl: UIController = autofree(UIController.new())
	ui_ctrl.add_child(overlay)
	ui_ctrl.debug_overlay = overlay
	ui_ctrl._toggle_ui_elements()
	ui_ctrl._is_diagnostics_open = true
	assert_eq(overlay.hide_ui_button.text, "Mostrar interfaz")

	TranslationServer.set_locale("ru")
	ui_ctrl.propagate_notification(Node.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(overlay.hide_ui_button.text, "Показать интерфейс")
	assert_eq(overlay.render_diagnostic_button.text, "Диагностика ВКЛ")
	assert_eq(overlay.fullbright_button.text, "Фулбрайт ВКЛ")


## Verifies all 20 unique previously missing tr() keys across SaveLoadPanel, ControlsPanel,
## and SystemMenuController resolve to non-English translations in es and ru.
func test_recent_ui_missing_tr_keys_resolve_in_es_and_ru() -> void:
	var keys: Array[String] = [
		"Overwrite Save",
		"Cancel",
		"Delete Save",
		"Save/Load Error",
		"Dismiss",
		"Delete Corrupt Save",
		"LOAD GAME",
		"Overwrite save '%s'?",
		"Delete save '%s'? This cannot be undone.",
		"Load Failed",
		"Save Failed",
		"Input Conflict",
		"Swap",
		"Replace",
		"Reset Controls",
		(
			"Reset all keybinds, sensitivity, aim assist, vibration, and control behavior modes "
			+ "to defaults?"
		),
		"%s is already bound to %s. Swap bindings, replace it, or cancel?",
		"Quicksaved",
		"Loading Quicksave...",
		"No quicksave found.",
	]

	for locale: String in ["es", "ru"]:
		TranslationServer.set_locale(locale)
		for key: String in keys:
			var translated: String = String(TranslationServer.translate(key))
			assert_ne(
				translated,
				key,
				"Key '%s' must resolve to a non-English translation in '%s'" % [key, locale]
			)


## Verifies DisplayRevertDialog and staged summary update immediately on locale change.
func test_display_revert_dialog_refreshes_on_locale_change() -> void:
	TranslationServer.set_locale("en")
	var router: OptionsRouter = OptionsRouter.new()
	var dlg: ConfirmationDialog = ConfirmationDialog.new()
	dlg.name = "DisplayRevertDialog"
	var lbl: Label = Label.new()
	lbl.name = "DisplayRevertLabel"
	dlg.add_child(lbl)
	var bar: ProgressBar = ProgressBar.new()
	bar.name = "DisplayRevertProgressBar"
	dlg.add_child(bar)
	router.add_child(dlg)
	router.display_revert_dialog = dlg
	router.display_revert_label = lbl
	router.display_revert_progress_bar = bar
	autofree(router)

	router._configure_display_revert_dialog()
	router._active_display_batch_changes = {
		"display_mode": DisplayServer.WINDOW_MODE_FULLSCREEN,
		"vsync_mode": DisplayServer.VSYNC_ADAPTIVE,
		"fps_limit": 0,
		"ui_scale": 1.25,
	}
	router._active_display_batch_summary = router._format_staged_summary(
		router._active_display_batch_changes
	)
	router._update_display_revert_dialog(12)

	assert_eq(dlg.title, "Keep Display Changes?")
	assert_eq(dlg.ok_button_text, "Keep Changes")
	assert_eq(dlg.cancel_button_text, "Revert Now")
	assert_true(lbl.text.contains("Borderless"))
	assert_true(lbl.text.contains("VSync Adaptive"))
	assert_true(lbl.text.contains("Unlimited FPS"))
	assert_true(lbl.text.contains("UI Scale 1.25x"))

	TranslationServer.set_locale("es")
	router._refresh_localized_dialogs()
	assert_eq(dlg.title, "¿Mantener los cambios de pantalla?")
	assert_eq(dlg.ok_button_text, "Mantener cambios")
	assert_eq(dlg.cancel_button_text, "Revertir ahora")
	assert_true(lbl.text.contains("Sin bordes"))
	assert_true(lbl.text.contains("VSync adaptable"))
	assert_true(lbl.text.contains("FPS ilimitados"))
	assert_true(lbl.text.contains("Escala de UI 1.25x"))
	assert_true(lbl.text.contains("12 segundos"))

	TranslationServer.set_locale("ru")
	router._refresh_localized_dialogs()
	assert_eq(dlg.title, "Сохранить изменения экрана?")
	assert_eq(dlg.ok_button_text, "Сохранить изменения")
	assert_eq(dlg.cancel_button_text, "Вернуть сейчас")
	assert_true(lbl.text.contains("Без рамки"))
	assert_true(lbl.text.contains("Адаптивный VSync"))
	assert_true(lbl.text.contains("Без лимита FPS"))
	assert_true(lbl.text.contains("Масштаб UI 1.25x"))
	assert_true(lbl.text.contains("12 секунд"))


## Verifies SaveLoadPanel modal dialogs refresh titles, buttons, and bodies on locale change.
func test_save_load_panel_modals_refresh_on_locale_change() -> void:
	TranslationServer.set_locale("en")
	var panel: Panel = SAVE_LOAD_PANEL_SCENE.instantiate() as Panel
	assert_not_null(panel)
	add_child_autofree(panel)

	var overwrite_dlg: ConfirmationDialog = panel.get(&"_overwrite_dialog") as ConfirmationDialog
	var delete_dlg: ConfirmationDialog = panel.get(&"_delete_dialog") as ConfirmationDialog
	var error_dlg: AcceptDialog = panel.get(&"_error_dialog") as AcceptDialog
	var corrupt_btn: Button = panel.get(&"_delete_corrupt_button") as Button

	assert_not_null(overwrite_dlg)
	assert_not_null(delete_dlg)
	assert_not_null(error_dlg)
	assert_not_null(corrupt_btn)

	SettingsControlHelpers.set_localized_modal_body(
		overwrite_dlg, "Overwrite save '%s'?", ["SlotA"]
	)
	SettingsControlHelpers.set_localized_modal_body(
		delete_dlg, "Delete save '%s'? This cannot be undone.", ["SlotA"]
	)
	SettingsControlHelpers.set_localized_modal_title_key(error_dlg, "Load Failed")

	TranslationServer.set_locale("es")
	panel.notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(overwrite_dlg.title, "Sobrescribir guardado")
	assert_eq(overwrite_dlg.ok_button_text, "Sobrescribir")
	assert_eq(overwrite_dlg.cancel_button_text, "Cancelar")
	assert_eq(overwrite_dlg.dialog_text, "¿Sobrescribir el guardado 'SlotA'?")
	assert_eq(delete_dlg.title, "Eliminar guardado")
	assert_eq(delete_dlg.ok_button_text, "Borrar")
	assert_eq(delete_dlg.cancel_button_text, "Cancelar")
	assert_eq(delete_dlg.dialog_text, "¿Eliminar el guardado 'SlotA'? Esto no se puede deshacer.")
	assert_eq(error_dlg.title, "Error al cargar")
	assert_eq(error_dlg.ok_button_text, "Cerrar")
	assert_eq(corrupt_btn.text, "Eliminar guardado dañado")

	TranslationServer.set_locale("ru")
	panel.notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(overwrite_dlg.title, "Перезаписать сохранение")
	assert_eq(overwrite_dlg.ok_button_text, "Перезаписать")
	assert_eq(overwrite_dlg.cancel_button_text, "Отмена")
	assert_eq(overwrite_dlg.dialog_text, "Перезаписать сохранение 'SlotA'?")
	assert_eq(delete_dlg.title, "Удалить сохранение")
	assert_eq(delete_dlg.ok_button_text, "Удалить")
	assert_eq(delete_dlg.cancel_button_text, "Отмена")
	assert_eq(delete_dlg.dialog_text, "Удалить сохранение 'SlotA'? Это действие нельзя отменить.")
	assert_eq(error_dlg.title, "Ошибка загрузки")
	assert_eq(error_dlg.ok_button_text, "Закрыть")
	assert_eq(corrupt_btn.text, "Удалить поврежденное сохранение")


## Verifies ControlsPanel ConflictDialog and ResetConfirmDialog refresh on locale change.
func test_controls_panel_modals_refresh_on_locale_change() -> void:
	TranslationServer.set_locale("en")
	assert_not_null(CONTROLS_PANEL_SCENE)
	var panel: ControlsPanel = CONTROLS_PANEL_SCENE.instantiate() as ControlsPanel
	add_child_autofree(panel)

	var conflict_dlg: ConfirmationDialog = panel._ensure_conflict_dialog()
	var reset_dlg: ConfirmationDialog = panel._ensure_reset_confirm_dialog()
	var replace_btn: Button = panel.get(&"_conflict_replace_button") as Button

	assert_eq(conflict_dlg.title, "Input Conflict")
	assert_eq(conflict_dlg.ok_button_text, "Swap")
	assert_eq(conflict_dlg.cancel_button_text, "Cancel")
	assert_eq(replace_btn.text, "Replace")
	assert_eq(reset_dlg.title, "Reset Controls")
	assert_eq(reset_dlg.ok_button_text, "Reset")
	assert_eq(reset_dlg.cancel_button_text, "Cancel")

	TranslationServer.set_locale("es")
	panel.notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(conflict_dlg.title, "Conflicto de entrada")
	assert_eq(conflict_dlg.ok_button_text, "Intercambiar")
	assert_eq(conflict_dlg.cancel_button_text, "Cancelar")
	assert_eq(replace_btn.text, "Reemplazar")
	assert_eq(reset_dlg.title, "Restablecer controles")
	assert_eq(reset_dlg.ok_button_text, "Restablecer")
	assert_eq(reset_dlg.cancel_button_text, "Cancelar")
	assert_true(reset_dlg.dialog_text.begins_with("¿Restablecer todos los controles"))

	TranslationServer.set_locale("ru")
	panel.notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(conflict_dlg.title, "Конфликт управления")
	assert_eq(conflict_dlg.ok_button_text, "Поменять")
	assert_eq(conflict_dlg.cancel_button_text, "Отмена")
	assert_eq(replace_btn.text, "Заменить")
	assert_eq(reset_dlg.title, "Сброс управления")
	assert_eq(reset_dlg.ok_button_text, "Сбросить")
	assert_eq(reset_dlg.cancel_button_text, "Отмена")
	assert_true(reset_dlg.dialog_text.begins_with("Сбросить все привязки клавиш"))


## Verifies WeaponSlotHUD localizes weapon names and EQUIP status and refreshes on locale change.
func test_weapon_slot_hud_refreshes_on_locale_change() -> void:
	TranslationServer.set_locale("en")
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
	hud.apply_snapshot(snapshot, 0, 3, false)

	var name_0: Label = hud.get_slot_tile(0).get_node("TileVBox/WeaponNameLabel") as Label
	var name_3: Label = hud.get_slot_tile(3).get_node("TileVBox/WeaponNameLabel") as Label
	var status_3: Label = hud.get_slot_tile(3).get_node("TileVBox/HeaderRow/StatusLabel") as Label
	assert_eq(name_0.text, "WRENCH")
	assert_eq(name_3.text, "FLARE")
	assert_eq(status_3.text, "EQUIP")

	TranslationServer.set_locale("es")
	hud.notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(name_0.text, "LLAVE")
	assert_eq(name_3.text, "BENGALA")
	assert_eq(status_3.text, "EQUIPAR")
	assert_eq(WeaponSlotHUD.format_weapon_display_name("revolver"), "REVÓLVER")
	assert_eq(WeaponSlotHUD.format_weapon_display_name("shotgun"), "ESCOPETA")
	assert_eq(WeaponSlotHUD.format_weapon_display_name("smoke_grenade"), "HUMO")

	TranslationServer.set_locale("ru")
	hud.notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(name_0.text, "КЛЮЧ")
	assert_eq(name_3.text, "СИГНАЛ")
	assert_eq(status_3.text, "ВЗЯТЬ")
	assert_eq(WeaponSlotHUD.format_weapon_display_name("revolver"), "РЕВОЛЬВЕР")
	assert_eq(WeaponSlotHUD.format_weapon_display_name("shotgun"), "ДРОБОВИК")
	assert_eq(WeaponSlotHUD.format_weapon_display_name("smoke_grenade"), "ДЫМ")


## Verifies SceneTransition pause and error recovery overlays localize and update live
## when NOTIFICATION_TRANSLATION_CHANGED fires.
func test_scene_transition_overlays_localize_and_refresh_on_locale_change() -> void:
	TranslationServer.set_locale("en")
	SceneTransition.call(&"_ensure_escape_overlay")
	SceneTransition.call(&"_ensure_error_overlay")
	SceneTransition.set(&"_error_message_key", SceneTransition.DEFAULT_ERROR_MESSAGE)
	SceneTransition.notification(Node.NOTIFICATION_TRANSLATION_CHANGED)

	var esc_title: Label = SceneTransition.get(&"_escape_title_label") as Label
	var esc_resume: Button = SceneTransition.get(&"_escape_resume_button") as Button
	var esc_return: Button = SceneTransition.get(&"_escape_return_button") as Button
	var err_title: Label = SceneTransition.get(&"_error_title_label") as Label
	var err_msg: Label = SceneTransition.get(&"_error_message_label") as Label
	var err_retry: Button = SceneTransition.get(&"_error_retry_button") as Button
	var err_return: Button = SceneTransition.get(&"_error_return_button") as Button

	assert_eq(esc_title.text, "Paused")
	assert_eq(esc_resume.text, "Resume")
	assert_eq(esc_return.text, "Return to Main Menu")
	assert_eq(err_title.text, "Unable to Load Scene")
	assert_eq(err_retry.text, "Retry")
	assert_eq(err_return.text, "Return to Main Menu")

	TranslationServer.set_locale("es")
	SceneTransition.notification(Node.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(esc_title.text, "En pausa")
	assert_eq(esc_resume.text, "Reanudar")
	assert_eq(esc_return.text, "Volver al menú principal")
	assert_eq(err_title.text, "No se pudo cargar la escena")
	assert_eq(err_retry.text, "Reintentar")
	assert_eq(err_return.text, "Volver al menú principal")
	assert_true(err_msg.text.begins_with("No pudimos abrir"))

	SceneTransition.set(&"_error_message_key", SceneTransition.MISSING_SCENE_ERROR_MESSAGE)
	TranslationServer.set_locale("ru")
	SceneTransition.notification(Node.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(esc_title.text, "Пауза")
	assert_eq(esc_resume.text, "Продолжить")
	assert_eq(esc_return.text, "Вернуться в главное меню")
	assert_eq(err_title.text, "Не удалось загрузить сцену")
	assert_eq(err_retry.text, "Повторить")
	assert_eq(err_return.text, "Вернуться в главное меню")
	assert_true(err_msg.text.begins_with("Запрошенная область"))

	SceneTransition.set(&"_error_message_key", SceneTransition.DEFAULT_ERROR_MESSAGE)
	SceneTransition.dismiss_error_overlay()
	SceneTransition.dismiss_escape_overlay(false)


## Verifies LoadingScreen recovery overlay refreshes title, message, and buttons on locale change.
func test_loading_screen_recovery_overlay_refreshes_on_locale_change() -> void:
	TranslationServer.set_locale("en")
	LoadingScreen.is_transition_active = false

	var loading: LoadingScreen = LoadingScreen.new()
	var visual_root: Control = Control.new()
	visual_root.name = "VisualRoot"
	var center: CenterContainer = CenterContainer.new()
	center.name = "CenterContainer"
	var anchor: Control = Control.new()
	anchor.name = "SpriteAnchor"
	var anim: AnimatedSprite2D = AnimatedSprite2D.new()
	anim.name = "AnimatedSprite2D"
	var bar: ProgressBar = ProgressBar.new()
	bar.name = "ProgressBar"
	var splash: TextureRect = TextureRect.new()
	splash.name = "StaticSplash"
	var audio: AudioStreamPlayer = AudioStreamPlayer.new()
	audio.name = "AudioStreamPlayer"

	anchor.add_child(anim)
	anchor.add_child(bar)
	center.add_child(anchor)
	visual_root.add_child(splash)
	visual_root.add_child(center)
	visual_root.add_child(audio)
	loading.add_child(visual_root)
	add_child_autofree(loading)

	loading._abort_transition(SceneTransition.DEFAULT_ERROR_MESSAGE)
	assert_push_error_count(2)

	var overlay: Control = loading.get_node_or_null("RecoveryOverlay") as Control
	assert_not_null(overlay)
	var title_label: Label = overlay.find_child("RecoveryTitleLabel", true, false) as Label
	var msg_label: Label = overlay.find_child("RecoveryMessageLabel", true, false) as Label
	var retry_btn: Button = overlay.find_child("RetryButton", true, false) as Button
	var menu_btn: Button = overlay.find_child("ReturnToMenuButton", true, false) as Button
	assert_not_null(title_label)
	assert_not_null(msg_label)
	assert_not_null(retry_btn)
	assert_not_null(menu_btn)

	assert_eq(title_label.text, "Unable to Load Level")
	assert_eq(msg_label.text, SceneTransition.DEFAULT_ERROR_MESSAGE)


## Verifies SaveLoadPanel localizes SaveManager structured error keys and unknown fallbacks
## without exposing user:// or res:// paths, and updates live on locale change.
func test_save_load_panel_error_dialog_localizes_keys_without_paths() -> void:
	TranslationServer.set_locale("en")
	var panel: Panel = SAVE_LOAD_PANEL_SCENE.instantiate() as Panel
	assert_not_null(panel)
	add_child_autofree(panel)
	panel.visible = true

	var error_dlg: AcceptDialog = panel.get(&"_error_dialog") as AcceptDialog
	assert_not_null(error_dlg)

	# Structured checksum mismatch load error
	panel.call(
		&"_on_load_failed", SaveManager.ERR_LOAD_CHECKSUM_MISMATCH, "user://saves/save_corrupt_1"
	)
	assert_eq(error_dlg.title, "Load Failed")
	assert_eq(
		error_dlg.dialog_text,
		"This save file failed integrity verification and may be corrupted.",
	)
	assert_false(error_dlg.dialog_text.contains("user://"))
	assert_false(error_dlg.dialog_text.contains("res://"))

	TranslationServer.set_locale("es")
	panel.notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(error_dlg.title, "Error al cargar")
	assert_eq(
		error_dlg.dialog_text,
		"Este archivo de guardado no superó la verificación de integridad y puede estar dañado.",
	)
	assert_false(error_dlg.dialog_text.contains("user://"))

	TranslationServer.set_locale("ru")
	panel.notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(error_dlg.title, "Ошибка загрузки")
	assert_eq(
		error_dlg.dialog_text,
		"Этот файл сохранения не прошёл проверку целостности и может быть повреждён.",
	)
	assert_false(error_dlg.dialog_text.contains("user://"))

	# Unknown raw reason containing user:// must fall back to localized generic key
	panel.call(&"_on_save_failed", "SaveManager: Raw error at user://saves/save_99.dat")
	assert_eq(error_dlg.title, "Ошибка сохранения")
	assert_eq(
		error_dlg.dialog_text,
		"Не удалось сохранить игру. Проверьте свободное место на диске и попробуйте ещё раз.",
	)
	assert_false(error_dlg.dialog_text.contains("user://"))
	assert_false(error_dlg.dialog_text.contains("res://"))

	panel.call(&"close_active_dialog")


## Verifies LoadingScreen recovery overlay localizes all message keys and updates live
## when NOTIFICATION_TRANSLATION_CHANGED fires.
func test_loading_screen_recovery_overlay_localizes_and_refreshes_on_locale_change() -> void:
	TranslationServer.set_locale("en")
	var packed: PackedScene = load("res://ui/loading_screen_anim.tscn") as PackedScene
	assert_not_null(packed)
	var loading: LoadingScreen = packed.instantiate() as LoadingScreen
	loading.level_scene_path = ""
	add_child_autofree(loading)
	assert_push_error("No level_scene_path assigned", "Empty level_scene_path logs error.")

	var overlay: SceneLoadRecoveryOverlay = (
		loading.get(&"_recovery_overlay") as SceneLoadRecoveryOverlay
	)
	assert_not_null(overlay)
	var title_lbl: Label = overlay.title_label
	var msg_lbl: Label = loading.get(&"_recovery_message_label") as Label
	var retry_btn: Button = loading.get(&"_recovery_retry_button") as Button
	var menu_btn: Button = loading.get(&"_recovery_menu_button") as Button
	assert_not_null(title_lbl)
	assert_not_null(msg_lbl)
	assert_not_null(retry_btn)
	assert_not_null(menu_btn)

	assert_eq(title_lbl.text, "Unable to Load Level")
	assert_eq(
		msg_lbl.text,
		"No level was selected to load. Please return to the main menu and try again.",
	)
	assert_eq(retry_btn.text, "Retry")
	assert_eq(menu_btn.text, "Return to Main Menu")

	TranslationServer.set_locale("es")
	loading.notification(Node.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(title_lbl.text, "No se pudo cargar el nivel")
	assert_eq(
		msg_lbl.text,
		"No se seleccionó ningún nivel para cargar. Vuelve al menú principal e inténtalo de nuevo.",
	)
	assert_eq(retry_btn.text, "Reintentar")
	assert_eq(menu_btn.text, "Volver al menú principal")

	(
		loading
		. call(
			&"_show_recovery_overlay",
			"The selected level could not be found. Please return to the main menu.",
		)
	)
	TranslationServer.set_locale("ru")
	loading.notification(Node.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(title_lbl.text, "Не удалось загрузить уровень")
	assert_eq(
		msg_lbl.text,
		"Выбранный уровень не найден. Вернитесь в главное меню.",
	)
	assert_eq(retry_btn.text, "Повторить")
	assert_eq(menu_btn.text, "Вернуться в главное меню")

	loading.call(&"_show_recovery_overlay", LoadingScreen.DEFAULT_ABORT_MESSAGE)
	assert_eq(
		msg_lbl.text,
		"Сейчас не удалось загрузить этот уровень. Попробуйте ещё раз или вернитесь в главное меню.",
	)
	LoadingScreen.is_transition_active = false


## Verifies VideoOptions RestartDialog localizes title, body, and Restart/Cancel buttons
## and refreshes live on NOTIFICATION_TRANSLATION_CHANGED for GPU and renderer prompts.
func test_video_options_restart_dialog_localizes_and_refreshes_on_locale_change() -> void:
	TranslationServer.set_locale("en")
	var video_panel: VideoOptions = VIDEO_OPTIONS_SCENE.instantiate() as VideoOptions
	assert_not_null(video_panel)
	add_child_autofree(video_panel)

	var dlg: ConfirmationDialog = video_panel.restart_dialog
	assert_not_null(dlg)
	assert_eq(dlg.title, "Restart Required")
	assert_eq(dlg.ok_button_text, "Restart")
	assert_eq(dlg.cancel_button_text, "Cancel")

	(
		video_panel
		. hardware_section
		. restart_required
		. emit(
			"Changing the rendering engine to '%s' requires restarting the game.\n\nRestart now?",
			"mobile",
			-1,
			["Mobile (Vulkan Mobile)"],
		)
	)
	assert_true(dlg.dialog_text.contains("Mobile (Vulkan Mobile)"))

	TranslationServer.set_locale("es")
	video_panel.notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(dlg.title, "Reinicio requerido")
	assert_eq(dlg.ok_button_text, "Reiniciar")
	assert_eq(dlg.cancel_button_text, "Cancelar")
	assert_true(dlg.dialog_text.contains("Mobile (Vulkan móvil)"))
	assert_true(dlg.dialog_text.begins_with("Cambiar el motor de renderizado"))

	TranslationServer.set_locale("ru")
	video_panel.notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(dlg.title, "Требуется перезапуск")
	assert_eq(dlg.ok_button_text, "Перезапуск")
	assert_eq(dlg.cancel_button_text, "Отмена")
	assert_true(dlg.dialog_text.contains("Mobile (Vulkan мобильный)"))
	assert_true(dlg.dialog_text.begins_with("Смена графического движка"))

	video_panel.close_active_dialog()


## Verifies CCTV terminal tutorial text localizes in EN, ES, and RU and refreshes live
## on NOTIFICATION_TRANSLATION_CHANGED.
func test_cctv_tutorial_text_localizes_and_refreshes_on_locale_change() -> void:
	TranslationServer.set_locale("en")
	var packed: PackedScene = load("res://ui/CCTV.tscn") as PackedScene
	assert_not_null(packed)
	var cctv: Node = packed.instantiate()
	assert_not_null(cctv)
	add_child_autofree(cctv)

	var label: Label = cctv.get(&"tutorial_label") as Label
	if not is_instance_valid(label):
		label = Label.new()
		cctv.set(&"tutorial_label", label)
		add_child_autofree(label)

	cctv.call(&"_update_tutorial_text")
	assert_true(label.text.contains("CONTROLS:"))
	assert_true(label.text.contains("Move Camera"))
	assert_true(label.text.contains("Zoom In / Out"))
	assert_true(label.text.contains("Switch Camera"))
	assert_true(label.text.contains("Cameras Connected: 0"))

	TranslationServer.set_locale("es")
	cctv.notification(Node.NOTIFICATION_TRANSLATION_CHANGED)
	assert_true(label.text.contains("CONTROLES:"))
	assert_true(label.text.contains("Mover cámara"))
	assert_true(label.text.contains("Acercar / Alejar"))
	assert_true(label.text.contains("Cambiar cámara"))
	assert_true(label.text.contains("Cámaras conectadas: 0"))

	TranslationServer.set_locale("ru")
	cctv.notification(Node.NOTIFICATION_TRANSLATION_CHANGED)
	assert_true(label.text.contains("УПРАВЛЕНИЕ:"))
	assert_true(label.text.contains("Двигать камеру"))
	assert_true(label.text.contains("Приблизить / Отдалить"))
	assert_true(label.text.contains("Переключить камеру"))
	assert_true(label.text.contains("Подключено камер: 0"))


## Computes the single-line rendered width of a button's text plus its normal stylebox margins.
func _measure_button_required_width(btn: Button) -> float:
	var font: Font = btn.get_theme_font(&"font")
	var font_size: int = btn.get_theme_font_size(&"font_size")
	var style: StyleBox = btn.get_theme_stylebox(&"normal")
	var pad_x: float = style.get_minimum_size().x if style != null else 0.0
	var text_w: float = 0.0
	if font != null:
		text_w = font.get_string_size(btn.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	return text_w + pad_x


## Recursively collects all Label descendants under a root node.
func _collect_labels(root: Node, out: Array[Label]) -> void:
	if root is Label:
		out.append(root as Label)
	for child: Node in root.get_children():
		_collect_labels(child, out)


## Recursively collects all HSlider descendants under a root node.
func _collect_hsliders(root: Node, out: Array[HSlider]) -> void:
	if root is HSlider:
		out.append(root as HSlider)
	for child: Node in root.get_children():
		_collect_hsliders(child, out)


## Verifies DebugPanel expands to display all 8 localized toggle labels without clipping
## across en, es, and ru at 1.0x, 1.5x, and 2.0x font scale within 1280x720.
func test_debug_panel_expands_without_clipping_across_locales_and_font_scales() -> void:
	var ui_ctrl: UIController = UI_SCENE.instantiate() as UIController
	assert_not_null(ui_ctrl, "Should instantiate ui/ui.tscn")
	if ui_ctrl == null:
		return
	add_child_autofree(ui_ctrl)

	var overlay: DebugOverlay = ui_ctrl.debug_overlay
	assert_not_null(overlay, "UIController must expose DebugOverlay")
	var panel: PanelContainer = overlay.debug_panel
	assert_not_null(panel, "DebugOverlay must expose DebugPanel/PanelContainer")
	panel.show()

	var buttons: Array[Button] = [
		overlay.fullbright_button,
		overlay.wireframe_button,
		overlay.wireframe_overlay_button,
		overlay.noclip_button,
		overlay.metrics_button,
		overlay.collision_button,
		overlay.hide_ui_button,
		overlay.render_diagnostic_button,
	]
	assert_eq(buttons.size(), 8, "DebugPanel should contain 8 toggle buttons")

	for font_scale: float in [1.0, 1.5, 2.0]:
		Events.font_scale_changed.emit(font_scale)
		for locale: String in GlobalSettings.SUPPORTED_LOCALES:
			TranslationServer.set_locale(locale)
			ui_ctrl.propagate_notification(Node.NOTIFICATION_TRANSLATION_CHANGED)
			await get_tree().process_frame

			assert_lte(
				panel.size.x,
				REFERENCE_VIEWPORT_SIZE.x,
				(
					"DebugPanel overflowed 1280px in locale=%s scale=%.1fx (w=%.1f)"
					% [locale, font_scale, panel.size.x]
				)
			)
			for btn: Button in buttons:
				assert_false(
					btn.clip_text,
					"DebugPanel %s must not clip text in locale=%s" % [btn.name, locale]
				)
				assert_eq(
					btn.autowrap_mode,
					TextServer.AUTOWRAP_WORD_SMART,
					"DebugPanel %s must enable smart word wrap fallback" % btn.name
				)
				var required_w: float = _measure_button_required_width(btn)
				assert_gte(
					btn.size.x + 1.0,
					required_w,
					(
						"DebugPanel %s width %.1f < text+pad %.1f in locale=%s scale=%.1fx ('%s')"
						% [btn.name, btn.size.x, required_w, locale, font_scale, btn.text]
					)
				)

	Events.font_scale_changed.emit(1.0)


## Verifies DeathScreen RecoveryMenu expands symmetrically around horizontal center without
## clipping Load Last Save across en, es, ru, 1.0x-2.0x scales, and Kramola/OpenDyslexic fonts.
func test_death_screen_recovery_menu_fits_without_clipping_across_scales_and_fonts() -> void:
	var screen: DeathScreen = DEATH_SCREEN_SCENE.instantiate() as DeathScreen
	assert_not_null(screen, "Should instantiate ui/death_screen.tscn")
	if screen == null:
		return
	add_child_autofree(screen)
	screen.show()

	var recovery: VBoxContainer = screen.recovery_menu
	var retry_btn: Button = screen.retry_button
	var load_btn: Button = screen.load_last_save_button
	var menu_btn: Button = screen.main_menu_button
	assert_not_null(recovery)
	assert_not_null(retry_btn)
	assert_not_null(load_btn)
	assert_not_null(menu_btn)
	recovery.show()
	load_btn.show()

	var kramola: Font = load(KRAMOLA_FONT_PATH) as Font
	var opendyslexic: Font = load(OPENDYSLEXIC_FONT_PATH) as Font
	assert_not_null(kramola, "Should load Kramola.otf")
	assert_not_null(opendyslexic, "Should load OpenDyslexic-Regular.otf")

	var font_cases: Array[Dictionary] = [
		{"name": "Kramola", "font": kramola},
		{"name": "OpenDyslexic", "font": opendyslexic},
	]
	for font_case: Dictionary in font_cases:
		var font_name: String = str(font_case["name"])
		var test_theme: Theme = Theme.new()
		test_theme.default_font = font_case["font"] as Font
		recovery.theme = test_theme
		for font_scale: float in [1.0, 1.5, 2.0]:
			Events.font_scale_changed.emit(font_scale)
			for locale: String in GlobalSettings.SUPPORTED_LOCALES:
				TranslationServer.set_locale(locale)
				screen.propagate_notification(Node.NOTIFICATION_TRANSLATION_CHANGED)
				await get_tree().process_frame

				assert_lte(
					recovery.size.x,
					REFERENCE_VIEWPORT_SIZE.x,
					(
						"RecoveryMenu overflowed 1280px (%s, %s, %.1fx): w=%.1f"
						% [font_name, locale, font_scale, recovery.size.x]
					)
				)
				assert_almost_eq(
					recovery.offset_left,
					-recovery.offset_right,
					1.0,
					(
						"RecoveryMenu must stay symmetrically centered (%s, %s, %.1fx)"
						% [font_name, locale, font_scale]
					)
				)
				for btn: Button in [retry_btn, load_btn, menu_btn]:
					assert_false(btn.clip_text, "%s must not clip text" % btn.name)
					assert_eq(
						btn.autowrap_mode,
						TextServer.AUTOWRAP_WORD_SMART,
						"%s must enable smart word wrap" % btn.name
					)
					var required_w: float = _measure_button_required_width(btn)
					assert_gte(
						btn.size.x + 1.0,
						required_w,
						(
							"%s width %.1f < text+pad %.1f (%s, %s, %.1fx, '%s')"
							% [
								btn.name,
								btn.size.x,
								required_w,
								font_name,
								locale,
								font_scale,
								btn.text,
							]
						)
					)

	Events.font_scale_changed.emit(1.0)


## Verifies starting a key remap in ControlsPanel keeps all 5 grid column x-positions unchanged
## across en, es, and ru locales while the localized countdown prompt runs.
func test_controls_panel_remap_keeps_grid_columns_stable_across_locales() -> void:
	assert_not_null(CONTROLS_PANEL_SCENE, "Should load ui/controls_panel.tscn")
	if CONTROLS_PANEL_SCENE == null:
		return

	var host: Control = Control.new()
	host.custom_minimum_size = REFERENCE_VIEWPORT_SIZE
	host.size = REFERENCE_VIEWPORT_SIZE
	add_child_autofree(host)

	var panel: ControlsPanel = CONTROLS_PANEL_SCENE.instantiate() as ControlsPanel
	assert_not_null(panel)
	host.add_child(panel)
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	await get_tree().process_frame

	for locale: String in GlobalSettings.SUPPORTED_LOCALES:
		TranslationServer.set_locale(locale)
		panel.propagate_notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
		await get_tree().process_frame

		var first_grid: GridContainer = null
		for child: Node in panel.action_list_container.get_children():
			if child is GridContainer and (child as GridContainer).columns == 5:
				first_grid = child as GridContainer
				break
		assert_not_null(
			first_grid, "ControlsPanel should contain a 5-column action grid in locale=%s" % locale
		)
		if first_grid == null:
			continue
		assert_gte(first_grid.get_child_count(), 5, "First action grid must have at least one row")

		var row_cells: Array[Control] = []
		for col_idx: int in range(5):
			row_cells.append(first_grid.get_child(col_idx) as Control)
		var primary_btn: Button = row_cells[1] as Button
		var secondary_btn: Button = row_cells[3] as Button
		assert_eq(primary_btn.autowrap_mode, TextServer.AUTOWRAP_WORD_SMART)
		assert_eq(secondary_btn.autowrap_mode, TextServer.AUTOWRAP_WORD_SMART)

		var baseline_x: Array[float] = []
		for cell: Control in row_cells:
			baseline_x.append(cell.global_position.x)

		for target_btn: Button in [primary_btn, secondary_btn]:
			target_btn.button_pressed = true
			await get_tree().process_frame
			assert_true(
				panel.is_remapping,
				"ControlsPanel should enter remapping state in locale=%s" % locale
			)
			for col_idx: int in range(5):
				assert_almost_eq(
					row_cells[col_idx].global_position.x,
					baseline_x[col_idx],
					0.5,
					"Controls grid col %d shifted during remap in locale=%s" % [col_idx, locale]
				)
			target_btn.button_pressed = false
			await get_tree().process_frame
			assert_false(
				panel.is_remapping,
				"ControlsPanel should exit remapping state in locale=%s" % locale
			)


## Verifies settings labels in AccessibilityPanel and VideoOptionsPanel wrap to at most 2 lines
## at 1.0x scale in Kramola.otf at 1280x720 without shrinking slider usability.
func test_settings_panels_labels_wrap_to_at_most_two_lines_at_1280x720() -> void:
	Events.font_scale_changed.emit(1.0)
	var target_panels: Array[String] = [
		"res://ui/accessibility_panel.tscn",
		"res://ui/video_options_panel.tscn",
	]
	for panel_path: String in target_panels:
		var packed: PackedScene = load(panel_path) as PackedScene
		assert_not_null(packed, "Should load " + panel_path)
		if packed == null:
			continue

		var host: Control = Control.new()
		host.custom_minimum_size = REFERENCE_VIEWPORT_SIZE
		host.size = REFERENCE_VIEWPORT_SIZE
		add_child_autofree(host)

		var panel: Control = packed.instantiate() as Control
		host.add_child(panel)
		panel.set_anchors_preset(Control.PRESET_FULL_RECT)

		var tabs: TabContainer = panel.find_child("SettingsTabs", true, false) as TabContainer
		assert_not_null(tabs, panel_path + " should have SettingsTabs")

		for locale: String in GlobalSettings.SUPPORTED_LOCALES:
			TranslationServer.set_locale(locale)
			panel.propagate_notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
			for tab_idx: int in range(tabs.get_tab_count()):
				tabs.current_tab = tab_idx
				await get_tree().process_frame
				var tab_ctrl: Control = tabs.get_tab_control(tab_idx)
				var labels: Array[Label] = []
				_collect_labels(tab_ctrl, labels)
				for lbl: Label in labels:
					if not lbl.is_visible_in_tree() or lbl.autowrap_mode == TextServer.AUTOWRAP_OFF:
						continue
					assert_lte(
						lbl.get_line_count(),
						2,
						(
							"%s [%s] %s wrapped to %d lines (w=%.1f, text='%s')"
							% [
								panel_path,
								locale,
								lbl.name,
								lbl.get_line_count(),
								lbl.size.x,
								lbl.text
							]
						)
					)
				var sliders: Array[HSlider] = []
				_collect_hsliders(tab_ctrl, sliders)
				for slider: HSlider in sliders:
					if not slider.is_visible_in_tree():
						continue
					assert_gte(
						slider.size.x,
						200.0,
						(
							"%s [%s] slider %s shrank below 200px (w=%.1f)"
							% [panel_path, locale, slider.name, slider.size.x]
						)
					)

		host.queue_free()
		await get_tree().process_frame
