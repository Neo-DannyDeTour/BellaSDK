## [ValidateAllScripts] loads every non-addon GDScript to catch parse and strict-typing errors.
##
## Headless CI validator executing [method ResourceLoader.load] on every `.gd` file outside
## `addons/`, `.godot/`, `.venv/`, and hidden directories. Exits with code 1 if any script fails
## to load or cannot be instantiated (compile error under project.godot strict typing rules).
class_name ValidateAllScripts
extends SceneTree

## Maximum recursive directory traversal depth.
const MAX_SEARCH_DEPTH: int = 32

## Root directory scanned for project GDScript files.
const SCAN_ROOT_PATH: String = "res://"

## Directory names excluded from the project script scan.
const EXCLUDED_DIRS: Array[String] = [
	".godot",
	".venv",
	"addons",
	"build",
	"demo",
	"humanizer",
	"venv",
]

## Project-relative directory paths always excluded (e.g. gitignored-asset tests).
const EXCLUDED_PATHS: Array[String] = [
	"res://test/asset_integration",
]

## Project-relative directory paths excluded when the GUT addon is not installed.
const GUT_DEPENDENT_PATHS: Array[String] = [
	"res://test/unit",
	"res://test/integration",
	"res://test/mocks",
]

## Total number of scripts validated during the run.
var _scanned_count: int = 0

## Total number of scripts that failed to load or compile.
var _error_count: int = 0

## Cached availability of res://addons/gut/test.gd for this run.
var _gut_installed: bool = false


## Runs the full project script compilation check and quits with status 0 or 1.
func _initialize() -> void:
	var start_msec: int = Time.get_ticks_msec()
	_gut_installed = FileAccess.file_exists("res://addons/gut/test.gd")
	print("[ValidateAllScripts] Scanning %s for non-addon GDScript files..." % SCAN_ROOT_PATH)
	var scripts: Array[String] = _gather_gd_files(SCAN_ROOT_PATH, 0)
	scripts.sort()
	print("[ValidateAllScripts] Found %d GDScript file(s)." % scripts.size())

	for script_path: String in scripts:
		_scanned_count += 1
		var loaded: Resource = ResourceLoader.load(
			script_path, "GDScript", ResourceLoader.CACHE_MODE_REUSE
		)
		if not (loaded is GDScript):
			print("[ValidateAllScripts] ERROR: Failed to load GDScript: %s" % script_path)
			_error_count += 1
			continue
		var gd_script: GDScript = loaded as GDScript
		if not gd_script.can_instantiate():
			print("[ValidateAllScripts] ERROR: Script failed to compile cleanly: %s" % script_path)
			_error_count += 1

	var elapsed_sec: float = float(Time.get_ticks_msec() - start_msec) / 1000.0
	if _error_count > 0:
		print(
			(
				"[ValidateAllScripts] Failed: %d error(s) across %d script(s) in %.2fs."
				% [_error_count, _scanned_count, elapsed_sec]
			)
		)
		quit(1)
	else:
		print(
			(
				"[ValidateAllScripts] Passed: %d script(s) compiled cleanly in %.2fs."
				% [_scanned_count, elapsed_sec]
			)
		)
		quit(0)


## Recursively collects all `.gd` file paths under [param dir_path].
func _gather_gd_files(dir_path: String, depth: int) -> Array[String]:
	var results: Array[String] = []
	if depth > MAX_SEARCH_DEPTH:
		print("[ValidateAllScripts] Max recursion depth reached at: %s" % dir_path)
		return results

	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		print("[ValidateAllScripts] ERROR: Failed to open directory: %s" % dir_path)
		_error_count += 1
		return results

	dir.list_dir_begin()
	var entry_name: String = dir.get_next()
	while entry_name != "":
		var full_path: String = dir_path.path_join(entry_name)
		if dir.current_is_dir():
			if (
				not entry_name.begins_with(".")
				and not EXCLUDED_DIRS.has(entry_name)
				and not EXCLUDED_PATHS.has(full_path)
				and (_gut_installed or not GUT_DEPENDENT_PATHS.has(full_path))
			):
				results.append_array(_gather_gd_files(full_path, depth + 1))
		elif entry_name.ends_with(".gd"):
			results.append(full_path)
		entry_name = dir.get_next()
	dir.list_dir_end()
	return results
