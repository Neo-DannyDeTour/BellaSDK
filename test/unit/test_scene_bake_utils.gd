## Unit tests for SceneBakeUtils shared scene baking helpers:
## NodePath capture/remapping, descendant/owner recursion, sub-scene persistent
## signal stripping, procedural CSG detection, and CSG replacement.
class_name TestSceneBakeUtils
extends GutTest

const TEMP_DIR_PATH: String = "user://test_scene_bake_utils_tmp/"


## Helper node exposing single and array NodePath properties for capture/restore tests.
class MockLinkHolder:
	extends Node3D

	@export var target_path: NodePath = NodePath("")
	@export var target_paths: Array[NodePath] = []


## Helper node emitting a signal and providing a receiver method for signal-stripping tests.
class MockSignalNode:
	extends Node

	signal activated

	func _on_activated() -> void:
		pass


## Helper CSGBox3D subclass for testing non-procedural script rejection.
class MockCustomCsg:
	extends CSGBox3D


func after_each() -> void:
	_remove_temp_dir()


func _ensure_temp_dir() -> void:
	var abs_dir: String = ProjectSettings.globalize_path(TEMP_DIR_PATH)
	if not DirAccess.dir_exists_absolute(abs_dir):
		DirAccess.make_dir_recursive_absolute(abs_dir)


func _remove_temp_dir() -> void:
	var abs_dir: String = ProjectSettings.globalize_path(TEMP_DIR_PATH)
	if not DirAccess.dir_exists_absolute(abs_dir):
		return
	var dir: DirAccess = DirAccess.open(abs_dir)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while not entry.is_empty():
		if not dir.current_is_dir():
			dir.remove(entry)
		entry = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(abs_dir)


func _make_unit_box_mesh() -> ArrayMesh:
	var box: BoxMesh = BoxMesh.new()
	var arr_mesh: ArrayMesh = ArrayMesh.new()
	arr_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, box.get_mesh_arrays())
	return arr_mesh


## Verifies is_procedural_csg identifies listed procedural scripts and rejects static CSGs.
func test_is_procedural_csg_detection() -> void:
	assert_false(SceneBakeUtils.is_procedural_csg(null), "Null CSG must return false.")

	var plain_csg: CSGBox3D = CSGBox3D.new()
	add_child_autofree(plain_csg)
	assert_false(
		SceneBakeUtils.is_procedural_csg(plain_csg), "Unscripted CSGBox3D is not procedural."
	)

	var custom_csg: MockCustomCsg = MockCustomCsg.new()
	add_child_autofree(custom_csg)
	assert_false(
		SceneBakeUtils.is_procedural_csg(custom_csg), "Non-procedural CSG script must return false."
	)

	var monkey_script: GDScript = (
		ResourceLoader.load("res://environment/procedural_monkey_bars.gd") as GDScript
	)
	assert_not_null(monkey_script, "procedural_monkey_bars.gd should load.")
	var monkey_csg: CSGBox3D = CSGBox3D.new()
	monkey_csg.set_script(monkey_script)
	add_child_autofree(monkey_csg)
	assert_true(
		SceneBakeUtils.is_procedural_csg(monkey_csg),
		"CSG running procedural_monkey_bars.gd must be detected as procedural."
	)

	var ladder_script: GDScript = (
		ResourceLoader.load("res://interactables/procedural_ladder.gd") as GDScript
	)
	assert_not_null(ladder_script, "procedural_ladder.gd should load.")
	var ladder_csg: CSGCombiner3D = CSGCombiner3D.new()
	ladder_csg.set_script(ladder_script)
	add_child_autofree(ladder_csg)
	assert_true(
		SceneBakeUtils.is_procedural_csg(ladder_csg),
		"CSG running procedural_ladder.gd must be detected as procedural."
	)


## Verifies get_all_descendants returns every nested descendant without including the root.
func test_get_all_descendants_recursive() -> void:
	var root: Node3D = Node3D.new()
	root.name = "Root"
	add_child_autofree(root)

	var child_a: Node3D = Node3D.new()
	child_a.name = "ChildA"
	root.add_child(child_a)

	var grandchild: Node3D = Node3D.new()
	grandchild.name = "Grandchild"
	child_a.add_child(grandchild)

	var child_b: Node3D = Node3D.new()
	child_b.name = "ChildB"
	root.add_child(child_b)

	var descendants: Array[Node] = SceneBakeUtils.get_all_descendants(root)
	assert_eq(descendants.size(), 3, "Should collect all 3 descendants.")
	assert_eq(descendants[0], child_a, "First descendant should be ChildA.")
	assert_eq(descendants[1], grandchild, "Second descendant should be Grandchild.")
	assert_eq(descendants[2], child_b, "Third descendant should be ChildB.")
	assert_eq(
		SceneBakeUtils.get_all_descendants(child_b).size(),
		0,
		"Leaf node should have zero descendants."
	)


## Verifies set_owner_recursive assigns owner recursively and stops at instanced sub-scenes.
func test_set_owner_recursive_respects_subscene_boundary() -> void:
	var root: Node3D = Node3D.new()
	root.name = "SceneRoot"
	add_child_autofree(root)

	var container: Node3D = Node3D.new()
	container.name = "Container"
	root.add_child(container)

	var local_child: Node3D = Node3D.new()
	local_child.name = "LocalChild"
	container.add_child(local_child)

	var subscene: Node3D = Node3D.new()
	subscene.name = "InstancedSubscene"
	subscene.scene_file_path = "res://fake_subscene.tscn"
	container.add_child(subscene)

	var subscene_internal: Node3D = Node3D.new()
	subscene_internal.name = "SubsceneInternal"
	subscene.add_child(subscene_internal)
	subscene_internal.owner = subscene

	SceneBakeUtils.set_owner_recursive(container, root)

	assert_eq(container.owner, root, "Container owner should be set to root.")
	assert_eq(local_child.owner, root, "Local child owner should be set to root.")
	assert_eq(subscene.owner, root, "Instanced sub-scene root owner should be set to root.")
	assert_eq(
		subscene_internal.owner,
		subscene,
		"Internal child of instanced sub-scene must retain its own sub-scene owner."
	)


## Verifies NodePath capture and restoration across reparenting, replaced_map remapping,
## AnimationPlayer.root_node exclusion, and detached-source guarding.
func test_capture_and_restore_nodepath_references() -> void:
	var root: Node3D = Node3D.new()
	root.name = "LevelRoot"
	add_child_autofree(root)

	var holder: MockLinkHolder = MockLinkHolder.new()
	holder.name = "Holder"
	root.add_child(holder)

	var old_target: Node3D = Node3D.new()
	old_target.name = "TargetNode"
	root.add_child(old_target)

	var sibling_target: Node3D = Node3D.new()
	sibling_target.name = "SiblingTarget"
	root.add_child(sibling_target)

	var detached_holder: MockLinkHolder = MockLinkHolder.new()
	detached_holder.name = "DetachedHolder"
	root.add_child(detached_holder)

	var anim_player: AnimationPlayer = AnimationPlayer.new()
	anim_player.name = "AnimPlayer"
	root.add_child(anim_player)

	holder.target_path = holder.get_path_to(old_target)
	holder.target_paths = [holder.get_path_to(old_target), holder.get_path_to(sibling_target)]
	detached_holder.target_path = detached_holder.get_path_to(sibling_target)
	var original_detached_path: NodePath = detached_holder.target_path

	var links: Array[Dictionary] = SceneBakeUtils.capture_nodepath_references(root)

	# Ensure AnimationPlayer.root_node was skipped during capture.
	for link: Dictionary in links:
		var src: Variant = link.get("source")
		var prop: Variant = link.get("property")
		assert_false(
			src == anim_player and prop == &"root_node",
			"AnimationPlayer.root_node must not be captured."
		)

	# Move sibling_target into a bucket and replace old_target with a new node in another bucket.
	var bucket: Node3D = Node3D.new()
	bucket.name = "Geometry"
	root.add_child(bucket)

	root.remove_child(sibling_target)
	bucket.add_child(sibling_target)

	var new_target: Node3D = Node3D.new()
	new_target.name = "TargetNode"
	bucket.add_child(new_target)
	root.remove_child(old_target)

	# Detach detached_holder (simulating a removed node awaiting deferred free).
	root.remove_child(detached_holder)

	var replaced_map: Dictionary[Node, Node] = {old_target: new_target}
	SceneBakeUtils.restore_nodepath_references(links, replaced_map)

	assert_eq(
		holder.get_node_or_null(holder.target_path),
		new_target,
		"Single NodePath must remap to replacement node in new bucket."
	)
	assert_eq(
		holder.get_node_or_null(holder.target_paths[0]),
		new_target,
		"Array NodePath[0] must remap to replacement node."
	)
	assert_eq(
		holder.get_node_or_null(holder.target_paths[1]),
		sibling_target,
		"Array NodePath[1] must update after reparenting."
	)
	assert_eq(
		detached_holder.target_path,
		original_detached_path,
		"Detached source node (get_parent() == null) must be skipped safely."
	)

	old_target.free()
	detached_holder.free()


## Verifies strip_subscene_persistent_signals disconnects only internal CONNECT_PERSIST signals.
func test_strip_subscene_persistent_signals() -> void:
	var root: Node = Node.new()
	root.name = "SceneRoot"
	add_child_autofree(root)

	var sub_root: MockSignalNode = MockSignalNode.new()
	sub_root.name = "SubRoot"
	root.add_child(sub_root)

	var internal_child: MockSignalNode = MockSignalNode.new()
	internal_child.name = "InternalChild"
	sub_root.add_child(internal_child)
	internal_child.owner = sub_root

	var external_peer: MockSignalNode = MockSignalNode.new()
	external_peer.name = "ExternalPeer"
	root.add_child(external_peer)
	external_peer.owner = root

	var cb_self_persist: Callable = Callable(sub_root, &"_on_activated")
	var cb_internal_persist: Callable = Callable(internal_child, &"_on_activated")
	var cb_external_persist: Callable = Callable(external_peer, &"_on_activated")
	var cb_non_persist: Callable = Callable(sub_root, &"_on_activated")

	sub_root.activated.connect(cb_self_persist, Object.CONNECT_PERSIST)
	sub_root.activated.connect(cb_internal_persist, Object.CONNECT_PERSIST)
	sub_root.activated.connect(cb_external_persist, Object.CONNECT_PERSIST)
	sub_root.tree_entered.connect(cb_non_persist, 0)

	SceneBakeUtils.strip_subscene_persistent_signals(sub_root)

	assert_false(
		sub_root.activated.is_connected(cb_self_persist),
		"Persistent self-connection on sub_root must be disconnected."
	)
	assert_false(
		sub_root.activated.is_connected(cb_internal_persist),
		"Persistent connection to child owned by sub_root must be disconnected."
	)
	assert_true(
		sub_root.activated.is_connected(cb_external_persist),
		"Persistent connection to external node must be preserved."
	)
	assert_true(
		sub_root.tree_entered.is_connected(cb_non_persist),
		"Non-persistent internal connection must be preserved."
	)


## Verifies replace_csg_with_baked_node builds StaticBody3D / MeshInstance3D, preserves
## layers, visibility, gameplay groups, transfers non-CSG children, and leaves CSG detached.
func test_replace_csg_with_baked_node_collision_and_visual() -> void:
	_ensure_temp_dir()

	var root: Node3D = Node3D.new()
	root.name = "BakeRoot"
	add_child_autofree(root)

	var csg_col: CSGBox3D = CSGBox3D.new()
	csg_col.name = "FloorCsg"
	csg_col.use_collision = true
	csg_col.collision_layer = 4
	csg_col.collision_mask = 2
	csg_col.layers = 3
	csg_col.visible = false
	csg_col.transform = Transform3D(Basis.IDENTITY, Vector3(1.0, 2.0, 3.0))
	csg_col.add_to_group(&"walkable_surface", true)
	root.add_child(csg_col)
	csg_col.owner = root

	var non_csg_child: Node3D = Node3D.new()
	non_csg_child.name = "AttachedMarker"
	csg_col.add_child(non_csg_child)
	non_csg_child.owner = root

	var operand_csg: CSGBox3D = CSGBox3D.new()
	operand_csg.name = "BooleanCutout"
	csg_col.add_child(operand_csg)
	operand_csg.owner = root

	var mesh_path: String = TEMP_DIR_PATH + "floor.res"
	var col_path: String = TEMP_DIR_PATH + "floor_col.res"
	var replacement: Node3D = (
		SceneBakeUtils
		. replace_csg_with_baked_node(
			csg_col,
			root,
			_make_unit_box_mesh(),
			mesh_path,
			col_path,
			12,
			6,
			ResourceLoader.CACHE_MODE_REPLACE,
		)
	)

	assert_not_null(replacement, "Collision CSG replacement must succeed.")
	assert_true(replacement is StaticBody3D, "use_collision=true must produce StaticBody3D.")
	var body: StaticBody3D = replacement as StaticBody3D
	assert_eq(body.name, &"FloorCsg", "Replacement must preserve original CSG name.")
	assert_eq(body.collision_layer, 12, "Replacement must apply supplied collision_layer.")
	assert_eq(body.collision_mask, 6, "Replacement must apply supplied collision_mask.")
	assert_false(body.visible, "Replacement must preserve visibility.")
	assert_true(body.is_in_group(&"walkable_surface"), "Replacement must preserve gameplay groups.")
	assert_eq(body.position, Vector3(1.0, 2.0, 3.0), "Replacement must preserve transform.")
	assert_eq(body.owner, root, "Replacement owner must be scene root.")

	var mesh_inst: MeshInstance3D = body.get_node_or_null(^"MeshInstance3D") as MeshInstance3D
	assert_not_null(mesh_inst, "StaticBody3D must contain MeshInstance3D child.")
	assert_eq(mesh_inst.layers, 3, "MeshInstance3D must preserve CSG visual layers.")
	assert_not_null(mesh_inst.mesh, "MeshInstance3D must reference saved ArrayMesh.")

	var col_node: CollisionShape3D = body.get_node_or_null(^"CollisionShape3D") as CollisionShape3D
	assert_not_null(col_node, "StaticBody3D must contain CollisionShape3D child.")
	assert_not_null(col_node.shape, "CollisionShape3D must reference saved ConcavePolygonShape3D.")

	assert_eq(non_csg_child.get_parent(), body, "Non-CSG child must be transferred to replacement.")
	assert_eq(non_csg_child.owner, root, "Transferred child must retain scene root owner.")
	assert_eq(csg_col.get_parent(), null, "Original CSG must be detached, not freed immediately.")
	csg_col.free()

	# Also verify use_collision = false produces a MeshInstance3D directly.
	var csg_vis: CSGBox3D = CSGBox3D.new()
	csg_vis.name = "DecorCsg"
	csg_vis.use_collision = false
	csg_vis.layers = 5
	root.add_child(csg_vis)
	csg_vis.owner = root

	var vis_replacement: Node3D = (
		SceneBakeUtils
		. replace_csg_with_baked_node(
			csg_vis,
			root,
			_make_unit_box_mesh(),
			TEMP_DIR_PATH + "decor.res",
			TEMP_DIR_PATH + "decor_col.res",
		)
	)
	assert_true(
		vis_replacement is MeshInstance3D, "use_collision=false must produce MeshInstance3D."
	)
	var vis_mesh: MeshInstance3D = vis_replacement as MeshInstance3D
	assert_eq(vis_mesh.layers, 5, "Visual-only replacement must preserve visual layers.")
	assert_eq(csg_vis.get_parent(), null, "Visual-only CSG must be detached.")
	csg_vis.free()
