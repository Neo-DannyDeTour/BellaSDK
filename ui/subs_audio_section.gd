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

## Toggle switch for text-to-speech audio narration.
@onready var tts_toggle: CheckButton = get_node_or_null("%TTSToggle")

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


## Disconnects global [Events] signals when removed from the scene tree.
func _exit_tree() -> void:
	if is_instance_valid(GlobalSettings) and GlobalSettings.has_signal(&"setting_changed"):
		if GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.disconnect(_on_setting_changed)
	if not is_instance_valid(Events):
		return
	if (
		Events.has_signal(&"subtitles_toggled")
		and Events.subtitles_toggled.is_connected(sync_external_subtitles_enabled)
	):
		Events.subtitles_toggled.disconnect(sync_external_subtitles_enabled)
	if (
		Events.has_signal(&"subtitle_size_changed")
		and Events.subtitle_size_changed.is_connected(sync_external_subtitle_size)
	):
		Events.subtitle_size_changed.disconnect(sync_external_subtitle_size)
	if (
		Events.has_signal(&"subtitle_bg_opacity_changed")
		and Events.subtitle_bg_opacity_changed.is_connected(sync_external_subtitle_opacity)
	):
		Events.subtitle_bg_opacity_changed.disconnect(sync_external_subtitle_opacity)
	if (
		Events.has_signal(&"closed_captions_toggled")
		and Events.closed_captions_toggled.is_connected(sync_external_closed_captions_enabled)
	):
		Events.closed_captions_toggled.disconnect(sync_external_closed_captions_enabled)
	if (
		Events.has_signal(&"closed_caption_filter_changed")
		and Events.closed_caption_filter_changed.is_connected(sync_external_caption_filter)
	):
		Events.closed_caption_filter_changed.disconnect(sync_external_caption_filter)
	if (
		Events.has_signal(&"closed_caption_arrows_toggled")
		and Events.closed_caption_arrows_toggled.is_connected(sync_external_caption_arrows)
	):
		Events.closed_caption_arrows_toggled.disconnect(sync_external_caption_arrows)


## Refreshes localized subtitle color dropdowns while preserving active selections.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		var prev_font: int = font_option_2.selected if is_instance_valid(font_option_2) else 0
		var prev_filter: int = (
			caption_filter_option.selected if is_instance_valid(caption_filter_option) else 0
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

	if is_instance_valid(caption_filter_option):
		caption_filter_option.clear()
		caption_filter_option.add_item(tr("All Sounds"))
		caption_filter_option.add_item(tr("Threats Only"))


## Connects UI input signals for audio and subtitle controls.
func _connect_signals() -> void:
	print("UI: Binding subtitle and audio signals.")
	if is_instance_valid(enable_subs_toggle):
		enable_subs_toggle.toggled.connect(_on_enable_subs_toggled)

	if is_instance_valid(font_option_2):
		font_option_2.item_selected.connect(_on_font_option_selected)

	SettingsSliderBinder.bind_slider(
		sub_size_slider,
		sub_size_input,
		"subtitle_size",
		12.0,
		48.0,
		SettingsSliderBinder.CommitMode.THROTTLED_GLOBAL,
		"Accessibility",
		true,
		0.0,
		_on_subtitle_size_committed
	)
	SettingsSliderBinder.bind_slider(
		sub_bg_opacity_slider,
		sub_bg_opacity_input,
		"subtitle_bg_opacity",
		0.0,
		100.0,
		SettingsSliderBinder.CommitMode.THROTTLED_GLOBAL,
		"Accessibility",
		true,
		0.0,
		_on_subtitle_bg_opacity_committed
	)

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
	if is_instance_valid(mono_audio_toggle):
		mono_audio_toggle.toggled.connect(_on_mono_audio_toggled)
	if is_instance_valid(closed_captions_toggle):
		closed_captions_toggle.toggled.connect(_on_closed_captions_toggled)
	if is_instance_valid(caption_filter_option):
		caption_filter_option.item_selected.connect(_on_caption_filter_selected)
	if is_instance_valid(caption_arrows_toggle):
		caption_arrows_toggle.toggled.connect(_on_caption_arrows_toggled)

	if is_instance_valid(Events):
		if (
			Events.has_signal(&"subtitles_toggled")
			and not Events.subtitles_toggled.is_connected(sync_external_subtitles_enabled)
		):
			Events.subtitles_toggled.connect(sync_external_subtitles_enabled)
		if (
			Events.has_signal(&"subtitle_size_changed")
			and not Events.subtitle_size_changed.is_connected(sync_external_subtitle_size)
		):
			Events.subtitle_size_changed.connect(sync_external_subtitle_size)
		if (
			Events.has_signal(&"subtitle_bg_opacity_changed")
			and not Events.subtitle_bg_opacity_changed.is_connected(sync_external_subtitle_opacity)
		):
			Events.subtitle_bg_opacity_changed.connect(sync_external_subtitle_opacity)
		if (
			Events.has_signal(&"closed_captions_toggled")
			and not Events.closed_captions_toggled.is_connected(
				sync_external_closed_captions_enabled
			)
		):
			Events.closed_captions_toggled.connect(sync_external_closed_captions_enabled)
		if (
			Events.has_signal(&"closed_caption_filter_changed")
			and not Events.closed_caption_filter_changed.is_connected(sync_external_caption_filter)
		):
			Events.closed_caption_filter_changed.connect(sync_external_caption_filter)
		if (
			Events.has_signal(&"closed_caption_arrows_toggled")
			and not Events.closed_caption_arrows_toggled.is_connected(sync_external_caption_arrows)
		):
			Events.closed_caption_arrows_toggled.connect(sync_external_caption_arrows)
	if is_instance_valid(GlobalSettings) and GlobalSettings.has_signal(&"setting_changed"):
		if not GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.connect(_on_setting_changed)


## Reads subtitle and audio preferences from [GlobalSettings] silently.
func load_settings() -> void:
	print("UI: Loading Subtitles and Audio settings.")
	var subs_enabled: bool = GlobalSettings.get_setting_bool(
		"Accessibility", "subtitles_enabled", DEFAULT_SUBTITLES_ENABLED
	)
	if is_instance_valid(enable_subs_toggle):
		enable_subs_toggle.set_pressed_no_signal(subs_enabled)

	if is_instance_valid(font_option_2):
		var saved_font_idx: int = GlobalSettings.get_setting_int(
			SettingsSchema.SECTION_SETTINGS,
			SettingsSchema.KEY_FONT_MODE,
			SettingsSchema.DEFAULT_FONT_MODE
		)
		if saved_font_idx >= 0 and saved_font_idx < font_option_2.get_item_count():
			font_option_2.select(saved_font_idx)

	SettingsSliderBinder.load_slider(
		sub_size_slider, sub_size_input, "subtitle_size", DEFAULT_SUB_SIZE, "Accessibility", true
	)

	SettingsSliderBinder.load_slider(
		sub_bg_opacity_slider,
		sub_bg_opacity_input,
		"subtitle_bg_opacity",
		DEFAULT_SUB_BG_OPACITY,
		"Accessibility",
		true
	)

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
	if is_instance_valid(mono_audio_toggle):
		var mono_audio: bool = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_AUDIO,
			SettingsSchema.KEY_MONO_AUDIO,
			SettingsSchema.DEFAULT_MONO_AUDIO
		)
		mono_audio_toggle.set_pressed_no_signal(mono_audio)
	if is_instance_valid(closed_captions_toggle):
		var cc_enabled: bool = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_CLOSED_CAPTIONS_ENABLED,
			SettingsSchema.DEFAULT_CLOSED_CAPTIONS_ENABLED
		)
		closed_captions_toggle.set_pressed_no_signal(cc_enabled)
	if is_instance_valid(caption_filter_option):
		var cc_filter: int = GlobalSettings.get_setting_int(
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_CLOSED_CAPTION_FILTER,
			SettingsSchema.DEFAULT_CLOSED_CAPTION_FILTER
		)
		caption_filter_option.select(clampi(cc_filter, 0, 1))
	if is_instance_valid(caption_arrows_toggle):
		var cc_arrows: bool = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_CLOSED_CAPTION_ARROWS,
			SettingsSchema.DEFAULT_CLOSED_CAPTION_ARROWS
		)
		caption_arrows_toggle.set_pressed_no_signal(cc_arrows)


## Emits a temporary preview subtitle on screen when dialogue options change.
func _request_preview_subtitle() -> void:
	if is_instance_valid(enable_subs_toggle) and not enable_subs_toggle.button_pressed:
		return

	print("UI: Emitting subtitle preview request.")
	if is_instance_valid(Events) and Events.has_signal(&"subtitle_preview_requested"):
		Events.subtitle_preview_requested.emit(
			"Narrator", "This is a preview of dialogue text with current settings.", 3.0
		)
	elif is_instance_valid(Events) and Events.has_signal(&"subtitle_requested"):
		Events.subtitle_requested.emit(
			"Narrator", "This is a preview of dialogue text with current settings.", 3.0
		)


## Handles master subtitle enabling and broadcasts changes.
func _on_enable_subs_toggled(toggled_on: bool) -> void:
	var current: bool = GlobalSettings.get_setting_bool(
		"Accessibility", "subtitles_enabled", DEFAULT_SUBTITLES_ENABLED
	)
	if current == toggled_on:
		return

	print("Player toggled Enable Subtitles to: ", toggled_on)
	GlobalSettings.save_setting("Accessibility", "subtitles_enabled", toggled_on)
	_apply_subtitles_enabled(toggled_on)
	if toggled_on:
		_request_preview_subtitle()


## Broadcasts master subtitle visibility across [Events] bus.
func _apply_subtitles_enabled(enabled: bool) -> void:
	print("Engine: Applying Enable Subtitles: ", enabled)
	Events.subtitles_toggled.emit(enabled)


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


## Committed callback for subtitle font size changes.
func _on_subtitle_size_committed(val: float) -> void:
	_apply_subtitle_size(val)
	_request_preview_subtitle()


## Broadcasts subtitle font size adjustments across the [Events] bus.
func _apply_subtitle_size(size_val: float) -> void:
	print("Engine: Applying Subtitle Size: ", size_val)
	Events.subtitle_size_changed.emit(size_val)


## Committed callback for subtitle background opacity changes.
func _on_subtitle_bg_opacity_committed(val: float) -> void:
	_apply_subtitle_bg_opacity(val)
	_request_preview_subtitle()


## Broadcasts subtitle background opacity percentage adjustments across [Events].
func _apply_subtitle_bg_opacity(opacity_val: float) -> void:
	var normalized_alpha: float = clampf(opacity_val / 100.0, 0.0, 1.0)
	print("Engine: Applying Subtitle Background Opacity: ", opacity_val, "%")
	Events.subtitle_bg_opacity_changed.emit(normalized_alpha)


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
	if is_instance_valid(Events) and Events.has_signal(&"subtitle_colors_toggled"):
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


## Emits a live preview closed caption when closed-caption settings change.
func _request_preview_closed_caption() -> void:
	if is_instance_valid(closed_captions_toggle) and not closed_captions_toggle.button_pressed:
		return
	if is_instance_valid(Events) and Events.has_signal(&"closed_caption_requested"):
		Events.closed_caption_requested.emit(
			"CC_PREVIEW_CAPTION",
			AudioCaptionRegistry.CATEGORY_COMBAT,
			AudioCaptionRegistry.PRIORITY_HIGH,
			Vector3(5.0, 0.0, 0.0),
			true,
			0.0,
			2.5
		)


## Handles toggling gameplay sound closed captions.
func _on_closed_captions_toggled(toggled_on: bool) -> void:
	var current: bool = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_CLOSED_CAPTIONS_ENABLED,
		SettingsSchema.DEFAULT_CLOSED_CAPTIONS_ENABLED
	)
	if current == toggled_on:
		return

	print("Player toggled Closed Captions to: ", toggled_on)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_CLOSED_CAPTIONS_ENABLED, toggled_on
	)
	if is_instance_valid(Events) and Events.has_signal(&"closed_captions_toggled"):
		Events.closed_captions_toggled.emit(toggled_on)
	if toggled_on:
		_request_preview_closed_caption()


## Handles closed-caption filter mode dropdown changes (0 = All Sounds, 1 = Threats Only).
func _on_caption_filter_selected(index: int) -> void:
	var clamped: int = clampi(index, 0, 1)
	var current: int = GlobalSettings.get_setting_int(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_CLOSED_CAPTION_FILTER,
		SettingsSchema.DEFAULT_CLOSED_CAPTION_FILTER
	)
	if current == clamped:
		return

	print("Player selected Closed Caption Filter mode: ", clamped)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_CLOSED_CAPTION_FILTER, clamped
	)
	if is_instance_valid(Events) and Events.has_signal(&"closed_caption_filter_changed"):
		Events.closed_caption_filter_changed.emit(clamped)
	_request_preview_closed_caption()


## Handles toggling directional arrows on 3D closed captions.
func _on_caption_arrows_toggled(toggled_on: bool) -> void:
	var current: bool = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_CLOSED_CAPTION_ARROWS,
		SettingsSchema.DEFAULT_CLOSED_CAPTION_ARROWS
	)
	if current == toggled_on:
		return

	print("Player toggled Closed Caption Direction Arrows to: ", toggled_on)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_CLOSED_CAPTION_ARROWS, toggled_on
	)
	if is_instance_valid(Events) and Events.has_signal(&"closed_caption_arrows_toggled"):
		Events.closed_caption_arrows_toggled.emit(toggled_on)
	_request_preview_closed_caption()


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
	elif (
		section == SettingsSchema.SECTION_ACCESSIBILITY
		and key == SettingsSchema.KEY_CLOSED_CAPTIONS_ENABLED
	):
		if value is bool:
			sync_external_closed_captions_enabled(value as bool)
	elif (
		section == SettingsSchema.SECTION_ACCESSIBILITY
		and key == SettingsSchema.KEY_CLOSED_CAPTION_FILTER
	):
		if value is int:
			sync_external_caption_filter(value as int)
	elif (
		section == SettingsSchema.SECTION_ACCESSIBILITY
		and key == SettingsSchema.KEY_CLOSED_CAPTION_ARROWS
	):
		if value is bool:
			sync_external_caption_arrows(value as bool)


## Synchronizes closed-caption toggle state from external events.
func sync_external_closed_captions_enabled(enabled: bool) -> void:
	if (
		is_instance_valid(closed_captions_toggle)
		and closed_captions_toggle.button_pressed != enabled
	):
		closed_captions_toggle.set_pressed_no_signal(enabled)


## Synchronizes closed-caption filter dropdown from external events.
func sync_external_caption_filter(mode: int) -> void:
	var clamped: int = clampi(mode, 0, 1)
	if is_instance_valid(caption_filter_option) and caption_filter_option.selected != clamped:
		caption_filter_option.select(clamped)


## Synchronizes closed-caption directional arrows toggle from external events.
func sync_external_caption_arrows(enabled: bool) -> void:
	if is_instance_valid(caption_arrows_toggle) and caption_arrows_toggle.button_pressed != enabled:
		caption_arrows_toggle.set_pressed_no_signal(enabled)


## Synchronizes toggle state from external events.
func sync_external_subtitles_enabled(enabled: bool) -> void:
	print("UI: Syncing external subtitles enabled toggle: ", enabled)
	if is_instance_valid(enable_subs_toggle) and enable_subs_toggle.button_pressed != enabled:
		enable_subs_toggle.set_pressed_no_signal(enabled)


## Synchronizes font size from external events.
func sync_external_subtitle_size(size_val: float) -> void:
	print("UI: Syncing external subtitle size: ", size_val)
	if is_instance_valid(sub_size_slider) and not is_equal_approx(sub_size_slider.value, size_val):
		sub_size_slider.set_value_no_signal(size_val)
		if is_instance_valid(sub_size_input):
			sub_size_input.text = str(int(size_val))


## Synchronizes background opacity from external events.
func sync_external_subtitle_opacity(norm_alpha: float) -> void:
	print("UI: Syncing external subtitle opacity: ", norm_alpha)
	var percent_val: float = norm_alpha * 100.0
	if (
		is_instance_valid(sub_bg_opacity_slider)
		and not is_equal_approx(sub_bg_opacity_slider.value, percent_val)
	):
		sub_bg_opacity_slider.set_value_no_signal(percent_val)
		if is_instance_valid(sub_bg_opacity_input):
			sub_bg_opacity_input.text = str(int(percent_val))
