class_name TestAccessibilityPersistence
extends GutTest
## Unit tests verifying High Contrast boot styling, per-node override restoration,
## and post-boot ExtendedCamera3D Vision Assist synchronization.

## Script under test for HighContrastManager.
const HIGH_CONTRAST_SCRIPT: GDScript = preload("res://ui/HighContrastManager.gd")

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
