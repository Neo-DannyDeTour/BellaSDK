## Unit tests for Molotok built-in tool materials, split passes, collision filtering, and dock UI.
class_name TestMolotokToolMaterials
extends GutTest


## Frees test children before waiting a frame so deferred frees settle before orphan checks.
func after_each() -> void:
	for child: Node in get_children():
		if child != _awaiter and is_instance_valid(child) and not child.is_queued_for_deletion():
			child.queue_free()
	await get_tree().process_frame


## Verifies all three built-in tool materials load with unshaded translucent visuals and role tags.
func test_builtin_tool_materials_metadata_and_visuals() -> void:
	var cases: Array[Dictionary] = [
		{
			"path": "res://prefabs/materials/tools/tool_nodraw.tres",
			"role": MolotokBrush.TOOL_ROLE_NODRAW,
			"const_mat": MolotokBrush.TOOL_NODRAW_MATERIAL,
		},
		{
			"path": "res://prefabs/materials/tools/tool_shadow_blocker.tres",
			"role": MolotokBrush.TOOL_ROLE_SHADOW_BLOCKER,
			"const_mat": MolotokBrush.TOOL_SHADOW_BLOCKER_MATERIAL,
		},
		{
			"path": "res://prefabs/materials/tools/tool_player_clip.tres",
			"role": MolotokBrush.TOOL_ROLE_PLAYER_CLIP,
			"const_mat": MolotokBrush.TOOL_PLAYER_CLIP_MATERIAL,
		},
	]

	var seen_colors: Array[Color] = []
	for entry: Dictionary in cases:
		var path: String = str(entry.get("path", ""))
		var expected_role: String = str(entry.get("role", ""))
		var const_mat: Material = entry.get("const_mat", null) as Material
		var loaded: Material = load(path) as Material
		assert_not_null(loaded, "Tool material should load: %s" % path)
		assert_eq(loaded, const_mat, "Preloaded constant should match resource at %s" % path)
		assert_eq(
			MolotokBrush.get_material_tool_role(loaded),
			expected_role,
			"get_material_tool_role should classify %s as %s." % [path, expected_role]
		)
		assert_eq(
			MolotokBrush.get_tool_material(expected_role),
			loaded,
			"get_tool_material(%s) should return matching resource." % expected_role
		)
		assert_true(loaded is StandardMaterial3D, "Tool material should be StandardMaterial3D.")
		var std_mat: StandardMaterial3D = loaded as StandardMaterial3D
		assert_eq(
			std_mat.shading_mode,
			BaseMaterial3D.SHADING_MODE_UNSHADED,
			"Tool material should use unshaded shading for editor visibility."
		)
		assert_eq(
			std_mat.transparency,
			BaseMaterial3D.TRANSPARENCY_ALPHA,
			"Tool material should use alpha transparency for editor overlay."
		)
		assert_false(
			seen_colors.has(std_mat.albedo_color),
			"Each built-in tool material should have a distinct color."
		)
		seen_colors.append(std_mat.albedo_color)

	assert_eq(
		MolotokBrush.get_material_tool_role(MolotokBrush.DEFAULT_BRUSH_MATERIAL),
		MolotokBrush.TOOL_ROLE_NONE,
		"Standard grid material should resolve to empty tool role."
	)


## Verifies default brush and pipe materials load prefab_grid_grey.tres with its grid texture.
func test_default_brush_and_pipe_materials_load_grid_texture() -> void:
	var brush_mat: Material = MolotokBrush.DEFAULT_BRUSH_MATERIAL
	assert_not_null(brush_mat, "MolotokBrush.DEFAULT_BRUSH_MATERIAL should not be null.")
	assert_eq(
		brush_mat.resource_path,
		"res://prefabs/materials/prefab_grid_grey.tres",
		"DEFAULT_BRUSH_MATERIAL should resolve to prefab_grid_grey.tres."
	)
	assert_ne(
		brush_mat.resource_name,
		"prefab_grid_grey_fallback",
		"DEFAULT_BRUSH_MATERIAL should not fall back to prefab_grid_grey_fallback."
	)
	assert_true(
		brush_mat is StandardMaterial3D, "DEFAULT_BRUSH_MATERIAL should be a StandardMaterial3D."
	)
	var std_brush_mat: StandardMaterial3D = brush_mat as StandardMaterial3D
	assert_not_null(
		std_brush_mat.albedo_texture, "DEFAULT_BRUSH_MATERIAL should have a loaded albedo_texture."
	)

	var pipe_mat: Material = MolotokPipe.DEFAULT_PIPE_MATERIAL
	assert_not_null(pipe_mat, "MolotokPipe.DEFAULT_PIPE_MATERIAL should not be null.")
	assert_eq(
		pipe_mat,
		brush_mat,
		"DEFAULT_PIPE_MATERIAL should match MolotokBrush.DEFAULT_BRUSH_MATERIAL."
	)
	assert_eq(
		pipe_mat.resource_path,
		"res://prefabs/materials/prefab_grid_grey.tres",
		"DEFAULT_PIPE_MATERIAL should resolve to prefab_grid_grey.tres."
	)
	assert_ne(
		pipe_mat.resource_name,
		"prefab_grid_grey_fallback",
		"DEFAULT_PIPE_MATERIAL should not fall back to prefab_grid_grey_fallback."
	)
	var std_pipe_mat: StandardMaterial3D = pipe_mat as StandardMaterial3D
	assert_not_null(
		std_pipe_mat.albedo_texture, "DEFAULT_PIPE_MATERIAL should have a loaded albedo_texture."
	)


## Verifies nodraw hides faces at runtime, keeps solid collision, and stays pickable via tri mesh.
func test_nodraw_hides_runtime_mesh_keeps_collision_and_picking() -> void:
	var brush: MolotokBrush = _make_box(Vector3(2.0, 2.0, 2.0))
	add_child_autofree(brush)
	brush.set_face_material(0, MolotokBrush.TOOL_NODRAW_MATERIAL)

	var mesh_inst: MeshInstance3D = brush.get_node_or_null("BrushMesh") as MeshInstance3D
	assert_not_null(mesh_inst, "BrushMesh child should exist.")
	assert_not_null(mesh_inst.mesh, "Remaining 5 standard faces should remain in BrushMesh.")
	assert_null(
		brush.get_node_or_null("BrushShadowMesh"), "Nodraw faces should not create BrushShadowMesh."
	)
	assert_null(
		brush.get_node_or_null("BrushToolMesh"),
		"BrushToolMesh must not exist at runtime (not Engine.is_editor_hint())."
	)

	var col_count: int = _count_colliders(brush)
	assert_gt(col_count, 0, "Brush with nodraw face must retain solid collision.")

	# Paint all faces nodraw -> BrushMesh.mesh becomes null, collision + picking stay active.
	for f_idx: int in range(brush.faces.size()):
		brush.set_face_material(f_idx, MolotokBrush.TOOL_NODRAW_MATERIAL)

	assert_null(
		mesh_inst.mesh, "All-nodraw brush should emit zero visible surfaces into BrushMesh."
	)
	assert_gt(
		_count_colliders(brush), 0, "All-nodraw brush must still generate solid convex collision."
	)
	assert_not_null(
		brush.get_mesh_triangle_mesh(),
		"All-nodraw brush must retain _cached_tri_mesh for gizmo picking."
	)


## Verifies shadow_blocker emits SHADOWS_ONLY BrushShadowMesh and suppresses physics collision.
func test_shadow_blocker_emits_shadows_only_mesh_and_no_collision() -> void:
	var brush: MolotokBrush = _make_box(Vector3(4.0, 3.0, 4.0))
	add_child_autofree(brush)
	brush.flip_faces()
	assert_eq(
		_count_colliders(brush),
		6,
		"Flipped 6-face hollow room should start with 6 per-face slab colliders."
	)

	# Paint two faces as shadow_blocker -> those two faces move to BrushShadowMesh and drop physics.
	brush.set_face_material(0, MolotokBrush.TOOL_SHADOW_BLOCKER_MATERIAL)
	brush.set_face_material(1, MolotokBrush.TOOL_SHADOW_BLOCKER_MATERIAL)

	var shadow_inst: MeshInstance3D = brush.get_node_or_null("BrushShadowMesh") as MeshInstance3D
	assert_not_null(shadow_inst, "shadow_blocker faces should create BrushShadowMesh.")
	assert_not_null(shadow_inst.mesh, "BrushShadowMesh should have a built ArrayMesh.")
	assert_eq(
		shadow_inst.cast_shadow,
		GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY,
		"BrushShadowMesh must use SHADOW_CASTING_SETTING_SHADOWS_ONLY."
	)
	var shadow_mat: Material = shadow_inst.mesh.surface_get_material(0)
	assert_true(
		shadow_mat is StandardMaterial3D, "Shadow pass material should be StandardMaterial3D."
	)
	var std_shadow_mat: StandardMaterial3D = shadow_mat as StandardMaterial3D
	assert_eq(
		std_shadow_mat.transparency,
		BaseMaterial3D.TRANSPARENCY_DISABLED,
		"Shadow pass material must be opaque so shadow maps always render."
	)
	assert_eq(
		std_shadow_mat.cull_mode,
		BaseMaterial3D.CULL_DISABLED,
		"Shadow pass material should be double-sided to prevent backface light leaks."
	)
	assert_eq(
		_count_colliders(brush),
		4,
		"Flipped room with 2 shadow_blocker faces should emit colliders only for the 4 solid faces."
	)

	# Paint all faces shadow_blocker -> zero colliders, zero visible surfaces, valid tri mesh.
	for f_idx: int in range(brush.faces.size()):
		brush.set_face_material(f_idx, MolotokBrush.TOOL_SHADOW_BLOCKER_MATERIAL)

	var vis_inst: MeshInstance3D = brush.get_node_or_null("BrushMesh") as MeshInstance3D
	assert_null(vis_inst.mesh, "All-shadow_blocker brush should have no visible BrushMesh.")
	assert_eq(
		_count_colliders(brush), 0, "Pure shadow_blocker brush must emit zero physics colliders."
	)
	assert_not_null(
		brush.get_mesh_triangle_mesh(),
		"Pure shadow_blocker brush must stay pickable via TriangleMesh."
	)

	# Revert back to standard material -> BrushShadowMesh should be removed cleanly.
	for f_idx: int in range(brush.faces.size()):
		brush.set_face_material(f_idx, MolotokBrush.DEFAULT_BRUSH_MATERIAL)
	assert_null(
		brush.get_node_or_null("BrushShadowMesh"),
		"BrushShadowMesh should be removed when no shadow_blocker faces remain."
	)


## Verifies player_clip builds invisible layer-1 collider, exports cleanly, and reloads safely.
func test_player_clip_collision_export_and_reload() -> void:
	var brush: MolotokBrush = _make_box(Vector3(1.0, 2.0, 4.0))
	add_child_autofree(brush)
	for f_idx: int in range(brush.faces.size()):
		brush.set_face_material(f_idx, MolotokBrush.TOOL_PLAYER_CLIP_MATERIAL)

	assert_eq(brush.collision_layer, 1, "player_clip brush should use environment layer 1.")
	var vis_inst: MeshInstance3D = brush.get_node_or_null("BrushMesh") as MeshInstance3D
	assert_null(vis_inst.mesh, "All-player_clip brush should have no runtime visible mesh.")
	assert_null(
		brush.get_node_or_null("BrushShadowMesh"),
		"player_clip faces should not emit BrushShadowMesh."
	)
	assert_gt(_count_colliders(brush), 0, "All-player_clip brush must emit solid collision.")
	assert_not_null(
		brush.get_mesh_triangle_mesh(),
		"All-player_clip brush must remain selectable via gizmo TriangleMesh."
	)

	var test_dir: String = "user://molotok_tool_mat_export_test"
	var res: Dictionary = MolotokPrefabExporter.save_brush_as_prefab(
		brush, "test_player_clip_ramp", test_dir, true
	)
	assert_true(
		bool(res.get("ok", false)),
		(
			"All-player_clip brush should export cleanly without empty-mesh error: %s"
			% str(res.get("error", ""))
		)
	)
	var saved_path: String = str(res.get("path", ""))
	assert_true(FileAccess.file_exists(saved_path), "Exported player_clip prefab should exist.")

	var packed: PackedScene = ResourceLoader.load(saved_path) as PackedScene
	assert_not_null(packed, "Exported player_clip prefab should load as PackedScene.")
	var inst: MolotokBrush = packed.instantiate() as MolotokBrush
	assert_not_null(inst, "Loaded player_clip prefab should instantiate as MolotokBrush.")
	add_child_autofree(inst)
	assert_null(
		inst.get_node_or_null("BrushToolMesh"),
		"Reloaded player_clip prefab must not contain BrushToolMesh at runtime."
	)
	assert_gt(_count_colliders(inst), 0, "Reloaded player_clip prefab must preserve collision.")

	# Also verify shadow_blocker prefab serializes BrushShadowMesh cleanly.
	var sb_brush: MolotokBrush = _make_box(Vector3(2.0, 2.0, 2.0))
	add_child_autofree(sb_brush)
	sb_brush.set_face_material(0, MolotokBrush.TOOL_SHADOW_BLOCKER_MATERIAL)
	var sb_res: Dictionary = MolotokPrefabExporter.save_brush_as_prefab(
		sb_brush, "test_shadow_blocker_room", test_dir, true
	)
	assert_true(bool(sb_res.get("ok", false)), "Mixed shadow_blocker brush should export cleanly.")
	var sb_path: String = str(sb_res.get("path", ""))
	var sb_packed: PackedScene = ResourceLoader.load(sb_path) as PackedScene
	var sb_inst: MolotokBrush = sb_packed.instantiate() as MolotokBrush
	add_child_autofree(sb_inst)
	var sb_shadow: MeshInstance3D = sb_inst.get_node_or_null("BrushShadowMesh") as MeshInstance3D
	assert_not_null(sb_shadow, "Reloaded prefab should retain serialized BrushShadowMesh.")
	assert_eq(
		sb_shadow.cast_shadow,
		GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY,
		"Reloaded BrushShadowMesh should preserve SHADOWS_ONLY cast mode."
	)

	if FileAccess.file_exists(saved_path):
		DirAccess.remove_absolute(saved_path)
	if FileAccess.file_exists(sb_path):
		DirAccess.remove_absolute(sb_path)
	if DirAccess.dir_exists_absolute(test_dir):
		DirAccess.remove_absolute(test_dir)


## Verifies BrushToolMesh visibility toggle, thumbnail exclusion, and 5-key face schema.
func test_tool_mesh_toggle_thumbnail_exclusion_and_schema() -> void:
	var prev_vis: bool = MolotokBrush.is_editor_tool_faces_visible()
	MolotokBrush.set_editor_tool_faces_visible(true)

	var root: Node3D = Node3D.new()
	add_child_autofree(root)
	var brush: MolotokBrush = _make_box(Vector3(2.0, 2.0, 2.0))
	brush._force_editor_tool_preview = true
	root.add_child(brush)
	brush.set_face_material(0, MolotokBrush.TOOL_NODRAW_MATERIAL)
	brush.set_face_material(1, MolotokBrush.TOOL_SHADOW_BLOCKER_MATERIAL)
	brush.set_face_material(2, MolotokBrush.TOOL_PLAYER_CLIP_MATERIAL)

	var tool_inst: MeshInstance3D = brush.get_node_or_null("BrushToolMesh") as MeshInstance3D
	assert_not_null(tool_inst, "Editor preview mode should build BrushToolMesh for tool faces.")
	assert_true(tool_inst.visible, "BrushToolMesh should start visible when Show Tool Faces is ON.")
	assert_eq(
		tool_inst.cast_shadow,
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		"BrushToolMesh must never cast shadows."
	)
	assert_eq(
		tool_inst.mesh.get_surface_count(),
		3,
		"BrushToolMesh should group nodraw, shadow_blocker, and player_clip into 3 surfaces."
	)

	# Verify BrushToolMesh owner stays null even when serialize_children is true.
	brush.serialize_children = true
	assert_null(tool_inst.owner, "BrushToolMesh owner must remain null so it never serializes.")

	# Verify Show Tool Faces toggle hides/shows BrushToolMesh across scene tree.
	MolotokBrush.apply_tool_faces_visibility_to_tree(root, false)
	assert_false(tool_inst.visible, "Unchecking Show Tool Faces should hide BrushToolMesh.")
	MolotokBrush.apply_tool_faces_visibility_to_tree(root, true)
	assert_true(tool_inst.visible, "Re-checking Show Tool Faces should restore BrushToolMesh.")

	# Verify MolotokThumbnailRenderer ignores BrushToolMesh and BrushShadowMesh for AABB.
	for f_idx: int in range(brush.faces.size()):
		brush.set_face_material(f_idx, MolotokBrush.TOOL_SHADOW_BLOCKER_MATERIAL)
	var aabb_info: Dictionary = MolotokThumbnailRenderer.compute_node_aabb(brush)
	assert_false(
		bool(aabb_info.get("valid", true)),
		"Thumbnail AABB must exclude BrushToolMesh and SHADOWS_ONLY BrushShadowMesh."
	)

	# Verify 5-key face dictionary format is strictly preserved.
	var expected_keys: Array[String] = [
		"indices", "material", "uv_offset", "uv_rotation", "uv_scale"
	]
	for f_dict: Dictionary in brush.faces:
		var keys: Array = f_dict.keys()
		keys.sort()
		assert_eq(keys, expected_keys, "Face dictionary must preserve the exact 5-key schema.")

	MolotokBrush.set_editor_tool_faces_visible(prev_vis)


## Verifies MolotokDock preset buttons, Show Tool Faces checkbox, and Shift+T/Shift+RMB workflows.
func test_dock_tool_presets_checkbox_and_brush_tool_workflow() -> void:
	var dock: MolotokDock = MolotokDock.new()
	add_child_autofree(dock)

	assert_not_null(dock._show_tool_faces_check, "Dock toolbar should have Show Tool Faces box.")
	assert_true(dock.is_show_tool_faces_enabled(), "Show Tool Faces should default to checked.")
	assert_not_null(dock._nodraw_preset_btn, "Face bar should have Nodraw preset button.")
	assert_not_null(
		dock._shadow_blocker_preset_btn, "Face bar should have Shadow Blocker preset button."
	)
	assert_not_null(dock._player_clip_preset_btn, "Face bar should have Player Clip preset button.")

	var preset_mats: Array[Material] = []
	dock.tool_material_preset_requested.connect(
		func(mat: Material) -> void: preset_mats.append(mat)
	)
	var toggle_states: Array[bool] = []
	dock.show_tool_faces_toggled.connect(func(enabled: bool) -> void: toggle_states.append(enabled))

	dock._nodraw_preset_btn.pressed.emit()
	dock._shadow_blocker_preset_btn.pressed.emit()
	dock._player_clip_preset_btn.pressed.emit()
	assert_eq(preset_mats.size(), 3, "Clicking all 3 preset buttons should emit 3 preset signals.")
	assert_eq(preset_mats[0], MolotokBrush.TOOL_NODRAW_MATERIAL, "First preset should be Nodraw.")
	assert_eq(
		preset_mats[1],
		MolotokBrush.TOOL_SHADOW_BLOCKER_MATERIAL,
		"Second preset should be Shadow Blocker."
	)
	assert_eq(
		preset_mats[2],
		MolotokBrush.TOOL_PLAYER_CLIP_MATERIAL,
		"Third preset should be Player Clip."
	)

	dock._show_tool_faces_check.button_pressed = false
	assert_eq(toggle_states, [false], "Unchecking Show Tool Faces should emit toggled(false).")
	dock.set_show_tool_faces_ui(true)
	assert_true(dock.is_show_tool_faces_enabled(), "set_show_tool_faces_ui should sync checkbox.")
	assert_eq(toggle_states, [false], "set_show_tool_faces_ui must not re-emit toggled signal.")

	# Verify BrushTool Shift+T apply and Shift+RMB eyedropper round-trip with tool materials.
	var brush: MolotokBrush = _make_box(Vector3(2.0, 2.0, 2.0))
	add_child_autofree(brush)
	var tool: MolotokBrushTool = MolotokBrushTool.new()
	tool.sync_selection([brush])
	tool.set_mode(int(MolotokBrushTool.ToolMode.FACE_PUSH_PULL))
	tool.set_active_material(MolotokBrush.TOOL_SHADOW_BLOCKER_MATERIAL)
	tool.select_face(0, false)
	assert_true(
		tool.apply_active_material_to_selected_faces(),
		"Applying active tool material to selected face should succeed."
	)
	assert_eq(
		brush.get_face_material(0),
		MolotokBrush.TOOL_SHADOW_BLOCKER_MATERIAL,
		"Face 0 should receive tool_shadow_blocker.tres."
	)

	var sampled: Material = tool.sample_face_material(brush, 0)
	assert_eq(
		sampled,
		MolotokBrush.TOOL_SHADOW_BLOCKER_MATERIAL,
		"Shift+RMB eyedropper should sample tool_shadow_blocker.tres."
	)
	tool.select_face(1, false)
	assert_true(
		tool.apply_active_material_to_selected_faces(),
		"Applying sampled tool material to adjacent face should succeed."
	)
	assert_eq(
		brush.get_face_material(1),
		MolotokBrush.TOOL_SHADOW_BLOCKER_MATERIAL,
		"Adjacent face should receive sampled tool_shadow_blocker.tres."
	)
	tool.cleanup()


func _make_box(size: Vector3) -> MolotokBrush:
	return MolotokPrimitives.create_brush(MolotokPrimitives.ShapeType.BOX, {"size": size})


func _count_colliders(brush: MolotokBrush) -> int:
	var count: int = 0
	for child: Node in brush.get_children():
		if child is CollisionShape3D and String(child.name).begins_with("BrushCol_"):
			count += 1
	return count
