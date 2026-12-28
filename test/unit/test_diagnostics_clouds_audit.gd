@tool
## Unit tests for [RenderDiagnosticsPanel] clouds audit and summary banners.
class_name TestDiagnosticsCloudsAudit
extends GutTest


## Lightweight mock overriding RD compute lifecycle methods for headless unit testing.
class MockSunshineClouds:
	extends SunshineCloudsGD

	func initialize_compute() -> void:
		pass

	func clear_compute() -> void:
		pass

	func refresh_compute() -> void:
		pass


## Verifies summary banner formatting across 0, 1, and 2 active compute passes.
func test_format_clouds_summary_banner() -> void:
	print("TestDiagnosticsCloudsAudit: test_format_clouds_summary_banner() called.")
	var panel: RenderDiagnosticsPanel = RenderDiagnosticsPanel.new()
	autofree(panel)

	var empty_records: Array[Dictionary] = []
	var banner_off: String = panel._format_clouds_summary_banner(empty_records)
	assert_true(banner_off.contains("Off (0 active)"), "Empty records should show Off.")

	var single_active: Array[Dictionary] = [{"is_active": true}]
	var banner_one: String = panel._format_clouds_summary_banner(single_active)
	assert_true(banner_one.contains("1 Active Compute"), "Single record should show 1 Active.")

	var two_active: Array[Dictionary] = [{"is_active": true}, {"is_active": true}]
	var banner_two: String = panel._format_clouds_summary_banner(two_active)
	assert_true(
		banner_two.contains("CRITICAL: 2 ACTIVE COMPUTE PASSES"), "Two should trigger CRITICAL."
	)


## Verifies that _audit_clouds_instances detects multiple active SunshineCloudsGD passes.
func test_audit_detects_multiple_clouds_in_compositors() -> void:
	print("TestDiagnosticsCloudsAudit: test_audit_detects_multiple_clouds_in_compositors() called.")
	var ui_scene: Node = preload("res://ui/ui.tscn").instantiate()
	add_child_autofree(ui_scene)

	var panel: RenderDiagnosticsPanel = (
		ui_scene.find_child("DiagnosticsPanel", true, false) as RenderDiagnosticsPanel
	)
	assert_not_null(panel, "DiagnosticsPanel must be present in ui.tscn.")

	var world_env: WorldEnvironment = WorldEnvironment.new()
	var comp: Compositor = Compositor.new()
	var cloud1: MockSunshineClouds = MockSunshineClouds.new()
	var cloud2: MockSunshineClouds = MockSunshineClouds.new()
	cloud1.enabled = true
	cloud2.enabled = true

	var effects: Array[CompositorEffect] = [cloud1, cloud2]
	comp.compositor_effects = effects
	world_env.compositor = comp
	add_child_autofree(world_env)

	var audited: Array[Dictionary] = panel._audit_clouds_instances()
	var active_count: int = 0
	for rec: Dictionary in audited:
		var is_act: Variant = rec.get("is_active", false)
		if is_act is bool and is_act:
			active_count += 1

	assert_eq(
		active_count, 2, "Diagnostics audit must detect exactly 2 active cloud compute passes."
	)


## Verifies that _audit_spike_root_causes flags clouds, fence stall, and geometry overload.
func test_spike_root_causes_detection() -> void:
	print("TestDiagnosticsCloudsAudit: test_spike_root_causes_detection() called.")
	var panel: RenderDiagnosticsPanel = RenderDiagnosticsPanel.new()
	autofree(panel)

	var nominal: String = panel._audit_spike_root_causes(5.0, 5.0, 1.0, 5000, 100, [])
	assert_true(nominal.contains("nominal"), "Low metrics should be reported as nominal.")

	var clouds_active: Array[Dictionary] = [{"is_active": true}]
	var spiked: String = panel._audit_spike_root_causes(
		127.0, 120.0, 2.0, 850000, 273, clouds_active
	)
	assert_true(
		spiked.contains("CLOUDS COMPUTE OVERLOAD"),
		"High GPU with clouds should flag CLOUDS COMPUTE OVERLOAD."
	)
	assert_true(
		spiked.contains("VULKAN FENCE STALL"),
		"High GPU and CPU together should flag VULKAN FENCE STALL."
	)
	assert_true(
		spiked.contains("GEOMETRY OVERLOAD"), "Primitives > 200k should flag GEOMETRY OVERLOAD."
	)


## Verifies 60 FPS false-positive suppression for geometry and VSync CPU jitter, plus cloud details.
func test_60fps_false_positive_suppression_and_cloud_details() -> void:
	print("TestDiagnosticsCloudsAudit: test_60fps_false_positive_suppression_and_cloud_details()")
	var panel: RenderDiagnosticsPanel = RenderDiagnosticsPanel.new()
	autofree(panel)

	var clouds_rec: Array[Dictionary] = [
		{
			"name": "WorldEnv [WorldEnvironment]",
			"owner_scene": "main.tscn",
			"is_active": true,
			"res_div": 2,
			"max_step_count": 300.0,
			"lighting_steps": 32.0,
			"shadow_steps": 6,
			"dir_lights": 1,
			"point_lights": 0,
			"effectors": 0,
		}
	]
	var report_60fps: String = panel._audit_spike_root_causes(
		6.84, 17.18, 1.23, 710708, 374, clouds_rec
	)
	assert_false(
		report_60fps.contains("[GEOMETRY OVERLOAD]"),
		"710k primitives at 6.84 ms GPU must not trigger red GEOMETRY OVERLOAD."
	)
	assert_false(
		report_60fps.contains("[CPU SCRIPT HOGS]"),
		"17.18 ms VSync jitter must not trigger red CPU SCRIPT HOGS."
	)
	assert_true(report_60fps.contains("nominal"), "60 FPS metrics must report nominal status.")

	var banner: String = panel._format_clouds_summary_banner(clouds_rec)
	assert_true(
		banner.contains("300 March x 32 Light steps"),
		"Clouds banner must detail primary raymarch and lighting step counts."
	)
	assert_true(
		banner.contains("6 GroundShadow steps"), "Clouds banner must detail ground shadow steps."
	)


## Verifies SDFGI and volumetric fog banner states, dormant suffixes, and dormant detail omission.
func test_format_sdfgi_and_volumetric_fog_summary_banners() -> void:
	print("TestDiagnosticsCloudsAudit: test_format_sdfgi_and_volumetric_fog_summary_banners()")
	var panel: RenderDiagnosticsPanel = RenderDiagnosticsPanel.new()
	autofree(panel)

	var empty_records: Array[Dictionary] = []
	assert_eq(
		panel._format_feature_summary_banner("SDFGI", "CASCADES", empty_records),
		"[color=gray]SDFGI STATUS: Off (0 active)[/color]\n",
		"Empty SDFGI records must format Off banner."
	)
	assert_eq(
		panel._format_feature_summary_banner("V-FOG", "FROXELS", empty_records),
		"[color=gray]V-FOG STATUS: Off (0 active)[/color]\n",
		"Empty V-FOG records must format Off banner."
	)

	var dormant_only: Array[Dictionary] = [{"is_active": false}, {"is_active": false}]
	assert_eq(
		panel._format_feature_summary_banner("SDFGI", "CASCADES", dormant_only),
		"[color=yellow]SDFGI STATUS: 0 Active (2 dormant in tree)[/color]\n",
		"Dormant-only SDFGI records must format yellow dormant count."
	)
	assert_eq(
		panel._format_feature_summary_banner("V-FOG", "FROXELS", dormant_only),
		"[color=yellow]V-FOG STATUS: 0 Active (2 dormant in tree)[/color]\n",
		"Dormant-only V-FOG records must format yellow dormant count."
	)

	var one_active_no_dormant: Array[Dictionary] = [{"is_active": true}]
	assert_eq(
		panel._format_feature_summary_banner("SDFGI", "CASCADES", one_active_no_dormant),
		"[color=green][b]SDFGI STATUS: 1 Active Compute[/b][/color]\n",
		"Single active SDFGI record without dormant must omit dormant suffix."
	)
	assert_eq(
		panel._format_feature_summary_banner("V-FOG", "FROXELS", one_active_no_dormant),
		"[color=green][b]V-FOG STATUS: 1 Active Compute[/b][/color]\n",
		"Single active V-FOG record without dormant must omit dormant suffix."
	)

	var one_active_with_dormant: Array[Dictionary] = [{"is_active": true}, {"is_active": false}]
	assert_eq(
		panel._format_feature_summary_banner("SDFGI", "CASCADES", one_active_with_dormant),
		"[color=green][b]SDFGI STATUS: 1 Active Compute (1 dormant)[/b][/color]\n",
		"Single active SDFGI record with dormant must include dormant suffix."
	)
	assert_eq(
		panel._format_feature_summary_banner("V-FOG", "FROXELS", one_active_with_dormant),
		"[color=green][b]V-FOG STATUS: 1 Active Compute (1 dormant)[/b][/color]\n",
		"Single active V-FOG record with dormant must include dormant suffix."
	)

	var critical_records: Array[Dictionary] = [
		{"is_active": true},
		{"is_active": true},
		{"is_active": false},
	]
	assert_eq(
		panel._format_feature_summary_banner("SDFGI", "CASCADES", critical_records),
		(
			"[color=red][b]SDFGI STATUS: [CRITICAL: 2 ACTIVE COMPUTE CASCADES] "
			+ "(1 dormant)[/b][/color]\n"
		),
		"Multiple active SDFGI records must format CRITICAL cascades banner."
	)
	assert_eq(
		panel._format_feature_summary_banner("V-FOG", "FROXELS", critical_records),
		(
			"[color=red][b]V-FOG STATUS: [CRITICAL: 2 ACTIVE COMPUTE FROXELS] "
			+ "(1 dormant)[/b][/color]\n"
		),
		"Multiple active V-FOG records must format CRITICAL froxels banner."
	)

	var dormant_cloud: Array[Dictionary] = [{"is_active": false, "max_step_count": 300.0}]
	assert_eq(
		panel._format_clouds_summary_banner(dormant_cloud),
		"[color=yellow]CLOUDS STATUS: 0 Active (1 dormant in tree)[/color]\n",
		"Dormant cloud records must omit workload detail lines."
	)


## Verifies viewport activity evaluation for SubViewport and Window disable flags.
func test_evaluate_viewport_activity_flags() -> void:
	print("TestDiagnosticsCloudsAudit: test_evaluate_viewport_activity_flags()")
	var panel: RenderDiagnosticsPanel = RenderDiagnosticsPanel.new()
	autofree(panel)

	var sub_vp: SubViewport = SubViewport.new()
	autofree(sub_vp)
	sub_vp.disable_3d = false
	sub_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS

	var active_sub: Dictionary = panel._evaluate_viewport_activity(sub_vp)
	assert_true(active_sub.get("is_active", false), "Enabled SubViewport must be active.")
	assert_eq(active_sub.get("reason", ""), "active", "Active SubViewport reason must be active.")

	sub_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var disabled_update_sub: Dictionary = panel._evaluate_viewport_activity(sub_vp)
	assert_false(
		disabled_update_sub.get("is_active", true), "UPDATE_DISABLED SubViewport must be dormant."
	)
	assert_eq(
		disabled_update_sub.get("reason", ""),
		"update_mode=DISABLED",
		"UPDATE_DISABLED SubViewport must report update_mode=DISABLED."
	)

	sub_vp.disable_3d = true
	var disabled_3d_sub: Dictionary = panel._evaluate_viewport_activity(sub_vp)
	assert_false(disabled_3d_sub.get("is_active", true), "disable_3d SubViewport must be dormant.")
	assert_eq(
		disabled_3d_sub.get("reason", ""),
		"viewport disable_3d=true",
		"disable_3d SubViewport must take precedence over update_mode=DISABLED."
	)

	var win: Window = Window.new()
	autofree(win)
	win.disable_3d = false
	var active_win: Dictionary = panel._evaluate_viewport_activity(win)
	assert_true(active_win.get("is_active", false), "Enabled Window must be active.")
	assert_eq(active_win.get("reason", ""), "active", "Active Window reason must be active.")

	win.disable_3d = true
	var disabled_win: Dictionary = panel._evaluate_viewport_activity(win)
	assert_false(disabled_win.get("is_active", true), "disable_3d Window must be dormant.")
	assert_eq(
		disabled_win.get("reason", ""),
		"window disable_3d=true",
		"disable_3d Window must report window disable_3d=true."
	)


## Verifies environment feature audit records for SDFGI cascades and volumetric fog density.
func test_audit_environment_feature_instances() -> void:
	print("TestDiagnosticsCloudsAudit: test_audit_environment_feature_instances()")
	var detached_panel: RenderDiagnosticsPanel = RenderDiagnosticsPanel.new()
	autofree(detached_panel)
	assert_eq(
		detached_panel._audit_environment_feature_instances(
			&"sdfgi_enabled", "cascades", &"sdfgi_cascades"
		),
		[],
		"Detached panel outside scene tree must return empty audit results."
	)

	var ui_packed: PackedScene = ResourceLoader.load("res://ui/ui.tscn") as PackedScene
	assert_not_null(ui_packed, "ui.tscn must load as PackedScene.")
	var ui_scene: Node = ui_packed.instantiate()
	add_child_autofree(ui_scene)

	var panel: RenderDiagnosticsPanel = (
		ui_scene.find_child("DiagnosticsPanel", true, false) as RenderDiagnosticsPanel
	)
	assert_not_null(panel, "DiagnosticsPanel must be present in ui.tscn.")

	var sub_vp: SubViewport = SubViewport.new()
	sub_vp.name = "AuditTestViewport"
	sub_vp.own_world_3d = true
	sub_vp.disable_3d = false
	sub_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS

	var env: Environment = Environment.new()
	env.sdfgi_enabled = true
	env.sdfgi_cascades = 4
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.05

	var cam: Camera3D = Camera3D.new()
	cam.environment = env
	cam.current = true
	sub_vp.add_child(cam)
	add_child_autofree(sub_vp)

	var sub_viewports: Array[SubViewport] = [sub_vp]
	var sdfgi_records: Array[Dictionary] = panel._audit_environment_feature_instances(
		&"sdfgi_enabled", "cascades", &"sdfgi_cascades", sub_viewports
	)
	var fog_records: Array[Dictionary] = panel._audit_environment_feature_instances(
		&"volumetric_fog_enabled", "density", &"volumetric_fog_density", sub_viewports
	)

	var found_sdfgi: Dictionary = {}
	for rec: Dictionary in sdfgi_records:
		if str(rec.get("name", "")) == "SubViewport [AuditTestViewport]":
			found_sdfgi = rec
			break
	assert_false(found_sdfgi.is_empty(), "SDFGI audit must include AuditTestViewport.")
	assert_eq(found_sdfgi.get("cascades", 0), 4, "SDFGI record must report cascades count.")
	assert_true(found_sdfgi.get("is_active", false), "Enabled SubViewport SDFGI must be active.")
	assert_eq(found_sdfgi.get("reason", ""), "active", "Active SDFGI reason must be active.")

	var found_fog: Dictionary = {}
	for rec: Dictionary in fog_records:
		if str(rec.get("name", "")) == "SubViewport [AuditTestViewport]":
			found_fog = rec
			break
	assert_false(found_fog.is_empty(), "V-FOG audit must include AuditTestViewport.")
	assert_almost_eq(
		float(found_fog.get("density", 0.0)),
		0.05,
		0.0001,
		"V-FOG record must report volumetric fog density."
	)
	assert_true(found_fog.get("is_active", false), "Enabled SubViewport V-FOG must be active.")

	sub_vp.disable_3d = true
	var dormant_sdfgi: Array[Dictionary] = panel._audit_environment_feature_instances(
		&"sdfgi_enabled", "cascades", &"sdfgi_cascades", sub_viewports
	)
	var found_dormant: Dictionary = {}
	for rec: Dictionary in dormant_sdfgi:
		if str(rec.get("name", "")) == "SubViewport [AuditTestViewport]":
			found_dormant = rec
			break
	assert_false(found_dormant.is_empty(), "Dormant SubViewport must still be audited.")
	assert_false(
		found_dormant.get("is_active", true), "disable_3d SubViewport must be marked dormant."
	)
	assert_eq(
		found_dormant.get("reason", ""),
		"viewport disable_3d=true",
		"Dormant SubViewport reason must be viewport disable_3d=true."
	)
