## Unit tests for [BreakableGibProp3D] shared lifecycle, guards, and subclass hooks.
class_name TestBreakableGibProp3D
extends GutTest

## Preloaded shelf script for inheritance and export default verification.
const BREAKABLE_SHELF_SCRIPT: GDScript = preload("res://props/breakable_shelf/breakable_shelf.gd")
## Preloaded tall crate script for inheritance and export default verification.
const BREAKABLE_TALL_CRATE_SCRIPT: GDScript = preload(
	"res://props/breakable_tall_crate/breakable_tall_crate.gd"
)


## Test subclass verifying virtual hooks for mesh lookup, material override, and physics setup.
class _HookedBreakableGibProp:
	extends BreakableGibProp3D

	var custom_fade_material: ShaderMaterial = null
	var custom_fade_delay: float = 2.5
	var custom_fade_duration: float = 0.5
	var physics_hook_calls: int = 0
	var last_hit_pos: Vector3 = Vector3.ZERO
	var last_impulse: Vector3 = Vector3.ZERO

	func _find_gib_mesh(gib: RigidBody3D) -> MeshInstance3D:
		var holder: Node = gib.get_node_or_null("Visual")
		if holder != null:
			return holder.get_node_or_null("NestedMesh") as MeshInstance3D
		return super._find_gib_mesh(gib)

	func _get_gib_fade_material() -> Material:
		return custom_fade_material

	func _get_expected_gib_count() -> int:
		return 2

	func _get_fade_delay_sec() -> float:
		return custom_fade_delay

	func _get_fade_duration_sec() -> float:
		return custom_fade_duration

	func _apply_gib_break_physics(_gib: RigidBody3D, hit_pos: Vector3, impulse: Vector3) -> void:
		physics_hook_calls += 1
		last_hit_pos = hit_pos
		last_impulse = impulse

	func _get_log_prefix() -> String:
		return "HookedBreakableGibProp"


## Builds a minimal valid [BreakableGibProp3D] hierarchy with [param gib_count] gibs.
func _attach_prop_children(
	prop: BreakableGibProp3D, gib_count: int, nested_mesh: bool = false
) -> Array[RigidBody3D]:
	var intact_col: CollisionShape3D = CollisionShape3D.new()
	intact_col.name = "Col_Intact"
	intact_col.shape = BoxShape3D.new()
	prop.add_child(intact_col)

	var intact: Node3D = Node3D.new()
	intact.name = "IntactVisuals"
	prop.add_child(intact)

	var gibs_root: Node3D = Node3D.new()
	gibs_root.name = "Gibs"
	gibs_root.visible = false

	var gibs: Array[RigidBody3D] = []
	for i: int in range(gib_count):
		var gib: RigidBody3D = RigidBody3D.new()
		gib.name = "Gib_%d" % i
		gib.freeze = true
		gib.collision_layer = CollisionLayers.MASK_NONE
		gib.collision_mask = CollisionLayers.MASK_NONE
		autofree(gib)

		var mesh: MeshInstance3D = MeshInstance3D.new()
		if nested_mesh:
			var holder: Node3D = Node3D.new()
			holder.name = "Visual"
			mesh.name = "NestedMesh"
			holder.add_child(mesh)
			gib.add_child(holder)
		else:
			mesh.name = "Mesh"
			gib.add_child(mesh)

		var shape: CollisionShape3D = CollisionShape3D.new()
		shape.name = "Shape"
		shape.shape = BoxShape3D.new()
		shape.disabled = true
		gib.add_child(shape)

		gibs_root.add_child(gib)
		gibs.append(gib)

	prop.add_child(gibs_root)
	return gibs


## Verifies both subclasses extend [BreakableGibProp3D] and preserve their export defaults.
func test_subclasses_extend_base_and_preserve_defaults() -> void:
	var shelf: BreakableGibProp3D = BREAKABLE_SHELF_SCRIPT.new() as BreakableGibProp3D
	assert_not_null(shelf, "BreakableShelf should inherit BreakableGibProp3D.")
	autofree(shelf)
	assert_almost_eq(shelf.max_health, 20.0, 0.0001)
	assert_almost_eq(shelf.impact_velocity_sq_threshold, 16.0, 0.0001)
	assert_almost_eq(shelf.burst_impulse, 2.2, 0.0001)
	assert_almost_eq(float(shelf.get("FADE_DELAY_SEC")), 4.0, 0.0001)
	assert_almost_eq(float(shelf.get("FADE_DURATION_SEC")), 1.0, 0.0001)

	var crate: BreakableGibProp3D = BREAKABLE_TALL_CRATE_SCRIPT.new() as BreakableGibProp3D
	assert_not_null(crate, "BreakableTallCrate should inherit BreakableGibProp3D.")
	autofree(crate)
	assert_almost_eq(crate.max_health, 35.0, 0.0001)
	assert_almost_eq(crate.impact_velocity_sq_threshold, 20.0, 0.0001)
	assert_almost_eq(crate.burst_impulse, 2.6, 0.0001)
	assert_almost_eq(float(crate.get("FADE_DELAY_SEC")), 5.0, 0.0001)
	assert_almost_eq(float(crate.get("FADE_DURATION_SEC")), 1.2, 0.0001)
	assert_eq(int(crate.get("EXPECTED_GIB_COUNT")), 8)


## Verifies damage ignores non-positive amounts, absorbs non-lethal hits, and breaks on lethal hit.
func test_take_damage_handling_and_idempotency() -> void:
	var container: Node3D = Node3D.new()
	add_child_autofree(container)

	var prop: BreakableGibProp3D = BreakableGibProp3D.new()
	prop.max_health = 15.0
	_attach_prop_children(prop, 2)
	container.add_child(prop)
	autofree(prop)
	watch_signals(prop)

	prop.take_damage(0.0, Vector3.ZERO)
	prop.take_damage(-5.0, Vector3.ZERO)
	assert_almost_eq(prop._health, 15.0, 0.0001)
	assert_false(prop._is_broken)

	prop.take_damage(10.0, Vector3.ZERO)
	assert_almost_eq(prop._health, 5.0, 0.0001)
	assert_false(prop._is_broken)

	prop.take_damage(5.0, Vector3.ZERO, Vector3.UP)
	assert_true(prop._is_broken)
	prop.take_damage(10.0, Vector3.ZERO)
	assert_almost_eq(prop._health, 0.0, 0.0001, "Damage after breaking should be ignored.")

	await get_tree().process_frame
	assert_signal_emit_count(prop, "broken", 1)


## Verifies deferred fracture reparents gibs, activates debris layers, and starts fade tween.
func test_deferred_fracture_reparents_gibs_and_creates_fade_tween() -> void:
	var container: Node3D = Node3D.new()
	add_child_autofree(container)

	var prop: BreakableGibProp3D = BreakableGibProp3D.new()
	var gibs: Array[RigidBody3D] = _attach_prop_children(prop, 3)
	container.add_child(prop)
	autofree(prop)
	watch_signals(prop)

	prop.take_damage(prop.max_health, Vector3.ZERO, Vector3.FORWARD)
	await get_tree().process_frame

	assert_signal_emitted(prop, "broken")
	assert_true(prop.freeze)
	assert_eq(prop.collision_layer, CollisionLayers.MASK_NONE)
	assert_eq(prop.collision_mask, CollisionLayers.MASK_NONE)
	assert_false(prop._intact_visuals.visible)
	assert_true(prop._gibs_root.visible)
	var intact_col: CollisionShape3D = prop.get_node("Col_Intact") as CollisionShape3D
	assert_true(intact_col.disabled)

	for gib: RigidBody3D in gibs:
		assert_eq(gib.get_parent(), container)
		assert_false(gib.freeze)
		assert_eq(gib.collision_layer, BreakableGibProp3D.LAYER_DEBRIS)
		assert_eq(gib.collision_mask, BreakableGibProp3D.MASK_DEBRIS)
		var shape: CollisionShape3D = gib.get_node("Shape") as CollisionShape3D
		assert_false(shape.disabled)

	assert_not_null(prop._fade_tween)
	assert_true(prop._fade_tween.is_valid())


## Verifies _execute_break_deferred safely exits when prop is no longer inside the scene tree.
func test_execute_break_deferred_outside_tree_is_guarded() -> void:
	var prop: BreakableGibProp3D = BreakableGibProp3D.new()
	_attach_prop_children(prop, 2)
	autofree(prop)
	watch_signals(prop)

	assert_false(prop.is_inside_tree())
	prop._execute_break_deferred(Vector3.ZERO, Vector3.ZERO)

	assert_signal_not_emitted(prop, "broken")
	assert_null(prop._fade_tween)


## Verifies _exit_tree kills any active fade tween and avoids dangling tween state.
func test_exit_tree_kills_active_fade_tween() -> void:
	var container: Node3D = Node3D.new()
	add_child_autofree(container)

	var prop: BreakableGibProp3D = BreakableGibProp3D.new()
	_attach_prop_children(prop, 2)
	container.add_child(prop)
	autofree(prop)

	prop.take_damage(prop.max_health, Vector3.ZERO)
	await get_tree().process_frame

	var active_tween: Tween = prop._fade_tween
	assert_not_null(active_tween)
	assert_true(active_tween.is_valid())

	container.remove_child(prop)
	assert_false(active_tween.is_valid(), "_exit_tree should kill active fade tween.")


## Verifies _cleanup_gibs safely skips already-freed gibs and queues remaining gibs and self.
func test_cleanup_gibs_guards_freed_instances() -> void:
	var container: Node3D = Node3D.new()
	add_child_autofree(container)

	var prop: BreakableGibProp3D = BreakableGibProp3D.new()
	var gibs: Array[RigidBody3D] = _attach_prop_children(prop, 2)
	container.add_child(prop)

	prop.take_damage(prop.max_health, Vector3.ZERO)
	await get_tree().process_frame

	gibs[0].free()
	assert_false(is_instance_valid(gibs[0]))

	prop._cleanup_gibs()
	assert_true(gibs[1].is_queued_for_deletion())
	assert_true(prop.is_queued_for_deletion())
	await get_tree().process_frame


## Verifies subclass hooks for mesh lookup, material override, and break physics are invoked.
func test_subclass_hooks_invoked() -> void:
	var container: Node3D = Node3D.new()
	add_child_autofree(container)

	var prop: _HookedBreakableGibProp = _HookedBreakableGibProp.new()
	var fade_mat: ShaderMaterial = ShaderMaterial.new()
	prop.custom_fade_material = fade_mat
	var gibs: Array[RigidBody3D] = _attach_prop_children(prop, 2, true)
	container.add_child(prop)
	autofree(prop)

	for gib: RigidBody3D in gibs:
		var mesh: MeshInstance3D = gib.get_node("Visual/NestedMesh") as MeshInstance3D
		assert_eq(mesh.material_override, fade_mat)

	prop.take_damage(prop.max_health, Vector3(1.0, 2.0, 3.0), Vector3(0.0, 4.0, 0.0))
	await get_tree().process_frame

	assert_eq(prop.physics_hook_calls, 2)
	assert_eq(prop.last_hit_pos, Vector3(1.0, 2.0, 3.0))
	assert_eq(prop.last_impulse, Vector3(0.0, 4.0, 0.0))
