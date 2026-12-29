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

	# Clear in-memory preview cache so re-open always re-requests visible items even if
	# the local disk thumbnail cache synchronously populated _preview_cache on first reveal.
	dock._preview_cache.clear()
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


## Verifies retain_only() keeps _generation for visible renders and cancels off-screen ones.
func test_thumbnail_renderer_retain_only_scopes_generation_to_active_path() -> void:
	var active_path: String = "res://prefabs/primitives/prim_cube_1m.tscn"
	var visible_queued_path: String = "res://prefabs/primitives/prim_cylinder_1m.tscn"
	var offscreen_queued_path: String = "res://prefabs/primitives/prim_sphere_1m.tscn"
	var active_cache: String = MolotokThumbnailRenderer.get_cache_file_path(
		active_path, FileAccess.get_modified_time(active_path)
	)
	if FileAccess.file_exists(active_cache):
		DirAccess.remove_absolute(active_cache)

	var renderer: MolotokThumbnailRenderer = MolotokThumbnailRenderer.new()
	add_child_autofree(renderer)

	renderer._pending[active_path] = true
	renderer._pending[visible_queued_path] = true
	renderer._pending[offscreen_queued_path] = true
	renderer._queue.append(active_path)
	renderer._queue.append(visible_queued_path)
	renderer._queue.append(offscreen_queued_path)
	renderer._drain_queue()

	assert_true(renderer._busy, "Renderer should be busy while awaiting frame_post_draw.")
	assert_eq(
		renderer._active_path,
		active_path,
		"Renderer should track the currently rendering asset path."
	)
	var gen_before: int = renderer._generation

	var kept_with_active: Dictionary[String, bool] = {
		active_path: true,
		visible_queued_path: true,
	}
	renderer.retain_only(kept_with_active)
	assert_eq(
		renderer._generation,
		gen_before,
		"Dropping off-screen queued paths must not increment _generation while _active_path is visible."
	)
	assert_eq(
		renderer._queue.size(), 1, "Only the still-visible queued path should remain in _queue."
	)
	assert_eq(
		renderer._queue[0],
		visible_queued_path,
		"Visible queued path should remain queued after pruning off-screen items."
	)
	assert_false(
		renderer._pending.has(offscreen_queued_path),
		"Off-screen queued path should be removed from _pending."
	)

	var only_active: Dictionary[String, bool] = {active_path: true}
	renderer.retain_only(only_active)
	assert_true(
		renderer._queue.is_empty(), "Queue should be empty after pruning remaining queued item."
	)
	assert_eq(
		renderer._generation,
		gen_before,
		"Emptying _queue must not increment _generation while _active_path stays visible."
	)

	var without_active: Dictionary[String, bool] = {visible_queued_path: true}
	renderer.retain_only(without_active)
	assert_eq(
		renderer._generation,
		gen_before + 1,
		"Removing _active_path from allowed_paths must increment _generation even when _queue is empty."
	)

	renderer.cleanup()
	RenderingServer.frame_post_draw.emit()
	await get_tree().process_frame
	assert_eq(renderer._active_path, "", "cleanup() should clear _active_path.")
	assert_false(renderer._busy, "Renderer should not remain busy after cleanup().")


## Verifies mid-await teardown (free and cleanup) exits _drain_queue() cleanly without errors.
func test_thumbnail_renderer_mid_await_teardown_guards_freed_self() -> void:
	var scene_path: String = "res://prefabs/primitives/prim_cube_1m.tscn"
	var scene_cache: String = MolotokThumbnailRenderer.get_cache_file_path(
		scene_path, FileAccess.get_modified_time(scene_path)
	)
	if FileAccess.file_exists(scene_cache):
		DirAccess.remove_absolute(scene_cache)

	# 1. Free renderer during the first await RenderingServer.frame_post_draw (cold stage).
	var renderer_cold: MolotokThumbnailRenderer = MolotokThumbnailRenderer.new()
	add_child(renderer_cold)
	renderer_cold._queue.append(scene_path)
	renderer_cold._drain_queue()
	assert_true(renderer_cold._busy, "Cold renderer should suspend at first frame_post_draw.")
	assert_eq(renderer_cold._holder.get_child_count(), 1, "Holder should contain active instance.")
	var cold_instance: Node = renderer_cold._holder.get_child(0)
	renderer_cold.free()
	RenderingServer.frame_post_draw.emit()
	assert_false(is_instance_valid(renderer_cold), "Cold renderer should be freed.")
	assert_false(is_instance_valid(cold_instance), "Cold render instance should be freed.")

	# 2. Free renderer during the second await RenderingServer.frame_post_draw (stage warm-up).
	var renderer_warm: MolotokThumbnailRenderer = MolotokThumbnailRenderer.new()
	add_child(renderer_warm)
	renderer_warm._queue.append(scene_path)
	renderer_warm._drain_queue()
	RenderingServer.frame_post_draw.emit()
	assert_true(renderer_warm._stage_warmed, "First post-draw should mark stage as warmed.")
	assert_true(renderer_warm._busy, "Warm-up render should suspend at second frame_post_draw.")
	var warm_instance: Node = renderer_warm._holder.get_child(0)
	renderer_warm.free()
	RenderingServer.frame_post_draw.emit()
	assert_false(is_instance_valid(renderer_warm), "Warm renderer should be freed.")
	assert_false(is_instance_valid(warm_instance), "Warm render instance should be freed.")

	# 3. Call cleanup() while renderer remains valid during await RenderingServer.frame_post_draw.
	var renderer_cleanup: MolotokThumbnailRenderer = MolotokThumbnailRenderer.new()
	add_child_autofree(renderer_cleanup)
	renderer_cleanup._queue.append(scene_path)
	renderer_cleanup._drain_queue()
	var cleanup_instance: Node = renderer_cleanup._holder.get_child(0)
	renderer_cleanup.cleanup()
	RenderingServer.frame_post_draw.emit()
	await get_tree().process_frame
	assert_true(is_instance_valid(renderer_cleanup), "cleanup() should keep renderer node valid.")
	assert_false(
		is_instance_valid(cleanup_instance),
		"Active render instance should be detached and freed after cleanup()."
	)
	assert_eq(renderer_cleanup._active_path, "", "_active_path should reset after cleanup().")
	assert_false(renderer_cleanup._busy, "_busy should reset after cleanup().")

	# 4. Free renderer during await tree.process_frame frame-budget yield.
	var tmp_dir: String = "user://test_molotok_yield_teardown"
	DirAccess.make_dir_recursive_absolute(tmp_dir)
	var cached_scene_path: String = tmp_dir.path_join("cached_yield.tscn")
	var tmp_file: FileAccess = FileAccess.open(cached_scene_path, FileAccess.WRITE)
	tmp_file.store_string('[gd_scene format=3]\n\n[node name="Root" type="Node3D"]\n')
	tmp_file.close()
	var cache_png_path: String = MolotokThumbnailRenderer.get_cache_file_path(
		cached_scene_path, FileAccess.get_modified_time(cached_scene_path)
	)
	DirAccess.make_dir_recursive_absolute(MolotokThumbnailRenderer.CACHE_DIR)
	MolotokThumbnailRenderer.create_fallback_icon_image("generic", 32).save_png(cache_png_path)

	var renderer_yield: MolotokThumbnailRenderer = MolotokThumbnailRenderer.new()
	add_child(renderer_yield)
	for _i: int in range(MolotokThumbnailRenderer.MAX_NON_RENDER_OPS_PER_FRAME + 1):
		renderer_yield._queue.append(cached_scene_path)
	renderer_yield._drain_queue()
	assert_true(renderer_yield._busy, "Renderer should suspend at tree.process_frame yield.")
	assert_false(
		renderer_yield._queue.is_empty(), "Remaining item should stay queued across yield."
	)
	renderer_yield.free()
	await get_tree().process_frame
	assert_false(is_instance_valid(renderer_yield), "Yielding renderer should be freed cleanly.")

	if FileAccess.file_exists(cache_png_path):
		DirAccess.remove_absolute(cache_png_path)
	if FileAccess.file_exists(cached_scene_path):
		DirAccess.remove_absolute(cached_scene_path)
	DirAccess.remove_absolute(tmp_dir)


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


## Verifies MolotokDock hides unavailable assets by default, reports counts, and prunes categories.
func test_dock_clean_clone_hides_unavailable_and_filters_categories() -> void:
	var dock: MolotokDock = MolotokDock.new()
	dock.visible = false
	add_child_autofree(dock)
	dock.size = Vector2(640.0, 320.0)
	dock._asset_list.size = Vector2(640.0, 220.0)
	dock.visible = true

	assert_false(
		dock.is_show_unavailable_enabled(), "Show Unavailable should be unchecked by default."
	)
	var total_entries: int = dock._current_entries.size()
	var shown_items: int = dock._asset_list.item_count
	assert_gt(shown_items, 20, "Default clean-clone dock should still display usable assets.")
	assert_lt(
		shown_items,
		total_entries,
		"Default clean-clone dock should hide broken/unavailable catalog assets."
	)

	var available_categories: Dictionary[String, bool] = {}
	for entry: Dictionary in dock._current_entries:
		if MolotokCatalog.is_entry_available(entry):
			var cat_name: String = MolotokGeometryUtils.get_str(entry, "category")
			if not cat_name.is_empty():
				available_categories[cat_name] = true

	for idx: int in range(shown_items):
		assert_false(
			dock._asset_list.is_item_unavailable(idx),
			"Every item shown while Show Unavailable is unchecked must be available."
		)

	for cat_idx: int in range(1, dock._category_option.item_count):
		var listed_cat: String = dock._category_option.get_item_text(cat_idx)
		assert_true(
			available_categories.has(listed_cat),
			(
				"Category dropdown should not include empty category '%s' from hidden assets."
				% listed_cat
			)
		)

	var status_text: String = dock._status_label.text
	assert_true(status_text.contains("shown"), "Status bar should report shown count.")
	assert_true(status_text.contains("available"), "Status bar should report available count.")
	assert_true(status_text.contains("hidden"), "Status bar should report hidden count.")


## Verifies Show Unavailable toggle round-trip, dimmed styling, badge prefixes, and tooltips.
func test_dock_show_unavailable_toggle_round_trip_styling_and_tooltips() -> void:
	var dock: MolotokDock = MolotokDock.new()
	dock.visible = false
	add_child_autofree(dock)
	dock.size = Vector2(640.0, 320.0)
	dock._asset_list.size = Vector2(640.0, 220.0)
	dock.visible = true

	var available_only_count: int = dock._asset_list.item_count
	var total_count: int = dock._current_entries.size()
	assert_lt(
		available_only_count, total_count, "Catalog should have unavailable assets to toggle."
	)

	dock._show_unavailable_check.button_pressed = true
	assert_true(dock.is_show_unavailable_enabled(), "Show Unavailable should report enabled.")
	assert_eq(
		dock._asset_list.item_count,
		total_count,
		"Enabling Show Unavailable should display all scanned entries."
	)
	assert_true(
		dock._status_label.text.contains("0 hidden"),
		"Status label should report 0 hidden when Show Unavailable is checked."
	)

	var found_unavailable_idx: int = -1
	for idx: int in range(dock._asset_list.item_count):
		if dock._asset_list.is_item_unavailable(idx):
			found_unavailable_idx = idx
			break
	assert_gte(found_unavailable_idx, 0, "Should find at least one unavailable item when shown.")

	var item_text: String = dock._asset_list.get_item_text(found_unavailable_idx)
	assert_true(
		(
			item_text.begins_with("[Missing] ")
			or item_text.begins_with("[LFS] ")
			or item_text.begins_with("[Stub] ")
		),
		"Unavailable item text '%s' should include an explicit status badge prefix." % item_text
	)
	assert_eq(
		dock._asset_list.get_item_custom_fg_color(found_unavailable_idx),
		MolotokDock.UNAVAILABLE_TEXT_COLOR,
		"Unavailable item should use dimmed foreground text color."
	)
	assert_eq(
		dock._asset_list.get_item_icon_modulate(found_unavailable_idx),
		MolotokDock.UNAVAILABLE_ICON_MODULATE,
		"Unavailable item should use dimmed icon modulation."
	)
	var tooltip: String = dock._asset_list.get_item_tooltip(found_unavailable_idx)
	assert_true(
		tooltip.contains(MolotokCatalog.SETUP_ASSETS_COMMAND),
		"Unavailable item tooltip should include setup command."
	)
	assert_true(
		tooltip.contains("Missing") or tooltip.contains("LFS") or tooltip.contains("Stub"),
		"Unavailable item tooltip should state the failure reason."
	)

	dock._show_unavailable_check.button_pressed = false
	assert_false(dock.is_show_unavailable_enabled(), "Show Unavailable should toggle back off.")
	assert_eq(
		dock._asset_list.item_count,
		available_only_count,
		"Disabling Show Unavailable should restore the available-only count."
	)


## Verifies stub ledger and DummySubScene detection classifies entries as stubbed and hides them.
func test_catalog_stub_ledger_and_dummy_subscene_detection() -> void:
	var tmp_dir: String = "user://test_molotok_stubs"
	DirAccess.make_dir_recursive_absolute(tmp_dir)

	var valid_path: String = tmp_dir.path_join("valid_asset.tscn")
	var valid_f: FileAccess = FileAccess.open(valid_path, FileAccess.WRITE)
	valid_f.store_string('[gd_scene format=3]\n\n[node name="Root" type="Node3D"]\n')
	valid_f.close()

	var dummy_stub_path: String = tmp_dir.path_join("dummy_stub.tscn")
	var dummy_f: FileAccess = FileAccess.open(dummy_stub_path, FileAccess.WRITE)
	dummy_f.store_string('[gd_scene format=3]\n[node name="DummySubScene" type="Node3D"]\n')
	dummy_f.close()

	var uses_dummy_path: String = tmp_dir.path_join("uses_dummy.tscn")
	var uses_dummy_f: FileAccess = FileAccess.open(uses_dummy_path, FileAccess.WRITE)
	uses_dummy_f.store_string(
		(
			(
				"[gd_scene format=3]\n"
				+ '[ext_resource type="PackedScene" path="%s" id="1"]\n'
				+ '[node name="Root" type="Node3D"]\n'
			)
			% dummy_stub_path
		)
	)
	uses_dummy_f.close()

	var ledger_target_path: String = tmp_dir.path_join("ledger_stub.tscn")
	var ledger_target_f: FileAccess = FileAccess.open(ledger_target_path, FileAccess.WRITE)
	ledger_target_f.store_string('[gd_scene format=3]\n[node name="Placeholder" type="Node3D"]\n')
	ledger_target_f.close()

	var uses_ledger_path: String = tmp_dir.path_join("uses_ledger_stub.tscn")
	var uses_ledger_f: FileAccess = FileAccess.open(uses_ledger_path, FileAccess.WRITE)
	uses_ledger_f.store_string(
		(
			(
				"[gd_scene format=3]\n"
				+ '[ext_resource type="PackedScene" path="%s" id="1"]\n'
				+ '[node name="Root" type="Node3D"]\n'
			)
			% ledger_target_path
		)
	)
	uses_ledger_f.close()

	var target_sha: String = FileAccess.get_sha256(ledger_target_path)
	var ledger_path: String = tmp_dir.path_join(".bellasdk_stub_state.json")
	var ledger_f: FileAccess = FileAccess.open(ledger_path, FileAccess.WRITE)
	ledger_f.store_string(
		JSON.stringify({"version": 1, "files": {ledger_target_path: {"sha256": target_sha}}})
	)
	ledger_f.close()

	var ctx: Dictionary = MolotokCatalog.create_availability_context(ledger_path)
	var valid_res: Dictionary = MolotokCatalog.evaluate_asset_availability(valid_path, ctx)
	assert_true(MolotokGeometryUtils.get_bool(valid_res, "ok", false))
	assert_eq(
		MolotokGeometryUtils.get_str(valid_res, "availability"),
		MolotokCatalog.AVAILABILITY_AVAILABLE
	)

	var dummy_res: Dictionary = MolotokCatalog.evaluate_asset_availability(dummy_stub_path, ctx)
	assert_false(MolotokGeometryUtils.get_bool(dummy_res, "ok", true))
	assert_eq(
		MolotokGeometryUtils.get_str(dummy_res, "availability"),
		MolotokCatalog.AVAILABILITY_STUBBED,
		"DummySubScene file should be classified as stubbed."
	)

	var uses_dummy_res: Dictionary = MolotokCatalog.evaluate_asset_availability(
		uses_dummy_path, ctx
	)
	assert_false(MolotokGeometryUtils.get_bool(uses_dummy_res, "ok", true))
	assert_eq(
		MolotokGeometryUtils.get_str(uses_dummy_res, "availability"),
		MolotokCatalog.AVAILABILITY_STUBBED,
		"Scene depending on DummySubScene should be classified as stubbed."
	)

	var ledger_res: Dictionary = MolotokCatalog.evaluate_asset_availability(ledger_target_path, ctx)
	assert_false(MolotokGeometryUtils.get_bool(ledger_res, "ok", true))
	assert_eq(
		MolotokGeometryUtils.get_str(ledger_res, "availability"),
		MolotokCatalog.AVAILABILITY_STUBBED,
		"Scene recorded in stub ledger with matching SHA-256 should be classified as stubbed."
	)

	var uses_ledger_res: Dictionary = MolotokCatalog.evaluate_asset_availability(
		uses_ledger_path, ctx
	)
	assert_false(MolotokGeometryUtils.get_bool(uses_ledger_res, "ok", true))
	assert_eq(
		MolotokGeometryUtils.get_str(uses_ledger_res, "availability"),
		MolotokCatalog.AVAILABILITY_STUBBED,
		"Scene depending on a ledger-tracked stub should be classified as stubbed."
	)

	var synthetic_entries: Array[Dictionary] = [
		{
			"path": valid_path,
			"name": "valid_asset",
			"category": "test",
			"asset_type": MolotokCatalog.TYPE_PREFABS_PROPS,
			"availability": MolotokCatalog.AVAILABILITY_AVAILABLE,
		},
		{
			"path": dummy_stub_path,
			"name": "dummy_stub",
			"category": "test",
			"asset_type": MolotokCatalog.TYPE_PREFABS_PROPS,
			"availability": MolotokCatalog.AVAILABILITY_STUBBED,
		},
		{
			"path": ledger_target_path,
			"name": "ledger_stub",
			"category": "test",
			"asset_type": MolotokCatalog.TYPE_PREFABS_PROPS,
			"availability": MolotokCatalog.AVAILABILITY_STUBBED,
		},
	]
	var default_filtered: Array[Dictionary] = MolotokCatalog.filter_entries(
		synthetic_entries, "All Categories", ""
	)
	assert_eq(default_filtered.size(), 1, "Stubbed entries should be hidden by default.")
	var all_filtered: Array[Dictionary] = MolotokCatalog.filter_entries(
		synthetic_entries, "All Categories", "", MolotokCatalog.TYPE_ALL, true
	)
	assert_eq(all_filtered.size(), 3, "include_unavailable=true should include stubbed entries.")

	for cleanup_path: String in [
		valid_path,
		dummy_stub_path,
		uses_dummy_path,
		ledger_target_path,
		uses_ledger_path,
		ledger_path,
	]:
		DirAccess.remove_absolute(cleanup_path)
	DirAccess.remove_absolute(tmp_dir)


## Verifies MolotokAssetList blocks drag payloads and drag_started for unavailable items.
func test_asset_list_blocks_drag_for_unavailable_items() -> void:
	var dock: MolotokDock = MolotokDock.new()
	dock.visible = false
	add_child_autofree(dock)
	dock.size = Vector2(640.0, 320.0)
	dock._asset_list.size = Vector2(640.0, 220.0)
	dock.visible = true
	dock._show_unavailable_check.button_pressed = true

	var dragged_paths: Array[String] = []
	dock._asset_list.drag_started.connect(func(path: String) -> void: dragged_paths.append(path))

	var bad_idx: int = -1
	for idx: int in range(dock._asset_list.item_count):
		if dock._asset_list.is_item_unavailable(idx):
			bad_idx = idx
			break
	assert_gte(bad_idx, 0, "Should locate an unavailable item to test drag blocking.")

	var bad_rect: Rect2 = dock._asset_list.get_item_rect(bad_idx)
	var bad_payload: Variant = dock._asset_list._get_drag_data(bad_rect.get_center())
	assert_null(bad_payload, "Dragging an unavailable item must return null payload.")
	assert_true(
		dragged_paths.is_empty(), "Dragging an unavailable item must not emit drag_started."
	)


## Verifies MolotokPlacer.arm() rejects missing, LFS, and stubbed scenes before loading.
func test_placer_arm_rejects_unavailable_scenes_before_load() -> void:
	var tmp_dir: String = "user://test_molotok_placer_guard"
	DirAccess.make_dir_recursive_absolute(tmp_dir)

	var lfs_glb_path: String = tmp_dir.path_join("pointer.glb")
	var lfs_f: FileAccess = FileAccess.open(lfs_glb_path, FileAccess.WRITE)
	lfs_f.store_string("version https://git-lfs.github.com/spec/v1\noid sha256:1234\nsize 512\n")
	lfs_f.close()

	var missing_dep_scene: String = tmp_dir.path_join("missing_dep.tscn")
	var miss_f: FileAccess = FileAccess.open(missing_dep_scene, FileAccess.WRITE)
	miss_f.store_string(
		(
			(
				"[gd_scene format=3]\n"
				+ '[ext_resource type="PackedScene" path="%s" id="1"]\n'
				+ '[node name="Root" type="Node3D"]\n'
			)
			% tmp_dir.path_join("nonexistent.glb")
		)
	)
	miss_f.close()

	var lfs_dep_scene: String = tmp_dir.path_join("lfs_dep.tscn")
	var lfs_dep_f: FileAccess = FileAccess.open(lfs_dep_scene, FileAccess.WRITE)
	lfs_dep_f.store_string(
		(
			(
				"[gd_scene format=3]\n"
				+ '[ext_resource type="PackedScene" path="%s" id="1"]\n'
				+ '[node name="Root" type="Node3D"]\n'
			)
			% lfs_glb_path
		)
	)
	lfs_dep_f.close()

	var dummy_stub_scene: String = tmp_dir.path_join("dummy_stub.tscn")
	var dummy_f: FileAccess = FileAccess.open(dummy_stub_scene, FileAccess.WRITE)
	dummy_f.store_string('[gd_scene format=3]\n[node name="DummySubScene" type="Node3D"]\n')
	dummy_f.close()

	var edited_root: Node3D = Node3D.new()
	add_child_autofree(edited_root)
	var placer: MolotokPlacer = MolotokPlacer.new()

	assert_true(
		placer.arm("res://prefabs/primitives/prim_cube_1m.tscn", edited_root),
		"Arming a valid self-contained prefab should succeed."
	)
	assert_true(placer.is_armed(), "Placer should report armed after valid scene.")

	for bad_path: String in [missing_dep_scene, lfs_dep_scene, dummy_stub_scene]:
		assert_false(
			placer.arm(bad_path, edited_root),
			"Placer.arm(%s) must return false for unavailable scenes." % bad_path
		)
		assert_false(placer.is_armed(), "Placer must not stay armed after rejecting %s." % bad_path)
		assert_eq(
			edited_root.get_child_count(),
			0,
			"Placer must not leave a ghost preview behind after rejecting %s." % bad_path
		)

	placer.cancel()
	await get_tree().process_frame
	for cleanup_path: String in [
		lfs_glb_path,
		missing_dep_scene,
		lfs_dep_scene,
		dummy_stub_scene,
	]:
		DirAccess.remove_absolute(cleanup_path)
	DirAccess.remove_absolute(tmp_dir)
