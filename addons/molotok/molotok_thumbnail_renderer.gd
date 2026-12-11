@tool
class_name MolotokThumbnailRenderer
extends Node
## Offscreen SubViewport 3D thumbnail renderer with disk caching for PackedScene prefabs.

## Emitted when a prefab thumbnail finishes rendering or loads from disk cache.
signal thumbnail_ready(scene_path: String, texture: Texture2D)

## Square pixel resolution of rendered prefab thumbnails.
const THUMB_RENDER_PX: int = 160

## Directory under user:// storing cached PNG thumbnails keyed by path and mtime.
const CACHE_DIR: String = "user://molotok_thumbs"

## Cache key version prefix so schema or visual changes invalidate stale thumbnails.
const CACHE_KEY_PREFIX: String = "v2_"

## Shared prefab material folder whose mtimes invalidate cached thumbnails.
const MATERIALS_DIR: String = "res://prefabs/materials"

## Vertical camera field of view in degrees used for thumbnail framing.
const CAMERA_FOV_DEG: float = 35.0

## Isometric-style three-quarter viewing direction toward the prefab center.
const CAMERA_DIR: Vector3 = Vector3(1.0, 0.72, 1.0)

var _viewport: SubViewport = null
var _camera: Camera3D = null
var _holder: Node3D = null
var _queue: Array[String] = []
var _pending: Dictionary[String, bool] = {}
var _busy: bool = false
var _stage_warmed: bool = false


## Frees the offscreen stage and clears pending requests when leaving the tree.
func _exit_tree() -> void:
	cleanup()


## Returns the maximum modification timestamp across shared prefab materials.
static func get_materials_max_mtime() -> int:
	var max_mtime: int = 0
	if not DirAccess.dir_exists_absolute(MATERIALS_DIR):
		return max_mtime
	for file_name: String in DirAccess.get_files_at(MATERIALS_DIR):
		if file_name.get_extension() == "tres":
			var mat_path: String = MATERIALS_DIR.path_join(file_name)
			var mat_mtime: int = FileAccess.get_modified_time(mat_path)
			if mat_mtime > max_mtime:
				max_mtime = mat_mtime
	return max_mtime


## Returns the deterministic disk cache PNG path for [param scene_path] and timestamps.
static func get_cache_file_path(
	scene_path: String, modified_time: int, material_mtime: int = -1
) -> String:
	var mat_stamp: int = material_mtime if material_mtime >= 0 else get_materials_max_mtime()
	var key_raw: String = "%s|%d|%d" % [scene_path, modified_time, mat_stamp]
	var key_hash: String = key_raw.md5_text()
	return CACHE_DIR.path_join(
		"%s%s_%d_%d.png" % [CACHE_KEY_PREFIX, key_hash, modified_time, mat_stamp]
	)


## Computes the combined world-relative [AABB] across all visual geometry under [param root].
static func compute_node_aabb(root: Node) -> Dictionary:
	var state: Dictionary = {"valid": false, "aabb": AABB()}
	if root == null:
		return state
	_accumulate_aabb(root, Transform3D.IDENTITY, state)
	return state


## Computes framing camera position, look target, near, and far planes for [param bounds].
static func compute_camera_transform(bounds: AABB, fov_deg: float = CAMERA_FOV_DEG) -> Dictionary:
	var center: Vector3 = bounds.get_center()
	var radius: float = maxf(bounds.size.length() * 0.5, 0.05)
	var half_fov: float = deg_to_rad(maxf(fov_deg, 5.0) * 0.5)
	var dist: float = (radius / maxf(sin(half_fov), 0.1)) * 1.18
	var cam_pos: Vector3 = center + CAMERA_DIR.normalized() * dist
	var near_plane: float = clampf(radius * 0.01, 0.01, 0.5)
	var far_plane: float = maxf(dist + radius * 4.0, 50.0)
	return {
		"position": cam_pos,
		"target": center,
		"near": near_plane,
		"far": far_plane,
	}


## Requests a 3D thumbnail for [param scene_path], loading from disk cache when available.
func request_thumbnail(scene_path: String) -> void:
	if scene_path.is_empty():
		return
	var cached_tex: Texture2D = _load_cached_texture(scene_path)
	if is_instance_valid(cached_tex):
		thumbnail_ready.emit(scene_path, cached_tex)
		return
	if DisplayServer.get_name() == "headless":
		return
	if _pending.has(scene_path):
		return
	_pending[scene_path] = true
	_queue.append(scene_path)
	if not _busy:
		_drain_queue()


## Cancels queued unrendered paths so newly visible catalog items render first.
func clear_queue() -> void:
	_queue.clear()
	_pending.clear()


## Removes cached PNG thumbnails under [constant CACHE_DIR] so assets re-render cleanly.
func clear_disk_cache() -> void:
	var dir: DirAccess = DirAccess.open(CACHE_DIR)
	if dir == null:
		return
	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while not file_name.is_empty():
		if not dir.current_is_dir() and file_name.ends_with(".png"):
			dir.remove(file_name)
		file_name = dir.get_next()
	dir.list_dir_end()


## Stops queue processing and frees the offscreen SubViewport stage.
func cleanup() -> void:
	clear_queue()
	_busy = false
	_stage_warmed = false
	if is_instance_valid(_viewport):
		_viewport.queue_free()
	_viewport = null
	_camera = null
	_holder = null


## Recursively merges local visual AABBs transformed into [param root] space.
static func _accumulate_aabb(node: Node, parent_xform: Transform3D, state: Dictionary) -> void:
	var xform: Transform3D = parent_xform
	if node is Node3D:
		var node_3d: Node3D = node as Node3D
		if not node_3d.visible:
			return
		xform = parent_xform * node_3d.transform

	var local_aabb: AABB = AABB()
	var has_bounds: bool = false
	if node is MeshInstance3D:
		var mesh_inst: MeshInstance3D = node as MeshInstance3D
		if mesh_inst.mesh != null:
			local_aabb = mesh_inst.mesh.get_aabb()
			has_bounds = local_aabb.size.length_squared() > 0.000001
	elif node is VisualInstance3D:
		var vis: VisualInstance3D = node as VisualInstance3D
		local_aabb = vis.get_aabb()
		has_bounds = local_aabb.size.length_squared() > 0.000001

	if has_bounds:
		for corner_idx: int in range(8):
			var corner: Vector3 = xform * local_aabb.get_endpoint(corner_idx)
			var raw_valid: Variant = state.get("valid", false)
			var is_valid: bool = raw_valid if raw_valid is bool else false
			if not is_valid:
				state["valid"] = true
				state["aabb"] = AABB(corner, Vector3.ZERO)
			else:
				var raw_aabb: Variant = state.get("aabb", AABB())
				var merged: AABB = raw_aabb if raw_aabb is AABB else AABB()
				state["aabb"] = merged.expand(corner)

	for child: Node in node.get_children():
		_accumulate_aabb(child, xform, state)


## Lazily builds the isolated offscreen SubViewport, lighting, and camera stage.
func _ensure_stage() -> bool:
	if is_instance_valid(_viewport) and is_instance_valid(_camera) and is_instance_valid(_holder):
		return true
	if not is_inside_tree():
		return false

	_viewport = SubViewport.new()
	_viewport.size = Vector2i(THUMB_RENDER_PX, THUMB_RENDER_PX)
	_viewport.own_world_3d = true
	_viewport.transparent_bg = false
	_viewport.msaa_3d = Viewport.MSAA_2X
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_viewport)

	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.11, 0.12, 0.14, 1.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.85, 0.88, 0.95, 1.0)
	env.ambient_light_energy = 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	var world_env: WorldEnvironment = WorldEnvironment.new()
	world_env.environment = env
	_viewport.add_child(world_env)

	var key_light: DirectionalLight3D = DirectionalLight3D.new()
	key_light.rotation_degrees = Vector3(-42.0, -35.0, 0.0)
	key_light.light_energy = 1.15
	key_light.light_color = Color(1.0, 0.98, 0.94, 1.0)
	_viewport.add_child(key_light)

	var rim_light: DirectionalLight3D = DirectionalLight3D.new()
	rim_light.rotation_degrees = Vector3(-25.0, 145.0, 0.0)
	rim_light.light_energy = 0.55
	rim_light.light_color = Color(0.75, 0.85, 1.0, 1.0)
	_viewport.add_child(rim_light)

	_camera = Camera3D.new()
	_camera.fov = CAMERA_FOV_DEG
	_camera.current = true
	_viewport.add_child(_camera)

	_holder = Node3D.new()
	_viewport.add_child(_holder)
	return true


## Processes queued prefab paths sequentially on the shared SubViewport stage.
func _drain_queue() -> void:
	_busy = true
	if not _ensure_stage():
		_busy = false
		return

	while not _queue.is_empty():
		if not is_instance_valid(self) or not is_inside_tree() or not is_instance_valid(_holder):
			break
		var raw_path: Variant = _queue.pop_front()
		var scene_path: String = raw_path if raw_path is String else ""
		_pending.erase(scene_path)
		if scene_path.is_empty():
			continue

		var cached_tex: Texture2D = _load_cached_texture(scene_path)
		if is_instance_valid(cached_tex):
			thumbnail_ready.emit(scene_path, cached_tex)
			continue

		var res: Resource = ResourceLoader.load(scene_path, "PackedScene")
		var packed: PackedScene = res as PackedScene
		if packed == null:
			continue

		var instance: Node = packed.instantiate(PackedScene.GEN_EDIT_STATE_DISABLED)
		if instance == null:
			continue
		instance.process_mode = Node.PROCESS_MODE_DISABLED
		_holder.add_child(instance)

		var aabb_info: Dictionary = compute_node_aabb(instance)
		var raw_valid: Variant = aabb_info.get("valid", false)
		var has_aabb: bool = raw_valid if raw_valid is bool else false
		if not has_aabb:
			_holder.remove_child(instance)
			instance.free()
			continue

		var raw_aabb: Variant = aabb_info.get("aabb", AABB())
		var bounds: AABB = raw_aabb if raw_aabb is AABB else AABB()
		var cam_info: Dictionary = compute_camera_transform(bounds, CAMERA_FOV_DEG)
		var raw_pos: Variant = cam_info.get("position", Vector3(2.0, 2.0, 2.0))
		var raw_target: Variant = cam_info.get("target", Vector3.ZERO)
		var raw_near: Variant = cam_info.get("near", 0.05)
		var raw_far: Variant = cam_info.get("far", 100.0)
		var cam_pos: Vector3 = raw_pos if raw_pos is Vector3 else Vector3(2.0, 2.0, 2.0)
		var cam_target: Vector3 = raw_target if raw_target is Vector3 else Vector3.ZERO
		_camera.near = raw_near if raw_near is float else 0.05
		_camera.far = raw_far if raw_far is float else 100.0
		_camera.position = cam_pos
		_camera.look_at(cam_target, Vector3.UP)

		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		if not _stage_warmed:
			_stage_warmed = true
			if is_instance_valid(_viewport):
				_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
				await RenderingServer.frame_post_draw

		if not is_instance_valid(self) or not is_inside_tree() or not is_instance_valid(_viewport):
			if is_instance_valid(instance):
				if is_instance_valid(_holder) and instance.get_parent() == _holder:
					_holder.remove_child(instance)
				instance.free()
			break

		var vp_tex: ViewportTexture = _viewport.get_texture()
		var img: Image = vp_tex.get_image() if is_instance_valid(vp_tex) else null
		if is_instance_valid(_holder) and instance.get_parent() == _holder:
			_holder.remove_child(instance)
		instance.free()

		if img != null and not img.is_empty():
			_save_cached_image(scene_path, img)
			var tex: ImageTexture = ImageTexture.create_from_image(img)
			if is_instance_valid(tex):
				thumbnail_ready.emit(scene_path, tex)

	_busy = false


## Attempts to load an existing disk-cached thumbnail matching [param scene_path] mtime.
func _load_cached_texture(scene_path: String) -> Texture2D:
	var mtime: int = FileAccess.get_modified_time(scene_path)
	var cache_path: String = get_cache_file_path(scene_path, mtime)
	if not FileAccess.file_exists(cache_path):
		return null
	var img: Image = Image.load_from_file(cache_path)
	if img == null or img.is_empty():
		return null
	return ImageTexture.create_from_image(img)


## Persists [param img] to [constant CACHE_DIR] for [param scene_path] at its current mtime.
func _save_cached_image(scene_path: String, img: Image) -> void:
	var mtime: int = FileAccess.get_modified_time(scene_path)
	var cache_path: String = get_cache_file_path(scene_path, mtime)
	DirAccess.make_dir_recursive_absolute(CACHE_DIR)
	img.save_png(cache_path)
