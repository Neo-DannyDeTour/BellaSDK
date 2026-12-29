## [LeakValidator] executes mounted scene lifecycle leak checks and evaluates metric deltas.
##
## Shared by the headless CLI runner ([ValidateLeaks]) and GUT unit tests so both exercise
## identical lifecycle mounting, tick advancement, [Performance] counter snapshots,
## allowlist evaluation, and diagnostic reporting.
class_name LeakValidator
extends RefCounted

## Maximum directory search depth when discovering scenes.
const MAX_SEARCH_DEPTH: int = 32

## Default root project path to scan for scenes.
const DEFAULT_SCAN_ROOT_PATH: String = "res://"

## Default tracked allowlist path for pre-existing baseline leaks.
const DEFAULT_ALLOWLIST_PATH: String = "res://addons/ci_tools/validate_leaks_allowlist.json"

## Default number of process frames to advance while a scene is mounted.
const DEFAULT_PROCESS_FRAMES: int = 2

## Default number of physics frames to advance while a scene is mounted.
const DEFAULT_PHYSICS_FRAMES: int = 2

## Default number of settle frames to wait after teardown and queue_free().
const DEFAULT_SETTLE_FRAMES: int = 5

## Default number of warmup passes before taking baseline snapshots.
const DEFAULT_WARMUP_PASSES: int = 1

## Warmup process frames (kept minimal to stay well within CI time budget).
const WARMUP_PROCESS_FRAMES: int = 1

## Warmup physics frames (kept minimal to stay well within CI time budget).
const WARMUP_PHYSICS_FRAMES: int = 1

## Warmup settle frames (kept minimal to stay well within CI time budget).
const WARMUP_SETTLE_FRAMES: int = 2

## Maximum frames to wait when draining pending ResourceLoader threaded loads.
const MAX_THREADED_DRAIN_FRAMES: int = 600

## Node property names that may hold active ResourceLoader.load_threaded_request() paths.
const THREADED_LOAD_PATH_PROPERTIES: Array[StringName] = [
	&"level_scene_path",
	&"_selected_frames_path",
	&"_in_flight_loads",
	&"_pending_drain_paths",
	&"_in_flight_threaded_paths",
	&"_threaded_menu_load_path",
]

## Metric keys evaluated on every scene lifecycle.
const METRIC_KEYS: Array[String] = [
	"orphan_nodes",
	"root_children",
	"objects",
	"resources",
]


## Creates a default configuration dictionary for leak validation.
static func create_default_config() -> Dictionary:
	return {
		"scene": "",
		"dir": "",
		"process_frames": DEFAULT_PROCESS_FRAMES,
		"physics_frames": DEFAULT_PHYSICS_FRAMES,
		"settle_frames": DEFAULT_SETTLE_FRAMES,
		"warmup_passes": DEFAULT_WARMUP_PASSES,
		"allowlist_path": DEFAULT_ALLOWLIST_PATH,
		"use_allowlist": true,
		"cleanup_unexpected_root_children": true,
		"confirm_transient_failures": true,
		"print_diagnostics": true,
		"parse_errors": [],
	}


## Normalizes a CLI scene or directory path to a Godot res:// or user:// path.
static func normalize_target_path(raw_path: String) -> String:
	var trimmed: String = raw_path.strip_edges()
	if trimmed.is_empty():
		return ""
	if trimmed.begins_with("res://") or trimmed.begins_with("user://"):
		return trimmed
	return "res://" + trimmed.trim_prefix("./").trim_prefix("/")


## Parses CLI arguments into a validation configuration dictionary.
static func parse_cli_args(args: PackedStringArray) -> Dictionary:
	var config: Dictionary = create_default_config()
	var parse_errors: Array[String] = []

	var idx: int = 0
	while idx < args.size():
		var arg: String = args[idx]
		if arg.begins_with("--scene="):
			config["scene"] = normalize_target_path(arg.substr("--scene=".length()))
		elif arg == "--scene" and idx + 1 < args.size():
			idx += 1
			config["scene"] = normalize_target_path(args[idx])
		elif arg.begins_with("--dir="):
			config["dir"] = normalize_target_path(arg.substr("--dir=".length()))
		elif arg == "--dir" and idx + 1 < args.size():
			idx += 1
			config["dir"] = normalize_target_path(args[idx])
		elif arg.begins_with("--process-frames="):
			_parse_non_negative_int_arg(
				arg.substr("--process-frames=".length()),
				"--process-frames",
				"process_frames",
				config,
				parse_errors
			)
		elif arg.begins_with("--physics-frames="):
			_parse_non_negative_int_arg(
				arg.substr("--physics-frames=".length()),
				"--physics-frames",
				"physics_frames",
				config,
				parse_errors
			)
		elif arg.begins_with("--settle-frames="):
			_parse_non_negative_int_arg(
				arg.substr("--settle-frames=".length()),
				"--settle-frames",
				"settle_frames",
				config,
				parse_errors
			)
		elif arg.begins_with("--warmup-passes="):
			_parse_non_negative_int_arg(
				arg.substr("--warmup-passes=".length()),
				"--warmup-passes",
				"warmup_passes",
				config,
				parse_errors
			)
		elif arg.begins_with("--allowlist="):
			config["allowlist_path"] = normalize_target_path(arg.substr("--allowlist=".length()))
			config["use_allowlist"] = true
		elif arg == "--no-allowlist":
			config["use_allowlist"] = false
		idx += 1

	config["parse_errors"] = parse_errors
	return config


## Parses a non-negative integer CLI value into [param config].
static func _parse_non_negative_int_arg(
	raw_val: String,
	flag_name: String,
	config_key: String,
	config: Dictionary,
	parse_errors: Array[String],
) -> void:
	var trimmed: String = raw_val.strip_edges()
	if not trimmed.is_valid_int():
		parse_errors.append("Invalid integer for %s: '%s'" % [flag_name, raw_val])
		return
	var parsed: int = trimmed.to_int()
	if parsed < 0:
		parse_errors.append("%s must be >= 0, got %d" % [flag_name, parsed])
		return
	config[config_key] = parsed


## Loads the baseline allowlist JSON from [param allowlist_path].
## Returns a dictionary mapping scene_path -> Dictionary of per-metric caps.
static func load_allowlist(allowlist_path: String) -> Dictionary:
	var result: Dictionary = {
		"ok": true,
		"error": "",
		"scenes": {},
	}
	if allowlist_path.is_empty():
		return result
	if not FileAccess.file_exists(allowlist_path):
		result["ok"] = false
		result["error"] = "Allowlist file not found: %s" % allowlist_path
		return result

	var file: FileAccess = FileAccess.open(allowlist_path, FileAccess.READ)
	if file == null:
		result["ok"] = false
		result["error"] = "Failed to open allowlist file: %s" % allowlist_path
		return result

	var text: String = file.get_as_text()
	file.close()

	var json: JSON = JSON.new()
	var err: Error = json.parse(text)
	if err != OK:
		result["ok"] = false
		result["error"] = (
			"Failed to parse allowlist JSON (%s:%d): %s"
			% [allowlist_path, json.get_error_line(), json.get_error_message()]
		)
		return result

	var data: Variant = json.data
	if not (data is Dictionary):
		result["ok"] = false
		result["error"] = "Allowlist root must be a JSON object: %s" % allowlist_path
		return result

	var root_dict: Dictionary = data as Dictionary
	var raw_scenes: Variant = root_dict.get("scenes", {})
	if not (raw_scenes is Dictionary):
		result["ok"] = false
		result["error"] = "Allowlist 'scenes' field must be a JSON object: %s" % allowlist_path
		return result

	result["scenes"] = raw_scenes as Dictionary
	return result


## Returns the set of autoload names registered in project.godot.
static func get_autoload_names() -> Dictionary:
	var names: Dictionary = {}
	for prop: Dictionary in ProjectSettings.get_property_list():
		var prop_name: String = str(prop.get("name", ""))
		if prop_name.begins_with("autoload/"):
			var autoload_name: String = prop_name.substr("autoload/".length())
			if not autoload_name.is_empty():
				names[autoload_name] = true
	return names


## Recursively collects all .tscn scene file paths from [param dir_path].
static func gather_scene_files(
	dir_path: String,
	depth: int = 0,
	skip_addons: bool = true,
	errors: Array[String] = [],
) -> Array[String]:
	var results: Array[String] = []
	if depth > MAX_SEARCH_DEPTH:
		print("[ValidateLeaks] Maximum recursion depth reached at: %s" % dir_path)
		return results

	var dir: DirAccess = DirAccess.open(dir_path)
	if not dir:
		var msg: String = "Failed to open directory: %s" % dir_path
		print("[ValidateLeaks] ERROR: %s" % msg)
		errors.append(msg)
		return results

	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		var full_path: String = dir_path.path_join(file_name)
		if dir.current_is_dir():
			var should_skip: bool = (
				file_name.begins_with(".")
				or file_name == ".godot"
				or (skip_addons and file_name == "addons")
			)
			if not should_skip:
				results.append_array(gather_scene_files(full_path, depth + 1, skip_addons, errors))
		else:
			if file_name.ends_with(".tscn"):
				results.append(full_path)
		file_name = dir.get_next()
	dir.list_dir_end()
	results.sort()
	return results


## Resolves target scenes from [param config] (--scene, --dir, or default project scan).
static func resolve_target_scenes(config: Dictionary) -> Dictionary:
	var scene_filter: String = str(config.get("scene", ""))
	var dir_filter: String = str(config.get("dir", ""))
	var errors: Array[String] = []
	var scenes: Array[String] = []

	if not scene_filter.is_empty():
		if not FileAccess.file_exists(scene_filter) and not ResourceLoader.exists(scene_filter):
			errors.append("Target scene does not exist: %s" % scene_filter)
		else:
			scenes.append(scene_filter)
	elif not dir_filter.is_empty():
		var skip_addons: bool = not dir_filter.contains("/addons")
		scenes = gather_scene_files(dir_filter, 0, skip_addons, errors)
		if errors.is_empty() and scenes.is_empty():
			errors.append("No .tscn scenes found in target directory: %s" % dir_filter)
	else:
		scenes = gather_scene_files(DEFAULT_SCAN_ROOT_PATH, 0, true, errors)

	return {
		"scenes": scenes,
		"errors": errors,
	}


## Evaluates measured metric deltas for [param scene_path] against [param allowlist_scenes].
static func evaluate_deltas(
	scene_path: String,
	deltas: Dictionary,
	allowlist_scenes: Dictionary,
	use_allowlist: bool = true,
) -> Dictionary:
	var caps: Dictionary = {}
	var is_allowlisted: bool = false
	var allowlist_reason: String = ""

	if use_allowlist and allowlist_scenes.has(scene_path):
		var raw_entry: Variant = allowlist_scenes.get(scene_path)
		if raw_entry is Dictionary:
			caps = raw_entry as Dictionary
			is_allowlisted = true
			allowlist_reason = str(caps.get("reason", ""))

	var failure_metrics: Array[String] = []
	var allowed_metrics: Array[String] = []

	for key: String in METRIC_KEYS:
		var delta: int = int(deltas.get(key, 0))
		var allowed_cap: int = maxi(0, int(caps.get(key, 0))) if is_allowlisted else 0
		if delta > allowed_cap:
			failure_metrics.append(key)
		elif delta > 0 and allowed_cap > 0:
			allowed_metrics.append(key)

	var is_clean: bool = true
	for key: String in METRIC_KEYS:
		if int(deltas.get(key, 0)) > 0:
			is_clean = false
			break

	return {
		"passed": failure_metrics.is_empty(),
		"is_clean": is_clean,
		"is_allowlisted": is_allowlisted,
		"allowlist_reason": allowlist_reason,
		"failure_metrics": failure_metrics,
		"allowed_metrics": allowed_metrics,
		"caps": caps,
		"should_print_orphans": failure_metrics.has("orphan_nodes"),
	}


## Captures a snapshot of [Performance] counters and current root children.
static func capture_snapshot(tree: SceneTree) -> Dictionary:
	var root_ids: Dictionary = {}
	for child: Node in tree.root.get_children():
		root_ids[child.get_instance_id()] = true

	return {
		"root_child_count": tree.root.get_child_count(),
		"root_child_ids": root_ids,
		"orphan_nodes": int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
		"objects": int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		"resources": int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
	}


## Formats a human-readable descriptor for a leaked [Node] left under [member SceneTree.root].
static func describe_root_child(node: Node) -> Dictionary:
	var script_path: String = ""
	var script_ref: Variant = node.get_script()
	if script_ref is Script:
		script_path = (script_ref as Script).resource_path
	return {
		"instance_id": node.get_instance_id(),
		"name": str(node.name),
		"type": node.get_class(),
		"script": script_path,
	}


## Appends a non-empty unique [param candidate] path string into [param paths].
static func _append_unique_path(paths: Array[String], candidate: Variant) -> void:
	if candidate is String:
		var path_str: String = candidate as String
		if not path_str.is_empty() and not paths.has(path_str):
			paths.append(path_str)


## Appends all unique non-empty path strings from a String, Array, PackedStringArray, or Dictionary.
static func _extract_paths_from_variant(paths: Array[String], raw_val: Variant) -> void:
	if raw_val is String:
		_append_unique_path(paths, raw_val)
	elif raw_val is Dictionary:
		for val: Variant in (raw_val as Dictionary).values():
			_append_unique_path(paths, val)
	elif raw_val is Array:
		for val: Variant in raw_val as Array:
			_append_unique_path(paths, val)
	elif raw_val is PackedStringArray:
		for val: String in raw_val as PackedStringArray:
			_append_unique_path(paths, val)


## Recursively collects any ResourceLoader threaded load paths referenced by [param nodes].
static func _collect_threaded_load_paths(nodes: Array[Node]) -> Array[String]:
	var paths: Array[String] = []
	var stack: Array[Node] = []
	for root_node: Node in nodes:
		if is_instance_valid(root_node):
			stack.append(root_node)

	while not stack.is_empty():
		var node: Node = stack.pop_back() as Node
		if not is_instance_valid(node):
			continue
		if node.has_method(&"get_threaded_load_paths"):
			var reported: Variant = node.call(&"get_threaded_load_paths")
			_extract_paths_from_variant(paths, reported)
		for prop_name: StringName in THREADED_LOAD_PATH_PROPERTIES:
			var raw_val: Variant = node.get(prop_name)
			_extract_paths_from_variant(paths, raw_val)
		for child: Node in node.get_children():
			if is_instance_valid(child):
				stack.append(child)
	return paths


## Waits for any in-progress ResourceLoader threaded loads in [param paths] to finish and drains
## them so background worker threads cannot complete during subsequent scenes.
static func _drain_threaded_loads(tree: SceneTree, paths: Array[String]) -> void:
	if paths.is_empty():
		return
	for path: String in paths:
		var status: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(path)
		var frames_waited: int = 0
		while (
			status == ResourceLoader.THREAD_LOAD_IN_PROGRESS
			and frames_waited < MAX_THREADED_DRAIN_FRAMES
		):
			await tree.process_frame
			frames_waited += 1
			status = ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			var drained: Resource = ResourceLoader.load_threaded_get(path)
			drained = null


## Validates a single scene at [param scene_path] on [param tree] using [param config].
static func validate_scene(
	tree: SceneTree,
	scene_path: String,
	config: Dictionary,
	allowlist_scenes: Dictionary = {},
) -> Dictionary:
	var result: Dictionary = {
		"scene_path": scene_path,
		"passed": false,
		"load_error": "",
		"deltas":
		{
			"orphan_nodes": 0,
			"root_children": 0,
			"objects": 0,
			"resources": 0,
		},
		"unexpected_root_children": [],
		"evaluation": {},
	}

	var print_diagnostics: bool = bool(config.get("print_diagnostics", true))
	var process_frames: int = int(config.get("process_frames", DEFAULT_PROCESS_FRAMES))
	var physics_frames: int = int(config.get("physics_frames", DEFAULT_PHYSICS_FRAMES))
	var settle_frames: int = int(config.get("settle_frames", DEFAULT_SETTLE_FRAMES))
	var warmup_passes: int = int(config.get("warmup_passes", DEFAULT_WARMUP_PASSES))
	var use_allowlist: bool = bool(config.get("use_allowlist", true))
	var cleanup_root: bool = bool(config.get("cleanup_unexpected_root_children", true))
	var confirm_transient: bool = bool(config.get("confirm_transient_failures", true))

	var packed_scene: PackedScene = (
		ResourceLoader.load(scene_path, "PackedScene", ResourceLoader.CACHE_MODE_REPLACE)
		as PackedScene
	)
	if not packed_scene:
		result["load_error"] = "Could not load scene: %s" % scene_path
		if print_diagnostics:
			print("[ValidateLeaks] ERROR: %s" % result["load_error"])
		return result

	# Run warmup pass(es) followed by the measured pass without nested coroutine awaits
	# so GDScriptFunctionState allocations do not skew Performance.OBJECT_COUNT deltas.
	var autoload_names: Dictionary = get_autoload_names()

	for _w: int in range(warmup_passes):
		var warmup_process_frames: int = mini(process_frames, WARMUP_PROCESS_FRAMES)
		var warmup_physics_frames: int = mini(physics_frames, WARMUP_PHYSICS_FRAMES)
		var warmup_settle_frames: int = mini(settle_frames, WARMUP_SETTLE_FRAMES)

		var warmup_root_ids: Dictionary = {}
		if cleanup_root:
			for child: Node in tree.root.get_children():
				warmup_root_ids[child.get_instance_id()] = true

		var warmup_instance: Node = packed_scene.instantiate()
		if not warmup_instance:
			result["load_error"] = "Could not instantiate scene: %s" % scene_path
			if print_diagnostics:
				print("[ValidateLeaks] ERROR: %s" % result["load_error"])
			return result

		var warmup_prev_scene: Node = tree.current_scene
		var warmup_prev_paused: bool = tree.paused

		tree.root.add_child(warmup_instance)
		tree.current_scene = warmup_instance

		for _wp: int in range(warmup_process_frames):
			await tree.process_frame
		for _wph: int in range(warmup_physics_frames):
			await tree.physics_frame

		tree.paused = warmup_prev_paused
		if tree.current_scene == warmup_instance or not is_instance_valid(tree.current_scene):
			tree.current_scene = warmup_prev_scene

		var warmup_scene_threaded_paths: Array[String] = []
		if is_instance_valid(warmup_instance):
			warmup_scene_threaded_paths = _collect_threaded_load_paths([warmup_instance])
			if warmup_instance.get_parent() == tree.root:
				tree.root.remove_child(warmup_instance)
			if not warmup_instance.is_queued_for_deletion():
				warmup_instance.queue_free()

		warmup_instance = null

		for _ws: int in range(warmup_settle_frames):
			await tree.process_frame

		if not warmup_scene_threaded_paths.is_empty():
			await _drain_threaded_loads(tree, warmup_scene_threaded_paths)
			for _wd: int in range(warmup_settle_frames):
				await tree.process_frame

		if cleanup_root:
			var warmup_unexpected: Array[Node] = []
			for child: Node in tree.root.get_children():
				var cid: int = child.get_instance_id()
				if not warmup_root_ids.has(cid) and not autoload_names.has(str(child.name)):
					warmup_unexpected.append(child)
			if not warmup_unexpected.is_empty():
				var warmup_threaded_paths: Array[String] = _collect_threaded_load_paths(
					warmup_unexpected
				)
				for leaked_node: Node in warmup_unexpected:
					if is_instance_valid(leaked_node):
						if leaked_node.get_parent() == tree.root:
							tree.root.remove_child(leaked_node)
						leaked_node.queue_free()
				await _drain_threaded_loads(tree, warmup_threaded_paths)
				for _wc: int in range(settle_frames):
					await tree.process_frame

	var max_measured_attempts: int = 2 if confirm_transient else 1
	var deltas: Dictionary = {}
	var evaluation: Dictionary = {}
	var unexpected_nodes: Array[Node] = []
	var unexpected_descriptions: Array[Dictionary] = []

	for attempt: int in range(max_measured_attempts):
		if attempt > 0:
			for _retry_s: int in range(settle_frames):
				await tree.process_frame

		var baseline: Dictionary = capture_snapshot(tree)

		var instance: Node = packed_scene.instantiate()
		if not instance:
			result["load_error"] = "Could not instantiate scene: %s" % scene_path
			if print_diagnostics:
				print("[ValidateLeaks] ERROR: %s" % result["load_error"])
			return result

		var prev_current_scene: Node = tree.current_scene
		var prev_paused: bool = tree.paused

		tree.root.add_child(instance)
		tree.current_scene = instance

		for _p: int in range(process_frames):
			await tree.process_frame
		for _ph: int in range(physics_frames):
			await tree.physics_frame

		tree.paused = prev_paused
		if tree.current_scene == instance or not is_instance_valid(tree.current_scene):
			tree.current_scene = prev_current_scene

		var scene_threaded_paths: Array[String] = []
		if is_instance_valid(instance):
			scene_threaded_paths = _collect_threaded_load_paths([instance])
			if instance.get_parent() == tree.root:
				tree.root.remove_child(instance)
			if not instance.is_queued_for_deletion():
				instance.queue_free()

		instance = null

		for _s: int in range(settle_frames):
			await tree.process_frame

		if not scene_threaded_paths.is_empty():
			await _drain_threaded_loads(tree, scene_threaded_paths)
			for _ds: int in range(settle_frames):
				await tree.process_frame

		var post: Dictionary = capture_snapshot(tree)

		var baseline_root_ids: Dictionary = baseline["root_child_ids"] as Dictionary
		unexpected_nodes = []
		unexpected_descriptions = []

		for child: Node in tree.root.get_children():
			var cid: int = child.get_instance_id()
			if not baseline_root_ids.has(cid) and not autoload_names.has(str(child.name)):
				unexpected_nodes.append(child)
				unexpected_descriptions.append(describe_root_child(child))

		var raw_root_delta: int = int(post["root_child_count"]) - int(baseline["root_child_count"])
		var root_delta: int = maxi(raw_root_delta, unexpected_descriptions.size())
		var orphan_delta: int = int(post["orphan_nodes"]) - int(baseline["orphan_nodes"])
		var object_delta: int = int(post["objects"]) - int(baseline["objects"])
		var resource_delta: int = int(post["resources"]) - int(baseline["resources"])

		deltas = {
			"orphan_nodes": orphan_delta,
			"root_children": root_delta,
			"objects": object_delta,
			"resources": resource_delta,
		}
		evaluation = evaluate_deltas(
			scene_path,
			deltas,
			allowlist_scenes,
			use_allowlist,
		)

		if bool(evaluation["passed"]):
			break

		var failure_metrics: Array = evaluation.get("failure_metrics", [])
		var has_structural_leak: bool = (
			failure_metrics.has("orphan_nodes") or failure_metrics.has("root_children")
		)
		if has_structural_leak:
			break

		if cleanup_root and not unexpected_nodes.is_empty() and attempt + 1 < max_measured_attempts:
			var retry_threaded_paths: Array[String] = _collect_threaded_load_paths(unexpected_nodes)
			for leaked_node: Node in unexpected_nodes:
				if is_instance_valid(leaked_node):
					if leaked_node.get_parent() == tree.root:
						tree.root.remove_child(leaked_node)
					leaked_node.queue_free()
			await _drain_threaded_loads(tree, retry_threaded_paths)
			unexpected_nodes = []
			unexpected_descriptions = []

	result["deltas"] = deltas
	result["unexpected_root_children"] = unexpected_descriptions
	result["evaluation"] = evaluation
	result["passed"] = bool(evaluation["passed"])

	if print_diagnostics:
		_print_scene_diagnostics(scene_path, deltas, unexpected_descriptions, evaluation)

	if cleanup_root and not unexpected_nodes.is_empty():
		var post_threaded_paths: Array[String] = _collect_threaded_load_paths(unexpected_nodes)
		for leaked_node: Node in unexpected_nodes:
			if is_instance_valid(leaked_node):
				if leaked_node.get_parent() == tree.root:
					tree.root.remove_child(leaked_node)
				leaked_node.queue_free()
		await _drain_threaded_loads(tree, post_threaded_paths)
		for _c: int in range(settle_frames):
			await tree.process_frame

	return result


## Prints actionable leak diagnostics including orphan tree dump and unexpected root children.
static func _print_scene_diagnostics(
	scene_path: String,
	deltas: Dictionary,
	unexpected_root_children: Array[Dictionary],
	evaluation: Dictionary,
) -> void:
	var failure_metrics: Array = evaluation.get("failure_metrics", [])
	var allowed_metrics: Array = evaluation.get("allowed_metrics", [])
	var caps: Dictionary = evaluation.get("caps", {})

	if not failure_metrics.is_empty():
		var parts: Array[String] = []
		for key_var: Variant in failure_metrics:
			var key: String = str(key_var)
			var delta: int = int(deltas.get(key, 0))
			var cap: int = maxi(0, int(caps.get(key, 0))) if evaluation["is_allowlisted"] else 0
			parts.append("%s=+%d (allowed<=%d)" % [key, delta, cap])
		print("[ValidateLeaks] ERROR: Leak detected in %s: %s" % [scene_path, ", ".join(parts)])

		if not unexpected_root_children.is_empty():
			print("[ValidateLeaks] Unexpected root child(ren) left behind by %s:" % scene_path)
			for desc: Dictionary in unexpected_root_children:
				var script_info: String = ""
				var sp: String = str(desc.get("script", ""))
				if not sp.is_empty():
					script_info = " [script: %s]" % sp
				print(
					(
						"  - %s (%s)%s"
						% [str(desc.get("name", "")), str(desc.get("type", "")), script_info]
					)
				)

		if bool(evaluation.get("should_print_orphans", false)):
			print("[ValidateLeaks] Orphan node dump for %s:" % scene_path)
			Node.print_orphan_nodes()
	elif not allowed_metrics.is_empty():
		var allowed_parts: Array[String] = []
		for key_var: Variant in allowed_metrics:
			var key: String = str(key_var)
			var delta: int = int(deltas.get(key, 0))
			var cap: int = maxi(0, int(caps.get(key, 0)))
			allowed_parts.append("%s=+%d (cap=%d)" % [key, delta, cap])
		print("[ValidateLeaks] ALLOWED (baseline): %s: %s" % [scene_path, ", ".join(allowed_parts)])
	elif bool(evaluation.get("is_allowlisted", false)) and bool(evaluation.get("is_clean", false)):
		print(
			(
				"[ValidateLeaks] INFO: Allowlisted scene is now clean and can be removed: %s"
				% scene_path
			)
		)
