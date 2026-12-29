## Stateless boot and runtime applier for audio, locale, and Vision Assist settings.
class_name SettingsBootApplier
extends RefCounted

## Decibel difference threshold required to commit an engine bus volume change.
const DB_CHANGE_EPSILON: float = 0.05

## Volume slider percentage at or below which a bus is muted.
const MUTE_SLIDER_THRESHOLD: float = 0.1

## Project setting path controlling 3D audio spatialization panning strength.
const PROJECT_SETTING_3D_PANNING: String = "audio/general/3d_panning_strength"

## Spatialization panning strength presets indexed by [constant SettingsSchema.KEY_OUTPUT_PROFILE].
## 0 = Stereo / Headphones, 1 = Surround (5.1), 2 = Surround (7.1).
const OUTPUT_PROFILE_PANNING_STRENGTHS: Array[float] = [0.5, 0.75, 1.0]

## Preloaded event bus script type for compile-time signal validation.
const EVENTS_SCRIPT = preload("res://core/events.gd")


## Restores the saved localization language from [param config] via [TranslationServer].
static func apply_locale(config: ConfigFile) -> String:
	var raw_val: Variant = _get_config_value(
		config,
		SettingsSchema.SECTION_GAMEPLAY,
		SettingsSchema.KEY_LANGUAGE,
		SettingsSchema.DEFAULT_LANGUAGE
	)
	return apply_locale_value(raw_val)


## Applies a locale index or locale string via [TranslationServer] and returns the active locale.
static func apply_locale_value(locale_value: Variant) -> String:
	var target_locale: String = SettingsSchema.resolve_locale(SettingsSchema.DEFAULT_LANGUAGE)
	if locale_value is int:
		var locale_idx: int = locale_value
		target_locale = SettingsSchema.resolve_locale(locale_idx)
	elif locale_value is float:
		var locale_float: float = locale_value
		target_locale = SettingsSchema.resolve_locale(int(locale_float))
	elif locale_value is String:
		var locale_str: String = locale_value
		if SettingsSchema.SUPPORTED_LOCALES.has(locale_str):
			target_locale = locale_str

	TranslationServer.set_locale(target_locale)
	return target_locale


## Applies linear percentage [param slider_value] (0..100) to [param bus_name] in [AudioServer].
static func apply_bus_volume(
	bus_name: String, slider_value: float, db_epsilon: float = DB_CHANGE_EPSILON
) -> void:
	var bus_idx: int = AudioServer.get_bus_index(bus_name)
	if bus_idx < 0:
		return

	var clamped_slider: float = clampf(slider_value, 0.0, 100.0)
	var norm: float = clamped_slider / 100.0
	var target_db: float = linear_to_db(maxf(norm, 0.0001))
	var current_db: float = AudioServer.get_bus_volume_db(bus_idx)
	var is_muted: bool = clamped_slider <= MUTE_SLIDER_THRESHOLD
	var current_muted: bool = AudioServer.is_bus_mute(bus_idx)

	if current_muted != is_muted:
		AudioServer.set_bus_mute(bus_idx, is_muted)
	if absf(current_db - target_db) >= db_epsilon:
		AudioServer.set_bus_volume_db(bus_idx, target_db)


## Restores all canonical audio bus volumes from [param config].
static func apply_audio_volumes(config: ConfigFile) -> void:
	for bus_name: String in SettingsSchema.AUDIO_BUSES:
		var vol: float = _get_config_float(
			config, SettingsSchema.SECTION_AUDIO, bus_name, SettingsSchema.DEFAULT_AUDIO_VOLUME
		)
		apply_bus_volume(bus_name, vol)


## Enables or disables [AudioEffectStereoEnhance] on the Master bus for mono downmixing.
static func apply_mono_audio(is_mono: bool) -> bool:
	var master_idx: int = AudioServer.get_bus_index(SettingsSchema.KEY_AUDIO_MASTER)
	if master_idx < 0:
		return false

	var effect_count: int = AudioServer.get_bus_effect_count(master_idx)
	for i: int in range(effect_count):
		var eff: AudioEffect = AudioServer.get_bus_effect(master_idx, i)
		if eff is AudioEffectStereoEnhance:
			AudioServer.set_bus_effect_enabled(master_idx, i, is_mono)
			return true
	return false


## Applies the selected speaker output profile via Godot's 3D audio panning strength setting.
static func apply_output_profile(profile_index: int) -> float:
	var clamped_idx: int = clampi(profile_index, 0, OUTPUT_PROFILE_PANNING_STRENGTHS.size() - 1)
	var panning_strength: float = OUTPUT_PROFILE_PANNING_STRENGTHS[clamped_idx]
	ProjectSettings.set_setting(PROJECT_SETTING_3D_PANNING, panning_strength)
	return panning_strength


## Restores audio bus volumes, mono downmix, and speaker output profile from [param config].
static func apply_audio_settings(config: ConfigFile) -> void:
	apply_audio_volumes(config)
	var is_mono: bool = _get_config_bool(
		config,
		SettingsSchema.SECTION_AUDIO,
		SettingsSchema.KEY_MONO_AUDIO,
		SettingsSchema.DEFAULT_MONO_AUDIO
	)
	apply_mono_audio(is_mono)
	var profile_idx: int = _get_config_int(
		config,
		SettingsSchema.SECTION_AUDIO,
		SettingsSchema.KEY_OUTPUT_PROFILE,
		SettingsSchema.DEFAULT_OUTPUT_PROFILE
	)
	apply_output_profile(profile_idx)


## Restores the saved high-contrast UI toggle from [param config] through [param events_bus].
static func apply_high_contrast(config: ConfigFile, events_bus: EVENTS_SCRIPT) -> bool:
	var enabled: bool = _get_config_bool(
		config,
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_HIGH_CONTRAST_UI,
		SettingsSchema.DEFAULT_HIGH_CONTRAST_UI
	)
	if is_instance_valid(events_bus):
		events_bus.high_contrast_toggled.emit(enabled)
	return enabled


## Restores Vision Assist colors, mode, and active state through [param events_bus].
static func apply_vision_assist(config: ConfigFile, events_bus: EVENTS_SCRIPT) -> void:
	if not is_instance_valid(events_bus):
		return

	for group_name: String in SettingsSchema.VISION_GROUP_DEFAULT_COLORS.keys():
		var default_idx: int = SettingsSchema.VISION_GROUP_DEFAULT_COLORS[group_name]
		var color_idx: int = _get_config_int(
			config,
			SettingsSchema.SECTION_VISION_ASSIST,
			SettingsSchema.get_vision_color_key(group_name),
			default_idx
		)
		var color_name: String = SettingsSchema.resolve_vision_color(color_idx)
		events_bus.vision_assist_color_changed.emit(group_name, color_name)

	var mode_idx: int = _get_config_int(
		config,
		SettingsSchema.SECTION_VISION_ASSIST,
		SettingsSchema.KEY_VISION_ASSIST_MODE,
		SettingsSchema.DEFAULT_VISION_ASSIST_MODE
	)
	var mode_key: String = SettingsSchema.resolve_vision_mode(mode_idx)
	events_bus.vision_assist_mode_changed.emit(mode_key)

	var enabled: bool = _get_config_bool(
		config,
		SettingsSchema.SECTION_VISION_ASSIST,
		SettingsSchema.KEY_VISION_ASSIST_ENABLED,
		SettingsSchema.DEFAULT_VISION_ASSIST_ENABLED
	)
	events_bus.vision_assist_toggled.emit(enabled)


## Restores all eight subtitle settings from [param config] through [param events_bus].
static func apply_subtitles(config: ConfigFile, events_bus: EVENTS_SCRIPT) -> void:
	if not is_instance_valid(events_bus):
		return

	var enabled: bool = _get_config_bool(
		config,
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_SUBTITLES_ENABLED,
		SettingsSchema.DEFAULT_SUBTITLES_ENABLED
	)
	events_bus.subtitles_toggled.emit(enabled)

	var sub_size: float = _get_config_float(
		config,
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_SUBTITLE_SIZE,
		SettingsSchema.DEFAULT_SUBTITLE_SIZE
	)
	events_bus.subtitle_size_changed.emit(sub_size)

	var bg_opacity_pct: float = _get_config_float(
		config,
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_SUBTITLE_BG_OPACITY,
		SettingsSchema.DEFAULT_SUBTITLE_BG_OPACITY
	)
	var normalized_alpha: float = clampf(bg_opacity_pct / 100.0, 0.0, 1.0)
	events_bus.subtitle_bg_opacity_changed.emit(normalized_alpha)

	var text_idx: int = _get_config_int(
		config,
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_SUBTITLE_TEXT_COLOR,
		SettingsSchema.DEFAULT_SUBTITLE_TEXT_COLOR
	)
	var text_color: String = SettingsSchema.resolve_subtitle_color(
		text_idx, SettingsSchema.DEFAULT_SUBTITLE_TEXT_COLOR
	)
	events_bus.subtitle_text_color_changed.emit(text_color)

	var bg_idx: int = _get_config_int(
		config,
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_SUBTITLE_BG_COLOR,
		SettingsSchema.DEFAULT_SUBTITLE_BG_COLOR
	)
	var bg_color: String = SettingsSchema.resolve_subtitle_color(
		bg_idx, SettingsSchema.DEFAULT_SUBTITLE_BG_COLOR
	)
	events_bus.subtitle_bg_color_changed.emit(bg_color)

	var spk_idx: int = _get_config_int(
		config,
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_SUBTITLE_SPEAKER_COLOR,
		SettingsSchema.DEFAULT_SUBTITLE_SPEAKER_COLOR
	)
	var spk_color: String = SettingsSchema.resolve_subtitle_color(
		spk_idx, SettingsSchema.DEFAULT_SUBTITLE_SPEAKER_COLOR
	)
	events_bus.subtitle_speaker_color_changed.emit(spk_color)

	var show_names: bool = _get_config_bool(
		config,
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_SUBTITLE_SHOW_NAMES,
		SettingsSchema.DEFAULT_SUBTITLE_SHOW_NAMES
	)
	events_bus.subtitle_show_names_toggled.emit(show_names)

	var sub_colors: bool = _get_config_bool(
		config,
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_SUBTITLE_COLORS,
		SettingsSchema.DEFAULT_SUBTITLE_COLORS
	)
	events_bus.subtitle_colors_toggled.emit(sub_colors)


## Restores all three closed caption settings from [param config] through [param events_bus].
static func apply_closed_captions(config: ConfigFile, events_bus: EVENTS_SCRIPT) -> void:
	if not is_instance_valid(events_bus):
		return

	var cc_enabled: bool = _get_config_bool(
		config,
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_CLOSED_CAPTIONS_ENABLED,
		SettingsSchema.DEFAULT_CLOSED_CAPTIONS_ENABLED
	)
	events_bus.closed_captions_toggled.emit(cc_enabled)

	var cc_filter: int = _get_config_int(
		config,
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_CLOSED_CAPTION_FILTER,
		SettingsSchema.DEFAULT_CLOSED_CAPTION_FILTER
	)
	events_bus.closed_caption_filter_changed.emit(clampi(cc_filter, 0, 1))

	var cc_arrows: bool = _get_config_bool(
		config,
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_CLOSED_CAPTION_ARROWS,
		SettingsSchema.DEFAULT_CLOSED_CAPTION_ARROWS
	)
	events_bus.closed_caption_arrows_toggled.emit(cc_arrows)


## Restores the saved Text-to-Speech toggle from [param config] through [param events_bus].
static func apply_tts(config: ConfigFile, events_bus: EVENTS_SCRIPT) -> bool:
	var enabled: bool = _get_config_bool(
		config,
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_TTS_ENABLED,
		SettingsSchema.DEFAULT_TTS_ENABLED
	)
	if is_instance_valid(events_bus):
		events_bus.tts_state_changed.emit(enabled)
	return enabled


## Restores all nine outline highlight settings from [param config] through [param events_bus].
static func apply_outlines(config: ConfigFile, events_bus: EVENTS_SCRIPT) -> void:
	if not is_instance_valid(events_bus):
		return

	var mode: int = _get_config_int(
		config,
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_OUTLINE_MODE,
		SettingsSchema.DEFAULT_OUTLINE_MODE
	)
	events_bus.outline_mode_changed.emit(mode)

	var first_sight: bool = _get_config_bool(
		config,
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_OUTLINE_FIRST_SIGHT,
		SettingsSchema.DEFAULT_OUTLINE_FIRST_SIGHT
	)
	events_bus.outline_first_sight_toggled.emit(first_sight)

	var periodic: bool = _get_config_bool(
		config,
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_OUTLINE_PERIODIC,
		SettingsSchema.DEFAULT_OUTLINE_PERIODIC
	)
	events_bus.outline_periodic_toggled.emit(periodic)

	var color_idx: int = _get_config_int(
		config,
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_OUTLINE_COLOR_INDEX,
		SettingsSchema.DEFAULT_OUTLINE_COLOR_INDEX
	)
	var outline_color: Color = SettingsSchema.resolve_outline_color(color_idx)
	events_bus.outline_color_changed.emit(outline_color)

	var blink_speed: float = _get_config_float(
		config,
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_OUTLINE_BLINK_SPEED,
		SettingsSchema.DEFAULT_OUTLINE_BLINK_SPEED
	)
	events_bus.outline_blink_speed_changed.emit(blink_speed)

	var min_intensity: float = _get_config_float(
		config,
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_OUTLINE_MIN_INTENSITY,
		SettingsSchema.DEFAULT_OUTLINE_MIN_INTENSITY
	)
	events_bus.outline_min_intensity_changed.emit(min_intensity)

	var max_intensity: float = _get_config_float(
		config,
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_OUTLINE_MAX_INTENSITY,
		SettingsSchema.DEFAULT_OUTLINE_MAX_INTENSITY
	)
	events_bus.outline_max_intensity_changed.emit(max_intensity)

	var interval: float = _get_config_float(
		config,
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_OUTLINE_INTERVAL,
		SettingsSchema.DEFAULT_OUTLINE_INTERVAL
	)
	events_bus.outline_interval_changed.emit(interval)

	var duration: float = _get_config_float(
		config,
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_OUTLINE_DURATION,
		SettingsSchema.DEFAULT_OUTLINE_DURATION
	)
	events_bus.outline_duration_changed.emit(duration)


## Applies all accessibility runtime settings from [param config] and broadcasts signals
## through [param events_bus].
static func apply_accessibility_settings(
	config: ConfigFile,
	events_bus: EVENTS_SCRIPT,
	font_ids: Array[String] = [],
	screen_filter_ids: Array[String] = []
) -> void:
	var is_mono: bool = _get_config_bool(
		config,
		SettingsSchema.SECTION_AUDIO,
		SettingsSchema.KEY_MONO_AUDIO,
		SettingsSchema.DEFAULT_MONO_AUDIO
	)
	apply_mono_audio(is_mono)

	if not is_instance_valid(events_bus):
		return

	var font_idx: int = _get_config_int(
		config,
		SettingsSchema.SECTION_SETTINGS,
		SettingsSchema.KEY_FONT_MODE,
		SettingsSchema.DEFAULT_FONT_MODE
	)
	if font_idx >= 0 and font_idx < font_ids.size():
		events_bus.font_changed.emit(font_ids[font_idx])
	elif font_ids.is_empty() and font_idx == SettingsSchema.DEFAULT_FONT_MODE:
		events_bus.font_changed.emit("kramola")

	var font_scale: float = _get_config_float(
		config,
		SettingsSchema.SECTION_SETTINGS,
		SettingsSchema.KEY_FONT_SCALE,
		SettingsSchema.DEFAULT_FONT_SCALE
	)
	events_bus.font_scale_changed.emit(font_scale)

	var colorblind_mode: int = _get_config_int(
		config,
		SettingsSchema.SECTION_SETTINGS,
		SettingsSchema.KEY_COLORBLIND_MODE,
		SettingsSchema.DEFAULT_COLORBLIND_MODE
	)
	events_bus.colorblind_mode_changed.emit(colorblind_mode)

	apply_high_contrast(config, events_bus)

	var photosensitivity: bool = _get_config_bool(
		config,
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_PHOTOSENSITIVITY,
		SettingsSchema.DEFAULT_PHOTOSENSITIVITY
	)
	events_bus.photosensitivity_mode_toggled.emit(photosensitivity)

	var reduce_motion: bool = _get_config_bool(
		config,
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_REDUCE_MOTION,
		SettingsSchema.DEFAULT_REDUCE_MOTION
	)
	events_bus.reduce_motion_toggled.emit(reduce_motion)

	var filter_idx: int = _get_config_int(
		config,
		SettingsSchema.SECTION_SETTINGS,
		SettingsSchema.KEY_SCREEN_FILTER,
		SettingsSchema.DEFAULT_SCREEN_FILTER
	)
	if filter_idx >= 0 and filter_idx < screen_filter_ids.size():
		events_bus.screen_filter_changed.emit(screen_filter_ids[filter_idx])
	elif screen_filter_ids.is_empty() and filter_idx == SettingsSchema.DEFAULT_SCREEN_FILTER:
		events_bus.screen_filter_changed.emit("off")

	var film_grain: float = _get_config_float(
		config,
		SettingsSchema.SECTION_SETTINGS,
		SettingsSchema.KEY_FILM_GRAIN_INTENSITY,
		SettingsSchema.DEFAULT_FILM_GRAIN_INTENSITY
	)
	events_bus.film_grain_changed.emit(film_grain)

	apply_vision_assist(config, events_bus)
	apply_outlines(config, events_bus)
	apply_subtitles(config, events_bus)
	apply_closed_captions(config, events_bus)
	apply_tts(config, events_bus)

	var inf_swim: bool = _get_config_bool(
		config,
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_INFINITE_SWIM,
		SettingsSchema.DEFAULT_INFINITE_SWIM
	)
	events_bus.infinite_swim_toggled.emit(inf_swim)

	var inf_ammo: bool = _get_config_bool(
		config,
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_INFINITE_AMMO,
		SettingsSchema.DEFAULT_INFINITE_AMMO
	)
	events_bus.infinite_ammo_toggled.emit(inf_ammo)

	var assist_mode: int = _get_config_int(
		config,
		SettingsSchema.SECTION_GAMEPLAY,
		SettingsSchema.KEY_AIM_ASSIST_MODE,
		SettingsSchema.DEFAULT_AIM_ASSIST_MODE
	)
	events_bus.aim_assist_mode_changed.emit(assist_mode)

	var assist_amount: float = _get_config_float(
		config,
		SettingsSchema.SECTION_GAMEPLAY,
		SettingsSchema.KEY_AIM_ASSIST_AMOUNT,
		SettingsSchema.DEFAULT_AIM_ASSIST_AMOUNT
	)
	events_bus.aim_assist_amount_changed.emit(assist_amount)


## Reads a raw setting from [param config] with fallback when missing or null.
static func _get_config_value(
	config: ConfigFile, section: String, key: String, default_value: Variant
) -> Variant:
	if config == null or not config.has_section_key(section, key):
		return default_value
	return config.get_value(section, key, default_value)


## Reads a typed boolean from [param config] with fallback.
static func _get_config_bool(
	config: ConfigFile, section: String, key: String, default_value: bool
) -> bool:
	var val: Variant = _get_config_value(config, section, key, default_value)
	if val is bool:
		return val
	return default_value


## Reads a typed integer from [param config] with fallback.
static func _get_config_int(
	config: ConfigFile, section: String, key: String, default_value: int
) -> int:
	var val: Variant = _get_config_value(config, section, key, default_value)
	if val is int:
		return val
	if val is float:
		var float_val: float = val
		return int(float_val)
	return default_value


## Reads a typed float from [param config] with fallback.
static func _get_config_float(
	config: ConfigFile, section: String, key: String, default_value: float
) -> float:
	var val: Variant = _get_config_value(config, section, key, default_value)
	if val is float:
		return val
	if val is int:
		var int_val: int = val
		return float(int_val)
	return default_value
