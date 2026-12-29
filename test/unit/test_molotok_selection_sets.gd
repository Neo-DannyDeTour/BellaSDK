## Unit tests for Molotok Selection Sets, Select Similar, IsolationStack, and ExportPlugin.
class_name TestMolotokSelectionSets
extends GutTest


## Verifies CRUD operations, membership add/remove, flag toggles, and full Undo/Redo support.
func test_selection_sets_crud_and_undo_redo() -> void:
	var scene_root: Node3D = Node3D.new()
	add_child_autofree(scene_root)
	var wall_a: Node3D = Node3D.new()
	wall_a.name = &"WallA"
	var wall_b: Node3D = Node3D.new()
	wall_b.name = &"WallB"
	var roof_a: Node3D = Node3D.new()
	roof_a.name = &"RoofA"
	scene_root.add_child(wall_a)
	scene_root.add_child(wall_b)
	scene_root.add_child(roof_a)

	var ur: UndoRedo = UndoRedo.new()
	var set_id: String = MolotokSelectionSets.create_set(
		scene_root, "Walls", [wall_a] as Array[Node], ur
	)
	assert_false(set_id.is_empty(), "create_set should return a non-empty ID.")
	assert_eq(MolotokSelectionSets.get_sets(scene_root).size(), 1, "Scene should store 1 set.")
	assert_eq(
		MolotokSelectionSets.get_set_members(scene_root, set_id).size(),
		1,
		"New set should contain WallA."
	)

	# Undo / Redo create_set
	ur.undo()
	assert_eq(MolotokSelectionSets.get_sets(scene_root).size(), 0, "Undo create removes set.")
	assert_false(
		wall_a.has_meta(MolotokSelectionSets.NODE_SET_IDS_META_KEY),
		"Undo create clears node membership metadata."
	)
	ur.redo()
	assert_eq(MolotokSelectionSets.get_sets(scene_root).size(), 1, "Redo create restores set.")
	assert_eq(MolotokSelectionSets.get_set_members(scene_root, set_id).size(), 1)

	# Add second node + Undo / Redo
	var added: int = MolotokSelectionSets.add_nodes_to_set(
		scene_root, set_id, [wall_a, wall_b] as Array[Node], ur
	)
	assert_eq(added, 1, "Only WallB should be newly added.")
	assert_eq(MolotokSelectionSets.get_set_members(scene_root, set_id).size(), 2)
	ur.undo()
	assert_eq(MolotokSelectionSets.get_set_members(scene_root, set_id).size(), 1)
	ur.redo()
	assert_eq(MolotokSelectionSets.get_set_members(scene_root, set_id).size(), 2)

	# Rename + Undo / Redo
	assert_true(MolotokSelectionSets.rename_set(scene_root, set_id, "Exterior Walls", ur))
	assert_eq(
		str(MolotokSelectionSets.get_set_by_id(scene_root, set_id).get("name", "")),
		"Exterior Walls"
	)
	ur.undo()
	assert_eq(str(MolotokSelectionSets.get_set_by_id(scene_root, set_id).get("name", "")), "Walls")
	ur.redo()
	assert_eq(
		str(MolotokSelectionSets.get_set_by_id(scene_root, set_id).get("name", "")),
		"Exterior Walls"
	)

	# Toggle visible=false, locked=true, exclude_from_export=true + Undo / Redo
	assert_true(MolotokSelectionSets.set_flag(scene_root, set_id, "visible", false, ur))
	assert_false(wall_a.visible, "Hiding set should hide WallA.")
	assert_false(wall_b.visible, "Hiding set should hide WallB.")
	ur.undo()
	assert_true(wall_a.visible, "Undo hide should restore WallA visibility.")
	ur.redo()
	assert_false(wall_a.visible, "Redo hide should hide WallA again.")

	assert_true(MolotokSelectionSets.set_flag(scene_root, set_id, "locked", true, ur))
	assert_true(
		MolotokSelectionSets.is_node_locked(wall_a, scene_root),
		"Locking set should lock WallA via _edit_lock_."
	)
	assert_true(
		wall_a.has_meta(MolotokSelectionSets.GODOT_LOCK_META_KEY),
		"Locking set must sync Godot native _edit_lock_ metadata."
	)
	ur.undo()
	assert_false(
		wall_a.has_meta(MolotokSelectionSets.GODOT_LOCK_META_KEY),
		"Undo lock should remove _edit_lock_ metadata."
	)
	ur.redo()
	assert_true(wall_a.has_meta(MolotokSelectionSets.GODOT_LOCK_META_KEY))

	assert_true(MolotokSelectionSets.set_flag(scene_root, set_id, "exclude_from_export", true, ur))
	assert_true(MolotokSelectionSets.is_node_excluded_from_export(scene_root, wall_a))

	# Remove WallB from hidden+locked set restores WallB visibility and removes lock
	var removed: int = MolotokSelectionSets.remove_nodes_from_set(
		scene_root, set_id, [wall_b] as Array[Node], ur
	)
	assert_eq(removed, 1, "WallB should be removed from set.")
	assert_true(wall_b.visible, "Removing WallB from hidden set should restore visibility.")
	assert_false(
		wall_b.has_meta(MolotokSelectionSets.GODOT_LOCK_META_KEY),
		"Removing WallB from locked set should clear _edit_lock_."
	)

	# Delete set restores remaining member visibility/lock and supports Undo
	assert_true(MolotokSelectionSets.delete_set(scene_root, set_id, ur))
	assert_eq(MolotokSelectionSets.get_sets(scene_root).size(), 0)
	assert_true(wall_a.visible, "Deleting hidden set should restore WallA visibility.")
	assert_false(
		wall_a.has_meta(MolotokSelectionSets.GODOT_LOCK_META_KEY),
		"Deleting locked set should clear WallA _edit_lock_."
	)
	ur.undo()
	assert_eq(MolotokSelectionSets.get_sets(scene_root).size(), 1, "Undo delete restores set.")
	assert_false(wall_a.visible, "Undo delete restores WallA hidden state.")
	assert_true(
		wall_a.has_meta(MolotokSelectionSets.GODOT_LOCK_META_KEY),
		"Undo delete restores WallA _edit_lock_."
	)


## Verifies saving and reopening a .tscn preserves sets, counts, visibility, lock, and exclusion.
func test_selection_sets_tscn_persistence_round_trip() -> void:
	var save_path: String = "user://test_molotok_selection_sets_roundtrip.tscn"
	var scene_root: Node3D = Node3D.new()
	scene_root.name = &"LevelRoot"
	var roof: Node3D = Node3D.new()
	roof.name = &"RoofBrush"
	var wall: Node3D = Node3D.new()
	wall.name = &"ExteriorWall"
	var blockout: Node3D = Node3D.new()
	blockout.name = &"RefBlockout"
	scene_root.add_child(roof)
	scene_root.add_child(wall)
	scene_root.add_child(blockout)
	roof.owner = scene_root
	wall.owner = scene_root
	blockout.owner = scene_root

	var roof_id: String = MolotokSelectionSets.create_set(
		scene_root, "Roofs", [roof] as Array[Node]
	)
	var wall_id: String = MolotokSelectionSets.create_set(
		scene_root, "Walls", [wall] as Array[Node]
	)
	var ref_id: String = MolotokSelectionSets.create_set(
		scene_root, "Blockout", [blockout] as Array[Node]
	)
	MolotokSelectionSets.set_flag(scene_root, roof_id, "visible", false)
	MolotokSelectionSets.set_flag(scene_root, wall_id, "locked", true)
	MolotokSelectionSets.set_flag(scene_root, ref_id, "exclude_from_export", true)

	var packed: PackedScene = PackedScene.new()
	assert_eq(packed.pack(scene_root), OK, "Scene should pack cleanly.")
	assert_eq(ResourceSaver.save(packed, save_path), OK, "Packed scene should save to .tscn.")
	scene_root.free()

	var reloaded_packed: PackedScene = (
		ResourceLoader.load(save_path, "", ResourceLoader.CACHE_MODE_REPLACE) as PackedScene
	)
	assert_not_null(reloaded_packed, "Saved .tscn should reload cleanly.")
	if reloaded_packed != null:
		var loaded_root: Node3D = reloaded_packed.instantiate() as Node3D
		add_child_autofree(loaded_root)
		var sets: Array[Dictionary] = MolotokSelectionSets.get_sets(loaded_root)
		assert_eq(sets.size(), 3, "All 3 Selection Sets should persist across .tscn save/reload.")

		var counts: Dictionary = MolotokSelectionSets.get_set_member_counts(loaded_root)
		assert_eq(int(counts.get(roof_id, 0)), 1, "Roofs member count should persist.")
		assert_eq(int(counts.get(wall_id, 0)), 1, "Walls member count should persist.")
		assert_eq(int(counts.get(ref_id, 0)), 1, "Blockout member count should persist.")

		var roof_dict: Dictionary = MolotokSelectionSets.get_set_by_id(loaded_root, roof_id)
		var wall_dict: Dictionary = MolotokSelectionSets.get_set_by_id(loaded_root, wall_id)
		var ref_dict: Dictionary = MolotokSelectionSets.get_set_by_id(loaded_root, ref_id)
		assert_false(bool(roof_dict.get("visible", true)), "Roofs visible=false should persist.")
		assert_true(bool(wall_dict.get("locked", false)), "Walls locked=true should persist.")
		assert_true(
			bool(ref_dict.get("exclude_from_export", false)),
			"Blockout exclude_from_export=true should persist."
		)

		var loaded_roof: Node3D = loaded_root.get_node_or_null("RoofBrush") as Node3D
		var loaded_wall: Node3D = loaded_root.get_node_or_null("ExteriorWall") as Node3D
		assert_not_null(loaded_roof)
		assert_not_null(loaded_wall)
		if loaded_roof != null:
			assert_false(loaded_roof.visible, "Reloaded RoofBrush should stay hidden.")
		if loaded_wall != null:
			assert_true(
				loaded_wall.has_meta(MolotokSelectionSets.GODOT_LOCK_META_KEY),
				"Reloaded ExteriorWall should preserve _edit_lock_."
			)

	if FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))


## Verifies renaming, reparenting, or duplicating a member node preserves Selection Set membership.
func test_selection_sets_survive_rename_reparent_and_duplicate() -> void:
	var scene_root: Node3D = Node3D.new()
	add_child_autofree(scene_root)
	var folder: Node3D = Node3D.new()
	folder.name = &"RoomFolder"
	var prop: Node3D = Node3D.new()
	prop.name = &"CrateOriginal"
	scene_root.add_child(folder)
	scene_root.add_child(prop)

	var set_id: String = MolotokSelectionSets.create_set(scene_root, "Props", [prop] as Array[Node])

	# Rename
	prop.name = &"CrateRenamed"
	assert_eq(
		MolotokSelectionSets.get_set_members(scene_root, set_id).size(),
		1,
		"Renaming a member must preserve membership."
	)

	# Reparent
	scene_root.remove_child(prop)
	folder.add_child(prop)
	assert_eq(
		MolotokSelectionSets.get_set_members(scene_root, set_id).size(),
		1,
		"Reparenting a member must preserve membership."
	)

	# Duplicate
	var dup: Node3D = prop.duplicate() as Node3D
	dup.name = &"CrateCopy"
	folder.add_child(dup)
	assert_eq(
		MolotokSelectionSets.get_set_members(scene_root, set_id).size(),
		2,
		"Duplicating a member must preserve membership on the duplicate."
	)

	# Toggling visibility affects both original and duplicate
	MolotokSelectionSets.set_flag(scene_root, set_id, "visible", false)
	assert_false(prop.visible, "Original reparented member should hide.")
	assert_false(dup.visible, "Duplicated member should hide.")


## Verifies overlapping sets keep nodes hidden/locked until all hiding/locking sets clear.
func test_selection_sets_overlapping_visibility_and_lock() -> void:
	var scene_root: Node3D = Node3D.new()
	add_child_autofree(scene_root)
	var shared: Node3D = Node3D.new()
	scene_root.add_child(shared)

	var set_a: String = MolotokSelectionSets.create_set(scene_root, "SetA", [shared] as Array[Node])
	var set_b: String = MolotokSelectionSets.create_set(scene_root, "SetB", [shared] as Array[Node])

	MolotokSelectionSets.set_flag(scene_root, set_a, "visible", false)
	MolotokSelectionSets.set_flag(scene_root, set_b, "visible", false)
	MolotokSelectionSets.set_flag(scene_root, set_a, "visible", true)
	assert_false(
		shared.visible, "Node in two hidden sets must stay hidden when only one set is shown."
	)
	MolotokSelectionSets.set_flag(scene_root, set_b, "visible", true)
	assert_true(shared.visible, "Node should become visible once all sets are visible.")

	MolotokSelectionSets.set_flag(scene_root, set_a, "locked", true)
	MolotokSelectionSets.set_flag(scene_root, set_b, "locked", true)
	MolotokSelectionSets.set_flag(scene_root, set_a, "locked", false)
	assert_true(
		shared.has_meta(MolotokSelectionSets.GODOT_LOCK_META_KEY),
		"Node in two locked sets must stay locked until both unlock."
	)
	MolotokSelectionSets.set_flag(scene_root, set_b, "locked", false)
	assert_false(
		shared.has_meta(MolotokSelectionSets.GODOT_LOCK_META_KEY),
		"Node should unlock once all locking sets unlock."
	)


## Verifies IsolationStack (Ctrl+H then U) restores unhidden geometry and keeps hidden sets hidden.
func test_isolation_stack_respects_hidden_selection_sets() -> void:
	var plugin_script: GDScript = ResourceLoader.load("res://addons/molotok/plugin.gd") as GDScript
	assert_not_null(plugin_script, "plugin.gd should load.")
	if plugin_script == null:
		return
	var stack_cls: GDScript = plugin_script.get(&"IsolationStack") as GDScript
	assert_not_null(stack_cls, "plugin.gd should expose IsolationStack.")
	if stack_cls == null:
		return
	var stack: RefCounted = stack_cls.new() as RefCounted

	var scene_root: Node3D = Node3D.new()
	add_child_autofree(scene_root)
	var doorway: Node3D = Node3D.new()
	var wall: Node3D = Node3D.new()
	var roof: Node3D = Node3D.new()
	scene_root.add_child(doorway)
	scene_root.add_child(wall)
	scene_root.add_child(roof)

	var roof_set: String = MolotokSelectionSets.create_set(
		scene_root, "Roofs", [roof] as Array[Node]
	)
	var wall_set: String = MolotokSelectionSets.create_set(
		scene_root, "Walls", [wall] as Array[Node]
	)
	MolotokSelectionSets.set_flag(scene_root, roof_set, "visible", false)
	assert_false(roof.visible, "Roof should start hidden via Roofs set.")

	# Isolate doorway (Ctrl+H)
	stack.call(&"isolate_nodes", scene_root, [doorway] as Array[Node])
	assert_true(doorway.visible, "Isolated doorway stays visible.")
	assert_false(wall.visible, "Non-isolated wall should be hidden during isolation.")
	assert_false(roof.visible, "Roof stays hidden during isolation.")

	# Unhide All (U)
	stack.call(&"unhide_all", scene_root)
	assert_true(doorway.visible, "Doorway stays visible after Unhide All.")
	assert_true(wall.visible, "Unhidden Walls set member should be restored by Unhide All.")
	assert_false(roof.visible, "Hidden Roofs set member must remain invisible after Unhide All.")

	# Also test hiding Walls set while isolated -> Unhide All keeps Walls hidden
	stack.call(&"isolate_nodes", scene_root, [doorway] as Array[Node])
	MolotokSelectionSets.set_flag(scene_root, wall_set, "visible", false)
	stack.call(&"unhide_all", scene_root)
	assert_false(wall.visible, "Set hidden during isolation must stay hidden after Unhide All.")


## Verifies Select Similar matches prefabs, MeshInstance3D meshes, and MolotokBrush materials,
## skipping hidden and locked nodes, and pairs cleanly with batch Replace Selected.
func test_select_similar_matching_and_batch_replace() -> void:
	var test_dir: String = "user://test_molotok_select_similar"
	var crate_a_path: String = _create_temp_scene(test_dir, "crate_old")
	var crate_b_path: String = _create_temp_scene(test_dir, "crate_new")
	var barrel_path: String = _create_temp_scene(test_dir, "barrel_prop")

	var crate_a_packed: PackedScene = (
		ResourceLoader.load(crate_a_path, "", ResourceLoader.CACHE_MODE_REPLACE) as PackedScene
	)
	var barrel_packed: PackedScene = (
		ResourceLoader.load(barrel_path, "", ResourceLoader.CACHE_MODE_REPLACE) as PackedScene
	)
	assert_not_null(crate_a_packed)
	assert_not_null(barrel_packed)
	if crate_a_packed == null or barrel_packed == null:
		return

	var scene_root: Node3D = Node3D.new()
	add_child_autofree(scene_root)

	var c1: Node3D = crate_a_packed.instantiate() as Node3D
	c1.name = &"Crate1"
	var c2: Node3D = crate_a_packed.instantiate() as Node3D
	c2.name = &"Crate2"
	var c_hidden: Node3D = crate_a_packed.instantiate() as Node3D
	c_hidden.name = &"CrateHidden"
	c_hidden.visible = false
	var c_locked: Node3D = crate_a_packed.instantiate() as Node3D
	c_locked.name = &"CrateLocked"
	c_locked.set_meta(MolotokSelectionSets.GODOT_LOCK_META_KEY, true)
	var barrel: Node3D = barrel_packed.instantiate() as Node3D
	barrel.name = &"Barrel1"

	for n: Node3D in [c1, c2, c_hidden, c_locked, barrel]:
		scene_root.add_child(n)
		n.owner = scene_root

	# 1. Prefab scene_file_path matching
	var prefab_matches: Array[Node3D] = MolotokSelectionSets.find_similar_nodes(
		scene_root, [c1] as Array[Node]
	)
	assert_eq(prefab_matches.size(), 2, "Should select only the 2 visible, unlocked crates.")
	assert_true(prefab_matches.has(c1), "Should include seed Crate1.")
	assert_true(prefab_matches.has(c2), "Should include matching Crate2.")
	assert_false(prefab_matches.has(c_hidden), "Must skip hidden CrateHidden.")
	assert_false(prefab_matches.has(c_locked), "Must skip locked CrateLocked.")
	assert_false(prefab_matches.has(barrel), "Must not match different prefab Barrel1.")

	# Batch Replace Selected on matched crates
	var placer: MolotokPlacer = MolotokPlacer.new()
	var replace_targets: Array[Node] = []
	for m: Node3D in prefab_matches:
		replace_targets.append(m)
	var rep_res: Dictionary = placer.replace_nodes_with_scene(
		replace_targets, crate_b_path, scene_root, null, null
	)
	assert_true(bool(rep_res.get("ok", false)), "Batch replace of Select Similar matches succeeds.")
	assert_eq(int(rep_res.get("count", 0)), 2, "Should replace both matched crates.")
	assert_eq(c_locked.scene_file_path, crate_a_path, "Locked crate must remain untouched.")
	for replaced_old: Node3D in [c1, c2]:
		if is_instance_valid(replaced_old) and not replaced_old.is_inside_tree():
			replaced_old.free()

	# 2. MeshInstance3D.mesh matching
	var shared_mesh: BoxMesh = BoxMesh.new()
	var other_mesh: SphereMesh = SphereMesh.new()
	var mi1: MeshInstance3D = MeshInstance3D.new()
	mi1.mesh = shared_mesh
	var mi2: MeshInstance3D = MeshInstance3D.new()
	mi2.mesh = shared_mesh
	var mi_locked: MeshInstance3D = MeshInstance3D.new()
	mi_locked.mesh = shared_mesh
	var mi_other: MeshInstance3D = MeshInstance3D.new()
	mi_other.mesh = other_mesh
	scene_root.add_child(mi1)
	scene_root.add_child(mi2)
	scene_root.add_child(mi_locked)
	scene_root.add_child(mi_other)
	var lock_set: String = MolotokSelectionSets.create_set(
		scene_root, "LockedMeshes", [mi_locked] as Array[Node]
	)
	MolotokSelectionSets.set_flag(scene_root, lock_set, "locked", true)

	var mesh_matches: Array[Node3D] = MolotokSelectionSets.find_similar_nodes(
		scene_root, [mi1] as Array[Node]
	)
	assert_eq(mesh_matches.size(), 2, "Should select the 2 visible, unlocked matching meshes.")
	assert_true(mesh_matches.has(mi1))
	assert_true(mesh_matches.has(mi2))
	assert_false(mesh_matches.has(mi_locked), "Must skip mesh locked by Selection Set.")
	assert_false(mesh_matches.has(mi_other), "Must not match different mesh.")

	# 3. MolotokBrush primary material matching
	var mat_brick: StandardMaterial3D = StandardMaterial3D.new()
	mat_brick.albedo_color = Color(0.8, 0.2, 0.2)
	var mat_stone: StandardMaterial3D = StandardMaterial3D.new()
	mat_stone.albedo_color = Color(0.4, 0.4, 0.4)

	var b1: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	b1.brush_material = mat_brick
	var b2: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 1.0, "height": 3.0, "depth": 1.0}
	)
	b2.brush_material = mat_brick
	var b_hidden: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 1.0, "height": 1.0, "depth": 1.0}
	)
	b_hidden.brush_material = mat_brick
	var b_other: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	b_other.brush_material = mat_stone

	for b: MolotokBrush in [b1, b2, b_hidden, b_other]:
		scene_root.add_child(b)
	var hidden_set: String = MolotokSelectionSets.create_set(
		scene_root, "HiddenBrushes", [b_hidden] as Array[Node]
	)
	MolotokSelectionSets.set_flag(scene_root, hidden_set, "visible", false)

	var brush_matches: Array[Node3D] = MolotokSelectionSets.find_similar_nodes(
		scene_root, [b1] as Array[Node]
	)
	assert_eq(brush_matches.size(), 2, "Should select both visible, unlocked brick brushes.")
	assert_true(brush_matches.has(b1))
	assert_true(brush_matches.has(b2))
	assert_false(brush_matches.has(b_hidden), "Must skip brush hidden by Selection Set.")
	assert_false(brush_matches.has(b_other), "Must not match brush with different material.")

	_cleanup_temp_dir(test_dir, [crate_a_path, crate_b_path, barrel_path])


## Verifies select_similar shortcut registration (Ctrl+Alt+O), persistence, and idle resolution.
func test_select_similar_shortcut_registration_and_idle_resolution() -> void:
	assert_has(
		MolotokShortcuts.ACTION_ORDER,
		&"select_similar",
		"ACTION_ORDER should register select_similar."
	)
	var shortcuts: MolotokShortcuts = MolotokShortcuts.new()
	assert_eq(
		shortcuts.format_shortcut(&"select_similar"),
		"Ctrl+Alt+O",
		"Default select_similar shortcut should be Ctrl+Alt+O."
	)
	var ev: InputEventKey = InputEventKey.new()
	ev.keycode = KEY_O
	ev.ctrl_pressed = true
	ev.alt_pressed = true
	ev.pressed = true
	assert_true(
		shortcuts.matches_event(&"select_similar", ev),
		"Ctrl+Alt+O key event should match select_similar."
	)

	var plugin_script: GDScript = ResourceLoader.load("res://addons/molotok/plugin.gd") as GDScript
	assert_not_null(plugin_script)
	if plugin_script != null:
		var brush_tool: MolotokBrushTool = MolotokBrushTool.new()
		var pipe_tool: MolotokPipeTool = MolotokPipeTool.new()
		var placer: MolotokPlacer = MolotokPlacer.new()
		var resolved: StringName = StringName(
			plugin_script.call(
				&"resolve_shortcut_action", shortcuts, ev, brush_tool, pipe_tool, placer, null
			)
		)
		assert_eq(
			resolved,
			&"select_similar",
			"Ctrl+Alt+O should resolve to select_similar even when Molotok is idle."
		)


## Verifies MolotokDock Selection Sets tab, row toggles, signals, and Select Similar button.
func test_dock_selection_sets_tab_and_select_similar_button() -> void:
	var dock: MolotokDock = MolotokDock.new()
	add_child_autofree(dock)
	watch_signals(dock)

	assert_not_null(dock._content_tabs, "Dock should create a TabContainer for Prefabs and Sets.")
	assert_eq(dock._content_tabs.get_tab_count(), 2, "Dock should have Prefabs and Selection Sets.")
	assert_eq(dock._content_tabs.get_tab_title(0), "Prefabs")
	assert_eq(dock._content_tabs.get_tab_title(1), "Selection Sets")
	assert_not_null(dock._select_similar_btn, "Dock toolbar should include Select Similar button.")

	var shortcuts: MolotokShortcuts = MolotokShortcuts.new()
	dock.update_shortcut_tooltips(shortcuts)
	assert_true(
		dock._select_similar_btn.tooltip_text.contains("Ctrl+Alt+O"),
		"Select Similar tooltip should display live Ctrl+Alt+O binding."
	)
	dock._select_similar_btn.pressed.emit()
	assert_signal_emitted(dock, "select_similar_requested")

	# Populate Selection Sets UI
	var sets_data: Array[Dictionary] = [
		{
			"id": "set_roofs",
			"name": "Roofs",
			"visible": true,
			"locked": false,
			"exclude_from_export": false,
		},
	]
	dock.set_selection_sets_ui(sets_data, {"set_roofs": 3})
	assert_eq(dock.get_active_selection_set_id(), "set_roofs")
	assert_false(dock._add_to_set_btn.disabled, "Action buttons should enable when a set exists.")

	dock._set_name_edit.text = "Trim"
	dock._create_set_btn.pressed.emit()
	assert_signal_emitted_with_parameters(dock, "selection_set_create_requested", ["Trim"])

	dock._add_to_set_btn.pressed.emit()
	assert_signal_emitted_with_parameters(
		dock, "selection_set_add_selected_requested", ["set_roofs"]
	)

	dock._remove_from_set_btn.pressed.emit()
	assert_signal_emitted_with_parameters(
		dock, "selection_set_remove_selected_requested", ["set_roofs"]
	)

	dock._select_set_btn.pressed.emit()
	assert_signal_emitted_with_parameters(
		dock, "selection_set_select_members_requested", ["set_roofs"]
	)

	var row_ctrls: Dictionary = dock._selection_set_row_controls["set_roofs"] as Dictionary
	var show_check: CheckBox = row_ctrls["show_check"] as CheckBox
	var lock_check: CheckBox = row_ctrls["lock_check"] as CheckBox
	var exclude_check: CheckBox = row_ctrls["exclude_check"] as CheckBox
	show_check.button_pressed = false
	assert_signal_emitted_with_parameters(
		dock, "selection_set_flag_toggled", ["set_roofs", "visible", false]
	)
	lock_check.button_pressed = true
	assert_signal_emitted_with_parameters(
		dock, "selection_set_flag_toggled", ["set_roofs", "locked", true]
	)
	exclude_check.button_pressed = true
	assert_signal_emitted_with_parameters(
		dock, "selection_set_flag_toggled", ["set_roofs", "exclude_from_export", true]
	)

	dock._delete_set_btn.pressed.emit()
	assert_signal_emitted_with_parameters(dock, "selection_set_delete_requested", ["set_roofs"])


## Verifies MolotokExportPlugin strips excluded nodes on export without editing source .tscn.
func test_export_plugin_strips_excluded_nodes_without_altering_source() -> void:
	var save_path: String = "user://test_molotok_export_exclusion.tscn"
	var scene_root: Node3D = Node3D.new()
	scene_root.name = &"ExportTestLevel"
	var keep_node: Node3D = Node3D.new()
	keep_node.name = &"KeepFloor"
	var blockout: Node3D = Node3D.new()
	blockout.name = &"BlockoutGuide"
	var blockout_child: Node3D = Node3D.new()
	blockout_child.name = &"BlockoutChild"
	blockout.add_child(blockout_child)
	scene_root.add_child(keep_node)
	scene_root.add_child(blockout)
	keep_node.owner = scene_root
	blockout.owner = scene_root
	blockout_child.owner = scene_root

	var ref_set: String = MolotokSelectionSets.create_set(
		scene_root, "RefBlockout", [blockout] as Array[Node]
	)
	MolotokSelectionSets.set_flag(scene_root, ref_set, "exclude_from_export", true)

	var packed: PackedScene = PackedScene.new()
	assert_eq(packed.pack(scene_root), OK)
	assert_eq(ResourceSaver.save(packed, save_path), OK)
	scene_root.free()

	# Verify EditorExportPlugin script defines required virtual hooks
	var export_script: GDScript = (
		ResourceLoader.load("res://addons/molotok/molotok_export_plugin.gd") as GDScript
	)
	assert_not_null(export_script, "MolotokExportPlugin script should load.")
	if export_script != null:
		var method_names: Array[String] = []
		for method_info: Dictionary in export_script.get_script_method_list():
			method_names.append(str(method_info.get("name", "")))
		assert_has(method_names, "_get_name", "Export plugin must implement _get_name.")
		assert_has(
			method_names,
			"_begin_customize_scenes",
			"Export plugin must implement _begin_customize_scenes."
		)
		assert_has(
			method_names, "_customize_scene", "Export plugin must implement _customize_scene."
		)

	# Simulate export customization on an instantiated export copy
	var reloaded: PackedScene = (
		ResourceLoader.load(save_path, "", ResourceLoader.CACHE_MODE_REPLACE) as PackedScene
	)
	assert_not_null(reloaded)
	if reloaded != null:
		var export_copy: Node3D = reloaded.instantiate() as Node3D
		var customized: Node = MolotokExportPlugin.customize_scene_for_export(export_copy)
		assert_not_null(customized.get_node_or_null("KeepFloor"), "Non-excluded node must stay.")
		assert_null(
			customized.get_node_or_null("BlockoutGuide"),
			"Excluded Selection Set node must be stripped during export."
		)
		customized.free()

		# Reload source .tscn again to confirm source file was NOT altered
		var source_check: PackedScene = (
			ResourceLoader.load(save_path, "", ResourceLoader.CACHE_MODE_REPLACE) as PackedScene
		)
		var source_inst: Node3D = source_check.instantiate() as Node3D
		assert_not_null(
			source_inst.get_node_or_null("BlockoutGuide"),
			"Source .tscn must keep excluded nodes intact in the editor."
		)
		source_inst.free()

	if FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))


func _create_temp_scene(dir_path: String, file_stem: String) -> String:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path))
	var root: Node3D = Node3D.new()
	root.name = StringName(file_stem.to_pascal_case())
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = &"Mesh"
	mi.mesh = BoxMesh.new()
	root.add_child(mi)
	mi.owner = root
	var packed: PackedScene = PackedScene.new()
	packed.pack(root)
	var out_path: String = "%s/%s.tscn" % [dir_path, file_stem]
	ResourceSaver.save(packed, out_path)
	root.free()
	return out_path


func _cleanup_temp_dir(dir_path: String, files: Array[String]) -> void:
	for f: String in files:
		if FileAccess.file_exists(f):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(f))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir_path))
