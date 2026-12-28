class_name TestAccessibilityPersistence
extends GutTest
## Unit tests verifying High Contrast boot styling, per-node override restoration,
## and post-boot ExtendedCamera3D Vision Assist synchronization.

## Script under test for HighContrastManager.
const HIGH_CONTRAST_SCRIPT: GDScript = preload("res://ui/HighContrastManager.gd")
const SUBTITLE_LAYER_SCENE: PackedScene = preload("res://ui/SubtitleLayer.tscn")
const ACCESSIBILITY_PANEL_SCENE: PackedScene = preload("res://ui/accessibility_panel.tscn")
const VIDEO_OPTIONS_PANEL_SCENE: PackedScene = preload("res://ui/video_options_panel.tscn")

## Saved Vision Assist state restored in after_each.
var _saved_va_active: bool = false
var _saved_va_mode: String = ""
var _saved_hc_setting: bool = false
var _saved_hc_active: bool = false


## Captures live global accessibility state before each test.
func before_each() -> void:
	if is_instance_valid(VisionAssistManager):
		_saved_va_active = VisionAssistManager.is_active
		_saved_va_mode = VisionAssistManager.current_mode
	if is_instance_valid(GlobalSettings):
		_saved_hc_setting = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_HIGH_CONTRAST_UI,
			SettingsSchema.DEFAULT_HIGH_CONTRAST_UI
		)
	if is_instance_valid(HighContrastManager):
		_saved_hc_active = HighContrastManager.is_active


## Restores global accessibility state after each test.
func after_each() -> void:
	if is_instance_valid(GlobalSettings):
		GlobalSettings.config.set_value(
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_HIGH_CONTRAST_UI,
			_saved_hc_setting
		)
	if is_instance_valid(Events):
		Events.high_contrast_toggled.emit(_saved_hc_active)
		if not _saved_va_mode.is_empty():
			Events.vision_assist_mode_changed.emit(_saved_va_mode)
		Events.vision_assist_toggled.emit(_saved_va_active)


## Verifies HighContrastManager styles existing and newly added controls on boot.
func test_high_contrast_boot_styles_existing_and_new_controls() -> void:
	var container: VBoxContainer = VBoxContainer.new()
	var lbl: Label = Label.new()
	lbl.text = "Existing Label"
	var rtl: RichTextLabel = RichTextLabel.new()
	rtl.text = "Existing RichText"
	var btn: Button = Button.new()
	btn.text = "Existing Button"
	var line_edit: LineEdit = LineEdit.new()
	var text_edit: TextEdit = TextEdit.new()
	var tab_bar: TabBar = TabBar.new()
	container.add_child(lbl)
	container.add_child(rtl)
	container.add_child(btn)
	container.add_child(line_edit)
	container.add_child(text_edit)
	container.add_child(tab_bar)
	add_child_autofree(container)

	# Simulate saved high_contrast_ui = true before instantiating HighContrastManager.
	GlobalSettings.config.set_value(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_HIGH_CONTRAST_UI, true
	)
	var hc_mgr: Node = HIGH_CONTRAST_SCRIPT.new() as Node
	assert_not_null(hc_mgr)
	add_child_autofree(hc_mgr)

	assert_true(bool(hc_mgr.get(&"is_active")), "HighContrastManager must read saved true at boot.")
	assert_true(
		lbl.has_theme_stylebox_override(&"normal"),
		"Existing Label must receive background stylebox."
	)
	assert_eq(
		lbl.get_theme_color(&"font_color"),
		Color(1.0, 1.0, 1.0, 1.0),
		"Existing Label must receive white foreground text color."
	)
	assert_eq(
		rtl.get_theme_color(&"default_color"),
		Color(1.0, 1.0, 1.0, 1.0),
		"Existing RichTextLabel must receive white default_color."
	)
	assert_true(
		btn.has_theme_stylebox_override(&"normal"), "Existing Button must receive normal stylebox."
	)
	assert_true(
		btn.has_theme_stylebox_override(&"focus"), "Existing Button must receive focus stylebox."
	)
	assert_eq(
		btn.get_theme_color(&"font_color"),
		Color(1.0, 1.0, 1.0, 1.0),
		"Existing Button must receive white font_color."
	)
	assert_true(
		line_edit.has_theme_stylebox_override(&"normal"),
		"Existing LineEdit must receive normal stylebox."
	)
	assert_eq(
		line_edit.get_theme_color(&"font_color"),
		Color(1.0, 1.0, 1.0, 1.0),
		"Existing LineEdit must receive white font_color."
	)
	assert_true(
		text_edit.has_theme_stylebox_override(&"normal"),
		"Existing TextEdit must receive normal stylebox."
	)
	assert_true(
		tab_bar.has_theme_stylebox_override(&"tab_selected"),
		"Existing TabBar must receive tab_selected stylebox."
	)

	# Newly added controls after boot must also receive high-contrast styles automatically.
	var late_btn: Button = Button.new()
	container.add_child(late_btn)
	assert_true(
		late_btn.has_theme_stylebox_override(&"normal"),
		"Newly added Button must receive high-contrast stylebox."
	)
	assert_eq(
		late_btn.get_theme_color(&"font_color"),
		Color(1.0, 1.0, 1.0, 1.0),
		"Newly added Button must receive white font_color."
	)

	# Clean disable before autofree.
	hc_mgr.call(&"_on_high_contrast_toggled", false)


## Verifies toggling High Contrast off restores prior custom stylebox and font color overrides.
func test_high_contrast_disable_restores_original_per_node_overrides() -> void:
	var container: VBoxContainer = VBoxContainer.new()
	var custom_lbl: Label = Label.new()
	var orig_lbl_sb: StyleBoxFlat = StyleBoxFlat.new()
	orig_lbl_sb.bg_color = Color(0.2, 0.3, 0.4, 1.0)
	var orig_lbl_color: Color = Color(0.9, 0.2, 0.1, 1.0)
	custom_lbl.add_theme_stylebox_override(&"normal", orig_lbl_sb)
	custom_lbl.add_theme_color_override(&"font_color", orig_lbl_color)

	var plain_lbl: Label = Label.new()

	var custom_btn: Button = Button.new()
	var orig_btn_sb: StyleBoxFlat = StyleBoxFlat.new()
	orig_btn_sb.bg_color = Color(0.1, 0.5, 0.2, 1.0)
	var orig_btn_color: Color = Color(0.2, 0.8, 0.9, 1.0)
	custom_btn.add_theme_stylebox_override(&"normal", orig_btn_sb)
	custom_btn.add_theme_color_override(&"font_color", orig_btn_color)

	container.add_child(custom_lbl)
	container.add_child(plain_lbl)
	container.add_child(custom_btn)
	add_child_autofree(container)

	GlobalSettings.config.set_value(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_HIGH_CONTRAST_UI, false
	)
	var hc_mgr: Node = HIGH_CONTRAST_SCRIPT.new() as Node
	add_child_autofree(hc_mgr)

	# Enable twice to verify idempotency does not clobber saved snapshots.
	hc_mgr.call(&"_on_high_contrast_toggled", true)
	hc_mgr.call(&"_on_high_contrast_toggled", true)

	assert_ne(
		custom_lbl.get_theme_stylebox(&"normal"),
		orig_lbl_sb,
		"Custom Label stylebox should be replaced while High Contrast is active."
	)
	assert_eq(custom_lbl.get_theme_color(&"font_color"), Color(1.0, 1.0, 1.0, 1.0))

	# Disable High Contrast -> original overrides must be restored intact.
	hc_mgr.call(&"_on_high_contrast_toggled", false)

	assert_true(
		custom_lbl.has_theme_stylebox_override(&"normal"),
		"Custom Label must retain its original stylebox override."
	)
	assert_eq(
		custom_lbl.get_theme_stylebox(&"normal"),
		orig_lbl_sb,
		"Custom Label must restore the exact original StyleBox instance."
	)
	assert_eq(
		custom_lbl.get_theme_color(&"font_color"),
		orig_lbl_color,
		"Custom Label must restore its exact original font color."
	)
	assert_false(
		plain_lbl.has_theme_stylebox_override(&"normal"),
		"Plain Label without prior stylebox override must have override removed."
	)
	assert_false(
		plain_lbl.has_theme_color_override(&"font_color"),
		"Plain Label without prior color override must have override removed."
	)
	assert_eq(
		custom_btn.get_theme_stylebox(&"normal"),
		orig_btn_sb,
		"Custom Button must restore its original normal StyleBox."
	)
	assert_eq(
		custom_btn.get_theme_color(&"font_color"),
		orig_btn_color,
		"Custom Button must restore its original font_color."
	)
	assert_false(
		custom_btn.has_theme_stylebox_override(&"focus"),
		"Custom Button without prior focus override must have focus override removed."
	)


## Creates a minimal VisionAssistMesh with a ShaderMaterial supporting the mode uniform.
func _make_vision_assist_mesh() -> MeshInstance3D:
	var mesh_inst: MeshInstance3D = MeshInstance3D.new()
	mesh_inst.name = "VisionAssistMesh"
	mesh_inst.mesh = QuadMesh.new()
	var shader: Shader = Shader.new()
	shader.code = """
shader_type spatial;
uniform int mode = 0;
uniform vec4 blue_base = vec4(0.0);
uniform vec4 blue_outline = vec4(0.0);
uniform vec4 grey_base = vec4(0.0);
uniform vec4 grey_outline = vec4(0.0);
void fragment() { ALBEDO = vec3(0.0); }
"""
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = shader
	mesh_inst.set_surface_override_material(0, mat)
	mesh_inst.visible = false
	return mesh_inst


## Verifies spawning an ExtendedCamera3D after boot syncs active Vision Assist state and mode.
func test_post_boot_camera_syncs_vision_assist_state_and_mode() -> void:
	# Activate Vision Assist with "pure_black" (mode = 2) before spawning camera.
	Events.vision_assist_mode_changed.emit("pure_black")
	Events.vision_assist_toggled.emit(true)

	var cam: ExtendedCamera3D = ExtendedCamera3D.new()
	cam.is_player_camera = true
	var va_mesh: MeshInstance3D = _make_vision_assist_mesh()
	cam.add_child(va_mesh)
	add_child_autofree(cam)

	assert_true(
		va_mesh.visible,
		"Post-boot ExtendedCamera3D must activate vision_assist_mesh immediately when enabled."
	)
	var mat: ShaderMaterial = va_mesh.get_surface_override_material(0) as ShaderMaterial
	assert_not_null(mat)
	assert_eq(
		int(mat.get_shader_parameter(&"mode")),
		2,
		"Post-boot ExtendedCamera3D must apply saved Vision Assist mode (pure_black -> 2)."
	)

	# SubViewport preview camera must also synchronize mode and active visibility on spawn.
	Events.vision_assist_mode_changed.emit("grey")
	var sub_vp: SubViewport = SubViewport.new()
	var preview_cam: ExtendedCamera3D = ExtendedCamera3D.new()
	preview_cam.is_player_camera = false
	var preview_mesh: MeshInstance3D = _make_vision_assist_mesh()
	preview_cam.add_child(preview_mesh)
	sub_vp.add_child(preview_cam)
	add_child_autofree(sub_vp)

	assert_true(
		preview_mesh.visible,
		"Post-boot preview camera in SubViewport must activate vision_assist_mesh when enabled."
	)
	var preview_mat: ShaderMaterial = (
		preview_mesh.get_surface_override_material(0) as ShaderMaterial
	)
	assert_eq(
		int(preview_mat.get_shader_parameter(&"mode")),
		3,
		"Post-boot preview camera must apply active Vision Assist mode (grey -> 3)."
	)

	# Spawning a camera while Vision Assist is disabled must keep vision_assist_mesh hidden.
	Events.vision_assist_toggled.emit(false)
	var cam_off: ExtendedCamera3D = ExtendedCamera3D.new()
	cam_off.is_player_camera = true
	var va_mesh_off: MeshInstance3D = _make_vision_assist_mesh()
	va_mesh_off.visible = true
	cam_off.add_child(va_mesh_off)
	add_child_autofree(cam_off)

	assert_false(
		va_mesh_off.visible,
		"Post-boot ExtendedCamera3D must keep vision_assist_mesh hidden when Vision Assist is off."
	)


## Verifies HighContrastManager skips SubtitleLayer and preserves custom subtitle styling.
func test_high_contrast_skips_subtitle_layer_and_preserves_custom_background() -> void:
	var sub_layer: CanvasLayer = SUBTITLE_LAYER_SCENE.instantiate() as CanvasLayer
	add_child_autofree(sub_layer)

	var sub_label: RichTextLabel = sub_layer.get(&"subtitle_label") as RichTextLabel
	var bg_panel: PanelContainer = sub_layer.get(&"background_panel") as PanelContainer
	assert_not_null(sub_label)
	assert_not_null(bg_panel)

	# Configure custom semi-transparent blue subtitle background.
	sub_layer.call(&"_on_subtitle_bg_color_changed", "blue")
	sub_layer.call(&"_on_subtitle_bg_opacity_changed", 0.45)
	var custom_bg_sb: StyleBoxFlat = bg_panel.get_theme_stylebox(&"panel") as StyleBoxFlat
	assert_not_null(custom_bg_sb)
	assert_almost_eq(custom_bg_sb.bg_color.a, 0.45, 0.01)

	GlobalSettings.config.set_value(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_HIGH_CONTRAST_UI, false
	)
	var hc_mgr: Node = HIGH_CONTRAST_SCRIPT.new() as Node
	add_child_autofree(hc_mgr)

	hc_mgr.call(&"_on_high_contrast_toggled", true)

	assert_false(
		sub_label.has_theme_stylebox_override(&"normal"),
		"SubtitleLayer.subtitle_label must not receive an opaque High Contrast stylebox."
	)
	assert_false(
		sub_label.has_theme_color_override(&"default_color"),
		"SubtitleLayer.subtitle_label must not receive a High Contrast default_color override."
	)
	assert_eq(
		bg_panel.get_theme_stylebox(&"panel"),
		custom_bg_sb,
		"SubtitleLayer.background_panel must preserve its custom StyleBox."
	)
	assert_almost_eq(
		(bg_panel.get_theme_stylebox(&"panel") as StyleBoxFlat).bg_color.a,
		0.45,
		0.01,
		"SubtitleLayer.background_panel must preserve custom opacity."
	)

	# A SubtitleLayer added while High Contrast is already active must also be skipped.
	var late_sub: CanvasLayer = SUBTITLE_LAYER_SCENE.instantiate() as CanvasLayer
	add_child_autofree(late_sub)
	var late_label: RichTextLabel = late_sub.get(&"subtitle_label") as RichTextLabel
	assert_false(
		late_label.has_theme_stylebox_override(&"normal"),
		"Newly added SubtitleLayer must be skipped during node_added when High Contrast is active."
	)

	hc_mgr.call(&"_on_high_contrast_toggled", false)


## Verifies PopupMenu, OptionButton popup, HSlider, VSlider, PanelContainer, and ItemList styling
## and full override restoration on disable.
func test_high_contrast_styles_and_restores_popups_sliders_panels_and_item_lists() -> void:
	var container: VBoxContainer = VBoxContainer.new()

	var opt_btn: OptionButton = OptionButton.new()
	opt_btn.add_item("Option A")
	opt_btn.add_item("Option B")
	var opt_popup: PopupMenu = opt_btn.get_popup()
	var orig_popup_sb: StyleBoxFlat = StyleBoxFlat.new()
	orig_popup_sb.bg_color = Color(0.15, 0.25, 0.35, 1.0)
	var orig_popup_col: Color = Color(0.8, 0.7, 0.6, 1.0)
	opt_popup.add_theme_stylebox_override(&"panel", orig_popup_sb)
	opt_popup.add_theme_color_override(&"font_color", orig_popup_col)

	var standalone_popup: PopupMenu = PopupMenu.new()
	standalone_popup.add_item("Standalone")

	var h_slider: HSlider = HSlider.new()
	var orig_slider_sb: StyleBoxFlat = StyleBoxFlat.new()
	orig_slider_sb.bg_color = Color(0.3, 0.3, 0.3, 1.0)
	h_slider.add_theme_stylebox_override(&"slider", orig_slider_sb)

	var v_slider: VSlider = VSlider.new()

	var panel_container: PanelContainer = PanelContainer.new()
	var orig_panel_sb: StyleBoxFlat = StyleBoxFlat.new()
	orig_panel_sb.bg_color = Color(0.1, 0.2, 0.3, 0.8)
	panel_container.add_theme_stylebox_override(&"panel", orig_panel_sb)

	var plain_panel: PanelContainer = PanelContainer.new()

	var item_list: ItemList = ItemList.new()
	item_list.add_item("Entry 1")
	var orig_list_col: Color = Color(0.4, 0.9, 0.5, 1.0)
	item_list.add_theme_color_override(&"font_color", orig_list_col)

	container.add_child(opt_btn)
	container.add_child(standalone_popup)
	container.add_child(h_slider)
	container.add_child(v_slider)
	container.add_child(panel_container)
	container.add_child(plain_panel)
	container.add_child(item_list)
	add_child_autofree(container)

	GlobalSettings.config.set_value(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_HIGH_CONTRAST_UI, false
	)
	var hc_mgr: Node = HIGH_CONTRAST_SCRIPT.new() as Node
	add_child_autofree(hc_mgr)

	# Enable twice to verify idempotency does not overwrite saved snapshots.
	hc_mgr.call(&"_on_high_contrast_toggled", true)
	hc_mgr.call(&"_on_high_contrast_toggled", true)

	# Verify OptionButton popup and standalone PopupMenu received high-contrast styles.
	assert_ne(
		opt_popup.get_theme_stylebox(&"panel"),
		orig_popup_sb,
		"OptionButton.get_popup() must receive High Contrast panel stylebox."
	)
	assert_true(
		opt_popup.has_theme_stylebox_override(&"hover"),
		"OptionButton.get_popup() must receive High Contrast hover stylebox."
	)
	assert_eq(
		opt_popup.get_theme_color(&"font_color"),
		Color(1.0, 1.0, 1.0, 1.0),
		"OptionButton.get_popup() must receive white font_color."
	)
	assert_true(
		standalone_popup.has_theme_stylebox_override(&"panel"),
		"Standalone PopupMenu must receive High Contrast panel stylebox."
	)
	assert_eq(
		standalone_popup.get_theme_color(&"font_hover_color"),
		Color(1.0, 1.0, 0.0, 1.0),
		"Standalone PopupMenu must receive yellow font_hover_color."
	)

	# Verify HSlider and VSlider received high-contrast styles.
	assert_ne(
		h_slider.get_theme_stylebox(&"slider"),
		orig_slider_sb,
		"HSlider must receive High Contrast slider stylebox."
	)
	assert_true(h_slider.has_theme_stylebox_override(&"grabber_area"))
	assert_true(h_slider.has_theme_stylebox_override(&"grabber_area_highlight"))
	assert_true(v_slider.has_theme_stylebox_override(&"slider"))
	assert_true(v_slider.has_theme_stylebox_override(&"grabber_area"))
	assert_true(v_slider.has_theme_stylebox_override(&"grabber_area_highlight"))

	# Verify PanelContainer and ItemList received high-contrast styles.
	assert_ne(panel_container.get_theme_stylebox(&"panel"), orig_panel_sb)
	assert_true(plain_panel.has_theme_stylebox_override(&"panel"))
	assert_true(item_list.has_theme_stylebox_override(&"panel"))
	assert_true(item_list.has_theme_stylebox_override(&"selected"))
	assert_eq(item_list.get_theme_color(&"font_color"), Color(1.0, 1.0, 1.0, 1.0))
	assert_eq(item_list.get_theme_color(&"font_selected_color"), Color(1.0, 1.0, 0.0, 1.0))

	# Disable High Contrast and verify every Control and PopupMenu restores its prior state.
	hc_mgr.call(&"_on_high_contrast_toggled", false)

	assert_eq(
		opt_popup.get_theme_stylebox(&"panel"),
		orig_popup_sb,
		"OptionButton.get_popup() must restore its original panel stylebox."
	)
	assert_eq(
		opt_popup.get_theme_color(&"font_color"),
		orig_popup_col,
		"OptionButton.get_popup() must restore its original font_color."
	)
	assert_false(
		opt_popup.has_theme_stylebox_override(&"hover"),
		"OptionButton.get_popup() without prior hover override must have override removed."
	)
	assert_false(
		standalone_popup.has_theme_stylebox_override(&"panel"),
		"Standalone PopupMenu without prior panel override must have override removed."
	)
	assert_false(standalone_popup.has_theme_color_override(&"font_color"))

	assert_eq(
		h_slider.get_theme_stylebox(&"slider"),
		orig_slider_sb,
		"HSlider must restore its original slider stylebox."
	)
	assert_false(h_slider.has_theme_stylebox_override(&"grabber_area"))
	assert_false(v_slider.has_theme_stylebox_override(&"slider"))
	assert_false(v_slider.has_theme_stylebox_override(&"grabber_area"))

	assert_eq(
		panel_container.get_theme_stylebox(&"panel"),
		orig_panel_sb,
		"PanelContainer must restore its original panel stylebox."
	)
	assert_false(
		plain_panel.has_theme_stylebox_override(&"panel"),
		"Plain PanelContainer must have its panel override removed."
	)

	assert_eq(
		item_list.get_theme_color(&"font_color"),
		orig_list_col,
		"ItemList must restore its original font_color."
	)
	assert_false(item_list.has_theme_stylebox_override(&"panel"))
	assert_false(item_list.has_theme_stylebox_override(&"selected"))


## Verifies accessibility_panel and video_options_panel dropdowns and sliders receive High Contrast
## overrides and restore cleanly when disabled.
func test_settings_panels_high_contrast_dropdowns_and_sliders() -> void:
	var acc_panel: Control = ACCESSIBILITY_PANEL_SCENE.instantiate() as Control
	var vid_panel: Control = VIDEO_OPTIONS_PANEL_SCENE.instantiate() as Control
	add_child_autofree(acc_panel)
	add_child_autofree(vid_panel)

	GlobalSettings.config.set_value(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_HIGH_CONTRAST_UI, false
	)
	var hc_mgr: Node = HIGH_CONTRAST_SCRIPT.new() as Node
	add_child_autofree(hc_mgr)

	hc_mgr.call(&"_on_high_contrast_toggled", true)

	for panel: Control in [acc_panel, vid_panel]:
		var options: Array[Node] = panel.find_children("*", "OptionButton", true, false)
		var sliders: Array[Node] = panel.find_children("*", "HSlider", true, false)
		assert_gt(options.size(), 0, "%s should have OptionButton controls." % panel.name)
		assert_gt(sliders.size(), 0, "%s should have HSlider controls." % panel.name)
		for opt_node: Node in options:
			var popup: PopupMenu = (opt_node as OptionButton).get_popup()
			assert_true(
				popup.has_theme_stylebox_override(&"panel"),
				"%s OptionButton popup must have High Contrast panel override." % panel.name
			)
		for slider_node: Node in sliders:
			var slider: HSlider = slider_node as HSlider
			assert_true(
				slider.has_theme_stylebox_override(&"slider"),
				"%s HSlider must have High Contrast slider override." % panel.name
			)

	hc_mgr.call(&"_on_high_contrast_toggled", false)

	var saved_raw: Variant = hc_mgr.get(&"_saved_overrides")
	assert_true(saved_raw is Dictionary)
	assert_eq(
		(saved_raw as Dictionary).size(),
		0,
		"Disabling High Contrast must restore and prune all snapshot entries."
	)
