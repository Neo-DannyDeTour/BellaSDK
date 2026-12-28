## Unit and headless CLI tests for [LeakValidator] and [ValidateLeaks].
##
## Verifies mounted scene lifecycle execution (current_scene assignment, process/physics ticks,
## teardown and settle frames), metric delta detection (orphan nodes, unexpected root children,
## objects, resources), allowlist evaluation, CLI argument parsing, and headless exit codes.
class_name TestValidateLeaks
extends GutTest

## Temporary directory under user:// for synthetic leak fixture scenes and scripts.
const FIXTURE_DIR: String = "user://test_validate_leaks_fixtures"

## Path to the standalone headless leak validator script.
const VALIDATE_LEAKS_SCRIPT: String = "res://addons/ci_tools/validate_leaks.gd"

## Tracks synthetic leaked nodes created during in-process tests so they are freed cleanly.
var _leaked_nodes_to_cleanup: Array[Node] = []


## Ensures the temporary fixture directory exists before tests run.
func before_all() -> void:
	_ensure_dir(FIXTURE_DIR)


## Removes temporary fixture files after all tests complete.
func after_all() -> void:
	_remove_dir_recursive(FIXTURE_DIR)


## Frees any synthetic leaked nodes recorded during an in-process test.
func after_each() -> void:
	for node: Node in _leaked_nodes_to_cleanup:
		if is_instance_valid(node):
			if node.get_parent() != null:
				node.get_parent().remove_child(node)
			node.free()
	_leaked_nodes_to_cleanup.clear()


## Creates a directory under user:// if it does not exist.
func _ensure_dir(path: String) -> void:
	var abs_path: String = ProjectSettings.globalize_path(path)
	DirAccess.make_dir_recursive_absolute(abs_path)


## Recursively deletes a temporary fixture directory under user://.
func _remove_dir_recursive(path: String) -> void:
	var dir: DirAccess = DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while not entry.is_empty():
		var child_path: String = path.path_join(entry)
		if dir.current_is_dir():
			_remove_dir_recursive(child_path)
		else:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(child_path))
		entry = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


## Writes a text file under user:// and asserts it succeeded.
func _write_text_file(path: String, content: String) -> void:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	assert_not_null(file, "Failed to open fixture file for writing: %s" % path)
	if file != null:
		file.store_string(content)
		file.close()


## Creates a minimal .tscn fixture scene attached to [param script_path].
func _create_scene_fixture(
	scene_name: String,
	script_source: String,
	root_type: String = "Node",
) -> String:
	var script_path: String = FIXTURE_DIR.path_join("%s.gd" % scene_name)
	var scene_path: String = FIXTURE_DIR.path_join("%s.tscn" % scene_name)
	_write_text_file(script_path, script_source)
	var tscn_content: String = (
		"[gd_scene load_steps=2 format=3]\n\n"
		+ '[ext_resource type="Script" path="%s" id="1"]\n\n' % script_path
		+ '[node name="%s" type="%s"]\n' % [scene_name, root_type]
		+ 'script = ExtResource("1")\n'
	)
	_write_text_file(scene_path, tscn_content)
	return scene_path


## Executes validate_leaks.gd in a headless child Godot process and returns exit code and output.
func _run_validate_leaks_cli(extra_args: Array[String]) -> Dictionary:
	var args: PackedStringArray = PackedStringArray(
		[
			"--headless",
			"--path",
			ProjectSettings.globalize_path("res://"),
			"-s",
			VALIDATE_LEAKS_SCRIPT,
			"--",
		]
	)
	for arg: String in extra_args:
		args.append(arg)
	var output: Array = []
	var exit_code: int = OS.execute(OS.get_executable_path(), args, output, true)
	var combined_output: String = ""
	if not output.is_empty():
		combined_output = str(output[0])
	return {
		"exit_code": exit_code,
		"output": combined_output,
	}


## Verifies CLI argument parsing and path normalization for all supported flags.
func test_parse_cli_args() -> void:
	var args: PackedStringArray = PackedStringArray(
		[
			"--scene=triggers/killfield.tscn",
			"--dir=user://custom_dir",
			"--process-frames=4",
			"--physics-frames=3",
			"--settle-frames=6",
			"--warmup-passes=2",
			"--allowlist=user://my_allowlist.json",
			"--no-allowlist",
		]
	)
	var config: Dictionary = LeakValidator.parse_cli_args(args)
	var parse_errors: Array = config["parse_errors"]
	assert_eq(parse_errors.size(), 0, "Valid CLI args should produce no parse errors.")
	assert_eq(config["scene"], "res://triggers/killfield.tscn")
	assert_eq(config["dir"], "user://custom_dir")
	assert_eq(config["process_frames"], 4)
	assert_eq(config["physics_frames"], 3)
	assert_eq(config["settle_frames"], 6)
	assert_eq(config["warmup_passes"], 2)
	assert_eq(config["allowlist_path"], "user://my_allowlist.json")
	assert_false(bool(config["use_allowlist"]))


## Verifies negative or non-integer frame CLI values are rejected.
func test_parse_cli_args_rejects_invalid_numbers() -> void:
	var args: PackedStringArray = PackedStringArray(
		[
			"--process-frames=-1",
			"--physics-frames=abc",
		]
	)
	var config: Dictionary = LeakValidator.parse_cli_args(args)
	var parse_errors: Array = config["parse_errors"]
	assert_eq(parse_errors.size(), 2, "Invalid frame counts should record parse errors.")


## Verifies allowlist caps suppress known baseline deltas while catching regressions above cap.
func test_evaluate_deltas_and_allowlist() -> void:
	var allowlist: Dictionary = {
		"user://legacy.tscn":
		{
			"orphan_nodes": 0,
			"root_children": 0,
			"objects": 2,
			"resources": 1,
			"reason": "Tracked baseline",
		},
	}

	var clean_eval: Dictionary = (
		LeakValidator
		. evaluate_deltas(
			"user://clean.tscn",
			{"orphan_nodes": 0, "root_children": 0, "objects": 0, "resources": 0},
			allowlist,
			true,
		)
	)
	assert_true(bool(clean_eval["passed"]))
	assert_true(bool(clean_eval["is_clean"]))

	var within_cap: Dictionary = (
		LeakValidator
		. evaluate_deltas(
			"user://legacy.tscn",
			{"orphan_nodes": 0, "root_children": 0, "objects": 2, "resources": 1},
			allowlist,
			true,
		)
	)
	assert_true(bool(within_cap["passed"]), "Deltas within allowlist caps should pass.")
	assert_false(bool(within_cap["is_clean"]))
	assert_eq((within_cap["allowed_metrics"] as Array).size(), 2)

	var regression: Dictionary = (
		LeakValidator
		. evaluate_deltas(
			"user://legacy.tscn",
			{"orphan_nodes": 1, "root_children": 0, "objects": 3, "resources": 1},
			allowlist,
			true,
		)
	)
	assert_false(bool(regression["passed"]), "Deltas exceeding caps must fail.")
	assert_true((regression["failure_metrics"] as Array).has("orphan_nodes"))
	assert_true((regression["failure_metrics"] as Array).has("objects"))
	assert_true(bool(regression["should_print_orphans"]))

	var disabled_allowlist: Dictionary = (
		LeakValidator
		. evaluate_deltas(
			"user://legacy.tscn",
			{"orphan_nodes": 0, "root_children": 0, "objects": 2, "resources": 1},
			allowlist,
			false,
		)
	)
	assert_false(
		bool(disabled_allowlist["passed"]),
		"Disabling allowlist should fail previously allowlisted deltas.",
	)


## Verifies mounted lifecycle sets current_scene, runs process & physics ticks, and passes clean.
func test_clean_scene_receives_current_scene_and_ticks() -> void:
	var marker_path: String = FIXTURE_DIR.path_join("lifecycle_marker.txt")
	var script_src: String = (
		"extends Node\n\n"
		+ "var _saw_current_scene: bool = false\n"
		+ "var _process_ticks: int = 0\n"
		+ "var _physics_ticks: int = 0\n\n"
		+ "func _process(_delta: float) -> void:\n"
		+ "\tif get_tree().current_scene == self:\n"
		+ "\t\t_saw_current_scene = true\n"
		+ "\t_process_ticks += 1\n\n"
		+ "func _physics_process(_delta: float) -> void:\n"
		+ "\tif get_tree().current_scene == self:\n"
		+ "\t\t_saw_current_scene = true\n"
		+ "\t_physics_ticks += 1\n\n"
		+ "func _exit_tree() -> void:\n"
		+ '\tvar f: FileAccess = FileAccess.open("%s", FileAccess.WRITE)\n' % marker_path
		+ "\tif f != null:\n"
		+ '\t\tf.store_string("%s,%d,%d" % [str(_saw_current_scene), _process_ticks, '
		+ "_physics_ticks])\n"
		+ "\t\tf.close()\n"
	)
	var scene_path: String = _create_scene_fixture("CleanLifecycleScene", script_src)
	var config: Dictionary = LeakValidator.create_default_config()
	config["use_allowlist"] = false
	config["print_diagnostics"] = false
	config["process_frames"] = 2
	config["physics_frames"] = 2
	config["settle_frames"] = 3
	config["warmup_passes"] = 1

	var result: Dictionary = await LeakValidator.validate_scene(get_tree(), scene_path, config, {})
	assert_true(bool(result["passed"]), "Clean scene should pass leak validation.")
	var deltas: Dictionary = result["deltas"]
	assert_eq(int(deltas["orphan_nodes"]), 0)
	assert_eq(int(deltas["root_children"]), 0)
	assert_lte(int(deltas["objects"]), 0, "Clean scene must not leak objects.")
	assert_eq(int(deltas["resources"]), 0)

	var marker_file: FileAccess = FileAccess.open(marker_path, FileAccess.READ)
	assert_not_null(marker_file, "Lifecycle marker should be written on exit.")
	var marker_parts: PackedStringArray = marker_file.get_as_text().split(",")
	marker_file.close()
	assert_eq(marker_parts.size(), 3)
	assert_eq(marker_parts[0], "true", "Scene must observe get_tree().current_scene == self.")
	assert_gt(marker_parts[1].to_int(), 0, "Scene must receive mounted _process ticks.")
	assert_gt(marker_parts[2].to_int(), 0, "Scene must receive mounted _physics_process ticks.")


## Verifies in-process LeakValidator catches an injected root-child leak and records name & type.
func test_in_process_detects_root_child_leak() -> void:
	var script_src: String = (
		"extends Node\n\n"
		+ "func _ready() -> void:\n"
		+ "\tvar leaked: Node3D = Node3D.new()\n"
		+ '\tleaked.name = "LeakedRootProbe"\n'
		+ "\tget_tree().root.add_child.call_deferred(leaked)\n"
	)
	var scene_path: String = _create_scene_fixture("RootChildLeakInProc", script_src)
	var config: Dictionary = LeakValidator.create_default_config()
	config["use_allowlist"] = false
	config["print_diagnostics"] = false
	config["warmup_passes"] = 0
	config["process_frames"] = 2
	config["physics_frames"] = 1
	config["settle_frames"] = 3
	config["cleanup_unexpected_root_children"] = true

	var result: Dictionary = await LeakValidator.validate_scene(get_tree(), scene_path, config, {})
	assert_false(bool(result["passed"]), "Root child leak must fail validation.")
	var deltas: Dictionary = result["deltas"]
	assert_gt(int(deltas["root_children"]), 0, "root_children delta must be positive.")
	var unexpected: Array = result["unexpected_root_children"]
	assert_eq(unexpected.size(), 1, "Should report exactly one unexpected root child.")
	var desc: Dictionary = unexpected[0]
	assert_true(
		str(desc["name"]).begins_with("LeakedRootProbe"),
		"Reported root child name should match leaked node.",
	)
	assert_eq(str(desc["type"]), "Node3D", "Reported root child type should match Node3D.")


## Verifies headless CLI exits 0 on a clean scene with --scene filter.
func test_cli_clean_scene_passes() -> void:
	var script_src: String = (
		"extends Node\n\n"
		+ "func _process(_delta: float) -> void:\n"
		+ "\tvar _cs: Node = get_tree().current_scene\n"
	)
	var scene_path: String = _create_scene_fixture("CliCleanScene", script_src)
	var cli: Dictionary = _run_validate_leaks_cli(
		[
			"--scene=%s" % scene_path,
			"--no-allowlist",
			"--settle-frames=3",
		]
	)
	assert_eq(
		int(cli["exit_code"]),
		0,
		"Clean scene CLI run should exit 0. Output:\n%s" % str(cli["output"]),
	)


## Verifies headless CLI exits 1 on injected orphan node leak and prints orphan dump.
func test_cli_detects_orphan_node_leak() -> void:
	var script_src: String = (
		"extends Node\n\n"
		+ "var _leaked: Node = null\n\n"
		+ "func _ready() -> void:\n"
		+ "\t_leaked = Node.new()\n"
		+ '\t_leaked.name = "SyntheticOrphanNode"\n'
	)
	var scene_path: String = _create_scene_fixture("CliOrphanLeakScene", script_src)
	var cli: Dictionary = _run_validate_leaks_cli(
		[
			"--scene=%s" % scene_path,
			"--no-allowlist",
			"--warmup-passes=0",
			"--settle-frames=3",
		]
	)
	var out: String = str(cli["output"])
	assert_eq(int(cli["exit_code"]), 1, "Orphan leak CLI run must exit 1. Output:\n%s" % out)
	assert_true(
		out.contains("orphan_nodes=+1"),
		"Output should report positive orphan_nodes delta. Output:\n%s" % out,
	)
	assert_true(
		out.contains("Orphan node dump") and out.contains("SyntheticOrphanNode"),
		"Output should invoke Node.print_orphan_nodes() showing SyntheticOrphanNode.\n%s" % out,
	)


## Verifies headless CLI exits 1 on injected root-child leak and prints child name & type.
func test_cli_detects_root_child_leak() -> void:
	var script_src: String = (
		"extends Node\n\n"
		+ "var _spawned: bool = false\n\n"
		+ "func _process(_delta: float) -> void:\n"
		+ "\tif _spawned or get_tree().current_scene != self:\n"
		+ "\t\treturn\n"
		+ "\t_spawned = true\n"
		+ "\tvar leaked: Node3D = Node3D.new()\n"
		+ '\tleaked.name = "LeakedRootBeacon"\n'
		+ "\tget_tree().root.add_child.call_deferred(leaked)\n"
	)
	var scene_path: String = _create_scene_fixture("CliRootChildLeakScene", script_src)
	var cli: Dictionary = _run_validate_leaks_cli(
		[
			"--scene=%s" % scene_path,
			"--no-allowlist",
			"--warmup-passes=0",
			"--settle-frames=3",
		]
	)
	var out: String = str(cli["output"])
	assert_eq(int(cli["exit_code"]), 1, "Root-child leak CLI run must exit 1. Output:\n%s" % out)
	assert_true(
		out.contains("root_children=+1"),
		"Output should report positive root_children delta. Output:\n%s" % out,
	)
	assert_true(
		out.contains("LeakedRootBeacon (Node3D)"),
		"Output should print leaked root child name and type. Output:\n%s" % out,
	)


## Verifies headless CLI exits 1 on injected resource leak and respects allowlist override.
func test_cli_detects_resource_leak_and_respects_allowlist() -> void:
	var script_src: String = (
		"extends Node\n\n"
		+ "static var _retained_resources: Array[Resource] = []\n\n"
		+ "func _process(_delta: float) -> void:\n"
		+ "\tif get_tree().current_scene == self:\n"
		+ "\t\tvar res: Resource = Resource.new()\n"
		+ (
			'\t\tres.take_over_path("%s/leaked_res_%%d.tres" %% _retained_resources.size())\n'
			% FIXTURE_DIR
		)
		+ "\t\t_retained_resources.append(res)\n"
		+ "\t\tset_process(false)\n"
	)
	var scene_path: String = _create_scene_fixture("CliResourceLeakScene", script_src)
	var cli_fail: Dictionary = _run_validate_leaks_cli(
		[
			"--scene=%s" % scene_path,
			"--no-allowlist",
			"--warmup-passes=1",
			"--settle-frames=3",
		]
	)
	var out_fail: String = str(cli_fail["output"])
	assert_eq(
		int(cli_fail["exit_code"]),
		1,
		"Resource leak CLI run must exit 1. Output:\n%s" % out_fail,
	)
	assert_true(
		out_fail.contains("resources=+1"),
		"Output should report positive resources delta. Output:\n%s" % out_fail,
	)

	# Verify a custom allowlist capping objects=1 and resources=1 allows this baseline leak.
	var allowlist_path: String = FIXTURE_DIR.path_join("temp_allowlist.json")
	var allowlist_json: String = (
		'{"schema_version": 1, "scenes": {"%s": ' % scene_path
		+ '{"objects": 1, "resources": 1, "reason": "Test baseline"}}}'
	)
	_write_text_file(allowlist_path, allowlist_json)

	var cli_allowed: Dictionary = _run_validate_leaks_cli(
		[
			"--scene=%s" % scene_path,
			"--allowlist=%s" % allowlist_path,
			"--warmup-passes=1",
			"--settle-frames=3",
		]
	)
	var out_allowed: String = str(cli_allowed["output"])
	assert_eq(
		int(cli_allowed["exit_code"]),
		0,
		"Allowlisted resource leak within cap should exit 0. Output:\n%s" % out_allowed,
	)
	assert_true(
		out_allowed.contains("ALLOWED (baseline)"),
		"Output should log ALLOWED (baseline) for allowlisted scene. Output:\n%s" % out_allowed,
	)


## Verifies headless CLI --dir filter discovers and validates a clean fixture subdirectory.
func test_cli_dir_filter_scans_target_directory() -> void:
	var sub_dir: String = FIXTURE_DIR.path_join("clean_subdir")
	_ensure_dir(sub_dir)
	var script_path: String = sub_dir.path_join("SubClean.gd")
	var scene_path: String = sub_dir.path_join("SubClean.tscn")
	_write_text_file(script_path, "extends Node\n")
	var tscn_content: String = (
		"[gd_scene load_steps=2 format=3]\n\n"
		+ '[ext_resource type="Script" path="%s" id="1"]\n\n' % script_path
		+ '[node name="SubClean" type="Node"]\n'
		+ 'script = ExtResource("1")\n'
	)
	_write_text_file(scene_path, tscn_content)

	var cli: Dictionary = _run_validate_leaks_cli(
		[
			"--dir=%s" % sub_dir,
			"--no-allowlist",
			"--settle-frames=2",
		]
	)
	var out: String = str(cli["output"])
	assert_eq(int(cli["exit_code"]), 0, "Clean --dir CLI run should exit 0. Output:\n%s" % out)
	assert_true(
		out.contains("Testing 1 scene(s)") and out.contains("SubClean.tscn"),
		"Output should discover only the target subdirectory scene. Output:\n%s" % out,
	)


## Verifies unexpected root children spawned during warmup are cleaned before the measured pass.
func test_warmup_pass_cleans_up_unexpected_root_children() -> void:
	var script_src: String = (
		"extends Node\n\n"
		+ "func _ready() -> void:\n"
		+ "\tvar leaked: Node = Node.new()\n"
		+ '\tleaked.name = "WarmupRootLeaker"\n'
		+ "\tget_tree().root.add_child.call_deferred(leaked)\n"
	)
	var scene_path: String = _create_scene_fixture("WarmupRootLeakScene", script_src)
	var config: Dictionary = LeakValidator.create_default_config()
	config["use_allowlist"] = false
	config["print_diagnostics"] = false
	config["warmup_passes"] = 1
	config["process_frames"] = 2
	config["physics_frames"] = 1
	config["settle_frames"] = 3
	config["cleanup_unexpected_root_children"] = true

	var result: Dictionary = await LeakValidator.validate_scene(get_tree(), scene_path, config, {})
	var deltas: Dictionary = result["deltas"] as Dictionary
	var unexpected: Array = result["unexpected_root_children"] as Array

	assert_false(bool(result["passed"]), "Measured pass should still fail on root_children leak.")
	assert_eq(
		int(deltas["root_children"]),
		1,
		"Warmup root child must be cleaned before baseline so measured pass reports +1.",
	)
	assert_eq(unexpected.size(), 1, "Exactly one unexpected root child should be reported.")
	assert_null(
		get_tree().root.get_node_or_null("WarmupRootLeaker"),
		"Both warmup and measured root children should be cleaned up after validation.",
	)


## Verifies a one-time async/lazy resource allocation passes on confirmation re-measure.
func test_confirmation_pass_filters_one_time_resource_cache_allocation() -> void:
	var script_src: String = (
		"extends Node\n\n"
		+ "static var _cached_once: Resource = null\n\n"
		+ "func _ready() -> void:\n"
		+ "\tif _cached_once == null:\n"
		+ "\t\t_cached_once = Resource.new()\n"
	)
	var scene_path: String = _create_scene_fixture("OneTimeCacheScene", script_src)
	var config: Dictionary = LeakValidator.create_default_config()
	config["use_allowlist"] = false
	config["print_diagnostics"] = false
	config["warmup_passes"] = 0
	config["process_frames"] = 1
	config["physics_frames"] = 1
	config["settle_frames"] = 2
	config["confirm_transient_failures"] = true

	var result: Dictionary = await LeakValidator.validate_scene(get_tree(), scene_path, config, {})
	var deltas: Dictionary = result["deltas"] as Dictionary
	assert_true(
		bool(result["passed"]),
		"One-time lazy resource allocation should pass on confirmation re-measure.",
	)
	assert_eq(int(deltas["resources"]), 0)
	assert_eq(int(deltas["objects"]), 0)


## Verifies allowlisted root children from attempt 0 are cleaned up before retry attempt 1.
func test_retry_pass_cleans_up_allowlisted_root_children() -> void:
	var script_src: String = (
		"extends Node\n\n"
		+ "static var _attempt: int = 0\n"
		+ "static var _cached_once: Resource = null\n\n"
		+ "func _ready() -> void:\n"
		+ "\t_attempt += 1\n"
		+ "\tvar leaked: Node = Node.new()\n"
		+ '\tleaked.name = "RetryRootLeaker_%d" % _attempt\n'
		+ "\tget_tree().root.add_child.call_deferred(leaked)\n"
		+ "\tif _cached_once == null:\n"
		+ "\t\t_cached_once = Resource.new()\n"
	)
	var scene_path: String = _create_scene_fixture("RetryRootCleanupScene", script_src)
	var allowlist_scenes: Dictionary = {
		scene_path:
		{
			"root_children": 1,
			"objects": 1,
			"reason": "Test allowlisted root child with transient retry",
		},
	}
	var config: Dictionary = LeakValidator.create_default_config()
	config["use_allowlist"] = true
	config["print_diagnostics"] = false
	config["warmup_passes"] = 0
	config["process_frames"] = 1
	config["physics_frames"] = 1
	config["settle_frames"] = 2
	config["cleanup_unexpected_root_children"] = true
	config["confirm_transient_failures"] = true

	var result: Dictionary = await (
		LeakValidator
		. validate_scene(
			get_tree(),
			scene_path,
			config,
			allowlist_scenes,
		)
	)
	var deltas: Dictionary = result["deltas"] as Dictionary
	assert_true(bool(result["passed"]), "Retry pass should pass after one-time resource clears.")
	assert_eq(
		int(deltas["root_children"]),
		1,
		"Attempt 0 root child must be cleaned before retry baseline so attempt 1 reports +1.",
	)
	assert_null(
		get_tree().root.get_node_or_null("RetryRootLeaker_1"),
		"Attempt 0 root child must not remain on root after retry.",
	)
	assert_null(
		get_tree().root.get_node_or_null("RetryRootLeaker_2"),
		"Attempt 1 root child must be cleaned up after validation.",
	)


## Verifies _collect_threaded_load_paths traverses nested threaded loaders and LoadingScreen nodes.
func test_collect_threaded_load_paths_discovers_nested_loaders() -> void:
	var root_holder: Node3D = Node3D.new()

	var nested_script_path: String = FIXTURE_DIR.path_join("NestedThreadedLoader.gd")
	_write_text_file(
		nested_script_path,
		(
			"extends Node\n\n"
			+ "var _in_flight_loads: Dictionary = {}\n"
			+ "var _pending_drain_paths: Array[String] = []\n"
		),
	)
	var nested_script: Script = ResourceLoader.load(nested_script_path) as Script
	assert_not_null(nested_script, "Synthetic nested loader script should load.")
	if nested_script == null:
		root_holder.free()
		return

	var nested_loader: Node = Node.new()
	nested_loader.set_script(nested_script)
	var in_flight: Dictionary = nested_loader.get(&"_in_flight_loads") as Dictionary
	in_flight[Vector2i(0, 0)] = "res://levels/fallback_blockout.tscn"
	var pending: Array[String] = nested_loader.get(&"_pending_drain_paths") as Array[String]
	pending.append("res://levels/sdk_starter.tscn")
	root_holder.add_child(nested_loader)

	var fake_loader: LoadingScreen = LoadingScreen.new()
	fake_loader.level_scene_path = "res://ui/main_menu.tscn"
	fake_loader._selected_frames_path = "res://ui/bella_wrench_frames.tres"
	root_holder.add_child(fake_loader)

	var collected: Array[String] = LeakValidator._collect_threaded_load_paths([root_holder])
	root_holder.free()

	assert_true(
		collected.has("res://levels/fallback_blockout.tscn"),
		"Must collect nested _in_flight_loads dictionary values recursively.",
	)
	assert_true(
		collected.has("res://levels/sdk_starter.tscn"),
		"Must collect nested _pending_drain_paths recursively.",
	)
	assert_true(
		collected.has("res://ui/main_menu.tscn"),
		"Must collect LoadingScreen.level_scene_path recursively.",
	)
	assert_true(
		collected.has("res://ui/bella_wrench_frames.tres"),
		"Must collect LoadingScreen._selected_frames_path recursively.",
	)


## Verifies validate_scene drains mounted scene threaded loads before taking the post snapshot.
func test_validate_scene_drains_threaded_loads_before_snapshot() -> void:
	var target_scene: String = _create_scene_fixture("ThreadedDrainTarget", "extends Node\n")
	var script_src: String = (
		"extends Node\n\n"
		+ "var _in_flight_loads: Dictionary = {}\n\n"
		+ "func _ready() -> void:\n"
		+ (
			'\tvar err: Error = ResourceLoader.load_threaded_request("%s", "PackedScene")\n'
			% target_scene
		)
		+ "\tif err == OK:\n"
		+ '\t\t_in_flight_loads[Vector2i.ZERO] = "%s"\n' % target_scene
	)
	var scene_path: String = _create_scene_fixture("ThreadedChunkDrainScene", script_src)
	var config: Dictionary = LeakValidator.create_default_config()
	config["use_allowlist"] = false
	config["print_diagnostics"] = false
	config["warmup_passes"] = 1
	config["process_frames"] = 1
	config["physics_frames"] = 1
	config["settle_frames"] = 3

	var result: Dictionary = await LeakValidator.validate_scene(get_tree(), scene_path, config, {})
	assert_true(
		bool(result["passed"]),
		"Scene with in-flight threaded load should pass after pre-snapshot draining.",
	)
	var post_status: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(
		target_scene
	)
	assert_ne(
		post_status,
		ResourceLoader.THREAD_LOAD_IN_PROGRESS,
		"Threaded load must be drained before validate_scene returns.",
	)
