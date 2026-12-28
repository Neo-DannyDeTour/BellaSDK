## Unit tests for LoadingScreen shader cache wiring, session skip, RID dedup, and ShaderPrewarm.
class_name TestShaderWarmupAndPrewarm
extends GutTest

const GRAPHICS_MANAGER_SCRIPT = preload("res://core/graphics_manager.gd")
const LOADING_SCREEN_SCENE: PackedScene = preload("res://ui/loading_screen_anim.tscn")
const SHADER_CACHE_PATH: String = "res://core/shader_cache.tres"


## Subclass of [LoadingScreen] that bypasses headless guard and threaded scene load for unit tests.
class TestableWarmupLoadingScreen:
	extends LoadingScreen

	var compile_invocations: int = 0

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		set_process(false)

	func _is_headless_display() -> bool:
		return false

	func _has_full_production_assets() -> bool:
		return true

	func _compile_materials_budgeted() -> void:
		compile_invocations += 1
		await super._compile_materials_budgeted()


## Subclass of [LoadingScreen] keeping the default headless guard while disabling threaded _ready.
class HeadlessGuardLoadingScreen:
	extends LoadingScreen

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		set_process(false)

	func _has_full_production_assets() -> bool:
		return true


## Subclass of [ShaderPrewarm] targeting a custom scan root with manual _process stepping.
class TestableShaderPrewarm:
	extends ShaderPrewarm

	var scan_root_override: Node = null

	func _ready() -> void:
		set_process(false)
		set_physics_process(false)

	func _is_headless_display() -> bool:
		return false

	func _get_scan_root() -> Node:
		return scan_root_override


var _preloaded_shader_cache: ShaderCache = null


func before_all() -> void:
	if AssetAvailability.has_full_production_assets():
		_preloaded_shader_cache = (
			AssetResolver.try_load(SHADER_CACHE_PATH, &"loading_screen") as ShaderCache
		)


func after_all() -> void:
	_preloaded_shader_cache = null


func before_each() -> void:
	LoadingScreen.is_transition_active = false
	LoadingScreen.reset_session_warmup()


func after_each() -> void:
	LoadingScreen.is_transition_active = false
	LoadingScreen.reset_session_warmup()


## Verifies loading_screen_anim.tscn defers core/shader_cache.tres loading to full-asset mode.
func test_loading_screen_scene_has_baked_shader_cache_wired() -> void:
	var loader: LoadingScreen = LOADING_SCREEN_SCENE.instantiate() as LoadingScreen
	assert_not_null(loader, "loading_screen_anim.tscn must instantiate as LoadingScreen.")
	if not is_instance_valid(loader):
		return

	assert_eq(
		LoadingScreen.SHADER_CACHE_PATH,
		SHADER_CACHE_PATH,
		"LoadingScreen.SHADER_CACHE_PATH must point to res://core/shader_cache.tres."
	)
	assert_null(
		loader.baked_shader_cache,
		"loading_screen_anim.tscn must not eagerly wire core/shader_cache.tres for clean clones."
	)
	if AssetAvailability.has_full_production_assets():
		loader._resolve_optional_production_assets()
		assert_not_null(
			loader.baked_shader_cache,
			"Full-asset mode must dynamically resolve core/shader_cache.tres."
		)
		if is_instance_valid(loader.baked_shader_cache):
			assert_eq(
				loader.baked_shader_cache.resource_path,
				SHADER_CACHE_PATH,
				"baked_shader_cache must point to res://core/shader_cache.tres."
			)
			assert_eq(
				loader.baked_shader_cache.materials.size(),
				789,
				"core/shader_cache.tres must contain 789 baked material entries."
			)
	loader.free()


## Verifies LoadingScreen skips GPU SubViewport allocation when DisplayServer is headless.
func test_loading_screen_skips_subviewport_warmup_in_headless() -> void:
	var loader: HeadlessGuardLoadingScreen = HeadlessGuardLoadingScreen.new()
	_attach_loading_screen_children(loader)
	var cache: ShaderCache = ShaderCache.new()
	cache.materials = [StandardMaterial3D.new(), StandardMaterial3D.new()]
	loader.baked_shader_cache = cache
	add_child_autofree(loader)

	loader._start_shader_warmup()

	assert_null(
		loader._warmup_viewport,
		"Headless display must not allocate a GPU SubViewport during warmup."
	)
	assert_true(
		loader._is_warmup_complete,
		"Warmup must complete immediately when skipped in headless mode."
	)
	assert_false(
		LoadingScreen.is_session_warmup_completed(),
		"Headless skip must not mark session warmup as completed."
	)


## Verifies LoadingScreen warms once per session, records RIDs, and reruns after invalidation.
func test_loading_screen_session_warmup_runs_once_records_rids_and_invalidates() -> void:
	var mat_a: StandardMaterial3D = StandardMaterial3D.new()
	var mat_b: StandardMaterial3D = StandardMaterial3D.new()
	var mat_c: StandardMaterial3D = StandardMaterial3D.new()
	var cache: ShaderCache = ShaderCache.new()
	cache.materials = [mat_a, mat_b, mat_c]

	var first_loader: TestableWarmupLoadingScreen = TestableWarmupLoadingScreen.new()
	_attach_loading_screen_children(first_loader)
	first_loader.baked_shader_cache = cache
	add_child_autofree(first_loader)

	first_loader._start_shader_warmup()
	var guard_frames: int = 0
	while not first_loader._is_warmup_complete and guard_frames < 20:
		await get_tree().process_frame
		guard_frames += 1

	assert_true(first_loader._is_warmup_complete, "First load warmup should complete.")
	assert_eq(
		first_loader.compile_invocations,
		1,
		"First load should execute _compile_materials_budgeted()."
	)
	assert_true(
		LoadingScreen.is_session_warmup_completed(),
		"Session warmup should be marked completed after first load."
	)
	assert_true(GRAPHICS_MANAGER_SCRIPT.is_material_rid_warmed(mat_a.get_rid()))
	assert_true(GRAPHICS_MANAGER_SCRIPT.is_material_rid_warmed(mat_b.get_rid()))
	assert_true(GRAPHICS_MANAGER_SCRIPT.is_material_rid_warmed(mat_c.get_rid()))

	# Second load in the same session must skip duplicate baked warmup.
	var second_loader: TestableWarmupLoadingScreen = TestableWarmupLoadingScreen.new()
	_attach_loading_screen_children(second_loader)
	second_loader.baked_shader_cache = cache
	add_child_autofree(second_loader)

	second_loader._start_shader_warmup()
	assert_true(
		second_loader._is_warmup_complete, "Second load should mark warmup complete immediately."
	)
	assert_eq(
		second_loader.compile_invocations,
		0,
		"Second load in the same session must skip duplicate baked warmup."
	)
	assert_null(
		second_loader._warmup_viewport, "Second load must not allocate a warmup SubViewport."
	)

	# Invalidating graphics pipeline state clears warmed RIDs and allows warmup to run again.
	GRAPHICS_MANAGER_SCRIPT.invalidate_shader_warmup()
	assert_false(
		LoadingScreen.is_session_warmup_completed(),
		"Invalidating shader warmup must clear session warmup state."
	)
	assert_eq(
		GRAPHICS_MANAGER_SCRIPT.get_warmed_material_count(),
		0,
		"Invalidating shader warmup must clear recorded RIDs."
	)


## Verifies ShaderPrewarm skips warmed mesh/CSG RIDs while keeping MultiMesh and uncached mats.
func test_shader_prewarm_skips_warmed_mesh_rids_and_keeps_multimesh_and_uncached() -> void:
	var mat_warmed: StandardMaterial3D = StandardMaterial3D.new()
	var mat_uncached: StandardMaterial3D = StandardMaterial3D.new()

	var scene_root: Node3D = Node3D.new()
	add_child_autofree(scene_root)

	var warmed_mesh: MeshInstance3D = MeshInstance3D.new()
	warmed_mesh.mesh = BoxMesh.new()
	warmed_mesh.material_override = mat_warmed
	scene_root.add_child(warmed_mesh)

	var warmed_csg: CSGBox3D = CSGBox3D.new()
	warmed_csg.material = mat_warmed
	scene_root.add_child(warmed_csg)

	var uncached_mesh: MeshInstance3D = MeshInstance3D.new()
	uncached_mesh.mesh = BoxMesh.new()
	uncached_mesh.material_override = mat_uncached
	scene_root.add_child(uncached_mesh)

	var mm_inst: MultiMeshInstance3D = MultiMeshInstance3D.new()
	var mm: MultiMesh = MultiMesh.new()
	mm.mesh = BoxMesh.new()
	mm_inst.multimesh = mm
	mm_inst.material_override = mat_warmed
	scene_root.add_child(mm_inst)

	# Baseline (bypassed LoadingScreen): no RIDs pre-warmed.
	var bypassed_prewarm: TestableShaderPrewarm = TestableShaderPrewarm.new()
	bypassed_prewarm.scan_root_override = scene_root
	bypassed_prewarm._settle_remaining = 0
	add_child_autofree(bypassed_prewarm)
	bypassed_prewarm._step_scene_material_scan()
	var bypassed_mesh_count: int = bypassed_prewarm._mesh_materials.size()
	assert_eq(bypassed_mesh_count, 2, "Bypassed load should collect both mesh materials.")
	assert_eq(
		bypassed_prewarm._multimesh_materials.size(),
		1,
		"Bypassed load should collect the MultiMesh material."
	)

	# After LoadingScreen warms mat_warmed: ShaderPrewarm skips it for regular meshes/CSG.
	GRAPHICS_MANAGER_SCRIPT.register_warmed_material_rid(mat_warmed.get_rid())
	var dedup_prewarm: TestableShaderPrewarm = TestableShaderPrewarm.new()
	dedup_prewarm.scan_root_override = scene_root
	dedup_prewarm._settle_remaining = 0
	add_child_autofree(dedup_prewarm)
	dedup_prewarm._step_scene_material_scan()

	assert_lt(
		dedup_prewarm._mesh_materials.size(),
		bypassed_mesh_count,
		"Warmed load must queue fewer mesh materials than a bypassed load."
	)
	assert_eq(
		dedup_prewarm._mesh_materials.size(),
		1,
		"Only the uncached mesh material should remain queued."
	)
	assert_same(dedup_prewarm._mesh_materials[0], mat_uncached)
	assert_eq(
		dedup_prewarm._multimesh_materials.size(),
		1,
		"MultiMeshInstance3D material must be kept even when its RID was warmed on a quad."
	)
	assert_same(dedup_prewarm._multimesh_materials[0], mat_warmed)


## Verifies ShaderPrewarm spreads scene scanning across multiple frames when exceeding node budget.
func test_shader_prewarm_incremental_scan_spreads_across_frames() -> void:
	var scene_root: Node3D = Node3D.new()
	add_child_autofree(scene_root)

	var mat_count: int = 20
	for idx: int in range(mat_count):
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.mesh = BoxMesh.new()
		mi.material_override = StandardMaterial3D.new()
		scene_root.add_child(mi)

	var prewarm: TestableShaderPrewarm = TestableShaderPrewarm.new()
	prewarm.scan_root_override = scene_root
	prewarm._settle_remaining = 0
	prewarm._scan_node_budget = 5
	add_child_autofree(prewarm)

	prewarm._process(0.016)
	assert_false(
		prewarm._scan_complete,
		"First scan frame should not complete when scene exceeds node budget."
	)
	assert_false(prewarm._initialized, "Proxy pools must not initialize before scan completes.")
	assert_eq(prewarm._scan_frames, 1)

	var guard: int = 0
	while not prewarm._scan_complete and guard < 20:
		prewarm._process(0.016)
		guard += 1

	assert_true(prewarm._scan_complete, "Incremental scan should complete within bounded frames.")
	assert_gt(prewarm._scan_frames, 1, "Scene exceeding node budget must span multiple frames.")
	assert_eq(
		prewarm._mesh_materials.size(),
		mat_count,
		"Incremental scan must still collect every unique scene material."
	)


## Verifies ShaderPrewarm throttles batch size to 1 when delta exceeds 0.018 seconds.
func test_shader_prewarm_throttles_batch_size_when_delta_exceeds_budget() -> void:
	var scene_root: Node3D = Node3D.new()
	add_child_autofree(scene_root)

	for idx: int in range(15):
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.mesh = BoxMesh.new()
		mi.material_override = StandardMaterial3D.new()
		scene_root.add_child(mi)

	var prewarm: TestableShaderPrewarm = TestableShaderPrewarm.new()
	prewarm.scan_root_override = scene_root
	prewarm._settle_remaining = 0
	add_child_autofree(prewarm)

	# Frame 1: exceeds 0.018s budget -> scan finishes and first batch must throttle to 1.
	prewarm._process(0.025)
	assert_true(prewarm._initialized)
	assert_eq(
		prewarm._last_batch_size,
		ShaderPrewarm.THROTTLED_BATCH_SIZE,
		"Batch size must throttle to 1 when frame delta exceeds 0.018 seconds."
	)
	assert_eq(prewarm._mesh_cursor, 1)

	# Hold batch for FRAMES_PER_BATCH frames.
	for _frame: int in range(ShaderPrewarm.FRAMES_PER_BATCH):
		prewarm._process(0.016)

	# Next batch under budget (<= 0.018s) should restore full BATCH_SIZE.
	prewarm._process(0.016)
	assert_eq(
		prewarm._last_batch_size,
		ShaderPrewarm.BATCH_SIZE,
		"Batch size should restore to BATCH_SIZE when frame delta is within budget."
	)
	assert_eq(prewarm._mesh_cursor, 1 + ShaderPrewarm.BATCH_SIZE)


## Attaches the minimal child hierarchy expected by [LoadingScreen] @onready references.
func _attach_loading_screen_children(loader: LoadingScreen) -> void:
	var visual_root: Control = Control.new()
	visual_root.name = "VisualRoot"
	loader.add_child(visual_root)

	var static_splash: TextureRect = TextureRect.new()
	static_splash.name = "StaticSplash"
	visual_root.add_child(static_splash)

	var center: CenterContainer = CenterContainer.new()
	center.name = "CenterContainer"
	visual_root.add_child(center)

	var anchor: Control = Control.new()
	anchor.name = "SpriteAnchor"
	center.add_child(anchor)

	var anim: AnimatedSprite2D = AnimatedSprite2D.new()
	anim.name = "AnimatedSprite2D"
	anchor.add_child(anim)

	var pbar: ProgressBar = ProgressBar.new()
	pbar.name = "ProgressBar"
	anchor.add_child(pbar)

	var audio: AudioStreamPlayer = AudioStreamPlayer.new()
	audio.name = "AudioStreamPlayer"
	visual_root.add_child(audio)
