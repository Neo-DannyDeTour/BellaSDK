## Global autoload managing Text-to-Speech (TTS) synthesis with native and optional plugin backends.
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

## Default startup greeting spoken when the player enters the game with TTS enabled.
const DEFAULT_STARTUP_MESSAGE: String = "Text to speech enabled. Welcome to Bella SDK."

## Cooldown in milliseconds to suppress identical consecutive utterances.
const DEFAULT_DUPLICATE_COOLDOWN_MS: int = 200

## Default volume level passed to [method DisplayServer.tts_speak] (0 to 100).
const DEFAULT_NATIVE_VOLUME: int = 80

## Default pitch multiplier passed to [method DisplayServer.tts_speak].
const DEFAULT_NATIVE_PITCH: float = 1.0

## Default rate multiplier passed to [method DisplayServer.tts_speak].
const DEFAULT_NATIVE_RATE: float = 1.0

## Candidate resource paths probed at runtime for an optional Piper TTS backend adapter.
const PIPER_ADAPTER_PATHS: PackedStringArray = [
	"res://addons/piper_tts_extension/piper_tts_adapter.gd",
	"res://addons/piper_tts_extension/piper_backend.gd",
	"res://addons/piper_tts_extension/tts_manager.tscn",
	"res://addons/piper_tts_extension/tts_manager.gd",
]

## Startup greeting spoken when [method play_startup_message] is invoked.
@export var startup_message: String = DEFAULT_STARTUP_MESSAGE

## Cooldown window in milliseconds suppressing duplicate rapid speech requests.
@export var duplicate_cooldown_ms: int = DEFAULT_DUPLICATE_COOLDOWN_MS

## Current live enabled state synchronized with [GlobalSettings] and [Events].
var _tts_enabled: bool = false

## Active speech synthesis backend adapter.
var _backend: TTSBackendAdapter = null

## Tracks whether deferred or lazy backend initialization has completed.
var _backend_initialized: bool = false

## Tracks whether the missing voice/backend warning has been emitted since last enable.
var _no_backend_warning_emitted: bool = false

## Last normalized text spoken, used to suppress rapid identical duplicates.
var _last_spoken_text: String = ""

## Timestamp in milliseconds when the last utterance was dispatched.
var _last_spoken_time_ms: int = -1

## Optional override callable returning a [TTSBackendAdapter] for deterministic testing.
var _piper_probe_override: Callable = Callable()


## Base interface for Text-to-Speech backend adapters.
class TTSBackendAdapter:
	extends RefCounted

	## Returns the human-readable backend identifier.
	func get_backend_name() -> String:
		return "none"

	## Returns true if this backend can synthesize speech on the current platform.
	func is_available() -> bool:
		return false

	## Speaks [param text], optionally interrupting active speech. Returns true on dispatch.
	func speak(_text: String, _interrupt: bool = true) -> bool:
		return false

	## Immediately stops any active or queued speech playback.
	func stop() -> void:
		pass

	## Releases any owned resources or child nodes before backend teardown.
	func cleanup() -> void:
		pass

	## Notifies the backend when the active game locale changes.
	func on_locale_changed() -> void:
		pass


## Default backend adapter delegating speech synthesis to Godot's native [DisplayServer] API.
class NativeDisplayServerBackend:
	extends TTSBackendAdapter

	## Cached OS voice identifier resolved lazily from [DisplayServer].
	var _cached_voice_id: String = ""

	## Whether OS voice discovery has already been performed.
	var _voices_probed: bool = false

	## Locale string active when [member _cached_voice_id] was resolved.
	var _cached_locale: String = ""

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
			text,
			_cached_voice_id,
			DEFAULT_NATIVE_VOLUME,
			DEFAULT_NATIVE_PITCH,
			DEFAULT_NATIVE_RATE,
			0,
			interrupt
		)
		return true

	## Cancels active native speech using [method DisplayServer.tts_stop].
	func stop() -> void:
		if not _supports_native_tts():
			return
		DisplayServer.tts_stop()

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
		_voices_probed = false
		_cached_voice_id = ""

	## Resolves and caches an OS voice ID for the active locale without repeating queries.
	func _ensure_voice_resolved() -> void:
		var active_locale: String = TranslationServer.get_locale()
		if _voices_probed and _cached_locale == active_locale:
			return
		_voices_probed = true
		_cached_locale = active_locale
		_cached_voice_id = _discover_voice_id()

	## Queries [DisplayServer] for a matching locale voice with English and global fallbacks.
	func _discover_voice_id() -> String:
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

		var all_voices: Array[Dictionary] = DisplayServer.tts_get_voices()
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
	_tts_enabled = _load_initial_tts_setting()
	_connect_events()
	print("TTSManager: Autoload initialized. Enabled=", _tts_enabled)
	_initialize_backend.call_deferred()


## Cleans up signal subscriptions, active speech, and owned backend resources on exit.
func _exit_tree() -> void:
	_disconnect_events()
	stop()
	if _backend != null:
		_backend.cleanup()
		_backend = null


## Resets cached OS voice selection when the active translation locale changes.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and _backend != null:
		_backend.on_locale_changed()


## Speaks [param text] through the active backend when TTS is enabled.
## Supports both one-argument and two-argument caller signatures.
func speak(text: String, _caller: Node = null) -> void:
	if not _tts_enabled:
		return

	var raw_text: String = text.strip_edges()
	if raw_text.is_empty():
		return

	var clean_text: String = tr(raw_text).strip_edges()
	if clean_text.is_empty():
		return

	var now_ms: int = Time.get_ticks_msec()
	if (
		clean_text == _last_spoken_text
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


## Speaks the startup greeting when Text-to-Speech is enabled.
func play_startup_message() -> void:
	if not _tts_enabled:
		return
	speak(tr(startup_message), self)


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
	if not _tts_enabled:
		_no_backend_warning_emitted = false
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


## Replaces the active backend adapter (useful for plugins and unit tests).
func set_backend(adapter: TTSBackendAdapter) -> void:
	if _backend != null and _backend != adapter:
		_backend.stop()
		_backend.cleanup()
	_backend = adapter
	_backend_initialized = true
	_no_backend_warning_emitted = false
	backend_changed.emit(get_active_backend_name())


## Re-runs backend probing, preferring an optional Piper adapter over native [DisplayServer] speech.
func reinitialize_backend() -> void:
	_backend_initialized = false
	_initialize_backend()


## Invalidates cached native voice discovery so the next utterance resolves for the new locale.
func invalidate_voice_cache() -> void:
	if _backend is NativeDisplayServerBackend:
		(_backend as NativeDisplayServerBackend).invalidate_voice_cache()


## Connects [TTSManager] to global [Events] signals for toggles and object focus prompts.
func _connect_events() -> void:
	if is_instance_valid(Events):
		if not Events.tts_state_changed.is_connected(_on_tts_state_changed):
			Events.tts_state_changed.connect(_on_tts_state_changed)
		if not Events.object_focused.is_connected(_on_object_focused):
			Events.object_focused.connect(_on_object_focused)
	if is_instance_valid(GlobalSettings) and GlobalSettings.has_signal(&"setting_changed"):
		if not GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.connect(_on_setting_changed)


## Disconnects [TTSManager] listeners from global [Events] signals.
func _disconnect_events() -> void:
	if is_instance_valid(Events):
		if Events.tts_state_changed.is_connected(_on_tts_state_changed):
			Events.tts_state_changed.disconnect(_on_tts_state_changed)
		if Events.object_focused.is_connected(_on_object_focused):
			Events.object_focused.disconnect(_on_object_focused)
	if is_instance_valid(GlobalSettings) and GlobalSettings.has_signal(&"setting_changed"):
		if GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.disconnect(_on_setting_changed)


## Loads the initial persisted TTS enabled state from [GlobalSettings].
func _load_initial_tts_setting() -> bool:
	if not is_instance_valid(GlobalSettings):
		return false
	return GlobalSettings.get_setting_bool(SETTINGS_SECTION, SETTINGS_KEY_TTS_ENABLED, false)


## Ensures backend selection has run before first speech use.
func _ensure_backend_initialized() -> void:
	if not _backend_initialized:
		_initialize_backend()


## Selects the optional Piper plugin backend when available, falling back to native [DisplayServer].
func _initialize_backend() -> void:
	if _backend_initialized and _backend != null:
		return

	var selected: TTSBackendAdapter = _probe_piper_backend()
	if selected == null or not selected.is_available():
		if selected != null:
			selected.cleanup()
		selected = NativeDisplayServerBackend.new()

	set_backend(selected)
	print("TTSManager: Active TTS backend -> ", _backend.get_backend_name())

	if _tts_enabled and not _backend.is_available():
		_warn_if_backend_unavailable()


## Probes for an optional external Piper backend adapter without blocking Web or missing addons.
func _probe_piper_backend() -> TTSBackendAdapter:
	if _piper_probe_override.is_valid():
		var override_result: Variant = _piper_probe_override.call()
		if override_result is TTSBackendAdapter:
			return override_result as TTSBackendAdapter
		return null

	if OS.has_feature("web"):
		return null

	if Engine.has_singleton(&"PiperTTS"):
		var singleton_obj: Object = Engine.get_singleton(&"PiperTTS")
		var singleton_backend: PiperPluginBackend = PiperPluginBackend.new(singleton_obj, false)
		if singleton_backend.is_available():
			return singleton_backend

	if ClassDB.class_exists(&"PiperTTS") and ClassDB.can_instantiate(&"PiperTTS"):
		var raw_instance: Variant = ClassDB.instantiate(&"PiperTTS")
		if raw_instance is Object:
			var plugin_obj: Object = raw_instance as Object
			if plugin_obj is Node:
				add_child(plugin_obj as Node)
			var class_backend: PiperPluginBackend = PiperPluginBackend.new(plugin_obj, true)
			if class_backend.is_available():
				return class_backend
			class_backend.cleanup()

	for adapter_path: String in PIPER_ADAPTER_PATHS:
		if not ResourceLoader.exists(adapter_path):
			continue
		var loaded_res: Resource = ResourceLoader.load(adapter_path)
		var plugin_instance: Object = _instantiate_piper_resource(loaded_res)
		if plugin_instance == null:
			continue
		if plugin_instance is Node:
			add_child(plugin_instance as Node)
		var resource_backend: PiperPluginBackend = PiperPluginBackend.new(plugin_instance, true)
		if resource_backend.is_available():
			return resource_backend
		resource_backend.cleanup()

	return null


## Safely instantiates a loaded optional Piper [PackedScene] or [Script] resource.
func _instantiate_piper_resource(resource: Resource) -> Object:
	if resource == null:
		return null
	if resource is PackedScene:
		var packed_scene: PackedScene = resource as PackedScene
		return packed_scene.instantiate()
	if resource is Script:
		var script_res: Script = resource as Script
		if script_res.resource_path == get_script().resource_path:
			return null
		if script_res.can_instantiate():
			var instance: Variant = script_res.call(&"new")
			if instance is Object:
				return instance as Object
	return null


## Emits a clear one-time warning when TTS is enabled but no voice or backend is available.
func _warn_if_backend_unavailable() -> void:
	if _no_backend_warning_emitted:
		return
	_no_backend_warning_emitted = true
	push_warning(
		"TTSManager: Text-to-Speech is enabled, but no OS voice or plugin backend is available."
	)


## Handles live TTS enable/disable state updates from [signal Events.tts_state_changed].
func _on_tts_state_changed(enabled: bool) -> void:
	set_tts_enabled(enabled)


## Handles focused object narration requests from [signal Events.object_focused].
func _on_object_focused(text: String, caller: Node) -> void:
	speak(text, caller)


## Invalidates native TTS voice cache whenever the active language preference changes.
func _on_setting_changed(section: String, key: String, _value: Variant) -> void:
	if section == SettingsSchema.SECTION_GAMEPLAY and key == SettingsSchema.KEY_LANGUAGE:
		invalidate_voice_cache()
