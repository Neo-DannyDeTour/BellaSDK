## Unit tests for subtitle controls, FIFO queue, BBCode safety, and AccessibilitySFX bus migration.
class_name TestSubtitleControlsAndQueue
extends GutTest

const SUBTITLE_LAYER_SCENE: PackedScene = preload("res://ui/SubtitleLayer.tscn")
const AUDIO_PANEL_SCENE: PackedScene = preload("res://ui/audio_panel.tscn")

var _saved_subtitle_colors: bool = true
var _saved_font_mode: int = 0
var _saved_subtitles_enabled: bool = true
var _saved_accessibility_sfx_vol: float = 100.0
var _saved_accessibility_bus_db: float = 0.0
var _saved_accessibility_bus_mute: bool = false


func before_each() -> void:
	_saved_subtitle_colors = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_SUBTITLE_COLORS,
		SettingsSchema.DEFAULT_SUBTITLE_COLORS
	)
	_saved_font_mode = GlobalSettings.get_setting_int(
		SettingsSchema.SECTION_SETTINGS, "font_mode", 0
	)
	_saved_subtitles_enabled = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_SUBTITLES_ENABLED,
		SettingsSchema.DEFAULT_SUBTITLES_ENABLED
	)
	_saved_accessibility_sfx_vol = GlobalSettings.get_setting_float(
		SettingsSchema.SECTION_AUDIO,
		SettingsSchema.KEY_AUDIO_ACCESSIBILITY_SFX,
		SettingsSchema.DEFAULT_AUDIO_VOLUME
	)
	var bus_idx: int = AudioServer.get_bus_index(&"AccessibilitySFX")
	if bus_idx >= 0:
		_saved_accessibility_bus_db = AudioServer.get_bus_volume_db(bus_idx)
		_saved_accessibility_bus_mute = AudioServer.is_bus_mute(bus_idx)


func after_each() -> void:
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_SUBTITLE_COLORS,
		_saved_subtitle_colors
	)
	GlobalSettings.save_setting(SettingsSchema.SECTION_SETTINGS, "font_mode", _saved_font_mode)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_SUBTITLES_ENABLED,
		_saved_subtitles_enabled
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_AUDIO,
		SettingsSchema.KEY_AUDIO_ACCESSIBILITY_SFX,
		_saved_accessibility_sfx_vol
	)
	var bus_idx: int = AudioServer.get_bus_index(&"AccessibilitySFX")
	if bus_idx >= 0:
		AudioServer.set_bus_volume_db(bus_idx, _saved_accessibility_bus_db)
		AudioServer.set_bus_mute(bus_idx, _saved_accessibility_bus_mute)
	if is_instance_valid(SubtitleLayer):
		SubtitleLayer.hide_subtitle()


## Verifies SubColorsToggle emits Events.subtitle_colors_toggled and updates SubtitleLayer live.
func test_speaker_colors_toggle_updates_live_and_persists() -> void:
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_SUBTITLE_COLORS, true
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_SUBTITLES_ENABLED, true
	)

	var sub_layer: CanvasLayer = SUBTITLE_LAYER_SCENE.instantiate() as CanvasLayer
	add_child_autofree(sub_layer)
	var sub_label: RichTextLabel = sub_layer.get(&"subtitle_label") as RichTextLabel

	sub_layer.set(&"active_speaker_color", "cyan")
	sub_layer.set(&"active_text_color", "white")
	sub_layer.set(&"is_speaker_name_shown", true)
	sub_layer.set(&"is_subtitles_enabled", true)

	var section: AccessibilitySubsAudioSection = AccessibilitySubsAudioSection.new()
	var enable_toggle: CheckButton = CheckButton.new()
	enable_toggle.name = "EnableSubsToggle"
	enable_toggle.unique_name_in_owner = true
	section.add_child(enable_toggle)
	enable_toggle.owner = section
	var colors_toggle: CheckButton = CheckButton.new()
	colors_toggle.name = "SubColorsToggle"
	colors_toggle.unique_name_in_owner = true
	section.add_child(colors_toggle)
	colors_toggle.owner = section
	add_child_autofree(section)

	sub_layer.call(&"show_preview_subtitle", "Narrator", "Sample line", 2.0)
	assert_true(sub_label.text.begins_with("[color=cyan]Narrator:[/color] "))

	watch_signals(Events)
	colors_toggle.button_pressed = false
	assert_signal_emitted_with_parameters(Events, &"subtitle_colors_toggled", [false])
	assert_false(
		GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_SUBTITLE_COLORS, true
		)
	)
	assert_true(sub_label.text.begins_with("[color=white]Narrator:[/color] "))

	# Re-instantiate SubtitleLayer to verify saved preference persists on reload.
	var reloaded_layer: CanvasLayer = SUBTITLE_LAYER_SCENE.instantiate() as CanvasLayer
	add_child_autofree(reloaded_layer)
	assert_false(reloaded_layer.get(&"is_speaker_colors_enabled") == true)


## Verifies font_option_2 restores Settings/font_mode on load and stays synced on external updates.
func test_font_option_2_restores_and_syncs_externally() -> void:
	var font_ids: Array[String] = GlobalSettings.get_font_ids()
	var target_idx: int = 1 if font_ids.size() > 1 else 0
	GlobalSettings.save_setting(SettingsSchema.SECTION_SETTINGS, "font_mode", target_idx)

	var section: AccessibilitySubsAudioSection = AccessibilitySubsAudioSection.new()
	var font_opt: OptionButton = OptionButton.new()
	font_opt.name = "FontOption2"
	font_opt.unique_name_in_owner = true
	section.add_child(font_opt)
	font_opt.owner = section
	add_child_autofree(section)

	assert_eq(font_opt.selected, target_idx, "load_settings() must restore saved font_mode index.")

	var alternate_idx: int = 0 if target_idx != 0 else (1 if font_ids.size() > 1 else 0)
	GlobalSettings.save_setting(SettingsSchema.SECTION_SETTINGS, "font_mode", alternate_idx)
	assert_eq(
		font_opt.selected,
		alternate_idx,
		"_on_setting_changed() must sync font_option_2 when Settings/font_mode changes."
	)


## Verifies overlapping subtitle requests queue in FIFO order, cap at 16, and clear on cancel.
func test_subtitle_fifo_queue_bounded_and_cancel_clears_all() -> void:
	var sub_layer: CanvasLayer = SUBTITLE_LAYER_SCENE.instantiate() as CanvasLayer
	add_child_autofree(sub_layer)
	var sub_label: RichTextLabel = sub_layer.get(&"subtitle_label") as RichTextLabel
	sub_layer.set(&"is_subtitles_enabled", true)
	sub_layer.set(&"is_speaker_name_shown", true)

	Events.subtitle_requested.emit("SpeakerA", "First line", 0.5)
	Events.subtitle_requested.emit("SpeakerB", "Second line", 0.5)
	Events.subtitle_requested.emit("SpeakerC", "Third line", 0.5)

	assert_eq(sub_label.get_parsed_text(), "SpeakerA: First line")
	assert_eq(int(sub_layer.call(&"get_queued_subtitle_count")), 2)

	# Simulate completion of first line -> second line plays next.
	sub_layer.call(&"_on_subtitle_finished")
	assert_eq(sub_label.get_parsed_text(), "SpeakerB: Second line")
	assert_eq(int(sub_layer.call(&"get_queued_subtitle_count")), 1)

	# Simulate completion of second line -> third line plays next.
	sub_layer.call(&"_on_subtitle_finished")
	assert_eq(sub_label.get_parsed_text(), "SpeakerC: Third line")
	assert_eq(int(sub_layer.call(&"get_queued_subtitle_count")), 0)

	# Verify bounded queue cap (MAX_QUEUE_SIZE = 16).
	for i: int in range(25):
		Events.subtitle_requested.emit("Flood", "Line " + str(i), 0.5)
	assert_eq(int(sub_layer.call(&"get_queued_subtitle_count")), 16)

	# Emitting subtitle_canceled clears both active and queued entries.
	Events.subtitle_canceled.emit()
	assert_eq(int(sub_layer.call(&"get_queued_subtitle_count")), 0)
	assert_false(sub_layer.get(&"_is_subtitle_active") == true)


## Verifies settings preview requests replace an active preview immediately without queuing.
func test_preview_requests_replace_active_preview_without_queuing() -> void:
	var sub_layer: CanvasLayer = SUBTITLE_LAYER_SCENE.instantiate() as CanvasLayer
	add_child_autofree(sub_layer)
	var sub_label: RichTextLabel = sub_layer.get(&"subtitle_label") as RichTextLabel
	sub_layer.set(&"is_subtitles_enabled", true)
	sub_layer.set(&"is_speaker_name_shown", true)

	Events.subtitle_preview_requested.emit("Narrator", "Preview one", 2.0)
	assert_eq(sub_label.get_parsed_text(), "Narrator: Preview one")
	assert_eq(int(sub_layer.call(&"get_queued_subtitle_count")), 0)

	Events.subtitle_preview_requested.emit("Narrator", "Preview two", 2.0)
	assert_eq(sub_label.get_parsed_text(), "Narrator: Preview two")
	assert_eq(int(sub_layer.call(&"get_queued_subtitle_count")), 0)


## Verifies literal square brackets render verbatim without injecting BBCode markup.
func test_bbcode_brackets_render_literally() -> void:
	var sub_layer: CanvasLayer = SUBTITLE_LAYER_SCENE.instantiate() as CanvasLayer
	add_child_autofree(sub_layer)
	var sub_label: RichTextLabel = sub_layer.get(&"subtitle_label") as RichTextLabel
	sub_layer.set(&"is_subtitles_enabled", true)
	sub_layer.set(&"is_speaker_name_shown", true)
	sub_layer.set(&"active_speaker_color", "cyan")
	sub_layer.set(&"active_text_color", "yellow")

	sub_layer.call(&"show_subtitle", "[Radio]", "[b]Alert[/b] [Static]", 1.0)
	assert_eq(sub_label.get_parsed_text(), "[Radio]: [b]Alert[/b] [Static]")
	assert_true(sub_label.text.contains("[color=yellow][lb]b]Alert[lb]/b] [lb]Static][/color]"))


## Verifies AccessibilitySFX bus index 6, SonarManager routing, and AudioPanel node bindings.
func test_accessibility_sfx_bus_and_audio_panel_bindings() -> void:
	assert_eq(AudioServer.get_bus_index(&"AccessibilitySFX"), 6)
	assert_eq(AudioServer.get_bus_index(&"AccesibilitySFX"), -1)
	assert_eq(SettingsSchema.KEY_AUDIO_ACCESSIBILITY_SFX, "AccessibilitySFX")
	assert_eq(SettingsSchema.LEGACY_KEY_AUDIO_ACCESSIBILITY_SFX, "AccesibilitySFX")
	assert_eq(SonarManager.get(&"SFX_BUS_NAME"), &"AccessibilitySFX")

	var panel: AudioPanel = AUDIO_PANEL_SCENE.instantiate() as AudioPanel
	add_child_autofree(panel)
	assert_not_null(panel.accessibility_sfx_slider)
	assert_not_null(panel.accessibility_sfx_input)
	assert_not_null(panel.get_node_or_null("%AccessibilitySFXSlider"))
	assert_not_null(panel.get_node_or_null("%AccessibilitySFXLine"))
