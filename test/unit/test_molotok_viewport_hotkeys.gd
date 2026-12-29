## Split unit tests from test_molotok.gd for PR #338.
class_name TestMolotokViewportHotkeys
extends GutTest


## Verifies camera-aligned cardinal grid nudge vectors across Front, Top, Right, and angled views.
func test_grid_math_camera_nudge_vector() -> void:
	# Front view (Basis.IDENTITY: right=+X, up=+Y)
	assert_eq(
		MolotokGridMath.compute_camera_nudge_vector(Vector2(1.0, 0.0), Basis.IDENTITY, 0.5),
		Vector3(0.5, 0.0, 0.0),
		"Front view Shift+Right should nudge +X by grid step."
	)
	assert_eq(
		MolotokGridMath.compute_camera_nudge_vector(Vector2(-1.0, 0.0), Basis.IDENTITY, 0.5),
		Vector3(-0.5, 0.0, 0.0),
		"Front view Shift+Left should nudge -X by grid step."
	)
	assert_eq(
		MolotokGridMath.compute_camera_nudge_vector(Vector2(0.0, 1.0), Basis.IDENTITY, 0.5),
		Vector3(0.0, 0.5, 0.0),
		"Front view Shift+Up should nudge +Y by grid step."
	)
	assert_eq(
		MolotokGridMath.compute_camera_nudge_vector(Vector2(0.0, -1.0), Basis.IDENTITY, 0.5),
		Vector3(0.0, -0.5, 0.0),
		"Front view Shift+Down should nudge -Y by grid step."
	)

	# Top view (looking down -Y: right=+X, up=-Z)
	var top_basis: Basis = Basis(Vector3.RIGHT, Vector3.FORWARD, Vector3.UP)
	assert_eq(
		MolotokGridMath.compute_camera_nudge_vector(Vector2(0.0, 1.0), top_basis, 1.0),
		Vector3(0.0, 0.0, -1.0),
		"Top view Shift+Up should nudge -Z by grid step."
	)
	assert_eq(
		MolotokGridMath.compute_camera_nudge_vector(Vector2(0.0, -1.0), top_basis, 1.0),
		Vector3(0.0, 0.0, 1.0),
		"Top view Shift+Down should nudge +Z by grid step."
	)

	# Right view (looking along -X: right=-Z, up=+Y)
	var right_basis: Basis = Basis(Vector3.FORWARD, Vector3.UP, Vector3.RIGHT)
	assert_eq(
		MolotokGridMath.compute_camera_nudge_vector(Vector2(1.0, 0.0), right_basis, 0.25),
		Vector3(0.0, 0.0, -0.25),
		"Right view Shift+Right should nudge -Z by grid step."
	)

	# Angled perspective camera snaps to dominant cardinal axis
	var angled_basis: Basis = Basis.from_euler(Vector3(deg_to_rad(-20.0), deg_to_rad(25.0), 0.0))
	assert_eq(
		MolotokGridMath.compute_camera_nudge_vector(Vector2(1.0, 0.0), angled_basis, 2.0),
		Vector3(2.0, 0.0, 0.0),
		"Angled camera Shift+Right should snap to dominant +X axis."
	)

	# Guards
	assert_eq(
		MolotokGridMath.compute_camera_nudge_vector(Vector2.ZERO, Basis.IDENTITY, 0.5),
		Vector3.ZERO,
		"Zero screen direction should return Vector3.ZERO."
	)
	assert_eq(
		MolotokGridMath.compute_camera_nudge_vector(Vector2(1.0, 0.0), Basis.IDENTITY, 0.0),
		Vector3.ZERO,
		"Non-positive grid step should return Vector3.ZERO."
	)


## Verifies non-destructive isolation stack hides siblings, keeps ancestors, and restores cleanly.
func test_isolation_stack_and_restoration() -> void:
	var plugin_script: GDScript = (
		ResourceLoader.load("res://addons/molotok/editor/plugin.gd") as GDScript
	)
	assert_not_null(plugin_script, "Molotok plugin.gd should load as GDScript.")
	if plugin_script == null:
		return
	var stack_cls: GDScript = plugin_script.get(&"IsolationStack") as GDScript
	assert_not_null(stack_cls, "plugin.gd should expose IsolationStack inner class.")
	if stack_cls == null:
		return
	var stack: RefCounted = stack_cls.new() as RefCounted

	var scene_root: Node3D = Node3D.new()
	var group_a: Node3D = Node3D.new()
	var target_child: Node3D = Node3D.new()
	var target_grandchild: Node3D = Node3D.new()
	var sibling_b: Node3D = Node3D.new()
	var already_hidden: Node3D = Node3D.new()
	already_hidden.visible = false
	var temp_freed: Node3D = Node3D.new()

	scene_root.add_child(group_a)
	group_a.add_child(target_child)
	target_child.add_child(target_grandchild)
	scene_root.add_child(sibling_b)
	scene_root.add_child(already_hidden)
	scene_root.add_child(temp_freed)

	# Null root / empty selection guards
	assert_eq(
		stack.call(&"isolate_nodes", null, [target_child] as Array[Node]),
		0,
		"Null scene_root should be ignored."
	)
	assert_eq(
		stack.call(&"isolate_nodes", scene_root, [] as Array[Node]),
		0,
		"Empty selection should be ignored."
	)

	# Isolate target_child: keeps scene_root, group_a (ancestor), target_child, target_grandchild
	var hidden_count: int = stack.call(&"isolate_nodes", scene_root, [target_child] as Array[Node])
	assert_eq(hidden_count, 2, "Should hide visible sibling_b and temp_freed.")
	assert_true(scene_root.visible, "Scene root must remain visible.")
	assert_true(group_a.visible, "Ancestor group_a must remain visible.")
	assert_true(target_child.visible, "Selected target_child must remain visible.")
	assert_true(target_grandchild.visible, "Descendant target_grandchild must remain visible.")
	assert_false(sibling_b.visible, "Unselected sibling_b should be hidden.")
	assert_false(already_hidden.visible, "Pre-hidden node should remain hidden.")
	assert_false(temp_freed.visible, "Unselected temp_freed should be hidden.")

	# Hide selected node on top of isolation
	var hide_sel_count: int = stack.call(&"hide_nodes", [target_child] as Array[Node])
	assert_eq(hide_sel_count, 1, "hide_nodes should hide target_child.")
	assert_false(target_child.visible, "target_child should be hidden after hide_nodes.")

	# Free one hidden node before restoring to verify freed-node safety
	scene_root.remove_child(temp_freed)
	temp_freed.free()

	var restored_count: int = stack.call(&"unhide_all")
	assert_eq(restored_count, 3, "Should restore sibling_b, already_hidden, and target_child.")
	assert_true(sibling_b.visible, "sibling_b should be restored to visible.")
	assert_true(target_child.visible, "target_child should be restored to visible.")
	assert_false(
		already_hidden.visible, "already_hidden must preserve its original visible=false state."
	)
	assert_eq(
		stack.call(&"get_hidden_count"), 0, "Isolation stack should be empty after unhide_all."
	)

	scene_root.free()


## Verifies MolotokViewportController game view and wireframe overlay toggles restore on cleanup.
func test_viewport_controller_hotkey_state_and_cleanup() -> void:
	var ctrl: MolotokViewportController = MolotokViewportController.new()
	assert_false(ctrl.is_game_view_active(), "Game View should default to false.")
	assert_false(ctrl.is_wireframe_overlay_active(), "Wireframe overlay should default to false.")

	assert_true(ctrl.toggle_game_view(), "First toggle_game_view should enable Game View.")
	assert_true(ctrl.is_game_view_active(), "is_game_view_active should report true.")
	assert_true(
		ctrl.toggle_wireframe_overlay(),
		"First toggle_wireframe_overlay should enable wireframe overlay."
	)
	assert_true(
		ctrl.is_wireframe_overlay_active(), "is_wireframe_overlay_active should report true."
	)

	ctrl.cleanup()
	assert_false(ctrl.is_game_view_active(), "cleanup() should restore Game View to false.")
	assert_false(
		ctrl.is_wireframe_overlay_active(), "cleanup() should restore wireframe overlay to false."
	)
