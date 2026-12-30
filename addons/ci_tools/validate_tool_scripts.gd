## [ValidateToolScripts] validates non-addon `@tool` scripts for safe instantiation and cleanup.
##
## Scans project `.gd` files outside `addons/` for `@tool` within the first 5 lines, instantiates
## each script safely, mounts `Node` instances for one process frame, frees them cleanly, and
## checks that the orphan-node delta returns to zero.
class_name ValidateToolScripts
extends SceneTree

## Maximum recursive directory traversal depth.
const MAX_SEARCH_DEPTH: int = 32

## Maximum leading lines scanned for the `@tool` annotation.
const TOOL_HEADER_LINE_LIMIT: int = 5

## Number of settle frames waited after freeing a mounted `@tool` node.
const SETTLE_FRAMES: int = 2

## Root directory scanned for `@tool` GDScript files.
const SCAN_ROOT_PATH: String = "res://"

## Directory names excluded from the `@tool` script scan.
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

## Total number of `@tool` scripts validated.
var _scanned_count: int = 0

## Total number of `@tool` scripts skipped because they require constructor arguments or abstract.
var _skipped_count: int = 0

## Total number of validation errors encountered.
var _error_count: int = 0

## Cached availability of res://addons/gut/test.gd for this run.
var _gut_installed: bool = false


## Discovers, instantiates, mounts for one frame, and verifies orphan cleanup for `@tool` scripts.
func _initialize() -> void:
	var start_msec: int = Time.get_ticks_msec()
	_gut_installed = FileAccess.file_exists("res://addons/gut/test.gd")
	print("[ValidateToolScripts] Scanning %s for non-addon @tool scripts..." % SCAN_ROOT_PATH)
	var tool_scripts: Array[String] = _gather_tool_scripts(SCAN_ROOT_PATH, 0)
	tool_scripts.sort()
	print("[ValidateToolScripts] Found %d @tool script(s)." % tool_scripts.size())

	# Allow autoloads to complete _ready() before snapshotting orphan counts.
	await process_frame
	await process_frame

	for script_path: String in tool_scripts:
		await _validate_single_tool_script(script_path)

	var elapsed_sec: float = float(Time.get_ticks_msec() - start_msec) / 1000.0
	if _error_count > 0:
		print(
			(
				(
					"[ValidateToolScripts] Failed: %d error(s) across %d @tool script(s) "
					+ "(%d skipped) in %.2fs."
				)
				% [_error_count, _scanned_count, _skipped_count, elapsed_sec]
			)
		)
		quit(1)
	else:
		print(
			(
				(
					"[ValidateToolScripts] Passed: %d @tool script(s) validated "
					+ "(%d skipped) in %.2fs."
				)
				% [_scanned_count, _skipped_count, elapsed_sec]
			)
		)
		quit(0)


## Validates a single `@tool` script for clean load, mount, teardown, and zero orphan delta.
func _validate_single_tool_script(script_path: String) -> void:
	_scanned_count += 1
	var loaded: Resource = ResourceLoader.load(
		script_path, "GDScript", ResourceLoader.CACHE_MODE_REUSE
	)
	if not (loaded is GDScript):
		print("[ValidateToolScripts] ERROR: Failed to load @tool script: %s" % script_path)
		_error_count += 1
		return

	var gd_script: GDScript = loaded as GDScript
	if not gd_script.can_instantiate():
		print("[ValidateToolScripts] ERROR: @tool script cannot compile: %s" % script_path)
		_error_count += 1
		return

	var base_type: StringName = gd_script.get_instance_base_type()
	if not ClassDB.is_parent_class(base_type, &"Node"):
		# Non-Node @tool scripts (Resource/RefCounted/EditorPlugin helpers) are compile-checked.
		_skipped_count += 1
		return

	var orphans_before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var instance_var: Variant = gd_script.new()
	if instance_var == null or not (instance_var is Node):
		print("[ValidateToolScripts] ERROR: Failed to instantiate Node @tool: %s" % script_path)
		_error_count += 1
		return

	var node: Node = instance_var as Node
	root.add_child(node)
	await process_frame

	if is_instance_valid(node):
		node.queue_free()
	for _i: int in range(SETTLE_FRAMES):
		await process_frame

	var orphans_after: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var orphan_delta: int = orphans_after - orphans_before
	if orphan_delta > 0:
		print(
			(
				"[ValidateToolScripts] ERROR: %s leaked %d orphan node(s) (before=%d, after=%d)"
				% [script_path, orphan_delta, orphans_before, orphans_after]
			)
		)
		_error_count += 1


## Recursively collects non-addon `.gd` paths declaring `@tool` in their first 5 lines.
func _gather_tool_scripts(dir_path: String, depth: int) -> Array[String]:
	var results: Array[String] = []
	if depth > MAX_SEARCH_DEPTH:
		return results

	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		print("[ValidateToolScripts] ERROR: Failed to open directory: %s" % dir_path)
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
				results.append_array(_gather_tool_scripts(full_path, depth + 1))
		elif entry_name.ends_with(".gd") and _has_tool_annotation(full_path):
			results.append(full_path)
		entry_name = dir.get_next()
	dir.list_dir_end()
	return results


## Returns true if `@tool` appears within the first [constant TOOL_HEADER_LINE_LIMIT] lines.
func _has_tool_annotation(script_path: String) -> bool:
	var file: FileAccess = FileAccess.open(script_path, FileAccess.READ)
	if file == null:
		return false
	var line_idx: int = 0
	while line_idx < TOOL_HEADER_LINE_LIMIT and not file.eof_reached():
		var line: String = file.get_line().strip_edges()
		if line == "@tool":
			file.close()
			return true
		line_idx += 1
	file.close()
	return false
