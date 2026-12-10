## Integrity gate for the modular level prefab library under [code]res://prefabs/[/code].
## Validates root body type, collision layers, convex-only collision, render layers,
## shared material usage, and per-prefab triangle budget for every [PackedScene].
class_name TestPrefabsIntegrity
extends GutTest

## Root folder scanned recursively for prefab scenes.
const PREFAB_ROOT: String = "res://prefabs"
## Shared material folder; skipped during scan and required as material source.
const MATERIAL_DIR: String = "res://prefabs/materials"
## Required material path prefix for every prefab mesh surface.
const MATERIAL_PREFIX: String = "res://prefabs/materials/"
## Maximum allowed triangle count per prefab.
const MAX_TRIANGLES: int = 1200
## Required physics layer bitmask for prefab roots (layer 1: Environment).
const ENV_LAYER: int = 1
## Required render layer bitmask for prefab meshes (layer 1: Environment).
const ENV_RENDER_LAYER: int = 1


## Verifies every prefab scene satisfies the library contract; passes when none exist.
func test_all_prefabs_integrity() -> void:
	var paths: PackedStringArray = PackedStringArray()
	_collect_scenes(PREFAB_ROOT, paths)
	print("TestPrefabsIntegrity: scanning %d prefab scenes." % paths.size())
	if paths.is_empty():
		pass_test("No prefab scenes found under %s yet." % PREFAB_ROOT)
		return
	for path: String in paths:
		_check_prefab(path)


## Recursively appends [code].tscn[/code] paths under [param dir] into [param out].
## Skips [constant MATERIAL_DIR].
func _collect_scenes(dir: String, out: PackedStringArray) -> void:
	if dir == MATERIAL_DIR or not DirAccess.dir_exists_absolute(dir):
		return
	for file_name: String in DirAccess.get_files_at(dir):
		if file_name.get_extension() == "tscn":
			out.append(dir.path_join(file_name))
	for sub_dir: String in DirAccess.get_directories_at(dir):
		_collect_scenes(dir.path_join(sub_dir), out)


## Loads, instantiates, validates, and frees one prefab scene at [param path].
func _check_prefab(path: String) -> void:
	var packed: PackedScene = load(path) as PackedScene
	assert_not_null(packed, "%s: must load as PackedScene." % path)
	if packed == null:
		return
	var root: Node = packed.instantiate()
	assert_not_null(root, "%s: must instantiate." % path)
	if root == null:
		return

	var body: StaticBody3D = root as StaticBody3D
	assert_not_null(body, "%s: root must be StaticBody3D." % path)
	if body != null:
		assert_eq(body.collision_layer, ENV_LAYER, "%s: collision_layer must be 1." % path)
		assert_eq(body.collision_mask, 0, "%s: collision_mask must be 0." % path)

	var direct_shapes: int = 0
	for child: Node in root.get_children():
		if child is CollisionShape3D:
			direct_shapes += 1
	assert_gt(direct_shapes, 0, "%s: needs >= 1 direct CollisionShape3D child." % path)

	var triangles: int = 0
	var nodes: Array[Node] = root.find_children("*", "", true, false)
	nodes.append(root)
	for node: Node in nodes:
		var shape_node: CollisionShape3D = node as CollisionShape3D
		if shape_node != null:
			assert_false(
				shape_node.shape is ConcavePolygonShape3D,
				"%s: %s uses ConcavePolygonShape3D." % [path, shape_node.name]
			)
		var mesh_node: MeshInstance3D = node as MeshInstance3D
		if mesh_node != null:
			triangles += _check_mesh(path, mesh_node)

	assert_lte(
		triangles, MAX_TRIANGLES, "%s: %d triangles > %d." % [path, triangles, MAX_TRIANGLES]
	)
	root.free()


## Validates render layers and materials of [param mesh_node]; returns its triangle count.
func _check_mesh(path: String, mesh_node: MeshInstance3D) -> int:
	var label: String = "%s: %s" % [path, mesh_node.name]
	assert_eq(mesh_node.layers, ENV_RENDER_LAYER, "%s: layers must be 1." % label)
	var mesh: Mesh = mesh_node.mesh
	assert_not_null(mesh, "%s: mesh must be assigned." % label)
	if mesh == null:
		return 0
	var triangles: int = 0
	for surface: int in mesh.get_surface_count():
		var mat: Material = mesh_node.get_active_material(surface)
		var mat_path: String = mat.resource_path if mat != null else ""
		assert_true(
			mat_path.begins_with(MATERIAL_PREFIX),
			"%s surface %d: material '%s' not in %s." % [label, surface, mat_path, MATERIAL_DIR]
		)
		triangles += _surface_triangles(mesh, surface)
	return triangles


## Returns triangle count of [param surface] in [param mesh] from index or vertex arrays.
func _surface_triangles(mesh: Mesh, surface: int) -> int:
	var arrays: Array = mesh.surface_get_arrays(surface)
	var raw_index: Variant = arrays[Mesh.ARRAY_INDEX]
	if raw_index is PackedInt32Array:
		var indices: PackedInt32Array = raw_index
		if not indices.is_empty():
			return floori(indices.size() / 3.0)
	var raw_vertex: Variant = arrays[Mesh.ARRAY_VERTEX]
	if raw_vertex is PackedVector3Array:
		var vertices: PackedVector3Array = raw_vertex
		return floori(vertices.size() / 3.0)
	return 0
