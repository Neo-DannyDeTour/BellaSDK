## Unit tests verifying centralized accessibility defaults, orphaned key cleanup,
## runtime Events broadcasts, and end-to-end AccessibilityPanel.reset_to_defaults().
class_name TestAccessibilityReset
extends GutTest

const ACCESSIBILITY_PANEL_SCENE: PackedScene = preload("res://ui/accessibility_panel.tscn")
const SUBTITLE_LAYER_SCENE: PackedScene = preload("res://ui/SubtitleLayer.tscn")
const HIGH_CONTRAST_SCRIPT: GDScript = preload("res://ui/HighContrastManager.gd")

var _saved_config_text: String = ""
var _saved_hc_active: bool = false
var _saved_va_active: bool = false
var _saved_va_mode: String = ""
var _saved_va_colors: Dictionary[String, Color] = {}
var _saved_mono_enabled: bool = false


## Snapshots live GlobalSettings config and accessibility manager states before each test.
func before_each() -> void:
	if is_instance_valid(GlobalSettings):
		_saved_config_text = GlobalSettings.config.encode_to_text()
	if is_instance_valid(HighContrastManager):
		_saved_hc_active = HighContrastManager.is_active
	if is_instance_valid(VisionAssistManager):
		_saved_va_active = VisionAssistManager.is_active
		_saved_va_mode = VisionAssistManager.current_mode
		_saved_va_colors.clear()
		for grp: String in VisionAssistManager.group_colors.keys():
			_saved_va_colors[grp] = VisionAssistManager.group_colors[grp]

	var master_idx: int = AudioServer.get_bus_index(SettingsSchema.KEY_AUDIO_MASTER)
	if master_idx >= 0:
		for i: int in range(AudioServer.get_bus_effect_count(master_idx)):
			if AudioServer.get_bus_effect(master_idx, i) is AudioEffectStereoEnhance:
				_saved_mono_enabled = AudioServer.is_bus_effect_enabled(master_idx, i)
				break


## Restores GlobalSettings config and live accessibility managers after each test.
func after_each() -> void:
	if is_instance_valid(GlobalSettings):
		var restored: ConfigFile = ConfigFile.new()
		if not _saved_config_text.is_empty():
			restored.parse(_saved_config_text)
		GlobalSettings.config = restored
		GlobalSettings.flush_to_disk()
	SettingsBootApplier.apply_mono_audio(_saved_mono_enabled)
	if is_instance_valid(Events):
		Events.high_contrast_toggled.emit(_saved_hc_active)
		if not _saved_va_mode.is_empty():
			Events.vision_assist_mode_changed.emit(_saved_va_mode)
		Events.vision_assist_toggled.emit(_saved_va_active)
	if is_instance_valid(VisionAssistManager):
		for grp: String in _saved_va_colors.keys():
			VisionAssistManager.group_colors[grp] = _saved_va_colors[grp]
			VisionAssistManager._rebuild_material_for_group(grp)


## Returns a non-default value matching [param def]'s type to verify reset mutations.
func _make_non_default_value(def: SettingsSchema.SettingDef) -> Variant:
	match def.value_type:
		TYPE_BOOL:
			return not bool(def.default_value)
		TYPE_INT:
			return int(def.default_value) + 1
		TYPE_FLOAT:
			return float(def.default_value) + 1.5
		TYPE_STRING:
			return str(def.default_value) + "_modified"
		_:
			return "modified"


## Verifies all visual, outline, and closed caption keys are registered in SettingsSchema.
func test_settings_schema_registers_visual_outline_and_cc_keys() -> void:
	var expected_settings_keys: Array[String] = [
		SettingsSchema.KEY_BASE_FOV,
		SettingsSchema.KEY_DISABLE_SPRINT_FOV,
		SettingsSchema.KEY_UI_SCALE,
		SettingsSchema.KEY_FONT_MODE,
		SettingsSchema.KEY_FONT_SCALE,
		SettingsSchema.KEY_COLORBLIND_MODE,
		SettingsSchema.KEY_SCREEN_FILTER,
		SettingsSchema.KEY_BRIGHTNESS,
		SettingsSchema.KEY_CONTRAST,
		SettingsSchema.KEY_SATURATION,
		SettingsSchema.KEY_GAMMA,
		SettingsSchema.KEY_FILM_GRAIN_INTENSITY,
	]
	for key: String in expected_settings_keys:
		assert_not_null(
			SettingsSchema.get_definition(SettingsSchema.SECTION_SETTINGS, key),
			"Settings/%s must be registered in SettingsSchema." % key
		)

	var expected_accessibility_keys: Array[String] = [
		SettingsSchema.KEY_HIGH_CONTRAST_UI,
		SettingsSchema.KEY_PHOTOSENSITIVITY,
		SettingsSchema.KEY_OUTLINE_MODE,
		SettingsSchema.KEY_OUTLINE_FIRST_SIGHT,
		SettingsSchema.KEY_OUTLINE_PERIODIC,
		SettingsSchema.KEY_OUTLINE_COLOR_INDEX,
		SettingsSchema.KEY_OUTLINE_BLINK_SPEED,
		SettingsSchema.KEY_OUTLINE_MIN_INTENSITY,
		SettingsSchema.KEY_OUTLINE_MAX_INTENSITY,
		SettingsSchema.KEY_OUTLINE_INTERVAL,
		SettingsSchema.KEY_OUTLINE_DURATION,
		SettingsSchema.KEY_CLOSED_CAPTIONS_ENABLED,
		SettingsSchema.KEY_CLOSED_CAPTION_FILTER,
		SettingsSchema.KEY_CLOSED_CAPTION_ARROWS,
	]
	for key: String in expected_accessibility_keys:
		assert_not_null(
			SettingsSchema.get_definition(SettingsSchema.SECTION_ACCESSIBILITY, key),
			"Accessibility/%s must be registered in SettingsSchema." % key
		)

	# Every registered SECTION_ACCESSIBILITY and SECTION_VISION_ASSIST key must be in reset list.
	var reset_defs: Array[SettingsSchema.SettingDef] = (
		SettingsSchema.get_accessibility_reset_definitions()
	)
	var reset_composite_keys: Dictionary[String, bool] = {}
	for def: SettingsSchema.SettingDef in reset_defs:
		reset_composite_keys[def.section + "/" + def.key] = true

	for def: SettingsSchema.SettingDef in SettingsSchema.get_all_definitions():
		if (
			def.section == SettingsSchema.SECTION_ACCESSIBILITY
			or def.section == SettingsSchema.SECTION_VISION_ASSIST
		):
			assert_true(
				reset_composite_keys.has(def.section + "/" + def.key),
				(
					"%s/%s must automatically be included in accessibility reset."
					% [def.section, def.key]
				)
			)

	# Non-accessibility keys must NOT be in the accessibility reset list.
	assert_false(
		reset_composite_keys.has(
			SettingsSchema.SECTION_GAMEPLAY + "/" + SettingsSchema.KEY_DIFFICULTY
		)
	)
	assert_false(
		reset_composite_keys.has(
			SettingsSchema.SECTION_AUDIO + "/" + SettingsSchema.KEY_AUDIO_MASTER
		)
	)
	assert_false(
		reset_composite_keys.has(
			SettingsSchema.SECTION_GAMEPLAY + "/" + SettingsSchema.KEY_LANGUAGE
		)
	)


## Verifies GlobalSettings.reset_accessibility_defaults resets all accessibility keys,
## erases orphaned mismatched keys, and preserves non-accessibility keys.
func test_reset_accessibility_defaults_resets_all_keys_cleans_orphans_and_preserves_others(
) -> void:
	var script: GDScript = load("res://core/global_settings.gd") as GDScript
	var isolated: Node = script.new() as Node
	assert_not_null(isolated)
	var cfg: ConfigFile = ConfigFile.new()
	isolated.set("config", cfg)
	add_child_autofree(isolated)

	var reset_defs: Array[SettingsSchema.SettingDef] = (
		SettingsSchema.get_accessibility_reset_definitions()
	)
	for def: SettingsSchema.SettingDef in reset_defs:
		cfg.set_value(def.section, def.key, _make_non_default_value(def))

	# Seed orphaned mismatched keys under Settings.
	for orphan_key: String in SettingsSchema.ORPHANED_SETTINGS_ACCESSIBILITY_KEYS:
		cfg.set_value(SettingsSchema.SECTION_SETTINGS, orphan_key, "stale_orphan")

	# Seed non-accessibility settings that must remain untouched.
	cfg.set_value(SettingsSchema.SECTION_AUDIO, SettingsSchema.KEY_AUDIO_MASTER, 42.0)
	cfg.set_value(SettingsSchema.SECTION_AUDIO, SettingsSchema.KEY_OUTPUT_PROFILE, 2)
	cfg.set_value(SettingsSchema.SECTION_AUDIO, SettingsSchema.KEY_MUTE_ON_FOCUS, false)
	cfg.set_value(SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_DIFFICULTY, 2)
	cfg.set_value(SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_LANGUAGE, 1)
	cfg.set_value(SettingsSchema.SECTION_CONTROLS, "jump", "__UNBOUND__")
	cfg.set_value(SettingsSchema.SECTION_SETTINGS, "resolution_x", 1920)

	isolated.call("reset_accessibility_defaults", false)

	for def: SettingsSchema.SettingDef in reset_defs:
		assert_true(
			cfg.has_section_key(def.section, def.key),
			"Reset must write canonical key %s/%s." % [def.section, def.key]
		)
		assert_eq(
			cfg.get_value(def.section, def.key),
			def.default_value,
			"Reset must restore %s/%s to canonical default." % [def.section, def.key]
		)

	for orphan_key: String in SettingsSchema.ORPHANED_SETTINGS_ACCESSIBILITY_KEYS:
		assert_false(
			cfg.has_section_key(SettingsSchema.SECTION_SETTINGS, orphan_key),
			"Reset must erase orphaned Settings/%s key." % orphan_key
		)

	# Non-accessibility settings must be preserved untouched.
	assert_eq(cfg.get_value(SettingsSchema.SECTION_AUDIO, SettingsSchema.KEY_AUDIO_MASTER), 42.0)
	assert_eq(cfg.get_value(SettingsSchema.SECTION_AUDIO, SettingsSchema.KEY_OUTPUT_PROFILE), 2)
	assert_eq(cfg.get_value(SettingsSchema.SECTION_AUDIO, SettingsSchema.KEY_MUTE_ON_FOCUS), false)
	assert_eq(cfg.get_value(SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_DIFFICULTY), 2)
	assert_eq(cfg.get_value(SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_LANGUAGE), 1)
	assert_eq(cfg.get_value(SettingsSchema.SECTION_CONTROLS, "jump"), "__UNBOUND__")
	assert_eq(cfg.get_value(SettingsSchema.SECTION_SETTINGS, "resolution_x"), 1920)


## Verifies SettingsBootApplier.apply_accessibility_settings emits all expected Events signals
## with canonical normalized payload values.
func test_apply_accessibility_settings_emits_all_expected_events() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	for def: SettingsSchema.SettingDef in SettingsSchema.get_accessibility_reset_definitions():
		cfg.set_value(def.section, def.key, def.default_value)

	var recorded: Dictionary[String, Variant] = {}
	var vision_colors: Dictionary[String, String] = {}
	var connections: Array[Array] = []

	var single_arg_signals: Array[StringName] = [
		&"font_changed",
		&"font_scale_changed",
		&"colorblind_mode_changed",
		&"high_contrast_toggled",
		&"photosensitivity_mode_toggled",
		&"reduce_motion_toggled",
		&"screen_filter_changed",
		&"film_grain_changed",
		&"vision_assist_toggled",
		&"vision_assist_mode_changed",
		&"outline_mode_changed",
		&"outline_first_sight_toggled",
		&"outline_periodic_toggled",
		&"outline_color_changed",
		&"outline_blink_speed_changed",
		&"outline_min_intensity_changed",
		&"outline_max_intensity_changed",
		&"outline_interval_changed",
		&"outline_duration_changed",
		&"subtitles_toggled",
		&"subtitle_size_changed",
		&"subtitle_bg_opacity_changed",
		&"subtitle_text_color_changed",
		&"subtitle_bg_color_changed",
		&"subtitle_speaker_color_changed",
		&"subtitle_show_names_toggled",
		&"subtitle_colors_toggled",
		&"closed_captions_toggled",
		&"closed_caption_filter_changed",
		&"closed_caption_arrows_toggled",
		&"tts_state_changed",
		&"infinite_swim_toggled",
		&"infinite_ammo_toggled",
		&"aim_assist_mode_changed",
		&"aim_assist_amount_changed",
	]

	for sig_name: StringName in single_arg_signals:
		var sig_key: String = String(sig_name)
		var cb: Callable = func(val: Variant) -> void: recorded[sig_key] = val
		Signal(Events, sig_name).connect(cb)
		connections.append([sig_name, cb])

	var va_color_cb: Callable = func(grp: String, col: String) -> void: vision_colors[grp] = col
	Events.vision_assist_color_changed.connect(va_color_cb)
	connections.append([&"vision_assist_color_changed", va_color_cb])

	SettingsBootApplier.apply_accessibility_settings(
		cfg, Events, GlobalSettings.get_font_ids(), GlobalSettings.get_screen_filter_ids()
	)

	for pair: Array in connections:
		var sig_name: StringName = pair[0] as StringName
		var cb: Callable = pair[1] as Callable
		if Signal(Events, sig_name).is_connected(cb):
			Signal(Events, sig_name).disconnect(cb)

	for sig_name: StringName in single_arg_signals:
		var sig_key: String = String(sig_name)
		assert_true(
			recorded.has(sig_key), "apply_accessibility_settings must emit Events.%s." % sig_key
		)

	assert_eq(recorded["high_contrast_toggled"], false)
	assert_eq(recorded["film_grain_changed"], 0.0)
	assert_eq(recorded["subtitles_toggled"], true)
	assert_almost_eq(float(recorded["subtitle_size_changed"]), 24.0, 0.001)
	assert_almost_eq(float(recorded["subtitle_bg_opacity_changed"]), 0.5, 0.001)
	assert_eq(recorded["subtitle_text_color_changed"], "white")
	assert_eq(recorded["subtitle_bg_color_changed"], "black")
	assert_eq(recorded["subtitle_speaker_color_changed"], "cyan")
	assert_eq(recorded["subtitle_show_names_toggled"], true)
	assert_eq(recorded["subtitle_colors_toggled"], true)
	assert_eq(recorded["closed_captions_toggled"], false)
	assert_eq(recorded["closed_caption_filter_changed"], 0)
	assert_eq(recorded["closed_caption_arrows_toggled"], true)
	assert_eq(recorded["tts_state_changed"], false)
	assert_eq(recorded["vision_assist_toggled"], false)
	assert_eq(recorded["vision_assist_mode_changed"], "blue")
	assert_eq(recorded["outline_mode_changed"], 2)
	assert_eq(
		recorded["outline_color_changed"],
		SettingsSchema.resolve_outline_color(SettingsSchema.DEFAULT_OUTLINE_COLOR_INDEX)
	)
	for grp: String in SettingsSchema.VISION_GROUP_DEFAULT_COLORS.keys():
		var expected_col: String = SettingsSchema.resolve_vision_color(
			SettingsSchema.VISION_GROUP_DEFAULT_COLORS[grp]
		)
		assert_eq(
			vision_colors.get(grp, ""),
			expected_col,
			"Vision Assist group %s must emit default lowercase color." % grp
		)


## Verifies AccessibilityPanel.reset_to_defaults immediately updates HighContrastManager,
## visuals_section toggle, SubtitleLayer (subtitles + PR #379 closed captions), and
## VisionAssistManager (mode, group_colors, ShaderMaterial), and persists across fresh boot.
func test_accessibility_panel_reset_updates_live_managers_and_persists_across_boot() -> void:
	# Mutate High Contrast, film grain, outlines, subtitles, closed captions, and Vision Assist.
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_HIGH_CONTRAST_UI, true
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_SETTINGS, SettingsSchema.KEY_FILM_GRAIN_INTENSITY, 12.5
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_OUTLINE_COLOR_INDEX, 4
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_SUBTITLES_ENABLED, false
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_SUBTITLE_SIZE, 40.0
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_SUBTITLE_BG_OPACITY, 90.0
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_SUBTITLE_TEXT_COLOR, 4
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_SUBTITLE_BG_COLOR, 2
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_SUBTITLE_SPEAKER_COLOR, 5
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_SUBTITLE_SHOW_NAMES, false
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_SUBTITLE_COLORS, false
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_CLOSED_CAPTIONS_ENABLED, true
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_CLOSED_CAPTION_FILTER, 1
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_CLOSED_CAPTION_ARROWS, false
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_VISION_ASSIST, SettingsSchema.KEY_VISION_ASSIST_ENABLED, true
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_VISION_ASSIST, SettingsSchema.KEY_VISION_ASSIST_MODE, 2
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_VISION_ASSIST, SettingsSchema.get_vision_color_key("enemies"), 6
	)

	Events.high_contrast_toggled.emit(true)
	Events.vision_assist_mode_changed.emit("pure_black")
	Events.vision_assist_color_changed.emit("enemies", "white")
	Events.vision_assist_toggled.emit(true)

	var subtitle_layer: CanvasLayer = SUBTITLE_LAYER_SCENE.instantiate() as CanvasLayer
	var panel: AccessibilityPanel = ACCESSIBILITY_PANEL_SCENE.instantiate() as AccessibilityPanel
	assert_not_null(subtitle_layer)
	assert_not_null(panel)
	add_child_autofree(subtitle_layer)
	add_child_autofree(panel)

	# Confirm mutated state prior to reset.
	assert_true(HighContrastManager.is_active)
	assert_true(panel.visuals_section.high_contrast_toggle.button_pressed)
	assert_false(bool(subtitle_layer.get(&"is_subtitles_enabled")))
	assert_true(bool(subtitle_layer.get(&"is_closed_captions_enabled")))
	assert_eq(int(subtitle_layer.get(&"closed_caption_filter_mode")), 1)
	assert_false(bool(subtitle_layer.get(&"is_caption_arrows_enabled")))
	assert_eq(VisionAssistManager.current_mode, "pure_black")
	assert_eq(
		VisionAssistManager.group_colors["enemies"], VisionAssistManager.COLOR_PALETTE["white"]
	)

	# Trigger Reset to Defaults.
	panel.reset_to_defaults()

	# 1. High Contrast UI turns off immediately and toggle stays unchecked.
	assert_false(HighContrastManager.is_active, "HighContrastManager must turn off immediately.")
	assert_false(
		panel.visuals_section.high_contrast_toggle.button_pressed,
		"High Contrast toggle in visuals_section must remain unchecked after reset."
	)
	assert_false(
		GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_HIGH_CONTRAST_UI, true
		)
	)

	# Simulate fresh boot of HighContrastManager reading persisted config.
	var fresh_hc: Node = HIGH_CONTRAST_SCRIPT.new() as Node
	add_child_autofree(fresh_hc)
	assert_false(
		bool(fresh_hc.get(&"is_active")),
		"High Contrast must stay off across a fresh boot after reset."
	)

	# 2. SubtitleLayer immediately reflects default subtitle & PR #379 closed caption state.
	assert_true(bool(subtitle_layer.get(&"is_subtitles_enabled")))
	assert_almost_eq(float(subtitle_layer.get(&"active_font_size")), 24.0, 0.001)
	assert_almost_eq(float(subtitle_layer.get(&"active_bg_opacity")), 0.5, 0.001)
	assert_eq(str(subtitle_layer.get(&"active_text_color")), "white")
	assert_eq(str(subtitle_layer.get(&"active_bg_color")), "black")
	assert_eq(str(subtitle_layer.get(&"active_speaker_color")), "cyan")
	assert_true(bool(subtitle_layer.get(&"is_speaker_name_shown")))
	assert_true(bool(subtitle_layer.get(&"is_speaker_colors_enabled")))
	assert_false(bool(subtitle_layer.get(&"is_closed_captions_enabled")))
	assert_eq(int(subtitle_layer.get(&"closed_caption_filter_mode")), 0)
	assert_true(bool(subtitle_layer.get(&"is_caption_arrows_enabled")))

	# 3. VisionAssistManager immediately resets active state, mode, colors, and ShaderMaterial.
	assert_false(VisionAssistManager.is_active)
	assert_eq(VisionAssistManager.current_mode, "blue")
	var expected_enemy_color: Color = VisionAssistManager.COLOR_PALETTE["green"]
	assert_eq(VisionAssistManager.group_colors["enemies"], expected_enemy_color)
	var enemy_mat: ShaderMaterial = (
		VisionAssistManager._group_materials[&"enemies"] as ShaderMaterial
	)
	assert_not_null(enemy_mat)
	assert_eq(
		enemy_mat.get_shader_parameter(VisionAssistManager.UNIFORM_HIGHLIGHT_COLOR),
		expected_enemy_color,
		"Cached VisionAssistManager ShaderMaterial must update to default group color."
	)
