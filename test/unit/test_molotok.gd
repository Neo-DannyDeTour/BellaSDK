## Unit tests for Molotok grid math, prefab catalog, wall_3m alignment, and plugin scripts.
class_name TestMolotok
extends GutTest

## All twenty GDScript files comprising the Molotok editor plugin.
const MOLOTOK_SCRIPTS: Array[String] = [
	"res://addons/molotok/molotok_grid_math.gd",
	"res://addons/molotok/molotok_geometry_utils.gd",
	"res://addons/molotok/molotok_overlay_helper.gd",
	"res://addons/molotok/molotok_catalog.gd",
	"res://addons/molotok/molotok_thumbnail_renderer.gd",
	"res://addons/molotok/molotok_shortcuts.gd",
	"res://addons/molotok/molotok_playtest_request.gd",
	"res://addons/molotok/molotok_wall_brush.gd",
	"res://addons/molotok/molotok_topology_ops.gd",
	"res://addons/molotok/molotok_brush.gd",
	"res://addons/molotok/molotok_primitives.gd",
	"res://addons/molotok/molotok_brush_gizmo_plugin.gd",
	"res://addons/molotok/molotok_brush_tool.gd",
	"res://addons/molotok/molotok_tool_rail.gd",
	"res://addons/molotok/molotok_prefab_exporter.gd",
	"res://addons/molotok/molotok_dock.gd",
	"res://addons/molotok/molotok_placer.gd",
	"res://addons/molotok/molotok_ortho_grid_overlay.gd",
	"res://addons/molotok/molotok_viewport_controller.gd",
	"res://addons/molotok/plugin.gd",
]


## Verifies scalar and Vector3 grid snapping at 0.25m, 0.5m, 1.0m, negative coords, and guards.
func test_grid_math_snap_scalar_and_vector3() -> void:
	assert_almost_eq(
		MolotokGridMath.snap_scalar(0.38, 0.25),
		0.5,
		0.0001,
		"0.38 should snap to 0.5 at 0.25m step."
	)
	assert_almost_eq(
		MolotokGridMath.snap_scalar(-0.62, 0.5),
		-0.5,
		0.0001,
		"-0.62 should snap to -0.5 at 0.5m step."
	)
	assert_almost_eq(
		MolotokGridMath.snap_scalar(-1.74, 1.0),
		-2.0,
		0.0001,
		"-1.74 should snap to -2.0 at 1.0m step."
	)
	assert_almost_eq(
		MolotokGridMath.snap_scalar(1.37, 0.0),
		1.37,
		0.0001,
		"Non-positive step 0.0 should return input scalar unchanged."
	)
	assert_almost_eq(
		MolotokGridMath.snap_scalar(-2.19, -0.5),
		-2.19,
		0.0001,
		"Negative step should return input scalar unchanged."
	)

	var snapped_all: Vector3 = MolotokGridMath.snap_vector3(Vector3(1.13, 0.62, -2.87), 0.25, true)
	assert_eq(snapped_all, Vector3(1.25, 0.5, -2.75), "Vector3 should snap all axes at 0.25m.")

	var snapped_xz: Vector3 = MolotokGridMath.snap_vector3(Vector3(-1.3, 3.33, 2.74), 0.5, false)
	assert_eq(
		snapped_xz,
		Vector3(-1.5, 3.33, 2.5),
		"snap_y=false should snap XZ at 0.5m and keep Y unchanged."
	)

	var snapped_1m: Vector3 = MolotokGridMath.snap_vector3(Vector3(-1.6, 2.4, 3.51), 1.0, true)
	assert_eq(snapped_1m, Vector3(-2.0, 2.0, 4.0), "Vector3 should snap all axes at 1.0m.")

	var raw_vec: Vector3 = Vector3(1.23, 4.56, -7.89)
	assert_eq(
		MolotokGridMath.snap_vector3(raw_vec, 0.0, true),
		raw_vec,
		"step <= 0.0 should leave Vector3 unchanged."
	)


## Verifies stepping across GRID_PRESETS with [ / ] deltas and lower/upper clamping.
func test_grid_math_step_presets() -> void:
	var expected: Array[float] = [0.25, 0.5, 1.0, 2.0, 4.0]
	assert_eq(MolotokGridMath.GRID_PRESETS, expected, "GRID_PRESETS should match expected steps.")

	assert_almost_eq(
		MolotokGridMath.step_grid_preset(0.25, -1),
		0.25,
		0.0001,
		"Lower clamp should hold at 0.25m."
	)
	var step: float = 0.25
	for target: float in [0.5, 1.0, 2.0, 4.0]:
		step = MolotokGridMath.step_grid_preset(step, 1)
		assert_almost_eq(step, target, 0.0001, "Stepping up should reach %.2fm." % target)

	assert_almost_eq(
		MolotokGridMath.step_grid_preset(4.0, 1), 4.0, 0.0001, "Upper clamp should hold at 4.0m."
	)
	assert_almost_eq(
		MolotokGridMath.step_grid_preset(1.0, -1),
		0.5,
		0.0001,
		"Stepping down from 1.0m should reach 0.5m."
	)


## Verifies ray-plane intersection hit, parallel miss, and behind-ray miss cases.
func test_grid_math_plane_intersection() -> void:
	var hit_res: Dictionary = MolotokGridMath.intersect_plane(
		Vector3(2.0, 5.0, -3.0), Vector3(0.0, -1.0, 0.0), Vector3.UP, 1.0
	)
	var raw_hit: Variant = hit_res.get("hit", false)
	var is_hit: bool = raw_hit if raw_hit is bool else false
	var raw_point: Variant = hit_res.get("point", Vector3.ZERO)
	var hit_point: Vector3 = raw_point if raw_point is Vector3 else Vector3.ZERO
	assert_true(is_hit, "Downward ray above y=1 plane should hit.")
	assert_eq(hit_point, Vector3(2.0, 1.0, -3.0), "Plane hit point should be (2, 1, -3).")

	var parallel_res: Dictionary = MolotokGridMath.intersect_plane(
		Vector3(0.0, 2.0, 0.0), Vector3(1.0, 0.0, 0.0), Vector3.UP, 0.0
	)
	var raw_parallel: Variant = parallel_res.get("hit", true)
	var parallel_hit: bool = raw_parallel if raw_parallel is bool else true
	assert_false(parallel_hit, "Ray parallel to plane should miss.")

	var behind_res: Dictionary = MolotokGridMath.intersect_plane(
		Vector3(0.0, 2.0, 0.0), Vector3(0.0, 1.0, 0.0), Vector3.UP, 0.0
	)
	var raw_behind: Variant = behind_res.get("hit", true)
	var behind_hit: bool = raw_behind if raw_behind is bool else true
	assert_false(behind_hit, "Plane behind ray origin should miss.")


## Verifies adaptive grid step doubles when zoomed out and stays unchanged when zoomed in.
func test_grid_math_adaptive_step() -> void:
	var zoomed_out: float = MolotokGridMath.compute_adaptive_step(0.25, 8.0, 10.0)
	assert_almost_eq(
		zoomed_out, 2.0, 0.0001, "0.25m at 8 px/m (<10 px gap) should double until 2.0m (16 px)."
	)

	var zoomed_in: float = MolotokGridMath.compute_adaptive_step(0.25, 80.0, 10.0)
	assert_almost_eq(
		zoomed_in, 0.25, 0.0001, "0.25m at 80 px/m (20 px gap >= 10 px) should remain 0.25m."
	)


## Verifies catalog scanning of res://prefabs, category extraction, filtering, and factory_shells.
func test_catalog_scans_prefabs_and_filters() -> void:
	var prefabs: Array[Dictionary] = MolotokCatalog.scan_root("prefabs")
	assert_gte(prefabs.size(), 200, "res://prefabs should contain at least 200 prefab scenes.")

	var categories: Array[String] = MolotokCatalog.extract_categories(prefabs)
	assert_has(categories, "architecture", "Categories should include 'architecture'.")
	assert_has(categories, "primitives", "Categories should include 'primitives'.")
	assert_does_not_have(categories, "materials", "Categories should exclude 'materials'.")

	var arch_entries: Array[Dictionary] = MolotokCatalog.filter_entries(prefabs, "architecture", "")
	assert_gt(arch_entries.size(), 0, "Filtering by 'architecture' should return entries.")
	for entry: Dictionary in arch_entries:
		var raw_cat: Variant = entry.get("category", "")
		var cat: String = raw_cat if raw_cat is String else ""
		assert_eq(cat, "architecture", "Category filter should only yield 'architecture' items.")

	var queried: Array[Dictionary] = MolotokCatalog.filter_entries(
		prefabs, "All Categories", "stairs"
	)
	assert_gt(queried.size(), 0, "Substring query 'stairs' should match prefabs.")
	for entry: Dictionary in queried:
		var raw_name: Variant = entry.get("name", "")
		var raw_cat: Variant = entry.get("category", "")
		var raw_path: Variant = entry.get("path", "")
		var name_str: String = raw_name if raw_name is String else ""
		var cat_str: String = raw_cat if raw_cat is String else ""
		var path_str: String = raw_path if raw_path is String else ""
		var entry_name: String = name_str.to_lower()
		var entry_cat: String = cat_str.to_lower()
		var entry_path: String = path_str.to_lower()
		assert_true(
			(
				entry_name.contains("stairs")
				or entry_cat.contains("stairs")
				or entry_path.contains("stairs")
			),
			"Query match must contain 'stairs' in name, category, or path."
		)

	var shells: Array[Dictionary] = MolotokCatalog.scan_root("factory_shells")
	var found_wall_3m: bool = false
	for entry: Dictionary in shells:
		var raw_path: Variant = entry.get("path", "")
		var entry_path: String = raw_path if raw_path is String else ""
		if entry_path.ends_with("/wall_3m.tscn"):
			found_wall_3m = true
			break
	assert_true(found_wall_3m, "factory_shells scan should include wall_3m.tscn.")


## Verifies wall_3m.tscn collision shape is a BoxShape3D of exact 0.25m multiples (3.0, 4.0, 0.5).
func test_wall_3m_scene_grid_aligned_collision() -> void:
	var packed: PackedScene = (
		ResourceLoader.load("res://environment/factory_shells/wall_3m.tscn") as PackedScene
	)
	assert_not_null(packed, "wall_3m.tscn should load as PackedScene.")
	if packed == null:
		return

	var instance: Node = packed.instantiate()
	assert_not_null(instance, "wall_3m.tscn should instantiate.")
	if instance == null:
		return

	var col_shape: CollisionShape3D = (
		instance.get_node_or_null("CollisionShape3D") as CollisionShape3D
	)
	assert_not_null(col_shape, "wall_3m.tscn should contain a CollisionShape3D node.")
	if col_shape != null:
		var box: BoxShape3D = col_shape.shape as BoxShape3D
		assert_not_null(box, "wall_3m CollisionShape3D.shape should be a BoxShape3D.")
		if box != null:
			assert_eq(
				box.size,
				Vector3(3.0, 4.0, 0.5),
				"wall_3m BoxShape3D.size must be exact Vector3(3.0, 4.0, 0.5)."
			)

	instance.free()


## Verifies all twelve Molotok plugin GDScript files load cleanly as non-null GDScript resources.
func test_molotok_scripts_load_cleanly() -> void:
	for script_path: String in MOLOTOK_SCRIPTS:
		var loaded: Resource = ResourceLoader.load(script_path)
		var gd_script: GDScript = loaded as GDScript
		assert_not_null(gd_script, "%s should load cleanly as GDScript." % script_path)


## Verifies thumbnail AABB calculation, framing camera math, and deterministic cache key paths.
func test_thumbnail_renderer_aabb_and_camera_framing() -> void:
	var instance: Node3D = Node3D.new()
	var mesh_node: MeshInstance3D = MeshInstance3D.new()
	var box_mesh: BoxMesh = BoxMesh.new()
	box_mesh.size = Vector3(3.0, 4.0, 0.5)
	mesh_node.mesh = box_mesh
	instance.add_child(mesh_node)

	var aabb_info: Dictionary = MolotokThumbnailRenderer.compute_node_aabb(instance)
	instance.free()

	var raw_valid: Variant = aabb_info.get("valid", false)
	var is_valid: bool = raw_valid if raw_valid is bool else false
	assert_true(is_valid, "compute_node_aabb should detect visual geometry.")

	var raw_aabb: Variant = aabb_info.get("aabb", AABB())
	var bounds: AABB = raw_aabb if raw_aabb is AABB else AABB()
	assert_almost_eq(bounds.size.x, 3.0, 0.05, "AABB width should be ~3.0m.")
	assert_almost_eq(bounds.size.y, 4.0, 0.05, "AABB height should be ~4.0m.")
	assert_almost_eq(bounds.size.z, 0.5, 0.05, "AABB depth should be ~0.5m.")

	var cam_info: Dictionary = MolotokThumbnailRenderer.compute_camera_transform(bounds)
	var raw_pos: Variant = cam_info.get("position", Vector3.ZERO)
	var raw_target: Variant = cam_info.get("target", Vector3.ZERO)
	var raw_near: Variant = cam_info.get("near", 0.0)
	var raw_far: Variant = cam_info.get("far", 0.0)
	var cam_pos: Vector3 = raw_pos if raw_pos is Vector3 else Vector3.ZERO
	var cam_target: Vector3 = raw_target if raw_target is Vector3 else Vector3.ZERO
	var cam_near: float = raw_near if raw_near is float else 0.0
	var cam_far: float = raw_far if raw_far is float else 0.0

	assert_eq(cam_target, bounds.get_center(), "Camera target should match AABB center.")
	assert_false(bounds.has_point(cam_pos), "Framing camera must sit outside bounds.")
	assert_gt(cam_near, 0.0, "Near clip plane must be positive.")
	assert_gt(cam_far, cam_near, "Far clip plane must exceed near clip plane.")

	var cache_a: String = MolotokThumbnailRenderer.get_cache_file_path(
		"res://prefabs/primitives/prim_cube_1m.tscn", 12345, 500
	)
	var cache_b: String = MolotokThumbnailRenderer.get_cache_file_path(
		"res://prefabs/primitives/prim_cube_1m.tscn", 12345, 500
	)
	var cache_c: String = MolotokThumbnailRenderer.get_cache_file_path(
		"res://prefabs/primitives/prim_cube_1m.tscn", 99999, 500
	)
	var cache_d: String = MolotokThumbnailRenderer.get_cache_file_path(
		"res://prefabs/primitives/prim_cube_1m.tscn", 12345, 900
	)
	assert_true(
		cache_a.get_file().begins_with(MolotokThumbnailRenderer.CACHE_KEY_PREFIX),
		"Thumbnail cache file name should include version prefix."
	)
	assert_true(cache_a.ends_with(".png"), "Thumbnail cache file should be a PNG path.")
	assert_eq(cache_a, cache_b, "Cache path must be deterministic for same path and mtime.")
	assert_ne(cache_a, cache_c, "Cache path must change when scene mtime changes.")
	assert_ne(cache_a, cache_d, "Cache path must change when material mtime changes.")


## Verifies MolotokWallBrush solid mesh, flush cut, outward extrude, niche, cutout, and arch.
func test_wall_brush_solid_cut_extrude_niche_and_arch() -> void:
	var brush: MolotokWallBrush = MolotokWallBrush.new()
	brush.rebuild_mesh()

	var mesh_inst: MeshInstance3D = brush.get_node_or_null("BrushMesh") as MeshInstance3D
	var col_shape: CollisionShape3D = brush.get_node_or_null("BrushCollision") as CollisionShape3D
	assert_not_null(mesh_inst, "MolotokWallBrush should create BrushMesh child.")
	assert_not_null(col_shape, "MolotokWallBrush should create BrushCollision child.")
	assert_eq(mesh_inst.layers, 1, "BrushMesh should sit on render layer 1.")
	assert_true(
		col_shape.shape is ConvexPolygonShape3D,
		"BrushCollision.shape should be a ConvexPolygonShape3D."
	)
	assert_false(
		col_shape.shape is ConcavePolygonShape3D,
		"BrushCollision.shape must never be ConcavePolygonShape3D."
	)

	var solid_mesh: ArrayMesh = mesh_inst.mesh as ArrayMesh
	assert_not_null(solid_mesh, "Solid wall should generate an ArrayMesh.")
	var solid_aabb: AABB = solid_mesh.get_aabb()
	assert_almost_eq(solid_aabb.size.x, 4.0, 0.001, "Default wall width should be 4.0m.")
	assert_almost_eq(solid_aabb.size.y, 3.0, 0.001, "Default wall height should be 3.0m.")
	assert_almost_eq(solid_aabb.size.z, 0.25, 0.001, "Default wall depth should be 0.25m.")

	var cut_idx: int = brush.add_cut(-0.5, 0.5, 1.0, 2.0)
	assert_eq(cut_idx, 0, "First cut should return index 0.")

	var hit_inside: Dictionary = brush.hit_test_front_face(
		Vector3(0.0, 1.5, 3.0), Vector3(0.0, 0.0, -1.0)
	)
	var raw_hit: Variant = hit_inside.get("hit", false)
	var raw_cut_i: Variant = hit_inside.get("cut_index", -1)
	var raw_near_top: Variant = hit_inside.get("near_top_edge", true)
	assert_true(raw_hit if raw_hit is bool else false, "Front ray should hit wall face.")
	assert_eq(raw_cut_i if raw_cut_i is int else -1, 0, "Center ray should hit cut 0.")
	assert_false(
		raw_near_top if raw_near_top is bool else true,
		"Center of cut should not report near_top_edge."
	)

	var hit_top: Dictionary = brush.hit_test_front_face(
		Vector3(0.0, 1.95, 3.0), Vector3(0.0, 0.0, -1.0)
	)
	var raw_hit_top: Variant = hit_top.get("near_top_edge", false)
	assert_true(
		raw_hit_top if raw_hit_top is bool else false,
		"Ray near y=1.95 should report near_top_edge."
	)

	brush.set_cut_extrude(0, 0.5)
	var ext_aabb: AABB = (mesh_inst.mesh as ArrayMesh).get_aabb()
	assert_almost_eq(
		ext_aabb.position.z + ext_aabb.size.z,
		0.625,
		0.001,
		"Outward extrude +0.5m should extend front face to z=+0.625m."
	)

	brush.set_cut_extrude(0, -0.125)
	var niche_aabb: AABB = (mesh_inst.mesh as ArrayMesh).get_aabb()
	assert_almost_eq(
		niche_aabb.size.z, 0.25, 0.001, "Recessed niche -0.125m should keep wall depth at 0.25m."
	)
	var niche_arrays: Array = (mesh_inst.mesh as ArrayMesh).surface_get_arrays(0)
	var niche_verts: PackedVector3Array = niche_arrays[Mesh.ARRAY_VERTEX]
	var has_niche_back_vert: bool = false
	for vert: Vector3 in niche_verts:
		if (
			absf(vert.x) <= 0.51
			and vert.y >= 0.99
			and vert.y <= 2.01
			and is_equal_approx(vert.z, 0.0)
		):
			has_niche_back_vert = true
			break
	assert_true(has_niche_back_vert, "Recessed niche should place back cap vertices at z=0.0.")

	brush.set_cut_extrude(0, -0.25)
	var hole_arrays: Array = (mesh_inst.mesh as ArrayMesh).surface_get_arrays(0)
	var hole_verts: PackedVector3Array = hole_arrays[Mesh.ARRAY_VERTEX]
	var hole_norms: PackedVector3Array = hole_arrays[Mesh.ARRAY_NORMAL]
	assert_eq(hole_verts.size(), hole_norms.size(), "Every vertex should have a normal.")
	var has_sill_up_normal: bool = false
	for idx: int in range(hole_verts.size()):
		if is_equal_approx(hole_verts[idx].y, 1.0) and hole_norms[idx].y > 0.9:
			has_sill_up_normal = true
			break
	assert_true(has_sill_up_normal, "Through-window cutout should emit upward-facing sill.")

	brush.set_cut_arch(0, 0.5, 8)
	var arch_arrays: Array = (mesh_inst.mesh as ArrayMesh).surface_get_arrays(0)
	var arch_verts: PackedVector3Array = arch_arrays[Mesh.ARRAY_VERTEX]
	var found_crown: bool = false
	for vert: Vector3 in arch_verts:
		if is_equal_approx(vert.x, 0.0) and is_equal_approx(vert.y, 2.5):
			found_crown = true
			break
	assert_true(found_crown, "Arched cutout should place crown vertices at (0.0, 2.5).")
	_assert_convex_only_collisions(brush, "Arched MolotokWallBrush")

	var overlap_idx: int = brush.add_cut(-0.2, 1.2, 0.8, 2.2)
	assert_eq(overlap_idx, 1, "Overlapping second cut should clamp safely without error.")
	assert_gt((mesh_inst.mesh as ArrayMesh).get_surface_count(), 0, "Clamped mesh stays valid.")

	brush.free()


## Verifies MolotokShortcuts event matching, modifier checks, and ConfigFile persistence.
func test_molotok_shortcuts_match_and_persistence() -> void:
	var shortcuts: MolotokShortcuts = MolotokShortcuts.new()

	var wall_ev: InputEventKey = InputEventKey.new()
	wall_ev.pressed = true
	wall_ev.echo = false
	wall_ev.keycode = KEY_B
	wall_ev.shift_pressed = true
	assert_true(
		shortcuts.matches_event(&"tool_wall", wall_ev),
		"Shift+B should match default tool_wall shortcut."
	)

	wall_ev.shift_pressed = false
	assert_false(
		shortcuts.matches_event(&"tool_wall", wall_ev),
		"Plain B without Shift must not match tool_wall."
	)

	wall_ev.shift_pressed = true
	wall_ev.echo = true
	assert_false(
		shortcuts.matches_event(&"tool_wall", wall_ev), "Key echo events must not match shortcuts."
	)

	var grid_ev: InputEventKey = InputEventKey.new()
	grid_ev.pressed = true
	grid_ev.keycode = KEY_BRACKETLEFT
	assert_true(
		shortcuts.matches_event(&"grid_smaller", grid_ev),
		"[ should match default grid_smaller shortcut."
	)

	var test_cfg_path: String = "user://test_molotok_shortcuts.cfg"
	shortcuts.set_binding(&"tool_wall", int(KEY_W), true, false, true)
	assert_eq(
		shortcuts.format_shortcut(&"tool_wall"),
		"Ctrl+Alt+W",
		"Rebound shortcut label should format as Ctrl+Alt+W."
	)
	var save_err: Error = shortcuts.save_to_config(test_cfg_path)
	assert_eq(save_err, OK, "Saving shortcuts ConfigFile should succeed.")

	var reloaded: MolotokShortcuts = MolotokShortcuts.new()
	var load_err: Error = reloaded.load_from_config(test_cfg_path)
	assert_eq(load_err, OK, "Loading shortcuts ConfigFile should succeed.")
	assert_eq(
		reloaded.format_shortcut(&"tool_wall"),
		"Ctrl+Alt+W",
		"Reloaded shortcuts should preserve Ctrl+Alt+W."
	)

	var rebound_ev: InputEventKey = InputEventKey.new()
	rebound_ev.pressed = true
	rebound_ev.keycode = KEY_W
	rebound_ev.ctrl_pressed = true
	rebound_ev.alt_pressed = true
	assert_true(
		reloaded.matches_event(&"tool_wall", rebound_ev),
		"Reloaded binding should match Ctrl+Alt+W."
	)

	DirAccess.remove_absolute(test_cfg_path)


## Verifies MolotokPrefabExporter writes an editable MolotokBrush .tscn with convex colliders.
func test_molotok_prefab_exporter_saves_valid_scene() -> void:
	var brush: MolotokWallBrush = MolotokWallBrush.new()
	brush.wall_width = 4.0
	brush.wall_height = 3.0
	brush.wall_depth = 0.25
	brush.add_cut(-0.6, 0.6, 0.9, 2.0)
	brush.set_cut_extrude(0, -0.25)
	brush.set_cut_arch(0, 0.4, 8)

	var test_dir: String = "user://test_molotok_export"
	var res: Dictionary = MolotokPrefabExporter.save_brush_as_prefab(
		brush, "test_arch_wall", test_dir
	)
	brush.free()

	var raw_ok: Variant = res.get("ok", false)
	var raw_path: Variant = res.get("path", "")
	var ok: bool = raw_ok if raw_ok is bool else false
	var saved_path: String = raw_path if raw_path is String else ""
	assert_true(ok, "Exporter should succeed for valid MolotokWallBrush.")
	assert_true(FileAccess.file_exists(saved_path), "Exported .tscn file should exist on disk.")

	var packed: PackedScene = ResourceLoader.load(saved_path) as PackedScene
	assert_not_null(packed, "Exported .tscn should load as PackedScene.")
	if packed != null:
		var inst: Node = packed.instantiate()
		assert_true(inst is MolotokBrush, "Exported prefab root should be MolotokBrush.")
		assert_true(inst is StaticBody3D, "Exported prefab root should extend StaticBody3D.")
		var body: StaticBody3D = inst as StaticBody3D
		if body != null:
			assert_eq(body.collision_layer, 1, "Exported StaticBody3D collision_layer must be 1.")
			assert_eq(body.collision_mask, 0, "Exported StaticBody3D collision_mask must be 0.")
			var mesh_node: MeshInstance3D = body.get_node_or_null("BrushMesh") as MeshInstance3D
			assert_not_null(mesh_node, "Exported prefab should have BrushMesh child.")
			if mesh_node != null:
				assert_eq(mesh_node.layers, 1, "Exported MeshInstance3D layers must be 1.")
				assert_not_null(mesh_node.mesh, "Exported MeshInstance3D must contain a Mesh.")
			_assert_convex_only_collisions(body, "Exported MolotokBrush prefab")
		if inst != null:
			inst.free()

	if FileAccess.file_exists(saved_path):
		DirAccess.remove_absolute(saved_path)
	if DirAccess.dir_exists_absolute(test_dir):
		DirAccess.remove_absolute(test_dir)


## Verifies resolve_prefab_path normalizes colliding names and output directories consistently.
func test_molotok_prefab_exporter_resolve_prefab_path() -> void:
	assert_eq(
		MolotokPrefabExporter.resolve_prefab_path("Custom Wall", "user://prefab_dir/"),
		"user://prefab_dir/custom_wall.tscn",
		"Spaces and uppercase should sanitize to snake_case .tscn path."
	)
	assert_eq(
		MolotokPrefabExporter.resolve_prefab_path("custom_wall.tscn", "user://prefab_dir"),
		"user://prefab_dir/custom_wall.tscn",
		"Equivalent .tscn name should resolve to the same target path."
	)
	assert_eq(
		MolotokPrefabExporter.resolve_prefab_path("my_arch", ""),
		"res://prefabs/custom/my_arch.tscn",
		"Empty out_dir should fall back to res://prefabs/custom."
	)
	assert_eq(
		MolotokPrefabExporter.resolve_prefab_path("   ", "user://prefab_dir"),
		"",
		"Blank prefab names should resolve to an empty path."
	)


## Verifies save_brush_as_prefab blocks overwrites by default and allows explicit overwrite.
func test_molotok_prefab_exporter_overwrite_guard() -> void:
	var test_dir: String = "user://test_molotok_overwrite_guard"
	var first_brush: MolotokWallBrush = MolotokWallBrush.new()
	first_brush.wall_width = 4.0
	first_brush.wall_height = 3.0
	first_brush.wall_depth = 0.25

	var first_res: Dictionary = MolotokPrefabExporter.save_brush_as_prefab(
		first_brush, "Custom Wall", test_dir
	)
	first_brush.free()
	var first_ok: Variant = first_res.get("ok", false)
	var first_path_raw: Variant = first_res.get("path", "")
	var saved_path: String = first_path_raw if first_path_raw is String else ""
	assert_true(first_ok if first_ok is bool else false, "Initial prefab save should succeed.")
	assert_true(FileAccess.file_exists(saved_path), "Initial prefab file should exist on disk.")
	var original_text: String = FileAccess.get_file_as_string(saved_path)

	var second_brush: MolotokWallBrush = MolotokWallBrush.new()
	second_brush.wall_width = 8.0
	second_brush.wall_height = 5.0
	second_brush.wall_depth = 0.5

	var blocked_res: Dictionary = MolotokPrefabExporter.save_brush_as_prefab(
		second_brush, "custom_wall.tscn", test_dir
	)
	var blocked_ok: Variant = blocked_res.get("ok", true)
	var blocked_exists: Variant = blocked_res.get("exists", false)
	var blocked_path_raw: Variant = blocked_res.get("path", "")
	var blocked_err_raw: Variant = blocked_res.get("error", "")
	var blocked_err: String = blocked_err_raw if blocked_err_raw is String else ""
	assert_false(
		blocked_ok if blocked_ok is bool else true,
		"Colliding sanitized prefab name must fail when allow_overwrite is false."
	)
	assert_true(
		blocked_exists if blocked_exists is bool else false,
		"Blocked overwrite result must set exists=true."
	)
	assert_eq(
		blocked_path_raw if blocked_path_raw is String else "",
		saved_path,
		"Blocked overwrite result must return the colliding target path."
	)
	assert_false(
		blocked_err.is_empty(), "Blocked overwrite result must include a descriptive error message."
	)
	assert_eq(
		FileAccess.get_file_as_string(saved_path),
		original_text,
		"Blocked overwrite must not modify the existing prefab file on disk."
	)

	var overwrite_res: Dictionary = MolotokPrefabExporter.save_brush_as_prefab(
		second_brush, "custom_wall.tscn", test_dir, true
	)
	second_brush.free()
	var overwrite_ok: Variant = overwrite_res.get("ok", false)
	assert_true(
		overwrite_ok if overwrite_ok is bool else false,
		"Explicit allow_overwrite=true should replace the existing prefab."
	)
	assert_ne(
		FileAccess.get_file_as_string(saved_path),
		original_text,
		"Explicit overwrite should update the prefab file contents on disk."
	)

	if FileAccess.file_exists(saved_path):
		DirAccess.remove_absolute(saved_path)
	if DirAccess.dir_exists_absolute(test_dir):
		DirAccess.remove_absolute(test_dir)


## Verifies MolotokDock overwrite confirmation dialog emits confirm and cancel signals cleanly.
func test_molotok_dock_overwrite_dialog_signals() -> void:
	var dock: MolotokDock = MolotokDock.new()
	add_child_autofree(dock)

	var confirmed_names: Array[String] = []
	var cancel_count: Array[int] = [0]
	dock.save_prefab_overwrite_confirmed.connect(
		func(prefab_name: String) -> void: confirmed_names.append(prefab_name)
	)
	dock.save_prefab_overwrite_canceled.connect(func() -> void: cancel_count[0] += 1)

	dock.open_overwrite_prefab_dialog("Custom Wall", "res://prefabs/custom/custom_wall.tscn")
	assert_not_null(dock._overwrite_dialog, "Overwrite confirmation dialog should be created.")
	assert_true(
		dock._overwrite_dialog.dialog_text.contains("custom_wall.tscn"),
		"Overwrite dialog should display the colliding prefab filename."
	)
	dock._overwrite_dialog.confirmed.emit()
	assert_eq(
		confirmed_names,
		["Custom Wall"],
		"Confirming overwrite dialog should emit save_prefab_overwrite_confirmed with prefab name."
	)

	dock.open_overwrite_prefab_dialog("Custom Wall", "res://prefabs/custom/custom_wall.tscn")
	dock._overwrite_dialog.canceled.emit()
	assert_eq(
		cancel_count[0], 1, "Canceling overwrite dialog should emit save_prefab_overwrite_canceled."
	)


## Verifies MolotokPlacer.single_shot defaults true, disarms on click, and stays armed with Shift.
func test_placer_single_shot_disarms_after_stamp() -> void:
	var placer: MolotokPlacer = MolotokPlacer.new()
	assert_true(placer.single_shot, "MolotokPlacer.single_shot should default to true.")

	var edited_root: Node3D = Node3D.new()
	var cam: Camera3D = Camera3D.new()
	edited_root.add_child(cam)
	add_child_autofree(edited_root)

	var armed: bool = placer.arm("res://prefabs/primitives/prim_cube_1m.tscn", edited_root)
	assert_true(armed, "Placer should arm prim_cube_1m.tscn cleanly.")
	assert_true(placer.is_armed(), "Placer should report armed before click.")

	var shift_click: InputEventMouseButton = InputEventMouseButton.new()
	shift_click.button_index = MOUSE_BUTTON_LEFT
	shift_click.pressed = true
	shift_click.shift_pressed = true
	placer.handle_3d_input(cam, shift_click, edited_root, null, null)
	assert_true(placer.is_armed(), "Shift+Click should keep placer armed for multi-stamp.")

	var single_click: InputEventMouseButton = InputEventMouseButton.new()
	single_click.button_index = MOUSE_BUTTON_LEFT
	single_click.pressed = true
	single_click.shift_pressed = false
	placer.handle_3d_input(cam, single_click, edited_root, null, null)
	assert_false(placer.is_armed(), "Plain Left Click with single_shot=true should disarm.")

	var stamped_count: int = 0
	for child: Node in edited_root.get_children():
		if child != cam and child.name != &"MolotokGhostPreview":
			stamped_count += 1
	assert_eq(stamped_count, 2, "Two stamps should have been added under edited_root.")

	placer.cancel()
	await wait_process_frames(2)


## Verifies MolotokBrush creation, raycast_face from all 6 angles, and convex-only colliders.
func test_molotok_brush_creation_and_raycast_all_angles() -> void:
	var brush: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	assert_not_null(brush, "Box MolotokBrush should be created.")
	assert_eq(brush.collision_layer, 1, "MolotokBrush collision_layer should be 1.")
	assert_eq(brush.collision_mask, 0, "MolotokBrush collision_mask should be 0.")

	var mesh_inst: MeshInstance3D = brush.get_node_or_null("BrushMesh") as MeshInstance3D
	assert_not_null(mesh_inst, "MolotokBrush should create BrushMesh child.")
	if mesh_inst != null:
		assert_eq(mesh_inst.layers, 1, "BrushMesh should sit on render layer 1.")
		assert_not_null(mesh_inst.mesh, "BrushMesh should contain a built ArrayMesh.")
	_assert_convex_only_collisions(brush, "Box MolotokBrush")

	var rays: Array[Dictionary] = [
		{"origin": Vector3(0.0, 0.0, 4.0), "dir": Vector3(0.0, 0.0, -1.0), "norm": Vector3.BACK},
		{"origin": Vector3(0.0, 0.0, -4.0), "dir": Vector3(0.0, 0.0, 1.0), "norm": Vector3.FORWARD},
		{"origin": Vector3(4.0, 0.0, 0.0), "dir": Vector3(-1.0, 0.0, 0.0), "norm": Vector3.RIGHT},
		{"origin": Vector3(-4.0, 0.0, 0.0), "dir": Vector3(1.0, 0.0, 0.0), "norm": Vector3.LEFT},
		{"origin": Vector3(0.0, 4.0, 0.0), "dir": Vector3(0.0, -1.0, 0.0), "norm": Vector3.UP},
		{"origin": Vector3(0.0, -4.0, 0.0), "dir": Vector3(0.0, 1.0, 0.0), "norm": Vector3.DOWN},
	]
	for spec: Dictionary in rays:
		var raw_origin: Variant = spec.get("origin", Vector3.ZERO)
		var raw_dir: Variant = spec.get("dir", Vector3.FORWARD)
		var raw_norm: Variant = spec.get("norm", Vector3.UP)
		var origin: Vector3 = raw_origin if raw_origin is Vector3 else Vector3.ZERO
		var dir: Vector3 = raw_dir if raw_dir is Vector3 else Vector3.FORWARD
		var exp_norm: Vector3 = raw_norm if raw_norm is Vector3 else Vector3.UP
		var hit_res: Dictionary = brush.raycast_face(origin, dir)
		var raw_hit: Variant = hit_res.get("hit", false)
		var raw_hit_norm: Variant = hit_res.get("normal", Vector3.ZERO)
		var is_hit: bool = raw_hit if raw_hit is bool else false
		var hit_norm: Vector3 = raw_hit_norm if raw_hit_norm is Vector3 else Vector3.ZERO
		assert_true(is_hit, "Raycast from %s should hit box face." % str(origin))
		assert_gt(hit_norm.dot(exp_norm), 0.99, "Hit normal should match %s." % str(exp_norm))

	var miss_res: Dictionary = brush.raycast_face(Vector3(5.0, 5.0, 4.0), Vector3(0.0, 0.0, -1.0))
	var raw_miss: Variant = miss_res.get("hit", true)
	assert_false(raw_miss if raw_miss is bool else true, "Off-bounds ray should miss.")
	brush.free()


## Verifies MolotokBrush vertex move, edge move, edge subdivide, and delete_face.
func test_molotok_brush_vertex_edge_subdivide_and_delete() -> void:
	var brush: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	var initial_verts: int = brush.vertices.size()
	var initial_faces: int = brush.faces.size()
	assert_eq(initial_verts, 8, "Box should start with 8 vertices.")
	assert_eq(initial_faces, 6, "Box should start with 6 faces.")

	brush.move_vertex(2, Vector3(2.0, 3.0, -1.0))
	var moved_mesh: ArrayMesh = (
		(brush.get_node_or_null("BrushMesh") as MeshInstance3D).mesh as ArrayMesh
	)
	assert_almost_eq(moved_mesh.get_aabb().size.x, 3.0, 0.01, "Moved vertex should widen X to 3m.")
	assert_almost_eq(moved_mesh.get_aabb().size.y, 3.0, 0.01, "Moved vertex should raise Y to 3m.")

	var edges: Array[Vector2i] = brush.get_unique_edges()
	assert_eq(edges.size(), 12, "Box should have 12 unique edges.")
	var edge: Vector2i = edges[0]
	var prev_v0: Vector3 = brush.vertices[edge.x]
	var prev_v1: Vector3 = brush.vertices[edge.y]
	brush.move_edge(edge.x, edge.y, Vector3(0.0, 0.5, 0.0))
	assert_eq(brush.vertices[edge.x], prev_v0 + Vector3(0.0, 0.5, 0.0), "Edge v0 should offset.")
	assert_eq(brush.vertices[edge.y], prev_v1 + Vector3(0.0, 0.5, 0.0), "Edge v1 should offset.")

	var mid_idx: int = brush.subdivide_edge(edge.x, edge.y, 0.5)
	assert_eq(mid_idx, initial_verts, "Subdividing edge should append 1 vertex.")
	assert_eq(
		brush.vertices[mid_idx],
		brush.vertices[edge.x].lerp(brush.vertices[edge.y], 0.5),
		"Subdivided vertex should sit at edge midpoint."
	)

	var deleted: bool = brush.delete_face(0)
	assert_true(deleted, "delete_face(0) should succeed.")
	assert_eq(brush.faces.size(), initial_faces - 1, "Deleting 1 face should leave 5 faces.")
	assert_false(brush.delete_face(99), "Out-of-range delete_face should return false.")
	brush.free()


## Verifies MolotokBrush inset_face, outward extrude, and flush through-cut auto-dissolve.
func test_molotok_brush_inset_extrude_and_flush_dissolve() -> void:
	var brush: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.WALL, {"width": 4.0, "height": 3.0, "depth": 0.25}
	)
	var front_hit: Dictionary = brush.raycast_face(Vector3(0.0, 1.5, 2.0), Vector3(0.0, 0.0, -1.0))
	var raw_fhit: Variant = front_hit.get("hit", false)
	var raw_fidx: Variant = front_hit.get("face_idx", -1)
	assert_true(raw_fhit if raw_fhit is bool else false, "Front ray should hit wall face.")
	var front_idx: int = raw_fidx if raw_fidx is int else -1

	var inner_idx: int = brush.inset_face(front_idx, Vector2(-0.5, -0.5), Vector2(0.5, 0.5))
	assert_gte(inner_idx, 0, "inset_face should return a valid inner face index.")

	var out_idx: int = brush.extrude_face(inner_idx, 0.5)
	assert_eq(out_idx, inner_idx, "Outward extrude should return extruded cap face index.")
	var ext_aabb: AABB = (
		((brush.get_node_or_null("BrushMesh") as MeshInstance3D).mesh as ArrayMesh).get_aabb()
	)
	assert_almost_eq(
		ext_aabb.position.z + ext_aabb.size.z,
		0.625,
		0.005,
		"Outward +0.5m extrude from z=0.125 should reach z=0.625."
	)

	var flush_res: int = brush.extrude_face(out_idx, -0.75)
	assert_eq(flush_res, -1, "Pushing flush to back face should auto-dissolve and return -1.")

	var tunnel_ray: Dictionary = brush.raycast_face(Vector3(0.0, 1.5, 2.0), Vector3(0.0, 0.0, -1.0))
	var raw_thit: Variant = tunnel_ray.get("hit", true)
	assert_false(
		raw_thit if raw_thit is bool else true,
		"Flush through-cut must leave zero interior walls blocking center ray."
	)

	var pier_ray: Dictionary = brush.raycast_face(Vector3(1.5, 1.5, 2.0), Vector3(0.0, 0.0, -1.0))
	var raw_phit: Variant = pier_ray.get("hit", false)
	assert_true(raw_phit if raw_phit is bool else false, "Solid wall pier should remain intact.")
	_assert_convex_only_collisions(brush, "Through-cut MolotokBrush")
	brush.free()


## Verifies MolotokBrush clip_by_plane for KEEP_FRONT, KEEP_BACK, and KEEP_BOTH.
func test_molotok_brush_clip_by_plane_modes() -> void:
	var cut_plane: Plane = Plane(Vector3.RIGHT, 0.0)

	var b_front: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 4.0, "height": 2.0, "depth": 2.0}
	)
	var res_f: Dictionary = b_front.clip_by_plane(cut_plane, MolotokBrush.KEEP_FRONT)
	var raw_f_ok: Variant = res_f.get("ok", false)
	assert_true(raw_f_ok if raw_f_ok is bool else false, "KEEP_FRONT clip should succeed.")
	for v: Vector3 in b_front.vertices:
		assert_gte(v.x, -0.002, "KEEP_FRONT vertices must lie in x >= 0 half-space.")
	b_front.free()

	var b_back: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 4.0, "height": 2.0, "depth": 2.0}
	)
	var res_b: Dictionary = b_back.clip_by_plane(cut_plane, MolotokBrush.KEEP_BACK)
	var raw_b_ok: Variant = res_b.get("ok", false)
	assert_true(raw_b_ok if raw_b_ok is bool else false, "KEEP_BACK clip should succeed.")
	for v: Vector3 in b_back.vertices:
		assert_lte(v.x, 0.002, "KEEP_BACK vertices must lie in x <= 0 half-space.")
	b_back.free()

	var b_both: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 4.0, "height": 2.0, "depth": 2.0}
	)
	var res_both: Dictionary = b_both.clip_by_plane(cut_plane, MolotokBrush.KEEP_BOTH)
	var raw_both_ok: Variant = res_both.get("ok", false)
	var raw_back_node: Variant = res_both.get("back", null)
	assert_true(raw_both_ok if raw_both_ok is bool else false, "KEEP_BOTH clip should succeed.")
	assert_true(
		raw_back_node is MolotokBrush, "KEEP_BOTH should spawn a second MolotokBrush for back half."
	)
	if raw_back_node is MolotokBrush:
		var back_half: MolotokBrush = raw_back_node as MolotokBrush
		for v: Vector3 in b_both.vertices:
			assert_gte(v.x, -0.002, "KEEP_BOTH front vertices must lie in x >= 0.")
		for v: Vector3 in back_half.vertices:
			assert_lte(v.x, 0.002, "KEEP_BOTH back vertices must lie in x <= 0.")
		_assert_convex_only_collisions(back_half, "Clipped back half")
		back_half.free()
	_assert_convex_only_collisions(b_both, "Clipped front half")
	b_both.free()


## Verifies MolotokBrush.from_wall_brush and MolotokBrush.from_mesh welding and merging.
func test_molotok_brush_from_wall_and_from_mesh() -> void:
	var wall: MolotokWallBrush = MolotokWallBrush.new()
	wall.wall_width = 4.0
	wall.wall_height = 3.0
	wall.wall_depth = 0.25
	wall.add_cut(-0.5, 0.5, 0.0, 2.0)
	wall.set_cut_extrude(0, -0.25)
	wall.position = Vector3(3.0, 0.0, -2.0)

	var converted: MolotokBrush = MolotokBrush.from_wall_brush(wall)
	assert_not_null(converted, "from_wall_brush should return a valid MolotokBrush.")
	if converted != null:
		assert_eq(converted.position, wall.position, "from_wall_brush should preserve transform.")
		var door_ray: Dictionary = converted.raycast_face(
			Vector3(0.0, 1.0, 2.0), Vector3(0.0, 0.0, -1.0)
		)
		var raw_dhit: Variant = door_ray.get("hit", true)
		assert_false(
			raw_dhit if raw_dhit is bool else true,
			"Converted doorway wall should stay open through door cutout."
		)
		_assert_convex_only_collisions(converted, "Converted MolotokWallBrush")
		converted.free()
	wall.free()

	var box_mesh: BoxMesh = BoxMesh.new()
	box_mesh.size = Vector3(2.0, 1.0, 0.5)
	var imported: MolotokBrush = MolotokBrush.from_mesh(box_mesh)
	assert_not_null(imported, "from_mesh should import a BoxMesh.")
	if imported != null:
		assert_eq(imported.vertices.size(), 8, "from_mesh should weld BoxMesh into 8 vertices.")
		assert_eq(imported.faces.size(), 6, "from_mesh should merge 12 BoxMesh tris into 6 quads.")
		_assert_convex_only_collisions(imported, "Imported BoxMesh brush")
		imported.free()


## Verifies all 8 MolotokPrimitives ShapeTypes and make_opening_wall with convex-only colliders.
func test_molotok_primitives_all_shapes_and_opening_wall() -> void:
	var shape_types: Array[MolotokPrimitives.ShapeType] = [
		MolotokPrimitives.ShapeType.WALL,
		MolotokPrimitives.ShapeType.FLOOR_CEILING,
		MolotokPrimitives.ShapeType.BOX,
		MolotokPrimitives.ShapeType.WEDGE_RAMP,
		MolotokPrimitives.ShapeType.CYLINDER,
		MolotokPrimitives.ShapeType.ARCH,
		MolotokPrimitives.ShapeType.SPHERE_DOME,
		MolotokPrimitives.ShapeType.STAIRS,
	]
	for shape_t: MolotokPrimitives.ShapeType in shape_types:
		var brush: MolotokBrush = MolotokPrimitives.create_brush(shape_t, {})
		assert_not_null(brush, "Primitive shape %d should create a MolotokBrush." % int(shape_t))
		if brush != null:
			assert_gt(brush.vertices.size(), 0, "Shape %d should have vertices." % int(shape_t))
			assert_gt(brush.faces.size(), 0, "Shape %d should have faces." % int(shape_t))
			var mesh_inst: MeshInstance3D = brush.get_node_or_null("BrushMesh") as MeshInstance3D
			assert_not_null(mesh_inst, "Shape %d should create BrushMesh." % int(shape_t))
			if mesh_inst != null:
				assert_not_null(
					mesh_inst.mesh, "Shape %d BrushMesh.mesh must exist." % int(shape_t)
				)
			_assert_convex_only_collisions(brush, "Primitive %d" % int(shape_t))
			brush.free()

	var openings: Array[Rect2] = [Rect2(-0.5, 0.0, 1.0, 2.0)]
	var open_data: Dictionary = MolotokPrimitives.make_opening_wall(4.0, 3.0, 0.25, openings)
	var open_brush: MolotokBrush = MolotokBrush.new()
	var raw_ov: Variant = open_data.get("vertices", PackedVector3Array())
	var raw_of: Variant = open_data.get("faces", [])
	open_brush.vertices = raw_ov if raw_ov is PackedVector3Array else PackedVector3Array()
	var typed_of: Array[Dictionary] = []
	if raw_of is Array:
		for item: Variant in raw_of as Array:
			if item is Dictionary:
				typed_of.append(item as Dictionary)
	open_brush.faces = typed_of
	open_brush.rebuild_mesh()

	var center_ray: Dictionary = open_brush.raycast_face(
		Vector3(0.0, 1.0, 2.0), Vector3(0.0, 0.0, -1.0)
	)
	var raw_chit: Variant = center_ray.get("hit", true)
	assert_false(
		raw_chit if raw_chit is bool else true,
		"make_opening_wall doorway opening should let center ray pass."
	)
	var pier_ray: Dictionary = open_brush.raycast_face(
		Vector3(1.5, 1.5, 2.0), Vector3(0.0, 0.0, -1.0)
	)
	var raw_phit: Variant = pier_ray.get("hit", false)
	assert_true(raw_phit if raw_phit is bool else false, "make_opening_wall solid pier should hit.")
	var col_count: int = _assert_convex_only_collisions(open_brush, "Opening wall")
	assert_gt(col_count, 1, "Opening wall must decompose into >1 non-blocking convex hull.")
	open_brush.free()


## Verifies MolotokGridMath direction snap, edge-aligned wall pose, and 1:1 ortho pan delta.
func test_grid_math_wall_snap_and_ortho_pan() -> void:
	var snap_90: Vector2 = MolotokGridMath.snap_direction_xz(Vector2(4.0, 0.25), 90.0)
	assert_almost_eq(snap_90.x, 1.0, 0.0001, "90-deg snap should lock +X wobble to +X.")
	assert_almost_eq(snap_90.y, 0.0, 0.0001, "90-deg snap should zero Z wobble.")

	var snap_45: Vector2 = MolotokGridMath.snap_direction_xz(Vector2(1.0, 0.9), 45.0)
	var expected_45: Vector2 = Vector2(1.0, 1.0).normalized()
	assert_almost_eq(snap_45.x, expected_45.x, 0.001, "45-deg snap X should match diagonal.")
	assert_almost_eq(snap_45.y, expected_45.y, 0.001, "45-deg snap Y should match diagonal.")

	var pose: Dictionary = MolotokGridMath.compute_edge_aligned_wall_pose(
		Vector3(0.0, 0.0, 0.0), Vector3(3.88, 0.0, 0.25), 0.25, 0.25, 90.0
	)
	var raw_w: Variant = pose.get("width", 0.0)
	var raw_yaw: Variant = pose.get("yaw", 99.0)
	var raw_center: Variant = pose.get("center", Vector3.ZERO)
	assert_almost_eq(raw_w if raw_w is float else 0.0, 4.0, 0.0001, "Width should snap to 4.0m.")
	assert_almost_eq(raw_yaw if raw_yaw is float else 99.0, 0.0, 0.0001, "90-deg yaw must be 0.")
	assert_eq(
		raw_center if raw_center is Vector3 else Vector3.ZERO,
		Vector3(2.0, 0.0, 0.125),
		"Edge-aligned 0.25m wall center should offset +0.125m so back edge sits flush at z=0."
	)

	var cam: Camera3D = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.keep_aspect = Camera3D.KEEP_HEIGHT
	cam.size = 10.0
	add_child_autofree(cam)
	var pan_h: Vector3 = MolotokGridMath.compute_ortho_pan_delta(
		Vector2(50.0, -25.0), cam, Vector2(800.0, 500.0)
	)
	assert_almost_eq(pan_h.x, -1.0, 0.0001, "50px right at 0.02 m/px should pan camera -1.0m X.")
	assert_almost_eq(pan_h.y, -0.5, 0.0001, "25px up at 0.02 m/px should pan camera -0.5m Y.")
	assert_almost_eq(pan_h.z, 0.0, 0.0001, "Pan delta along view axis Z should be 0.")

	cam.keep_aspect = Camera3D.KEEP_WIDTH
	var pan_w: Vector3 = MolotokGridMath.compute_ortho_pan_delta(
		Vector2(80.0, 0.0), cam, Vector2(800.0, 500.0)
	)
	assert_almost_eq(
		pan_w.x, -1.0, 0.0001, "KEEP_WIDTH 80px at 10/800=0.0125 m/px should pan -1.0m X."
	)


## Verifies MolotokBrushTool.sync_selection switches active target cleanly between brushes.
func test_brush_tool_sync_selection_switches_target() -> void:
	var tool: MolotokBrushTool = MolotokBrushTool.new()
	var brush_1: MolotokBrush = MolotokPrimitives.create_brush(MolotokPrimitives.ShapeType.BOX, {})
	var brush_2: MolotokBrush = MolotokPrimitives.create_brush(MolotokPrimitives.ShapeType.BOX, {})
	var wall_1: MolotokWallBrush = MolotokWallBrush.new()
	var wall_2: MolotokWallBrush = MolotokWallBrush.new()

	var sel_1: Array[Node] = [brush_1]
	tool.sync_selection(sel_1)
	assert_eq(tool.get_selected_poly_brush(), brush_1, "Selection should target brush_1.")

	var sel_2: Array[Node] = [brush_2]
	tool.sync_selection(sel_2)
	assert_eq(tool.get_selected_poly_brush(), brush_2, "Selection should switch to brush_2.")

	var sel_w1: Array[Node] = [wall_1]
	tool.sync_selection(sel_w1)
	assert_null(tool.get_selected_poly_brush(), "Selecting wall should clear poly brush target.")
	assert_eq(tool.get_selected_brush(), wall_1, "Selection should target wall_1.")

	var sel_w2: Array[Node] = [wall_2]
	tool.sync_selection(sel_w2)
	assert_eq(tool.get_selected_brush(), wall_2, "Selection should switch to wall_2.")

	var empty_sel: Array[Node] = []
	tool.sync_selection(empty_sel)
	assert_null(tool.get_selected_poly_brush(), "Empty selection should clear poly brush.")
	assert_null(tool.get_selected_brush(), "Empty selection should clear wall brush.")

	brush_1.free()
	brush_2.free()
	wall_1.free()
	wall_2.free()


## Verifies dissolve_edges merges coplanar faces, prunes collinear verts, and rejects bad edges.
func test_topology_ops_dissolve_edges() -> void:
	var brush: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	var orig_edges: Array[Vector2i] = brush.get_unique_edges()
	var non_cop: Dictionary = brush.dissolve_edges([orig_edges[0]])
	assert_false(
		bool(non_cop.get("ok", true)),
		"Dissolving a 90-degree corner edge between non-coplanar faces must fail."
	)
	assert_eq(brush.faces.size(), 6, "Failed dissolve must not mutate brush faces.")

	# Loop-cut the box so 4 coplanar pairs of quads exist, then dissolve all 4 new edges.
	var cut_res: Dictionary = brush.connect_vertices_or_loop_cut([], [orig_edges[0]])
	assert_true(bool(cut_res.get("ok", false)), "Loop cut should succeed before dissolve.")
	assert_eq(brush.vertices.size(), 12, "Loop-cut box should have 12 vertices.")
	assert_eq(brush.faces.size(), 10, "Loop-cut box should have 10 faces.")

	var cut_edges: Array[Vector2i] = []
	var raw_ne: Variant = cut_res.get("new_edges", [])
	if raw_ne is Array:
		for item: Variant in raw_ne as Array:
			if item is Vector2i:
				cut_edges.append(item as Vector2i)
	assert_eq(cut_edges.size(), 4, "Loop cut on a box should create 4 coplanar interior edges.")

	var diss_res: Dictionary = brush.dissolve_edges(cut_edges)
	assert_true(bool(diss_res.get("ok", false)), "Dissolving all 4 loop-cut edges should succeed.")
	assert_eq(brush.faces.size(), 6, "Dissolving loop cut should restore 6 faces.")
	assert_eq(
		brush.vertices.size(),
		8,
		"Collinear 2-valence midpoint vertices should be pruned back to 8."
	)
	_assert_convex_only_collisions(brush, "Dissolved MolotokBrush")

	# Boundary edge rejection: delete 1 face so its perimeter edges become boundary edges.
	brush.delete_face(0)
	var boundary_edge: Vector2i = Vector2i(-1, -1)
	for e: Vector2i in brush.get_unique_edges():
		var inc_count: int = 0
		for f_dict: Dictionary in brush.faces:
			var loop: PackedInt32Array = f_dict.get("indices", PackedInt32Array())
			for i: int in range(loop.size()):
				var a: int = loop[i]
				var b: int = loop[(i + 1) % loop.size()]
				if (a == e.x and b == e.y) or (a == e.y and b == e.x):
					inc_count += 1
					break
		if inc_count == 1:
			boundary_edge = e
			break
	assert_gte(boundary_edge.x, 0, "Open box should have a boundary edge.")
	var bnd_res: Dictionary = brush.dissolve_edges([boundary_edge])
	assert_false(bool(bnd_res.get("ok", true)), "Dissolving a boundary edge must fail.")
	brush.free()


## Verifies detach_faces partitions faces, prunes orphan verts, and preserves transform.
func test_topology_ops_detach_faces() -> void:
	var brush: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	brush.position = Vector3(4.0, 1.0, -3.0)

	var empty_res: Dictionary = brush.detach_faces([])
	assert_false(bool(empty_res.get("ok", true)), "Detaching empty face list must fail.")

	var all_res: Dictionary = brush.detach_faces([0, 1, 2, 3, 4, 5])
	assert_false(bool(all_res.get("ok", true)), "Detaching all faces from a brush must fail.")

	var det_res: Dictionary = brush.detach_faces([0])
	assert_true(bool(det_res.get("ok", false)), "Detaching 1 face from a box should succeed.")
	assert_eq(brush.faces.size(), 5, "Source brush should retain 5 faces.")
	assert_eq(brush.vertices.size(), 8, "Remaining 5 box faces still reference all 8 corners.")

	var detached: MolotokBrush = det_res.get("detached_brush", null) as MolotokBrush
	assert_not_null(detached, "detach_faces should construct a detached MolotokBrush.")
	if detached != null:
		assert_eq(detached.faces.size(), 1, "Detached brush should contain 1 face.")
		assert_eq(detached.vertices.size(), 4, "Detached single quad should prune to 4 vertices.")
		assert_eq(detached.position, brush.position, "Detached brush should preserve transform.")
		_assert_convex_only_collisions(detached, "Detached MolotokBrush")
		detached.free()

	_assert_convex_only_collisions(brush, "Remaining MolotokBrush")
	brush.free()


## Verifies merge_brushes transforms, welds within WELD_EPS, and removes flush seam faces.
func test_topology_ops_merge_brushes() -> void:
	var b1: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	var b2: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	b1.position = Vector3(0.0, 0.0, 0.0)
	b2.position = Vector3(2.0, 0.0, 0.0)

	var single_res: Dictionary = b1.merge_brushes([])
	assert_false(bool(single_res.get("ok", true)), "Merging with no other brushes must fail.")

	var merge_res: Dictionary = b1.merge_brushes([b2])
	assert_true(bool(merge_res.get("ok", false)), "Merging two adjacent boxes should succeed.")
	assert_eq(int(merge_res.get("welded_count", 0)), 4, "4 shared seam vertices should weld.")
	assert_eq(
		int(merge_res.get("removed_seam_faces", 0)),
		2,
		"2 flush opposing interior seam faces should be removed."
	)
	assert_eq(b1.vertices.size(), 12, "Two welded 2x2x2 boxes should have 12 unique vertices.")
	assert_eq(b1.faces.size(), 10, "Merged boxes without seam faces should have 10 exterior faces.")
	_assert_convex_only_collisions(b1, "Merged MolotokBrush")

	b1.free()
	b2.free()


## Verifies MolotokTopologyOps.connect_vertices_or_loop_cut for vertex chords and quad-ring cuts.
func test_topology_ops_connect_vertices_and_loop_cut() -> void:
	var brush: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	var f0_loop: PackedInt32Array = brush.faces[0].get("indices", PackedInt32Array())
	assert_eq(f0_loop.size(), 4, "Box face 0 should be a quad.")

	var one_v: Dictionary = brush.connect_vertices_or_loop_cut([f0_loop[0]], [])
	assert_false(bool(one_v.get("ok", true)), "Connecting fewer than 2 vertices must fail.")

	var adj_v: Dictionary = brush.connect_vertices_or_loop_cut([f0_loop[0], f0_loop[1]], [])
	assert_false(bool(adj_v.get("ok", true)), "Connecting already-adjacent vertices must fail.")

	var conn_res: Dictionary = brush.connect_vertices_or_loop_cut([f0_loop[0], f0_loop[2]], [])
	assert_true(
		bool(conn_res.get("ok", false)), "Connecting opposite quad vertices should succeed."
	)
	assert_eq(str(conn_res.get("mode", "")), "connect", "Result mode should be 'connect'.")
	assert_eq(brush.faces.size(), 7, "Splitting 1 quad into 2 tris should yield 7 faces.")
	_assert_convex_only_collisions(brush, "Connected MolotokBrush")
	brush.free()

	var box2: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	var e0: Vector2i = box2.get_unique_edges()[0]
	var lc_res: Dictionary = box2.connect_vertices_or_loop_cut([], [e0])
	assert_true(bool(lc_res.get("ok", false)), "Loop cut on box edge should succeed.")
	assert_eq(str(lc_res.get("mode", "")), "loop_cut", "Result mode should be 'loop_cut'.")
	assert_eq(box2.vertices.size(), 12, "Loop cut on box should insert 4 midpoint vertices.")
	assert_eq(box2.faces.size(), 10, "Loop cut on box should split 4 ring quads into 8.")
	_assert_convex_only_collisions(box2, "Loop-cut MolotokBrush")
	box2.free()


## Verifies MolotokTopologyOps.bridge_edges builds outward-facing quads with matching material.
func test_topology_ops_bridge_edges() -> void:
	var brush: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	var interior_edges: Array[Vector2i] = brush.get_unique_edges()
	var bad_res: Dictionary = brush.bridge_edges([interior_edges[0], interior_edges[1]])
	assert_false(bool(bad_res.get("ok", true)), "Bridging closed interior edges must fail.")

	var expected_norm: Vector3 = brush.get_face_normal(0)
	var raw_del_loop: Variant = brush.faces[0].get("indices", PackedInt32Array())
	var deleted_loop: PackedInt32Array = (
		(raw_del_loop as PackedInt32Array).duplicate()
		if raw_del_loop is PackedInt32Array
		else PackedInt32Array()
	)
	var custom_mat: StandardMaterial3D = StandardMaterial3D.new()
	for i: int in range(brush.faces.size()):
		var fd: Dictionary = brush.faces[i]
		fd["material"] = custom_mat
		brush.faces[i] = fd

	# Remove face 0; its opposite edges (v0,v1) and (v2,v3) become open border edges.
	var p0: Vector3 = brush.vertices[deleted_loop[0]]
	var p1: Vector3 = brush.vertices[deleted_loop[1]]
	var p2: Vector3 = brush.vertices[deleted_loop[2]]
	var p3: Vector3 = brush.vertices[deleted_loop[3]]
	brush.delete_face(0)

	var v0: int = -1
	var v1: int = -1
	var v2: int = -1
	var v3: int = -1
	for i: int in range(brush.vertices.size()):
		if brush.vertices[i].distance_to(p0) < 0.001:
			v0 = i
		elif brush.vertices[i].distance_to(p1) < 0.001:
			v1 = i
		elif brush.vertices[i].distance_to(p2) < 0.001:
			v2 = i
		elif brush.vertices[i].distance_to(p3) < 0.001:
			v3 = i

	var bridge_res: Dictionary = brush.bridge_edges([Vector2i(v0, v1), Vector2i(v2, v3)])
	assert_true(
		bool(bridge_res.get("ok", false)), "Bridging two opposite open edges should succeed."
	)
	assert_eq(int(bridge_res.get("created_faces", 0)), 1, "Bridging 2 edges should create 1 quad.")
	assert_eq(brush.faces.size(), 6, "Bridging missing box face should restore 6 faces.")

	var bridged_idx: int = brush.faces.size() - 1
	var bridged_norm: Vector3 = brush.get_face_normal(bridged_idx)
	assert_gt(
		bridged_norm.dot(expected_norm),
		0.99,
		"Bridged quad normal should face outward matching original face."
	)
	assert_eq(
		brush.faces[bridged_idx].get("material", null),
		custom_mat,
		"Bridged quad should inherit adjacent face material."
	)
	_assert_convex_only_collisions(brush, "Bridged MolotokBrush")
	brush.free()


## Verifies all 5 topology shortcuts register, match without B/Shift+B conflict, and persist.
func test_molotok_shortcuts_topology_ops() -> void:
	var shortcuts: MolotokShortcuts = MolotokShortcuts.new()
	var expected_actions: Array[StringName] = [
		&"dissolve_edge",
		&"detach_faces",
		&"merge_brushes",
		&"connect_or_loop_cut",
		&"bridge_edges",
	]
	for act: StringName in expected_actions:
		assert_has(
			MolotokShortcuts.ACTION_ORDER, act, "ACTION_ORDER should include %s." % String(act)
		)

	assert_eq(shortcuts.format_shortcut(&"dissolve_edge"), "Backspace")
	assert_eq(shortcuts.format_shortcut(&"detach_faces"), "Alt+N")
	assert_eq(shortcuts.format_shortcut(&"merge_brushes"), "M")
	assert_eq(shortcuts.format_shortcut(&"connect_or_loop_cut"), "V")
	assert_eq(shortcuts.format_shortcut(&"bridge_edges"), "B")

	var plain_b: InputEventKey = InputEventKey.new()
	plain_b.pressed = true
	plain_b.keycode = KEY_B
	plain_b.shift_pressed = false
	assert_true(shortcuts.matches_event(&"bridge_edges", plain_b), "B should match bridge_edges.")
	assert_false(shortcuts.matches_event(&"tool_wall", plain_b), "B must not match tool_wall.")

	var shift_b: InputEventKey = InputEventKey.new()
	shift_b.pressed = true
	shift_b.keycode = KEY_B
	shift_b.shift_pressed = true
	assert_true(shortcuts.matches_event(&"tool_wall", shift_b), "Shift+B should match tool_wall.")
	assert_false(
		shortcuts.matches_event(&"bridge_edges", shift_b), "Shift+B must not match bridge_edges."
	)

	var cfg_path: String = "user://test_molotok_topology_shortcuts.cfg"
	shortcuts.set_binding(&"bridge_edges", int(KEY_J), false, false, true)
	assert_eq(shortcuts.save_to_config(cfg_path), OK, "Saving topology shortcuts should succeed.")

	var reloaded: MolotokShortcuts = MolotokShortcuts.new()
	assert_eq(reloaded.load_from_config(cfg_path), OK, "Loading topology shortcuts should succeed.")
	assert_eq(
		reloaded.format_shortcut(&"bridge_edges"), "Alt+J", "Rebound shortcut should persist."
	)
	DirAccess.remove_absolute(cfg_path)


## Verifies MolotokBrushTool multi-selection tracking and all 5 topology action wrappers.
func test_brush_tool_multi_selection_and_topology_actions() -> void:
	var tool: MolotokBrushTool = MolotokBrushTool.new()
	var b1: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	var b2: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	b2.position = Vector3(2.0, 0.0, 0.0)

	var sel_two: Array[Node] = [b1, b2]
	tool.sync_selection(sel_two)
	assert_eq(tool.get_selected_poly_brushes().size(), 2, "Tool should track 2 selected brushes.")

	var merge_res: Dictionary = tool.merge_selected_brushes(null, null)
	assert_true(bool(merge_res.get("ok", false)), "Tool merge_selected_brushes should succeed.")
	assert_eq(b1.faces.size(), 10, "Merged primary brush should have 10 faces.")

	# Multi-select vertices and connect across a face.
	tool.set_mode(int(MolotokBrushTool.ToolMode.VERTEX))
	var f0_loop: PackedInt32Array = b1.faces[0].get("indices", PackedInt32Array())
	tool.select_vertex(f0_loop[0], false)
	tool.select_vertex(f0_loop[2], true)
	assert_eq(tool.get_selected_verts().size(), 2, "Additive vertex select should hold 2 verts.")
	var conn_res: Dictionary = tool.connect_or_loop_cut_selected(null)
	assert_true(
		bool(conn_res.get("ok", false)), "Tool connect_or_loop_cut_selected should succeed."
	)

	# Multi-select faces and detach.
	tool.set_mode(int(MolotokBrushTool.ToolMode.FACE_PUSH_PULL))
	tool.select_face(0, false)
	tool.select_face(1, true)
	assert_eq(tool.get_selected_faces().size(), 2, "Additive face select should hold 2 faces.")
	var det_res: Dictionary = tool.detach_selected_faces(null, null)
	assert_true(bool(det_res.get("ok", false)), "Tool detach_selected_faces should succeed.")
	var detached: MolotokBrush = det_res.get("detached_brush", null) as MolotokBrush
	if is_instance_valid(detached):
		detached.free()

	b1.free()


## Verifies unified root presets, gameplay entities, material indexing, and asset type filtering.
func test_catalog_unified_roots_gameplay_entities_and_materials() -> void:
	var presets: Array[Dictionary] = MolotokCatalog.get_root_presets()
	var preset_paths: Array[String] = []
	var has_all: bool = false
	for preset: Dictionary in presets:
		var raw_id: Variant = preset.get("id", "")
		var raw_path: Variant = preset.get("path", "")
		var pid: String = raw_id if raw_id is String else ""
		var ppath: String = raw_path if raw_path is String else ""
		if pid == MolotokCatalog.ROOT_ALL:
			has_all = true
		else:
			preset_paths.append(ppath)

	assert_true(has_all, "Root presets must include the 'all' preset.")
	for req_path: String in MolotokCatalog.DEFAULT_ASSET_ROOTS:
		assert_has(preset_paths, req_path, "Default root presets must include %s." % req_path)

	assert_true(
		MolotokCatalog.is_material_resource_file("res://prefabs/materials/prefab_grid_grey.tres"),
		"StandardMaterial3D .tres should be recognized as a material."
	)
	assert_true(
		MolotokCatalog.is_material_resource_file("res://fake/surface.material"),
		".material extension should be recognized as a material."
	)
	assert_false(
		MolotokCatalog.is_material_resource_file(
			"res://interactables/keycards/data_keycard_g.tres"
		),
		"Non-material KeycardData .tres must not be indexed as a material."
	)
	assert_false(
		MolotokCatalog.is_material_resource_file("res://environment/factory_shells/wall_3m.tscn"),
		".tscn scene must not be classified as a material."
	)

	var interactables: Array[Dictionary] = MolotokCatalog.scan_root("interactables")
	var triggers: Array[Dictionary] = MolotokCatalog.scan_root("triggers")
	var enemies: Array[Dictionary] = MolotokCatalog.scan_root("enemies")
	var npcs: Array[Dictionary] = MolotokCatalog.scan_root("npcs")
	var assets_mats: Array[Dictionary] = MolotokCatalog.scan_root("assets_materials")
	var prefab_mats: Array[Dictionary] = MolotokCatalog.scan_root("prefabs_materials")

	assert_has(
		MolotokCatalog.DEFAULT_ASSET_ROOTS,
		"res://npcs",
		"DEFAULT_ASSET_ROOTS must include res://npcs by default."
	)
	assert_gte(npcs.size(), 4, "res://npcs default root should index at least 4 NPC scenes.")
	for npc_entry: Dictionary in npcs:
		var raw_npc_type: Variant = npc_entry.get("asset_type", "")
		assert_eq(
			raw_npc_type if raw_npc_type is String else "",
			MolotokCatalog.TYPE_GAMEPLAY_ENTITIES,
			"NPC catalog entries must be classified as Gameplay Entities."
		)

	var gameplay_scene_count: int = 0
	for group: Array[Dictionary] in [interactables, triggers, enemies, npcs]:
		for entry: Dictionary in group:
			var raw_kind: Variant = entry.get("resource_kind", "")
			var kind: String = raw_kind if raw_kind is String else ""
			if kind == "scene":
				gameplay_scene_count += 1
	assert_gte(
		gameplay_scene_count,
		144,
		"interactables, triggers, enemies, and npcs should index at least 144 gameplay scenes."
	)
	assert_gte(
		assets_mats.size() + prefab_mats.size(),
		100,
		"assets/materials and prefabs/materials should index at least 100 materials."
	)

	var all_entries: Array[Dictionary] = MolotokCatalog.scan_root(MolotokCatalog.ROOT_ALL)
	var unique_paths: Dictionary[String, bool] = {}
	for entry: Dictionary in all_entries:
		var raw_p: Variant = entry.get("path", "")
		var p: String = raw_p if raw_p is String else ""
		assert_false(unique_paths.has(p), "scan_root('all') must not emit duplicate path %s." % p)
		unique_paths[p] = true

	var prefab_prop_items: Array[Dictionary] = MolotokCatalog.filter_entries(
		all_entries, "All Categories", "", MolotokCatalog.TYPE_PREFABS_PROPS
	)
	var gameplay_items: Array[Dictionary] = MolotokCatalog.filter_entries(
		all_entries, "All Categories", "", MolotokCatalog.TYPE_GAMEPLAY_ENTITIES
	)
	var material_items: Array[Dictionary] = MolotokCatalog.filter_entries(
		all_entries, "All Categories", "", MolotokCatalog.TYPE_MATERIALS
	)
	assert_gte(prefab_prop_items.size(), 526, "All scan should include >= 526 prefab/prop scenes.")
	assert_gte(gameplay_items.size(), 144, "All scan should include >= 144 gameplay entities.")
	assert_gte(material_items.size(), 100, "All scan should include >= 100 materials.")

	var filtered_triggers: Array[Dictionary] = MolotokCatalog.filter_entries(
		all_entries, "triggers", "kill", MolotokCatalog.TYPE_GAMEPLAY_ENTITIES
	)
	assert_gt(
		filtered_triggers.size(),
		0,
		"Combined type + category + search filter should match killfield trigger."
	)


## Verifies custom asset roots configured via ProjectSettings appear in get_root_presets().
func test_catalog_configurable_project_settings_roots() -> void:
	var key: String = MolotokCatalog.SETTING_ASSET_ROOTS
	var had_prev: bool = ProjectSettings.has_setting(key)
	var prev_val: Variant = ProjectSettings.get_setting(key) if had_prev else null

	var custom_roots: PackedStringArray = MolotokCatalog.DEFAULT_ASSET_ROOTS.duplicate()
	custom_roots.append("res://custom/entities/")
	ProjectSettings.set_setting(key, custom_roots)

	var presets: Array[Dictionary] = MolotokCatalog.get_root_presets()
	var found_custom: bool = false
	for preset: Dictionary in presets:
		var raw_path: Variant = preset.get("path", "")
		var ppath: String = raw_path if raw_path is String else ""
		if ppath == "res://custom/entities":
			found_custom = true
			var raw_type: Variant = preset.get("asset_type", "")
			assert_eq(
				raw_type if raw_type is String else "",
				MolotokCatalog.TYPE_GAMEPLAY_ENTITIES,
				"Custom res://custom/entities root should infer Gameplay Entities asset type."
			)
			break
	assert_true(found_custom, "Custom root added to ProjectSettings must appear in root presets.")

	if had_prev:
		ProjectSettings.set_setting(key, prev_val)
	else:
		ProjectSettings.clear(key)


## Verifies material preview sphere creation and non-visual scene fallback icon classification.
func test_thumbnail_renderer_material_sphere_and_non_visual_fallbacks() -> void:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(0.8, 0.3, 0.2, 1.0)
	var preview_node: MeshInstance3D = MolotokThumbnailRenderer.create_material_preview_node(mat)
	assert_not_null(preview_node, "create_material_preview_node should return a MeshInstance3D.")
	assert_true(preview_node.mesh is SphereMesh, "Material preview should use a SphereMesh.")
	assert_eq(
		preview_node.material_override, mat, "Material preview should assign material_override."
	)
	var mat_aabb: Dictionary = MolotokThumbnailRenderer.compute_node_aabb(preview_node)
	preview_node.free()
	var raw_mat_valid: Variant = mat_aabb.get("valid", false)
	assert_true(
		raw_mat_valid if raw_mat_valid is bool else false,
		"Material preview sphere should produce a valid AABB for camera framing."
	)

	var killfield_packed: PackedScene = (
		ResourceLoader.load("res://triggers/killfield.tscn") as PackedScene
	)
	assert_not_null(killfield_packed, "killfield.tscn should load for fallback icon test.")
	if killfield_packed != null:
		var kf_inst: Node = killfield_packed.instantiate()
		var kf_aabb: Dictionary = MolotokThumbnailRenderer.compute_node_aabb(kf_inst)
		var raw_kf_valid: Variant = kf_aabb.get("valid", true)
		assert_false(
			raw_kf_valid if raw_kf_valid is bool else true,
			"Non-visual killfield.tscn should have invalid AABB and use fallback icon."
		)
		assert_eq(
			MolotokThumbnailRenderer.classify_non_visual_scene(
				kf_inst, "res://triggers/killfield.tscn"
			),
			"trigger",
			"killfield.tscn should classify as 'trigger'."
		)
		kf_inst.free()

	var light_node: OmniLight3D = OmniLight3D.new()
	assert_eq(
		MolotokThumbnailRenderer.classify_non_visual_scene(light_node),
		"light",
		"OmniLight3D should classify as 'light'."
	)
	light_node.free()

	var audio_node: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	assert_eq(
		MolotokThumbnailRenderer.classify_non_visual_scene(audio_node),
		"audio",
		"AudioStreamPlayer3D should classify as 'audio'."
	)
	audio_node.free()

	var script_node: Node3D = Node3D.new()
	var dummy_script: GDScript = GDScript.new()
	dummy_script.source_code = "extends Node3D\n"
	dummy_script.reload()
	script_node.set_script(dummy_script)
	assert_eq(
		MolotokThumbnailRenderer.classify_non_visual_scene(script_node),
		"script",
		"Scripted Node3D should classify as 'script'."
	)
	script_node.free()

	var trig_img: Image = MolotokThumbnailRenderer.create_fallback_icon_image("trigger", 64)
	var light_img: Image = MolotokThumbnailRenderer.create_fallback_icon_image("light", 64)
	var script_img: Image = MolotokThumbnailRenderer.create_fallback_icon_image("script", 64)
	assert_eq(trig_img.get_size(), Vector2i(64, 64), "Trigger fallback icon should match size.")
	assert_ne(
		trig_img.get_data(),
		light_img.get_data(),
		"Trigger and light fallback icons must be visually distinct."
	)
	assert_ne(
		trig_img.get_data(),
		script_img.get_data(),
		"Trigger and script fallback icons must be visually distinct."
	)


## Verifies native drag payloads emit original res:// paths and assets_manager stays disabled.
func test_dock_native_drag_payload_and_assets_manager_disabled() -> void:
	var scene_path: String = "res://triggers/killfield.tscn"
	var scene_payload: Dictionary = MolotokDock.MolotokAssetList.build_drag_payload(scene_path)
	var raw_st: Variant = scene_payload.get("type", "")
	var raw_sf: Variant = scene_payload.get("files", PackedStringArray())
	assert_eq(raw_st if raw_st is String else "", "files", "Scene drag payload type must be files.")
	var sf: PackedStringArray = raw_sf if raw_sf is PackedStringArray else PackedStringArray()
	assert_eq(sf.size(), 1, "Scene drag payload must contain 1 path.")
	assert_eq(sf[0], scene_path, "Scene drag payload must preserve original res:// path.")

	var mat_path: String = "res://prefabs/materials/prefab_grid_grey.tres"
	var mat_payload: Dictionary = MolotokDock.MolotokAssetList.build_drag_payload(mat_path)
	var raw_mt: Variant = mat_payload.get("type", "")
	var raw_mf: Variant = mat_payload.get("files", PackedStringArray())
	assert_eq(
		raw_mt if raw_mt is String else "", "files", "Material drag payload type must be files."
	)
	var mf: PackedStringArray = raw_mf if raw_mf is PackedStringArray else PackedStringArray()
	assert_eq(mf.size(), 1, "Material drag payload must contain 1 path.")
	assert_eq(mf[0], mat_path, "Material drag payload must preserve original res:// path.")
	assert_false(mf[0].contains(".godot/"), "Drag payload must never stage into .godot/.")

	var raw_enabled: Variant = ProjectSettings.get_setting(
		"editor_plugins/enabled", PackedStringArray()
	)
	var enabled_plugins: PackedStringArray = (
		raw_enabled if raw_enabled is PackedStringArray else PackedStringArray()
	)
	assert_false(
		enabled_plugins.has("res://addons/assets_manager/plugin.cfg"),
		"addons/assets_manager must remain disabled by default in project.godot."
	)
	assert_true(
		enabled_plugins.has("res://addons/molotok/plugin.cfg"),
		"addons/molotok must remain enabled in project.godot."
	)


## Verifies flip_faces builds 6-slab hollow shell colliders and preserves single-face metadata.
func test_molotok_brush_flip_faces_hollow_shell_and_single_face() -> void:
	var brush: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	var orig_normals: Array[Vector3] = []
	for f_idx: int in range(brush.faces.size()):
		orig_normals.append(brush.get_face_normal(f_idx))

	assert_true(brush.flip_faces(), "flip_faces() on box should return true.")
	assert_eq(brush.faces.size(), 6, "Flipped box should keep all 6 faces.")
	for f_idx: int in range(brush.faces.size()):
		var flipped_n: Vector3 = brush.get_face_normal(f_idx)
		assert_lt(
			flipped_n.dot(orig_normals[f_idx]),
			-0.99,
			"Face %d normal should invert after flip_faces()." % f_idx
		)

	var col_count: int = _assert_convex_only_collisions(brush, "Hollow 6-face room shell")
	assert_eq(
		col_count, 6, "Inverted 6-face box should generate 6 separate ConvexPolygonShape3D slabs."
	)
	for child: Node in brush.get_children():
		if child is CollisionShape3D:
			var cs: CollisionShape3D = child as CollisionShape3D
			var hull: ConvexPolygonShape3D = cs.shape as ConvexPolygonShape3D
			assert_not_null(hull, "Slab collider should be ConvexPolygonShape3D.")
			if hull != null:
				var min_p: Vector3 = Vector3(INF, INF, INF)
				var max_p: Vector3 = Vector3(-INF, -INF, -INF)
				for pt: Vector3 in hull.points:
					min_p = min_p.min(pt)
					max_p = max_p.max(pt)
				var slab_aabb: AABB = AABB(min_p, max_p - min_p)
				assert_false(
					slab_aabb.has_point(Vector3.ZERO),
					"Wall slab %s must not seal room center (0,0,0)." % cs.name
				)

	var inside_ray: Dictionary = brush.raycast_face(Vector3.ZERO, Vector3(0.0, 0.0, 1.0))
	var raw_ihit: Variant = inside_ray.get("hit", false)
	var raw_inorm: Variant = inside_ray.get("normal", Vector3.ZERO)
	var inside_norm: Vector3 = raw_inorm if raw_inorm is Vector3 else Vector3.ZERO
	assert_true(raw_ihit if raw_ihit is bool else false, "Interior ray should hit inward wall.")
	assert_gt(
		inside_norm.dot(Vector3.FORWARD), 0.99, "Interior +Z wall normal should point inward (-Z)."
	)

	assert_true(brush.flip_faces(), "Second flip_faces() should restore outward solid box.")
	var restored_cols: int = _assert_convex_only_collisions(brush, "Restored solid box")
	assert_eq(restored_cols, 1, "Restored outward box should use 1 solid convex hull.")

	var custom_mat: StandardMaterial3D = StandardMaterial3D.new()
	var face_zero: Dictionary = brush.faces[0]
	face_zero["material"] = custom_mat
	face_zero["uv_scale"] = Vector2(2.5, 1.5)
	face_zero["uv_offset"] = Vector2(0.25, -0.5)
	face_zero["uv_rotation"] = 0.75
	brush.faces[0] = face_zero

	assert_true(
		brush.flip_faces(PackedInt32Array([0])), "flip_faces([0]) should flip single selected face."
	)
	assert_lt(
		brush.get_face_normal(0).dot(orig_normals[0]), -0.99, "Face 0 normal should be inverted."
	)
	assert_gt(
		brush.get_face_normal(1).dot(orig_normals[1]),
		0.99,
		"Unselected face 1 normal should remain unchanged."
	)
	var updated_zero: Dictionary = brush.faces[0]
	assert_eq(updated_zero.get("material", null), custom_mat, "flip_faces must preserve material.")
	assert_eq(
		updated_zero.get("uv_scale", Vector2.ZERO),
		Vector2(2.5, 1.5),
		"flip_faces must preserve uv_scale."
	)
	assert_eq(
		updated_zero.get("uv_offset", Vector2.ZERO),
		Vector2(0.25, -0.5),
		"flip_faces must preserve uv_offset."
	)
	var raw_rot: Variant = updated_zero.get("uv_rotation", 0.0)
	assert_almost_eq(
		raw_rot if raw_rot is float else 0.0, 0.75, 0.0001, "flip_faces must preserve uv_rotation."
	)
	assert_false(
		brush.flip_faces(PackedInt32Array([99])), "Out-of-range face index should return false."
	)
	brush.free()


## Verifies MolotokBrush.thicken_faces on open sheets (keep/delete backfaces) and prefab export.
func test_molotok_brush_thicken_faces_sheet_and_export() -> void:
	var sheet: MolotokBrush = MolotokBrush.new()
	sheet.vertices = PackedVector3Array(
		[
			Vector3(-1.0, -1.0, 0.0),
			Vector3(-1.0, 1.0, 0.0),
			Vector3(1.0, 1.0, 0.0),
			Vector3(1.0, -1.0, 0.0),
		]
	)
	var sheet_faces: Array[Dictionary] = [
		MolotokBrush.make_face(PackedInt32Array([0, 1, 2, 3])),
	]
	sheet.faces = sheet_faces
	sheet.rebuild_mesh()

	var sheet_cols: int = _assert_convex_only_collisions(sheet, "Zero-thickness sheet")
	assert_eq(sheet_cols, 1, "Single-face open sheet should build 1 thin convex slab.")
	assert_false(
		sheet.thicken_faces(PackedInt32Array(), 0.0, false), "Zero thickness should return false."
	)

	assert_true(
		sheet.thicken_faces(PackedInt32Array(), 0.25, false),
		"thicken_faces with keep backfaces should succeed."
	)
	assert_eq(sheet.faces.size(), 6, "Thickened quad with backfaces kept should have 6 faces.")
	var solid_mesh: ArrayMesh = (
		(sheet.get_node_or_null("BrushMesh") as MeshInstance3D).mesh as ArrayMesh
	)
	var solid_aabb: AABB = solid_mesh.get_aabb()
	assert_almost_eq(solid_aabb.position.z, 0.0, 0.001, "Thickened slab should start at z=0.")
	assert_almost_eq(solid_aabb.size.z, 0.25, 0.001, "Thickened slab depth should be 0.25m.")
	_assert_convex_only_collisions(sheet, "Thickened quad solid")

	var rays: Array[Dictionary] = [
		{"origin": Vector3(0.0, 0.0, 2.0), "dir": Vector3(0.0, 0.0, -1.0), "norm": Vector3.BACK},
		{"origin": Vector3(0.0, 0.0, -2.0), "dir": Vector3(0.0, 0.0, 1.0), "norm": Vector3.FORWARD},
		{"origin": Vector3(2.0, 0.0, 0.125), "dir": Vector3(-1.0, 0.0, 0.0), "norm": Vector3.RIGHT},
		{"origin": Vector3(-2.0, 0.0, 0.125), "dir": Vector3(1.0, 0.0, 0.0), "norm": Vector3.LEFT},
		{"origin": Vector3(0.0, 2.0, 0.125), "dir": Vector3(0.0, -1.0, 0.0), "norm": Vector3.UP},
		{"origin": Vector3(0.0, -2.0, 0.125), "dir": Vector3(0.0, 1.0, 0.0), "norm": Vector3.DOWN},
	]
	for spec: Dictionary in rays:
		var raw_o: Variant = spec.get("origin", Vector3.ZERO)
		var raw_d: Variant = spec.get("dir", Vector3.FORWARD)
		var raw_n: Variant = spec.get("norm", Vector3.UP)
		var hit: Dictionary = sheet.raycast_face(
			raw_o if raw_o is Vector3 else Vector3.ZERO,
			raw_d if raw_d is Vector3 else Vector3.FORWARD
		)
		var raw_h: Variant = hit.get("hit", false)
		var raw_hn: Variant = hit.get("normal", Vector3.ZERO)
		var hit_norm: Vector3 = raw_hn if raw_hn is Vector3 else Vector3.ZERO
		var expected_norm: Vector3 = raw_n if raw_n is Vector3 else Vector3.UP
		assert_true(raw_h if raw_h is bool else false, "Thickened slab raycast should hit.")
		assert_gt(
			hit_norm.dot(expected_norm),
			0.99,
			"Thickened slab faces and rim quads should have outward winding."
		)

	var test_dir: String = "user://test_molotok_thicken_export"
	var export_res: Dictionary = MolotokPrefabExporter.save_brush_as_prefab(
		sheet, "thickened_trim", test_dir
	)
	var raw_ok: Variant = export_res.get("ok", false)
	var raw_path: Variant = export_res.get("path", "")
	assert_true(raw_ok if raw_ok is bool else false, "Thickened brush should export as prefab.")
	var saved_path: String = raw_path if raw_path is String else ""
	if FileAccess.file_exists(saved_path):
		DirAccess.remove_absolute(saved_path)
	if DirAccess.dir_exists_absolute(test_dir):
		DirAccess.remove_absolute(test_dir)
	sheet.free()

	var open_sheet: MolotokBrush = MolotokBrush.new()
	open_sheet.vertices = PackedVector3Array(
		[
			Vector3(-1.0, -1.0, 0.0),
			Vector3(-1.0, 1.0, 0.0),
			Vector3(1.0, 1.0, 0.0),
			Vector3(1.0, -1.0, 0.0),
		]
	)
	var open_faces: Array[Dictionary] = [
		MolotokBrush.make_face(PackedInt32Array([0, 1, 2, 3])),
	]
	open_sheet.faces = open_faces
	open_sheet.rebuild_mesh()

	assert_true(
		open_sheet.thicken_faces(PackedInt32Array(), 0.5, true),
		"thicken_faces with delete_backfaces=true should succeed."
	)
	assert_eq(
		open_sheet.faces.size(), 5, "delete_backfaces=true should leave 5 faces (front + 4 rims)."
	)
	var back_ray: Dictionary = open_sheet.raycast_face(
		Vector3(0.0, 0.0, -2.0), Vector3(0.0, 0.0, 1.0)
	)
	var raw_bhit: Variant = back_ray.get("hit", true)
	assert_false(
		raw_bhit if raw_bhit is bool else true,
		"Deleted backface should not intercept ray from behind."
	)
	_assert_convex_only_collisions(open_sheet, "Thickened quad without backface")
	open_sheet.free()


## Verifies MolotokBrushTool.flip_selected_faces and thicken_selected_faces target mode behavior.
func test_brush_tool_flip_and_thicken_selected_faces() -> void:
	var tool: MolotokBrushTool = MolotokBrushTool.new()
	assert_false(tool.flip_selected_faces(), "flip_selected_faces with no selection returns false.")
	assert_false(
		tool.thicken_selected_faces(0.25, false),
		"thicken_selected_faces with no selection returns false."
	)

	var brush: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX,
		{"width": 2.0, "height": 2.0, "depth": 2.0, "centered_y": true}
	)
	var orig_n0: Vector3 = brush.get_face_normal(0)
	var orig_n1: Vector3 = brush.get_face_normal(1)

	var sel: Array[Node] = [brush]
	tool.sync_selection(sel)
	assert_true(tool.flip_selected_faces(), "flip_selected_faces in NONE mode flips whole brush.")
	assert_lt(brush.get_face_normal(0).dot(orig_n0), -0.99, "Face 0 should flip.")
	assert_lt(brush.get_face_normal(1).dot(orig_n1), -0.99, "Face 1 should flip.")

	assert_true(tool.flip_selected_faces(), "Second flip_selected_faces restores outward normals.")
	tool.set_mode(int(MolotokBrushTool.ToolMode.FACE_PUSH_PULL))
	tool._selected_face_idx = 0
	assert_true(
		tool.flip_selected_faces(),
		"flip_selected_faces in FACE_PUSH_PULL mode flips selected face only."
	)
	assert_lt(brush.get_face_normal(0).dot(orig_n0), -0.99, "Selected face 0 should flip.")
	assert_gt(brush.get_face_normal(1).dot(orig_n1), 0.99, "Unselected face 1 stays unchanged.")

	assert_true(tool.flip_selected_faces(), "Restore face 0 outward before thickening.")
	var before_aabb: AABB = (
		((brush.get_node_or_null("BrushMesh") as MeshInstance3D).mesh as ArrayMesh).get_aabb()
	)
	assert_true(
		tool.thicken_selected_faces(0.25, true),
		"thicken_selected_faces in FACE_PUSH_PULL mode thickens selected face."
	)
	var after_aabb: AABB = (
		((brush.get_node_or_null("BrushMesh") as MeshInstance3D).mesh as ArrayMesh).get_aabb()
	)
	var volume_before: float = before_aabb.size.x * before_aabb.size.y * before_aabb.size.z
	var volume_after: float = after_aabb.size.x * after_aabb.size.y * after_aabb.size.z
	assert_gt(volume_after, volume_before + 0.5, "Thickened face should expand brush bounds.")
	_assert_convex_only_collisions(brush, "Tool-thickened brush")
	brush.free()


## Verifies flip_normals (F) and quick_thicken (G) shortcuts, persistence, and dock tooltips.
func test_molotok_shortcuts_flip_thicken_and_dock_tooltips() -> void:
	var shortcuts: MolotokShortcuts = MolotokShortcuts.new()

	var f_ev: InputEventKey = InputEventKey.new()
	f_ev.pressed = true
	f_ev.keycode = KEY_F
	assert_true(
		shortcuts.matches_event(&"flip_normals", f_ev),
		"F should match default flip_normals shortcut."
	)

	var g_ev: InputEventKey = InputEventKey.new()
	g_ev.pressed = true
	g_ev.keycode = KEY_G
	assert_true(
		shortcuts.matches_event(&"quick_thicken", g_ev),
		"G should match default quick_thicken shortcut."
	)

	var cfg_path: String = "user://test_molotok_flip_thicken_shortcuts.cfg"
	shortcuts.set_binding(&"flip_normals", int(KEY_N), true, false, false)
	shortcuts.set_binding(&"quick_thicken", int(KEY_T), false, true, false)
	assert_eq(shortcuts.save_to_config(cfg_path), OK, "Saving rebound shortcuts should succeed.")

	var reloaded: MolotokShortcuts = MolotokShortcuts.new()
	assert_eq(reloaded.load_from_config(cfg_path), OK, "Reloading shortcuts should succeed.")
	assert_eq(
		reloaded.format_shortcut(&"flip_normals"),
		"Ctrl+N",
		"Reloaded flip_normals should be Ctrl+N."
	)
	assert_eq(
		reloaded.format_shortcut(&"quick_thicken"),
		"Shift+T",
		"Reloaded quick_thicken should be Shift+T."
	)
	DirAccess.remove_absolute(cfg_path)

	var dock: MolotokDock = MolotokDock.new()
	add_child_autofree(dock)
	assert_false(
		dock.is_thicken_delete_backfaces_enabled(),
		"Delete Backfaces checkbox should default to unchecked."
	)
	dock.update_shortcut_tooltips(reloaded)
	assert_true(
		dock._flip_normals_btn.tooltip_text.contains("Ctrl+N"),
		"Flip Normals tooltip should reflect rebound shortcut."
	)
	assert_true(
		dock._quick_thicken_btn.tooltip_text.contains("Shift+T"),
		"Quick Thicken tooltip should reflect rebound shortcut."
	)


## Verifies MolotokGeometryUtils VHACD decomposition, collider pruning, triangle orientation,
## and typed dictionary readers.
func test_geometry_utils_helpers() -> void:
	# get_float & get_int
	var sample_dict: Dictionary = {
		"f_val": 2.5,
		"i_val": 7,
		"str_val": "bad",
		"null_val": null,
	}
	assert_almost_eq(
		MolotokGeometryUtils.get_float(sample_dict, "f_val", -1.0),
		2.5,
		0.0001,
		"get_float should return float value."
	)
	assert_almost_eq(
		MolotokGeometryUtils.get_float(sample_dict, "i_val", -1.0),
		7.0,
		0.0001,
		"get_float should coerce int to float."
	)
	assert_almost_eq(
		MolotokGeometryUtils.get_float(sample_dict, "missing", 3.25),
		3.25,
		0.0001,
		"get_float should return fallback for missing key."
	)
	assert_almost_eq(
		MolotokGeometryUtils.get_float(sample_dict, "str_val", 1.5),
		1.5,
		0.0001,
		"get_float should return fallback for non-numeric value."
	)
	assert_eq(
		MolotokGeometryUtils.get_int(sample_dict, "i_val", -1),
		7,
		"get_int should return int value."
	)
	assert_eq(
		MolotokGeometryUtils.get_int(sample_dict, "f_val", -1),
		2,
		"get_int should coerce float to int."
	)
	assert_eq(
		MolotokGeometryUtils.get_int(sample_dict, "missing", 9),
		9,
		"get_int should return fallback for missing key."
	)
	assert_eq(
		MolotokGeometryUtils.get_int(sample_dict, "null_val", 4),
		4,
		"get_int should return fallback for non-numeric value."
	)

	# get_vec2, get_str & get_bool
	var typed_dict: Dictionary = {
		"v2_val": Vector2(3.0, -4.0),
		"str_val": "hello",
		"bool_true": true,
		"bool_false": false,
		"wrong_type": 42,
	}
	assert_eq(
		MolotokGeometryUtils.get_vec2(typed_dict, "v2_val", Vector2.ONE),
		Vector2(3.0, -4.0),
		"get_vec2 should return stored Vector2."
	)
	assert_eq(
		MolotokGeometryUtils.get_vec2(typed_dict, "missing", Vector2(1.0, 2.0)),
		Vector2(1.0, 2.0),
		"get_vec2 should return fallback for missing key."
	)
	assert_eq(
		MolotokGeometryUtils.get_vec2(typed_dict, "wrong_type", Vector2.ZERO),
		Vector2.ZERO,
		"get_vec2 should return fallback for non-Vector2 value."
	)
	assert_eq(
		MolotokGeometryUtils.get_str(typed_dict, "str_val"),
		"hello",
		"get_str should return stored String."
	)
	assert_eq(
		MolotokGeometryUtils.get_str(typed_dict, "missing"),
		"",
		"get_str should default fallback to empty string."
	)
	assert_eq(
		MolotokGeometryUtils.get_str(typed_dict, "wrong_type", "fallback"),
		"fallback",
		"get_str should return explicit fallback for non-String value."
	)
	assert_true(
		MolotokGeometryUtils.get_bool(typed_dict, "bool_true"),
		"get_bool should return stored true."
	)
	assert_false(
		MolotokGeometryUtils.get_bool(typed_dict, "bool_false", true),
		"get_bool should return stored false even when fallback is true."
	)
	assert_false(
		MolotokGeometryUtils.get_bool(typed_dict, "missing"),
		"get_bool should default fallback to false."
	)
	assert_true(
		MolotokGeometryUtils.get_bool(typed_dict, "wrong_type", true),
		"get_bool should return explicit fallback for non-bool value."
	)

	# orient_triangle: degenerate, aligned, and flipped
	var degen: PackedVector3Array = MolotokGeometryUtils.orient_triangle(
		Vector3.ZERO, Vector3(1.0, 0.0, 0.0), Vector3(2.0, 0.0, 0.0), Vector3.UP
	)
	assert_true(degen.is_empty(), "Collinear triangle should be rejected as degenerate.")

	var v0: Vector3 = Vector3.ZERO
	var v1: Vector3 = Vector3(1.0, 0.0, 0.0)
	var v2: Vector3 = Vector3(0.0, 0.0, 1.0)
	var aligned: PackedVector3Array = MolotokGeometryUtils.orient_triangle(v0, v1, v2, Vector3.UP)
	assert_eq(aligned.size(), 4, "Valid oriented triangle should return [p0, p1, p2, norm].")
	assert_eq(aligned[0], v0, "Aligned triangle keeps v0.")
	assert_eq(aligned[1], v1, "Aligned triangle keeps v1.")
	assert_eq(aligned[2], v2, "Aligned triangle keeps v2.")
	assert_gt(aligned[3].dot(Vector3.UP), 0.99, "Aligned normal should point +Y.")

	var flipped: PackedVector3Array = MolotokGeometryUtils.orient_triangle(v0, v1, v2, Vector3.DOWN)
	assert_eq(flipped.size(), 4, "Flipped triangle should return [p0, p1, p2, norm].")
	assert_eq(flipped[0], v0, "Flipped triangle keeps v0.")
	assert_eq(flipped[1], v2, "Flipped triangle swaps p1 to v2.")
	assert_eq(flipped[2], v1, "Flipped triangle swaps p2 to v1.")
	assert_gt(flipped[3].dot(Vector3.DOWN), 0.99, "Flipped normal should point -Y.")

	# decompose_convex_shapes_vhacd: null guard and concave mesh decomposition
	assert_true(
		MolotokGeometryUtils.decompose_convex_shapes_vhacd(null).is_empty(),
		"Null mesh should return empty shape array."
	)
	var arch_brush: MolotokBrush = (
		MolotokPrimitives
		. create_brush(
			MolotokPrimitives.ShapeType.ARCH,
			{"width": 3.0, "height": 3.0, "depth": 0.5, "arch_width": 1.6, "arch_height": 2.0},
		)
	)
	var arch_mi: MeshInstance3D = arch_brush.get_node_or_null("BrushMesh") as MeshInstance3D
	assert_not_null(arch_mi, "Arch brush should build a BrushMesh child.")
	var arch_mesh: ArrayMesh = arch_mi.mesh as ArrayMesh
	var vhacd_shapes: Array[Shape3D] = MolotokGeometryUtils.decompose_convex_shapes_vhacd(arch_mesh)
	assert_gt(vhacd_shapes.size(), 0, "VHACD decomposition should produce convex shapes.")
	for shape: Shape3D in vhacd_shapes:
		assert_true(
			shape is ConvexPolygonShape3D, "VHACD output shapes must be ConvexPolygonShape3D only."
		)
	arch_brush.free()

	# prune_stale_colliders: out-of-tree frees immediately
	var out_parent: Node3D = Node3D.new()
	for idx: int in range(3):
		var cs: CollisionShape3D = CollisionShape3D.new()
		cs.name = StringName("PipeCol_%d" % idx)
		out_parent.add_child(cs)
	var stale_out: Node = out_parent.get_node("PipeCol_2")
	MolotokGeometryUtils.prune_stale_colliders(out_parent, "PipeCol_", 1)
	assert_eq(out_parent.get_child_count(), 1, "Out-of-tree prune should keep PipeCol_0 only.")
	assert_not_null(out_parent.get_node_or_null("PipeCol_0"), "PipeCol_0 should remain.")
	assert_false(is_instance_valid(stale_out), "Out-of-tree stale node should be freed.")
	out_parent.free()

	# prune_stale_colliders: in-tree uses queue_free()
	var in_parent: Node3D = Node3D.new()
	add_child_autofree(in_parent)
	for idx: int in range(3):
		var cs: CollisionShape3D = CollisionShape3D.new()
		cs.name = StringName("BrushCol_%d" % idx)
		in_parent.add_child(cs)
	var stale_in_1: Node = in_parent.get_node("BrushCol_1")
	var stale_in_2: Node = in_parent.get_node("BrushCol_2")
	MolotokGeometryUtils.prune_stale_colliders(in_parent, "BrushCol_", 1)
	assert_eq(in_parent.get_child_count(), 1, "In-tree prune should remove BrushCol_1 and 2.")
	assert_true(
		stale_in_1.is_queued_for_deletion(),
		"In-tree stale collider BrushCol_1 should be queued for deletion."
	)
	assert_true(
		stale_in_2.is_queued_for_deletion(),
		"In-tree stale collider BrushCol_2 should be queued for deletion."
	)


## Verifies MolotokOverlayHelper node lifecycle, material caching, and line/cross emission.
func test_overlay_helper_lifecycle_and_emission() -> void:
	var helper: MolotokOverlayHelper = MolotokOverlayHelper.new(&"MolotokPipeOverlay")
	var root_a: Node3D = Node3D.new()
	var root_b: Node3D = Node3D.new()
	add_child_autofree(root_a)
	add_child_autofree(root_b)

	var node_a: MeshInstance3D = helper.ensure_node(root_a)
	assert_not_null(node_a, "ensure_node should create a MeshInstance3D under root_a.")
	assert_eq(node_a.name, &"MolotokPipeOverlay", "Overlay node should use configured name.")
	assert_eq(
		node_a.cast_shadow,
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		"Overlay node should disable shadow casting."
	)
	assert_true(node_a.mesh is ImmediateMesh, "Overlay node mesh should be ImmediateMesh.")
	assert_eq(
		helper.ensure_node(root_a),
		node_a,
		"Repeated ensure_node on same parent should reuse existing MeshInstance3D."
	)

	var node_b: MeshInstance3D = helper.ensure_node(root_b)
	assert_ne(node_b, node_a, "Changing parent should recreate overlay under new root.")
	assert_eq(node_b.get_parent(), root_b, "New overlay should be attached to root_b.")
	assert_null(root_a.get_node_or_null("MolotokPipeOverlay"), "Old overlay should leave root_a.")

	var mat1: StandardMaterial3D = helper.get_material()
	var mat2: StandardMaterial3D = helper.get_material()
	assert_not_null(mat1, "get_material should create a StandardMaterial3D.")
	assert_eq(mat1, mat2, "get_material should cache and return the same instance.")
	assert_eq(mat1.shading_mode, BaseMaterial3D.SHADING_MODE_UNSHADED, "Material must be unshaded.")
	assert_true(mat1.vertex_color_use_as_albedo, "Material must use vertex color as albedo.")
	assert_eq(
		mat1.transparency,
		BaseMaterial3D.TRANSPARENCY_ALPHA,
		"Material must enable alpha transparency."
	)

	var imm: ImmediateMesh = node_b.mesh as ImmediateMesh
	imm.clear_surfaces()
	imm.surface_begin(Mesh.PRIMITIVE_LINES, mat1)
	MolotokOverlayHelper.emit_line(imm, Vector3.ZERO, Vector3.RIGHT, Color.RED)
	MolotokOverlayHelper.emit_cross(imm, Vector3(1.0, 2.0, 3.0), 0.1, Color.GREEN)
	imm.surface_end()

	assert_eq(imm.get_surface_count(), 1, "ImmediateMesh should have 1 line surface.")
	var arrays: Array = imm.surface_get_arrays(0)
	var raw_verts: Variant = arrays[Mesh.ARRAY_VERTEX]
	assert_true(raw_verts is PackedVector3Array, "Line surface should expose vertex array.")
	var verts: PackedVector3Array = (
		raw_verts if raw_verts is PackedVector3Array else PackedVector3Array()
	)
	assert_eq(verts.size(), 8, "1 line (2 verts) + 1 cross (6 verts) should emit 8 vertices.")

	helper.clear()
	assert_null(root_b.get_node_or_null("MolotokPipeOverlay"), "clear() should detach overlay.")
	assert_true(node_b.is_queued_for_deletion(), "clear() on in-tree overlay should queue_free it.")

	# Out-of-tree clear() should free immediately
	var off_root: Node3D = Node3D.new()
	var off_node: MeshInstance3D = helper.ensure_node(off_root)
	helper.clear()
	assert_false(is_instance_valid(off_node), "clear() on out-of-tree overlay should free it.")
	off_root.free()


## Verifies F9 play_from_camera shortcut matching and MolotokPlaytestRequest lifecycle.
func test_play_from_camera_shortcut_and_request_lifecycle() -> void:
	var shortcuts: MolotokShortcuts = MolotokShortcuts.new()
	assert_has(
		MolotokShortcuts.ACTION_ORDER,
		&"play_from_camera",
		"ACTION_ORDER should include play_from_camera."
	)
	assert_eq(
		shortcuts.format_shortcut(&"play_from_camera"),
		"F9",
		"Default play_from_camera shortcut should format as F9."
	)

	var f9_ev: InputEventKey = InputEventKey.new()
	f9_ev.pressed = true
	f9_ev.echo = false
	f9_ev.keycode = KEY_F9
	assert_true(
		shortcuts.matches_event(&"play_from_camera", f9_ev),
		"F9 should match default play_from_camera shortcut."
	)
	f9_ev.ctrl_pressed = true
	assert_false(
		shortcuts.matches_event(&"play_from_camera", f9_ev),
		"Ctrl+F9 must not match default play_from_camera shortcut."
	)

	var test_path: String = "user://test_molotok_playtest_request.json"
	if FileAccess.file_exists(test_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(test_path))

	var scene_a: String = "res://levels/test_room.tscn"
	var scene_b: String = "res://levels/other_room.tscn"
	var expected_pos: Vector3 = Vector3(12.5, 3.25, -7.75)
	var expected_yaw: float = 1.25
	var expected_pitch: float = -0.35

	assert_false(
		MolotokPlaytestRequest.write("", expected_pos, expected_yaw, expected_pitch, test_path),
		"Empty scene_path should be rejected by write()."
	)
	assert_false(
		FileAccess.file_exists(test_path), "Rejected write() must not create a request file."
	)

	# Round-trip write and consume-once deletion
	var base_time: float = 1700000000.0
	assert_true(
		MolotokPlaytestRequest.write(
			scene_a, expected_pos, expected_yaw, expected_pitch, test_path, base_time
		),
		"write() should succeed for valid scene_path."
	)
	assert_true(FileAccess.file_exists(test_path), "Request file should exist after write().")

	var consumed: Dictionary = MolotokPlaytestRequest.consume(scene_a, test_path, base_time + 10.0)
	assert_false(
		consumed.is_empty(), "consume() should return payload for matching active request."
	)
	assert_false(
		FileAccess.file_exists(test_path), "consume() must delete the request file after reading."
	)
	var raw_pos: Variant = consumed.get("spawn_position", Vector3.ZERO)
	var raw_yaw: Variant = consumed.get("spawn_yaw", 0.0)
	var raw_pitch: Variant = consumed.get("spawn_pitch", 0.0)
	var raw_scene: Variant = consumed.get("scene_path", "")
	assert_eq(
		raw_pos if raw_pos is Vector3 else Vector3.ZERO,
		expected_pos,
		"Round-trip spawn_position should match."
	)
	assert_almost_eq(
		float(raw_yaw) if (raw_yaw is float or raw_yaw is int) else 0.0,
		expected_yaw,
		0.0001,
		"Round-trip spawn_yaw should match."
	)
	assert_almost_eq(
		float(raw_pitch) if (raw_pitch is float or raw_pitch is int) else 0.0,
		expected_pitch,
		0.0001,
		"Round-trip spawn_pitch should match."
	)
	assert_eq(
		raw_scene if raw_scene is String else "", scene_a, "Round-trip scene_path should match."
	)

	var second_consume: Dictionary = MolotokPlaytestRequest.consume(
		scene_a, test_path, base_time + 12.0
	)
	assert_true(second_consume.is_empty(), "Second consume() must return empty dictionary.")

	# TTL expiry (> 120s) should return empty and delete the file
	assert_true(
		MolotokPlaytestRequest.write(
			scene_a, expected_pos, expected_yaw, expected_pitch, test_path, base_time
		),
		"write() should succeed before TTL expiry check."
	)
	var expired: Dictionary = MolotokPlaytestRequest.consume(
		scene_a, test_path, base_time + MolotokPlaytestRequest.TTL_SECONDS + 1.0
	)
	assert_true(expired.is_empty(), "Expired request (>120s) must return empty dictionary.")
	assert_false(
		FileAccess.file_exists(test_path),
		"Expired request file must still be deleted on consume()."
	)

	# Scene path mismatch should return empty and delete the file
	assert_true(
		MolotokPlaytestRequest.write(
			scene_a, expected_pos, expected_yaw, expected_pitch, test_path, base_time
		),
		"write() should succeed before scene mismatch check."
	)
	var mismatched: Dictionary = MolotokPlaytestRequest.consume(scene_b, test_path, base_time + 5.0)
	assert_true(mismatched.is_empty(), "Mismatched scene_path must return empty dictionary.")
	assert_false(
		FileAccess.file_exists(test_path),
		"Mismatched request file must still be deleted on consume()."
	)


## Verifies MolotokBrush per-face material, UV editing, grid align, UV copy, and serialization.
func test_molotok_brush_face_material_uv_and_copy() -> void:
	var brush: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	var mat_a: StandardMaterial3D = StandardMaterial3D.new()
	mat_a.resource_name = "TrimMat"
	mat_a.albedo_color = Color(0.9, 0.2, 0.2)

	assert_true(brush.set_face_material(0, mat_a), "set_face_material(0) should succeed.")
	assert_false(brush.set_face_material(99, mat_a), "Out-of-range set_face_material fails.")
	assert_eq(brush.get_face_material(0), mat_a, "get_face_material(0) should return mat_a.")

	var mesh_inst: MeshInstance3D = brush.get_node_or_null("BrushMesh") as MeshInstance3D
	var arr_mesh: ArrayMesh = mesh_inst.mesh as ArrayMesh
	assert_eq(
		arr_mesh.get_surface_count(),
		2,
		"Assigning a distinct material to 1 face should build a 2-surface ArrayMesh."
	)

	assert_true(
		brush.set_face_uv(0, Vector2(2.0, 0.5), Vector2(0.25, -0.5), 0.25),
		"set_face_uv(0) should succeed."
	)
	var f0: Dictionary = brush.faces[0]
	assert_eq(f0["uv_scale"], Vector2(2.0, 0.5), "uv_scale should update.")
	assert_eq(f0["uv_offset"], Vector2(0.25, -0.5), "uv_offset should update.")
	assert_almost_eq(float(f0["uv_rotation"]), 0.25, 0.0001, "uv_rotation should update.")

	var expected_keys: Array[String] = [
		"indices", "material", "uv_scale", "uv_offset", "uv_rotation"
	]
	assert_eq(f0.keys().size(), expected_keys.size(), "Face dictionary key count must not change.")
	for k: String in expected_keys:
		assert_true(f0.has(k), "Face dictionary must preserve key '%s'." % k)

	# Find two adjacent faces (front +Z and right +X) for seamless UV copy
	var front_idx: int = -1
	var right_idx: int = -1
	var back_idx: int = -1
	for i: int in range(brush.faces.size()):
		var n: Vector3 = brush.get_face_normal(i)
		if n.dot(Vector3.BACK) > 0.99:
			front_idx = i
		elif n.dot(Vector3.RIGHT) > 0.99:
			right_idx = i
		elif n.dot(Vector3.FORWARD) > 0.99:
			back_idx = i
	assert_gte(front_idx, 0, "Box should have front (+Z) face.")
	assert_gte(right_idx, 0, "Box should have right (+X) face.")
	assert_gte(back_idx, 0, "Box should have back (-Z) face.")

	brush.set_face_material(front_idx, mat_a)
	brush.set_face_uv(front_idx, Vector2(1.5, 1.5), Vector2(0.3, -0.2), 0.0)
	assert_true(
		brush.copy_face_uv(brush, front_idx, right_idx, false),
		"Seamless copy_face_uv across shared edge should succeed."
	)
	assert_eq(
		brush.get_face_material(right_idx), mat_a, "Seamless copy should assign source material."
	)
	var shared_edge: Dictionary = brush._find_shared_face_edge(brush, front_idx, right_idx)
	assert_true(bool(shared_edge.get("found", false)), "Front and right faces should share edge.")
	var p0: Vector3 = shared_edge["p0_src"] as Vector3
	var p1: Vector3 = shared_edge["p1_src"] as Vector3
	var uv_src_0: Vector2 = _eval_brush_face_uv(brush, front_idx, p0)
	var uv_dst_0: Vector2 = _eval_brush_face_uv(brush, right_idx, p0)
	var uv_src_1: Vector2 = _eval_brush_face_uv(brush, front_idx, p1)
	var uv_dst_1: Vector2 = _eval_brush_face_uv(brush, right_idx, p1)
	assert_almost_eq(uv_dst_0.x, uv_src_0.x, 0.001, "Shared edge p0 U should match seamlessly.")
	assert_almost_eq(uv_dst_0.y, uv_src_0.y, 0.001, "Shared edge p0 V should match seamlessly.")
	assert_almost_eq(uv_dst_1.x, uv_src_1.x, 0.001, "Shared edge p1 U should match seamlessly.")
	assert_almost_eq(uv_dst_1.y, uv_src_1.y, 0.001, "Shared edge p1 V should match seamlessly.")

	assert_true(
		brush.copy_face_uv(brush, front_idx, back_idx, true), "Exact copy_face_uv should succeed."
	)
	assert_eq(brush.get_face_material(back_idx), mat_a, "Exact copy should assign material.")
	assert_eq(
		brush.faces[back_idx]["uv_offset"],
		brush.faces[front_idx]["uv_offset"],
		"Exact copy should preserve uv_offset."
	)
	assert_eq(
		brush.faces[back_idx]["uv_scale"],
		brush.faces[front_idx]["uv_scale"],
		"Exact copy should preserve uv_scale."
	)

	assert_true(brush.align_face_uv_to_grid(front_idx), "align_face_uv_to_grid should succeed.")
	assert_eq(brush.faces[front_idx]["uv_scale"], Vector2.ONE, "Align UV resets uv_scale.")
	assert_eq(brush.faces[front_idx]["uv_offset"], Vector2.ZERO, "Align UV resets uv_offset.")
	assert_almost_eq(
		float(brush.faces[front_idx]["uv_rotation"]), 0.0, 0.0001, "Align UV resets uv_rotation."
	)

	# Verify .tscn roundtrip serialization preserves face UV metadata cleanly
	var scene_path: String = "user://test_molotok_face_uv_roundtrip.tscn"
	var packed: PackedScene = PackedScene.new()
	assert_eq(packed.pack(brush), OK, "Packing MolotokBrush should succeed.")
	assert_eq(ResourceSaver.save(packed, scene_path), OK, "Saving .tscn should succeed.")
	var reloaded_packed: PackedScene = ResourceLoader.load(scene_path) as PackedScene
	assert_not_null(reloaded_packed, "Saved .tscn should reload.")
	if reloaded_packed != null:
		var reloaded_brush: MolotokBrush = reloaded_packed.instantiate() as MolotokBrush
		assert_not_null(reloaded_brush, "Reloaded scene should instantiate MolotokBrush.")
		if reloaded_brush != null:
			assert_eq(
				reloaded_brush.faces[back_idx]["uv_offset"],
				Vector2(0.3, -0.2),
				"Reloaded .tscn should preserve per-face uv_offset."
			)
			assert_eq(
				reloaded_brush.faces[back_idx]["uv_scale"],
				Vector2(1.5, 1.5),
				"Reloaded .tscn should preserve per-face uv_scale."
			)
			reloaded_brush.free()
	if FileAccess.file_exists(scene_path):
		DirAccess.remove_absolute(scene_path)
	brush.free()


## Verifies Texture Lock UV compensation across move_vertex, move_edge, and extrude_face.
func test_molotok_brush_texture_lock_vertex_edge_and_extrude() -> void:
	var brush: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	var front_idx: int = -1
	for i: int in range(brush.faces.size()):
		if brush.get_face_normal(i).dot(Vector3.BACK) > 0.99:
			front_idx = i
			break
	assert_gte(front_idx, 0, "Box should have a +Z front face.")

	brush.set_face_uv(front_idx, Vector2(2.0, 2.0), Vector2(0.1, 0.2), 0.0)
	var front_indices: PackedInt32Array = brush.faces[front_idx]["indices"] as PackedInt32Array
	var v0: int = front_indices[0]
	var v1: int = front_indices[1]
	var orig_v0_pos: Vector3 = brush.vertices[v0]
	var orig_uv_v0: Vector2 = _eval_brush_face_uv(brush, front_idx, orig_v0_pos)

	# 1. move_vertex with texture_lock=true keeps v0 UV anchored
	var delta_v: Vector3 = Vector3(0.5, 0.25, 0.0)
	brush.move_vertex(v0, orig_v0_pos + delta_v, true)
	var locked_uv_v0: Vector2 = _eval_brush_face_uv(brush, front_idx, brush.vertices[v0])
	assert_almost_eq(
		locked_uv_v0.x, orig_uv_v0.x, 0.001, "Texture Lock move_vertex should anchor U."
	)
	assert_almost_eq(
		locked_uv_v0.y, orig_uv_v0.y, 0.001, "Texture Lock move_vertex should anchor V."
	)

	# 2. move_edge with texture_lock=true keeps edge UVs anchored
	var before_edge_uv: Vector2 = _eval_brush_face_uv(brush, front_idx, brush.vertices[v1])
	brush.move_edge(v0, v1, Vector3(-0.25, 0.5, 0.0), true)
	var after_edge_uv: Vector2 = _eval_brush_face_uv(brush, front_idx, brush.vertices[v1])
	assert_almost_eq(
		after_edge_uv.x, before_edge_uv.x, 0.001, "Texture Lock move_edge should anchor U."
	)
	assert_almost_eq(
		after_edge_uv.y, before_edge_uv.y, 0.001, "Texture Lock move_edge should anchor V."
	)

	# 3. extrude_face with texture_lock=true compensates newly created side faces
	var ext_brush: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	var ext_face_count_before: int = ext_brush.faces.size()
	var ext_front: int = -1
	for i: int in range(ext_brush.faces.size()):
		if ext_brush.get_face_normal(i).dot(Vector3.BACK) > 0.99:
			ext_front = i
			break
	ext_brush.extrude_face(ext_front, 1.0, true)
	assert_gt(
		ext_brush.faces.size(), ext_face_count_before, "Extrude should append side wall faces."
	)
	var any_side_compensated: bool = false
	for i: int in range(ext_face_count_before, ext_brush.faces.size()):
		var side_off: Vector2 = ext_brush.faces[i]["uv_offset"] as Vector2
		if side_off.length_squared() > 0.01:
			any_side_compensated = true
			break
	assert_true(
		any_side_compensated,
		"extrude_face with texture_lock=true should compensate side face uv_offset."
	)
	ext_brush.free()
	brush.free()


## Verifies MolotokBrushTool RMB eyedropper, UV copy, Shift+T apply, and drag face snapshots.
func test_molotok_brush_tool_face_texturing_rmb_and_snapshots() -> void:
	var root: Node3D = Node3D.new()
	add_child_autofree(root)

	var cam: Camera3D = Camera3D.new()
	cam.position = Vector3(0.0, 1.0, 5.0)
	root.add_child(cam)
	cam.look_at(Vector3(0.0, 1.0, 0.0), Vector3.UP)

	var brush: MolotokBrush = MolotokPrimitives.create_brush(
		MolotokPrimitives.ShapeType.BOX, {"width": 2.0, "height": 2.0, "depth": 2.0}
	)
	root.add_child(brush)

	var front_idx: int = -1
	var right_idx: int = -1
	for i: int in range(brush.faces.size()):
		var n: Vector3 = brush.get_face_normal(i)
		if n.dot(Vector3.BACK) > 0.99:
			front_idx = i
		elif n.dot(Vector3.RIGHT) > 0.99:
			right_idx = i

	var custom_mat: StandardMaterial3D = StandardMaterial3D.new()
	custom_mat.resource_name = "BrickMat"
	brush.set_face_material(front_idx, custom_mat)

	var tool: MolotokBrushTool = MolotokBrushTool.new()
	tool.set_mode(int(MolotokBrushTool.ToolMode.FACE_PUSH_PULL))
	var sel_nodes: Array[Node] = [brush]
	tool.sync_selection(sel_nodes)

	var picked_mats: Array[Material] = []
	tool.active_material_changed.connect(func(m: Material) -> void: picked_mats.append(m))

	# Shift+RMB eyedropper over front face center
	var screen_pt: Vector2 = cam.unproject_position(Vector3(0.0, 1.0, 1.0))
	var shift_rmb: InputEventMouseButton = InputEventMouseButton.new()
	shift_rmb.button_index = MOUSE_BUTTON_RIGHT
	shift_rmb.pressed = true
	shift_rmb.shift_pressed = true
	shift_rmb.position = screen_pt
	var res_eyedrop: int = tool.handle_3d_input(cam, shift_rmb, root, null, null)
	assert_eq(res_eyedrop, EditorPlugin.AFTER_GUI_INPUT_STOP, "Shift+RMB should be consumed.")
	assert_true(tool.is_active(), "Shift+RMB eyedropper must not cancel the active tool.")
	assert_eq(tool.get_active_material(), custom_mat, "Eyedropper should set active material.")
	assert_eq(picked_mats.size(), 1, "Eyedropper should emit active_material_changed once.")

	# Apply active material to right face
	tool.select_face(right_idx, false)
	assert_true(
		tool.apply_active_material_to_selected_faces(),
		"apply_active_material_to_selected_faces should succeed."
	)
	assert_eq(
		brush.get_face_material(right_idx),
		custom_mat,
		"Selected face should receive active material."
	)

	# Shift+Alt+RMB exact UV copy from right face to front face
	brush.set_face_uv(right_idx, Vector2(3.0, 3.0), Vector2(0.5, 0.75), 0.1)
	var shift_alt_rmb: InputEventMouseButton = InputEventMouseButton.new()
	shift_alt_rmb.button_index = MOUSE_BUTTON_RIGHT
	shift_alt_rmb.pressed = true
	shift_alt_rmb.shift_pressed = true
	shift_alt_rmb.alt_pressed = true
	shift_alt_rmb.position = screen_pt
	var res_copy: int = tool.handle_3d_input(cam, shift_alt_rmb, root, null, null)
	assert_eq(res_copy, EditorPlugin.AFTER_GUI_INPUT_STOP, "Shift+Alt+RMB should be consumed.")
	assert_true(tool.is_active(), "Shift+Alt+RMB UV copy must not cancel the active tool.")
	assert_eq(
		brush.faces[front_idx]["uv_offset"],
		Vector2(0.5, 0.75),
		"Shift+Alt+RMB should copy exact uv_offset to target face."
	)

	# Align UV resets selected face
	tool.select_face(front_idx, false)
	assert_true(tool.align_selected_faces_uv(), "align_selected_faces_uv should succeed.")
	assert_eq(brush.faces[front_idx]["uv_offset"], Vector2.ZERO, "Align UV should reset uv_offset.")

	# Vertex drag with Texture Lock captures pre-drag faces snapshot and reverts cleanly
	tool.set_texture_lock(true)
	tool.set_mode(int(MolotokBrushTool.ToolMode.VERTEX))
	var v_idx: int = (brush.faces[front_idx]["indices"] as PackedInt32Array)[0]
	var orig_v_pos: Vector3 = brush.vertices[v_idx]
	var orig_front_off: Vector2 = brush.faces[front_idx]["uv_offset"] as Vector2
	tool._vert_dragging = true
	tool._vert_brush = brush
	tool._vert_idx = v_idx
	tool._vert_old_verts = brush.vertices.duplicate()
	tool._vert_old_faces = MolotokGeometryUtils.clone_dict_array(brush.faces)
	brush.move_vertex(v_idx, orig_v_pos + Vector3(0.5, 0.0, 0.0), true)
	assert_ne(
		brush.faces[front_idx]["uv_offset"],
		orig_front_off,
		"Texture Lock vertex move should mutate uv_offset."
	)
	tool._cancel_active_drag(true)
	assert_eq(brush.vertices[v_idx], orig_v_pos, "Cancel vertex drag restores vertex pos.")
	assert_eq(
		brush.faces[front_idx]["uv_offset"],
		orig_front_off,
		"Cancel vertex drag restores pre-drag uv_offset snapshot."
	)

	# ViewportController Shift+RMB bypass check in orthogonal camera
	var ortho_cam: Camera3D = Camera3D.new()
	ortho_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	root.add_child(ortho_cam)
	var vp_ctrl: MolotokViewportController = MolotokViewportController.new()
	var vp_res: int = vp_ctrl.handle_3d_gui_input(ortho_cam, shift_rmb, false)
	assert_eq(
		vp_res,
		EditorPlugin.AFTER_GUI_INPUT_PASS,
		"MolotokViewportController must pass Shift+RMB through to BrushTool."
	)
	assert_false(
		vp_ctrl.consume_short_rmb_click(),
		"Shift+RMB must not trigger short-click tool cancellation."
	)
	tool.cleanup()


## Verifies apply_material and toggle_texture_lock shortcuts, persistence, and dock controls.
func test_molotok_shortcuts_texturing_and_dock_controls() -> void:
	var shortcuts: MolotokShortcuts = MolotokShortcuts.new()

	var apply_ev: InputEventKey = InputEventKey.new()
	apply_ev.pressed = true
	apply_ev.keycode = KEY_T
	apply_ev.shift_pressed = true
	assert_true(
		shortcuts.matches_event(&"apply_material", apply_ev),
		"Shift+T should match default apply_material shortcut."
	)

	var lock_ev: InputEventKey = InputEventKey.new()
	lock_ev.pressed = true
	lock_ev.keycode = KEY_L
	lock_ev.shift_pressed = true
	assert_true(
		shortcuts.matches_event(&"toggle_texture_lock", lock_ev),
		"Shift+L should match default toggle_texture_lock shortcut."
	)

	var cfg_path: String = "user://test_molotok_texturing_shortcuts.cfg"
	shortcuts.set_binding(&"apply_material", int(KEY_U), true, false, false)
	shortcuts.set_binding(&"toggle_texture_lock", int(KEY_K), false, false, true)
	assert_eq(shortcuts.save_to_config(cfg_path), OK, "Saving rebound texturing shortcuts works.")

	var reloaded: MolotokShortcuts = MolotokShortcuts.new()
	assert_eq(reloaded.load_from_config(cfg_path), OK, "Reloading texturing shortcuts works.")
	assert_eq(
		reloaded.format_shortcut(&"apply_material"),
		"Ctrl+U",
		"Reloaded apply_material should be Ctrl+U."
	)
	assert_eq(
		reloaded.format_shortcut(&"toggle_texture_lock"),
		"Alt+K",
		"Reloaded toggle_texture_lock should be Alt+K."
	)
	DirAccess.remove_absolute(cfg_path)

	var dock: MolotokDock = MolotokDock.new()
	add_child_autofree(dock)
	assert_not_null(dock._texture_lock_check, "Dock toolbar should create Texture Lock CheckBox.")
	assert_not_null(dock._apply_material_btn, "Face bar should create Apply Material button.")
	assert_not_null(dock._align_uv_btn, "Face bar should create Align UV button.")
	assert_false(dock.is_texture_lock_enabled(), "Texture Lock should default to unchecked.")

	dock.set_texture_lock_ui(true)
	assert_true(dock.is_texture_lock_enabled(), "set_texture_lock_ui(true) should check toggle.")

	var test_mat: StandardMaterial3D = StandardMaterial3D.new()
	dock.set_active_material_ui(test_mat)
	assert_eq(dock.get_active_material(), test_mat, "Dock should store synced active material.")

	for mode: int in [
		int(MolotokBrushTool.ToolMode.VERTEX),
		int(MolotokBrushTool.ToolMode.EDGE),
		int(MolotokBrushTool.ToolMode.FACE_PUSH_PULL),
	]:
		dock.set_brush_mode_ui(mode)
		assert_true(
			dock._texture_lock_check.visible,
			"Texture Lock toggle must stay visible across Vertex, Edge, and Face modes."
		)

	dock.update_shortcut_tooltips(reloaded)
	assert_true(
		dock._apply_material_btn.tooltip_text.contains("Ctrl+U"),
		"Apply Material tooltip should reflect rebound shortcut."
	)
	assert_true(
		dock._texture_lock_check.tooltip_text.contains("Alt+K"),
		"Texture Lock tooltip should reflect rebound shortcut."
	)


## Evaluates planar UV on [param brush] face [param face_idx] at local point [param pt].
func _eval_brush_face_uv(brush: MolotokBrush, face_idx: int, pt: Vector3) -> Vector2:
	var f_dict: Dictionary = brush.faces[face_idx]
	var norm: Vector3 = brush.get_face_normal(face_idx)
	var axes: Array[Vector3] = MolotokGeometryUtils.compute_face_axes(norm)
	var uv: Vector2 = Vector2(pt.dot(axes[0]), pt.dot(axes[1]))
	var uv_rot: float = float(f_dict.get("uv_rotation", 0.0))
	if absf(uv_rot) > 1e-6:
		uv = uv.rotated(uv_rot)
	var uv_scale: Vector2 = f_dict.get("uv_scale", Vector2.ONE) as Vector2
	var uv_offset: Vector2 = f_dict.get("uv_offset", Vector2.ZERO) as Vector2
	return uv * uv_scale + uv_offset


## Verifies drop_to_floor shortcut default binding, label formatting, and ConfigFile persistence.
func test_drop_to_floor_shortcut_default_and_persistence() -> void:
	assert_has(
		MolotokShortcuts.ACTION_ORDER,
		&"drop_to_floor",
		"ACTION_ORDER should register drop_to_floor."
	)

	var shortcuts: MolotokShortcuts = MolotokShortcuts.new()
	assert_eq(
		shortcuts.format_shortcut(&"drop_to_floor"),
		"Ctrl+Numpad 1",
		"drop_to_floor should format as Ctrl+Numpad 1 by default."
	)

	var binding: Dictionary = shortcuts.get_binding(&"drop_to_floor")
	assert_eq(binding.get("keycode", 0), int(KEY_KP_1), "Default keycode should be KEY_KP_1.")
	assert_true(binding.get("ctrl", false), "Default drop_to_floor should require Ctrl.")
	assert_false(binding.get("shift", true), "Default drop_to_floor should not require Shift.")
	assert_false(binding.get("alt", true), "Default drop_to_floor should not require Alt.")

	var match_ev: InputEventKey = InputEventKey.new()
	match_ev.pressed = true
	match_ev.echo = false
	match_ev.keycode = KEY_KP_1
	match_ev.ctrl_pressed = true
	assert_true(
		shortcuts.matches_event(&"drop_to_floor", match_ev),
		"Ctrl+Numpad 1 should match drop_to_floor."
	)

	match_ev.ctrl_pressed = false
	assert_false(
		shortcuts.matches_event(&"drop_to_floor", match_ev),
		"Plain Numpad 1 without Ctrl must not match drop_to_floor."
	)

	var cfg_path: String = "user://test_molotok_drop_shortcut.cfg"
	shortcuts.set_binding(&"drop_to_floor", int(KEY_KP_2), true, true, false)
	assert_eq(
		shortcuts.format_shortcut(&"drop_to_floor"),
		"Ctrl+Shift+Numpad 2",
		"Rebound numpad shortcut should format as Ctrl+Shift+Numpad 2."
	)
	assert_eq(shortcuts.save_to_config(cfg_path), OK, "Saving shortcuts config should succeed.")

	var reloaded: MolotokShortcuts = MolotokShortcuts.new()
	assert_eq(reloaded.load_from_config(cfg_path), OK, "Loading shortcuts config should succeed.")
	assert_eq(
		reloaded.format_shortcut(&"drop_to_floor"),
		"Ctrl+Shift+Numpad 2",
		"Reloaded drop_to_floor shortcut should persist across ConfigFile save/load."
	)
	DirAccess.remove_absolute(cfg_path)

	var dock: MolotokDock = MolotokDock.new()
	add_child_autofree(dock)
	watch_signals(dock)
	assert_not_null(dock._align_normal_check, "Dock should create Align Normal checkbox.")
	assert_not_null(dock._drop_to_floor_btn, "Dock should create Drop to Floor button.")
	assert_false(
		dock._align_normal_check.button_pressed, "Align Normal checkbox should default unchecked."
	)
	dock.update_shortcut_tooltips(reloaded)
	assert_true(
		dock._drop_to_floor_btn.tooltip_text.contains("Ctrl+Shift+Numpad 2"),
		"Drop to Floor tooltip should reflect rebound shortcut."
	)
	dock._align_normal_check.button_pressed = true
	assert_signal_emitted_with_parameters(dock, "align_normal_toggled", [true])
	dock._drop_to_floor_btn.pressed.emit()
	assert_signal_emitted(dock, "drop_to_floor_requested")


## Verifies compute_surface_aligned_basis on flat, sloped, vertical, ceiling, and zero normals.
func test_grid_math_compute_surface_aligned_basis() -> void:
	var flat_zero: Basis = MolotokGridMath.compute_surface_aligned_basis(Vector3.UP, 0.0)
	_assert_orthonormal_basis_with_up(flat_zero, Vector3.UP, "Flat floor yaw=0")
	assert_true(
		flat_zero.is_equal_approx(Basis.IDENTITY),
		"Flat floor with yaw=0 should produce Basis.IDENTITY."
	)

	var flat_90: Basis = MolotokGridMath.compute_surface_aligned_basis(Vector3.UP, 90.0)
	var expected_90: Basis = Basis.from_euler(Vector3(0.0, deg_to_rad(90.0), 0.0))
	_assert_orthonormal_basis_with_up(flat_90, Vector3.UP, "Flat floor yaw=90")
	assert_true(
		flat_90.is_equal_approx(expected_90),
		"Flat floor with yaw=90 should match standard Y-axis rotation."
	)

	var slope_norm: Vector3 = Vector3(0.0, 1.0, 1.0).normalized()
	var slope_0: Basis = MolotokGridMath.compute_surface_aligned_basis(slope_norm, 0.0)
	var slope_45: Basis = MolotokGridMath.compute_surface_aligned_basis(slope_norm, 45.0)
	_assert_orthonormal_basis_with_up(slope_0, slope_norm, "Sloped surface yaw=0")
	_assert_orthonormal_basis_with_up(slope_45, slope_norm, "Sloped surface yaw=45")
	assert_almost_eq(
		slope_0.x.dot(slope_45.x),
		cos(deg_to_rad(45.0)),
		0.001,
		"Yaw=45 on slope should rotate local X by 45 degrees around surface normal."
	)

	var wall_right: Basis = MolotokGridMath.compute_surface_aligned_basis(Vector3.RIGHT, 90.0)
	_assert_orthonormal_basis_with_up(wall_right, Vector3.RIGHT, "Vertical wall +X yaw=90")

	var wall_back: Basis = MolotokGridMath.compute_surface_aligned_basis(Vector3.BACK, 0.0)
	_assert_orthonormal_basis_with_up(wall_back, Vector3.BACK, "Vertical wall +Z yaw=0")

	var ceiling_0: Basis = MolotokGridMath.compute_surface_aligned_basis(Vector3.DOWN, 0.0)
	var ceiling_180: Basis = MolotokGridMath.compute_surface_aligned_basis(Vector3.DOWN, 180.0)
	_assert_orthonormal_basis_with_up(ceiling_0, Vector3.DOWN, "Ceiling yaw=0")
	_assert_orthonormal_basis_with_up(ceiling_180, Vector3.DOWN, "Ceiling yaw=180")
	assert_almost_eq(
		ceiling_0.x.dot(ceiling_180.x), -1.0, 0.001, "Yaw=180 on ceiling should invert local X."
	)

	var zero_fb: Basis = MolotokGridMath.compute_surface_aligned_basis(Vector3.ZERO, 0.0)
	_assert_orthonormal_basis_with_up(zero_fb, Vector3.UP, "Zero normal fallback")


## Verifies merged world AABB calculation, top-level filtering, align toggle, and floor drop.
func test_placer_world_aabb_and_floor_drop() -> void:
	var placer: MolotokPlacer = MolotokPlacer.new()
	assert_false(
		placer.is_align_to_surface_normal_enabled(),
		"Surface-normal alignment should default to false."
	)
	placer.set_align_to_surface_normal(true)
	assert_true(
		placer.is_align_to_surface_normal_enabled(),
		"set_align_to_surface_normal(true) should enable alignment."
	)
	placer.set_align_to_surface_normal(false)

	var scene_root: Node3D = Node3D.new()
	add_child_autofree(scene_root)

	# Static floor slab whose top surface sits at y = 0.0 (from x=-10..10, z=-10..10)
	var floor_body: StaticBody3D = StaticBody3D.new()
	floor_body.position = Vector3(0.0, -0.5, 0.0)
	var floor_col: CollisionShape3D = CollisionShape3D.new()
	var floor_box: BoxShape3D = BoxShape3D.new()
	floor_box.size = Vector3(20.0, 1.0, 20.0)
	floor_col.shape = floor_box
	floor_body.add_child(floor_col)
	scene_root.add_child(floor_body)

	# Compound prop with two offset visual meshes and its own StaticBody3D collider
	var prop_root: Node3D = Node3D.new()
	prop_root.position = Vector3(2.0, 5.0, -1.0)
	var upper_mesh: MeshInstance3D = MeshInstance3D.new()
	var upper_box: BoxMesh = BoxMesh.new()
	upper_box.size = Vector3(1.0, 2.0, 1.0)
	upper_mesh.mesh = upper_box
	upper_mesh.position = Vector3(0.0, 1.0, 0.0)
	prop_root.add_child(upper_mesh)

	var lower_mesh: MeshInstance3D = MeshInstance3D.new()
	var lower_box: BoxMesh = BoxMesh.new()
	lower_box.size = Vector3(2.0, 1.0, 2.0)
	lower_mesh.mesh = lower_box
	lower_mesh.position = Vector3(0.0, -1.0, 0.0)
	prop_root.add_child(lower_mesh)

	var prop_body: StaticBody3D = StaticBody3D.new()
	var prop_col: CollisionShape3D = CollisionShape3D.new()
	var prop_shape: BoxShape3D = BoxShape3D.new()
	prop_shape.size = Vector3(2.0, 3.0, 2.0)
	prop_col.shape = prop_shape
	prop_body.add_child(prop_col)
	prop_root.add_child(prop_body)
	scene_root.add_child(prop_root)

	# Verify merged world AABB bottom: lower_mesh spans y=[-1.5, -0.5] local -> [3.5, 4.5] world
	var aabb_info: Dictionary = MolotokPlacer.compute_world_aabb(prop_root)
	assert_true(aabb_info.get("valid", false), "Compound prop should report valid world AABB.")
	var world_aabb: AABB = aabb_info.get("aabb", AABB()) as AABB
	assert_almost_eq(
		world_aabb.position.y,
		3.5,
		0.001,
		"Merged world AABB bottom should be at y=3.5 (5.0 - 1.5)."
	)
	assert_almost_eq(
		world_aabb.position.y + world_aabb.size.y,
		7.0,
		0.001,
		"Merged world AABB top should be at y=7.0 (5.0 + 2.0)."
	)

	# Node without VisualInstance3D children should report invalid AABB and fall back to position
	var empty_node: Node3D = Node3D.new()
	empty_node.position = Vector3(-2.0, 3.0, 1.0)
	scene_root.add_child(empty_node)
	var empty_aabb: Dictionary = MolotokPlacer.compute_world_aabb(empty_node)
	assert_false(
		empty_aabb.get("valid", true), "Node with no VisualInstance3D should report valid=false."
	)

	# Node outside floor bounds (no surface below)
	var floating_node: Node3D = Node3D.new()
	floating_node.position = Vector3(50.0, 4.0, 50.0)
	scene_root.add_child(floating_node)

	# Verify top-level filter drops child when ancestor is also selected
	var filtered: Array[Node3D] = MolotokPlacer.filter_top_level_nodes(
		[prop_root, lower_mesh, empty_node]
	)
	assert_eq(filtered.size(), 2, "Selected descendant should be excluded when ancestor selected.")
	assert_has(filtered, prop_root, "Top-level prop_root should remain.")
	assert_has(filtered, empty_node, "Independent empty_node should remain.")

	# Wait for physics server to register StaticBody3D colliders
	await wait_physics_frames(2)

	var world: World3D = scene_root.get_world_3d()
	var dropped: int = placer.drop_nodes_to_floor(
		[prop_root, lower_mesh, empty_node, floating_node], world, null
	)
	assert_eq(dropped, 2, "Only prop_root and empty_node have a floor surface below.")
	assert_almost_eq(
		prop_root.global_position.y,
		1.5,
		0.01,
		"prop_root should drop by 3.5m so its AABB bottom rests on y=0.0."
	)
	assert_almost_eq(
		empty_node.global_position.y,
		0.0,
		0.01,
		"empty_node without visuals should drop its origin onto y=0.0."
	)
	assert_almost_eq(
		floating_node.global_position.y,
		4.0,
		0.001,
		"floating_node with no surface below should remain unchanged."
	)


## Asserts [param basis] is right-handed orthonormal with +Y aligned to [param expected_up].
func _assert_orthonormal_basis_with_up(basis: Basis, expected_up: Vector3, label: String) -> void:
	assert_almost_eq(basis.determinant(), 1.0, 0.001, "%s determinant must be +1." % label)
	assert_almost_eq(basis.x.length(), 1.0, 0.001, "%s X axis must be unit length." % label)
	assert_almost_eq(basis.y.length(), 1.0, 0.001, "%s Y axis must be unit length." % label)
	assert_almost_eq(basis.z.length(), 1.0, 0.001, "%s Z axis must be unit length." % label)
	assert_almost_eq(basis.x.dot(basis.y), 0.0, 0.001, "%s X and Y must be orthogonal." % label)
	assert_almost_eq(basis.y.dot(basis.z), 0.0, 0.001, "%s Y and Z must be orthogonal." % label)
	assert_almost_eq(basis.z.dot(basis.x), 0.0, 0.001, "%s Z and X must be orthogonal." % label)
	assert_gt(
		basis.y.dot(expected_up.normalized()),
		0.999,
		"%s +Y axis must align with surface normal." % label
	)


## Asserts all CollisionShape3D children on [param body] are ConvexPolygonShape3D only.
func _assert_convex_only_collisions(body: StaticBody3D, label: String) -> int:
	var col_count: int = 0
	for child: Node in body.get_children():
		if child is CollisionShape3D:
			var cs: CollisionShape3D = child as CollisionShape3D
			col_count += 1
			assert_false(
				cs.shape is ConcavePolygonShape3D,
				"%s %s must not use ConcavePolygonShape3D." % [label, cs.name]
			)
			assert_true(
				cs.shape is ConvexPolygonShape3D,
				"%s %s should use ConvexPolygonShape3D." % [label, cs.name]
			)
	assert_gt(col_count, 0, "%s must have at least one CollisionShape3D." % label)
	return col_count
