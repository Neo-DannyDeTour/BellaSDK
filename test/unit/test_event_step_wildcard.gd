## Unit tests for Hammer-style * and ? wildcard targeting in [EventStep].
class_name TestEventStepWildcard
extends GutTest


## Lightweight target node recording method invocations for wildcard [EventStep] tests.
class MockTargetNode:
	extends Node3D

	## Number of times [method ping] was invoked.
	var call_count: int = 0
	## Last string argument passed to [method ping].
	var last_arg: String = ""

	## Test method invoked by [EventStep].
	func ping(arg: String = "") -> void:
		call_count += 1
		last_arg = arg


## Parent container holding the trigger and sibling/nested targets.
var _root: Node3D = null
## Caller node acting as the [EventSequenceTrigger] origin.
var _caller: Node3D = null


## Builds an isolated node hierarchy before each test.
func before_each() -> void:
	_root = Node3D.new()
	_root.name = "WildcardRoot"
	add_child_autofree(_root)

	_caller = Node3D.new()
	_caller.name = "TriggerCaller"
	_root.add_child(_caller)


## Tears down references after each test.
func after_each() -> void:
	_root = null
	_caller = null


## Verifies exact path resolution without wildcards.
func test_resolve_targets_exact_path() -> void:
	var crate: MockTargetNode = MockTargetNode.new()
	crate.name = "BreakCrate1"
	_root.add_child(crate)

	var step: EventStep = EventStep.new()
	step.target_path = NodePath("../BreakCrate1")
	assert_false(step.has_wildcard_target(), "Exact path should not report wildcard.")

	var resolved: Array[Node] = step.resolve_targets(_caller, null)
	assert_eq(resolved.size(), 1, "Exact path should resolve 1 node.")
	assert_eq(resolved[0], crate, "Exact path should resolve BreakCrate1.")


## Verifies directory-prefixed wildcard matching (`../BreakCrate*`).
func test_resolve_targets_dir_wildcard_star() -> void:
	var c1: MockTargetNode = MockTargetNode.new()
	c1.name = "BreakCrate1"
	var c2: MockTargetNode = MockTargetNode.new()
	c2.name = "BreakCrate2"
	var other: MockTargetNode = MockTargetNode.new()
	other.name = "OtherProp"
	_root.add_child(c1)
	_root.add_child(c2)
	_root.add_child(other)

	var step: EventStep = EventStep.new()
	step.target_path = NodePath("../BreakCrate*")
	assert_true(step.has_wildcard_target(), "Star path should report wildcard.")

	var resolved: Array[Node] = step.resolve_targets(_caller, null)
	assert_eq(resolved.size(), 2, "Should match both BreakCrate1 and BreakCrate2.")
	assert_true(resolved.has(c1), "Should include BreakCrate1.")
	assert_true(resolved.has(c2), "Should include BreakCrate2.")
	assert_false(resolved.has(other), "Should ignore OtherProp.")


## Verifies bare pattern matching (`breakcrate*`) case-insensitively on siblings.
func test_resolve_targets_bare_case_insensitive() -> void:
	var c1: MockTargetNode = MockTargetNode.new()
	c1.name = "BreakCrateA"
	var c2: MockTargetNode = MockTargetNode.new()
	c2.name = "BREAKCRATEB"
	var ignored: MockTargetNode = MockTargetNode.new()
	ignored.name = "CrateBreak"
	_root.add_child(c1)
	_root.add_child(c2)
	_root.add_child(ignored)

	var step: EventStep = EventStep.new()
	step.target_path = NodePath("breakcrate*")

	var resolved: Array[Node] = step.resolve_targets(_caller, null)
	assert_eq(resolved.size(), 2, "Case-insensitive bare pattern should match 2 siblings.")
	assert_true(resolved.has(c1), "Should include BreakCrateA.")
	assert_true(resolved.has(c2), "Should include BREAKCRATEB.")
	assert_false(resolved.has(ignored), "Should ignore non-matching CrateBreak.")


## Verifies single-character `?` wildcard matching.
func test_resolve_targets_question_wildcard() -> void:
	var c1: MockTargetNode = MockTargetNode.new()
	c1.name = "BreakCrate1"
	var c2: MockTargetNode = MockTargetNode.new()
	c2.name = "BreakCrate2"
	var c10: MockTargetNode = MockTargetNode.new()
	c10.name = "BreakCrate10"
	_root.add_child(c1)
	_root.add_child(c2)
	_root.add_child(c10)

	var step: EventStep = EventStep.new()
	step.target_path = NodePath("../BreakCrate?")
	assert_true(step.has_wildcard_target(), "? path should report wildcard.")

	var resolved: Array[Node] = step.resolve_targets(_caller, null)
	assert_eq(resolved.size(), 2, "? should match single-digit suffixes only.")
	assert_true(resolved.has(c1), "Should include BreakCrate1.")
	assert_true(resolved.has(c2), "Should include BreakCrate2.")
	assert_false(resolved.has(c10), "Should not match 2-char suffix BreakCrate10.")


## Verifies execute() invokes method on 3 matched nodes while ignoring non-matching siblings.
func test_execute_calls_method_on_all_matched_targets() -> void:
	var matched: Array[MockTargetNode] = []
	for i: int in range(1, 4):
		var target: MockTargetNode = MockTargetNode.new()
		target.name = "BreakCrate" + str(i)
		_root.add_child(target)
		matched.append(target)

	var sibling_a: MockTargetNode = MockTargetNode.new()
	sibling_a.name = "DoorMain"
	var sibling_b: MockTargetNode = MockTargetNode.new()
	sibling_b.name = "Vent01"
	_root.add_child(sibling_a)
	_root.add_child(sibling_b)

	var step: EventStep = EventStep.new()
	step.step_type = EventStep.StepType.CALL_METHOD
	step.target_path = NodePath("../BreakCrate*")
	step.method_name = &"ping"
	step.parameter = "boom"

	step.execute(_caller, null)

	assert_false(step.has_fired, "Step must not mutate shared has_fired state after execution.")
	for target: MockTargetNode in matched:
		assert_eq(target.call_count, 1, target.name + " should be called once.")
		assert_eq(target.last_arg, "boom", target.name + " should receive parameter.")
	assert_eq(sibling_a.call_count, 0, "Non-matching DoorMain must not be called.")
	assert_eq(sibling_b.call_count, 0, "Non-matching Vent01 must not be called.")
