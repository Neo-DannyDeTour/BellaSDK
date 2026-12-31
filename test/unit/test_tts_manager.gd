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


## Verifies HorrorButton focus speaks localized custom_text and ignores glitch_text.
func test_horror_button_focus_speaks_custom_text_and_ignores_glitch_text() -> void:
	var saved_locale: String = TranslationServer.get_locale()
	TranslationServer.set_locale("en")
	var mock_backend: MockTTSBackend = MockTTSBackend.new()
	_tts_manager.call(&"set_backend", mock_backend)
	_tts_manager.call(&"set_tts_enabled", true)

	var horror_btn: HorrorButton = HorrorButton.new()
	horror_btn.custom_text = "Continue"
	horror_btn.glitch_text = "Suffering"
	horror_btn.text = ""
	add_child_autofree(horror_btn)
	horror_btn.is_glitching = true

	var described_en: Variant = _tts_manager.call(&"describe_ui_control", horror_btn)
	assert_eq(described_en, "Continue", "HorrorButton must narrate custom_text, not glitch_text.")

	_tts_manager.call(&"_on_gui_focus_changed", horror_btn)
	assert_eq(mock_backend.spoken_texts.size(), 1)
	assert_eq(mock_backend.spoken_texts[0], "Continue")

	TranslationServer.set_locale("es")
	var described_es: Variant = _tts_manager.call(&"describe_ui_control", horror_btn)
	assert_eq(described_es, "Continuar", "HorrorButton must localize custom_text on focus.")
	TranslationServer.set_locale(saved_locale)


## Verifies TabBar and TabContainer focus narration, live tab_changed speech, and listener cleanup.
func test_tab_bar_and_tab_container_focus_and_tab_switching() -> void:
	var saved_locale: String = TranslationServer.get_locale()
	TranslationServer.set_locale("en")
	var mock_backend: MockTTSBackend = MockTTSBackend.new()
	_tts_manager.call(&"set_backend", mock_backend)
	_tts_manager.call(&"set_tts_enabled", true)

	var tabs: TabContainer = TabContainer.new()
	add_child_autofree(tabs)
	var tab_one: VBoxContainer = VBoxContainer.new()
	tab_one.name = "Vision & Contrast"
	var tab_two: VBoxContainer = VBoxContainer.new()
	tab_two.name = "Subtitles & Audio"
	tabs.add_child(tab_one)
	tabs.add_child(tab_two)
	tabs.current_tab = 0

	var tc_desc: Variant = _tts_manager.call(&"describe_ui_control", tabs)
	assert_eq(tc_desc, "Vision & Contrast, tab 1 of 2")

	var tab_bar: TabBar = tabs.get_tab_bar()
	_tts_manager.call(&"_on_gui_focus_changed", tab_bar)
	assert_eq(mock_backend.spoken_texts.size(), 1)
	assert_eq(mock_backend.spoken_texts[0], "Vision & Contrast, tab 1 of 2")

	tab_bar.current_tab = 1
	assert_eq(
		mock_backend.spoken_texts.size(),
		2,
		"Switching tabs on focused TabBar must speak immediately."
	)
	assert_eq(mock_backend.spoken_texts[1], "Subtitles & Audio, tab 2 of 2")

	var other_btn: Button = Button.new()
	other_btn.text = "Apply"
	add_child_autofree(other_btn)
	_tts_manager.call(&"_on_gui_focus_changed", other_btn)
	assert_eq(mock_backend.spoken_texts.size(), 3)
	assert_eq(mock_backend.spoken_texts[2], "Apply")

	tab_bar.current_tab = 0
	assert_eq(
		mock_backend.spoken_texts.size(),
		3,
		"Unfocused prior TabBar must be disconnected and stay silent on tab_changed."
	)
	TranslationServer.set_locale(saved_locale)


## Verifies dialogue subtitles speak independently of visual subtitles, sanitize BBCode, and cancel.
func test_subtitle_requested_and_canceled_narration() -> void:
	var saved_sub_enabled: bool = GlobalSettings.get_setting_bool(
		"Accessibility", "subtitles_enabled", true
	)
	var saved_show_names: bool = GlobalSettings.get_setting_bool(
		"Accessibility", "subtitle_show_names", true
	)

	GlobalSettings.save_setting("Accessibility", "subtitles_enabled", false, false)
	GlobalSettings.save_setting("Accessibility", "subtitle_show_names", true, false)

	var mock_backend: MockTTSBackend = MockTTSBackend.new()
	_tts_manager.call(&"set_backend", mock_backend)
	_tts_manager.call(&"set_tts_enabled", true)

	Events.subtitle_requested.emit("Bella", "[color=red]Watch out![/color]", 3.0)
	assert_eq(
		mock_backend.spoken_texts.size(),
		1,
		"Dialogue subtitle must speak even when visual subtitles are disabled."
	)
	assert_eq(mock_backend.spoken_texts[0], "Bella: Watch out!")

	GlobalSettings.save_setting("Accessibility", "subtitle_show_names", false, false)
	Events.subtitle_requested.emit("Bella", "[b]Stay quiet[/b] [lb]now[rb]", 3.0)
	assert_eq(mock_backend.spoken_texts.size(), 2)
	assert_eq(
		mock_backend.spoken_texts[1],
		"Stay quiet now",
		"Spoken subtitle must omit speaker when subtitle_show_names is false and strip BBCode."
	)

	Events.subtitle_preview_requested.emit("Bella", "Settings preview line", 3.0)
	assert_eq(
		mock_backend.spoken_texts.size(),
		2,
		"Settings preview subtitles must not be spoken by TTSManager."
	)

	var stops_before_cancel: int = mock_backend.stop_count
	Events.subtitle_canceled.emit()
	assert_gt(
		mock_backend.stop_count,
		stops_before_cancel,
		"Events.subtitle_canceled must stop active speech when TTS is enabled."
	)

	_tts_manager.call(&"set_tts_enabled", false)
	var stops_when_disabled: int = mock_backend.stop_count
	Events.subtitle_requested.emit("Bella", "Ignored while disabled", 3.0)
	Events.subtitle_canceled.emit()
	assert_eq(mock_backend.spoken_texts.size(), 2)
	assert_eq(mock_backend.stop_count, stops_when_disabled)

	GlobalSettings.save_setting("Accessibility", "subtitles_enabled", saved_sub_enabled, false)
	GlobalSettings.save_setting("Accessibility", "subtitle_show_names", saved_show_names, false)
