@tool
class_name MolotokThumbnailRenderer
extends Node
## Offscreen SubViewport 3D thumbnail renderer with disk caching for scenes and materials.

## Emitted when an asset thumbnail finishes rendering or loads from disk cache.
signal thumbnail_ready(scene_path: String, texture: Texture2D)

## Square pixel resolution of rendered asset thumbnails.
const THUMB_RENDER_PX: int = 160

## Directory under user:// storing cached PNG thumbnails keyed by path and mtime.
const CACHE_DIR: String = "user://molotok_thumbs"

## Cache key version prefix so schema or visual changes invalidate stale thumbnails.
const CACHE_KEY_PREFIX: String = "v3_"

## Shared prefab material folder whose mtimes invalidate cached thumbnails.
const MATERIALS_DIR: String = "res://prefabs/materials"

## Vertical camera field of view in degrees used for thumbnail framing.
const CAMERA_FOV_DEG: float = 35.0

## Isometric-style three-quarter viewing direction toward the asset center.
const CAMERA_DIR: Vector3 = Vector3(1.0, 0.72, 1.0)

## Background color shared between 3D SubViewport renders and procedural fallback icons.
const BG_COLOR: Color = Color(0.11, 0.12, 0.14, 1.0)

## Preview sphere radius used when rendering Material resource thumbnails.
const MATERIAL_SPHERE_RADIUS: float = 0.5

## Canonical first-line header identifying an unpulled Git LFS v1 pointer file.
const GIT_LFS_POINTER_HEADER: String = "version https://git-lfs.github.com/spec/v1"

## Maximum file size in bytes considered when probing for a Git LFS pointer header.
const GIT_LFS_MAX_POINTER_BYTES: int = 1024

## Maximum recursion depth when statically inspecting nested .tscn/.tres ext_resource targets.
const MAX_DEPENDENCY_DEPTH: int = 4

## Maximum 3D SubViewport renders performed before yielding to the editor main loop.
const MAX_RENDERS_PER_FRAME: int = 1

## Maximum non-render operations (cache loads / pre-checks) per frame before yielding.
const MAX_NON_RENDER_OPS_PER_FRAME: int = 8

## Soft per-frame CPU time budget in microseconds for queue draining.
const FRAME_BUDGET_USEC: int = 4000

var _viewport: SubViewport = null
var _camera: Camera3D = null
var _holder: Node3D = null
var _queue: Array[String] = []
var _pending: Dictionary[String, bool] = {}
var _busy: bool = false
var _paused: bool = false
var _generation: int = 0
var _request_count: int = 0
var _stage_warmed: bool = false
var _cached_materials_mtime: int = -1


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


## Creates a lit preview sphere [MeshInstance3D] for rendering [param mat] thumbnails.
static func create_material_preview_node(mat: Material) -> MeshInstance3D:
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = MATERIAL_SPHERE_RADIUS
	sphere.height = MATERIAL_SPHERE_RADIUS * 2.0
	sphere.radial_segments = 48
	sphere.rings = 24
	var mesh_inst: MeshInstance3D = MeshInstance3D.new()
	mesh_inst.name = &"MaterialPreviewSphere"
	mesh_inst.mesh = sphere
	mesh_inst.material_override = mat
	return mesh_inst


## Classifies a non-visual scene [param root] into a fallback icon kind.
static func classify_non_visual_scene(root: Node, scene_path: String = "") -> String:
	var lower_path: String = scene_path.to_lower()
	if root != null:
		if root is Area3D or _has_descendant_of_type(root, &"Area3D"):
			return "trigger"
		if root is Light3D or _has_descendant_of_type(root, &"Light3D"):
			return "light"
		if (
			root is AudioStreamPlayer3D
			or root is AudioStreamPlayer
			or _has_descendant_of_type(root, &"AudioStreamPlayer3D")
			or _has_descendant_of_type(root, &"AudioStreamPlayer")
		):
			return "audio"
		if root is Camera3D or _has_descendant_of_type(root, &"Camera3D"):
			return "camera"
		if root is Marker3D:
			return "marker"
		if lower_path.contains("/triggers/") or String(root.name).to_lower().contains("trigger"):
			return "trigger"
		if root.get_script() != null:
			return "script"
	elif lower_path.contains("/triggers/"):
		return "trigger"
	return "generic"


## Procedurally generates a crisp, headless-safe fallback icon [Image] for [param kind].
static func create_fallback_icon_image(kind: String, size_px: int = THUMB_RENDER_PX) -> Image:
	var sz: int = maxi(size_px, 32)
	var img: Image = Image.create_empty(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(BG_COLOR)

	var accent: Color = _get_fallback_accent_color(kind)
	var border_col: Color = accent.darkened(0.45)
	var pad: int = maxi(int(round(float(sz) * 0.08)), 4)
	_draw_rect_outline(img, Rect2i(pad, pad, sz - pad * 2, sz - pad * 2), border_col, 2)

	var cx: int = sz / 2
	var cy: int = sz / 2
	var unit: int = maxi(sz / 8, 4)

	if kind == "trigger":
		var box_r: Rect2i = Rect2i(cx - unit * 2, cy - unit * 2, unit * 4, unit * 4)
		var fill_col: Color = Color(accent.r, accent.g, accent.b, 0.25)
		_fill_rect_blended(img, box_r, fill_col)
		_draw_rect_outline(img, box_r, accent, 3)
		_draw_line_px(
			img,
			Vector2i(box_r.position.x, box_r.position.y),
			Vector2i(box_r.end.x, box_r.end.y),
			accent,
			2
		)
		_draw_line_px(
			img,
			Vector2i(box_r.end.x, box_r.position.y),
			Vector2i(box_r.position.x, box_r.end.y),
			accent,
			2
		)
	elif kind == "light":
		var bulb_r: int = int(round(float(unit) * 1.35))
		_draw_filled_circle(img, Vector2i(cx, cy), bulb_r, accent)
		var ray_in: float = float(bulb_r) + float(unit) * 0.45
		var ray_out: float = float(bulb_r) + float(unit) * 1.15
		for ray_i: int in range(8):
			var ang: float = float(ray_i) * (TAU / 8.0)
			var p0: Vector2i = Vector2i(
				cx + int(round(cos(ang) * ray_in)), cy + int(round(sin(ang) * ray_in))
			)
			var p1: Vector2i = Vector2i(
				cx + int(round(cos(ang) * ray_out)), cy + int(round(sin(ang) * ray_out))
			)
			_draw_line_px(img, p0, p1, accent, 3)
	elif kind == "audio":
		var spk: Rect2i = Rect2i(cx - unit * 2, cy - unit, unit, unit * 2)
		img.fill_rect(spk, accent)
		_draw_line_px(img, Vector2i(cx - unit, cy - unit), Vector2i(cx, cy - unit * 2), accent, 3)
		_draw_line_px(img, Vector2i(cx - unit, cy + unit), Vector2i(cx, cy + unit * 2), accent, 3)
		_draw_line_px(img, Vector2i(cx, cy - unit * 2), Vector2i(cx, cy + unit * 2), accent, 3)
		_draw_circle_outline(img, Vector2i(cx + unit, cy), unit, accent, 2)
		_draw_circle_outline(img, Vector2i(cx + unit, cy), int(round(float(unit) * 1.6)), accent, 2)
	elif kind == "camera":
		var body_r: Rect2i = Rect2i(cx - unit * 2, cy - unit, unit * 3, unit * 2)
		_draw_rect_outline(img, body_r, accent, 3)
		_draw_line_px(
			img, Vector2i(cx + unit, cy - unit / 2), Vector2i(cx + unit * 2, cy - unit), accent, 3
		)
		_draw_line_px(
			img, Vector2i(cx + unit, cy + unit / 2), Vector2i(cx + unit * 2, cy + unit), accent, 3
		)
		_draw_line_px(
			img, Vector2i(cx + unit * 2, cy - unit), Vector2i(cx + unit * 2, cy + unit), accent, 3
		)
	elif kind == "marker":
		_draw_circle_outline(img, Vector2i(cx, cy), int(round(float(unit) * 1.5)), accent, 3)
		_draw_line_px(img, Vector2i(cx - unit * 2, cy), Vector2i(cx + unit * 2, cy), accent, 2)
		_draw_line_px(img, Vector2i(cx, cy - unit * 2), Vector2i(cx, cy + unit * 2), accent, 2)
	elif kind == "script":
		var doc_r: Rect2i = Rect2i(cx - unit * 2, cy - unit * 2, unit * 4, unit * 4)
		_draw_rect_outline(img, doc_r, accent, 3)
		for row: int in range(3):
			var ly: int = doc_r.position.y + unit + row * unit
			var lx_end: int = doc_r.end.x - (unit if row == 2 else unit / 2)
			_draw_line_px(
				img, Vector2i(doc_r.position.x + unit / 2, ly), Vector2i(lx_end, ly), accent, 3
			)
	elif kind == "material":
		_draw_filled_circle(img, Vector2i(cx, cy), unit * 2, accent)
		_draw_filled_circle(
			img,
			Vector2i(cx - unit / 2, cy - unit / 2),
			maxi(unit / 2, 2),
			accent.lightened(0.45),
		)
	else:
		var cube_r: Rect2i = Rect2i(cx - unit * 2, cy - unit * 2, unit * 4, unit * 4)
		_draw_rect_outline(img, cube_r, accent, 3)
		_draw_filled_circle(img, Vector2i(cx, cy), maxi(unit / 2, 3), accent)

	return img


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


## Returns true if [param file_path] starts with a Git LFS v1 pointer header.
static func is_git_lfs_pointer(file_path: String) -> bool:
	if file_path.is_empty() or not FileAccess.file_exists(file_path):
		return false
	var file: FileAccess = FileAccess.open(file_path, FileAccess.READ)
	if file == null:
		return false
	var file_len: int = file.get_length()
	if file_len <= 0 or file_len > GIT_LFS_MAX_POINTER_BYTES:
		file.close()
		return false
	var prefix_bytes: PackedByteArray = GIT_LFS_POINTER_HEADER.to_ascii_buffer()
	if file_len < prefix_bytes.size():
		file.close()
		return false
	var header_bytes: PackedByteArray = file.get_buffer(prefix_bytes.size())
	file.close()
	return header_bytes == prefix_bytes


## Extracts declared [ext_resource] target paths from a .tscn or .tres header without loading it.
static func extract_ext_resource_paths(file_path: String) -> PackedStringArray:
	var paths: PackedStringArray = PackedStringArray()
	var ext: String = file_path.get_extension().to_lower()
	if ext != "tscn" and ext != "tres":
		return paths
	if not FileAccess.file_exists(file_path):
		return paths
	var file: FileAccess = FileAccess.open(file_path, FileAccess.READ)
	if file == null:
		return paths
	var marker: String = 'path="'
	while not file.eof_reached():
		var line: String = file.get_line().strip_edges()
		if line.is_empty():
			continue
		if (
			line.begins_with("[sub_resource")
			or line.begins_with("[node")
			or line.begins_with("[resource")
			or line.begins_with("[connection")
		):
			break
		if not line.begins_with("[ext_resource"):
			continue
		var start_idx: int = line.find(marker)
		if start_idx < 0:
			continue
		start_idx += marker.length()
		var end_idx: int = line.find('"', start_idx)
		if end_idx <= start_idx:
			continue
		var dep_path: String = line.substr(start_idx, end_idx - start_idx).strip_edges()
		if dep_path.is_empty():
			continue
		if not dep_path.begins_with("res://") and not dep_path.begins_with("user://"):
			dep_path = file_path.get_base_dir().path_join(dep_path)
		paths.append(dep_path)
	file.close()
	return paths


## Statically verifies [param asset_path] and its ext_resource dependencies exist and are not LFS.
static func check_asset_dependencies(
	asset_path: String, max_depth: int = MAX_DEPENDENCY_DEPTH
) -> Dictionary:
	if asset_path.is_empty() or not FileAccess.file_exists(asset_path):
		return {"ok": false, "reason": "missing_file", "missing_path": asset_path}
	if is_git_lfs_pointer(asset_path):
		return {"ok": false, "reason": "git_lfs_pointer", "missing_path": asset_path}
	var visited: Dictionary[String, bool] = {}
	return _check_dependencies_recursive(asset_path, visited, 0, maxi(max_depth, 0))


## Requests a 3D thumbnail for [param scene_path], loading from disk cache when available.
func request_thumbnail(scene_path: String) -> void:
	if scene_path.is_empty() or _paused:
		return
	_request_count += 1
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


## Pauses or resumes thumbnail queue processing, clearing pending items when paused.
func set_paused(paused: bool) -> void:
	if _paused == paused:
		return
	_paused = paused
	if _paused:
		clear_queue()
	elif not _queue.is_empty() and not _busy and DisplayServer.get_name() != "headless":
		_drain_queue()


## Returns true while thumbnail queue processing is paused.
func is_paused() -> bool:
	return _paused


## Returns total accepted [method request_thumbnail] calls since creation.
func get_request_count() -> int:
	return _request_count


## Returns the number of currently queued unrendered asset paths.
func get_pending_count() -> int:
	return _queue.size()


## Cancels queued unrendered paths so newly visible catalog items render first.
func clear_queue() -> void:
	_generation += 1
	_queue.clear()
	_pending.clear()


## Removes queued paths not present in [param allowed_paths] while preserving visible requests.
func retain_only(allowed_paths: Dictionary[String, bool]) -> void:
	if _queue.is_empty():
		return
	var kept: Array[String] = []
	var dropped_any: bool = false
	for path: String in _queue:
		if allowed_paths.has(path):
			kept.append(path)
		else:
			_pending.erase(path)
			dropped_any = true
	if dropped_any:
		_queue = kept
		_generation += 1


## Removes cached PNG thumbnails under [constant CACHE_DIR] so assets re-render cleanly.
func clear_disk_cache() -> void:
	_cached_materials_mtime = -1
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
	_cached_materials_mtime = -1
	if is_instance_valid(_viewport):
		_viewport.queue_free()
	_viewport = null
	_camera = null
	_holder = null


## Recursively merges local visual AABBs transformed into [param root] space.
static func _accumulate_aabb(node: Node, parent_xform: Transform3D, state: Dictionary) -> void:
	if node.name == MolotokBrush.BRUSH_TOOL_MESH_NODE_NAME:
		return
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
		if (
			mesh_inst.mesh != null
			and mesh_inst.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		):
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
	env.background_color = BG_COLOR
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


## Pre-checks, loads, and instantiates [param asset_path], emitting and caching a fallback on error.
func prepare_render_instance_or_fallback(asset_path: String) -> Node:
	var cached_tex: Texture2D = _load_cached_texture(asset_path)
	if is_instance_valid(cached_tex):
		thumbnail_ready.emit(asset_path, cached_tex)
		return null

	var is_material: bool = MolotokCatalog.is_material_resource_file(asset_path)
	var default_fallback_kind: String = (
		"material" if is_material else classify_non_visual_scene(null, asset_path)
	)
	var dep_check: Dictionary = check_asset_dependencies(asset_path)
	var raw_ok: Variant = dep_check.get("ok", false)
	var dep_ok: bool = raw_ok if raw_ok is bool else false
	if not dep_ok:
		_emit_and_cache_fallback(asset_path, default_fallback_kind)
		return null

	if is_material:
		var mat_res: Resource = ResourceLoader.load(asset_path)
		var mat: Material = mat_res as Material
		if mat == null:
			_emit_and_cache_fallback(asset_path, "material")
			return null
		return create_material_preview_node(mat)

	var res: Resource = ResourceLoader.load(asset_path)
	var packed: PackedScene = res as PackedScene
	if packed == null:
		_emit_and_cache_fallback(asset_path, default_fallback_kind)
		return null
	var instance: Node = packed.instantiate(PackedScene.GEN_EDIT_STATE_DISABLED)
	if instance == null:
		_emit_and_cache_fallback(asset_path, default_fallback_kind)
		return null
	instance.process_mode = Node.PROCESS_MODE_DISABLED
	return instance


## Processes queued asset paths sequentially on the shared SubViewport stage with frame budgeting.
func _drain_queue() -> void:
	if _paused:
		return
	_busy = true
	if not _ensure_stage():
		_busy = false
		return

	var frame_start_usec: int = Time.get_ticks_usec()
	var renders_this_frame: int = 0
	var ops_this_frame: int = 0

	while not _queue.is_empty() and not _paused:
		if not is_instance_valid(self) or not is_inside_tree() or not is_instance_valid(_holder):
			break

		var needs_yield: bool = (
			renders_this_frame >= MAX_RENDERS_PER_FRAME
			or ops_this_frame >= MAX_NON_RENDER_OPS_PER_FRAME
			or (
				ops_this_frame > 0 and Time.get_ticks_usec() - frame_start_usec >= FRAME_BUDGET_USEC
			)
		)
		if needs_yield:
			var tree: SceneTree = get_tree()
			if tree != null:
				await tree.process_frame
			frame_start_usec = Time.get_ticks_usec()
			renders_this_frame = 0
			ops_this_frame = 0
			if (
				not is_instance_valid(self)
				or not is_inside_tree()
				or not is_instance_valid(_holder)
				or _paused
				or _queue.is_empty()
			):
				break

		var raw_path: Variant = _queue.pop_front()
		var asset_path: String = raw_path if raw_path is String else ""
		_pending.erase(asset_path)
		if asset_path.is_empty():
			continue

		ops_this_frame += 1
		var run_gen: int = _generation
		var instance: Node = prepare_render_instance_or_fallback(asset_path)
		if instance == null:
			continue

		_holder.add_child(instance)
		_hide_editor_tool_meshes(instance)

		var aabb_info: Dictionary = compute_node_aabb(instance)
		var raw_valid: Variant = aabb_info.get("valid", false)
		var has_aabb: bool = raw_valid if raw_valid is bool else false
		if not has_aabb:
			var fallback_kind: String = classify_non_visual_scene(instance, asset_path)
			_holder.remove_child(instance)
			instance.free()
			_emit_and_cache_fallback(asset_path, fallback_kind)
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
		renders_this_frame += 1

		if img != null and not img.is_empty():
			_save_cached_image(asset_path, img)
			if not _paused and run_gen == _generation:
				var tex: ImageTexture = ImageTexture.create_from_image(img)
				if is_instance_valid(tex):
					thumbnail_ready.emit(asset_path, tex)

	_busy = false


## Generates, caches, and emits a procedural fallback thumbnail for [param asset_path].
func _emit_and_cache_fallback(asset_path: String, kind: String) -> void:
	var fallback_img: Image = create_fallback_icon_image(kind, THUMB_RENDER_PX)
	if fallback_img == null or fallback_img.is_empty():
		return
	_save_cached_image(asset_path, fallback_img)
	var tex: ImageTexture = ImageTexture.create_from_image(fallback_img)
	if is_instance_valid(tex):
		thumbnail_ready.emit(asset_path, tex)


## Returns cached shared materials mtime so repeated cache lookups avoid repeated directory scans.
func _get_effective_materials_mtime() -> int:
	if _cached_materials_mtime < 0:
		_cached_materials_mtime = get_materials_max_mtime()
	return _cached_materials_mtime


## Attempts to load an existing disk-cached thumbnail matching [param scene_path] mtime.
func _load_cached_texture(scene_path: String) -> Texture2D:
	var mtime: int = FileAccess.get_modified_time(scene_path)
	var cache_path: String = get_cache_file_path(
		scene_path, mtime, _get_effective_materials_mtime()
	)
	if not FileAccess.file_exists(cache_path):
		return null
	var img: Image = Image.load_from_file(cache_path)
	if img == null or img.is_empty():
		return null
	return ImageTexture.create_from_image(img)


## Persists [param img] to [constant CACHE_DIR] for [param scene_path] at its current mtime.
func _save_cached_image(scene_path: String, img: Image) -> void:
	var mtime: int = FileAccess.get_modified_time(scene_path)
	var cache_path: String = get_cache_file_path(
		scene_path, mtime, _get_effective_materials_mtime()
	)
	DirAccess.make_dir_recursive_absolute(CACHE_DIR)
	img.save_png(cache_path)


## Recursively validates [ext_resource] dependencies for [param asset_path].
static func _check_dependencies_recursive(
	asset_path: String,
	visited: Dictionary[String, bool],
	depth: int,
	max_depth: int,
) -> Dictionary:
	if visited.has(asset_path):
		return {"ok": true, "reason": "", "missing_path": ""}
	visited[asset_path] = true
	var dep_paths: PackedStringArray = extract_ext_resource_paths(asset_path)
	for dep_path: String in dep_paths:
		if not FileAccess.file_exists(dep_path):
			return {"ok": false, "reason": "missing_dependency", "missing_path": dep_path}
		if is_git_lfs_pointer(dep_path):
			return {"ok": false, "reason": "lfs_dependency", "missing_path": dep_path}
		if depth < max_depth:
			var dep_ext: String = dep_path.get_extension().to_lower()
			if dep_ext == "tscn" or dep_ext == "tres":
				var nested: Dictionary = _check_dependencies_recursive(
					dep_path, visited, depth + 1, max_depth
				)
				var raw_nested_ok: Variant = nested.get("ok", false)
				var nested_ok: bool = raw_nested_ok if raw_nested_ok is bool else false
				if not nested_ok:
					return nested
	return {"ok": true, "reason": "", "missing_path": ""}


## Hides any editor-only BrushToolMesh descendants so prefab thumbnails exclude tool overlays.
static func _hide_editor_tool_meshes(root: Node) -> void:
	if not is_instance_valid(root):
		return
	if root.name == MolotokBrush.BRUSH_TOOL_MESH_NODE_NAME and root is Node3D:
		(root as Node3D).visible = false
	for child: Node in root.get_children():
		_hide_editor_tool_meshes(child)


## Returns true if any descendant of [param root] inherits [param class_sym].
static func _has_descendant_of_type(root: Node, class_sym: StringName) -> bool:
	for child: Node in root.get_children():
		if (
			child.is_class(class_sym)
			or ClassDB.is_parent_class(StringName(child.get_class()), class_sym)
		):
			return true
		if _has_descendant_of_type(child, class_sym):
			return true
	return false


## Maps fallback icon [param kind] to its signature accent color.
static func _get_fallback_accent_color(kind: String) -> Color:
	if kind == "trigger":
		return Color(0.95, 0.55, 0.12, 1.0)
	if kind == "light":
		return Color(1.0, 0.85, 0.28, 1.0)
	if kind == "audio":
		return Color(0.25, 0.82, 0.92, 1.0)
	if kind == "camera":
		return Color(0.68, 0.45, 0.95, 1.0)
	if kind == "marker":
		return Color(0.32, 0.86, 0.45, 1.0)
	if kind == "script":
		return Color(0.38, 0.65, 0.96, 1.0)
	if kind == "material":
		return Color(0.72, 0.76, 0.82, 1.0)
	return Color(0.6, 0.64, 0.72, 1.0)


## Draws an axis-aligned rectangle outline onto [param img].
static func _draw_rect_outline(img: Image, rect: Rect2i, col: Color, thickness: int) -> void:
	var t: int = maxi(thickness, 1)
	img.fill_rect(Rect2i(rect.position.x, rect.position.y, rect.size.x, t), col)
	img.fill_rect(Rect2i(rect.position.x, rect.end.y - t, rect.size.x, t), col)
	img.fill_rect(Rect2i(rect.position.x, rect.position.y, t, rect.size.y), col)
	img.fill_rect(Rect2i(rect.end.x - t, rect.position.y, t, rect.size.y), col)


## Alpha-blends a translucent filled rectangle onto [param img].
static func _fill_rect_blended(img: Image, rect: Rect2i, col: Color) -> void:
	var x0: int = clampi(rect.position.x, 0, img.get_width())
	var y0: int = clampi(rect.position.y, 0, img.get_height())
	var x1: int = clampi(rect.end.x, 0, img.get_width())
	var y1: int = clampi(rect.end.y, 0, img.get_height())
	for y: int in range(y0, y1):
		for x: int in range(x0, x1):
			var dst: Color = img.get_pixel(x, y)
			img.set_pixel(x, y, dst.blend(col))


## Draws a filled circle onto [param img].
static func _draw_filled_circle(img: Image, center: Vector2i, radius: int, col: Color) -> void:
	var r2: int = radius * radius
	var x0: int = maxi(center.x - radius, 0)
	var y0: int = maxi(center.y - radius, 0)
	var x1: int = mini(center.x + radius, img.get_width() - 1)
	var y1: int = mini(center.y + radius, img.get_height() - 1)
	for y: int in range(y0, y1 + 1):
		var dy: int = y - center.y
		for x: int in range(x0, x1 + 1):
			var dx: int = x - center.x
			if dx * dx + dy * dy <= r2:
				img.set_pixel(x, y, col)


## Draws a circular outline onto [param img].
static func _draw_circle_outline(
	img: Image, center: Vector2i, radius: int, col: Color, thickness: int
) -> void:
	var outer_r2: int = radius * radius
	var inner_r: int = maxi(radius - maxi(thickness, 1), 0)
	var inner_r2: int = inner_r * inner_r
	var x0: int = maxi(center.x - radius, 0)
	var y0: int = maxi(center.y - radius, 0)
	var x1: int = mini(center.x + radius, img.get_width() - 1)
	var y1: int = mini(center.y + radius, img.get_height() - 1)
	for y: int in range(y0, y1 + 1):
		var dy: int = y - center.y
		for x: int in range(x0, x1 + 1):
			var dx: int = x - center.x
			var d2: int = dx * dx + dy * dy
			if d2 <= outer_r2 and d2 >= inner_r2:
				img.set_pixel(x, y, col)


## Draws a thick rasterized line segment between [param p0] and [param p1].
static func _draw_line_px(
	img: Image, p0: Vector2i, p1: Vector2i, col: Color, thickness: int
) -> void:
	var steps: int = maxi(absi(p1.x - p0.x), absi(p1.y - p0.y))
	var half_t: int = maxi(thickness / 2, 0)
	if steps == 0:
		_set_pixel_clamped(img, p0.x, p0.y, col)
		return
	for idx: int in range(steps + 1):
		var t: float = float(idx) / float(steps)
		var px: int = int(round(lerpf(float(p0.x), float(p1.x), t)))
		var py: int = int(round(lerpf(float(p0.y), float(p1.y), t)))
		for oy: int in range(-half_t, half_t + 1):
			for ox: int in range(-half_t, half_t + 1):
				_set_pixel_clamped(img, px + ox, py + oy, col)


## Sets a pixel on [param img] only when coordinates fall inside image bounds.
static func _set_pixel_clamped(img: Image, x: int, y: int, col: Color) -> void:
	if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
		img.set_pixel(x, y, col)
