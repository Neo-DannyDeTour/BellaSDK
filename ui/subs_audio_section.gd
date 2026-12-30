## Controls subtitles formatting, palette colors, TTS narration, and audio mixing.
class_name AccessibilitySubsAudioSection
extends GridContainer

# --------------------------------------
# CONSTANTS
# --------------------------------------
## Available palette color options for high contrast subtitle elements.
const COLOR_NAMES: Array[String] = [
	"Cyan", "Blue", "Yellow", "Green", "Red", "Magenta", "White", "Black"
]

## Default constant value for subtitle text font size in pixels.
const DEFAULT_SUB_SIZE: float = 24.0

## Default constant value for subtitle panel background opacity percentage.
const DEFAULT_SUB_BG_OPACITY: float = 50.0

## Default constant index for subtitle text color.
const DEFAULT_SUB_COLOR_INDEX: int = 6

## Default constant index for subtitle background color (Black).
const DEFAULT_SUB_BG_COLOR_INDEX: int = 7

## Default constant index for speaker name color (Cyan).
const DEFAULT_SUB_SPEAKER_COLOR_INDEX: int = 0

## Default constant value for distinct character subtitle colors.
const DEFAULT_SUB_COLORS: bool = true

## Default constant value for displaying speaker names.
const DEFAULT_SUB_SHOW_NAMES: bool = true

## Default constant value for master subtitles visibility.
const DEFAULT_SUBTITLES_ENABLED: bool = true

## Default constant value for Text-to-Speech narration system.
const DEFAULT_TTS_ENABLED: bool = false

## Default constant value for mono audio channel mixing.
const DEFAULT_MONO_AUDIO: bool = false

# --------------------------------------
# NODE REFERENCES
# --------------------------------------
## Toggle switch for enabling or disabling subtitles system wide.
@onready var enable_subs_toggle: CheckButton = get_node_or_null("%EnableSubsToggle")

## Dropdown menu for secondary font override if defined.
@onready var font_option_2: OptionButton = get_node_or_null("%FontOption2")

## Slider for subtitle text font size.
@onready var sub_size_slider: HSlider = get_node_or_null("%SubSizeSlider")

## Text input for manual subtitle text font size entry.
@onready var sub_size_input: LineEdit = get_node_or_null("%SubSizeLine")

## Slider for subtitle background opacity percentage.
@onready var sub_bg_opacity_slider: HSlider = get_node_or_null("%SubBgOpacitySlider")

## Text input for manual subtitle background opacity percentage entry.
@onready var sub_bg_opacity_input: LineEdit = get_node_or_null("%SubBgOpacityLine")

## Dropdown menu for default subtitle body text color.
@onready var sub_text_color_option: OptionButton = get_node_or_null("%SubTextColorOption")

## Dropdown menu for subtitle background box color.
@onready var sub_bg_color_option: OptionButton = get_node_or_null("%SubBgColorOption")

## Dropdown menu for primary speaker label color.
@onready var sub_speaker_color_option: OptionButton = get_node_or_null("%SubSpeakerColorOption")

## Toggle switch for showing or hiding speaker names in subtitles.
@onready var sub_show_names_toggle: CheckButton = get_node_or_null("%SubShowNamesToggle")

## Toggle switch for colored character names in subtitles.
@onready var sub_colors_toggle: CheckButton = get_node_or_null("%SubColorsToggle")

## Ordered TTS backend mode identifiers matching [member tts_backend_option].
const TTS_BACKEND_MODES: Array[String] = ["auto", "neural", "native"]

## Toggle switch for text-to-speech audio narration.
@onready var tts_toggle: CheckButton = get_node_or_null("%TTSToggle")

## Dropdown menu selecting TTS synthesis backend mode (Auto, Neural, System).
@onready var tts_backend_option: OptionButton = get_node_or_null("%TTSBackendOption")

## Dropdown menu selecting the preferred TTS voice model or OS speaker.
@onready var tts_voice_option: OptionButton = get_node_or_null("%TTSVoiceOption")

## Slider controlling TTS speech rate multiplier (0.5 to 2.0).
@onready var tts_rate_slider: HSlider = get_node_or_null("%TTSRateSlider")

## Text input for manual TTS speech rate entry.
@onready var tts_rate_input: LineEdit = get_node_or_null("%TTSRateLine")

## Slider controlling TTS output volume percentage (0 to 100).
@onready var tts_volume_slider: HSlider = get_node_or_null("%TTSVolumeSlider")

## Text input for manual TTS volume entry.
@onready var tts_volume_input: LineEdit = get_node_or_null("%TTSVolumeLine")

## Toggle switch enabling automatic narration of focused UI controls.
@onready var tts_ui_narration_toggle: CheckButton = get_node_or_null("%TTSUINarrationToggle")

## Button triggering an immediate spoken voice preview sample.
@onready var tts_test_button: Button = get_node_or_null("%TTSTestButton")

## Button downloading prebuilt sherpa-onnx runtime and female neural voices.
@onready var tts_install_button: Button = get_node_or_null("%TTSInstallButton")

## Button canceling an active background neural voice download.
@onready var tts_cancel_button: Button = get_node_or_null("%TTSCancelButton")

## Label displaying live active TTS backend and download progress status.
@onready var tts_status_label: Label = get_node_or_null("%TTSStatusLabel")

## Progress bar displaying live neural voice download and extraction progress.
@onready var tts_install_progress_bar: ProgressBar = get_node_or_null("%TTSInstallProgressBar")

## Parallel list of voice IDs corresponding to items in [member tts_voice_option].
var _tts_voice_ids: Array[String] = [""]

## Toggle switch for mono audio mixing.
@onready var mono_audio_toggle: CheckButton = get_node_or_null("%MonoAudioToggle")

## Toggle switch for enabling closed captions for gameplay sound effects.
@onready var closed_captions_toggle: CheckButton = get_node_or_null("%ClosedCaptionsToggle")

## Dropdown menu for selecting closed caption filter mode (All Sounds vs Threats Only).
@onready var caption_filter_option: OptionButton = get_node_or_null("%CaptionFilterOption")

## Toggle switch for enabling directional arrows on 3D closed captions.
@onready var caption_arrows_toggle: CheckButton = get_node_or_null("%CaptionArrowsToggle")


## Lifecycle initialization method registering dropdowns, signals, and stored settings.
func _ready() -> void:
	print("UI: Initializing Subtitles & Audio Section.")
	_populate_dropdowns()
	_connect_signals()
	load_settings()


## Disconnects global signals on exit without stopping any active background voice download.
func _exit_tree() -> void:
	if is_instance_valid(TTSManager):
		if TTSManager.backend_changed.is_connected(_on_tts_backend_changed):
			TTSManager.backend_changed.disconnect(_on_tts_backend_changed)
		if TTSManager.neural_install_progress.is_connected(_on_tts_install_progress):
			TTSManager.neural_install_progress.disconnect(_on_tts_install_progress)
		if TTSManager.neural_install_finished.is_connected(_on_tts_install_finished):
			TTSManager.neural_install_finished.disconnect(_on_tts_install_finished)
	if is_instance_valid(GlobalSettings):
		if GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.disconnect(_on_setting_changed)


## Refreshes localized subtitle color dropdowns while preserving active selections.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		var prev_font: int = font_option_2.selected if is_instance_valid(font_option_2) else 0
		var prev_filter: int = (
			caption_filter_option.selected if is_instance_valid(caption_filter_option) else 0
		)
		var prev_tts_backend: int = (
			tts_backend_option.selected if is_instance_valid(tts_backend_option) else 0
		)
		var sub_color_dropdowns: Array[OptionButton] = [
			sub_text_color_option, sub_bg_color_option, sub_speaker_color_option
		]
		var prev_colors: Array[int] = []
		for dropdown: OptionButton in sub_color_dropdowns:
			prev_colors.append(dropdown.selected if is_instance_valid(dropdown) else 0)
		_populate_dropdowns()
		if (
			is_instance_valid(font_option_2)
			and prev_font >= 0
			and prev_font < font_option_2.get_item_count()
		):
			font_option_2.select(prev_font)
		if (
			is_instance_valid(caption_filter_option)
			and prev_filter >= 0
			and prev_filter < caption_filter_option.get_item_count()
		):
			caption_filter_option.select(prev_filter)
		if (
			is_instance_valid(tts_backend_option)
			and prev_tts_backend >= 0
			and prev_tts_backend < tts_backend_option.get_item_count()
		):
			tts_backend_option.select(prev_tts_backend)
		_refresh_tts_voices_and_status()
		for i: int in range(sub_color_dropdowns.size()):
			var dropdown: OptionButton = sub_color_dropdowns[i]
			if (
				is_instance_valid(dropdown)
				and prev_colors[i] >= 0
				and prev_colors[i] < dropdown.get_item_count()
			):
				dropdown.select(prev_colors[i])


## Populates [OptionButton] items for subtitle colors and typography.
func _populate_dropdowns() -> void:
	print("UI: Populating subtitle options dropdowns.")
	if is_instance_valid(font_option_2):
		font_option_2.clear()
		for font_name: String in GlobalSettings.get_font_display_names():
			font_option_2.add_item(font_name)

	var sub_color_dropdowns: Array[OptionButton] = [
		sub_text_color_option, sub_bg_color_option, sub_speaker_color_option
	]
	for dropdown: OptionButton in sub_color_dropdowns:
		if is_instance_valid(dropdown):
			dropdown.clear()
			for col: String in COLOR_NAMES:
				dropdown.add_item(tr(col))

	SettingsControlHelpers.populate_caption_filter_dropdown(caption_filter_option)

	if is_instance_valid(tts_backend_option):
		tts_backend_option.clear()
		tts_backend_option.add_item(tr("Auto (Neural / System)"))
		tts_backend_option.add_item(tr("Neural (Kokoro / Piper)"))
		tts_backend_option.add_item(tr("System Voice"))

	_populate_tts_voices()


## Connects UI input signals for audio and subtitle controls.
func _connect_signals() -> void:
	print("UI: Binding subtitle and audio signals.")
	SettingsControlHelpers.bind_shared_subtitle_caption_controls(
		SettingsSliderBinder.CommitMode.THROTTLED_GLOBAL,
		3.0,
		true,
		enable_subs_toggle,
		sub_size_slider,
		sub_size_input,
		sub_bg_opacity_slider,
		sub_bg_opacity_input,
		closed_captions_toggle,
		caption_filter_option,
		caption_arrows_toggle
	)

	if is_instance_valid(font_option_2):
		font_option_2.item_selected.connect(_on_font_option_selected)
	if is_instance_valid(sub_text_color_option):
		sub_text_color_option.item_selected.connect(_on_sub_text_color_selected)
	if is_instance_valid(sub_bg_color_option):
		sub_bg_color_option.item_selected.connect(_on_sub_bg_color_selected)
	if is_instance_valid(sub_speaker_color_option):
		sub_speaker_color_option.item_selected.connect(_on_sub_speaker_color_selected)
	if is_instance_valid(sub_show_names_toggle):
		sub_show_names_toggle.toggled.connect(_on_sub_show_names_toggled)
	if is_instance_valid(sub_colors_toggle):
		sub_colors_toggle.toggled.connect(_on_sub_colors_toggled)
	if is_instance_valid(tts_toggle):
		tts_toggle.toggled.connect(_on_tts_toggled)
	if is_instance_valid(tts_backend_option):
		tts_backend_option.item_selected.connect(_on_tts_backend_selected)
	if is_instance_valid(tts_voice_option):
		tts_voice_option.item_selected.connect(_on_tts_voice_selected)
	SettingsSliderBinder.bind_slider(
		tts_rate_slider,
		tts_rate_input,
		SettingsSchema.KEY_TTS_RATE,
		0.5,
		2.0,
		SettingsSliderBinder.CommitMode.THROTTLED_GLOBAL,
		SettingsSchema.SECTION_ACCESSIBILITY,
		false,
		0.0
	)
	SettingsSliderBinder.bind_slider(
		tts_volume_slider,
		tts_volume_input,
		SettingsSchema.KEY_TTS_VOLUME,
		0.0,
		100.0,
		SettingsSliderBinder.CommitMode.THROTTLED_GLOBAL,
		SettingsSchema.SECTION_ACCESSIBILITY,
		true,
		0.0
	)
	if is_instance_valid(tts_ui_narration_toggle):
		tts_ui_narration_toggle.toggled.connect(_on_tts_ui_narration_toggled)
	if is_instance_valid(tts_test_button):
		tts_test_button.pressed.connect(_on_tts_test_pressed)
	if is_instance_valid(tts_install_button):
		tts_install_button.pressed.connect(_on_tts_install_pressed)
	if is_instance_valid(tts_cancel_button):
		tts_cancel_button.pressed.connect(_on_tts_cancel_pressed)
	if is_instance_valid(TTSManager):
		if not TTSManager.backend_changed.is_connected(_on_tts_backend_changed):
			TTSManager.backend_changed.connect(_on_tts_backend_changed)
		if not TTSManager.neural_install_progress.is_connected(_on_tts_install_progress):
			TTSManager.neural_install_progress.connect(_on_tts_install_progress)
		if not TTSManager.neural_install_finished.is_connected(_on_tts_install_finished):
			TTSManager.neural_install_finished.connect(_on_tts_install_finished)
	if is_instance_valid(mono_audio_toggle):
		mono_audio_toggle.toggled.connect(_on_mono_audio_toggled)

	if is_instance_valid(GlobalSettings):
		if not GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.connect(_on_setting_changed)


## Reads subtitle and audio preferences from [GlobalSettings] silently.
func load_settings() -> void:
	print("UI: Loading Subtitles and Audio settings.")
	SettingsControlHelpers.load_shared_subtitle_caption_controls(
		enable_subs_toggle,
		sub_size_slider,
		sub_size_input,
		sub_bg_opacity_slider,
		sub_bg_opacity_input,
		closed_captions_toggle,
		caption_filter_option,
		caption_arrows_toggle,
		DEFAULT_SUBTITLES_ENABLED,
		DEFAULT_SUB_SIZE,
		DEFAULT_SUB_BG_OPACITY
	)

	if is_instance_valid(font_option_2):
		var saved_font_idx: int = GlobalSettings.get_setting_int(
			SettingsSchema.SECTION_SETTINGS,
			SettingsSchema.KEY_FONT_MODE,
			SettingsSchema.DEFAULT_FONT_MODE
		)
		if saved_font_idx >= 0 and saved_font_idx < font_option_2.get_item_count():
			font_option_2.select(saved_font_idx)

	if is_instance_valid(sub_text_color_option):
		var color_idx: int = GlobalSettings.get_setting_int(
			"Accessibility", "subtitle_text_color", DEFAULT_SUB_COLOR_INDEX
		)
		sub_text_color_option.selected = color_idx

	if is_instance_valid(sub_bg_color_option):
		var bg_idx: int = GlobalSettings.get_setting_int(
			"Accessibility", "subtitle_bg_color", DEFAULT_SUB_BG_COLOR_INDEX
		)
		sub_bg_color_option.selected = bg_idx

	if is_instance_valid(sub_speaker_color_option):
		var spk_idx: int = GlobalSettings.get_setting_int(
			"Accessibility", "subtitle_speaker_color", DEFAULT_SUB_SPEAKER_COLOR_INDEX
		)
		sub_speaker_color_option.selected = spk_idx

	if is_instance_valid(sub_show_names_toggle):
		var show_names: bool = GlobalSettings.get_setting_bool(
			"Accessibility", "subtitle_show_names", DEFAULT_SUB_SHOW_NAMES
		)
		sub_show_names_toggle.set_pressed_no_signal(show_names)

	if is_instance_valid(sub_colors_toggle):
		var sub_colors: bool = GlobalSettings.get_setting_bool(
			"Accessibility", "subtitle_colors", DEFAULT_SUB_COLORS
		)
		sub_colors_toggle.set_pressed_no_signal(sub_colors)
	if is_instance_valid(tts_toggle):
		var tts_enabled: bool = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_TTS_ENABLED,
			SettingsSchema.DEFAULT_TTS_ENABLED
		)
		tts_toggle.set_pressed_no_signal(tts_enabled)
	if is_instance_valid(tts_backend_option):
		var raw_backend: Variant = GlobalSettings.get_setting(
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_TTS_BACKEND,
			SettingsSchema.DEFAULT_TTS_BACKEND
		)
		var backend_mode: String = (
			raw_backend as String if raw_backend is String else SettingsSchema.DEFAULT_TTS_BACKEND
		)
		var backend_idx: int = TTS_BACKEND_MODES.find(backend_mode)
		tts_backend_option.select(backend_idx if backend_idx >= 0 else 0)
	SettingsSliderBinder.load_slider(
		tts_rate_slider,
		tts_rate_input,
		SettingsSchema.KEY_TTS_RATE,
		SettingsSchema.DEFAULT_TTS_RATE,
		SettingsSchema.SECTION_ACCESSIBILITY,
		false
	)
	SettingsSliderBinder.load_slider(
		tts_volume_slider,
		tts_volume_input,
		SettingsSchema.KEY_TTS_VOLUME,
		SettingsSchema.DEFAULT_TTS_VOLUME,
		SettingsSchema.SECTION_ACCESSIBILITY,
		true
	)
	if is_instance_valid(tts_ui_narration_toggle):
		var ui_narration: bool = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_TTS_UI_NARRATION,
			SettingsSchema.DEFAULT_TTS_UI_NARRATION
		)
		tts_ui_narration_toggle.set_pressed_no_signal(ui_narration)
	_refresh_tts_voices_and_status()
	_sync_tts_install_ui()
	if is_instance_valid(mono_audio_toggle):
		var mono_audio: bool = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_AUDIO,
			SettingsSchema.KEY_MONO_AUDIO,
			SettingsSchema.DEFAULT_MONO_AUDIO
		)
		mono_audio_toggle.set_pressed_no_signal(mono_audio)


## Emits a temporary preview subtitle on screen when dialogue options change.
func _request_preview_subtitle() -> void:
	SettingsControlHelpers.request_preview_subtitle(enable_subs_toggle, 3.0)


## Handles font dropdown selection for subtitle typography.
func _on_font_option_selected(index: int) -> void:
	var current: int = GlobalSettings.get_setting_int(
		SettingsSchema.SECTION_SETTINGS,
		SettingsSchema.KEY_FONT_MODE,
		SettingsSchema.DEFAULT_FONT_MODE
	)
	if current == index:
		return

	print("UI: Player selected Subtitle font index: ", index)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_SETTINGS, SettingsSchema.KEY_FONT_MODE, index
	)
	var font_ids: Array[String] = GlobalSettings.get_font_ids()
	if index >= 0 and index < font_ids.size():
		Events.font_changed.emit(font_ids[index])
	_request_preview_subtitle()


## Handles subtitle text color dropdown changes.
func _on_sub_text_color_selected(index: int) -> void:
	var current: int = GlobalSettings.get_setting_int(
		"Accessibility", "subtitle_text_color", DEFAULT_SUB_COLOR_INDEX
	)
	if current == index:
		return

	print("Player selected Subtitle Text Color: ", COLOR_NAMES[index])
	GlobalSettings.save_setting("Accessibility", "subtitle_text_color", index)
	_apply_subtitle_text_color(index)
	_request_preview_subtitle()


## Broadcasts subtitle text color choice across the [Events] bus.
func _apply_subtitle_text_color(index: int) -> void:
	if index < 0 or index >= COLOR_NAMES.size():
		return
	var col_name: String = COLOR_NAMES[index].to_lower()
	print("Engine: Applying Subtitle Text Color: ", col_name)
	Events.subtitle_text_color_changed.emit(col_name)


## Handles subtitle background color dropdown changes.
func _on_sub_bg_color_selected(index: int) -> void:
	var current: int = GlobalSettings.get_setting_int(
		"Accessibility", "subtitle_bg_color", DEFAULT_SUB_BG_COLOR_INDEX
	)
	if current == index:
		return

	print("Player selected Subtitle Background Color: ", COLOR_NAMES[index])
	GlobalSettings.save_setting("Accessibility", "subtitle_bg_color", index)
	_apply_subtitle_bg_color(index)
	_request_preview_subtitle()


## Broadcasts subtitle background box color choice across the [Events] bus.
func _apply_subtitle_bg_color(index: int) -> void:
	if index < 0 or index >= COLOR_NAMES.size():
		return
	var col_name: String = COLOR_NAMES[index].to_lower()
	print("Engine: Applying Subtitle Background Color: ", col_name)
	Events.subtitle_bg_color_changed.emit(col_name)


## Handles speaker name color dropdown changes.
func _on_sub_speaker_color_selected(index: int) -> void:
	var current: int = GlobalSettings.get_setting_int(
		"Accessibility", "subtitle_speaker_color", DEFAULT_SUB_SPEAKER_COLOR_INDEX
	)
	if current == index:
		return

	print("Player selected Speaker Name Color: ", COLOR_NAMES[index])
	GlobalSettings.save_setting("Accessibility", "subtitle_speaker_color", index)
	_apply_subtitle_speaker_color(index)
	_request_preview_subtitle()


## Broadcasts speaker name color choice across the [Events] bus.
func _apply_subtitle_speaker_color(index: int) -> void:
	if index < 0 or index >= COLOR_NAMES.size():
		return
	var col_name: String = COLOR_NAMES[index].to_lower()
	print("Engine: Applying Speaker Name Color: ", col_name)
	Events.subtitle_speaker_color_changed.emit(col_name)


## Handles toggling speaker names visibility in subtitles.
func _on_sub_show_names_toggled(toggled_on: bool) -> void:
	var current: bool = GlobalSettings.get_setting_bool(
		"Accessibility", "subtitle_show_names", DEFAULT_SUB_SHOW_NAMES
	)
	if current == toggled_on:
		return

	print("Player toggled Show Speaker Names to: ", toggled_on)
	GlobalSettings.save_setting("Accessibility", "subtitle_show_names", toggled_on)
	_apply_subtitle_show_names(toggled_on)
	_request_preview_subtitle()


## Broadcasts show/hide speaker names toggle across the [Events] bus.
func _apply_subtitle_show_names(enabled: bool) -> void:
	print("Engine: Applying Show Speaker Names: ", enabled)
	Events.subtitle_show_names_toggled.emit(enabled)


## Handles subtitle speaker color distinction toggling.
func _on_sub_colors_toggled(toggled_on: bool) -> void:
	var current: bool = GlobalSettings.get_setting_bool(
		"Accessibility", "subtitle_colors", DEFAULT_SUB_COLORS
	)
	if current == toggled_on:
		return

	print("Player toggled Subtitle Speaker Colors to: ", toggled_on)
	GlobalSettings.save_setting("Accessibility", "subtitle_colors", toggled_on)
	_apply_subtitle_colors(toggled_on)
	_request_preview_subtitle()


## Broadcasts speaker name color distinction toggle across the [Events] bus.
func _apply_subtitle_colors(enabled: bool) -> void:
	print("Engine: Applying Subtitle Speaker Colors: ", enabled)
	if is_instance_valid(Events):
		Events.subtitle_colors_toggled.emit(enabled)


## Handles Text-to-Speech narration toggling.
func _on_tts_toggled(toggled_on: bool) -> void:
	var current: bool = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_TTS_ENABLED,
		SettingsSchema.DEFAULT_TTS_ENABLED
	)
	if current == toggled_on:
		return

	print("Player toggled Text-to-Speech to: ", toggled_on)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_TTS_ENABLED, toggled_on
	)
	Events.tts_state_changed.emit(toggled_on)


## Populates [member tts_voice_option] from active [TTSManager] voices.
func _populate_tts_voices() -> void:
	if not is_instance_valid(tts_voice_option):
		return
	tts_voice_option.clear()
	_tts_voice_ids.clear()
	tts_voice_option.add_item(tr("Auto (Match Language)"))
	_tts_voice_ids.append("")

	if not is_instance_valid(TTSManager):
		return
	var voices: Array[Dictionary] = TTSManager.get_available_voices()
	for entry: Dictionary in voices:
		var voice_id: String = str(entry.get("id", ""))
		var label: String = str(entry.get("label", voice_id))
		if voice_id.is_empty():
			continue
		tts_voice_option.add_item(label)
		_tts_voice_ids.append(voice_id)


## Refreshes the voice dropdown selection and live backend status text.
func _refresh_tts_voices_and_status() -> void:
	_populate_tts_voices()
	if is_instance_valid(tts_voice_option):
		var raw_voice: Variant = GlobalSettings.get_setting(
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_TTS_VOICE,
			SettingsSchema.DEFAULT_TTS_VOICE
		)
		var saved_voice: String = (
			raw_voice as String if raw_voice is String else SettingsSchema.DEFAULT_TTS_VOICE
		)
		var voice_idx: int = _tts_voice_ids.find(saved_voice)
		tts_voice_option.select(voice_idx if voice_idx >= 0 else 0)
	if is_instance_valid(tts_status_label) and is_instance_valid(TTSManager):
		if not TTSManager.is_neural_voice_installing():
			tts_status_label.text = TTSManager.get_backend_status_summary()


## Handles TTS backend selector changes.
func _on_tts_backend_selected(index: int) -> void:
	if index < 0 or index >= TTS_BACKEND_MODES.size():
		return
	var mode: String = TTS_BACKEND_MODES[index]
	var raw_current: Variant = GlobalSettings.get_setting(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_TTS_BACKEND,
		SettingsSchema.DEFAULT_TTS_BACKEND
	)
	var current: String = (
		raw_current as String if raw_current is String else SettingsSchema.DEFAULT_TTS_BACKEND
	)
	if current == mode:
		return
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_TTS_BACKEND, mode
	)
	_refresh_tts_voices_and_status()


## Handles preferred TTS voice dropdown changes.
func _on_tts_voice_selected(index: int) -> void:
	if index < 0 or index >= _tts_voice_ids.size():
		return
	var voice_id: String = _tts_voice_ids[index]
	var raw_current: Variant = GlobalSettings.get_setting(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_TTS_VOICE,
		SettingsSchema.DEFAULT_TTS_VOICE
	)
	var current: String = (
		raw_current as String if raw_current is String else SettingsSchema.DEFAULT_TTS_VOICE
	)
	if current == voice_id:
		return
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_TTS_VOICE, voice_id
	)


## Handles UI focus narration toggle changes.
func _on_tts_ui_narration_toggled(toggled_on: bool) -> void:
	var current: bool = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_TTS_UI_NARRATION,
		SettingsSchema.DEFAULT_TTS_UI_NARRATION
	)
	if current == toggled_on:
		return
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_TTS_UI_NARRATION, toggled_on
	)


## Speaks a sample line through [TTSManager] using the active configuration.
func _on_tts_test_pressed() -> void:
	if is_instance_valid(TTSManager):
		TTSManager.test_voice()


## Synchronizes download buttons, progress bar, and status text with [TTSManager].
func _sync_tts_install_ui() -> void:
	if not is_instance_valid(TTSManager):
		return
	var state: Dictionary = TTSManager.get_neural_install_state()
	var installing: bool = bool(state.get("is_installing", false))
	var status_text: String = str(state.get("status_text", ""))
	var ratio: float = float(state.get("ratio", 0.0))

	if is_instance_valid(tts_install_button):
		tts_install_button.disabled = installing
	if is_instance_valid(tts_cancel_button):
		tts_cancel_button.visible = installing
	if is_instance_valid(tts_install_progress_bar):
		tts_install_progress_bar.visible = installing
		tts_install_progress_bar.value = clampf(ratio * 100.0, 0.0, 100.0) if installing else 0.0
	if is_instance_valid(tts_status_label):
		if installing and not status_text.is_empty():
			tts_status_label.text = status_text
		elif not installing:
			tts_status_label.text = TTSManager.get_backend_status_summary()


## Triggers non-blocking download of sherpa-onnx runtime and female voices via [TTSManager].
func _on_tts_install_pressed() -> void:
	if not is_instance_valid(TTSManager) or TTSManager.is_neural_voice_installing():
		return
	TTSManager.start_neural_voice_install()
	if TTSManager.is_neural_voice_installing():
		_sync_tts_install_ui()


## Cancels an active background neural TTS voice download.
func _on_tts_cancel_pressed() -> void:
	if is_instance_valid(TTSManager):
		TTSManager.cancel_neural_voice_install()


## Updates [member tts_status_label] and [member tts_install_progress_bar] during installation.
func _on_tts_install_progress(status_text: String, ratio: float) -> void:
	if is_instance_valid(tts_install_button):
		tts_install_button.disabled = true
	if is_instance_valid(tts_cancel_button):
		tts_cancel_button.visible = true
	if is_instance_valid(tts_install_progress_bar):
		tts_install_progress_bar.visible = true
		tts_install_progress_bar.value = clampf(ratio * 100.0, 0.0, 100.0)
	if is_instance_valid(tts_status_label):
		tts_status_label.text = status_text


## Finalizes neural TTS installation UI when [TTSManager] finishes, fails, or cancels.
func _on_tts_install_finished(success: bool, message: String) -> void:
	if is_instance_valid(tts_install_button):
		tts_install_button.disabled = false
	if is_instance_valid(tts_cancel_button):
		tts_cancel_button.visible = false
	if is_instance_valid(tts_install_progress_bar):
		tts_install_progress_bar.visible = false
		tts_install_progress_bar.value = 0.0
	if success:
		_refresh_tts_voices_and_status()
	if is_instance_valid(tts_status_label) and not message.is_empty():
		tts_status_label.text = message


## Refreshes voice list and backend status whenever [TTSManager] switches backends.
func _on_tts_backend_changed(_backend_name: String) -> void:
	_refresh_tts_voices_and_status()


## Handles mono audio mix toggling.
func _on_mono_audio_toggled(toggled_on: bool) -> void:
	var current: bool = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_AUDIO,
		SettingsSchema.KEY_MONO_AUDIO,
		SettingsSchema.DEFAULT_MONO_AUDIO
	)
	if current == toggled_on:
		return

	print("Player toggled Mono Audio to: ", toggled_on)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_AUDIO, SettingsSchema.KEY_MONO_AUDIO, toggled_on
	)
	SettingsBootApplier.apply_mono_audio(toggled_on)


## Synchronizes mirrored audio and typography controls when updated externally.
func _on_setting_changed(section: String, key: String, value: Variant) -> void:
	if section == SettingsSchema.SECTION_AUDIO and key == SettingsSchema.KEY_MONO_AUDIO:
		if value is bool:
			var is_mono: bool = value as bool
			if is_instance_valid(mono_audio_toggle) and mono_audio_toggle.button_pressed != is_mono:
				mono_audio_toggle.set_pressed_no_signal(is_mono)
	elif section == SettingsSchema.SECTION_ACCESSIBILITY and key == SettingsSchema.KEY_TTS_ENABLED:
		if value is bool:
			var tts_on: bool = value as bool
			if is_instance_valid(tts_toggle) and tts_toggle.button_pressed != tts_on:
				tts_toggle.set_pressed_no_signal(tts_on)
	elif section == SettingsSchema.SECTION_ACCESSIBILITY and key == SettingsSchema.KEY_TTS_BACKEND:
		if value is String and is_instance_valid(tts_backend_option):
			var mode_idx: int = TTS_BACKEND_MODES.find(value as String)
			if mode_idx >= 0 and tts_backend_option.selected != mode_idx:
				tts_backend_option.select(mode_idx)
			_refresh_tts_voices_and_status()
	elif section == SettingsSchema.SECTION_ACCESSIBILITY and key == SettingsSchema.KEY_TTS_VOICE:
		if value is String and is_instance_valid(tts_voice_option):
			var voice_idx: int = _tts_voice_ids.find(value as String)
			if voice_idx >= 0 and tts_voice_option.selected != voice_idx:
				tts_voice_option.select(voice_idx)
	elif section == SettingsSchema.SECTION_ACCESSIBILITY and key == SettingsSchema.KEY_TTS_RATE:
		if (value is float or value is int) and is_instance_valid(tts_rate_slider):
			var rate_val: float = float(value)
			if not is_equal_approx(tts_rate_slider.value, rate_val):
				tts_rate_slider.set_value_no_signal(rate_val)
				if is_instance_valid(tts_rate_input):
					tts_rate_input.text = String.num(rate_val, 2)
	elif section == SettingsSchema.SECTION_ACCESSIBILITY and key == SettingsSchema.KEY_TTS_VOLUME:
		if (value is float or value is int) and is_instance_valid(tts_volume_slider):
			var vol_val: float = float(value)
			if not is_equal_approx(tts_volume_slider.value, vol_val):
				tts_volume_slider.set_value_no_signal(vol_val)
				if is_instance_valid(tts_volume_input):
					tts_volume_input.text = str(int(vol_val))
	elif (
		section == SettingsSchema.SECTION_ACCESSIBILITY
		and key == SettingsSchema.KEY_TTS_UI_NARRATION
	):
		if value is bool and is_instance_valid(tts_ui_narration_toggle):
			var narrate_on: bool = value as bool
			if tts_ui_narration_toggle.button_pressed != narrate_on:
				tts_ui_narration_toggle.set_pressed_no_signal(narrate_on)
	elif (
		section == SettingsSchema.SECTION_ACCESSIBILITY
		and key == SettingsSchema.KEY_SUBTITLE_COLORS
	):
		if value is bool:
			var colors_on: bool = value as bool
			if (
				is_instance_valid(sub_colors_toggle)
				and sub_colors_toggle.button_pressed != colors_on
			):
				sub_colors_toggle.set_pressed_no_signal(colors_on)
	elif section == SettingsSchema.SECTION_SETTINGS and key == SettingsSchema.KEY_FONT_MODE:
		if value is int or value is float:
			var font_idx: int = int(value)
			if (
				is_instance_valid(font_option_2)
				and font_idx >= 0
				and font_idx < font_option_2.get_item_count()
				and font_option_2.selected != font_idx
			):
				font_option_2.select(font_idx)


## Synchronizes closed-caption toggle state from external events.
func sync_external_closed_captions_enabled(enabled: bool) -> void:
	SettingsControlHelpers.sync_closed_captions_enabled(closed_captions_toggle, enabled)


## Synchronizes closed-caption filter dropdown from external events.
func sync_external_caption_filter(mode: int) -> void:
	SettingsControlHelpers.sync_caption_filter(caption_filter_option, mode)


## Synchronizes closed-caption directional arrows toggle from external events.
func sync_external_caption_arrows(enabled: bool) -> void:
	SettingsControlHelpers.sync_caption_arrows(caption_arrows_toggle, enabled)


## Synchronizes toggle state from external events.
func sync_external_subtitles_enabled(enabled: bool) -> void:
	SettingsControlHelpers.sync_subtitles_enabled(enable_subs_toggle, enabled)


## Synchronizes font size from external events.
func sync_external_subtitle_size(size_val: float) -> void:
	SettingsControlHelpers.sync_subtitle_size(sub_size_slider, sub_size_input, size_val)


## Synchronizes background opacity from external events.
func sync_external_subtitle_opacity(norm_alpha: float) -> void:
	SettingsControlHelpers.sync_subtitle_opacity(
		sub_bg_opacity_slider, sub_bg_opacity_input, norm_alpha
	)
