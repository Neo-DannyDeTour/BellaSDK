## Fast hierarchical traversal and spatial query utilities in [NodeQuery].
class_name NodeQuery
extends Object

## Cached reusable ray query parameters instance to avoid heap allocations.
static var _cached_ray_query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()


## Traverses up the scene tree to find an ancestor node matching [param target_type].
static func find_ancestor_of_type(node: Node, target_type: Variant) -> Node:
	if not is_instance_valid(node):
		return null
	var current: Node = node.get_parent()
	while is_instance_valid(current):
		if is_instance_of(current, target_type):
			return current
		current = current.get_parent()
	return null


## Traverses up the scene tree to find an ancestor belonging to [param group_name].
static func find_ancestor_in_group(node: Node, group_name: StringName) -> Node:
	if not is_instance_valid(node):
		return null
	var current: Node = node.get_parent()
	while is_instance_valid(current):
		if current.is_in_group(group_name):
			return current
		current = current.get_parent()
	return null


## Traverses up the scene tree to find an ancestor implementing [param method_name].
static func find_ancestor_with_method(node: Node, method_name: StringName) -> Node:
	if not is_instance_valid(node):
		return null
	var current: Node = node.get_parent()
	while is_instance_valid(current):
		if current.has_method(method_name):
			return current
		current = current.get_parent()
	return null


## Traverses up the scene tree to find an ancestor defining [param meta_name].
static func find_ancestor_with_meta(node: Node, meta_name: StringName) -> Node:
	if not is_instance_valid(node):
		return null
	var current: Node = node.get_parent()
	while is_instance_valid(current):
		if current.has_meta(meta_name):
			return current
		current = current.get_parent()
	return null


## Finds the first immediate child matching [param target_type].
static func find_first_child_of_type(node: Node, target_type: Variant) -> Node:
	if not is_instance_valid(node):
		return null
	for child: Node in node.get_children():
		if is_instance_of(child, target_type):
			return child
	return null


## Recursively finds the first descendant matching [param target_type].
static func find_descendant_of_type(node: Node, target_type: Variant) -> Node:
	if not is_instance_valid(node):
		return null
	for child: Node in node.get_children():
		if is_instance_of(child, target_type):
			return child
		var found: Node = find_descendant_of_type(child, target_type)
		if is_instance_valid(found):
			return found
	return null


## Collects all immediate children matching [param target_type].
static func find_children_of_type(node: Node, target_type: Variant) -> Array[Node]:
	var result: Array[Node] = []
	if not is_instance_valid(node):
		return result
	for child: Node in node.get_children():
		if is_instance_of(child, target_type):
			result.append(child)
	return result


## Collects all immediate children belonging to [param group_name].
static func find_children_in_group(node: Node, group_name: StringName) -> Array[Node]:
	var result: Array[Node] = []
	if not is_instance_valid(node):
		return result
	for child: Node in node.get_children():
		if child.is_in_group(group_name):
			result.append(child)
	return result


## Safely retrieves the first node in [param group_name] or null if missing.
static func get_single_node_in_group(tree: SceneTree, group_name: StringName) -> Node:
	if not is_instance_valid(tree):
		return null
	var nodes: Array[Node] = tree.get_nodes_in_group(group_name)
	if nodes.is_empty():
		return null
	return nodes[0]


## Resolves a [HealthComponent] on [param target] using canonical lookup order.
## Checks self, [code]health_component[/code] property, [code]Components/HealthComponent[/code],
## immediate children, and children inside a [code]Components[/code] folder, with optional
## recursive descendant and ancestor fallbacks.
static func find_health_component(
	target: Variant, include_descendants: bool = false, include_ancestors: bool = false
) -> HealthComponent:
	if not is_instance_valid(target) or not (target is Node):
		return null

	var target_node: Node = target as Node
	if target_node is HealthComponent:
		return target_node as HealthComponent

	if &"health_component" in target_node:
		var prop_val: Variant = target_node.get(&"health_component")
		if is_instance_valid(prop_val) and prop_val is HealthComponent:
			return prop_val as HealthComponent

	var direct_path: Node = target_node.get_node_or_null("Components/HealthComponent")
	if direct_path is HealthComponent:
		return direct_path as HealthComponent

	var direct_child: Node = find_first_child_of_type(target_node, HealthComponent)
	if direct_child is HealthComponent:
		return direct_child as HealthComponent

	var comp_folder: Node = target_node.get_node_or_null("Components")
	if is_instance_valid(comp_folder):
		var folder_child: Node = find_first_child_of_type(comp_folder, HealthComponent)
		if folder_child is HealthComponent:
			return folder_child as HealthComponent

	if include_descendants:
		var descendant: Node = find_descendant_of_type(target_node, HealthComponent)
		if descendant is HealthComponent:
			return descendant as HealthComponent

	if include_ancestors:
		var ancestor: Node = find_ancestor_of_type(target_node, HealthComponent)
		if ancestor is HealthComponent:
			return ancestor as HealthComponent

	return null


## Resolves an interactable root entity by inspecting parent chain groups and methods.
static func resolve_interactable_root(collider: Node3D) -> Node3D:
	if not is_instance_valid(collider):
		return null
	if collider.has_method(&"interact") or collider.is_in_group(&"interactable"):
		return collider
	var current: Node = collider.get_parent()
	while is_instance_valid(current):
		if current.has_method(&"interact") or current.is_in_group(&"interactable"):
			return current as Node3D
		current = current.get_parent()
	return collider


## Executes a direct 3D raycast query returning the collision result dictionary.
static func cast_ray(
	space_state: PhysicsDirectSpaceState3D,
	from: Vector3,
	to: Vector3,
	collision_mask: int = CollisionLayers.MASK_ENVIRONMENT,
	exclude: Array[RID] = []
) -> Dictionary:
	if not is_instance_valid(space_state):
		return {}
	_cached_ray_query.from = from
	_cached_ray_query.to = to
	_cached_ray_query.collision_mask = collision_mask
	_cached_ray_query.exclude = exclude
	_cached_ray_query.collide_with_areas = false
	_cached_ray_query.collide_with_bodies = true
	return space_state.intersect_ray(_cached_ray_query)
