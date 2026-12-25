## [ValidateLeaks] tests scenes for runtime orphan nodes, root-child, object, and resource leaks.
##
## Mounts each target scene to [member SceneTree.root] with [member SceneTree.current_scene]
## assigned, advances configurable [signal SceneTree.process_frame] and
## [signal SceneTree.physics_frame] ticks, clears [member SceneTree.current_scene], tears down
## the scene, awaits settle frames, and inspects [Performance] and [member SceneTree.root] deltas.
##
## CLI usage (pass options after `--`):
##   godot --headless -s res://addons/ci_tools/validate_leaks.gd
##   godot --headless -s res://addons/ci_tools/validate_leaks.gd -- --scene=res://path/to/scene.tscn
##   godot --headless -s res://addons/ci_tools/validate_leaks.gd -- --dir=res://props
##   godot --headless -s res://addons/ci_tools/validate_leaks.gd -- --no-allowlist
class_name ValidateLeaks
extends SceneTree

## Preloaded core validator implementation to avoid class cache ordering issues.
const LeakValidatorScript: GDScript = preload("res://addons/ci_tools/leak_validator.gd")

## Number of initial startup settle frames to let project autoloads complete _ready().
const STARTUP_SETTLE_FRAMES: int = 3

## Total number of leak and load errors detected.
var _error_count: int = 0

## Total number of scenes scanned during execution.
var _scanned_count: int = 0

## Total number of scenes that passed only via tracked baseline allowlist caps.
var _allowlisted_count: int = 0


## Initializes the leak validation suite, parses CLI options, runs checks, and sets exit code.
func _initialize() -> void:
	var start_msec: int = Time.get_ticks_msec()
	print("[ValidateLeaks] Starting runtime memory leak and orphan node checks...")

	var raw_args: PackedStringArray = _collect_cli_args()
	var config: Dictionary = LeakValidatorScript.parse_cli_args(raw_args)
	var parse_errors: Array = config.get("parse_errors", [])
	if not parse_errors.is_empty():
		for err_var: Variant in parse_errors:
			print("[ValidateLeaks] ERROR: %s" % str(err_var))
		quit(1)
		return

	var allowlist_scenes: Dictionary = {}
	if bool(config.get("use_allowlist", true)):
		var allowlist_path: String = str(config.get("allowlist_path", ""))
		if not allowlist_path.is_empty() and FileAccess.file_exists(allowlist_path):
			var loaded: Dictionary = LeakValidatorScript.load_allowlist(allowlist_path)
			if not bool(loaded.get("ok", false)):
				print("[ValidateLeaks] ERROR: %s" % str(loaded.get("error", "")))
				quit(1)
				return
			allowlist_scenes = loaded.get("scenes", {}) as Dictionary
			print(
				(
					"[ValidateLeaks] Loaded baseline allowlist (%d scene(s)) from %s"
					% [allowlist_scenes.size(), allowlist_path]
				)
			)
		elif allowlist_path != LeakValidatorScript.DEFAULT_ALLOWLIST_PATH:
			print("[ValidateLeaks] ERROR: Allowlist file not found: %s" % allowlist_path)
			quit(1)
			return

	# Let autoloads settle before snapshotting baselines.
	for _i: int in range(STARTUP_SETTLE_FRAMES):
		await process_frame

	await _run_leak_validation(config, allowlist_scenes)

	var elapsed_sec: float = float(Time.get_ticks_msec() - start_msec) / 1000.0
	if _error_count > 0:
		var err_msg: String = (
			"[ValidateLeaks] Validation failed with %d error(s) across %d scene(s) in %.2fs."
			% [_error_count, _scanned_count, elapsed_sec]
		)
		print(err_msg)
		quit(1)
	else:
		var pass_msg: String = (
			"[ValidateLeaks] All %d scene(s) passed (%d allowlisted) in %.2fs."
			% [_scanned_count, _allowlisted_count, elapsed_sec]
		)
		print(pass_msg)
		quit(0)


## Collects CLI arguments passed after `--` (or directly on the command line).
func _collect_cli_args() -> PackedStringArray:
	var user_args: PackedStringArray = OS.get_cmdline_user_args()
	if not user_args.is_empty():
		return user_args
	return OS.get_cmdline_args()


## Discovers target scenes and validates each scene through its mounted lifecycle.
func _run_leak_validation(config: Dictionary, allowlist_scenes: Dictionary) -> void:
	var resolved: Dictionary = LeakValidatorScript.resolve_target_scenes(config)
	var discovery_errors: Array = resolved.get("errors", [])
	for err_var: Variant in discovery_errors:
		print("[ValidateLeaks] ERROR: %s" % str(err_var))
		_error_count += 1

	var scene_paths: Array = resolved.get("scenes", [])
	print(
		(
			(
				"[ValidateLeaks] Testing %d scene(s) "
				+ "(process_frames=%d, physics_frames=%d, settle_frames=%d, warmup_passes=%d)"
			)
			% [
				scene_paths.size(),
				int(config["process_frames"]),
				int(config["physics_frames"]),
				int(config["settle_frames"]),
				int(config["warmup_passes"]),
			]
		)
	)

	for scene_var: Variant in scene_paths:
		var scene_path: String = str(scene_var)
		_scanned_count += 1
		print("[ValidateLeaks] Testing scene for leaks: %s" % scene_path)
		var result: Dictionary = await (
			LeakValidatorScript
			. validate_scene(
				self,
				scene_path,
				config,
				allowlist_scenes,
			)
		)
		if not bool(result.get("passed", false)):
			_error_count += 1
		else:
			var evaluation: Dictionary = result.get("evaluation", {}) as Dictionary
			var allowed_metrics: Array = evaluation.get("allowed_metrics", [])
			if not allowed_metrics.is_empty():
				_allowlisted_count += 1
