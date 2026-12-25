## Autonomous headless CPU simulation benchmarking harness for Godot 4.
## Executes a deterministic stress test scene for a set frame count, samples
## per-frame monotonic CPU process time, physics step time, frame delta,
## informational 1 Hz engine monitors, static memory drift, and orphan node
## counts, and exits non-zero upon missing scenes or regressions.
class_name BenchmarkRunner
extends Node

## Emitted when the benchmark completes all frames, passing the evaluated metrics dictionary.
signal benchmark_completed(metrics: Dictionary)

## Default stress scene path executed when no --scene override is provided.
const DEFAULT_STRESS_SCENE_PATH: String = "res://tools/stress_test.tscn"

## CLI flag prefix allowing callers to override the stress scene path.
const SCENE_CLI_PREFIX: String = "--scene="

## Target frame time budget for locked 60 FPS (16.67 milliseconds).
const TARGET_FRAME_TIME_MS: float = 16.67

## Total number of frames to sample during the benchmark.
const TOTAL_FRAMES_TO_RUN: int = 1200

## Number of initial warm-up frames to discard before recording metrics.
const WARMUP_FRAMES: int = 120

## Process/physics priority executing strictly before default-priority (0) nodes.
const PRE_PASS_PRIORITY: int = -1000000

## Process/physics priority executing strictly after default-priority (0) nodes.
const POST_PASS_PRIORITY: int = 1000000

## Interval between informational 1 Hz engine monitor samples in microseconds.
const ENGINE_MONITOR_INTERVAL_USEC: int = 1000000

## Maximum allowable 95th percentile frame delta in milliseconds.
const MAX_ALLOWED_P95_FRAME_MS: float = 18.5

## Maximum allowable 99th percentile (1% low) frame delta in milliseconds.
const MAX_ALLOWED_P99_FRAME_MS: float = 22.0

## Maximum allowable 95th percentile CPU process time in milliseconds.
const MAX_ALLOWED_P95_PROCESS_MS: float = 12.0

## Maximum allowable 99th percentile CPU process time in milliseconds.
const MAX_ALLOWED_P99_PROCESS_MS: float = 16.67

## Maximum allowable 95th percentile Jolt Physics step time in milliseconds.
const MAX_ALLOWED_P95_PHYSICS_MS: float = 12.0

## Maximum allowable 99th percentile Jolt Physics step time in milliseconds.
const MAX_ALLOWED_P99_PHYSICS_MS: float = 16.67

## Per-frame spike threshold in milliseconds for frame delta samples.
const FRAME_SPIKE_THRESHOLD_MS: float = 20.0

## Per-frame spike threshold in milliseconds for CPU process samples.
const PROCESS_SPIKE_THRESHOLD_MS: float = 20.0

## Per-step spike threshold in milliseconds for physics step samples.
const PHYSICS_SPIKE_THRESHOLD_MS: float = 20.0

## Maximum allowable total spike count above threshold across a benchmark run.
const MAX_ALLOWED_SPIKE_COUNT: int = 12

## Maximum allowable consecutive spike streak above threshold before failing.
const MAX_ALLOWED_CONSECUTIVE_SPIKES: int = 3

## Failure category written to benchmark_report.json when all checks pass.
const FAILURE_CATEGORY_NONE: String = "none"

## Failure category written when startup or stress scene validation fails.
const FAILURE_CATEGORY_STARTUP: String = "startup"

## Failure category written when any orphan node is detected.
const FAILURE_CATEGORY_ORPHAN_NODES: String = "orphan_nodes"

## Failure category written when only timing/percentile/spike budgets fail.
const FAILURE_CATEGORY_TIMING_BUDGET: String = "timing_budget"

## When true, _ready() automatically loads the stress scene and starts sampling.
var auto_start: bool = true

## Total recorded monotonic frame deltas in milliseconds.
var _frame_times_ms: Array[float] = []

## Total recorded monotonic CPU process durations in milliseconds.
var _process_times_ms: Array[float] = []

## Total recorded monotonic physics step durations in milliseconds.
var _physics_times_ms: Array[float] = []

## Informational 1 Hz Performance.TIME_PROCESS monitor samples in milliseconds.
var _engine_monitor_process_ms: Array[float] = []

## Informational 1 Hz Performance.TIME_PHYSICS_PROCESS monitor samples in milliseconds.
var _engine_monitor_physics_ms: Array[float] = []

## Current frame index since execution started.
var _current_frame: int = 0

## True while post-warmup monotonic sampling is active.
var _is_sampling: bool = false

## Monotonic microsecond timestamp of the previous post-process completion.
var _last_frame_tick_usec: int = 0

## Monotonic microsecond timestamp captured by the pre-process sentinel.
var _process_start_usec: int = 0

## True when a pre-process timestamp has been captured for the current frame.
var _process_pass_active: bool = false

## Monotonic microsecond timestamp captured by the pre-physics sentinel.
var _physics_start_usec: int = 0

## True when a pre-physics timestamp has been captured for the current step.
var _physics_pass_active: bool = false

## Monotonic microsecond timestamp of the most recent 1 Hz engine monitor poll.
var _last_engine_monitor_sample_usec: int = 0

## Initial static memory usage in bytes captured after the warm-up period.
var _initial_static_memory: int = 0

## Holds the path to the stress-test scene to instantiate.
var _stress_scene_path: String = DEFAULT_STRESS_SCENE_PATH

## Active instance of the stress test scene.
var _stress_scene_instance: Node = null

## Pre-pass sentinel node running before the stress scene each frame/tick.
var _pre_sentinel: _TimingSentinel = null

## Post-pass sentinel node running after the stress scene each frame/tick.
var _post_sentinel: _TimingSentinel = null


## Lightweight priority sentinel node bracketing process and physics passes.
class _TimingSentinel:
	extends Node

	var _on_process_cb: Callable = Callable()
	var _on_physics_cb: Callable = Callable()

	func _init(
		priority: int,
		on_process_cb: Callable,
		on_physics_cb: Callable,
	) -> void:
		process_priority = priority
		process_physics_priority = priority
		_on_process_cb = on_process_cb
		_on_physics_cb = on_physics_cb

	func _process(_delta: float) -> void:
		if _on_process_cb.is_valid():
			_on_process_cb.call()

	func _physics_process(_delta: float) -> void:
		if _on_physics_cb.is_valid():
			_on_physics_cb.call()


## Initializes the runner, resolves CLI overrides, and fails fast if the scene is invalid.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)

	if not auto_start:
		return

	print("[Benchmark] Initializing headless CPU simulation benchmark...")

	var cli_override: Dictionary = _resolve_scene_override()
	if not bool(cli_override.get("valid", true)):
		_fail_startup(str(cli_override.get("error", "Invalid --scene CLI argument.")))
		return

	_stress_scene_path = str(cli_override.get("path", DEFAULT_STRESS_SCENE_PATH))

	if not ResourceLoader.exists(_stress_scene_path):
		_fail_startup("Stress scene does not exist: %s" % _stress_scene_path)
		return

	var loaded_resource: Resource = ResourceLoader.load(_stress_scene_path)
	if not (loaded_resource is PackedScene):
		_fail_startup("Failed to load stress scene as PackedScene: %s" % _stress_scene_path)
		return

	var packed_scene: PackedScene = loaded_resource as PackedScene
	_stress_scene_instance = packed_scene.instantiate()
	if not is_instance_valid(_stress_scene_instance):
		_fail_startup("Failed to instantiate stress scene: %s" % _stress_scene_path)
		return

	_setup_timing_sentinels(_stress_scene_instance)

	if not _has_active_child_nodes(_stress_scene_instance):
		_disable_timing_sentinels()
		_stress_scene_instance.free()
		_stress_scene_instance = null
		_fail_startup(
			"Instantiated stress scene has no active child nodes: %s" % _stress_scene_path
		)
		return

	_last_frame_tick_usec = Time.get_ticks_usec()

	print(
		"[Benchmark] Loaded stress scene: ",
		_stress_scene_path,
		" (children: ",
		_stress_scene_instance.get_child_count(),
		")"
	)


## Mounts pre-pass and post-pass priority sentinel nodes around the target scene.
func _setup_timing_sentinels(scene_root: Node) -> void:
	_pre_sentinel = _TimingSentinel.new(PRE_PASS_PRIORITY, _on_pre_process, _on_pre_physics_process)
	_pre_sentinel.name = "BenchmarkPrePassSentinel"
	add_child(_pre_sentinel)

	if is_instance_valid(scene_root) and scene_root.get_parent() == null:
		add_child(scene_root)

	_post_sentinel = _TimingSentinel.new(
		POST_PASS_PRIORITY, _on_post_process, _on_post_physics_process
	)
	_post_sentinel.name = "BenchmarkPostPassSentinel"
	add_child(_post_sentinel)


## Stops both timing sentinel nodes from processing further frames or physics ticks.
func _disable_timing_sentinels() -> void:
	if is_instance_valid(_pre_sentinel):
		_pre_sentinel.set_process(false)
		_pre_sentinel.set_physics_process(false)
	if is_instance_valid(_post_sentinel):
		_post_sentinel.set_process(false)
		_post_sentinel.set_physics_process(false)


## Captures the monotonic start timestamp before default-priority _process() runs.
func _on_pre_process() -> void:
	_process_start_usec = Time.get_ticks_usec()
	_process_pass_active = true


## Records per-frame monotonic process duration and frame delta after _process() runs.
func _on_post_process() -> void:
	var now_usec: int = Time.get_ticks_usec()
	var process_time_ms: float = 0.0
	if _process_pass_active:
		process_time_ms = float(maxi(now_usec - _process_start_usec, 0)) / 1000.0
		_process_pass_active = false

	_current_frame += 1

	if _current_frame <= WARMUP_FRAMES:
		_last_frame_tick_usec = now_usec
		if _current_frame == WARMUP_FRAMES:
			_initial_static_memory = roundi(Performance.get_monitor(Performance.MEMORY_STATIC))
			_is_sampling = true
			_last_engine_monitor_sample_usec = 0
		return

	var frame_time_ms: float = float(maxi(now_usec - _last_frame_tick_usec, 0)) / 1000.0
	_last_frame_tick_usec = now_usec

	_frame_times_ms.append(frame_time_ms)
	_process_times_ms.append(process_time_ms)
	_record_engine_monitors_if_due(now_usec)

	if _current_frame >= (WARMUP_FRAMES + TOTAL_FRAMES_TO_RUN):
		_is_sampling = false
		_disable_timing_sentinels()
		_finish_benchmark()


## Captures the monotonic start timestamp before default-priority _physics_process() runs.
func _on_pre_physics_process() -> void:
	_physics_start_usec = Time.get_ticks_usec()
	_physics_pass_active = true


## Records per-step monotonic physics duration after _physics_process() completes.
func _on_post_physics_process() -> void:
	if not _physics_pass_active:
		return
	var end_usec: int = Time.get_ticks_usec()
	_physics_pass_active = false
	if not _is_sampling:
		return
	var physics_time_ms: float = float(maxi(end_usec - _physics_start_usec, 0)) / 1000.0
	_physics_times_ms.append(physics_time_ms)


## Polls 1 Hz Godot engine monitors at most once per second for informational telemetry.
func _record_engine_monitors_if_due(now_usec: int) -> void:
	if (
		_last_engine_monitor_sample_usec == 0
		or (now_usec - _last_engine_monitor_sample_usec) >= ENGINE_MONITOR_INTERVAL_USEC
	):
		_last_engine_monitor_sample_usec = now_usec
		_engine_monitor_process_ms.append(
			Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
		)
		_engine_monitor_physics_ms.append(
			Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
		)


## Resolves optional --scene=<res://path> override from CLI arguments.
func _resolve_scene_override() -> Dictionary:
	var all_args: PackedStringArray = OS.get_cmdline_user_args()
	all_args.append_array(OS.get_cmdline_args())
	return _parse_scene_override_args(all_args)


## Parses --scene=<res://path> from an explicit argument array.
func _parse_scene_override_args(args: PackedStringArray) -> Dictionary:
	for arg: String in args:
		if arg.begins_with(SCENE_CLI_PREFIX):
			var override_path: String = arg.substr(SCENE_CLI_PREFIX.length()).strip_edges()
			if override_path.is_empty():
				return {
					"valid": false,
					"path": DEFAULT_STRESS_SCENE_PATH,
					"error": "Empty --scene= CLI argument provided."
				}
			return {"valid": true, "path": override_path, "error": ""}

	return {"valid": true, "path": DEFAULT_STRESS_SCENE_PATH, "error": ""}


## Verifies that the instantiated stress scene contains at least one active child node.
func _has_active_child_nodes(scene_root: Node) -> bool:
	if not is_instance_valid(scene_root):
		return false
	for child: Node in scene_root.get_children():
		if (
			is_instance_valid(child)
			and child.is_inside_tree()
			and not child.is_queued_for_deletion()
		):
			return true
	return false


## Logs a startup failure, writes a failed JSON report, and exits immediately with code 1.
func _fail_startup(reason: String) -> void:
	set_process(false)
	set_physics_process(false)
	_disable_timing_sentinels()
	printerr("[FAIL] ", reason)

	var failure_report: Dictionary = {
		"status": "failed",
		"failure_category": FAILURE_CATEGORY_STARTUP,
		"scene_path": _stress_scene_path,
		"failure_reasons": [reason],
		"samples_evaluated": 0,
		"orphan_nodes": roundi(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	}
	_export_report_to_disk(failure_report)
	benchmark_completed.emit(failure_report)
	print("[Benchmark] Headless CPU simulation gate FAILED during startup.")
	get_tree().quit(1)


## Evaluates collected metrics, writes the JSON artifact, and terminates the engine.
func _finish_benchmark() -> void:
	print("[Benchmark] Finished recording frames. Evaluating results...")
	if is_instance_valid(_stress_scene_instance):
		_stress_scene_instance.free()
		_stress_scene_instance = null

	var metrics: Dictionary = _calculate_metrics()
	var failure_reasons: Array[String] = _evaluate_thresholds(metrics)
	metrics["status"] = "failed" if not failure_reasons.is_empty() else "passed"
	metrics["failure_category"] = _classify_failure(metrics, failure_reasons)
	metrics["scene_path"] = _stress_scene_path
	metrics["failure_reasons"] = failure_reasons

	_export_report_to_disk(metrics)
	benchmark_completed.emit(metrics)

	if not failure_reasons.is_empty():
		for reason: String in failure_reasons:
			printerr("[FAIL] ", reason)
		var raw_orphans: Variant = metrics.get("orphan_nodes", 0)
		var orphan_val: int = raw_orphans if raw_orphans is int else 0
		if orphan_val > 0:
			Node.print_orphan_nodes()
		print("[Benchmark] Headless CPU simulation gate FAILED.")
		get_tree().quit(1)
	else:
		print("[Benchmark] Headless CPU simulation gate PASSED. Budgets maintained.")
		get_tree().quit(0)


## Classifies benchmark failure reasons so CI only retries timing budget failures.
func _classify_failure(metrics: Dictionary, failure_reasons: Array[String]) -> String:
	if failure_reasons.is_empty():
		return FAILURE_CATEGORY_NONE
	var orphan_val: int = _get_int_metric(metrics, "orphan_nodes")
	if orphan_val > 0:
		return FAILURE_CATEGORY_ORPHAN_NODES
	var samples_val: int = _get_int_metric(metrics, "samples_evaluated")
	if samples_val <= 0:
		return FAILURE_CATEGORY_STARTUP
	return FAILURE_CATEGORY_TIMING_BUDGET


## Checks recorded metrics against outlier-tolerant percentile, spike, and orphan budgets.
func _evaluate_thresholds(metrics: Dictionary) -> Array[String]:
	var reasons: Array[String] = []

	_check_percentile_budget(
		reasons, metrics, "p95_ms", MAX_ALLOWED_P95_FRAME_MS, "95th Percentile frame delta"
	)
	_check_percentile_budget(
		reasons, metrics, "p99_ms", MAX_ALLOWED_P99_FRAME_MS, "99th Percentile frame delta"
	)
	_check_spike_budgets(
		reasons,
		metrics,
		"frame_spike_count",
		"frame_max_consecutive_spikes",
		FRAME_SPIKE_THRESHOLD_MS,
		"Frame delta"
	)

	_check_percentile_budget(
		reasons,
		metrics,
		"p95_process_ms",
		MAX_ALLOWED_P95_PROCESS_MS,
		"95th Percentile CPU process time"
	)
	_check_percentile_budget(
		reasons,
		metrics,
		"p99_process_ms",
		MAX_ALLOWED_P99_PROCESS_MS,
		"99th Percentile CPU process time"
	)
	_check_spike_budgets(
		reasons,
		metrics,
		"process_spike_count",
		"process_max_consecutive_spikes",
		PROCESS_SPIKE_THRESHOLD_MS,
		"CPU process time"
	)

	_check_percentile_budget(
		reasons,
		metrics,
		"p95_physics_ms",
		MAX_ALLOWED_P95_PHYSICS_MS,
		"95th Percentile physics step time"
	)
	_check_percentile_budget(
		reasons,
		metrics,
		"p99_physics_ms",
		MAX_ALLOWED_P99_PHYSICS_MS,
		"99th Percentile physics step time"
	)
	_check_spike_budgets(
		reasons,
		metrics,
		"physics_spike_count",
		"physics_max_consecutive_spikes",
		PHYSICS_SPIKE_THRESHOLD_MS,
		"Physics step time"
	)

	var orphan_val: int = _get_int_metric(metrics, "orphan_nodes")
	if orphan_val > 0:
		reasons.append("Orphan nodes detected! Count: %d" % orphan_val)

	return reasons


## Appends a failure reason when a percentile metric exceeds its configured budget.
func _check_percentile_budget(
	reasons: Array[String],
	metrics: Dictionary,
	key: String,
	max_allowed: float,
	label: String,
) -> void:
	var value: float = _get_float_metric(metrics, key)
	if value > max_allowed:
		reasons.append(
			"%s exceeded! Got: %.2f ms, Max allowed: %.2f ms" % [label, value, max_allowed]
		)


## Appends failure reasons when spike count or sustained spike streak exceeds allowed bounds.
func _check_spike_budgets(
	reasons: Array[String],
	metrics: Dictionary,
	count_key: String,
	consecutive_key: String,
	threshold_ms: float,
	label: String,
) -> void:
	var spike_count: int = _get_int_metric(metrics, count_key)
	if spike_count > MAX_ALLOWED_SPIKE_COUNT:
		reasons.append(
			(
				"%s spike count above %.2f ms exceeded! Got: %d, Max allowed: %d"
				% [label, threshold_ms, spike_count, MAX_ALLOWED_SPIKE_COUNT]
			)
		)

	var max_consecutive: int = _get_int_metric(metrics, consecutive_key)
	if max_consecutive > MAX_ALLOWED_CONSECUTIVE_SPIKES:
		reasons.append(
			(
				"%s sustained spikes above %.2f ms exceeded! Got: %d consecutive, Max allowed: %d"
				% [label, threshold_ms, max_consecutive, MAX_ALLOWED_CONSECUTIVE_SPIKES]
			)
		)


## Safely extracts a float value from the metrics dictionary.
func _get_float_metric(metrics: Dictionary, key: String) -> float:
	var raw_val: Variant = metrics.get(key, 0.0)
	if raw_val is float:
		return raw_val as float
	if raw_val is int:
		return float(raw_val as int)
	return 0.0


## Safely extracts an integer value from the metrics dictionary.
func _get_int_metric(metrics: Dictionary, key: String) -> int:
	var raw_val: Variant = metrics.get(key, 0)
	if raw_val is int:
		return raw_val as int
	return 0


## Computes average, p95, p99, max, spike count, and max consecutive spikes for a sample array.
func _summarize_samples(samples: Array[float], spike_threshold_ms: float = 20.0) -> Dictionary:
	var sample_count: int = samples.size()
	if sample_count == 0:
		return {
			"avg": 0.0,
			"p95": 0.0,
			"p99": 0.0,
			"max": 0.0,
			"spike_count": 0,
			"max_consecutive_spikes": 0
		}

	var total_ms: float = 0.0
	var spike_count: int = 0
	var current_consecutive: int = 0
	var max_consecutive: int = 0

	for sample_ms: float in samples:
		total_ms += sample_ms
		if sample_ms > spike_threshold_ms:
			spike_count += 1
			current_consecutive += 1
			if current_consecutive > max_consecutive:
				max_consecutive = current_consecutive
		else:
			current_consecutive = 0

	var sorted_samples: Array[float] = samples.duplicate()
	sorted_samples.sort()

	var avg_ms: float = total_ms / float(sample_count)
	var p95_index: int = mini(roundi(sample_count * 0.95), sample_count - 1)
	var p99_index: int = mini(roundi(sample_count * 0.99), sample_count - 1)

	return {
		"avg": snappedf(avg_ms, 0.01),
		"p95": snappedf(sorted_samples[p95_index], 0.01),
		"p99": snappedf(sorted_samples[p99_index], 0.01),
		"max": snappedf(sorted_samples[sample_count - 1], 0.01),
		"spike_count": spike_count,
		"max_consecutive_spikes": max_consecutive
	}


## Computes statistical percentiles, averages, spikes, and engine telemetry metrics.
## Returns a [Dictionary] containing calculated performance values.
func _calculate_metrics() -> Dictionary:
	var frame_stats: Dictionary = _summarize_samples(_frame_times_ms, FRAME_SPIKE_THRESHOLD_MS)
	var process_stats: Dictionary = _summarize_samples(
		_process_times_ms, PROCESS_SPIKE_THRESHOLD_MS
	)
	var physics_stats: Dictionary = _summarize_samples(
		_physics_times_ms, PHYSICS_SPIKE_THRESHOLD_MS
	)
	var monitor_process_stats: Dictionary = _summarize_samples(
		_engine_monitor_process_ms, PROCESS_SPIKE_THRESHOLD_MS
	)
	var monitor_physics_stats: Dictionary = _summarize_samples(
		_engine_monitor_physics_ms, PHYSICS_SPIKE_THRESHOLD_MS
	)

	var final_static_memory: int = roundi(Performance.get_monitor(Performance.MEMORY_STATIC))
	var orphan_count: int = roundi(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

	return {
		"average_frame_ms": frame_stats["avg"],
		"p95_ms": frame_stats["p95"],
		"p99_ms": frame_stats["p99"],
		"max_spike_ms": frame_stats["max"],
		"frame_spike_count": frame_stats["spike_count"],
		"frame_max_consecutive_spikes": frame_stats["max_consecutive_spikes"],
		"average_process_ms": process_stats["avg"],
		"p95_process_ms": process_stats["p95"],
		"p99_process_ms": process_stats["p99"],
		"max_process_ms": process_stats["max"],
		"process_spike_count": process_stats["spike_count"],
		"process_max_consecutive_spikes": process_stats["max_consecutive_spikes"],
		"average_physics_ms": physics_stats["avg"],
		"p95_physics_ms": physics_stats["p95"],
		"p99_physics_ms": physics_stats["p99"],
		"max_physics_ms": physics_stats["max"],
		"physics_spike_count": physics_stats["spike_count"],
		"physics_max_consecutive_spikes": physics_stats["max_consecutive_spikes"],
		"engine_monitor_telemetry":
		{
			"sample_interval_ms": 1000,
			"samples_collected": _engine_monitor_process_ms.size(),
			"process_ms": monitor_process_stats,
			"physics_ms": monitor_physics_stats
		},
		"initial_static_memory_bytes": _initial_static_memory,
		"final_static_memory_bytes": final_static_memory,
		"memory_drift_bytes": final_static_memory - _initial_static_memory,
		"orphan_nodes": orphan_count,
		"samples_evaluated": _frame_times_ms.size(),
		"physics_samples_evaluated": _physics_times_ms.size()
	}


## Serializes benchmark results to a formatted JSON report for CI artifact extraction.
## [param report_data]: The metrics dictionary to be serialized.
func _export_report_to_disk(report_data: Dictionary) -> void:
	var report_path: String = "user://benchmark_report.json"
	var file: FileAccess = FileAccess.open(report_path, FileAccess.WRITE)
	if file != null:
		var json_string: String = JSON.stringify(report_data, "\t")
		file.store_string(json_string)
		file.close()
		print("[Benchmark] Performance metrics successfully exported to: ", report_path)
	else:
		printerr("[Benchmark] Failed to write report file: ", FileAccess.get_open_error())
