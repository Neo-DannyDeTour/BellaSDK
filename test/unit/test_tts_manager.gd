## Unit tests for [TTSManager] verifying signals, toggles, interrupts, and backend fallback.
class_name TestTTSManager
extends GutTest

@warning_ignore("inferred_declaration")
const TTS_MANAGER_SCRIPT := preload("res://core/audio/tts_manager.gd")

## The isolated [TTSManager] instance under test.
var _tts_manager: Node = null

## Saved GlobalSettings TTS flag restored after each test.
var _saved_tts_setting: bool = false

## Temporary filesystem directories created during a test and cleaned up in after_each().
var _temp_dirs: Array[String] = []


## Configurable mock backend recording speak and stop invocations.
class MockTTSBackend:
	extends TTS_MANAGER_SCRIPT.TTSBackendAdapter

	## Backend identifier reported by this mock.
	var backend_name: String = "mock_backend"

	## Whether this mock reports itself as available.
	var available: bool = true

	## Recorded spoken utterances in dispatch order.
	var spoken_texts: Array[String] = []

	## Recorded interrupt flags matching each speak call.
	var interrupt_flags: Array[bool] = []

	## Number of times [method stop] was called.
	var stop_count: int = 0

	## Returns the configured mock backend name.
	func get_backend_name() -> String:
		return backend_name

	## Returns whether this mock backend is available.
	func is_available() -> bool:
		return available

	## Records [param text] and [param interrupt] when available.
	func speak(text: String, interrupt: bool = true) -> bool:
		if not available:
			return false
		spoken_texts.append(text)
		interrupt_flags.append(interrupt)
		return true

	## Records a stop invocation.
	func stop() -> void:
		stop_count += 1


## Mock external Piper plugin exposing a one-argument speak() and stop().
class MockOneArgPiperPlugin:
	extends RefCounted

	## Whether this plugin reports itself as available.
	var ready: bool = true

	## Recorded spoken texts.
	var spoken: Array[String] = []

	## Recorded stop calls.
	var stop_calls: int = 0

	## Returns plugin availability.
	func is_available() -> bool:
		return ready

	## Records a one-argument speech request.
	func speak(text: String) -> void:
		spoken.append(text)

	## Records a stop request.
	func stop() -> void:
		stop_calls += 1


## Mock external Piper plugin exposing a two-argument speak(text, interrupt).
class MockTwoArgPiperPlugin:
	extends RefCounted

	## Recorded spoken texts.
	var spoken: Array[String] = []

	## Recorded interrupt flags.
	var interrupts: Array[bool] = []

	## Records a two-argument speech request.
	func speak(text: String, interrupt: bool) -> void:
		spoken.append(text)
		interrupts.append(interrupt)


## Captures initial GlobalSettings state and creates a fresh [TTSManager] instance.
func before_each() -> void:
	print("TestTTSManager: Setting up isolated TTSManager test environment.")
	if is_instance_valid(GlobalSettings):
		_saved_tts_setting = GlobalSettings.get_setting_bool("Accessibility", "tts_enabled", false)
		GlobalSettings.save_setting("Accessibility", "tts_enabled", false, false)

	_tts_manager = TTS_MANAGER_SCRIPT.new()
	add_child_autofree(_tts_manager)


## Restores GlobalSettings and clears temporary references after each test.
func after_each() -> void:
	print("TestTTSManager: Tearing down TTSManager test environment.")
	if is_instance_valid(GlobalSettings):
		GlobalSettings.save_setting("Accessibility", "tts_enabled", _saved_tts_setting, false)
	if is_instance_valid(Events):
		Events.tts_state_changed.emit(_saved_tts_setting)
	for temp_dir: String in _temp_dirs:
		_cleanup_temp_dir(temp_dir)
	_temp_dirs.clear()
	_tts_manager = null


## Creates a unique temporary directory under user:// and registers it for cleanup.
func _make_temp_dir(tag: String) -> String:
	var dir_path: String = ProjectSettings.globalize_path(
		"user://tts_test_%s_%d" % [tag, Time.get_ticks_usec()]
	)
	DirAccess.make_dir_recursive_absolute(dir_path)
	_temp_dirs.append(dir_path)
	return dir_path


## Writes an empty placeholder file at [param file_path], creating parent directories if needed.
func _touch_file(file_path: String) -> void:
	DirAccess.make_dir_recursive_absolute(file_path.get_base_dir())
	var fh: FileAccess = FileAccess.open(file_path, FileAccess.WRITE)
	if fh != null:
		fh.store_string("stub")
		fh.close()


## Recursively removes a temporary test directory created by [method _make_temp_dir].
func _cleanup_temp_dir(dir_path: String) -> void:
	if dir_path.is_empty() or not DirAccess.dir_exists_absolute(dir_path):
		return
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while not entry.is_empty():
		if entry != "." and entry != "..":
			var child_path: String = dir_path.path_join(entry)
			if dir.current_is_dir():
				_cleanup_temp_dir(child_path)
			else:
				DirAccess.remove_absolute(child_path)
		entry = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(dir_path)


## Verifies project settings enable Godot native TTS and autoload resolves via SystemLocator.
func test_project_settings_and_autoload_resolution() -> void:
	print("TestTTSManager: Verifying project.godot TTS setting and SystemLocator resolution.")
	var raw_tts_setting: Variant = ProjectSettings.get_setting(
		"audio/general/text_to_speech", false
	)
	assert_true(
		raw_tts_setting is bool and raw_tts_setting == true,
		"project.godot must enable audio/general/text_to_speech."
	)

	SystemLocator.clear_cache()
	var resolved: Node = SystemLocator.get_tts_manager()
	assert_not_null(
		resolved, "SystemLocator.get_tts_manager() must return the TTSManager autoload."
	)
	assert_true(resolved.has_method(&"speak"), "Resolved TTSManager must expose speak().")
	assert_true(
		resolved.has_method(&"play_startup_message"),
		"Resolved TTSManager must expose play_startup_message()."
	)


## Verifies initial Accessibility/tts_enabled setting is loaded on _ready().
func test_loads_initial_setting_from_global_settings() -> void:
	print("TestTTSManager: Testing initial GlobalSettings load.")
	GlobalSettings.save_setting("Accessibility", "tts_enabled", true, false)

	var enabled_manager: Node = TTS_MANAGER_SCRIPT.new()
	add_child_autofree(enabled_manager)

	var is_enabled: Variant = enabled_manager.call(&"is_tts_enabled")
	assert_true(
		is_enabled is bool and is_enabled == true,
		"TTSManager must initialize enabled state from GlobalSettings."
	)


## Verifies Events.tts_state_changed enables speech and immediately stops speech on disable.
func test_tts_state_changed_toggle_and_stop() -> void:
	print("TestTTSManager: Testing live tts_state_changed toggle handling.")
	var mock_backend: MockTTSBackend = MockTTSBackend.new()
	_tts_manager.call(&"set_backend", mock_backend)

	_tts_manager.call(&"speak", "Should not speak while disabled")
	assert_eq(mock_backend.spoken_texts.size(), 0, "Disabled TTSManager must ignore speak().")

	Events.tts_state_changed.emit(true)
	_tts_manager.call(&"speak", "Now enabled")
	assert_eq(mock_backend.spoken_texts.size(), 1, "Enabled TTSManager must dispatch speak().")
	assert_eq(mock_backend.spoken_texts[0], "Now enabled")

	var stops_before_disable: int = mock_backend.stop_count
	Events.tts_state_changed.emit(false)
	assert_gt(
		mock_backend.stop_count,
		stops_before_disable,
		"Disabling TTS must immediately stop active speech."
	)

	_tts_manager.call(&"speak", "Ignored again")
	assert_eq(mock_backend.spoken_texts.size(), 1, "Disabled TTSManager must drop new requests.")


## Verifies 1-arg speak, 2-arg speak, play_startup_message, and Events.object_focused routing.
func test_all_speech_entry_points() -> void:
	print(
		"TestTTSManager: Testing speak(1-arg), speak(2-arg), startup message, and object_focused."
	)
	var mock_backend: MockTTSBackend = MockTTSBackend.new()
	_tts_manager.call(&"set_backend", mock_backend)
	_tts_manager.call(&"set_tts_enabled", true)

	_tts_manager.call(&"play_startup_message")
	_tts_manager.call(&"speak", "Two boxes ahead")
	_tts_manager.call(&"speak", "Press E to interact", self)
	Events.object_focused.emit("Power Switch", self)

	assert_eq(mock_backend.spoken_texts.size(), 4, "All four speech entry points must dispatch.")
	assert_eq(mock_backend.spoken_texts[0], TTS_MANAGER_SCRIPT.DEFAULT_STARTUP_MESSAGE)
	assert_eq(mock_backend.spoken_texts[1], "Two boxes ahead")
	assert_eq(mock_backend.spoken_texts[2], "Press E to interact")
	assert_eq(mock_backend.spoken_texts[3], "Power Switch")


## Verifies play_startup_message and object_focused do nothing when TTS is disabled.
func test_disabled_ignores_startup_and_object_focused() -> void:
	print("TestTTSManager: Testing disabled no-op behavior for startup and focus events.")
	var mock_backend: MockTTSBackend = MockTTSBackend.new()
	_tts_manager.call(&"set_backend", mock_backend)
	_tts_manager.call(&"set_tts_enabled", false)

	_tts_manager.call(&"play_startup_message")
	Events.object_focused.emit("Keycard Reader", self)

	assert_eq(mock_backend.spoken_texts.size(), 0, "Disabled TTS must not speak any prompts.")


## Verifies rapid consecutive speech interrupts prior speech and suppresses identical duplicates.
func test_interrupt_and_rapid_duplicate_suppression() -> void:
	print("TestTTSManager: Testing interrupt behavior and duplicate suppression.")
	var mock_backend: MockTTSBackend = MockTTSBackend.new()
	_tts_manager.call(&"set_backend", mock_backend)
	_tts_manager.call(&"set_tts_enabled", true)

	Events.object_focused.emit("Valve A", self)
	Events.object_focused.emit("Valve A", self)
	Events.object_focused.emit("Valve B", self)

	assert_eq(
		mock_backend.spoken_texts.size(),
		2,
		"Rapid duplicate utterance within cooldown should be suppressed."
	)
	assert_eq(mock_backend.spoken_texts[0], "Valve A")
	assert_eq(mock_backend.spoken_texts[1], "Valve B")
	assert_true(mock_backend.interrupt_flags[0], "First utterance should request interrupt.")
	assert_true(
		mock_backend.interrupt_flags[1], "Second utterance should interrupt previous speech."
	)
	assert_gte(mock_backend.stop_count, 2, "Each new speech request must stop prior speech.")


## Verifies fallback to NativeDisplayServerBackend when optional Piper adapter is absent.
func test_fallback_to_native_backend_when_piper_absent() -> void:
	print("TestTTSManager: Testing fallback to native DisplayServer backend.")
	_tts_manager.set(&"_piper_probe_override", func() -> Variant: return null)
	_tts_manager.call(&"reinitialize_backend")

	var backend_name: Variant = _tts_manager.call(&"get_active_backend_name")
	assert_eq(
		backend_name,
		"native_display_server",
		"TTSManager must fall back to native_display_server when Piper is absent."
	)


## Verifies fallback to native backend when an optional Piper adapter reports unavailable.
func test_fallback_to_native_when_piper_unavailable() -> void:
	print("TestTTSManager: Testing fallback when Piper adapter is unavailable.")
	var unavailable_piper: MockTTSBackend = MockTTSBackend.new()
	unavailable_piper.backend_name = "piper_plugin"
	unavailable_piper.available = false

	_tts_manager.set(&"_piper_probe_override", func() -> Variant: return unavailable_piper)
	_tts_manager.call(&"reinitialize_backend")

	var backend_name: Variant = _tts_manager.call(&"get_active_backend_name")
	assert_eq(
		backend_name,
		"native_display_server",
		"Unavailable Piper adapter must fall back to native_display_server."
	)


## Verifies optional Piper plugin adapter is selected and wraps 1-arg and 2-arg plugins.
func test_piper_plugin_adapter_selection_and_wrapping() -> void:
	print("TestTTSManager: Testing optional Piper plugin backend selection and calls.")
	var one_arg_plugin: MockOneArgPiperPlugin = MockOneArgPiperPlugin.new()
	var piper_backend: TTS_MANAGER_SCRIPT.PiperPluginBackend = (
		TTS_MANAGER_SCRIPT.PiperPluginBackend.new(one_arg_plugin, false)
	)
	_tts_manager.set(&"_piper_probe_override", func() -> Variant: return piper_backend)
	_tts_manager.call(&"reinitialize_backend")
	_tts_manager.call(&"set_tts_enabled", true)

	assert_eq(_tts_manager.call(&"get_active_backend_name"), "piper_plugin")
	_tts_manager.call(&"speak", "Neural voice active")
	assert_eq(one_arg_plugin.spoken.size(), 1)
	assert_eq(one_arg_plugin.spoken[0], "Neural voice active")
	assert_gte(one_arg_plugin.stop_calls, 1)

	var two_arg_plugin: MockTwoArgPiperPlugin = MockTwoArgPiperPlugin.new()
	var two_arg_backend: TTS_MANAGER_SCRIPT.PiperPluginBackend = (
		TTS_MANAGER_SCRIPT.PiperPluginBackend.new(two_arg_plugin, false)
	)
	_tts_manager.call(&"set_backend", two_arg_backend)
	_tts_manager.call(&"speak", "Interruptible neural voice")
	assert_eq(two_arg_plugin.spoken.size(), 1)
	assert_eq(two_arg_plugin.spoken[0], "Interruptible neural voice")
	assert_true(two_arg_plugin.interrupts[0])


## Verifies warning state is flagged cleanly when enabled with no available voice or backend.
func test_unavailable_backend_sets_warning_flag_without_error() -> void:
	print("TestTTSManager: Testing unavailable backend warning behavior.")
	var unavailable_backend: MockTTSBackend = MockTTSBackend.new()
	unavailable_backend.available = false
	_tts_manager.call(&"set_backend", unavailable_backend)

	_tts_manager.call(&"set_tts_enabled", true)
	_tts_manager.call(&"speak", "No voice available")

	var warned: Variant = _tts_manager.get(&"_no_backend_warning_emitted")
	assert_true(
		warned is bool and warned == true,
		"TTSManager must emit a warning when enabled with no available backend."
	)
	assert_eq(unavailable_backend.spoken_texts.size(), 0)


## Verifies SherpaCLIBackend builds valid CLI flags for Kokoro female and Piper VITS voices.
func test_sherpa_cli_build_args_kokoro_and_vits() -> void:
	var kokoro_voice: Dictionary = {
		"kind": "kokoro",
		"locale": "en",
		"model_path": "/tmp/kokoro/model.int8.onnx",
		"voices_path": "/tmp/kokoro/voices.bin",
		"tokens_path": "/tmp/kokoro/tokens.txt",
		"data_dir": "/tmp/kokoro/espeak-ng-data",
		"dict_dir": "/tmp/kokoro/dict",
		"lexicon": "/tmp/kokoro/lexicon-us-en.txt",
		"sid": 2,
	}
	var kokoro_args: PackedStringArray = SherpaCLIBackend.build_cli_args(
		kokoro_voice, "Hello Bella", 1.25, "/tmp/out.wav"
	)
	assert_true(kokoro_args.has("--kokoro-model=/tmp/kokoro/model.int8.onnx"))
	assert_true(kokoro_args.has("--kokoro-voices=/tmp/kokoro/voices.bin"))
	assert_true(kokoro_args.has("--kokoro-tokens=/tmp/kokoro/tokens.txt"))
	assert_true(kokoro_args.has("--kokoro-data-dir=/tmp/kokoro/espeak-ng-data"))
	assert_true(kokoro_args.has("--kokoro-dict-dir=/tmp/kokoro/dict"))
	assert_true(kokoro_args.has("--kokoro-lexicon=/tmp/kokoro/lexicon-us-en.txt"))
	assert_true(kokoro_args.has("--kokoro-lang=en"))
	assert_true(kokoro_args.has("--kokoro-length-scale=0.8"))
	assert_true(kokoro_args.has("--sid=2"))
	assert_eq(kokoro_args[kokoro_args.size() - 1], "Hello Bella")

	var spanish_kokoro: Dictionary = kokoro_voice.duplicate()
	spanish_kokoro["locale"] = "es"
	spanish_kokoro["sid"] = 28
	var spanish_args: PackedStringArray = SherpaCLIBackend.build_cli_args(
		spanish_kokoro, "Hola Bella", 1.0, "/tmp/es.wav"
	)
	assert_true(spanish_args.has("--kokoro-dict-dir=/tmp/kokoro/dict"))
	assert_true(spanish_args.has("--kokoro-lang=es"))
	assert_true(spanish_args.has("--sid=28"))

	var vits_voice: Dictionary = {
		"kind": "vits",
		"locale": "ru",
		"model_path": "/tmp/irina/ru_RU-irina-medium.onnx",
		"tokens_path": "/tmp/irina/tokens.txt",
		"data_dir": "/tmp/irina/espeak-ng-data",
		"sid": 0,
	}
	var vits_args: PackedStringArray = SherpaCLIBackend.build_cli_args(
		vits_voice, "Привет", 1.0, "/tmp/ru.wav"
	)
	assert_true(vits_args.has("--vits-model=/tmp/irina/ru_RU-irina-medium.onnx"))
	assert_true(vits_args.has("--vits-tokens=/tmp/irina/tokens.txt"))
	assert_true(vits_args.has("--vits-data-dir=/tmp/irina/espeak-ng-data"))
	assert_true(vits_args.has("--vits-length-scale=1.0"))
	assert_true(vits_args.has("--output-filename=/tmp/ru.wav"))
	assert_false(vits_args.has("--kokoro-dict-dir=/tmp/kokoro/dict"))
	assert_false(vits_args.has("--kokoro-lang=ru"))


## Verifies SherpaCLIBackend parses valid 16-bit PCM RIFF WAV bytes into an AudioStreamWAV.
func test_sherpa_cli_parse_wav_bytes() -> void:
	var wav_bytes: PackedByteArray = PackedByteArray()
	wav_bytes.resize(48)
	# RIFF header
	wav_bytes[0] = 0x52
	wav_bytes[1] = 0x49
	wav_bytes[2] = 0x46
	wav_bytes[3] = 0x46
	wav_bytes.encode_u32(4, 40)
	# WAVE
	wav_bytes[8] = 0x57
	wav_bytes[9] = 0x41
	wav_bytes[10] = 0x56
	wav_bytes[11] = 0x45
	# fmt chunk
	wav_bytes[12] = 0x66
	wav_bytes[13] = 0x6D
	wav_bytes[14] = 0x74
	wav_bytes[15] = 0x20
	wav_bytes.encode_u32(16, 16)
	wav_bytes.encode_u16(20, 1)
	wav_bytes.encode_u16(22, 1)
	wav_bytes.encode_u32(24, 22050)
	wav_bytes.encode_u32(28, 44100)
	wav_bytes.encode_u16(32, 2)
	wav_bytes.encode_u16(34, 16)
	# data chunk (4 bytes = 2 samples)
	wav_bytes[36] = 0x64
	wav_bytes[37] = 0x61
	wav_bytes[38] = 0x74
	wav_bytes[39] = 0x61
	wav_bytes.encode_u32(40, 4)

	var stream: AudioStreamWAV = SherpaCLIBackend.parse_wav_bytes(wav_bytes)
	assert_not_null(stream, "Valid 16-bit WAV bytes must parse into AudioStreamWAV.")
	assert_eq(stream.mix_rate, 22050)
	assert_false(stream.stereo)
	assert_eq(stream.data.size(), 4)


## Verifies describe_ui_control formats paired labels, toggles, and 4-column remap rows.
func test_ui_control_narration_and_remap_grid() -> void:
	var row_box: HBoxContainer = HBoxContainer.new()
	add_child_autofree(row_box)
	var lbl: Label = Label.new()
	lbl.text = "Subtitles:"
	var toggle: CheckButton = CheckButton.new()
	toggle.button_pressed = true
	row_box.add_child(lbl)
	row_box.add_child(toggle)

	var described: Variant = _tts_manager.call(&"describe_ui_control", toggle)
	assert_eq(described, "Subtitles - On")

	var remap_grid: GridContainer = GridContainer.new()
	remap_grid.columns = 4
	add_child_autofree(remap_grid)
	var act_lbl: Label = Label.new()
	act_lbl.text = "Jump"
	var pri_btn: Button = Button.new()
	pri_btn.text = "Space"
	var sec_btn: Button = Button.new()
	sec_btn.text = "—"
	var reset_btn: Button = Button.new()
	reset_btn.text = "Reset"
	remap_grid.add_child(act_lbl)
	remap_grid.add_child(pri_btn)
	remap_grid.add_child(sec_btn)
	remap_grid.add_child(reset_btn)

	var remap_desc: Variant = _tts_manager.call(&"describe_ui_control", pri_btn)
	assert_eq(remap_desc, "Jump - primary Space, secondary None")


## Verifies gameplay hint events are narrated when TTS is enabled.
func test_hint_requested_event_narrates_when_enabled() -> void:
	var mock_backend: MockTTSBackend = MockTTSBackend.new()
	_tts_manager.call(&"set_backend", mock_backend)
	_tts_manager.call(&"set_tts_enabled", true)

	Events.hint_requested.emit("Press E to interact", 3.0)
	assert_eq(mock_backend.spoken_texts.size(), 1)
	assert_eq(mock_backend.spoken_texts[0], "Press E to interact")


## Verifies native backend mode bypasses neural backend probing.
func test_backend_mode_native_skips_neural_probe() -> void:
	var mock_neural: MockTTSBackend = MockTTSBackend.new()
	mock_neural.backend_name = "sherpa_cli"
	mock_neural.available = true
	_tts_manager.set(&"_piper_probe_override", func() -> Variant: return mock_neural)
	_tts_manager.set(&"_backend_mode", "native")
	_tts_manager.call(&"reinitialize_backend")

	assert_eq(_tts_manager.call(&"get_active_backend_name"), "native_display_server")


## Verifies SherpaCLIBackend discovers dict/ and optional lexicon files inside Kokoro folders.
func test_sherpa_cli_discovers_kokoro_dict_and_lexicons() -> void:
	var models_root: String = _make_temp_dir("kokoro_discover")
	var kokoro_dir: String = models_root.path_join("kokoro-int8-multi-lang-v1_0")
	DirAccess.make_dir_recursive_absolute(kokoro_dir.path_join("dict"))
	DirAccess.make_dir_recursive_absolute(kokoro_dir.path_join("espeak-ng-data"))
	_touch_file(kokoro_dir.path_join("tokens.txt"))
	_touch_file(kokoro_dir.path_join("voices.bin"))
	_touch_file(kokoro_dir.path_join("model.int8.onnx"))
	_touch_file(kokoro_dir.path_join("lexicon-us-en.txt"))
	_touch_file(kokoro_dir.path_join("lexicon-zh.txt"))

	var backend: SherpaCLIBackend = SherpaCLIBackend.new(
		null, "/tmp/fake-sherpa-bin", PackedStringArray([models_root])
	)
	var voices: Array[Dictionary] = backend.get_available_voices()
	assert_eq(voices.size(), 3, "Kokoro folder must register all three female speaker presets.")

	var found_dora: Dictionary = {}
	for entry: Dictionary in voices:
		assert_eq(str(entry.get("dict_dir", "")), kokoro_dir.path_join("dict"))
		var expected_lexicon: String = (
			kokoro_dir.path_join("lexicon-us-en.txt") + "," + kokoro_dir.path_join("lexicon-zh.txt")
		)
		assert_eq(str(entry.get("lexicon", "")), expected_lexicon)
		if str(entry.get("id", "")) == "kokoro:ef_dora":
			found_dora = entry

	assert_false(found_dora.is_empty(), "Spanish Kokoro speaker kokoro:ef_dora must be discovered.")
	assert_eq(str(found_dora.get("locale", "")), "es")
	backend.cleanup()


## Verifies NeuralTTSInstaller resolves v1.12.14 Windows archive and detects incomplete models.
func test_neural_tts_installer_windows_archive_and_incomplete_detection() -> void:
	assert_eq(
		NeuralTTSInstaller.get_platform_runtime_archive("Windows"),
		"sherpa-onnx-v1.12.14-win-x64-shared.tar.bz2",
		"Windows archive must match official sherpa-onnx v1.12.14 release asset."
	)
	assert_eq(
		NeuralTTSInstaller.get_platform_runtime_archive("Linux"),
		"sherpa-onnx-v1.12.14-linux-x64-shared.tar.bz2"
	)
	assert_eq(
		NeuralTTSInstaller.get_platform_runtime_archive("macOS"),
		"sherpa-onnx-v1.12.14-osx-universal2-shared.tar.bz2"
	)

	var temp_root: String = _make_temp_dir("installer_check")
	var kokoro_dir: String = temp_root.path_join("kokoro-int8-multi-lang-v1_0")
	DirAccess.make_dir_recursive_absolute(kokoro_dir)
	assert_false(
		NeuralTTSInstaller.is_kokoro_model_complete(kokoro_dir),
		"Empty Kokoro directory must be treated as incomplete."
	)

	_touch_file(kokoro_dir.path_join("tokens.txt"))
	_touch_file(kokoro_dir.path_join("voices.bin"))
	_touch_file(kokoro_dir.path_join("model.int8.onnx"))
	DirAccess.make_dir_recursive_absolute(kokoro_dir.path_join("espeak-ng-data"))
	assert_false(
		NeuralTTSInstaller.is_kokoro_model_complete(kokoro_dir),
		"Kokoro directory missing dict/ must be treated as incomplete."
	)

	DirAccess.make_dir_recursive_absolute(kokoro_dir.path_join("dict"))
	assert_true(
		NeuralTTSInstaller.is_kokoro_model_complete(kokoro_dir),
		"Kokoro directory with tokens, voices, dict, espeak-ng-data, and .onnx must be complete."
	)

	var vits_dir: String = temp_root.path_join("vits-piper-ru_RU-irina-medium")
	DirAccess.make_dir_recursive_absolute(vits_dir)
	assert_false(
		NeuralTTSInstaller.is_vits_model_complete(vits_dir),
		"Empty VITS directory must be treated as incomplete."
	)
	_touch_file(vits_dir.path_join("tokens.txt"))
	_touch_file(vits_dir.path_join("ru_RU-irina-medium.onnx"))
	DirAccess.make_dir_recursive_absolute(vits_dir.path_join("espeak-ng-data"))
	assert_true(
		NeuralTTSInstaller.is_vits_model_complete(vits_dir),
		"VITS directory with tokens, espeak-ng-data, and .onnx must be complete."
	)


## Verifies non-zero CLI exit logs once, triggers system fallback in auto mode, and updates status.
func test_sherpa_cli_failure_logs_once_and_falls_back_in_auto_mode() -> void:
	var models_root: String = _make_temp_dir("cli_fallback")
	var kokoro_dir: String = models_root.path_join("kokoro-int8-multi-lang-v1_0")
	DirAccess.make_dir_recursive_absolute(kokoro_dir.path_join("dict"))
	DirAccess.make_dir_recursive_absolute(kokoro_dir.path_join("espeak-ng-data"))
	_touch_file(kokoro_dir.path_join("tokens.txt"))
	_touch_file(kokoro_dir.path_join("voices.bin"))
	_touch_file(kokoro_dir.path_join("model.int8.onnx"))

	var sherpa_backend: SherpaCLIBackend = SherpaCLIBackend.new(
		_tts_manager, "/tmp/fake-sherpa-bin", PackedStringArray([models_root])
	)
	sherpa_backend.set(
		&"_execute_override",
		func(_bin: String, _args: PackedStringArray, _out_wav: String) -> Dictionary:
			return {"exit_code": -1, "output": "missing kokoro dict_dir"}
	)

	var fallback_mock: MockTTSBackend = MockTTSBackend.new()
	fallback_mock.backend_name = "native_display_server"
	fallback_mock.available = true
	_tts_manager.set(&"_native_fallback_override", func() -> Variant: return fallback_mock)
	_tts_manager.set(&"_backend_mode", "auto")
	_tts_manager.call(&"set_backend", sherpa_backend)
	_tts_manager.call(&"set_tts_enabled", true)

	assert_eq(_tts_manager.call(&"get_backend_status_summary"), "Neural TTS Ready")

	_tts_manager.call(&"speak", "Fallback speech test")

	assert_push_error_count(1, "Simulated non-zero CLI exit must log an error once.")
	assert_eq(
		_tts_manager.call(&"get_active_backend_name"),
		"native_display_server",
		"Auto mode must switch to native fallback after neural CLI synthesis fails."
	)
	assert_eq(
		_tts_manager.call(&"get_backend_status_summary"),
		"System Voice (Fallback)",
		"Status summary must report fallback instead of Neural TTS Ready."
	)
	assert_eq(fallback_mock.spoken_texts.size(), 1)
	assert_eq(fallback_mock.spoken_texts[0], "Fallback speech test")


## Verifies forced neural mode logs CLI failure once and stops reporting Neural TTS Ready.
func test_sherpa_cli_failure_in_neural_mode_degrades_status_and_logs_once() -> void:
	var models_root: String = _make_temp_dir("cli_neural_fail")
	var kokoro_dir: String = models_root.path_join("kokoro-int8-multi-lang-v1_0")
	DirAccess.make_dir_recursive_absolute(kokoro_dir.path_join("dict"))
	DirAccess.make_dir_recursive_absolute(kokoro_dir.path_join("espeak-ng-data"))
	_touch_file(kokoro_dir.path_join("tokens.txt"))
	_touch_file(kokoro_dir.path_join("voices.bin"))
	_touch_file(kokoro_dir.path_join("model.int8.onnx"))

	var sherpa_backend: SherpaCLIBackend = SherpaCLIBackend.new(
		_tts_manager, "/tmp/fake-sherpa-bin", PackedStringArray([models_root])
	)
	sherpa_backend.set(
		&"_execute_override",
		func(_bin: String, _args: PackedStringArray, _out_wav: String) -> Dictionary:
			return {"exit_code": 1, "output": "onnx runtime error"}
	)

	_tts_manager.set(&"_backend_mode", "neural")
	_tts_manager.call(&"set_backend", sherpa_backend)
	_tts_manager.call(&"set_tts_enabled", true)

	_tts_manager.call(&"speak", "First failing utterance")
	_tts_manager.call(&"speak", "Second failing utterance")

	assert_push_error_count(1, "Repeated CLI synthesis failures must log the error only once.")
	assert_eq(_tts_manager.call(&"get_active_backend_name"), "sherpa_cli")
	assert_ne(
		_tts_manager.call(&"get_backend_status_summary"),
		"Neural TTS Ready",
		"Failed neural backend must stop reporting Neural TTS Ready."
	)


## Verifies settings install button shifts focus before disabling and speaks status updates.
func test_subs_audio_section_install_focus_and_announcements() -> void:
	var section: AccessibilitySubsAudioSection = AccessibilitySubsAudioSection.new()
	add_child_autofree(section)

	var test_btn: Button = Button.new()
	test_btn.text = "Test Voice"
	var install_btn: Button = Button.new()
	install_btn.text = "Download Neural Voices"
	var status_lbl: Label = Label.new()
	section.add_child(test_btn)
	section.add_child(install_btn)
	section.add_child(status_lbl)
	section.tts_test_button = test_btn
	section.tts_install_button = install_btn
	section.tts_status_label = status_lbl

	install_btn.grab_focus()
	assert_true(install_btn.has_focus(), "Install button should hold focus before moving.")
	section.call(&"_move_focus_off_install_button")
	assert_false(install_btn.has_focus(), "Focus must move off install button before disabling.")
	assert_true(test_btn.has_focus(), "Focus must move to the enabled Test Voice sibling button.")

	var mock_backend: MockTTSBackend = MockTTSBackend.new()
	var prev_enabled: bool = TTSManager.is_tts_enabled()
	var prev_backend: TTSBackendBase = TTSManager.get(&"_backend") as TTSBackendBase
	TTSManager.set(&"_backend", mock_backend)
	TTSManager.set_tts_enabled(true)

	section.call(&"_on_tts_install_progress", "Downloading neural TTS runtime...", 0.25)
	section.call(&"_on_tts_install_finished", false, "Download failed. Check internet connection.")

	assert_eq(status_lbl.text, "Download failed. Check internet connection.")
	assert_eq(mock_backend.spoken_texts.size(), 2)
	assert_eq(mock_backend.spoken_texts[0], "Downloading neural TTS runtime...")
	assert_eq(mock_backend.spoken_texts[1], "Download failed. Check internet connection.")

	TTSManager.set(&"_backend", prev_backend)
	TTSManager.set_tts_enabled(prev_enabled)
