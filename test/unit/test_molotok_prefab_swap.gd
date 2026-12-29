## Unit tests for Molotok multi-node prefab packing, linked swap, and variant swap.
class_name TestMolotokPrefabSwap
extends GutTest


## Verifies multi-node export packs mixed brushes, lights, children, and nested instanced scenes.
func test_save_nodes_as_prefab_multi_node_preserves_offsets_and_nested_instances() -> void:
	var test_dir: String = "user://test_molotok_multi_prefab"
	var root: Node3D = Node3D.new()
	add_child_autofree(root)

	var brush: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	brush.name = &"RoomWall"
	brush.position = Vector3(2.0, 0.0, 0.0)
	brush.rotation_degrees = Vector3(0.0, 45.0, 0.0)
	var tool_mesh: MeshInstance3D = MeshInstance3D.new()
	tool_mesh.name = MolotokBrush.BRUSH_TOOL_MESH_NODE_NAME
	brush.add_child(tool_mesh)
	root.add_child(brush)

	var light: OmniLight3D = OmniLight3D.new()
	light.name = &"RoomLight"
	light.position = Vector3(6.0, 3.0, -2.0)
	light.light_energy = 2.5
	var light_child: Marker3D = Marker3D.new()
	light_child.name = &"LightPivot"
	light_child.position = Vector3(0.0, -0.5, 0.0)
	light.add_child(light_child)
	root.add_child(light)

	var sub_path: String = _create_temp_prop_scene(test_dir, "nested_crate_fixture")
	var sub_packed: PackedScene = (
		ResourceLoader.load(sub_path, "", ResourceLoader.CACHE_MODE_REPLACE) as PackedScene
	)
	assert_not_null(sub_packed, "Temp nested crate scene should load.")
	if sub_packed == null:
		return
	var sub_inst: Node3D = sub_packed.instantiate() as Node3D
	sub_inst.name = &"NestedCrate"
	sub_inst.position = Vector3(4.0, 0.0, 2.0)
	root.add_child(sub_inst)

	var expected_brush_xform: Transform3D = brush.global_transform
	var expected_light_xform: Transform3D = light.global_transform
	var expected_sub_xform: Transform3D = sub_inst.global_transform

	var selection: Array[Node] = [brush, light, light_child, sub_inst]
	var res: Dictionary = MolotokPrefabExporter.save_nodes_as_prefab(
		selection, "dressed_room", test_dir, true
	)
	var ok: bool = bool(res.get("ok", false))
	var saved_path: String = str(res.get("path", ""))
	var anchor: Transform3D = res.get("anchor_transform", Transform3D.IDENTITY) as Transform3D
	assert_true(ok, "Multi-node prefab export should succeed.")
	assert_true(FileAccess.file_exists(saved_path), "Exported multi-node .tscn should exist.")
	assert_almost_eq(
		anchor.origin.x, 4.0, 0.001, "Anchor origin X should be centroid of top-level nodes."
	)
	assert_almost_eq(
		anchor.origin.y, 1.0, 0.001, "Anchor origin Y should be centroid of top-level nodes."
	)
	assert_almost_eq(
		anchor.origin.z, 0.0, 0.001, "Anchor origin Z should be centroid of top-level nodes."
	)

	var packed: PackedScene = (
		ResourceLoader.load(saved_path, "", ResourceLoader.CACHE_MODE_REPLACE) as PackedScene
	)
	assert_not_null(packed, "Exported multi-node .tscn should load cleanly.")
	if packed != null:
		var inst: Node3D = packed.instantiate() as Node3D
		assert_not_null(inst, "Exported multi-node prefab root should be a Node3D.")
		if inst != null:
			assert_false(inst is MolotokBrush, "Multi-node root should be a Node3D, not a brush.")
			root.add_child(inst)
			inst.global_transform = anchor

			var out_brush: MolotokBrush = inst.get_node_or_null("RoomWall") as MolotokBrush
			assert_not_null(out_brush, "Exported room should contain RoomWall MolotokBrush.")
			if out_brush != null:
				assert_true(
					out_brush.global_transform.is_equal_approx(expected_brush_xform),
					"Exported RoomWall should preserve exact world transform."
				)
				assert_not_null(
					out_brush.get_node_or_null("BrushMesh"),
					"Exported brush inside multi-node prefab should have BrushMesh."
				)
				assert_null(
					out_brush.get_node_or_null(NodePath(MolotokBrush.BRUSH_TOOL_MESH_NODE_NAME)),
					"Exported brush inside multi-node prefab must strip BrushToolMesh."
				)

			var out_light: OmniLight3D = inst.get_node_or_null("RoomLight") as OmniLight3D
			assert_not_null(out_light, "Exported room should contain RoomLight.")
			if out_light != null:
				assert_true(
					out_light.global_transform.is_equal_approx(expected_light_xform),
					"Exported RoomLight should preserve exact world transform."
				)
				assert_almost_eq(
					out_light.light_energy, 2.5, 0.001, "Exported light properties should persist."
				)
				var out_pivot: Node3D = out_light.get_node_or_null("LightPivot") as Node3D
				assert_not_null(out_pivot, "Custom child nodes should be preserved inside prefab.")

			var out_sub: Node3D = inst.get_node_or_null("NestedCrate") as Node3D
			assert_not_null(out_sub, "Exported room should contain nested instanced scene.")
			if out_sub != null:
				assert_true(
					out_sub.global_transform.is_equal_approx(expected_sub_xform),
					"Nested instanced scene should preserve exact world transform."
				)
				assert_eq(
					out_sub.scene_file_path,
					sub_path,
					"Nested instanced scene must remain linked (not flattened)."
				)
			inst.free()

	_cleanup_temp_prefab(sub_path, "")
	_cleanup_temp_prefab(saved_path, test_dir)


## Verifies single bare MolotokBrush preserves MolotokBrush root while brush with child uses Node3D.
func test_save_nodes_as_prefab_single_bare_brush_vs_brush_with_child() -> void:
	var test_dir: String = "user://test_molotok_single_vs_child"
	var brush: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 0.5}
	)
	brush.name = &"BareWall"
	brush.position = Vector3(3.0, 1.0, -2.0)

	var bare_res: Dictionary = MolotokPrefabExporter.save_nodes_as_prefab(
		[brush], "bare_wall", test_dir, true
	)
	assert_true(bool(bare_res.get("ok", false)), "Single bare brush export should succeed.")
	var bare_path: String = str(bare_res.get("path", ""))
	var bare_packed: PackedScene = (
		ResourceLoader.load(bare_path, "", ResourceLoader.CACHE_MODE_REPLACE) as PackedScene
	)
	assert_not_null(bare_packed, "Single bare brush scene should load.")
	if bare_packed != null:
		var bare_inst: Node = bare_packed.instantiate()
		assert_true(
			bare_inst is MolotokBrush,
			"Single bare MolotokBrush must keep editable MolotokBrush root."
		)
		bare_inst.free()

	var child_light: OmniLight3D = OmniLight3D.new()
	child_light.name = &"WallLamp"
	brush.add_child(child_light)

	var child_res: Dictionary = MolotokPrefabExporter.save_nodes_as_prefab(
		[brush], "wall_with_lamp", test_dir, true
	)
	assert_true(bool(child_res.get("ok", false)), "Brush with custom child export should succeed.")
	var child_path: String = str(child_res.get("path", ""))
	var child_packed: PackedScene = (
		ResourceLoader.load(child_path, "", ResourceLoader.CACHE_MODE_REPLACE) as PackedScene
	)
	assert_not_null(child_packed, "Brush-with-child scene should load.")
	if child_packed != null:
		var child_inst: Node = child_packed.instantiate()
		assert_false(
			child_inst is MolotokBrush,
			"MolotokBrush with custom children should pack under a Node3D root."
		)
		assert_not_null(
			child_inst.get_node_or_null("BareWall/WallLamp"),
			"Custom child node on MolotokBrush must be preserved."
		)
		child_inst.free()

	brush.free()
	_cleanup_temp_prefab(bare_path, "")
	_cleanup_temp_prefab(child_path, test_dir)


## Verifies replace_selection_with_linked_prefab swaps nodes in place and Undo restores them.
func test_replace_selection_with_linked_prefab_and_undo() -> void:
	var test_dir: String = "user://test_molotok_linked_swap"
	var edited_root: Node3D = Node3D.new()
	add_child_autofree(edited_root)

	var container: Node3D = Node3D.new()
	container.name = &"RoomGroup"
	container.position = Vector3(1.0, 0.0, 0.0)
	edited_root.add_child(container)
	container.owner = edited_root

	var sibling_before: Node3D = Node3D.new()
	sibling_before.name = &"SiblingBefore"
	container.add_child(sibling_before)
	sibling_before.owner = edited_root

	var node_a: Node3D = Node3D.new()
	node_a.name = &"CrateA"
	node_a.position = Vector3(2.0, 0.0, 0.0)
	container.add_child(node_a)
	node_a.owner = edited_root

	var child_of_a: Marker3D = Marker3D.new()
	child_of_a.name = &"AttachPoint"
	node_a.add_child(child_of_a)
	child_of_a.owner = edited_root

	var node_b: Node3D = Node3D.new()
	node_b.name = &"CrateB"
	node_b.position = Vector3(6.0, 0.0, 0.0)
	container.add_child(node_b)
	node_b.owner = edited_root

	var expected_a_world: Vector3 = node_a.global_position
	var expected_b_world: Vector3 = node_b.global_position

	var save_res: Dictionary = MolotokPrefabExporter.save_nodes_as_prefab(
		[node_a, node_b], "crate_pair", test_dir, true
	)
	assert_true(bool(save_res.get("ok", false)), "Saving crate pair prefab should succeed.")
	var saved_path: String = str(save_res.get("path", ""))
	var anchor: Transform3D = save_res.get("anchor_transform", Transform3D.IDENTITY) as Transform3D

	var placer: MolotokPlacer = MolotokPlacer.new()
	var undo_redo: UndoRedo = UndoRedo.new()
	var swap_res: Dictionary = placer._replace_selection_with_linked_prefab_impl(
		[node_a, node_b], saved_path, anchor, edited_root, null, undo_redo
	)
	assert_true(
		bool(swap_res.get("ok", false)), "Replacing selection with linked prefab should work."
	)
	var linked_inst: Node3D = swap_res.get("node", null) as Node3D
	assert_not_null(linked_inst, "Linked prefab instance should be returned.")
	if linked_inst != null:
		assert_eq(
			linked_inst.get_parent(), container, "Linked instance should sit under common parent."
		)
		assert_eq(linked_inst.owner, edited_root, "Linked instance owner should be edited_root.")
		assert_eq(
			linked_inst.scene_file_path, saved_path, "Linked instance should reference saved .tscn."
		)
		var packed_a: Node3D = linked_inst.get_node_or_null("CrateA") as Node3D
		var packed_b: Node3D = linked_inst.get_node_or_null("CrateB") as Node3D
		assert_not_null(packed_a, "Linked instance should contain CrateA.")
		assert_not_null(packed_b, "Linked instance should contain CrateB.")
		if packed_a != null and packed_b != null:
			assert_true(
				packed_a.global_position.is_equal_approx(expected_a_world),
				"CrateA inside linked instance should match original world position."
			)
			assert_true(
				packed_b.global_position.is_equal_approx(expected_b_world),
				"CrateB inside linked instance should match original world position."
			)

	assert_false(node_a.is_inside_tree(), "Original CrateA should be removed from tree.")
	assert_false(node_b.is_inside_tree(), "Original CrateB should be removed from tree.")

	undo_redo.undo()
	assert_false(linked_inst.is_inside_tree(), "Undo should remove linked prefab instance.")
	assert_eq(node_a.get_parent(), container, "Undo should restore CrateA under original parent.")
	assert_eq(node_b.get_parent(), container, "Undo should restore CrateB under original parent.")
	assert_eq(node_a.get_index(), 1, "Undo should restore CrateA original sibling index.")
	assert_eq(node_b.get_index(), 2, "Undo should restore CrateB original sibling index.")
	assert_eq(node_a.owner, edited_root, "Undo should restore CrateA owner.")
	assert_eq(child_of_a.owner, edited_root, "Undo should restore descendant owner.")
	assert_eq(node_b.owner, edited_root, "Undo should restore CrateB owner.")

	undo_redo.free()
	_cleanup_temp_prefab(saved_path, test_dir)


## Verifies replace_nodes_with_scene swaps multiple targets preserving parent, index, and Undo.
func test_replace_nodes_with_scene_batch_and_undo() -> void:
	var test_dir: String = "user://test_molotok_batch_replace"
	var replacement_path: String = _create_temp_prop_scene(test_dir, "variant_crate_b")
	var edited_root: Node3D = Node3D.new()
	add_child_autofree(edited_root)

	var keeper_0: Node3D = Node3D.new()
	keeper_0.name = &"Keeper0"
	edited_root.add_child(keeper_0)
	keeper_0.owner = edited_root

	var target_1: Node3D = Node3D.new()
	target_1.name = &"OldProp1"
	target_1.position = Vector3(1.0, 2.0, 3.0)
	target_1.rotation_degrees = Vector3(0.0, 90.0, 0.0)
	edited_root.add_child(target_1)
	target_1.owner = edited_root

	var nested_child: Node3D = Node3D.new()
	nested_child.name = &"NestedChild"
	target_1.add_child(nested_child)
	nested_child.owner = edited_root

	var keeper_2: Node3D = Node3D.new()
	keeper_2.name = &"Keeper2"
	edited_root.add_child(keeper_2)
	keeper_2.owner = edited_root

	var target_3: Node3D = Node3D.new()
	target_3.name = &"OldProp2"
	target_3.position = Vector3(-4.0, 0.5, 2.0)
	target_3.scale = Vector3(1.5, 1.5, 1.5)
	edited_root.add_child(target_3)
	target_3.owner = edited_root

	var xform_1: Transform3D = target_1.transform
	var xform_3: Transform3D = target_3.transform

	var placer: MolotokPlacer = MolotokPlacer.new()
	var undo_redo: UndoRedo = UndoRedo.new()
	# Include nested_child and edited_root to verify top-level filtering and root protection.
	var res: Dictionary = (
		placer
		. _replace_nodes_with_scene_impl(
			[edited_root, target_1, nested_child, target_3],
			replacement_path,
			edited_root,
			null,
			undo_redo,
		)
	)
	assert_true(bool(res.get("ok", false)), "Batch replace_nodes_with_scene should succeed.")
	assert_eq(int(res.get("count", 0)), 2, "Only the 2 top-level replaceable targets should swap.")

	var new_1: Node3D = edited_root.get_child(1) as Node3D
	var new_3: Node3D = edited_root.get_child(3) as Node3D
	assert_ne(new_1, target_1, "Child at index 1 should be replaced.")
	assert_ne(new_3, target_3, "Child at index 3 should be replaced.")
	assert_eq(new_1.scene_file_path, replacement_path, "Replacement 1 should link target scene.")
	assert_eq(new_3.scene_file_path, replacement_path, "Replacement 2 should link target scene.")
	assert_true(
		new_1.transform.is_equal_approx(xform_1), "Replacement 1 must match local transform."
	)
	assert_true(
		new_3.transform.is_equal_approx(xform_3), "Replacement 2 must match local transform."
	)
	assert_eq(new_1.owner, edited_root, "Replacement 1 owner must be edited_root.")
	assert_eq(new_3.owner, edited_root, "Replacement 2 owner must be edited_root.")

	undo_redo.undo()
	assert_eq(edited_root.get_child(1), target_1, "Undo should restore target_1 at index 1.")
	assert_eq(edited_root.get_child(3), target_3, "Undo should restore target_3 at index 3.")
	assert_eq(target_1.owner, edited_root, "Undo should restore target_1 owner.")
	assert_eq(nested_child.owner, edited_root, "Undo should restore nested_child owner.")
	assert_eq(target_3.owner, edited_root, "Undo should restore target_3 owner.")

	undo_redo.free()
	_cleanup_temp_prefab(replacement_path, test_dir)


## Verifies replace_nodes_with_scene skips edited_root, ghost preview, and uneditable subtrees.
func test_replace_nodes_with_scene_guardrails() -> void:
	var test_dir: String = "user://test_molotok_guardrails"
	var prop_path: String = _create_temp_prop_scene(test_dir, "guardrail_prop")
	var edited_root: Node3D = Node3D.new()
	add_child_autofree(edited_root)

	var sub_packed: PackedScene = (
		ResourceLoader.load(prop_path, "", ResourceLoader.CACHE_MODE_REPLACE) as PackedScene
	)
	assert_not_null(sub_packed, "Temp guardrail prop scene should load.")
	if sub_packed == null:
		return
	var inst: Node3D = sub_packed.instantiate() as Node3D
	edited_root.add_child(inst)
	inst.owner = edited_root

	var internal_child: Node3D = null
	for child: Node in inst.get_children():
		if child is Node3D:
			internal_child = child as Node3D
			break
	assert_not_null(internal_child, "Instanced prefab should have an internal Node3D child.")

	var placer: MolotokPlacer = MolotokPlacer.new()
	placer.arm(prop_path, edited_root)
	var ghost: Node3D = placer.get_ghost_root()
	assert_not_null(ghost, "Armed placer should have a ghost preview node.")

	assert_false(
		placer.is_node_replaceable(edited_root, edited_root),
		"Edited scene root must never be replaceable."
	)
	assert_false(
		placer.is_node_replaceable(ghost, edited_root), "Ghost preview must never be replaceable."
	)
	assert_false(
		placer.is_node_replaceable(internal_child, edited_root),
		"Node inside an uneditable instanced scene must never be replaceable."
	)
	assert_true(
		placer.is_node_replaceable(inst, edited_root),
		"The placed instanced scene root itself must be replaceable."
	)

	var blocked_res: Dictionary = (
		placer
		. replace_nodes_with_scene(
			[edited_root, ghost, internal_child],
			prop_path,
			edited_root,
			null,
			null,
		)
	)
	assert_false(
		bool(blocked_res.get("ok", true)),
		"Replacing only protected nodes must fail without modifying the scene."
	)

	placer.cancel()
	await wait_process_frames(2)
	_cleanup_temp_prefab(prop_path, test_dir)


## Verifies MolotokDock save dialog checkbox and asset-list right-click context menu behavior.
func test_molotok_dock_save_checkbox_and_asset_context_menu() -> void:
	var dock: MolotokDock = MolotokDock.new()
	add_child_autofree(dock)

	dock.open_save_prefab_dialog("my_room", true)
	assert_not_null(dock._save_replace_check, "Save dialog should include replace checkbox.")
	assert_false(
		dock.is_save_replace_selection_enabled(),
		"Replace Selection with Linked Prefab should default to unchecked."
	)
	dock._save_replace_check.button_pressed = true
	assert_true(
		dock.is_save_replace_selection_enabled(),
		"Checking Replace Selection with Linked Prefab should report enabled."
	)

	assert_true(MolotokDock.is_replaceable_scene_asset("res://prefabs/a.tscn"))
	assert_true(MolotokDock.is_replaceable_scene_asset("res://props/b.scn"))
	assert_true(MolotokDock.is_replaceable_scene_asset("res://props/c.glb"))
	assert_true(MolotokDock.is_replaceable_scene_asset("res://props/d.gltf"))
	assert_true(MolotokDock.is_replaceable_scene_asset("res://props/e.fbx"))
	assert_false(MolotokDock.is_replaceable_scene_asset("res://prefabs/materials/brick.tres"))
	assert_false(MolotokDock.is_replaceable_scene_asset("res://assets/materials/metal.material"))

	dock._asset_list.clear()
	var scene_idx: int = dock._asset_list.add_item("Cube")
	dock._asset_list.set_item_metadata(scene_idx, "res://prefabs/primitives/prim_cube_1m.tscn")
	var mat_idx: int = dock._asset_list.add_item("BrickMat")
	dock._asset_list.set_item_metadata(mat_idx, "res://prefabs/materials/brick.tres")

	var emitted_paths: Array[String] = []
	dock.replace_selected_requested.connect(func(path: String) -> void: emitted_paths.append(path))

	dock._on_asset_list_item_clicked(mat_idx, Vector2.ZERO, MOUSE_BUTTON_RIGHT)
	var menu_item_idx: int = dock._asset_context_menu.get_item_index(
		MolotokDock._CONTEXT_MENU_REPLACE_SELECTED_ID
	)
	assert_true(
		dock._asset_context_menu.is_item_disabled(menu_item_idx),
		"Replace Selected must be disabled when right-clicking a material asset."
	)
	assert_true(
		dock._status_label.text.to_lower().contains("material"),
		"Right-clicking a material asset should show a clear dock status message."
	)

	dock._on_asset_list_item_clicked(scene_idx, Vector2.ZERO, MOUSE_BUTTON_RIGHT)
	assert_false(
		dock._asset_context_menu.is_item_disabled(menu_item_idx),
		"Replace Selected must be enabled when right-clicking a scene asset."
	)
	dock._on_asset_context_menu_id_pressed(MolotokDock._CONTEXT_MENU_REPLACE_SELECTED_ID)
	assert_eq(
		emitted_paths,
		["res://prefabs/primitives/prim_cube_1m.tscn"],
		"Choosing Replace Selected should emit replace_selected_requested with scene path."
	)


func _create_temp_prop_scene(temp_dir: String, stem: String) -> String:
	DirAccess.make_dir_recursive_absolute(temp_dir)
	var path: String = temp_dir.path_join("%s.tscn" % stem)
	var root: Node3D = Node3D.new()
	root.name = &"TempProp"
	var mesh_inst: MeshInstance3D = MeshInstance3D.new()
	mesh_inst.name = &"PropMesh"
	mesh_inst.mesh = BoxMesh.new()
	root.add_child(mesh_inst)
	mesh_inst.owner = root
	var packed: PackedScene = PackedScene.new()
	packed.pack(root)
	root.free()
	ResourceSaver.save(packed, path)
	return path


func _cleanup_temp_prefab(saved_path: String, temp_dir: String) -> void:
	if not saved_path.is_empty() and FileAccess.file_exists(saved_path):
		DirAccess.remove_absolute(saved_path)
	if not temp_dir.is_empty() and DirAccess.dir_exists_absolute(temp_dir):
		DirAccess.remove_absolute(temp_dir)
