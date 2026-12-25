## Shared target collection, filtering, and root resolution utilities for audio accessibility scans.
class_name AudioTargetScanner
extends Object


## Collects visible, unheld, spatially deduplicated [Node3D] targets across [param query_groups].
static func collect_targets(
	tree: SceneTree,
	origin_node: Node3D,
	target_viewport: Viewport,
	query_groups: Array[StringName],
	spatial_threshold_sq: float,
	exclude_filter: Callable = Callable(),
	prefer_existing_candidate_over_collider: bool = false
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

	var seen_positions: Array[Vector3] = []

	for root_id: int in unique_targets:
		var node: Node3D = unique_targets[root_id]

		if not node.is_inside_tree() or not node.is_visible_in_tree():
			continue
		if "is_held" in node and node.get("is_held") == true:
			continue
		if "holder" in node and is_instance_valid(node.get("holder")):
			continue

		var is_child_of_another: bool = false
		for other_id: int in unique_targets:
			if root_id != other_id:
				var other: Node3D = unique_targets[other_id]
				if is_instance_valid(other) and other.is_ancestor_of(node):
					is_child_of_another = true
					break

		if is_child_of_another:
			continue

		var is_spatial_duplicate: bool = false
		for seen_pos: Vector3 in seen_positions:
			if seen_pos.distance_squared_to(node.global_position) < spatial_threshold_sq:
				is_spatial_duplicate = true
				break

		if not is_spatial_duplicate:
			seen_positions.append(node.global_position)
			candidate_nodes.append(node)

	return candidate_nodes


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
