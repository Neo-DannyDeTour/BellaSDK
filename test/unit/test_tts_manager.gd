## Unit tests for [TTSManager] verifying signals, toggles, interrupts, and backend fallback.
class_name TestTTSManager
extends GutTest

@warning_ignore("inferred_declaration")
const TTS_MANAGER_SCRIPT := preload("res://core/audio/tts_manager.gd")

## The isolated [TTSManager] instance under test.
var _tts_manager: Node = null

## Saved GlobalSettings TTS flag restored after each test.
var _saved_tts_setting: bool = false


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
	_tts_manager = null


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
		"model_path": "/tmp/kokoro/model.int8.onnx",
		"voices_path": "/tmp/kokoro/voices.bin",
		"tokens_path": "/tmp/kokoro/tokens.txt",
		"data_dir": "/tmp/kokoro/espeak-ng-data",
		"sid": 2,
	}
	var kokoro_args: PackedStringArray = SherpaCLIBackend.build_cli_args(
		kokoro_voice, "Hello Bella", 1.25, "/tmp/out.wav"
	)
	assert_true(kokoro_args.has("--kokoro-model=/tmp/kokoro/model.int8.onnx"))
	assert_true(kokoro_args.has("--kokoro-voices=/tmp/kokoro/voices.bin"))
	assert_true(kokoro_args.has("--kokoro-length-scale=0.8"))
	assert_true(kokoro_args.has("--sid=2"))
	assert_eq(kokoro_args[kokoro_args.size() - 1], "Hello Bella")

	var vits_voice: Dictionary = {
		"kind": "vits",
		"model_path": "/tmp/irina/ru_RU-irina-medium.onnx",
		"tokens_path": "/tmp/irina/tokens.txt",
		"data_dir": "/tmp/irina/espeak-ng-data",
		"sid": 0,
	}
	var vits_args: PackedStringArray = SherpaCLIBackend.build_cli_args(
		vits_voice, "Привет", 1.0, "/tmp/ru.wav"
	)
	assert_true(vits_args.has("--vits-model=/tmp/irina/ru_RU-irina-medium.onnx"))
	assert_true(vits_args.has("--vits-length-scale=1.0"))
	assert_true(vits_args.has("--output-filename=/tmp/ru.wav"))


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


## Verifies get_backend_status_summary() reports explicit Neural fallback clearly.
func test_backend_status_summary_reports_neural_fallback() -> void:
	var mock_native: MockTTSBackend = MockTTSBackend.new()
	mock_native.backend_name = "native_display_server"
	mock_native.available = true
	_tts_manager.call(&"set_backend", mock_native)

	_tts_manager.set(&"_backend_mode", TTS_MANAGER_SCRIPT.BACKEND_MODE_NEURAL)
	assert_eq(
		_tts_manager.call(&"get_backend_status_summary"),
		"System Voice (Fallback - Download Neural Voices)",
		"Explicit Neural mode falling back to native must report fallback and prompt download."
	)

	_tts_manager.set(&"_backend_mode", TTS_MANAGER_SCRIPT.BACKEND_MODE_AUTO)
	assert_eq(_tts_manager.call(&"get_backend_status_summary"), "System Voice (Fallback)")

	_tts_manager.set(&"_backend_mode", TTS_MANAGER_SCRIPT.BACKEND_MODE_NATIVE)
	assert_eq(_tts_manager.call(&"get_backend_status_summary"), "System Voice")

	var mock_neural: MockTTSBackend = MockTTSBackend.new()
	mock_neural.backend_name = "sherpa_cli"
	mock_neural.available = true
	_tts_manager.call(&"set_backend", mock_neural)
	assert_eq(_tts_manager.call(&"get_backend_status_summary"), "Neural TTS Ready")


## Verifies NeuralTTSInstaller validates required files rather than directory existence alone.
func test_neural_installer_validates_files_not_just_directories() -> void:
	var tmp_root: String = _make_temp_tts_root("validate_models")
	var models_dir: String = tmp_root.path_join("models")
	var runtime_dir: String = tmp_root.path_join("runtime")
	var kokoro_dir: String = models_dir.path_join(NeuralTTSInstaller.KOKORO_DIR_NAME)
	var piper_dir: String = models_dir.path_join(NeuralTTSInstaller.RU_IRINA_DIR_NAME)

	DirAccess.make_dir_recursive_absolute(kokoro_dir)
	DirAccess.make_dir_recursive_absolute(piper_dir)
	DirAccess.make_dir_recursive_absolute(runtime_dir.path_join("bin"))
	_write_dummy_file(piper_dir.path_join("tokens.txt"), "a 0\n")

	assert_false(
		NeuralTTSInstaller.is_kokoro_model_valid(kokoro_dir),
		"Empty Kokoro directory must not pass validation."
	)
	assert_false(
		NeuralTTSInstaller.is_piper_model_valid(piper_dir),
		"Piper directory missing .onnx file must not pass validation."
	)
	assert_false(
		NeuralTTSInstaller.is_runtime_valid(runtime_dir),
		"Empty runtime/bin directory must not pass validation."
	)

	var installer: NeuralTTSInstaller = NeuralTTSInstaller.new()
	add_child_autofree(installer)
	var queue: Array[Dictionary] = installer.build_install_queue(tmp_root)
	assert_eq(queue.size(), 3, "Incomplete runtime, Kokoro, and Piper folders must all be queued.")

	# Populate all required files and verify every component is now recognized as ready.
	var exe_name: String = (
		"sherpa-onnx-offline-tts.exe" if OS.get_name() == "Windows" else "sherpa-onnx-offline-tts"
	)
	_write_dummy_file(runtime_dir.path_join("bin").path_join(exe_name), "bin")
	_write_dummy_file(kokoro_dir.path_join("tokens.txt"), "a 0\n")
	_write_dummy_file(kokoro_dir.path_join("voices.bin"), "voices")
	_write_dummy_file(kokoro_dir.path_join("model.int8.onnx"), "onnx")
	_write_dummy_file(piper_dir.path_join("ru_RU-irina-medium.onnx"), "onnx")

	assert_true(NeuralTTSInstaller.is_runtime_valid(runtime_dir))
	assert_true(NeuralTTSInstaller.is_kokoro_model_valid(kokoro_dir))
	assert_true(NeuralTTSInstaller.is_piper_model_valid(piper_dir))
	assert_eq(installer.build_install_queue(tmp_root).size(), 0)

	var finished_results: Array = []
	installer.install_finished.connect(
		func(ok: bool, msg: String) -> void: finished_results.append([ok, msg])
	)
	installer.set(&"_tts_root_override", tmp_root)
	installer.start_install()
	assert_eq(finished_results.size(), 1)
	assert_true(finished_results[0][0])
	assert_eq(finished_results[0][1], "Neural TTS Ready")

	NeuralTTSInstaller._remove_dir_recursive(tmp_root)


## Verifies byte-level progress ratio calculation and megabyte status formatting.
func test_neural_installer_progress_ratio_and_mb_formatting() -> void:
	var r0: float = NeuralTTSInstaller.compute_download_ratio(0, 3, 0, 10 * 1048576)
	var r1: float = NeuralTTSInstaller.compute_download_ratio(0, 3, 5 * 1048576, 10 * 1048576)
	var r2: float = NeuralTTSInstaller.compute_download_ratio(1, 3, 5 * 1048576, 10 * 1048576)
	assert_almost_eq(r0, 0.0, 0.001)
	assert_gt(r1, r0)
	assert_gt(r2, r1)
	assert_lt(r2, 1.0)

	var installer: NeuralTTSInstaller = NeuralTTSInstaller.new()
	add_child_autofree(installer)
	var known_text: String = installer.format_download_progress_text(
		"Downloading Kokoro...", 5 * 1048576, 20 * 1048576
	)
	assert_eq(known_text, "Downloading Kokoro... (5.0 / 20.0 MB)")
	var unknown_text: String = installer.format_download_progress_text(
		"Downloading Kokoro...", int(3.5 * 1048576.0), -1
	)
	assert_eq(unknown_text, "Downloading Kokoro... (3.5 MB)")
	var zero_text: String = installer.format_download_progress_text("Downloading Kokoro...", 0, -1)
	assert_eq(zero_text, "Downloading Kokoro...")


## Verifies cancel_install() cleans partial cache/staging files and ignores stale callbacks.
func test_neural_installer_cancel_cleans_cache_and_ignores_stale_extract() -> void:
	var tmp_root: String = _make_temp_tts_root("cancel_cleanup")
	var cache_dir: String = tmp_root.path_join("cache")
	var partial_archive: String = cache_dir.path_join("kokoro.tar.bz2")
	var staging_dir: String = cache_dir.path_join("staging_1_0")
	DirAccess.make_dir_recursive_absolute(staging_dir)
	_write_dummy_file(partial_archive, "partial")
	_write_dummy_file(staging_dir.path_join("temp.txt"), "staged")

	var installer: NeuralTTSInstaller = NeuralTTSInstaller.new()
	add_child_autofree(installer)
	installer.set(&"_tts_root_override", tmp_root)
	installer.set(&"_is_running", true)
	installer.set(&"_is_downloading", true)
	installer.set(&"_active_generation", 1)
	installer.set(&"_active_staging_dir", staging_dir)
	installer.set(&"_current_index", 0)
	var fake_queue: Array[Dictionary] = [
		{
			"kind": "kokoro",
			"dest_archive": partial_archive,
			"extract_dir": tmp_root.path_join("models"),
			"expected_folder": NeuralTTSInstaller.KOKORO_DIR_NAME,
			"item_name": "Kokoro voices (EN/ES)",
		}
	]
	installer.set(&"_queue", fake_queue)

	var finished_events: Array = []
	installer.install_finished.connect(
		func(ok: bool, msg: String) -> void: finished_events.append([ok, msg])
	)

	installer.cancel_install()
	assert_false(installer.is_installing(), "Installer must stop running after cancel_install().")
	assert_false(
		FileAccess.file_exists(partial_archive), "Cancel must delete partial archive file."
	)
	assert_false(
		DirAccess.dir_exists_absolute(staging_dir), "Cancel must delete active staging folder."
	)
	assert_eq(finished_events.size(), 1)
	assert_false(finished_events[0][0])
	assert_eq(finished_events[0][1], "Download canceled.")

	# Simulate a deferred extraction callback arriving after cancellation.
	var stale_staging: String = cache_dir.path_join("staging_stale")
	DirAccess.make_dir_recursive_absolute(stale_staging)
	installer.call(&"_on_extract_finished", 1, true, stale_staging, "")
	assert_eq(
		finished_events.size(),
		1,
		"Stale deferred extraction callback must be ignored after cancel."
	)
	assert_false(
		DirAccess.dir_exists_absolute(stale_staging),
		"Stale staging folder must be cleaned up when ignored."
	)

	NeuralTTSInstaller._remove_dir_recursive(tmp_root)


## Verifies HTTP 404, HTTP 500, and timeout failures delete partial cache and report error details.
func test_neural_installer_http_errors_cleanup_and_actionable_messages() -> void:
	var tmp_root: String = _make_temp_tts_root("http_errors")
	var cache_dir: String = tmp_root.path_join("cache")
	DirAccess.make_dir_recursive_absolute(cache_dir)

	var installer: NeuralTTSInstaller = NeuralTTSInstaller.new()
	add_child_autofree(installer)
	installer.set(&"_tts_root_override", tmp_root)

	var cases: Array = [
		[HTTPRequest.RESULT_SUCCESS, 404, "HTTP 404"],
		[HTTPRequest.RESULT_SUCCESS, 500, "HTTP 500"],
		[HTTPRequest.RESULT_TIMEOUT, 0, "Connection timed out"],
	]
	for case_entry: Array in cases:
		var result_code: int = int(case_entry[0])
		var http_code: int = int(case_entry[1])
		var expected_substr: String = str(case_entry[2])
		var partial_path: String = cache_dir.path_join(
			"partial_%d_%d.tar.bz2" % [result_code, http_code]
		)
		_write_dummy_file(partial_path, "corrupt")

		installer.set(&"_is_running", true)
		installer.set(&"_is_downloading", true)
		installer.set(&"_is_canceled", false)
		installer.set(&"_current_index", 0)
		var q: Array[Dictionary] = [
			{
				"kind": "kokoro",
				"dest_archive": partial_path,
				"extract_dir": tmp_root.path_join("models"),
				"expected_folder": NeuralTTSInstaller.KOKORO_DIR_NAME,
				"item_name": "Kokoro voices (EN/ES)",
			}
		]
		installer.set(&"_queue", q)

		var captured: Array = []
		var cb: Callable = func(ok: bool, msg: String) -> void: captured.append([ok, msg])
		installer.install_finished.connect(cb)
		installer.call(
			&"_on_request_completed", result_code, http_code, PackedStringArray(), PackedByteArray()
		)
		installer.install_finished.disconnect(cb)

		assert_false(installer.is_installing())
		assert_false(
			FileAccess.file_exists(partial_path), "Partial archive must be removed on HTTP error."
		)
		assert_eq(captured.size(), 1)
		assert_false(captured[0][0])
		var msg: String = str(captured[0][1])
		assert_true(msg.contains("Kokoro voices (EN/ES)"), "Error must identify failing component.")
		assert_true(msg.contains(expected_substr), "Error must include reason: " + expected_substr)

	NeuralTTSInstaller._remove_dir_recursive(tmp_root)


## Verifies staged extraction validates required files before replacing broken model folders.
func test_neural_installer_staged_validation_and_commit() -> void:
	var tmp_root: String = _make_temp_tts_root("staged_commit")
	var models_dir: String = tmp_root.path_join("models")
	var broken_final: String = models_dir.path_join(NeuralTTSInstaller.KOKORO_DIR_NAME)
	DirAccess.make_dir_recursive_absolute(broken_final)

	var invalid_staging: String = tmp_root.path_join("cache/staging_invalid")
	var invalid_model: String = invalid_staging.path_join(NeuralTTSInstaller.KOKORO_DIR_NAME)
	DirAccess.make_dir_recursive_absolute(invalid_model)
	_write_dummy_file(invalid_model.path_join("tokens.txt"), "a 0\n")
	assert_false(
		NeuralTTSInstaller._validate_staged_contents(
			invalid_staging, "kokoro", NeuralTTSInstaller.KOKORO_DIR_NAME
		)
	)

	var valid_staging: String = tmp_root.path_join("cache/staging_valid")
	var valid_model: String = valid_staging.path_join(NeuralTTSInstaller.KOKORO_DIR_NAME)
	DirAccess.make_dir_recursive_absolute(valid_model)
	_write_dummy_file(valid_model.path_join("tokens.txt"), "a 0\n")
	_write_dummy_file(valid_model.path_join("voices.bin"), "voices")
	_write_dummy_file(valid_model.path_join("model.int8.onnx"), "onnx")
	assert_true(
		NeuralTTSInstaller._validate_staged_contents(
			valid_staging, "kokoro", NeuralTTSInstaller.KOKORO_DIR_NAME
		)
	)

	var committed: bool = NeuralTTSInstaller._commit_staged_directory(
		valid_staging, models_dir, "kokoro", NeuralTTSInstaller.KOKORO_DIR_NAME
	)
	assert_true(committed, "Valid staged model must commit into models directory.")
	assert_true(NeuralTTSInstaller.is_kokoro_model_valid(broken_final))
	assert_false(DirAccess.dir_exists_absolute(valid_staging))

	NeuralTTSInstaller._remove_dir_recursive(tmp_root)


## Verifies TTSManager owns persistent installer state, forwards signals, and auto-reinitializes.
func test_tts_manager_persistent_installer_forwarding_and_state() -> void:
	_tts_manager.call(&"_ensure_neural_installer")
	var installer: NeuralTTSInstaller = _tts_manager.get(&"_neural_installer") as NeuralTTSInstaller
	assert_not_null(installer, "TTSManager must own a persistent NeuralTTSInstaller child.")

	var progress_events: Array = []
	var finish_events: Array = []
	var backend_events: Array = []
	Signal(_tts_manager, &"neural_install_progress").connect(
		func(text: String, ratio: float) -> void: progress_events.append([text, ratio])
	)
	Signal(_tts_manager, &"neural_install_finished").connect(
		func(ok: bool, msg: String) -> void: finish_events.append([ok, msg])
	)
	Signal(_tts_manager, &"backend_changed").connect(
		func(name: String) -> void: backend_events.append(name)
	)

	installer.set(&"_is_running", true)
	installer.progress_changed.emit("Downloading Kokoro... (10.0 / 20.0 MB)", 0.42)
	assert_true(_tts_manager.call(&"is_neural_voice_installing"))
	var state: Dictionary = _tts_manager.call(&"get_neural_install_state")
	assert_true(bool(state.get("is_installing", false)))
	assert_eq(str(state.get("status_text", "")), "Downloading Kokoro... (10.0 / 20.0 MB)")
	assert_almost_eq(float(state.get("ratio", 0.0)), 0.42, 0.001)
	assert_eq(progress_events.size(), 1)

	var mock_neural: MockTTSBackend = MockTTSBackend.new()
	mock_neural.backend_name = "sherpa_cli"
	mock_neural.available = true
	_tts_manager.set(&"_piper_probe_override", func() -> Variant: return mock_neural)
	installer.set(&"_is_running", false)
	installer.install_finished.emit(true, "Neural TTS Ready")

	assert_false(_tts_manager.call(&"is_neural_voice_installing"))
	assert_eq(finish_events.size(), 1)
	assert_true(finish_events[0][0])
	assert_eq(_tts_manager.call(&"get_active_backend_name"), "sherpa_cli")
	assert_gte(backend_events.size(), 1, "Successful install must reinitialize TTSManager backend.")


## Creates a unique temporary directory under user://tts_test_tmp for isolated installer tests.
func _make_temp_tts_root(suffix: String) -> String:
	var root: String = ProjectSettings.globalize_path(
		"user://tts_test_tmp_%s_%d" % [suffix, Time.get_ticks_usec()]
	)
	NeuralTTSInstaller._remove_dir_recursive(root)
	DirAccess.make_dir_recursive_absolute(root)
	return root


## Writes a small placeholder file at [param file_path] for validation tests.
func _write_dummy_file(file_path: String, content: String) -> void:
	DirAccess.make_dir_recursive_absolute(file_path.get_base_dir())
	var file: FileAccess = FileAccess.open(file_path, FileAccess.WRITE)
	if file != null:
		file.store_string(content)
		file.close()
