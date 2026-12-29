## Unit tests for directional damage events, camera-relative angle math, and pooled radial arcs.
class_name TestDamageIndicatorHud
extends GutTest

const UI_SCENE: PackedScene = preload("res://ui/ui.tscn")


## Verifies HealthComponent preserves 1-arg player_damaged and emits directional hits when finite.
func test_health_component_directional_and_non_directional_signals() -> void:
	var prev_godmode: bool = Events.is_godmode
	Events.is_godmode = false

	var actor: Node3D = Node3D.new()
	add_child_autofree(actor)
	var hc: HealthComponent = HealthComponent.new()
	hc.is_player_health = true
	hc.max_health = 100
	hc.current_health = 100
	actor.add_child(hc)

	watch_signals(Events)

	# Default sentinel (non-directional, e.g. drowning/fall/console) -> only player_damaged.
	hc.take_damage(10)
	assert_signal_emitted_with_parameters(Events, "player_damaged", [10])
	assert_signal_not_emitted(
		Events,
		"player_damaged_directional",
		"Default non-directional hit must not emit player_damaged_directional.",
	)

	# Explicit NaN vector -> also non-directional.
	hc.take_damage(5, Vector3(NAN, 0.0, 0.0))
	assert_signal_not_emitted(
		Events,
		"player_damaged_directional",
		"Non-finite NaN origin must not emit player_damaged_directional.",
	)

	# World origin Vector3.ZERO is finite and must emit both signals.
	hc.take_damage(12, Vector3.ZERO)
	assert_signal_emitted_with_parameters(Events, "player_damaged", [12])
	assert_signal_emitted_with_parameters(Events, "player_damaged_directional", [12, Vector3.ZERO])

	# Arbitrary 3D attacker coordinates emit directional signal with exact origin.
	var attacker_pos: Vector3 = Vector3(14.5, 2.0, -8.25)
	hc.take_damage(20, attacker_pos)
	assert_signal_emitted_with_parameters(Events, "player_damaged_directional", [20, attacker_pos])

	Events.is_godmode = prev_godmode


## Verifies non-player HealthComponent does not emit global player damage signals.
func test_non_player_health_component_emits_no_player_signals() -> void:
	var actor: Node3D = Node3D.new()
	add_child_autofree(actor)
	var hc: HealthComponent = HealthComponent.new()
	hc.is_player_health = false
	hc.max_health = 100
	hc.current_health = 100
	actor.add_child(hc)

	watch_signals(Events)
	hc.take_damage(15, Vector3(3.0, 0.0, -5.0))
	assert_signal_not_emitted(Events, "player_damaged")
	assert_signal_not_emitted(Events, "player_damaged_directional")


## Verifies camera-relative horizontal projection for front, back, left, right, and rotated views.
func test_camera_relative_angle_math() -> void:
	var cam_xform: Transform3D = Transform3D.IDENTITY

	# Identity camera faces -Z, right is +X.
	var front_angle: float = DamageIndicatorHUD.compute_camera_relative_angle(
		cam_xform, Vector3(0.0, 0.0, -10.0)
	)
	assert_almost_eq(front_angle, -PI * 0.5, 0.001, "Front hit should point to top (-PI/2).")

	var back_angle: float = DamageIndicatorHUD.compute_camera_relative_angle(
		cam_xform, Vector3(0.0, 0.0, 10.0)
	)
	assert_almost_eq(back_angle, PI * 0.5, 0.001, "Back hit should point to bottom (+PI/2).")

	var right_angle: float = DamageIndicatorHUD.compute_camera_relative_angle(
		cam_xform, Vector3(10.0, 0.0, 0.0)
	)
	assert_almost_eq(right_angle, 0.0, 0.001, "Right hit should point right (0).")

	var left_angle: float = DamageIndicatorHUD.compute_camera_relative_angle(
		cam_xform, Vector3(-10.0, 0.0, 0.0)
	)
	assert_almost_eq(absf(left_angle), PI, 0.001, "Left hit should point left (+/-PI).")

	# Rotate camera 90 degrees left (CCW around +Y): world -Z is now to camera's right.
	var turned_left: Transform3D = Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3.ZERO)
	var turned_angle: float = DamageIndicatorHUD.compute_camera_relative_angle(
		turned_left, Vector3(0.0, 0.0, -10.0)
	)
	assert_almost_eq(
		turned_angle, 0.0, 0.001, "Turning left should shift a front attacker to the right (0)."
	)

	# Attacker directly above camera returns deterministic front angle without NaN.
	var overhead_angle: float = DamageIndicatorHUD.compute_camera_relative_angle(
		cam_xform, Vector3(0.0, 12.0, 0.0)
	)
	assert_almost_eq(overhead_angle, -PI * 0.5, 0.001)


## Verifies arc pool stays idle when empty, recycles slots on bursts, and allocates zero nodes.
func test_damage_indicator_pool_lifecycle_and_zero_node_allocations() -> void:
	var hud: DamageIndicatorHUD = DamageIndicatorHUD.new()
	add_child_autofree(hud)

	assert_eq(
		hud.mouse_filter,
		Control.MOUSE_FILTER_IGNORE,
		"DamageIndicatorHUD must ignore mouse input.",
	)
	assert_false(hud.is_processing(), "DamageIndicatorHUD should stay idle with no active arcs.")
	assert_eq(hud.get_active_arc_count(), 0)

	# Non-directional damage must not spawn any arcs.
	Events.player_damaged.emit(20)
	assert_eq(hud.get_active_arc_count(), 0, "Non-directional damage must spawn zero arcs.")
	assert_false(hud.is_processing(), "HUD should remain idle after non-directional damage.")

	# Rapid burst exceeding pool size reuses slots and creates zero child nodes.
	var initial_children: int = hud.get_child_count()
	for i: int in range(DamageIndicatorHUD.POOL_SIZE + 4):
		Events.player_damaged_directional.emit(15, Vector3(float(i), 0.0, -5.0))
		hud._process(0.02)

	assert_eq(
		hud.get_active_arc_count(),
		DamageIndicatorHUD.POOL_SIZE,
		"Active arc count must stay bounded by POOL_SIZE.",
	)
	assert_eq(
		hud.get_child_count(),
		initial_children,
		"Directional hits must not allocate new scene nodes.",
	)
	assert_true(hud.is_processing(), "HUD must process while arcs are active.")

	# Advancing past maximum duration clears all arcs and disables _process.
	hud._process(DamageIndicatorHUD.MAX_DURATION + 0.1)
	assert_eq(hud.get_active_arc_count(), 0, "Expired arcs should deactivate.")
	assert_false(hud.is_processing(), "HUD must return to idle once all arcs fade out.")


## Verifies UIController toggles DamageIndicatorHUD visibility and disconnects signal on tree exit.
func test_ui_controller_toggles_damage_indicator_and_disconnects_on_free() -> void:
	var ui: UIController = UI_SCENE.instantiate() as UIController
	assert_not_null(ui, "ui.tscn should instantiate as UIController.")
	add_child(ui)

	assert_not_null(
		ui.damage_indicator_hud,
		"UIController should expose DamageIndicatorHUD child node.",
	)
	var dmg_hud: DamageIndicatorHUD = ui.damage_indicator_hud
	assert_eq(dmg_hud.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_true(
		Events.player_damaged_directional.is_connected(dmg_hud._on_player_damaged_directional),
		"DamageIndicatorHUD should connect player_damaged_directional in _ready().",
	)

	assert_true(dmg_hud.is_visible_in_tree())
	ui._toggle_ui_elements()
	assert_false(
		dmg_hud.is_visible_in_tree(),
		"Hiding HUD via UIController._toggle_ui_elements() must hide DamageIndicatorHUD.",
	)
	ui._toggle_ui_elements()
	assert_true(
		dmg_hud.is_visible_in_tree(),
		"Showing HUD via UIController._toggle_ui_elements() must restore DamageIndicatorHUD.",
	)

	var handler: Callable = dmg_hud._on_player_damaged_directional
	remove_child(ui)
	ui.free()
	assert_false(
		Events.player_damaged_directional.is_connected(handler),
		"Freeing UI must disconnect player_damaged_directional cleanly in _exit_tree().",
	)
