@tool
# class_name PaintingFrame
extends StaticBody3D
## Wall-mounted weathered painting frame with swappable artwork and nail-pivot tilt.

## Surface slot index for the outer wood frame molding.
const FRAME_SLOT: int = 0
## Surface slot index for the recessed artwork canvas quad.
const CANVAS_SLOT: int = 1
## Local pivot point near the top center rail for wall-nail tilting.
const NAIL_PIVOT: Vector3 = Vector3(0.0, 0.85, 0.0)
## Default local center of the box collider (+Z forward from wall).
const BASE_COLLIDER_POS: Vector3 = Vector3(0.0, 0.45, 0.0275)
## Maximum absolute tilt angle in degrees around the local Z axis.
const MAX_TILT_DEG: float = 35.0
## Matte roughness applied to generated canvas artwork materials.
const CANVAS_ROUGHNESS: float = 0.85

## Wood PBR material applied to [member FRAME_SLOT].
@export var frame_material: Material = null:
	set(value):
		frame_material = value
		if is_instance_valid(self) and is_inside_tree():
			_apply_frame_material()

## Painting artwork texture mapped to [member CANVAS_SLOT].
@export var painting_texture: Texture2D = null:
	set(value):
		painting_texture = value
		if is_instance_valid(self) and is_inside_tree():
			_apply_painting_texture()

## Z-axis wall tilt in degrees around the top nail pivot.
@export_range(-35.0, 35.0, 0.5) var tilt_deg: float = 0.0:
	set(value):
		tilt_deg = clampf(value, -MAX_TILT_DEG, MAX_TILT_DEG)
		if is_instance_valid(self) and is_inside_tree():
			_apply_tilt()

# shortcut: local static cache; route through MaterialCache once canvas helper exists
static var _canvas_mat_cache: Dictionary[int, StandardMaterial3D] = {}

var _mesh_instance: MeshInstance3D = null

@onready var _model: Node3D = $Model
@onready var _collider: CollisionShape3D = $CollisionShape3D


## Disables per-frame callbacks, resolves frame mesh, and applies exported overrides.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	assert(absf(tilt_deg) <= MAX_TILT_DEG, "tilt_deg exceeds MAX_TILT_DEG")
	_mesh_instance = _find_frame_mesh(_model)
	assert(_mesh_instance != null, "PaintingFrame missing MeshInstance3D in Model")
	_apply_frame_material()
	_apply_painting_texture()
	_apply_tilt()


## Recursively locates the first [MeshInstance3D] under [param root].
func _find_frame_mesh(root: Node) -> MeshInstance3D:
	if not is_instance_valid(root):
		return null
	if root is MeshInstance3D:
		return root as MeshInstance3D
	for child: Node in root.get_children():
		var found: MeshInstance3D = _find_frame_mesh(child)
		if found != null:
			return found
	return null


## Applies [member frame_material] to [member FRAME_SLOT] on render layer 1.
func _apply_frame_material() -> void:
	if not is_instance_valid(_mesh_instance) or frame_material == null:
		return
	_mesh_instance.layers = 1
	_mesh_instance.set_surface_override_material(FRAME_SLOT, frame_material)


## Applies or clears the cached canvas material for [member painting_texture].
func _apply_painting_texture() -> void:
	if not is_instance_valid(_mesh_instance):
		return
	if painting_texture == null:
		_mesh_instance.set_surface_override_material(CANVAS_SLOT, null)
		return
	var mat: StandardMaterial3D = _get_or_create_canvas_material(painting_texture)
	_mesh_instance.set_surface_override_material(CANVAS_SLOT, mat)


## Returns a shared [StandardMaterial3D] keyed by [param tex] RID.
func _get_or_create_canvas_material(tex: Texture2D) -> StandardMaterial3D:
	var key: int = tex.get_rid().get_id()
	var cached: Variant = _canvas_mat_cache.get(key)
	if cached is StandardMaterial3D:
		return cached
	# Create once per unique texture; shared across all frames displaying this art
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.roughness = CANVAS_ROUGHNESS
	mat.metallic = 0.0
	_canvas_mat_cache[key] = mat
	return mat


## Rotates [member _model] and [member _collider] around [member NAIL_PIVOT].
func _apply_tilt() -> void:
	if not is_instance_valid(_model) or not is_instance_valid(_collider):
		return
	var rad: float = deg_to_rad(tilt_deg)
	var pivot_rot: Transform3D = (
		Transform3D(Basis.IDENTITY, NAIL_PIVOT)
		* Transform3D(Basis(Vector3.BACK, rad), Vector3.ZERO)
		* Transform3D(Basis.IDENTITY, -NAIL_PIVOT)
	)
	_model.transform = pivot_rot
	_collider.transform = pivot_rot * Transform3D(Basis.IDENTITY, BASE_COLLIDER_POS)
