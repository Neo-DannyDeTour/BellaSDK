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

## Russian female Piper VITS archive (Irina medium).
const RU_IRINA_ARCHIVE: String = "vits-piper-ru_RU-irina-medium.tar.bz2"

## Active HTTPRequest node used for sequential archive downloads.
var _http: HTTPRequest = null

## Pending download queue of dictionaries: {"url", "dest_archive", "extract_dir", "label"}.
var _queue: Array[Dictionary] = []

## Total number of items in the current installation batch.
var _total_items: int = 0

## Index of the item currently being downloaded.
var _current_index: int = 0

## True while a download/install batch is actively running.
var _is_running: bool = false


## Returns true if an installation batch is currently running.
func is_installing() -> bool:
	return _is_running


## Starts downloading missing sherpa-onnx runtime and default female voice packs into user://tts/.
func start_install() -> void:
	if _is_running:
		return
	if OS.has_feature("web"):
		install_finished.emit(false, tr("Neural TTS download is unavailable on Web."))
		return

	var runtime_archive: String = get_platform_runtime_archive()
	if runtime_archive.is_empty():
		install_finished.emit(false, tr("Unsupported platform for automatic TTS download."))
		return

	var tts_root: String = ProjectSettings.globalize_path("user://tts")
	var cache_dir: String = tts_root.path_join("cache")
	var runtime_dir: String = tts_root.path_join("runtime")
	var models_dir: String = tts_root.path_join("models")
	DirAccess.make_dir_recursive_absolute(cache_dir)
	DirAccess.make_dir_recursive_absolute(runtime_dir)
	DirAccess.make_dir_recursive_absolute(models_dir)

	_queue.clear()

	var exe_name: String = (
		"sherpa-onnx-offline-tts.exe" if OS.get_name() == "Windows" else "sherpa-onnx-offline-tts"
	)
	if not FileAccess.file_exists(runtime_dir.path_join("bin").path_join(exe_name)):
		(
			_queue
			. append(
				{
					"url": SHERPA_RELEASE_BASE + runtime_archive,
					"dest_archive": cache_dir.path_join(runtime_archive),
					"extract_dir": runtime_dir,
					"strip_components": 1,
					"label": tr("Downloading neural TTS runtime..."),
				}
			)
		)

	if not DirAccess.dir_exists_absolute(models_dir.path_join("kokoro-int8-multi-lang-v1_0")):
		(
			_queue
			. append(
				{
					"url": MODELS_RELEASE_BASE + KOKORO_ARCHIVE,
					"dest_archive": cache_dir.path_join(KOKORO_ARCHIVE),
					"extract_dir": models_dir,
					"strip_components": 0,
					"label": tr("Downloading Kokoro female voices (EN/ES)..."),
				}
			)
		)

	if not DirAccess.dir_exists_absolute(models_dir.path_join("vits-piper-ru_RU-irina-medium")):
		(
			_queue
			. append(
				{
					"url": MODELS_RELEASE_BASE + RU_IRINA_ARCHIVE,
					"dest_archive": cache_dir.path_join(RU_IRINA_ARCHIVE),
					"extract_dir": models_dir,
					"strip_components": 0,
					"label": tr("Downloading Piper female voice (RU)..."),
				}
			)
		)

	if _queue.is_empty():
		install_finished.emit(true, tr("Neural TTS Ready"))
		return

	_is_running = true
	_total_items = _queue.size()
	_current_index = 0
	_ensure_http()
	_start_next_download()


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


## Initiates download for the next queued archive.
func _start_next_download() -> void:
	if _current_index >= _queue.size():
		_is_running = false
		progress_changed.emit(tr("Neural TTS Ready"), 1.0)
		install_finished.emit(true, tr("Neural TTS Ready"))
		return

	var item: Dictionary = _queue[_current_index]
	var ratio: float = float(_current_index) / float(maxi(1, _total_items))
	progress_changed.emit(str(item.get("label", "")), ratio)

	_http.download_file = str(item.get("dest_archive", ""))
	var err: Error = _http.request(str(item.get("url", "")))
	if err != OK:
		_is_running = false
		install_finished.emit(false, tr("Download failed to start."))


## Handles HTTP completion and triggers background archive extraction.
func _on_request_completed(
	result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray
) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		_is_running = false
		install_finished.emit(false, tr("Download failed. Check internet connection."))
		return

	var item: Dictionary = _queue[_current_index]
	var archive_path: String = str(item.get("dest_archive", ""))
	var extract_dir: String = str(item.get("extract_dir", ""))
	var strip_components: int = int(item.get("strip_components", 0))

	progress_changed.emit(
		tr("Extracting voice files..."),
		(float(_current_index) + 0.5) / float(maxi(1, _total_items))
	)
	WorkerThreadPool.add_task(
		_extract_archive_task.bind(archive_path, extract_dir, strip_components)
	)


## Extracts a .tar.bz2 archive on a worker thread using system tar.
func _extract_archive_task(
	archive_path: String, extract_dir: String, strip_components: int
) -> void:
	var args: PackedStringArray = PackedStringArray(["-xjf", archive_path, "-C", extract_dir])
	if strip_components > 0:
		args.append("--strip-components=" + str(strip_components))

	var output: Array = []
	var exit_code: int = OS.execute("tar", args, output, true)
	if FileAccess.file_exists(archive_path):
		DirAccess.remove_absolute(archive_path)

	if exit_code == 0 and OS.get_name() != "Windows":
		var bin_file: String = extract_dir.path_join("bin/sherpa-onnx-offline-tts")
		if FileAccess.file_exists(bin_file):
			OS.execute("chmod", PackedStringArray(["+x", bin_file]), output, true)

	_on_extract_finished.call_deferred(exit_code == 0)


## Advances the install queue after extraction completes on the main thread.
func _on_extract_finished(success: bool) -> void:
	if not success:
		_is_running = false
		install_finished.emit(false, tr("Failed to extract neural TTS archive."))
		return
	_current_index += 1
	_start_next_download()
