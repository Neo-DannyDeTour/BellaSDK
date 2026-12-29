## Unit tests verifying High Contrast styling for ProgressBar, TextureProgressBar,
## shared semantic palette API, and live HUD/overlay scripts.
class_name TestHighContrastHudsAndBars
extends GutTest

const UI_SCENE: PackedScene = preload("res://ui/ui.tscn")
const MACHINE_LOCK_UI_SCENE: PackedScene = preload("res://ui/machine_lock_ui.tscn")

## Saved high-contrast state restored after each test.
var _saved_hc_active: bool = false


## Captures live high-contrast state and resets to disabled before each test.
func before_each() -> void:
	if is_instance_valid(HighContrastManager):
		_saved_hc_active = HighContrastManager.is_active
	if is_instance_valid(Events):
		Events.high_contrast_toggled.emit(false)


## Restores global high-contrast state after each test.
func after_each() -> void:
	if is_instance_valid(Events):
		Events.high_contrast_toggled.emit(_saved_hc_active)


## Helper creating an [AmmoHUD] with current and reserve labels attached.
func _create_ammo_hud() -> AmmoHUD:
	var hud: AmmoHUD = AmmoHUD.new()
	var margin: MarginContainer = MarginContainer.new()
	margin.name = "MarginContainer"
	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.name = "HBoxContainer"

	var current_label: Label = Label.new()
	current_label.name = "CurrentAmmoLabel"
	var reserve_label: Label = Label.new()
	reserve_label.name = "ReserveAmmoLabel"

	hbox.add_child(current_label)
	hbox.add_child(reserve_label)
	margin.add_child(hbox)
	hud.add_child(margin)
	add_child_autofree(hud)
	return hud


## Verifies ProgressBar and TextureProgressBar high-contrast styling, opt-out, and clean restore.
func test_progress_bar_and_texture_progress_bar_styling_and_restore() -> void:
	var container: VBoxContainer = VBoxContainer.new()
	var custom_bar: ProgressBar = ProgressBar.new()
	var orig_bg: StyleBoxFlat = StyleBoxFlat.new()
	orig_bg.bg_color = Color(0.15, 0.15, 0.2, 1.0)
	var orig_fill: StyleBoxFlat = StyleBoxFlat.new()
	orig_fill.bg_color = Color(0.2, 0.7, 0.3, 1.0)
	custom_bar.add_theme_stylebox_override(&"background", orig_bg)
	custom_bar.add_theme_stylebox_override(&"fill", orig_fill)

	var plain_bar: ProgressBar = ProgressBar.new()

	var opted_out_bar: ProgressBar = ProgressBar.new()
	opted_out_bar.set_meta(HighContrastManager.HIGH_CONTRAST_OPT_OUT_META, true)

	var tex_bar: TextureProgressBar = TextureProgressBar.new()
	var orig_under: Color = Color(0.2, 0.2, 0.2, 0.9)
	var orig_progress: Color = Color(0.0, 0.0, 0.0, 0.78)
	var orig_over: Color = Color(0.9, 0.9, 0.9, 1.0)
	tex_bar.tint_under = orig_under
	tex_bar.tint_progress = orig_progress
	tex_bar.tint_over = orig_over

	container.add_child(custom_bar)
	container.add_child(plain_bar)
	container.add_child(opted_out_bar)
	container.add_child(tex_bar)
	add_child_autofree(container)

	# Enable twice to verify idempotent snapshot capture.
	Events.high_contrast_toggled.emit(true)
	Events.high_contrast_toggled.emit(true)

	var hc_bg: StyleBoxFlat = custom_bar.get_theme_stylebox(&"background") as StyleBoxFlat
	var hc_fill: StyleBoxFlat = custom_bar.get_theme_stylebox(&"fill") as StyleBoxFlat
	assert_not_null(hc_bg)
	assert_not_null(hc_fill)
	assert_eq(
		hc_bg.bg_color,
		HighContrastManager.HIGH_CONTRAST_BG_COLOR,
		"ProgressBar background must be opaque black in High Contrast mode."
	)
	assert_eq(
		hc_bg.border_color,
		HighContrastManager.HIGH_CONTRAST_TEXT_COLOR,
		"ProgressBar background must have a crisp white border."
	)
	assert_eq(
		hc_fill.bg_color,
		HighContrastManager.HIGH_CONTRAST_TEXT_COLOR,
		"ProgressBar fill must be bright white in High Contrast mode."
	)
	assert_true(plain_bar.has_theme_stylebox_override(&"background"))
	assert_true(plain_bar.has_theme_stylebox_override(&"fill"))
	assert_false(
		opted_out_bar.has_theme_stylebox_override(&"background"),
		"Opted-out ProgressBar must stay untouched."
	)

	assert_eq(tex_bar.tint_under, HighContrastManager.HIGH_CONTRAST_PROGRESS_UNDER_TINT)
	assert_eq(tex_bar.tint_progress, HighContrastManager.HIGH_CONTRAST_PROGRESS_FILL_TINT)
	assert_eq(tex_bar.tint_over, HighContrastManager.HIGH_CONTRAST_PROGRESS_OVER_TINT)

	# Disable and confirm exact restoration.
	Events.high_contrast_toggled.emit(false)

	assert_eq(
		custom_bar.get_theme_stylebox(&"background"),
		orig_bg,
		"Custom ProgressBar must restore its original background StyleBox."
	)
	assert_eq(
		custom_bar.get_theme_stylebox(&"fill"),
		orig_fill,
		"Custom ProgressBar must restore its original fill StyleBox."
	)
	assert_false(plain_bar.has_theme_stylebox_override(&"background"))
	assert_false(plain_bar.has_theme_stylebox_override(&"fill"))
	assert_eq(tex_bar.tint_under, orig_under, "TextureProgressBar must restore tint_under.")
	assert_eq(
		tex_bar.tint_progress, orig_progress, "TextureProgressBar must restore tint_progress."
	)
	assert_eq(tex_bar.tint_over, orig_over, "TextureProgressBar must restore tint_over.")


## Verifies all six PlayerStatusHUD TextureProgressBar debuff meters style and restore cleanly.
func test_player_status_hud_six_debuff_meters_high_contrast() -> void:
	var ui_root: Node = UI_SCENE.instantiate()
	add_child_autofree(ui_root)
	var status_hud: PlayerStatusHUD = ui_root.get_node("PlayerStatusHUD") as PlayerStatusHUD
	assert_not_null(status_hud)

	var bars: Array[TextureProgressBar] = [
		status_hud.sprint_bar,
		status_hud.move_bar,
		status_hud.ice_bar,
		status_hud.swim_bar,
		status_hud.steam_bar,
		status_hud.fire_bar,
	]
	var orig_tints: Array[Dictionary] = []
	for bar: TextureProgressBar in bars:
		assert_not_null(bar)
		(
			orig_tints
			. append(
				{
					"under": bar.tint_under,
					"progress": bar.tint_progress,
					"over": bar.tint_over,
				}
			)
		)

	Events.high_contrast_toggled.emit(true)
	for bar: TextureProgressBar in bars:
		assert_eq(bar.tint_under, HighContrastManager.HIGH_CONTRAST_PROGRESS_UNDER_TINT)
		assert_eq(bar.tint_progress, HighContrastManager.HIGH_CONTRAST_PROGRESS_FILL_TINT)
		assert_eq(bar.tint_over, HighContrastManager.HIGH_CONTRAST_PROGRESS_OVER_TINT)

	Events.high_contrast_toggled.emit(false)
	for i: int in range(bars.size()):
		var bar: TextureProgressBar = bars[i]
		assert_eq(bar.tint_under, orig_tints[i]["under"])
		assert_eq(bar.tint_progress, orig_tints[i]["progress"])
		assert_eq(bar.tint_over, orig_tints[i]["over"])


## Verifies AmmoHUD live updates and toggle refresh preserve high-contrast colors cleanly.
func test_ammo_hud_high_contrast_live_updates_and_toggle_restore() -> void:
	var hud: AmmoHUD = _create_ammo_hud()

	Events.weapon_ammo_changed.emit(6, 18, 6)
	assert_eq(hud.current_label.get_theme_color(&"font_color"), WeaponSlotHUD.COLOR_AMMO_READY)
	assert_false(hud.reserve_label.has_theme_color_override(&"font_color"))

	# Toggle High Contrast on while HUD is already populated.
	Events.high_contrast_toggled.emit(true)
	assert_eq(
		hud.current_label.get_theme_color(&"font_color"),
		HighContrastManager.HIGH_CONTRAST_SUCCESS_COLOR,
		"Ready current ammo must refresh immediately to high-contrast success color."
	)
	assert_eq(
		hud.reserve_label.get_theme_color(&"font_color"),
		HighContrastManager.HIGH_CONTRAST_TEXT_COLOR,
		"Positive reserve ammo must stay white while High Contrast is active."
	)

	# Fire down to low ammo while High Contrast is active.
	Events.weapon_ammo_changed.emit(1, 12, 6)
	assert_eq(
		hud.current_label.get_theme_color(&"font_color"),
		HighContrastManager.HIGH_CONTRAST_WARNING_COLOR,
		"Low ammo must use high-contrast warning color."
	)
	assert_eq(
		hud.reserve_label.get_theme_color(&"font_color"),
		HighContrastManager.HIGH_CONTRAST_TEXT_COLOR,
		"Positive reserve ammo must not strip white text override during live updates."
	)

	# Deplete magazine and reserve, then toggle infinite ammo on.
	Events.weapon_ammo_changed.emit(0, 0, 6)
	assert_eq(
		hud.current_label.get_theme_color(&"font_color"),
		HighContrastManager.HIGH_CONTRAST_ALERT_COLOR
	)
	assert_eq(
		hud.reserve_label.get_theme_color(&"font_color"),
		HighContrastManager.HIGH_CONTRAST_ALERT_COLOR
	)

	Events.infinite_ammo_toggled.emit(true)
	assert_eq(
		hud.reserve_label.get_theme_color(&"font_color"),
		HighContrastManager.HIGH_CONTRAST_TEXT_COLOR,
		"Infinite ammo toggle must keep reserve_label white in High Contrast mode."
	)

	# Toggle High Contrast off -> restore normal non-HC colors for current live state.
	Events.high_contrast_toggled.emit(false)
	assert_eq(
		hud.current_label.get_theme_color(&"font_color"),
		WeaponSlotHUD.COLOR_AMMO_EMPTY,
		"Toggling High Contrast off must restore live empty ammo color."
	)
	assert_false(
		hud.reserve_label.has_theme_color_override(&"font_color"),
		"Infinite ammo reserve must restore untinted state when High Contrast turns off."
	)
	Events.infinite_ammo_toggled.emit(false)


## Verifies WeaponSlotHUD keeps full tile opacity, distinct HC borders/labels, and styled AmmoBar.
func test_weapon_slot_hud_high_contrast_tiles_and_restore() -> void:
	var slot_hud: WeaponSlotHUD = WeaponSlotHUD.new()
	add_child_autofree(slot_hud)

	var snapshot: Array[Dictionary] = [
		{
			"index": 0,
			"slot_number": 1,
			"occupied": true,
			"weapon_id": "signal_rocket",
			"current_ammo": 6,
			"reserve_ammo": 12,
			"capacity": 6,
			"uses_ammo": true,
		},
		{
			"index": 1,
			"slot_number": 2,
			"occupied": true,
			"weapon_id": "test_shotgun",
			"current_ammo": 2,
			"reserve_ammo": 8,
			"capacity": 8,
			"uses_ammo": true,
		},
		{
			"index": 2,
			"slot_number": 3,
			"occupied": true,
			"weapon_id": "test_melee",
			"current_ammo": 0,
			"reserve_ammo": 0,
			"capacity": 0,
			"uses_ammo": false,
		},
	]
	slot_hud.apply_snapshot(snapshot, 0, 1, false)

	var active_tile: PanelContainer = slot_hud.get_slot_tile(0)
	var pending_tile: PanelContainer = slot_hud.get_slot_tile(1)
	var occupied_tile: PanelContainer = slot_hud.get_slot_tile(2)
	var empty_tile: PanelContainer = slot_hud.get_slot_tile(3)

	assert_almost_eq(occupied_tile.modulate.a, 0.90, 0.01)
	assert_almost_eq(empty_tile.modulate.a, 0.42, 0.01)

	Events.high_contrast_toggled.emit(true)

	for idx: int in range(WeaponSlotHUD.SLOT_COUNT):
		var tile: PanelContainer = slot_hud.get_slot_tile(idx)
		assert_almost_eq(
			tile.modulate.a,
			1.0,
			0.001,
			"Slot tile %d must remain at full opacity in High Contrast mode." % (idx + 1)
		)

	var active_sb: StyleBoxFlat = active_tile.get_theme_stylebox(&"panel") as StyleBoxFlat
	var pending_sb: StyleBoxFlat = pending_tile.get_theme_stylebox(&"panel") as StyleBoxFlat
	var occupied_sb: StyleBoxFlat = occupied_tile.get_theme_stylebox(&"panel") as StyleBoxFlat
	var empty_sb: StyleBoxFlat = empty_tile.get_theme_stylebox(&"panel") as StyleBoxFlat

	assert_eq(active_sb.bg_color, HighContrastManager.HIGH_CONTRAST_BG_COLOR)
	assert_eq(active_sb.border_color, HighContrastManager.HIGH_CONTRAST_ACCENT_COLOR)
	assert_eq(pending_sb.border_color, HighContrastManager.HIGH_CONTRAST_INFO_COLOR)
	assert_eq(occupied_sb.border_color, HighContrastManager.HIGH_CONTRAST_TEXT_COLOR)
	assert_eq(empty_sb.border_color, HighContrastManager.HIGH_CONTRAST_MUTED_COLOR)

	var active_status: Label = active_tile.get_node("TileVBox/HeaderRow/StatusLabel") as Label
	var pending_status: Label = pending_tile.get_node("TileVBox/HeaderRow/StatusLabel") as Label
	assert_eq(
		active_status.get_theme_color(&"font_color"), HighContrastManager.HIGH_CONTRAST_ACCENT_COLOR
	)
	assert_eq(
		pending_status.get_theme_color(&"font_color"), HighContrastManager.HIGH_CONTRAST_INFO_COLOR
	)

	var ammo_bar: ProgressBar = active_tile.get_node("TileVBox/AmmoBar") as ProgressBar
	var bar_bg: StyleBoxFlat = ammo_bar.get_theme_stylebox(&"background") as StyleBoxFlat
	var bar_fill: StyleBoxFlat = ammo_bar.get_theme_stylebox(&"fill") as StyleBoxFlat
	assert_eq(bar_bg.bg_color, HighContrastManager.HIGH_CONTRAST_BG_COLOR)
	assert_eq(bar_fill.bg_color, HighContrastManager.HIGH_CONTRAST_TEXT_COLOR)

	# Toggle off -> restore original dimmed alpha and non-HC styleboxes.
	Events.high_contrast_toggled.emit(false)
	assert_almost_eq(occupied_tile.modulate.a, 0.90, 0.01)
	assert_almost_eq(empty_tile.modulate.a, 0.42, 0.01)
	assert_eq(
		(active_tile.get_theme_stylebox(&"panel") as StyleBoxFlat).border_color,
		WeaponSlotHUD.COLOR_BORDER_ACTIVE
	)
	assert_eq(
		(ammo_bar.get_theme_stylebox(&"fill") as StyleBoxFlat).bg_color,
		WeaponSlotHUD.COLOR_AMMO_READY
	)


## Verifies MachineLockUI wrong-code feedback uses HC alert color and preserves white on clear.
func test_machine_lock_ui_high_contrast_feedback_and_clear() -> void:
	var lock_ui: MachineLockUI = MACHINE_LOCK_UI_SCENE.instantiate() as MachineLockUI
	add_child_autofree(lock_ui)
	lock_ui.setup(false)

	Events.high_contrast_toggled.emit(true)
	lock_ui.show_incorrect_feedback()
	assert_eq(
		lock_ui.status_label.get_theme_color(&"font_color"),
		HighContrastManager.HIGH_CONTRAST_ALERT_COLOR,
		"Wrong-code feedback must use high-contrast alert color when High Contrast is active."
	)

	# Clearing feedback while High Contrast is active must keep white text instead of stripping it.
	lock_ui._clear_feedback()
	assert_true(
		lock_ui.status_label.has_theme_color_override(&"font_color"),
		"Clearing feedback in High Contrast mode must preserve font_color override."
	)
	assert_eq(
		lock_ui.status_label.get_theme_color(&"font_color"),
		HighContrastManager.HIGH_CONTRAST_TEXT_COLOR,
		"Cleared status_label must keep white text in High Contrast mode."
	)

	# Showing feedback then toggling High Contrast off must refresh to standard red.
	lock_ui.show_incorrect_feedback()
	Events.high_contrast_toggled.emit(false)
	assert_eq(
		lock_ui.status_label.get_theme_color(&"font_color"),
		MachineLockUI.WRONG_CODE_COLOR,
		"Toggling High Contrast off while feedback is visible must restore standard WRONG_CODE_COLOR."
	)


## Verifies MenuStatusBanner and UniversalSettingHighlighter query HighContrastManager palette API.
func test_menu_status_banner_and_setting_highlighter_high_contrast() -> void:
	var banner: MenuStatusBanner = MenuStatusBanner.new()
	add_child_autofree(banner)
	banner.show_error("Unable to launch chapter: scene path is not configured.")

	Events.high_contrast_toggled.emit(true)
	var hc_panel: StyleBoxFlat = banner.get_theme_stylebox(&"panel") as StyleBoxFlat
	var banner_lbl: Label = banner.get_node("BannerMargin/BannerLabel") as Label
	assert_eq(hc_panel.bg_color, HighContrastManager.HIGH_CONTRAST_BG_COLOR)
	assert_eq(hc_panel.border_color, HighContrastManager.HIGH_CONTRAST_ALERT_COLOR)
	assert_eq(
		banner_lbl.get_theme_color(&"font_color"), HighContrastManager.HIGH_CONTRAST_ALERT_COLOR
	)

	var highlighter: UniversalSettingHighlighter = UniversalSettingHighlighter.new()
	var mat: ShaderMaterial = ShaderMaterial.new()
	var shader: Shader = Shader.new()
	shader.code = """
shader_type canvas_item;
uniform vec2 rect_size = vec2(1.0);
uniform vec2 mouse_pos = vec2(0.5);
uniform float hover_intensity = 0.0;
void fragment() { COLOR = vec4(1.0); }
"""
	mat.shader = shader
	highlighter.material = mat
	add_child_autofree(highlighter)

	var row_lbl: Label = Label.new()
	row_lbl.text = "Volume"
	add_child_autofree(row_lbl)
	var row: Array[Control] = [row_lbl]

	highlighter._elevate_row_controls(row)
	assert_eq(
		row_lbl.get_theme_color(&"font_color"),
		HighContrastManager.HIGH_CONTRAST_ACCENT_COLOR,
		"Hovered setting row label must use high-contrast accent color."
	)
	highlighter._restore_row_controls(row)
	assert_eq(
		row_lbl.get_theme_color(&"font_color"),
		HighContrastManager.HIGH_CONTRAST_TEXT_COLOR,
		"Restored setting row label must stay white in High Contrast mode."
	)

	Events.high_contrast_toggled.emit(false)
	highlighter._elevate_row_controls(row)
	assert_eq(row_lbl.get_theme_color(&"font_color"), UniversalSettingHighlighter.HOVER_LABEL_COLOR)
	highlighter._restore_row_controls(row)
	assert_eq(row_lbl.get_theme_color(&"font_color"), UniversalSettingHighlighter.IDLE_LABEL_COLOR)
