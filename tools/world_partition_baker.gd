@tool
class_name WorldPartitionBaker
extends EditorScript
## Offline baker compiling Region/Sector scenes into 3D World Partition cells,
## binary HLOD proxy meshes, a [WorldPartitionManifest], and a thin world shell.

## Default authored source scene baked when executing via Editor File -> Run.
const DEFAULT_REGION_PATHS: PackedStringArray = ["res://levels/testbed.tscn"]

## Default output directory for compiled 3D cell scenes, geometry, and HLOD proxies.
const DEFAULT_OUTPUT_DIR: String = "res://levels/partitioned/testbed/"

## Default output path for the thin partitioned world shell scene.
const DEFAULT_SHELL_OUTPUT_PATH: String = "res://levels/testbed_partitioned.tscn"

## Default 3D partition cell dimensions in meters (X, Y vertical, Z).
const DEFAULT_CELL_SIZE: Vector3 = Vector3(64.0, 32.0, 64.0)

## Scene group identifying Marker3D nodes exported as chapter/hub spawn anchors.
const GROUP_CHAPTER_ANCHOR: StringName = &"chapter_anchor"

## Preloaded [WorldCellRoot] script assigned to generated cell scenes.
const CELL_ROOT_SCRIPT: GDScript = preload("res://world/world_cell_root.gd")

## Preloaded [WorldPartitionManager] script assigned to the shell streaming manager.
const MANAGER_SCRIPT: GDScript = preload("res://world/world_partition_manager.gd")

## Preloaded [WorldStateLedger] script assigned to the shell persistence ledger.
const LEDGER_SCRIPT: GDScript = preload("res://world/world_state_ledger.gd")

## Preloaded [WorldStreamingSource] script attached to the shell Player node.
const SOURCE_SCRIPT: GDScript = preload("res://world/world_streaming_source.gd")

## Preloaded [WorldPartitionDebugHUD] script attached to the debug-only shell overlay.
const DEBUG_HUD_SCRIPT: GDScript = preload("res://ui/world_partition_debug_hud.gd")

## Top-level node names kept resident in the shell Environment container.
const ENV_NODE_NAMES: Array[String] = [
	"WorldEnvironment",
	"DirectionalLight3D",
	"SunshineCloudsDriverGD",
	"ArgonLightningController",
	"LevelOccluder",
]

## Maximum single-axis extent (meters) allowed when inflating cell visual AABBs.
const MAX_VISUAL_AABB_EXTENT: float = 500.0

## Clutter meshes fading out closer than this distance (meters) are skipped in HLODs.
const HLOD_MIN_VISIBILITY_RANGE: float = 80.0

## Static meshes whose longest cell-space AABB extent is smaller than this are skipped in HLODs.
const HLOD_MIN_MESH_EXTENT: float = 2.5

## Ultra-dense surfaces exceeding this triangle count are skipped from un-decimated HLOD merges.
const HLOD_MAX_SURFACE_TRIS: int = 12000

## Top-level node names kept resident in the shell GameplayGlobal container.
const GLOBAL_NODE_NAMES: Array[String] = [
	"LightSequence",
	"Triggers",
	"HideBuildingsGroup",
	"CCTVLocation1",
	"CCTVLocation2",
	"TVScreen",
	"ragdoll_destination",
]


## Entry point executed via File -> Run inside the Godot Editor.
func _run() -> void:
	var ei: Object = Engine.get_singleton(&"EditorInterface")
	if ei == null:
		push_error("WorldPartitionBaker: EditorInterface singleton unavailable.")
		return
	var base_ctrl: Control = ei.call(&"get_base_control") as Control
	if base_ctrl == null:
		return
	await bake_regions(
		base_ctrl.get_tree(),
		DEFAULT_REGION_PATHS,
		DEFAULT_OUTPUT_DIR,
		DEFAULT_SHELL_OUTPUT_PATH,
		DEFAULT_CELL_SIZE,
	)


## Static entry point callable from both [EditorScript] and headless [SceneTree] runners.
static func bake_regions(
	tree: SceneTree,
	region_paths: PackedStringArray,
	output_dir: String = DEFAULT_OUTPUT_DIR,
	shell_output_path: String = DEFAULT_SHELL_OUTPUT_PATH,
	cell_size: Vector3 = DEFAULT_CELL_SIZE,
) -> Error:
	var worker: PartitionBakeWorker = PartitionBakeWorker.new()
	return await worker.execute(tree, region_paths, output_dir, shell_output_path, cell_size)


## Internal worker compiling one or more region scenes into a 3D World Partition.
class PartitionBakeWorker:
	extends RefCounted

	## Executes the complete region-to-partition bake pipeline.
	func execute(
		tree: SceneTree,
		region_paths: PackedStringArray,
		raw_output_dir: String,
		shell_output_path: String,
		cell_size: Vector3,
	) -> Error:
		if region_paths.is_empty():
			push_error("WorldPartitionBaker: No region_paths provided.")
			return ERR_INVALID_PARAMETER

		var out_dir: String = (
			raw_output_dir if raw_output_dir.ends_with("/") else raw_output_dir + "/"
		)
		var geo_dir: String = out_dir + "geo/"
		var hlod_dir: String = out_dir + "hlod/"
		DirAccess.make_dir_recursive_absolute(out_dir)
		DirAccess.make_dir_recursive_absolute(geo_dir)
		DirAccess.make_dir_recursive_absolute(hlod_dir)

		var manifest: WorldPartitionManifest = WorldPartitionManifest.new()
		manifest.world_id = StringName(shell_output_path.get_file().get_basename())
		manifest.cell_size = cell_size

		var shell_root: Node3D = _create_shell_root(manifest.world_id)
		var env_dir: Node3D = shell_root.get_node("Environment") as Node3D
		var global_dir: Node3D = shell_root.get_node("GameplayGlobal") as Node3D

		var plain_csgs: Array[Dictionary] = []
		var cell_nodes: Dictionary[Vector3i, Array] = {}
		var cell_surfaces: Dictionary[Vector3i, Dictionary] = {}
		var cell_faces: Dictionary[Vector3i, PackedVector3Array] = {}
		var temp_hosts: Array[Node] = []
		var source_roots: Array[Node] = []
		var has_player: bool = false

		for region_path: String in region_paths:
			if not ResourceLoader.exists(region_path):
				push_error("WorldPartitionBaker: Missing region scene: " + region_path)
				continue
			var packed_region: PackedScene = ResourceLoader.load(region_path) as PackedScene
			if packed_region == null:
				push_error("WorldPartitionBaker: Failed loading region: " + region_path)
				continue
			var region_root: Node = packed_region.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
			if not (region_root is Node3D):
				region_root.free()
				continue
			var src_3d: Node3D = region_root as Node3D
			source_roots.append(src_3d)
			has_player = _route_region_children(
				src_3d,
				shell_root,
				env_dir,
				global_dir,
				manifest,
				plain_csgs,
				cell_nodes,
				cell_size,
				has_player,
			)

		await _bake_plain_csgs(plain_csgs, tree, cell_size, cell_surfaces, cell_faces, temp_hosts)

		var all_coords: Dictionary[Vector3i, bool] = {}
		for c: Vector3i in cell_surfaces.keys():
			all_coords[c] = true
		for c: Vector3i in cell_faces.keys():
			all_coords[c] = true
		for c: Vector3i in cell_nodes.keys():
			all_coords[c] = true

		var built_cells: Array[Node3D] = []
		for coord: Vector3i in all_coords.keys():
			var desc: WorldCellDescriptor = _build_and_save_cell(
				coord,
				cell_size,
				out_dir,
				geo_dir,
				hlod_dir,
				cell_surfaces,
				cell_faces,
				cell_nodes,
				built_cells,
			)
			if desc != null:
				manifest.cells.append(desc)

		_populate_neighbor_ids(manifest)
		var manifest_path: String = out_dir + "world_manifest.tres"
		var manifest_err: Error = ResourceSaver.save(manifest, manifest_path)
		if manifest_err != OK:
			push_error("WorldPartitionBaker: Failed saving manifest: " + manifest_path)

		var part_mgr: Node3D = shell_root.get_node("Streaming/WorldPartitionManager") as Node3D
		if is_instance_valid(part_mgr):
			var saved_manifest: Resource = ResourceLoader.load(manifest_path)
			part_mgr.set(&"manifest", saved_manifest)

		var shell_err: Error = _save_packed_scene(shell_root, shell_output_path)

		for built: Node3D in built_cells:
			if is_instance_valid(built):
				built.free()
		shell_root.free()
		for host: Node in temp_hosts:
			if is_instance_valid(host):
				host.free()
		for src_root: Node in source_roots:
			if is_instance_valid(src_root):
				src_root.free()

		print(
			(
				"WorldPartitionBaker: Baked %d 3D cells -> %s (shell: %s)"
				% [manifest.cells.size(), out_dir, shell_output_path]
			)
		)
		return shell_err if shell_err != OK else manifest_err

	## Builds the thin resident world shell with streaming manager, ledger, and debug HUD.
	func _create_shell_root(world_id: StringName) -> Node3D:
		var shell: Node3D = Node3D.new()
		shell.name = String(world_id) if world_id != &"" else "PartitionedWorld"

		var env_node: Node3D = Node3D.new()
		env_node.name = "Environment"
		shell.add_child(env_node)
		env_node.owner = shell

		var streaming: Node3D = Node3D.new()
		streaming.name = "Streaming"
		shell.add_child(streaming)
		streaming.owner = shell

		var ledger_node: Node = LEDGER_SCRIPT.new() as Node
		ledger_node.name = "WorldStateLedger"
		streaming.add_child(ledger_node)
		ledger_node.owner = shell

		var dyn_container: Node3D = Node3D.new()
		dyn_container.name = "DynamicContainer"
		streaming.add_child(dyn_container)
		dyn_container.owner = shell

		var part_mgr: Node3D = MANAGER_SCRIPT.new() as Node3D
		part_mgr.name = "WorldPartitionManager"
		streaming.add_child(part_mgr)
		part_mgr.owner = shell
		part_mgr.set(&"ledger", ledger_node)
		part_mgr.set(&"dynamic_container", dyn_container)

		var hud_node: CanvasLayer = DEBUG_HUD_SCRIPT.new() as CanvasLayer
		hud_node.name = "WorldPartitionDebugHUD"
		streaming.add_child(hud_node)
		hud_node.owner = shell
		hud_node.set(&"partition_manager", part_mgr)

		var global_node: Node3D = Node3D.new()
		global_node.name = "GameplayGlobal"
		shell.add_child(global_node)
		global_node.owner = shell

		return shell

	## Routes top-level region children into shell containers, anchors, CSGs, or 3D cells.
	func _route_region_children(
		src_root: Node3D,
		shell_root: Node3D,
		env_dir: Node3D,
		global_dir: Node3D,
		manifest: WorldPartitionManifest,
		plain_csgs: Array[Dictionary],
		cell_nodes: Dictionary[Vector3i, Array],
		cell_size: Vector3,
		has_player: bool,
	) -> bool:
		var player_found: bool = has_player
		var children: Array[Node] = src_root.get_children()
		for child: Node in children:
			player_found = _route_node(
				child,
				Transform3D.IDENTITY,
				src_root,
				shell_root,
				env_dir,
				global_dir,
				manifest,
				plain_csgs,
				cell_nodes,
				cell_size,
				player_found,
			)
		return player_found

	## Recursively classifies one node into resident shell, chapter anchor, CSG, or cell bucket.
	func _route_node(
		node: Node,
		parent_xform: Transform3D,
		src_root: Node,
		shell_root: Node3D,
		env_dir: Node3D,
		global_dir: Node3D,
		manifest: WorldPartitionManifest,
		plain_csgs: Array[Dictionary],
		cell_nodes: Dictionary[Vector3i, Array],
		cell_size: Vector3,
		has_player: bool,
	) -> bool:
		if node.is_in_group(GROUP_CHAPTER_ANCHOR) and node is Node3D:
			var anchor_3d: Node3D = node as Node3D
			manifest.chapter_anchors[node.name] = parent_xform * anchor_3d.transform
			return has_player
		if node.name == &"Player" and not has_player:
			_move_node(node, shell_root, src_root, shell_root)
			if node is Node3D:
				(node as Node3D).transform = parent_xform * (node as Node3D).transform
				node.set_meta(&"spawn_transform", (node as Node3D).transform)
				manifest.chapter_anchors[&"start"] = (node as Node3D).transform
			_ensure_streaming_source(node, shell_root)
			return true
		if String(node.name) in ENV_NODE_NAMES:
			_move_node(node, env_dir, src_root, shell_root)
			if node is Node3D:
				(node as Node3D).transform = parent_xform * (node as Node3D).transform
			return has_player
		if String(node.name) in GLOBAL_NODE_NAMES or not (node is Node3D):
			_move_node(node, global_dir, src_root, shell_root)
			if node is Node3D:
				(node as Node3D).transform = parent_xform * (node as Node3D).transform
			return has_player

		var node_3d: Node3D = node as Node3D
		var world_xform: Transform3D = parent_xform * node_3d.transform
		if node_3d is CSGShape3D:
			var csg: CSGShape3D = node_3d as CSGShape3D
			if csg.get_script() == null and not _has_gameplay_groups(csg):
				plain_csgs.append({"node": csg, "xform": world_xform})
				return has_player
		if (
			node_3d.get_class() == "Node3D"
			and node_3d.get_script() == null
			and node_3d.scene_file_path.is_empty()
			and not _has_gameplay_groups(node_3d)
		):
			var found: bool = has_player
			for child: Node in node_3d.get_children():
				found = _route_node(
					child,
					world_xform,
					src_root,
					shell_root,
					env_dir,
					global_dir,
					manifest,
					plain_csgs,
					cell_nodes,
					cell_size,
					found,
				)
			return found

		var coord: Vector3i = _world_to_coord(world_xform.origin, cell_size)
		if not cell_nodes.has(coord):
			var list: Array = []
			cell_nodes[coord] = list
		(cell_nodes[coord] as Array).append(
			{"node": node_3d, "xform": world_xform, "src_root": src_root}
		)
		return has_player

	## Attaches [WorldStreamingSource] to the shell Player node if absent.
	func _ensure_streaming_source(player: Node, owner_root: Node) -> void:
		if player.get_node_or_null("WorldStreamingSource") != null:
			return
		var source_node: Node3D = SOURCE_SCRIPT.new() as Node3D
		source_node.name = "WorldStreamingSource"
		player.add_child(source_node)
		source_node.owner = owner_root

	## Bakes plain CSG shapes and splits their triangles into 3D cell surface and collision buckets.
	func _bake_plain_csgs(
		plain_csgs: Array[Dictionary],
		tree: SceneTree,
		cell_size: Vector3,
		cell_surfaces: Dictionary[Vector3i, Dictionary],
		cell_faces: Dictionary[Vector3i, PackedVector3Array],
		temp_hosts: Array[Node],
	) -> void:
		if plain_csgs.is_empty():
			return
		var host: Node3D = Node3D.new()
		host.name = "TempPartitionCSGHost"
		tree.root.add_child(host)
		temp_hosts.append(host)

		for entry: Dictionary in plain_csgs:
			var csg: CSGShape3D = entry["node"] as CSGShape3D
			if csg == null:
				continue
			_clear_owners_recursive(csg)
			if csg.get_parent() != null:
				csg.get_parent().remove_child(csg)
			csg.transform = Transform3D.IDENTITY
			host.add_child(csg)

		await tree.process_frame
		await tree.process_frame

		for entry: Dictionary in plain_csgs:
			var csg: CSGShape3D = entry["node"] as CSGShape3D
			var xform: Transform3D = entry["xform"] as Transform3D
			if csg == null:
				continue
			var baked: ArrayMesh = csg.bake_static_mesh()
			if baked != null:
				_split_mesh_into_3d_cells(
					baked, xform, csg.use_collision, cell_size, cell_surfaces, cell_faces
				)

	## Splits baked triangles by centroid into 3D cell coordinates.
	func _split_mesh_into_3d_cells(
		baked: ArrayMesh,
		world_xform: Transform3D,
		use_col: bool,
		cell_size: Vector3,
		cell_surfaces: Dictionary[Vector3i, Dictionary],
		cell_faces: Dictionary[Vector3i, PackedVector3Array],
	) -> void:
		var normal_basis: Basis = world_xform.basis.inverse().transposed()
		for s_idx: int in range(baked.get_surface_count()):
			var mat: Material = baked.surface_get_material(s_idx)
			var arrays: Array = baked.surface_get_arrays(s_idx)
			if arrays.is_empty():
				continue
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			if verts.is_empty():
				continue
			var raw_norms: Variant = arrays[Mesh.ARRAY_NORMAL]
			var norms: PackedVector3Array = (
				raw_norms if raw_norms is PackedVector3Array else PackedVector3Array()
			)
			var raw_uvs: Variant = arrays[Mesh.ARRAY_TEX_UV]
			var uvs: PackedVector2Array = (
				raw_uvs if raw_uvs is PackedVector2Array else PackedVector2Array()
			)
			var raw_indices: Variant = arrays[Mesh.ARRAY_INDEX]
			var indices: PackedInt32Array = (
				raw_indices if raw_indices is PackedInt32Array else PackedInt32Array()
			)
			var tri_count: int = (
				floori(float(verts.size()) / 3.0)
				if indices.is_empty()
				else floori(float(indices.size()) / 3.0)
			)
			for t_idx: int in range(tri_count):
				var base: int = t_idx * 3
				var i0: int = base if indices.is_empty() else indices[base]
				var i1: int = base + 1 if indices.is_empty() else indices[base + 1]
				var i2: int = base + 2 if indices.is_empty() else indices[base + 2]
				var p0: Vector3 = world_xform * verts[i0]
				var p1: Vector3 = world_xform * verts[i1]
				var p2: Vector3 = world_xform * verts[i2]
				var centroid: Vector3 = (p0 + p1 + p2) / 3.0
				var coord: Vector3i = _world_to_coord(centroid, cell_size)
				var st: SurfaceTool = _get_surface_tool(cell_surfaces, coord, mat)
				for idx: int in [i0, i1, i2]:
					if idx < norms.size():
						st.set_normal((normal_basis * norms[idx]).normalized())
					if idx < uvs.size():
						st.set_uv(uvs[idx])
					st.add_vertex(world_xform * verts[idx])
				if use_col:
					if not cell_faces.has(coord):
						cell_faces[coord] = PackedVector3Array()
					var faces: PackedVector3Array = cell_faces[coord]
					faces.append(p0)
					faces.append(p1)
					faces.append(p2)
					cell_faces[coord] = faces

	## Builds binary cell `.scn`, collision `.res`, HLOD proxy `.res`, and descriptor.
	func _build_and_save_cell(
		coord: Vector3i,
		cell_size: Vector3,
		out_dir: String,
		geo_dir: String,
		hlod_dir: String,
		cell_surfaces: Dictionary[Vector3i, Dictionary],
		cell_faces: Dictionary[Vector3i, PackedVector3Array],
		cell_nodes: Dictionary[Vector3i, Array],
		built_cells: Array[Node3D],
	) -> WorldCellDescriptor:
		var cell_id_str: String = "cell_%d_%d_%d" % [coord.x, coord.y, coord.z]
		var cell_root: Node3D = Node3D.new()
		cell_root.name = cell_id_str
		cell_root.set_script(CELL_ROOT_SCRIPT)
		cell_root.set(&"cell_id", StringName(cell_id_str))
		cell_root.set(&"grid_coord", coord)
		built_cells.append(cell_root)

		var hlod_path: String = ""
		if cell_surfaces.has(coord):
			var mesh: ArrayMesh = ArrayMesh.new()
			var mat_map: Dictionary = cell_surfaces[coord]
			for mat_key: Variant in mat_map.keys():
				var st: SurfaceTool = mat_map[mat_key] as SurfaceTool
				if st != null:
					st.commit(mesh)
			if mesh.get_surface_count() > 0:
				var mesh_path: String = geo_dir + cell_id_str + "_mesh.res"
				ResourceSaver.save(mesh, mesh_path)
				var saved_mesh: Mesh = ResourceLoader.load(mesh_path) as Mesh
				var mi: MeshInstance3D = MeshInstance3D.new()
				mi.name = "StaticGeometry"
				mi.layers = CollisionLayers.RENDER_MASK_ENVIRONMENT
				mi.mesh = saved_mesh
				cell_root.add_child(mi)
				mi.owner = cell_root

		if cell_faces.has(coord):
			var faces: PackedVector3Array = cell_faces[coord]
			if not faces.is_empty():
				var col_shape: ConcavePolygonShape3D = ConcavePolygonShape3D.new()
				col_shape.set_faces(faces)
				var col_path: String = geo_dir + cell_id_str + "_col.res"
				ResourceSaver.save(col_shape, col_path)
				var saved_col: Shape3D = ResourceLoader.load(col_path) as Shape3D
				var body: StaticBody3D = StaticBody3D.new()
				body.name = "StaticCollision"
				body.collision_layer = CollisionLayers.MASK_ENVIRONMENT
				body.collision_mask = CollisionLayers.MASK_NONE
				cell_root.add_child(body)
				body.owner = cell_root
				var col_node: CollisionShape3D = CollisionShape3D.new()
				col_node.name = "CollisionShape3D"
				col_node.shape = saved_col
				body.add_child(col_node)
				col_node.owner = cell_root

		if cell_nodes.has(coord):
			var entries: Array = cell_nodes[coord]
			for entry_var: Variant in entries:
				if not (entry_var is Dictionary):
					continue
				var entry: Dictionary = entry_var as Dictionary
				var node_3d: Node3D = entry["node"] as Node3D
				var xform: Transform3D = entry["xform"] as Transform3D
				var src_root: Node = entry["src_root"] as Node
				if node_3d == null:
					continue
				_move_node(node_3d, cell_root, src_root, cell_root)
				node_3d.transform = xform

		var hlod_mesh: ArrayMesh = _build_cell_hlod_mesh(cell_root)
		if hlod_mesh != null and hlod_mesh.get_surface_count() > 0:
			hlod_path = hlod_dir + cell_id_str + "_hlod.res"
			var hlod_err: Error = ResourceSaver.save(hlod_mesh, hlod_path)
			if hlod_err != OK:
				push_warning("WorldPartitionBaker: Failed saving HLOD: " + hlod_path)
				hlod_path = ""

		var scene_path: String = out_dir + cell_id_str + ".scn"
		if _save_packed_scene(cell_root, scene_path) != OK:
			return null

		var desc: WorldCellDescriptor = WorldCellDescriptor.new()
		desc.cell_id = StringName(cell_id_str)
		desc.is_zone = false
		desc.grid_coord = coord
		var origin: Vector3 = Vector3(
			float(coord.x) * cell_size.x,
			float(coord.y) * cell_size.y,
			float(coord.z) * cell_size.z,
		)
		desc.bounds = _compute_cell_bounds(cell_root, origin, cell_size)
		desc.scene_path = scene_path
		desc.hlod_path = hlod_path
		return desc

	## Builds a visual-only cell-local HLOD [ArrayMesh] from static meshes.
	func _build_cell_hlod_mesh(cell_root: Node3D) -> ArrayMesh:
		var buckets: Dictionary = {}
		_collect_hlod_surfaces_recursive(cell_root, cell_root, buckets)
		if buckets.is_empty():
			return null
		var hlod_mesh: ArrayMesh = ArrayMesh.new()
		for mat_key: Variant in buckets.keys():
			var st: SurfaceTool = buckets[mat_key] as SurfaceTool
			if st != null:
				st.index()
				st.commit(hlod_mesh)
		return hlod_mesh if hlod_mesh.get_surface_count() > 0 else null

	## Walks [param node] and merges static [MeshInstance3D] triangles into [param buckets].
	func _collect_hlod_surfaces_recursive(
		node: Node,
		cell_root: Node3D,
		buckets: Dictionary,
	) -> void:
		for child: Node in node.get_children():
			if _is_hlod_excluded_ancestor(child):
				continue
			if child is Node3D and not (child as Node3D).visible:
				continue
			if child is MeshInstance3D:
				var mi: MeshInstance3D = child as MeshInstance3D
				if _should_include_mesh_for_hlod(mi):
					var local_xform: Transform3D = _get_transform_relative_to(mi, cell_root)
					_append_mesh_instance_to_hlod(mi, local_xform, buckets)
			_collect_hlod_surfaces_recursive(child, cell_root, buckets)

	## Returns true if [param node] starts a subtree excluded from static HLOD merging.
	func _is_hlod_excluded_ancestor(node: Node) -> bool:
		return (
			node is Skeleton3D
			or node is SubViewport
			or node is GPUParticles3D
			or node is CPUParticles3D
			or node is RigidBody3D
			or node is CharacterBody3D
		)

	## Returns true if [param mi] is eligible to contribute surfaces to a cell HLOD proxy.
	func _should_include_mesh_for_hlod(mi: MeshInstance3D) -> bool:
		if mi.mesh == null or mi.mesh.get_surface_count() == 0:
			return false
		if mi.skin != null:
			return false
		if mi.visibility_range_end > 0.0 and mi.visibility_range_end < HLOD_MIN_VISIBILITY_RANGE:
			return false
		return true

	## Appends [param mi]'s triangle surfaces in cell-local space into [param buckets].
	func _append_mesh_instance_to_hlod(
		mi: MeshInstance3D,
		local_xform: Transform3D,
		buckets: Dictionary,
	) -> void:
		if absf(local_xform.basis.determinant()) < 0.00001:
			return
		var local_aabb: AABB = mi.get_aabb()
		if local_aabb.position.is_finite() and local_aabb.size.is_finite():
			var world_aabb: AABB = local_xform * local_aabb
			var max_extent: float = maxf(
				world_aabb.size.x,
				maxf(world_aabb.size.y, world_aabb.size.z),
			)
			if max_extent < HLOD_MIN_MESH_EXTENT:
				return
		var mesh: Mesh = mi.mesh
		var normal_basis: Basis = local_xform.basis.inverse().transposed()
		var array_mesh: ArrayMesh = mesh as ArrayMesh
		for s_idx: int in range(mesh.get_surface_count()):
			if (
				array_mesh != null
				and array_mesh.surface_get_primitive_type(s_idx) != Mesh.PRIMITIVE_TRIANGLES
			):
				continue
			var arrays: Array = mesh.surface_get_arrays(s_idx)
			if arrays.size() <= Mesh.ARRAY_VERTEX:
				continue
			var raw_verts: Variant = arrays[Mesh.ARRAY_VERTEX]
			if not (raw_verts is PackedVector3Array):
				continue
			var verts: PackedVector3Array = raw_verts as PackedVector3Array
			if verts.size() < 3:
				continue
			var raw_norms: Variant = (
				arrays[Mesh.ARRAY_NORMAL] if arrays.size() > Mesh.ARRAY_NORMAL else null
			)
			var norms: PackedVector3Array = (
				raw_norms if raw_norms is PackedVector3Array else PackedVector3Array()
			)
			var raw_uvs: Variant = (
				arrays[Mesh.ARRAY_TEX_UV] if arrays.size() > Mesh.ARRAY_TEX_UV else null
			)
			var uvs: PackedVector2Array = (
				raw_uvs if raw_uvs is PackedVector2Array else PackedVector2Array()
			)
			var raw_indices: Variant = (
				arrays[Mesh.ARRAY_INDEX] if arrays.size() > Mesh.ARRAY_INDEX else null
			)
			var indices: PackedInt32Array = (
				raw_indices if raw_indices is PackedInt32Array else PackedInt32Array()
			)
			var tri_count: int = (
				floori(float(verts.size()) / 3.0)
				if indices.is_empty()
				else floori(float(indices.size()) / 3.0)
			)
			if tri_count <= 0 or tri_count > HLOD_MAX_SURFACE_TRIS:
				continue
			var raw_mat: Material = mi.material_override
			if raw_mat == null:
				raw_mat = mi.get_surface_override_material(s_idx)
			if raw_mat == null:
				raw_mat = mesh.surface_get_material(s_idx)
			var hlod_mat: Material = _resolve_hlod_material(raw_mat)
			var keep_uvs: bool = (
				hlod_mat != null
				and not hlod_mat.resource_path.is_empty()
				and not hlod_mat.resource_path.contains("::")
			)
			var st: SurfaceTool = _get_hlod_surface_tool(buckets, hlod_mat)
			for t_idx: int in range(tri_count):
				var base: int = t_idx * 3
				var i0: int = base if indices.is_empty() else indices[base]
				var i1: int = base + 1 if indices.is_empty() else indices[base + 1]
				var i2: int = base + 2 if indices.is_empty() else indices[base + 2]
				if (
					i0 < 0
					or i1 < 0
					or i2 < 0
					or i0 >= verts.size()
					or i1 >= verts.size()
					or i2 >= verts.size()
				):
					continue
				var p0: Vector3 = local_xform * verts[i0]
				var p1: Vector3 = local_xform * verts[i1]
				var p2: Vector3 = local_xform * verts[i2]
				var face_cross: Vector3 = (p1 - p0).cross(p2 - p0)
				if face_cross.length_squared() < 0.0000000001:
					continue
				var face_norm: Vector3 = face_cross.normalized()
				var tri_indices: Array[int] = [i0, i1, i2]
				var tri_positions: Array[Vector3] = [p0, p1, p2]
				for corner: int in range(3):
					var v_idx: int = tri_indices[corner]
					if v_idx < norms.size() and norms[v_idx].length_squared() > 0.0001:
						st.set_normal((normal_basis * norms[v_idx]).normalized())
					else:
						st.set_normal(face_norm)
					if keep_uvs and v_idx < uvs.size():
						st.set_uv(uvs[v_idx])
					st.add_vertex(tri_positions[corner])

	## Keeps external materials directly and replaces inline materials to avoid texture bloat.
	func _resolve_hlod_material(mat: Material) -> Material:
		if mat == null:
			return null
		if not mat.resource_path.is_empty() and not mat.resource_path.contains("::"):
			return mat
		if mat is BaseMaterial3D:
			var src_mat: BaseMaterial3D = mat as BaseMaterial3D
			var proxy_mat: StandardMaterial3D = StandardMaterial3D.new()
			proxy_mat.albedo_color = src_mat.albedo_color
			proxy_mat.roughness = src_mat.roughness
			proxy_mat.metallic = src_mat.metallic
			return proxy_mat
		return null

	## Returns or creates a [SurfaceTool] keyed by [param mat] for HLOD merging.
	func _get_hlod_surface_tool(buckets: Dictionary, mat: Material) -> SurfaceTool:
		var key: Variant = mat
		if not buckets.has(key):
			var st: SurfaceTool = SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			if mat != null:
				st.set_material(mat)
			buckets[key] = st
		return buckets[key] as SurfaceTool

	## Computes cell bounds expanded to cover all finite visual descendant AABBs.
	func _compute_cell_bounds(cell_root: Node3D, origin: Vector3, cell_size: Vector3) -> AABB:
		var cell_bounds: AABB = AABB(origin, cell_size)
		return _merge_visual_bounds_recursive(cell_root, cell_root, cell_bounds)

	## Recursively merges descendant [VisualInstance3D] AABBs into [param bounds].
	func _merge_visual_bounds_recursive(
		node: Node,
		cell_root: Node3D,
		bounds: AABB,
	) -> AABB:
		var merged: AABB = bounds
		for child: Node in node.get_children():
			if child is SubViewport:
				continue
			if child is VisualInstance3D:
				var vis: VisualInstance3D = child as VisualInstance3D
				var local_aabb: AABB = vis.get_aabb()
				if (
					local_aabb.position.is_finite()
					and local_aabb.size.is_finite()
					and local_aabb.size != Vector3.ZERO
				):
					var local_xform: Transform3D = _get_transform_relative_to(vis, cell_root)
					var world_aabb: AABB = local_xform * local_aabb
					if world_aabb.position.is_finite() and world_aabb.size.is_finite():
						var clamped_size: Vector3 = Vector3(
							clampf(world_aabb.size.x, 0.0, MAX_VISUAL_AABB_EXTENT),
							clampf(world_aabb.size.y, 0.0, MAX_VISUAL_AABB_EXTENT),
							clampf(world_aabb.size.z, 0.0, MAX_VISUAL_AABB_EXTENT),
						)
						if clamped_size != world_aabb.size:
							var center: Vector3 = world_aabb.get_center()
							world_aabb = AABB(center - clamped_size * 0.5, clamped_size)
						merged = merged.merge(world_aabb)
			merged = _merge_visual_bounds_recursive(child, cell_root, merged)
		return merged

	## Computes [param node]'s transform relative to [param ancestor] without requiring SceneTree.
	func _get_transform_relative_to(node: Node3D, ancestor: Node3D) -> Transform3D:
		var xform: Transform3D = Transform3D.IDENTITY
		var cur: Node = node
		while cur != null and cur != ancestor:
			if cur is Node3D:
				xform = (cur as Node3D).transform * xform
			cur = cur.get_parent()
		return xform

	## Populates each grid cell descriptor's [member neighbor_ids] with existing 26-neighbors.
	func _populate_neighbor_ids(manifest: WorldPartitionManifest) -> void:
		manifest.rebuild_index()
		for desc: WorldCellDescriptor in manifest.cells:
			if desc == null or desc.is_zone:
				continue
			var neighbors: PackedStringArray = PackedStringArray()
			var base: Vector3i = desc.grid_coord
			for dx: int in range(-1, 2):
				for dy: int in range(-1, 2):
					for dz: int in range(-1, 2):
						if dx == 0 and dy == 0 and dz == 0:
							continue
						var n_coord: Vector3i = base + Vector3i(dx, dy, dz)
						var n_desc: WorldCellDescriptor = manifest.get_cell_at_coord(n_coord)
						if n_desc != null and n_desc.cell_id != &"":
							neighbors.append(String(n_desc.cell_id))
			desc.neighbor_ids = neighbors

	## Returns or creates a [SurfaceTool] for ([param coord], [param mat]).
	func _get_surface_tool(
		buckets: Dictionary[Vector3i, Dictionary],
		coord: Vector3i,
		mat: Material,
	) -> SurfaceTool:
		if not buckets.has(coord):
			var new_map: Dictionary = {}
			buckets[coord] = new_map
		var map: Dictionary = buckets[coord]
		var key: Variant = mat
		if not map.has(key):
			var st: SurfaceTool = SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			if mat != null:
				st.set_material(mat)
			map[key] = st
		return map[key] as SurfaceTool

	## Returns true if [param node] belongs to any non-internal group.
	func _has_gameplay_groups(node: Node) -> bool:
		for grp: StringName in node.get_groups():
			if not String(grp).begins_with("_"):
				return true
		return false

	## Clears node ownership recursively before moving into a temporary CSG host.
	func _clear_owners_recursive(node: Node) -> void:
		node.owner = null
		for child: Node in node.get_children():
			_clear_owners_recursive(child)

	## Moves [param node] to [param new_parent] while preserving sub-scene boundaries.
	func _move_node(node: Node, new_parent: Node, old_root: Node, new_root: Node) -> void:
		var owned: Array[Node] = []
		_collect_owned(node, old_root, owned)
		for o: Node in owned:
			o.owner = null
		if node.get_parent() != null:
			node.get_parent().remove_child(node)
		new_parent.add_child(node)
		for o: Node in owned:
			o.owner = new_root

	## Collects nodes owned by [param old_root] without descending into instanced sub-scenes.
	func _collect_owned(node: Node, old_root: Node, out: Array[Node]) -> void:
		if old_root == null or node.owner == old_root:
			out.append(node)
		# Stop at sub-scene boundaries so editable-children overrides never re-own internal
		# GLB/sub-scene nodes and inline their meshes or textures when packing the cell scene.
		if node != old_root and not node.scene_file_path.is_empty():
			if old_root != null:
				_clear_editable_subscene_owners(node, old_root)
			return
		for child: Node in node.get_children():
			if old_root != null and child.owner != old_root:
				continue
			_collect_owned(child, old_root, out)

	## Clears editable-instance flags and [param old_root] ownership inside a sub-scene subtree.
	func _clear_editable_subscene_owners(sub_root: Node, old_root: Node) -> void:
		if old_root.is_ancestor_of(sub_root) and old_root.is_editable_instance(sub_root):
			old_root.set_editable_instance(sub_root, false)
		for child: Node in sub_root.get_children():
			if child.owner == old_root:
				child.owner = null
			if old_root.is_ancestor_of(child) and old_root.is_editable_instance(child):
				old_root.set_editable_instance(child, false)
			_clear_editable_subscene_owners(child, old_root)

	## Packs and saves [param root] as a binary or text [PackedScene].
	func _save_packed_scene(root: Node, path: String) -> Error:
		var packed: PackedScene = PackedScene.new()
		var err: Error = packed.pack(root)
		if err != OK:
			push_error("WorldPartitionBaker: Failed packing " + path + " err=" + str(err))
			return err
		err = ResourceSaver.save(packed, path)
		if err != OK:
			push_error("WorldPartitionBaker: Failed saving " + path + " err=" + str(err))
		return err

	## Converts a world position into a 3D cell grid coordinate.
	func _world_to_coord(pos: Vector3, cell_size: Vector3) -> Vector3i:
		return Vector3i(
			floori(pos.x / maxf(cell_size.x, 1.0)),
			floori(pos.y / maxf(cell_size.y, 1.0)),
			floori(pos.z / maxf(cell_size.z, 1.0)),
		)
