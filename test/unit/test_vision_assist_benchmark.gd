## Unit test and benchmark for VisionAssistManager toggling performance.
class_name TestVisionAssistBenchmark
extends GutTest

const VISION_ASSIST_SCRIPT: GDScript = preload("res://ui/VisionAssistManager.gd")
const ZIPLINE_SCENE: PackedScene = preload("res://player/zipline.tscn")

const TRACKED_GROUPS: Array[StringName] = [
	&"friends",
	&"enemies",
	&"interactables",
	&"traversal",
	&"clues",
	&"cover",
]

## Saved global autoload VisionAssistManager.is_active state restored after each test.
var _saved_autoload_is_active: bool = false

## Saved global autoload VisionAssistManager.diorama_preview_active state restored after each test.
var _saved_autoload_diorama_active: bool = false


## Isolates each test from global VisionAssistManager autoload state left by prior suites.
func before_each() -> void:
	if is_instance_valid(VisionAssistManager):
		_saved_autoload_is_active = bool(VisionAssistManager.get(&"is_active"))
		_saved_autoload_diorama_active = bool(VisionAssistManager.get(&"diorama_preview_active"))
		VisionAssistManager.set(&"is_active", false)
		VisionAssistManager.set(&"diorama_preview_active", false)


## Restores global VisionAssistManager autoload flags after each test.
func after_each() -> void:
	if is_instance_valid(VisionAssistManager):
		VisionAssistManager.set(&"is_active", _saved_autoload_is_active)
		VisionAssistManager.set(&"diorama_preview_active", _saved_autoload_diorama_active)


## Benchmark measuring execution time of toggling vision assist on and off.
func test_vision_assist_toggled_benchmark() -> void:
	print("TestVisionAssistBenchmark: Setting up test environment for toggling performance.")
	var manager: Node = VISION_ASSIST_SCRIPT.new()
	add_child(manager)
	autofree(manager)

	var groups: Array[String] = [
		"friends",
		"enemies",
		"interactables",
		"traversal",
		"clues",
		"cover",
	]

	for group: String in groups:
		for i: int in range(50):
			var node: MeshInstance3D = MeshInstance3D.new()
			node.name = group + "_" + str(i)
			node.add_to_group(group)
			add_child(node)
			autofree(node)

	print("TestVisionAssistBenchmark: Executing benchmark loop for vision assist toggling.")
	var start_time: int = Time.get_ticks_usec()
	for _loop: int in range(100):
		manager.call(&"_on_vision_assist_toggled", true)
		manager.call(&"_on_vision_assist_toggled", false)
	var elapsed_time: int = Time.get_ticks_usec() - start_time

	print("TestVisionAssistBenchmark: Elapsed time for 100 toggles: ", elapsed_time, " us")
	assert_true(elapsed_time >= 0, "Benchmark completed successfully.")


## Benchmarks attaching 1,000 ungrouped nodes while Vision Assist is active.
func test_node_added_ungrouped_burst_benchmark() -> void:
	var manager: Node = VISION_ASSIST_SCRIPT.new()
	add_child(manager)
	autofree(manager)
	manager.set(&"is_active", true)

	var container: Node3D = Node3D.new()
	add_child(container)
	autofree(container)

	var parent_chain: Node3D = container
	for _depth: int in range(4):
		var nested: Node3D = Node3D.new()
		parent_chain.add_child(nested)
		parent_chain = nested

	var nodes: Array[MeshInstance3D] = []
	nodes.resize(1000)
	for i: int in range(1000):
		var mesh: MeshInstance3D = MeshInstance3D.new()
		mesh.name = "Ungrouped_%d" % i
		nodes[i] = mesh

	var start_time: int = Time.get_ticks_usec()
	for mesh: MeshInstance3D in nodes:
		parent_chain.add_child(mesh)
	var elapsed_time: int = Time.get_ticks_usec() - start_time

	print(
		"TestVisionAssistBenchmark: Elapsed time for 1000 ungrouped node_added: ",
		elapsed_time,
		" us"
	)
	assert_true(elapsed_time >= 0, "Ungrouped node_added burst benchmark completed.")
	assert_null(nodes[0].material_overlay, "Ungrouped nodes must not receive silhouette overlays.")
	assert_null(
		nodes[999].material_overlay, "Ungrouped nodes must not receive silhouette overlays."
	)
	assert_eq(
		nodes[0].ready.get_connections().size(),
		0,
		"Ungrouped nodes must not attach ready signal callbacks."
	)


## Verifies delayed-ready grouped nodes apply overlays on ready and skip if freed or disabled.
func test_delayed_ready_grouped_node_lifecycle() -> void:
	var manager: Node = VISION_ASSIST_SCRIPT.new()
	add_child(manager)
	autofree(manager)
	manager.set(&"is_active", true)

	var materials: Dictionary = manager.get(&"_group_materials")

	var delayed_enemy: MeshInstance3D = MeshInstance3D.new()
	delayed_enemy.add_to_group(&"enemies")
	assert_false(delayed_enemy.is_node_ready())
	manager.call(&"_on_scene_node_added", delayed_enemy)
	assert_null(delayed_enemy.material_overlay, "Overlay must wait until node emits ready.")
	assert_eq(
		delayed_enemy.ready.get_connections().size(),
		1,
		"Delayed grouped node should connect a one-shot ready callback."
	)

	add_child(delayed_enemy)
	autofree(delayed_enemy)
	assert_eq(
		delayed_enemy.material_overlay,
		materials.get(&"enemies"),
		"Grouped node should receive matching overlay once ready emits."
	)
	assert_eq(
		delayed_enemy.ready.get_connections().size(),
		0,
		"One-shot ready callback should disconnect after firing."
	)

	var freed_before_ready: MeshInstance3D = MeshInstance3D.new()
	freed_before_ready.add_to_group(&"friends")
	manager.call(&"_on_scene_node_added", freed_before_ready)
	freed_before_ready.free()
	assert_false(is_instance_valid(freed_before_ready))

	var disabled_before_ready: MeshInstance3D = MeshInstance3D.new()
	disabled_before_ready.add_to_group(&"clues")
	manager.call(&"_on_scene_node_added", disabled_before_ready)
	manager.set(&"is_active", false)
	add_child(disabled_before_ready)
	autofree(disabled_before_ready)
	assert_null(
		disabled_before_ready.material_overlay,
		"Overlay must be skipped if Vision Assist is disabled before ready fires."
	)


## Verifies diorama preview overlays stay isolated from gameplay Vision Assist state.
func test_diorama_isolation() -> void:
	var manager: Node = VISION_ASSIST_SCRIPT.new()
	add_child(manager)
	autofree(manager)

	var materials: Dictionary = manager.get(&"_group_materials")

	var sub_viewport: SubViewport = SubViewport.new()
	add_child(sub_viewport)
	autofree(sub_viewport)

	var meta_diorama: Node3D = Node3D.new()
	meta_diorama.set_meta(&"is_diorama", true)
	add_child(meta_diorama)
	autofree(meta_diorama)

	var gameplay_root: Node3D = Node3D.new()
	add_child(gameplay_root)
	autofree(gameplay_root)

	manager.set(&"is_active", false)
	manager.set(&"diorama_preview_active", true)

	var vp_mesh: MeshInstance3D = MeshInstance3D.new()
	vp_mesh.add_to_group(&"friends")
	sub_viewport.add_child(vp_mesh)

	var meta_mesh: MeshInstance3D = MeshInstance3D.new()
	meta_mesh.add_to_group(&"enemies")
	meta_diorama.add_child(meta_mesh)

	var game_mesh_inactive: MeshInstance3D = MeshInstance3D.new()
	game_mesh_inactive.add_to_group(&"clues")
	gameplay_root.add_child(game_mesh_inactive)

	assert_eq(vp_mesh.material_overlay, materials.get(&"friends"))
	assert_eq(meta_mesh.material_overlay, materials.get(&"enemies"))
	assert_null(
		game_mesh_inactive.material_overlay,
		"Diorama preview must not activate overlays on gameplay nodes."
	)

	manager.set(&"is_active", true)
	manager.set(&"diorama_preview_active", false)

	var vp_mesh_inactive: MeshInstance3D = MeshInstance3D.new()
	vp_mesh_inactive.add_to_group(&"friends")
	sub_viewport.add_child(vp_mesh_inactive)

	var meta_mesh_inactive: MeshInstance3D = MeshInstance3D.new()
	meta_mesh_inactive.add_to_group(&"enemies")
	meta_diorama.add_child(meta_mesh_inactive)

	var game_mesh_active: MeshInstance3D = MeshInstance3D.new()
	game_mesh_active.add_to_group(&"clues")
	gameplay_root.add_child(game_mesh_active)

	assert_null(
		vp_mesh_inactive.material_overlay,
		"Gameplay Vision Assist must not activate overlays on SubViewport diorama nodes."
	)
	assert_null(
		meta_mesh_inactive.material_overlay,
		"Gameplay Vision Assist must not activate overlays on is_diorama metadata nodes."
	)
	assert_eq(game_mesh_active.material_overlay, materials.get(&"clues"))


## Verifies set_diorama_overlays_active updates every tracked group in a single traversal.
func test_set_diorama_overlays_active_single_pass() -> void:
	var manager: Node = VISION_ASSIST_SCRIPT.new()
	add_child(manager)
	autofree(manager)

	var materials: Dictionary = manager.get(&"_group_materials")

	var diorama_root: Node3D = Node3D.new()
	add_child(diorama_root)
	autofree(diorama_root)

	var grouped_meshes: Dictionary[StringName, MeshInstance3D] = {}
	for group_name: StringName in TRACKED_GROUPS:
		var holder: Node3D = Node3D.new()
		holder.add_to_group(group_name)
		var mesh: MeshInstance3D = MeshInstance3D.new()
		holder.add_child(mesh)
		diorama_root.add_child(holder)
		grouped_meshes[group_name] = mesh

	var ungrouped_mesh: MeshInstance3D = MeshInstance3D.new()
	diorama_root.add_child(ungrouped_mesh)

	manager.call(&"set_diorama_overlays_active", diorama_root, true)
	assert_true(manager.get(&"diorama_preview_active"))
	for group_name: StringName in TRACKED_GROUPS:
		assert_eq(
			grouped_meshes[group_name].material_overlay,
			materials.get(group_name),
			"Diorama node in group %s should receive its matching material." % String(group_name)
		)
	assert_null(
		ungrouped_mesh.material_overlay, "Ungrouped diorama mesh must remain without an overlay."
	)

	manager.call(&"set_diorama_overlays_active", diorama_root, false)
	assert_false(manager.get(&"diorama_preview_active"))
	for group_name: StringName in TRACKED_GROUPS:
		assert_null(
			grouped_meshes[group_name].material_overlay,
			"Disabling diorama overlays should clear material_overlay."
		)


## Verifies zipline.tscn applies interactables overlay and refresh_node handles runtime adds.
func test_zipline_spawn_and_refresh_node() -> void:
	var manager: Node = VISION_ASSIST_SCRIPT.new()
	add_child(manager)
	autofree(manager)
	manager.set(&"is_active", true)

	var materials: Dictionary = manager.get(&"_group_materials")

	var zipline: Node = ZIPLINE_SCENE.instantiate()
	assert_true(
		zipline.is_in_group(&"interactables"),
		"player/zipline.tscn root node must declare interactables group."
	)
	add_child(zipline)
	autofree(zipline)
	await get_tree().process_frame

	var wire_mesh: MeshInstance3D = zipline.get_node_or_null("WireMesh") as MeshInstance3D
	assert_not_null(wire_mesh)
	assert_eq(
		wire_mesh.material_overlay,
		materials.get(&"interactables"),
		"Spawning zipline.tscn while Vision Assist is active should apply interactables overlay."
	)

	var dynamic_mesh: MeshInstance3D = MeshInstance3D.new()
	add_child(dynamic_mesh)
	autofree(dynamic_mesh)
	assert_null(dynamic_mesh.material_overlay)

	dynamic_mesh.add_to_group(&"traversal")
	manager.call(&"refresh_node", dynamic_mesh)
	assert_eq(
		dynamic_mesh.material_overlay,
		materials.get(&"traversal"),
		"refresh_node should apply the matching overlay for runtime group additions."
	)
