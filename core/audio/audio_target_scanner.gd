## Shared target collection, filtering, and root resolution utilities for audio accessibility scans.
class_name AudioTargetScanner
extends Object

## Canonical interactable node groups shared across audio accessibility scanners.
const INTERACTABLE_GROUPS: Array[StringName] = [&"interactables", &"interactable"]


## Collects visible, unheld, spatially deduplicated [Node3D] targets across [param query_groups].
static func collect_targets(
	tree: SceneTree,
	origin_node: Node3D,
	target_viewport: Viewport,
	query_groups: Array[StringName],
	spatial_threshold_sq: float,
	exclude_filter: Callable = Callable(),
	prefer_existing_candidate_over_collider: bool = false,
	cull_origin: Vector3 = Vector3.ZERO,
	max_radius_sq: float = -1.0,
	min_radius_sq: float = 0.0,
	frustum_camera: Camera3D = null
) -> Array[Node3D]:
	var candidate_nodes: Array[Node3D] = []
	if not is_instance_valid(tree):
		return candidate_nodes

	var has_exclude_filter: bool = exclude_filter.is_valid()
	var unique_targets: Dictionary[int, Node3D] = {}

	for group_name: StringName in query_groups:
		for item: Node in tree.get_nodes_in_group(group_name):
			if not is_instance_valid(item):
				continue

			if item.get_viewport() != target_viewport:
				continue

			if has_exclude_filter and bool(exclude_filter.call(item)):
				continue

			var node_3d: Node3D = null
			if item is Node3D:
				node_3d = item
			elif item.get_parent() is Node3D:
				var parent_node: Node = item.get_parent()
				if parent_node is Node3D:
					node_3d = parent_node

			if not is_instance_valid(node_3d) or node_3d == origin_node:
				continue

			var root_target: Node3D = resolve_interactable_root(
				node_3d, tree, prefer_existing_candidate_over_collider
			)
			if is_instance_valid(root_target) and root_target != origin_node:
				var root_id: int = root_target.get_instance_id()
				if not unique_targets.has(root_id):
					unique_targets[root_id] = root_target

	var use_max_radius: bool = max_radius_sq >= 0.0
	var use_min_radius: bool = min_radius_sq > 0.0
	var use_radius_cull: bool = use_max_radius or use_min_radius
	var use_frustum_cull: bool = is_instance_valid(frustum_camera)
	var use_spatial_dedup: bool = spatial_threshold_sq > 0.0
	var cell_size: float = sqrt(spatial_threshold_sq) if use_spatial_dedup else 1.0
	var spatial_hash: Dictionary[Vector3i, Array] = {}
	var surviving_targets: Dictionary[int, Node3D] = {}

	for root_id: int in unique_targets:
		var node: Node3D = unique_targets[root_id]

		if not node.is_inside_tree() or not node.is_visible_in_tree():
			continue

		var target_pos: Vector3 = node.global_position
		if use_radius_cull:
			var dist_sq: float = cull_origin.distance_squared_to(target_pos)
			if use_max_radius and dist_sq > max_radius_sq:
				continue
			if use_min_radius and dist_sq < min_radius_sq:
				continue

		if use_frustum_cull and not frustum_camera.is_position_in_frustum(target_pos):
			continue

		if "is_held" in node and node.get("is_held") == true:
			continue
		if "holder" in node and is_instance_valid(node.get("holder")):
			continue

		surviving_targets[root_id] = node

	for root_id: int in surviving_targets:
		var node: Node3D = surviving_targets[root_id]

		if _has_ancestor_in_targets(node, surviving_targets):
			continue

		if use_spatial_dedup:
			var target_pos: Vector3 = node.global_position
			if _is_spatial_duplicate(target_pos, spatial_hash, cell_size, spatial_threshold_sq):
				continue
			_insert_spatial_position(target_pos, spatial_hash, cell_size)

		candidate_nodes.append(node)

	return candidate_nodes


## Checks whether any ancestor of [param node] exists in [param target_map].
static func _has_ancestor_in_targets(node: Node, target_map: Dictionary[int, Node3D]) -> bool:
	var parent: Node = node.get_parent()
	while is_instance_valid(parent):
		if target_map.has(parent.get_instance_id()):
			return true
		parent = parent.get_parent()
	return false


## Maps a 3D world position to its integer spatial hash grid cell.
static func _get_spatial_cell(pos: Vector3, cell_size: float) -> Vector3i:
	return Vector3i(
		int(floorf(pos.x / cell_size)),
		int(floorf(pos.y / cell_size)),
		int(floorf(pos.z / cell_size))
	)


## Checks the 27 neighboring spatial hash cells for an exact squared-distance duplicate.
static func _is_spatial_duplicate(
	pos: Vector3, spatial_hash: Dictionary[Vector3i, Array], cell_size: float, threshold_sq: float
) -> bool:
	var base_cell: Vector3i = _get_spatial_cell(pos, cell_size)
	for dx: int in range(-1, 2):
		for dy: int in range(-1, 2):
			for dz: int in range(-1, 2):
				var neighbor_cell: Vector3i = Vector3i(
					base_cell.x + dx, base_cell.y + dy, base_cell.z + dz
				)
				if not spatial_hash.has(neighbor_cell):
					continue
				var bucket: Array = spatial_hash[neighbor_cell]
				for seen_item: Variant in bucket:
					if seen_item is Vector3:
						var seen_pos: Vector3 = seen_item
						if seen_pos.distance_squared_to(pos) < threshold_sq:
							return true
	return false


## Inserts a 3D world position into its corresponding spatial hash bucket.
static func _insert_spatial_position(
	pos: Vector3, spatial_hash: Dictionary[Vector3i, Array], cell_size: float
) -> void:
	var cell: Vector3i = _get_spatial_cell(pos, cell_size)
	if spatial_hash.has(cell):
		var bucket: Array = spatial_hash[cell]
		bucket.append(pos)
	else:
		spatial_hash[cell] = [pos]


## Ascends node hierarchy to find canonical root [Node3D] using [NodeQuery] and audio fallbacks.
static func resolve_interactable_root(
	node: Node3D, tree: SceneTree = null, prefer_existing_candidate_over_collider: bool = false
) -> Node3D:
	if not is_instance_valid(node):
		return null

	var canonical: Node3D = NodeQuery.resolve_interactable_root(node)
	if is_instance_valid(canonical) and canonical != node:
		return canonical

	var candidate: Node3D = node
	var current: Node = node
	var active_tree: SceneTree = tree
	if not is_instance_valid(active_tree) and node.is_inside_tree():
		active_tree = node.get_tree()
	var scene_root: Node = active_tree.root if is_instance_valid(active_tree) else null
	var curr_scene: Node = active_tree.current_scene if is_instance_valid(active_tree) else null

	while is_instance_valid(current) and current != scene_root:
		if current == curr_scene:
			break

		if current is Node3D:
			var curr_3d: Node3D = current
			if (
				curr_3d.has_method(&"_get_clean_mesh_name")
				or curr_3d.has_method(&"pickup")
				or curr_3d.is_in_group(&"pickable")
			):
				return curr_3d
			if curr_3d.has_node("InteractComponent") or curr_3d.has_node("TTSInteractComponent"):
				candidate = curr_3d
			elif (
				curr_3d is CollisionObject3D
				and (not prefer_existing_candidate_over_collider or candidate == node)
			):
				candidate = curr_3d

		current = current.get_parent()

	return candidate
