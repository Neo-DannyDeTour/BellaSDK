## Strictly typed canonical schema for player preferences, defaults, and metadata.
class_name SettingsSchema
extends RefCounted

# --------------------------------------
# CANONICAL SECTIONS
# --------------------------------------
## General display, video, and typography settings section.
const SECTION_SETTINGS: String = "Settings"

## Keybind mappings and raw camera look input section.
const SECTION_CONTROLS: String = "Controls"

## Gameplay behavior, HUD, aim assist, and localization section.
const SECTION_GAMEPLAY: String = "Gameplay"

## Accessibility toggles, movement assists, and subtitle styling section.
const SECTION_ACCESSIBILITY: String = "Accessibility"

## Audio bus volumes, mono downmix, output profile, and focus mute section.
const SECTION_AUDIO: String = "Audio"

## High-contrast Vision Assist overlay state, mode, and group colors section.
const SECTION_VISION_ASSIST: String = "VisionAssist"

# --------------------------------------
# DISPLAY & TYPOGRAPHY KEYS
# --------------------------------------
## Key for global typography font override index (canonical section: Settings).
const KEY_FONT_MODE: String = "font_mode"

# --------------------------------------
# MOVEMENT & CONTROLS KEYS
# --------------------------------------
## Key for toggle-crouch behavior (canonical section: Accessibility).
const KEY_TOGGLE_CROUCH: String = "toggle_crouch"

## Key for toggle-sprint behavior (canonical section: Accessibility).
const KEY_TOGGLE_SPRINT: String = "toggle_sprint"

## Key for canceling crouch on jump (canonical section: Accessibility).
const KEY_CANCEL_CROUCH_ON_JUMP: String = "cancel_crouch_on_jump"

## Key for vertical look axis inversion (canonical section: Controls).
const KEY_INVERT_Y: String = "invert_y"

## Key for mouse look sensitivity (canonical section: Controls).
const KEY_MOUSE_SENSITIVITY: String = "mouse_sensitivity"

## Key for gamepad right-stick look sensitivity multiplier (canonical section: Controls).
const KEY_GAMEPAD_SENSITIVITY: String = "gamepad_sensitivity"

## Key for gamepad right-stick radial deadzone threshold (canonical section: Controls).
const KEY_GAMEPAD_DEADZONE: String = "gamepad_deadzone"

## Sentinel string persisted under [constant SECTION_CONTROLS] for intentionally unbound actions.
const KEYBIND_UNBOUND_SENTINEL: String = "__UNBOUND__"

## Key for reducing camera motion and headbob (canonical section: Accessibility).
const KEY_REDUCE_MOTION: String = "reduce_motion"

## Key for infinite underwater swim toggle (canonical section: Accessibility).
const KEY_INFINITE_SWIM: String = "infinite_swim"

## Key for infinite weapon ammo toggle (canonical section: Accessibility).
const KEY_INFINITE_AMMO: String = "infinite_ammo"

## Key for Text-to-Speech narration toggle (canonical section: Accessibility).
const KEY_TTS_ENABLED: String = "tts_enabled"

## Key for High Contrast UI toggle (canonical section: Accessibility).
const KEY_HIGH_CONTRAST_UI: String = "high_contrast_ui"

# --------------------------------------
# AUDIO KEYS
# --------------------------------------
## Audio bus key for Master volume.
const KEY_AUDIO_MASTER: String = "Master"

## Audio bus key for SFX volume.
const KEY_AUDIO_SFX: String = "SFX"

## Audio bus key for AccessibilitySFX volume.
const KEY_AUDIO_ACCESSIBILITY_SFX: String = "AccessibilitySFX"

## Audio bus key for Music volume.
const KEY_AUDIO_MUSIC: String = "Music"

## Audio bus key for Voice volume.
const KEY_AUDIO_VOICE: String = "Voice"

## Audio bus key for Ambient volume.
const KEY_AUDIO_AMBIENT: String = "Ambient"

## Ordered list of audio bus names persisted under [constant SECTION_AUDIO].
const AUDIO_BUSES: Array[String] = [
	KEY_AUDIO_MASTER,
	KEY_AUDIO_SFX,
	KEY_AUDIO_ACCESSIBILITY_SFX,
	KEY_AUDIO_MUSIC,
	KEY_AUDIO_VOICE,
	KEY_AUDIO_AMBIENT,
]

## Key for mono audio downmixing (canonical section: Audio).
const KEY_MONO_AUDIO: String = "mono_audio"

## Key for speaker output profile index (canonical section: Audio).
const KEY_OUTPUT_PROFILE: String = "output_profile"

## Key for muting audio when window loses focus (canonical section: Audio).
const KEY_MUTE_ON_FOCUS: String = "mute_on_focus"

# --------------------------------------
# GAMEPLAY & LOCALE KEYS
# --------------------------------------
## Key for camera headbobbing toggle (canonical section: Gameplay).
const KEY_HEADBOB_ENABLED: String = "headbob_enabled"

## Key for screen-center crosshair visibility (canonical section: Gameplay).
const KEY_CROSSHAIR_ENABLED: String = "crosshair_enabled"

## Key for UI localization language index (canonical section: Gameplay).
const KEY_LANGUAGE: String = "language"

## Key for floating item prompt visibility (canonical section: Gameplay).
const KEY_SHOW_ITEM_PROMPTS: String = "show_item_prompts"

## Key for introductory tutorial visibility (canonical section: Gameplay).
const KEY_SHOW_TUTORIALS: String = "show_tutorials"

## Key for game difficulty index (canonical section: Gameplay).
const KEY_DIFFICULTY: String = "difficulty"

## Key for matchmaking region index (canonical section: Gameplay).
const KEY_REGION: String = "region"

## Key for aim assist mode index (canonical section: Gameplay).
const KEY_AIM_ASSIST_MODE: String = "aim_assist_mode"

## Key for aim assist strength float (canonical section: Gameplay).
const KEY_AIM_ASSIST_AMOUNT: String = "aim_assist_amount"

## Key for gamepad vibration strength (canonical section: Gameplay).
const KEY_VIBRATION_STRENGTH: String = "vibration_strength"

## Key for valve interaction mode string (canonical section: Gameplay).
const KEY_VALVE_TURN_MODE: String = "valve_turn_mode"

## Key for instant weapon switching vs preview-then-confirm (canonical section: Gameplay).
const KEY_FAST_WEAPON_SWITCH: String = "fast_weapon_switch"

## Key for enabling developer console access in non-debug builds (canonical section: Gameplay).
const KEY_DEVELOPER_CONSOLE: String = "developer_console"

# --------------------------------------
# SUBTITLE KEYS
# --------------------------------------
## Key for enabling subtitles (canonical section: Accessibility).
const KEY_SUBTITLES_ENABLED: String = "subtitles_enabled"

## Key for subtitle font size (canonical section: Accessibility).
const KEY_SUBTITLE_SIZE: String = "subtitle_size"

## Key for subtitle background opacity percentage (canonical section: Accessibility).
const KEY_SUBTITLE_BG_OPACITY: String = "subtitle_bg_opacity"

## Key for subtitle text color index (canonical section: Accessibility).
const KEY_SUBTITLE_TEXT_COLOR: String = "subtitle_text_color"

## Key for subtitle background color index (canonical section: Accessibility).
const KEY_SUBTITLE_BG_COLOR: String = "subtitle_bg_color"

## Key for subtitle speaker name color index (canonical section: Accessibility).
const KEY_SUBTITLE_SPEAKER_COLOR: String = "subtitle_speaker_color"

## Key for displaying speaker names in subtitles (canonical section: Accessibility).
const KEY_SUBTITLE_SHOW_NAMES: String = "subtitle_show_names"

## Key for distinct character subtitle colors (canonical section: Accessibility).
const KEY_SUBTITLE_COLORS: String = "subtitle_colors"

## Key for enabling closed captions for sound effects (canonical section: Accessibility).
const KEY_CLOSED_CAPTIONS_ENABLED: String = "closed_captions_enabled"

## Key for closed caption filter mode (0 = All, 1 = Threats Only; canonical section: Accessibility).
const KEY_CLOSED_CAPTION_FILTER: String = "closed_caption_filter"

## Key for enabling directional arrows on closed captions (canonical section: Accessibility).
const KEY_CLOSED_CAPTION_ARROWS: String = "closed_caption_arrows"

# --------------------------------------
# VISION ASSIST KEYS
# --------------------------------------
## Key for enabling Vision Assist overlays (canonical section: VisionAssist).
const KEY_VISION_ASSIST_ENABLED: String = "enabled"

## Key for Vision Assist background mode index (canonical section: VisionAssist).
const KEY_VISION_ASSIST_MODE: String = "mode"

## Key suffix appended to group names for Vision Assist color indices.
const VISION_COLOR_KEY_SUFFIX: String = "_color"

# --------------------------------------
# LEGACY KEYS (MIGRATION ONLY)
# --------------------------------------
## Legacy string key previously storing crouch Hold/Toggle mode under Gameplay.
const LEGACY_KEY_CROUCH_MODE: String = "crouch_mode"

## Legacy string key previously storing sprint Hold/Toggle mode under Gameplay.
const LEGACY_KEY_SPRINT_MODE: String = "sprint_mode"

## Legacy misspelled audio bus key previously storing AccessibilitySFX volume under Audio.
const LEGACY_KEY_AUDIO_ACCESSIBILITY_SFX: String = "AccesibilitySFX"

# --------------------------------------
# SUPPORTED LOCALES & VISION ASSIST TABLES
# --------------------------------------
## Ordered ISO language codes corresponding to [constant KEY_LANGUAGE] indices.
const SUPPORTED_LOCALES: Array[String] = ["en", "es", "ru"]

## Ordered Vision Assist background shader mode keys corresponding to mode indices.
const VISION_MODE_KEYS: Array[String] = [
	"black_and_white",
	"blue",
	"pure_black",
	"grey",
	"desaturated",
]

## Ordered lowercase palette color names corresponding to Vision Assist color indices.
const VISION_COLOR_NAMES: Array[String] = [
	"cyan",
	"blue",
	"yellow",
	"green",
	"red",
	"magenta",
	"white",
	"black",
]

## Default Vision Assist palette indices keyed by scene group name.
const VISION_GROUP_DEFAULT_COLORS: Dictionary[String, int] = {
	"friends": 0,
	"enemies": 3,
	"interactables": 1,
	"traversal": 2,
	"clues": 4,
	"cover": 5,
}

# --------------------------------------
# CANONICAL DEFAULTS
# --------------------------------------
## Default value for [constant KEY_FONT_MODE] (0 = Kramola).
const DEFAULT_FONT_MODE: int = 0

## Default value for [constant KEY_TOGGLE_CROUCH].
const DEFAULT_TOGGLE_CROUCH: bool = false

## Default value for [constant KEY_TOGGLE_SPRINT].
const DEFAULT_TOGGLE_SPRINT: bool = false

## Default value for [constant KEY_CANCEL_CROUCH_ON_JUMP].
const DEFAULT_CANCEL_CROUCH_ON_JUMP: bool = true

## Default value for [constant KEY_INVERT_Y].
const DEFAULT_INVERT_Y: bool = false

## Default value for [constant KEY_MOUSE_SENSITIVITY] in UI controls.
const DEFAULT_MOUSE_SENSITIVITY: float = 1.0

## Default value for [constant KEY_GAMEPAD_SENSITIVITY] multiplier.
const DEFAULT_GAMEPAD_SENSITIVITY: float = 1.0

## Minimum allowed value for [constant KEY_GAMEPAD_SENSITIVITY] multiplier.
const MIN_GAMEPAD_SENSITIVITY: float = 0.25

## Maximum allowed value for [constant KEY_GAMEPAD_SENSITIVITY] multiplier.
const MAX_GAMEPAD_SENSITIVITY: float = 3.0

## Default value for [constant KEY_GAMEPAD_DEADZONE] radial threshold.
const DEFAULT_GAMEPAD_DEADZONE: float = 0.15

## Minimum allowed value for [constant KEY_GAMEPAD_DEADZONE] radial threshold.
const MIN_GAMEPAD_DEADZONE: float = 0.05

## Maximum allowed value for [constant KEY_GAMEPAD_DEADZONE] radial threshold.
const MAX_GAMEPAD_DEADZONE: float = 0.50

## Default value for [constant KEY_REDUCE_MOTION].
const DEFAULT_REDUCE_MOTION: bool = false

## Default value for [constant KEY_INFINITE_SWIM].
const DEFAULT_INFINITE_SWIM: bool = false

## Default value for [constant KEY_INFINITE_AMMO].
const DEFAULT_INFINITE_AMMO: bool = false

## Default value for [constant KEY_TTS_ENABLED].
const DEFAULT_TTS_ENABLED: bool = false

## Default value for [constant KEY_HIGH_CONTRAST_UI].
const DEFAULT_HIGH_CONTRAST_UI: bool = false

## Default linear percentage volume for all audio buses.
const DEFAULT_AUDIO_VOLUME: float = 100.0

## Default value for [constant KEY_MONO_AUDIO].
const DEFAULT_MONO_AUDIO: bool = false

## Default value for [constant KEY_OUTPUT_PROFILE] (0 = Stereo / Headphones).
const DEFAULT_OUTPUT_PROFILE: int = 0

## Default value for [constant KEY_MUTE_ON_FOCUS].
const DEFAULT_MUTE_ON_FOCUS: bool = true

## Default value for [constant KEY_HEADBOB_ENABLED].
const DEFAULT_HEADBOB_ENABLED: bool = true

## Default value for [constant KEY_CROSSHAIR_ENABLED].
const DEFAULT_CROSSHAIR_ENABLED: bool = true

## Default value for [constant KEY_LANGUAGE] (0 = English).
const DEFAULT_LANGUAGE: int = 0

## Default value for [constant KEY_SHOW_ITEM_PROMPTS].
const DEFAULT_SHOW_ITEM_PROMPTS: bool = true

## Default value for [constant KEY_SHOW_TUTORIALS].
const DEFAULT_SHOW_TUTORIALS: bool = true

## Default value for [constant KEY_DIFFICULTY].
const DEFAULT_DIFFICULTY: int = 1

## Default value for [constant KEY_REGION].
const DEFAULT_REGION: int = 0

## Default value for [constant KEY_AIM_ASSIST_MODE].
const DEFAULT_AIM_ASSIST_MODE: int = 1

## Default value for [constant KEY_AIM_ASSIST_AMOUNT].
const DEFAULT_AIM_ASSIST_AMOUNT: float = 0.5

## Default value for [constant KEY_VIBRATION_STRENGTH].
const DEFAULT_VIBRATION_STRENGTH: float = 1.0

## Default value for [constant KEY_VALVE_TURN_MODE].
const DEFAULT_VALVE_TURN_MODE: String = "Hold"

## Default value for [constant KEY_FAST_WEAPON_SWITCH].
const DEFAULT_FAST_WEAPON_SWITCH: bool = true

## Default value for [constant KEY_DEVELOPER_CONSOLE].
const DEFAULT_DEVELOPER_CONSOLE: bool = false

## Default value for [constant KEY_SUBTITLES_ENABLED].
const DEFAULT_SUBTITLES_ENABLED: bool = true

## Default value for [constant KEY_SUBTITLE_SIZE].
const DEFAULT_SUBTITLE_SIZE: float = 24.0

## Default value for [constant KEY_SUBTITLE_BG_OPACITY].
const DEFAULT_SUBTITLE_BG_OPACITY: float = 50.0

## Default value for [constant KEY_SUBTITLE_TEXT_COLOR].
const DEFAULT_SUBTITLE_TEXT_COLOR: int = 6

## Default value for [constant KEY_SUBTITLE_BG_COLOR].
const DEFAULT_SUBTITLE_BG_COLOR: int = 7

## Default value for [constant KEY_SUBTITLE_SPEAKER_COLOR].
const DEFAULT_SUBTITLE_SPEAKER_COLOR: int = 0

## Default value for [constant KEY_SUBTITLE_SHOW_NAMES].
const DEFAULT_SUBTITLE_SHOW_NAMES: bool = true

## Default value for [constant KEY_SUBTITLE_COLORS].
const DEFAULT_SUBTITLE_COLORS: bool = true

## Default value for [constant KEY_CLOSED_CAPTIONS_ENABLED].
const DEFAULT_CLOSED_CAPTIONS_ENABLED: bool = false

## Default value for [constant KEY_CLOSED_CAPTION_FILTER] (0 = All, 1 = Threats Only).
const DEFAULT_CLOSED_CAPTION_FILTER: int = 0

## Default value for [constant KEY_CLOSED_CAPTION_ARROWS].
const DEFAULT_CLOSED_CAPTION_ARROWS: bool = true

## Default value for [constant KEY_VISION_ASSIST_ENABLED].
const DEFAULT_VISION_ASSIST_ENABLED: bool = false

## Default value for [constant KEY_VISION_ASSIST_MODE].
const DEFAULT_VISION_ASSIST_MODE: int = 1

## Cached registry of all canonical [SettingDef] records keyed by "Section/key".
static var _definitions_cache: Dictionary[String, SettingDef] = {}


## Strictly typed metadata descriptor for a single canonical setting.
class SettingDef:
	extends RefCounted

	## Canonical [ConfigFile] section name.
	var section: String = ""

	## Canonical [ConfigFile] key name.
	var key: String = ""

	## Canonical fallback value when absent from disk.
	var default_value: Variant = null

	## Expected Godot [enum Variant.Type] for this setting.
	var value_type: Variant.Type = TYPE_NIL

	## Initializes a typed setting definition.
	func _init(p_section: String, p_key: String, p_default: Variant, p_type: Variant.Type) -> void:
		section = p_section
		key = p_key
		default_value = p_default
		value_type = p_type


## Returns the canonical Vision Assist color key for [param group_name].
static func get_vision_color_key(group_name: String) -> String:
	return group_name + VISION_COLOR_KEY_SUFFIX


## Resolves a locale index into a supported ISO language code, defaulting to "en".
static func resolve_locale(index: int) -> String:
	if index >= 0 and index < SUPPORTED_LOCALES.size():
		return SUPPORTED_LOCALES[index]
	return SUPPORTED_LOCALES[DEFAULT_LANGUAGE]


## Resolves a Vision Assist mode index into its shader mode key.
static func resolve_vision_mode(index: int) -> String:
	if index >= 0 and index < VISION_MODE_KEYS.size():
		return VISION_MODE_KEYS[index]
	return VISION_MODE_KEYS[DEFAULT_VISION_ASSIST_MODE]


## Resolves a Vision Assist palette index into a lowercase color name.
static func resolve_vision_color(index: int) -> String:
	if index >= 0 and index < VISION_COLOR_NAMES.size():
		return VISION_COLOR_NAMES[index]
	return VISION_COLOR_NAMES[0]


## Returns the [SettingDef] for [param section] and [param key], or null if unregistered.
static func get_definition(section: String, key: String) -> SettingDef:
	_ensure_definitions_built()
	var composite_key: String = section + "/" + key
	return _definitions_cache.get(composite_key, null)


## Returns the canonical default value for [param section] and [param key].
static func get_default(section: String, key: String, fallback: Variant = null) -> Variant:
	var def: SettingDef = get_definition(section, key)
	if def != null:
		return def.default_value
	return fallback


## Returns the canonical [enum Variant.Type] for [param section] and [param key].
static func get_value_type(section: String, key: String) -> Variant.Type:
	var def: SettingDef = get_definition(section, key)
	if def != null:
		return def.value_type
	return TYPE_NIL


## Returns all registered canonical [SettingDef] entries.
static func get_all_definitions() -> Array[SettingDef]:
	_ensure_definitions_built()
	var result: Array[SettingDef] = []
	for def: SettingDef in _definitions_cache.values():
		result.append(def)
	return result


## Populates [member _definitions_cache] once with all canonical setting definitions.
static func _ensure_definitions_built() -> void:
	if not _definitions_cache.is_empty():
		return

	# Display & Typography
	_register(SECTION_SETTINGS, KEY_FONT_MODE, DEFAULT_FONT_MODE, TYPE_INT)

	# Movement & Controls
	_register(SECTION_ACCESSIBILITY, KEY_TOGGLE_CROUCH, DEFAULT_TOGGLE_CROUCH, TYPE_BOOL)
	_register(SECTION_ACCESSIBILITY, KEY_TOGGLE_SPRINT, DEFAULT_TOGGLE_SPRINT, TYPE_BOOL)
	_register(
		SECTION_ACCESSIBILITY, KEY_CANCEL_CROUCH_ON_JUMP, DEFAULT_CANCEL_CROUCH_ON_JUMP, TYPE_BOOL
	)
	_register(SECTION_ACCESSIBILITY, KEY_REDUCE_MOTION, DEFAULT_REDUCE_MOTION, TYPE_BOOL)
	_register(SECTION_ACCESSIBILITY, KEY_INFINITE_SWIM, DEFAULT_INFINITE_SWIM, TYPE_BOOL)
	_register(SECTION_ACCESSIBILITY, KEY_INFINITE_AMMO, DEFAULT_INFINITE_AMMO, TYPE_BOOL)
	_register(SECTION_ACCESSIBILITY, KEY_TTS_ENABLED, DEFAULT_TTS_ENABLED, TYPE_BOOL)
	_register(SECTION_ACCESSIBILITY, KEY_HIGH_CONTRAST_UI, DEFAULT_HIGH_CONTRAST_UI, TYPE_BOOL)
	_register(SECTION_CONTROLS, KEY_INVERT_Y, DEFAULT_INVERT_Y, TYPE_BOOL)
	_register(SECTION_CONTROLS, KEY_MOUSE_SENSITIVITY, DEFAULT_MOUSE_SENSITIVITY, TYPE_FLOAT)
	_register(SECTION_CONTROLS, KEY_GAMEPAD_SENSITIVITY, DEFAULT_GAMEPAD_SENSITIVITY, TYPE_FLOAT)
	_register(SECTION_CONTROLS, KEY_GAMEPAD_DEADZONE, DEFAULT_GAMEPAD_DEADZONE, TYPE_FLOAT)

	# Audio
	for bus_name: String in AUDIO_BUSES:
		_register(SECTION_AUDIO, bus_name, DEFAULT_AUDIO_VOLUME, TYPE_FLOAT)
	_register(SECTION_AUDIO, KEY_MONO_AUDIO, DEFAULT_MONO_AUDIO, TYPE_BOOL)
	_register(SECTION_AUDIO, KEY_OUTPUT_PROFILE, DEFAULT_OUTPUT_PROFILE, TYPE_INT)
	_register(SECTION_AUDIO, KEY_MUTE_ON_FOCUS, DEFAULT_MUTE_ON_FOCUS, TYPE_BOOL)

	# Gameplay & Locale
	_register(SECTION_GAMEPLAY, KEY_HEADBOB_ENABLED, DEFAULT_HEADBOB_ENABLED, TYPE_BOOL)
	_register(SECTION_GAMEPLAY, KEY_CROSSHAIR_ENABLED, DEFAULT_CROSSHAIR_ENABLED, TYPE_BOOL)
	_register(SECTION_GAMEPLAY, KEY_LANGUAGE, DEFAULT_LANGUAGE, TYPE_INT)
	_register(SECTION_GAMEPLAY, KEY_SHOW_ITEM_PROMPTS, DEFAULT_SHOW_ITEM_PROMPTS, TYPE_BOOL)
	_register(SECTION_GAMEPLAY, KEY_SHOW_TUTORIALS, DEFAULT_SHOW_TUTORIALS, TYPE_BOOL)
	_register(SECTION_GAMEPLAY, KEY_DIFFICULTY, DEFAULT_DIFFICULTY, TYPE_INT)
	_register(SECTION_GAMEPLAY, KEY_REGION, DEFAULT_REGION, TYPE_INT)
	_register(SECTION_GAMEPLAY, KEY_AIM_ASSIST_MODE, DEFAULT_AIM_ASSIST_MODE, TYPE_INT)
	_register(SECTION_GAMEPLAY, KEY_AIM_ASSIST_AMOUNT, DEFAULT_AIM_ASSIST_AMOUNT, TYPE_FLOAT)
	_register(SECTION_GAMEPLAY, KEY_VIBRATION_STRENGTH, DEFAULT_VIBRATION_STRENGTH, TYPE_FLOAT)
	_register(SECTION_GAMEPLAY, KEY_VALVE_TURN_MODE, DEFAULT_VALVE_TURN_MODE, TYPE_STRING)
	_register(SECTION_GAMEPLAY, KEY_FAST_WEAPON_SWITCH, DEFAULT_FAST_WEAPON_SWITCH, TYPE_BOOL)
	_register(SECTION_GAMEPLAY, KEY_DEVELOPER_CONSOLE, DEFAULT_DEVELOPER_CONSOLE, TYPE_BOOL)

	# Subtitles
	_register(SECTION_ACCESSIBILITY, KEY_SUBTITLES_ENABLED, DEFAULT_SUBTITLES_ENABLED, TYPE_BOOL)
	_register(SECTION_ACCESSIBILITY, KEY_SUBTITLE_SIZE, DEFAULT_SUBTITLE_SIZE, TYPE_FLOAT)
	_register(
		SECTION_ACCESSIBILITY, KEY_SUBTITLE_BG_OPACITY, DEFAULT_SUBTITLE_BG_OPACITY, TYPE_FLOAT
	)
	_register(SECTION_ACCESSIBILITY, KEY_SUBTITLE_TEXT_COLOR, DEFAULT_SUBTITLE_TEXT_COLOR, TYPE_INT)
	_register(SECTION_ACCESSIBILITY, KEY_SUBTITLE_BG_COLOR, DEFAULT_SUBTITLE_BG_COLOR, TYPE_INT)
	_register(
		SECTION_ACCESSIBILITY, KEY_SUBTITLE_SPEAKER_COLOR, DEFAULT_SUBTITLE_SPEAKER_COLOR, TYPE_INT
	)
	_register(
		SECTION_ACCESSIBILITY, KEY_SUBTITLE_SHOW_NAMES, DEFAULT_SUBTITLE_SHOW_NAMES, TYPE_BOOL
	)
	_register(SECTION_ACCESSIBILITY, KEY_SUBTITLE_COLORS, DEFAULT_SUBTITLE_COLORS, TYPE_BOOL)
	_register(
		SECTION_ACCESSIBILITY,
		KEY_CLOSED_CAPTIONS_ENABLED,
		DEFAULT_CLOSED_CAPTIONS_ENABLED,
		TYPE_BOOL
	)
	_register(
		SECTION_ACCESSIBILITY, KEY_CLOSED_CAPTION_FILTER, DEFAULT_CLOSED_CAPTION_FILTER, TYPE_INT
	)
	_register(
		SECTION_ACCESSIBILITY, KEY_CLOSED_CAPTION_ARROWS, DEFAULT_CLOSED_CAPTION_ARROWS, TYPE_BOOL
	)

	# Vision Assist
	_register(
		SECTION_VISION_ASSIST, KEY_VISION_ASSIST_ENABLED, DEFAULT_VISION_ASSIST_ENABLED, TYPE_BOOL
	)
	_register(SECTION_VISION_ASSIST, KEY_VISION_ASSIST_MODE, DEFAULT_VISION_ASSIST_MODE, TYPE_INT)
	for group_name: String in VISION_GROUP_DEFAULT_COLORS.keys():
		var default_color_idx: int = VISION_GROUP_DEFAULT_COLORS[group_name]
		_register(
			SECTION_VISION_ASSIST, get_vision_color_key(group_name), default_color_idx, TYPE_INT
		)


## Registers a single canonical [SettingDef] into [member _definitions_cache].
static func _register(
	section: String, key: String, default_value: Variant, value_type: Variant.Type
) -> void:
	var composite_key: String = section + "/" + key
	_definitions_cache[composite_key] = SettingDef.new(section, key, default_value, value_type)
