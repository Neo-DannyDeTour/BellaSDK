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


## Verifies unmatched search queries show the inline empty state and Clear Filters recovers.
func test_dock_empty_state_unmatched_search_and_clear_filters_recovery() -> void:
	var dock: MolotokDock = MolotokDock.new()
	dock.visible = false
	add_child_autofree(dock)

	assert_false(
		dock._empty_state_container.visible,
		"Empty state must stay hidden before the initial catalog scan runs."
	)
	assert_true(
		dock._asset_list.visible,
		"Asset list should stay visible by default on hidden docks before scan."
	)

	dock.size = Vector2(640.0, 320.0)
	dock._asset_list.size = Vector2(640.0, 220.0)
	dock.visible = true

	var initial_items: int = dock._asset_list.item_count
	assert_gt(initial_items, 0, "Visible dock should populate available assets.")
	assert_true(dock._asset_list.visible, "Asset list should be visible when items match.")
	assert_false(
		dock._empty_state_container.visible, "Empty state should stay hidden when items match."
	)

	# Narrow with an unmatched search while unavailable items remain hidden.
	dock._search_edit.text = "zzz_no_asset_matches_this_query"
	dock._on_search_changed(dock._search_edit.text)

	assert_eq(dock._asset_list.item_count, 0, "Unmatched query should produce zero items.")
	assert_false(dock._asset_list.visible, "Asset list should hide when zero items match.")
	assert_true(
		dock._empty_state_container.visible, "Empty state should appear when zero items match."
	)
	assert_true(
		dock._empty_state_clear_btn.visible,
		"Clear Filters button should be visible when a search filter is active."
	)
	assert_true(
		dock._empty_state_show_unavailable_btn.visible,
		"Show Unavailable button should also appear when hidden unavailable assets exist."
	)
	assert_true(
		(
			dock._empty_state_hint_label.visible
			and dock._empty_state_hint_label.text.contains(MolotokCatalog.SETUP_ASSETS_COMMAND)
		),
		"Setup command hint should be shown while unavailable assets are hidden."
	)

	# Clicking Clear Filters without a root change resets search and restores items.
	var scans_before_clear: int = dock.get_catalog_scan_count()
	dock._empty_state_clear_btn.pressed.emit()
	assert_eq(dock._search_edit.text, "", "Clear Filters should clear the search box.")
	assert_eq(
		dock.get_catalog_scan_count(),
		scans_before_clear,
		"Clear Filters should not rescan when root stayed on All."
	)
	assert_true(dock._asset_list.visible, "Asset list should reappear after Clear Filters.")
	assert_false(
		dock._empty_state_container.visible,
		"Empty state should hide after Clear Filters restores results."
	)
	assert_eq(
		dock._asset_list.item_count,
		initial_items,
		"Clear Filters should restore the full available item count."
	)

	# With Show Unavailable enabled and a non-All root + type + search active, Clear Filters
	# hides the unavailable hint/button before clearing and rescans back to All on click.
	dock._show_unavailable_check.button_pressed = true
	if dock._root_option.item_count > 1:
		dock._root_option.select(1)
		dock._on_root_selected(1)
	if dock._type_option.item_count > 1:
		dock._type_option.select(1)
		dock._on_type_selected(1)
	dock._search_edit.text = "zzz_still_unmatched"
	dock._on_search_changed(dock._search_edit.text)

	assert_true(dock._empty_state_container.visible, "Empty state should show for unmatched query.")
	assert_true(
		dock._empty_state_clear_btn.visible,
		"Clear Filters button should remain visible when filters are active."
	)
	assert_false(
		dock._empty_state_show_unavailable_btn.visible,
		"Show Unavailable button should hide when Show Unavailable is already enabled."
	)
	assert_false(
		dock._empty_state_hint_label.visible,
		"Setup command hint should hide when Show Unavailable is enabled and root has entries."
	)

	var scans_before_root_reset: int = dock.get_catalog_scan_count()
	dock._empty_state_clear_btn.pressed.emit()
	assert_eq(
		dock._get_selected_root_id(),
		MolotokCatalog.ROOT_ALL,
		"Clear Filters should reset root dropdown to All."
	)
	assert_eq(
		dock._get_selected_asset_type(),
		MolotokCatalog.TYPE_ALL,
		"Clear Filters should reset type dropdown to All Types."
	)
	assert_eq(dock._category_option.selected, 0, "Clear Filters should reset category to All.")
	assert_eq(dock._search_edit.text, "", "Clear Filters should clear search text.")
	assert_gt(
		dock.get_catalog_scan_count(),
		scans_before_root_reset,
		"Clear Filters should rescan catalog when root filter changed."
	)
	assert_true(dock._asset_list.visible, "Asset list should be visible after root reset.")
	assert_false(dock._empty_state_container.visible, "Empty state should hide after root reset.")


## Verifies hidden-unavailable-only and empty-root views surface setup command and recovery.
func test_dock_empty_state_hidden_unavailable_setup_hint_and_recovery() -> void:
	var dock: MolotokDock = MolotokDock.new()
	dock.visible = false
	add_child_autofree(dock)
	dock.size = Vector2(640.0, 320.0)
	dock._asset_list.size = Vector2(640.0, 220.0)
	dock.visible = true

	var unavailable_entries: Array[Dictionary] = [
		{
			"path": "res://props/fake_lfs_prop.tscn",
			"name": "fake_lfs_prop",
			"category": "props",
			"root_label": "Props",
			"resource_kind": "scene",
			"asset_type": MolotokCatalog.TYPE_PREFABS_PROPS,
			"availability": MolotokCatalog.AVAILABILITY_LFS_POINTER,
			"availability_reason": "Unpulled Git LFS pointer",
		},
		{
			"path": "res://props/fake_stub_prop.tscn",
			"name": "fake_stub_prop",
			"category": "props",
			"root_label": "Props",
			"resource_kind": "scene",
			"asset_type": MolotokCatalog.TYPE_PREFABS_PROPS,
			"availability": MolotokCatalog.AVAILABILITY_STUBBED,
			"availability_reason": "Stubbed placeholder asset",
		},
	]
	dock._current_entries = unavailable_entries
	dock._populate_categories(dock._get_type_filtered_entries())
	dock._populate_asset_list()

	assert_eq(
		dock._asset_list.item_count, 0, "Unavailable-only entries should be hidden by default."
	)
	assert_false(dock._asset_list.visible, "Asset list should hide when only unavailable exist.")
	assert_true(
		dock._empty_state_container.visible,
		"Empty state should show when all entries are hidden unavailable assets."
	)
	assert_false(
		dock._empty_state_clear_btn.visible, "Clear Filters should hide when no filter is active."
	)
	assert_true(
		dock._empty_state_show_unavailable_btn.visible,
		"Show Unavailable button should appear when unavailable items are hidden."
	)
	assert_true(
		dock._empty_state_hint_label.visible,
		"Setup command hint should be visible when unavailable items are hidden."
	)
	assert_true(
		dock._empty_state_hint_label.text.contains(MolotokCatalog.SETUP_ASSETS_COMMAND),
		"Setup command hint should reference MolotokCatalog.SETUP_ASSETS_COMMAND."
	)

	# Clicking Show Unavailable enables the toolbar toggle and repopulates the list.
	dock._empty_state_show_unavailable_btn.pressed.emit()
	assert_true(
		dock.is_show_unavailable_enabled(),
		"Show Unavailable recovery button should check the toolbar toggle."
	)
	assert_true(dock._asset_list.visible, "Asset list should reappear after Show Unavailable.")
	assert_false(
		dock._empty_state_container.visible,
		"Empty state should hide after Show Unavailable reveals items."
	)
	assert_eq(
		dock._asset_list.item_count,
		unavailable_entries.size(),
		"Show Unavailable recovery should display the previously hidden entries."
	)

	# Scanned root with zero entries also surfaces the setup command hint.
	dock._show_unavailable_check.button_pressed = false
	dock._current_entries = []
	dock._populate_categories(dock._get_type_filtered_entries())
	dock._populate_asset_list()

	assert_true(
		dock._empty_state_container.visible,
		"Empty state should appear when a scanned root has zero entries."
	)
	assert_true(
		(
			dock._empty_state_hint_label.visible
			and dock._empty_state_hint_label.text.contains(MolotokCatalog.SETUP_ASSETS_COMMAND)
		),
		"Zero-entry root should still surface MolotokCatalog.SETUP_ASSETS_COMMAND."
	)
	assert_true(
		dock._empty_state_show_unavailable_btn.visible,
		"Zero-entry root with Show Unavailable unchecked should expose Show Unavailable."
	)
