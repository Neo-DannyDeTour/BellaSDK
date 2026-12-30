## Non-blocking in-game downloader for prebuilt sherpa-onnx-offline-tts and female voice packs.
class_name NeuralTTSInstaller
extends Node

## Emitted as download and extraction steps progress.
signal progress_changed(status_text: String, ratio: float)

## Emitted when installation finishes with [param success] and human-readable [param message].
signal install_finished(success: bool, message: String)

## Pinned sherpa-onnx release version used for official prebuilt CLI archives.
const SHERPA_VERSION: String = "v1.12.14"

## Base GitHub download root for official k2-fsa/sherpa-onnx release assets.
const SHERPA_DOWNLOAD_ROOT: String = "https://github.com/k2-fsa/sherpa-onnx/releases/download/"

## Base URL for official k2-fsa/sherpa-onnx binary releases.
const SHERPA_RELEASE_BASE: String = SHERPA_DOWNLOAD_ROOT + SHERPA_VERSION + "/"

## Base URL for official k2-fsa/sherpa-onnx prepackaged TTS models.
const MODELS_RELEASE_BASE: String = SHERPA_DOWNLOAD_ROOT + "tts-models/"

## Kokoro multilingual int8 archive providing natural English & Spanish female voices.
const KOKORO_ARCHIVE: String = "kokoro-int8-multi-lang-v1_0.tar.bz2"

## Expected extracted directory name for the Kokoro multilingual voice pack.
const KOKORO_DIR_NAME: String = "kokoro-int8-multi-lang-v1_0"

## Russian female Piper VITS archive (Irina medium).
const RU_IRINA_ARCHIVE: String = "vits-piper-ru_RU-irina-medium.tar.bz2"

## Expected extracted directory name for the Russian Piper female voice pack.
const RU_IRINA_DIR_NAME: String = "vits-piper-ru_RU-irina-medium"

## Portion of each item's progress slice allocated to network download (remaining is extraction).
const DOWNLOAD_PROGRESS_WEIGHT: float = 0.85

## Minimum interval in seconds between polled progress emissions when byte counts change.
const PROGRESS_POLL_INTERVAL: float = 0.1

## Number of bytes in one mebibyte for human-readable download progress strings.
const BYTES_PER_MB: float = 1048576.0

## Active HTTPRequest node used for sequential archive downloads.
var _http: HTTPRequest = null

## Pending download queue of dictionaries describing each archive to download and extract.
var _queue: Array[Dictionary] = []

## Total number of items in the current installation batch.
var _total_items: int = 0

## Index of the item currently being downloaded.
var _current_index: int = 0

## True while a download/install batch is actively running.
var _is_running: bool = false

## True while an HTTP download request is currently in flight.
var _is_downloading: bool = false

## True while a worker thread is extracting and validating an archive.
var _is_extracting: bool = false

## Set to true when the active installation batch is canceled.
var _is_canceled: bool = false

## Monotonic token used to ignore stale deferred extraction callbacks after cancellation.
var _active_generation: int = 0

## Active temporary staging directory for the in-flight extraction, if any.
var _active_staging_dir: String = ""

## Last emitted human-readable status message.
var _last_status_text: String = ""

## Last emitted normalized progress ratio (0.0 to 1.0).
var _last_ratio: float = 0.0

## Accumulated time since the previous download byte poll.
var _poll_elapsed: float = 0.0

## Last observed downloaded byte count for the active HTTP transfer.
var _last_polled_bytes: int = -1

## Optional root directory override (absolute path) used by unit tests instead of user://tts.
var _tts_root_override: String = ""


## Initializes the installer node with idle processing disabled until a download begins.
func _ready() -> void:
	set_process(false)


## Polls active HTTP download byte counts to emit smooth progress updates.
func _process(delta: float) -> void:
	if not _is_running or not _is_downloading or _is_canceled:
		set_process(false)
		return
	_poll_elapsed += delta
	if _poll_elapsed < PROGRESS_POLL_INTERVAL:
		return
	_poll_elapsed = 0.0
	poll_download_progress()


## Returns true if an installation batch is currently running.
func is_installing() -> bool:
	return _is_running


## Returns a snapshot dictionary of the current or most recent installation state.
func get_install_state() -> Dictionary:
	return {
		"is_installing": _is_running,
		"status_text": _last_status_text,
		"ratio": _last_ratio,
	}


## Starts downloading missing sherpa-onnx runtime and default female voice packs into user://tts/.
func start_install() -> void:
	if _is_running:
		return
	if OS.has_feature("web"):
		_last_status_text = tr("Neural TTS download is unavailable on Web.")
		_last_ratio = 0.0
		install_finished.emit(false, _last_status_text)
		return

	var runtime_archive: String = get_platform_runtime_archive()
	if runtime_archive.is_empty():
		_last_status_text = tr("Unsupported platform for automatic TTS download.")
		_last_ratio = 0.0
		install_finished.emit(false, _last_status_text)
		return

	var tts_root: String = _get_tts_root()
	var cache_dir: String = tts_root.path_join("cache")
	var runtime_dir: String = tts_root.path_join("runtime")
	var models_dir: String = tts_root.path_join("models")
	DirAccess.make_dir_recursive_absolute(cache_dir)
	DirAccess.make_dir_recursive_absolute(runtime_dir)
	DirAccess.make_dir_recursive_absolute(models_dir)

	_queue = build_install_queue(tts_root)
	if _queue.is_empty():
		_last_status_text = tr("Neural TTS Ready")
		_last_ratio = 1.0
		install_finished.emit(true, _last_status_text)
		return

	_active_generation += 1
	_is_canceled = false
	_is_running = true
	_is_downloading = false
	_is_extracting = false
	_active_staging_dir = ""
	_total_items = _queue.size()
	_current_index = 0
	_last_polled_bytes = -1
	_poll_elapsed = 0.0
	_ensure_http()
	_start_next_download()


## Cancels an active download or extraction, cleans up partial files, and resets installer state.
func cancel_install() -> void:
	if not _is_running:
		return
	_is_canceled = true
	_active_generation += 1
	_is_running = false
	_is_downloading = false
	_is_extracting = false
	_last_polled_bytes = -1
	_poll_elapsed = 0.0
	set_process(false)

	var current_archive: String = ""
	if _current_index >= 0 and _current_index < _queue.size():
		current_archive = str(_queue[_current_index].get("dest_archive", ""))

	if is_instance_valid(_http):
		_http.cancel_request()
		_http.download_file = ""

	if not current_archive.is_empty():
		_remove_file_if_exists(current_archive)
	if not _active_staging_dir.is_empty():
		_remove_dir_recursive(_active_staging_dir)
		_active_staging_dir = ""
	_cleanup_cache_files(_get_tts_root().path_join("cache"))

	_queue.clear()
	_last_status_text = tr("Download canceled.")
	_last_ratio = 0.0
	install_finished.emit(false, _last_status_text)


## Builds the ordered queue of missing or invalid runtime and voice pack items for [param tts_root].
func build_install_queue(tts_root: String) -> Array[Dictionary]:
	var queue: Array[Dictionary] = []
	var runtime_archive: String = get_platform_runtime_archive()
	if runtime_archive.is_empty():
		return queue

	var cache_dir: String = tts_root.path_join("cache")
	var runtime_dir: String = tts_root.path_join("runtime")
	var models_dir: String = tts_root.path_join("models")

	if not is_runtime_valid(runtime_dir):
		(
			queue
			. append(
				{
					"kind": "runtime",
					"url": SHERPA_RELEASE_BASE + runtime_archive,
					"dest_archive": cache_dir.path_join(runtime_archive),
					"extract_dir": runtime_dir,
					"expected_folder": "",
					"strip_components": 1,
					"label": tr("Downloading neural TTS runtime..."),
					"item_name": tr("Neural TTS runtime"),
				}
			)
		)

	if not is_kokoro_model_valid(models_dir.path_join(KOKORO_DIR_NAME)):
		(
			queue
			. append(
				{
					"kind": "kokoro",
					"url": MODELS_RELEASE_BASE + KOKORO_ARCHIVE,
					"dest_archive": cache_dir.path_join(KOKORO_ARCHIVE),
					"extract_dir": models_dir,
					"expected_folder": KOKORO_DIR_NAME,
					"strip_components": 0,
					"label": tr("Downloading Kokoro female voices (EN/ES)..."),
					"item_name": tr("Kokoro voices (EN/ES)"),
				}
			)
		)

	if not is_piper_model_valid(models_dir.path_join(RU_IRINA_DIR_NAME)):
		(
			queue
			. append(
				{
					"kind": "piper",
					"url": MODELS_RELEASE_BASE + RU_IRINA_ARCHIVE,
					"dest_archive": cache_dir.path_join(RU_IRINA_ARCHIVE),
					"extract_dir": models_dir,
					"expected_folder": RU_IRINA_DIR_NAME,
					"strip_components": 0,
					"label": tr("Downloading Piper female voice (RU)..."),
					"item_name": tr("Piper voice (RU)"),
				}
			)
		)

	return queue


## Polls the active [HTTPRequest] byte counts and emits updated progress if changed.
func poll_download_progress() -> void:
	if not _is_running or not _is_downloading or _is_canceled or not is_instance_valid(_http):
		return
	if _current_index < 0 or _current_index >= _queue.size():
		return

	var downloaded: int = _http.get_downloaded_bytes()
	var total: int = _http.get_body_size()
	if downloaded == _last_polled_bytes and downloaded > 0:
		return
	_last_polled_bytes = downloaded

	var item: Dictionary = _queue[_current_index]
	var item_label: String = str(item.get("label", ""))
	var ratio: float = compute_download_ratio(_current_index, _total_items, downloaded, total)
	var status_text: String = format_download_progress_text(item_label, downloaded, total)
	_emit_progress(status_text, ratio)


## Computes normalized overall progress (0.0 to 1.0) during an archive download.
static func compute_download_ratio(
	item_index: int, total_items: int, downloaded_bytes: int, total_bytes: int
) -> float:
	var safe_total_items: float = float(maxi(1, total_items))
	var item_fraction: float = 0.0
	if total_bytes > 0:
		item_fraction = clampf(float(downloaded_bytes) / float(total_bytes), 0.0, 1.0)
	elif downloaded_bytes > 0:
		item_fraction = clampf(float(downloaded_bytes) / (100.0 * BYTES_PER_MB), 0.0, 0.8)
	return clampf(
		(float(item_index) + item_fraction * DOWNLOAD_PROGRESS_WEIGHT) / safe_total_items, 0.0, 1.0
	)


## Formats localized status text with active item label and megabytes downloaded.
func format_download_progress_text(
	item_label: String, downloaded_bytes: int, total_bytes: int
) -> String:
	if downloaded_bytes <= 0:
		return item_label
	var downloaded_mb: float = float(downloaded_bytes) / BYTES_PER_MB
	if total_bytes > 0:
		var total_mb: float = float(total_bytes) / BYTES_PER_MB
		return tr("%s (%.1f / %.1f MB)") % [item_label, downloaded_mb, total_mb]
	return tr("%s (%.1f MB)") % [item_label, downloaded_mb]


## Formats a localized, actionable error message preserving HTTP result and response code.
func format_http_error(item_name: String, result: int, response_code: int) -> String:
	if result != HTTPRequest.RESULT_SUCCESS:
		var reason: String = _describe_http_result(result)
		return tr("Failed to download %s: %s.") % [item_name, reason]
	return tr("Failed to download %s: HTTP %d.") % [item_name, response_code]


## Returns true if [param runtime_dir] contains the sherpa-onnx-offline-tts executable.
static func is_runtime_valid(
	runtime_dir: String, is_windows: bool = OS.get_name() == "Windows"
) -> bool:
	var exe_name: String = (
		"sherpa-onnx-offline-tts.exe" if is_windows else "sherpa-onnx-offline-tts"
	)
	return FileAccess.file_exists(runtime_dir.path_join("bin").path_join(exe_name))


## Returns true if [param folder_path] contains valid Kokoro files (tokens, voices.bin, .onnx).
static func is_kokoro_model_valid(folder_path: String) -> bool:
	if not DirAccess.dir_exists_absolute(folder_path):
		return false
	if not FileAccess.file_exists(folder_path.path_join("tokens.txt")):
		return false
	if not FileAccess.file_exists(folder_path.path_join("voices.bin")):
		return false
	return _has_onnx_file(folder_path)


## Returns true if [param folder_path] contains valid Piper VITS files (tokens.txt and .onnx).
static func is_piper_model_valid(folder_path: String) -> bool:
	if not DirAccess.dir_exists_absolute(folder_path):
		return false
	if not FileAccess.file_exists(folder_path.path_join("tokens.txt")):
		return false
	return _has_onnx_file(folder_path)


## Returns the official sherpa-onnx archive filename for the host OS.
static func get_platform_runtime_archive() -> String:
	var os_name: String = OS.get_name()
	if os_name == "Linux":
		return "sherpa-onnx-%s-linux-x64-shared.tar.bz2" % SHERPA_VERSION
	if os_name == "Windows":
		return "sherpa-onnx-%s-win-x64-shared-MT-Release.tar.bz2" % SHERPA_VERSION
	if os_name == "macOS":
		return "sherpa-onnx-%s-osx-universal2-shared.tar.bz2" % SHERPA_VERSION
	return ""


## Returns the resolved absolute TTS root path (or test override when configured).
func _get_tts_root() -> String:
	if not _tts_root_override.is_empty():
		return _tts_root_override
	return ProjectSettings.globalize_path("user://tts")


## Creates and attaches the internal [HTTPRequest] node on demand.
func _ensure_http() -> void:
	if is_instance_valid(_http):
		return
	_http = HTTPRequest.new()
	_http.name = "NeuralTTSHTTPRequest"
	_http.use_threads = true
	_http.max_redirects = 8
	_http.request_completed.connect(_on_request_completed)
	add_child(_http)


## Updates cached progress state and emits [signal progress_changed].
func _emit_progress(status_text: String, ratio: float) -> void:
	_last_status_text = status_text
	_last_ratio = clampf(ratio, 0.0, 1.0)
	progress_changed.emit(_last_status_text, _last_ratio)


## Initiates download for the next queued archive.
func _start_next_download() -> void:
	if _is_canceled or not _is_running:
		return
	if _current_index >= _queue.size():
		_is_running = false
		_is_downloading = false
		_is_extracting = false
		set_process(false)
		_emit_progress(tr("Neural TTS Ready"), 1.0)
		install_finished.emit(true, tr("Neural TTS Ready"))
		return

	var item: Dictionary = _queue[_current_index]
	var ratio: float = float(_current_index) / float(maxi(1, _total_items))
	var archive_path: String = str(item.get("dest_archive", ""))
	_remove_file_if_exists(archive_path)

	_last_polled_bytes = -1
	_poll_elapsed = 0.0
	_emit_progress(str(item.get("label", "")), ratio)

	_http.download_file = archive_path
	var err: Error = _http.request(str(item.get("url", "")))
	if err != OK:
		_remove_file_if_exists(archive_path)
		_is_running = false
		_is_downloading = false
		set_process(false)
		var item_name: String = str(item.get("item_name", ""))
		_last_status_text = tr("Failed to start download for %s.") % item_name
		_last_ratio = 0.0
		install_finished.emit(false, _last_status_text)
		return

	_is_downloading = true
	set_process(true)


## Handles HTTP completion and triggers background archive extraction into a staging folder.
func _on_request_completed(
	result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray
) -> void:
	if _is_canceled or not _is_running or not _is_downloading:
		return

	_is_downloading = false
	set_process(false)

	var item: Dictionary = _queue[_current_index]
	var archive_path: String = str(item.get("dest_archive", ""))
	var item_name: String = str(item.get("item_name", ""))

	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		_remove_file_if_exists(archive_path)
		_is_running = false
		_last_status_text = format_http_error(item_name, result, response_code)
		_last_ratio = 0.0
		install_finished.emit(false, _last_status_text)
		return

	var kind: String = str(item.get("kind", ""))
	var expected_folder: String = str(item.get("expected_folder", ""))
	var strip_components: int = int(item.get("strip_components", 0))
	var staging_dir: String = _get_tts_root().path_join("cache").path_join(
		"staging_%d_%d" % [_active_generation, _current_index]
	)
	_remove_dir_recursive(staging_dir)
	DirAccess.make_dir_recursive_absolute(staging_dir)
	_active_staging_dir = staging_dir
	_is_extracting = true

	var extract_ratio: float = (
		(float(_current_index) + DOWNLOAD_PROGRESS_WEIGHT) / float(maxi(1, _total_items))
	)
	_emit_progress(tr("Extracting voice files..."), extract_ratio)

	var generation: int = _active_generation
	WorkerThreadPool.add_task(
		_extract_archive_task.bind(
			generation, archive_path, staging_dir, strip_components, kind, expected_folder
		)
	)


## Extracts a .tar.bz2 archive on a worker thread into [param staging_dir] and validates contents.
func _extract_archive_task(
	generation: int,
	archive_path: String,
	staging_dir: String,
	strip_components: int,
	kind: String,
	expected_folder: String
) -> void:
	var args: PackedStringArray = PackedStringArray(["-xjf", archive_path, "-C", staging_dir])
	if strip_components > 0:
		args.append("--strip-components=" + str(strip_components))

	var output: Array = []
	var exit_code: int = OS.execute("tar", args, output, true)
	_remove_file_if_exists(archive_path)

	if exit_code != 0:
		_remove_dir_recursive(staging_dir)
		_on_extract_finished.call_deferred(generation, false, staging_dir, "tar_failed")
		return

	if kind == "runtime" and OS.get_name() != "Windows":
		var bin_file: String = staging_dir.path_join("bin/sherpa-onnx-offline-tts")
		if FileAccess.file_exists(bin_file):
			OS.execute("chmod", PackedStringArray(["+x", bin_file]), output, true)

	if not _validate_staged_contents(staging_dir, kind, expected_folder):
		_remove_dir_recursive(staging_dir)
		_on_extract_finished.call_deferred(generation, false, staging_dir, "invalid_contents")
		return

	_on_extract_finished.call_deferred(generation, true, staging_dir, "")


## Commits validated staged files and advances the install queue on the main thread.
func _on_extract_finished(
	generation: int, success: bool, staging_dir: String, error_reason: String
) -> void:
	if generation != _active_generation or _is_canceled or not _is_running:
		_remove_dir_recursive(staging_dir)
		return

	_is_extracting = false
	_active_staging_dir = ""

	var item: Dictionary = _queue[_current_index]
	var item_name: String = str(item.get("item_name", ""))
	if not success:
		_remove_dir_recursive(staging_dir)
		_is_running = false
		_last_status_text = _format_extract_error(item_name, error_reason)
		_last_ratio = 0.0
		install_finished.emit(false, _last_status_text)
		return

	var kind: String = str(item.get("kind", ""))
	var extract_dir: String = str(item.get("extract_dir", ""))
	var expected_folder: String = str(item.get("expected_folder", ""))
	if not _commit_staged_directory(staging_dir, extract_dir, kind, expected_folder):
		_remove_dir_recursive(staging_dir)
		_is_running = false
		_last_status_text = _format_extract_error(item_name, "move_failed")
		_last_ratio = 0.0
		install_finished.emit(false, _last_status_text)
		return

	_current_index += 1
	_start_next_download()


## Validates extracted files inside [param staging_dir] before committing to the final directory.
static func _validate_staged_contents(
	staging_dir: String, kind: String, expected_folder: String
) -> bool:
	if kind == "runtime":
		return is_runtime_valid(staging_dir)
	if kind == "kokoro":
		return is_kokoro_model_valid(staging_dir.path_join(expected_folder))
	if kind == "piper":
		return is_piper_model_valid(staging_dir.path_join(expected_folder))
	return false


## Atomically moves a validated staged directory into its final runtime or models destination.
static func _commit_staged_directory(
	staging_dir: String, extract_dir: String, kind: String, expected_folder: String
) -> bool:
	if kind == "runtime":
		_remove_dir_recursive(extract_dir)
		DirAccess.make_dir_recursive_absolute(extract_dir.get_base_dir())
		return DirAccess.rename_absolute(staging_dir, extract_dir) == OK

	var staged_model_dir: String = staging_dir.path_join(expected_folder)
	var final_model_dir: String = extract_dir.path_join(expected_folder)
	_remove_dir_recursive(final_model_dir)
	DirAccess.make_dir_recursive_absolute(extract_dir)
	var rename_err: Error = DirAccess.rename_absolute(staged_model_dir, final_model_dir)
	_remove_dir_recursive(staging_dir)
	return rename_err == OK


## Maps Godot [HTTPRequest.Result] error codes to localized, human-readable reasons.
func _describe_http_result(result: int) -> String:
	if result == HTTPRequest.RESULT_TIMEOUT:
		return tr("Connection timed out")
	if (
		result == HTTPRequest.RESULT_CANT_RESOLVE
		or result == HTTPRequest.RESULT_CANT_CONNECT
		or result == HTTPRequest.RESULT_CONNECTION_ERROR
	):
		return tr("Network connection failed")
	if result == HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
		return tr("TLS handshake failed")
	if (
		result == HTTPRequest.RESULT_DOWNLOAD_FILE_CANT_OPEN
		or result == HTTPRequest.RESULT_DOWNLOAD_FILE_WRITE_ERROR
	):
		return tr("Disk write error")
	return tr("Network error (code %d)") % result


## Formats a localized extraction error message for [param item_name].
func _format_extract_error(item_name: String, error_reason: String) -> String:
	if error_reason == "invalid_contents":
		return tr("Failed to extract %s: incomplete or invalid voice files.") % item_name
	return tr("Failed to extract %s.") % item_name


## Returns true if [param folder_path] contains at least one .onnx model file.
static func _has_onnx_file(folder_path: String) -> bool:
	var dir: DirAccess = DirAccess.open(folder_path)
	if dir == null:
		return false
	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while not file_name.is_empty():
		if not dir.current_is_dir() and file_name.ends_with(".onnx"):
			dir.list_dir_end()
			return true
		file_name = dir.get_next()
	dir.list_dir_end()
	return false


## Deletes a single file if it exists on disk.
static func _remove_file_if_exists(file_path: String) -> void:
	if not file_path.is_empty() and FileAccess.file_exists(file_path):
		DirAccess.remove_absolute(file_path)


## Removes all temporary archive files and staging directories inside [param cache_dir].
static func _cleanup_cache_files(cache_dir: String) -> void:
	if cache_dir.is_empty() or not DirAccess.dir_exists_absolute(cache_dir):
		return
	var dir: DirAccess = DirAccess.open(cache_dir)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while not entry.is_empty():
		if entry != "." and entry != "..":
			var full_path: String = cache_dir.path_join(entry)
			if dir.current_is_dir():
				if entry.begins_with("staging_"):
					_remove_dir_recursive(full_path)
			elif entry.ends_with(".tar.bz2"):
				DirAccess.remove_absolute(full_path)
		entry = dir.get_next()
	dir.list_dir_end()


## Recursively deletes a directory and all of its contents.
static func _remove_dir_recursive(dir_path: String) -> void:
	if dir_path.is_empty() or not DirAccess.dir_exists_absolute(dir_path):
		return
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while not entry.is_empty():
		if entry != "." and entry != "..":
			var full_path: String = dir_path.path_join(entry)
			if dir.current_is_dir():
				_remove_dir_recursive(full_path)
			else:
				DirAccess.remove_absolute(full_path)
		entry = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(dir_path)
