class_name TestGlobalSettings
extends GutTest
## Unit tests verifying [GlobalSettings], [SettingsSchema], [SettingsBootApplier],
## legacy key migration, [InputMap] pollution protection, and reactive consumers.

## Synthetic action name used to test valid keybind registration without touching real bindings.
const TEST_VALID_ACTION: String = "test_global_settings_valid_action"

## Synthetic key names used to test [InputMap] pollution protection.
const TEST_POLLUTANT_BOOL_KEY: String = "test_pollutant_bool"
const TEST_POLLUTANT_FLOAT_KEY: String = "test_pollutant_float"
const TEST_POLLUTANT_ARRAY_KEY: String = "test_pollutant_array"

## Preloaded scripts under test.
const GLOBAL_SETTINGS_SCRIPT = preload("res://core/global_settings.gd")
const HIGH_CONTRAST_SCRIPT: GDScript = preload("res://ui/HighContrastManager.gd")
const VISION_ASSIST_SCRIPT: GDScript = preload("res://ui/VisionAssistManager.gd")

## The isolated [GlobalSettings] test instance used during testing.
var settings: Node = null

## Saved locale captured before each test for clean teardown.
var _saved_locale: String = ""

## Saved 3D panning strength captured before each test for clean teardown.
var _saved_panning_strength: Variant = null

## Saved audio bus volumes and mute flags captured before each test.
var _saved_bus_volumes: Dictionary[String, float] = {}
var _saved_bus_mutes: Dictionary[String, bool] = {}

## Saved Master bus mono effect enabled state captured before each test.
var _saved_mono_enabled: bool = false


## Pre-test setup instantiating isolated settings node with an in-memory [ConfigFile].
func before_each() -> void:
	print("TestGlobalSettings: Executing before_each() setup for isolated settings.")
	_saved_locale = TranslationServer.get_locale()
	_saved_panning_strength = ProjectSettings.get_setting(
		SettingsBootApplier.PROJECT_SETTING_3D_PANNING, 0.5
	)
	_saved_bus_volumes.clear()
	_saved_bus_mutes.clear()
	for bus_name: String in SettingsSchema.AUDIO_BUSES:
		var idx: int = AudioServer.get_bus_index(bus_name)
		if idx >= 0:
			_saved_bus_volumes[bus_name] = AudioServer.get_bus_volume_db(idx)
			_saved_bus_mutes[bus_name] = AudioServer.is_bus_mute(idx)

	var master_idx: int = AudioServer.get_bus_index(SettingsSchema.KEY_AUDIO_MASTER)
	if master_idx >= 0:
		for i: int in range(AudioServer.get_bus_effect_count(master_idx)):
			if AudioServer.get_bus_effect(master_idx, i) is AudioEffectStereoEnhance:
				_saved_mono_enabled = AudioServer.is_bus_effect_enabled(master_idx, i)
				break

	var raw_instance: Object = GLOBAL_SETTINGS_SCRIPT.new()
	if raw_instance is Node:
		settings = raw_instance
		settings.set("config", ConfigFile.new())
		add_child_autofree(settings)


## Restores engine audio, locale, and InputMap state after each test.
func after_each() -> void:
	if not _saved_locale.is_empty():
		TranslationServer.set_locale(_saved_locale)
	ProjectSettings.set_setting(
		SettingsBootApplier.PROJECT_SETTING_3D_PANNING, _saved_panning_strength
	)
	for bus_name: String in _saved_bus_volumes.keys():
		var idx: int = AudioServer.get_bus_index(bus_name)
		if idx >= 0:
			AudioServer.set_bus_volume_db(idx, _saved_bus_volumes[bus_name])
			AudioServer.set_bus_mute(idx, _saved_bus_mutes.get(bus_name, false))
	SettingsBootApplier.apply_mono_audio(_saved_mono_enabled)

	for action_name: String in [
		TEST_VALID_ACTION,
		TEST_POLLUTANT_BOOL_KEY,
		TEST_POLLUTANT_FLOAT_KEY,
		TEST_POLLUTANT_ARRAY_KEY,
	]:
		if InputMap.has_action(action_name):
			InputMap.erase_action(action_name)


## Tests that [method GlobalSettings.get_setting] returns the fallback value.
func test_get_setting_default() -> void:
	print("TestGlobalSettings: Executing test_get_setting_default() for absent key.")
	assert_not_null(settings, "GlobalSettings instance must be valid.")

	var result_var: Variant = settings.call("get_setting", "Audio", "volume", 0.5)
	var result_float: float = result_var if result_var is float else 0.0
	assert_eq(result_float, 0.5, "Should return the default fallback if key doesn't exist.")


## Tests that [method GlobalSettings.save_setting] writes to config.
func test_save_and_get_setting() -> void:
	print("TestGlobalSettings: Executing test_save_and_get_setting() after modification.")
	assert_not_null(settings, "GlobalSettings instance must be valid.")

	settings.call("save_setting", "Video", "vsync", true)

	var result_var: Variant = settings.call("get_setting", "Video", "vsync", false)
	var result_bool: bool = result_var if result_var is bool else false
	assert_true(result_bool, "Should return true since it was saved to the ConfigFile.")


## Verifies canonical [SettingsSchema] defaults, types, and helper resolvers.
func test_settings_schema_defaults_and_types() -> void:
	assert_eq(
		SettingsSchema.get_default(
			SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_TOGGLE_CROUCH
		),
		false
	)
	assert_eq(
		SettingsSchema.get_value_type(
			SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_TOGGLE_CROUCH
		),
		TYPE_BOOL
	)
	assert_eq(
		SettingsSchema.get_default(
			SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_CANCEL_CROUCH_ON_JUMP
		),
		true
	)
	assert_eq(
		SettingsSchema.get_default(
			SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_HIGH_CONTRAST_UI
		),
		false
	)
	assert_eq(
		SettingsSchema.get_value_type(
			SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_HIGH_CONTRAST_UI
		),
		TYPE_BOOL
	)
	assert_eq(
		SettingsSchema.get_default(SettingsSchema.SECTION_AUDIO, SettingsSchema.KEY_MONO_AUDIO),
		false
	)
	assert_eq(
		SettingsSchema.get_default(SettingsSchema.SECTION_AUDIO, SettingsSchema.KEY_MUTE_ON_FOCUS),
		true
	)
	assert_eq(
		SettingsSchema.get_value_type(
			SettingsSchema.SECTION_AUDIO, SettingsSchema.KEY_AUDIO_MASTER
		),
		TYPE_FLOAT
	)
	assert_eq(
		SettingsSchema.get_default(
			SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_HEADBOB_ENABLED
		),
		true
	)
	assert_eq(
		SettingsSchema.get_default(
			SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_CROSSHAIR_ENABLED
		),
		true
	)
	assert_almost_eq(
		float(
			SettingsSchema.get_default(
				SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_GAMEPAD_SENSITIVITY
			)
		),
		1.0,
		0.001
	)
	assert_eq(
		SettingsSchema.get_value_type(
			SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_GAMEPAD_SENSITIVITY
		),
		TYPE_FLOAT
	)
	assert_almost_eq(
		float(
			SettingsSchema.get_default(
				SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_GAMEPAD_DEADZONE
			)
		),
		0.15,
		0.001
	)
	assert_eq(
		SettingsSchema.get_value_type(
			SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_GAMEPAD_DEADZONE
		),
		TYPE_FLOAT
	)
	assert_eq(SettingsSchema.resolve_locale(0), "en")
	assert_eq(SettingsSchema.resolve_locale(1), "es")
	assert_eq(SettingsSchema.resolve_locale(2), "ru")
	assert_eq(SettingsSchema.resolve_locale(99), "en")
	assert_eq(SettingsSchema.resolve_vision_mode(0), "black_and_white")
	assert_eq(SettingsSchema.resolve_vision_color(4), "red")
	assert_gt(SettingsSchema.get_all_definitions().size(), 20)


## Verifies [signal GlobalSettings.setting_changed] emits on [method GlobalSettings.save_setting].
func test_save_setting_emits_setting_changed_signal() -> void:
	var captured: Array[Array] = []
	Signal(settings, &"setting_changed").connect(
		func(section: String, key: String, value: Variant) -> void:
			captured.append([section, key, value])
	)

	settings.call(
		"save_setting", SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_HEADBOB_ENABLED, false
	)
	assert_eq(captured.size(), 1)
	assert_eq(captured[0][0], SettingsSchema.SECTION_GAMEPLAY)
	assert_eq(captured[0][1], SettingsSchema.KEY_HEADBOB_ENABLED)
	assert_eq(captured[0][2], false)


## Verifies idempotent legacy key migration maps all legacy keys to canonical locations.
func test_legacy_key_migration_maps_all_keys_and_is_idempotent() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value(SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_TOGGLE_CROUCH, true)
	cfg.set_value(SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.LEGACY_KEY_SPRINT_MODE, "Toggle")
	cfg.set_value(SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_CANCEL_CROUCH_ON_JUMP, false)
	cfg.set_value(SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_MONO_AUDIO, true)
	cfg.set_value(
		SettingsSchema.SECTION_AUDIO, SettingsSchema.LEGACY_KEY_AUDIO_ACCESSIBILITY_SFX, 62.5
	)
	settings.set("config", cfg)

	var first_run: Variant = settings.call("migrate_legacy_settings")
	assert_true(first_run is bool and (first_run as bool), "First migration should report true.")

	assert_true(
		cfg.get_value(SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_TOGGLE_CROUCH, false)
	)
	assert_true(
		cfg.get_value(SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_TOGGLE_SPRINT, false)
	)
	assert_false(
		cfg.get_value(
			SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_CANCEL_CROUCH_ON_JUMP, true
		)
	)
	assert_true(cfg.get_value(SettingsSchema.SECTION_AUDIO, SettingsSchema.KEY_MONO_AUDIO, false))
	assert_almost_eq(
		float(
			cfg.get_value(
				SettingsSchema.SECTION_AUDIO, SettingsSchema.KEY_AUDIO_ACCESSIBILITY_SFX, 0.0
			)
		),
		62.5,
		0.001
	)
	assert_false(
		cfg.has_section_key(
			SettingsSchema.SECTION_AUDIO, SettingsSchema.LEGACY_KEY_AUDIO_ACCESSIBILITY_SFX
		)
	)

	var second_run: Variant = settings.call("migrate_legacy_settings")
	assert_false(second_run is bool and (second_run as bool), "Second migration must be a no-op.")


## Verifies legacy migration never overwrites an existing canonical key.
func test_legacy_migration_never_overwrites_canonical_keys() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value(SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_TOGGLE_CROUCH, false)
	cfg.set_value(SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_TOGGLE_CROUCH, true)
	cfg.set_value(SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.LEGACY_KEY_CROUCH_MODE, "Toggle")

	cfg.set_value(SettingsSchema.SECTION_AUDIO, SettingsSchema.KEY_MONO_AUDIO, false)
	cfg.set_value(SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_MONO_AUDIO, true)
	cfg.set_value(SettingsSchema.SECTION_AUDIO, SettingsSchema.KEY_AUDIO_ACCESSIBILITY_SFX, 80.0)
	cfg.set_value(
		SettingsSchema.SECTION_AUDIO, SettingsSchema.LEGACY_KEY_AUDIO_ACCESSIBILITY_SFX, 20.0
	)
	settings.set("config", cfg)

	var migrated: Variant = settings.call("migrate_legacy_settings")
	assert_false(migrated is bool and (migrated as bool))
	assert_false(
		cfg.get_value(SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_TOGGLE_CROUCH, true)
	)
	assert_false(cfg.get_value(SettingsSchema.SECTION_AUDIO, SettingsSchema.KEY_MONO_AUDIO, true))
	assert_almost_eq(
		float(
			cfg.get_value(
				SettingsSchema.SECTION_AUDIO, SettingsSchema.KEY_AUDIO_ACCESSIBILITY_SFX, 0.0
			)
		),
		80.0,
		0.001
	)


## Verifies _apply_input_mappings ignores non-InputEvent settings under Controls.
func test_apply_input_mappings_guards_against_input_map_pollution() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value(SettingsSchema.SECTION_CONTROLS, TEST_POLLUTANT_BOOL_KEY, true)
	cfg.set_value(SettingsSchema.SECTION_CONTROLS, TEST_POLLUTANT_FLOAT_KEY, 1.25)
	cfg.set_value(SettingsSchema.SECTION_CONTROLS, TEST_POLLUTANT_ARRAY_KEY, ["not_an_event", 42])

	var key_event: InputEventKey = InputEventKey.new()
	key_event.keycode = KEY_F8
	key_event.physical_keycode = KEY_F8
	cfg.set_value(SettingsSchema.SECTION_CONTROLS, TEST_VALID_ACTION, [key_event])

	settings.set("config", cfg)
	settings.call("_apply_input_mappings")

	assert_false(InputMap.has_action(TEST_POLLUTANT_BOOL_KEY))
	assert_false(InputMap.has_action(TEST_POLLUTANT_FLOAT_KEY))
	assert_false(InputMap.has_action(TEST_POLLUTANT_ARRAY_KEY))
	assert_true(InputMap.has_action(TEST_VALID_ACTION))
	assert_eq(InputMap.action_get_events(TEST_VALID_ACTION).size(), 1)


## Verifies boot restoration of audio bus volumes, mono downmix, output profile, and locale.
func test_boot_applier_restores_audio_and_locale() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value(SettingsSchema.SECTION_AUDIO, SettingsSchema.KEY_AUDIO_MASTER, 50.0)
	cfg.set_value(SettingsSchema.SECTION_AUDIO, SettingsSchema.KEY_AUDIO_SFX, 25.0)
	cfg.set_value(SettingsSchema.SECTION_AUDIO, SettingsSchema.KEY_AUDIO_MUSIC, 0.0)
	cfg.set_value(SettingsSchema.SECTION_AUDIO, SettingsSchema.KEY_MONO_AUDIO, true)
	cfg.set_value(SettingsSchema.SECTION_AUDIO, SettingsSchema.KEY_OUTPUT_PROFILE, 2)
	cfg.set_value(SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_LANGUAGE, 1)

	var applied_locale: String = SettingsBootApplier.apply_locale(cfg)
	assert_eq(applied_locale, "es")
	assert_eq(TranslationServer.get_locale(), "es")

	SettingsBootApplier.apply_audio_settings(cfg)

	var master_idx: int = AudioServer.get_bus_index(SettingsSchema.KEY_AUDIO_MASTER)
	assert_almost_eq(AudioServer.get_bus_volume_db(master_idx), linear_to_db(0.5), 0.1)
	assert_false(AudioServer.is_bus_mute(master_idx))

	var sfx_idx: int = AudioServer.get_bus_index(SettingsSchema.KEY_AUDIO_SFX)
	if sfx_idx >= 0:
		assert_almost_eq(AudioServer.get_bus_volume_db(sfx_idx), linear_to_db(0.25), 0.1)

	var music_idx: int = AudioServer.get_bus_index(SettingsSchema.KEY_AUDIO_MUSIC)
	if music_idx >= 0:
		assert_true(AudioServer.is_bus_mute(music_idx))

	var found_stereo_enhance: bool = false
	for i: int in range(AudioServer.get_bus_effect_count(master_idx)):
		var eff: AudioEffect = AudioServer.get_bus_effect(master_idx, i)
		if eff is AudioEffectStereoEnhance:
			found_stereo_enhance = true
			var stereo_eff: AudioEffectStereoEnhance = eff as AudioEffectStereoEnhance
			assert_almost_eq(stereo_eff.pan_pullout, 0.0, 0.001)
			assert_true(AudioServer.is_bus_effect_enabled(master_idx, i))
	assert_true(found_stereo_enhance, "Master bus must define AudioEffectStereoEnhance.")

	var panning_raw: Variant = ProjectSettings.get_setting(
		SettingsBootApplier.PROJECT_SETTING_3D_PANNING, 0.0
	)
	var panning_val: float = panning_raw if panning_raw is float else 0.0
	assert_almost_eq(panning_val, 1.0, 0.001)


## Verifies focus-loss muting preserves user Master mute state across focus out and focus in.
func test_mute_on_focus_preserves_user_master_mute_state() -> void:
	var master_idx: int = AudioServer.get_bus_index(SettingsSchema.KEY_AUDIO_MASTER)
	assert_true(master_idx >= 0)

	# Case 1: User Master bus is unmuted, mute_on_focus enabled -> mutes on out, unmutes on in.
	AudioServer.set_bus_mute(master_idx, false)
	settings.call(
		"save_setting", SettingsSchema.SECTION_AUDIO, SettingsSchema.KEY_MUTE_ON_FOCUS, true
	)
	settings.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	assert_true(AudioServer.is_bus_mute(master_idx))
	settings.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	assert_false(AudioServer.is_bus_mute(master_idx))

	# Case 2: User Master bus is already muted -> stays muted after focus in.
	AudioServer.set_bus_mute(master_idx, true)
	settings.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	assert_true(AudioServer.is_bus_mute(master_idx))
	settings.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	assert_true(AudioServer.is_bus_mute(master_idx))


## Verifies VisionAssist boot restoration emits color, mode, and toggle signals via Events.
func test_boot_applier_restores_vision_assist_state() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value(
		SettingsSchema.SECTION_VISION_ASSIST, SettingsSchema.KEY_VISION_ASSIST_ENABLED, true
	)
	cfg.set_value(SettingsSchema.SECTION_VISION_ASSIST, SettingsSchema.KEY_VISION_ASSIST_MODE, 2)
	cfg.set_value(
		SettingsSchema.SECTION_VISION_ASSIST, SettingsSchema.get_vision_color_key("enemies"), 4
	)

	var observed_toggled: Array[bool] = []
	var observed_modes: Array[String] = []
	var observed_colors: Dictionary[String, String] = {}

	var on_toggled: Callable = func(active: bool) -> void: observed_toggled.append(active)
	var on_mode: Callable = func(mode: String) -> void: observed_modes.append(mode)
	var on_color: Callable = func(grp: String, col: String) -> void: observed_colors[grp] = col

	Events.vision_assist_toggled.connect(on_toggled)
	Events.vision_assist_mode_changed.connect(on_mode)
	Events.vision_assist_color_changed.connect(on_color)

	SettingsBootApplier.apply_vision_assist(cfg, Events)

	Events.vision_assist_toggled.disconnect(on_toggled)
	Events.vision_assist_mode_changed.disconnect(on_mode)
	Events.vision_assist_color_changed.disconnect(on_color)

	assert_eq(observed_toggled, [true])
	assert_eq(observed_modes, ["pure_black"])
	assert_eq(observed_colors.get("enemies", ""), "red")


## Verifies High Contrast boot restoration emits Events.high_contrast_toggled.
func test_boot_applier_restores_high_contrast_state() -> void:
	var prev_active: bool = HighContrastManager.is_active
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value(SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_HIGH_CONTRAST_UI, true)

	var observed: Array[bool] = []
	var on_toggled: Callable = func(active: bool) -> void: observed.append(active)
	Events.high_contrast_toggled.connect(on_toggled)

	var applied_true: bool = SettingsBootApplier.apply_high_contrast(cfg, Events)
	var applied_false: bool = SettingsBootApplier.apply_high_contrast(ConfigFile.new(), Events)

	Events.high_contrast_toggled.disconnect(on_toggled)
	Events.high_contrast_toggled.emit(prev_active)

	assert_true(applied_true, "apply_high_contrast should return saved true state.")
	assert_false(applied_false, "apply_high_contrast should return default false state.")
	assert_eq(
		observed, [true, false], "apply_high_contrast must emit Events.high_contrast_toggled."
	)


## Verifies NativeDisplayServerBackend invalidates cached voice ID when locale changes.
func test_tts_native_backend_invalidates_voice_cache_on_locale_change() -> void:
	var tts_script: GDScript = load("res://core/audio/tts_manager.gd") as GDScript
	var tts_inst: Node = tts_script.new() as Node
	assert_not_null(tts_inst)
	add_child_autofree(tts_inst)

	var backend_class: Variant = tts_script.get(&"NativeDisplayServerBackend")
	assert_not_null(backend_class)
	var backend: Object = (backend_class as GDScript).new()
	tts_inst.call(&"set_backend", backend)

	TranslationServer.set_locale("en")
	backend.set(&"_voices_probed", true)
	backend.set(&"_cached_voice_id", "mock_en_voice")
	backend.set(&"_cached_locale", "en")

	# Explicit invalidation via TTSManager resets probe and cached voice ID.
	tts_inst.call(&"invalidate_voice_cache")
	assert_false(backend.get(&"_voices_probed") == true)
	assert_eq(str(backend.get(&"_cached_voice_id")), "")

	# Locale mismatch in _ensure_voice_resolved triggers re-probe automatically.
	backend.set(&"_voices_probed", true)
	backend.set(&"_cached_voice_id", "stale_en_voice")
	backend.set(&"_cached_locale", "en")
	TranslationServer.set_locale("es")
	backend.call(&"_ensure_voice_resolved")
	assert_eq(str(backend.get(&"_cached_locale")), "es")
	assert_ne(str(backend.get(&"_cached_voice_id")), "stale_en_voice")


## Verifies CrosshairHUD and CameraController react live to GlobalSettings.setting_changed.
func test_runtime_consumers_react_to_setting_changed() -> void:
	var saved_crosshair: bool = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_GAMEPLAY,
		SettingsSchema.KEY_CROSSHAIR_ENABLED,
		SettingsSchema.DEFAULT_CROSSHAIR_ENABLED
	)
	var saved_headbob: bool = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_GAMEPLAY,
		SettingsSchema.KEY_HEADBOB_ENABLED,
		SettingsSchema.DEFAULT_HEADBOB_ENABLED
	)

	var hud: CrosshairHUD = CrosshairHUD.new()
	var dot: TextureRect = TextureRect.new()
	dot.name = "CenterDot"
	var zoom_outer: TextureRect = TextureRect.new()
	zoom_outer.name = "UICircleZoom"
	var zoom_inner: TextureRect = TextureRect.new()
	zoom_inner.name = "UICircleZoomInner"
	hud.add_child(dot)
	hud.add_child(zoom_outer)
	hud.add_child(zoom_inner)
	add_child_autofree(hud)

	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_CROSSHAIR_ENABLED, false
	)
	assert_false(hud.visible)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_CROSSHAIR_ENABLED, true
	)
	assert_true(hud.visible)

	var cam_ctrl: CameraController = CameraController.new()
	add_child_autofree(cam_ctrl)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_HEADBOB_ENABLED, false
	)
	assert_false(cam_ctrl.headbob_enabled)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_HEADBOB_ENABLED, true
	)
	assert_true(cam_ctrl.headbob_enabled)

	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_CROSSHAIR_ENABLED, saved_crosshair
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_HEADBOB_ENABLED, saved_headbob
	)


## Verifies HighContrastManager styles already-mounted text nodes when active at startup.
func test_high_contrast_manager_styles_mounted_nodes_on_ready() -> void:
	var saved_hc: bool = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_HIGH_CONTRAST_UI,
		SettingsSchema.DEFAULT_HIGH_CONTRAST_UI
	)
	var prev_active: bool = HighContrastManager.is_active

	var label: Label = Label.new()
	label.text = "Boot Contrast Test"
	add_child_autofree(label)
	label.remove_theme_stylebox_override(&"normal")

	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_HIGH_CONTRAST_UI, true
	)
	var mgr: Node = HIGH_CONTRAST_SCRIPT.new() as Node
	add_child_autofree(mgr)

	assert_true(mgr.get(&"is_active") == true)
	assert_true(
		label.has_theme_stylebox_override(&"normal"),
		"Mounted Label should receive high-contrast stylebox during _ready()."
	)

	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_HIGH_CONTRAST_UI, saved_hc
	)
	Events.high_contrast_toggled.emit(prev_active)
	if not prev_active:
		label.remove_theme_stylebox_override(&"normal")


## Verifies VisionAssistManager default mode and group colors match SettingsSchema.
func test_vision_assist_manager_defaults_match_settings_schema() -> void:
	var mgr: Node = VISION_ASSIST_SCRIPT.new() as Node
	autofree(mgr)

	var expected_mode: String = SettingsSchema.resolve_vision_mode(
		SettingsSchema.DEFAULT_VISION_ASSIST_MODE
	)
	assert_eq(str(mgr.get(&"current_mode")), expected_mode)

	var raw_colors: Variant = mgr.get(&"group_colors")
	assert_true(raw_colors is Dictionary)
	var colors: Dictionary = raw_colors as Dictionary
	var raw_palette: Variant = VISION_ASSIST_SCRIPT.get(&"COLOR_PALETTE")
	var palette: Dictionary = raw_palette as Dictionary

	for group_name: String in SettingsSchema.VISION_GROUP_DEFAULT_COLORS.keys():
		var idx: int = SettingsSchema.VISION_GROUP_DEFAULT_COLORS[group_name]
		var color_name: String = SettingsSchema.resolve_vision_color(idx)
		assert_true(colors.has(group_name), "Missing group color: " + group_name)
		assert_eq(colors[group_name], palette[color_name])


## Verifies console visionassist mode command validates against SettingsSchema.VISION_MODE_KEYS.
func test_console_visionassist_mode_validates_against_settings_schema() -> void:
	var prev_mode: String = VisionAssistManager.current_mode
	var ctx: ConsoleContext = ConsoleContext.new(null, {})
	var cmds: ConsoleSettingsCommands = ConsoleSettingsCommands.new(ctx)

	var emitted_modes: Array[String] = []
	var on_mode: Callable = func(mode: String) -> void: emitted_modes.append(mode)
	Events.vision_assist_mode_changed.connect(on_mode)

	for mode_key: String in SettingsSchema.VISION_MODE_KEYS:
		cmds._cmd_visionassist(PackedStringArray(["mode", mode_key]))

	cmds._cmd_visionassist(PackedStringArray(["mode", "aaa_blue"]))

	Events.vision_assist_mode_changed.disconnect(on_mode)
	Events.vision_assist_mode_changed.emit(prev_mode)

	assert_eq(emitted_modes, SettingsSchema.VISION_MODE_KEYS)


## Verifies ExtendedCamera3D syncs active Vision Assist visibility and mode in _ready().
func test_extended_camera_syncs_vision_assist_state_on_ready() -> void:
	var prev_active: bool = VisionAssistManager.is_active
	var prev_mode: String = VisionAssistManager.current_mode

	VisionAssistManager.is_active = true
	VisionAssistManager.current_mode = "grey"

	var cam: ExtendedCamera3D = ExtendedCamera3D.new()
	cam.is_player_camera = true
	var va_mesh: MeshInstance3D = MeshInstance3D.new()
	va_mesh.name = "VisionAssistMesh"
	va_mesh.mesh = QuadMesh.new()
	va_mesh.visible = false
	var va_mat: ShaderMaterial = ShaderMaterial.new()
	va_mesh.set_surface_override_material(0, va_mat)
	cam.add_child(va_mesh)
	add_child_autofree(cam)

	assert_true(va_mesh.visible, "VisionAssistMesh should sync visible when active on spawn.")
	var applied_mat: ShaderMaterial = va_mesh.get_surface_override_material(0) as ShaderMaterial
	assert_eq(applied_mat.get_shader_parameter(ExtendedCamera3D.PARAM_MODE), 3)

	VisionAssistManager.is_active = prev_active
	VisionAssistManager.current_mode = prev_mode


## Verifies parse_display_cli_overrides handles --safe-display and -safe flags.
func test_parse_display_cli_overrides_safe_mode() -> void:
	for flag: String in ["--safe-display", "-safe"]:
		var raw: Variant = GLOBAL_SETTINGS_SCRIPT.parse_display_cli_overrides(
			PackedStringArray([flag])
		)
		assert_true(raw is Dictionary, "Parsed overrides must be a Dictionary.")
		var parsed: Dictionary = raw as Dictionary
		assert_eq(
			int(parsed.get("display_mode", -1)),
			DisplayServer.WINDOW_MODE_WINDOWED,
			flag + " must force windowed display mode."
		)
		assert_eq(int(parsed.get("screen_index", -1)), 0, flag + " must force Monitor 1.")
		assert_eq(int(parsed.get("resolution_x", -1)), 1280, flag + " must force 1280 width.")
		assert_eq(int(parsed.get("resolution_y", -1)), 720, flag + " must force 720 height.")
		assert_almost_eq(
			float(parsed.get("ui_scale", 0.0)), 1.0, 0.001, flag + " must force 1.0 ui_scale."
		)


## Verifies parse_display_cli_overrides handles --windowed, dimensions, --ui-scale, and clamping.
func test_parse_display_cli_overrides_custom_flags() -> void:
	var parsed: Dictionary = GLOBAL_SETTINGS_SCRIPT.parse_display_cli_overrides(
		PackedStringArray(["--windowed", "-w", "1600", "--height=900", "--ui-scale=3.2"])
	)
	assert_eq(
		int(parsed.get("display_mode", -1)),
		DisplayServer.WINDOW_MODE_WINDOWED,
		"--windowed must set WINDOW_MODE_WINDOWED."
	)
	assert_eq(int(parsed.get("resolution_x", -1)), 1600, "-w must set resolution_x.")
	assert_eq(int(parsed.get("resolution_y", -1)), 900, "--height= must set resolution_y.")
	assert_almost_eq(
		float(parsed.get("ui_scale", 0.0)), 2.5, 0.001, "--ui-scale must clamp values above 2.5."
	)

	var invalid: Dictionary = GLOBAL_SETTINGS_SCRIPT.parse_display_cli_overrides(
		PackedStringArray(["-windowed", "--width", "-10", "-h", "abc", "--ui-scale", "0.1"])
	)
	assert_eq(
		int(invalid.get("display_mode", -1)),
		DisplayServer.WINDOW_MODE_WINDOWED,
		"-windowed must set WINDOW_MODE_WINDOWED."
	)
	assert_false(invalid.has("resolution_x"), "Negative width must be ignored.")
	assert_false(invalid.has("resolution_y"), "Non-integer height must be ignored.")
	assert_almost_eq(
		float(invalid.get("ui_scale", 0.0)), 0.5, 0.001, "--ui-scale must clamp values below 0.5."
	)


## Verifies resolve_boot_display_settings honors CLI overrides without mutating saved ConfigFile.
func test_resolve_boot_display_settings_preserves_saved_config() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value("Settings", "display_mode", DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
	cfg.set_value("Settings", "display_mode_user_set", true)
	cfg.set_value("Settings", "screen_index", 2)
	cfg.set_value("Settings", "resolution_x", 2560)
	cfg.set_value("Settings", "resolution_y", 1440)
	cfg.set_value("Settings", "resolution_user_set", true)
	cfg.set_value("Settings", "ui_scale", 2.5)
	cfg.set_value("Audio", "Master", 75.0)
	settings.set("config", cfg)

	var raw_boot: Variant = settings.call(
		"resolve_boot_display_settings", PackedStringArray(["--safe-display"])
	)
	assert_true(raw_boot is Dictionary)
	var boot_display: Dictionary = raw_boot as Dictionary
	assert_eq(int(boot_display.get("display_mode", -1)), DisplayServer.WINDOW_MODE_WINDOWED)
	assert_eq(int(boot_display.get("screen_index", -1)), 0)
	assert_eq(int(boot_display.get("resolution_x", -1)), 1280)
	assert_eq(int(boot_display.get("resolution_y", -1)), 720)
	assert_almost_eq(float(boot_display.get("ui_scale", 0.0)), 1.0, 0.001)

	assert_eq(
		int(cfg.get_value("Settings", "display_mode")),
		DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN,
		"Persisted display_mode must remain untouched by CLI boot override."
	)
	assert_almost_eq(
		float(cfg.get_value("Audio", "Master")),
		75.0,
		0.001,
		"Unrelated persisted settings must remain untouched by CLI boot override."
	)


## Verifies _apply_boot_settings emits Events.font_scale_changed with saved Settings/font_scale.
func test_apply_boot_settings_restores_saved_font_scale() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value("Settings", "font_scale", 1.5)
	settings.set("config", cfg)

	var observed_scales: Array[float] = []
	var on_font_scale: Callable = func(scale_val: float) -> void: observed_scales.append(scale_val)
	Events.font_scale_changed.connect(on_font_scale)

	settings.call("_apply_boot_settings")

	Events.font_scale_changed.disconnect(on_font_scale)
	Events.font_scale_changed.emit(1.0)

	assert_eq(observed_scales.size(), 1, "Boot settings should emit font_scale_changed once.")
	assert_almost_eq(observed_scales[0], 1.5, 0.001)


## Verifies _apply_input_mappings erases known optional actions for sentinel/empty array,
## keeps exit bound, and never creates unknown actions from unbound markers.
func test_apply_input_mappings_persists_unbound_optional_actions_and_protects_exit() -> void:
	var saved_grenade: Array[InputEvent] = InputMap.action_get_events("grenade_throw").duplicate()
	var saved_zoom: Array[InputEvent] = InputMap.action_get_events("zoom").duplicate()
	var saved_exit: Array[InputEvent] = InputMap.action_get_events("exit").duplicate()

	if InputMap.action_get_events("grenade_throw").is_empty():
		var g_key: InputEventKey = InputEventKey.new()
		g_key.physical_keycode = KEY_G
		g_key.keycode = KEY_G
		InputMap.action_add_event("grenade_throw", g_key)
	if InputMap.action_get_events("zoom").is_empty():
		var z_key: InputEventKey = InputEventKey.new()
		z_key.physical_keycode = KEY_Z
		z_key.keycode = KEY_Z
		InputMap.action_add_event("zoom", z_key)

	var unknown_sentinel_key: String = "test_unknown_unbound_sentinel_action"
	var unknown_empty_key: String = "test_unknown_empty_array_action"

	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value(
		SettingsSchema.SECTION_CONTROLS, "grenade_throw", SettingsSchema.KEYBIND_UNBOUND_SENTINEL
	)
	cfg.set_value(SettingsSchema.SECTION_CONTROLS, "zoom", [])
	cfg.set_value(SettingsSchema.SECTION_CONTROLS, "exit", SettingsSchema.KEYBIND_UNBOUND_SENTINEL)
	cfg.set_value(
		SettingsSchema.SECTION_CONTROLS,
		unknown_sentinel_key,
		SettingsSchema.KEYBIND_UNBOUND_SENTINEL
	)
	cfg.set_value(SettingsSchema.SECTION_CONTROLS, unknown_empty_key, [])

	settings.set("config", cfg)
	settings.call("_apply_input_mappings")

	assert_eq(
		InputMap.action_get_events("grenade_throw").size(),
		0,
		"Sentinel should keep known optional action unbound on boot."
	)
	assert_eq(
		InputMap.action_get_events("zoom").size(),
		0,
		"Explicit empty array should keep known optional action unbound on boot."
	)
	assert_gt(
		InputMap.action_get_events("exit").size(),
		0,
		"Required exit action must never be left unbound."
	)
	assert_false(
		InputMap.has_action(unknown_sentinel_key),
		"Unbound sentinel on unknown key must not pollute InputMap."
	)
	assert_false(
		InputMap.has_action(unknown_empty_key),
		"Empty array on unknown key must not pollute InputMap."
	)

	# Restore modified real actions.
	InputMap.action_erase_events("grenade_throw")
	for ev: InputEvent in saved_grenade:
		InputMap.action_add_event("grenade_throw", ev)
	InputMap.action_erase_events("zoom")
	for ev: InputEvent in saved_zoom:
		InputMap.action_add_event("zoom", ev)
	InputMap.action_erase_events("exit")
	for ev: InputEvent in saved_exit:
		InputMap.action_add_event("exit", ev)


## Verifies ensure_default_actions registers default KEY_R and JOY_BUTTON_X tap bindings for reload.
func test_ensure_default_weapon_actions_registers_reload_defaults() -> void:
	var saved_reload: Array[InputEvent] = InputMap.action_get_events("reload").duplicate()
	InputMap.action_erase_events("reload")

	settings.call("ensure_default_actions")

	var events: Array[InputEvent] = InputMap.action_get_events("reload")
	var has_key_r: bool = false
	var has_joy_x: bool = false
	for ev: InputEvent in events:
		if ev is InputEventKey:
			var key_ev: InputEventKey = ev
			if key_ev.physical_keycode == KEY_R or key_ev.keycode == KEY_R:
				has_key_r = true
				assert_false(
					key_ev.has_meta("gesture") and str(key_ev.get_meta("gesture")) == "hold",
					"Default reload key binding must be a tap, not hold."
				)
		elif ev is InputEventJoypadButton:
			var joy_ev: InputEventJoypadButton = ev
			if joy_ev.button_index == JOY_BUTTON_X:
				has_joy_x = true
				assert_false(
					joy_ev.has_meta("gesture") and str(joy_ev.get_meta("gesture")) == "hold",
					"Default reload gamepad binding must be a tap, not hold."
				)

	assert_true(has_key_r, "Default reload action must include KEY_R.")
	assert_true(has_joy_x, "Default reload action must include JOY_BUTTON_X.")

	# Restore saved reload events.
	InputMap.action_erase_events("reload")
	for ev: InputEvent in saved_reload:
		InputMap.action_add_event("reload", ev)


## Verifies default weapon actions use D-pad Left/Right for cycling and no paddle buttons.
func test_ensure_default_weapon_actions_uses_dpad_cycle_and_no_paddles() -> void:
	var watched_actions: Array[String] = [
		"weapon_slot_1",
		"weapon_slot_2",
		"weapon_slot_3",
		"weapon_slot_4",
		"weapon_slot_5",
		"weapon_next",
		"weapon_prev",
		"last_weapon",
	]
	var saved_events: Dictionary[String, Array] = {}
	for action: String in watched_actions:
		saved_events[action] = InputMap.action_get_events(action).duplicate()
		InputMap.action_erase_events(action)

	settings.call("ensure_default_actions")

	var paddle_buttons: Array[JoyButton] = [
		JOY_BUTTON_PADDLE1,
		JOY_BUTTON_PADDLE2,
		JOY_BUTTON_PADDLE3,
		JOY_BUTTON_PADDLE4,
	]
	for action: String in watched_actions:
		for ev: InputEvent in InputMap.action_get_events(action):
			if ev is InputEventJoypadButton:
				var btn_idx: JoyButton = (ev as InputEventJoypadButton).button_index
				assert_false(
					paddle_buttons.has(btn_idx),
					"Default %s must not bind rear paddle button %d." % [action, int(btn_idx)]
				)

	for slot_num: int in range(1, 6):
		var slot_action: String = "weapon_slot_%d" % slot_num
		var has_gp: bool = false
		for ev: InputEvent in InputMap.action_get_events(slot_action):
			if ev is InputEventJoypadButton or ev is InputEventJoypadMotion:
				has_gp = true
		assert_false(has_gp, "%s should not register a default gamepad binding." % slot_action)

	var next_has_dpad_right: bool = false
	var next_has_wheel_down: bool = false
	for ev: InputEvent in InputMap.action_get_events("weapon_next"):
		if ev is InputEventJoypadButton:
			if (ev as InputEventJoypadButton).button_index == JOY_BUTTON_DPAD_RIGHT:
				next_has_dpad_right = true
		elif ev is InputEventMouseButton:
			if (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_WHEEL_DOWN:
				next_has_wheel_down = true
	assert_true(next_has_dpad_right, "weapon_next must default to JOY_BUTTON_DPAD_RIGHT.")
	assert_true(next_has_wheel_down, "weapon_next must preserve MOUSE_BUTTON_WHEEL_DOWN.")

	var prev_has_dpad_left: bool = false
	var prev_has_wheel_up: bool = false
	for ev: InputEvent in InputMap.action_get_events("weapon_prev"):
		if ev is InputEventJoypadButton:
			if (ev as InputEventJoypadButton).button_index == JOY_BUTTON_DPAD_LEFT:
				prev_has_dpad_left = true
		elif ev is InputEventMouseButton:
			if (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_WHEEL_UP:
				prev_has_wheel_up = true
	assert_true(prev_has_dpad_left, "weapon_prev must default to JOY_BUTTON_DPAD_LEFT.")
	assert_true(prev_has_wheel_up, "weapon_prev must preserve MOUSE_BUTTON_WHEEL_UP.")

	for action: String in watched_actions:
		InputMap.action_erase_events(action)
		for raw_ev: Variant in saved_events[action]:
			if raw_ev is InputEvent:
				InputMap.action_add_event(action, raw_ev as InputEvent)


## Verifies untouched legacy paddle weapon defaults migrate safely without clobbering custom binds.
func test_legacy_paddle_weapon_bindings_migrate_and_preserve_custom_binds() -> void:
	var cfg: ConfigFile = ConfigFile.new()

	var wheel_down: InputEventMouseButton = InputEventMouseButton.new()
	wheel_down.button_index = MOUSE_BUTTON_WHEEL_DOWN
	var paddle_3: InputEventJoypadButton = InputEventJoypadButton.new()
	paddle_3.button_index = JOY_BUTTON_PADDLE3
	cfg.set_value(SettingsSchema.SECTION_CONTROLS, "weapon_next", [wheel_down, paddle_3])

	var wheel_up: InputEventMouseButton = InputEventMouseButton.new()
	wheel_up.button_index = MOUSE_BUTTON_WHEEL_UP
	var paddle_4: InputEventJoypadButton = InputEventJoypadButton.new()
	paddle_4.button_index = JOY_BUTTON_PADDLE4
	cfg.set_value(SettingsSchema.SECTION_CONTROLS, "weapon_prev", [wheel_up, paddle_4])

	var key_4: InputEventKey = InputEventKey.new()
	key_4.physical_keycode = KEY_4
	var paddle_1: InputEventJoypadButton = InputEventJoypadButton.new()
	paddle_1.button_index = JOY_BUTTON_PADDLE1
	cfg.set_value(SettingsSchema.SECTION_CONTROLS, "weapon_slot_4", [key_4, paddle_1])

	var paddle_2: InputEventJoypadButton = InputEventJoypadButton.new()
	paddle_2.button_index = JOY_BUTTON_PADDLE2
	cfg.set_value(SettingsSchema.SECTION_CONTROLS, "weapon_slot_5", [paddle_2])

	var key_1: InputEventKey = InputEventKey.new()
	key_1.physical_keycode = KEY_1
	var dpad_left: InputEventJoypadButton = InputEventJoypadButton.new()
	dpad_left.button_index = JOY_BUTTON_DPAD_LEFT
	cfg.set_value(SettingsSchema.SECTION_CONTROLS, "weapon_slot_1", [key_1, dpad_left])

	settings.set("config", cfg)

	var first_run: Variant = settings.call("migrate_legacy_settings")
	assert_true(first_run is bool and (first_run as bool), "Legacy paddle save must migrate.")

	var next_events: Array = cfg.get_value(SettingsSchema.SECTION_CONTROLS, "weapon_next", [])
	assert_eq(next_events.size(), 2, "weapon_next should retain mouse wheel and migrated D-pad.")
	assert_true(next_events[1] is InputEventJoypadButton)
	assert_eq(
		(next_events[1] as InputEventJoypadButton).button_index,
		JOY_BUTTON_DPAD_RIGHT,
		"weapon_next paddle 3 should migrate to JOY_BUTTON_DPAD_RIGHT."
	)

	var prev_events: Array = cfg.get_value(SettingsSchema.SECTION_CONTROLS, "weapon_prev", [])
	assert_eq(prev_events.size(), 2, "weapon_prev should retain mouse wheel and migrated D-pad.")
	assert_true(prev_events[1] is InputEventJoypadButton)
	assert_eq(
		(prev_events[1] as InputEventJoypadButton).button_index,
		JOY_BUTTON_DPAD_LEFT,
		"weapon_prev paddle 4 should migrate to JOY_BUTTON_DPAD_LEFT."
	)

	var slot4_events: Array = cfg.get_value(SettingsSchema.SECTION_CONTROLS, "weapon_slot_4", [])
	assert_eq(slot4_events.size(), 1, "weapon_slot_4 should strip paddle 1 and preserve KEY_4.")
	assert_true(slot4_events[0] is InputEventKey)

	assert_false(
		cfg.has_section_key(SettingsSchema.SECTION_CONTROLS, "weapon_slot_5"),
		"weapon_slot_5 with only paddle 2 should erase saved key so project defaults apply."
	)

	var slot1_events: Array = cfg.get_value(SettingsSchema.SECTION_CONTROLS, "weapon_slot_1", [])
	assert_eq(
		slot1_events.size(),
		1,
		"Legacy D-pad Left on weapon_slot_1 should be stripped alongside cycle migration."
	)
	assert_true(slot1_events[0] is InputEventKey)

	var second_run: Variant = settings.call("migrate_legacy_settings")
	assert_false(
		second_run is bool and (second_run as bool),
		"Paddle migration must be idempotent on subsequent boots."
	)

	# Custom non-paddle user bindings must remain untouched.
	var custom_cfg: ConfigFile = ConfigFile.new()
	var custom_next_btn: InputEventJoypadButton = InputEventJoypadButton.new()
	custom_next_btn.button_index = JOY_BUTTON_RIGHT_SHOULDER
	custom_cfg.set_value(SettingsSchema.SECTION_CONTROLS, "weapon_next", [custom_next_btn])
	var custom_slot4_btn: InputEventJoypadButton = InputEventJoypadButton.new()
	custom_slot4_btn.button_index = JOY_BUTTON_DPAD_DOWN
	custom_cfg.set_value(SettingsSchema.SECTION_CONTROLS, "weapon_slot_4", [custom_slot4_btn])
	settings.set("config", custom_cfg)

	var custom_migrated: Variant = settings.call("migrate_legacy_settings")
	assert_false(
		custom_migrated is bool and (custom_migrated as bool),
		"Custom non-paddle gamepad bindings must not be overwritten."
	)
	var preserved_next: Array = custom_cfg.get_value(
		SettingsSchema.SECTION_CONTROLS, "weapon_next", []
	)
	assert_eq(
		(preserved_next[0] as InputEventJoypadButton).button_index,
		JOY_BUTTON_RIGHT_SHOULDER,
		"Custom weapon_next binding must remain intact."
	)
	var preserved_slot4: Array = custom_cfg.get_value(
		SettingsSchema.SECTION_CONTROLS, "weapon_slot_4", []
	)
	assert_eq(
		(preserved_slot4[0] as InputEventJoypadButton).button_index,
		JOY_BUTTON_DPAD_DOWN,
		"Custom weapon_slot_4 binding must remain intact."
	)
