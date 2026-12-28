## Unit tests for wired subtitle colors, tutorial visibility, and hidden unbacked controls.
class_name TestSettingsRuntimeWiring
extends GutTest

const SUBTITLE_LAYER_SCENE: PackedScene = preload("res://ui/SubtitleLayer.tscn")
const CCTV_SCENE: PackedScene = preload("res://ui/CCTV.tscn")
const GAMEPLAY_PANEL_SCENE: PackedScene = preload("res://ui/GameplayPanel.tscn")
const CONTROLS_PANEL_SCENE: PackedScene = preload("res://ui/controls_panel.tscn")
const ACCESSIBILITY_PANEL_SCENE: PackedScene = preload("res://ui/accessibility_panel.tscn")

var _saved_subtitle_colors: bool = true
var _saved_subtitles_enabled: bool = true
var _saved_subtitle_show_names: bool = true
var _saved_subtitle_speaker_color: int = 0
var _saved_subtitle_bg_color: int = 7
var _saved_show_tutorials: bool = true


## Captures mutable GlobalSettings keys before each test.
func before_each() -> void:
	_saved_subtitle_colors = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_SUBTITLE_COLORS,
		SettingsSchema.DEFAULT_SUBTITLE_COLORS
	)
	_saved_subtitles_enabled = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_SUBTITLES_ENABLED,
		SettingsSchema.DEFAULT_SUBTITLES_ENABLED
	)
	_saved_subtitle_show_names = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_SUBTITLE_SHOW_NAMES,
		SettingsSchema.DEFAULT_SUBTITLE_SHOW_NAMES
	)
	_saved_subtitle_speaker_color = GlobalSettings.get_setting_int(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_SUBTITLE_SPEAKER_COLOR,
		SettingsSchema.DEFAULT_SUBTITLE_SPEAKER_COLOR
	)
	_saved_subtitle_bg_color = GlobalSettings.get_setting_int(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_SUBTITLE_BG_COLOR,
		SettingsSchema.DEFAULT_SUBTITLE_BG_COLOR
	)
	_saved_show_tutorials = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_GAMEPLAY,
		SettingsSchema.KEY_SHOW_TUTORIALS,
		SettingsSchema.DEFAULT_SHOW_TUTORIALS
	)


## Restores mutable GlobalSettings keys after each test.
func after_each() -> void:
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_SUBTITLE_COLORS,
		_saved_subtitle_colors
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_SUBTITLES_ENABLED,
		_saved_subtitles_enabled
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_SUBTITLE_SHOW_NAMES,
		_saved_subtitle_show_names
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_SUBTITLE_SPEAKER_COLOR,
		_saved_subtitle_speaker_color
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_SUBTITLE_BG_COLOR,
		_saved_subtitle_bg_color
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_SHOW_TUTORIALS, _saved_show_tutorials
	)
	Events.subtitle_colors_toggled.emit(_saved_subtitle_colors)


## Verifies SubtitleLayer loads subtitle_colors and reacts live to Events.subtitle_colors_toggled.
func test_subtitle_layer_speaker_colors_and_signal_wiring() -> void:
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_SUBTITLES_ENABLED, true
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_SUBTITLE_SHOW_NAMES, true
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_SUBTITLE_SPEAKER_COLOR, 0
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_SUBTITLE_BG_COLOR, 7
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_SUBTITLE_COLORS, true
	)

	var layer: CanvasLayer = SUBTITLE_LAYER_SCENE.instantiate() as CanvasLayer
	assert_not_null(layer)
	add_child_autofree(layer)
	assert_true(bool(layer.get(&"is_speaker_colors_enabled")))

	var sub_label: RichTextLabel = layer.get(&"subtitle_label") as RichTextLabel
	assert_not_null(sub_label)
	layer.set(&"active_speaker_color", "cyan")
	layer.set(&"active_text_color", "white")

	layer.call(&"show_subtitle", "Narrator", "Preview line.", 2.0)
	assert_true(sub_label.text.begins_with("[color=cyan]Narrator:[/color] "))

	# Toggling off via Events immediately falls back to active_text_color ("white").
	Events.subtitle_colors_toggled.emit(false)
	assert_false(bool(layer.get(&"is_speaker_colors_enabled")))
	assert_true(sub_label.text.begins_with("[color=white]Narrator:[/color] "))

	# Toggling back on restores active_speaker_color ("cyan") immediately.
	Events.subtitle_colors_toggled.emit(true)
	assert_true(bool(layer.get(&"is_speaker_colors_enabled")))
	assert_true(sub_label.text.begins_with("[color=cyan]Narrator:[/color] "))


## Verifies AccessibilitySubsAudioSection emits Events.subtitle_colors_toggled and persists setting.
func test_subs_audio_section_emits_subtitle_colors_toggled() -> void:
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_SUBTITLE_COLORS, true
	)
	var panel: AccessibilityPanel = ACCESSIBILITY_PANEL_SCENE.instantiate() as AccessibilityPanel
	assert_not_null(panel)
	add_child_autofree(panel)

	var section: AccessibilitySubsAudioSection = (
		panel.find_child("SubsAudioSection", true, false) as AccessibilitySubsAudioSection
	)
	assert_not_null(section)

	var received: Array[bool] = []
	var cb: Callable = func(enabled: bool) -> void: received.append(enabled)
	Events.subtitle_colors_toggled.connect(cb)

	section._on_sub_colors_toggled(false)
	assert_eq(received, [false])
	assert_false(
		GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_SUBTITLE_COLORS, true
		)
	)

	section._on_sub_colors_toggled(true)
	assert_eq(received, [false, true])
	assert_true(
		GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_SUBTITLE_COLORS, false
		)
	)

	if Events.subtitle_colors_toggled.is_connected(cb):
		Events.subtitle_colors_toggled.disconnect(cb)


## Verifies CCTV tutorial_label respects Gameplay/show_tutorials on interaction and live changes.
func test_cctv_tutorial_label_respects_show_tutorials_setting() -> void:
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_SHOW_TUTORIALS, false
	)
	var cctv: CCTV = CCTV_SCENE.instantiate() as CCTV
	assert_not_null(cctv)
	add_child_autofree(cctv)

	assert_not_null(cctv.tutorial_label)
	assert_false(cctv.tutorial_label.visible)

	# Simulate active terminal control while tutorials are disabled -> remains hidden.
	cctv.is_controlling = true
	cctv._sync_tutorial_label_visibility()
	assert_false(cctv.tutorial_label.visible)

	# Enabling tutorials live updates tutorial_label immediately.
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_SHOW_TUTORIALS, true
	)
	assert_true(cctv.tutorial_label.visible)

	# Disabling tutorials live hides tutorial_label immediately.
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_SHOW_TUTORIALS, false
	)
	assert_false(cctv.tutorial_label.visible)

	# When not controlling, enabling tutorials keeps tutorial_label hidden.
	cctv.is_controlling = false
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_SHOW_TUTORIALS, true
	)
	assert_false(cctv.tutorial_label.visible)


## Verifies NoteReader banner respects Gameplay/show_tutorials on open, live toggle, and close.
func test_note_reader_instruction_ui_respects_show_tutorials_setting() -> void:
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_SHOW_TUTORIALS, false
	)
	var reader: NoteReader = NoteReader.new()
	add_child_autofree(reader)
	var dummy_note: Node3D = Node3D.new()
	add_child_autofree(dummy_note)
	var dummy_player: CharacterBody3D = CharacterBody3D.new()
	add_child_autofree(dummy_player)

	assert_not_null(reader._instruction_ui)
	assert_false(reader._instruction_ui.visible)

	# Opening a note while tutorials are disabled keeps _instruction_ui hidden.
	reader.open_note(dummy_note, "Test note text", dummy_player)
	assert_true(reader._is_reading)
	assert_false(reader._instruction_ui.visible)

	# Enabling tutorials live shows _instruction_ui immediately.
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_SHOW_TUTORIALS, true
	)
	assert_true(reader._instruction_ui.visible)

	# Disabling tutorials live hides _instruction_ui immediately.
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_SHOW_TUTORIALS, false
	)
	assert_false(reader._instruction_ui.visible)

	# Re-enabling tutorials live shows _instruction_ui again, then closing hides it.
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_SHOW_TUTORIALS, true
	)
	assert_true(reader._instruction_ui.visible)
	reader.close_note()
	assert_false(reader._is_reading)
	assert_false(reader._instruction_ui.visible)

	# Toggling tutorials while no note is open keeps _instruction_ui hidden.
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_SHOW_TUTORIALS, false
	)
	assert_false(reader._instruction_ui.visible)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_SHOW_TUTORIALS, true
	)
	assert_false(reader._instruction_ui.visible)


## Verifies unbacked Difficulty, Region, and Vibration controls are hidden across all menus.
func test_unimplemented_controls_are_hidden_and_excluded_from_search() -> void:
	var gameplay: GameplayPanel = GAMEPLAY_PANEL_SCENE.instantiate() as GameplayPanel
	var controls: ControlsPanel = CONTROLS_PANEL_SCENE.instantiate() as ControlsPanel
	var accessibility: AccessibilityPanel = (
		ACCESSIBILITY_PANEL_SCENE.instantiate() as AccessibilityPanel
	)
	add_child_autofree(gameplay)
	add_child_autofree(controls)
	add_child_autofree(accessibility)

	# GameplayPanel: Difficulty and Region hidden; Tutorials visible.
	var diff_label: Control = gameplay.find_child("DifficultyLabel", true, false) as Control
	var diff_opt: Control = gameplay.find_child("DifficultyOption", true, false) as Control
	var reg_label: Control = gameplay.find_child("RegionLabel", true, false) as Control
	var reg_opt: Control = gameplay.find_child("RegionOption", true, false) as Control
	var tut_toggle: Control = gameplay.find_child("TutorialsToggle", true, false) as Control
	assert_not_null(diff_label)
	assert_false(diff_label.visible)
	assert_not_null(diff_opt)
	assert_false(diff_opt.visible)
	assert_not_null(reg_label)
	assert_false(reg_label.visible)
	assert_not_null(reg_opt)
	assert_false(reg_opt.visible)
	assert_not_null(tut_toggle)
	assert_true(tut_toggle.visible)

	# ControlsPanel: Vibration row hidden.
	for node_name: String in ["VibrationLabel", "VibrationLine", "VibrationSlider"]:
		var ctrl: Control = controls.find_child(node_name, true, false) as Control
		assert_not_null(ctrl)
		assert_false(ctrl.visible, "ControlsPanel.%s should be hidden." % node_name)

	# AccessibilityPanel -> Controls: Vibration row hidden.
	for node_name: String in ["VibrationLabel", "VibrationLine", "VibrationSlider"]:
		var ctrl: Control = accessibility.find_child(node_name, true, false) as Control
		assert_not_null(ctrl)
		assert_false(ctrl.visible, "AccessibilityPanel.%s should be hidden." % node_name)

	# SettingsSearch excludes hidden Difficulty, Matchmaking Region, and Vibration entries.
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
	var panels: Array[Control] = [gameplay, controls, accessibility]
	var tabs: Array[Button] = []
	search.build_index(panels, tabs)
	var indexed_titles: Array[String] = []
	for entry: Dictionary in search._search_index:
		indexed_titles.append(str(entry.get("title", "")))
	assert_false(indexed_titles.has("Difficulty"))
	assert_false(indexed_titles.has("Matchmaking Region"))
	assert_false(indexed_titles.has("Vibration"))
	assert_false(indexed_titles.has("Vibration Strength"))
	assert_true(indexed_titles.has("Enable Tutorials"))


## Verifies SettingsSchema preserves unimplemented keys for settings.cfg compatibility.
func test_settings_schema_preserves_unimplemented_keys() -> void:
	assert_not_null(
		SettingsSchema.get_definition(
			SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_DIFFICULTY
		)
	)
	assert_not_null(
		SettingsSchema.get_definition(SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_REGION)
	)
	assert_not_null(
		SettingsSchema.get_definition(
			SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_VIBRATION_STRENGTH
		)
	)
