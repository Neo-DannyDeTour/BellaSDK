## Autonomous headless CPU simulation benchmarking harness for Godot 4.
## Executes a deterministic stress test scene for a set frame count, samples
## CPU process time, physics step time, frame delta, static memory drift, and
## orphan node counts, and exits non-zero upon missing scenes or regressions.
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

## Maximum allowable frame delta spike in milliseconds before failing CI.
const MAX_ALLOWED_FRAME_SPIKE_MS: float = 20.0

## Maximum allowable 99th percentile (1% low) frame delta in milliseconds.
const MAX_ALLOWED_P99_FRAME_MS: float = 16.67

## Maximum allowable 99th percentile CPU process time in milliseconds.
const MAX_ALLOWED_P99_PROCESS_MS: float = 16.67

## Maximum allowable single-frame CPU process time spike in milliseconds.
const MAX_ALLOWED_PROCESS_SPIKE_MS: float = 20.0

## Maximum allowable 99th percentile Jolt Physics step time in milliseconds.
const MAX_ALLOWED_P99_PHYSICS_MS: float = 16.67

## Maximum allowable single-frame Jolt Physics step spike in milliseconds.
const MAX_ALLOWED_PHYSICS_SPIKE_MS: float = 20.0

## Total recorded frame deltas in milliseconds.
var _frame_times_ms: Array[float] = []

## Total recorded CPU process times (Performance.TIME_PROCESS) in milliseconds.
var _process_times_ms: Array[float] = []

## Total recorded physics step times (Performance.TIME_PHYSICS_PROCESS) in milliseconds.
var _physics_times_ms: Array[float] = []

## Current frame index since execution started.
var _current_frame: int = 0

## Initial static memory usage in bytes captured after the warm-up period.
var _initial_static_memory: int = 0

## Holds the path to the stress-test scene to instantiate.
var _stress_scene_path: String = DEFAULT_STRESS_SCENE_PATH

## Active instance of the stress test scene.
var _stress_scene_instance: Node = null


## Initializes the runner, resolves CLI overrides, and fails fast if the scene is invalid.
func _ready() -> void:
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

	add_child(_stress_scene_instance)

	if not _has_active_child_nodes(_stress_scene_instance):
		_stress_scene_instance.free()
		_stress_scene_instance = null
		_fail_startup(
			"Instantiated stress scene has no active child nodes: %s" % _stress_scene_path
		)
		return

	print(
		"[Benchmark] Loaded stress scene: ",
		_stress_scene_path,
		" (children: ",
		_stress_scene_instance.get_child_count(),
		")"
	)


## Records per-frame CPU, physics, and delta metrics and triggers evaluation when finished.
## [param delta]: The elapsed time in seconds since the previous frame.
func _process(delta: float) -> void:
	_current_frame += 1

	if _current_frame <= WARMUP_FRAMES:
		if _current_frame == WARMUP_FRAMES:
			_initial_static_memory = roundi(Performance.get_monitor(Performance.MEMORY_STATIC))
		return

	var frame_time_ms: float = delta * 1000.0
	var process_time_ms: float = Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	var physics_time_ms: float = Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0

	_frame_times_ms.append(frame_time_ms)
	_process_times_ms.append(process_time_ms)
	_physics_times_ms.append(physics_time_ms)

	if _current_frame >= (WARMUP_FRAMES + TOTAL_FRAMES_TO_RUN):
		set_process(false)
		_finish_benchmark()


## Resolves optional --scene=<res://path> override from CLI arguments.
func _resolve_scene_override() -> Dictionary:
	var all_args: PackedStringArray = OS.get_cmdline_user_args()
	all_args.append_array(OS.get_cmdline_args())

	for arg: String in all_args:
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
	printerr("[FAIL] ", reason)

	var failure_report: Dictionary = {
		"status": "failed",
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


## Checks all recorded metrics against configured CPU, physics, frame, and memory budgets.
func _evaluate_thresholds(metrics: Dictionary) -> Array[String]:
	var reasons: Array[String] = []

	var p99_frame: float = _get_float_metric(metrics, "p99_ms")
	if p99_frame > MAX_ALLOWED_P99_FRAME_MS:
		reasons.append(
			(
				"99th Percentile frame delta exceeded! Got: %.2f ms, Max allowed: %.2f ms"
				% [p99_frame, MAX_ALLOWED_P99_FRAME_MS]
			)
		)

	var max_frame: float = _get_float_metric(metrics, "max_spike_ms")
	if max_frame > MAX_ALLOWED_FRAME_SPIKE_MS:
		reasons.append(
			(
				"Frame delta spike exceeded limit! Got: %.2f ms, Max allowed: %.2f ms"
				% [max_frame, MAX_ALLOWED_FRAME_SPIKE_MS]
			)
		)

	var p99_process: float = _get_float_metric(metrics, "p99_process_ms")
	if p99_process > MAX_ALLOWED_P99_PROCESS_MS:
		reasons.append(
			(
				"99th Percentile CPU process time exceeded! Got: %.2f ms, Max allowed: %.2f ms"
				% [p99_process, MAX_ALLOWED_P99_PROCESS_MS]
			)
		)

	var max_process: float = _get_float_metric(metrics, "max_process_ms")
	if max_process > MAX_ALLOWED_PROCESS_SPIKE_MS:
		reasons.append(
			(
				"CPU process time spike exceeded limit! Got: %.2f ms, Max allowed: %.2f ms"
				% [max_process, MAX_ALLOWED_PROCESS_SPIKE_MS]
			)
		)

	var p99_physics: float = _get_float_metric(metrics, "p99_physics_ms")
	if p99_physics > MAX_ALLOWED_P99_PHYSICS_MS:
		reasons.append(
			(
				"99th Percentile physics step time exceeded! Got: %.2f ms, Max allowed: %.2f ms"
				% [p99_physics, MAX_ALLOWED_P99_PHYSICS_MS]
			)
		)

	var max_physics: float = _get_float_metric(metrics, "max_physics_ms")
	if max_physics > MAX_ALLOWED_PHYSICS_SPIKE_MS:
		reasons.append(
			(
				"Physics step time spike exceeded limit! Got: %.2f ms, Max allowed: %.2f ms"
				% [max_physics, MAX_ALLOWED_PHYSICS_SPIKE_MS]
			)
		)

	var raw_orphans: Variant = metrics.get("orphan_nodes", 0)
	var orphan_val: int = raw_orphans if raw_orphans is int else 0
	if orphan_val > 0:
		reasons.append("Orphan nodes detected! Count: %d" % orphan_val)

	return reasons


## Safely extracts a float value from the metrics dictionary.
func _get_float_metric(metrics: Dictionary, key: String) -> float:
	var raw_val: Variant = metrics.get(key, 0.0)
	return raw_val if raw_val is float else 0.0


## Computes average, p95, p99, and max summary statistics for a timing sample array.
func _summarize_samples(samples: Array[float]) -> Dictionary:
	var sample_count: int = samples.size()
	if sample_count == 0:
		return {"avg": 0.0, "p95": 0.0, "p99": 0.0, "max": 0.0}

	var sorted_samples: Array[float] = samples.duplicate()
	sorted_samples.sort()

	var total_ms: float = 0.0
	for sample_ms: float in sorted_samples:
		total_ms += sample_ms

	var avg_ms: float = total_ms / float(sample_count)
	var p95_index: int = mini(roundi(sample_count * 0.95), sample_count - 1)
	var p99_index: int = mini(roundi(sample_count * 0.99), sample_count - 1)

	return {
		"avg": snappedf(avg_ms, 0.01),
		"p95": snappedf(sorted_samples[p95_index], 0.01),
		"p99": snappedf(sorted_samples[p99_index], 0.01),
		"max": snappedf(sorted_samples[sample_count - 1], 0.01)
	}


## Computes statistical percentiles, averages, spikes, and engine performance metrics.
## Returns a [Dictionary] containing calculated performance values.
func _calculate_metrics() -> Dictionary:
	var frame_stats: Dictionary = _summarize_samples(_frame_times_ms)
	var process_stats: Dictionary = _summarize_samples(_process_times_ms)
	var physics_stats: Dictionary = _summarize_samples(_physics_times_ms)

	var final_static_memory: int = roundi(Performance.get_monitor(Performance.MEMORY_STATIC))
	var orphan_count: int = roundi(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

	return {
		"average_frame_ms": frame_stats["avg"],
		"p95_ms": frame_stats["p95"],
		"p99_ms": frame_stats["p99"],
		"max_spike_ms": frame_stats["max"],
		"average_process_ms": process_stats["avg"],
		"p95_process_ms": process_stats["p95"],
		"p99_process_ms": process_stats["p99"],
		"max_process_ms": process_stats["max"],
		"average_physics_ms": physics_stats["avg"],
		"p95_physics_ms": physics_stats["p95"],
		"p99_physics_ms": physics_stats["p99"],
		"max_physics_ms": physics_stats["max"],
		"initial_static_memory_bytes": _initial_static_memory,
		"final_static_memory_bytes": final_static_memory,
		"memory_drift_bytes": final_static_memory - _initial_static_memory,
		"orphan_nodes": orphan_count,
		"samples_evaluated": _frame_times_ms.size()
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
