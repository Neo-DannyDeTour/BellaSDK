## Controls graphics presets, shadow quality, distances, scaling, anti-aliasing, and LOD.
class_name QualitySection
extends VBoxContainer

## Emitted when the player selects a master quality preset ("Low", "Medium", "High", "Ultra").
signal preset_changed(preset_name: String)

## Emitted when any individual quality setting is adjusted.
signal quality_settings_changed

## Map associating master preset names with their toggle buttons.
var _preset_btn_map: Dictionary[String, Button] = {}

## Map associating shadow quality tier names with their toggle buttons.
var _shadow_btn_map: Dictionary[String, Button] = {}

## Map associating shadow filter tier names with their toggle buttons.
var _shadow_filter_btn_map: Dictionary[String, Button] = {}

## Map associating texture filter mode names with their toggle buttons.
var _texture_filter_btn_map: Dictionary[String, Button] = {}

## Map associating FSR 2 mode names with their toggle buttons.
var _fsr_btn_map: Dictionary[String, Button] = {}

## Preset "Low" toggle [Button].
@onready var preset_low_button: Button = %PresetLowButton

## Preset "Medium" toggle [Button].
@onready var preset_medium_button: Button = %PresetMediumButton

## Preset "High" toggle [Button].
@onready var preset_high_button: Button = %PresetHighButton

## Preset "Ultra" toggle [Button].
@onready var preset_ultra_button: Button = %PresetUltraButton

## Shadow quality "Off" toggle [Button].
@onready var shadow_off_button: Button = %ShadowOffButton

## Shadow quality "Low" toggle [Button].
@onready var shadow_low_button: Button = %ShadowLowButton

## Shadow quality "Medium" toggle [Button].
@onready var shadow_medium_button: Button = %ShadowMediumButton

## Shadow quality "High" toggle [Button].
@onready var shadow_high_button: Button = %ShadowHighButton

## Dynamic light shadow casting toggle [CheckBox].
@onready var dynamic_shadows_checkbox: CheckBox = %DynamicShadowsCheckBox

## Screen-space contact shadows toggle [CheckBox].
@onready var contact_shadows_checkbox: CheckBox = %ContactShadowsCheckBox

## Shadow filter "Hard" toggle [Button].
@onready var shadow_filter_hard_button: Button = %ShadowFilterHardButton

## Shadow filter "Soft Low" toggle [Button].
@onready var shadow_filter_low_button: Button = %ShadowFilterLowButton

## Shadow filter "Soft Medium" toggle [Button].
@onready var shadow_filter_medium_button: Button = %ShadowFilterMediumButton

## Shadow filter "Soft High" toggle [Button].
@onready var shadow_filter_high_button: Button = %ShadowFilterHighButton

## Positional shadow distance numerical input [LineEdit].
@onready var pos_dist_line: LineEdit = %PositionalShadowDistanceLine

## Positional shadow distance [HSlider].
@onready var pos_dist_slider: HSlider = %PositionalShadowDistanceSlider

## Directional shadow distance numerical input [LineEdit].
@onready var dir_dist_line: LineEdit = %DirectionalShadowDistanceLine

## Directional shadow distance [HSlider].
@onready var dir_dist_slider: HSlider = %DirectionalShadowDistanceSlider

## Occlusion culling toggle [CheckBox].
@onready var occlusion_checkbox: CheckBox = %OcclusionCullingCheckBox

## Variable Rate Shading mode [OptionButton].
@onready var vrs_options: OptionButton = %VRSOptionButton

## Texture filter "Nearest" toggle [Button].
@onready var tex_filter_nearest_button: Button = %TexFilterNearestButton

## Texture filter "Linear" toggle [Button].
@onready var tex_filter_linear_button: Button = %TexFilterLinearButton

## Texture filter "Linear Mipmap" toggle [Button].
@onready var tex_filter_lin_mip_button: Button = %TexFilterLinMipButton

## Texture filter "Nearest Mipmap" toggle [Button].
@onready var tex_filter_near_mip_button: Button = %TexFilterNearMipButton

## 3D resolution scale numerical input [LineEdit].
@onready var res_scale_line: LineEdit = %ResolutionScaleLine

## 3D resolution scale [HSlider].
@onready var res_scale_slider: HSlider = %ResolutionScaleSlider

## Anti-aliasing mode [OptionButton].
@onready var aa_options: OptionButton = %AAOptionButton

## FSR "Native" toggle [Button].
@onready var fsr_native_button: Button = %FSRNativeButton

## FSR "Quality" toggle [Button].
@onready var fsr_quality_button: Button = %FSRQualityButton

## FSR "Balanced" toggle [Button].
@onready var fsr_balanced_button: Button = %FSRBalancedButton

## FSR "Performance" toggle [Button].
@onready var fsr_perf_button: Button = %FSRPerfButton

## Anisotropic filtering level [OptionButton].
@onready var anisotropy_options: OptionButton = %AnisotropyOptionButton

## Mesh LOD threshold [HSlider].
@onready var mesh_lod_slider: HSlider = %MeshLODSlider

## Mesh LOD threshold numerical input [LineEdit].
@onready var mesh_lod_line: LineEdit = %MeshLODLine


## Initializes quality button groups, dropdowns, and live signal bindings.
func _ready() -> void:
	print("QualitySection: Initializing quality settings UI.")
	set_process(false)
	set_physics_process(false)
	_setup_button_mappings()
	_populate_dropdowns()
	_connect_signals()
	load_settings()


## Refreshes localized dropdown labels while preserving active selections.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_populate_dropdowns()
		load_settings()


## Synchronizes all quality widgets with saved settings without emitting signals.
func load_settings() -> void:
	print("QualitySection: Synchronizing quality UI with active configuration.")
	SettingsControlHelpers.sync_button_row(_preset_btn_map, "preset", VideoConfig.DEFAULT_PRESET)
	SettingsControlHelpers.sync_button_row(
		_shadow_btn_map, "shadow_quality", VideoConfig.DEFAULT_SHADOW_QUALITY
	)
	SettingsControlHelpers.sync_button_row(
		_shadow_filter_btn_map, "shadow_filter", VideoConfig.DEFAULT_SHADOW_FILTER
	)
	SettingsControlHelpers.sync_button_row(
		_texture_filter_btn_map, "texture_filter", VideoConfig.DEFAULT_TEXTURE_FILTER
	)
	SettingsControlHelpers.sync_button_row(_fsr_btn_map, "fsr_mode", VideoConfig.DEFAULT_FSR_MODE)

	var dyn_shadows: bool = GlobalSettings.get_setting_bool(
		"Settings", "dynamic_light_shadows", VideoConfig.DEFAULT_DYNAMIC_LIGHT_SHADOWS
	)
	dynamic_shadows_checkbox.set_pressed_no_signal(dyn_shadows)

	var contact_shadows: bool = GlobalSettings.get_setting_bool(
		"Settings", "contact_shadows", VideoConfig.DEFAULT_CONTACT_SHADOWS
	)
	contact_shadows_checkbox.set_pressed_no_signal(contact_shadows)

	var p_dist: float = GlobalSettings.get_setting_float(
		"Settings", "positional_shadow_distance", VideoConfig.DEFAULT_POSITIONAL_SHADOW_DISTANCE
	)
	pos_dist_slider.set_value_no_signal(p_dist)
	pos_dist_line.text = str(int(p_dist))

	var d_dist: float = GlobalSettings.get_setting_float(
		"Settings", "directional_shadow_distance", VideoConfig.DEFAULT_DIRECTIONAL_SHADOW_DISTANCE
	)
	dir_dist_slider.set_value_no_signal(d_dist)
	dir_dist_line.text = str(int(d_dist))

	var occ_cull: bool = GlobalSettings.get_setting_bool(
		"Settings", "occlusion_culling", VideoConfig.DEFAULT_OCCLUSION_CULLING
	)
	occlusion_checkbox.set_pressed_no_signal(occ_cull)

	var raw_vrs: Variant = GlobalSettings.get_setting(
		"Settings", "vrs_mode", VideoConfig.DEFAULT_VRS_MODE
	)
	var vrs_str: String = raw_vrs if raw_vrs is String else VideoConfig.DEFAULT_VRS_MODE
	SettingsControlHelpers.select_dropdown_text(vrs_options, vrs_str)

	var r_scale: float = GlobalSettings.get_setting_float(
		"Settings", "resolution_scale", VideoConfig.DEFAULT_RESOLUTION_SCALE
	)
	res_scale_slider.set_value_no_signal(r_scale)
	res_scale_line.text = "%.1f" % r_scale

	var raw_aa: Variant = GlobalSettings.get_setting(
		"Settings", "aa_mode", VideoConfig.DEFAULT_AA_MODE
	)
	var aa_str: String = raw_aa if raw_aa is String else VideoConfig.DEFAULT_AA_MODE
	SettingsControlHelpers.select_dropdown_text(aa_options, aa_str)

	var raw_aniso: Variant = GlobalSettings.get_setting(
		"Settings", "anisotropy", VideoConfig.DEFAULT_ANISOTROPY
	)
	var aniso_str: String = raw_aniso if raw_aniso is String else VideoConfig.DEFAULT_ANISOTROPY
	SettingsControlHelpers.select_dropdown_text(anisotropy_options, aniso_str)

	var lod: float = GlobalSettings.get_setting_float(
		"Settings", "mesh_lod_threshold", VideoConfig.DEFAULT_MESH_LOD
	)
	mesh_lod_slider.set_value_no_signal(lod)
	mesh_lod_line.text = "%.2f" % lod


## Updates local quality widgets from a preset dictionary without emitting signals.
func apply_preset_dict(data: Dictionary) -> void:
	if data.has("preset"):
		SettingsControlHelpers.set_group_button_silent(_preset_btn_map, str(data["preset"]))
	if data.has("shadow_quality"):
		SettingsControlHelpers.set_group_button_silent(_shadow_btn_map, str(data["shadow_quality"]))
	if data.has("dynamic_light_shadows"):
		dynamic_shadows_checkbox.set_pressed_no_signal(
			VideoApplier._get_bool(data, "dynamic_light_shadows", true)
		)
	if data.has("contact_shadows"):
		contact_shadows_checkbox.set_pressed_no_signal(
			VideoApplier._get_bool(data, "contact_shadows", VideoConfig.DEFAULT_CONTACT_SHADOWS)
		)
	if data.has("shadow_filter"):
		SettingsControlHelpers.set_group_button_silent(
			_shadow_filter_btn_map, str(data["shadow_filter"])
		)
	if data.has("positional_shadow_distance"):
		var p_d: float = VideoApplier._get_float(data, "positional_shadow_distance", 32.0)
		pos_dist_slider.set_value_no_signal(p_d)
		pos_dist_line.text = str(int(p_d))
	if data.has("directional_shadow_distance"):
		var d_d: float = VideoApplier._get_float(data, "directional_shadow_distance", 64.0)
		dir_dist_slider.set_value_no_signal(d_d)
		dir_dist_line.text = str(int(d_d))
	if data.has("occlusion_culling"):
		occlusion_checkbox.set_pressed_no_signal(
			VideoApplier._get_bool(data, "occlusion_culling", true)
		)
	if data.has("vrs_mode"):
		SettingsControlHelpers.select_dropdown_text(vrs_options, str(data["vrs_mode"]))
	if data.has("texture_filter"):
		SettingsControlHelpers.set_group_button_silent(
			_texture_filter_btn_map, str(data["texture_filter"])
		)
	if data.has("fsr_mode"):
		SettingsControlHelpers.set_group_button_silent(_fsr_btn_map, str(data["fsr_mode"]))
	if data.has("resolution_scale"):
		var r_s: float = VideoApplier._get_float(data, "resolution_scale", 1.0)
		res_scale_slider.set_value_no_signal(r_s)
		res_scale_line.text = "%.1f" % r_s
	if data.has("mesh_lod_threshold"):
		var lod_v: float = VideoApplier._get_float(data, "mesh_lod_threshold", 4.0)
		mesh_lod_slider.set_value_no_signal(lod_v)
		mesh_lod_line.text = "%.2f" % lod_v


## Configures button group mappings for preset, shadow, texture filter, and FSR rows.
func _setup_button_mappings() -> void:
	_preset_btn_map = _init_button_map(
		{
			"Low": preset_low_button,
			"Medium": preset_medium_button,
			"High": preset_high_button,
			"Ultra": preset_ultra_button,
		}
	)
	_shadow_btn_map = _init_button_map(
		{
			"Off": shadow_off_button,
			"Low (Fast)": shadow_low_button,
			"Medium": shadow_medium_button,
			"High (Smooth)": shadow_high_button,
		}
	)
	_shadow_filter_btn_map = _init_button_map(
		{
			"Hard (Fast)": shadow_filter_hard_button,
			"Soft Low": shadow_filter_low_button,
			"Soft Medium": shadow_filter_medium_button,
			"Soft High": shadow_filter_high_button,
		}
	)
	_texture_filter_btn_map = _init_button_map(
		{
			"Nearest": tex_filter_nearest_button,
			"Linear": tex_filter_linear_button,
			"Linear Mipmap": tex_filter_lin_mip_button,
			"Nearest Mipmap": tex_filter_near_mip_button,
		}
	)
	_fsr_btn_map = _init_button_map(
		{
			"Disabled (Native)": fsr_native_button,
			"Quality": fsr_quality_button,
			"Balanced": fsr_balanced_button,
			"Performance": fsr_perf_button,
		}
	)


## Binds a unified [ButtonGroup] to a label-to-button mapping and returns it.
func _init_button_map(mapping: Dictionary[String, Button]) -> Dictionary[String, Button]:
	SettingsControlHelpers.setup_button_group(mapping)
	return mapping


## Populates VRS, AA, and Anisotropy dropdown menus from [VideoConfig].
func _populate_dropdowns() -> void:
	vrs_options.clear()
	for key: String in VideoConfig.VRS_MODES.keys():
		vrs_options.add_item(tr(key))
		vrs_options.set_item_metadata(vrs_options.get_item_count() - 1, key)

	aa_options.clear()
	for key: String in VideoConfig.AA_MODES.keys():
		aa_options.add_item(tr(key))
		aa_options.set_item_metadata(aa_options.get_item_count() - 1, key)

	anisotropy_options.clear()
	for key: String in VideoConfig.ANISOTROPY_LEVELS.keys():
		anisotropy_options.add_item(tr(key))
		anisotropy_options.set_item_metadata(anisotropy_options.get_item_count() - 1, key)


## Connects all quality buttons, checkboxes, dropdowns, and sliders.
func _connect_signals() -> void:
	for preset_name: String in _preset_btn_map.keys():
		var btn: Button = _preset_btn_map[preset_name]
		if is_instance_valid(btn):
			btn.pressed.connect(_on_preset_pressed.bind(preset_name))

	SettingsControlHelpers.connect_button_row(
		_shadow_btn_map, "shadow_quality", _on_quality_button_pressed
	)
	SettingsControlHelpers.connect_button_row(
		_shadow_filter_btn_map, "shadow_filter", _on_quality_button_pressed
	)
	SettingsControlHelpers.connect_button_row(
		_texture_filter_btn_map, "texture_filter", _on_quality_button_pressed
	)
	SettingsControlHelpers.connect_button_row(_fsr_btn_map, "fsr_mode", _on_quality_button_pressed)

	dynamic_shadows_checkbox.toggled.connect(_on_dynamic_shadows_toggled)
	contact_shadows_checkbox.toggled.connect(_on_contact_shadows_toggled)
	occlusion_checkbox.toggled.connect(_on_occlusion_toggled)
	vrs_options.item_selected.connect(_on_vrs_selected)
	aa_options.item_selected.connect(_on_aa_selected)
	anisotropy_options.item_selected.connect(_on_anisotropy_selected)

	SettingsSliderBinder.bind_slider(
		pos_dist_slider,
		pos_dist_line,
		"positional_shadow_distance",
		16.0,
		40.0,
		SettingsSliderBinder.CommitMode.IMMEDIATE_CALLBACK,
		"Settings",
		true,
		1.0,
		func(val: float) -> void: _commit_slider_value("positional_shadow_distance", val)
	)
	SettingsSliderBinder.bind_slider(
		dir_dist_slider,
		dir_dist_line,
		"directional_shadow_distance",
		32.0,
		80.0,
		SettingsSliderBinder.CommitMode.IMMEDIATE_CALLBACK,
		"Settings",
		true,
		1.0,
		func(val: float) -> void: _commit_slider_value("directional_shadow_distance", val)
	)
	SettingsSliderBinder.bind_slider(
		res_scale_slider,
		res_scale_line,
		"resolution_scale",
		0.5,
		1.0,
		SettingsSliderBinder.CommitMode.IMMEDIATE_CALLBACK,
		"Settings",
		false,
		0.1,
		func(val: float) -> void: _commit_slider_value("resolution_scale", val)
	)
	SettingsSliderBinder.bind_slider(
		mesh_lod_slider,
		mesh_lod_line,
		"mesh_lod_threshold",
		1.0,
		32.0,
		SettingsSliderBinder.CommitMode.IMMEDIATE_CALLBACK,
		"Settings",
		false,
		0.5,
		func(val: float) -> void: _commit_slider_value("mesh_lod_threshold", val)
	)


## Commits a slider value directly to [GraphicsManager] for synchronous feedback.
func _commit_slider_value(key: String, val: float) -> void:
	GraphicsManager.set_setting(key, val)
	if key == "resolution_scale":
		var matched_fsr: String = ""
		for mode: String in VideoConfig.FSR_MODES.keys():
			if is_equal_approx(VideoConfig.FSR_MODES[mode], val):
				matched_fsr = mode
				break
		if not matched_fsr.is_empty():
			SettingsControlHelpers.set_group_button_silent(_fsr_btn_map, matched_fsr)
			GraphicsManager.set_setting("fsr_mode", matched_fsr, false)
	quality_settings_changed.emit()


## Handles master quality preset button selection.
func _on_preset_pressed(preset_name: String) -> void:
	print("QualitySection: Player selected preset -> ", preset_name)
	SettingsControlHelpers.set_group_button_silent(_preset_btn_map, preset_name)
	preset_changed.emit(preset_name)


## Handles quality button row selection.
func _on_quality_button_pressed(config_key: String, mode_key: String) -> void:
	print("QualitySection: Player selected ", config_key, " -> ", mode_key)
	GraphicsManager.set_setting(config_key, mode_key)
	if config_key == "fsr_mode":
		var raw_scale: Variant = VideoConfig.FSR_MODES.get(mode_key, 1.0)
		var target_scale: float = raw_scale if raw_scale is float else 1.0
		res_scale_slider.set_value_no_signal(target_scale)
		res_scale_line.text = "%.1f" % target_scale
		GraphicsManager.set_setting("resolution_scale", target_scale)
	quality_settings_changed.emit()


## Handles dynamic light shadows checkbox toggle.
func _on_dynamic_shadows_toggled(toggled_on: bool) -> void:
	print("QualitySection: Player toggled dynamic shadows -> ", toggled_on)
	GraphicsManager.set_setting("dynamic_light_shadows", toggled_on)
	quality_settings_changed.emit()


## Handles screen-space contact shadows checkbox toggle.
func _on_contact_shadows_toggled(toggled_on: bool) -> void:
	print("QualitySection: Player toggled contact shadows -> ", toggled_on)
	GraphicsManager.set_setting("contact_shadows", toggled_on)
	quality_settings_changed.emit()


## Handles occlusion culling checkbox toggle.
func _on_occlusion_toggled(toggled_on: bool) -> void:
	print("QualitySection: Player toggled occlusion culling -> ", toggled_on)
	GraphicsManager.set_setting("occlusion_culling", toggled_on)
	quality_settings_changed.emit()


## Handles Variable Rate Shading dropdown selection.
func _on_vrs_selected(index: int) -> void:
	var label: String = SettingsControlHelpers.get_dropdown_canonical_value(vrs_options, index)
	print("QualitySection: Player selected VRS mode -> ", label)
	GraphicsManager.set_setting("vrs_mode", label)
	quality_settings_changed.emit()


## Handles Anti-Aliasing dropdown selection.
func _on_aa_selected(index: int) -> void:
	var label: String = SettingsControlHelpers.get_dropdown_canonical_value(aa_options, index)
	print("QualitySection: Player selected AA mode -> ", label)
	GraphicsManager.set_setting("aa_mode", label)
	quality_settings_changed.emit()


## Handles Anisotropic Filtering dropdown selection.
func _on_anisotropy_selected(index: int) -> void:
	var label: String = SettingsControlHelpers.get_dropdown_canonical_value(
		anisotropy_options, index
	)
	print("QualitySection: Player selected anisotropy -> ", label)
	GraphicsManager.set_setting("anisotropy", label)
	quality_settings_changed.emit()
