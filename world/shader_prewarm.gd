## In-world gameplay PSO prewarmer compiling scene materials in the active viewport.
class_name ShaderPrewarm
extends Node3D

## Preloaded graphics manager script used for static warmed material RID queries.
const GRAPHICS_MANAGER_SCRIPT = preload("res://core/graphics_manager.gd")

## Number of frames to wait after ready so camera and GraphicsManager pipeline settle.
const SETTLE_FRAMES: int = 2

## Number of rendered frames each material batch stays visible for shadow and color passes.
const FRAMES_PER_BATCH: int = 2

## Maximum unique materials compiled concurrently per batch to bound frame spike duration.
const BATCH_SIZE: int = 2

## Frame delta threshold in seconds above which batch size throttles down to 1.
const FRAME_BUDGET_SEC: float = 0.016

## Reduced batch size used when the previous frame exceeded [constant FRAME_BUDGET_SEC].
const THROTTLED_BATCH_SIZE: int = 1

## Maximum number of scene nodes visited per frame during incremental material scanning.
const SCAN_NODES_PER_FRAME: int = 128

## Distance in meters in front of the active camera where tiny proxy meshes are anchored.
const PROXY_FORWARD_OFFSET: float = 1.5

## Sub-pixel scale applied to proxy meshes so compilation is invisible to the player.
const PROXY_SCALE: Vector3 = Vector3(0.002, 0.002, 0.002)

## Generous cull margin ensuring proxy meshes are never frustum-culled during prewarm.
const PROXY_CULL_MARGIN: float = 16384.0

## Property name queried on CSG primitive nodes for their assigned surface material.
const PROP_CSG_MATERIAL: StringName = &"material"

## When true, keeps this node alive and idle between streamed cell prewarm batches.
@export var keep_alive_for_streaming: bool = false

## Frames remaining before scene scanning and proxy allocation begins.
var _settle_remaining: int = SETTLE_FRAMES

## True once scene materials have been collected and proxy pools allocated.
var _initialized: bool = false

## True once incremental scene scanning has been initialized.
var _scan_started: bool = false

## True once the incremental scene scan has visited all nodes.
var _scan_complete: bool = false

## Explicit DFS node stack persisted across frames for incremental scanning.
var _scan_stack: Array[Node] = []

## Deduplication table of standard mesh/CSG material RIDs encountered during scanning.
var _seen_mesh_rids: Dictionary[RID, bool] = {}

## Deduplication table of MultiMesh material RIDs encountered during scanning.
var _seen_mm_rids: Dictionary[RID, bool] = {}

## Persistent set of standard mesh/CSG material RIDs already compiled across batches.
var _compiled_mesh_rids: Dictionary[RID, bool] = {}

## Persistent set of MultiMesh material RIDs already compiled across batches.
var _compiled_mm_rids: Dictionary[RID, bool] = {}

## Per-frame node visit budget used during incremental scene scanning.
var _scan_node_budget: int = SCAN_NODES_PER_FRAME

## Number of frames spent scanning scene nodes before batch compilation began.
var _scan_frames: int = 0

## Number of materials assigned in the most recent compilation batch.
var _last_batch_size: int = 0

## Unique spatial materials collected from standard meshes and CSG nodes.
var _mesh_materials: Array[Material] = []

## Unique spatial materials collected from MultiMeshInstance3D nodes.
var _multimesh_materials: Array[Material] = []

## Cursor index into [member _mesh_materials] for the next batch.
var _mesh_cursor: int = 0

## Cursor index into [member _multimesh_materials] for the next batch.
var _multimesh_cursor: int = 0

## Remaining frames to keep the currently assigned proxy batch alive.
var _batch_frames_left: int = 0

## Total process frames elapsed while compiling batches, used for diagnostics.
var _total_frames: int = 0

## Reusable cube geometry providing normals, tangents, and UVs for PSO vertex formats.
var _proxy_mesh: BoxMesh = null

## Pool of tiny MeshInstance3D proxies compiling regular spatial pipelines.
var _mesh_proxies: Array[MeshInstance3D] = []

## Pool of tiny 1-instance MultiMeshInstance3D proxies compiling instanced pipelines.
var _multimesh_proxies: Array[MultiMeshInstance3D] = []


## Returns true when running under the headless display driver.
func _is_headless_display() -> bool:
	return DisplayServer.get_name() == "headless"


## Returns the root scene node to scan for uncached materials.
func _get_scan_root() -> Node:
	var tree: SceneTree = get_tree()
	if not is_instance_valid(tree):
		return null
	return tree.current_scene


## Enqueues a newly streamed [param root] subtree for incremental material prewarming.
func enqueue_subtree(root: Node) -> void:
	if _is_headless_display() or not is_instance_valid(root):
		return
	_scan_stack.append(root)
	_scan_started = true
	_scan_complete = false
	set_process(true)


## Starts prewarm lifecycle or exits immediately in headless environments.
func _ready() -> void:
	if _is_headless_display():
		set_process(false)
		queue_free()
		return
	set_process(true)
	set_physics_process(false)


## Cleans up pooled proxy nodes on exit.
func _exit_tree() -> void:
	_clear_proxies()


## Advances settle countdown, scans scene incrementally, and steps frame-paced PSO batches.
func _process(delta: float) -> void:
	if _settle_remaining > 0:
		_settle_remaining -= 1
		return

	if not _scan_complete:
		_step_scene_material_scan()
		if not _scan_complete:
			return

	if not _initialized:
		_initialized = true
		if _mesh_materials.is_empty() and _multimesh_materials.is_empty():
			_finish_prewarm()
			return
		_allocate_proxy_pools()
		_assign_next_batch(_compute_batch_limit(delta))
		_update_anchor_to_camera()
		return

	_total_frames += 1
	_update_anchor_to_camera()

	if _batch_frames_left > 0:
		_batch_frames_left -= 1
		return

	if _has_pending_materials():
		_allocate_proxy_pools()
		_assign_next_batch(_compute_batch_limit(delta))
		return

	_finish_prewarm()


## Computes the per-batch material limit based on streaming mode and frame [param delta].
func _compute_batch_limit(delta: float) -> int:
	if keep_alive_for_streaming or delta > FRAME_BUDGET_SEC:
		return THROTTLED_BATCH_SIZE
	return BATCH_SIZE


## Advances the incremental DFS walk over the active scene within the per-frame node budget.
func _step_scene_material_scan() -> void:
	if not _scan_started:
		_scan_started = true
		_seen_mesh_rids.clear()
		_seen_mm_rids.clear()
		_scan_stack.clear()
		var root_scene: Node = _get_scan_root()
		if not is_instance_valid(root_scene):
			_scan_complete = true
			return
		_scan_stack.append(root_scene)

	_scan_frames += 1
	var visited: int = 0
	var node_budget: int = maxi(_scan_node_budget, 1)

	while not _scan_stack.is_empty() and visited < node_budget:
		var current: Node = _scan_stack.pop_back()
		if not is_instance_valid(current) or current == self:
			continue
		if current is SubViewport:
			continue

		visited += 1
		if current is MeshInstance3D:
			_gather_mesh_instance_materials(current as MeshInstance3D, _seen_mesh_rids)
		elif current is MultiMeshInstance3D:
			_gather_multimesh_materials(current as MultiMeshInstance3D, _seen_mm_rids)
		elif current is CSGShape3D:
			_gather_csg_materials(current as CSGShape3D, _seen_mesh_rids)

		for child: Node in current.get_children():
			_scan_stack.append(child)

	if _scan_stack.is_empty():
		_scan_complete = true


## Extracts override, surface-override, and mesh materials from [param mesh_inst].
func _gather_mesh_instance_materials(
	mesh_inst: MeshInstance3D, seen_rids: Dictionary[RID, bool]
) -> void:
	if mesh_inst.name == &"VisionAssistMesh" or mesh_inst.has_meta(&"skip_shader_prewarm"):
		return
	_register_material(mesh_inst.material_override, _mesh_materials, seen_rids, _compiled_mesh_rids)
	_register_material(mesh_inst.material_overlay, _mesh_materials, seen_rids, _compiled_mesh_rids)

	var mesh: Mesh = mesh_inst.mesh
	if not is_instance_valid(mesh):
		return
	var surface_count: int = mesh.get_surface_count()
	for surf_idx: int in range(surface_count):
		var override_mat: Material = mesh_inst.get_surface_override_material(surf_idx)
		if is_instance_valid(override_mat):
			_register_material(override_mat, _mesh_materials, seen_rids, _compiled_mesh_rids)
		var surf_mat: Material = mesh.surface_get_material(surf_idx)
		if is_instance_valid(surf_mat):
			_register_material(surf_mat, _mesh_materials, seen_rids, _compiled_mesh_rids)


## Extracts instanced materials from [param mm_inst] for MultiMesh PSO compilation.
func _gather_multimesh_materials(
	mm_inst: MultiMeshInstance3D, seen_rids: Dictionary[RID, bool]
) -> void:
	_register_material(
		mm_inst.material_override, _multimesh_materials, seen_rids, _compiled_mm_rids, false
	)
	_register_material(
		mm_inst.material_overlay, _multimesh_materials, seen_rids, _compiled_mm_rids, false
	)

	var mm: MultiMesh = mm_inst.multimesh
	if not is_instance_valid(mm) or not is_instance_valid(mm.mesh):
		return
	var mesh: Mesh = mm.mesh
	var surface_count: int = mesh.get_surface_count()
	for surf_idx: int in range(surface_count):
		var surf_mat: Material = mesh.surface_get_material(surf_idx)
		if is_instance_valid(surf_mat):
			_register_material(surf_mat, _multimesh_materials, seen_rids, _compiled_mm_rids, false)


## Extracts surface materials from [param csg] nodes.
func _gather_csg_materials(csg: CSGShape3D, seen_rids: Dictionary[RID, bool]) -> void:
	_register_material(csg.material_override, _mesh_materials, seen_rids, _compiled_mesh_rids)
	var raw_mat: Variant = csg.get(PROP_CSG_MATERIAL)
	if raw_mat is Material:
		_register_material(raw_mat as Material, _mesh_materials, seen_rids, _compiled_mesh_rids)


## Appends [param mat] to [param target] if it is a unique, valid 3D spatial material.
## Skips RIDs in [param compiled_rids] and, when [param skip_warmed] is true, warmed RIDs.
func _register_material(
	mat: Material,
	target: Array[Material],
	seen_rids: Dictionary[RID, bool],
	compiled_rids: Dictionary[RID, bool],
	skip_warmed: bool = true
) -> void:
	if not is_instance_valid(mat):
		return
	if mat is CanvasItemMaterial or mat is ParticleProcessMaterial:
		return
	if mat is ShaderMaterial:
		var s_mat: ShaderMaterial = mat as ShaderMaterial
		if not is_instance_valid(s_mat.shader):
			return
		if s_mat.shader.get_mode() != Shader.MODE_SPATIAL:
			return
		if _overrides_clip_space_position(s_mat.shader):
			return
	var mat_rid: RID = mat.get_rid()
	if not mat_rid.is_valid() or seen_rids.has(mat_rid) or compiled_rids.has(mat_rid):
		return
	if skip_warmed and GRAPHICS_MANAGER_SCRIPT.is_material_rid_warmed(mat_rid):
		seen_rids[mat_rid] = true
		return
	seen_rids[mat_rid] = true
	target.append(mat)


## Returns true when [param shader] writes clip-space POSITION directly from local VERTEX.xy.
static func _overrides_clip_space_position(shader: Shader) -> bool:
	if not is_instance_valid(shader):
		return false
	var compact_code: String = (
		shader.code.replace(" ", "").replace("\t", "").replace("\n", "").replace("\r", "")
	)
	return compact_code.contains("POSITION=vec4(VERTEX.xy,")


## Allocates reusable tiny proxy pools lazily with occlusion culling bypassed.
func _allocate_proxy_pools() -> void:
	if not is_instance_valid(_proxy_mesh):
		_proxy_mesh = BoxMesh.new()
		_proxy_mesh.size = Vector3.ONE

	var target_mesh_count: int = mini(BATCH_SIZE, _mesh_materials.size())
	while _mesh_proxies.size() < target_mesh_count:
		var idx: int = _mesh_proxies.size()
		var proxy: MeshInstance3D = MeshInstance3D.new()
		proxy.name = "PrewarmMeshProxy_%d" % idx
		proxy.mesh = _proxy_mesh
		proxy.scale = PROXY_SCALE
		proxy.layers = CollisionLayers.RENDER_MASK_ENVIRONMENT
		proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		proxy.ignore_occlusion_culling = true
		proxy.extra_cull_margin = PROXY_CULL_MARGIN
		proxy.visible = false
		add_child(proxy)
		_mesh_proxies.append(proxy)

	var target_mm_count: int = mini(BATCH_SIZE, _multimesh_materials.size())
	while _multimesh_proxies.size() < target_mm_count:
		var idx: int = _multimesh_proxies.size()
		var mm: MultiMesh = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.instance_count = 1
		mm.mesh = _proxy_mesh
		mm.set_instance_transform(0, Transform3D.IDENTITY)

		var mm_proxy: MultiMeshInstance3D = MultiMeshInstance3D.new()
		mm_proxy.name = "PrewarmMMProxy_%d" % idx
		mm_proxy.multimesh = mm
		mm_proxy.scale = PROXY_SCALE
		mm_proxy.layers = CollisionLayers.RENDER_MASK_ENVIRONMENT
		mm_proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mm_proxy.ignore_occlusion_culling = true
		mm_proxy.extra_cull_margin = PROXY_CULL_MARGIN
		mm_proxy.visible = false
		add_child(mm_proxy)
		_multimesh_proxies.append(mm_proxy)


## Assigns the next batch of unique materials onto the pooled proxy nodes.
func _assign_next_batch(batch_limit: int = BATCH_SIZE) -> void:
	var effective_limit: int = maxi(batch_limit, 1)
	var assigned: int = 0

	for proxy: MeshInstance3D in _mesh_proxies:
		if _mesh_cursor < _mesh_materials.size() and assigned < effective_limit:
			var mesh_mat: Material = _mesh_materials[_mesh_cursor]
			proxy.material_override = mesh_mat
			proxy.visible = true
			var mesh_rid: RID = mesh_mat.get_rid()
			if mesh_rid.is_valid():
				_compiled_mesh_rids[mesh_rid] = true
			_mesh_cursor += 1
			assigned += 1
		else:
			proxy.material_override = null
			proxy.visible = false

	for mm_proxy: MultiMeshInstance3D in _multimesh_proxies:
		if _multimesh_cursor < _multimesh_materials.size() and assigned < effective_limit:
			var mm_mat: Material = _multimesh_materials[_multimesh_cursor]
			mm_proxy.material_override = mm_mat
			mm_proxy.visible = true
			var mm_rid: RID = mm_mat.get_rid()
			if mm_rid.is_valid():
				_compiled_mm_rids[mm_rid] = true
			_multimesh_cursor += 1
			assigned += 1
		else:
			mm_proxy.material_override = null
			mm_proxy.visible = false

	_last_batch_size = assigned
	_batch_frames_left = FRAMES_PER_BATCH


## Returns true if uncompiled materials remain in either queue.
func _has_pending_materials() -> bool:
	return _mesh_cursor < _mesh_materials.size() or _multimesh_cursor < _multimesh_materials.size()


## Anchors this node directly in front of the active gameplay camera each frame.
func _update_anchor_to_camera() -> void:
	var vp: Viewport = get_viewport()
	if not is_instance_valid(vp):
		return
	var cam: Camera3D = vp.get_camera_3d()
	if not is_instance_valid(cam):
		return
	global_position = cam.global_transform * Vector3(0.0, 0.0, -PROXY_FORWARD_OFFSET)


## Frees pooled proxies and clears cached references.
func _clear_proxies() -> void:
	for proxy: MeshInstance3D in _mesh_proxies:
		if is_instance_valid(proxy):
			proxy.queue_free()
	_mesh_proxies.clear()
	for mm_proxy: MultiMeshInstance3D in _multimesh_proxies:
		if is_instance_valid(mm_proxy):
			mm_proxy.queue_free()
	_multimesh_proxies.clear()
	_mesh_materials.clear()
	_multimesh_materials.clear()
	_scan_stack.clear()
	_seen_mesh_rids.clear()
	_seen_mm_rids.clear()
	_proxy_mesh = null


## Logs completion stats, frees or idles proxies, and exits when non-streaming.
func _finish_prewarm() -> void:
	var mesh_count: int = _mesh_materials.size()
	var mm_count: int = _multimesh_materials.size()
	print(
		(
			"ShaderPrewarm: Compiled %d mesh + %d multimesh materials in %d frames."
			% [mesh_count, mm_count, _total_frames]
		)
	)
	if keep_alive_for_streaming:
		for proxy: MeshInstance3D in _mesh_proxies:
			if is_instance_valid(proxy):
				proxy.material_override = null
				proxy.visible = false
		for mm_proxy: MultiMeshInstance3D in _multimesh_proxies:
			if is_instance_valid(mm_proxy):
				mm_proxy.material_override = null
				mm_proxy.visible = false
		_mesh_materials.clear()
		_multimesh_materials.clear()
		_mesh_cursor = 0
		_multimesh_cursor = 0
		_batch_frames_left = 0
		_last_batch_size = 0
		_initialized = false
		_seen_mesh_rids.clear()
		_seen_mm_rids.clear()
		set_process(false)
		return
	_clear_proxies()
	set_process(false)
	queue_free()
