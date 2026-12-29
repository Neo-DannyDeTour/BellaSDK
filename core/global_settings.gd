## Global autoload managing the persistent save state of user preferences.
#class_name GlobalSettings
extends Node

## Emitted when a setting is saved via [method save_setting] or [method save_settings_bulk].
signal setting_changed(section: String, key: String, value: Variant)

## The file path where user preferences are saved locally on the player's disk.
const SAVE_PATH: String = "user://settings.cfg"

## Debounce duration in seconds before flushing dirty config changes to disk.
const SAVE_DEBOUNCE_DELAY: float = 0.35

## Sequential ISO language code list corresponding to language dropdown indices.
const SUPPORTED_LOCALES: Array[String] = ["en", "es", "ru"]

## Single source of truth for all typography font assets and metadata.
const FONT_REGISTRY: Array[Dictionary] = [
	{"id": "kramola", "name": "Kramola", "path": "res://assets/fonts/kramola/Kramola.otf"},
	{
		"id": "dyslexic",
		"name": "Dyslexic",
		"path": "res://assets/fonts/opendyslexic-0.92/OpenDyslexic-Regular.otf"
	},
	{"id": "papyrus", "name": "Papyrus", "path": "res://assets/fonts/papyrus-font/papyrus.ttf"},
	{"id": "comic", "name": "Comic Sans", "path": "res://assets/fonts/Comic Sans MS.ttf"},
	{
		"id": "futura",
		"name": "Futura Handwritten",
		"path": "res://assets/fonts/FuturaHandwritten.ttf"
	},
	{"id": "help_me", "name": "Help Me", "path": "res://assets/fonts/HelpMe.ttf"},
	{"id": "olde_english", "name": "Olde English", "path": "res://assets/fonts/OldeEnglish.ttf"},
	{
		"id": "stalinist",
		"name": "Stalinist One",
		"path": "res://assets/fonts/StalinistOne-Regular.ttf"
	},
	{"id": "super_funky", "name": "Super Funky", "path": "res://assets/fonts/Super Funky.ttf"}
]

## Font ID providing complete Cyrillic, Spanish diacritic, and punctuation fallback coverage.
const FALLBACK_FONT_ID: String = "dyslexic"

## Preloaded font resources mapped by internal font ID.
const FONT_RESOURCES: Dictionary[String, Font] = {
	"kramola": preload("res://assets/fonts/kramola/Kramola.otf"),
	"dyslexic": preload("res://assets/fonts/opendyslexic-0.92/OpenDyslexic-Regular.otf"),
	"papyrus": preload("res://assets/fonts/papyrus-font/papyrus.ttf"),
	"comic": preload("res://assets/fonts/Comic Sans MS.ttf"),
	"futura": preload("res://assets/fonts/FuturaHandwritten.ttf"),
	"help_me": preload("res://assets/fonts/HelpMe.ttf"),
	"olde_english": preload("res://assets/fonts/OldeEnglish.ttf"),
	"stalinist": preload("res://assets/fonts/StalinistOne-Regular.ttf"),
	"super_funky": preload("res://assets/fonts/Super Funky.ttf"),
}

## Single source of truth for all post-process screen filters and metadata.
const SCREEN_FILTER_REGISTRY: Array[Dictionary] = [
	{"id": "off", "name": "Off", "index": 0, "path": ""},
	{"id": "crt", "name": "CRT", "index": 1, "path": "res://vfx/crt.gdshader"},
	{"id": "vhs", "name": "VHS", "index": 2, "path": "res://vfx/vhs.gdshader"},
	{"id": "pixelate", "name": "Pixelate", "index": 3, "path": "res://vfx/pixelate.gdshader"},
	{"id": "toon", "name": "Toon", "index": 4, "path": "res://vfx/toon.gdshader"},
	{"id": "gameboy", "name": "Gameboy", "index": 5, "path": "res://vfx/gameboy.gdshader"},
	{"id": "glitch", "name": "Glitch", "index": 6, "path": "res://vfx/glitch.gdshader"},
	{"id": "grain", "name": "Grain", "index": 7, "path": "res://environment/grain.gdshader"},
	{"id": "halftone", "name": "Halftone", "index": 8, "path": "res://vfx/halftone.gdshader"},
	{
		"id": "nightvision",
		"name": "Nightvision",
		"index": 9,
		"path": "res://vfx/nightvision.gdshader"
	},
	{"id": "kuwahara", "name": "Kuwahara", "index": 10, "path": "res://vfx/kuwahara.gdshader"},
	{"id": "ascii", "name": "ASCII", "index": 11, "path": "res://vfx/ascii.gdshader"},
	{"id": "90anime", "name": "90Anime", "index": 12, "path": "res://vfx/90anime.gdshader"},
	{"id": "manga", "name": "Manga", "index": 13, "path": "res://vfx/manga.gdshader"},
	{"id": "handdrawn", "name": "Handdrawn", "index": 14, "path": "res://vfx/handdrawn.gdshader"},
	{"id": "moebius", "name": "Moebius", "index": 15, "path": "res://vfx/moebius.gdshader"},
	{"id": "obra", "name": "Obra", "index": 16, "path": "res://vfx/obra.gdshader"},
	{
		"id": "psychedelic",
		"name": "Psychedelic",
		"index": 17,
		"path": "res://vfx/psychedelic.gdshader"
	},
	{"id": "botw", "name": "BotW", "index": 18, "path": "res://vfx/botw.gdshader"},
	{"id": "ghibli", "name": "Ghibli", "index": 19, "path": "res://vfx/ghibli.gdshader"},
	{"id": "software", "name": "Software", "index": 21, "path": "res://vfx/software.gdshader"},
	{"id": "swirl", "name": "Swirl", "index": 22, "path": "res://vfx/swirl.gdshader"},
	{
		"id": "mandelbrot",
		"name": "Mandelbrot",
		"index": 23,
		"path": "res://vfx/mandelbrot.gdshader"
	},
	{"id": "oldphoto", "name": "OldPhoto", "index": 25, "path": "res://vfx/old_photo.gdshader"},
	{"id": "80sfantasy", "name": "80sFantasy", "index": 24, "path": "res://vfx/80sfantasy.gdshader"}
]

## Default ordered chord definitions mapping debug actions to [modifier, trigger] keys.
const DEFAULT_DEBUG_CHORDS: Dictionary[String, Array] = {
	"debug_toggle_metrics": [KEY_QUOTELEFT, KEY_1],
	"debug_toggle_ui": [KEY_QUOTELEFT, KEY_2],
	"debug_toggle_diagnostics": [KEY_QUOTELEFT, KEY_3],
	"debug_toggle_4": [KEY_QUOTELEFT, KEY_4],
	"debug_toggle_5": [KEY_QUOTELEFT, KEY_5],
	"debug_toggle_6": [KEY_QUOTELEFT, KEY_6],
	"debug_toggle_7": [KEY_QUOTELEFT, KEY_7],
	"debug_toggle_8": [KEY_QUOTELEFT, KEY_8],
	"debug_toggle_9": [KEY_QUOTELEFT, KEY_9]
}

## Actions that must never be left completely unbound when applying saved mappings.
const REQUIRED_INPUT_ACTIONS: Array[String] = ["exit"]

## The configuration object used to read, cache, and write save file data.
var config: ConfigFile = ConfigFile.new()

## Internal timer managing debounced disk flushes to avoid main-thread lag.
var _save_debounce_timer: Timer

## Tracks whether in-memory settings diverge from the saved file on disk.
var _is_dirty: bool = false

## Tracks whether the Master bus is currently muted due to application focus loss.
var _focus_muted: bool = false

## Stores the user's Master bus mute state prior to focus loss so it is preserved on focus return.
var _pre_focus_master_muted: bool = false

## Cached runtime font resources wrapped with the shared fallback chain.
var _resolved_font_cache: Dictionary[String, Font] = {}


## Populates the internal [ConfigFile] before other autoloads read from it.
func _init() -> void:
	print("System: GlobalSettings initialized.")
	_load_all_settings()


## Sets process mode, hooks up timer, and applies boot configurations.
func _ready() -> void:
	print("System: GlobalSettings Autoload initialized.")
	process_mode = Node.PROCESS_MODE_ALWAYS
	SettingsBootApplier.apply_locale(config)
	_setup_debounce_timer()
	ensure_default_actions()
	_apply_input_mappings()
	_apply_boot_settings.call_deferred()


## Intercepts termination and window focus notifications for persistence and focus-loss muting.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		print("System: Application termination requested. Flushing settings.")
		flush_to_disk()
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_handle_focus_out()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_handle_focus_in()


## Ensures weapon slot, save hotkey, debug chord, and default hold bindings exist in [InputMap].
func ensure_default_actions(respect_saved_unbound: bool = false) -> void:
	_ensure_default_weapon_actions(respect_saved_unbound)
	_ensure_default_save_actions(respect_saved_unbound)
	_ensure_default_debug_chord_actions(respect_saved_unbound)
	_ensure_default_hold_action_metadata()
	if is_instance_valid(GestureInputManager):
		GestureInputManager.rebuild_binding_cache()


## Writes setting to memory and queues debounced disk write.
func save_setting(category: String, key: String, value: Variant, immediate: bool = false) -> void:
	print("System: Player saved setting -> [", category, "] ", key, ": ", value)
	config.set_value(category, key, value)
	_is_dirty = true

	if (
		category == SettingsSchema.SECTION_AUDIO
		and key == SettingsSchema.KEY_MUTE_ON_FOCUS
		and value is bool
		and not (value as bool)
	):
		_handle_focus_in()

	if immediate:
		flush_to_disk()
	else:
		_queue_debounced_save()

	setting_changed.emit(category, key, value)


## Saves an entire dictionary of settings under a category and queues a flush.
func save_settings_bulk(category: String, data: Dictionary, immediate: bool = false) -> void:
	print("System: Bulk saving ", data.size(), " settings under [", category, "].")
	for key: Variant in data.keys():
		var key_str: String = str(key)
		config.set_value(category, key_str, data[key])
	_is_dirty = true

	if immediate:
		flush_to_disk()
	else:
		_queue_debounced_save()

	for key: Variant in data.keys():
		var key_str: String = str(key)
		setting_changed.emit(category, key_str, data[key])


## Resets all canonical accessibility settings from [SettingsSchema] to their defaults,
## removes orphaned mismatched legacy keys under Settings, and flushes to disk once.
func reset_accessibility_defaults(flush: bool = true) -> void:
	print("System: Resetting all canonical accessibility settings to defaults.")
	for orphan_key: String in SettingsSchema.ORPHANED_SETTINGS_ACCESSIBILITY_KEYS:
		if config.has_section_key(SettingsSchema.SECTION_SETTINGS, orphan_key):
			config.erase_section_key(SettingsSchema.SECTION_SETTINGS, orphan_key)
			_is_dirty = true

	var section_order: Array[String] = [
		SettingsSchema.SECTION_SETTINGS,
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.SECTION_VISION_ASSIST,
		SettingsSchema.SECTION_GAMEPLAY,
		SettingsSchema.SECTION_CONTROLS,
		SettingsSchema.SECTION_AUDIO,
	]
	var grouped: Dictionary[String, Dictionary] = {}
	for def: SettingsSchema.SettingDef in SettingsSchema.get_accessibility_reset_definitions():
		if not grouped.has(def.section):
			grouped[def.section] = {}
		var section_dict: Dictionary = grouped[def.section]
		section_dict[def.key] = def.default_value

	for section_name: String in section_order:
		if grouped.has(section_name):
			save_settings_bulk(section_name, grouped[section_name], false)
			grouped.erase(section_name)

	for extra_section: String in grouped.keys():
		save_settings_bulk(extra_section, grouped[extra_section], false)

	if flush:
		flush_to_disk()


## Flushes all pending in-memory configuration modifications directly to disk.
func flush_to_disk() -> void:
	if not _is_dirty:
		return

	if is_instance_valid(_save_debounce_timer) and not _save_debounce_timer.is_stopped():
		_save_debounce_timer.stop()

	print("System: Flushing dirty preferences cache to disk -> ", SAVE_PATH)
	var err: Error = config.save(SAVE_PATH)
	if err == OK:
		_is_dirty = false
	else:
		push_error("GlobalSettings: Failed to flush preferences to disk. Error: " + str(err))


## Retrieves a specific setting from the cached config file.
func get_setting(category: String, key: String, default_value: Variant) -> Variant:
	if config.has_section_key(category, key):
		return config.get_value(category, key)
	return default_value


## Returns the highest unlocked chapter index, clamped to at least 1.
func get_unlocked_chapters() -> int:
	var raw_val: Variant = get_setting(
		SettingsSchema.SECTION_PROGRESSION,
		SettingsSchema.KEY_UNLOCKED_CHAPTERS,
		SettingsSchema.DEFAULT_UNLOCKED_CHAPTERS
	)
	if raw_val is int:
		return maxi(1, raw_val as int)
	if raw_val is float:
		return maxi(1, int(raw_val as float))
	if raw_val is String:
		var text_val: String = (raw_val as String).strip_edges()
		if text_val.is_valid_int():
			return maxi(1, text_val.to_int())
	return SettingsSchema.DEFAULT_UNLOCKED_CHAPTERS


## Sets the highest unlocked chapter index (clamped to >= 1) and persists immediately by default.
func set_unlocked_chapters(count: int, immediate: bool = true) -> int:
	var clamped: int = maxi(1, count)
	save_setting(
		SettingsSchema.SECTION_PROGRESSION, SettingsSchema.KEY_UNLOCKED_CHAPTERS, clamped, immediate
	)
	return clamped


## Advances unlocked chapter progression monotonically when [param chapter_index] exceeds current.
func unlock_chapter(chapter_index: int) -> bool:
	if chapter_index <= 0:
		return false
	if chapter_index <= get_unlocked_chapters():
		return false
	set_unlocked_chapters(chapter_index, true)
	return true


## Returns an array of all font internal ID keys.
func get_font_ids() -> Array[String]:
	var ids: Array[String] = []
	for entry: Dictionary in FONT_REGISTRY:
		ids.append(str(entry.get("id", "")))
	return ids


## Returns an array of all UI display names for fonts.
func get_font_display_names() -> Array[String]:
	var names: Array[String] = []
	for entry: Dictionary in FONT_REGISTRY:
		names.append(str(entry.get("name", "")))
	return names


## Resolves a font index by its internal key.
func get_font_index(font_id: String) -> int:
	for i: int in range(FONT_REGISTRY.size()):
		if str(FONT_REGISTRY[i].get("id", "")) == font_id:
			return i
	return 0


## Returns the list of UI display names for screen filters.
func get_screen_filter_display_names() -> Array[String]:
	print("GlobalSettings: Fetching screen filter display names.")
	var names: Array[String] = []
	for item: Dictionary in SCREEN_FILTER_REGISTRY:
		names.append(str(item.get("name", "")))
	return names


## Returns the list of string IDs for console and bus arguments.
func get_screen_filter_ids() -> Array[String]:
	print("GlobalSettings: Fetching screen filter IDs.")
	var ids: Array[String] = []
	for item: Dictionary in SCREEN_FILTER_REGISTRY:
		ids.append(str(item.get("id", "")))
	return ids


## Resolves the diorama shader mode integer from a filter ID.
func get_screen_filter_index(filter_id: String) -> int:
	var clean_id: String = filter_id.to_lower()
	for item: Dictionary in SCREEN_FILTER_REGISTRY:
		if str(item.get("id", "")) == clean_id:
			var raw_idx: Variant = item.get("index", 0)
			return raw_idx if raw_idx is int else 0
	return 0


## Resolves the shader file resource path from a filter ID.
func get_screen_filter_path(filter_id: String) -> String:
	var clean_id: String = filter_id.to_lower()
	for item: Dictionary in SCREEN_FILTER_REGISTRY:
		if str(item.get("id", "")) == clean_id:
			return str(item.get("path", ""))
	return ""


## Resolves the font asset file path matching a specified font identifier.
func get_font_path(font_id: String) -> String:
	for entry: Dictionary in FONT_REGISTRY:
		if str(entry.get("id", "")) == font_id:
			return str(entry.get("path", ""))
	return ""


## Returns the preloaded [Font] resource for the given font identifier with shared fallbacks.
func get_font_resource(font_id: String) -> Font:
	print("GlobalSettings: Loading font resource for -> ", font_id)
	if _resolved_font_cache.has(font_id):
		return _resolved_font_cache[font_id]

	if FONT_RESOURCES.has(font_id):
		var base_font: Font = FONT_RESOURCES[font_id]
		var resolved_font: Font = _wrap_with_fallback(font_id, base_font)
		_resolved_font_cache[font_id] = resolved_font
		return resolved_font

	var path: String = get_font_path(font_id)
	if not path.is_empty():
		push_warning("GlobalSettings: Font resource not preloaded for: " + font_id)
	return null


## Wraps [param base_font] in a [FontVariation] backed by the shared fallback font chain.
func _wrap_with_fallback(font_id: String, base_font: Font) -> Font:
	if not is_instance_valid(base_font):
		return base_font
	if font_id == FALLBACK_FONT_ID or not FONT_RESOURCES.has(FALLBACK_FONT_ID):
		return base_font
	var fallback_font: Font = FONT_RESOURCES[FALLBACK_FONT_ID]
	if not is_instance_valid(fallback_font) or fallback_font == base_font:
		return base_font
	var variation: FontVariation = FontVariation.new()
	variation.base_font = base_font
	variation.fallbacks = [fallback_font]
	return variation


## Retrieves a boolean setting from the cached config file.
func get_setting_bool(category: String, key: String, default_value: bool = false) -> bool:
	var val: Variant = get_setting(category, key, default_value)
	if val is bool:
		return val
	return default_value


## Retrieves an integer setting from the cached config file.
func get_setting_int(category: String, key: String, default_value: int = 0) -> int:
	var val: Variant = get_setting(category, key, default_value)
	if val is int:
		return val
	if val is float:
		var float_val: float = val
		return int(float_val)
	return default_value


## Retrieves a floating point setting from the cached config file.
func get_setting_float(category: String, key: String, default_value: float = 0.0) -> float:
	var val: Variant = get_setting(category, key, default_value)
	if val is float:
		return val
	if val is int:
		var int_val: int = val
		return float(int_val)
	return default_value


## Initializes the internal debounce timer node for lazy disk persistence.
func _setup_debounce_timer() -> void:
	print("GlobalSettings: Setting up debounce timer.")
	_save_debounce_timer = Timer.new()
	_save_debounce_timer.name = "SaveDebounceTimer"
	_save_debounce_timer.one_shot = true
	_save_debounce_timer.wait_time = SAVE_DEBOUNCE_DELAY
	_save_debounce_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	_save_debounce_timer.timeout.connect(flush_to_disk)
	add_child(_save_debounce_timer)


## Migrates legacy settings keys to canonical [SettingsSchema] locations without overwriting.
## Returns true if one or more legacy keys were migrated.
func migrate_legacy_settings() -> bool:
	var migrated: bool = false

	migrated = (
		_migrate_legacy_bool_key(
			SettingsSchema.SECTION_CONTROLS,
			SettingsSchema.KEY_TOGGLE_CROUCH,
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_TOGGLE_CROUCH
		)
		or migrated
	)
	migrated = (
		_migrate_legacy_mode_string_key(
			SettingsSchema.SECTION_GAMEPLAY,
			SettingsSchema.LEGACY_KEY_CROUCH_MODE,
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_TOGGLE_CROUCH
		)
		or migrated
	)
	migrated = (
		_migrate_legacy_bool_key(
			SettingsSchema.SECTION_CONTROLS,
			SettingsSchema.KEY_TOGGLE_SPRINT,
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_TOGGLE_SPRINT
		)
		or migrated
	)
	migrated = (
		_migrate_legacy_mode_string_key(
			SettingsSchema.SECTION_GAMEPLAY,
			SettingsSchema.LEGACY_KEY_SPRINT_MODE,
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_TOGGLE_SPRINT
		)
		or migrated
	)
	migrated = (
		_migrate_legacy_bool_key(
			SettingsSchema.SECTION_GAMEPLAY,
			SettingsSchema.KEY_CANCEL_CROUCH_ON_JUMP,
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_CANCEL_CROUCH_ON_JUMP
		)
		or migrated
	)
	migrated = (
		_migrate_legacy_bool_key(
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_MONO_AUDIO,
			SettingsSchema.SECTION_AUDIO,
			SettingsSchema.KEY_MONO_AUDIO
		)
		or migrated
	)
	migrated = (
		_migrate_legacy_float_key(
			SettingsSchema.SECTION_AUDIO,
			SettingsSchema.LEGACY_KEY_AUDIO_ACCESSIBILITY_SFX,
			SettingsSchema.SECTION_AUDIO,
			SettingsSchema.KEY_AUDIO_ACCESSIBILITY_SFX
		)
		or migrated
	)
	migrated = _migrate_legacy_weapon_paddle_bindings() or migrated

	return migrated


## Attempts to load the config settings file from disk into [member config].
func _load_all_settings() -> void:
	print("System: Loading global settings from disk.")
	var err: Error = config.load(SAVE_PATH)
	if err != OK:
		print("System: No save file found or error loading. Code: ", err)
		return
	if migrate_legacy_settings():
		_is_dirty = true


## Applies a supported locale by index using [TranslationServer].
func apply_locale_by_index(index: int) -> void:
	if index >= 0 and index < SUPPORTED_LOCALES.size():
		TranslationServer.set_locale(SUPPORTED_LOCALES[index])


## Reads the persisted language index and applies it via [TranslationServer].
func apply_saved_locale() -> void:
	var saved_lang_idx: int = get_setting_int("Gameplay", "language", 0)
	apply_locale_by_index(saved_lang_idx)


## Parses display safe-mode and window override flags from [param args].
## Supports --safe-display, -safe, --windowed, -windowed, --width/-w, --height/-h, and --ui-scale.
static func parse_display_cli_overrides(args: PackedStringArray) -> Dictionary:
	var overrides: Dictionary = {}
	var idx: int = 0
	var count: int = args.size()

	while idx < count:
		var raw_arg: String = args[idx].strip_edges()
		var flag: String = raw_arg
		var inline_val: String = ""
		var has_inline: bool = false
		var eq_pos: int = raw_arg.find("=")
		if eq_pos > 0:
			flag = raw_arg.substr(0, eq_pos)
			inline_val = raw_arg.substr(eq_pos + 1).strip_edges()
			has_inline = true

		match flag:
			"--safe-display", "-safe":
				overrides["display_mode"] = DisplayServer.WINDOW_MODE_WINDOWED
				overrides["display_mode_user_set"] = true
				overrides["screen_index"] = 0
				overrides["resolution_x"] = 1280
				overrides["resolution_y"] = 720
				overrides["resolution_user_set"] = true
				overrides["ui_scale"] = 1.0
			"--windowed", "-windowed":
				overrides["display_mode"] = DisplayServer.WINDOW_MODE_WINDOWED
				overrides["display_mode_user_set"] = true
			"--width", "-w":
				var w_str: String = inline_val
				if not has_inline and idx + 1 < count:
					idx += 1
					w_str = args[idx].strip_edges()
				if w_str.is_valid_int():
					var w_val: int = w_str.to_int()
					if w_val > 0:
						overrides["resolution_x"] = w_val
						overrides["resolution_user_set"] = true
			"--height", "-h":
				var h_str: String = inline_val
				if not has_inline and idx + 1 < count:
					idx += 1
					h_str = args[idx].strip_edges()
				if h_str.is_valid_int():
					var h_val: int = h_str.to_int()
					if h_val > 0:
						overrides["resolution_y"] = h_val
						overrides["resolution_user_set"] = true
			"--ui-scale":
				var sc_str: String = inline_val
				if not has_inline and idx + 1 < count:
					idx += 1
					sc_str = args[idx].strip_edges()
				if sc_str.is_valid_float():
					overrides["ui_scale"] = clampf(sc_str.to_float(), 0.5, 2.5)

		idx += 1

	return overrides


## Resolves effective boot display settings by layering [param cli_args] over saved preferences
## without mutating [member config].
func resolve_boot_display_settings(cli_args: PackedStringArray) -> Dictionary:
	var cli_overrides: Dictionary = parse_display_cli_overrides(cli_args)

	var screen_idx: int = get_setting_int("Settings", "screen_index", 0)
	if cli_overrides.has("screen_index"):
		screen_idx = int(cli_overrides["screen_index"])

	var display_user_set: bool = get_setting_bool("Settings", "display_mode_user_set", false)
	var mode_val: int = (
		get_setting_int("Settings", "display_mode", VideoConfig.DEFAULT_DISPLAY)
		if display_user_set
		else VideoConfig.DEFAULT_DISPLAY
	)
	if cli_overrides.has("display_mode"):
		mode_val = int(cli_overrides["display_mode"])

	var native_res: Vector2i = VideoConfig.get_native_resolution(screen_idx)
	var resolution_user_set: bool = get_setting_bool("Settings", "resolution_user_set", false)
	var res_x: int = (
		get_setting_int("Settings", "resolution_x", native_res.x)
		if resolution_user_set
		else native_res.x
	)
	var res_y: int = (
		get_setting_int("Settings", "resolution_y", native_res.y)
		if resolution_user_set
		else native_res.y
	)
	if cli_overrides.has("resolution_x"):
		res_x = int(cli_overrides["resolution_x"])
	if cli_overrides.has("resolution_y"):
		res_y = int(cli_overrides["resolution_y"])

	var ui_scale: float = get_setting_float("Settings", "ui_scale", VideoConfig.DEFAULT_UI_SCALE)
	if cli_overrides.has("ui_scale"):
		ui_scale = float(cli_overrides["ui_scale"])

	return {
		"screen_index": screen_idx,
		"display_mode": mode_val,
		"resolution_x": res_x,
		"resolution_y": res_y,
		"ui_scale": ui_scale,
	}


## Broadcasts signals and sets global variables for visual boot configurations.
func _apply_boot_settings() -> void:
	print("System: Applying boot settings (Locale, Window, VSync, UI scale, fonts).")
	apply_saved_locale()
	var win: Window = get_window()
	var boot_display: Dictionary = resolve_boot_display_settings(OS.get_cmdline_args())
	var screen_idx: int = int(boot_display.get("screen_index", 0))
	var mode_val: int = int(boot_display.get("display_mode", VideoConfig.DEFAULT_DISPLAY))
	var mode: DisplayServer.WindowMode = mode_val as DisplayServer.WindowMode
	var res_x: int = int(boot_display.get("resolution_x", VideoConfig.DEFAULT_RES_X))
	var res_y: int = int(boot_display.get("resolution_y", VideoConfig.DEFAULT_RES_Y))
	var res: Vector2i = Vector2i(res_x, res_y)
	VideoApplier.apply_window_settings(win, mode, screen_idx, res)

	var vsync_val: int = get_setting_int("Settings", "vsync_mode", VideoConfig.DEFAULT_VSYNC)
	var vsync: DisplayServer.VSyncMode = vsync_val as DisplayServer.VSyncMode
	var fps_cap: int = get_setting_int("Settings", "fps_limit", VideoConfig.DEFAULT_FPS)
	VideoApplier.apply_engine_limits(vsync, fps_cap)

	var ui_scale: float = float(boot_display.get("ui_scale", VideoConfig.DEFAULT_UI_SCALE))
	var effective_scale: float = VideoConfig.compute_effective_ui_scale(ui_scale, res)
	win.content_scale_factor = effective_scale

	SettingsBootApplier.apply_audio_settings(config)

	if is_instance_valid(Events):
		var saved_font_idx: int = get_setting_int(
			SettingsSchema.SECTION_SETTINGS,
			SettingsSchema.KEY_FONT_MODE,
			SettingsSchema.DEFAULT_FONT_MODE
		)
		if saved_font_idx >= 0 and saved_font_idx < FONT_REGISTRY.size():
			var font_id: String = str(FONT_REGISTRY[saved_font_idx].get("id", ""))
			Events.font_changed.emit(font_id)

		var saved_font_scale: float = get_setting_float("Settings", "font_scale", 1.0)
		Events.font_scale_changed.emit(saved_font_scale)

		var saved_cb: int = get_setting_int("Settings", "colorblind_mode", 0)
		Events.colorblind_mode_changed.emit(saved_cb)

		var photosensitivity: bool = get_setting_bool("Accessibility", "photosensitivity", false)
		Events.photosensitivity_mode_toggled.emit(photosensitivity)

		var reduce_motion: bool = get_setting_bool("Accessibility", "reduce_motion", false)
		Events.reduce_motion_toggled.emit(reduce_motion)

		var saved_filter_idx: int = get_setting_int("Settings", "screen_filter", 0)
		var filter_ids: Array[String] = get_screen_filter_ids()
		if saved_filter_idx >= 0 and saved_filter_idx < filter_ids.size():
			Events.screen_filter_changed.emit(filter_ids[saved_filter_idx])

		var show_prompts: bool = get_setting_bool(
			SettingsSchema.SECTION_GAMEPLAY,
			SettingsSchema.KEY_SHOW_ITEM_PROMPTS,
			SettingsSchema.DEFAULT_SHOW_ITEM_PROMPTS
		)
		Events.item_prompts_toggled.emit(show_prompts)

		var inf_swim: bool = get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_INFINITE_SWIM,
			SettingsSchema.DEFAULT_INFINITE_SWIM
		)
		Events.infinite_swim_toggled.emit(inf_swim)

		var inf_ammo: bool = get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_INFINITE_AMMO,
			SettingsSchema.DEFAULT_INFINITE_AMMO
		)
		Events.infinite_ammo_toggled.emit(inf_ammo)

		var assist_mode: int = get_setting_int(
			SettingsSchema.SECTION_GAMEPLAY,
			SettingsSchema.KEY_AIM_ASSIST_MODE,
			SettingsSchema.DEFAULT_AIM_ASSIST_MODE
		)
		Events.aim_assist_mode_changed.emit(assist_mode)

		SettingsBootApplier.apply_high_contrast(config, Events)
		SettingsBootApplier.apply_vision_assist(config, Events)


## Overwrites the default Godot [InputMap] with any saved keybind overrides.
func _apply_input_mappings() -> void:
	print("System: Applying saved input mappings to Godot InputMap.")
	if not config.has_section(SettingsSchema.SECTION_CONTROLS):
		return

	var saved_actions: PackedStringArray = config.get_section_keys(SettingsSchema.SECTION_CONTROLS)
	for action: String in saved_actions:
		var saved_data: Variant = config.get_value(SettingsSchema.SECTION_CONTROLS, action)
		if _is_explicit_unbound_mapping(saved_data):
			if InputMap.has_action(action) and action not in REQUIRED_INPUT_ACTIONS:
				InputMap.action_erase_events(action)
			continue

		var valid_events: Array[InputEvent] = _extract_valid_input_events(saved_data)
		if valid_events.is_empty():
			continue

		if not InputMap.has_action(action):
			InputMap.add_action(action)

		InputMap.action_erase_events(action)
		for event: InputEvent in valid_events:
			InputMap.action_add_event(action, event)

	if is_instance_valid(GestureInputManager):
		GestureInputManager.rebuild_binding_cache()


## Returns true when [param saved_data] explicitly marks an action as unbound.
func _is_explicit_unbound_mapping(saved_data: Variant) -> bool:
	if saved_data is String:
		return (saved_data as String) == SettingsSchema.KEYBIND_UNBOUND_SENTINEL
	if saved_data is Array:
		return (saved_data as Array).is_empty()
	return false


## Returns true when [param action] has an explicit unbound marker saved in [member config].
func _is_action_saved_unbound(action: String) -> bool:
	if action in REQUIRED_INPUT_ACTIONS:
		return false
	if not config.has_section_key(SettingsSchema.SECTION_CONTROLS, action):
		return false
	var saved_data: Variant = config.get_value(SettingsSchema.SECTION_CONTROLS, action)
	return _is_explicit_unbound_mapping(saved_data)


## Extracts valid [InputEvent] entries from [param saved_data], returning empty for non-keybinds.
func _extract_valid_input_events(saved_data: Variant) -> Array[InputEvent]:
	var events: Array[InputEvent] = []
	if saved_data is InputEvent:
		events.append(saved_data as InputEvent)
		return events

	if saved_data is Array:
		var event_list: Array = saved_data
		if event_list.is_empty():
			return events
		for raw_event: Variant in event_list:
			if not (raw_event is InputEvent):
				return []
			events.append(raw_event as InputEvent)
	return events


## Migrates a legacy boolean key to a canonical section/key when the canonical key is absent.
func _migrate_legacy_bool_key(
	old_section: String, old_key: String, new_section: String, new_key: String
) -> bool:
	if not config.has_section_key(old_section, old_key):
		return false
	if config.has_section_key(new_section, new_key):
		return false
	var raw_val: Variant = config.get_value(old_section, old_key)
	if not (raw_val is bool):
		return false
	config.set_value(new_section, new_key, raw_val as bool)
	config.erase_section_key(old_section, old_key)
	return true


## Migrates a legacy Hold/Toggle string key to a canonical boolean key when absent.
func _migrate_legacy_mode_string_key(
	old_section: String, old_key: String, new_section: String, new_key: String
) -> bool:
	if not config.has_section_key(old_section, old_key):
		return false
	if config.has_section_key(new_section, new_key):
		return false
	var raw_val: Variant = config.get_value(old_section, old_key)
	if not (raw_val is String):
		return false
	var mode_str: String = (raw_val as String).strip_edges().to_lower()
	config.set_value(new_section, new_key, mode_str == "toggle")
	config.erase_section_key(old_section, old_key)
	return true


## Migrates a legacy numeric key to a canonical float key when the canonical key is absent.
func _migrate_legacy_float_key(
	old_section: String, old_key: String, new_section: String, new_key: String
) -> bool:
	if not config.has_section_key(old_section, old_key):
		return false
	if config.has_section_key(new_section, new_key):
		return false
	var raw_val: Variant = config.get_value(old_section, old_key)
	if raw_val is float:
		config.set_value(new_section, new_key, raw_val as float)
	elif raw_val is int:
		var int_val: int = raw_val
		config.set_value(new_section, new_key, float(int_val))
	else:
		return false
	config.erase_section_key(old_section, old_key)
	return true


## Migrates untouched legacy paddle weapon defaults in [constant SettingsSchema.SECTION_CONTROLS]
## to standard D-pad cycling without overwriting custom non-paddle user bindings.
func _migrate_legacy_weapon_paddle_bindings() -> bool:
	if not config.has_section(SettingsSchema.SECTION_CONTROLS):
		return false

	var migrated: bool = false
	var cycle_migrated: bool = false

	if _replace_legacy_joypad_button("weapon_next", JOY_BUTTON_PADDLE3, JOY_BUTTON_DPAD_RIGHT):
		migrated = true
		cycle_migrated = true
	if _replace_legacy_joypad_button("weapon_prev", JOY_BUTTON_PADDLE4, JOY_BUTTON_DPAD_LEFT):
		migrated = true
		cycle_migrated = true
	if _strip_legacy_joypad_button("weapon_slot_4", JOY_BUTTON_PADDLE1):
		migrated = true
	if _strip_legacy_joypad_button("weapon_slot_5", JOY_BUTTON_PADDLE2):
		migrated = true

	if cycle_migrated:
		migrated = _strip_legacy_joypad_button("weapon_slot_1", JOY_BUTTON_DPAD_LEFT) or migrated
		migrated = _strip_legacy_joypad_button("weapon_slot_2", JOY_BUTTON_DPAD_RIGHT) or migrated
		migrated = _strip_legacy_joypad_button("weapon_slot_3", JOY_BUTTON_DPAD_DOWN) or migrated

	return migrated


## Replaces [param legacy_button] with [param new_button] for a saved control action if present.
func _replace_legacy_joypad_button(
	action: String, legacy_button: JoyButton, new_button: JoyButton
) -> bool:
	if not config.has_section_key(SettingsSchema.SECTION_CONTROLS, action):
		return false
	var saved_data: Variant = config.get_value(SettingsSchema.SECTION_CONTROLS, action)
	if _is_explicit_unbound_mapping(saved_data):
		return false
	var events: Array[InputEvent] = _extract_valid_input_events(saved_data)
	if events.is_empty():
		return false

	var has_legacy: bool = false
	var already_has_new: bool = false
	for ev: InputEvent in events:
		if ev is InputEventJoypadButton:
			var joy_btn: InputEventJoypadButton = ev as InputEventJoypadButton
			if joy_btn.button_index == legacy_button:
				has_legacy = true
			elif joy_btn.button_index == new_button:
				already_has_new = true
	if not has_legacy:
		return false

	var updated: Array[InputEvent] = []
	for ev: InputEvent in events:
		if (
			ev is InputEventJoypadButton
			and (ev as InputEventJoypadButton).button_index == legacy_button
		):
			if not already_has_new:
				var replacement: InputEventJoypadButton = InputEventJoypadButton.new()
				replacement.button_index = new_button
				updated.append(replacement)
				already_has_new = true
			continue
		updated.append(ev)

	config.set_value(SettingsSchema.SECTION_CONTROLS, action, updated)
	return true


## Removes [param legacy_button] from a saved control action, erasing the key if no events remain.
func _strip_legacy_joypad_button(action: String, legacy_button: JoyButton) -> bool:
	if not config.has_section_key(SettingsSchema.SECTION_CONTROLS, action):
		return false
	var saved_data: Variant = config.get_value(SettingsSchema.SECTION_CONTROLS, action)
	if _is_explicit_unbound_mapping(saved_data):
		return false
	var events: Array[InputEvent] = _extract_valid_input_events(saved_data)
	if events.is_empty():
		return false

	var updated: Array[InputEvent] = []
	var stripped: bool = false
	for ev: InputEvent in events:
		if (
			ev is InputEventJoypadButton
			and (ev as InputEventJoypadButton).button_index == legacy_button
		):
			stripped = true
			continue
		updated.append(ev)

	if not stripped:
		return false

	if updated.is_empty():
		config.erase_section_key(SettingsSchema.SECTION_CONTROLS, action)
	else:
		config.set_value(SettingsSchema.SECTION_CONTROLS, action, updated)
	return true


## Mutes the Master bus on application focus loss when [constant SettingsSchema.KEY_MUTE_ON_FOCUS]
## is enabled, preserving the user's pre-focus Master mute state.
func _handle_focus_out() -> void:
	var should_mute: bool = get_setting_bool(
		SettingsSchema.SECTION_AUDIO,
		SettingsSchema.KEY_MUTE_ON_FOCUS,
		SettingsSchema.DEFAULT_MUTE_ON_FOCUS
	)
	if not should_mute or _focus_muted:
		return
	var master_idx: int = AudioServer.get_bus_index(SettingsSchema.KEY_AUDIO_MASTER)
	if master_idx < 0:
		return
	_pre_focus_master_muted = AudioServer.is_bus_mute(master_idx)
	_focus_muted = true
	AudioServer.set_bus_mute(master_idx, true)


## Restores the Master bus mute state saved prior to focus loss.
func _handle_focus_in() -> void:
	if not _focus_muted:
		return
	_focus_muted = false
	var master_idx: int = AudioServer.get_bus_index(SettingsSchema.KEY_AUDIO_MASTER)
	if master_idx < 0:
		return
	AudioServer.set_bus_mute(master_idx, _pre_focus_master_muted)


## Restarts the save debounce countdown to bundle closely timed writes together.
func _queue_debounced_save() -> void:
	print("System: Queued debounced save.")
	if is_instance_valid(_save_debounce_timer):
		_save_debounce_timer.start(SAVE_DEBOUNCE_DELAY)


## Ensures weapon slot bindings exist in [InputMap] on boot.
func _ensure_default_weapon_actions(respect_saved_unbound: bool = false) -> void:
	print("System: Registering default weapon slot actions.")
	var defaults: Dictionary[String, Key] = {
		"reload": KEY_R,
		"weapon_slot_1": KEY_1,
		"weapon_slot_2": KEY_2,
		"weapon_slot_3": KEY_3,
		"weapon_slot_4": KEY_4,
		"weapon_slot_5": KEY_5,
		"last_weapon": KEY_X,
		"weapon_inspect": KEY_R,
	}
	var joypad_defaults: Dictionary[String, JoyButton] = {
		"reload": JOY_BUTTON_X,
		"last_weapon": JOY_BUTTON_Y,
		"weapon_inspect": JOY_BUTTON_X,
		"weapon_next": JOY_BUTTON_DPAD_RIGHT,
		"weapon_prev": JOY_BUTTON_DPAD_LEFT,
	}
	var mouse_defaults: Dictionary[String, MouseButton] = {
		"weapon_next": MOUSE_BUTTON_WHEEL_DOWN,
		"weapon_prev": MOUSE_BUTTON_WHEEL_UP,
	}

	for action: String in defaults:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		if respect_saved_unbound and _is_action_saved_unbound(action):
			continue
		if InputMap.action_get_events(action).is_empty():
			var key_ev: InputEventKey = InputEventKey.new()
			var key_val: Key = defaults[action]
			key_ev.keycode = key_val
			key_ev.physical_keycode = key_val
			if action == "weapon_inspect":
				key_ev.set_meta("gesture", "hold")
			InputMap.action_add_event(action, key_ev)

			if joypad_defaults.has(action):
				var joy_ev: InputEventJoypadButton = InputEventJoypadButton.new()
				joy_ev.button_index = joypad_defaults[action]
				if action == "weapon_inspect":
					joy_ev.set_meta("gesture", "hold")
				InputMap.action_add_event(action, joy_ev)

	for action: String in mouse_defaults:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		if respect_saved_unbound and _is_action_saved_unbound(action):
			continue
		if InputMap.action_get_events(action).is_empty():
			var mouse_ev: InputEventMouseButton = InputEventMouseButton.new()
			mouse_ev.button_index = mouse_defaults[action]
			mouse_ev.pressed = true
			InputMap.action_add_event(action, mouse_ev)

			if joypad_defaults.has(action):
				var joy_ev: InputEventJoypadButton = InputEventJoypadButton.new()
				joy_ev.button_index = joypad_defaults[action]
				InputMap.action_add_event(action, joy_ev)


## Ensures default quicksave (F6) and quickload (F9) actions exist in [InputMap].
func _ensure_default_save_actions(respect_saved_unbound: bool = false) -> void:
	print("System: Registering default quicksave/quickload actions.")
	var save_defaults: Dictionary[String, Key] = {
		"quicksave": KEY_F6,
		"quickload": KEY_F9,
	}
	for action: String in save_defaults:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		if respect_saved_unbound and _is_action_saved_unbound(action):
			continue
		if InputMap.action_get_events(action).is_empty():
			var key_ev: InputEventKey = InputEventKey.new()
			var key_val: Key = save_defaults[action]
			key_ev.keycode = key_val
			key_ev.physical_keycode = key_val
			InputMap.action_add_event(action, key_ev)


## Ensures default Tilde + 1..9 ordered chord actions exist in [InputMap].
func _ensure_default_debug_chord_actions(respect_saved_unbound: bool = false) -> void:
	print("System: Registering default debug chord actions.")
	for action: String in DEFAULT_DEBUG_CHORDS.keys():
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		if respect_saved_unbound and _is_action_saved_unbound(action):
			continue
		if InputMap.action_get_events(action).is_empty():
			var chord_seq: Array = DEFAULT_DEBUG_CHORDS[action]
			if chord_seq.size() < 2:
				continue
			var trigger_raw: Variant = chord_seq[chord_seq.size() - 1]
			var trigger_key: Key = KEY_NONE
			if trigger_raw is int:
				var trigger_int: int = trigger_raw
				trigger_key = trigger_int as Key
			var key_ev: InputEventKey = InputEventKey.new()
			key_ev.keycode = trigger_key
			key_ev.physical_keycode = trigger_key
			key_ev.set_meta("gesture", "ordered_chord")
			key_ev.set_meta("chord_keys", chord_seq.duplicate())
			InputMap.action_add_event(action, key_ev)


## Ensures default hold-only actions carry explicit "hold" gesture metadata when untagged.
func _ensure_default_hold_action_metadata() -> void:
	var default_hold_actions: Array[StringName] = [&"describe_surroundings"]
	for action: StringName in default_hold_actions:
		if not InputMap.has_action(action):
			continue
		for bound_event: InputEvent in InputMap.action_get_events(action):
			if not bound_event.has_meta("gesture"):
				bound_event.set_meta("gesture", "hold")
