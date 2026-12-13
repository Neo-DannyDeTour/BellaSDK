## GUT test suite verifying [SpikeForensics] spike attribution and log serialization.
class_name TestSpikeForensics
extends GutTest

## Script resource for [SpikeForensics] under test.
const SPIKE_FORENSICS_SCRIPT: GDScript = preload("res://core/spike_forensics.gd")

## Instance of the forensic profiler script under test.
var forensics: Node = null


## Instantiates and attaches an isolated [SpikeForensics] node before each test.
func before_each() -> void:
	if is_instance_valid(SpikeForensics):
		SpikeForensics.set_suppressed(true)
		SpikeForensics.flush_to_disk()

	assert_not_null(SPIKE_FORENSICS_SCRIPT, "SpikeForensics script must load.")
	var raw_node: Object = SPIKE_FORENSICS_SCRIPT.new()
	if raw_node is Node:
		forensics = raw_node
		add_child_autofree(forensics)
		forensics.set_process(false)


## Restores global forensic state and removes temporary test log files after each test.
func after_each() -> void:
	if is_instance_valid(forensics):
		forensics.call("flush_to_disk")
	_clear_log_files()
	if is_instance_valid(SpikeForensics):
		SpikeForensics.set_suppressed(false)


## Verifies frames under threshold produce an empty record and emit no signal.
func test_normal_frame_ignored() -> void:
	watch_signals(forensics)
	var result: Variant = forensics.call("evaluate_frame_sample", 12.0)
	var record: Dictionary = result if result is Dictionary else {}
	assert_true(record.is_empty(), "Normal 12ms frame should not create a spike record.")
	assert_signal_not_emitted(forensics, "spike_detected")


## Verifies spiked frames emit [signal spike_detected] with attributed scopes and nodes.
func test_spike_frame_attributes_scope_and_nodes() -> void:
	watch_signals(forensics)
	forensics.call("begin_scope", &"ChunkMeshBuild")
	forensics.call("end_scope", &"ChunkMeshBuild")

	var spawned: Node3D = Node3D.new()
	spawned.name = "TestSpikeProp"
	add_child_autofree(spawned)

	var result: Variant = forensics.call("evaluate_frame_sample", 42.5)
	var record: Dictionary = result if result is Dictionary else {}

	assert_false(record.is_empty(), "42.5ms frame should generate a spike record.")
	assert_eq(record.get("severity", ""), "hitch", "Frames >= 33.33ms must be marked hitch.")
	assert_signal_emitted(forensics, "spike_detected")

	var scopes_raw: Variant = record.get("scopes", {})
	var scopes: Dictionary = scopes_raw if scopes_raw is Dictionary else {}
	assert_true(scopes.has("ChunkMeshBuild"), "Spike record must include active scope timing.")


## Verifies periodic _process() flushes dispatch asynchronously with zero dropped lines.
func test_periodic_process_flush_dispatches_async_without_dropping_lines() -> void:
	_clear_log_files()

	var first_burst: int = 20
	for i: int in range(first_burst):
		forensics.call("evaluate_frame_sample", 25.0 + float(i % 5))

	var dispatch_start_usec: int = Time.get_ticks_usec()
	forensics.call("_process", 2.0)
	var dispatch_ms: float = float(Time.get_ticks_usec() - dispatch_start_usec) * 0.001

	var task_id: int = int(forensics.get(&"_flush_task_id"))
	var remaining_buf: PackedStringArray = forensics.get(&"_write_buffer") as PackedStringArray
	assert_ne(task_id, -1, "Periodic _process() flush must dispatch a WorkerThreadPool task.")
	assert_true(
		remaining_buf.is_empty(),
		"Periodic _process() flush must swap _write_buffer into an isolated batch."
	)
	assert_lt(
		dispatch_ms,
		5.0,
		"Main-thread async flush dispatch must stay non-blocking (measured %.3f ms)." % dispatch_ms
	)

	var second_burst: int = 15
	for i: int in range(second_burst):
		forensics.call("evaluate_frame_sample", 35.0 + float(i % 5))

	forensics.call("_process", 2.0)
	forensics.call("flush_to_disk")

	var lines: PackedStringArray = _read_log_lines()
	assert_eq(
		lines.size(),
		first_burst + second_burst,
		"All buffered spike lines across concurrent bursts must be persisted without drops."
	)
	for line: String in lines:
		var parsed: Variant = JSON.parse_string(line)
		assert_true(parsed is Dictionary, "Each persisted JSONL line must parse as a Dictionary.")


## Verifies _write_buffer enforces its bounded memory cap while unflushed.
func test_write_buffer_respects_bounded_cap() -> void:
	var max_lines: int = int(forensics.get(&"MAX_WRITE_BUFFER_LINES"))
	assert_gt(max_lines, 0, "MAX_WRITE_BUFFER_LINES must be positive.")

	var total_samples: int = max_lines + 50
	for i: int in range(total_samples):
		forensics.call("evaluate_frame_sample", 21.0 + float(i) * 0.01)

	var buf: PackedStringArray = forensics.get(&"_write_buffer") as PackedStringArray
	assert_eq(buf.size(), max_lines, "Buffered lines must never exceed MAX_WRITE_BUFFER_LINES.")


## Verifies log rotation moves LOG_PATH to BACKUP_LOG_PATH once MAX_LOG_BYTES is reached.
func test_log_rotation_at_max_log_bytes() -> void:
	_clear_log_files()
	var log_dir: String = str(forensics.get(&"LOG_DIR"))
	var log_path: String = str(forensics.get(&"LOG_PATH"))
	var backup_path: String = str(forensics.get(&"BACKUP_LOG_PATH"))
	var max_bytes: int = int(forensics.get(&"MAX_LOG_BYTES"))

	DirAccess.make_dir_recursive_absolute(log_dir)
	var seed_file: FileAccess = FileAccess.open(log_path, FileAccess.WRITE)
	assert_not_null(seed_file, "Seed log file must open for rotation test.")
	var filler: PackedByteArray = PackedByteArray()
	filler.resize(max_bytes)
	filler.fill(65)
	seed_file.store_buffer(filler)
	seed_file.close()

	forensics.call("evaluate_frame_sample", 45.0)
	forensics.call("flush_to_disk")

	assert_true(FileAccess.file_exists(backup_path), "Rotation must create BACKUP_LOG_PATH.")
	var backup_file: FileAccess = FileAccess.open(backup_path, FileAccess.READ)
	assert_not_null(backup_file, "Rotated backup file must be readable.")
	var backup_len: int = backup_file.get_length()
	backup_file.close()
	assert_gte(backup_len, max_bytes, "Rotated backup must preserve previous oversized log.")

	var new_lines: PackedStringArray = _read_log_lines()
	assert_eq(new_lines.size(), 1, "Fresh LOG_PATH after rotation must contain the new record.")


## Verifies _exit_tree() joins any active worker task and writes remaining buffered lines.
func test_exit_tree_joins_worker_and_flushes_remaining_lines() -> void:
	_clear_log_files()
	var temp_node: Node = SPIKE_FORENSICS_SCRIPT.new() as Node
	add_child(temp_node)
	temp_node.set_process(false)

	for i: int in range(10):
		temp_node.call("evaluate_frame_sample", 28.0 + float(i))
	temp_node.call("_process", 2.0)

	for i: int in range(6):
		temp_node.call("evaluate_frame_sample", 40.0 + float(i))

	remove_child(temp_node)

	var task_id: int = int(temp_node.get(&"_flush_task_id"))
	var remaining_buf: PackedStringArray = temp_node.get(&"_write_buffer") as PackedStringArray
	assert_eq(task_id, -1, "_exit_tree() must join any active WorkerThreadPool task.")
	assert_true(remaining_buf.is_empty(), "_exit_tree() must flush remaining buffered lines.")

	var lines: PackedStringArray = _read_log_lines()
	assert_eq(
		lines.size(), 16, "_exit_tree() must persist both in-flight and remaining buffered records."
	)
	temp_node.free()


## Removes active and backup spike forensic log files for deterministic test isolation.
func _clear_log_files() -> void:
	var log_path: String = str(forensics.get(&"LOG_PATH"))
	var backup_path: String = str(forensics.get(&"BACKUP_LOG_PATH"))
	if FileAccess.file_exists(log_path):
		DirAccess.remove_absolute(log_path)
	if FileAccess.file_exists(backup_path):
		DirAccess.remove_absolute(backup_path)


## Reads all non-empty JSONL lines from the active forensic log file.
func _read_log_lines() -> PackedStringArray:
	var result: PackedStringArray = PackedStringArray()
	var log_path: String = str(forensics.get(&"LOG_PATH"))
	if not FileAccess.file_exists(log_path):
		return result
	var file: FileAccess = FileAccess.open(log_path, FileAccess.READ)
	if not file:
		return result
	while not file.eof_reached():
		var line: String = file.get_line().strip_edges()
		if not line.is_empty():
			result.append(line)
	file.close()
	return result
