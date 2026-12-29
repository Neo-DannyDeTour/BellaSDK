## Unit tests for MolotokDock toolbar grouping and More overflow popup.
class_name TestMolotokToolbarOverflow
extends GutTest


## Verifies MolotokDock toolbar groups use VSeparator dividers and move utilities into More popup.
func test_dock_toolbar_grouped_and_more_overflow() -> void:
	var dock: MolotokDock = MolotokDock.new()
	add_child_autofree(dock)
	watch_signals(dock)

	var separator_count: int = 0
	for child: Node in dock._toolbar.get_children():
		if child is VSeparator:
			separator_count += 1
	assert_gte(
		separator_count,
		4,
		"Toolbar should separate primary control groups with VSeparator dividers."
	)

	assert_not_null(dock._more_btn, "Toolbar should include a compact More button.")
	assert_not_null(dock._more_popup, "Dock should create a More overflow popup container.")
	assert_true(
		dock._toolbar.is_ancestor_of(dock._align_normal_check),
		"Align Normal toggle should stay in the primary toolbar."
	)
	assert_true(
		dock._toolbar.is_ancestor_of(dock._drop_to_floor_btn),
		"Drop to Floor button should stay in the primary toolbar."
	)
	assert_true(
		dock._toolbar.is_ancestor_of(dock._more_btn),
		"More overflow button should live in the primary toolbar."
	)
	assert_true(
		dock._align_normal_check.tooltip_text.to_lower().contains("floor"),
		"Align Normal tooltip should clearly explain it applies when dropping to floor."
	)

	for secondary: Control in [
		dock._reset_ortho_btn,
		dock._save_prefab_btn,
		dock._shortcuts_btn,
		dock._refresh_btn,
		dock._thumb_slider,
	]:
		assert_not_null(secondary, "Secondary control should still be instantiated.")
		assert_false(
			dock._toolbar.is_ancestor_of(secondary),
			"Secondary utility control should not clutter the primary toolbar."
		)
		assert_true(
			dock._more_popup.is_ancestor_of(secondary),
			"Secondary utility control should live inside the More overflow popup."
		)

	var toolbar_buttons: Array[Button] = _collect_buttons(dock._toolbar)
	for btn: Button in toolbar_buttons:
		assert_ne(
			btn.text, "Shortcuts", "Primary toolbar must not contain a duplicate Shortcuts button."
		)

	dock._more_btn.pressed.emit()
	assert_true(dock._more_popup.visible, "Clicking More should open the overflow popup.")
	dock._reset_ortho_btn.pressed.emit()
	assert_signal_emitted(dock, "reset_ortho_requested")
	assert_false(
		dock._more_popup.visible, "Triggering an overflow action should hide the More popup."
	)
	dock._save_prefab_btn.pressed.emit()
	assert_signal_emitted(dock, "save_prefab_requested")
	dock._shortcuts_btn.pressed.emit()
	assert_signal_emitted(dock, "shortcuts_dialog_requested")

	dock._thumb_slider.value = 128.0
	assert_eq(
		dock._asset_list.fixed_icon_size,
		Vector2i(128, 128),
		"Thumbnail slider inside More popup should still resize asset list icons."
	)


## Verifies floor drop on an angled surface with Align Normal ON/OFF, yaw/scale, and single Undo.
func test_floor_drop_align_normal_and_undo() -> void:
	var scene_root: Node3D = Node3D.new()
	add_child_autofree(scene_root)

	# Sloped collision ramp tilted 30 degrees around +X (top normal tilts toward -Z)
	var slope_body: StaticBody3D = StaticBody3D.new()
	slope_body.rotation_degrees = Vector3(30.0, 0.0, 0.0)
	slope_body.position = Vector3(0.0, -0.5, 0.0)
	var slope_col: CollisionShape3D = CollisionShape3D.new()
	var slope_box: BoxShape3D = BoxShape3D.new()
	slope_box.size = Vector3(20.0, 1.0, 20.0)
	slope_col.shape = slope_box
	slope_body.add_child(slope_col)
	scene_root.add_child(slope_body)

	var expected_normal: Vector3 = slope_body.global_basis.y.normalized()
	var initial_yaw_deg: float = 45.0
	var initial_scale: Vector3 = Vector3(1.5, 2.0, 0.75)

	var aligned_node: Node3D = Node3D.new()
	aligned_node.position = Vector3(0.0, 5.0, 0.0)
	aligned_node.rotation_degrees = Vector3(0.0, initial_yaw_deg, 0.0)
	aligned_node.scale = initial_scale
	scene_root.add_child(aligned_node)

	var unaligned_node: Node3D = Node3D.new()
	unaligned_node.position = Vector3(2.0, 5.0, 0.0)
	unaligned_node.rotation_degrees = Vector3(0.0, initial_yaw_deg, 0.0)
	unaligned_node.scale = initial_scale
	scene_root.add_child(unaligned_node)

	await wait_physics_frames(2)

	var world: World3D = scene_root.get_world_3d()
	var orig_aligned_xform: Transform3D = aligned_node.global_transform
	var orig_unaligned_basis: Basis = unaligned_node.global_basis

	# Align Normal OFF: drops height only and leaves rotation/scale untouched
	var placer: MolotokPlacer = MolotokPlacer.new()
	placer.set_align_to_surface_normal(false)
	var dropped_off: int = placer.drop_nodes_to_floor([unaligned_node], world, null)
	assert_eq(dropped_off, 1, "Non-aligned floor drop should hit the sloped surface.")
	assert_lt(
		unaligned_node.global_position.y,
		4.0,
		"Non-aligned floor drop should lower node onto the ramp."
	)
	assert_true(
		unaligned_node.global_basis.is_equal_approx(orig_unaligned_basis),
		"Non-aligned floor drop must leave rotation and scale unchanged."
	)

	# Align Normal ON with UndoRedo: updates height and tilts to slope normal, keeping yaw & scale
	placer.set_align_to_surface_normal(true)
	var ur: UndoRedo = UndoRedo.new()
	var dropped_on: int = placer.drop_nodes_to_floor([aligned_node], world, ur)
	assert_eq(dropped_on, 1, "Aligned floor drop should hit the sloped surface.")
	assert_lt(
		aligned_node.global_position.y, 4.0, "Aligned floor drop should lower node onto the ramp."
	)
	assert_gt(
		aligned_node.global_basis.y.normalized().dot(expected_normal),
		0.999,
		"Aligned floor drop must align node +Y with the hit surface normal."
	)
	var expected_basis: Basis = (
		MolotokGridMath
		. compute_surface_aligned_basis(expected_normal, initial_yaw_deg)
		. scaled_local(initial_scale)
	)
	assert_true(
		aligned_node.global_basis.is_equal_approx(expected_basis),
		"Aligned floor drop must preserve initial yaw and non-uniform scale."
	)
	var dropped_xform: Transform3D = aligned_node.global_transform

	# Single Undo reverts both height and tilt; Redo reapplies both
	ur.undo()
	assert_true(
		aligned_node.global_transform.is_equal_approx(orig_aligned_xform),
		"Single Undo must restore both original position and original rotation."
	)
	ur.redo()
	assert_true(
		aligned_node.global_transform.is_equal_approx(dropped_xform),
		"Redo must reapply both dropped height and surface-normal tilt."
	)


## Recursively collects all Button descendants under [param root].
func _collect_buttons(root: Node) -> Array[Button]:
	var buttons: Array[Button] = []
	for child: Node in root.get_children():
		if child is Button:
			buttons.append(child as Button)
		buttons.append_array(_collect_buttons(child))
	return buttons
