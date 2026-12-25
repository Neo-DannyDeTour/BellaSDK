## Split unit tests from test_molotok.gd for PR #377.
class_name TestMolotokCatalogThumbs
extends GutTest


## Verifies hidden MolotokDock defers catalog scan and thumbnail requests until revealed.
func test_dock_hidden_boot_defers_scan_and_visibility_lifecycle() -> void:
	var dock: MolotokDock = MolotokDock.new()
	dock.visible = false
	add_child_autofree(dock)

	assert_eq(
		dock.get_catalog_scan_count(),
		0,
		"Hidden MolotokDock must not call MolotokCatalog.scan_root() during _ready()."
	)
	assert_eq(
		dock._thumb_renderer.get_request_count(),
		0,
		"Hidden MolotokDock must not request thumbnails during _ready()."
	)
	assert_true(
		dock._thumb_renderer.is_paused(), "Hidden MolotokDock should pause its thumbnail renderer."
	)
	assert_eq(
		dock._asset_list.item_count,
		0,
		"Hidden MolotokDock should keep the asset list empty before first reveal."
	)

	dock.size = Vector2(480.0, 260.0)
	dock._asset_list.size = Vector2(480.0, 180.0)
	dock.visible = true

	assert_eq(
		dock.get_catalog_scan_count(),
		1,
		"Revealing MolotokDock for the first time should scan the catalog once."
	)
	assert_false(
		dock._thumb_renderer.is_paused(),
		"Revealing MolotokDock should unpause its thumbnail renderer."
	)
	var total_items: int = dock._asset_list.item_count
	assert_gt(total_items, 20, "Revealed MolotokDock should populate the asset list.")
	var initial_requests: int = dock._thumb_renderer.get_request_count()
	assert_gt(initial_requests, 0, "Revealing MolotokDock should queue visible thumbnails.")
	assert_lt(
		initial_requests,
		total_items,
		"Visible-window queuing should request far fewer items than the full catalog."
	)

	dock.visible = false
	assert_true(
		dock._thumb_renderer.is_paused(),
		"Hiding MolotokDock should pause and clear pending thumbnail requests."
	)
	assert_true(
		dock._queued_paths.is_empty(), "Hiding MolotokDock should clear tracked queued paths."
	)

	dock.visible = true
	assert_eq(
		dock.get_catalog_scan_count(), 1, "Re-opening MolotokDock should not rescan the catalog."
	)
	assert_false(
		dock._thumb_renderer.is_paused(),
		"Re-opening MolotokDock should resume thumbnail rendering."
	)
	assert_gt(
		dock._thumb_renderer.get_request_count(),
		initial_requests,
		"Re-opening MolotokDock should resume visible-window thumbnail requests."
	)


## Verifies visible-window index math and scroll/resize re-queuing without re-queuing cached items.
func test_dock_visible_window_calculation_and_scroll_resize_queuing() -> void:
	assert_eq(
		MolotokDock.compute_visible_item_range(0, Vector2(400.0, 200.0), 0.0, 100.0, 100.0, 1),
		Vector2i(0, 0),
		"Empty list should yield an empty visible window."
	)
	assert_eq(
		MolotokDock.compute_visible_item_range(100, Vector2(400.0, 200.0), 0.0, 100.0, 100.0, 1),
		Vector2i(0, 12),
		"Top scroll with 4 columns, 2 visible rows, and 1 overscan row should select [0, 12)."
	)
	assert_eq(
		MolotokDock.compute_visible_item_range(100, Vector2(400.0, 200.0), 300.0, 100.0, 100.0, 1),
		Vector2i(8, 24),
		"Scrolled middle window should include 1 overscan row above and below [8, 24)."
	)
	assert_eq(
		MolotokDock.compute_visible_item_range(14, Vector2(400.0, 200.0), 200.0, 100.0, 100.0, 2),
		Vector2i(0, 14),
		"Window end should clamp to total item count."
	)

	var dock: MolotokDock = MolotokDock.new()
	dock.visible = false
	add_child_autofree(dock)
	dock.size = Vector2(360.0, 220.0)
	dock._asset_list.size = Vector2(360.0, 140.0)
	dock.visible = true

	assert_gt(dock._asset_list.item_count, 30, "Catalog should contain enough items to scroll.")
	var first_meta: Variant = dock._asset_list.get_item_metadata(0)
	var first_path: String = first_meta if first_meta is String else ""
	assert_false(first_path.is_empty(), "First item should have a valid path metadata.")

	var dummy_img: Image = MolotokThumbnailRenderer.create_fallback_icon_image("generic", 32)
	var dummy_tex: ImageTexture = ImageTexture.create_from_image(dummy_img)
	dock._preview_cache[first_path] = dummy_tex
	dock._queued_paths.erase(first_path)

	var before_scroll_reqs: int = dock._thumb_renderer.get_request_count()
	var v_scroll: VScrollBar = dock._asset_list.get_v_scroll_bar()
	assert_not_null(v_scroll, "MolotokAssetList should expose a vertical scrollbar.")
	v_scroll.max_value = 6000.0
	v_scroll.value = 1200.0
	var after_scroll_reqs: int = dock._thumb_renderer.get_request_count()
	assert_gt(
		after_scroll_reqs,
		before_scroll_reqs,
		"Scrolling down should queue newly exposed uncached items."
	)
	assert_false(
		dock._queued_paths.has(first_path),
		"Off-screen items should be pruned from queued paths when scrolling."
	)

	v_scroll.value = 0.0
	assert_false(
		dock._queued_paths.has(first_path),
		"Already cached items must not be re-queued when scrolling back into view."
	)

	var before_resize_reqs: int = dock._thumb_renderer.get_request_count()
	dock._asset_list.size = Vector2(960.0, 480.0)
	assert_gt(
		dock._thumb_renderer.get_request_count(),
		before_resize_reqs,
		"Resizing the asset list larger should queue newly exposed uncached items."
	)


## Verifies Git LFS pointer detection and static ext_resource dependency pre-checks.
func test_thumbnail_renderer_lfs_and_dependency_precheck() -> void:
	var tmp_dir: String = "user://test_molotok_precheck"
	DirAccess.make_dir_recursive_absolute(tmp_dir)

	var valid_scene_path: String = tmp_dir.path_join("valid_scene.tscn")
	var valid_file: FileAccess = FileAccess.open(valid_scene_path, FileAccess.WRITE)
	valid_file.store_string('[gd_scene format=3]\n\n[node name="Root" type="Node3D"]\n')
	valid_file.close()

	var lfs_glb_path: String = tmp_dir.path_join("unpulled_mesh.glb")
	var lfs_file: FileAccess = FileAccess.open(lfs_glb_path, FileAccess.WRITE)
	lfs_file.store_string(
		(
			"version https://git-lfs.github.com/spec/v1\n"
			+ "oid sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef\n"
			+ "size 42000\n"
		)
	)
	lfs_file.close()

	var bin_png_path: String = tmp_dir.path_join("real_binary.png")
	var bin_file: FileAccess = FileAccess.open(bin_png_path, FileAccess.WRITE)
	bin_file.store_buffer(PackedByteArray([137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13]))
	bin_file.close()

	var missing_dep_scene: String = tmp_dir.path_join("missing_dep.tscn")
	var miss_file: FileAccess = FileAccess.open(missing_dep_scene, FileAccess.WRITE)
	miss_file.store_string(
		(
			(
				"[gd_scene format=3]\n"
				+ '[ext_resource type="PackedScene" path="%s" id="1"]\n'
				+ '[node name="Root" type="Node3D"]\n'
			)
			% tmp_dir.path_join("nonexistent_mesh.glb")
		)
	)
	miss_file.close()

	var lfs_dep_scene: String = tmp_dir.path_join("lfs_dep.tscn")
	var lfs_dep_file: FileAccess = FileAccess.open(lfs_dep_scene, FileAccess.WRITE)
	lfs_dep_file.store_string(
		(
			(
				"[gd_scene format=3]\n"
				+ '[ext_resource type="PackedScene" path="%s" id="1"]\n'
				+ '[node name="Root" type="Node3D"]\n'
			)
			% lfs_glb_path
		)
	)
	lfs_dep_file.close()

	var nested_mat_path: String = tmp_dir.path_join("lfs_tex_mat.tres")
	var mat_file: FileAccess = FileAccess.open(nested_mat_path, FileAccess.WRITE)
	mat_file.store_string(
		(
			(
				'[gd_resource type="StandardMaterial3D" format=3]\n'
				+ '[ext_resource type="Texture2D" path="%s" id="1"]\n'
				+ "[resource]\n"
			)
			% lfs_glb_path
		)
	)
	mat_file.close()

	var nested_scene_path: String = tmp_dir.path_join("nested_lfs_scene.tscn")
	var nested_file: FileAccess = FileAccess.open(nested_scene_path, FileAccess.WRITE)
	nested_file.store_string(
		(
			(
				"[gd_scene format=3]\n"
				+ '[ext_resource type="Material" path="%s" id="1"]\n'
				+ '[node name="Root" type="Node3D"]\n'
			)
			% nested_mat_path
		)
	)
	nested_file.close()

	assert_true(
		MolotokThumbnailRenderer.is_git_lfs_pointer(lfs_glb_path),
		"Git LFS v1 pointer file should be detected."
	)
	assert_false(
		MolotokThumbnailRenderer.is_git_lfs_pointer(bin_png_path),
		"Binary PNG header should not be misclassified as a Git LFS pointer."
	)
	assert_false(
		MolotokThumbnailRenderer.is_git_lfs_pointer(valid_scene_path),
		"Normal .tscn file should not be misclassified as a Git LFS pointer."
	)

	var valid_check: Dictionary = MolotokThumbnailRenderer.check_asset_dependencies(
		valid_scene_path
	)
	assert_true(bool(valid_check.get("ok", false)), "Self-contained scene should pass pre-check.")

	var miss_check: Dictionary = MolotokThumbnailRenderer.check_asset_dependencies(
		missing_dep_scene
	)
	assert_false(bool(miss_check.get("ok", true)), "Missing ext_resource should fail pre-check.")
	assert_eq(
		str(miss_check.get("reason", "")),
		"missing_dependency",
		"Missing ext_resource should report missing_dependency."
	)

	var lfs_check: Dictionary = MolotokThumbnailRenderer.check_asset_dependencies(lfs_dep_scene)
	assert_false(bool(lfs_check.get("ok", true)), "LFS ext_resource should fail pre-check.")
	assert_eq(
		str(lfs_check.get("reason", "")),
		"lfs_dependency",
		"LFS ext_resource should report lfs_dependency."
	)

	var nested_check: Dictionary = MolotokThumbnailRenderer.check_asset_dependencies(
		nested_scene_path
	)
	assert_false(
		bool(nested_check.get("ok", true)), "Nested .tres LFS dependency should fail pre-check."
	)
	assert_eq(
		str(nested_check.get("reason", "")),
		"lfs_dependency",
		"Nested .tres LFS dependency should report lfs_dependency."
	)

	for cleanup_path: String in [
		valid_scene_path,
		lfs_glb_path,
		bin_png_path,
		missing_dep_scene,
		lfs_dep_scene,
		nested_mat_path,
		nested_scene_path,
	]:
		DirAccess.remove_absolute(cleanup_path)
	DirAccess.remove_absolute(tmp_dir)


## Verifies missing dependencies, LFS pointers, and null PackedScene loads cache fallback PNGs.
func test_thumbnail_renderer_negative_result_fallback_caching() -> void:
	var tmp_dir: String = "user://test_molotok_neg_cache"
	DirAccess.make_dir_recursive_absolute(tmp_dir)

	var lfs_glb_path: String = tmp_dir.path_join("pointer.glb")
	var lfs_file: FileAccess = FileAccess.open(lfs_glb_path, FileAccess.WRITE)
	lfs_file.store_string(
		"version https://git-lfs.github.com/spec/v1\noid sha256:abcdef\nsize 1024\n"
	)
	lfs_file.close()

	var broken_missing_path: String = tmp_dir.path_join("broken_missing.tscn")
	var f1: FileAccess = FileAccess.open(broken_missing_path, FileAccess.WRITE)
	f1.store_string(
		(
			(
				"[gd_scene format=3]\n"
				+ '[ext_resource type="PackedScene" path="%s" id="1"]\n'
				+ '[node name="Root" type="Node3D"]\n'
			)
			% tmp_dir.path_join("missing_target.glb")
		)
	)
	f1.close()

	var broken_lfs_path: String = tmp_dir.path_join("broken_lfs.tscn")
	var f2: FileAccess = FileAccess.open(broken_lfs_path, FileAccess.WRITE)
	f2.store_string(
		(
			(
				"[gd_scene format=3]\n"
				+ '[ext_resource type="PackedScene" path="%s" id="1"]\n'
				+ '[node name="Root" type="Node3D"]\n'
			)
			% lfs_glb_path
		)
	)
	f2.close()

	var non_scene_res_path: String = tmp_dir.path_join("not_a_packed_scene.tres")
	var f3: FileAccess = FileAccess.open(non_scene_res_path, FileAccess.WRITE)
	f3.store_string('[gd_resource type="BoxMesh" format=3]\n\n[resource]\n')
	f3.close()

	var renderer: MolotokThumbnailRenderer = MolotokThumbnailRenderer.new()
	add_child_autofree(renderer)

	var received: Dictionary[String, Texture2D] = {}
	renderer.thumbnail_ready.connect(
		func(path: String, tex: Texture2D) -> void: received[path] = tex
	)

	var test_paths: Array[String] = [broken_missing_path, broken_lfs_path, non_scene_res_path]
	var cache_paths_to_clean: Array[String] = []
	var mat_mtime: int = MolotokThumbnailRenderer.get_materials_max_mtime()

	for asset_path: String in test_paths:
		var mtime: int = FileAccess.get_modified_time(asset_path)
		var cache_file: String = MolotokThumbnailRenderer.get_cache_file_path(
			asset_path, mtime, mat_mtime
		)
		cache_paths_to_clean.append(cache_file)
		if FileAccess.file_exists(cache_file):
			DirAccess.remove_absolute(cache_file)

		received.clear()
		var inst: Node = renderer.prepare_render_instance_or_fallback(asset_path)
		assert_null(inst, "Unrenderable asset %s should return null after fallback." % asset_path)
		assert_true(
			received.has(asset_path) and is_instance_valid(received[asset_path]),
			"Fallback thumbnail should be emitted for %s." % asset_path
		)
		assert_true(
			FileAccess.file_exists(cache_file),
			"Fallback thumbnail PNG should be persisted to disk cache for %s." % asset_path
		)

		received.clear()
		renderer.request_thumbnail(asset_path)
		assert_true(
			received.has(asset_path) and is_instance_valid(received[asset_path]),
			"Subsequent request_thumbnail(%s) should serve directly from disk cache." % asset_path
		)

	for cache_file: String in cache_paths_to_clean:
		if FileAccess.file_exists(cache_file):
			DirAccess.remove_absolute(cache_file)
	for cleanup_path: String in [
		lfs_glb_path,
		broken_missing_path,
		broken_lfs_path,
		non_scene_res_path,
	]:
		DirAccess.remove_absolute(cleanup_path)
	DirAccess.remove_absolute(tmp_dir)
