## Batches repeated static [MeshInstance3D] nodes under target branches into [MultiMeshInstance3D]
## instances at runtime while preserving all existing physics colliders and editor hierarchy.
class_name StaticMeshBatcher
extends Node3D

## Minimum identical mesh count required before replacing source nodes with a [MultiMeshInstance3D].
@export_range(2, 64, 1) var min_batch_size: int = 2

## Scene node paths whose static [MeshInstance3D] descendants should be batched in [_ready].
@export var target_branches: Array[NodePath] = []

## Runtime [MultiMeshInstance3D] nodes created during batching.
var _generated_batches: Array[MultiMeshInstance3D] = []


## Disables per-frame loops and batches all eligible static meshes under [member target_branches].
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	if Engine.is_editor_hint():
		return
	call_deferred(&"_build_batches")


## Collects eligible [MeshInstance3D] nodes and spawns grouped [MultiMeshInstance3D] renderers.
func _build_batches() -> void:
	if not is_inside_tree():
		return

	var groups: Dictionary[String, Array] = {}
	var group_meta: Dictionary[String, Dictionary] = {}

	for branch_path: NodePath in target_branches:
		var branch: Node = get_node_or_null(branch_path)
		if is_instance_valid(branch):
			_collect_meshes(branch, groups, group_meta)

	var inv_self: Transform3D = global_transform.affine_inverse()
	var batched_meshes: int = 0
	var batch_count: int = 0

	for key: String in groups.keys():
		var nodes: Array = groups[key]
		if nodes.size() < min_batch_size:
			continue

		var meta: Dictionary = group_meta[key]
		var mesh_res: Mesh = meta.get("mesh") as Mesh
		if not is_instance_valid(mesh_res):
			continue

		var mm: MultiMesh = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh_res
		mm.instance_count = nodes.size()

		for idx: int in range(nodes.size()):
			var src: MeshInstance3D = nodes[idx] as MeshInstance3D
			if not is_instance_valid(src):
				continue
			mm.set_instance_transform(idx, inv_self * src.global_transform)
			src.visible = false

		var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
		mmi.name = "Batch_%d" % batch_count
		mmi.multimesh = mm

		var mat_override: Material = meta.get("material_override") as Material
		if is_instance_valid(mat_override):
			mmi.material_override = mat_override

		var raw_shadow: Variant = meta.get(
			"cast_shadow", GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		)
		var shadow_mode: int = (
			raw_shadow if raw_shadow is int else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		)
		mmi.cast_shadow = shadow_mode as GeometryInstance3D.ShadowCastingSetting

		var raw_layers: Variant = meta.get("layers", 1)
		var layer_mask: int = raw_layers if raw_layers is int else 1
		mmi.layers = layer_mask

		var raw_gi: Variant = meta.get("gi_mode", GeometryInstance3D.GI_MODE_STATIC)
		var gi_val: int = raw_gi if raw_gi is int else GeometryInstance3D.GI_MODE_STATIC
		mmi.gi_mode = gi_val as GeometryInstance3D.GIMode

		add_child(mmi)
		_generated_batches.append(mmi)
		batched_meshes += nodes.size()
		batch_count += 1

	if batch_count > 0:
		print(
			"StaticMeshBatcher: Batched ",
			batched_meshes,
			" meshes into ",
			batch_count,
			" MultiMeshInstance3D draw calls."
		)


## Recursively gathers visible, non-skinned static [MeshInstance3D] nodes under [param root_node].
func _collect_meshes(
	root_node: Node,
	groups: Dictionary[String, Array],
	group_meta: Dictionary[String, Dictionary],
) -> void:
	if root_node is RigidBody3D or root_node is CharacterBody3D or root_node is AnimatableBody3D:
		return

	if root_node is MeshInstance3D:
		var mi: MeshInstance3D = root_node as MeshInstance3D
		if _is_batchable(mi):
			var key: String = _make_group_key(mi)
			if not groups.has(key):
				var bucket: Array = []
				groups[key] = bucket
				group_meta[key] = {
					"mesh": mi.mesh,
					"material_override": mi.material_override,
					"cast_shadow": int(mi.cast_shadow),
					"layers": mi.layers,
					"gi_mode": int(mi.gi_mode),
				}
			groups[key].append(mi)

	for child: Node in root_node.get_children():
		_collect_meshes(child, groups, group_meta)


## Returns true when [param mi] is a visible, non-skinned static mesh without per-surface overrides.
func _is_batchable(mi: MeshInstance3D) -> bool:
	if not mi.visible or not is_instance_valid(mi.mesh):
		return false
	if is_instance_valid(mi.skin) or not mi.skeleton.is_empty():
		return false
	var surf_count: int = mi.get_surface_override_material_count()
	for idx: int in range(surf_count):
		if is_instance_valid(mi.get_surface_override_material(idx)):
			return false
	return true


## Builds a deterministic grouping key for [param mi] based on mesh, material, shadow, and layers.
func _make_group_key(mi: MeshInstance3D) -> String:
	var mesh_id: int = mi.mesh.get_instance_id()
	var mat_id: int = (
		mi.material_override.get_instance_id() if is_instance_valid(mi.material_override) else 0
	)
	return "%d_%d_%d_%d_%d" % [mesh_id, mat_id, int(mi.cast_shadow), mi.layers, int(mi.gi_mode)]
