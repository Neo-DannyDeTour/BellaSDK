## Coordinates audio bus volume channels, output profiles, and mirrored subtitle controls.
class_name AudioPanel
extends Panel

# --------------------------------------
# CONSTANTS
# --------------------------------------
## Fallback volume scale applied when no saved audio preference exists.
const DEFAULT_VOLUME: float = 100.0

## Decibel difference threshold required to commit an engine bus change.
const DB_CHANGE_EPSILON: float = 0.05

# --------------------------------------
# NODE REFERENCES
# --------------------------------------
## Master bus slider.
@onready var master_slider: HSlider = %MasterSlider

## Master bus numerical input.
@onready var master_input: LineEdit = %MasterLine

## SFX bus slider.
@onready var sfx_slider: HSlider = %SFXSlider

## SFX bus numerical input.
@onready var sfx_input: LineEdit = %SFXLine

## Accessibility SFX slider.
@onready var accessibility_sfx_slider: HSlider = %AccessibilitySFXSlider

## Accessibility SFX numerical input.
@onready var accessibility_sfx_input: LineEdit = %AccessibilitySFXLine

## Music bus slider.
@onready var music_slider: HSlider = %MusicSlider

## Music bus numerical input.
@onready var music_input: LineEdit = %MusicLine

## Voice bus slider.
@onready var voice_slider: HSlider = %VoiceSlider

## Voice bus numerical input.
@onready var voice_input: LineEdit = %VoiceLine

## Ambient bus slider.
@onready var ambient_slider: HSlider = %AmbientSlider

## Ambient bus numerical input.
@onready var ambient_input: LineEdit = %AmbientLine

## CheckButton for enabling subtitles.
@onready var enable_subs_toggle: CheckButton = %EnableSubsToggle

## Slider for subtitle font size.
@onready var sub_size_slider: HSlider = %SubSizeSlider

## Numerical input for subtitle font size.
@onready var sub_size_input: LineEdit = %SubSizeLine

## Slider for subtitle background opacity.
@onready var sub_bg_opacity_slider: HSlider = %SubBgOpacitySlider

## Numerical input for subtitle background opacity.
@onready var sub_bg_opacity_input: LineEdit = %SubBgOpacityLine

## CheckButton for enabling closed captions for sound effects.
@onready
var closed_captions_toggle: CheckButton = get_node_or_null("%ClosedCaptionsToggle") as CheckButton

## OptionButton for selecting closed caption filter mode (All Sounds vs Threats Only).
@onready
var caption_filter_option: OptionButton = get_node_or_null("%CaptionFilterOption") as OptionButton

## CheckButton for enabling directional arrows on 3D closed captions.
@onready
var caption_arrows_toggle: CheckButton = get_node_or_null("%CaptionArrowsToggle") as CheckButton

## CheckButton for mono audio channel mixing.
@onready var mono_audio_toggle: CheckButton = %MonoAudioToggle

## OptionButton for selecting output profile.
@onready var output_profile_option: OptionButton = %OutputProfileOption

## CheckButton for muting audio on focus loss.
@onready var mute_on_focus_toggle: CheckButton = %MuteOnFocusToggle


## Initializes audio dropdowns, signal callbacks, and restored volumes in [method _ready].
func _ready() -> void:
	print("UI: Audio Panel initialized.")
	_populate_dropdowns()
	_connect_signals()
	_load_audio_settings()
	_load_subtitle_mirrors()


## Disconnects global [Events] signals when removed from the scene tree.
func _exit_tree() -> void:
	if is_instance_valid(GlobalSettings) and GlobalSettings.has_signal(&"setting_changed"):
		if GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.disconnect(_on_setting_changed)
	if not is_instance_valid(Events):
		return
	if (
		Events.has_signal(&"subtitles_toggled")
		and Events.subtitles_toggled.is_connected(_on_external_subtitles_toggled)
	):
		Events.subtitles_toggled.disconnect(_on_external_subtitles_toggled)
	if (
		Events.has_signal(&"subtitle_size_changed")
		and Events.subtitle_size_changed.is_connected(_on_external_subtitle_size_changed)
	):
		Events.subtitle_size_changed.disconnect(_on_external_subtitle_size_changed)
	if (
		Events.has_signal(&"subtitle_bg_opacity_changed")
		and Events.subtitle_bg_opacity_changed.is_connected(
			_on_external_subtitle_bg_opacity_changed
		)
	):
		Events.subtitle_bg_opacity_changed.disconnect(_on_external_subtitle_bg_opacity_changed)
	if (
		Events.has_signal(&"closed_captions_toggled")
		and Events.closed_captions_toggled.is_connected(_on_external_closed_captions_toggled)
	):
		Events.closed_captions_toggled.disconnect(_on_external_closed_captions_toggled)
	if (
		Events.has_signal(&"closed_caption_filter_changed")
		and Events.closed_caption_filter_changed.is_connected(_on_external_caption_filter_changed)
	):
		Events.closed_caption_filter_changed.disconnect(_on_external_caption_filter_changed)
	if (
		Events.has_signal(&"closed_caption_arrows_toggled")
		and Events.closed_caption_arrows_toggled.is_connected(_on_external_caption_arrows_toggled)
	):
		Events.closed_caption_arrows_toggled.disconnect(_on_external_caption_arrows_toggled)


## Refreshes localized dropdown labels while preserving active selection.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		var prev_idx: int = (
			output_profile_option.selected if is_instance_valid(output_profile_option) else 0
		)
		var prev_filter: int = (
			caption_filter_option.selected if is_instance_valid(caption_filter_option) else 0
		)
		_populate_dropdowns()
		if (
			is_instance_valid(output_profile_option)
			and prev_idx >= 0
			and prev_idx < output_profile_option.get_item_count()
		):
			output_profile_option.select(prev_idx)
		if (
			is_instance_valid(caption_filter_option)
			and prev_filter >= 0
			and prev_filter < caption_filter_option.get_item_count()
		):
			caption_filter_option.select(prev_filter)


## Populates audio output profile choices.
func _populate_dropdowns() -> void:
	print("UI: Populating Audio OptionButtons.")
	if is_instance_valid(output_profile_option):
		output_profile_option.clear()
		output_profile_option.add_item(tr("Stereo / Headphones"))
		output_profile_option.add_item(tr("Surround (5.1)"))
		output_profile_option.add_item(tr("Surround (7.1)"))
	if is_instance_valid(caption_filter_option):
		caption_filter_option.clear()
		caption_filter_option.add_item(tr("All Sounds"))
		caption_filter_option.add_item(tr("Threats Only"))


## Connects all volume, subtitle, and hardware signals.
func _connect_signals() -> void:
	print("UI: Connecting Audio Panel signals.")
	_connect_audio_adjustment(master_slider, master_input, "Master")
	_connect_audio_adjustment(sfx_slider, sfx_input, "SFX")
	_connect_audio_adjustment(
		accessibility_sfx_slider,
		accessibility_sfx_input,
		SettingsSchema.KEY_AUDIO_ACCESSIBILITY_SFX
	)
	_connect_audio_adjustment(music_slider, music_input, "Music")
	_connect_audio_adjustment(voice_slider, voice_input, "Voice")
	_connect_audio_adjustment(ambient_slider, ambient_input, "Ambient")

	if is_instance_valid(mono_audio_toggle):
		mono_audio_toggle.toggled.connect(_on_mono_audio_toggled)
	if is_instance_valid(output_profile_option):
		output_profile_option.item_selected.connect(_on_output_profile_selected)
	if is_instance_valid(mute_on_focus_toggle):
		mute_on_focus_toggle.toggled.connect(_on_mute_focus_toggled)
	if is_instance_valid(GlobalSettings) and GlobalSettings.has_signal(&"setting_changed"):
		if not GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.connect(_on_setting_changed)

	_connect_subtitle_signals()


## Connects mirrored subtitle inputs and preview triggers.
func _connect_subtitle_signals() -> void:
	if is_instance_valid(enable_subs_toggle):
		enable_subs_toggle.toggled.connect(
			func(toggled_on: bool) -> void:
				print("AudioPanel: Subtitles toggled -> ", toggled_on)
				GlobalSettings.save_setting("Accessibility", "subtitles_enabled", toggled_on)
				if is_instance_valid(Events) and Events.has_signal(&"subtitles_toggled"):
					Events.subtitles_toggled.emit(toggled_on)
				if toggled_on:
					_request_preview_subtitle()
		)

	SettingsSliderBinder.bind_slider(
		sub_size_slider,
		sub_size_input,
		"subtitle_size",
		12.0,
		48.0,
		SettingsSliderBinder.CommitMode.LIVE_DRAG_SAVE_GLOBAL,
		"Accessibility",
		true,
		0.0,
		func(val: float) -> void:
			if is_instance_valid(Events) and Events.has_signal(&"subtitle_size_changed"):
				Events.subtitle_size_changed.emit(val)
			_request_preview_subtitle()
	)

	SettingsSliderBinder.bind_slider(
		sub_bg_opacity_slider,
		sub_bg_opacity_input,
		"subtitle_bg_opacity",
		0.0,
		100.0,
		SettingsSliderBinder.CommitMode.LIVE_DRAG_SAVE_GLOBAL,
		"Accessibility",
		true,
		0.0,
		func(val: float) -> void:
			var alpha: float = clampf(val / 100.0, 0.0, 1.0)
			if is_instance_valid(Events) and Events.has_signal(&"subtitle_bg_opacity_changed"):
				Events.subtitle_bg_opacity_changed.emit(alpha)
			_request_preview_subtitle()
	)

	if is_instance_valid(closed_captions_toggle):
		closed_captions_toggle.toggled.connect(_on_closed_captions_toggled)
	if is_instance_valid(caption_filter_option):
		caption_filter_option.item_selected.connect(_on_caption_filter_selected)
	if is_instance_valid(caption_arrows_toggle):
		caption_arrows_toggle.toggled.connect(_on_caption_arrows_toggled)

	if is_instance_valid(Events):
		if (
			Events.has_signal(&"subtitles_toggled")
			and not Events.subtitles_toggled.is_connected(_on_external_subtitles_toggled)
		):
			Events.subtitles_toggled.connect(_on_external_subtitles_toggled)
		if (
			Events.has_signal(&"subtitle_size_changed")
			and not Events.subtitle_size_changed.is_connected(_on_external_subtitle_size_changed)
		):
			Events.subtitle_size_changed.connect(_on_external_subtitle_size_changed)
		if (
			Events.has_signal(&"subtitle_bg_opacity_changed")
			and not Events.subtitle_bg_opacity_changed.is_connected(
				_on_external_subtitle_bg_opacity_changed
			)
		):
			Events.subtitle_bg_opacity_changed.connect(_on_external_subtitle_bg_opacity_changed)
		if (
			Events.has_signal(&"closed_captions_toggled")
			and not Events.closed_captions_toggled.is_connected(
				_on_external_closed_captions_toggled
			)
		):
			Events.closed_captions_toggled.connect(_on_external_closed_captions_toggled)
		if (
			Events.has_signal(&"closed_caption_filter_changed")
			and not Events.closed_caption_filter_changed.is_connected(
				_on_external_caption_filter_changed
			)
		):
			Events.closed_caption_filter_changed.connect(_on_external_caption_filter_changed)
		if (
			Events.has_signal(&"closed_caption_arrows_toggled")
			and not Events.closed_caption_arrows_toggled.is_connected(
				_on_external_caption_arrows_toggled
			)
		):
			Events.closed_caption_arrows_toggled.connect(_on_external_caption_arrows_toggled)


## Synchronizes subtitles toggle state from external [Events] broadcasts.
func _on_external_subtitles_toggled(enabled: bool) -> void:
	if is_instance_valid(enable_subs_toggle) and enable_subs_toggle.button_pressed != enabled:
		enable_subs_toggle.set_pressed_no_signal(enabled)


## Synchronizes subtitle font size slider from external [Events] broadcasts.
func _on_external_subtitle_size_changed(val: float) -> void:
	if is_instance_valid(sub_size_slider) and not is_equal_approx(sub_size_slider.value, val):
		sub_size_slider.set_value_no_signal(val)
		if is_instance_valid(sub_size_input):
			sub_size_input.text = str(int(val))


## Synchronizes subtitle background opacity slider from external [Events] broadcasts.
func _on_external_subtitle_bg_opacity_changed(alpha: float) -> void:
	var perc: float = alpha * 100.0
	if (
		is_instance_valid(sub_bg_opacity_slider)
		and not is_equal_approx(sub_bg_opacity_slider.value, perc)
	):
		sub_bg_opacity_slider.set_value_no_signal(perc)
		if is_instance_valid(sub_bg_opacity_input):
			sub_bg_opacity_input.text = str(int(perc))


## Requests a dialogue text preview on screen.
func _request_preview_subtitle() -> void:
	if is_instance_valid(enable_subs_toggle) and not enable_subs_toggle.button_pressed:
		return
	if is_instance_valid(Events) and Events.has_signal(&"subtitle_preview_requested"):
		Events.subtitle_preview_requested.emit(
			"Narrator", "This is a preview of dialogue text with current settings.", 2.5
		)
	elif is_instance_valid(Events) and Events.has_signal(&"subtitle_requested"):
		Events.subtitle_requested.emit(
			"Narrator", "This is a preview of dialogue text with current settings.", 2.5
		)


## Requests a live closed-caption preview on screen.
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


## Handles toggling closed captions from AudioPanel.
func _on_closed_captions_toggled(toggled_on: bool) -> void:
	var current: bool = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_CLOSED_CAPTIONS_ENABLED,
		SettingsSchema.DEFAULT_CLOSED_CAPTIONS_ENABLED
	)
	if current == toggled_on:
		return
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_CLOSED_CAPTIONS_ENABLED, toggled_on
	)
	if is_instance_valid(Events) and Events.has_signal(&"closed_captions_toggled"):
		Events.closed_captions_toggled.emit(toggled_on)
	if toggled_on:
		_request_preview_closed_caption()


## Handles closed-caption filter selection from AudioPanel.
func _on_caption_filter_selected(index: int) -> void:
	var clamped: int = clampi(index, 0, 1)
	var current: int = GlobalSettings.get_setting_int(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_CLOSED_CAPTION_FILTER,
		SettingsSchema.DEFAULT_CLOSED_CAPTION_FILTER
	)
	if current == clamped:
		return
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_CLOSED_CAPTION_FILTER, clamped
	)
	if is_instance_valid(Events) and Events.has_signal(&"closed_caption_filter_changed"):
		Events.closed_caption_filter_changed.emit(clamped)
	_request_preview_closed_caption()


## Handles toggling closed-caption directional arrows from AudioPanel.
func _on_caption_arrows_toggled(toggled_on: bool) -> void:
	var current: bool = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_CLOSED_CAPTION_ARROWS,
		SettingsSchema.DEFAULT_CLOSED_CAPTION_ARROWS
	)
	if current == toggled_on:
		return
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_CLOSED_CAPTION_ARROWS, toggled_on
	)
	if is_instance_valid(Events) and Events.has_signal(&"closed_caption_arrows_toggled"):
		Events.closed_caption_arrows_toggled.emit(toggled_on)
	_request_preview_closed_caption()


## Synchronizes closed-caption toggle from external [Events] broadcasts.
func _on_external_closed_captions_toggled(enabled: bool) -> void:
	if (
		is_instance_valid(closed_captions_toggle)
		and closed_captions_toggle.button_pressed != enabled
	):
		closed_captions_toggle.set_pressed_no_signal(enabled)


## Synchronizes closed-caption filter dropdown from external [Events] broadcasts.
func _on_external_caption_filter_changed(mode: int) -> void:
	var clamped: int = clampi(mode, 0, 1)
	if is_instance_valid(caption_filter_option) and caption_filter_option.selected != clamped:
		caption_filter_option.select(clamped)


## Synchronizes closed-caption directional arrows toggle from external [Events] broadcasts.
func _on_external_caption_arrows_toggled(enabled: bool) -> void:
	if is_instance_valid(caption_arrows_toggle) and caption_arrows_toggle.button_pressed != enabled:
		caption_arrows_toggle.set_pressed_no_signal(enabled)


## Restores subtitle states from [GlobalSettings].
func _load_subtitle_mirrors() -> void:
	if is_instance_valid(enable_subs_toggle):
		var en: bool = GlobalSettings.get_setting_bool("Accessibility", "subtitles_enabled", true)
		enable_subs_toggle.set_pressed_no_signal(en)

	SettingsSliderBinder.load_slider(
		sub_size_slider, sub_size_input, "subtitle_size", 24.0, "Accessibility", true
	)
	SettingsSliderBinder.load_slider(
		sub_bg_opacity_slider,
		sub_bg_opacity_input,
		"subtitle_bg_opacity",
		50.0,
		"Accessibility",
		true
	)

	if is_instance_valid(closed_captions_toggle):
		var cc_en: bool = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_CLOSED_CAPTIONS_ENABLED,
			SettingsSchema.DEFAULT_CLOSED_CAPTIONS_ENABLED
		)
		closed_captions_toggle.set_pressed_no_signal(cc_en)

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


## Binds slider and LineEdit pairs for volume adjustments.
func _connect_audio_adjustment(slider: HSlider, input_box: LineEdit, bus_name: String) -> void:
	if not is_instance_valid(slider) or not is_instance_valid(input_box):
		return
	slider.value_changed.connect(_on_volume_changed.bind(input_box, bus_name))
	slider.drag_ended.connect(_on_volume_drag_ended.bind(bus_name, slider))
	input_box.text_submitted.connect(_on_volume_input_submitted.bind(bus_name, slider))
	input_box.focus_entered.connect(_on_volume_focus_entered.bind(input_box))
	input_box.focus_exited.connect(_on_volume_focus_exited.bind(input_box, slider, bus_name))


## Loads persisted audio volumes from storage.
func _load_audio_settings() -> void:
	print("UI: Loading audio data from GlobalSettings.")
	_apply_and_set(SettingsSchema.KEY_AUDIO_MASTER, master_slider, master_input)
	_apply_and_set(SettingsSchema.KEY_AUDIO_SFX, sfx_slider, sfx_input)
	_apply_and_set(
		SettingsSchema.KEY_AUDIO_ACCESSIBILITY_SFX,
		accessibility_sfx_slider,
		accessibility_sfx_input
	)
	_apply_and_set(SettingsSchema.KEY_AUDIO_MUSIC, music_slider, music_input)
	_apply_and_set(SettingsSchema.KEY_AUDIO_VOICE, voice_slider, voice_input)
	_apply_and_set(SettingsSchema.KEY_AUDIO_AMBIENT, ambient_slider, ambient_input)

	if is_instance_valid(mono_audio_toggle):
		var is_mono: bool = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_AUDIO,
			SettingsSchema.KEY_MONO_AUDIO,
			SettingsSchema.DEFAULT_MONO_AUDIO
		)
		mono_audio_toggle.set_pressed_no_signal(is_mono)
		_apply_mono_audio(is_mono)

	if is_instance_valid(output_profile_option):
		var p_idx: int = GlobalSettings.get_setting_int(
			SettingsSchema.SECTION_AUDIO,
			SettingsSchema.KEY_OUTPUT_PROFILE,
			SettingsSchema.DEFAULT_OUTPUT_PROFILE
		)
		output_profile_option.selected = p_idx
		_apply_output_profile(p_idx)

	if is_instance_valid(mute_on_focus_toggle):
		var m_foc: bool = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_AUDIO,
			SettingsSchema.KEY_MUTE_ON_FOCUS,
			SettingsSchema.DEFAULT_MUTE_ON_FOCUS
		)
		mute_on_focus_toggle.set_pressed_no_signal(m_foc)
		_apply_mute_on_focus(m_foc)


## Retrieves stored bus level and updates controls.
func _apply_and_set(bus_name: String, slider: HSlider, input_box: LineEdit) -> void:
	var vol: float = GlobalSettings.get_setting_float(
		SettingsSchema.SECTION_AUDIO, bus_name, DEFAULT_VOLUME
	)
	if is_instance_valid(slider):
		slider.set_value_no_signal(vol)
	if is_instance_valid(input_box):
		input_box.text = str(int(vol))
	_set_bus_volume(bus_name, vol)


## Updates input text when slider value modifies.
func _on_volume_changed(value: float, input_node: LineEdit, bus_name: String) -> void:
	if is_instance_valid(input_node) and not input_node.has_focus():
		var formatted: String = str(int(value))
		if input_node.text != formatted:
			input_node.text = formatted
	_set_bus_volume(bus_name, value)


## Flushes volume to config when slider drag ends.
func _on_volume_drag_ended(value_changed: bool, bus_name: String, slider: HSlider) -> void:
	if value_changed and is_instance_valid(slider):
		print("Audio: Drag ended for ", bus_name, " -> ", slider.value)
		GlobalSettings.save_setting(section_name(bus_name), bus_name, slider.value)


## Helper returning config section name for audio bus setting.
func section_name(_bus: String) -> String:
	return SettingsSchema.SECTION_AUDIO


## Converts linear volume into decibels for the target bus.
func _set_bus_volume(bus_name: String, slider_value: float) -> void:
	SettingsBootApplier.apply_bus_volume(bus_name, slider_value, DB_CHANGE_EPSILON)


## Handles manual numeric text submission for volume.
func _on_volume_input_submitted(new_text: String, bus_name: String, slider_node: HSlider) -> void:
	if not is_instance_valid(slider_node):
		return
	var new_val: float = clampf(new_text.to_float(), 0.0, 100.0)
	print("Audio: Manual input for ", bus_name, " -> ", new_val)
	if not is_equal_approx(slider_node.value, new_val):
		GlobalSettings.save_setting(SettingsSchema.SECTION_AUDIO, bus_name, new_val)
		slider_node.value = new_val
	slider_node.release_focus()


## Clears LineEdit text on focus.
func _on_volume_focus_entered(input_node: LineEdit) -> void:
	if is_instance_valid(input_node):
		input_node.text = ""


## Commits volume on input defocus.
func _on_volume_focus_exited(input_node: LineEdit, slider_node: HSlider, bus_name: String) -> void:
	if not is_instance_valid(input_node) or not is_instance_valid(slider_node):
		return
	var cur: String = input_node.text.strip_edges()
	if cur.is_empty() or is_equal_approx(cur.to_float(), slider_node.value):
		input_node.text = str(int(slider_node.value))
	else:
		_on_volume_input_submitted(cur, bus_name, slider_node)


## Handles mono audio toggle switches.
func _on_mono_audio_toggled(button_pressed: bool) -> void:
	print("Audio: Mono audio toggled -> ", button_pressed)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_AUDIO, SettingsSchema.KEY_MONO_AUDIO, button_pressed
	)
	_apply_mono_audio(button_pressed)


## Configures stereo enhancement plugin on Master bus.
func _apply_mono_audio(is_mono: bool) -> void:
	SettingsBootApplier.apply_mono_audio(is_mono)


## Handles speaker output profile selection.
func _on_output_profile_selected(index: int) -> void:
	print("Audio: Profile selected -> ", index)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_AUDIO, SettingsSchema.KEY_OUTPUT_PROFILE, index
	)
	_apply_output_profile(index)


## Configures engine spatial profile via [SettingsBootApplier].
func _apply_output_profile(index: int) -> void:
	var strength: float = SettingsBootApplier.apply_output_profile(index)
	print("Engine: Set 3D panning strength for profile ", index, " -> ", strength)


## Handles mute on focus loss toggle.
func _on_mute_focus_toggled(button_pressed: bool) -> void:
	print("Audio: Mute on focus loss -> ", button_pressed)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_AUDIO, SettingsSchema.KEY_MUTE_ON_FOCUS, button_pressed
	)
	_apply_mute_on_focus(button_pressed)


## Applies focus-loss mute preference immediately when window focus is currently lost.
func _apply_mute_on_focus(mute_enabled: bool) -> void:
	if not is_instance_valid(GlobalSettings):
		return
	if not mute_enabled:
		GlobalSettings.notification(NOTIFICATION_APPLICATION_FOCUS_IN)


## Synchronizes mirrored audio toggles when changed from another panel or console.
func _on_setting_changed(section: String, key: String, value: Variant) -> void:
	if section == SettingsSchema.SECTION_AUDIO:
		if key == SettingsSchema.KEY_MONO_AUDIO and value is bool:
			var is_mono: bool = value as bool
			if is_instance_valid(mono_audio_toggle) and mono_audio_toggle.button_pressed != is_mono:
				mono_audio_toggle.set_pressed_no_signal(is_mono)
			_apply_mono_audio(is_mono)
		elif key == SettingsSchema.KEY_MUTE_ON_FOCUS and value is bool:
			var mute_val: bool = value as bool
			if (
				is_instance_valid(mute_on_focus_toggle)
				and mute_on_focus_toggle.button_pressed != mute_val
			):
				mute_on_focus_toggle.set_pressed_no_signal(mute_val)
	elif section == SettingsSchema.SECTION_ACCESSIBILITY:
		if key == SettingsSchema.KEY_CLOSED_CAPTIONS_ENABLED and value is bool:
			_on_external_closed_captions_toggled(value as bool)
		elif key == SettingsSchema.KEY_CLOSED_CAPTION_FILTER and value is int:
			_on_external_caption_filter_changed(value as int)
		elif key == SettingsSchema.KEY_CLOSED_CAPTION_ARROWS and value is bool:
			_on_external_caption_arrows_toggled(value as bool)
