## Unit tests for crosshair quick-info health/ammo arcs, settings, and console toggle.
class_name TestCrosshairQuickInfo
extends GutTest

const UI_SCENE: PackedScene = preload("res://ui/ui.tscn")
const GAMEPLAY_PANEL_SCENE: PackedScene = preload("res://ui/GameplayPanel.tscn")
const CONSOLE_SCENE: PackedScene = preload("res://ui/in_game_console.tscn")

var _saved_crosshair_enabled: bool = true
var _saved_quick_info_enabled: bool = true
var _saved_infinite_ammo: bool = false
var _saved_reduce_motion: bool = false
var _saved_photosensitivity: bool = false


## Saves mutable settings and visual safety flags before each test.
func before_each() -> void:
	_saved_crosshair_enabled = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_GAMEPLAY,
		SettingsSchema.KEY_CROSSHAIR_ENABLED,
		SettingsSchema.DEFAULT_CROSSHAIR_ENABLED
	)
	_saved_quick_info_enabled = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_GAMEPLAY,
		SettingsSchema.KEY_CROSSHAIR_QUICK_INFO,
		SettingsSchema.DEFAULT_CROSSHAIR_QUICK_INFO
	)
	_saved_infinite_ammo = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_INFINITE_AMMO,
		SettingsSchema.DEFAULT_INFINITE_AMMO
	)
	_saved_reduce_motion = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_REDUCE_MOTION,
		SettingsSchema.DEFAULT_REDUCE_MOTION
	)
	_saved_photosensitivity = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_PHOTOSENSITIVITY,
		SettingsSchema.DEFAULT_PHOTOSENSITIVITY
	)

	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_CROSSHAIR_ENABLED, true
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_CROSSHAIR_QUICK_INFO, true
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_INFINITE_AMMO, false
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_REDUCE_MOTION, false
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_PHOTOSENSITIVITY, false
	)
	Events.infinite_ammo_toggled.emit(false)
	Events.reduce_motion_toggled.emit(false)
	Events.photosensitivity_mode_toggled.emit(false)


## Restores saved settings and visual safety flags after each test.
func after_each() -> void:
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY,
		SettingsSchema.KEY_CROSSHAIR_ENABLED,
		_saved_crosshair_enabled
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY,
		SettingsSchema.KEY_CROSSHAIR_QUICK_INFO,
		_saved_quick_info_enabled
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_INFINITE_AMMO, _saved_infinite_ammo
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_REDUCE_MOTION, _saved_reduce_motion
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_PHOTOSENSITIVITY,
		_saved_photosensitivity
	)
	Events.infinite_ammo_toggled.emit(_saved_infinite_ammo)
	Events.reduce_motion_toggled.emit(_saved_reduce_motion)
	Events.photosensitivity_mode_toggled.emit(_saved_photosensitivity)


## Verifies QuickInfoOverlay in ui.tscn ignores mouse, stays idle, and decouples from CenterDot.
func test_ui_scene_wiring_and_center_dot_independence() -> void:
	var ui_root: Node = UI_SCENE.instantiate()
	add_child_autofree(ui_root)

	var crosshair: CrosshairHUD = ui_root.get_node_or_null("CrosshairHUD") as CrosshairHUD
	assert_not_null(crosshair, "UI scene must contain CrosshairHUD.")

	var overlay: CrosshairQuickInfo = crosshair.quick_info_overlay
	assert_not_null(overlay, "CrosshairHUD must resolve QuickInfoOverlay child.")
	assert_eq(
		overlay.mouse_filter,
		Control.MOUSE_FILTER_IGNORE,
		"QuickInfoOverlay must ignore mouse input."
	)
	assert_false(overlay.is_processing(), "QuickInfoOverlay should disable _process() when idle.")
	assert_true(overlay.visible, "QuickInfoOverlay should be visible by default.")

	var initial_pos: Vector2 = overlay.position
	var initial_scale: Vector2 = overlay.scale

	# Clear shader material in headless mode so tweening shader uniforms does not warn.
	crosshair.center_dot.material = null

	# Aim-assist pull and focus scaling must only affect CenterDot, never QuickInfoOverlay.
	Events.aim_assist_target_acquired.emit(true, Vector2(900.0, 500.0))
	crosshair._process(0.1)
	assert_eq(
		overlay.position, initial_pos, "Aim-assist pull must not shift QuickInfoOverlay position."
	)
	assert_eq(
		overlay.scale,
		initial_scale,
		"Aim-assist lock scaling must not distort QuickInfoOverlay scale."
	)
	Events.aim_assist_target_acquired.emit(false, Vector2.ZERO)


## Verifies health damage, healing, max health increase, and low-health warning tint.
func test_health_updates_ratio_and_warning_color() -> void:
	var overlay: CrosshairQuickInfo = CrosshairQuickInfo.new()
	add_child_autofree(overlay)

	assert_almost_eq(overlay.get_health_ratio(), 1.0, 0.001)
	assert_eq(overlay.get_health_color(), CrosshairQuickInfo.COLOR_NEUTRAL)
	assert_false(overlay.is_low_health())

	# Take damage above low-health threshold -> neutral color, brighter active alpha.
	Events.player_health_changed.emit(150)
	assert_almost_eq(overlay.get_health_ratio(), 0.5, 0.001)
	assert_eq(overlay.get_health_color(), CrosshairQuickInfo.COLOR_NEUTRAL)
	assert_almost_eq(overlay.get_health_alpha(), CrosshairQuickInfo.ACTIVE_ALPHA, 0.001)
	assert_true(overlay.is_processing(), "Overlay should process while hold/fade timer is active.")

	# Drop to low-health threshold -> warning red immediately.
	Events.player_health_changed.emit(PlayerStatusHUD.LOW_HEALTH_THRESHOLD)
	assert_true(overlay.is_low_health())
	assert_eq(overlay.get_health_color(), PlayerStatusHUD.LOW_HEALTH_PULSE_COLOR)

	# Heal back above threshold -> neutral color restored.
	Events.player_health_changed.emit(240)
	assert_false(overlay.is_low_health())
	assert_almost_eq(overlay.get_health_ratio(), 0.8, 0.001)
	assert_eq(overlay.get_health_color(), CrosshairQuickInfo.COLOR_NEUTRAL)

	# Increase max health -> ratio reflects expanded max health immediately.
	Events.player_max_health_increased.emit(100)
	Events.player_health_changed.emit(340)
	assert_eq(overlay.max_health, 400)
	assert_almost_eq(overlay.get_health_ratio(), 0.85, 0.001)


## Verifies firing, reloading, warning colors, infinite ammo, and melee weapon hiding.
func test_ammo_updates_infinite_ammo_and_melee_hiding() -> void:
	var overlay: CrosshairQuickInfo = CrosshairQuickInfo.new()
	add_child_autofree(overlay)

	assert_false(
		overlay.is_ammo_arc_visible(),
		"Right ammo arc should stay hidden before an ammo-using weapon is equipped."
	)

	var snapshot: Array[Dictionary] = [
		{"occupied": true, "weapon_id": "shephard_wrench", "uses_ammo": false},
		{"occupied": true, "weapon_id": "revolver", "uses_ammo": true},
	]
	Events.weapon_slots_updated.emit(snapshot, 1, -1, false)
	Events.weapon_ammo_changed.emit(6, 24, 6)

	assert_true(overlay.is_ammo_arc_visible(), "Firearm should show right ammo arc.")
	assert_almost_eq(overlay.get_ammo_ratio(), 1.0, 0.001)
	assert_eq(overlay.get_ammo_color(), CrosshairQuickInfo.COLOR_NEUTRAL)

	# Fire down to low magazine (< 0.35 ratio) -> amber warning.
	Events.weapon_ammo_changed.emit(2, 24, 6)
	assert_almost_eq(overlay.get_ammo_ratio(), 2.0 / 6.0, 0.001)
	assert_true(overlay.is_low_or_empty_ammo())
	assert_eq(overlay.get_ammo_color(), WeaponSlotHUD.COLOR_AMMO_LOW)

	# Empty magazine -> red warning.
	Events.weapon_ammo_changed.emit(0, 24, 6)
	assert_almost_eq(overlay.get_ammo_ratio(), 0.0, 0.001)
	assert_eq(overlay.get_ammo_color(), WeaponSlotHUD.COLOR_AMMO_EMPTY)

	# Infinite ammo -> full neutral arc.
	Events.infinite_ammo_toggled.emit(true)
	assert_almost_eq(overlay.get_ammo_ratio(), 1.0, 0.001)
	assert_eq(overlay.get_ammo_color(), CrosshairQuickInfo.COLOR_NEUTRAL)
	assert_false(overlay.is_low_or_empty_ammo())
	Events.infinite_ammo_toggled.emit(false)

	# Switch to melee weapon -> right ammo arc hides cleanly.
	Events.active_weapon_changed.emit("shephard_wrench")
	assert_false(
		overlay.is_ammo_arc_visible(), "Switching to melee weapon must hide right ammo arc."
	)

	# Switch back to firearm and reload -> right arc restores with fresh magazine ratio.
	Events.active_weapon_changed.emit("revolver")
	Events.weapon_ammo_changed.emit(6, 18, 6)
	assert_true(overlay.is_ammo_arc_visible())
	assert_almost_eq(overlay.get_ammo_ratio(), 1.0, 0.001)
	assert_eq(overlay.get_ammo_color(), CrosshairQuickInfo.COLOR_NEUTRAL)


## Verifies idle dimming settles back to idle opacity and stops per-frame _process().
func test_idle_dimming_stops_processing_when_settled() -> void:
	var overlay: CrosshairQuickInfo = CrosshairQuickInfo.new()
	add_child_autofree(overlay)

	Events.player_health_changed.emit(250)
	assert_almost_eq(overlay.get_health_alpha(), CrosshairQuickInfo.ACTIVE_ALPHA, 0.001)
	assert_true(overlay.is_processing())

	# Advance past hold duration + fade duration.
	overlay._process(CrosshairQuickInfo.IDLE_HOLD_DURATION + 0.01)
	overlay._process(CrosshairQuickInfo.IDLE_FADE_DURATION + 0.1)

	assert_almost_eq(overlay.get_health_alpha(), CrosshairQuickInfo.IDLE_ALPHA, 0.001)
	assert_false(
		overlay.is_processing(),
		"QuickInfoOverlay must disable _process() once idle fade completes."
	)


## Verifies zoom, terminal mode, and crosshair toggle hide and restore quick-info arcs.
func test_zoom_terminal_and_crosshair_toggle_visibility() -> void:
	var ui_root: Node = UI_SCENE.instantiate()
	add_child_autofree(ui_root)

	var crosshair: CrosshairHUD = ui_root.get_node("CrosshairHUD") as CrosshairHUD
	var overlay: CrosshairQuickInfo = crosshair.quick_info_overlay
	assert_not_null(overlay)
	assert_true(overlay.visible)

	# Entering aim zoom hides arcs; exiting restores them.
	Events.player_zoomed.emit(true)
	assert_false(overlay.visible, "Aim zoom must hide quick-info arcs.")
	Events.player_zoomed.emit(false)
	assert_true(overlay.visible, "Exiting aim zoom must restore quick-info arcs.")

	# Entering terminal mode hides arcs; exiting restores them.
	Events.terminal_mode_toggled.emit(true)
	assert_false(overlay.visible, "Terminal mode must hide quick-info arcs.")
	Events.terminal_mode_toggled.emit(false)
	assert_true(overlay.visible, "Exiting terminal mode must restore quick-info arcs.")

	# Disabling crosshair hides arcs; re-enabling restores them.
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_CROSSHAIR_ENABLED, false
	)
	assert_false(crosshair.visible)
	assert_false(overlay.visible, "Disabling crosshair must hide quick-info arcs.")

	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_CROSSHAIR_ENABLED, true
	)
	assert_true(crosshair.visible)
	assert_true(overlay.visible, "Re-enabling crosshair must restore quick-info arcs.")


## Verifies VisualSafetyManager reduce-motion and photosensitivity keep steady warning tints.
func test_visual_safety_disables_warning_pulsing() -> void:
	var overlay: CrosshairQuickInfo = CrosshairQuickInfo.new()
	add_child_autofree(overlay)

	Events.player_health_changed.emit(PlayerStatusHUD.LOW_HEALTH_THRESHOLD)
	assert_true(overlay.is_low_health())
	assert_false(overlay.should_use_steady_warning())
	assert_true(overlay.is_warning_pulsing())

	# Reduce motion -> steady tint, no pulsing, idle _process() disabled.
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_REDUCE_MOTION, true
	)
	Events.reduce_motion_toggled.emit(true)
	assert_true(overlay.should_use_steady_warning())
	assert_false(overlay.is_warning_pulsing())
	assert_false(
		overlay.is_processing(),
		"Steady warning with reduce-motion active must not run per-frame pulse processing."
	)
	assert_eq(overlay.get_health_color(), PlayerStatusHUD.LOW_HEALTH_PULSE_COLOR)

	# Switch from reduce-motion to photosensitivity -> still steady tint, no pulsing.
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_REDUCE_MOTION, false
	)
	Events.reduce_motion_toggled.emit(false)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_PHOTOSENSITIVITY, true
	)
	Events.photosensitivity_mode_toggled.emit(true)
	assert_true(overlay.should_use_steady_warning())
	assert_false(overlay.is_warning_pulsing())
	assert_false(
		overlay.is_processing(),
		"Steady warning with photosensitivity active must not run per-frame pulse processing."
	)


## Verifies GameplayPanel checkbox and hud_quickinfo console command update HUD and persist.
func test_gameplay_panel_and_hud_quickinfo_console_command() -> void:
	assert_eq(SettingsSchema.KEY_CROSSHAIR_QUICK_INFO, "crosshair_quick_info")
	assert_true(SettingsSchema.DEFAULT_CROSSHAIR_QUICK_INFO)

	var ui_root: Node = UI_SCENE.instantiate()
	add_child_autofree(ui_root)
	var crosshair: CrosshairHUD = ui_root.get_node("CrosshairHUD") as CrosshairHUD
	var overlay: CrosshairQuickInfo = crosshair.quick_info_overlay
	assert_not_null(overlay)

	var panel: GameplayPanel = GAMEPLAY_PANEL_SCENE.instantiate() as GameplayPanel
	add_child_autofree(panel)
	assert_not_null(panel.crosshair_quick_info_toggle)
	assert_true(panel.crosshair_quick_info_toggle.button_pressed)

	# Toggle via GameplayPanel checkbox -> persists and hides HUD overlay.
	panel.crosshair_quick_info_toggle.button_pressed = false
	assert_false(
		GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_CROSSHAIR_QUICK_INFO, true
		)
	)
	assert_false(overlay.visible, "Unchecking GameplayPanel toggle must hide quick-info arcs.")

	# Toggle via hud_quickinfo console command -> persists, updates checkbox and HUD overlay.
	var console: CanvasLayer = CONSOLE_SCENE.instantiate() as CanvasLayer
	add_child_autofree(console)
	var settings_cmds: ConsoleSettingsCommands = (
		console.get("settings_commands") as ConsoleSettingsCommands
	)
	assert_not_null(settings_cmds, "InGameConsole must expose settings_commands.")

	settings_cmds._cmd_hud_quickinfo(PackedStringArray(["1"]))
	assert_true(
		GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_CROSSHAIR_QUICK_INFO, false
		)
	)
	assert_true(overlay.visible, "hud_quickinfo 1 must show quick-info arcs.")
	assert_true(
		panel.crosshair_quick_info_toggle.button_pressed,
		"hud_quickinfo 1 must sync GameplayPanel checkbox."
	)

	settings_cmds._cmd_hud_quickinfo(PackedStringArray(["0"]))
	assert_false(
		GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_CROSSHAIR_QUICK_INFO, true
		)
	)
	assert_false(overlay.visible, "hud_quickinfo 0 must hide quick-info arcs.")
	assert_false(
		panel.crosshair_quick_info_toggle.button_pressed,
		"hud_quickinfo 0 must sync GameplayPanel checkbox."
	)
