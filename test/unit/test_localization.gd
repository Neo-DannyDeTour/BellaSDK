## Unit tests for localization boot sync, CSV integrity, dropdown metadata decoupling,
## and reactive UI refresh on NOTIFICATION_TRANSLATION_CHANGED.
extends GutTest

const CSV_PATH: String = "res://translations/translations.csv"
const VIDEO_OPTIONS_SCENE: PackedScene = preload("res://ui/video_options_panel.tscn")
const SAVE_SLOT_SCENE: PackedScene = preload("res://ui/save_slot.tscn")
const CHAPTER_SCREEN_SCENE: PackedScene = preload("res://ui/menu_chapter_screen.tscn")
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
	var sandbox_chapter: ChapterData = null
	for chapter: ChapterData in screen.chapters:
		if chapter != null and chapter.chapter_name == "Gameplay Sandbox":
			sandbox_chapter = chapter.duplicate() as ChapterData
			sandbox_chapter.requires_full_production_assets = false
			break
	assert_not_null(sandbox_chapter, "menu_chapter_screen.tscn should define Gameplay Sandbox")
	if sandbox_chapter == null:
		screen.free()
		return
	var localized_chapters: Array[ChapterData] = [sandbox_chapter]
	screen.chapters = localized_chapters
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
