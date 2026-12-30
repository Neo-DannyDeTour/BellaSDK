## Offline neural TTS backend executing prebuilt sherpa-onnx-offline-tts CLI for Kokoro & Piper.
class_name SherpaCLIBackend
extends TTSBackendBase

## Minimum allowed speaking rate multiplier.
const MIN_RATE: float = 0.5

## Maximum allowed speaking rate multiplier.
const MAX_RATE: float = 2.0

## Default Kokoro v1.0 female speaker presets exposed when kokoro-multi-lang is discovered.
const KOKORO_FEMALE_SPEAKERS: Array[Dictionary] = [
	{"id": "kokoro:af_bella", "label": "Kokoro Bella (EN)", "locale": "en", "sid": 2},
	{"id": "kokoro:af_heart", "label": "Kokoro Heart (EN)", "locale": "en", "sid": 3},
	{"id": "kokoro:ef_dora", "label": "Kokoro Dora (ES)", "locale": "es", "sid": 28},
]

## Host node used to mount the playback [AudioStreamPlayer].
var _host_node: Node = null

## AudioStreamPlayer routed to Voice bus for neural WAV playback.
var _audio_player: AudioStreamPlayer = null

## Absolute filesystem path to the discovered sherpa-onnx-offline-tts executable.
var _binary_path: String = ""

## Discovered voice descriptors (Kokoro speakers + Piper VITS models).
var _voices: Array[Dictionary] = []

## Current speaking rate multiplier (0.5 to 2.0).
var _rate: float = 1.0

## Current output volume percentage (0.0 to 100.0).
var _volume_pct: float = 100.0

## Preferred voice ID (empty = auto-match active locale).
var _preferred_voice_id: String = ""

## Currently resolved voice descriptor dictionary.
var _active_voice: Dictionary = {}

## Monotonic generation counter invalidating stale background synthesis jobs.
var _generation_id: int = 0

## Mutex protecting [member _generation_id] across main and worker threads.
var _state_mutex: Mutex = Mutex.new()

## Optional override callable for unit tests replacing [method OS.execute].
var _execute_override: Callable = Callable()

## True after a runtime CLI synthesis attempt fails until discovery or playback succeeds.
var _has_synthesis_failed: bool = false

## Guards against repeating identical CLI failure error logs.
var _error_logged: bool = false

## Most recent CLI stderr/stdout output captured from a failed synthesis attempt.
var _last_error_output: String = ""


## Initializes the neural CLI backend, discovering runtime binary and voice models.
func _init(
	host_node: Node = null,
	binary_override: String = "",
	model_search_dirs: PackedStringArray = PackedStringArray()
) -> void:
	_host_node = host_node
	_binary_path = binary_override if not binary_override.is_empty() else _discover_binary()
	_voices = _discover_voices(model_search_dirs)
	_ensure_audio_player()
	_resolve_active_voice()


## Returns the backend identifier for the prebuilt sherpa-onnx neural CLI engine.
func get_backend_name() -> String:
	return "sherpa_cli"


## Returns true when both the CLI executable and at least one voice model are present.
func is_available() -> bool:
	return not _binary_path.is_empty() and not _voices.is_empty()


## Returns the absolute path to the discovered sherpa-onnx-offline-tts executable.
func get_binary_path() -> String:
	return _binary_path


## Returns true if the most recent CLI synthesis attempt failed.
func has_synthesis_failed() -> bool:
	return _has_synthesis_failed


## Re-scans filesystem search paths for the CLI binary and neural voice models.
func refresh_discovery(model_search_dirs: PackedStringArray = PackedStringArray()) -> void:
	_has_synthesis_failed = false
	_error_logged = false
	_last_error_output = ""
	if _binary_path.is_empty() or not FileAccess.file_exists(_binary_path):
		_binary_path = _discover_binary()
	_voices = _discover_voices(model_search_dirs)
	_resolve_active_voice()


## Speaks [param text] asynchronously on [WorkerThreadPool] without blocking 60 FPS rendering.
func speak(text: String, interrupt: bool = true) -> bool:
	if not is_available():
		return false
	var clean_text: String = text.strip_edges()
	if clean_text.is_empty():
		return false

	_resolve_active_voice()
	if _active_voice.is_empty():
		return false

	if interrupt:
		stop()

	_state_mutex.lock()
	_generation_id += 1
	var job_gen: int = _generation_id
	_state_mutex.unlock()

	var voice_snapshot: Dictionary = _active_voice.duplicate(true)
	var rate_snapshot: float = clampf(_rate, MIN_RATE, MAX_RATE)
	var bin_snapshot: String = _binary_path
	var tmp_dir: String = ProjectSettings.globalize_path("user://tts/tmp")
	DirAccess.make_dir_recursive_absolute(tmp_dir)
	var out_wav: String = tmp_dir.path_join("tts_%d.wav" % job_gen)
	var args: PackedStringArray = build_cli_args(voice_snapshot, clean_text, rate_snapshot, out_wav)

	if _execute_override.is_valid():
		var override_result: Variant = _execute_override.call(bin_snapshot, args, out_wav)
		var exit_code: int = -1
		var error_output: String = ""
		if override_result is int:
			exit_code = override_result as int
		elif override_result is Dictionary:
			var res_dict: Dictionary = override_result as Dictionary
			exit_code = int(res_dict.get("exit_code", -1))
			error_output = str(res_dict.get("output", "")).strip_edges()
		if exit_code == 0 and FileAccess.file_exists(out_wav):
			var wav_stream: AudioStreamWAV = parse_wav_file(out_wav)
			if wav_stream != null:
				_play_generated_stream(job_gen, wav_stream, out_wav)
				return true
			exit_code = -1
			error_output = "Generated WAV file was invalid."
		elif exit_code == 0:
			exit_code = -1
			error_output = "Generated WAV file was missing."
		_remove_temp_wav(out_wav)
		_handle_synthesis_failure(job_gen, clean_text, exit_code, error_output)
		return false

	WorkerThreadPool.add_task(
		_run_synthesis_task.bind(job_gen, clean_text, bin_snapshot, args, out_wav)
	)
	return true


## Cancels active playback and invalidates any in-flight background synthesis jobs.
func stop() -> void:
	_state_mutex.lock()
	_generation_id += 1
	_state_mutex.unlock()
	if is_instance_valid(_audio_player) and _audio_player.playing:
		_audio_player.stop()


## Stops playback and frees the owned [AudioStreamPlayer] cleanly.
func cleanup() -> void:
	stop()
	if is_instance_valid(_audio_player):
		if _audio_player.is_inside_tree():
			_audio_player.get_parent().remove_child(_audio_player)
		_audio_player.free()
		_audio_player = null


## Re-resolves the default voice matching the updated active locale.
func on_locale_changed() -> void:
	_resolve_active_voice()


## Sets speaking rate multiplier clamped to [constant MIN_RATE]..[constant MAX_RATE].
func set_rate(rate: float) -> void:
	_rate = clampf(rate, MIN_RATE, MAX_RATE)


## Sets output volume percentage (0..100) and updates the live [AudioStreamPlayer].
func set_volume(volume_pct: float) -> void:
	_volume_pct = clampf(volume_pct, 0.0, 100.0)
	_apply_volume()


## Sets preferred voice identifier (empty string = auto-match active locale).
func set_voice_id(voice_id: String) -> void:
	_preferred_voice_id = voice_id.strip_edges()
	_resolve_active_voice()


## Returns the currently active voice ID, or empty string if no voice is available.
func get_active_voice_id() -> String:
	return str(_active_voice.get("id", ""))


## Returns a shallow copy of discovered voice descriptors.
func get_available_voices() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for entry: Dictionary in _voices:
		result.append(entry.duplicate())
	return result


## Builds CLI argument vector for sherpa-onnx-offline-tts for either Kokoro or Piper VITS.
static func build_cli_args(
	voice: Dictionary, text: String, rate: float, output_wav: String
) -> PackedStringArray:
	var args: PackedStringArray = PackedStringArray()
	var kind: String = str(voice.get("kind", "vits"))
	var model_path: String = str(voice.get("model_path", ""))
	var tokens_path: String = str(voice.get("tokens_path", ""))
	var data_dir: String = str(voice.get("data_dir", ""))
	var sid: int = int(voice.get("sid", 0))
	var length_scale: float = 1.0 / clampf(rate, MIN_RATE, MAX_RATE)

	if kind == "kokoro":
		var voices_bin: String = str(voice.get("voices_path", ""))
		var dict_dir: String = str(voice.get("dict_dir", ""))
		var lexicon: String = str(voice.get("lexicon", ""))
		var raw_lang: String = str(voice.get("lang", voice.get("locale", ""))).strip_edges()
		var lang: String = raw_lang.get_slice("_", 0).get_slice("-", 0).to_lower()
		args.append("--kokoro-model=" + model_path)
		args.append("--kokoro-voices=" + voices_bin)
		args.append("--kokoro-tokens=" + tokens_path)
		if not data_dir.is_empty():
			args.append("--kokoro-data-dir=" + data_dir)
		if not dict_dir.is_empty():
			args.append("--kokoro-dict-dir=" + dict_dir)
		if not lexicon.is_empty():
			args.append("--kokoro-lexicon=" + lexicon)
		if not lang.is_empty():
			args.append("--kokoro-lang=" + lang)
		args.append("--kokoro-length-scale=" + String.num(length_scale, 3))
	else:
		args.append("--vits-model=" + model_path)
		args.append("--vits-tokens=" + tokens_path)
		if not data_dir.is_empty():
			args.append("--vits-data-dir=" + data_dir)
		args.append("--vits-length-scale=" + String.num(length_scale, 3))

	args.append("--sid=" + str(sid))
	args.append("--num-threads=2")
	args.append("--output-filename=" + output_wav)
	args.append(text)
	return args


## Parses a 16-bit PCM RIFF WAV file from disk into a playable [AudioStreamWAV].
static func parse_wav_file(wav_path: String) -> AudioStreamWAV:
	if not FileAccess.file_exists(wav_path):
		return null
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(wav_path)
	return parse_wav_bytes(bytes)


## Parses raw 16-bit PCM RIFF WAV bytes into an [AudioStreamWAV].
static func parse_wav_bytes(bytes: PackedByteArray) -> AudioStreamWAV:
	if bytes.size() < 44:
		return null
	if bytes.slice(0, 4).get_string_from_ascii() != "RIFF":
		return null
	if bytes.slice(8, 12).get_string_from_ascii() != "WAVE":
		return null

	var num_channels: int = 1
	var sample_rate: int = 22050
	var bits_per_sample: int = 16
	var pcm_data: PackedByteArray = PackedByteArray()

	var offset: int = 12
	while offset + 8 <= bytes.size():
		var chunk_id: String = bytes.slice(offset, offset + 4).get_string_from_ascii()
		var chunk_size: int = bytes.decode_u32(offset + 4)
		var chunk_start: int = offset + 8
		var chunk_end: int = mini(chunk_start + chunk_size, bytes.size())

		if chunk_id == "fmt " and chunk_end - chunk_start >= 16:
			num_channels = bytes.decode_u16(chunk_start + 2)
			sample_rate = bytes.decode_u32(chunk_start + 4)
			bits_per_sample = bytes.decode_u16(chunk_start + 14)
		elif chunk_id == "data":
			pcm_data = bytes.slice(chunk_start, chunk_end)
			break

		offset = chunk_start + chunk_size + (chunk_size % 2)

	if pcm_data.is_empty():
		return null

	var stream: AudioStreamWAV = AudioStreamWAV.new()
	stream.format = (
		AudioStreamWAV.FORMAT_16_BITS if bits_per_sample >= 16 else AudioStreamWAV.FORMAT_8_BITS
	)
	stream.mix_rate = sample_rate
	stream.stereo = num_channels >= 2
	stream.data = pcm_data
	return stream


## Worker thread task executing sherpa-onnx-offline-tts and marshaling WAV playback to main thread.
func _run_synthesis_task(
	job_gen: int, text: String, bin_path: String, args: PackedStringArray, out_wav: String
) -> void:
	if not _is_generation_current(job_gen):
		return

	var output: Array = []
	var exit_code: int = OS.execute(bin_path, args, output, true)
	if not _is_generation_current(job_gen):
		_remove_temp_wav(out_wav)
		return
	if exit_code != 0:
		_remove_temp_wav(out_wav)
		var error_output: String = _format_cli_output(output)
		_handle_synthesis_failure.call_deferred(job_gen, text, exit_code, error_output)
		return

	var stream: AudioStreamWAV = parse_wav_file(out_wav)
	if not _is_generation_current(job_gen):
		_remove_temp_wav(out_wav)
		return
	if stream == null:
		_remove_temp_wav(out_wav)
		_handle_synthesis_failure.call_deferred(
			job_gen, text, -1, "Generated WAV file was missing or invalid."
		)
		return

	_play_generated_stream.call_deferred(job_gen, stream, out_wav)


## Formats captured CLI stdout/stderr output entries into a single trimmed string.
static func _format_cli_output(output: Array) -> String:
	var lines: PackedStringArray = PackedStringArray()
	for entry: Variant in output:
		var line: String = str(entry).strip_edges()
		if not line.is_empty():
			lines.append(line)
	return "\n".join(lines).strip_edges()


## Logs CLI synthesis failures once on the main thread and notifies listeners.
func _handle_synthesis_failure(
	job_gen: int, text: String, exit_code: int, error_output: String
) -> void:
	if not _is_generation_current(job_gen):
		return
	_has_synthesis_failed = true
	_last_error_output = error_output
	if not _error_logged:
		_error_logged = true
		var detail: String = (
			error_output if not error_output.is_empty() else "No CLI output captured."
		)
		push_error("SherpaCLIBackend: Synthesis failed (exit_code=%d): %s" % [exit_code, detail])
	synthesis_failed.emit(text, exit_code, error_output)


## Plays the synthesized [AudioStreamWAV] on the main thread if [param job_gen] is still current.
func _play_generated_stream(job_gen: int, stream: AudioStreamWAV, tmp_wav: String) -> void:
	_remove_temp_wav(tmp_wav)
	if not _is_generation_current(job_gen):
		return
	_has_synthesis_failed = false
	_error_logged = false
	_last_error_output = ""
	_ensure_audio_player()
	if not is_instance_valid(_audio_player):
		return
	_apply_volume()
	if _audio_player.playing:
		_audio_player.stop()
	_audio_player.stream = stream
	_audio_player.play()


## Returns true if [param job_gen] matches the latest active synthesis generation.
func _is_generation_current(job_gen: int) -> bool:
	_state_mutex.lock()
	var is_current: bool = job_gen == _generation_id
	_state_mutex.unlock()
	return is_current


## Safely deletes a temporary WAV file after loading it into memory.
func _remove_temp_wav(wav_path: String) -> void:
	if not wav_path.is_empty() and FileAccess.file_exists(wav_path):
		DirAccess.remove_absolute(wav_path)


## Creates and attaches the owned [AudioStreamPlayer] routed to the Voice bus.
func _ensure_audio_player() -> void:
	if is_instance_valid(_audio_player):
		return
	if not is_instance_valid(_host_node):
		return
	_audio_player = AudioStreamPlayer.new()
	_audio_player.name = "SherpaTTSAudioPlayer"
	_audio_player.process_mode = Node.PROCESS_MODE_ALWAYS
	var voice_bus_idx: int = AudioServer.get_bus_index(&"Voice")
	_audio_player.bus = &"Voice" if voice_bus_idx != -1 else &"Master"
	_host_node.add_child(_audio_player)
	_apply_volume()


## Applies [member _volume_pct] to [member _audio_player] in decibels.
func _apply_volume() -> void:
	if not is_instance_valid(_audio_player):
		return
	var linear_vol: float = clampf(_volume_pct / 100.0, 0.0, 1.0)
	_audio_player.volume_db = -80.0 if linear_vol <= 0.001 else linear_to_db(linear_vol)


## Searches user, executable, editor, and system PATH locations for sherpa-onnx-offline-tts.
func _discover_binary() -> String:
	var exe_name: String = (
		"sherpa-onnx-offline-tts.exe" if OS.get_name() == "Windows" else "sherpa-onnx-offline-tts"
	)
	var exe_dir: String = OS.get_executable_path().get_base_dir()
	var candidates: PackedStringArray = PackedStringArray(
		[
			ProjectSettings.globalize_path("user://tts/bin").path_join(exe_name),
			ProjectSettings.globalize_path("user://tts/runtime/bin").path_join(exe_name),
			exe_dir.path_join("tts/bin").path_join(exe_name),
			exe_dir.path_join("tts/runtime/bin").path_join(exe_name),
			ProjectSettings.globalize_path("res://tools/tts/bin").path_join(exe_name),
			ProjectSettings.globalize_path("res://tools/tts/runtime/bin").path_join(exe_name),
		]
	)
	for candidate: String in candidates:
		if FileAccess.file_exists(candidate):
			return candidate

	var which_cmd: String = "where" if OS.get_name() == "Windows" else "which"
	var which_out: Array = []
	if OS.execute(which_cmd, PackedStringArray([exe_name]), which_out, false) == 0:
		if not which_out.is_empty():
			var found: String = str(which_out[0]).strip_edges().get_slice("\n", 0).strip_edges()
			if not found.is_empty() and FileAccess.file_exists(found):
				return found

	return ""


## Scans candidate model roots for Kokoro and Piper VITS model directories.
func _discover_voices(custom_dirs: PackedStringArray) -> Array[Dictionary]:
	var search_dirs: PackedStringArray = custom_dirs
	if search_dirs.is_empty():
		var exe_dir: String = OS.get_executable_path().get_base_dir()
		search_dirs = PackedStringArray(
			[
				ProjectSettings.globalize_path("user://tts/models"),
				exe_dir.path_join("models"),
				ProjectSettings.globalize_path("res://models"),
			]
		)

	var found_voices: Array[Dictionary] = []
	var seen_ids: Dictionary[String, bool] = {}

	for root_dir: String in search_dirs:
		if root_dir.is_empty() or not DirAccess.dir_exists_absolute(root_dir):
			continue
		var dir: DirAccess = DirAccess.open(root_dir)
		if dir == null:
			continue
		dir.list_dir_begin()
		var sub_name: String = dir.get_next()
		while not sub_name.is_empty():
			if dir.current_is_dir() and not sub_name.begins_with("."):
				var folder_path: String = root_dir.path_join(sub_name)
				_inspect_model_folder(folder_path, sub_name, found_voices, seen_ids)
			sub_name = dir.get_next()
		dir.list_dir_end()

	return found_voices


## Inspects a single model directory and registers Kokoro or Piper VITS voice entries.
func _inspect_model_folder(
	folder_path: String,
	folder_name: String,
	out_voices: Array[Dictionary],
	seen_ids: Dictionary[String, bool]
) -> void:
	var tokens_path: String = folder_path.path_join("tokens.txt")
	if not FileAccess.file_exists(tokens_path):
		return

	var voices_bin: String = folder_path.path_join("voices.bin")
	var data_dir: String = folder_path.path_join("espeak-ng-data")
	var resolved_data_dir: String = data_dir if DirAccess.dir_exists_absolute(data_dir) else ""

	# Kokoro multi-lang model layout
	if FileAccess.file_exists(voices_bin):
		var kokoro_onnx: String = _find_onnx_in_folder(folder_path)
		if kokoro_onnx.is_empty():
			return
		var dict_dir: String = folder_path.path_join("dict")
		var resolved_dict_dir: String = dict_dir if DirAccess.dir_exists_absolute(dict_dir) else ""
		var resolved_lexicon: String = _find_lexicons_in_folder(folder_path)
		for preset: Dictionary in KOKORO_FEMALE_SPEAKERS:
			var voice_id: String = str(preset.get("id", ""))
			if seen_ids.has(voice_id):
				continue
			seen_ids[voice_id] = true
			(
				out_voices
				. append(
					{
						"id": voice_id,
						"label": str(preset.get("label", voice_id)),
						"locale": str(preset.get("locale", "en")),
						"kind": "kokoro",
						"model_path": kokoro_onnx,
						"voices_path": voices_bin,
						"tokens_path": tokens_path,
						"data_dir": resolved_data_dir,
						"dict_dir": resolved_dict_dir,
						"lexicon": resolved_lexicon,
						"sid": int(preset.get("sid", 0)),
					}
				)
			)
		return

	# Piper VITS model layout
	var vits_onnx: String = _find_onnx_in_folder(folder_path)
	if vits_onnx.is_empty():
		return
	var voice_id: String = "vits:" + folder_name
	if seen_ids.has(voice_id):
		return
	seen_ids[voice_id] = true
	var locale_code: String = _infer_locale_from_name(folder_name)
	(
		out_voices
		. append(
			{
				"id": voice_id,
				"label": _format_vits_label(folder_name, locale_code),
				"locale": locale_code,
				"kind": "vits",
				"model_path": vits_onnx,
				"tokens_path": tokens_path,
				"data_dir": resolved_data_dir,
				"sid": 0,
			}
		)
	)


## Returns the first .onnx file path found inside [param folder_path], preferring int8/model.onnx.
func _find_onnx_in_folder(folder_path: String) -> String:
	var preferred_int8: String = folder_path.path_join("model.int8.onnx")
	if FileAccess.file_exists(preferred_int8):
		return preferred_int8
	var preferred_model: String = folder_path.path_join("model.onnx")
	if FileAccess.file_exists(preferred_model):
		return preferred_model

	var dir: DirAccess = DirAccess.open(folder_path)
	if dir == null:
		return ""
	dir.list_dir_begin()
	var fname: String = dir.get_next()
	var found_onnx: String = ""
	while not fname.is_empty():
		if not dir.current_is_dir() and fname.ends_with(".onnx"):
			found_onnx = folder_path.path_join(fname)
			break
		fname = dir.get_next()
	dir.list_dir_end()
	return found_onnx


## Returns a comma-separated list of optional Kokoro lexicon*.txt files in [param folder_path].
func _find_lexicons_in_folder(folder_path: String) -> String:
	var dir: DirAccess = DirAccess.open(folder_path)
	if dir == null:
		return ""
	var lexicon_files: Array[String] = []
	dir.list_dir_begin()
	var fname: String = dir.get_next()
	while not fname.is_empty():
		if not dir.current_is_dir() and fname.begins_with("lexicon") and fname.ends_with(".txt"):
			lexicon_files.append(folder_path.path_join(fname))
		fname = dir.get_next()
	dir.list_dir_end()
	lexicon_files.sort()
	return ",".join(lexicon_files)


## Extracts a 2-letter base locale code from a Piper model folder name.
static func _infer_locale_from_name(folder_name: String) -> String:
	var lower_name: String = folder_name.to_lower()
	if lower_name.contains("ru_ru") or lower_name.contains("-ru"):
		return "ru"
	if lower_name.contains("es_es") or lower_name.contains("es_mx") or lower_name.contains("es_ar"):
		return "es"
	return "en"


## Formats a readable label for a discovered Piper VITS model directory.
static func _format_vits_label(folder_name: String, locale_code: String) -> String:
	var clean: String = folder_name.trim_prefix("vits-piper-")
	return "Piper %s (%s)" % [clean, locale_code.to_upper()]


## Resolves [member _active_voice] based on [member _preferred_voice_id] or active game locale.
func _resolve_active_voice() -> void:
	_active_voice = {}
	if _voices.is_empty():
		return

	if not _preferred_voice_id.is_empty():
		for entry: Dictionary in _voices:
			if str(entry.get("id", "")) == _preferred_voice_id:
				_active_voice = entry
				return

	var base_locale: String = TranslationServer.get_locale().get_slice("_", 0).to_lower()
	if base_locale.is_empty():
		base_locale = "en"

	# Prefer Kokoro female voice for matching locale, then any matching-locale Piper VITS voice.
	for entry: Dictionary in _voices:
		if str(entry.get("locale", "")) == base_locale and str(entry.get("kind", "")) == "kokoro":
			_active_voice = entry
			return

	for entry: Dictionary in _voices:
		if str(entry.get("locale", "")) == base_locale:
			_active_voice = entry
			return

	_active_voice = _voices[0]
