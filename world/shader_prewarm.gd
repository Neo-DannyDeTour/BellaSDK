## In-world gameplay PSO prewarmer compiling scene materials in the active viewport.
class_name ShaderPrewarm
extends Node3D

## Number of frames to wait after ready so camera and GraphicsManager pipeline settle.
const SETTLE_FRAMES: int = 2

## Number of rendered frames each material batch stays visible for shadow and color passes.
const FRAMES_PER_BATCH: int = 2

## Maximum unique materials compiled concurrently per batch to bound frame spike duration.
const BATCH_SIZE: int = 12

## Distance in meters in front of the active camera where tiny proxy meshes are anchored.
const PROXY_FORWARD_OFFSET: float = 1.5

## Sub-pixel scale applied to proxy meshes so compilation is invisible to the player.
const PROXY_SCALE: Vector3 = Vector3(0.002, 0.002, 0.002)

## Generous cull margin ensuring proxy meshes are never frustum-culled during prewarm.
const PROXY_CULL_MARGIN: float = 16384.0

## Property name queried on CSG primitive nodes for their assigned surface material.
const PROP_CSG_MATERIAL: StringName = &"material"

## Frames remaining before scene scanning and proxy allocation begins.
var _settle_remaining: int = SETTLE_FRAMES

## True once scene materials have been collected and proxy pools allocated.
var _initialized: bool = false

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


## Starts prewarm lifecycle or exits immediately in headless environments.
func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		set_process(false)
		queue_free()
		return
	set_process(true)
	set_physics_process(false)


## Cleans up pooled proxy nodes on exit.
func _exit_tree() -> void:
	_clear_proxies()


## Advances settle countdown, collects materials, and steps frame-paced PSO batches.
func _process(_delta: float) -> void:
	if _settle_remaining > 0:
		_settle_remaining -= 1
		return

	if not _initialized:
		_initialized = true
		_collect_scene_materials()
		if _mesh_materials.is_empty() and _multimesh_materials.is_empty():
			_finish_prewarm()
			return
		_allocate_proxy_pools()
		_assign_next_batch()
		_update_anchor_to_camera()
		return

	_total_frames += 1
	_update_anchor_to_camera()

	if _batch_frames_left > 0:
		_batch_frames_left -= 1
		return

	if _has_pending_materials():
		_assign_next_batch()
		return

	_finish_prewarm()


## Walks the active scene tree to gather all unique spatial materials without occlusion bias.
func _collect_scene_materials() -> void:
	var tree: SceneTree = get_tree()
	if not is_instance_valid(tree):
		return
	var root_scene: Node = tree.current_scene
	if not is_instance_valid(root_scene):
		return

	var seen_mesh_rids: Dictionary[RID, bool] = {}
	var seen_mm_rids: Dictionary[RID, bool] = {}
	var stack: Array[Node] = [root_scene]

	while not stack.is_empty():
		var current: Node = stack.pop_back()
		if not is_instance_valid(current) or current == self:
			continue
		if current is SubViewport:
			continue

		if current is MeshInstance3D:
			_gather_mesh_instance_materials(current as MeshInstance3D, seen_mesh_rids)
		elif current is MultiMeshInstance3D:
			_gather_multimesh_materials(current as MultiMeshInstance3D, seen_mm_rids)
		elif current is CSGShape3D:
			_gather_csg_materials(current as CSGShape3D, seen_mesh_rids)

		for child: Node in current.get_children():
			stack.append(child)


## Extracts override, surface-override, and mesh materials from [param mesh_inst].
func _gather_mesh_instance_materials(
	mesh_inst: MeshInstance3D, seen_rids: Dictionary[RID, bool]
) -> void:
	_register_material(mesh_inst.material_override, _mesh_materials, seen_rids)
	_register_material(mesh_inst.material_overlay, _mesh_materials, seen_rids)

	var mesh: Mesh = mesh_inst.mesh
	if not is_instance_valid(mesh):
		return
	var surface_count: int = mesh.get_surface_count()
	for surf_idx: int in range(surface_count):
		var override_mat: Material = mesh_inst.get_surface_override_material(surf_idx)
		if is_instance_valid(override_mat):
			_register_material(override_mat, _mesh_materials, seen_rids)
		var surf_mat: Material = mesh.surface_get_material(surf_idx)
		if is_instance_valid(surf_mat):
			_register_material(surf_mat, _mesh_materials, seen_rids)


## Extracts instanced materials from [param mm_inst] for MultiMesh PSO compilation.
func _gather_multimesh_materials(
	mm_inst: MultiMeshInstance3D, seen_rids: Dictionary[RID, bool]
) -> void:
	_register_material(mm_inst.material_override, _multimesh_materials, seen_rids)
	_register_material(mm_inst.material_overlay, _multimesh_materials, seen_rids)

	var mm: MultiMesh = mm_inst.multimesh
	if not is_instance_valid(mm) or not is_instance_valid(mm.mesh):
		return
	var mesh: Mesh = mm.mesh
	var surface_count: int = mesh.get_surface_count()
	for surf_idx: int in range(surface_count):
		var surf_mat: Material = mesh.surface_get_material(surf_idx)
		if is_instance_valid(surf_mat):
			_register_material(surf_mat, _multimesh_materials, seen_rids)


## Extracts surface materials from [param csg] nodes.
func _gather_csg_materials(csg: CSGShape3D, seen_rids: Dictionary[RID, bool]) -> void:
	_register_material(csg.material_override, _mesh_materials, seen_rids)
	var raw_mat: Variant = csg.get(PROP_CSG_MATERIAL)
	if raw_mat is Material:
		_register_material(raw_mat as Material, _mesh_materials, seen_rids)


## Appends [param mat] to [param target] if it is a unique, valid 3D spatial material.
func _register_material(
	mat: Material, target: Array[Material], seen_rids: Dictionary[RID, bool]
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
	var mat_rid: RID = mat.get_rid()
	if not mat_rid.is_valid() or seen_rids.has(mat_rid):
		return
	seen_rids[mat_rid] = true
	target.append(mat)


## Allocates reusable tiny proxy pools with occlusion culling bypassed.
func _allocate_proxy_pools() -> void:
	_proxy_mesh = BoxMesh.new()
	_proxy_mesh.size = Vector3.ONE

	var mesh_pool_count: int = mini(BATCH_SIZE, _mesh_materials.size())
	for idx: int in range(mesh_pool_count):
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

	var mm_pool_count: int = mini(BATCH_SIZE, _multimesh_materials.size())
	for idx: int in range(mm_pool_count):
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
func _assign_next_batch() -> void:
	var assigned: int = 0

	for proxy: MeshInstance3D in _mesh_proxies:
		if _mesh_cursor < _mesh_materials.size() and assigned < BATCH_SIZE:
			proxy.material_override = _mesh_materials[_mesh_cursor]
			proxy.visible = true
			_mesh_cursor += 1
			assigned += 1
		else:
			proxy.material_override = null
			proxy.visible = false

	for mm_proxy: MultiMeshInstance3D in _multimesh_proxies:
		if _multimesh_cursor < _multimesh_materials.size() and assigned < BATCH_SIZE:
			mm_proxy.material_override = _multimesh_materials[_multimesh_cursor]
			mm_proxy.visible = true
			_multimesh_cursor += 1
			assigned += 1
		else:
			mm_proxy.material_override = null
			mm_proxy.visible = false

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
	_proxy_mesh = null


## Logs completion stats, frees proxies, and schedules self-destruction.
func _finish_prewarm() -> void:
	var mesh_count: int = _mesh_materials.size()
	var mm_count: int = _multimesh_materials.size()
	print(
		(
			"ShaderPrewarm: Compiled %d mesh + %d multimesh materials in %d frames."
			% [mesh_count, mm_count, _total_frames]
		)
	)
	_clear_proxies()
	set_process(false)
	queue_free()
