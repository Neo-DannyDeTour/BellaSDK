## Runtime rendering diagnostics, bottleneck tracking, and glitch triage panel.
class_name RenderDiagnosticsPanel
extends PanelContainer

## Tab mode selection for diagnostic inspection.
enum DiagnosticTab {
	PIPELINE,
	PERFORMANCE,
}

## Refresh interval in seconds (4 Hz) for engine scalar updates.
const UPDATE_INTERVAL: float = 0.25

## Strict 60 FPS frame budget limit in milliseconds (1000.0 / 60.0).
const TARGET_FRAME_BUDGET_MS: float = 16.666

## CPU process time threshold in ms above VSync boundary jitter before flagging overload.
const CPU_OVERLOAD_THRESHOLD_MS: float = 18.0

## Minimum time threshold in ms for a subsystem to be listed under offenders.
const OFFENDER_THRESHOLD_MS: float = 0.5

## Maximum number of frame hitch records to retain in the display buffer.
const MAX_HITCH_RECORDS: int = 5

## Maximum tail byte window read from log file during orphan inspection.
const LOG_READ_WINDOW_BYTES: int = 16384

## Default prompt shown in the hover explanation box when no button is hovered.
const DEFAULT_HOVER_HINT: String = (
	"[color=gray][i]Hover over any button above to inspect its diagnostic "
	+ "or triage action.[/i][/color]"
)

## Pre-allocated StringName constants for compositor and group lookups.
const GROUP_SUNSHINE_CLOUDS: StringName = &"sunshine_clouds"
const GROUP_SCREEN_EFFECTS: StringName = &"screen_effects_manager"
const PROP_IGNORE_ACCUM: StringName = &"ignore_accumilation"
const METHOD_REFRESH_COMPUTE: StringName = &"refresh_compute"
const NODE_PLAYER: StringName = &"Player"
const NODE_ENVIRONMENT: StringName = &"Environment"

## Lookup table mapping [enum SubViewport.UpdateMode] integers to BBCode labels.
const UPDATE_MODE_LABELS: Dictionary[int, String] = {
	0: "[color=gray]DISABLED[/color]",
	1: "[color=yellow]ONCE[/color]",
	2: "[color=green]WHEN_VISIBLE[/color]",
	3: "[color=green]PARENT_VISIBLE[/color]",
	4: "[color=red]ALWAYS[/color]",
}

## Hover explanation text keyed by logical button identifier.
const BUTTON_HOVER_DOCS: Dictionary[StringName, String] = {
	&"subviewports":
	(
		"[b][color=cyan]SubViewports & Pipeline Tab:[/color][/b] Displays active "
		+ "SubViewport update modes, GPU render times, and SDFGI / Volumetric Fog "
		+ "/ Clouds instance audits."
	),
	&"performance":
	(
		"[b][color=cyan]Performance Tab:[/color][/b] Displays real-time GPU/CPU "
		+ "frame budgets, Spike Root Cause Audit, draw calls, shader compilations, "
		+ "and physics broadphase."
	),
	&"scan_geometry":
	(
		"[b][color=yellow]Scan Scene Geometry (1-Shot):[/color][/b] Traverses "
		+ "Root Window and SubViewports to count visible MeshInstance3D, "
		+ "MultiMesh instances, and shadow-casting Light3D per branch."
	),
	&"scan_orphans":
	(
		"[b][color=yellow]Scan Orphans (1-Shot):[/color][/b] Queries unparented "
		+ "Node count, invokes Node.print_orphan_nodes(), and extracts the live "
		+ "leak list from user://logs/godot.log."
	),
	&"dump_audit":
	(
		"[b][color=yellow]Dump Audit (1-Shot):[/color][/b] Runs a full geometry "
		+ "scan and prints Performance, Pipeline, Branch Survey, and Orphan "
		+ "reports to standard output."
	),
	&"shadows":
	(
		"[b][color=orange]Toggle Shadows:[/color][/b] Enables or disables "
		+ "shadow_enabled across all Light3D nodes in current_scene to isolate "
		+ "shadow map atlas GPU cost."
	),
	&"sdfgi":
	(
		"[b][color=orange]Toggle SDFGI:[/color][/b] Toggles Signed Distance Field "
		+ "Global Illumination on the active Environment to isolate cascade "
		+ "voxel compute overhead."
	),
	&"fog":
	(
		"[b][color=orange]Toggle Fog:[/color][/b] Toggles both depth fog and "
		+ "Volumetric Fog froxel compute on the active Environment."
	),
	&"clouds":
	(
		"[b][color=orange]Toggle Volumetric Clouds:[/color][/b] Enables/disables "
		+ "the SunshineCloudsGD compositor effect and refreshes compute buffers "
		+ "to isolate 4-pass RD raymarching."
	),
	&"flush_buffers":
	(
		"[b][color=green]Flush VRAM & History Buffers (1-Shot):[/color][/b] "
		+ "Sets SunshineCloudsGD.ignore_accumilation = true, reallocates cloud "
		+ "compute RIDs, and jitters 3D scale (-0.01) + resets TAA for 1 frame "
		+ "to purge NaN/Inf history streaks."
	),
	&"water_fx":
	(
		"[b][color=orange]Toggle Water & Particles:[/color][/b] Hides or restores "
		+ "all visible Node3D branches matching 'ocean' or 'water' plus all "
		+ "GPUParticles3D to isolate refraction/splash glitches."
	),
	&"overlays":
	(
		"[b][color=orange]Toggle Screen Overlays:[/color][/b] Shows or hides "
		+ "ScreenEffectsManager fullscreen shaders (vignettes, glitch, water "
		+ "wipe, fisheye, wolf vision)."
	),
	&"diorama":
	(
		"[b][color=orange]Diorama Mode:[/color][/b] Hides all root Node3D "
		+ "children in current_scene except 'Player' and 'Environment' to "
		+ "benchmark baseline world rendering."
	),
	&"live_isolator":
	(
		"[b][color=orange]Live Layer Isolator:[/color][/b] Toggles active "
		+ "Camera3D.cull_mask between Layer 1 only (1 = Environment) and All "
		+ "Layers (0xFFFFF). Hides Player (L2), Interactive (L3), Portals (L4), "
		+ "and Volumetrics (L10) to isolate non-world render artifacts."
	),
}

## Current active diagnostic tab.
var _current_tab: DiagnosticTab = DiagnosticTab.PERFORMANCE

## Frame accumulation timer to throttle GUI updates.
var _refresh_timer: float = 0.0

## Ring buffer storing recent hitch events exceeding threshold.
var _recent_hitches: Array[Dictionary] = []

## Previous cumulative mesh pipeline compilation count for per-refresh deltas.
var _prev_pipe_mesh: int = 0

## Previous cumulative canvas pipeline compilation count for per-refresh deltas.
var _prev_pipe_canvas: int = 0

## Static snapshot text for scene geometry to eliminate tree recursion.
var _cached_branch_survey: String = "Press [Scan Scene Geometry] to inspect hierarchy.\n"

## Tracks active isolation pass state for rendering layers.
var _is_isolating_layers: bool = false

## Tracks active diorama mode state for scene isolation.
var _is_diorama_active: bool = false

## Tracks whether water and particle nodes are currently muted by triage.
var _are_water_particles_muted: bool = false

## Cached visibility states of water and particle nodes muted during triage.
var _triage_muted_nodes: Array[Node3D] = []

## Dynamically created button to toggle volumetric clouds compositor.
var clouds_toggle_button: Button = null

## Dynamically created 1-shot button to flush TAA and cloud history buffers.
var flush_buffers_button: Button = null

## Dynamically created button to mute/restore water and GPU particle nodes.
var water_fx_toggle_button: Button = null

## Dynamically created button to mute/restore fullscreen overlay shaders.
var overlays_toggle_button: Button = null

## Dedicated RichTextLabel displaying hover documentation for each control.
var hover_info_label: RichTextLabel = null

## RichTextLabel displaying real-time formatted diagnostics.
@onready var diagnostics_label: RichTextLabel = %DiagnosticsLabel

## Button switching view to viewport and canvas layer hierarchy.
@onready var subviewports_tab_button: Button = %SubViewportsTabButton

## Button switching view to performance monitors.
@onready var perf_tab_button: Button = %PerfTabButton

## Button triggering an explicit one-off scene geometry scan.
@onready var scan_geometry_button: Button = %ScanGeometryButton

## Button triggering an explicit orphan node scan and console dump.
@onready
var scan_orphans_button: Button = %ScanOrphansButton if has_node("%ScanOrphansButton") else null

## Dedicated RichTextLabel for static geometry or orphan snapshot.
@onready var survey_label: RichTextLabel = %SurveyLabel if has_node("%SurveyLabel") else null

## Button toggling live layer isolation.
@onready var live_isolator_button: Button = (
	%LiveIsolatorButton
	if has_node("%LiveIsolatorButton")
	else (%LiveIsolatorTabButton if has_node("%LiveIsolatorTabButton") else null)
)

## Button dumping current geometry and render profile to disk.
@onready var dump_audit_button: Button = %DumpAuditButton if has_node("%DumpAuditButton") else null

## Toggle button for real-time directional and positional shadow casting.
@onready var shadows_toggle_button: Button = (
	%ToggleShadowsButton if has_node("%ToggleShadowsButton") else null
)

## Toggle button for real-time signed distance field global illumination.
@onready
var sdfgi_toggle_button: Button = %ToggleSdfgiButton if has_node("%ToggleSdfgiButton") else null

## Toggle button for real-time depth fog and volumetric fog.
@onready var fog_toggle_button: Button = %ToggleFogButton if has_node("%ToggleFogButton") else null

## Button toggling a minimal diorama inspection mode.
@onready
var diorama_button: Button = %ToggleDioramaButton if has_node("%ToggleDioramaButton") else null

## Legacy cycling triage button (hidden and replaced by explicit controls).
@onready
var triage_glitch_button: Button = %TriageGlitchButton if has_node("%TriageGlitchButton") else null


## Connects UI signals, reorganizes header rows, and initializes measuring.
func _ready() -> void:
	assert(is_instance_valid(diagnostics_label), "DiagnosticsLabel required.")
	assert(is_instance_valid(subviewports_tab_button), "SubViewportsTabButton required.")
	assert(is_instance_valid(perf_tab_button), "PerfTabButton required.")

	visible = false
	_apply_layout_constraints()
	get_viewport().size_changed.connect(_apply_layout_constraints)

	_build_organized_header_layout()
	_connect_button_signals()
	_bind_all_hover_descriptions()
	_update_tab_button_visuals()

	if (
		is_instance_valid(SpikeForensics)
		and not SpikeForensics.spike_detected.is_connected(_on_spike_detected)
	):
		SpikeForensics.spike_detected.connect(_on_spike_detected)

	sync_toggle_button_labels()
	_update_processing_state()


## Disconnects forensic and viewport signals on tree exit.
func _exit_tree() -> void:
	var vp: Viewport = get_viewport()
	if is_instance_valid(vp) and vp.size_changed.is_connected(_apply_layout_constraints):
		vp.size_changed.disconnect(_apply_layout_constraints)

	if (
		is_instance_valid(SpikeForensics)
		and SpikeForensics.spike_detected.is_connected(_on_spike_detected)
	):
		SpikeForensics.spike_detected.disconnect(_on_spike_detected)


## Throttles live diagnostic label updates while visible.
func _process(delta: float) -> void:
	if not visible:
		return

	_refresh_timer += delta
	if _refresh_timer >= UPDATE_INTERVAL:
		_refresh_timer = 0.0
		_refresh_diagnostics_display()


## Reorganizes buttons into 3 logical rows and inserts the hover explanation box.
func _build_organized_header_layout() -> void:
	var root_vbox: VBoxContainer = (
		subviewports_tab_button.get_parent().get_parent() as VBoxContainer
	)
	if not is_instance_valid(root_vbox):
		return

	var row_tabs_audits: HBoxContainer = subviewports_tab_button.get_parent() as HBoxContainer
	var row_env_toggles: HBoxContainer = (
		scan_geometry_button.get_parent() as HBoxContainer
		if is_instance_valid(scan_geometry_button)
		else null
	)
	var row_triage_isolation: HBoxContainer = (
		shadows_toggle_button.get_parent() as HBoxContainer
		if is_instance_valid(shadows_toggle_button)
		else null
	)

	if is_instance_valid(triage_glitch_button):
		triage_glitch_button.visible = false

	# Row 1: View Tabs | Separator | 1-Shot Scene Audits
	if is_instance_valid(row_tabs_audits):
		row_tabs_audits.add_theme_constant_override(&"separation", 6)
		var sep: VSeparator = VSeparator.new()
		row_tabs_audits.add_child(sep)
		_reparent_control(scan_geometry_button, row_tabs_audits)
		_reparent_control(scan_orphans_button, row_tabs_audits)
		_reparent_control(dump_audit_button, row_tabs_audits)

	# Row 2: Lighting & Environment Toggles (Shadows, SDFGI, Fog, Clouds)
	if is_instance_valid(row_env_toggles):
		row_env_toggles.add_theme_constant_override(&"separation", 6)
		_reparent_control(shadows_toggle_button, row_env_toggles)
		_reparent_control(sdfgi_toggle_button, row_env_toggles)
		_reparent_control(fog_toggle_button, row_env_toggles)

		clouds_toggle_button = Button.new()
		clouds_toggle_button.name = "ToggleCloudsButton"
		clouds_toggle_button.text = "Clouds on"
		row_env_toggles.add_child(clouds_toggle_button)

	# Row 3: Glitch Triage & Isolation Controls
	if is_instance_valid(row_triage_isolation):
		row_triage_isolation.add_theme_constant_override(&"separation", 6)

		flush_buffers_button = Button.new()
		flush_buffers_button.name = "FlushBuffersButton"
		flush_buffers_button.text = "Flush Buffers"
		row_triage_isolation.add_child(flush_buffers_button)

		water_fx_toggle_button = Button.new()
		water_fx_toggle_button.name = "ToggleWaterFxButton"
		water_fx_toggle_button.text = "Water/FX on"
		row_triage_isolation.add_child(water_fx_toggle_button)

		overlays_toggle_button = Button.new()
		overlays_toggle_button.name = "ToggleOverlaysButton"
		overlays_toggle_button.text = "Overlays on"
		row_triage_isolation.add_child(overlays_toggle_button)

		_reparent_control(diorama_button, row_triage_isolation)
		_reparent_control(live_isolator_button, row_triage_isolation)

	# Row 4: Dedicated Hover Explanation Box above ScrollContainer
	var info_panel: PanelContainer = PanelContainer.new()
	info_panel.name = "HoverInfoPanel"
	var box_style: StyleBoxFlat = StyleBoxFlat.new()
	box_style.bg_color = Color(0.08, 0.09, 0.11, 0.85)
	box_style.border_width_left = 2
	box_style.border_width_top = 1
	box_style.border_width_right = 2
	box_style.border_width_bottom = 1
	box_style.border_color = Color(0.3, 0.55, 0.75, 0.6)
	box_style.content_margin_left = 8.0
	box_style.content_margin_right = 8.0
	box_style.content_margin_top = 4.0
	box_style.content_margin_bottom = 4.0
	info_panel.add_theme_stylebox_override(&"panel", box_style)

	hover_info_label = RichTextLabel.new()
	hover_info_label.name = "HoverInfoLabel"
	hover_info_label.bbcode_enabled = true
	hover_info_label.fit_content = true
	hover_info_label.scroll_active = false
	hover_info_label.custom_minimum_size = Vector2(0.0, 38.0)
	hover_info_label.text = DEFAULT_HOVER_HINT
	info_panel.add_child(hover_info_label)

	root_vbox.add_child(info_panel)
	var target_idx: int = maxi(0, root_vbox.get_child_count() - 2)
	root_vbox.move_child(info_panel, target_idx)


## Safely moves a control to a new parent container.
func _reparent_control(ctrl: Control, target_parent: Node) -> void:
	if not is_instance_valid(ctrl) or not is_instance_valid(target_parent):
		return
	var old_parent: Node = ctrl.get_parent()
	if old_parent == target_parent:
		target_parent.move_child(ctrl, target_parent.get_child_count() - 1)
		return
	if is_instance_valid(old_parent):
		old_parent.remove_child(ctrl)
	target_parent.add_child(ctrl)


## Connects pressed signals for all static and dynamically created buttons.
func _connect_button_signals() -> void:
	subviewports_tab_button.pressed.connect(_on_pipeline_tab_pressed)
	perf_tab_button.pressed.connect(_on_perf_tab_pressed)

	if is_instance_valid(scan_geometry_button):
		scan_geometry_button.pressed.connect(_on_scan_geometry_pressed)
	if is_instance_valid(scan_orphans_button):
		scan_orphans_button.pressed.connect(_on_scan_orphans_pressed)
	if is_instance_valid(dump_audit_button):
		dump_audit_button.pressed.connect(_on_dump_audit_pressed)

	if is_instance_valid(shadows_toggle_button):
		shadows_toggle_button.pressed.connect(_on_shadows_toggled)
	if is_instance_valid(sdfgi_toggle_button):
		sdfgi_toggle_button.pressed.connect(_on_sdfgi_toggled)
	if is_instance_valid(fog_toggle_button):
		fog_toggle_button.pressed.connect(_on_fog_toggled)
	if is_instance_valid(clouds_toggle_button):
		clouds_toggle_button.pressed.connect(_on_clouds_toggled)

	if is_instance_valid(flush_buffers_button):
		flush_buffers_button.pressed.connect(_on_flush_buffers_pressed)
	if is_instance_valid(water_fx_toggle_button):
		water_fx_toggle_button.pressed.connect(_on_water_fx_toggled)
	if is_instance_valid(overlays_toggle_button):
		overlays_toggle_button.pressed.connect(_on_overlays_toggled)
	if is_instance_valid(diorama_button):
		diorama_button.pressed.connect(_on_diorama_pressed)
	if is_instance_valid(live_isolator_button):
		live_isolator_button.pressed.connect(_on_live_isolator_pressed)


## Binds mouse hover signals on every button to update the explanation box.
func _bind_all_hover_descriptions() -> void:
	_bind_hover_doc(subviewports_tab_button, &"subviewports")
	_bind_hover_doc(perf_tab_button, &"performance")
	_bind_hover_doc(scan_geometry_button, &"scan_geometry")
	_bind_hover_doc(scan_orphans_button, &"scan_orphans")
	_bind_hover_doc(dump_audit_button, &"dump_audit")
	_bind_hover_doc(shadows_toggle_button, &"shadows")
	_bind_hover_doc(sdfgi_toggle_button, &"sdfgi")
	_bind_hover_doc(fog_toggle_button, &"fog")
	_bind_hover_doc(clouds_toggle_button, &"clouds")
	_bind_hover_doc(flush_buffers_button, &"flush_buffers")
	_bind_hover_doc(water_fx_toggle_button, &"water_fx")
	_bind_hover_doc(overlays_toggle_button, &"overlays")
	_bind_hover_doc(diorama_button, &"diorama")
	_bind_hover_doc(live_isolator_button, &"live_isolator")


## Connects mouse_entered and mouse_exited for a single button key.
func _bind_hover_doc(btn: Button, doc_key: StringName) -> void:
	if not is_instance_valid(btn):
		return
	var raw_doc: String = BUTTON_HOVER_DOCS.get(doc_key, "")
	btn.mouse_entered.connect(_on_button_hover_entered.bind(raw_doc))
	btn.mouse_exited.connect(_on_button_hover_exited)


## Displays the explanation text for the currently hovered button.
func _on_button_hover_entered(doc_bbcode: String) -> void:
	if is_instance_valid(hover_info_label):
		hover_info_label.text = doc_bbcode


## Restores the default hover prompt when cursor leaves a button.
func _on_button_hover_exited() -> void:
	if is_instance_valid(hover_info_label):
		hover_info_label.text = DEFAULT_HOVER_HINT


## Toggles panel visibility and manages active process state.
func toggle_window() -> bool:
	visible = not visible
	_update_processing_state()

	if visible:
		_apply_layout_constraints()
		sync_toggle_button_labels()
		_refresh_diagnostics_display()
	return visible


## Switches active tab to Viewports & Layers pipeline.
func _on_pipeline_tab_pressed() -> void:
	_current_tab = DiagnosticTab.PIPELINE
	_update_tab_button_visuals()
	_refresh_diagnostics_display()


## Switches active tab to performance monitors.
func _on_perf_tab_pressed() -> void:
	_current_tab = DiagnosticTab.PERFORMANCE
	_update_tab_button_visuals()
	_refresh_diagnostics_display()


## Updates visual button states to reflect the active tab.
func _update_tab_button_visuals() -> void:
	subviewports_tab_button.disabled = (_current_tab == DiagnosticTab.PIPELINE)
	perf_tab_button.disabled = (_current_tab == DiagnosticTab.PERFORMANCE)


## Aligns panel horizontally centered with full vertical height.
func _apply_layout_constraints() -> void:
	var panel_width: float = 680.0
	var half_width: float = panel_width / 2.0

	anchor_left = 0.5
	anchor_right = 0.5
	offset_left = -half_width
	offset_right = half_width

	anchor_top = 0.0
	anchor_bottom = 1.0
	offset_top = 20.0
	offset_bottom = -20.0

	custom_minimum_size = Vector2(panel_width, 0.0)


## Gates processing active state based on panel visibility.
func _update_processing_state() -> void:
	var vp: Viewport = get_viewport()
	if is_instance_valid(vp):
		RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(), visible)
	set_process(visible)


## Appends attributed spike telemetry from [SpikeForensics] into recent history.
func _on_spike_detected(record: Dictionary) -> void:
	_recent_hitches.push_back(record)
	if _recent_hitches.size() > MAX_HITCH_RECORDS:
		_recent_hitches.pop_front()


## Refreshes panel display matching currently selected diagnostic tab.
func _refresh_diagnostics_display() -> void:
	if not is_instance_valid(diagnostics_label):
		return

	match _current_tab:
		DiagnosticTab.PIPELINE:
			diagnostics_label.text = _build_pipeline_report()
		DiagnosticTab.PERFORMANCE:
			diagnostics_label.text = _build_performance_report()


## Audits geometry branches and active shadow lights for a root node.
func _audit_branch_geometry(root_node: Node) -> PackedStringArray:
	var lines: PackedStringArray = PackedStringArray()
	var total_meshes: int = 0
	var total_multimeshes: int = 0
	var total_shadow_lights: int = 0

	for child: Node in root_node.get_children():
		if child is CanvasLayer or child is Control or child is SubViewport:
			continue

		var branch_meshes: int = 0
		var branch_multis: int = 0
		var branch_shadows: int = 0
		var stack: Array[Node] = [child]

		while not stack.is_empty():
			var curr: Node = stack.pop_back()
			if curr is MeshInstance3D:
				var mesh_node: MeshInstance3D = curr as MeshInstance3D
				if mesh_node.visible and mesh_node.is_inside_tree():
					branch_meshes += 1
			elif curr is MultiMeshInstance3D:
				var multi_node: MultiMeshInstance3D = curr as MultiMeshInstance3D
				if multi_node.visible and multi_node.is_inside_tree() and multi_node.multimesh:
					branch_multis += multi_node.multimesh.instance_count
			elif curr is Light3D:
				var light_node: Light3D = curr as Light3D
				if light_node.visible and light_node.shadow_enabled:
					branch_shadows += 1

			for grandchild: Node in curr.get_children():
				if not (grandchild is SubViewport):
					stack.append(grandchild)

		total_meshes += branch_meshes
		total_multimeshes += branch_multis
		total_shadow_lights += branch_shadows

		if branch_meshes > 0 or branch_multis > 0 or branch_shadows > 0:
			var multi_info: String = " (+%d instanced)" % branch_multis if branch_multis > 0 else ""
			var light_info: String = " | %d Shadows" % branch_shadows if branch_shadows > 0 else ""
			lines.append(
				(
					"  |- %-20s: %d meshes%s%s"
					% [str(child.name).left(20), branch_meshes, multi_info, light_info]
				)
			)

	var header: String = (
		"  Total: %d meshes, %d multi-instances, %d shadow lights\n"
		% [total_meshes, total_multimeshes, total_shadow_lights]
	)
	lines.insert(0, header)
	return lines


## Traverses window hierarchy and compiles geometry statistics.
func scan_scene_geometry() -> void:
	if is_instance_valid(SpikeForensics):
		SpikeForensics.set_suppressed(true)

	var output_lines: PackedStringArray = PackedStringArray()
	var root_vp: Window = get_tree().root

	output_lines.append("[b][color=yellow]=== ROOT WINDOW GEOMETRY ===[/color][/b]")
	var current_scene: Node = get_tree().current_scene
	if is_instance_valid(current_scene):
		output_lines.append_array(_audit_branch_geometry(current_scene))
	else:
		output_lines.append("  No current scene found.")

	var sub_viewports: Array[SubViewport] = []
	_collect_subviewports(root_vp, sub_viewports)

	if not sub_viewports.is_empty():
		output_lines.append("\n[b][color=yellow]=== SUBVIEWPORT GEOMETRY ===[/color][/b]")
		for vp: SubViewport in sub_viewports:
			output_lines.append("* SubViewport: %s" % str(vp.name))
			output_lines.append_array(_audit_branch_geometry(vp))

	_cached_branch_survey = "\n".join(output_lines) + "\n"
	_apply_survey_to_ui()

	if is_instance_valid(SpikeForensics):
		SpikeForensics.set_suppressed(false)


## Dumps orphan nodes via [method Node.print_orphan_nodes] and parses log.
func scan_orphan_nodes() -> void:
	if is_instance_valid(SpikeForensics):
		SpikeForensics.set_suppressed(true)

	var orphan_count: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var total_nodes: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))

	var output_lines: PackedStringArray = PackedStringArray()
	output_lines.append("[b][color=yellow]=== ORPHAN NODE AUDIT ===[/color][/b]")

	var count_color: String = "green" if orphan_count == 0 else "red"
	output_lines.append(
		(
			"Total Nodes: %d | Active Orphans: [b][color=%s]%d[/color][/b]"
			% [total_nodes, count_color, orphan_count]
		)
	)

	if orphan_count == 0:
		output_lines.append("[color=green]No orphan nodes detected. Memory is clean![/color]")
	else:
		var log_path: String = "user://logs/godot.log"
		var pre_len: int = 0
		if FileAccess.file_exists(log_path):
			var pre_file: FileAccess = FileAccess.open(log_path, FileAccess.READ)
			if is_instance_valid(pre_file):
				pre_len = pre_file.get_length()
				pre_file.close()

		print("=== BEGIN ORPHAN NODE DUMP ===")
		Node.print_orphan_nodes()
		print("=== END ORPHAN NODE DUMP ===")

		var extracted_list: String = _extract_orphan_dump_from_log(log_path, pre_len)
		if not extracted_list.is_empty():
			output_lines.append("\n[b][color=orange]Orphan Node List (from godot.log):[/color][/b]")
			output_lines.append(extracted_list)
		else:
			output_lines.append(
				"\n[color=cyan]-> Sent Node.print_orphan_nodes() to Console![/color]"
			)
			output_lines.append(
				(
					"[color=gray](Enable 'debug/file_logging/enable_file_logging' "
					+ "to display the live node list inside this panel.)[/color]"
				)
			)

	_cached_branch_survey = "\n".join(output_lines) + "\n"
	_apply_survey_to_ui()

	if is_instance_valid(SpikeForensics):
		SpikeForensics.set_suppressed(false)


## Extracts the latest orphan node dump block from the engine log file.
func _extract_orphan_dump_from_log(log_path: String, start_offset: int) -> String:
	if not FileAccess.file_exists(log_path):
		return ""

	var file: FileAccess = FileAccess.open(log_path, FileAccess.READ)
	if not is_instance_valid(file):
		return ""

	var file_len: int = file.get_length()
	var seek_pos: int = maxi(0, start_offset - 256)
	if file_len - seek_pos > LOG_READ_WINDOW_BYTES:
		seek_pos = maxi(0, file_len - LOG_READ_WINDOW_BYTES)

	file.seek(seek_pos)
	var raw_chunk: String = file.get_as_text()
	file.close()

	var begin_marker: String = "=== BEGIN ORPHAN NODE DUMP ==="
	var end_marker: String = "=== END ORPHAN NODE DUMP ==="
	var start_idx: int = raw_chunk.rfind(begin_marker)
	var end_idx: int = raw_chunk.rfind(end_marker)

	if start_idx != -1 and end_idx != -1 and end_idx > start_idx:
		var body_start: int = start_idx + begin_marker.length()
		var content: String = raw_chunk.substr(body_start, end_idx - body_start).strip_edges()
		if not content.is_empty():
			return "[code]" + content + "[/code]"

	return ""


## Updates the survey label with cached scene hierarchy text.
func _apply_survey_to_ui() -> void:
	if is_instance_valid(survey_label):
		survey_label.bbcode_enabled = true
		survey_label.text = _cached_branch_survey


## Formats performance monitors into a detailed multi-channel breakdown.
func _build_performance_report() -> String:
	var vp_rid: RID = get_viewport().get_viewport_rid()
	var gpu_ms: float = RenderingServer.viewport_get_measured_render_time_gpu(vp_rid)
	var cpu_prep_ms: float = (
		RenderingServer.viewport_get_measured_render_time_cpu(vp_rid)
		+ RenderingServer.get_frame_setup_time_cpu()
	)
	var cpu_script_ms: float = Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	var cpu_phys_ms: float = Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0

	var draw_calls: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var objects_drawn: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))
	var primitives: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))

	var pipe_mesh: int = RenderingServer.get_rendering_info(
		RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_MESH
	)
	var pipe_canvas: int = RenderingServer.get_rendering_info(
		RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_CANVAS
	)
	var pipe_mesh_delta: int = pipe_mesh - _prev_pipe_mesh
	var pipe_canvas_delta: int = pipe_canvas - _prev_pipe_canvas
	_prev_pipe_mesh = pipe_mesh
	_prev_pipe_canvas = pipe_canvas

	var phys_pairs: int = int(Performance.get_monitor(Performance.PHYSICS_3D_COLLISION_PAIRS))
	var phys_islands: int = int(Performance.get_monitor(Performance.PHYSICS_3D_ISLAND_COUNT))
	var total_nodes: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var orphan_nodes: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

	var is_gpu_over: bool = gpu_ms > TARGET_FRAME_BUDGET_MS
	var is_cpu_over: bool = cpu_script_ms > CPU_OVERLOAD_THRESHOLD_MS and gpu_ms <= 20.0
	var max_time: float = maxf(gpu_ms, cpu_script_ms)
	var status_label: String = "NOMINAL 60 FPS"
	if is_gpu_over or (gpu_ms > 20.0 and cpu_script_ms > 20.0):
		status_label = "GPU BOUND"
		max_time = gpu_ms
	elif is_cpu_over:
		status_label = "CPU BOUND"
		max_time = cpu_script_ms
	else:
		max_time = minf(max_time, TARGET_FRAME_BUDGET_MS)
	var budget_pct: float = (max_time / TARGET_FRAME_BUDGET_MS) * 100.0

	var sub_viewports: Array[SubViewport] = []
	var world_envs: Array[WorldEnvironment] = []
	var tree: SceneTree = get_tree() if is_inside_tree() else null
	if is_instance_valid(tree) and is_instance_valid(tree.root):
		_collect_tree_audit_nodes(tree.root, sub_viewports, world_envs)

	var sdfgi_records: Array[Dictionary] = _audit_environment_feature_instances(
		&"sdfgi_enabled", "cascades", &"sdfgi_cascades", sub_viewports
	)
	var sdfgi_banner: String = _format_feature_summary_banner("SDFGI", "CASCADES", sdfgi_records)
	var fog_records: Array[Dictionary] = _audit_environment_feature_instances(
		&"volumetric_fog_enabled", "density", &"volumetric_fog_density", sub_viewports
	)
	var fog_banner: String = _format_feature_summary_banner("V-FOG", "FROXELS", fog_records)
	var clouds_records: Array[Dictionary] = _audit_clouds_instances(sub_viewports, world_envs)
	var clouds_banner: String = _format_clouds_summary_banner(clouds_records)

	var spike_audit: String = _audit_spike_root_causes(
		gpu_ms, cpu_script_ms, cpu_prep_ms, primitives, draw_calls, clouds_records, sub_viewports
	)
	var recent_hitches_block: String = _format_recent_hitches_block()
	var wp_block: String = _format_world_partition_block(tree)

	return (
		sdfgi_banner
		+ fog_banner
		+ clouds_banner
		+ "\n"
		+ spike_audit
		+ "\n\n"
		+ (
			"""=== PRIMARY BOTTLENECK ===
Status: [%s] (%.2f ms | %.1f%% budget)

=== TIME BREAKDOWN ===
* GPU Passes          : %.2f ms
* CPU Process/Scripts : %.2f ms
* CPU Render Prep     : %.2f ms
* CPU Physics         : %.2f ms

=== DRAW CALL DISTRIBUTION ===
* Total Draw Calls    : %d (Target: < 600)
* Objects Drawn       : %d
* Primitives          : %d

=== PIPELINES & SHADER SPIKES ===
* Mesh Pipeline Comp  : %d (+%d)
* Canvas Pipeline Comp: %d (+%d)

=== 3D PHYSICS BROADPHASE ===
* Active Pairs        : %d
* Physics Islands     : %d

=== SCENE TREE HEALTH ===
* Active Nodes        : %d
* Orphan Nodes        : %d (Press [Scan Orphans] to dump)
"""
			% [
				status_label,
				max_time,
				budget_pct,
				gpu_ms,
				cpu_script_ms,
				cpu_prep_ms,
				cpu_phys_ms,
				draw_calls,
				objects_drawn,
				primitives,
				pipe_mesh,
				pipe_mesh_delta,
				pipe_canvas,
				pipe_canvas_delta,
				phys_pairs,
				phys_islands,
				total_nodes,
				orphan_nodes,
			]
		)
		+ recent_hitches_block
		+ wp_block
	)


## Formats recent hitch records with frame time, culprit, PSO delta, and top scopes.
func _format_recent_hitches_block() -> String:
	var lines: PackedStringArray = PackedStringArray()
	lines.append("\n=== RECENT HITCHES ===")
	if _recent_hitches.is_empty():
		lines.append("* None recorded")
		return "\n".join(lines) + "\n"

	for record: Dictionary in _recent_hitches:
		var frame_ms_raw: Variant = record.get("frame_ms", 0.0)
		var frame_ms: float = (
			float(frame_ms_raw) if (frame_ms_raw is float or frame_ms_raw is int) else 0.0
		)
		var culprit: String = str(record.get("culprit", "unknown"))
		var pso_raw: Variant = record.get("pipe_mesh_delta", 0)
		var pso_delta: int = int(pso_raw) if (pso_raw is int or pso_raw is float) else 0
		var scope_text: String = _format_top_scopes(record.get("scopes", {}))
		var suffix: String = " | scopes: %s" % scope_text if not scope_text.is_empty() else ""
		lines.append("* %.2f ms | %s | pso:+%d%s" % [frame_ms, culprit, pso_delta, suffix])
	return "\n".join(lines) + "\n"


## Formats up to 3 scope timings from a spike record scope dictionary.
func _format_top_scopes(raw_scopes: Variant) -> String:
	if not (raw_scopes is Dictionary):
		return ""
	var scopes: Dictionary = raw_scopes as Dictionary
	var parts: PackedStringArray = PackedStringArray()
	for key: Variant in scopes:
		if parts.size() >= 3:
			break
		var val: Variant = scopes[key]
		var ms: float = float(val) if (val is float or val is int) else 0.0
		parts.append("%s=%.2fms" % [str(key), ms])
	return ", ".join(parts)


## Formats [WorldPartitionManager] streaming telemetry when active in the current scene.
func _format_world_partition_block(tree: SceneTree) -> String:
	if not is_instance_valid(tree) or not is_instance_valid(tree.current_scene):
		return ""
	var current_scene: Node = tree.current_scene
	var wp_node: Node = null
	for candidate: Node in tree.get_nodes_in_group(WorldPartitionManager.GROUP_NAME):
		if not is_instance_valid(candidate) or candidate.is_queued_for_deletion():
			continue
		if candidate != current_scene and not current_scene.is_ancestor_of(candidate):
			continue
		if candidate.has_method(&"get_debug_stats"):
			wp_node = candidate
			break
	if not is_instance_valid(wp_node):
		return ""
	var raw_stats: Variant = wp_node.call(&"get_debug_stats")
	if not (raw_stats is Dictionary):
		return ""
	var stats: Dictionary = raw_stats as Dictionary
	var active_cells: int = _dict_int(stats, "active_cells")
	var active_hlods: int = _dict_int(stats, "active_hlods")
	var in_flight_io: int = _dict_int(stats, "in_flight_io")
	var queued_io: int = _dict_int(stats, "queued_io")
	var pending_unloads: int = _dict_int(stats, "pending_unloads")
	var last_attach_ms: float = _dict_float(stats, "last_attach_ms")
	var last_detach_ms: float = _dict_float(stats, "last_detach_ms")
	return (
		"""
=== WORLD PARTITION ===
* Active Cells        : %d | HLODs: %d
* IO In-Flight/Queued : %d / %d | Unloads: %d
* Attach / Detach ms  : %.2f / %.2f
"""
		% [
			active_cells,
			active_hlods,
			in_flight_io,
			queued_io,
			pending_unloads,
			last_attach_ms,
			last_detach_ms,
		]
	)


## Reads an integer value safely from a dynamic dictionary.
func _dict_int(dict: Dictionary, key: String) -> int:
	var raw: Variant = dict.get(key, 0)
	if raw is int:
		return raw
	if raw is float:
		var f_val: float = raw
		return int(f_val)
	return 0


## Reads a float value safely from a dynamic dictionary.
func _dict_float(dict: Dictionary, key: String) -> float:
	var raw: Variant = dict.get(key, 0.0)
	if raw is float:
		return raw
	if raw is int:
		var i_val: int = raw
		return float(i_val)
	return 0.0


## Extracts active post-processing features on an [Environment] resource.
func _get_active_environment_effects(env: Environment) -> PackedStringArray:
	var active_effects: PackedStringArray = PackedStringArray()
	if not is_instance_valid(env):
		return active_effects

	if env.glow_enabled:
		active_effects.append("Glow")
	if env.sdfgi_enabled:
		active_effects.append("SDFGI")
	if env.ssao_enabled:
		active_effects.append("SSAO")
	if env.ssil_enabled:
		active_effects.append("SSIL")
	if env.ssr_enabled:
		active_effects.append("SSR")
	if env.volumetric_fog_enabled:
		active_effects.append("VolumetricFog")
	if env.fog_enabled:
		active_effects.append("Fog")
	if env.adjustment_enabled:
		active_effects.append("Adjustments")

	return active_effects


## Resolves active post-processing environment resource for a viewport.
func _detect_viewport_environment_effects(vp: Viewport) -> PackedStringArray:
	if vp is SubViewport:
		var sub_vp: SubViewport = vp as SubViewport
		if sub_vp.disable_3d:
			return PackedStringArray()

	var camera: Camera3D = vp.get_camera_3d()
	if is_instance_valid(camera) and is_instance_valid(camera.environment):
		return _get_active_environment_effects(camera.environment)

	if vp is SubViewport:
		var sub_vp_world: SubViewport = vp as SubViewport
		if not sub_vp_world.own_world_3d:
			return PackedStringArray()

	var world_3d: World3D = vp.find_world_3d()
	if is_instance_valid(world_3d) and is_instance_valid(world_3d.environment):
		return _get_active_environment_effects(world_3d.environment)

	return PackedStringArray()


## Formats detected environment effects with warning colors for BBCode.
func _format_effects_bbcode(effects: PackedStringArray) -> String:
	if effects.is_empty():
		return "[color=gray]None (Clean)[/color]"

	var colored_tokens: PackedStringArray = PackedStringArray()
	for eff: String in effects:
		colored_tokens.append("[color=red]%s[/color]" % eff)
	return ", ".join(colored_tokens)


## Evaluates whether a [Viewport] is actively rendering 3D passes and returns its status reason.
func _evaluate_viewport_activity(vp: Viewport) -> Dictionary:
	var is_active: bool = true
	var reason: String = "active"

	if vp is SubViewport:
		var sub_vp: SubViewport = vp as SubViewport
		if sub_vp.disable_3d:
			is_active = false
			reason = "viewport disable_3d=true"
		elif sub_vp.render_target_update_mode == SubViewport.UPDATE_DISABLED:
			is_active = false
			reason = "update_mode=DISABLED"
	elif vp is Window:
		var win_vp: Window = vp as Window
		if win_vp.disable_3d:
			is_active = false
			reason = "window disable_3d=true"

	return {
		"is_active": is_active,
		"reason": reason,
	}


## Formats a high-level feature status summary banner for diagnostics reports.
func _format_feature_summary_banner(
	feature_label: String,
	critical_unit: String,
	records: Array[Dictionary],
	detail_lines: PackedStringArray = PackedStringArray()
) -> String:
	var active_count: int = 0
	var dormant_count: int = 0
	for rec: Dictionary in records:
		var is_active_val: Variant = rec.get("is_active", false)
		if is_active_val is bool and is_active_val:
			active_count += 1
		else:
			dormant_count += 1

	var suffix_block: String = (
		("\n" + "\n".join(detail_lines)) if not detail_lines.is_empty() else ""
	)
	if active_count > 1:
		return (
			(
				"[color=red][b]%s STATUS: [CRITICAL: %d ACTIVE COMPUTE %s] "
				+ "(%d dormant)[/b][/color]%s\n"
			)
			% [feature_label, active_count, critical_unit, dormant_count, suffix_block]
		)
	if active_count == 1:
		var dormant_suffix: String = (" (%d dormant)" % dormant_count) if dormant_count > 0 else ""
		return (
			"[color=green][b]%s STATUS: 1 Active Compute%s[/b][/color]%s\n"
			% [feature_label, dormant_suffix, suffix_block]
		)
	if dormant_count > 0:
		return (
			"[color=yellow]%s STATUS: 0 Active (%d dormant in tree)[/color]\n"
			% [feature_label, dormant_count]
		)
	return "[color=gray]%s STATUS: Off (0 active)[/color]\n" % feature_label


## Audits scene tree and viewports for genuine active [Environment] feature instances.
func _audit_environment_feature_instances(
	enabled_prop: StringName,
	metric_key: String,
	metric_prop: StringName,
	p_sub_viewports: Array[SubViewport] = []
) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	if not is_inside_tree():
		return results
	var tree: SceneTree = get_tree()
	if not is_instance_valid(tree) or not is_instance_valid(tree.root):
		return results

	var root_vp: Window = tree.root
	var sub_viewports: Array[SubViewport] = p_sub_viewports
	if sub_viewports.is_empty():
		_collect_subviewports(root_vp, sub_viewports)

	var all_viewports: Array[Viewport] = [root_vp]
	for sub_vp: SubViewport in sub_viewports:
		all_viewports.append(sub_vp)

	var current_scene: Node = tree.current_scene

	for vp: Viewport in all_viewports:
		if not is_instance_valid(vp):
			continue

		var activity: Dictionary = _evaluate_viewport_activity(vp)
		var is_active_val: Variant = activity.get("is_active", true)
		var is_active: bool = is_active_val is bool and is_active_val
		var reason: String = _dict_str(activity, "reason", "active")

		var active_env: Environment = null
		var cam: Camera3D = vp.get_camera_3d()
		if is_instance_valid(cam) and is_instance_valid(cam.environment):
			active_env = cam.environment
		else:
			var w3d: World3D = vp.find_world_3d()
			if is_instance_valid(w3d) and is_instance_valid(w3d.environment):
				active_env = w3d.environment

		if not is_instance_valid(active_env):
			continue
		var feature_enabled: Variant = active_env.get(enabled_prop)
		if not (feature_enabled is bool and feature_enabled):
			continue

		var display_name: String = ""
		if vp == root_vp:
			var scene_title: String = (
				String(current_scene.name) if is_instance_valid(current_scene) else "root"
			)
			display_name = "Main Window [%s]" % scene_title
		else:
			display_name = "SubViewport [%s]" % str(vp.name)

		(
			results
			. append(
				{
					"name": display_name,
					"path": str(vp.get_path()),
					metric_key: active_env.get(metric_prop),
					"is_active": is_active,
					"reason": reason,
				}
			)
		)

	return results


## Formats a high-level Volumetric Clouds status summary banner for diagnostics reports.
func _format_clouds_summary_banner(records: Array[Dictionary]) -> String:
	var detail_lines: PackedStringArray = PackedStringArray()
	for rec: Dictionary in records:
		var is_active_val: Variant = rec.get("is_active", false)
		if is_active_val is bool and is_active_val and rec.has("max_step_count"):
			detail_lines.append("  └─ " + _format_cloud_record_workload(rec))

	return _format_feature_summary_banner("CLOUDS", "PASSES", records, detail_lines)


## Formats a single cloud compute record into a detailed workload breakdown line.
func _format_cloud_record_workload(rec: Dictionary) -> String:
	var name_str: String = _dict_str(rec, "name", "Clouds")
	var scene_str: String = _dict_str(rec, "owner_scene", "")
	var owner_tag: String = (
		("%s [%s]" % [name_str, scene_str]) if not scene_str.is_empty() else name_str
	)
	var res_div_val: Variant = rec.get("res_div", 2)
	var res_div: int = res_div_val if res_div_val is int else 2
	var steps_val: Variant = rec.get("max_step_count", 300.0)
	var steps: float = steps_val if steps_val is float else 300.0
	var light_val: Variant = rec.get("lighting_steps", 32.0)
	var light_steps: float = light_val if light_val is float else 32.0
	var shad_val: Variant = rec.get("shadow_steps", 0)
	var shad_steps: int = shad_val if shad_val is int else 0
	var dir_l_val: Variant = rec.get("dir_lights", 1)
	var dir_l: int = dir_l_val if dir_l_val is int else 1
	var pt_l_val: Variant = rec.get("point_lights", 0)
	var pt_l: int = pt_l_val if pt_l_val is int else 0
	var eff_val: Variant = rec.get("effectors", 0)
	var eff_c: int = eff_val if eff_val is int else 0
	var max_evals: int = int(steps * (1.0 + light_steps * float(maxi(dir_l, 1))))
	return (
		(
			"%s: Res 1/%d | %.0f March x %.0f Light steps (up to %d 3D noise taps/ray) "
			+ "| %d GroundShadow steps | %d Dir/%d Pt/%d Eff | 4-Pass RD"
		)
		% [owner_tag, res_div, steps, light_steps, max_evals, shad_steps, dir_l, pt_l, eff_c]
	)


## Builds a standardized telemetry dictionary for a [SunshineCloudsGD] compositor effect.
func _build_cloud_record(
	name_str: String,
	path_str: String,
	owner_scene: String,
	is_act: bool,
	reason: String,
	clouds_eff: SunshineCloudsGD
) -> Dictionary:
	var scale_idx: int = int(clouds_eff.resolution_scale)
	var res_div: int = int(pow(2.0, float(scale_idx)))
	return {
		"name": name_str,
		"path": path_str,
		"owner_scene": owner_scene,
		"is_active": is_act,
		"reason": reason,
		"resolution_scale": scale_idx,
		"res_div": res_div,
		"max_step_count": clouds_eff.max_step_count,
		"lighting_steps": clouds_eff.max_lighting_steps,
		"shadow_steps": clouds_eff.shadow_steps,
		"dir_lights": clouds_eff.directional_lights_data.size() >> 2,
		"point_lights": clouds_eff.point_lights_data.size() >> 1,
		"effectors": int(clouds_eff.point_effector_data.size()),
		"blur_power": clouds_eff.blur_power,
		"blur_quality": clouds_eff.blur_quality,
	}


## Resolves the nearest `.tscn` scene file basename or path owning a node.
func _resolve_node_scene_label(node: Node) -> String:
	var cur: Node = node
	while is_instance_valid(cur):
		if not cur.scene_file_path.is_empty():
			return cur.scene_file_path.get_file()
		cur = cur.get_parent()
	return ""


## Audits scene tree, viewports, and compositors for genuine active volumetric cloud passes.
func _audit_clouds_instances(
	p_sub_viewports: Array[SubViewport] = [], p_world_envs: Array[WorldEnvironment] = []
) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	if not is_inside_tree():
		return results
	var tree: SceneTree = get_tree()
	if not is_instance_valid(tree) or not is_instance_valid(tree.root):
		return results

	var root_vp: Window = tree.root
	var sub_viewports: Array[SubViewport] = p_sub_viewports
	var world_envs: Array[WorldEnvironment] = p_world_envs
	if sub_viewports.is_empty() and world_envs.is_empty():
		_collect_tree_audit_nodes(root_vp, sub_viewports, world_envs)

	var all_viewports: Array[Viewport] = [root_vp]
	for sub_vp: SubViewport in sub_viewports:
		all_viewports.append(sub_vp)

	var seen_effects: Array[CompositorEffect] = []

	for vp: Viewport in all_viewports:
		if not is_instance_valid(vp):
			continue

		var activity: Dictionary = _evaluate_viewport_activity(vp)
		var vp_active_val: Variant = activity.get("is_active", true)
		var vp_active: bool = vp_active_val is bool and vp_active_val
		var vp_reason: String = _dict_str(activity, "reason", "active")

		var cam: Camera3D = vp.get_camera_3d()
		if is_instance_valid(cam) and is_instance_valid(cam.compositor):
			for fx: CompositorEffect in cam.compositor.compositor_effects:
				if fx is SunshineCloudsGD and not seen_effects.has(fx):
					seen_effects.append(fx)
					var clouds_eff: SunshineCloudsGD = fx as SunshineCloudsGD
					var is_act: bool = vp_active and clouds_eff.enabled
					var reason: String = vp_reason
					if vp_active:
						reason = "active" if clouds_eff.enabled else "effect.enabled=false"
					results.append(
						_build_cloud_record(
							"Camera [%s] (%s)" % [cam.name, vp.name],
							str(cam.get_path()),
							_resolve_node_scene_label(cam),
							is_act,
							reason,
							clouds_eff
						)
					)

	for we: WorldEnvironment in world_envs:
		if not is_instance_valid(we) or not is_instance_valid(we.compositor):
			continue

		var is_in_dio: bool = we.find_parent("DioramaViewport") != null
		var we_active: bool = true
		var we_reason: String = "active"
		if is_in_dio:
			we_active = false
			we_reason = "inside diorama"

		for fx: CompositorEffect in we.compositor.compositor_effects:
			if fx is SunshineCloudsGD and not seen_effects.has(fx):
				seen_effects.append(fx)
				var clouds_eff: SunshineCloudsGD = fx as SunshineCloudsGD
				var is_act: bool = we_active and clouds_eff.enabled
				var reason: String = we_reason
				if we_active:
					reason = "active" if clouds_eff.enabled else "effect.enabled=false"
				results.append(
					_build_cloud_record(
						"WorldEnv [%s]" % we.name,
						str(we.get_path()),
						_resolve_node_scene_label(we),
						is_act,
						reason,
						clouds_eff
					)
				)

	var driver_nodes: Array[Node] = tree.get_nodes_in_group(GROUP_SUNSHINE_CLOUDS)
	for d_node: Node in driver_nodes:
		var driver: SunshineCloudsDriverGD = d_node as SunshineCloudsDriverGD
		if not is_instance_valid(driver) or not is_instance_valid(driver.clouds_resource):
			continue
		if not seen_effects.has(driver.clouds_resource):
			seen_effects.append(driver.clouds_resource)
			results.append(
				_build_cloud_record(
					"Driver [%s]" % driver.name,
					str(driver.get_path()),
					_resolve_node_scene_label(driver),
					false,
					"unattached to compositor",
					driver.clouds_resource
				)
			)

	return results


## Recursively collects active processing node count and visible mesh count in a single pass.
func _collect_branch_stats(node: Node) -> Vector2i:
	if not is_instance_valid(node):
		return Vector2i.ZERO
	var proc_count: int = 1 if (node.is_processing() or node.is_physics_processing()) else 0
	var mesh_count: int = 0
	if node is GeometryInstance3D:
		var geom: GeometryInstance3D = node as GeometryInstance3D
		if geom.is_visible_in_tree():
			mesh_count = 1
	for child: Node in node.get_children():
		var sub_stats: Vector2i = _collect_branch_stats(child)
		proc_count += sub_stats.x
		mesh_count += sub_stats.y
	return Vector2i(proc_count, mesh_count)


## Audits telemetry vectors and scene tree branches to identify exact root causes for frame drops.
func _audit_spike_root_causes(
	gpu_ms: float,
	cpu_script_ms: float,
	_cpu_prep_ms: float,
	primitives: int,
	draw_calls: int,
	clouds_records: Array[Dictionary],
	p_sub_viewports: Array[SubViewport] = []
) -> String:
	var lines: PackedStringArray = PackedStringArray()
	lines.append("[b][color=yellow]=== SPIKE ROOT CAUSE AUDIT ===[/color][/b]")

	var has_findings: bool = false
	var tree: SceneTree = get_tree() if is_inside_tree() else null

	var active_clouds: int = 0
	var cloud_details: PackedStringArray = PackedStringArray()
	for c_rec: Dictionary in clouds_records:
		var is_c_act: Variant = c_rec.get("is_active", false)
		if is_c_act is bool and is_c_act:
			active_clouds += 1
			if c_rec.has("max_step_count"):
				cloud_details.append("  └─ Culprit: " + _format_cloud_record_workload(c_rec))

	if active_clouds > 0 and gpu_ms > TARGET_FRAME_BUDGET_MS:
		has_findings = true
		lines.append(
			(
				(
					"[color=red]* [CLOUDS COMPUTE OVERLOAD][/color] %d Active Cloud Pass(es) "
					+ "consuming %.1f ms GPU. -> Reduce tier in Video settings."
				)
				% [active_clouds, gpu_ms]
			)
		)
		for c_line: String in cloud_details:
			lines.append("[color=yellow]%s[/color]" % c_line)

	if gpu_ms > 20.0 and cpu_script_ms > 20.0:
		has_findings = true
		(
			lines
			. append(
				(
					(
						"[color=yellow]* [VULKAN FENCE STALL][/color] CPU Script time (%.1f ms) is inflated "
						+ "waiting on GPU finish/swapchain."
					)
					% cpu_script_ms
				)
			)
		)

	if is_instance_valid(tree) and is_instance_valid(tree.root):
		var sub_viewports: Array[SubViewport] = p_sub_viewports
		if sub_viewports.is_empty():
			_collect_subviewports(tree.root, sub_viewports)
		var active_sub_names: PackedStringArray = PackedStringArray()
		for sub_vp: SubViewport in sub_viewports:
			if (
				not sub_vp.disable_3d
				and sub_vp.render_target_update_mode != SubViewport.UPDATE_DISABLED
			):
				var vp_scene: String = _resolve_node_scene_label(sub_vp)
				var vp_label: String = (
					("%s [%s]" % [sub_vp.name, vp_scene])
					if not vp_scene.is_empty()
					else str(sub_vp.name)
				)
				active_sub_names.append(vp_label)

		if active_sub_names.size() > 1:
			has_findings = true
			lines.append(
				(
					(
						"[color=red]* [SUBVIEWPORT RECURSION][/color] %d Active SubViewports (%s) "
						+ "rendering separate 3D passes."
					)
					% [active_sub_names.size(), ", ".join(active_sub_names)]
				)
			)

	var branch_proc_items: Array[Dictionary] = []
	var branch_mesh_items: Array[Dictionary] = []
	if is_instance_valid(tree) and is_instance_valid(tree.current_scene):
		for child: Node in tree.current_scene.get_children():
			var stats: Vector2i = _collect_branch_stats(child)
			var scene_tag: String = child.scene_file_path.get_file()
			var label_str: String = (
				("%s [%s]" % [child.name, scene_tag])
				if not scene_tag.is_empty()
				else str(child.name)
			)
			if stats.x > 0:
				branch_proc_items.append({"label": label_str, "count": stats.x})
			if stats.y > 0:
				branch_mesh_items.append({"label": label_str, "meshes": stats.y})

		branch_proc_items.sort_custom(
			func(a: Dictionary, b: Dictionary) -> bool:
				var a_c: Variant = a.get("count", 0)
				var b_c: Variant = b.get("count", 0)
				var a_val: int = a_c if a_c is int else 0
				var b_val: int = b_c if b_c is int else 0
				return a_val > b_val
		)
		branch_mesh_items.sort_custom(
			func(a: Dictionary, b: Dictionary) -> bool:
				var a_m: Variant = a.get("meshes", 0)
				var b_m: Variant = b.get("meshes", 0)
				var a_val: int = a_m if a_m is int else 0
				var b_val: int = b_m if b_m is int else 0
				return a_val > b_val
		)

	var top_mesh_strs: PackedStringArray = PackedStringArray()
	var max_mesh_show: int = mini(3, branch_mesh_items.size())
	for i: int in range(max_mesh_show):
		var m_item: Dictionary = branch_mesh_items[i]
		var lbl_str: String = _dict_str(m_item, "label", "")
		var raw_m: Variant = m_item.get("meshes", 0)
		var m_count: int = raw_m if raw_m is int else 0
		top_mesh_strs.append("%s (%d meshes)" % [lbl_str, m_count])
	var mesh_scene_suffix: String = (
		(" | Top scene branches: " + ", ".join(top_mesh_strs))
		if not top_mesh_strs.is_empty()
		else ""
	)

	if primitives > 200000 and gpu_ms > TARGET_FRAME_BUDGET_MS:
		has_findings = true
		lines.append(
			(
				(
					"[color=red]* [GEOMETRY OVERLOAD][/color] %d primitives in frame "
					+ "(Budget: < 150k, GPU %.1f ms). High-poly mesh / clipmap active%s"
				)
				% [primitives, gpu_ms, mesh_scene_suffix]
			)
		)
	elif primitives > 200000:
		lines.append(
			(
				"[color=gray]* Active geometry: %d primitives (GPU %.1f ms nominal)%s[/color]"
				% [primitives, gpu_ms, mesh_scene_suffix]
			)
		)
	elif primitives > 100000 and gpu_ms > TARGET_FRAME_BUDGET_MS:
		has_findings = true
		lines.append(
			(
				"[color=yellow]* [HIGH POLYGON COUNT][/color] %d primitives in frame%s"
				% [primitives, mesh_scene_suffix]
			)
		)

	if (
		draw_calls > 600
		and (gpu_ms > TARGET_FRAME_BUDGET_MS or cpu_script_ms > CPU_OVERLOAD_THRESHOLD_MS)
	):
		has_findings = true
		(
			lines
			. append(
				(
					(
						"[color=red]* [DRAW CALL OVERLOAD][/color] %d draw calls in frame (Budget: < 600). "
						+ "Check unbatched meshes / lights%s"
					)
					% [draw_calls, mesh_scene_suffix]
				)
			)
		)

	if not branch_proc_items.is_empty():
		var top_strs: PackedStringArray = PackedStringArray()
		var max_show: int = mini(3, branch_proc_items.size())
		for i: int in range(max_show):
			var item: Dictionary = branch_proc_items[i]
			var lbl_str: String = _dict_str(item, "label", "")
			var raw_c: Variant = item.get("count", 0)
			var node_count: int = raw_c if raw_c is int else 0
			top_strs.append("%s (%d nodes)" % [lbl_str, node_count])

		if cpu_script_ms > CPU_OVERLOAD_THRESHOLD_MS and gpu_ms <= 20.0:
			has_findings = true
			lines.append(
				(
					"[color=red]* [CPU SCRIPT HOGS][/color] (%.1f ms CPU) Top scene branches: %s"
					% [cpu_script_ms, ", ".join(top_strs)]
				)
			)
		else:
			lines.append(
				"[color=gray]* Active processing branches: %s[/color]" % ", ".join(top_strs)
			)

	if not has_findings:
		lines.append(
			"[color=green]* All telemetry channels nominal (within 16.6ms budget).[/color]"
		)

	return "\n".join(lines)


## Generates hierarchical breakdown of active [SubViewport] nodes.
func _build_pipeline_report() -> String:
	var root_vp: Window = get_tree().root
	var sub_viewports: Array[SubViewport] = []
	var world_envs: Array[WorldEnvironment] = []
	_collect_tree_audit_nodes(root_vp, sub_viewports, world_envs)

	var sdfgi_records: Array[Dictionary] = _audit_environment_feature_instances(
		&"sdfgi_enabled", "cascades", &"sdfgi_cascades", sub_viewports
	)
	var sdfgi_banner: String = _format_feature_summary_banner("SDFGI", "CASCADES", sdfgi_records)
	var fog_records: Array[Dictionary] = _audit_environment_feature_instances(
		&"volumetric_fog_enabled", "density", &"volumetric_fog_density", sub_viewports
	)
	var fog_banner: String = _format_feature_summary_banner("V-FOG", "FROXELS", fog_records)
	var clouds_records: Array[Dictionary] = _audit_clouds_instances(sub_viewports, world_envs)
	var clouds_banner: String = _format_clouds_summary_banner(clouds_records)

	var text: String = (
		sdfgi_banner
		+ fog_banner
		+ clouds_banner
		+ "\n[b][color=yellow]=== VIEWPORT & RENDER PIPELINE ===[/color][/b]\n"
	)
	var root_effects: PackedStringArray = _detect_viewport_environment_effects(root_vp)
	var root_effects_str: String = _format_effects_bbcode(root_effects)
	text += (
		"* %s (Root Window: %dx%d)\n  └─ Effects: %s\n\n"
		% [str(root_vp.name), root_vp.size.x, root_vp.size.y, root_effects_str]
	)

	text += "[b][color=yellow]=== ACTIVE SUBVIEWPORTS ===[/color][/b]\n"

	if sub_viewports.is_empty():
		text += "[color=gray]  No active SubViewports found in tree.[/color]\n"
	else:
		for vp: SubViewport in sub_viewports:
			var mode_idx: int = int(vp.render_target_update_mode)
			var mode_str: String = UPDATE_MODE_LABELS.get(mode_idx, "[color=red]ALWAYS[/color]")

			var vp_rid: RID = vp.get_viewport_rid()
			var sub_gpu_ms: float = RenderingServer.viewport_get_measured_render_time_gpu(vp_rid)
			var vp_effects: PackedStringArray = _detect_viewport_environment_effects(vp)
			var vp_effects_str: String = _format_effects_bbcode(vp_effects)

			var fmt: String = (
				"* %s (%dx%d) -> Mode: %s | GPU: %.2f ms\n"
				+ "  ├─ Path: [color=cyan]%s[/color]\n  └─ Effects: %s\n"
			)
			text += (
				fmt
				% [
					str(vp.name),
					vp.size.x,
					vp.size.y,
					mode_str,
					sub_gpu_ms,
					str(vp.get_path()),
					vp_effects_str,
				]
			)

	text += "\n[b][color=yellow]=== SDFGI INSTANCE AUDIT ===[/color][/b]\n"
	if sdfgi_records.is_empty():
		text += "[color=gray]  No SDFGI-enabled environments detected in tree.[/color]\n"
	else:
		for rec: Dictionary in sdfgi_records:
			var name_str: String = _dict_str(rec, "name", "Unknown")
			var is_act_val: Variant = rec.get("is_active", false)
			var is_act: bool = is_act_val is bool and is_act_val
			var reason_str: String = _dict_str(rec, "reason", "asleep")
			var status_badge: String = (
				"[color=green][ACTIVE COMPUTE][/color]"
				if is_act
				else ("[color=yellow][DORMANT: %s][/color]" % reason_str)
			)
			var cascades_val: Variant = rec.get("cascades", 0)
			var cascades: int = cascades_val if cascades_val is int else 0
			var path_str: String = _dict_str(rec, "path", "")
			text += (
				"* %s -> %s | %d Cascades\n  └─ Path: [color=cyan]%s[/color]\n"
				% [name_str, status_badge, cascades, path_str]
			)

	text += "\n[b][color=yellow]=== VOLUMETRIC FOG INSTANCE AUDIT ===[/color][/b]\n"
	if fog_records.is_empty():
		text += "[color=gray]  No Volumetric Fog environments detected in tree.[/color]\n"
	else:
		for rec: Dictionary in fog_records:
			var name_str: String = _dict_str(rec, "name", "Unknown")
			var is_act_val: Variant = rec.get("is_active", false)
			var is_act: bool = is_act_val is bool and is_act_val
			var reason_str: String = _dict_str(rec, "reason", "asleep")
			var status_badge: String = (
				"[color=green][ACTIVE COMPUTE][/color]"
				if is_act
				else ("[color=yellow][DORMANT: %s][/color]" % reason_str)
			)
			var density_val: Variant = rec.get("density", 0.0)
			var density: float = density_val if density_val is float else 0.0
			var path_str: String = _dict_str(rec, "path", "")
			text += (
				"* %s -> %s | Density: %.4f\n  └─ Path: [color=cyan]%s[/color]\n"
				% [name_str, status_badge, density, path_str]
			)

	text += "\n[b][color=yellow]=== VOLUMETRIC CLOUDS INSTANCE AUDIT ===[/color][/b]\n"
	if clouds_records.is_empty():
		text += "[color=gray]  No Volumetric Clouds effects detected in tree.[/color]\n"
	else:
		for rec: Dictionary in clouds_records:
			var name_str: String = _dict_str(rec, "name", "Unknown")
			var is_act_val: Variant = rec.get("is_active", false)
			var is_act: bool = is_act_val is bool and is_act_val
			var reason_str: String = _dict_str(rec, "reason", "asleep")
			var status_badge: String = (
				"[color=green][ACTIVE COMPUTE][/color]"
				if is_act
				else ("[color=yellow][DORMANT: %s][/color]" % reason_str)
			)
			var path_str: String = _dict_str(rec, "path", "")
			var workload_str: String = _format_cloud_record_workload(rec)
			text += (
				"* %s -> %s\n  ├─ Load: %s\n  └─ Path: [color=cyan]%s[/color]\n"
				% [name_str, status_badge, workload_str, path_str]
			)

	return text


## Extracts a typed [String] value from [param rec] or returns [param fallback].
func _dict_str(rec: Dictionary, key: String, fallback: String) -> String:
	var raw_val: Variant = rec.get(key, fallback)
	return raw_val if raw_val is String else fallback


## Recursively collects all [SubViewport] and [WorldEnvironment] nodes in a single pass.
func _collect_tree_audit_nodes(
	current_node: Node, out_viewports: Array[SubViewport], out_world_envs: Array[WorldEnvironment]
) -> void:
	if current_node is SubViewport:
		out_viewports.append(current_node as SubViewport)
	elif current_node is WorldEnvironment:
		out_world_envs.append(current_node as WorldEnvironment)

	for child: Node in current_node.get_children(true):
		_collect_tree_audit_nodes(child, out_viewports, out_world_envs)


## Recursively collects all [SubViewport] instances inside a parent node.
func _collect_subviewports(current_node: Node, out_viewports: Array[SubViewport]) -> void:
	if current_node is SubViewport:
		out_viewports.append(current_node as SubViewport)

	for child: Node in current_node.get_children(true):
		_collect_subviewports(child, out_viewports)


## Triggers geometry scan when user clicks the audit button.
func _on_scan_geometry_pressed() -> void:
	scan_scene_geometry()


## Triggers orphan node scan when user clicks the scan orphans button.
func _on_scan_orphans_pressed() -> void:
	scan_orphan_nodes()


## Dumps full diagnostic and orphan reports to stdout.
func _on_dump_audit_pressed() -> void:
	scan_scene_geometry()
	print(_build_performance_report())
	print(_build_pipeline_report())
	if is_instance_valid(survey_label):
		print(_cached_branch_survey)
	Node.print_orphan_nodes()


## Toggles rendering cull mask to isolate Layer 1 (Environment) vs all layers.
func _on_live_isolator_pressed() -> void:
	_is_isolating_layers = not _is_isolating_layers
	var cam: Camera3D = get_viewport().get_camera_3d()
	if is_instance_valid(cam):
		cam.cull_mask = 1 if _is_isolating_layers else 0xFFFFF
	sync_toggle_button_labels()


## Toggles diorama mode hiding background nodes outside Player and Environment.
func _on_diorama_pressed() -> void:
	_is_diorama_active = not _is_diorama_active
	var current_scene: Node = get_tree().current_scene
	if is_instance_valid(current_scene):
		for child: Node in current_scene.get_children():
			if child is Node3D and child.name != NODE_PLAYER and child.name != NODE_ENVIRONMENT:
				var node_3d: Node3D = child as Node3D
				node_3d.visible = not _is_diorama_active
	sync_toggle_button_labels()


## Executes a 1-shot VRAM history buffer and cloud compute storage flush.
func _on_flush_buffers_pressed() -> void:
	var lines: PackedStringArray = PackedStringArray()
	lines.append("[b][color=yellow]=== VRAM & TEMPORAL BUFFER FLUSH ===[/color][/b]")
	_flush_render_and_cloud_buffers(lines)
	_cached_branch_survey = "\n".join(lines) + "\n"
	_apply_survey_to_ui()


## Toggles Volumetric Clouds compositor pass independently.
func _on_clouds_toggled() -> void:
	var clouds_fx: CompositorEffect = _find_clouds_compositor_effect()
	var target_state: bool = not clouds_fx.enabled if is_instance_valid(clouds_fx) else false
	var lines: PackedStringArray = PackedStringArray()
	lines.append("[b][color=yellow]=== VOLUMETRIC CLOUDS TRIAGE ===[/color][/b]")
	_set_clouds_compositor_state(target_state, lines)
	_cached_branch_survey = "\n".join(lines) + "\n"
	_apply_survey_to_ui()
	sync_toggle_button_labels()
	_refresh_diagnostics_display()


## Toggles Ocean, Water, and GPUParticles3D visibility independently.
func _on_water_fx_toggled() -> void:
	var restore_active: bool = _are_water_particles_muted
	var lines: PackedStringArray = PackedStringArray()
	lines.append("[b][color=yellow]=== WATER & GPU PARTICLES TRIAGE ===[/color][/b]")
	_set_water_and_particles_state(restore_active, lines)
	_cached_branch_survey = "\n".join(lines) + "\n"
	_apply_survey_to_ui()
	sync_toggle_button_labels()


## Toggles ScreenEffectsManager fullscreen post-process overlays independently.
func _on_overlays_toggled() -> void:
	var fx_mgr: Control = _resolve_screen_effects_manager()
	var target_state: bool = not fx_mgr.visible if is_instance_valid(fx_mgr) else false
	var lines: PackedStringArray = PackedStringArray()
	lines.append("[b][color=yellow]=== FULLSCREEN OVERLAYS TRIAGE ===[/color][/b]")
	_set_screen_effects_state(target_state, lines)
	_cached_branch_survey = "\n".join(lines) + "\n"
	_apply_survey_to_ui()
	sync_toggle_button_labels()


## Forces reallocation of viewport history buffers and cloud compute textures.
func _flush_render_and_cloud_buffers(lines: PackedStringArray) -> void:
	lines.append("[color=cyan]Flushing VRAM History & Cloud Compute Buffers...[/color]")

	var clouds_fx: CompositorEffect = _find_clouds_compositor_effect()
	if is_instance_valid(clouds_fx):
		clouds_fx.set(PROP_IGNORE_ACCUM, true)
		if clouds_fx.has_method(METHOD_REFRESH_COMPUTE):
			clouds_fx.call(METHOD_REFRESH_COMPUTE)
		lines.append("  |- SunshineCloudsGD: Reallocated compute storage RIDs.")
	else:
		lines.append("  |- SunshineCloudsGD: No active compositor found.")

	var vp: Viewport = get_viewport()
	var orig_taa: bool = vp.use_taa
	var orig_scale: float = vp.scaling_3d_scale
	vp.use_taa = false
	vp.scaling_3d_scale = clampf(orig_scale - 0.01, 0.5, 1.0)
	lines.append("  |- Viewport Buffers: Triggered 1-frame scale jitter & TAA reset.")
	lines.append(
		"  [i]If diagonal streaks vanished, temporal history NaN poisoning was the cause![/i]"
	)

	await get_tree().process_frame
	if is_instance_valid(vp):
		vp.scaling_3d_scale = orig_scale
		vp.use_taa = orig_taa


## Enables or disables the SunshineCloudsGD [CompositorEffect] at runtime.
func _set_clouds_compositor_state(is_active: bool, lines: PackedStringArray) -> void:
	var clouds_fx: CompositorEffect = _find_clouds_compositor_effect()
	if is_instance_valid(clouds_fx):
		clouds_fx.enabled = is_active
		if is_active and clouds_fx.has_method(METHOD_REFRESH_COMPUTE):
			clouds_fx.call(METHOD_REFRESH_COMPUTE)
		var status: String = "ENABLED" if is_active else "DISABLED"
		lines.append("  |- SunshineCloudsGD Compositor: [b]%s[/b]" % status)
	else:
		lines.append("  |- SunshineCloudsGD Compositor: Not present in scene.")


## Hides or restores ocean meshes, water bodies, and GPU splash particles.
func _set_water_and_particles_state(is_active: bool, lines: PackedStringArray) -> void:
	if is_active:
		var restored_count: int = 0
		for node: Node3D in _triage_muted_nodes:
			if is_instance_valid(node):
				node.visible = true
				restored_count += 1
		_triage_muted_nodes.clear()
		_are_water_particles_muted = false
		lines.append("  |- Ocean / Water / Particles: Restored %d nodes." % restored_count)
		return

	_triage_muted_nodes.clear()
	var current_scene: Node = get_tree().current_scene
	if not is_instance_valid(current_scene):
		return

	var stack: Array[Node] = [current_scene]
	while not stack.is_empty():
		var curr: Node = stack.pop_back()
		if curr is Node3D:
			var n3d: Node3D = curr as Node3D
			var n_low: String = str(n3d.name).to_lower()
			var is_suspect: bool = "ocean" in n_low or "water" in n_low or n3d is GPUParticles3D
			if is_suspect and n3d.visible:
				n3d.visible = false
				_triage_muted_nodes.append(n3d)
		for child: Node in curr.get_children():
			stack.append(child)

	_are_water_particles_muted = true
	lines.append(
		(
			"  |- Ocean / Water / GPUParticles3D: Muted [b]%d[/b] visible nodes."
			% _triage_muted_nodes.size()
		)
	)


## Resolves the active [ScreenEffectsManager] control node in the scene tree.
func _resolve_screen_effects_manager() -> Control:
	var group_fx: Node = get_tree().get_first_node_in_group(GROUP_SCREEN_EFFECTS)
	if group_fx is Control:
		return group_fx as Control

	var parent_node: Node = get_parent()
	if is_instance_valid(parent_node):
		var sibling_fx: Node = parent_node.get_node_or_null("ScreenEffectsManager")
		if sibling_fx is Control:
			return sibling_fx as Control

	var root_vp: Window = get_tree().root
	var direct_fx: Node = root_vp.get_node_or_null("ScreenEffectsManager")
	if direct_fx is Control:
		return direct_fx as Control

	return null


## Toggles visibility on the [ScreenEffectsManager] fullscreen overlay node.
func _set_screen_effects_state(is_active: bool, lines: PackedStringArray) -> void:
	var fx_mgr: Control = _resolve_screen_effects_manager()
	if is_instance_valid(fx_mgr):
		fx_mgr.visible = is_active
		var status: String = "VISIBLE" if is_active else "MUTED"
		lines.append("  |- ScreenEffectsManager Overlays: [b]%s[/b]" % status)
	else:
		lines.append("  |- ScreenEffectsManager: Node not found.")


## Locates the active SunshineCloudsGD [CompositorEffect] in the scene.
func _find_clouds_compositor_effect() -> CompositorEffect:
	var vp: Viewport = get_viewport()
	var cam: Camera3D = vp.get_camera_3d()
	if is_instance_valid(cam) and is_instance_valid(cam.compositor):
		for fx: CompositorEffect in cam.compositor.compositor_effects:
			if fx is SunshineCloudsGD:
				return fx

	var current_scene: Node = get_tree().current_scene
	if is_instance_valid(current_scene):
		var world_env: WorldEnvironment = _resolve_world_environment(current_scene)
		if is_instance_valid(world_env) and is_instance_valid(world_env.compositor):
			for fx: CompositorEffect in world_env.compositor.compositor_effects:
				if fx is SunshineCloudsGD:
					return fx

	return null


## Resolves [WorldEnvironment] from scene root without recursive searches.
func _resolve_world_environment(scene_root: Node) -> WorldEnvironment:
	if scene_root is WorldEnvironment:
		return scene_root as WorldEnvironment

	var direct_env: Node = scene_root.get_node_or_null("WorldEnvironment")
	if direct_env is WorldEnvironment:
		return direct_env as WorldEnvironment

	for child: Node in scene_root.get_children():
		if child is WorldEnvironment:
			return child as WorldEnvironment

	return null


## Finds the active [Environment] on camera, world, or WorldEnvironment node.
func _get_active_environment() -> Environment:
	var vp: Viewport = get_viewport()
	var cam: Camera3D = vp.get_camera_3d()
	if is_instance_valid(cam) and is_instance_valid(cam.environment):
		return cam.environment

	var world_3d: World3D = vp.find_world_3d()
	if is_instance_valid(world_3d) and is_instance_valid(world_3d.environment):
		return world_3d.environment

	var current_scene: Node = get_tree().current_scene
	if is_instance_valid(current_scene):
		var world_env: WorldEnvironment = _resolve_world_environment(current_scene)
		if is_instance_valid(world_env) and is_instance_valid(world_env.environment):
			return world_env.environment

	return null


## Checks if any child [Light3D] node currently casts shadows.
func _are_any_shadows_enabled(root_node: Node) -> bool:
	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var curr: Node = stack.pop_back()
		if curr is Light3D:
			var light_node: Light3D = curr as Light3D
			if light_node.shadow_enabled:
				return true
		for child: Node in curr.get_children():
			stack.append(child)
	return false


## Synchronizes button text states with active environment and isolation settings.
func sync_toggle_button_labels() -> void:
	var env: Environment = _get_active_environment()

	if is_instance_valid(sdfgi_toggle_button):
		var records: Array[Dictionary] = _audit_environment_feature_instances(
			&"sdfgi_enabled", "cascades", &"sdfgi_cascades"
		)
		var active_count: int = 0
		for rec: Dictionary in records:
			var is_active_val: Variant = rec.get("is_active", false)
			if is_active_val is bool and is_active_val:
				active_count += 1

		if active_count > 1:
			sdfgi_toggle_button.text = "SDFGI (%d ACTIVE!)" % active_count
		elif active_count == 1:
			sdfgi_toggle_button.text = "SDFGI on"
		else:
			var is_sdfgi: bool = env.sdfgi_enabled if is_instance_valid(env) else false
			sdfgi_toggle_button.text = "SDFGI %s" % ("on" if is_sdfgi else "off")

	if is_instance_valid(fog_toggle_button):
		var fog_records: Array[Dictionary] = _audit_environment_feature_instances(
			&"volumetric_fog_enabled", "density", &"volumetric_fog_density"
		)
		var fog_active_count: int = 0
		for rec: Dictionary in fog_records:
			var is_active_val: Variant = rec.get("is_active", false)
			if is_active_val is bool and is_active_val:
				fog_active_count += 1

		if fog_active_count > 1:
			fog_toggle_button.text = "Fog (%d ACTIVE!)" % fog_active_count
		elif fog_active_count == 1:
			fog_toggle_button.text = "Fog on"
		else:
			var is_fog: bool = false
			if is_instance_valid(env):
				is_fog = env.fog_enabled or env.volumetric_fog_enabled
			fog_toggle_button.text = "Fog %s" % ("on" if is_fog else "off")

	if is_instance_valid(shadows_toggle_button):
		var curr_scene: Node = get_tree().current_scene
		var has_shadows: bool = (
			_are_any_shadows_enabled(curr_scene) if is_instance_valid(curr_scene) else false
		)
		shadows_toggle_button.text = "Shadows %s" % ("on" if has_shadows else "off")

	if is_instance_valid(clouds_toggle_button):
		var clouds_fx: CompositorEffect = _find_clouds_compositor_effect()
		var clouds_on: bool = clouds_fx.enabled if is_instance_valid(clouds_fx) else false
		clouds_toggle_button.text = "Clouds %s" % ("on" if clouds_on else "off")

	if is_instance_valid(water_fx_toggle_button):
		water_fx_toggle_button.text = (
			"Water/FX %s" % ("off" if _are_water_particles_muted else "on")
		)

	if is_instance_valid(overlays_toggle_button):
		var fx_mgr: Control = _resolve_screen_effects_manager()
		var fx_on: bool = fx_mgr.visible if is_instance_valid(fx_mgr) else false
		overlays_toggle_button.text = "Overlays %s" % ("on" if fx_on else "off")

	if is_instance_valid(diorama_button):
		diorama_button.text = "Diorama %s" % ("ON" if _is_diorama_active else "off")

	if is_instance_valid(live_isolator_button):
		live_isolator_button.text = (
			"Live Isolator %s" % ("ON (L1)" if _is_isolating_layers else "off")
		)


## Toggles shadow casting across all scene lights.
func _on_shadows_toggled() -> void:
	var current_scene: Node = get_tree().current_scene
	if not is_instance_valid(current_scene):
		return

	var any_shadows_active: bool = _are_any_shadows_enabled(current_scene)
	var target_state: bool = not any_shadows_active
	var stack: Array[Node] = [current_scene]

	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is Light3D:
			var light_node: Light3D = node as Light3D
			light_node.shadow_enabled = target_state
		for child: Node in node.get_children():
			stack.append(child)

	sync_toggle_button_labels()
	_refresh_diagnostics_display()


## Toggles signed distance field global illumination on the environment.
func _on_sdfgi_toggled() -> void:
	var env: Environment = _get_active_environment()
	if not is_instance_valid(env):
		if is_instance_valid(sdfgi_toggle_button):
			sdfgi_toggle_button.text = "SDFGI off"
		return

	env.sdfgi_enabled = not env.sdfgi_enabled
	sync_toggle_button_labels()
	_refresh_diagnostics_display()


## Toggles distance fog and volumetric fog on the active environment.
func _on_fog_toggled() -> void:
	var env: Environment = _get_active_environment()
	if not is_instance_valid(env):
		if is_instance_valid(fog_toggle_button):
			fog_toggle_button.text = "Fog off"
		return

	var new_state: bool = not (env.fog_enabled or env.volumetric_fog_enabled)
	env.fog_enabled = new_state
	env.volumetric_fog_enabled = new_state
	sync_toggle_button_labels()
	_refresh_diagnostics_display()


## Cycles viewport debug modes between wireframe, overdraw, and unshaded.
func cycle_debug_draw_mode() -> void:
	var vp: Viewport = get_viewport()
	match vp.debug_draw:
		Viewport.DEBUG_DRAW_DISABLED:
			vp.debug_draw = Viewport.DEBUG_DRAW_OVERDRAW
		Viewport.DEBUG_DRAW_OVERDRAW:
			vp.debug_draw = Viewport.DEBUG_DRAW_UNSHADED
		Viewport.DEBUG_DRAW_UNSHADED:
			vp.debug_draw = Viewport.DEBUG_DRAW_WIREFRAME
		_:
			vp.debug_draw = Viewport.DEBUG_DRAW_DISABLED
