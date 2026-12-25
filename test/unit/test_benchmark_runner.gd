## Unit tests for [BenchmarkRunner] metric aggregation, monotonic sentinel
## bracketing, outlier-tolerant percentile gates, sustained-spike detection,
## and zero-tolerance orphan-node and startup failure paths.
class_name TestBenchmarkRunner
extends GutTest


## Builds a [BenchmarkRunner] instance configured for unit testing without auto-start.
func _create_runner() -> BenchmarkRunner:
	var runner: BenchmarkRunner = BenchmarkRunner.new()
	runner.auto_start = false
	autofree(runner)
	return runner


## Builds a passing baseline metrics dictionary matching _calculate_metrics() output.
func _make_passing_metrics() -> Dictionary:
	return {
		"average_frame_ms": 16.67,
		"p95_ms": 16.70,
		"p99_ms": 16.85,
		"max_spike_ms": 17.20,
		"frame_spike_count": 0,
		"frame_max_consecutive_spikes": 0,
		"average_process_ms": 1.10,
		"p95_process_ms": 1.50,
		"p99_process_ms": 1.90,
		"max_process_ms": 2.40,
		"process_spike_count": 0,
		"process_max_consecutive_spikes": 0,
		"average_physics_ms": 0.45,
		"p95_physics_ms": 0.70,
		"p99_physics_ms": 0.95,
		"max_physics_ms": 1.30,
		"physics_spike_count": 0,
		"physics_max_consecutive_spikes": 0,
		"orphan_nodes": 0,
		"samples_evaluated": BenchmarkRunner.TOTAL_FRAMES_TO_RUN,
		"physics_samples_evaluated": BenchmarkRunner.TOTAL_FRAMES_TO_RUN
	}


## Verifies empty sample arrays produce zeroed summary statistics.
func test_summarize_samples_empty_returns_zeros() -> void:
	var runner: BenchmarkRunner = _create_runner()
	var empty_samples: Array[float] = []
	var stats: Dictionary = runner._summarize_samples(empty_samples)

	assert_eq(stats["avg"], 0.0)
	assert_eq(stats["p95"], 0.0)
	assert_eq(stats["p99"], 0.0)
	assert_eq(stats["max"], 0.0)
	assert_eq(stats["spike_count"], 0)
	assert_eq(stats["max_consecutive_spikes"], 0)


## Verifies a single transient spike in 1,200 monotonic samples does not collapse p95/p99/max.
func test_summarize_samples_single_spike_preserves_distinct_percentiles() -> void:
	var runner: BenchmarkRunner = _create_runner()
	var samples: Array[float] = []
	for idx: int in range(BenchmarkRunner.TOTAL_FRAMES_TO_RUN):
		if idx == 500:
			samples.append(150.0)
		elif idx >= 1170:
			samples.append(2.5)
		else:
			samples.append(1.2)

	var stats: Dictionary = runner._summarize_samples(samples, 20.0)

	assert_eq(stats["p95"], 1.2)
	assert_eq(stats["p99"], 2.5)
	assert_eq(stats["max"], 150.0)
	assert_eq(stats["spike_count"], 1)
	assert_eq(stats["max_consecutive_spikes"], 1)


## Verifies isolated spikes versus contiguous sustained spike streaks are counted accurately.
func test_summarize_samples_tracks_spike_count_and_consecutive_streak() -> void:
	var runner: BenchmarkRunner = _create_runner()
	var samples: Array[float] = [1.0, 25.0, 1.0, 22.0, 23.0, 24.0, 25.0, 1.0, 21.0, 21.5, 1.0]
	var stats: Dictionary = runner._summarize_samples(samples, 20.0)

	assert_eq(stats["spike_count"], 7)
	assert_eq(stats["max_consecutive_spikes"], 4)


## Verifies a single transient frame or process pause above 20 ms passes threshold evaluation.
func test_evaluate_thresholds_tolerates_single_transient_spike() -> void:
	var runner: BenchmarkRunner = _create_runner()
	var metrics: Dictionary = _make_passing_metrics()
	metrics["max_spike_ms"] = 150.0
	metrics["frame_spike_count"] = 1
	metrics["frame_max_consecutive_spikes"] = 1
	metrics["max_process_ms"] = 60.0
	metrics["process_spike_count"] = 1
	metrics["process_max_consecutive_spikes"] = 1
	metrics["max_physics_ms"] = 35.0
	metrics["physics_spike_count"] = 1
	metrics["physics_max_consecutive_spikes"] = 1

	var reasons: Array[String] = runner._evaluate_thresholds(metrics)
	assert_true(reasons.is_empty(), "Single transient spike should not fail percentile gate.")
	assert_eq(runner._classify_failure(metrics, reasons), BenchmarkRunner.FAILURE_CATEGORY_NONE)


## Verifies sustained consecutive spikes above the allowed streak fail threshold evaluation.
func test_evaluate_thresholds_fails_on_sustained_consecutive_spikes() -> void:
	var runner: BenchmarkRunner = _create_runner()
	var metrics: Dictionary = _make_passing_metrics()
	metrics["process_spike_count"] = BenchmarkRunner.MAX_ALLOWED_CONSECUTIVE_SPIKES + 1
	metrics["process_max_consecutive_spikes"] = BenchmarkRunner.MAX_ALLOWED_CONSECUTIVE_SPIKES + 1

	var reasons: Array[String] = runner._evaluate_thresholds(metrics)
	assert_false(reasons.is_empty(), "Sustained consecutive spikes must fail CI gate.")
	assert_eq(
		runner._classify_failure(metrics, reasons), BenchmarkRunner.FAILURE_CATEGORY_TIMING_BUDGET
	)


## Verifies excessive total spike count across the run fails threshold evaluation.
func test_evaluate_thresholds_fails_on_excessive_spike_count() -> void:
	var runner: BenchmarkRunner = _create_runner()
	var metrics: Dictionary = _make_passing_metrics()
	metrics["frame_spike_count"] = BenchmarkRunner.MAX_ALLOWED_SPIKE_COUNT + 1
	metrics["frame_max_consecutive_spikes"] = 1

	var reasons: Array[String] = runner._evaluate_thresholds(metrics)
	assert_false(reasons.is_empty(), "Excessive total spike count must fail CI gate.")
	assert_eq(
		runner._classify_failure(metrics, reasons), BenchmarkRunner.FAILURE_CATEGORY_TIMING_BUDGET
	)


## Verifies sustained regressions breaching p95 or p99 process/physics budgets fail evaluation.
func test_evaluate_thresholds_fails_on_percentile_regressions() -> void:
	var runner: BenchmarkRunner = _create_runner()
	var metrics: Dictionary = _make_passing_metrics()
	metrics["p95_process_ms"] = BenchmarkRunner.MAX_ALLOWED_P95_PROCESS_MS + 1.0
	metrics["p99_physics_ms"] = BenchmarkRunner.MAX_ALLOWED_P99_PHYSICS_MS + 1.0

	var reasons: Array[String] = runner._evaluate_thresholds(metrics)
	assert_eq(reasons.size(), 2, "Expected both p95 process and p99 physics failures.")
	assert_eq(
		runner._classify_failure(metrics, reasons), BenchmarkRunner.FAILURE_CATEGORY_TIMING_BUDGET
	)


## Verifies any orphan node count above 0 fails strictly and is classified as non-retryable.
func test_evaluate_thresholds_fails_strictly_on_orphan_nodes() -> void:
	var runner: BenchmarkRunner = _create_runner()
	var metrics: Dictionary = _make_passing_metrics()
	metrics["orphan_nodes"] = 1

	var reasons: Array[String] = runner._evaluate_thresholds(metrics)
	assert_eq(reasons.size(), 1)
	assert_string_contains(reasons[0], "Orphan nodes detected")
	assert_eq(
		runner._classify_failure(metrics, reasons), BenchmarkRunner.FAILURE_CATEGORY_ORPHAN_NODES
	)


## Verifies orphan-node classification takes precedence over timing failures to skip CI retry.
func test_classify_failure_prioritizes_orphan_nodes_over_timing() -> void:
	var runner: BenchmarkRunner = _create_runner()
	var metrics: Dictionary = _make_passing_metrics()
	metrics["p99_process_ms"] = 25.0
	metrics["orphan_nodes"] = 2

	var reasons: Array[String] = runner._evaluate_thresholds(metrics)
	assert_eq(
		runner._classify_failure(metrics, reasons), BenchmarkRunner.FAILURE_CATEGORY_ORPHAN_NODES
	)


## Verifies startup classification when zero samples were evaluated.
func test_classify_failure_identifies_startup_when_no_samples() -> void:
	var runner: BenchmarkRunner = _create_runner()
	var metrics: Dictionary = {"orphan_nodes": 0, "samples_evaluated": 0}
	var reasons: Array[String] = ["Stress scene does not exist"]

	assert_eq(runner._classify_failure(metrics, reasons), BenchmarkRunner.FAILURE_CATEGORY_STARTUP)


## Verifies pre-pass and post-pass sentinels bracket any scene with negative/positive priorities.
func test_setup_timing_sentinels_brackets_scene_with_priorities() -> void:
	var runner: BenchmarkRunner = _create_runner()
	add_child_autofree(runner)

	var scene_root: Node = Node.new()
	var child_node: Node = Node.new()
	scene_root.add_child(child_node)

	runner._setup_timing_sentinels(scene_root)
	runner._disable_timing_sentinels()

	assert_not_null(runner._pre_sentinel)
	assert_not_null(runner._post_sentinel)
	assert_lt(runner._pre_sentinel.process_priority, scene_root.process_priority)
	assert_gt(runner._post_sentinel.process_priority, scene_root.process_priority)
	assert_lt(runner._pre_sentinel.process_physics_priority, scene_root.process_physics_priority)
	assert_gt(runner._post_sentinel.process_physics_priority, scene_root.process_physics_priority)
	assert_true(runner._has_active_child_nodes(scene_root))


## Verifies 1 Hz engine monitor polling is rate-limited to once per second and informational only.
func test_engine_monitor_telemetry_rate_limited_to_one_hz() -> void:
	var runner: BenchmarkRunner = _create_runner()
	var base_usec: int = 10_000_000

	runner._record_engine_monitors_if_due(base_usec)
	runner._record_engine_monitors_if_due(base_usec + 250_000)
	runner._record_engine_monitors_if_due(base_usec + 999_999)
	assert_eq(runner._engine_monitor_process_ms.size(), 1)
	assert_eq(runner._engine_monitor_physics_ms.size(), 1)

	runner._record_engine_monitors_if_due(base_usec + 1_000_000)
	assert_eq(runner._engine_monitor_process_ms.size(), 2)
	assert_eq(runner._engine_monitor_physics_ms.size(), 2)


## Verifies --scene= CLI argument parsing handles default, custom, and empty values.
func test_parse_scene_override_args() -> void:
	var runner: BenchmarkRunner = _create_runner()

	var default_res: Dictionary = runner._parse_scene_override_args(PackedStringArray([]))
	assert_true(bool(default_res["valid"]))
	assert_eq(str(default_res["path"]), BenchmarkRunner.DEFAULT_STRESS_SCENE_PATH)

	var custom_res: Dictionary = runner._parse_scene_override_args(
		PackedStringArray(["--scene=res://tools/custom_scene.tscn"])
	)
	assert_true(bool(custom_res["valid"]))
	assert_eq(str(custom_res["path"]), "res://tools/custom_scene.tscn")

	var empty_res: Dictionary = runner._parse_scene_override_args(
		PackedStringArray(["--scene=   "])
	)
	assert_false(bool(empty_res["valid"]))
