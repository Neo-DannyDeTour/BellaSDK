@tool
## Unit tests verifying ArgonWaterBody active_ripple_count GPU sync, compaction, and shader gating.
class_name TestArgonWaterBodyRipples
extends GutTest

## Preloaded ArgonWaterBody packed scene.
const ARGON_WATER_SCENE: PackedScene = preload(
	"res://environment/argon_water_body/argon_water_body.tscn"
)

## Path to the ArgonWaterBody spatial shader.
const ARGON_SHADER_PATH: String = "res://environment/argon_water_body/argon_water.gdshader"


## Test subclass recording shader parameter uploads and supporting deterministic simulation time.
class RecordingArgonWaterBody:
	extends ArgonWaterBody

	## Recorded shader parameter values keyed by uniform StringName.
	var recorded_params: Dictionary = {}
	## Controlled simulation clock in seconds for deterministic ripple age tests.
	var fake_time: float = 10.0

	## Records every shader parameter upload before forwarding to RenderingServer.
	func _set_shader_param(param: StringName, value: Variant) -> void:
		recorded_params[param] = value
		super._set_shader_param(param, value)

	## Returns controlled simulation time for deterministic ripple expiration and wave math.
	func _get_water_time() -> float:
		return fake_time


## Instance of ArgonWaterBody under test.
var _water: ArgonWaterBody = null


## Instantiates a fresh ArgonWaterBody with an isolated ShaderMaterial before each test.
func before_each() -> void:
	_water = ARGON_WATER_SCENE.instantiate() as ArgonWaterBody
	if _water.material_override is ShaderMaterial:
		var dup_mat: ShaderMaterial = (
			(_water.material_override as ShaderMaterial).duplicate() as ShaderMaterial
		)
		_water.material_override = dup_mat
	add_child_autofree(_water)


## Cleans up test ArgonWaterBody reference after each test.
func after_each() -> void:
	if is_instance_valid(_water) and not _water.is_queued_for_deletion():
		_water.queue_free()
	_water = null


## Creates a RecordingArgonWaterBody from the real scene with an isolated ShaderMaterial.
func _create_recording_water() -> RecordingArgonWaterBody:
	var node: Node = ARGON_WATER_SCENE.instantiate()
	node.set_script(RecordingArgonWaterBody)
	var body: RecordingArgonWaterBody = node as RecordingArgonWaterBody
	if body.material_override is ShaderMaterial:
		var dup_mat: ShaderMaterial = (
			(body.material_override as ShaderMaterial).duplicate() as ShaderMaterial
		)
		body.material_override = dup_mat
	add_child_autofree(body)
	return body


## Verifies PARAM_ACTIVE_RIPPLE_COUNT constant and initial zeroed GPU state after _ready().
func test_active_ripple_count_constant_and_initial_state() -> void:
	assert_eq(
		ArgonWaterBody.PARAM_ACTIVE_RIPPLE_COUNT,
		&"active_ripple_count",
		"PARAM_ACTIVE_RIPPLE_COUNT must match shader uniform name."
	)
	assert_eq(_water._active_ripple_count, 0, "Initial _active_ripple_count must be 0.")
	assert_eq(_water._ripple_head, 0, "Initial _ripple_head must be 0.")
	assert_true(_water._material_rid.is_valid(), "Material RID must be cached after _ready().")

	var spy: RecordingArgonWaterBody = _create_recording_water()
	assert_true(
		spy.recorded_params.has(ArgonWaterBody.PARAM_ACTIVE_RIPPLE_COUNT),
		"_ready() -> _sync_wave_uniforms() must upload active_ripple_count."
	)
	assert_eq(
		int(spy.recorded_params[ArgonWaterBody.PARAM_ACTIVE_RIPPLE_COUNT]),
		0,
		"Initial GPU active_ripple_count uniform must be 0."
	)


## Verifies spawn_ripple increments active count, clamps at MAX_RIPPLES on wrap-around, and syncs.
func test_spawn_ripple_increments_and_clamps_active_count() -> void:
	var body: RecordingArgonWaterBody = _create_recording_water()
	for i: int in range(1, 5):
		body.fake_time = 10.0 + float(i) * 0.1
		body.spawn_ripple(Vector3(float(i), 0.0, float(i)), 0.35)
		assert_eq(
			body._active_ripple_count,
			i,
			"Spawning ripple #%d should set _active_ripple_count to %d." % [i, i]
		)
		assert_eq(body._ripple_head, i, "Spawning ripple #%d should advance _ripple_head." % i)
		assert_eq(
			int(body.recorded_params[ArgonWaterBody.PARAM_ACTIVE_RIPPLE_COUNT]),
			i,
			"GPU active_ripple_count uniform must sync to %d." % i
		)

	for i: int in range(5, ArgonWaterBody.MAX_RIPPLES + 7):
		body.fake_time = 10.0 + float(i) * 0.05
		body.spawn_ripple(Vector3(float(i), 0.0, 0.0), 0.4)

	assert_eq(
		body._active_ripple_count,
		ArgonWaterBody.MAX_RIPPLES,
		"_active_ripple_count must clamp at MAX_RIPPLES after wrap-around."
	)
	assert_eq(
		body._ripple_head,
		(ArgonWaterBody.MAX_RIPPLES + 6) % ArgonWaterBody.MAX_RIPPLES,
		"_ripple_head must wrap modulo MAX_RIPPLES."
	)
	assert_eq(
		int(body.recorded_params[ArgonWaterBody.PARAM_ACTIVE_RIPPLE_COUNT]),
		ArgonWaterBody.MAX_RIPPLES,
		"GPU active_ripple_count uniform must clamp at MAX_RIPPLES."
	)


## Verifies partial expiry compacts live ripples, preserves CPU height/normals, and resets at 0.
func test_partial_expiry_compacts_slots_and_preserves_cpu_wave_outputs() -> void:
	var body: RecordingArgonWaterBody = _create_recording_water()
	body.fake_time = 10.0
	body.spawn_ripple(Vector3(1.0, 0.0, 1.0), 0.5)
	body.fake_time = 12.0
	body.spawn_ripple(Vector3(3.0, 0.0, 2.0), 0.45)
	body.fake_time = 13.0
	body.spawn_ripple(Vector3(5.0, 0.0, 4.0), 0.35)

	assert_eq(body._active_ripple_count, 3)
	assert_eq(body._ripple_head, 3)

	var expected_slot_0: Vector4 = body._ripples[1]
	var expected_slot_1: Vector4 = body._ripples[2]

	# Advance clock so slot 0 (t=10.0) has age 4.2 >= RIPPLE_MAX_AGE while slots 1 & 2 stay alive.
	body.fake_time = 14.2
	var sample_positions: Array[Vector3] = [
		Vector3(2.5, 0.0, 2.0),
		Vector3(3.6, 0.0, 2.4),
		Vector3(4.8, 0.0, 3.7),
	]
	var heights_before: Array[float] = []
	var normals_before: Array[Vector3] = []
	for pos: Vector3 in sample_positions:
		heights_before.append(body.get_wave_height_at_pos(pos))
		normals_before.append(body.get_water_surface_normal(pos))

	body._expire_old_ripples(body.fake_time)

	assert_eq(body._active_ripple_count, 2, "Compaction must leave 2 live ripples.")
	assert_eq(body._ripple_head, 2, "_ripple_head must point to first empty compacted slot.")
	assert_eq(body._ripples[0], expected_slot_0, "Live ripple 1 must compact into index 0.")
	assert_eq(body._ripples[1], expected_slot_1, "Live ripple 2 must compact into index 1.")
	assert_eq(body._ripples[2], Vector4.ZERO, "Trailing slot 2 must be zeroed after compaction.")
	assert_eq(body._ripple_packed[2], Vector4.ZERO, "Packed trailing slot 2 must be zeroed.")
	assert_eq(
		int(body.recorded_params[ArgonWaterBody.PARAM_ACTIVE_RIPPLE_COUNT]),
		2,
		"GPU active_ripple_count uniform must update to 2 after compaction."
	)
	var uploaded_ripples: PackedVector4Array = (
		body.recorded_params[ArgonWaterBody.PARAM_RIPPLES] as PackedVector4Array
	)
	assert_eq(uploaded_ripples[0], expected_slot_0, "Uploaded slot 0 must match compacted ripple.")
	assert_eq(uploaded_ripples[1], expected_slot_1, "Uploaded slot 1 must match compacted ripple.")
	assert_eq(uploaded_ripples[2], Vector4.ZERO, "Uploaded slot 2 must be zeroed.")

	for idx: int in range(sample_positions.size()):
		var pos: Vector3 = sample_positions[idx]
		var height_after: float = body.get_wave_height_at_pos(pos)
		var normal_after: Vector3 = body.get_water_surface_normal(pos)
		assert_almost_eq(
			height_after,
			heights_before[idx],
			0.0001,
			"CPU wave height must remain identical after partial expiry compaction."
		)
		assert_almost_eq(
			normal_after.distance_to(normals_before[idx]),
			0.0,
			0.0001,
			"CPU surface normal must remain identical after partial expiry compaction."
		)

	# Spawning after compaction must write into compacted tail slot 2 without overwriting 0 or 1.
	body.fake_time = 14.5
	body.spawn_ripple(Vector3(-2.0, 0.0, -2.0), 0.3)
	assert_eq(body._active_ripple_count, 3)
	assert_eq(body._ripple_head, 3)
	assert_eq(body._ripples[0], expected_slot_0)
	assert_eq(body._ripples[1], expected_slot_1)
	assert_almost_eq(body._ripples[2].x, -2.0, 0.0001)

	# Expire all remaining ripples and confirm full reset to 0.
	body.fake_time = 20.0
	body._expire_old_ripples(body.fake_time)
	assert_eq(body._active_ripple_count, 0, "All expired ripples must reset count to 0.")
	assert_eq(body._ripple_head, 0, "All expired ripples must reset _ripple_head to 0.")
	assert_eq(
		int(body.recorded_params[ArgonWaterBody.PARAM_ACTIVE_RIPPLE_COUNT]),
		0,
		"GPU active_ripple_count uniform must reset to 0 when all ripples expire."
	)
	for slot: int in range(ArgonWaterBody.MAX_RIPPLES):
		assert_eq(body._ripples[slot], Vector4.ZERO, "All ripple slots must be zeroed.")


## Verifies wrap-around expiry compacts surviving prefix/suffix slots cleanly with zeroed tail.
func test_full_wrap_around_expiry_compaction() -> void:
	var body: RecordingArgonWaterBody = _create_recording_water()
	for i: int in range(18):
		body.fake_time = 10.0 + float(i) * 0.2
		body.spawn_ripple(Vector3(float(i), 0.0, float(i)), 0.4)

	assert_eq(body._active_ripple_count, ArgonWaterBody.MAX_RIPPLES)
	assert_eq(body._ripple_head, 2)

	# At t=15.05: slots 2..5 (t=10.4..11.0) have age >= 4.05 >= 4.0 while 12 others stay live.
	body.fake_time = 15.05
	body._expire_old_ripples(body.fake_time)

	assert_eq(body._active_ripple_count, 12, "12 ripples must survive wrap-around expiry.")
	assert_eq(body._ripple_head, 12, "_ripple_head must point to index 12 after compaction.")
	assert_eq(
		int(body.recorded_params[ArgonWaterBody.PARAM_ACTIVE_RIPPLE_COUNT]),
		12,
		"GPU active_ripple_count must update to 12 after wrap-around expiry."
	)
	for i: int in range(12):
		assert_gt(body._ripples[i].w, 0.001, "Compacted slot %d must remain live." % i)
	for i: int in range(12, ArgonWaterBody.MAX_RIPPLES):
		assert_eq(body._ripples[i], Vector4.ZERO, "Trailing slot %d must be zeroed." % i)


## Verifies _sync_wave_uniforms pushes active_ripple_count to a newly swapped ShaderMaterial.
func test_sync_wave_uniforms_pushes_active_ripple_count_on_material_swap() -> void:
	var body: RecordingArgonWaterBody = _create_recording_water()
	body.spawn_ripple(Vector3(1.0, 0.0, 1.0), 0.3)
	body.spawn_ripple(Vector3(2.0, 0.0, 2.0), 0.4)
	body.recorded_params.clear()

	var shader: Shader = load(ARGON_SHADER_PATH) as Shader
	var swapped_mat: ShaderMaterial = ShaderMaterial.new()
	swapped_mat.shader = shader
	body.material_override = swapped_mat
	body._sync_wave_uniforms()

	assert_true(
		body.recorded_params.has(ArgonWaterBody.PARAM_ACTIVE_RIPPLE_COUNT),
		"_sync_wave_uniforms must push active_ripple_count on material swap."
	)
	assert_eq(
		int(body.recorded_params[ArgonWaterBody.PARAM_ACTIVE_RIPPLE_COUNT]),
		2,
		"_sync_wave_uniforms must upload current active_ripple_count to swapped material."
	)


## Verifies argon_water.gdshader compiles cleanly and enforces active_ripple_count loop gating.
func test_argon_water_shader_compilation_and_invariants() -> void:
	var shader: Shader = load(ARGON_SHADER_PATH) as Shader
	assert_not_null(shader, "argon_water.gdshader must load cleanly.")
	assert_eq(
		shader.get_mode(), Shader.MODE_SPATIAL, "ArgonWaterBody shader must be a spatial shader."
	)

	var uniforms: Array = shader.get_shader_uniform_list(true)
	var uniform_names: Array[String] = []
	for entry: Variant in uniforms:
		if entry is Dictionary:
			var info: Dictionary = entry as Dictionary
			uniform_names.append(str(info.get("name", "")))

	assert_true(
		uniform_names.has("active_ripple_count"),
		"Shader must expose uniform int active_ripple_count."
	)
	assert_true(uniform_names.has("ripples"), "Shader must preserve uniform vec4 ripples[16].")

	var code: String = shader.code
	assert_true(
		code.contains("uniform int active_ripple_count = 0;"),
		"Shader must default active_ripple_count to 0 for legacy/uninitialized materials."
	)
	assert_true(
		code.contains("if (active_ripple_count > 0)"),
		"eval_waves_and_ripples() must skip the ripple loop when active_ripple_count <= 0."
	)
	assert_true(
		code.contains("min(active_ripple_count, MAX_RIPPLES)"),
		"Ripple loop must bound iteration count with min(active_ripple_count, MAX_RIPPLES)."
	)
	assert_false(
		code.contains("for (int i = 0; i < MAX_RIPPLES; i++)"),
		"Unconditional MAX_RIPPLES loop must not return in argon_water.gdshader."
	)


## Verifies default 16x16 BoxMesh vertex ripple check reduction from 6,336 to 0 on calm water.
func test_default_box_mesh_calm_vertex_ripple_check_reduction() -> void:
	var spy: RecordingArgonWaterBody = _create_recording_water()
	var box: BoxMesh = spy.mesh as BoxMesh
	assert_not_null(box, "Default ArgonWaterBody must use a BoxMesh.")
	assert_eq(box.subdivide_width, 16, "Default 16x4x16 ArgonWaterBody must use 16 width subdivs.")
	assert_eq(box.subdivide_depth, 16, "Default 16x4x16 ArgonWaterBody must use 16 depth subdivs.")

	var arrays: Array = box.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
	var top_half_vertices: int = 0
	for v: Vector3 in verts:
		if v.y > 0.0:
			top_half_vertices += 1

	assert_eq(
		top_half_vertices,
		396,
		"Default 16x16 BoxMesh must have 396 top-half vertices entering eval_waves_and_ripples()."
	)
	var checks_before: int = top_half_vertices * ArgonWaterBody.MAX_RIPPLES
	var active_count: int = int(spy.recorded_params[ArgonWaterBody.PARAM_ACTIVE_RIPPLE_COUNT])
	var checks_after: int = top_half_vertices * mini(active_count, ArgonWaterBody.MAX_RIPPLES)
	assert_eq(checks_before, 6336, "Baseline calm draw call performed 6,336 ripple checks.")
	assert_eq(checks_after, 0, "Optimized calm draw call must perform 0 ripple checks.")
