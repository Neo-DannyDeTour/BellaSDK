## Unit tests for [AudioTargetScanner] target collection, filtering, and root resolution.
class_name TestAudioTargetScanner
extends GutTest

const SONAR_SCRIPT: GDScript = preload("res://core/audio/sonar_manager.gd")
@warning_ignore("inferred_declaration")
const SPATIAL_DESCRIBER_SCRIPT := preload("res://core/audio/spatial_describer.gd")


## Helper node exposing held state properties for filtering tests.
class _HeldTargetNode:
	extends Node3D
	var is_held: bool = false
	var holder: Node = null


## Helper node exposing pickup method for fallback root resolution tests.
class _PickupRootNode:
	extends Node3D

	func pickup() -> void:
		pass


## Helper node exposing _get_clean_mesh_name for fallback root resolution tests.
class _CleanMeshRootNode:
	extends Node3D

	func _get_clean_mesh_name() -> String:
		return "custom_prop"


## Helper node exposing interact method for NodeQuery delegation tests.
class _InteractRootNode:
	extends Node3D

	func interact() -> void:
		pass


var _origin: Node3D = null


func before_each() -> void:
	_origin = Node3D.new()
	add_child_autofree(_origin)
	_origin.global_position = Vector3.ZERO


## Verifies multi-group collection, non-Node3D parent extraction, and origin exclusion.
func test_collect_targets_groups_parent_extraction_and_origin_exclusion() -> void:
	var g1: StringName = &"test_ats_group_a"
	var g2: StringName = &"test_ats_group_b"

	_origin.add_to_group(g1)

	var direct_target: Node3D = Node3D.new()
	direct_target.add_to_group(g1)
	add_child_autofree(direct_target)
	direct_target.global_position = Vector3(3.0, 0.0, 0.0)

	var parent_target: Node3D = Node3D.new()
	var child_marker: Node = Node.new()
	child_marker.add_to_group(g2)
	parent_target.add_child(child_marker)
	add_child_autofree(parent_target)
	parent_target.global_position = Vector3(6.0, 0.0, 0.0)

	var groups: Array[StringName] = [g1, g2]
	var results: Array[Node3D] = AudioTargetScanner.collect_targets(
		get_tree(), _origin, _origin.get_viewport(), groups, 1.0
	)

	assert_eq(results.size(), 2)
	assert_true(results.has(direct_target))
	assert_true(results.has(parent_target))
	assert_false(results.has(_origin))


## Verifies nodes belonging to a different viewport are excluded.
func test_collect_targets_filters_other_viewport() -> void:
	var group_name: StringName = &"test_ats_viewport"

	var main_target: Node3D = Node3D.new()
	main_target.add_to_group(group_name)
	add_child_autofree(main_target)
	main_target.global_position = Vector3(2.0, 0.0, 0.0)

	var sub_vp: SubViewport = SubViewport.new()
	var other_target: Node3D = Node3D.new()
	other_target.add_to_group(group_name)
	sub_vp.add_child(other_target)
	add_child_autofree(sub_vp)
	other_target.global_position = Vector3(5.0, 0.0, 0.0)

	var groups: Array[StringName] = [group_name]
	var results: Array[Node3D] = AudioTargetScanner.collect_targets(
		get_tree(), _origin, _origin.get_viewport(), groups, 1.0
	)

	assert_eq(results.size(), 1)
	assert_eq(results[0], main_target)


## Verifies exclude_filter callable excludes menu and diorama branches via SpatialDescriber.
func test_collect_targets_exclude_filter_menu_and_diorama() -> void:
	var group_name: StringName = &"test_ats_menu_filter"

	var describer: SPATIAL_DESCRIBER_SCRIPT = SPATIAL_DESCRIBER_SCRIPT.new()
	add_child_autofree(describer)

	var world_target: Node3D = Node3D.new()
	world_target.name = "WorldCrate"
	world_target.add_to_group(group_name)
	add_child_autofree(world_target)
	world_target.global_position = Vector3(4.0, 0.0, 0.0)

	var menu_root: Node3D = Node3D.new()
	menu_root.name = "SettingsDiorama"
	var diorama_target: Node3D = Node3D.new()
	diorama_target.name = "PreviewItem"
	diorama_target.add_to_group(group_name)
	menu_root.add_child(diorama_target)
	add_child_autofree(menu_root)
	diorama_target.global_position = Vector3(8.0, 0.0, 0.0)

	var exclude_fn: Callable = describer._is_menu_or_diorama_node
	var groups: Array[StringName] = [group_name]
	var results: Array[Node3D] = AudioTargetScanner.collect_targets(
		get_tree(), _origin, _origin.get_viewport(), groups, 0.25, exclude_fn, true
	)

	assert_eq(results.size(), 1)
	assert_eq(results[0], world_target)


## Verifies invisible, is_held, and valid holder targets are excluded.
func test_collect_targets_filters_visibility_and_held_items() -> void:
	var group_name: StringName = &"test_ats_vis_held"

	var valid_target: _HeldTargetNode = _HeldTargetNode.new()
	valid_target.add_to_group(group_name)
	add_child_autofree(valid_target)
	valid_target.global_position = Vector3(2.0, 0.0, 0.0)

	var hidden_target: _HeldTargetNode = _HeldTargetNode.new()
	hidden_target.visible = false
	hidden_target.add_to_group(group_name)
	add_child_autofree(hidden_target)
	hidden_target.global_position = Vector3(5.0, 0.0, 0.0)

	var held_flag_target: _HeldTargetNode = _HeldTargetNode.new()
	held_flag_target.is_held = true
	held_flag_target.add_to_group(group_name)
	add_child_autofree(held_flag_target)
	held_flag_target.global_position = Vector3(8.0, 0.0, 0.0)

	var holder_node: Node3D = Node3D.new()
	add_child_autofree(holder_node)

	var holder_target: _HeldTargetNode = _HeldTargetNode.new()
	holder_target.holder = holder_node
	holder_target.add_to_group(group_name)
	add_child_autofree(holder_target)
	holder_target.global_position = Vector3(11.0, 0.0, 0.0)

	var groups: Array[StringName] = [group_name]
	var results: Array[Node3D] = AudioTargetScanner.collect_targets(
		get_tree(), _origin, _origin.get_viewport(), groups, 1.0
	)

	assert_eq(results.size(), 1)
	assert_eq(results[0], valid_target)


## Verifies child targets are pruned when an ancestor target is also collected.
func test_collect_targets_prunes_descendants_of_collected_ancestors() -> void:
	var group_name: StringName = &"test_ats_ancestor"

	var ancestor_target: Node3D = Node3D.new()
	ancestor_target.add_to_group(group_name)
	var child_target: Node3D = Node3D.new()
	child_target.add_to_group(group_name)
	ancestor_target.add_child(child_target)
	add_child_autofree(ancestor_target)
	ancestor_target.global_position = Vector3(2.0, 0.0, 0.0)
	child_target.global_position = Vector3(6.0, 0.0, 0.0)

	var groups: Array[StringName] = [group_name]
	var results: Array[Node3D] = AudioTargetScanner.collect_targets(
		get_tree(), _origin, _origin.get_viewport(), groups, 1.0
	)

	assert_eq(results.size(), 1)
	assert_eq(results[0], ancestor_target)


## Verifies INTERACTABLE_GROUPS exposes both canonical plural and singular interactable groups.
func test_interactable_groups_constant() -> void:
	assert_true(
		AudioTargetScanner.INTERACTABLE_GROUPS.has(&"interactables"),
		"INTERACTABLE_GROUPS must include plural &'interactables'."
	)
	assert_true(
		AudioTargetScanner.INTERACTABLE_GROUPS.has(&"interactable"),
		"INTERACTABLE_GROUPS must include singular &'interactable'."
	)


## Verifies visible, in-range, unheld children survive when their ancestor is culled.
func test_collect_targets_preserves_children_of_culled_ancestors() -> void:
	var group_name: StringName = &"test_ats_culled_ancestor"

	var far_parent: Node3D = Node3D.new()
	far_parent.add_to_group(group_name)
	var child_of_far: Node3D = Node3D.new()
	child_of_far.add_to_group(group_name)
	far_parent.add_child(child_of_far)
	add_child_autofree(far_parent)
	far_parent.global_position = Vector3(25.0, 0.0, 0.0)
	child_of_far.global_position = Vector3(4.0, 0.0, 0.0)

	var too_close_parent: Node3D = Node3D.new()
	too_close_parent.add_to_group(group_name)
	var child_of_close: Node3D = Node3D.new()
	child_of_close.add_to_group(group_name)
	too_close_parent.add_child(child_of_close)
	add_child_autofree(too_close_parent)
	too_close_parent.global_position = Vector3(0.2, 0.0, 0.0)
	child_of_close.global_position = Vector3(6.0, 0.0, 0.0)

	var held_parent: _HeldTargetNode = _HeldTargetNode.new()
	held_parent.is_held = true
	held_parent.add_to_group(group_name)
	var child_of_held: Node3D = Node3D.new()
	child_of_held.add_to_group(group_name)
	held_parent.add_child(child_of_held)
	add_child_autofree(held_parent)
	held_parent.global_position = Vector3(7.0, 0.0, 0.0)
	child_of_held.global_position = Vector3(8.0, 0.0, 0.0)

	var holder_node: Node3D = Node3D.new()
	add_child_autofree(holder_node)

	var holder_parent: _HeldTargetNode = _HeldTargetNode.new()
	holder_parent.holder = holder_node
	holder_parent.add_to_group(group_name)
	var child_of_holder: Node3D = Node3D.new()
	child_of_holder.add_to_group(group_name)
	holder_parent.add_child(child_of_holder)
	add_child_autofree(holder_parent)
	holder_parent.global_position = Vector3(9.0, 0.0, 0.0)
	child_of_holder.global_position = Vector3(10.0, 0.0, 0.0)

	var groups: Array[StringName] = [group_name]
	var results: Array[Node3D] = AudioTargetScanner.collect_targets(
		get_tree(),
		_origin,
		_origin.get_viewport(),
		groups,
		0.25,
		Callable(),
		false,
		Vector3.ZERO,
		144.0,
		1.0
	)

	assert_eq(results.size(), 4, "All 4 valid children of culled ancestors must survive.")
	assert_true(results.has(child_of_far), "Child of out-of-max-radius parent must survive.")
	assert_true(results.has(child_of_close), "Child of inside-min-radius parent must survive.")
	assert_true(results.has(child_of_held), "Child of is_held parent must survive.")
	assert_true(results.has(child_of_holder), "Child of holder-owned parent must survive.")


## Verifies a child inside camera frustum survives when its ancestor is outside the frustum.
func test_collect_targets_preserves_child_when_ancestor_outside_frustum() -> void:
	var group_name: StringName = &"test_ats_frustum_ancestor"

	var cam: Camera3D = Camera3D.new()
	cam.current = true
	cam.fov = 75.0
	add_child_autofree(cam)
	cam.global_position = Vector3.ZERO
	cam.look_at(Vector3(0.0, 0.0, -10.0), Vector3.UP)

	var behind_parent: Node3D = Node3D.new()
	behind_parent.add_to_group(group_name)
	var in_view_child: Node3D = Node3D.new()
	in_view_child.add_to_group(group_name)
	behind_parent.add_child(in_view_child)
	add_child_autofree(behind_parent)
	behind_parent.global_position = Vector3(0.0, 0.0, 5.0)
	in_view_child.global_position = Vector3(0.0, 0.0, -5.0)

	await get_tree().process_frame

	var groups: Array[StringName] = [group_name]
	var results: Array[Node3D] = AudioTargetScanner.collect_targets(
		get_tree(),
		_origin,
		_origin.get_viewport(),
		groups,
		0.25,
		Callable(),
		false,
		cam.global_position,
		144.0,
		0.09,
		cam
	)

	assert_eq(results.size(), 1, "Child inside frustum must survive when parent is outside.")
	assert_eq(results[0], in_view_child)


## Verifies suppressed children do not populate spatial_hash and block nearby sibling targets.
func test_collect_targets_suppressed_child_does_not_block_nearby_sibling() -> void:
	var group_name: StringName = &"test_ats_suppressed_hash"

	var surviving_parent: Node3D = Node3D.new()
	surviving_parent.add_to_group(group_name)
	var suppressed_child: Node3D = Node3D.new()
	suppressed_child.add_to_group(group_name)
	surviving_parent.add_child(suppressed_child)
	add_child_autofree(surviving_parent)
	surviving_parent.global_position = Vector3(2.0, 0.0, 0.0)
	suppressed_child.global_position = Vector3(8.0, 0.0, 0.0)

	var nearby_sibling: Node3D = Node3D.new()
	nearby_sibling.add_to_group(group_name)
	add_child_autofree(nearby_sibling)
	nearby_sibling.global_position = Vector3(8.1, 0.0, 0.0)

	var groups: Array[StringName] = [group_name]
	var results: Array[Node3D] = AudioTargetScanner.collect_targets(
		get_tree(), _origin, _origin.get_viewport(), groups, 1.0
	)

	assert_eq(results.size(), 2, "Suppressed child must not block nearby independent sibling.")
	assert_true(results.has(surviving_parent))
	assert_true(results.has(nearby_sibling))
	assert_false(results.has(suppressed_child))


## Verifies spatial deduplication at both 1.0 (SonarManager) and 0.25 (SpatialDescriber) thresholds.
func test_collect_targets_spatial_deduplication_thresholds() -> void:
	var group_name: StringName = &"test_ats_spatial"

	var target_a: Node3D = Node3D.new()
	target_a.add_to_group(group_name)
	add_child_autofree(target_a)
	target_a.global_position = Vector3(2.0, 0.0, 0.0)

	# 0.8m from target_a -> dist_sq = 0.64 (< 1.0, >= 0.25)
	var target_b: Node3D = Node3D.new()
	target_b.add_to_group(group_name)
	add_child_autofree(target_b)
	target_b.global_position = Vector3(2.8, 0.0, 0.0)

	# 0.3m from target_a -> dist_sq = 0.09 (< 0.25)
	var target_c: Node3D = Node3D.new()
	target_c.add_to_group(group_name)
	add_child_autofree(target_c)
	target_c.global_position = Vector3(2.3, 0.0, 0.0)

	var groups: Array[StringName] = [group_name]

	var sonar_results: Array[Node3D] = AudioTargetScanner.collect_targets(
		get_tree(), _origin, _origin.get_viewport(), groups, 1.0
	)
	assert_eq(sonar_results.size(), 1, "Threshold 1.0 should collapse nodes within 1.0m.")

	var describer_results: Array[Node3D] = AudioTargetScanner.collect_targets(
		get_tree(), _origin, _origin.get_viewport(), groups, 0.25
	)
	assert_eq(
		describer_results.size(), 2, "Threshold 0.25 should keep 0.8m node but collapse 0.3m node."
	)
	assert_true(describer_results.has(target_a))
	assert_true(describer_results.has(target_b))


## Verifies null tree handling for collect_targets, resolve_interactable_root, and SonarManager.
func test_null_tree_and_detached_node_handling() -> void:
	var groups: Array[StringName] = [&"interactables"]
	var empty_results: Array[Node3D] = AudioTargetScanner.collect_targets(
		null, _origin, _origin.get_viewport(), groups, 1.0
	)
	assert_eq(empty_results.size(), 0)

	var detached_collider: StaticBody3D = StaticBody3D.new()
	var detached_leaf: MeshInstance3D = MeshInstance3D.new()
	detached_collider.add_child(detached_leaf)
	var resolved_detached: Node3D = AudioTargetScanner.resolve_interactable_root(
		detached_leaf, null, false
	)
	assert_eq(resolved_detached, detached_collider)
	detached_collider.free()

	assert_null(AudioTargetScanner.resolve_interactable_root(null, null, false))

	var detached_sonar: Node = SONAR_SCRIPT.new()
	watch_signals(detached_sonar)
	detached_sonar.call(&"trigger_sonar", _origin)
	assert_signal_not_emitted(detached_sonar, &"on_scan_completed")
	detached_sonar.free()


## Verifies both CollisionObject3D fallback precedence modes with component holders.
func test_resolve_interactable_root_collider_precedence_modes() -> void:
	var ancestor_collider: StaticBody3D = StaticBody3D.new()
	var component_holder: Node3D = Node3D.new()
	var interact_comp: Node = Node.new()
	interact_comp.name = "InteractComponent"
	var leaf_mesh: MeshInstance3D = MeshInstance3D.new()

	component_holder.add_child(interact_comp)
	component_holder.add_child(leaf_mesh)
	ancestor_collider.add_child(component_holder)
	add_child_autofree(ancestor_collider)

	var sonar_resolved: Node3D = AudioTargetScanner.resolve_interactable_root(
		leaf_mesh, get_tree(), false
	)
	assert_eq(
		sonar_resolved,
		ancestor_collider,
		"SonarManager mode should allow ancestor CollisionObject3D to override candidate."
	)

	var describer_resolved: Node3D = AudioTargetScanner.resolve_interactable_root(
		leaf_mesh, get_tree(), true
	)
	assert_eq(
		describer_resolved,
		component_holder,
		"SpatialDescriber mode should preserve InteractComponent candidate over ancestor collider."
	)

	var tts_collider: StaticBody3D = StaticBody3D.new()
	var tts_holder: Node3D = Node3D.new()
	var tts_comp: Node = Node.new()
	tts_comp.name = "TTSInteractComponent"
	var tts_leaf: MeshInstance3D = MeshInstance3D.new()
	tts_holder.add_child(tts_comp)
	tts_holder.add_child(tts_leaf)
	tts_collider.add_child(tts_holder)
	add_child_autofree(tts_collider)

	assert_eq(
		AudioTargetScanner.resolve_interactable_root(tts_leaf, get_tree(), true),
		tts_holder,
		"SpatialDescriber mode should preserve TTSInteractComponent candidate over ancestor collider."
	)

	var plain_collider: StaticBody3D = StaticBody3D.new()
	var plain_leaf: MeshInstance3D = MeshInstance3D.new()
	plain_collider.add_child(plain_leaf)
	add_child_autofree(plain_collider)

	assert_eq(
		AudioTargetScanner.resolve_interactable_root(plain_leaf, get_tree(), true),
		plain_collider,
		"SpatialDescriber mode should still resolve to CollisionObject3D when candidate == node."
	)


## Verifies NodeQuery delegation and immediate return precedence for pickable/pickup/clean mesh.
func test_resolve_interactable_root_delegation_and_immediate_matches() -> void:
	var interact_root: _InteractRootNode = _InteractRootNode.new()
	var interact_leaf: MeshInstance3D = MeshInstance3D.new()
	interact_root.add_child(interact_leaf)
	add_child_autofree(interact_root)
	assert_eq(
		AudioTargetScanner.resolve_interactable_root(interact_leaf, get_tree(), false),
		interact_root
	)

	var pickup_root: _PickupRootNode = _PickupRootNode.new()
	var pickup_leaf: MeshInstance3D = MeshInstance3D.new()
	pickup_root.add_child(pickup_leaf)
	add_child_autofree(pickup_root)
	assert_eq(
		AudioTargetScanner.resolve_interactable_root(pickup_leaf, get_tree(), true), pickup_root
	)

	var clean_mesh_root: _CleanMeshRootNode = _CleanMeshRootNode.new()
	var clean_leaf: MeshInstance3D = MeshInstance3D.new()
	clean_mesh_root.add_child(clean_leaf)
	add_child_autofree(clean_mesh_root)
	assert_eq(
		AudioTargetScanner.resolve_interactable_root(clean_leaf, get_tree(), false), clean_mesh_root
	)

	var pickable_root: Node3D = Node3D.new()
	pickable_root.add_to_group(&"pickable")
	var pickable_leaf: MeshInstance3D = MeshInstance3D.new()
	pickable_root.add_child(pickable_leaf)
	add_child_autofree(pickable_root)
	assert_eq(
		AudioTargetScanner.resolve_interactable_root(pickable_leaf, get_tree(), true), pickable_root
	)
