@tool
class_name MolotokBrush
extends StaticBody3D
## Indexed Face-Vertex B-Rep brush supporting n-gons, convex collision, and CSG/editing ops.

## Resource path for the default metric grid material.
const DEFAULT_BRUSH_MATERIAL_PATH: String = "res://prefabs/materials/prefab_grid_grey.tres"

## Backing dev texture required by [constant DEFAULT_BRUSH_MATERIAL_PATH].
const DEFAULT_BRUSH_TEXTURE_PATH: String = "res://prefabs/materials/textures/dev_texture_metric_4m_1024.png"

## Cached default brush material resolved lazily so fresh clones without stubs compile cleanly.
static var _default_brush_material_cache: Material = null

## Default grid material assigned when a face or brush has no material.
static var DEFAULT_BRUSH_MATERIAL: Material:
	get:
		return get_default_brush_material()

## Built-in Nodraw tool material (hidden at runtime, solid collision, editor preview).
const TOOL_NODRAW_MATERIAL: Material = preload("res://prefabs/materials/tools/tool_nodraw.tres")

## Built-in Shadow Blocker tool material (shadows-only at runtime, non-solid, editor preview).
const TOOL_SHADOW_BLOCKER_MATERIAL: Material = preload(
	"res://prefabs/materials/tools/tool_shadow_blocker.tres"
)

## Built-in Player Clip tool material (hidden at runtime, solid layer-1 collision, editor preview).
const TOOL_PLAYER_CLIP_MATERIAL: Material = preload(
	"res://prefabs/materials/tools/tool_player_clip.tres"
)

## Metadata key stored on built-in tool [Material] resources identifying their tool role.
const TOOL_ROLE_META_KEY: StringName = &"molotok_tool_role"

## Role tag for regular visible brush faces.
const TOOL_ROLE_NONE: String = ""

## Role tag for Nodraw faces (solid collision, omitted from runtime render mesh).
const TOOL_ROLE_NODRAW: String = "nodraw"

## Role tag for Shadow Blocker faces (shadows-only mesh, non-solid collision).
const TOOL_ROLE_SHADOW_BLOCKER: String = "shadow_blocker"

## Role tag for Player Clip faces (solid collision on layer 1, omitted from runtime render mesh).
const TOOL_ROLE_PLAYER_CLIP: String = "player_clip"

## Child node name for the standard visible render pass mesh.
const BRUSH_MESH_NODE_NAME: StringName = &"BrushMesh"

## Child node name for the shadows-only shadow-blocker pass mesh.
const BRUSH_SHADOW_MESH_NODE_NAME: StringName = &"BrushShadowMesh"

## Child node name for the editor-only tool material preview mesh.
const BRUSH_TOOL_MESH_NODE_NAME: StringName = &"BrushToolMesh"

## Clip mode keeping both front and back split halves.
const KEEP_BOTH: int = 0

## Clip mode keeping only the front half-space of the cut plane.
const KEEP_FRONT: int = 1

## Clip mode keeping only the back half-space of the cut plane.
const KEEP_BACK: int = 2

## Distance tolerance in meters for vertex welding and coplanar checks.
const WELD_EPS: float = 0.001

## Dot product threshold for coplanar / parallel face normal matching.
const COPLANAR_DOT: float = 0.999

## Distance threshold in meters for auto-dissolving a face pushed flush to an opposite face.
const FLUSH_DISSOLVE_EPS: float = 0.01

## Geometric epsilon in meters for polygon checks and plane clipping.
const GEOM_EPS: float = 0.0005

## Outward extrusion thickness in meters for per-face convex wall slabs on hollow shells.
const SHELL_COLLIDER_THICKNESS: float = 0.05

## Minimum non-zero magnitude for per-face UV scale components to avoid division by zero.
const MIN_UV_SCALE: float = 0.001

## Local-space vertex positions referenced by [member faces].
@export var vertices: PackedVector3Array = PackedVector3Array():
	set(value):
		vertices = value
		if is_inside_tree():
			rebuild_mesh()

## Face dictionaries: indices, material, uv_scale, uv_offset, uv_rotation.
@export var faces: Array[Dictionary] = []:
	set(value):
		faces = value
		if is_inside_tree():
			rebuild_mesh()

## Fallback material applied to faces that specify no custom material.
@export var brush_material: Material = null:
	set(value):
		brush_material = value
		if is_inside_tree():
			rebuild_mesh()

## Canonical sorted vertex index pairs Vector2i(mini(a, b), maxi(a, b)) shaded smoothly.
@export var soft_edges: Array[Vector2i] = []:
	set(value):
		soft_edges = value
		if is_inside_tree():
			rebuild_mesh()

## When true, generated MeshInstance3D and CollisionShape3D children are owned for .tscn saving.
@export var serialize_children: bool = false:
	set(value):
		serialize_children = value
		if is_inside_tree():
			_sync_child_owners()

var _cached_tri_mesh: TriangleMesh = null
var _rebuilding_mesh: bool = false
var _force_editor_tool_preview: bool = false

static var _show_tool_faces_in_editor: bool = true


## Returns the default grid material, falling back to a procedural grey material on bare clones.
static func get_default_brush_material() -> Material:
	if is_instance_valid(_default_brush_material_cache):
		return _default_brush_material_cache
	if AssetResolver.has_asset(DEFAULT_BRUSH_TEXTURE_PATH):
		var loaded: Material = ResourceLoader.load(DEFAULT_BRUSH_MATERIAL_PATH) as Material
		if is_instance_valid(loaded):
			_default_brush_material_cache = loaded
			return _default_brush_material_cache
	var fallback: StandardMaterial3D = StandardMaterial3D.new()
	fallback.resource_name = "prefab_grid_grey_fallback"
	fallback.albedo_color = Color(0.55, 0.57, 0.6, 1.0)
	fallback.roughness = 0.85
	_default_brush_material_cache = fallback
	return _default_brush_material_cache


## Initializes physics layer conventions for environment geometry.
func _init() -> void:
	collision_layer = 1
	collision_mask = 0


## Ensures collision layers and mesh/collision children are initialized when entering tree.
func _ready() -> void:
	collision_layer = 1
	collision_mask = 0
	if not _should_build_tool_mesh():
		_remove_child_mesh(BRUSH_TOOL_MESH_NODE_NAME)
	var existing_mesh: MeshInstance3D = get_node_or_null("BrushMesh") as MeshInstance3D
	if (
		serialize_children
		and not scene_file_path.is_empty()
		and not _has_any_tool_faces()
		and is_instance_valid(existing_mesh)
		and is_instance_valid(existing_mesh.mesh)
	):
		_cached_tri_mesh = existing_mesh.mesh.generate_triangle_mesh()
		update_gizmos()
		return
	if not vertices.is_empty() and not faces.is_empty():
		rebuild_mesh()


## Returns the tool role string for [param mat] ("nodraw", "shadow_blocker", "player_clip", or "").
static func get_material_tool_role(mat: Material) -> String:
	if not is_instance_valid(mat):
		return TOOL_ROLE_NONE
	if mat.has_meta(TOOL_ROLE_META_KEY):
		var raw_role: Variant = mat.get_meta(TOOL_ROLE_META_KEY)
		if raw_role is String:
			var normalized: String = (raw_role as String).strip_edges().to_lower()
			if (
				normalized == TOOL_ROLE_NODRAW
				or normalized == TOOL_ROLE_SHADOW_BLOCKER
				or normalized == TOOL_ROLE_PLAYER_CLIP
			):
				return normalized
	var lower_path: String = mat.resource_path.to_lower()
	if lower_path.ends_with("/tool_nodraw.tres"):
		return TOOL_ROLE_NODRAW
	if lower_path.ends_with("/tool_shadow_blocker.tres"):
		return TOOL_ROLE_SHADOW_BLOCKER
	if lower_path.ends_with("/tool_player_clip.tres"):
		return TOOL_ROLE_PLAYER_CLIP
	return TOOL_ROLE_NONE


## Returns the built-in tool [Material] matching [param role], or null when unrecognized.
static func get_tool_material(role: String) -> Material:
	var normalized: String = role.strip_edges().to_lower()
	if normalized == TOOL_ROLE_NODRAW:
		return TOOL_NODRAW_MATERIAL
	if normalized == TOOL_ROLE_SHADOW_BLOCKER:
		return TOOL_SHADOW_BLOCKER_MATERIAL
	if normalized == TOOL_ROLE_PLAYER_CLIP:
		return TOOL_PLAYER_CLIP_MATERIAL
	return null


## Returns whether editor tool-face preview meshes are currently shown.
static func is_editor_tool_faces_visible() -> bool:
	return _show_tool_faces_in_editor


## Updates the global editor visibility preference for [constant BRUSH_TOOL_MESH_NODE_NAME].
static func set_editor_tool_faces_visible(enabled: bool) -> void:
	_show_tool_faces_in_editor = enabled


## Applies [param enabled] visibility to every [MolotokBrush] tool preview mesh under [param root].
static func apply_tool_faces_visibility_to_tree(root: Node, enabled: bool) -> void:
	_show_tool_faces_in_editor = enabled
	if not is_instance_valid(root):
		return
	if root is MolotokBrush:
		(root as MolotokBrush).set_tool_faces_visible(enabled)
	for child: Node in root.get_children():
		apply_tool_faces_visibility_to_tree(child, enabled)


## Sets visibility on this brush's editor-only [constant BRUSH_TOOL_MESH_NODE_NAME] child if present.
func set_tool_faces_visible(enabled: bool) -> void:
	var tool_inst: MeshInstance3D = (
		get_node_or_null(NodePath(BRUSH_TOOL_MESH_NODE_NAME)) as MeshInstance3D
	)
	if is_instance_valid(tool_inst):
		tool_inst.visible = enabled


## Rebuilds split render/shadow/tool [ArrayMesh]es, convex colliders, and TriangleMesh cache.
func rebuild_mesh() -> void:
	if _rebuilding_mesh:
		return
	_rebuilding_mesh = true
	var mesh_inst: MeshInstance3D = _ensure_mesh_instance()
	var fallback_mat: Material = (
		brush_material if is_instance_valid(brush_material) else DEFAULT_BRUSH_MATERIAL
	)

	var standard_faces: Array[Dictionary] = []
	var standard_face_indices: Array[int] = []
	var shadow_faces: Array[Dictionary] = []
	var shadow_face_indices: Array[int] = []
	var tool_faces: Array[Dictionary] = []
	var tool_face_indices: Array[int] = []
	var solid_faces: Array[Dictionary] = []
	var solid_face_indices: Array[int] = []

	for f_idx: int in range(faces.size()):
		var f_dict: Dictionary = faces[f_idx]
		var mat: Material = _get_face_material(f_dict, fallback_mat)
		var role: String = get_material_tool_role(mat)
		if role == TOOL_ROLE_NONE:
			standard_faces.append(f_dict)
			standard_face_indices.append(f_idx)
			solid_faces.append(f_dict)
			solid_face_indices.append(f_idx)
		elif role == TOOL_ROLE_SHADOW_BLOCKER:
			shadow_faces.append(f_dict)
			shadow_face_indices.append(f_idx)
			tool_faces.append(f_dict)
			tool_face_indices.append(f_idx)
		else:
			# nodraw and player_clip: omitted from BrushMesh/BrushShadowMesh, solid collision.
			tool_faces.append(f_dict)
			tool_face_indices.append(f_idx)
			solid_faces.append(f_dict)
			solid_face_indices.append(f_idx)

	var corner_normals: Array[Dictionary] = _compute_smooth_corner_normals()

	var visible_mesh: ArrayMesh = _build_array_mesh_from_faces(
		standard_faces, fallback_mat, null, corner_normals, standard_face_indices
	)
	mesh_inst.mesh = visible_mesh
	mesh_inst.layers = 1

	if not shadow_faces.is_empty():
		var shadow_mat: StandardMaterial3D = _create_shadow_blocker_pass_material()
		var shadow_mesh: ArrayMesh = _build_array_mesh_from_faces(
			shadow_faces, fallback_mat, shadow_mat, corner_normals, shadow_face_indices
		)
		if is_instance_valid(shadow_mesh) and shadow_mesh.get_surface_count() > 0:
			var shadow_inst: MeshInstance3D = _ensure_shadow_mesh_instance()
			shadow_inst.mesh = shadow_mesh
			shadow_inst.layers = 1
			shadow_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		else:
			_remove_child_mesh(BRUSH_SHADOW_MESH_NODE_NAME)
	else:
		_remove_child_mesh(BRUSH_SHADOW_MESH_NODE_NAME)

	if _should_build_tool_mesh() and not tool_faces.is_empty():
		var tool_mesh: ArrayMesh = _build_array_mesh_from_faces(
			tool_faces, fallback_mat, null, corner_normals, tool_face_indices
		)
		if is_instance_valid(tool_mesh) and tool_mesh.get_surface_count() > 0:
			var tool_inst: MeshInstance3D = _ensure_tool_mesh_instance()
			tool_inst.mesh = tool_mesh
			tool_inst.layers = 1
			tool_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			tool_inst.visible = _show_tool_faces_in_editor
		else:
			_remove_child_mesh(BRUSH_TOOL_MESH_NODE_NAME)
	else:
		_remove_child_mesh(BRUSH_TOOL_MESH_NODE_NAME)

	var collision_mesh: ArrayMesh = null
	if solid_face_indices.size() == faces.size():
		if tool_faces.is_empty() and corner_normals.is_empty():
			collision_mesh = visible_mesh
		else:
			collision_mesh = _build_untextured_array_mesh(solid_faces)
	elif not solid_faces.is_empty():
		collision_mesh = _build_untextured_array_mesh(solid_faces)

	_rebuild_convex_collisions(collision_mesh, solid_face_indices)
	_sync_child_owners()

	if tool_faces.is_empty():
		if is_instance_valid(visible_mesh) and visible_mesh.get_surface_count() > 0:
			_cached_tri_mesh = visible_mesh.generate_triangle_mesh()
		else:
			_cached_tri_mesh = null
	else:
		_cached_tri_mesh = _build_all_faces_triangle_mesh()
	_rebuilding_mesh = false
	update_gizmos()


## Returns the effective [Material] for face [param face_idx], or null if invalid.
func get_face_material(face_idx: int) -> Material:
	if face_idx < 0 or face_idx >= faces.size():
		return null
	var fallback_mat: Material = (
		brush_material if is_instance_valid(brush_material) else DEFAULT_BRUSH_MATERIAL
	)
	return _get_face_material(faces[face_idx], fallback_mat)


## Assigns [param mat] to face [param face_idx] and rebuilds the multi-surface [ArrayMesh].
func set_face_material(face_idx: int, mat: Material) -> bool:
	if face_idx < 0 or face_idx >= faces.size():
		return false
	var f_dict: Dictionary = faces[face_idx].duplicate(true)
	f_dict["material"] = mat
	faces[face_idx] = f_dict
	rebuild_mesh()
	return true


## Clamps UV scale components away from zero while preserving sign.
static func sanitize_uv_scale(uv_scale: Vector2) -> Vector2:
	var sx: float = uv_scale.x
	var sy: float = uv_scale.y
	if absf(sx) < MIN_UV_SCALE:
		sx = -MIN_UV_SCALE if sx < 0.0 else MIN_UV_SCALE
	if absf(sy) < MIN_UV_SCALE:
		sy = -MIN_UV_SCALE if sy < 0.0 else MIN_UV_SCALE
	return Vector2(sx, sy)


## Returns stored planar UV transform keys for face [param face_idx], or empty if invalid.
func get_face_uv(face_idx: int) -> Dictionary:
	if face_idx < 0 or face_idx >= faces.size():
		return {}
	var f_dict: Dictionary = faces[face_idx]
	return {
		"uv_scale": MolotokGeometryUtils.get_vec2(f_dict, "uv_scale", Vector2.ONE),
		"uv_offset": MolotokGeometryUtils.get_vec2(f_dict, "uv_offset", Vector2.ZERO),
		"uv_rotation": MolotokGeometryUtils.get_float(f_dict, "uv_rotation", 0.0),
	}


## Updates planar UV scale, offset, and rotation on face [param face_idx] and rebuilds.
func set_face_uv(
	face_idx: int,
	uv_scale: Vector2,
	uv_offset: Vector2,
	uv_rotation: float,
) -> bool:
	if face_idx < 0 or face_idx >= faces.size():
		return false
	var safe_scale: Vector2 = sanitize_uv_scale(uv_scale)
	var f_dict: Dictionary = faces[face_idx].duplicate(true)
	f_dict["uv_scale"] = safe_scale
	f_dict["uv_offset"] = uv_offset
	f_dict["uv_rotation"] = uv_rotation
	faces[face_idx] = f_dict
	rebuild_mesh()
	return true


## Resets face [param face_idx] UV transform to grid-aligned planar projection and rebuilds.
func align_face_uv_to_grid(face_idx: int) -> bool:
	return set_face_uv(face_idx, Vector2.ONE, Vector2.ZERO, 0.0)


## Fits face [param face_idx] planar UVs cleanly across [0, 1] on both U and V and rebuilds.
func fit_face_uv(face_idx: int) -> bool:
	if face_idx < 0 or face_idx >= faces.size():
		return false
	var poly: PackedVector3Array = get_face_polygon(face_idx)
	if poly.size() < 3:
		return false
	var norm: Vector3 = MolotokGeometryUtils.compute_polygon_normal(poly)
	if norm.length_squared() < 1e-10:
		return false
	var axes: Array[Vector3] = MolotokGeometryUtils.compute_face_axes(norm)
	var u_axis: Vector3 = axes[0]
	var v_axis: Vector3 = axes[1]
	var uv_rot: float = MolotokGeometryUtils.get_float(faces[face_idx], "uv_rotation", 0.0)

	var min_u: float = INF
	var max_u: float = -INF
	var min_v: float = INF
	var max_v: float = -INF
	for pt: Vector3 in poly:
		var p2d: Vector2 = Vector2(pt.dot(u_axis), pt.dot(v_axis))
		if absf(uv_rot) > 1e-6:
			p2d = p2d.rotated(uv_rot)
		min_u = minf(min_u, p2d.x)
		max_u = maxf(max_u, p2d.x)
		min_v = minf(min_v, p2d.y)
		max_v = maxf(max_v, p2d.y)

	var span_u: float = max_u - min_u
	var span_v: float = max_v - min_v
	if span_u < 1e-6 or span_v < 1e-6:
		return false
	var fitted_scale: Vector2 = sanitize_uv_scale(Vector2(1.0 / span_u, 1.0 / span_v))
	var fitted_offset: Vector2 = Vector2(-min_u * fitted_scale.x, -min_v * fitted_scale.y)
	return set_face_uv(face_idx, fitted_scale, fitted_offset, uv_rot)


## Peels UVs continuously across connected [param face_indices] starting from [param anchor_face].
## When [param along_u] is true, U flows across shared edges; otherwise V flows across them.
## Disconnected faces in [param face_indices] are skipped and retain their existing UVs.
func peel_faces_uv(
	face_indices: Array[int],
	anchor_face: int = -1,
	along_u: bool = true,
) -> bool:
	var valid_faces: Array[int] = []
	for f_idx: int in face_indices:
		if f_idx >= 0 and f_idx < faces.size() and not valid_faces.has(f_idx):
			valid_faces.append(f_idx)
	if valid_faces.size() < 2:
		return false

	var start_idx: int = anchor_face if valid_faces.has(anchor_face) else valid_faces[0]
	var first_neighbor: int = -1
	var first_shared: Dictionary = {}
	for cand: int in valid_faces:
		if cand == start_idx:
			continue
		var shared: Dictionary = _find_shared_face_edge(self, start_idx, cand)
		var raw_found: Variant = shared.get("found", false)
		if raw_found is bool and raw_found:
			first_neighbor = cand
			first_shared = shared
			break
	if first_neighbor < 0:
		return false

	if not _align_peel_anchor_face(start_idx, first_shared, along_u):
		return false

	var visited: Dictionary[int, bool] = {start_idx: true}
	var queue: Array[int] = [start_idx]
	var peeled_count: int = 0
	while not queue.is_empty():
		var curr: int = queue.pop_front()
		for cand: int in valid_faces:
			if visited.has(cand):
				continue
			var shared: Dictionary = _find_shared_face_edge(self, curr, cand)
			var raw_found: Variant = shared.get("found", false)
			if not (raw_found is bool and raw_found):
				continue
			if _propagate_peel_uv(curr, cand, shared, along_u):
				visited[cand] = true
				queue.append(cand)
				peeled_count += 1

	if peeled_count <= 0:
		return false
	rebuild_mesh()
	return true


## Aligns the peel anchor face rotation to the progression axis perpendicular to its shared edge.
func _align_peel_anchor_face(
	face_idx: int,
	shared_edge: Dictionary,
	along_u: bool,
) -> bool:
	var norm: Vector3 = get_face_normal(face_idx)
	if norm.length_squared() < 1e-10:
		return false
	var axes: Array[Vector3] = MolotokGeometryUtils.compute_face_axes(norm)
	var u_axis: Vector3 = axes[0]
	var v_axis: Vector3 = axes[1]
	var p0: Vector3 = shared_edge.get("p0_src", Vector3.ZERO) as Vector3
	var p1: Vector3 = shared_edge.get("p1_src", Vector3.ZERO) as Vector3
	var edge_vec: Vector3 = p1 - p0
	if edge_vec.length_squared() < 1e-10:
		return false
	var edge_dir: Vector3 = edge_vec.normalized()
	var center: Vector3 = get_face_center(face_idx)
	var edge_mid: Vector3 = (p0 + p1) * 0.5
	var step_vec: Vector3 = edge_mid - center
	step_vec -= norm * step_vec.dot(norm)
	step_vec -= edge_dir * step_vec.dot(edge_dir)
	if step_vec.length_squared() < 1e-10:
		step_vec = norm.cross(edge_dir)
	var step_2d: Vector2 = Vector2(step_vec.dot(u_axis), step_vec.dot(v_axis))
	if step_2d.length_squared() < 1e-10:
		return false

	var target_angle: float = 0.0 if along_u else (PI * 0.5)
	var new_rot: float = wrapf(target_angle - step_2d.angle(), -PI, PI)

	var f_dict: Dictionary = faces[face_idx].duplicate(true)
	var orig_scale: Vector2 = MolotokGeometryUtils.get_vec2(f_dict, "uv_scale", Vector2.ONE)
	var orig_offset: Vector2 = MolotokGeometryUtils.get_vec2(f_dict, "uv_offset", Vector2.ZERO)
	var orig_rot: float = MolotokGeometryUtils.get_float(f_dict, "uv_rotation", 0.0)
	var new_scale: Vector2 = sanitize_uv_scale(Vector2(absf(orig_scale.x), absf(orig_scale.y)))

	var center_2d: Vector2 = Vector2(center.dot(u_axis), center.dot(v_axis))
	var old_center_rot: Vector2 = (
		center_2d.rotated(orig_rot) if absf(orig_rot) > 1e-6 else center_2d
	)
	var orig_center_uv: Vector2 = old_center_rot * orig_scale + orig_offset
	var new_center_rot: Vector2 = center_2d.rotated(new_rot) if absf(new_rot) > 1e-6 else center_2d
	var new_offset: Vector2 = orig_center_uv - new_center_rot * new_scale

	f_dict["uv_scale"] = new_scale
	f_dict["uv_offset"] = new_offset
	f_dict["uv_rotation"] = new_rot
	faces[face_idx] = f_dict
	return true


## Propagates continuous UV rotation, scale density, and offset across a shared edge.
func _propagate_peel_uv(
	src_face_idx: int,
	dst_face_idx: int,
	shared_edge: Dictionary,
	along_u: bool,
) -> bool:
	var src_norm: Vector3 = get_face_normal(src_face_idx)
	var dst_norm: Vector3 = get_face_normal(dst_face_idx)
	if src_norm.length_squared() < 1e-10 or dst_norm.length_squared() < 1e-10:
		return false

	var src_axes: Array[Vector3] = MolotokGeometryUtils.compute_face_axes(src_norm)
	var dst_axes: Array[Vector3] = MolotokGeometryUtils.compute_face_axes(dst_norm)
	var p0_src: Vector3 = shared_edge.get("p0_src", Vector3.ZERO) as Vector3
	var p1_src: Vector3 = shared_edge.get("p1_src", Vector3.ZERO) as Vector3
	var p0_dst: Vector3 = shared_edge.get("p0_dst", Vector3.ZERO) as Vector3
	var p1_dst: Vector3 = shared_edge.get("p1_dst", Vector3.ZERO) as Vector3

	var src_e: Vector3 = p1_src - p0_src
	var dst_e: Vector3 = p1_dst - p0_dst
	var src_e2d: Vector2 = Vector2(src_e.dot(src_axes[0]), src_e.dot(src_axes[1]))
	var dst_e2d: Vector2 = Vector2(dst_e.dot(dst_axes[0]), dst_e.dot(dst_axes[1]))
	if src_e2d.length_squared() < 1e-8 or dst_e2d.length_squared() < 1e-8:
		return false

	var src_dict: Dictionary = faces[src_face_idx]
	var src_scale: Vector2 = sanitize_uv_scale(
		MolotokGeometryUtils.get_vec2(src_dict, "uv_scale", Vector2.ONE)
	)
	var src_offset: Vector2 = MolotokGeometryUtils.get_vec2(src_dict, "uv_offset", Vector2.ZERO)
	var src_rot: float = MolotokGeometryUtils.get_float(src_dict, "uv_rotation", 0.0)

	var src_e2d_rot: Vector2 = src_e2d.rotated(src_rot) if absf(src_rot) > 1e-6 else src_e2d
	var dst_rot: float = wrapf(src_e2d_rot.angle() - dst_e2d.angle(), -PI, PI)
	var dst_scale: Vector2 = src_scale

	# Compensate compute_face_axes() handedness flips (e.g., crossing an arch crown)
	# so UV progression continues forward instead of folding back over the shared edge.
	var src_edge_mid: Vector3 = (p0_src + p1_src) * 0.5
	var dst_edge_mid: Vector3 = (p0_dst + p1_dst) * 0.5
	var src_out: Vector3 = src_edge_mid - get_face_center(src_face_idx)
	var dst_in: Vector3 = get_face_center(dst_face_idx) - dst_edge_mid
	var src_out_2d: Vector2 = Vector2(src_out.dot(src_axes[0]), src_out.dot(src_axes[1]))
	var dst_in_2d: Vector2 = Vector2(dst_in.dot(dst_axes[0]), dst_in.dot(dst_axes[1]))
	if absf(src_rot) > 1e-6:
		src_out_2d = src_out_2d.rotated(src_rot)
	if absf(dst_rot) > 1e-6:
		dst_in_2d = dst_in_2d.rotated(dst_rot)
	var src_prog: Vector2 = src_out_2d * src_scale
	var dst_prog: Vector2 = dst_in_2d * dst_scale
	if along_u and absf(src_e2d_rot.x) <= absf(src_e2d_rot.y) * 0.25:
		if src_prog.x * dst_prog.x < 0.0:
			dst_scale.x = -dst_scale.x
	elif not along_u and absf(src_e2d_rot.y) <= absf(src_e2d_rot.x) * 0.25:
		if src_prog.y * dst_prog.y < 0.0:
			dst_scale.y = -dst_scale.y

	var src_p0_2d: Vector2 = Vector2(p0_src.dot(src_axes[0]), p0_src.dot(src_axes[1]))
	if absf(src_rot) > 1e-6:
		src_p0_2d = src_p0_2d.rotated(src_rot)
	var src_uv_0: Vector2 = src_p0_2d * src_scale + src_offset

	var dst_p0_2d: Vector2 = Vector2(p0_dst.dot(dst_axes[0]), p0_dst.dot(dst_axes[1]))
	if absf(dst_rot) > 1e-6:
		dst_p0_2d = dst_p0_2d.rotated(dst_rot)
	var dst_offset: Vector2 = src_uv_0 - dst_p0_2d * dst_scale

	var dst_dict: Dictionary = faces[dst_face_idx].duplicate(true)
	dst_dict["uv_scale"] = dst_scale
	dst_dict["uv_offset"] = dst_offset
	dst_dict["uv_rotation"] = dst_rot
	faces[dst_face_idx] = dst_dict
	return true


## Copies material and UVs from [param src_brush] face [param src_face_idx] to [param dst_face_idx].
## When [param exact_match] is false, aligns UVs seamlessly across a shared edge if present.
func copy_face_uv(
	src_brush: MolotokBrush,
	src_face_idx: int,
	dst_face_idx: int,
	exact_match: bool = false,
) -> bool:
	if not is_instance_valid(src_brush):
		return false
	if src_face_idx < 0 or src_face_idx >= src_brush.faces.size():
		return false
	if dst_face_idx < 0 or dst_face_idx >= faces.size():
		return false

	var src_dict: Dictionary = src_brush.faces[src_face_idx]
	var src_mat: Material = src_brush.get_face_material(src_face_idx)
	var src_scale: Vector2 = MolotokGeometryUtils.get_vec2(src_dict, "uv_scale", Vector2.ONE)
	var src_offset: Vector2 = MolotokGeometryUtils.get_vec2(src_dict, "uv_offset", Vector2.ZERO)
	var src_rot: float = MolotokGeometryUtils.get_float(src_dict, "uv_rotation", 0.0)

	var dst_dict: Dictionary = faces[dst_face_idx].duplicate(true)
	dst_dict["material"] = src_mat
	dst_dict["uv_scale"] = src_scale

	if exact_match:
		dst_dict["uv_offset"] = src_offset
		dst_dict["uv_rotation"] = src_rot
		faces[dst_face_idx] = dst_dict
		rebuild_mesh()
		return true

	var shared_edge: Dictionary = _find_shared_face_edge(src_brush, src_face_idx, dst_face_idx)
	var raw_found: Variant = shared_edge.get("found", false)
	if raw_found is bool and raw_found:
		var src_norm: Vector3 = src_brush.get_face_normal(src_face_idx)
		var dst_norm: Vector3 = get_face_normal(dst_face_idx)
		if src_norm.length_squared() >= 1e-10 and dst_norm.length_squared() >= 1e-10:
			var src_axes: Array[Vector3] = MolotokGeometryUtils.compute_face_axes(src_norm)
			var dst_axes: Array[Vector3] = MolotokGeometryUtils.compute_face_axes(dst_norm)
			var p0_src: Vector3 = shared_edge.get("p0_src", Vector3.ZERO) as Vector3
			var p1_src: Vector3 = shared_edge.get("p1_src", Vector3.ZERO) as Vector3
			var p0_dst: Vector3 = shared_edge.get("p0_dst", Vector3.ZERO) as Vector3
			var p1_dst: Vector3 = shared_edge.get("p1_dst", Vector3.ZERO) as Vector3

			var src_e: Vector3 = p1_src - p0_src
			var dst_e: Vector3 = p1_dst - p0_dst
			var src_e2d: Vector2 = Vector2(src_e.dot(src_axes[0]), src_e.dot(src_axes[1]))
			var dst_e2d: Vector2 = Vector2(dst_e.dot(dst_axes[0]), dst_e.dot(dst_axes[1]))
			if src_e2d.length_squared() > 1e-8 and dst_e2d.length_squared() > 1e-8:
				var src_e2d_rot: Vector2 = (
					src_e2d.rotated(src_rot) if absf(src_rot) > 1e-6 else src_e2d
				)
				var dst_rot: float = wrapf(src_e2d_rot.angle() - dst_e2d.angle(), -PI, PI)
				var src_p0_2d: Vector2 = Vector2(p0_src.dot(src_axes[0]), p0_src.dot(src_axes[1]))
				if absf(src_rot) > 1e-6:
					src_p0_2d = src_p0_2d.rotated(src_rot)
				var src_uv_0: Vector2 = src_p0_2d * src_scale + src_offset

				var dst_p0_2d: Vector2 = Vector2(p0_dst.dot(dst_axes[0]), p0_dst.dot(dst_axes[1]))
				if absf(dst_rot) > 1e-6:
					dst_p0_2d = dst_p0_2d.rotated(dst_rot)
				var dst_offset: Vector2 = src_uv_0 - dst_p0_2d * src_scale

				dst_dict["uv_offset"] = dst_offset
				dst_dict["uv_rotation"] = dst_rot
				faces[dst_face_idx] = dst_dict
				rebuild_mesh()
				return true

	dst_dict["uv_offset"] = src_offset
	dst_dict["uv_rotation"] = src_rot
	faces[dst_face_idx] = dst_dict
	rebuild_mesh()
	return true


## Returns the outward unit normal of face [param face_idx], or Vector3.ZERO if invalid.
func get_face_normal(face_idx: int) -> Vector3:
	if face_idx < 0 or face_idx >= faces.size():
		return Vector3.ZERO
	var poly: PackedVector3Array = get_face_polygon(face_idx)
	if poly.size() < 3:
		return Vector3.ZERO
	return MolotokGeometryUtils.compute_polygon_normal(poly)


## Returns the vertex centroid of face [param face_idx], or Vector3.ZERO if invalid.
func get_face_center(face_idx: int) -> Vector3:
	if face_idx < 0 or face_idx >= faces.size():
		return Vector3.ZERO
	var poly: PackedVector3Array = get_face_polygon(face_idx)
	if poly.is_empty():
		return Vector3.ZERO
	var sum: Vector3 = Vector3.ZERO
	for pt: Vector3 in poly:
		sum += pt
	return sum / float(poly.size())


## Returns the ordered local-space polygon vertices of face [param face_idx].
func get_face_polygon(face_idx: int) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	if face_idx < 0 or face_idx >= faces.size():
		return out
	var indices: PackedInt32Array = MolotokGeometryUtils.get_face_indices(faces[face_idx])
	var v_count: int = vertices.size()
	for v_idx: int in indices:
		if v_idx >= 0 and v_idx < v_count:
			out.append(vertices[v_idx])
	return out


## Returns deduplicated n-gon perimeter edges as sorted [Vector2i] vertex index pairs.
func get_unique_edges() -> Array[Vector2i]:
	var edges: Array[Vector2i] = []
	var seen: Dictionary[Vector2i, bool] = {}
	var v_count: int = vertices.size()
	for f_dict: Dictionary in faces:
		var indices: PackedInt32Array = MolotokGeometryUtils.get_face_indices(f_dict)
		var count: int = indices.size()
		if count < 2:
			continue
		for i: int in range(count):
			var a: int = indices[i]
			var b: int = indices[(i + 1) % count]
			if a < 0 or a >= v_count or b < 0 or b >= v_count or a == b:
				continue
			var key: Vector2i = Vector2i(mini(a, b), maxi(a, b))
			if not seen.has(key):
				seen[key] = true
				edges.append(key)
	return edges


## Returns the cached [TriangleMesh] for editor viewport click picking (standard + tool faces).
func get_mesh_triangle_mesh() -> TriangleMesh:
	if not is_instance_valid(_cached_tri_mesh):
		if not vertices.is_empty() and not faces.is_empty():
			_cached_tri_mesh = _build_all_faces_triangle_mesh()
		else:
			var mesh_inst: MeshInstance3D = get_node_or_null("BrushMesh") as MeshInstance3D
			if is_instance_valid(mesh_inst) and is_instance_valid(mesh_inst.mesh):
				_cached_tri_mesh = mesh_inst.mesh.generate_triangle_mesh()
	return _cached_tri_mesh


## Raycasts against all front-facing n-gon faces in local space; returns closest hit dictionary.
func raycast_face(local_origin: Vector3, local_dir: Vector3) -> Dictionary:
	var empty_hit: Dictionary = {
		"hit": false,
		"face_idx": -1,
		"point": Vector3.ZERO,
		"normal": Vector3.ZERO,
		"distance": INF,
	}
	var dir_len_sq: float = local_dir.length_squared()
	if dir_len_sq < 1e-10:
		return empty_hit
	var dir: Vector3 = local_dir / sqrt(dir_len_sq)

	var best_t: float = INF
	var best_face: int = -1
	var best_pt: Vector3 = Vector3.ZERO
	var best_norm: Vector3 = Vector3.ZERO

	for f_idx: int in range(faces.size()):
		var poly: PackedVector3Array = get_face_polygon(f_idx)
		if poly.size() < 3:
			continue
		var norm: Vector3 = MolotokGeometryUtils.compute_polygon_normal(poly)
		if norm.length_squared() < 1e-10:
			continue
		var denom: float = dir.dot(norm)
		if denom >= -0.0001:
			continue
		var t_val: float = (poly[0] - local_origin).dot(norm) / denom
		if t_val < 0.0 or t_val >= best_t:
			continue
		var hit_pt: Vector3 = local_origin + dir * t_val
		if _point_in_polygon_3d(hit_pt, poly, norm):
			best_t = t_val
			best_face = f_idx
			best_pt = hit_pt
			best_norm = norm

	if best_face < 0:
		return empty_hit
	return {
		"hit": true,
		"face_idx": best_face,
		"point": best_pt,
		"normal": best_norm,
		"distance": best_t,
	}


## Moves vertex [param vert_idx] to [param new_local_pos] and rebuilds mesh and collision.
func move_vertex(vert_idx: int, new_local_pos: Vector3, texture_lock: bool = false) -> void:
	if vert_idx < 0 or vert_idx >= vertices.size():
		return
	var delta_local: Vector3 = new_local_pos - vertices[vert_idx]
	if texture_lock and delta_local.length_squared() > 1e-12:
		for f_idx: int in range(faces.size()):
			var indices: PackedInt32Array = MolotokGeometryUtils.get_face_indices(faces[f_idx])
			if indices.has(vert_idx):
				_compensate_face_uv_offset(f_idx, delta_local)
	vertices[vert_idx] = new_local_pos
	rebuild_mesh()


## Offsets both endpoints of edge ([param v0], [param v1]) by [param delta_local] and rebuilds.
func move_edge(v0: int, v1: int, delta_local: Vector3, texture_lock: bool = false) -> void:
	var v_count: int = vertices.size()
	if v0 < 0 or v0 >= v_count or v1 < 0 or v1 >= v_count or v0 == v1:
		return
	if texture_lock and delta_local.length_squared() > 1e-12:
		for f_idx: int in range(faces.size()):
			var indices: PackedInt32Array = MolotokGeometryUtils.get_face_indices(faces[f_idx])
			if indices.has(v0) or indices.has(v1):
				_compensate_face_uv_offset(f_idx, delta_local)
	vertices[v0] = vertices[v0] + delta_local
	vertices[v1] = vertices[v1] + delta_local
	rebuild_mesh()


## Splits edge ([param v0], [param v1]) at [param t] across all incident faces; returns new index.
func subdivide_edge(v0: int, v1: int, t: float = 0.5) -> int:
	var v_count: int = vertices.size()
	if v0 < 0 or v0 >= v_count or v1 < 0 or v1 >= v_count or v0 == v1:
		return -1
	var clamped_t: float = clampf(t, 0.01, 0.99)
	var new_pos: Vector3 = vertices[v0].lerp(vertices[v1], clamped_t)
	var new_idx: int = vertices.size()
	vertices.append(new_pos)

	var inserted_any: bool = false
	for f_idx: int in range(faces.size()):
		var f_dict: Dictionary = faces[f_idx]
		var indices: PackedInt32Array = MolotokGeometryUtils.get_face_indices(f_dict)
		var updated: PackedInt32Array = PackedInt32Array()
		var count: int = indices.size()
		var modified: bool = false
		for i: int in range(count):
			var a: int = indices[i]
			var b: int = indices[(i + 1) % count]
			updated.append(a)
			if (a == v0 and b == v1) or (a == v1 and b == v0):
				updated.append(new_idx)
				modified = true
		if modified:
			f_dict["indices"] = updated
			faces[f_idx] = f_dict
			inserted_any = true

	if not inserted_any:
		vertices.remove_at(new_idx)
		return -1
	_split_soft_edge(v0, v1, PackedInt32Array([new_idx]))
	rebuild_mesh()
	return new_idx


## Insets a rectangle ([param uv_min], [param uv_max]) centered on face [param face_idx].
func inset_face(face_idx: int, uv_min: Vector2, uv_max: Vector2) -> int:
	if face_idx < 0 or face_idx >= faces.size():
		return -1
	var orig_dict: Dictionary = faces[face_idx]
	var outer_idx: PackedInt32Array = MolotokGeometryUtils.get_face_indices(orig_dict)
	if outer_idx.size() < 3:
		return -1
	var norm: Vector3 = get_face_normal(face_idx)
	if norm.length_squared() < 1e-10:
		return -1
	var center: Vector3 = get_face_center(face_idx)
	var axes: Array[Vector3] = MolotokGeometryUtils.compute_face_axes(norm)
	var u_axis: Vector3 = axes[0]
	var v_axis: Vector3 = axes[1]

	var min_u: float = INF
	var max_u: float = -INF
	var min_v: float = INF
	var max_v: float = -INF
	var outer_2d: PackedVector2Array = PackedVector2Array()
	for v_idx: int in outer_idx:
		var rel: Vector3 = vertices[v_idx] - center
		var p2: Vector2 = Vector2(rel.dot(u_axis), rel.dot(v_axis))
		outer_2d.append(p2)
		min_u = minf(min_u, p2.x)
		max_u = maxf(max_u, p2.x)
		min_v = minf(min_v, p2.y)
		max_v = maxf(max_v, p2.y)

	var u0: float = clampf(minf(uv_min.x, uv_max.x), min_u, max_u)
	var u1: float = clampf(maxf(uv_min.x, uv_max.x), min_u, max_u)
	var v0: float = clampf(minf(uv_min.y, uv_max.y), min_v, max_v)
	var v1: float = clampf(maxf(uv_min.y, uv_max.y), min_v, max_v)
	if (u1 - u0) < 0.005 or (v1 - v0) < 0.005:
		return -1

	var rect_center_2d: Vector2 = Vector2((u0 + u1) * 0.5, (v0 + v1) * 0.5)
	if not _point_in_polygon_2d(rect_center_2d, outer_2d):
		return -1

	var corners_2d: Array[Vector2] = [
		Vector2(u0, v0),
		Vector2(u0, v1),
		Vector2(u1, v1),
		Vector2(u1, v0),
	]
	var inner_idx: PackedInt32Array = PackedInt32Array()
	for c2: Vector2 in corners_2d:
		var p3: Vector3 = center + u_axis * c2.x + v_axis * c2.y
		var vi: int = _find_or_insert_face_vertex(p3, face_idx)
		inner_idx.append(vi)

	inner_idx = _orient_indices_to_normal(inner_idx, norm)
	var ring_polys: Array[PackedInt32Array] = _split_outer_ring(
		MolotokGeometryUtils.get_face_indices(faces[face_idx]), inner_idx, norm
	)

	faces.remove_at(face_idx)
	for ring_poly: PackedInt32Array in ring_polys:
		faces.append(MolotokGeometryUtils.clone_face_with_indices(orig_dict, ring_poly))
	var new_inner_face: Dictionary = MolotokGeometryUtils.clone_face_with_indices(
		orig_dict, inner_idx
	)
	faces.append(new_inner_face)
	var inner_face_idx: int = faces.size() - 1
	rebuild_mesh()
	return inner_face_idx


## Extrudes face [param face_idx] by [param distance]; dissolves on flush push to opposite face.
func extrude_face(face_idx: int, distance: float, texture_lock: bool = false) -> int:
	if face_idx < 0 or face_idx >= faces.size():
		return -1
	if absf(distance) < GEOM_EPS:
		return face_idx

	var orig_dict: Dictionary = faces[face_idx]
	var orig_idx: PackedInt32Array = MolotokGeometryUtils.get_face_indices(orig_dict)
	if orig_idx.size() < 3:
		return -1
	var norm: Vector3 = get_face_normal(face_idx)
	if norm.length_squared() < 1e-10:
		return -1
	var center: Vector3 = get_face_center(face_idx)
	var delta_local: Vector3 = norm * distance

	if distance < 0.0:
		var opp_info: Dictionary = _find_opposite_flush_target(face_idx, norm, center, distance)
		var raw_found: Variant = opp_info.get("found", false)
		if raw_found is bool and raw_found:
			var raw_opp_idx: Variant = opp_info.get("opp_idx", -1)
			var raw_opp_d: Variant = opp_info.get("opp_d", distance)
			var opp_idx: int = raw_opp_idx if raw_opp_idx is int else -1
			var opp_d: float = raw_opp_d if raw_opp_d is float else distance
			_dissolve_through_extrude(face_idx, opp_idx, norm, opp_d)
			rebuild_mesh()
			return -1

	var ext_idx: PackedInt32Array = PackedInt32Array()
	for v_idx: int in orig_idx:
		var new_pt: Vector3 = vertices[v_idx] + delta_local
		ext_idx.append(_find_or_add_vertex(new_pt))

	orig_dict["indices"] = ext_idx
	faces[face_idx] = orig_dict
	if texture_lock:
		_compensate_face_uv_offset(face_idx, delta_local)

	var count: int = orig_idx.size()
	for i: int in range(count):
		var next_i: int = (i + 1) % count
		var side_poly: PackedInt32Array = PackedInt32Array(
			[orig_idx[i], orig_idx[next_i], ext_idx[next_i], ext_idx[i]]
		)
		if MolotokGeometryUtils.count_unique_indices(side_poly) >= 3:
			faces.append(MolotokGeometryUtils.clone_face_with_indices(orig_dict, side_poly))
			if texture_lock:
				_compensate_face_uv_offset(faces.size() - 1, delta_local)

	rebuild_mesh()
	return face_idx


## Deletes face [param face_idx], prunes orphan vertices, and rebuilds mesh and collision.
func delete_face(face_idx: int) -> bool:
	if face_idx < 0 or face_idx >= faces.size():
		return false
	faces.remove_at(face_idx)
	var pruned: Dictionary = MolotokGeometryUtils.prune_unused_vertices(
		vertices, faces, true, soft_edges
	)
	vertices = pruned["vertices"] as PackedVector3Array
	faces = MolotokGeometryUtils.to_typed_faces(pruned["faces"])
	soft_edges = MolotokGeometryUtils.to_typed_edges(pruned["soft_edges"])
	rebuild_mesh()
	return true


## Returns true if undirected [param edge] is currently marked soft on this brush.
func is_edge_soft(edge: Vector2i) -> bool:
	var canon: Vector2i = MolotokGeometryUtils.canonical_edge(edge)
	if canon.x < 0:
		return false
	for raw_e: Vector2i in soft_edges:
		if MolotokGeometryUtils.canonical_edge(raw_e) == canon:
			return true
	return false


## Marks all valid edges in [param edges] as soft or hard, strips stale entries, and rebuilds.
func set_edges_soft(edges: Array[Vector2i], make_soft: bool) -> bool:
	var valid_edges: Dictionary[Vector2i, bool] = MolotokGeometryUtils.collect_face_edge_set(
		faces, vertices.size()
	)
	var soft_set: Dictionary[Vector2i, bool] = {}
	for raw_se: Vector2i in soft_edges:
		var canon_se: Vector2i = MolotokGeometryUtils.canonical_edge(raw_se)
		if canon_se.x >= 0 and valid_edges.has(canon_se):
			soft_set[canon_se] = true

	var changed: bool = false
	for raw_e: Vector2i in edges:
		var canon_e: Vector2i = MolotokGeometryUtils.canonical_edge(raw_e)
		if canon_e.x < 0 or not valid_edges.has(canon_e):
			continue
		if make_soft:
			if not soft_set.has(canon_e):
				soft_set[canon_e] = true
				changed = true
		else:
			if soft_set.has(canon_e):
				soft_set.erase(canon_e)
				changed = true

	var next_soft: Array[Vector2i] = []
	for se: Vector2i in soft_set.keys():
		next_soft.append(se)
	if not changed and next_soft.size() == soft_edges.size():
		return false
	soft_edges = next_soft
	rebuild_mesh()
	return true


## Toggles [param edges] soft/hard: sets all soft if any is hard, else sets all hard.
func toggle_edges_soft(edges: Array[Vector2i]) -> Dictionary:
	var valid_edges: Dictionary[Vector2i, bool] = MolotokGeometryUtils.collect_face_edge_set(
		faces, vertices.size()
	)
	var target_edges: Array[Vector2i] = []
	var seen: Dictionary[Vector2i, bool] = {}
	for raw_e: Vector2i in edges:
		var canon_e: Vector2i = MolotokGeometryUtils.canonical_edge(raw_e)
		if canon_e.x >= 0 and valid_edges.has(canon_e) and not seen.has(canon_e):
			seen[canon_e] = true
			target_edges.append(canon_e)
	if target_edges.is_empty():
		return {"changed": false, "soft": false, "count": 0}

	var any_hard: bool = false
	for edge: Vector2i in target_edges:
		if not is_edge_soft(edge):
			any_hard = true
			break
	set_edges_soft(target_edges, any_hard)
	return {"changed": true, "soft": any_hard, "count": target_edges.size()}


## Strips out-of-range, duplicate, or non-existent pairs from [member soft_edges] and returns them.
func sanitize_soft_edges() -> Array[Vector2i]:
	var cleaned: Array[Vector2i] = MolotokGeometryUtils.sanitize_edges_for_faces(
		soft_edges, faces, vertices.size()
	)
	soft_edges = cleaned
	return cleaned


## Reverses vertex winding on [param face_indices] (or all faces when empty) and rebuilds.
func flip_faces(face_indices: PackedInt32Array = PackedInt32Array()) -> bool:
	if faces.is_empty():
		return false

	var targets: Array[int] = _resolve_target_face_indices(face_indices)
	if targets.is_empty():
		return false

	var flipped_any: bool = false
	for f_idx: int in targets:
		var f_dict: Dictionary = faces[f_idx]
		var indices: PackedInt32Array = MolotokGeometryUtils.get_face_indices(f_dict)
		if indices.size() < 3:
			continue
		var reversed: PackedInt32Array = _reverse_int_array(indices)
		faces[f_idx] = MolotokGeometryUtils.clone_face_with_indices(f_dict, reversed)
		flipped_any = true

	if not flipped_any:
		return false
	rebuild_mesh()
	return true


## Offsets [param face_indices] (or all faces if empty) along averaged normals by [param thickness].
func thicken_faces(
	face_indices: PackedInt32Array,
	thickness: float,
	delete_backfaces: bool = false,
) -> bool:
	if faces.is_empty() or absf(thickness) < GEOM_EPS:
		return false

	var targets: Array[int] = _resolve_target_face_indices(face_indices)
	if targets.is_empty():
		return false

	var target_set: Dictionary[int, bool] = {}
	var vert_norm_sum: Dictionary[int, Vector3] = {}
	var vert_fallback_norm: Dictionary[int, Vector3] = {}
	var edge_counts: Dictionary[Vector2i, int] = {}
	var edge_sources: Array[Dictionary] = []
	var valid_targets: Array[int] = []
	var v_count: int = vertices.size()

	for f_idx: int in targets:
		var f_dict: Dictionary = faces[f_idx]
		var indices: PackedInt32Array = MolotokGeometryUtils.get_face_indices(f_dict)
		if indices.size() < 3:
			continue
		var norm: Vector3 = get_face_normal(f_idx)
		if norm.length_squared() < 1e-10:
			continue
		valid_targets.append(f_idx)
		target_set[f_idx] = true
		var count: int = indices.size()
		for i: int in range(count):
			var a: int = indices[i]
			var b: int = indices[(i + 1) % count]
			if a < 0 or a >= v_count or b < 0 or b >= v_count or a == b:
				continue
			if vert_norm_sum.has(a):
				vert_norm_sum[a] = vert_norm_sum[a] + norm
			else:
				vert_norm_sum[a] = norm
				vert_fallback_norm[a] = norm
			var edge_key: Vector2i = Vector2i(mini(a, b), maxi(a, b))
			if edge_counts.has(edge_key):
				edge_counts[edge_key] = edge_counts[edge_key] + 1
			else:
				edge_counts[edge_key] = 1
			edge_sources.append({"a": a, "b": b, "key": edge_key, "face": f_dict})

	if valid_targets.is_empty():
		return false

	var offset_map: Dictionary[int, int] = {}
	for v_idx: int in vert_norm_sum.keys():
		var avg_norm: Vector3 = vert_norm_sum[v_idx]
		if avg_norm.length_squared() < 1e-10:
			avg_norm = vert_fallback_norm[v_idx]
		else:
			avg_norm = avg_norm.normalized()
		var offset_pos: Vector3 = vertices[v_idx] + avg_norm * thickness
		offset_map[v_idx] = _find_or_add_vertex(offset_pos)

	var is_positive: bool = thickness > 0.0
	var new_faces: Array[Dictionary] = []

	for f_idx: int in range(faces.size()):
		var f_dict: Dictionary = faces[f_idx]
		if not target_set.has(f_idx):
			new_faces.append(f_dict)
			continue
		var orig_idx: PackedInt32Array = MolotokGeometryUtils.get_face_indices(f_dict)
		if not delete_backfaces:
			if is_positive:
				new_faces.append(
					MolotokGeometryUtils.clone_face_with_indices(
						f_dict, _reverse_int_array(orig_idx)
					)
				)
			else:
				new_faces.append(
					MolotokGeometryUtils.clone_face_with_indices(f_dict, orig_idx.duplicate())
				)

		var offset_idx: PackedInt32Array = PackedInt32Array()
		for v_idx: int in orig_idx:
			if offset_map.has(v_idx):
				offset_idx.append(offset_map[v_idx])
		if offset_idx.size() >= 3:
			if not is_positive:
				offset_idx = _reverse_int_array(offset_idx)
			new_faces.append(MolotokGeometryUtils.clone_face_with_indices(f_dict, offset_idx))

	for edge_entry: Dictionary in edge_sources:
		var raw_key: Variant = edge_entry.get("key", Vector2i(-1, -1))
		if not (raw_key is Vector2i):
			continue
		var edge_key: Vector2i = raw_key
		if not edge_counts.has(edge_key) or edge_counts[edge_key] != 1:
			continue
		var raw_a: Variant = edge_entry.get("a", -1)
		var raw_b: Variant = edge_entry.get("b", -1)
		var raw_face: Variant = edge_entry.get("face", {})
		if not (raw_a is int and raw_b is int and raw_face is Dictionary):
			continue
		var a: int = raw_a
		var b: int = raw_b
		if not offset_map.has(a) or not offset_map.has(b):
			continue
		var oa: int = offset_map[a]
		var ob: int = offset_map[b]
		var side_poly: PackedInt32Array = (
			PackedInt32Array([a, b, ob, oa]) if is_positive else PackedInt32Array([b, a, oa, ob])
		)
		if MolotokGeometryUtils.count_unique_indices(side_poly) >= 3:
			new_faces.append(
				MolotokGeometryUtils.clone_face_with_indices(raw_face as Dictionary, side_poly)
			)

	faces = new_faces
	if delete_backfaces:
		var pruned: Dictionary = MolotokGeometryUtils.prune_unused_vertices(
			vertices, faces, true, soft_edges
		)
		vertices = pruned["vertices"] as PackedVector3Array
		faces = MolotokGeometryUtils.to_typed_faces(pruned["faces"])
		soft_edges = MolotokGeometryUtils.to_typed_edges(pruned["soft_edges"])
	else:
		soft_edges = MolotokGeometryUtils.sanitize_edges_for_faces(
			soft_edges, faces, vertices.size()
		)
	rebuild_mesh()
	return true


## Converts edge ([param v0], [param v1]) into an elliptical arch with [param steps] segments.
func arch_edge(v0: int, v1: int, height: float, steps: int) -> bool:
	var v_count: int = vertices.size()
	if v0 < 0 or v0 >= v_count or v1 < 0 or v1 >= v_count or v0 == v1:
		return false
	var clamped_steps: int = clampi(steps, 2, 64)
	var p0: Vector3 = vertices[v0]
	var p1: Vector3 = vertices[v1]
	var chord: Vector3 = p1 - p0
	var chord_len: float = chord.length()
	if chord_len < WELD_EPS:
		return false

	var incident_faces: Array[int] = []
	for f_idx: int in range(faces.size()):
		var indices: PackedInt32Array = MolotokGeometryUtils.get_face_indices(faces[f_idx])
		if (
			_face_contains_directed_edge(indices, v0, v1)
			or _face_contains_directed_edge(indices, v1, v0)
		):
			incident_faces.append(f_idx)
	if incident_faces.is_empty():
		return false

	var chord_dir: Vector3 = chord / chord_len
	var up_dir: Vector3 = Vector3.UP
	if absf(chord_dir.dot(Vector3.UP)) > 0.9:
		var ref_norm: Vector3 = get_face_normal(incident_faces[0])
		up_dir = ref_norm.cross(chord_dir).normalized()
	else:
		up_dir = (Vector3.UP - chord_dir * Vector3.UP.dot(chord_dir)).normalized()
	if up_dir.length_squared() < 1e-8:
		up_dir = Vector3.UP

	var mid: Vector3 = (p0 + p1) * 0.5
	var arc_indices: PackedInt32Array = PackedInt32Array()
	for step_i: int in range(1, clamped_steps):
		var frac: float = float(step_i) / float(clamped_steps)
		var theta: float = PI * frac
		var arc_pt: Vector3 = mid - chord * 0.5 * cos(theta) + up_dir * (height * sin(theta))
		var arc_vi: int = vertices.size()
		vertices.append(arc_pt)
		arc_indices.append(arc_vi)

	for f_idx: int in incident_faces:
		var f_dict: Dictionary = faces[f_idx]
		var indices: PackedInt32Array = MolotokGeometryUtils.get_face_indices(f_dict)
		var updated: PackedInt32Array = PackedInt32Array()
		var count: int = indices.size()
		for i: int in range(count):
			var a: int = indices[i]
			var b: int = indices[(i + 1) % count]
			updated.append(a)
			if a == v0 and b == v1:
				for arc_vi: int in arc_indices:
					updated.append(arc_vi)
			elif a == v1 and b == v0:
				for k: int in range(arc_indices.size() - 1, -1, -1):
					updated.append(arc_indices[k])
		f_dict["indices"] = updated
		faces[f_idx] = f_dict

	_split_soft_edge(v0, v1, arc_indices)
	rebuild_mesh()
	return true


## Bisects the brush by [param local_plane] using Sutherland-Hodgman + cap loop.
func clip_by_plane(local_plane: Plane, keep_mode: int) -> Dictionary:
	var plane_n: Vector3 = local_plane.normal.normalized()
	if plane_n.length_squared() < 1e-8:
		return {"ok": false, "front": null, "back": null}
	var clean_plane: Plane = Plane(plane_n, local_plane.d)

	var front_data: Dictionary = _build_clipped_half(clean_plane, true)
	var back_data: Dictionary = _build_clipped_half(clean_plane, false)
	var raw_f_ok: Variant = front_data.get("ok", false)
	var raw_b_ok: Variant = back_data.get("ok", false)
	var f_ok: bool = raw_f_ok if raw_f_ok is bool else false
	var b_ok: bool = raw_b_ok if raw_b_ok is bool else false

	if keep_mode == KEEP_FRONT:
		if not f_ok:
			return {"ok": false, "front": null, "back": null}
		_apply_clip_data(front_data)
		return {"ok": true, "front": self, "back": null}

	if keep_mode == KEEP_BACK:
		if not b_ok:
			return {"ok": false, "front": null, "back": null}
		_apply_clip_data(back_data)
		return {"ok": true, "front": null, "back": self}

	if not f_ok or not b_ok:
		return {"ok": false, "front": null, "back": null}

	_apply_clip_data(front_data)
	var back_brush: MolotokBrush = MolotokBrush.new()
	var base_name: String = String(name) if not String(name).is_empty() else "MolotokBrush"
	back_brush.name = StringName(base_name + "_Back")
	back_brush.transform = transform
	back_brush.brush_material = brush_material
	back_brush.serialize_children = serialize_children
	back_brush._apply_clip_data(back_data)
	return {"ok": true, "front": self, "back": back_brush}


## Dissolves interior coplanar edges via [MolotokTopologyOps] and rebuilds mesh and collision.
func dissolve_edges(edges: Array[Vector2i]) -> Dictionary:
	var res: Dictionary = MolotokTopologyOps.dissolve_edges(vertices, faces, edges, soft_edges)
	if res.get("ok", false):
		_apply_clip_data(res)
	return res


## Detaches selected faces into a new sibling [MolotokBrush] and rebuilds both brushes.
func detach_faces(face_indices: Array[int]) -> Dictionary:
	var res: Dictionary = MolotokTopologyOps.detach_faces(
		vertices, faces, face_indices, soft_edges
	)
	if not res.get("ok", false):
		return res
	_apply_clip_data(
		{
			"vertices": res.get("remaining_vertices"),
			"faces": res.get("remaining_faces"),
			"soft_edges": res.get("remaining_soft_edges", []),
		}
	)
	var detached: MolotokBrush = MolotokBrush.new()
	var base_name: String = String(name) if not String(name).is_empty() else "MolotokBrush"
	detached.name = StringName(base_name + "_Detached")
	detached.transform = transform
	detached.brush_material = brush_material
	detached.serialize_children = serialize_children
	detached._apply_clip_data(
		{
			"vertices": res.get("detached_vertices"),
			"faces": res.get("detached_faces"),
			"soft_edges": res.get("detached_soft_edges", []),
		}
	)
	res["detached_brush"] = detached
	return res


## Merges [param other_brushes] into this brush, welding seams and removing opposing seam faces.
func merge_brushes(other_brushes: Array[MolotokBrush], weld_eps: float = WELD_EPS) -> Dictionary:
	var self_xf: Transform3D = global_transform if is_inside_tree() else transform
	var payloads: Array[Dictionary] = [
		{
			"transform": self_xf,
			"vertices": vertices,
			"faces": faces,
			"soft_edges": soft_edges,
			"default_material": brush_material,
		}
	]
	for other: MolotokBrush in other_brushes:
		if is_instance_valid(other) and other != self:
			var other_xf: Transform3D = (
				other.global_transform if other.is_inside_tree() else other.transform
			)
			(
				payloads
				. append(
					{
						"transform": other_xf,
						"vertices": other.vertices,
						"faces": other.faces,
						"soft_edges": other.soft_edges,
						"default_material": other.brush_material,
					}
				)
			)
	var res: Dictionary = MolotokTopologyOps.merge_brushes(self_xf, payloads, weld_eps)
	if res.get("ok", false):
		_apply_clip_data(res)
	return res


## Connects selected vertices across a shared face or inserts a quad-ring loop cut on an edge.
func connect_vertices_or_loop_cut(
	selected_verts: Array[int], selected_edges: Array[Vector2i]
) -> Dictionary:
	var res: Dictionary = MolotokTopologyOps.connect_vertices_or_loop_cut(
		vertices, faces, selected_verts, selected_edges, soft_edges
	)
	if res.get("ok", false):
		_apply_clip_data(res)
	return res


## Bridges two open border edges or matched open edge chains with outward-facing quads.
func bridge_edges(edges: Array[Vector2i], mat: Material = null) -> Dictionary:
	var res: Dictionary = MolotokTopologyOps.bridge_edges(
		vertices, faces, edges, mat, soft_edges
	)
	if res.get("ok", false):
		_apply_clip_data(res)
	return res


## Imports any [Mesh] into a [MolotokBrush], welding at 0.001m and merging coplanar triangles.
static func from_mesh(mesh: Mesh, mat: Material = null) -> MolotokBrush:
	if not is_instance_valid(mesh) or mesh.get_surface_count() == 0:
		return null

	var brush: MolotokBrush = MolotokBrush.new()
	var welded_verts: PackedVector3Array = PackedVector3Array()
	var spatial_grid: Dictionary[Vector3i, Array] = {}
	var raw_tris: Array[Dictionary] = []
	var first_mat: Material = mat

	for s_idx: int in range(mesh.get_surface_count()):
		var arrays: Array = mesh.surface_get_arrays(s_idx)
		if arrays.size() <= Mesh.ARRAY_VERTEX:
			continue
		var raw_v: Variant = arrays[Mesh.ARRAY_VERTEX]
		if not (raw_v is PackedVector3Array):
			continue
		var src_verts: PackedVector3Array = raw_v
		if src_verts.is_empty():
			continue

		var surf_mat: Material = mat if is_instance_valid(mat) else mesh.surface_get_material(s_idx)
		if not is_instance_valid(surf_mat):
			surf_mat = DEFAULT_BRUSH_MATERIAL
		if not is_instance_valid(first_mat):
			first_mat = surf_mat

		var remap: PackedInt32Array = PackedInt32Array()
		remap.resize(src_verts.size())
		for i: int in range(src_verts.size()):
			remap[i] = MolotokGeometryUtils.weld_spatial_vertex(
				src_verts[i], welded_verts, spatial_grid, WELD_EPS
			)

		var src_idx: PackedInt32Array = PackedInt32Array()
		var raw_i: Variant = arrays[Mesh.ARRAY_INDEX]
		if raw_i is PackedInt32Array and not (raw_i as PackedInt32Array).is_empty():
			src_idx = raw_i
		else:
			src_idx.resize(src_verts.size())
			for i: int in range(src_verts.size()):
				src_idx[i] = i

		var tri_count: int = int(src_idx.size() / 3.0)
		for t_i: int in range(tri_count):
			var a: int = remap[src_idx[t_i * 3]]
			var b: int = remap[src_idx[t_i * 3 + 1]]
			var c: int = remap[src_idx[t_i * 3 + 2]]
			if a == b or b == c or a == c:
				continue
			var pa: Vector3 = welded_verts[a]
			var pb: Vector3 = welded_verts[b]
			var pc: Vector3 = welded_verts[c]
			var cross_n: Vector3 = (pc - pa).cross(pb - pa)
			if cross_n.length_squared() < 1e-10:
				continue
			var norm: Vector3 = cross_n.normalized()
			(
				raw_tris
				. append(
					{
						"indices": PackedInt32Array([a, b, c]),
						"normal": norm,
						"d": norm.dot(pa),
						"material": surf_mat,
					}
				)
			)

	if welded_verts.is_empty() or raw_tris.is_empty():
		brush.free()
		return null

	var merged_faces: Array[Dictionary] = _merge_coplanar_triangles(raw_tris, welded_verts)
	brush.brush_material = first_mat if is_instance_valid(first_mat) else DEFAULT_BRUSH_MATERIAL
	brush.vertices = welded_verts
	brush.faces = merged_faces
	brush.rebuild_mesh()
	return brush


## Builds a standard face dictionary with default UV transform.
static func make_face(
	indices: PackedInt32Array,
	mat: Material = null,
	uv_scale: Vector2 = Vector2.ONE,
	uv_offset: Vector2 = Vector2.ZERO,
	uv_rotation: float = 0.0,
) -> Dictionary:
	return {
		"indices": indices,
		"material": mat,
		"uv_scale": uv_scale,
		"uv_offset": uv_offset,
		"uv_rotation": uv_rotation,
	}


## Greedily merges adjacent coplanar triangles into simple single-loop n-gon faces.
static func _merge_coplanar_triangles(
	tris: Array[Dictionary],
	verts: PackedVector3Array,
) -> Array[Dictionary]:
	var used: Array[bool] = []
	used.resize(tris.size())
	used.fill(false)
	var out_faces: Array[Dictionary] = []

	for seed_i: int in range(tris.size()):
		if used[seed_i]:
			continue
		used[seed_i] = true
		var seed_tri: Dictionary = tris[seed_i]
		var seed_idx: PackedInt32Array = MolotokGeometryUtils.get_face_indices(seed_tri)
		var poly: Array[int] = [seed_idx[0], seed_idx[1], seed_idx[2]]
		var raw_norm: Variant = seed_tri.get("normal", Vector3.UP)
		var norm: Vector3 = raw_norm if raw_norm is Vector3 else Vector3.UP
		var raw_d: Variant = seed_tri.get("d", 0.0)
		var plane_d: float = raw_d if raw_d is float else 0.0
		var raw_mat: Variant = seed_tri.get("material", null)
		var mat: Material = raw_mat as Material if raw_mat is Material else null

		var grew: bool = true
		while grew:
			grew = false
			for cand_i: int in range(tris.size()):
				if used[cand_i]:
					continue
				var cand: Dictionary = tris[cand_i]
				var raw_cn: Variant = cand.get("normal", Vector3.ZERO)
				var cn: Vector3 = raw_cn if raw_cn is Vector3 else Vector3.ZERO
				if cn.dot(norm) < COPLANAR_DOT:
					continue
				var raw_cd: Variant = cand.get("d", 0.0)
				var cd: float = raw_cd if raw_cd is float else 0.0
				if absf(cd - plane_d) > WELD_EPS:
					continue
				var raw_cm: Variant = cand.get("material", null)
				var cm: Material = raw_cm as Material if raw_cm is Material else null
				if cm != mat:
					continue

				var c_idx: PackedInt32Array = MolotokGeometryUtils.get_face_indices(cand)
				var merged_poly: Array[int] = _try_splice_triangle(poly, c_idx)
				if not merged_poly.is_empty():
					poly = merged_poly
					used[cand_i] = true
					grew = true

		var cleaned: PackedInt32Array = _remove_collinear_loop_verts(poly, verts)
		out_faces.append(make_face(cleaned, mat))

	return out_faces


## Splices a coplanar triangle into [param poly] if they share exactly one opposite edge cleanly.
static func _try_splice_triangle(poly: Array[int], tri: PackedInt32Array) -> Array[int]:
	var p_len: int = poly.size()
	var match_edge: int = -1
	var third_v: int = -1
	var shared_edges: int = 0

	for p_i: int in range(p_len):
		var u: int = poly[p_i]
		var v: int = poly[(p_i + 1) % p_len]
		for t_i: int in range(3):
			var ta: int = tri[t_i]
			var tb: int = tri[(t_i + 1) % 3]
			if ta == v and tb == u:
				shared_edges += 1
				match_edge = p_i
				third_v = tri[(t_i + 2) % 3]

	if shared_edges != 1 or match_edge < 0 or third_v < 0:
		return []
	if poly.has(third_v):
		return []

	var out: Array[int] = []
	for i: int in range(p_len):
		out.append(poly[i])
		if i == match_edge:
			out.append(third_v)
	return out


## Removes strictly collinear middle vertices from a merged polygon loop.
static func _remove_collinear_loop_verts(
	poly: Array[int], verts: PackedVector3Array
) -> PackedInt32Array:
	var current: Array[int] = poly.duplicate()
	var changed: bool = true
	while changed and current.size() > 3:
		changed = false
		var count: int = current.size()
		for i: int in range(count):
			var prev_v: Vector3 = verts[current[(i - 1 + count) % count]]
			var curr_v: Vector3 = verts[current[i]]
			var next_v: Vector3 = verts[current[(i + 1) % count]]
			var d0: Vector3 = curr_v - prev_v
			var d1: Vector3 = next_v - curr_v
			if d0.length_squared() < 1e-10 or d1.length_squared() < 1e-10:
				current.remove_at(i)
				changed = true
				break
			if d0.normalized().dot(d1.normalized()) > 0.99995:
				current.remove_at(i)
				changed = true
				break
	return PackedInt32Array(current)


## Returns true if editor tool preview meshes should be built for this brush.
func _should_build_tool_mesh() -> bool:
	return Engine.is_editor_hint() or _force_editor_tool_preview


## Returns true if any face in this brush resolves to a built-in tool material role.
func _has_any_tool_faces() -> bool:
	var fallback_mat: Material = (
		brush_material if is_instance_valid(brush_material) else DEFAULT_BRUSH_MATERIAL
	)
	for f_dict: Dictionary in faces:
		var mat: Material = _get_face_material(f_dict, fallback_mat)
		if get_material_tool_role(mat) != TOOL_ROLE_NONE:
			return true
	return false


## Builds an opaque double-sided material for [constant BRUSH_SHADOW_MESH_NODE_NAME].
static func _create_shadow_blocker_pass_material() -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.resource_name = "tool_shadow_blocker_pass"
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat


## Computes per-face-corner smooth vertex normals across all faces using [member soft_edges].
## Returns an empty array when no valid soft edges exist (preserving flat shading fast path).
func _compute_smooth_corner_normals() -> Array[Dictionary]:
	if soft_edges.is_empty() or vertices.is_empty() or faces.is_empty():
		return []

	var adj: Dictionary = MolotokTopologyQuery.build_adjacency(vertices, faces)
	var edge_to_faces: Dictionary[Vector2i, Array] = adj["edge_to_faces"]
	var vert_to_faces: Dictionary[int, Array] = adj["vert_to_faces"]
	var vert_to_edges: Dictionary[int, Array] = adj["vert_to_edges"]
	var face_loops: Array[PackedInt32Array] = adj["face_loops"]

	var soft_set: Dictionary[Vector2i, bool] = {}
	for raw_e: Vector2i in soft_edges:
		var canon: Vector2i = MolotokGeometryUtils.canonical_edge(raw_e)
		if canon.x >= 0 and edge_to_faces.has(canon):
			soft_set[canon] = true
	if soft_set.is_empty():
		return []

	var f_count: int = faces.size()
	var area_normals: Array[Vector3] = []
	area_normals.resize(f_count)
	var v_count: int = vertices.size()
	for f_idx: int in range(f_count):
		var loop: PackedInt32Array = face_loops[f_idx]
		var poly: PackedVector3Array = PackedVector3Array()
		for vi: int in loop:
			if vi >= 0 and vi < v_count:
				poly.append(vertices[vi])
		area_normals[f_idx] = MolotokGeometryUtils.compute_polygon_area_weighted_normal(poly)

	var corner_normals: Array[Dictionary] = []
	corner_normals.resize(f_count)
	for f_idx: int in range(f_count):
		corner_normals[f_idx] = {}

	for v_idx: int in vert_to_faces.keys():
		var inc_edges: Array = vert_to_edges.get(v_idx, [])
		var v_soft_edges: Array[Vector2i] = []
		for raw_e: Variant in inc_edges:
			if raw_e is Vector2i:
				var e: Vector2i = raw_e as Vector2i
				if soft_set.has(e):
					v_soft_edges.append(e)
		if v_soft_edges.is_empty():
			continue

		var inc_faces: Array = vert_to_faces[v_idx]
		var face_neighbors: Dictionary[int, Array] = {}
		for raw_f: Variant in inc_faces:
			if raw_f is int:
				face_neighbors[raw_f as int] = []
		for e: Vector2i in v_soft_edges:
			var ef: Array = edge_to_faces.get(e, [])
			for i: int in range(ef.size()):
				var fa: int = int(ef[i])
				if not face_neighbors.has(fa):
					continue
				var nb_a: Array = face_neighbors[fa]
				for j: int in range(i + 1, ef.size()):
					var fb: int = int(ef[j])
					if not face_neighbors.has(fb):
						continue
					if not nb_a.has(fb):
						nb_a.append(fb)
					var nb_b: Array = face_neighbors[fb]
					if not nb_b.has(fa):
						nb_b.append(fa)

		var visited: Dictionary[int, bool] = {}
		for start_f: int in face_neighbors.keys():
			if visited.has(start_f):
				continue
			var comp: Array[int] = [start_f]
			visited[start_f] = true
			var head: int = 0
			while head < comp.size():
				var cur: int = comp[head]
				head += 1
				for raw_n: Variant in face_neighbors[cur]:
					var nf: int = int(raw_n)
					if not visited.has(nf):
						visited[nf] = true
						comp.append(nf)
			if comp.size() <= 1:
				continue
			var n_sum: Vector3 = Vector3.ZERO
			for cf: int in comp:
				n_sum += area_normals[cf]
			if n_sum.length_squared() < 1e-10:
				continue
			var smooth_n: Vector3 = n_sum.normalized()
			for cf: int in comp:
				corner_normals[cf][v_idx] = smooth_n

	return corner_normals


## Builds a multi-surface [ArrayMesh] grouped by material for [param face_list].
func _build_array_mesh_from_faces(
	face_list: Array[Dictionary],
	fallback_mat: Material,
	override_mat: Material = null,
	corner_normals: Array[Dictionary] = [],
	face_indices: Array[int] = [],
) -> ArrayMesh:
	if face_list.is_empty():
		return null
	var use_corner_normals: bool = (
		not corner_normals.is_empty() and face_indices.size() == face_list.size()
	)
	var surf_mats: Array[Material] = []
	var surf_face_lists: Array[Array] = []
	var surf_face_idx_lists: Array[Array] = []
	if is_instance_valid(override_mat):
		surf_mats.append(override_mat)
		var all_bucket: Array = []
		var all_idx_bucket: Array = []
		for i: int in range(face_list.size()):
			all_bucket.append(face_list[i])
			if use_corner_normals:
				all_idx_bucket.append(face_indices[i])
		surf_face_lists.append(all_bucket)
		surf_face_idx_lists.append(all_idx_bucket)
	else:
		for i: int in range(face_list.size()):
			var f_dict: Dictionary = face_list[i]
			var mat: Material = _get_face_material(f_dict, fallback_mat)
			var group_idx: int = surf_mats.find(mat)
			if group_idx < 0:
				group_idx = surf_mats.size()
				surf_mats.append(mat)
				surf_face_lists.append([])
				surf_face_idx_lists.append([])
			var bucket: Array = surf_face_lists[group_idx]
			bucket.append(f_dict)
			if use_corner_normals:
				var idx_bucket: Array = surf_face_idx_lists[group_idx]
				idx_bucket.append(face_indices[i])

	var array_mesh: ArrayMesh = null
	for s_idx: int in range(surf_mats.size()):
		var st: SurfaceTool = SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var s_mat: Material = surf_mats[s_idx]
		if is_instance_valid(s_mat):
			st.set_material(s_mat)
		var f_list: Array = surf_face_lists[s_idx]
		var idx_list: Array = surf_face_idx_lists[s_idx]
		var emitted_any: bool = false
		for j: int in range(f_list.size()):
			var raw_f: Variant = f_list[j]
			if raw_f is Dictionary:
				var vert_normals: Dictionary = {}
				if use_corner_normals and j < idx_list.size():
					var orig_fi: int = int(idx_list[j])
					if orig_fi >= 0 and orig_fi < corner_normals.size():
						vert_normals = corner_normals[orig_fi]
				if _emit_face_triangles(st, raw_f as Dictionary, vert_normals):
					emitted_any = true
		if emitted_any:
			array_mesh = st.commit(array_mesh)
	return array_mesh


## Builds a lightweight single-surface [ArrayMesh] without materials for collision or picking.
func _build_untextured_array_mesh(face_list: Array[Dictionary]) -> ArrayMesh:
	if face_list.is_empty():
		return null
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var emitted_any: bool = false
	for f_dict: Dictionary in face_list:
		if _emit_face_triangles(st, f_dict):
			emitted_any = true
	if not emitted_any:
		return null
	return st.commit()


## Builds a [TriangleMesh] spanning all brush faces (standard + tool faces) for viewport picking.
func _build_all_faces_triangle_mesh() -> TriangleMesh:
	var all_mesh: ArrayMesh = _build_untextured_array_mesh(faces)
	if is_instance_valid(all_mesh) and all_mesh.get_surface_count() > 0:
		return all_mesh.generate_triangle_mesh()
	return null


## Ensures child MeshInstance3D "BrushMesh" exists and returns it.
func _ensure_mesh_instance() -> MeshInstance3D:
	var existing: Node = get_node_or_null(NodePath(BRUSH_MESH_NODE_NAME))
	if existing is MeshInstance3D:
		return existing as MeshInstance3D
	var mesh_inst: MeshInstance3D = MeshInstance3D.new()
	mesh_inst.name = BRUSH_MESH_NODE_NAME
	mesh_inst.layers = 1
	add_child(mesh_inst)
	return mesh_inst


## Ensures child MeshInstance3D "BrushShadowMesh" exists and returns it.
func _ensure_shadow_mesh_instance() -> MeshInstance3D:
	var existing: Node = get_node_or_null(NodePath(BRUSH_SHADOW_MESH_NODE_NAME))
	if existing is MeshInstance3D:
		return existing as MeshInstance3D
	var shadow_inst: MeshInstance3D = MeshInstance3D.new()
	shadow_inst.name = BRUSH_SHADOW_MESH_NODE_NAME
	shadow_inst.layers = 1
	shadow_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	add_child(shadow_inst)
	return shadow_inst


## Ensures child MeshInstance3D "BrushToolMesh" exists and returns it.
func _ensure_tool_mesh_instance() -> MeshInstance3D:
	var existing: Node = get_node_or_null(NodePath(BRUSH_TOOL_MESH_NODE_NAME))
	if existing is MeshInstance3D:
		return existing as MeshInstance3D
	var tool_inst: MeshInstance3D = MeshInstance3D.new()
	tool_inst.name = BRUSH_TOOL_MESH_NODE_NAME
	tool_inst.layers = 1
	tool_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tool_inst.visible = _show_tool_faces_in_editor
	add_child(tool_inst)
	return tool_inst


## Immediately removes and frees a generated child mesh node if present.
func _remove_child_mesh(node_name: StringName) -> void:
	var existing: Node = get_node_or_null(NodePath(node_name))
	if is_instance_valid(existing):
		remove_child(existing)
		existing.free()


## Updates child node owners according to [member serialize_children].
func _sync_child_owners() -> void:
	var target_owner: Node = null
	if serialize_children:
		target_owner = owner if is_instance_valid(owner) else self
	for child: Node in get_children():
		if child.name == BRUSH_TOOL_MESH_NODE_NAME:
			child.owner = null
		elif (
			child.name == BRUSH_MESH_NODE_NAME
			or child.name == BRUSH_SHADOW_MESH_NODE_NAME
			or String(child.name).begins_with("BrushCol_")
		):
			child.owner = target_owner


## Rebuilds direct convex-only BrushCol_0..N [CollisionShape3D] children from solid faces.
func _rebuild_convex_collisions(
	mesh: ArrayMesh,
	solid_face_indices: Array[int] = [],
) -> void:
	var shapes: Array[Shape3D] = []
	var has_all_faces_solid: bool = solid_face_indices.size() == faces.size()
	if (
		not solid_face_indices.is_empty()
		and is_instance_valid(mesh)
		and mesh.get_surface_count() > 0
	):
		if not has_all_faces_solid:
			shapes = _build_per_face_slab_shapes(solid_face_indices)
		elif _is_inward_hollow_shell() or _is_zero_thickness_sheet():
			shapes = _build_per_face_slab_shapes(solid_face_indices)
		elif _is_mesh_convex():
			var hull: ConvexPolygonShape3D = mesh.create_convex_shape(true, true)
			if is_instance_valid(hull):
				shapes.append(hull)
		else:
			shapes = _decompose_convex_shapes(mesh)

	for idx: int in range(shapes.size()):
		var col_name: String = "BrushCol_%d" % idx
		var col_node: CollisionShape3D = get_node_or_null(col_name) as CollisionShape3D
		if not is_instance_valid(col_node):
			col_node = CollisionShape3D.new()
			col_node.name = StringName(col_name)
			add_child(col_node)
		col_node.shape = shapes[idx]

	MolotokGeometryUtils.prune_stale_colliders(self, "BrushCol_", shapes.size())


## Returns true if all vertices lie behind or on every face plane (convex polyhedron).
func _is_mesh_convex() -> bool:
	if faces.size() < 4 or vertices.size() < 4:
		return false
	for f_idx: int in range(faces.size()):
		var poly: PackedVector3Array = get_face_polygon(f_idx)
		if poly.size() < 3:
			continue
		var norm: Vector3 = MolotokGeometryUtils.compute_polygon_normal(poly)
		if norm.length_squared() < 1e-10:
			continue
		var p0: Vector3 = poly[0]
		for vert: Vector3 in vertices:
			if (vert - p0).dot(norm) > WELD_EPS:
				return false
	return true


## Returns true if the brush normals enclose an empty interior (negative signed volume).
func _is_inward_hollow_shell() -> bool:
	if faces.is_empty() or vertices.size() < 3:
		return false
	return _compute_signed_volume() < -GEOM_EPS


## Returns true if the brush is a zero-thickness open sheet (fewer than 4 faces or all coplanar).
func _is_zero_thickness_sheet() -> bool:
	if faces.is_empty() or vertices.size() < 3:
		return false
	if faces.size() < 4:
		return true
	var ref_norm: Vector3 = Vector3.ZERO
	var ref_pt: Vector3 = Vector3.ZERO
	for f_idx: int in range(faces.size()):
		var poly: PackedVector3Array = get_face_polygon(f_idx)
		if poly.size() < 3:
			continue
		var norm: Vector3 = MolotokGeometryUtils.compute_polygon_normal(poly)
		if norm.length_squared() >= 1e-10:
			ref_norm = norm
			ref_pt = poly[0]
			break
	if ref_norm.length_squared() < 1e-10:
		return true
	var coplanar_eps: float = WELD_EPS * 2.0
	for v: Vector3 in vertices:
		if absf((v - ref_pt).dot(ref_norm)) > coplanar_eps:
			return false
	return true


## Computes signed volume relative to vertex centroid (positive=outward, negative=inward).
func _compute_signed_volume() -> float:
	if vertices.is_empty() or faces.is_empty():
		return 0.0
	var centroid: Vector3 = Vector3.ZERO
	for v: Vector3 in vertices:
		centroid += v
	centroid /= float(vertices.size())

	var vol6: float = 0.0
	for f_idx: int in range(faces.size()):
		var poly: PackedVector3Array = get_face_polygon(f_idx)
		if poly.size() < 3:
			continue
		var a: Vector3 = poly[0]
		var rel_a: Vector3 = a - centroid
		for i: int in range(1, poly.size() - 1):
			var b: Vector3 = poly[i]
			var c: Vector3 = poly[i + 1]
			var cross_n: Vector3 = (c - a).cross(b - a)
			vol6 += rel_a.dot(cross_n)
	return vol6 / 6.0


## Builds thin outward-extruded [ConvexPolygonShape3D] wall slabs behind solid faces.
func _build_per_face_slab_shapes(face_indices: Array[int] = []) -> Array[Shape3D]:
	var shapes: Array[Shape3D] = []
	var target_indices: Array[int] = face_indices
	if target_indices.is_empty():
		var fallback_mat: Material = (
			brush_material if is_instance_valid(brush_material) else DEFAULT_BRUSH_MATERIAL
		)
		for idx: int in range(faces.size()):
			var mat: Material = _get_face_material(faces[idx], fallback_mat)
			if get_material_tool_role(mat) != TOOL_ROLE_SHADOW_BLOCKER:
				target_indices.append(idx)
	for f_idx: int in target_indices:
		if f_idx < 0 or f_idx >= faces.size():
			continue
		var poly: PackedVector3Array = get_face_polygon(f_idx)
		if poly.size() < 3:
			continue
		var norm: Vector3 = MolotokGeometryUtils.compute_polygon_normal(poly)
		if norm.length_squared() < 1e-10:
			continue
		var extrude_vec: Vector3 = -norm * SHELL_COLLIDER_THICKNESS
		var axes: Array[Vector3] = MolotokGeometryUtils.compute_face_axes(norm)
		var u_axis: Vector3 = axes[0]
		var v_axis: Vector3 = axes[1]
		var poly_2d: PackedVector2Array = PackedVector2Array()
		for pt: Vector3 in poly:
			poly_2d.append(Vector2(pt.dot(u_axis), pt.dot(v_axis)))

		if poly.size() == 3 or _is_polygon_convex_2d(poly_2d):
			var slab_pts: PackedVector3Array = PackedVector3Array()
			for pt: Vector3 in poly:
				slab_pts.append(pt)
				slab_pts.append(pt + extrude_vec)
			var hull: ConvexPolygonShape3D = ConvexPolygonShape3D.new()
			hull.points = slab_pts
			shapes.append(hull)
		else:
			var tri_indices: PackedInt32Array = Geometry2D.triangulate_polygon(poly_2d)
			var tri_count: int = int(tri_indices.size() / 3.0)
			for t_i: int in range(tri_count):
				var p0: Vector3 = poly[tri_indices[t_i * 3]]
				var p1: Vector3 = poly[tri_indices[t_i * 3 + 1]]
				var p2: Vector3 = poly[tri_indices[t_i * 3 + 2]]
				if (p2 - p0).cross(p1 - p0).length_squared() < 1e-10:
					continue
				var tri_slab: ConvexPolygonShape3D = ConvexPolygonShape3D.new()
				tri_slab.points = PackedVector3Array(
					[
						p0,
						p1,
						p2,
						p0 + extrude_vec,
						p1 + extrude_vec,
						p2 + extrude_vec,
					]
				)
				shapes.append(tri_slab)
	return shapes


## Resolves deduplicated valid face indices, defaulting to all faces when empty.
func _resolve_target_face_indices(face_indices: PackedInt32Array) -> Array[int]:
	var targets: Array[int] = []
	var face_count: int = faces.size()
	if face_indices.is_empty():
		for i: int in range(face_count):
			targets.append(i)
		return targets
	var seen: Dictionary[int, bool] = {}
	for f_idx: int in face_indices:
		if f_idx >= 0 and f_idx < face_count and not seen.has(f_idx):
			seen[f_idx] = true
			targets.append(f_idx)
	return targets


## Returns a reversed copy of [param indices].
func _reverse_int_array(indices: PackedInt32Array) -> PackedInt32Array:
	var rev: PackedInt32Array = PackedInt32Array()
	rev.resize(indices.size())
	var last: int = indices.size() - 1
	for i: int in range(indices.size()):
		rev[i] = indices[last - i]
	return rev


## Decomposes a concave [ArrayMesh] into compound [ConvexPolygonShape3D] shapes via BSP + VHACD.
func _decompose_convex_shapes(mesh: ArrayMesh) -> Array[Shape3D]:
	var bsp_shapes: Array[Shape3D] = []
	_collect_bsp_convex_shapes(vertices, faces, 0, bsp_shapes)
	if bsp_shapes.size() > 1:
		return bsp_shapes

	return MolotokGeometryUtils.decompose_convex_shapes_vhacd(mesh)


## Recursively splits concave polyhedra along reflex face planes into exact convex hulls.
func _collect_bsp_convex_shapes(
	part_verts: PackedVector3Array,
	part_faces: Array[Dictionary],
	depth: int,
	out_shapes: Array[Shape3D],
) -> void:
	if out_shapes.size() >= 16 or part_verts.size() < 4 or part_faces.size() < 4:
		return
	var split_plane: Plane = _find_reflex_split_plane(part_verts, part_faces)
	if split_plane.normal.length_squared() < 0.5 or depth >= 6:
		var hull: ConvexPolygonShape3D = ConvexPolygonShape3D.new()
		hull.points = part_verts
		out_shapes.append(hull)
		return

	var front_half: Dictionary = _clip_raw_part(part_verts, part_faces, split_plane, true)
	var back_half: Dictionary = _clip_raw_part(part_verts, part_faces, split_plane, false)
	var raw_f_ok: Variant = front_half.get("ok", false)
	var raw_b_ok: Variant = back_half.get("ok", false)
	var f_ok: bool = raw_f_ok if raw_f_ok is bool else false
	var b_ok: bool = raw_b_ok if raw_b_ok is bool else false

	if not f_ok or not b_ok:
		var hull: ConvexPolygonShape3D = ConvexPolygonShape3D.new()
		hull.points = part_verts
		out_shapes.append(hull)
		return

	var f_verts: PackedVector3Array = (
		front_half.get("vertices", PackedVector3Array()) as PackedVector3Array
	)
	var f_faces: Array[Dictionary] = MolotokGeometryUtils.to_typed_faces(
		front_half.get("faces", [])
	)
	var b_verts: PackedVector3Array = (
		back_half.get("vertices", PackedVector3Array()) as PackedVector3Array
	)
	var b_faces: Array[Dictionary] = MolotokGeometryUtils.to_typed_faces(back_half.get("faces", []))
	_collect_bsp_convex_shapes(f_verts, f_faces, depth + 1, out_shapes)
	_collect_bsp_convex_shapes(b_verts, b_faces, depth + 1, out_shapes)


## Finds the first face plane with vertices strictly in front (indicating concavity).
func _find_reflex_split_plane(
	part_verts: PackedVector3Array,
	part_faces: Array[Dictionary],
) -> Plane:
	for f_dict: Dictionary in part_faces:
		var poly: PackedVector3Array = _polygon_from_raw(part_verts, f_dict)
		if poly.size() < 3:
			continue
		var norm: Vector3 = MolotokGeometryUtils.compute_polygon_normal(poly)
		if norm.length_squared() < 1e-10:
			continue
		var p0: Vector3 = poly[0]
		var has_front: bool = false
		var has_back: bool = false
		for v: Vector3 in part_verts:
			var signed_d: float = (v - p0).dot(norm)
			if signed_d > WELD_EPS * 2.0:
				has_front = true
			elif signed_d < -WELD_EPS * 2.0:
				has_back = true
			if has_front and has_back:
				return Plane(norm, norm.dot(p0))
	return Plane(Vector3.ZERO, 0.0)


## Extracts polygon vertices from [param part_verts] and [param f_dict].
func _polygon_from_raw(part_verts: PackedVector3Array, f_dict: Dictionary) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	var v_count: int = part_verts.size()
	for v_idx: int in MolotokGeometryUtils.get_face_indices(f_dict):
		if v_idx >= 0 and v_idx < v_count:
			out.append(part_verts[v_idx])
	return out


## Clips a raw (vertices, faces) part to one side of [param plane] without mutating self.
func _clip_raw_part(
	part_verts: PackedVector3Array,
	part_faces: Array[Dictionary],
	plane: Plane,
	keep_front: bool,
) -> Dictionary:
	var saved_v: PackedVector3Array = vertices
	var saved_f: Array[Dictionary] = faces
	vertices = part_verts
	faces = part_faces
	var res: Dictionary = _build_clipped_half(plane, keep_front)
	vertices = saved_v
	faces = saved_f
	return res


## Triangulates a single n-gon face dictionary into [param st] with planar UVs.
func _emit_face_triangles(
	st: SurfaceTool,
	f_dict: Dictionary,
	vert_normals: Dictionary = {},
) -> bool:
	var indices: PackedInt32Array = MolotokGeometryUtils.get_face_indices(f_dict)
	if indices.size() < 3:
		return false
	var poly: PackedVector3Array = PackedVector3Array()
	var valid_v_indices: PackedInt32Array = PackedInt32Array()
	var v_count: int = vertices.size()
	for v_idx: int in indices:
		if v_idx >= 0 and v_idx < v_count:
			poly.append(vertices[v_idx])
			valid_v_indices.append(v_idx)
	if poly.size() < 3:
		return false

	var norm: Vector3 = MolotokGeometryUtils.compute_polygon_normal(poly)
	if norm.length_squared() < 1e-10:
		return false

	var poly_normals: PackedVector3Array = PackedVector3Array()
	var has_custom_normals: bool = not vert_normals.is_empty()
	if has_custom_normals:
		poly_normals.resize(poly.size())
		for i: int in range(poly.size()):
			var vi: int = valid_v_indices[i]
			var raw_vn: Variant = vert_normals.get(vi, norm)
			var vn: Vector3 = raw_vn as Vector3 if raw_vn is Vector3 else norm
			poly_normals[i] = vn if vn.length_squared() >= 1e-10 else norm

	var uv_scale: Vector2 = MolotokGeometryUtils.get_vec2(f_dict, "uv_scale", Vector2.ONE)
	var uv_offset: Vector2 = MolotokGeometryUtils.get_vec2(f_dict, "uv_offset", Vector2.ZERO)
	var uv_rot: float = MolotokGeometryUtils.get_float(f_dict, "uv_rotation", 0.0)
	var axes: Array[Vector3] = MolotokGeometryUtils.compute_face_axes(norm)
	var u_axis: Vector3 = axes[0]
	var v_axis: Vector3 = axes[1]

	if poly.size() == 3:
		return _add_oriented_triangle(
			st,
			poly[0],
			poly[1],
			poly[2],
			norm,
			u_axis,
			v_axis,
			uv_scale,
			uv_offset,
			uv_rot,
			poly_normals[0] if has_custom_normals else Vector3.ZERO,
			poly_normals[1] if has_custom_normals else Vector3.ZERO,
			poly_normals[2] if has_custom_normals else Vector3.ZERO,
		)

	var poly_2d: PackedVector2Array = PackedVector2Array()
	for pt: Vector3 in poly:
		poly_2d.append(Vector2(pt.dot(u_axis), pt.dot(v_axis)))

	var emitted: bool = false
	if _is_polygon_convex_2d(poly_2d):
		for i: int in range(1, poly.size() - 1):
			if _add_oriented_triangle(
				st,
				poly[0],
				poly[i],
				poly[i + 1],
				norm,
				u_axis,
				v_axis,
				uv_scale,
				uv_offset,
				uv_rot,
				poly_normals[0] if has_custom_normals else Vector3.ZERO,
				poly_normals[i] if has_custom_normals else Vector3.ZERO,
				poly_normals[i + 1] if has_custom_normals else Vector3.ZERO,
			):
				emitted = true
		return emitted

	var tri_indices: PackedInt32Array = Geometry2D.triangulate_polygon(poly_2d)
	if tri_indices.is_empty():
		for i: int in range(1, poly.size() - 1):
			if _add_oriented_triangle(
				st,
				poly[0],
				poly[i],
				poly[i + 1],
				norm,
				u_axis,
				v_axis,
				uv_scale,
				uv_offset,
				uv_rot,
				poly_normals[0] if has_custom_normals else Vector3.ZERO,
				poly_normals[i] if has_custom_normals else Vector3.ZERO,
				poly_normals[i + 1] if has_custom_normals else Vector3.ZERO,
			):
				emitted = true
		return emitted

	var tri_count: int = int(tri_indices.size() / 3.0)
	for t_i: int in range(tri_count):
		var ia: int = tri_indices[t_i * 3]
		var ib: int = tri_indices[t_i * 3 + 1]
		var ic: int = tri_indices[t_i * 3 + 2]
		if _add_oriented_triangle(
			st,
			poly[ia],
			poly[ib],
			poly[ic],
			norm,
			u_axis,
			v_axis,
			uv_scale,
			uv_offset,
			uv_rot,
			poly_normals[ia] if has_custom_normals else Vector3.ZERO,
			poly_normals[ib] if has_custom_normals else Vector3.ZERO,
			poly_normals[ic] if has_custom_normals else Vector3.ZERO,
		):
			emitted = true
	return emitted


## Emits one oriented triangle into [param st] with planar UV transform and per-vertex normals.
func _add_oriented_triangle(
	st: SurfaceTool,
	v0: Vector3,
	v1: Vector3,
	v2: Vector3,
	expected_normal: Vector3,
	u_axis: Vector3,
	v_axis: Vector3,
	uv_scale: Vector2,
	uv_offset: Vector2,
	uv_rot: float,
	n0: Vector3 = Vector3.ZERO,
	n1: Vector3 = Vector3.ZERO,
	n2: Vector3 = Vector3.ZERO,
) -> bool:
	var oriented: PackedVector3Array = MolotokGeometryUtils.orient_triangle(
		v0, v1, v2, expected_normal
	)
	if oriented.is_empty():
		return false
	var p0: Vector3 = oriented[0]
	var p1: Vector3 = oriented[1]
	var p2: Vector3 = oriented[2]
	var flat_norm: Vector3 = oriented[3]

	var flipped: bool = (v2 - v0).cross(v1 - v0).dot(expected_normal) < 0.0
	var rn0: Vector3 = n0 if n0.length_squared() >= 1e-10 else flat_norm
	var rn1: Vector3 = n1 if n1.length_squared() >= 1e-10 else flat_norm
	var rn2: Vector3 = n2 if n2.length_squared() >= 1e-10 else flat_norm
	if flipped:
		var tmp: Vector3 = rn1
		rn1 = rn2
		rn2 = tmp

	var pts: Array[Vector3] = [p0, p1, p2]
	var norms: Array[Vector3] = [rn0, rn1, rn2]
	for idx: int in range(3):
		var pt: Vector3 = pts[idx]
		var uv: Vector2 = Vector2(pt.dot(u_axis), pt.dot(v_axis))
		if absf(uv_rot) > 1e-6:
			uv = uv.rotated(uv_rot)
		uv = uv * uv_scale + uv_offset
		st.set_normal(norms[idx])
		st.set_uv(uv)
		st.add_vertex(pt)
	return true


## Compensates [param face_idx] uv_offset for a local translation [param delta_local].
func _compensate_face_uv_offset(face_idx: int, delta_local: Vector3) -> void:
	if face_idx < 0 or face_idx >= faces.size():
		return
	var norm: Vector3 = get_face_normal(face_idx)
	if norm.length_squared() < 1e-10:
		return
	var axes: Array[Vector3] = MolotokGeometryUtils.compute_face_axes(norm)
	var delta_uv: Vector2 = Vector2(delta_local.dot(axes[0]), delta_local.dot(axes[1]))
	if delta_uv.length_squared() < 1e-12:
		return
	var f_dict: Dictionary = faces[face_idx].duplicate(true)
	var uv_scale: Vector2 = MolotokGeometryUtils.get_vec2(f_dict, "uv_scale", Vector2.ONE)
	var uv_offset: Vector2 = MolotokGeometryUtils.get_vec2(f_dict, "uv_offset", Vector2.ZERO)
	var uv_rot: float = MolotokGeometryUtils.get_float(f_dict, "uv_rotation", 0.0)
	if absf(uv_rot) > 1e-6:
		delta_uv = delta_uv.rotated(uv_rot)
	f_dict["uv_offset"] = uv_offset - delta_uv * uv_scale
	faces[face_idx] = f_dict


## Finds a shared geometric edge between [param src_brush] face and this brush's [param dst_face].
func _find_shared_face_edge(
	src_brush: MolotokBrush,
	src_face_idx: int,
	dst_face_idx: int,
) -> Dictionary:
	var src_poly: PackedVector3Array = src_brush.get_face_polygon(src_face_idx)
	var dst_poly: PackedVector3Array = get_face_polygon(dst_face_idx)
	if src_poly.size() < 3 or dst_poly.size() < 3:
		return {"found": false}

	var use_world: bool = is_inside_tree() and src_brush.is_inside_tree()
	var src_xf: Transform3D = src_brush.global_transform if use_world else src_brush.transform
	var dst_xf: Transform3D = global_transform if use_world else transform
	var same_brush: bool = src_brush == self
	var eps_sq: float = (WELD_EPS * 2.0) * (WELD_EPS * 2.0)

	var matched_src: Array[Vector3] = []
	var matched_dst: Array[Vector3] = []
	for s_pt: Vector3 in src_poly:
		var s_cmp: Vector3 = s_pt if same_brush else src_xf * s_pt
		for d_pt: Vector3 in dst_poly:
			var d_cmp: Vector3 = d_pt if same_brush else dst_xf * d_pt
			if s_cmp.distance_squared_to(d_cmp) <= eps_sq:
				var duplicate_pt: bool = false
				for existing: Vector3 in matched_dst:
					if existing.distance_squared_to(d_pt) <= eps_sq:
						duplicate_pt = true
						break
				if not duplicate_pt:
					matched_src.append(s_pt)
					matched_dst.append(d_pt)
				break

	if matched_src.size() >= 2:
		return {
			"found": true,
			"p0_src": matched_src[0],
			"p1_src": matched_src[1],
			"p0_dst": matched_dst[0],
			"p1_dst": matched_dst[1],
		}
	return {"found": false}


## Returns true if a 2D polygon loop is strictly convex with consistent turn sign.
func _is_polygon_convex_2d(pts: PackedVector2Array) -> bool:
	var count: int = pts.size()
	if count < 4:
		return true
	var sign_val: float = 0.0
	for i: int in range(count):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[(i + 1) % count]
		var c: Vector2 = pts[(i + 2) % count]
		var cross_z: float = (b - a).cross(c - b)
		if absf(cross_z) < 1e-6:
			continue
		if sign_val == 0.0:
			sign_val = cross_z
		elif sign_val * cross_z < 0.0:
			return false
	return true


## Returns true if 3D point [param pt] lies inside [param poly] on plane [param norm].
func _point_in_polygon_3d(pt: Vector3, poly: PackedVector3Array, norm: Vector3) -> bool:
	var axes: Array[Vector3] = MolotokGeometryUtils.compute_face_axes(norm)
	var u_axis: Vector3 = axes[0]
	var v_axis: Vector3 = axes[1]
	var pt_2d: Vector2 = Vector2(pt.dot(u_axis), pt.dot(v_axis))
	var poly_2d: PackedVector2Array = PackedVector2Array()
	for v3: Vector3 in poly:
		poly_2d.append(Vector2(v3.dot(u_axis), v3.dot(v_axis)))
	return _point_in_polygon_2d(pt_2d, poly_2d)


## Returns true if 2D point [param pt] is inside [param poly] or within boundary epsilon.
func _point_in_polygon_2d(pt: Vector2, poly: PackedVector2Array) -> bool:
	if Geometry2D.is_point_in_polygon(pt, poly):
		return true
	var count: int = poly.size()
	for i: int in range(count):
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[(i + 1) % count]
		var seg: Vector2 = b - a
		var seg_len_sq: float = seg.length_squared()
		if seg_len_sq < 1e-10:
			continue
		var proj: float = clampf((pt - a).dot(seg) / seg_len_sq, 0.0, 1.0)
		if a.lerp(b, proj).distance_to(pt) <= GEOM_EPS:
			return true
	return false


## Finds or adds a welded vertex at [param pos] and returns its index.
func _find_or_add_vertex(pos: Vector3) -> int:
	var eps_sq: float = WELD_EPS * WELD_EPS
	for idx: int in range(vertices.size()):
		if vertices[idx].distance_squared_to(pos) <= eps_sq:
			return idx
	var new_idx: int = vertices.size()
	vertices.append(pos)
	return new_idx


## Finds an existing vertex or splits an edge of [param face_idx] if [param pos] lies on it.
func _find_or_insert_face_vertex(pos: Vector3, face_idx: int) -> int:
	var eps_sq: float = WELD_EPS * WELD_EPS
	for idx: int in range(vertices.size()):
		if vertices[idx].distance_squared_to(pos) <= eps_sq:
			return idx
	var indices: PackedInt32Array = MolotokGeometryUtils.get_face_indices(faces[face_idx])
	var count: int = indices.size()
	for i: int in range(count):
		var v0: int = indices[i]
		var v1: int = indices[(i + 1) % count]
		var p0: Vector3 = vertices[v0]
		var p1: Vector3 = vertices[v1]
		var seg: Vector3 = p1 - p0
		var seg_len_sq: float = seg.length_squared()
		if seg_len_sq < 1e-8:
			continue
		var t_val: float = (pos - p0).dot(seg) / seg_len_sq
		if t_val > 0.005 and t_val < 0.995:
			var proj: Vector3 = p0 + seg * t_val
			if proj.distance_to(pos) <= WELD_EPS * 2.0:
				return _insert_vertex_on_edge_no_rebuild(v0, v1, proj)
	var new_idx: int = vertices.size()
	vertices.append(pos)
	return new_idx


## Inserts [param pos] onto edge ([param v0], [param v1]) in all faces without rebuilding.
func _insert_vertex_on_edge_no_rebuild(v0: int, v1: int, pos: Vector3) -> int:
	var new_idx: int = vertices.size()
	vertices.append(pos)
	for f_idx: int in range(faces.size()):
		var f_dict: Dictionary = faces[f_idx]
		var indices: PackedInt32Array = MolotokGeometryUtils.get_face_indices(f_dict)
		var updated: PackedInt32Array = PackedInt32Array()
		var count: int = indices.size()
		var modified: bool = false
		for i: int in range(count):
			var a: int = indices[i]
			var b: int = indices[(i + 1) % count]
			updated.append(a)
			if (a == v0 and b == v1) or (a == v1 and b == v0):
				updated.append(new_idx)
				modified = true
		if modified:
			f_dict["indices"] = updated
			faces[f_idx] = f_dict
	return new_idx


## Reverses [param indices] if their polygon normal opposes [param target_norm].
func _orient_indices_to_normal(indices: PackedInt32Array, target_norm: Vector3) -> PackedInt32Array:
	var poly: PackedVector3Array = PackedVector3Array()
	for v_idx: int in indices:
		poly.append(vertices[v_idx])
	var norm: Vector3 = MolotokGeometryUtils.compute_polygon_normal(poly)
	if norm.dot(target_norm) >= 0.0:
		return indices
	var rev: PackedInt32Array = PackedInt32Array()
	for i: int in range(indices.size() - 1, -1, -1):
		rev.append(indices[i])
	return rev


## Splits an outer face loop around a 4-corner inner loop into non-overlapping ring quads/ngons.
func _split_outer_ring(
	outer: PackedInt32Array,
	inner: PackedInt32Array,
	norm: Vector3,
) -> Array[PackedInt32Array]:
	var out_polys: Array[PackedInt32Array] = []
	var n_out: int = outer.size()
	var n_in: int = inner.size()
	if n_out < 3 or n_in < 3:
		return out_polys

	var anchors: Array[int] = []
	var best_start: int = 0
	var best_dist: float = INF
	for i: int in range(n_out):
		var d: float = vertices[outer[i]].distance_squared_to(vertices[inner[0]])
		if d < best_dist:
			best_dist = d
			best_start = i
	anchors.append(best_start)

	var prev_offset: int = 0
	for k: int in range(1, n_in):
		var best_off: int = prev_offset
		var best_d: float = INF
		for off: int in range(prev_offset, n_out):
			var idx: int = (best_start + off) % n_out
			var d: float = vertices[outer[idx]].distance_squared_to(vertices[inner[k]])
			if d < best_d:
				best_d = d
				best_off = off
		anchors.append((best_start + best_off) % n_out)
		prev_offset = best_off

	for k: int in range(n_in):
		var a0: int = anchors[k]
		var a1: int = anchors[(k + 1) % n_in]
		var ring: PackedInt32Array = PackedInt32Array()
		var cur: int = a0
		var safety: int = 0
		ring.append(outer[cur])
		while cur != a1 and safety <= n_out:
			cur = (cur + 1) % n_out
			ring.append(outer[cur])
			safety += 1
		var q_next: int = inner[(k + 1) % n_in]
		var q_curr: int = inner[k]
		if ring[ring.size() - 1] != q_next:
			ring.append(q_next)
		if q_curr != ring[0] and q_curr != q_next:
			ring.append(q_curr)
		var unique_ring: PackedInt32Array = MolotokGeometryUtils.dedup_consecutive(ring)
		if (
			MolotokGeometryUtils.count_unique_indices(unique_ring) >= 3
			and _polygon_area_3d(unique_ring, norm) > 1e-5
		):
			out_polys.append(unique_ring)
	return out_polys


## Computes the signed 2D area of [param loop] projected onto plane [param norm].
func _polygon_area_3d(loop: PackedInt32Array, norm: Vector3) -> float:
	if loop.size() < 3:
		return 0.0
	var axes: Array[Vector3] = MolotokGeometryUtils.compute_face_axes(norm)
	var u_axis: Vector3 = axes[0]
	var v_axis: Vector3 = axes[1]
	var area2: float = 0.0
	var count: int = loop.size()
	for i: int in range(count):
		var a3: Vector3 = vertices[loop[i]]
		var b3: Vector3 = vertices[loop[(i + 1) % count]]
		var a2: Vector2 = Vector2(a3.dot(u_axis), a3.dot(v_axis))
		var b2: Vector2 = Vector2(b3.dot(u_axis), b3.dot(v_axis))
		area2 += a2.x * b2.y - b2.x * a2.y
	return absf(area2) * 0.5


## Searches for an opposite parallel face hit when pushing [param face_idx] inward.
func _find_opposite_flush_target(
	face_idx: int,
	norm: Vector3,
	center: Vector3,
	distance: float,
) -> Dictionary:
	var best_idx: int = -1
	var best_d: float = -INF
	for j: int in range(faces.size()):
		if j == face_idx:
			continue
		var opp_poly: PackedVector3Array = get_face_polygon(j)
		if opp_poly.size() < 3:
			continue
		var opp_norm: Vector3 = MolotokGeometryUtils.compute_polygon_normal(opp_poly)
		if opp_norm.dot(norm) > -0.99:
			continue
		var opp_d: float = (opp_poly[0] - center).dot(norm)
		if opp_d > 0.001:
			continue
		if distance > opp_d + FLUSH_DISSOLVE_EPS:
			continue
		var projected_center: Vector3 = center + norm * opp_d
		if _point_in_polygon_3d(projected_center, opp_poly, opp_norm):
			if opp_d > best_d:
				best_d = opp_d
				best_idx = j
	if best_idx < 0:
		return {"found": false, "opp_idx": -1, "opp_d": 0.0}
	return {"found": true, "opp_idx": best_idx, "opp_d": best_d}


## Dissolves pushed face [param face_idx] into [param opp_idx], punching an open tunnel.
func _dissolve_through_extrude(
	face_idx: int,
	opp_idx: int,
	norm: Vector3,
	opp_d: float,
) -> void:
	var orig_dict: Dictionary = faces[face_idx]
	var orig_idx: PackedInt32Array = MolotokGeometryUtils.get_face_indices(orig_dict)
	var opp_dict: Dictionary = faces[opp_idx]
	var opp_norm: Vector3 = get_face_normal(opp_idx)
	var opp_center: Vector3 = get_face_center(opp_idx)

	var hole_idx: PackedInt32Array = PackedInt32Array()
	for v_idx: int in orig_idx:
		var pt_on_opp: Vector3 = vertices[v_idx] + norm * opp_d
		hole_idx.append(_find_or_insert_face_vertex(pt_on_opp, opp_idx))

	var hole_oriented_for_opp: PackedInt32Array = _orient_indices_to_normal(hole_idx, opp_norm)
	var opp_ring: Array[PackedInt32Array] = _split_outer_ring(
		MolotokGeometryUtils.get_face_indices(faces[opp_idx]), hole_oriented_for_opp, opp_norm
	)

	var orig_area: float = _polygon_area_3d(orig_idx, norm)
	var opp_area: float = _polygon_area_3d(
		MolotokGeometryUtils.get_face_indices(faces[opp_idx]), opp_norm
	)
	var fully_covers_opp: bool = (
		orig_area >= opp_area - 1e-4
		and (get_face_center(face_idx) + norm * opp_d).distance_to(opp_center) < FLUSH_DISSOLVE_EPS
	)

	var hi_idx: int = maxi(face_idx, opp_idx)
	var lo_idx: int = mini(face_idx, opp_idx)
	faces.remove_at(hi_idx)
	faces.remove_at(lo_idx)

	if not fully_covers_opp:
		for ring_poly: PackedInt32Array in opp_ring:
			faces.append(MolotokGeometryUtils.clone_face_with_indices(opp_dict, ring_poly))

	var count: int = orig_idx.size()
	for i: int in range(count):
		var next_i: int = (i + 1) % count
		var side_poly: PackedInt32Array = PackedInt32Array(
			[orig_idx[i], orig_idx[next_i], hole_idx[next_i], hole_idx[i]]
		)
		if MolotokGeometryUtils.count_unique_indices(side_poly) < 3:
			continue
		var side_norm: Vector3 = (
			MolotokGeometryUtils
			. compute_polygon_normal(
				PackedVector3Array(
					[
						vertices[side_poly[0]],
						vertices[side_poly[1]],
						vertices[side_poly[2]],
						vertices[side_poly[3]],
					]
				)
			)
		)
		if side_norm.length_squared() < 1e-10:
			continue
		var side_mid: Vector3 = (
			(
				vertices[side_poly[0]]
				+ vertices[side_poly[1]]
				+ vertices[side_poly[2]]
				+ vertices[side_poly[3]]
			)
			* 0.25
		)
		if _dissolve_overlapping_boundary_face(side_mid, side_norm, side_poly):
			continue
		faces.append(MolotokGeometryUtils.clone_face_with_indices(orig_dict, side_poly))

	var pruned: Dictionary = MolotokGeometryUtils.prune_unused_vertices(
		vertices, faces, true, soft_edges
	)
	vertices = pruned["vertices"] as PackedVector3Array
	faces = MolotokGeometryUtils.to_typed_faces(pruned["faces"])
	soft_edges = MolotokGeometryUtils.to_typed_edges(pruned["soft_edges"])


## Checks if a tunnel side quad overlaps an opposite exterior boundary face (e.g. floor).
func _dissolve_overlapping_boundary_face(
	side_mid: Vector3,
	side_norm: Vector3,
	side_poly: PackedInt32Array,
) -> bool:
	for f_idx: int in range(faces.size()):
		var f_poly: PackedVector3Array = get_face_polygon(f_idx)
		if f_poly.size() < 3:
			continue
		var f_norm: Vector3 = MolotokGeometryUtils.compute_polygon_normal(f_poly)
		if f_norm.dot(side_norm) > -0.99:
			continue
		if absf((side_mid - f_poly[0]).dot(f_norm)) > FLUSH_DISSOLVE_EPS:
			continue
		if not _point_in_polygon_3d(side_mid, f_poly, f_norm):
			continue
		var f_dict: Dictionary = faces[f_idx]
		var hole_oriented: PackedInt32Array = _orient_indices_to_normal(side_poly, f_norm)
		var ring_polys: Array[PackedInt32Array] = _split_outer_ring(
			MolotokGeometryUtils.get_face_indices(f_dict), hole_oriented, f_norm
		)
		faces.remove_at(f_idx)
		for ring_poly: PackedInt32Array in ring_polys:
			faces.append(MolotokGeometryUtils.clone_face_with_indices(f_dict, ring_poly))
		return true
	return false


## Clips all faces to one side of [param plane] and builds the planar cap face(s).
func _build_clipped_half(plane: Plane, keep_front: bool) -> Dictionary:
	var new_verts: PackedVector3Array = PackedVector3Array()
	var new_faces: Array[Dictionary] = []
	var cap_segments: Array[Array] = []

	for f_idx: int in range(faces.size()):
		var f_dict: Dictionary = faces[f_idx]
		var poly: PackedVector3Array = get_face_polygon(f_idx)
		if poly.size() < 3:
			continue

		var has_kept: bool = false
		var has_culled: bool = false
		for pt: Vector3 in poly:
			var dist: float = plane.distance_to(pt)
			var signed_d: float = dist if keep_front else -dist
			if signed_d > WELD_EPS:
				has_kept = true
			elif signed_d < -WELD_EPS:
				has_culled = true

		var clipped: PackedVector3Array = _clip_polygon_to_halfspace(poly, plane, keep_front)
		if clipped.size() >= 3:
			var poly_indices: PackedInt32Array = PackedInt32Array()
			for pt: Vector3 in clipped:
				poly_indices.append(_weld_linear_vertex(pt, new_verts))
			poly_indices = MolotokGeometryUtils.dedup_consecutive(poly_indices)
			if MolotokGeometryUtils.count_unique_indices(poly_indices) >= 3:
				new_faces.append(MolotokGeometryUtils.clone_face_with_indices(f_dict, poly_indices))

		if has_kept and has_culled and clipped.size() >= 2:
			for i: int in range(clipped.size()):
				var a: Vector3 = clipped[i]
				var b: Vector3 = clipped[(i + 1) % clipped.size()]
				if (
					absf(plane.distance_to(a)) <= WELD_EPS
					and absf(plane.distance_to(b)) <= WELD_EPS
				):
					if a.distance_squared_to(b) > WELD_EPS * WELD_EPS:
						cap_segments.append([b, a])

	if new_faces.is_empty():
		return {"ok": false}

	var cap_normal: Vector3 = -plane.normal if keep_front else plane.normal
	var cap_loops: Array[PackedVector3Array] = _chain_cap_segments(cap_segments)
	for loop_pts: PackedVector3Array in cap_loops:
		if loop_pts.size() < 3:
			continue
		var cap_indices: PackedInt32Array = PackedInt32Array()
		for pt: Vector3 in loop_pts:
			cap_indices.append(_weld_linear_vertex(pt, new_verts))
		cap_indices = MolotokGeometryUtils.dedup_consecutive(cap_indices)
		if MolotokGeometryUtils.count_unique_indices(cap_indices) >= 3:
			var poly_norm: Vector3 = MolotokGeometryUtils.compute_polygon_normal(loop_pts)
			if poly_norm.dot(cap_normal) < 0.0:
				var rev: PackedInt32Array = PackedInt32Array()
				for k: int in range(cap_indices.size() - 1, -1, -1):
					rev.append(cap_indices[k])
				cap_indices = rev
			new_faces.append(make_face(cap_indices, brush_material))

	var new_soft_edges: Array[Vector2i] = []
	if not soft_edges.is_empty():
		var raw_clipped_soft: Array[Vector2i] = []
		var v_count: int = vertices.size()
		for raw_se: Vector2i in soft_edges:
			var canon_se: Vector2i = MolotokGeometryUtils.canonical_edge(raw_se)
			if canon_se.x < 0 or canon_se.x >= v_count or canon_se.y >= v_count:
				continue
			var seg: PackedVector3Array = _clip_segment_to_halfspace(
				vertices[canon_se.x], vertices[canon_se.y], plane, keep_front
			)
			if seg.size() == 2:
				var ia: int = _find_linear_vertex(seg[0], new_verts)
				var ib: int = _find_linear_vertex(seg[1], new_verts)
				if ia >= 0 and ib >= 0 and ia != ib:
					raw_clipped_soft.append(Vector2i(mini(ia, ib), maxi(ia, ib)))
		new_soft_edges = MolotokGeometryUtils.sanitize_edges_for_faces(
			raw_clipped_soft, new_faces, new_verts.size()
		)

	return {
		"ok": true,
		"vertices": new_verts,
		"faces": new_faces,
		"soft_edges": new_soft_edges,
	}


## Clips 3D polygon [param poly] against half-space defined by [param plane] and [param keep_front].
func _clip_polygon_to_halfspace(
	poly: PackedVector3Array,
	plane: Plane,
	keep_front: bool,
) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	var count: int = poly.size()
	for i: int in range(count):
		var a: Vector3 = poly[i]
		var b: Vector3 = poly[(i + 1) % count]
		var da: float = plane.distance_to(a)
		var db: float = plane.distance_to(b)
		if not keep_front:
			da = -da
			db = -db
		var a_in: bool = da >= -GEOM_EPS
		var b_in: bool = db >= -GEOM_EPS
		if a_in:
			out.append(a)
			if not b_in:
				var denom: float = da - db
				if absf(denom) > 1e-8:
					out.append(a.lerp(b, clampf(da / denom, 0.0, 1.0)))
		elif b_in:
			var denom: float = da - db
			if absf(denom) > 1e-8:
				out.append(a.lerp(b, clampf(da / denom, 0.0, 1.0)))
	return out


## Chains unordered directed cap plane segments into closed polygon loops.
func _chain_cap_segments(segments: Array[Array]) -> Array[PackedVector3Array]:
	var loops: Array[PackedVector3Array] = []
	var used: Array[bool] = []
	used.resize(segments.size())
	used.fill(false)

	for start_i: int in range(segments.size()):
		if used[start_i]:
			continue
		used[start_i] = true
		var seg0: Array = segments[start_i]
		var start_pt: Vector3 = seg0[0] as Vector3
		var curr_pt: Vector3 = seg0[1] as Vector3
		var loop_pts: PackedVector3Array = PackedVector3Array([start_pt, curr_pt])

		var closed: bool = false
		for _step: int in range(segments.size()):
			if curr_pt.distance_to(start_pt) <= WELD_EPS * 2.0 and loop_pts.size() >= 3:
				closed = true
				break
			var next_i: int = -1
			var best_d: float = WELD_EPS * 4.0
			for cand_i: int in range(segments.size()):
				if used[cand_i]:
					continue
				var cand_seg: Array = segments[cand_i]
				var cand_a: Vector3 = cand_seg[0] as Vector3
				var d: float = curr_pt.distance_to(cand_a)
				if d < best_d:
					best_d = d
					next_i = cand_i
			if next_i < 0:
				break
			used[next_i] = true
			var next_seg: Array = segments[next_i]
			curr_pt = next_seg[1] as Vector3
			if curr_pt.distance_to(start_pt) <= WELD_EPS * 2.0:
				closed = true
				break
			loop_pts.append(curr_pt)

		if closed and loop_pts.size() >= 3:
			loops.append(loop_pts)
	return loops


## Welds [param pt] into [param verts] within [constant WELD_EPS] linearly.
func _weld_linear_vertex(pt: Vector3, verts: PackedVector3Array) -> int:
	var eps_sq: float = WELD_EPS * WELD_EPS
	for i: int in range(verts.size()):
		if verts[i].distance_squared_to(pt) <= eps_sq:
			return i
	var idx: int = verts.size()
	verts.append(pt)
	return idx


## Replaces soft edge ([param v0], [param v1]) with chain segments through [param inserted_verts].
func _split_soft_edge(v0: int, v1: int, inserted_verts: PackedInt32Array) -> void:
	if soft_edges.is_empty() or inserted_verts.is_empty():
		return
	var target: Vector2i = MolotokGeometryUtils.canonical_edge(Vector2i(v0, v1))
	if target.x < 0:
		return
	var next_soft: Array[Vector2i] = []
	var found: bool = false
	for raw_se: Vector2i in soft_edges:
		var canon: Vector2i = MolotokGeometryUtils.canonical_edge(raw_se)
		if canon == target:
			found = true
			continue
		if canon.x >= 0:
			next_soft.append(canon)
	if not found:
		return
	var chain: PackedInt32Array = PackedInt32Array([v0])
	for vi: int in inserted_verts:
		chain.append(vi)
	chain.append(v1)
	for i: int in range(chain.size() - 1):
		var seg: Vector2i = MolotokGeometryUtils.canonical_edge(Vector2i(chain[i], chain[i + 1]))
		if seg.x >= 0:
			next_soft.append(seg)
	soft_edges = MolotokGeometryUtils.sanitize_edges_for_faces(next_soft, faces, vertices.size())


## Clips segment ([param a], [param b]) to the half-space defined by [param plane] and [param keep_front].
func _clip_segment_to_halfspace(
	a: Vector3,
	b: Vector3,
	plane: Plane,
	keep_front: bool,
) -> PackedVector3Array:
	var da: float = plane.distance_to(a)
	var db: float = plane.distance_to(b)
	if not keep_front:
		da = -da
		db = -db
	var a_in: bool = da >= -GEOM_EPS
	var b_in: bool = db >= -GEOM_EPS
	if not a_in and not b_in:
		return PackedVector3Array()
	var qa: Vector3 = a
	var qb: Vector3 = b
	if a_in and not b_in:
		var denom: float = da - db
		if absf(denom) <= 1e-8:
			return PackedVector3Array()
		qb = a.lerp(b, clampf(da / denom, 0.0, 1.0))
	elif b_in and not a_in:
		var denom: float = da - db
		if absf(denom) <= 1e-8:
			return PackedVector3Array()
		qa = a.lerp(b, clampf(da / denom, 0.0, 1.0))
	if qa.distance_squared_to(qb) <= WELD_EPS * WELD_EPS:
		return PackedVector3Array()
	return PackedVector3Array([qa, qb])


## Finds the index of [param pt] in [param verts] within [constant WELD_EPS], or -1 if absent.
func _find_linear_vertex(pt: Vector3, verts: PackedVector3Array) -> int:
	var eps_sq: float = WELD_EPS * WELD_EPS
	for i: int in range(verts.size()):
		if verts[i].distance_squared_to(pt) <= eps_sq:
			return i
	return -1


## Applies clipped vertices, faces, and optional soft_edges from [param clip_data] and rebuilds.
func _apply_clip_data(clip_data: Dictionary) -> void:
	var raw_v: Variant = clip_data.get("vertices", PackedVector3Array())
	var raw_f: Variant = clip_data.get("faces", [])
	vertices = raw_v if raw_v is PackedVector3Array else PackedVector3Array()
	faces = MolotokGeometryUtils.to_typed_faces(raw_f)
	if clip_data.has("soft_edges"):
		soft_edges = MolotokGeometryUtils.sanitize_edges_for_faces(
			MolotokGeometryUtils.to_typed_edges(clip_data["soft_edges"]), faces, vertices.size()
		)
	else:
		soft_edges = MolotokGeometryUtils.sanitize_edges_for_faces(
			soft_edges, faces, vertices.size()
		)
	rebuild_mesh()


## Returns true if face [param indices] contains the directed edge ([param a], [param b]).
func _face_contains_directed_edge(indices: PackedInt32Array, a: int, b: int) -> bool:
	var count: int = indices.size()
	for i: int in range(count):
		if indices[i] == a and indices[(i + 1) % count] == b:
			return true
	return false


## Safely reads a material from a face dictionary with [param fallback].
func _get_face_material(f_dict: Dictionary, fallback: Material) -> Material:
	var raw: Variant = f_dict.get("material", null)
	if raw is Material and is_instance_valid(raw as Material):
		return raw as Material
	return fallback
