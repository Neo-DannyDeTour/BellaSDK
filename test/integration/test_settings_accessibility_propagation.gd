## Cross-system integration tests for settings-to-accessibility propagation across autoloads.
class_name TestSettingsAccessibilityPropagation
extends GutTest

## Snapshot of active locale before each test.
var _orig_locale: String = "en"
## Snapshot of Master bus volume (dB) before each test.
var _orig_master_db: float = 0.0
## Snapshot of Master bus mute flag before each test.
var _orig_master_mute: bool = false
## Snapshot of VisualSafetyManager photosensitivity state before each test.
var _orig_photosensitivity: bool = false


## Captures baseline engine and autoload state before each test.
func before_each() -> void:
	_orig_locale = TranslationServer.get_locale()
	var master_idx: int = AudioServer.get_bus_index(SettingsSchema.KEY_AUDIO_MASTER)
	if master_idx >= 0:
		_orig_master_db = AudioServer.get_bus_volume_db(master_idx)
		_orig_master_mute = AudioServer.is_bus_mute(master_idx)
	if is_instance_valid(VisualSafetyManager):
		_orig_photosensitivity = VisualSafetyManager.is_photosensitivity_active()


## Restores baseline locale, audio, safety flags, and clears signal watchers.
func after_each() -> void:
	clear_signal_watcher()
	TranslationServer.set_locale(_orig_locale)
	var master_idx: int = AudioServer.get_bus_index(SettingsSchema.KEY_AUDIO_MASTER)
	if master_idx >= 0:
		AudioServer.set_bus_volume_db(master_idx, _orig_master_db)
		AudioServer.set_bus_mute(master_idx, _orig_master_mute)
	if is_instance_valid(VisualSafetyManager):
		Events.photosensitivity_mode_toggled.emit(_orig_photosensitivity)
	Events.high_contrast_toggled.emit(false)
	Events.colorblind_mode_changed.emit(0)
	Events.vision_assist_toggled.emit(false)
	Events.font_scale_changed.emit(1.0)


## Verifies SettingsBootApplier propagates accessibility toggles through Events to consumers.
func test_boot_applier_propagates_accessibility_signals_to_events_and_safety() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value(SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_HIGH_CONTRAST_UI, true)
	cfg.set_value(SettingsSchema.SECTION_SETTINGS, SettingsSchema.KEY_COLORBLIND_MODE, 2)
	cfg.set_value(SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_PHOTOSENSITIVITY, true)
	cfg.set_value(
		SettingsSchema.SECTION_VISION_ASSIST, SettingsSchema.KEY_VISION_ASSIST_ENABLED, true
	)
	cfg.set_value(SettingsSchema.SECTION_SETTINGS, SettingsSchema.KEY_FONT_SCALE, 1.25)

	watch_signals(Events)
	SettingsBootApplier.apply_accessibility_settings(cfg, Events)

	assert_signal_emitted_with_parameters(Events, "high_contrast_toggled", [true])
	assert_signal_emitted_with_parameters(Events, "colorblind_mode_changed", [2])
	assert_signal_emitted_with_parameters(Events, "photosensitivity_mode_toggled", [true])
	assert_signal_emitted_with_parameters(Events, "vision_assist_toggled", [true])
	assert_signal_emitted_with_parameters(Events, "font_scale_changed", [1.25])

	if is_instance_valid(VisualSafetyManager):
		assert_true(
			VisualSafetyManager.is_photosensitivity_active(),
			"VisualSafetyManager must reflect photosensitivity_mode_toggled(true).",
		)
		assert_false(
			VisualSafetyManager.is_strobe_allowed(),
			"Strobe effects must be disallowed while photosensitivity mode is active.",
		)


## Verifies SettingsBootApplier propagates locale and audio bus volume/mute to engine servers.
func test_boot_applier_propagates_locale_and_audio_settings() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value(SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_LANGUAGE, 1)
	var applied_locale: String = SettingsBootApplier.apply_locale(cfg)
	assert_eq(applied_locale, "es")
	assert_eq(TranslationServer.get_locale(), "es")

	var master_idx: int = AudioServer.get_bus_index(SettingsSchema.KEY_AUDIO_MASTER)
	assert_gte(master_idx, 0, "Master audio bus must exist.")

	SettingsBootApplier.apply_bus_volume(SettingsSchema.KEY_AUDIO_MASTER, 0.0)
	assert_true(AudioServer.is_bus_mute(master_idx), "0% slider must mute Master bus.")

	SettingsBootApplier.apply_bus_volume(SettingsSchema.KEY_AUDIO_MASTER, 50.0)
	assert_false(AudioServer.is_bus_mute(master_idx), "50% slider must unmute Master bus.")
	assert_almost_eq(
		AudioServer.get_bus_volume_db(master_idx),
		linear_to_db(0.5),
		0.1,
		"50% slider must set Master bus dB to linear_to_db(0.5).",
	)
