extends GutTest

## A GUT test script for the [NodeQuery] class validating hierarchical traversal logic.
var test_name: String = "Test NodeQuery"

## The root Node3D of the test hierarchy.
var _root_node: Node3D = null
## The child Node3D in the test hierarchy.
var _child_node: Node3D = null
## The grandchild RigidBody3D in the test hierarchy.
var _grandchild_node: RigidBody3D = null


func before_each() -> void:
	print("Setting up NodeQuery test hierarchy...")
	_root_node = Node3D.new()
	_root_node.add_to_group(&"root_group")

	_child_node = Node3D.new()
	_child_node.add_to_group(&"child_group")

	_grandchild_node = RigidBody3D.new()

	_root_node.add_child(_child_node)
	_child_node.add_child(_grandchild_node)

	add_child_autoqfree(_root_node)


func test_find_ancestor_of_type() -> void:
	print("Testing NodeQuery.find_ancestor_of_type()...")
	var res: Node = NodeQuery.find_ancestor_of_type(_grandchild_node, Node3D)
	assert_eq(res, _child_node, "Should find the immediate parent which is a Node3D")

	var res_null: Node = NodeQuery.find_ancestor_of_type(_grandchild_node, Camera3D)
	assert_null(res_null, "Should return null for a non-existent ancestor type")


func test_find_ancestor_in_group() -> void:
	print("Testing NodeQuery.find_ancestor_in_group()...")
	var res: Node = NodeQuery.find_ancestor_in_group(_grandchild_node, &"root_group")
	assert_eq(res, _root_node, "Should find the ancestor in the root group")

	var res_null: Node = NodeQuery.find_ancestor_in_group(_grandchild_node, &"missing_group")
	assert_null(res_null, "Should return null for a non-existent group")


class _HealthPropertyHolder:
	extends Node
	var health_component: HealthComponent = null


func test_find_health_component_null_and_freed() -> void:
	assert_null(NodeQuery.find_health_component(null), "Should return null when target is null")

	var freed_node: Node = Node.new()
	freed_node.free()
	assert_null(
		NodeQuery.find_health_component(freed_node),
		"Should return null when target is already freed"
	)


func test_find_health_component_direct_instance() -> void:
	var hc: HealthComponent = HealthComponent.new()
	add_child_autoqfree(hc)
	assert_eq(
		NodeQuery.find_health_component(hc),
		hc,
		"Should return target itself when target is a HealthComponent"
	)


func test_find_health_component_property_lookup() -> void:
	var holder: _HealthPropertyHolder = _HealthPropertyHolder.new()
	var prop_hc: HealthComponent = HealthComponent.new()
	var child_hc: HealthComponent = HealthComponent.new()
	holder.health_component = prop_hc
	holder.add_child(child_hc)
	add_child_autoqfree(holder)
	add_child_autoqfree(prop_hc)

	assert_eq(
		NodeQuery.find_health_component(holder),
		prop_hc,
		"Should prefer valid health_component property over child HealthComponent"
	)

	var freed_hc: HealthComponent = HealthComponent.new()
	holder.health_component = freed_hc
	freed_hc.free()
	assert_eq(
		NodeQuery.find_health_component(holder),
		child_hc,
		"Should fall through to child lookup when health_component property is freed"
	)


func test_find_health_component_components_path() -> void:
	var actor: Node3D = Node3D.new()
	var components: Node = Node.new()
	components.name = "Components"
	var path_hc: HealthComponent = HealthComponent.new()
	path_hc.name = "HealthComponent"
	var direct_child_hc: HealthComponent = HealthComponent.new()
	direct_child_hc.name = "DirectHealth"
	components.add_child(path_hc)
	actor.add_child(components)
	actor.add_child(direct_child_hc)
	add_child_autoqfree(actor)

	assert_eq(
		NodeQuery.find_health_component(actor),
		path_hc,
		"Should resolve Components/HealthComponent before scanning immediate children"
	)


func test_find_health_component_direct_child() -> void:
	var actor: Node3D = Node3D.new()
	var direct_hc: HealthComponent = HealthComponent.new()
	direct_hc.name = "CustomDirectHealth"
	actor.add_child(direct_hc)
	add_child_autoqfree(actor)

	assert_eq(
		NodeQuery.find_health_component(actor),
		direct_hc,
		"Should find an immediate HealthComponent child regardless of node name"
	)


func test_find_health_component_components_folder_child() -> void:
	var actor: Node3D = Node3D.new()
	var components: Node = Node.new()
	components.name = "Components"
	var folder_hc: HealthComponent = HealthComponent.new()
	folder_hc.name = "CustomFolderHealth"
	components.add_child(folder_hc)
	actor.add_child(components)
	add_child_autoqfree(actor)

	assert_eq(
		NodeQuery.find_health_component(actor),
		folder_hc,
		"Should find a HealthComponent child inside a Components folder"
	)


func test_find_health_component_include_descendants() -> void:
	var actor: Node3D = Node3D.new()
	var rig: Node3D = Node3D.new()
	rig.name = "Rig"
	var sub_group: Node3D = Node3D.new()
	sub_group.name = "SubGroup"
	var deep_hc: HealthComponent = HealthComponent.new()
	sub_group.add_child(deep_hc)
	rig.add_child(sub_group)
	actor.add_child(rig)
	add_child_autoqfree(actor)

	assert_null(
		NodeQuery.find_health_component(actor),
		"Should not traverse arbitrary descendants when include_descendants is false"
	)
	assert_eq(
		NodeQuery.find_health_component(actor, true),
		deep_hc,
		"Should find deeply nested HealthComponent when include_descendants is true"
	)


func test_find_health_component_include_ancestors() -> void:
	var ancestor_hc: HealthComponent = HealthComponent.new()
	var child_collider: Node3D = Node3D.new()
	ancestor_hc.add_child(child_collider)
	add_child_autoqfree(ancestor_hc)

	assert_null(
		NodeQuery.find_health_component(child_collider),
		"Should not traverse ancestors when include_ancestors is false"
	)
	assert_eq(
		NodeQuery.find_health_component(child_collider, false, true),
		ancestor_hc,
		"Should find ancestor HealthComponent when include_ancestors is true"
	)
