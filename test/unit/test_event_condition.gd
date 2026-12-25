## Unit tests for [EventCondition] covering layer, node, and property gate evaluations.
class_name TestEventCondition
extends GutTest


## Mock target node exposing typed properties for PROPERTY_COMPARE evaluation.
class MockPropertyNode:
	extends Node3D

	## Boolean flag property for EQUAL / NOT_EQUAL tests.
	var is_powered: bool = false

	## Numeric counter property for GREATER / LESS tests.
	var charge_level: float = 0.0

	## String label property for string comparison tests.
	var state_label: String = "Idle"


## Trigger volume under test.
var _trigger: Area3D = null


## Builds an isolated Area3D trigger volume before each test.
func before_each() -> void:
	_trigger = Area3D.new()
	_trigger.name = "ConditionTrigger"
	_trigger.collision_layer = 0
	_trigger.collision_mask = 0xFFFFFFFF

	var col: CollisionShape3D = CollisionShape3D.new()
	col.name = "CollisionShape3D"
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(4.0, 4.0, 4.0)
	col.shape = box
	_trigger.add_child(col)

	add_child_autoqfree(_trigger)


## Clears references after each test.
func after_each() -> void:
	_trigger = null


## Creates a physics body with a box collider positioned at [param pos] on [param layer_mask].
func _spawn_body(body_name: String, layer_mask: int, pos: Vector3) -> CharacterBody3D:
	var body: CharacterBody3D = CharacterBody3D.new()
	body.name = body_name
	body.collision_layer = layer_mask
	body.collision_mask = 0
	body.position = pos

	var col: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(1.0, 1.0, 1.0)
	col.shape = box
	body.add_child(col)
	return body


## Verifies evaluate() returns false when given an invalid/null trigger.
func test_null_trigger_returns_false() -> void:
	var cond: EventCondition = EventCondition.new()
	cond.cond_type = EventCondition.CondType.VOLUME_HAS_LAYER
	assert_false(cond.evaluate(null, null), "Null trigger must evaluate to false.")


## Verifies VOLUME_HAS_LAYER detects overlapping bodies matching required_layer_mask.
func test_volume_has_layer_evaluation() -> void:
	var cond: EventCondition = EventCondition.new()
	cond.cond_type = EventCondition.CondType.VOLUME_HAS_LAYER
	cond.required_layer_mask = 4  # Layer 3

	var wrong_layer_body: CharacterBody3D = _spawn_body("WrongLayerBody", 2, Vector3.ZERO)
	add_child_autoqfree(wrong_layer_body)
	await wait_physics_frames(4)

	assert_false(
		cond.evaluate(_trigger, null),
		"VOLUME_HAS_LAYER must return false when overlapping body is on another layer."
	)

	var matching_body: CharacterBody3D = _spawn_body("MatchingLayerBody", 4, Vector3.ZERO)
	add_child_autoqfree(matching_body)
	await wait_physics_frames(4)

	assert_true(
		cond.evaluate(_trigger, null),
		"VOLUME_HAS_LAYER must return true when an overlapping body matches required_layer_mask."
	)


## Verifies VOLUME_HAS_NODE checks whether the specific target_path node overlaps the volume.
func test_volume_has_node_evaluation() -> void:
	var cond: EventCondition = EventCondition.new()
	cond.cond_type = EventCondition.CondType.VOLUME_HAS_NODE
	cond.target_path = NodePath("TrackedCrate")

	assert_false(
		cond.evaluate(_trigger, null),
		"VOLUME_HAS_NODE must return false when target_path does not resolve."
	)

	var crate: CharacterBody3D = _spawn_body("TrackedCrate", 4, Vector3(25.0, 0.0, 0.0))
	_trigger.add_child(crate)
	await wait_physics_frames(4)

	assert_false(
		cond.evaluate(_trigger, null),
		"VOLUME_HAS_NODE must return false when target node is outside trigger bounds."
	)

	crate.position = Vector3.ZERO
	await wait_physics_frames(4)

	assert_true(
		cond.evaluate(_trigger, null),
		"VOLUME_HAS_NODE must return true when target node overlaps the trigger volume."
	)


## Verifies PROPERTY_COMPARE across all four CompareOp modes on target_path and activator.
func test_property_compare_all_operators() -> void:
	var target: MockPropertyNode = MockPropertyNode.new()
	target.name = "PropTarget"
	target.is_powered = true
	target.charge_level = 5.0
	target.state_label = "Active"
	_trigger.add_child(target)

	var cond: EventCondition = EventCondition.new()
	cond.cond_type = EventCondition.CondType.PROPERTY_COMPARE
	cond.target_is_activator = false
	cond.target_path = NodePath("PropTarget")

	# EQUAL
	cond.property_name = &"is_powered"
	cond.compare_op = EventCondition.CompareOp.EQUAL
	cond.compare_value = "true"
	assert_true(cond.evaluate(_trigger, null), "EQUAL must match boolean true.")
	cond.compare_value = "false"
	assert_false(cond.evaluate(_trigger, null), "EQUAL must fail on mismatched boolean.")

	# Case-insensitive string EQUAL
	cond.property_name = &"state_label"
	cond.compare_value = "  active  "
	assert_true(cond.evaluate(_trigger, null), "EQUAL must compare strings case-insensitively.")

	# NOT_EQUAL
	cond.compare_op = EventCondition.CompareOp.NOT_EQUAL
	cond.compare_value = "idle"
	assert_true(cond.evaluate(_trigger, null), "NOT_EQUAL must pass when values differ.")
	cond.compare_value = "active"
	assert_false(cond.evaluate(_trigger, null), "NOT_EQUAL must fail when values match.")

	# GREATER
	cond.property_name = &"charge_level"
	cond.compare_op = EventCondition.CompareOp.GREATER
	cond.compare_value = "4.5"
	assert_true(cond.evaluate(_trigger, null), "GREATER must pass when 5.0 > 4.5.")
	cond.compare_value = "5.0"
	assert_false(cond.evaluate(_trigger, null), "GREATER must fail when values are equal.")
	cond.compare_value = "7.0"
	assert_false(cond.evaluate(_trigger, null), "GREATER must fail when 5.0 < 7.0.")

	# LESS
	cond.compare_op = EventCondition.CompareOp.LESS
	cond.compare_value = "6.0"
	assert_true(cond.evaluate(_trigger, null), "LESS must pass when 5.0 < 6.0.")
	cond.compare_value = "5.0"
	assert_false(cond.evaluate(_trigger, null), "LESS must fail when values are equal.")
	cond.compare_value = "2.0"
	assert_false(cond.evaluate(_trigger, null), "LESS must fail when 5.0 > 2.0.")

	# target_is_activator = true
	var activator: MockPropertyNode = MockPropertyNode.new()
	activator.name = "ActivatorNode"
	activator.charge_level = 12.0
	add_child_autoqfree(activator)

	cond.target_is_activator = true
	cond.property_name = &"charge_level"
	cond.compare_op = EventCondition.CompareOp.GREATER
	cond.compare_value = "10.0"
	assert_true(
		cond.evaluate(_trigger, activator),
		"PROPERTY_COMPARE with target_is_activator must inspect activator property."
	)
	assert_false(
		cond.evaluate(_trigger, null),
		"PROPERTY_COMPARE with target_is_activator and null activator must return false."
	)

	# Empty property_name
	cond.property_name = &""
	assert_false(
		cond.evaluate(_trigger, activator),
		"PROPERTY_COMPARE with empty property_name must return false."
	)
