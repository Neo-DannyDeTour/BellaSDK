## Coordinates gameplay preferences, mirrored motion toggles, and locale switches.
class_name GameplayPanel
extends Panel

## Sequential ISO language code list corresponding to dropdown option items.
const SUPPORTED_LOCALES: Array[String] = ["en", "es", "ru"]

## Dropdown menu for picking game difficulty.
@onready var difficulty_option: OptionButton = get_node_or_null("%DifficultyOption")

## Dropdown menu for picking language.
@onready var language_option: OptionButton = %LanguageOption

## Dropdown menu for picking matchmaking region.
@onready var region_option: OptionButton = get_node_or_null("%RegionOption")

## CheckButton for developer godmode toggle.
@onready var godmode_toggle: CheckButton = %GodmodeToggle

## GridContainer wrapping debug commands for production hiding.
@onready var section_debug: GridContainer = %SectionDebug

## CheckButton for introductory tutorials.
@onready var tutorials_toggle: CheckButton = %TutorialsToggle

## CheckButton for floating item prompts.
@onready var item_prompts_toggle: CheckButton = %ItemPromptsCheckbox

## CheckButton for camera headbobbing.
@onready var headbob_toggle: CheckButton = %HeadbobCheckbox

## CheckButton for screen center crosshair.
@onready var crosshair_toggle: CheckButton = %CrosshairCheckbox

## CheckButton for instant weapon switching vs preview-then-confirm.
@onready var fast_weapon_switch_toggle: CheckButton = %FastWeaponSwitchCheckbox

## CheckButton for reducing motion sickness.
@onready var reduce_motion_toggle: CheckButton = %ReduceMotionCheckbox

## CheckButton for enabling developer console access.
@onready var developer_console_toggle: CheckButton = %DeveloperConsoleCheckbox

## Flag indicating whether debug features are available.
var is_debug_allowed: bool = OS.has_feature("debug")


## Initializes UI widgets, applies saved settings, and binds listener signals.
func _ready() -> void:
	print("GameplayPanel: Initializing panel.")
	if not is_debug_allowed and is_instance_valid(section_debug):
		section_debug.hide()

	_setup_difficulty_options()
	_setup_language_options()
	_load_preferences()
	_connect_signals()


## Refreshes localized dropdown entries when the active locale changes.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		_refresh_difficulty_option_labels()


## Disconnects live settings listeners on tree exit.
func _exit_tree() -> void:
	if is_instance_valid(GlobalSettings):
		if GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.disconnect(_on_setting_changed)


## Populates difficulty dropdown items in order (Easy, Normal, Hard).
func _setup_difficulty_options() -> void:
	print("GameplayPanel: Populating difficulty options.")
	if not is_instance_valid(difficulty_option):
		return
	difficulty_option.clear()
	difficulty_option.add_item(tr("DIFFICULTY_EASY"), DifficultyConfig.DIFFICULTY_EASY)
	difficulty_option.add_item(tr("DIFFICULTY_NORMAL"), DifficultyConfig.DIFFICULTY_NORMAL)
	difficulty_option.add_item(tr("DIFFICULTY_HARD"), DifficultyConfig.DIFFICULTY_HARD)


## Updates localized text for existing difficulty dropdown items while preserving selection.
func _refresh_difficulty_option_labels() -> void:
	if not is_instance_valid(difficulty_option) or difficulty_option.item_count < 3:
		return
	difficulty_option.set_item_text(DifficultyConfig.DIFFICULTY_EASY, tr("DIFFICULTY_EASY"))
	difficulty_option.set_item_text(DifficultyConfig.DIFFICULTY_NORMAL, tr("DIFFICULTY_NORMAL"))
	difficulty_option.set_item_text(DifficultyConfig.DIFFICULTY_HARD, tr("DIFFICULTY_HARD"))


## Populates language dropdown items in order.
func _setup_language_options() -> void:
	print("GameplayPanel: Populating languages.")
	if not is_instance_valid(language_option):
		return
	language_option.clear()
	language_option.add_item("English", 0)
	language_option.add_item("Español", 1)
	language_option.add_item("Русский", 2)


## Loads stored settings from disk into UI widgets.
func _load_preferences() -> void:
	print("GameplayPanel: Restoring saved preferences.")
	if is_instance_valid(item_prompts_toggle):
		var show_p: bool = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_GAMEPLAY,
			SettingsSchema.KEY_SHOW_ITEM_PROMPTS,
			SettingsSchema.DEFAULT_SHOW_ITEM_PROMPTS
		)
		item_prompts_toggle.set_pressed_no_signal(show_p)

	if is_instance_valid(tutorials_toggle):
		var tuts: bool = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_GAMEPLAY,
			SettingsSchema.KEY_SHOW_TUTORIALS,
			SettingsSchema.DEFAULT_SHOW_TUTORIALS
		)
		tutorials_toggle.set_pressed_no_signal(tuts)

	if is_instance_valid(headbob_toggle):
		var hb: bool = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_GAMEPLAY,
			SettingsSchema.KEY_HEADBOB_ENABLED,
			SettingsSchema.DEFAULT_HEADBOB_ENABLED
		)
		headbob_toggle.set_pressed_no_signal(hb)

	if is_instance_valid(crosshair_toggle):
		var ch: bool = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_GAMEPLAY,
			SettingsSchema.KEY_CROSSHAIR_ENABLED,
			SettingsSchema.DEFAULT_CROSSHAIR_ENABLED
		)
		crosshair_toggle.set_pressed_no_signal(ch)

	if is_instance_valid(fast_weapon_switch_toggle):
		var fws: bool = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_GAMEPLAY,
			SettingsSchema.KEY_FAST_WEAPON_SWITCH,
			SettingsSchema.DEFAULT_FAST_WEAPON_SWITCH
		)
		fast_weapon_switch_toggle.set_pressed_no_signal(fws)

	if is_instance_valid(reduce_motion_toggle):
		var rm: bool = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_REDUCE_MOTION,
			SettingsSchema.DEFAULT_REDUCE_MOTION
		)
		reduce_motion_toggle.set_pressed_no_signal(rm)

	if is_instance_valid(developer_console_toggle):
		var dev_console: bool = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_GAMEPLAY,
			SettingsSchema.KEY_DEVELOPER_CONSOLE,
			SettingsSchema.DEFAULT_DEVELOPER_CONSOLE
		)
		developer_console_toggle.set_pressed_no_signal(dev_console)

	if is_instance_valid(difficulty_option):
		var diff_idx: int = DifficultyConfig.normalize_difficulty(
			GlobalSettings.get_setting_int(
				SettingsSchema.SECTION_GAMEPLAY,
				SettingsSchema.KEY_DIFFICULTY,
				SettingsSchema.DEFAULT_DIFFICULTY
			)
		)
		difficulty_option.selected = diff_idx

	if is_instance_valid(language_option):
		var lang_idx: int = GlobalSettings.get_setting_int(
			SettingsSchema.SECTION_GAMEPLAY,
			SettingsSchema.KEY_LANGUAGE,
			SettingsSchema.DEFAULT_LANGUAGE
		)
		language_option.selected = lang_idx
		_apply_language(lang_idx)

	if is_instance_valid(region_option) and region_option.visible:
		var reg_idx: int = GlobalSettings.get_setting_int(
			SettingsSchema.SECTION_GAMEPLAY,
			SettingsSchema.KEY_REGION,
			SettingsSchema.DEFAULT_REGION
		)
		region_option.selected = reg_idx


## Connects all control signals to local handlers.
func _connect_signals() -> void:
	print("GameplayPanel: Connecting UI signals.")
	if is_instance_valid(difficulty_option):
		difficulty_option.item_selected.connect(_on_difficulty_selected)
	if is_instance_valid(godmode_toggle):
		godmode_toggle.toggled.connect(_on_godmode_toggled)
	if is_instance_valid(tutorials_toggle):
		tutorials_toggle.toggled.connect(_on_tutorials_toggled)
	if is_instance_valid(item_prompts_toggle):
		item_prompts_toggle.toggled.connect(_on_item_prompts_toggled)
	if is_instance_valid(headbob_toggle):
		headbob_toggle.toggled.connect(_on_headbob_toggled)
	if is_instance_valid(crosshair_toggle):
		crosshair_toggle.toggled.connect(_on_crosshair_toggled)
	if is_instance_valid(fast_weapon_switch_toggle):
		fast_weapon_switch_toggle.toggled.connect(_on_fast_weapon_switch_toggled)
	if is_instance_valid(reduce_motion_toggle):
		reduce_motion_toggle.toggled.connect(_on_reduce_motion_toggled)
	if is_instance_valid(developer_console_toggle):
		developer_console_toggle.toggled.connect(_on_developer_console_toggled)
	if is_instance_valid(language_option):
		language_option.item_selected.connect(_on_language_selected)
	if is_instance_valid(region_option) and region_option.visible:
		region_option.item_selected.connect(_on_region_selected)
	if is_instance_valid(GlobalSettings):
		if not GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.connect(_on_setting_changed)


## Applies locale code using [GlobalSettings] and [TranslationServer].
func _apply_language(index: int) -> void:
	print("GameplayPanel: Applying locale index -> ", index)
	if is_instance_valid(GlobalSettings):
		GlobalSettings.apply_locale_by_index(index)
	elif index >= 0 and index < SUPPORTED_LOCALES.size():
		SettingsBootApplier.apply_locale_value(index)


## Handles difficulty option selection.
func _on_difficulty_selected(index: int) -> void:
	var normalized: int = DifficultyConfig.normalize_difficulty(index)
	print("GameplayPanel: Difficulty changed -> ", normalized)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_DIFFICULTY, normalized
	)


## Handles godmode toggle state changes.
func _on_godmode_toggled(button_pressed: bool) -> void:
	print("GameplayPanel: Godmode changed -> ", button_pressed)
	if not is_debug_allowed:
		return
	if is_instance_valid(Events):
		Events.set("is_godmode", button_pressed)


## Handles tutorial visibility changes.
func _on_tutorials_toggled(button_pressed: bool) -> void:
	print("GameplayPanel: Tutorials changed -> ", button_pressed)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_SHOW_TUTORIALS, button_pressed
	)


## Handles item prompt visibility changes.
func _on_item_prompts_toggled(button_pressed: bool) -> void:
	print("GameplayPanel: Item prompts changed -> ", button_pressed)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_SHOW_ITEM_PROMPTS, button_pressed
	)
	if is_instance_valid(Events):
		Events.item_prompts_toggled.emit(button_pressed)


## Handles camera headbob toggle state changes.
func _on_headbob_toggled(button_pressed: bool) -> void:
	print("GameplayPanel: Headbob changed -> ", button_pressed)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_HEADBOB_ENABLED, button_pressed
	)


## Handles crosshair toggle state changes.
func _on_crosshair_toggled(button_pressed: bool) -> void:
	print("GameplayPanel: Crosshair changed -> ", button_pressed)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_CROSSHAIR_ENABLED, button_pressed
	)


## Handles fast weapon switch toggle state changes.
func _on_fast_weapon_switch_toggled(button_pressed: bool) -> void:
	print("GameplayPanel: Fast weapon switch changed -> ", button_pressed)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_FAST_WEAPON_SWITCH, button_pressed
	)


## Handles motion reduction toggle state changes.
func _on_reduce_motion_toggled(button_pressed: bool) -> void:
	print("GameplayPanel: Reduce motion changed -> ", button_pressed)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_REDUCE_MOTION, button_pressed
	)
	if is_instance_valid(Events):
		Events.reduce_motion_toggled.emit(button_pressed)


## Handles developer console access toggle state changes.
func _on_developer_console_toggled(button_pressed: bool) -> void:
	print("GameplayPanel: Developer console changed -> ", button_pressed)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_DEVELOPER_CONSOLE, button_pressed
	)


## Handles localization language selection.
func _on_language_selected(index: int) -> void:
	print("GameplayPanel: Language selected -> ", index)
	_apply_language(index)
	GlobalSettings.save_setting(SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_LANGUAGE, index)


## Handles matchmaking region selection.
func _on_region_selected(index: int) -> void:
	print("GameplayPanel: Region selected -> ", index)
	GlobalSettings.save_setting(SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_REGION, index)


## Synchronizes mirrored gameplay controls when changed externally.
func _on_setting_changed(section: String, key: String, value: Variant) -> void:
	if section == SettingsSchema.SECTION_GAMEPLAY:
		if key == SettingsSchema.KEY_HEADBOB_ENABLED and value is bool:
			var hb: bool = value as bool
			if is_instance_valid(headbob_toggle) and headbob_toggle.button_pressed != hb:
				headbob_toggle.set_pressed_no_signal(hb)
		elif key == SettingsSchema.KEY_CROSSHAIR_ENABLED and value is bool:
			var ch: bool = value as bool
			if is_instance_valid(crosshair_toggle) and crosshair_toggle.button_pressed != ch:
				crosshair_toggle.set_pressed_no_signal(ch)
		elif key == SettingsSchema.KEY_SHOW_TUTORIALS and value is bool:
			var show_tuts: bool = value as bool
			if is_instance_valid(tutorials_toggle) and tutorials_toggle.button_pressed != show_tuts:
				tutorials_toggle.set_pressed_no_signal(show_tuts)
		elif key == SettingsSchema.KEY_FAST_WEAPON_SWITCH and value is bool:
			var fws: bool = value as bool
			if (
				is_instance_valid(fast_weapon_switch_toggle)
				and fast_weapon_switch_toggle.button_pressed != fws
			):
				fast_weapon_switch_toggle.set_pressed_no_signal(fws)
		elif key == SettingsSchema.KEY_DIFFICULTY and value is int:
			var diff_idx: int = DifficultyConfig.normalize_difficulty(value as int)
			if is_instance_valid(difficulty_option) and difficulty_option.selected != diff_idx:
				difficulty_option.selected = diff_idx
		elif key == SettingsSchema.KEY_LANGUAGE and value is int:
			var lang_idx: int = value as int
			if is_instance_valid(language_option) and language_option.selected != lang_idx:
				language_option.selected = lang_idx
		elif key == SettingsSchema.KEY_DEVELOPER_CONSOLE and value is bool:
			var dev_console: bool = value as bool
			if (
				is_instance_valid(developer_console_toggle)
				and developer_console_toggle.button_pressed != dev_console
			):
				developer_console_toggle.set_pressed_no_signal(dev_console)
	elif section == SettingsSchema.SECTION_ACCESSIBILITY:
		if key == SettingsSchema.KEY_REDUCE_MOTION and value is bool:
			var rm: bool = value as bool
			if (
				is_instance_valid(reduce_motion_toggle)
				and reduce_motion_toggle.button_pressed != rm
			):
				reduce_motion_toggle.set_pressed_no_signal(rm)
