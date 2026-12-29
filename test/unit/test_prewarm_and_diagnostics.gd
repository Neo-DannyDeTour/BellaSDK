## Unit tests for streaming ShaderPrewarm, PSO delta forensics, and diagnostics reporting.
class_name TestPrewarmAndDiagnostics
extends GutTest

## Script resource for [SpikeForensics] under test.
const SPIKE_FORENSICS_SCRIPT: GDScript = preload("res://core/spike_forensics.gd")


## Subclass of [ShaderPrewarm] exposing manual stepping without headless exit.
class TestableStreamingPrewarm:
	extends ShaderPrewarm

	var scan_root_override: Node = null

	func _ready() -> void:
		set_process(false)
		set_physics_process(false)

	func _is_headless_display() -> bool:
		return false

	func _get_scan_root() -> Node:
		return scan_root_override


## Stub node mimicking [WorldPartitionManager] debug telemetry for diagnostics tests.
class StubWorldPartitionManager:
	extends Node

	func _enter_tree() -> void:
		if not is_in_group(WorldPartitionManager.GROUP_NAME):
			add_to_group(WorldPartitionManager.GROUP_NAME)

	func get_debug_stats() -> Dictionary:
		return {
			"active_cells": 4,
			"active_hlods": 12,
			"in_flight_io": 2,
			"queued_io": 3,
			"pending_unloads": 1,
			"last_attach_ms": 1.25,
			"last_detach_ms": 0.45,
		}


## Verifies streaming ShaderPrewarm stays alive, throttles to 1, and skips compiled RIDs.
func test_streaming_prewarm_stays_alive_and_dedups_across_subtrees() -> void:
	var shared_mat: StandardMaterial3D = StandardMaterial3D.new()
	var new_mat: StandardMaterial3D = StandardMaterial3D.new()
	var shared_mm_mat: StandardMaterial3D = StandardMaterial3D.new()
	var new_mm_mat: StandardMaterial3D = StandardMaterial3D.new()

	var cell_a: Node3D = Node3D.new()
	add_child_autofree(cell_a)
	var mesh_a: MeshInstance3D = MeshInstance3D.new()
	mesh_a.mesh = BoxMesh.new()
	mesh_a.material_override = shared_mat
	cell_a.add_child(mesh_a)
	var mm_a: MultiMeshInstance3D = MultiMeshInstance3D.new()
	var mm_res_a: MultiMesh = MultiMesh.new()
	mm_res_a.mesh = BoxMesh.new()
	mm_a.multimesh = mm_res_a
	mm_a.material_override = shared_mm_mat
	cell_a.add_child(mm_a)

	var prewarm: TestableStreamingPrewarm = TestableStreamingPrewarm.new()
	prewarm.keep_alive_for_streaming = true
	prewarm.scan_root_override = cell_a
	prewarm._settle_remaining = 0
	add_child_autofree(prewarm)
	prewarm.set_process(true)

	# First scan and batch must throttle to 1 even under frame budget.
	prewarm._process(0.008)
	assert_eq(prewarm._last_batch_size, ShaderPrewarm.THROTTLED_BATCH_SIZE)
	_step_until_idle(prewarm, 20)

	assert_false(prewarm.is_queued_for_deletion(), "Streaming prewarm must stay alive.")
	assert_false(prewarm.is_processing(), "Idle streaming prewarm must disable _process.")
	assert_eq(prewarm._mesh_cursor, 0)
	assert_eq(prewarm._multimesh_cursor, 0)
	for proxy: MeshInstance3D in prewarm._mesh_proxies:
		assert_false(proxy.visible)
		assert_null(proxy.material_override)

	# Enqueue second cell containing both already-compiled and new materials.
	var cell_b: Node3D = Node3D.new()
	add_child_autofree(cell_b)
	var mesh_shared: MeshInstance3D = MeshInstance3D.new()
	mesh_shared.mesh = BoxMesh.new()
	mesh_shared.material_override = shared_mat
	cell_b.add_child(mesh_shared)
	var mesh_new: MeshInstance3D = MeshInstance3D.new()
	mesh_new.mesh = BoxMesh.new()
	mesh_new.material_override = new_mat
	cell_b.add_child(mesh_new)
	var mm_shared: MultiMeshInstance3D = MultiMeshInstance3D.new()
	var mm_res_s: MultiMesh = MultiMesh.new()
	mm_res_s.mesh = BoxMesh.new()
	mm_shared.multimesh = mm_res_s
	mm_shared.material_override = shared_mm_mat
	cell_b.add_child(mm_shared)
	var mm_new: MultiMeshInstance3D = MultiMeshInstance3D.new()
	var mm_res_n: MultiMesh = MultiMesh.new()
	mm_res_n.mesh = BoxMesh.new()
	mm_new.multimesh = mm_res_n
	mm_new.material_override = new_mm_mat
	cell_b.add_child(mm_new)

	prewarm.enqueue_subtree(cell_b)
	assert_true(prewarm.is_processing(), "enqueue_subtree must re-enable _process.")
	prewarm._process(0.008)

	assert_eq(prewarm._mesh_materials.size(), 1, "Shared mesh RID must not re-compile.")
	assert_same(prewarm._mesh_materials[0], new_mat)
	assert_eq(prewarm._multimesh_materials.size(), 1, "Shared MultiMesh RID must not re-compile.")
	assert_same(prewarm._multimesh_materials[0], new_mm_mat)
	_step_until_idle(prewarm, 20)
	assert_false(prewarm.is_queued_for_deletion())


## Verifies SpikeForensics records PSO deltas and attributes Shader/PSO Compile culprit.
func test_spike_forensics_tracks_pso_deltas_and_culprit() -> void:
	var forensics: Node = SPIKE_FORENSICS_SCRIPT.new() as Node
	assert_not_null(forensics)
	add_child_autofree(forensics)
	forensics.set_process(false)

	var zero_raw: Variant = forensics.call("evaluate_frame_sample", 30.0)
	var zero_rec: Dictionary = zero_raw if zero_raw is Dictionary else {}
	assert_true(zero_rec.has("pipe_mesh_delta"))
	assert_true(zero_rec.has("pipe_canvas_delta"))

	# Force a positive mesh PSO delta relative to current RenderingServer counter.
	forensics.set(&"_prev_pipe_mesh", -2)
	var pso_raw: Variant = forensics.call("evaluate_frame_sample", 40.0)
	var pso_rec: Dictionary = pso_raw if pso_raw is Dictionary else {}
	assert_gte(int(pso_rec.get("pipe_mesh_delta", 0)), 2)
	assert_true(
		str(pso_rec.get("culprit", "")).contains("Shader/PSO Compile"),
		"Culprit must include Shader/PSO Compile when PSO delta > 0."
	)
	forensics.call("flush_to_disk")


## Verifies diagnostics report renders pipeline deltas, recent hitches, and WP stats.
func test_diagnostics_panel_renders_hitches_and_world_partition_stats() -> void:
	var ui_scene: Node = preload("res://ui/ui.tscn").instantiate()
	add_child_autofree(ui_scene)
	var panel: RenderDiagnosticsPanel = (
		ui_scene.find_child("DiagnosticsPanel", true, false) as RenderDiagnosticsPanel
	)
	assert_not_null(panel, "DiagnosticsPanel must be present in ui.tscn.")
	panel.set_process(false)

	(
		panel
		. _on_spike_detected(
			{
				"frame_ms": 44.2,
				"culprit": "GPU + Shader/PSO Compile",
				"pipe_mesh_delta": 3,
				"scopes": {"CellAttach": 6.5},
			}
		)
	)

	var tree: SceneTree = get_tree()
	var prev_scene: Node = tree.current_scene
	var temp_scene: Node3D = Node3D.new()
	temp_scene.name = "TempWPScene"
	var wp_stub: StubWorldPartitionManager = StubWorldPartitionManager.new()
	wp_stub.name = "WorldPartitionManager"
	temp_scene.add_child(wp_stub)
	tree.root.add_child(temp_scene)
	tree.current_scene = temp_scene

	var report: String = panel._build_performance_report()

	tree.current_scene = prev_scene
	temp_scene.queue_free()

	assert_true(report.contains("(+0)"), "Pipeline section must include (+delta) formatting.")
	assert_true(report.contains("=== RECENT HITCHES ==="))
	assert_true(report.contains("44.20 ms"))
	assert_true(report.contains("pso:+3"))
	assert_true(report.contains("CellAttach=6.50ms"))
	assert_true(report.contains("=== WORLD PARTITION ==="))
	assert_true(report.contains("Active Cells        : 4 | HLODs: 12"))
	assert_true(report.contains("IO In-Flight/Queued : 2 / 3 | Unloads: 1"))
	assert_true(report.contains("Attach / Detach ms  : 1.25 / 0.45"))


## Steps [param prewarm] until idle or [param max_frames] is reached.
func _step_until_idle(prewarm: TestableStreamingPrewarm, max_frames: int) -> void:
	var count: int = 0
	while prewarm.is_processing() and count < max_frames:
		prewarm._process(0.008)
		count += 1
