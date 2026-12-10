@tool
## Dynamic climbable metal ladder rebuilding MultiMesh rails, rungs, and wall brackets.
class_name DynamicMetalLadder
extends Ladder

## Base asset folder containing dynamic metal ladder mesh parts.
const LADDER_MODEL_DIR: String = "res://assets/models/dynamic_metal_ladder/"
## Path to exported vertical rail mesh GLB created by prop pipeline.
const DEFAULT_RAIL_GLB_PATH: String = LADDER_MODEL_DIR + "ladder_rail_1m.glb"
## Path to exported anti-slip rung mesh GLB created by prop pipeline.
const DEFAULT_RUNG_GLB_PATH: String = LADDER_MODEL_DIR + "ladder_rung.glb"
## Path to exported wall standoff U-bracket GLB created by prop pipeline.
const DEFAULT_BRACKET_GLB_PATH: String = LADDER_MODEL_DIR + "ladder_bracket.glb"
## Reference length (meters) of the exported [constant DEFAULT_RUNG_GLB_PATH] asset.
const BASE_RUNG_WIDTH: float = 0.60

@export_group("Ladder Dimensions")
## Total vertical ladder height in meters.
@export var ladder_height: float = 4.0:
	set(value):
		ladder_height = maxf(0.6, value)
		_sync_ladder_size()
		_request_rebuild()

## Clear width in meters between left and right vertical rails.
@export var ladder_width: float = 0.60:
	set(value):
		ladder_width = maxf(0.3, value)
		_sync_ladder_size()
		_request_rebuild()

## Vertical spacing in meters between consecutive rungs.
@export var rung_spacing: float = 0.35:
	set(value):
		rung_spacing = maxf(0.15, value)
		_request_rebuild()

## Vertical spacing in meters between wall standoff bracket pairs.
@export var bracket_spacing: float = 1.6:
	set(value):
		bracket_spacing = maxf(0.5, value)
		_request_rebuild()

## Forward Z standoff distance in meters from wall plane to ladder center.
@export var wall_standoff: float = 0.18:
	set(value):
		wall_standoff = maxf(0.05, value)
		_request_rebuild()

@export_group("Mesh Parts")
## Optional 1m vertical rail mesh (centered Y in [-0.5, 0.5]); falls back to procedural mesh.
@export var rail_mesh: Mesh = null:
	set(value):
		rail_mesh = value
		_request_rebuild()

## Optional 0.60m horizontal rung mesh; falls back to procedural mesh.
@export var rung_mesh: Mesh = null:
	set(value):
		rung_mesh = value
		_request_rebuild()

## Optional wall standoff bracket mesh extending -Z; falls back to procedural mesh.
@export var bracket_mesh: Mesh = null:
	set(value):
		bracket_mesh = value
		_request_rebuild()

## Optional shared material applied across ladder MultiMeshes.
@export var ladder_material: Material = null:
	set(value):
		ladder_material = value
		_request_rebuild()

## MultiMesh container rendering the 2 vertical side rails.
var _rails_mm: MultiMeshInstance3D = null
## MultiMesh container rendering all horizontal rungs.
var _rungs_mm: MultiMeshInstance3D = null
## MultiMesh container rendering wall standoff brackets.
var _brackets_mm: MultiMeshInstance3D = null
## Static collision body backing the physical ladder rails.
var _rail_collider: StaticBody3D = null
## Deferred rebuild coalescing flag for editor property tweaks.
var _rebuild_queued: bool = false


## Initializes base [Ladder] trigger, resolves mesh assets, and builds MultiMesh geometry.
func _ready() -> void:
	_sync_ladder_size()
	super._ready()
	set_process(false)
	set_physics_process(false)
	_ensure_multimesh_nodes()
	_resolve_default_meshes()
	_rebuild_ladder()


## Synchronizes inherited [member Ladder.ladder_size] and trigger collision offsets.
func _sync_ladder_size() -> void:
	ladder_size = Vector3(ladder_width + 0.25, ladder_height, 0.28)
	var col_node: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D
	if is_instance_valid(col_node):
		col_node.position = Vector3(0.0, 0.0, wall_standoff + 0.08)


## Coalesces multiple property edits in a single frame into one deferred rebuild.
func _request_rebuild() -> void:
	if not is_inside_tree() or _rebuild_queued:
		return
	_rebuild_queued = true
	call_deferred(&"_rebuild_ladder")


## Ensures required [MultiMeshInstance3D] and static backing collider nodes exist.
func _ensure_multimesh_nodes() -> void:
	_rails_mm = _get_or_create_multimesh("RailsMultiMesh")
	_rungs_mm = _get_or_create_multimesh("RungsMultiMesh")
	_brackets_mm = _get_or_create_multimesh("BracketsMultiMesh")

	_rail_collider = get_node_or_null("RailCollider") as StaticBody3D
	if not is_instance_valid(_rail_collider):
		_rail_collider = StaticBody3D.new()
		_rail_collider.name = "RailCollider"
		_rail_collider.collision_layer = CollisionLayers.MASK_ENVIRONMENT
		_rail_collider.collision_mask = CollisionLayers.MASK_NONE
		add_child(_rail_collider)

	if not is_instance_valid(_rail_collider.get_node_or_null("CollisionShape3D")):
		var col: CollisionShape3D = CollisionShape3D.new()
		col.name = "CollisionShape3D"
		col.shape = BoxShape3D.new()
		_rail_collider.add_child(col)


## Retrieves or creates a [MultiMeshInstance3D] child with an initialized [MultiMesh].
func _get_or_create_multimesh(node_name: String) -> MultiMeshInstance3D:
	var existing: Node = get_node_or_null(node_name)
	var mm_inst: MultiMeshInstance3D = (
		existing as MultiMeshInstance3D
		if existing is MultiMeshInstance3D
		else MultiMeshInstance3D.new()
	)
	if not is_instance_valid(existing):
		mm_inst.name = node_name
		mm_inst.layers = CollisionLayers.RENDER_MASK_ENVIRONMENT
		add_child(mm_inst)
	if mm_inst.multimesh == null:
		var mm: MultiMesh = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm_inst.multimesh = mm
	return mm_inst


## Loads GLB part meshes if available on disk, or generates lightweight procedural fallbacks.
func _resolve_default_meshes() -> void:
	if rail_mesh == null:
		rail_mesh = _extract_glb_mesh(DEFAULT_RAIL_GLB_PATH)
	if rail_mesh == null:
		var fallback_rail: BoxMesh = BoxMesh.new()
		fallback_rail.size = Vector3(0.05, 1.0, 0.05)
		rail_mesh = fallback_rail

	if rung_mesh == null:
		rung_mesh = _extract_glb_mesh(DEFAULT_RUNG_GLB_PATH)
	if rung_mesh == null:
		var fallback_rung: BoxMesh = BoxMesh.new()
		fallback_rung.size = Vector3(BASE_RUNG_WIDTH, 0.032, 0.032)
		rung_mesh = fallback_rung

	if bracket_mesh == null:
		bracket_mesh = _extract_glb_mesh(DEFAULT_BRACKET_GLB_PATH)
	if bracket_mesh == null:
		var fallback_bracket: BoxMesh = BoxMesh.new()
		fallback_bracket.size = Vector3(0.045, 0.045, 0.18)
		bracket_mesh = fallback_bracket

	if ladder_material == null:
		var fallback_mat: StandardMaterial3D = StandardMaterial3D.new()
		fallback_mat.albedo_color = Color(0.28, 0.30, 0.32, 1.0)
		fallback_mat.metallic = 0.75
		fallback_mat.roughness = 0.45
		ladder_material = fallback_mat


## Extracts the first [Mesh] inside a glTF scene if present at [param glb_path].
func _extract_glb_mesh(glb_path: String) -> Mesh:
	if not ResourceLoader.exists(glb_path):
		return null
	var packed: Resource = ResourceLoader.load(glb_path)
	if not (packed is PackedScene):
		return null
	var inst: Node = (packed as PackedScene).instantiate()
	if not is_instance_valid(inst):
		return null
	var found: Mesh = null
	var mesh_node: Node = inst if inst is MeshInstance3D else inst.find_child("*", true, false)
	if mesh_node is MeshInstance3D:
		found = (mesh_node as MeshInstance3D).mesh
	else:
		for child: Node in inst.find_children("*", "MeshInstance3D", true, false):
			if child is MeshInstance3D:
				found = (child as MeshInstance3D).mesh
				break
	inst.free()
	return found


## Rebuilds all [MultiMeshInstance3D] transforms and physical collider dimensions.
func _rebuild_ladder() -> void:
	_rebuild_queued = false
	if not is_inside_tree():
		return

	_ensure_multimesh_nodes()
	_resolve_default_meshes()
	_sync_ladder_size()

	var half_w: float = ladder_width * 0.5
	var rung_scale_x: float = ladder_width / BASE_RUNG_WIDTH

	# 1. Rails (2 vertical bars scaled along Y to exact ladder_height)
	var rails_mm: MultiMesh = _rails_mm.multimesh
	rails_mm.mesh = rail_mesh
	rails_mm.instance_count = 2
	var rail_basis: Basis = Basis.from_scale(Vector3(1.0, ladder_height, 1.0))
	rails_mm.set_instance_transform(
		0, Transform3D(rail_basis, Vector3(-half_w, 0.0, wall_standoff))
	)
	rails_mm.set_instance_transform(1, Transform3D(rail_basis, Vector3(half_w, 0.0, wall_standoff)))
	if ladder_material != null and _rails_mm.material_override == null:
		_rails_mm.material_override = ladder_material

	# 2. Rungs
	var usable_h: float = maxf(0.2, ladder_height - 0.3)
	var rung_count: int = maxi(1, floori(usable_h / rung_spacing) + 1)
	var start_y: float = -usable_h * 0.5
	var step_y: float = usable_h / float(maxi(1, rung_count - 1)) if rung_count > 1 else 0.0

	var rungs_mm: MultiMesh = _rungs_mm.multimesh
	rungs_mm.mesh = rung_mesh
	rungs_mm.instance_count = rung_count
	var rung_basis: Basis = Basis.from_scale(Vector3(rung_scale_x, 1.0, 1.0))
	for i: int in range(rung_count):
		var ry: float = 0.0 if rung_count == 1 else (start_y + float(i) * step_y)
		rungs_mm.set_instance_transform(i, Transform3D(rung_basis, Vector3(0.0, ry, wall_standoff)))
	if ladder_material != null and _rungs_mm.material_override == null:
		_rungs_mm.material_override = ladder_material

	# 3. Wall standoff brackets (pairs at top, bottom, and intermediate intervals)
	var pair_count: int = maxi(2, ceili(usable_h / bracket_spacing) + 1)
	var b_start_y: float = -(ladder_height * 0.5) + 0.25
	var b_span: float = maxf(0.1, ladder_height - 0.5)
	var brackets_mm: MultiMesh = _brackets_mm.multimesh
	brackets_mm.mesh = bracket_mesh
	brackets_mm.instance_count = pair_count * 2
	var bracket_z: float = wall_standoff * 0.5
	for j: int in range(pair_count):
		var frac: float = float(j) / float(maxi(1, pair_count - 1))
		var by: float = b_start_y + frac * b_span
		brackets_mm.set_instance_transform(
			j * 2, Transform3D(Basis.IDENTITY, Vector3(-half_w, by, bracket_z))
		)
		brackets_mm.set_instance_transform(
			j * 2 + 1, Transform3D(Basis.IDENTITY, Vector3(half_w, by, bracket_z))
		)
	if ladder_material != null and _brackets_mm.material_override == null:
		_brackets_mm.material_override = ladder_material

	# 4. Physical backing collider matching ladder geometry
	if is_instance_valid(_rail_collider):
		var col: CollisionShape3D = (
			_rail_collider.get_node_or_null("CollisionShape3D") as CollisionShape3D
		)
		if is_instance_valid(col) and col.shape is BoxShape3D:
			(col.shape as BoxShape3D).size = Vector3(ladder_width + 0.08, ladder_height, 0.08)
			col.position = Vector3(0.0, 0.0, wall_standoff)
