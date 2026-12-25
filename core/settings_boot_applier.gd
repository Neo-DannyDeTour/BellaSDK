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


## Restores High Contrast UI and overlay state through [param events_bus].
static func apply_high_contrast(config: ConfigFile, events_bus: Node) -> bool:
	var enabled: bool = _get_config_bool(
		config,
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_HIGH_CONTRAST_UI,
		SettingsSchema.DEFAULT_HIGH_CONTRAST_UI
	)
	if is_instance_valid(events_bus) and events_bus.has_signal(&"high_contrast_toggled"):
		events_bus.emit_signal(&"high_contrast_toggled", enabled)
	return enabled


## Restores Vision Assist colors, mode, and active state through [param events_bus].
static func apply_vision_assist(config: ConfigFile, events_bus: Node) -> void:
	if not is_instance_valid(events_bus):
		return

	if events_bus.has_signal(&"vision_assist_color_changed"):
		for group_name: String in SettingsSchema.VISION_GROUP_DEFAULT_COLORS.keys():
			var default_idx: int = SettingsSchema.VISION_GROUP_DEFAULT_COLORS[group_name]
			var color_idx: int = _get_config_int(
				config,
				SettingsSchema.SECTION_VISION_ASSIST,
				SettingsSchema.get_vision_color_key(group_name),
				default_idx
			)
			var color_name: String = SettingsSchema.resolve_vision_color(color_idx)
			events_bus.emit_signal(&"vision_assist_color_changed", group_name, color_name)

	if events_bus.has_signal(&"vision_assist_mode_changed"):
		var mode_idx: int = _get_config_int(
			config,
			SettingsSchema.SECTION_VISION_ASSIST,
			SettingsSchema.KEY_VISION_ASSIST_MODE,
			SettingsSchema.DEFAULT_VISION_ASSIST_MODE
		)
		var mode_key: String = SettingsSchema.resolve_vision_mode(mode_idx)
		events_bus.emit_signal(&"vision_assist_mode_changed", mode_key)

	if events_bus.has_signal(&"vision_assist_toggled"):
		var enabled: bool = _get_config_bool(
			config,
			SettingsSchema.SECTION_VISION_ASSIST,
			SettingsSchema.KEY_VISION_ASSIST_ENABLED,
			SettingsSchema.DEFAULT_VISION_ASSIST_ENABLED
		)
		events_bus.emit_signal(&"vision_assist_toggled", enabled)


## Restores the saved high-contrast UI toggle from [param config] through [param events_bus].
static func apply_high_contrast(config: ConfigFile, events_bus: Node) -> void:
	if not is_instance_valid(events_bus):
		return

	if events_bus.has_signal(&"high_contrast_toggled"):
		var enabled: bool = _get_config_bool(
			config,
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_HIGH_CONTRAST_UI,
			SettingsSchema.DEFAULT_HIGH_CONTRAST_UI
		)
		events_bus.emit_signal(&"high_contrast_toggled", enabled)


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
