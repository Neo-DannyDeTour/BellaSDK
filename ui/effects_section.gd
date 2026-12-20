## Controls tonemapping, exposure, debanding, DoF, motion blur, and environment effects.
class_name EffectsSection
extends VBoxContainer

## Emitted when any post-processing or environment effect setting changes.
signal effects_settings_changed

## Valid tier labels for environment effect button rows.
const VALID_EFFECT_TIERS: Array[String] = ["Off", "Low", "Medium", "High"]

## Map associating SSAO tiers with their toggle buttons.
var _ssao_btn_map: Dictionary[String, Button] = {}

## Map associating SSIL tiers with their toggle buttons.
var _ssi_btn_map: Dictionary[String, Button] = {}

## Map associating SSR tiers with their toggle buttons.
var _ssr_btn_map: Dictionary[String, Button] = {}

## Map associating SDFGI tiers with their toggle buttons.
var _sdfgi_btn_map: Dictionary[String, Button] = {}

## Map associating volumetric fog tiers with their toggle buttons.
var _fog_btn_map: Dictionary[String, Button] = {}

## Map associating glow/bloom tiers with their toggle buttons.
var _glow_btn_map: Dictionary[String, Button] = {}

## Map associating volumetric clouds tiers with their toggle buttons.
var _clouds_btn_map: Dictionary[String, Button] = {}

## Tonemapper algorithm [OptionButton].
@onready var tonemap_options: OptionButton = %TonemapOptionButton

## Exposure direct numerical input [LineEdit].
@onready var exposure_line: LineEdit = %ExposureLine

## Exposure [HSlider].
@onready var exposure_slider: HSlider = %ExposureSlider

## Color debanding toggle [CheckBox].
@onready var debanding_checkbox: CheckBox = %DebandingCheckBox

## Depth of Field blur amount numerical input [LineEdit].
@onready var dof_line: LineEdit = %DoFLine

## Depth of Field blur amount [HSlider].
@onready var dof_slider: HSlider = %DoFSlider

## Camera motion blur strength [HSlider].
@onready var motion_blur_slider: HSlider = %MotionBlurSlider

## Camera motion blur strength numerical input [LineEdit].
@onready var motion_blur_line: LineEdit = %MotionBlurLine

## Lens dirt master toggle [CheckBox].
@onready var lens_dirt_checkbox: CheckBox = %LensDirtCheckBox

## Lens dirt intensity numerical input [LineEdit].
@onready var lens_dirt_line: LineEdit = %LensDirtLine

## Lens dirt intensity [HSlider].
@onready var lens_dirt_slider: HSlider = %LensDirtSlider

## SSAO "Off" toggle [Button].
@onready var ssao_off_button: Button = %SSAOOffButton

## SSAO "Low" toggle [Button].
@onready var ssao_low_button: Button = %SSAOLowButton

## SSAO "Medium" toggle [Button].
@onready var ssao_medium_button: Button = %SSAOMediumButton

## SSAO "High" toggle [Button].
@onready var ssao_high_button: Button = %SSAOHighButton

## SSIL "Off" toggle [Button].
@onready var ssi_off_button: Button = %SSIOffButton

## SSIL "Low" toggle [Button].
@onready var ssi_low_button: Button = %SSILowButton

## SSIL "Medium" toggle [Button].
@onready var ssi_medium_button: Button = %SSIMediumButton

## SSIL "High" toggle [Button].
@onready var ssi_high_button: Button = %SSIHighButton

## SSR "Off" toggle [Button].
@onready var ssr_off_button: Button = %SSROffButton

## SSR "Low" toggle [Button].
@onready var ssr_low_button: Button = %SSRLowButton

## SSR "Medium" toggle [Button].
@onready var ssr_medium_button: Button = %SSRMediumButton

## SSR "High" toggle [Button].
@onready var ssr_high_button: Button = %SSRHighButton

## SDFGI "Off" toggle [Button].
@onready var sdfgi_off_button: Button = %SDFGIOffButton

## SDFGI "Low" toggle [Button].
@onready var sdfgi_low_button: Button = %SDFGILowButton

## SDFGI "Medium" toggle [Button].
@onready var sdfgi_medium_button: Button = %SDFGIMediumButton

## SDFGI "High" toggle [Button].
@onready var sdfgi_high_button: Button = %SDFGIHighButton

## Volumetric fog "Off" toggle [Button].
@onready var fog_off_button: Button = %FogOffButton

## Volumetric fog "Low" toggle [Button].
@onready var fog_low_button: Button = %FogLowButton

## Volumetric fog "Medium" toggle [Button].
@onready var fog_medium_button: Button = %FogMediumButton

## Volumetric fog "High" toggle [Button].
@onready var fog_high_button: Button = %FogHighButton

## Glow "Off" toggle [Button].
@onready var glow_off_button: Button = %GlowOffButton

## Glow "Low" toggle [Button].
@onready var glow_low_button: Button = %GlowLowButton

## Glow "Medium" toggle [Button].
@onready var glow_medium_button: Button = %GlowMediumButton

## Glow "High" toggle [Button].
@onready var glow_high_button: Button = %GlowHighButton

## Clouds "Off" toggle [Button].
@onready var clouds_off_button: Button = %CloudsOffButton

## Clouds "Low" toggle [Button].
@onready var clouds_low_button: Button = %CloudsLowButton

## Clouds "Medium" toggle [Button].
@onready var clouds_medium_button: Button = %CloudsMediumButton

## Clouds "High" toggle [Button].
@onready var clouds_high_button: Button = %CloudsHighButton


## Initializes effect button groups, tonemap dropdown, and live signal listeners.
func _ready() -> void:
	print("EffectsSection: Initializing effects settings UI.")
	set_process(false)
	set_physics_process(false)
	assert(is_instance_valid(clouds_off_button), "EffectsSection: Missing %CloudsOffButton.")
	assert(is_instance_valid(clouds_low_button), "EffectsSection: Missing %CloudsLowButton.")
	assert(is_instance_valid(clouds_medium_button), "EffectsSection: Missing %CloudsMediumButton.")
	assert(is_instance_valid(clouds_high_button), "EffectsSection: Missing %CloudsHighButton.")
	_setup_button_mappings()
	_populate_dropdowns()
	_connect_signals()
	load_settings()


## Refreshes localized dropdown labels while preserving active selections.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_populate_dropdowns()
		load_settings()


## Synchronizes all effect widgets with saved settings without emitting signals.
func load_settings() -> void:
	print("EffectsSection: Synchronizing effects UI with active configuration.")
	var raw_tonemap: Variant = GlobalSettings.get_setting(
		"Settings", "tonemap_mode", VideoConfig.DEFAULT_TONEMAP
	)
	var saved_tonemap: String = (
		raw_tonemap if raw_tonemap is String else VideoConfig.DEFAULT_TONEMAP
	)
	if not VideoConfig.TONEMAP_MODES.has(saved_tonemap):
		saved_tonemap = VideoConfig.DEFAULT_TONEMAP
	SettingsControlHelpers.select_dropdown_text(tonemap_options, saved_tonemap)

	var exp_val: float = GlobalSettings.get_setting_float(
		"Settings", "exposure", VideoConfig.DEFAULT_EXPOSURE
	)
	exposure_slider.set_value_no_signal(exp_val)
	exposure_line.text = "%.2f" % exp_val

	var deband_val: bool = GlobalSettings.get_setting_bool(
		"Settings", "debanding", VideoConfig.DEFAULT_DEBANDING
	)
	debanding_checkbox.set_pressed_no_signal(deband_val)

	var dof_enabled: bool = GlobalSettings.get_setting_bool(
		"Settings", "dof_enabled", VideoConfig.DEFAULT_DOF
	)
	var dof_amt: float = GlobalSettings.get_setting_float(
		"Settings", "dof_amount", VideoConfig.DEFAULT_DOF_AMOUNT
	)
	var effective_dof: float = dof_amt if dof_enabled else 0.0
	dof_slider.set_value_no_signal(effective_dof)
	dof_line.text = "%.2f" % effective_dof

	var mb_val: float = GlobalSettings.get_setting_float(
		"Settings", "motion_blur", VideoConfig.DEFAULT_MOTION_BLUR
	)
	motion_blur_slider.set_value_no_signal(mb_val)
	motion_blur_line.text = "%.2f" % mb_val

	var ld_enabled: bool = GlobalSettings.get_setting_bool(
		"Settings", "lens_dirt_enabled", VideoConfig.DEFAULT_LENS_DIRT
	)
	lens_dirt_checkbox.set_pressed_no_signal(ld_enabled)

	var ld_val: float = GlobalSettings.get_setting_float(
		"Settings", "lens_dirt_intensity", VideoConfig.DEFAULT_LENS_DIRT_INTENSITY
	)
	lens_dirt_slider.set_value_no_signal(ld_val)
	lens_dirt_line.text = "%.2f" % ld_val

	for row: Array in _get_effect_row_bindings():
		var mapping: Dictionary[String, Button] = row[0]
		var config_key: String = row[1]
		var default_tier: String = row[2]
		SettingsControlHelpers.sync_button_row(
			mapping, config_key, default_tier, VALID_EFFECT_TIERS, "Off"
		)


## Updates local effect widgets from a preset dictionary without emitting signals.
func apply_preset_dict(data: Dictionary) -> void:
	if data.has("tonemap_mode"):
		SettingsControlHelpers.select_dropdown_text(tonemap_options, str(data["tonemap_mode"]))
	if data.has("exposure"):
		var exp_v: float = VideoApplier._get_float(data, "exposure", 1.0)
		exposure_slider.set_value_no_signal(exp_v)
		exposure_line.text = "%.2f" % exp_v
	if data.has("debanding"):
		debanding_checkbox.set_pressed_no_signal(VideoApplier._get_bool(data, "debanding", true))

	if data.has("dof_amount") or data.has("dof_enabled"):
		var dof_on: bool = VideoApplier._get_bool(data, "dof_enabled", false)
		var dof_a: float = VideoApplier._get_float(
			data, "dof_amount", VideoConfig.DEFAULT_DOF_AMOUNT if dof_on else 0.0
		)
		var effective: float = dof_a if dof_on else 0.0
		dof_slider.set_value_no_signal(effective)
		dof_line.text = "%.2f" % effective

	if data.has("motion_blur"):
		var mb_v: float = VideoApplier._get_float(data, "motion_blur", 0.0)
		motion_blur_slider.set_value_no_signal(mb_v)
		motion_blur_line.text = "%.2f" % mb_v

	if data.has("lens_dirt_enabled"):
		lens_dirt_checkbox.set_pressed_no_signal(
			VideoApplier._get_bool(data, "lens_dirt_enabled", true)
		)
	if data.has("lens_dirt_intensity"):
		var ld_v: float = VideoApplier._get_float(
			data, "lens_dirt_intensity", VideoConfig.DEFAULT_LENS_DIRT_INTENSITY
		)
		lens_dirt_slider.set_value_no_signal(ld_v)
		lens_dirt_line.text = "%.2f" % ld_v

	for row: Array in _get_effect_row_bindings():
		var mapping: Dictionary[String, Button] = row[0]
		var config_key: String = row[1]
		if data.has(config_key):
			SettingsControlHelpers.set_group_button_silent(mapping, str(data[config_key]), "Off")


## Returns effect row bindings as [mapping, config_key, default_tier] tuples.
func _get_effect_row_bindings() -> Array[Array]:
	return [
		[_ssao_btn_map, "ssao", VideoConfig.DEFAULT_SSAO],
		[_ssi_btn_map, "ssi", VideoConfig.DEFAULT_SSI],
		[_ssr_btn_map, "ssr", VideoConfig.DEFAULT_SSR],
		[_sdfgi_btn_map, "sdfgi", VideoConfig.DEFAULT_SDFGI],
		[_fog_btn_map, "volumetric_fog", VideoConfig.DEFAULT_FOG],
		[_glow_btn_map, "glow", VideoConfig.DEFAULT_GLOW],
		[_clouds_btn_map, "clouds", VideoConfig.DEFAULT_CLOUDS],
	]


## Configures button group mappings for SSAO, SSIL, SSR, SDFGI, Fog, Glow, and Clouds rows.
func _setup_button_mappings() -> void:
	_ssao_btn_map = _init_tier_map(
		ssao_off_button, ssao_low_button, ssao_medium_button, ssao_high_button
	)
	_ssi_btn_map = _init_tier_map(
		ssi_off_button, ssi_low_button, ssi_medium_button, ssi_high_button
	)
	_ssr_btn_map = _init_tier_map(
		ssr_off_button, ssr_low_button, ssr_medium_button, ssr_high_button
	)
	_sdfgi_btn_map = _init_tier_map(
		sdfgi_off_button, sdfgi_low_button, sdfgi_medium_button, sdfgi_high_button
	)
	_fog_btn_map = _init_tier_map(
		fog_off_button, fog_low_button, fog_medium_button, fog_high_button
	)
	_glow_btn_map = _init_tier_map(
		glow_off_button, glow_low_button, glow_medium_button, glow_high_button
	)
	_clouds_btn_map = _init_tier_map(
		clouds_off_button, clouds_low_button, clouds_medium_button, clouds_high_button
	)


## Creates a tier-to-button map and binds its unified [ButtonGroup].
func _init_tier_map(
	off_btn: Button, low_btn: Button, med_btn: Button, high_btn: Button
) -> Dictionary[String, Button]:
	var mapping: Dictionary[String, Button] = {
		"Off": off_btn,
		"Low": low_btn,
		"Medium": med_btn,
		"High": high_btn,
	}
	SettingsControlHelpers.setup_button_group(mapping)
	return mapping


## Populates tonemapper dropdown options from [VideoConfig].
func _populate_dropdowns() -> void:
	tonemap_options.clear()
	for key: String in VideoConfig.TONEMAP_MODES.keys():
		tonemap_options.add_item(tr(key))
		tonemap_options.set_item_metadata(tonemap_options.get_item_count() - 1, key)


## Connects all effect buttons, checkboxes, dropdowns, and sliders.
func _connect_signals() -> void:
	tonemap_options.item_selected.connect(_on_tonemap_selected)
	debanding_checkbox.toggled.connect(_on_debanding_toggled)

	SettingsSliderBinder.bind_slider(
		exposure_slider,
		exposure_line,
		"exposure",
		0.5,
		2.0,
		SettingsSliderBinder.CommitMode.IMMEDIATE_CALLBACK,
		"Settings",
		false,
		0.05,
		func(val: float) -> void: _commit_effect_value("exposure", val)
	)
	SettingsSliderBinder.bind_slider(
		dof_slider,
		dof_line,
		"dof_amount",
		0.0,
		0.5,
		SettingsSliderBinder.CommitMode.IMMEDIATE_CALLBACK,
		"Settings",
		false,
		0.01,
		_commit_dof_value
	)
	SettingsSliderBinder.bind_slider(
		motion_blur_slider,
		motion_blur_line,
		"motion_blur",
		0.0,
		1.5,
		SettingsSliderBinder.CommitMode.IMMEDIATE_CALLBACK,
		"Settings",
		false,
		0.05,
		func(val: float) -> void: _commit_effect_value("motion_blur", val)
	)
	lens_dirt_checkbox.toggled.connect(_on_lens_dirt_toggled)
	SettingsSliderBinder.bind_slider(
		lens_dirt_slider,
		lens_dirt_line,
		"lens_dirt_intensity",
		0.0,
		1.0,
		SettingsSliderBinder.CommitMode.IMMEDIATE_CALLBACK,
		"Settings",
		false,
		0.01,
		func(val: float) -> void: _commit_effect_value("lens_dirt_intensity", val)
	)

	for row: Array in _get_effect_row_bindings():
		var mapping: Dictionary[String, Button] = row[0]
		var config_key: String = row[1]
		SettingsControlHelpers.connect_button_row(mapping, config_key, _on_effect_button_pressed)


## Commits a scalar effect setting directly to [GraphicsManager].
func _commit_effect_value(key: String, val: float) -> void:
	GraphicsManager.set_setting(key, val)
	effects_settings_changed.emit()


## Commits DoF amount and enabled state directly to [GraphicsManager].
func _commit_dof_value(amt: float) -> void:
	var is_active: bool = amt > 0.005
	GraphicsManager.set_setting("dof_enabled", is_active, false)
	GraphicsManager.set_setting("dof_amount", amt, true)
	effects_settings_changed.emit()


## Handles tonemapper dropdown selection.
func _on_tonemap_selected(index: int) -> void:
	var label: String = SettingsControlHelpers.get_dropdown_canonical_value(tonemap_options, index)
	print("EffectsSection: Player selected tonemap mode -> ", label)
	GraphicsManager.set_setting("tonemap_mode", label)
	effects_settings_changed.emit()


## Handles color debanding checkbox toggle.
func _on_debanding_toggled(toggled_on: bool) -> void:
	print("EffectsSection: Player toggled debanding -> ", toggled_on)
	GraphicsManager.set_setting("debanding", toggled_on)
	effects_settings_changed.emit()


## Handles lens dirt checkbox toggle.
func _on_lens_dirt_toggled(toggled_on: bool) -> void:
	print("EffectsSection: Player toggled lens dirt -> ", toggled_on)
	GraphicsManager.set_setting("lens_dirt_enabled", toggled_on)
	effects_settings_changed.emit()


## Handles effect tier button selection.
func _on_effect_button_pressed(config_key: String, mode_key: String) -> void:
	print("EffectsSection: Player selected ", config_key, " -> ", mode_key)
	GraphicsManager.set_setting(config_key, mode_key)
	effects_settings_changed.emit()
