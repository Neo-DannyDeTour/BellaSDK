## Global autoload managing Text-to-Speech (TTS) synthesis, UI narration, and voice configuration.
#class_name TTSManager
extends Node

## Emitted after speech text is dispatched to the active backend.
signal speech_dispatched(text: String, backend_name: String)

## Emitted when the active TTS backend changes or finishes initialization.
signal backend_changed(backend_name: String)

## Settings section name for accessibility preferences.
const SETTINGS_SECTION: String = "Accessibility"

## Settings key storing the Text-to-Speech enabled flag.
const SETTINGS_KEY_TTS_ENABLED: String = "tts_enabled"

## Backend mode preferring neural CLI synthesis with native OS fallback.
const BACKEND_MODE_AUTO: String = "auto"

## Backend mode forcing offline neural CLI synthesis (Kokoro / Piper).
const BACKEND_MODE_NEURAL: String = "neural"

## Backend mode forcing native OS [DisplayServer] speech synthesis.
const BACKEND_MODE_NATIVE: String = "native"

## Default startup greeting spoken when the player enters the game with TTS enabled.
const DEFAULT_STARTUP_MESSAGE: String = "Text to speech enabled. Welcome to Bella SDK."

## Sample line spoken when the user triggers the in-settings voice preview button.
const VOICE_PREVIEW_MESSAGE: String = "This is a preview of the selected voice."

## Cooldown in milliseconds to suppress identical consecutive utterances.
const DEFAULT_DUPLICATE_COOLDOWN_MS: int = 200

## Default volume level passed to [method DisplayServer.tts_speak] (0 to 100).
const DEFAULT_NATIVE_VOLUME: int = 80

## Default pitch multiplier passed to [method DisplayServer.tts_speak].
const DEFAULT_NATIVE_PITCH: float = 1.0

## Default rate multiplier passed to [method DisplayServer.tts_speak].
const DEFAULT_NATIVE_RATE: float = 1.0

## Hold duration in seconds on the ttsandy input action to trigger surroundings narration.
const TTSANDY_HOLD_THRESHOLD: float = 0.45

## Cached regular expression matching Godot RichTextLabel BBCode tags.
static var _bbcode_regex: RegEx = null

## Startup greeting spoken when [method play_startup_message] is invoked.
@export var startup_message: String = DEFAULT_STARTUP_MESSAGE

## Cooldown window in milliseconds suppressing duplicate rapid speech requests.
@export var duplicate_cooldown_ms: int = DEFAULT_DUPLICATE_COOLDOWN_MS

## Current live enabled state synchronized with [GlobalSettings] and [Events].
var _tts_enabled: bool = false

## Current backend selection mode ("auto", "neural", or "native").
var _backend_mode: String = BACKEND_MODE_AUTO

## Preferred voice identifier (empty string = auto-match active locale).
var _preferred_voice_id: String = ""

## Active speaking rate multiplier (0.5 to 2.0).
var _speech_rate: float = 1.0

## Active output volume percentage (0.0 to 100.0).
var _speech_volume: float = 100.0

## Whether UI focus changes automatically narrate focused controls.
var _ui_narration_enabled: bool = true

## Whether spoken dialogue subtitles include the speaker name prefix.
var _subtitle_show_names: bool = SettingsSchema.DEFAULT_SUBTITLE_SHOW_NAMES

## Currently focused [TabBar] tracked for live left/right tab-switch narration.
var _focused_tab_bar: TabBar = null

## Active speech synthesis backend adapter.
var _backend: TTSBackendBase = null

## Tracks whether deferred or lazy backend initialization has completed.
var _backend_initialized: bool = false

## Tracks whether the missing voice/backend warning has been emitted since last enable.
var _no_backend_warning_emitted: bool = false

## Last normalized text spoken, used to suppress rapid identical duplicates.
var _last_spoken_text: String = ""

## Timestamp in milliseconds when the last utterance was dispatched.
var _last_spoken_time_ms: int = -1

## Accumulated hold duration on the ttsandy action.
var _ttsandy_hold_timer: float = 0.0

## Guards against re-firing surroundings narration while ttsandy remains held.
var _ttsandy_triggered: bool = false

## Optional override callable returning a [TTSBackendBase] for deterministic testing.
var _piper_probe_override: Callable = Callable()


## Backwards-compatible alias for [TTSBackendBase].
class TTSBackendAdapter:
	extends TTSBackendBase


## Default backend adapter delegating speech synthesis to Godot's native [DisplayServer] API.
class NativeDisplayServerBackend:
	extends TTSBackendAdapter

	## Cached OS voice identifier resolved lazily from [DisplayServer].
	var _cached_voice_id: String = ""

	## Explicit preferred OS voice identifier (empty = auto-discover by locale).
	var _preferred_voice_id: String = ""

	## Whether OS voice discovery has already been performed.
	var _voices_probed: bool = false

	## Locale string active when [member _cached_voice_id] was resolved.
	var _cached_locale: String = ""

	## Configured native speech rate multiplier.
	var _rate: float = DEFAULT_NATIVE_RATE

	## Configured native volume percentage (0 to 100).
	var _volume: int = DEFAULT_NATIVE_VOLUME

	## Clears cached voice discovery state so the next lookup resolves for the active locale.
	func invalidate_voice_cache() -> void:
		_voices_probed = false
		_cached_voice_id = ""
		_cached_locale = ""

	## Returns the backend identifier for native OS speech.
	func get_backend_name() -> String:
		return "native_display_server"

	## Returns true when [DisplayServer] supports TTS and at least one voice is available.
	func is_available() -> bool:
		if not _supports_native_tts():
			return false
		_ensure_voice_resolved()
		return not _cached_voice_id.is_empty()

	## Speaks [param text] using [method DisplayServer.tts_speak].
	func speak(text: String, interrupt: bool = true) -> bool:
		if not is_available():
			return false
		DisplayServer.tts_speak(
			text, _cached_voice_id, _volume, DEFAULT_NATIVE_PITCH, _rate, 0, interrupt
		)
		return true

	## Cancels active native speech using [method DisplayServer.tts_stop].
	func stop() -> void:
		if not _supports_native_tts():
			return
		DisplayServer.tts_stop()

	## Updates speaking rate multiplier passed to [method DisplayServer.tts_speak].
	func set_rate(rate: float) -> void:
		_rate = clampf(rate, 0.5, 2.0)

	## Updates output volume percentage (0 to 100) passed to [method DisplayServer.tts_speak].
	func set_volume(volume_pct: float) -> void:
		_volume = clampi(int(roundf(volume_pct)), 0, 100)

	## Sets preferred OS voice ID and invalidates cached resolution.
	func set_voice_id(voice_id: String) -> void:
		_preferred_voice_id = voice_id.strip_edges()
		invalidate_voice_cache()

	## Returns the currently resolved OS voice identifier.
	func get_active_voice_id() -> String:
		if not _supports_native_tts():
			return ""
		_ensure_voice_resolved()
		return _cached_voice_id

	## Returns OS voices formatted as standardized descriptors for the UI dropdown.
	func get_available_voices() -> Array[Dictionary]:
		var result: Array[Dictionary] = []
		if not _supports_native_tts():
			return result
		var all_voices: Array[Dictionary] = DisplayServer.tts_get_voices()
		for voice_entry: Dictionary in all_voices:
			var voice_id: String = str(voice_entry.get("id", ""))
			if voice_id.is_empty():
				continue
			var voice_name: String = str(voice_entry.get("name", voice_id))
			var voice_lang: String = str(voice_entry.get("language", ""))
			var label: String = (
				"%s (%s)" % [voice_name, voice_lang] if not voice_lang.is_empty() else voice_name
			)
			(
				result
				. append(
					{
						"id": voice_id,
						"label": label,
						"locale": voice_lang.get_slice("_", 0).get_slice("-", 0).to_lower(),
					}
				)
			)
		return result

	## Returns voices reported by [DisplayServer] for [param language].
	func get_voices_for_language(language: String) -> PackedStringArray:
		if not _supports_native_tts():
			return PackedStringArray()
		return DisplayServer.tts_get_voices_for_language(language)

	## Checks whether the current [DisplayServer] supports native Text-to-Speech.
	func _supports_native_tts() -> bool:
		return DisplayServer.has_feature(DisplayServer.FEATURE_TEXT_TO_SPEECH)

	## Clears cached OS voice selection so the next speech request probes for the new locale.
	func on_locale_changed() -> void:
		invalidate_voice_cache()

	## Resolves and caches an OS voice ID for the active locale without repeating queries.
	func _ensure_voice_resolved() -> void:
		var active_locale: String = TranslationServer.get_locale()
		if _voices_probed and _cached_locale == active_locale:
			return
		_voices_probed = true
		_cached_locale = active_locale
		_cached_voice_id = _discover_voice_id()

	## Queries [DisplayServer] for preferred or locale-matching voice with English fallback.
	func _discover_voice_id() -> String:
		var all_voices: Array[Dictionary] = DisplayServer.tts_get_voices()
		if not _preferred_voice_id.is_empty():
			for voice_entry: Dictionary in all_voices:
				if str(voice_entry.get("id", "")) == _preferred_voice_id:
					return _preferred_voice_id

		var locale: String = TranslationServer.get_locale()
		var candidate_languages: PackedStringArray = PackedStringArray()
		if not locale.is_empty():
			candidate_languages.append(locale)
			if "_" in locale:
				var base_lang: String = locale.get_slice("_", 0)
				if not base_lang.is_empty() and base_lang != locale:
					candidate_languages.append(base_lang)
		if not candidate_languages.has("en"):
			candidate_languages.append("en")

		for lang: String in candidate_languages:
			var voices: PackedStringArray = DisplayServer.tts_get_voices_for_language(lang)
			if not voices.is_empty():
				return voices[0]

		for voice_entry: Dictionary in all_voices:
			var voice_id: String = str(voice_entry.get("id", ""))
			if not voice_id.is_empty():
				return voice_id

		return ""


## Optional backend adapter wrapping an external Piper TTS plugin object or [Node].
class PiperPluginBackend:
	extends TTSBackendAdapter

	## Underlying Piper plugin instance (either a [Node] or [RefCounted]/[Object]).
	var _plugin: Object = null

	## Whether this adapter owns and must free [member _plugin] on cleanup.
	var _owns_plugin: bool = false

	## Cached arity of the plugin's speak method (1 or 2 arguments).
	var _speak_arg_count: int = 1

	## Initializes the Piper backend wrapper around [param plugin_instance].
	func _init(plugin_instance: Object, owns_plugin: bool = false) -> void:
		_plugin = plugin_instance
		_owns_plugin = owns_plugin
		_speak_arg_count = _detect_speak_arg_count(plugin_instance)

	## Returns the backend identifier for the optional Piper neural TTS plugin.
	func get_backend_name() -> String:
		return "piper_plugin"

	## Returns true when the wrapped Piper plugin is valid and ready to synthesize speech.
	func is_available() -> bool:
		if not is_instance_valid(_plugin):
			return false
		if not _plugin.has_method(&"speak"):
			return false
		if _plugin.has_method(&"is_available"):
			var available_result: Variant = _plugin.call(&"is_available")
			return available_result is bool and available_result == true
		return true

	## Dispatches [param text] to the wrapped Piper plugin, interrupting prior speech if requested.
	func speak(text: String, interrupt: bool = true) -> bool:
		if not is_available():
			return false
		if interrupt and _plugin.has_method(&"stop"):
			_plugin.call(&"stop")
		if _speak_arg_count >= 2:
			_plugin.call(&"speak", text, interrupt)
		else:
			_plugin.call(&"speak", text)
		return true

	## Stops active playback on the wrapped Piper plugin when supported.
	func stop() -> void:
		if is_instance_valid(_plugin) and _plugin.has_method(&"stop"):
			_plugin.call(&"stop")

	## Frees owned plugin resources or detaches owned [Node] instances cleanly.
	func cleanup() -> void:
		if not _owns_plugin or not is_instance_valid(_plugin):
			_plugin = null
			return
		if _plugin is Node:
			var plugin_node: Node = _plugin as Node
			if plugin_node.is_inside_tree():
				plugin_node.get_parent().remove_child(plugin_node)
			plugin_node.free()
		elif not (_plugin is RefCounted):
			_plugin.free()
		_plugin = null

	## Inspects the plugin's method metadata to determine how many arguments speak accepts.
	func _detect_speak_arg_count(plugin_instance: Object) -> int:
		if not is_instance_valid(plugin_instance):
			return 1
		var methods: Array[Dictionary] = plugin_instance.get_method_list()
		for method_info: Dictionary in methods:
			if str(method_info.get("name", "")) == "speak":
				var raw_args: Variant = method_info.get("args", [])
				if raw_args is Array:
					return (raw_args as Array).size()
		return 1


## Initializes TTS state, subscribes to global events, and defers non-blocking backend discovery.
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_initial_settings()
	set_process(_tts_enabled)
	_connect_events()
	print("TTSManager: Autoload initialized. Enabled=", _tts_enabled, " Mode=", _backend_mode)
	_initialize_backend.call_deferred()


## Cleans up signal subscriptions, active speech, and owned backend resources on exit.
func _exit_tree() -> void:
	_disconnect_events()
	stop()
	if _backend != null:
		_backend.cleanup()
		_backend = null


## Monitors hold duration on the ttsandy action when TTS is enabled to describe surroundings.
func _process(delta: float) -> void:
	if not _tts_enabled:
		set_process(false)
		return
	if InputMap.has_action(&"ttsandy") and _is_ttsandy_pressed():
		if not _ttsandy_triggered:
			_ttsandy_hold_timer += delta
			if _ttsandy_hold_timer >= TTSANDY_HOLD_THRESHOLD:
				_ttsandy_triggered = true
				_ttsandy_hold_timer = 0.0
				request_surroundings_description()
	else:
		_ttsandy_hold_timer = 0.0
		_ttsandy_triggered = false


## Resets cached voice selection when the active translation locale changes.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and _backend != null:
		_backend.on_locale_changed()


## Speaks [param text] through the active backend when TTS is enabled.
## Supports both one-argument and two-argument caller signatures.
func speak(text: String, _caller: Node = null) -> void:
	if not _tts_enabled:
		return
	_dispatch_speech(text, false)


## Speaks a localized preview line immediately using the active backend configuration.
func test_voice() -> void:
	_dispatch_speech(tr(VOICE_PREVIEW_MESSAGE), true)


## Speaks the startup greeting when Text-to-Speech is enabled.
func play_startup_message() -> void:
	if not _tts_enabled:
		return
	speak(tr(startup_message), self)


## Requests verbal description of nearby interactables via [Events] or [SpatialDescriber].
func request_surroundings_description() -> void:
	var tree: SceneTree = get_tree()
	if not is_instance_valid(tree):
		return
	var player_node: Node = tree.get_first_node_in_group(&"player")
	if not is_instance_valid(player_node) or not (player_node is Node3D):
		speak(tr("Player position unavailable."), self)
		return
	if is_instance_valid(Events):
		Events.describe_surroundings_requested.emit(player_node as Node3D)


## Immediately stops any active or queued speech synthesis.
func stop() -> void:
	_last_spoken_text = ""
	_last_spoken_time_ms = -1
	if _backend != null:
		_backend.stop()


## Returns true if Text-to-Speech is currently enabled.
func is_tts_enabled() -> bool:
	return _tts_enabled


## Updates the live Text-to-Speech enabled flag and cancels active speech when disabled.
func set_tts_enabled(enabled: bool) -> void:
	_tts_enabled = enabled
	set_process(_tts_enabled)
	if not _tts_enabled:
		_no_backend_warning_emitted = false
		_ttsandy_hold_timer = 0.0
		_ttsandy_triggered = false
		stop()
		return

	_ensure_backend_initialized()
	if _backend == null or not _backend.is_available():
		_warn_if_backend_unavailable()


## Returns the identifier of the currently active TTS backend adapter.
func get_active_backend_name() -> String:
	_ensure_backend_initialized()
	if _backend == null:
		return "none"
	return _backend.get_backend_name()


## Returns true if the active backend reports an available voice or synthesis engine.
func is_backend_available() -> bool:
	_ensure_backend_initialized()
	return _backend != null and _backend.is_available()


## Returns discovered voices for the active backend as UI-ready dictionaries.
func get_available_voices() -> Array[Dictionary]:
	_ensure_backend_initialized()
	if _backend == null:
		return []
	return _backend.get_available_voices()


## Returns a localized status summary describing the active TTS backend state.
func get_backend_status_summary() -> String:
	_ensure_backend_initialized()
	if _backend == null or not _backend.is_available():
		return tr("No TTS Voice Available")
	var active_name: String = _backend.get_backend_name()
	if active_name == "sherpa_cli" or active_name == "piper_plugin":
		return tr("Neural TTS Ready")
	if _backend_mode == BACKEND_MODE_AUTO:
		return tr("System Voice (Fallback)")
	return tr("System Voice")


## Replaces the active backend adapter (useful for plugins and unit tests).
func set_backend(adapter: TTSBackendBase) -> void:
	if _backend != null and _backend != adapter:
		_backend.stop()
		_backend.cleanup()
	_backend = adapter
	_backend_initialized = true
	_no_backend_warning_emitted = false
	_apply_config_to_backend()
	backend_changed.emit(get_active_backend_name())


## Re-runs backend probing using the current [member _backend_mode] preference.
func reinitialize_backend() -> void:
	_backend_initialized = false
	_initialize_backend()


## Invalidates cached voice discovery so the next utterance resolves for the new locale.
func invalidate_voice_cache() -> void:
	if _backend is NativeDisplayServerBackend:
		(_backend as NativeDisplayServerBackend).invalidate_voice_cache()
	elif _backend != null:
		_backend.on_locale_changed()


## Extracts a localized, human-readable narration string for a focused UI [Control].
func describe_ui_control(control: Control) -> String:
	if not is_instance_valid(control):
		return ""
	var remap_row: String = _get_control_remap_row_text(control)
	if not remap_row.is_empty():
		return remap_row

	var value_text: String = _get_control_value_text(control)
	var label_text: String = _get_paired_label_text(control)
	if not label_text.is_empty() and not value_text.is_empty() and label_text != value_text:
		return "%s - %s" % [label_text, value_text]
	if not value_text.is_empty():
		return value_text
	return label_text


## Dispatches sanitized, localized text to the active backend.
func _dispatch_speech(text: String, bypass_cooldown: bool) -> void:
	var raw_text: String = text.strip_edges()
	if raw_text.is_empty():
		return

	var clean_text: String = _sanitize_ui_text(tr(raw_text))
	if clean_text.is_empty():
		return

	var now_ms: int = Time.get_ticks_msec()
	if (
		not bypass_cooldown
		and clean_text == _last_spoken_text
		and _last_spoken_time_ms >= 0
		and (now_ms - _last_spoken_time_ms) < duplicate_cooldown_ms
	):
		return

	_ensure_backend_initialized()
	if _backend == null or not _backend.is_available():
		_warn_if_backend_unavailable()
		return

	_backend.stop()
	var dispatched: bool = _backend.speak(clean_text, true)
	if dispatched:
		_last_spoken_text = clean_text
		_last_spoken_time_ms = now_ms
		_no_backend_warning_emitted = false
		speech_dispatched.emit(clean_text, _backend.get_backend_name())
	else:
		_warn_if_backend_unavailable()


## Connects [TTSManager] to global [Events], [GlobalSettings], and viewport focus signals.
func _connect_events() -> void:
	if is_instance_valid(Events):
		if not Events.tts_state_changed.is_connected(_on_tts_state_changed):
			Events.tts_state_changed.connect(_on_tts_state_changed)
		if not Events.object_focused.is_connected(_on_object_focused):
			Events.object_focused.connect(_on_object_focused)
		if not Events.hint_requested.is_connected(_on_hint_requested):
			Events.hint_requested.connect(_on_hint_requested)
		if not Events.subtitle_requested.is_connected(_on_subtitle_requested):
			Events.subtitle_requested.connect(_on_subtitle_requested)
		if not Events.subtitle_canceled.is_connected(_on_subtitle_canceled):
			Events.subtitle_canceled.connect(_on_subtitle_canceled)
		if not Events.subtitle_show_names_toggled.is_connected(_on_subtitle_show_names_toggled):
			Events.subtitle_show_names_toggled.connect(_on_subtitle_show_names_toggled)
	if is_instance_valid(GlobalSettings):
		if not GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.connect(_on_setting_changed)
	var vp: Viewport = get_viewport()
	if is_instance_valid(vp) and not vp.gui_focus_changed.is_connected(_on_gui_focus_changed):
		vp.gui_focus_changed.connect(_on_gui_focus_changed)


## Disconnects [TTSManager] listeners from global [Events], [GlobalSettings], and viewport.
func _disconnect_events() -> void:
	if is_instance_valid(Events):
		if Events.tts_state_changed.is_connected(_on_tts_state_changed):
			Events.tts_state_changed.disconnect(_on_tts_state_changed)
		if Events.object_focused.is_connected(_on_object_focused):
			Events.object_focused.disconnect(_on_object_focused)
		if Events.hint_requested.is_connected(_on_hint_requested):
			Events.hint_requested.disconnect(_on_hint_requested)
		if Events.subtitle_requested.is_connected(_on_subtitle_requested):
			Events.subtitle_requested.disconnect(_on_subtitle_requested)
		if Events.subtitle_canceled.is_connected(_on_subtitle_canceled):
			Events.subtitle_canceled.disconnect(_on_subtitle_canceled)
		if Events.subtitle_show_names_toggled.is_connected(_on_subtitle_show_names_toggled):
			Events.subtitle_show_names_toggled.disconnect(_on_subtitle_show_names_toggled)
	if is_instance_valid(GlobalSettings):
		if GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.disconnect(_on_setting_changed)
	var vp: Viewport = get_viewport()
	if is_instance_valid(vp) and vp.gui_focus_changed.is_connected(_on_gui_focus_changed):
		vp.gui_focus_changed.disconnect(_on_gui_focus_changed)
	_disconnect_focused_tab_bar()


## Loads initial persisted TTS preferences from [GlobalSettings].
func _load_initial_settings() -> void:
	if not is_instance_valid(GlobalSettings):
		return
	_tts_enabled = GlobalSettings.get_setting_bool(
		SETTINGS_SECTION, SETTINGS_KEY_TTS_ENABLED, SettingsSchema.DEFAULT_TTS_ENABLED
	)
	var raw_backend: Variant = GlobalSettings.get_setting(
		SETTINGS_SECTION, SettingsSchema.KEY_TTS_BACKEND, SettingsSchema.DEFAULT_TTS_BACKEND
	)
	_backend_mode = (
		raw_backend as String if raw_backend is String else SettingsSchema.DEFAULT_TTS_BACKEND
	)
	var raw_voice: Variant = GlobalSettings.get_setting(
		SETTINGS_SECTION, SettingsSchema.KEY_TTS_VOICE, SettingsSchema.DEFAULT_TTS_VOICE
	)
	_preferred_voice_id = (
		raw_voice as String if raw_voice is String else SettingsSchema.DEFAULT_TTS_VOICE
	)
	_speech_rate = GlobalSettings.get_setting_float(
		SETTINGS_SECTION, SettingsSchema.KEY_TTS_RATE, SettingsSchema.DEFAULT_TTS_RATE
	)
	_speech_volume = GlobalSettings.get_setting_float(
		SETTINGS_SECTION, SettingsSchema.KEY_TTS_VOLUME, SettingsSchema.DEFAULT_TTS_VOLUME
	)
	_ui_narration_enabled = GlobalSettings.get_setting_bool(
		SETTINGS_SECTION,
		SettingsSchema.KEY_TTS_UI_NARRATION,
		SettingsSchema.DEFAULT_TTS_UI_NARRATION
	)
	_subtitle_show_names = GlobalSettings.get_setting_bool(
		SETTINGS_SECTION,
		SettingsSchema.KEY_SUBTITLE_SHOW_NAMES,
		SettingsSchema.DEFAULT_SUBTITLE_SHOW_NAMES
	)


## Pushes current rate, volume, and preferred voice settings to the active backend.
func _apply_config_to_backend() -> void:
	if _backend == null:
		return
	_backend.set_rate(_speech_rate)
	_backend.set_volume(_speech_volume)
	_backend.set_voice_id(_preferred_voice_id)


## Ensures backend selection has run before first speech use.
func _ensure_backend_initialized() -> void:
	if not _backend_initialized:
		_initialize_backend()


## Selects the configured backend (auto, neural, or native) with graceful native fallback.
func _initialize_backend() -> void:
	if _backend_initialized and _backend != null:
		return

	var selected: TTSBackendBase = null
	if _backend_mode == BACKEND_MODE_NATIVE:
		selected = NativeDisplayServerBackend.new()
	else:
		selected = _probe_neural_backend()
		if _backend_mode == BACKEND_MODE_AUTO and (selected == null or not selected.is_available()):
			if selected != null:
				selected.cleanup()
			selected = NativeDisplayServerBackend.new()
		elif selected == null:
			selected = NativeDisplayServerBackend.new()

	set_backend(selected)
	print("TTSManager: Active TTS backend -> ", _backend.get_backend_name())

	if _tts_enabled and not _backend.is_available():
		_warn_if_backend_unavailable()


## Probes for the prebuilt sherpa-onnx neural CLI backend without blocking Web builds.
func _probe_neural_backend() -> TTSBackendBase:
	if _piper_probe_override.is_valid():
		var override_result: Variant = _piper_probe_override.call()
		if override_result is TTSBackendBase:
			return override_result as TTSBackendBase
		return null

	if OS.has_feature("web"):
		return null

	var sherpa_backend: SherpaCLIBackend = SherpaCLIBackend.new(self)
	if sherpa_backend.is_available():
		return sherpa_backend
	sherpa_backend.cleanup()
	return null


## Emits a clear one-time warning when TTS is enabled but no voice or backend is available.
func _warn_if_backend_unavailable() -> void:
	if _no_backend_warning_emitted:
		return
	_no_backend_warning_emitted = true
	push_warning(
		"TTSManager: Text-to-Speech is enabled, but no neural or OS voice backend is available."
	)


## Checks whether the ttsandy hold action is currently pressed via GestureInputManager or Input.
func _is_ttsandy_pressed() -> bool:
	if has_node("/root/GestureInputManager"):
		var gesture_mgr: Node = get_node("/root/GestureInputManager")
		if gesture_mgr.has_method(&"is_action_pressed"):
			var pressed_val: Variant = gesture_mgr.call(&"is_action_pressed", "ttsandy")
			if pressed_val is bool:
				return pressed_val as bool
	return Input.is_action_pressed(&"ttsandy")


## Strips BBCode tags, UI punctuation, and bracket decorations for clean phonetic pronunciation.
static func _sanitize_ui_text(raw_text: String) -> String:
	if _bbcode_regex == null:
		_bbcode_regex = RegEx.new()
		_bbcode_regex.compile(
			(
				"(?i)\\[/?(?:b|i|u|s|code|center|left|right|fill|indent|url|hint|img|font"
				+ "|font_size|color|bgcolor|fgcolor|outline_size|outline_color|pulse|wave"
				+ "|tornado|shake|fade|rainbow|table|cell|ul|ol|p|br|lb|rb)(?:[= ][^\\]]*)?\\]"
			)
		)
	var cleaned: String = _bbcode_regex.sub(raw_text, "", true)
	cleaned = cleaned.trim_suffix(":").strip_edges()
	cleaned = cleaned.replace("[", " ").replace("]", " ")
	cleaned = cleaned.replace("(", " ").replace(")", " ")
	while cleaned.contains("  "):
		cleaned = cleaned.replace("  ", " ")
	return cleaned.strip_edges()


## Extracts readable value or label text directly from a focused UI control.
func _get_control_value_text(control: Control) -> String:
	if control is OptionButton:
		var opt: OptionButton = control as OptionButton
		if opt.selected >= 0 and opt.selected < opt.get_item_count():
			return _sanitize_ui_text(opt.get_item_text(opt.selected))
		return ""
	if control is CheckBox or control is CheckButton:
		var chk: Button = control as Button
		var state_str: String = tr("On") if chk.button_pressed else tr("Off")
		var btn_label: String = _sanitize_ui_text(chk.text)
		return (btn_label + " " + state_str).strip_edges()
	if control is Range:
		var rng: Range = control as Range
		return String.num(rng.value, 2).trim_suffix(".00").trim_suffix("0").trim_suffix(".")
	if control is LineEdit:
		var le: LineEdit = control as LineEdit
		return _sanitize_ui_text(le.text if not le.text.is_empty() else le.placeholder_text)
	if control is HorrorButton:
		var horror_btn: HorrorButton = control as HorrorButton
		var raw_label: String = (
			horror_btn.custom_text if not horror_btn.custom_text.is_empty() else horror_btn.text
		)
		if raw_label.is_empty():
			return ""
		return _sanitize_ui_text(tr(raw_label))
	if control is TabBar:
		var tab_bar: TabBar = control as TabBar
		var tb_idx: int = tab_bar.current_tab
		var tb_count: int = tab_bar.tab_count
		var tb_title: String = (
			tab_bar.get_tab_title(tb_idx) if tb_idx >= 0 and tb_idx < tb_count else ""
		)
		return _format_tab_description(tb_idx, tb_count, tb_title)
	if control is TabContainer:
		var tab_container: TabContainer = control as TabContainer
		var tc_idx: int = tab_container.current_tab
		var tc_count: int = tab_container.get_tab_count()
		var tc_title: String = (
			tab_container.get_tab_title(tc_idx) if tc_idx >= 0 and tc_idx < tc_count else ""
		)
		return _format_tab_description(tc_idx, tc_count, tc_title)
	if control is Button:
		var btn: Button = control as Button
		return _sanitize_ui_text(btn.text)
	if control is Label:
		return _sanitize_ui_text((control as Label).text)
	return ""


## Formats the active tab title and 1-based position for [TabBar] and [TabContainer] controls.
func _format_tab_description(tab_idx: int, tab_count: int, raw_title: String) -> String:
	if tab_count <= 0 or tab_idx < 0 or tab_idx >= tab_count:
		return ""
	var tab_title: String = _sanitize_ui_text(tr(raw_title)) if not raw_title.is_empty() else ""
	if tab_title.is_empty():
		return tr("Tab %d of %d") % [tab_idx + 1, tab_count]
	return tr("%s, tab %d of %d") % [tab_title, tab_idx + 1, tab_count]


## Searches preceding siblings in the same container for a descriptive [Label] paired with control.
func _get_paired_label_text(control: Control) -> String:
	var parent: Node = control.get_parent()
	if not is_instance_valid(parent):
		return ""
	var idx: int = control.get_index()
	for i: int in range(idx - 1, -1, -1):
		var sibling: Node = parent.get_child(i)
		if sibling is Label:
			var text: String = _sanitize_ui_text((sibling as Label).text)
			if not text.is_empty():
				return text
		elif sibling is BaseButton or sibling is Range or sibling is LineEdit:
			break
	return ""


## Formats a 4-column keybind remap grid row for accessible narration.
func _get_control_remap_row_text(control: Control) -> String:
	var parent: Node = control.get_parent()
	if not is_instance_valid(parent) or not (parent is GridContainer):
		return ""
	var grid: GridContainer = parent as GridContainer
	if grid.columns != 4:
		return ""
	var idx: int = control.get_index()
	var row_start: int = (idx / 4) * 4
	if row_start + 3 >= grid.get_child_count():
		return ""

	var action_node: Node = grid.get_child(row_start)
	var primary_node: Node = grid.get_child(row_start + 1)
	var secondary_node: Node = grid.get_child(row_start + 2)
	if not (action_node is Label and primary_node is Button and secondary_node is Button):
		return ""

	var action_name: String = _sanitize_ui_text((action_node as Label).text)
	var primary_raw: String = _sanitize_ui_text((primary_node as Button).text)
	var secondary_raw: String = _sanitize_ui_text((secondary_node as Button).text)
	var none_label: String = tr("None")
	var primary_val: String = (
		none_label if primary_raw.is_empty() or primary_raw == "—" else primary_raw
	)
	var secondary_val: String = (
		none_label if secondary_raw.is_empty() or secondary_raw == "—" else secondary_raw
	)
	return tr("%s - primary %s, secondary %s") % [action_name, primary_val, secondary_val]


## Narrates newly focused UI controls when TTS and UI narration are enabled.
func _on_gui_focus_changed(control: Control) -> void:
	if control != _focused_tab_bar:
		_disconnect_focused_tab_bar()
	if control is TabBar:
		var tab_bar: TabBar = control as TabBar
		_focused_tab_bar = tab_bar
		if not tab_bar.tab_changed.is_connected(_on_focused_tab_bar_changed):
			tab_bar.tab_changed.connect(_on_focused_tab_bar_changed)
	if not _tts_enabled or not _ui_narration_enabled or not is_instance_valid(control):
		return
	var description: String = describe_ui_control(control)
	if not description.is_empty():
		speak(description, control)


## Disconnects the active [TabBar] tab-switch listener if one is tracked.
func _disconnect_focused_tab_bar() -> void:
	if is_instance_valid(_focused_tab_bar):
		if _focused_tab_bar.tab_changed.is_connected(_on_focused_tab_bar_changed):
			_focused_tab_bar.tab_changed.disconnect(_on_focused_tab_bar_changed)
	_focused_tab_bar = null


## Narrates the newly selected tab when the focused [TabBar] switches tabs.
func _on_focused_tab_bar_changed(_tab_idx: int) -> void:
	if not _tts_enabled or not _ui_narration_enabled:
		return
	if not is_instance_valid(_focused_tab_bar):
		_focused_tab_bar = null
		return
	var description: String = describe_ui_control(_focused_tab_bar)
	if not description.is_empty():
		speak(description, _focused_tab_bar)


## Handles live TTS enable/disable state updates from [signal Events.tts_state_changed].
func _on_tts_state_changed(enabled: bool) -> void:
	set_tts_enabled(enabled)


## Handles focused object narration requests from [signal Events.object_focused].
func _on_object_focused(text: String, caller: Node) -> void:
	speak(text, caller)


## Handles gameplay hint narration requests from [signal Events.hint_requested].
func _on_hint_requested(hint_text: String, _duration: float) -> void:
	speak(hint_text, self)


## Handles gameplay dialogue subtitle requests from [signal Events.subtitle_requested].
func _on_subtitle_requested(speaker: String, text: String, _duration: float) -> void:
	if not _tts_enabled:
		return
	var raw_dialogue: String = text.strip_edges()
	if raw_dialogue.is_empty():
		return
	var localized_dialogue: String = _sanitize_ui_text(tr(raw_dialogue))
	if localized_dialogue.is_empty():
		return
	var spoken_line: String = localized_dialogue
	var raw_speaker: String = speaker.strip_edges()
	if _subtitle_show_names and not raw_speaker.is_empty():
		var localized_speaker: String = _sanitize_ui_text(tr(raw_speaker))
		if not localized_speaker.is_empty():
			spoken_line = "%s: %s" % [localized_speaker, localized_dialogue]
	speak(spoken_line, self)


## Stops active subtitle narration when [signal Events.subtitle_canceled] fires.
func _on_subtitle_canceled() -> void:
	if not _tts_enabled:
		return
	stop()


## Updates live speaker-name narration preference from [signal Events.subtitle_show_names_toggled].
func _on_subtitle_show_names_toggled(show_names: bool) -> void:
	_subtitle_show_names = show_names


## Reacts live to TTS configuration and language updates from [GlobalSettings].
func _on_setting_changed(section: String, key: String, value: Variant) -> void:
	if section == SettingsSchema.SECTION_GAMEPLAY and key == SettingsSchema.KEY_LANGUAGE:
		invalidate_voice_cache()
		return
	if section != SettingsSchema.SECTION_ACCESSIBILITY:
		return

	if key == SettingsSchema.KEY_TTS_BACKEND and value is String:
		var new_mode: String = value as String
		if new_mode != _backend_mode:
			_backend_mode = new_mode
			reinitialize_backend()
	elif key == SettingsSchema.KEY_TTS_VOICE and value is String:
		_preferred_voice_id = value as String
		if _backend != null:
			_backend.set_voice_id(_preferred_voice_id)
	elif key == SettingsSchema.KEY_TTS_RATE and (value is float or value is int):
		_speech_rate = clampf(float(value), 0.5, 2.0)
		if _backend != null:
			_backend.set_rate(_speech_rate)
	elif key == SettingsSchema.KEY_TTS_VOLUME and (value is float or value is int):
		_speech_volume = clampf(float(value), 0.0, 100.0)
		if _backend != null:
			_backend.set_volume(_speech_volume)
	elif key == SettingsSchema.KEY_TTS_UI_NARRATION and value is bool:
		_ui_narration_enabled = value as bool
	elif key == SettingsSchema.KEY_SUBTITLE_SHOW_NAMES and value is bool:
		_subtitle_show_names = value as bool
