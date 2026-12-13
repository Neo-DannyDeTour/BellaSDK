## On-screen developer metrics overlay for diagnosing performance bottlenecks.
class_name DevMetricsPanel
extends PanelContainer

## Number of frames stored for rolling average calculations.
const HISTORY_NUM_FRAMES: int = 150

## Throttle interval in seconds (5 Hz) preventing per-frame BBCode parsing.
const METRICS_UPDATE_INTERVAL: float = 0.2

## Target frame time budget for 60 FPS in milliseconds.
const TARGET_FRAME_BUDGET_MS: float = 16.67

@export_category("Dev Metrics")
## Toggles whether the metrics system actively calculates values.
@export var is_enabled: bool = true

## Reference to the main [CharacterBody3D] player for state tracking.
var player: CharacterBody3D

## Timestamp of the previous frame in microseconds.
var _last_tick: int = 0

## Accumulation timer throttling RichTextLabel table updates.
var _update_timer: float = 0.0

## Pre-allocated circular ring buffer for total frame delta times.
var _total_history: Array[float] = []

## Pre-allocated circular ring buffer for main-thread CPU frame times.
var _cpu_history: Array[float] = []

## Pre-allocated circular ring buffer for GPU frame times.
var _gpu_history: Array[float] = []

## Current circular buffer head write index.
var _ring_index: int = 0

## Total count of recorded frames capped at [constant HISTORY_NUM_FRAMES].
var _samples_count: int = 0

## Rolling sum of total frame delta times.
var _total_sum: float = 0.0

## Rolling sum of CPU frame times.
var _cpu_sum: float = 0.0

## Rolling sum of GPU frame times.
var _gpu_sum: float = 0.0

## Cached hardware strings to prevent recreating strings every frame.
var _hardware_info_str: String = ""

## Cached static graphics settings strings.
var _settings_info_static_str: String = ""

## The UI text label used to display metrics.
@onready var metrics_label: RichTextLabel = $MetricsLabel


## Initializes hardware info and configures rendering measurements.
func _ready() -> void:
	print("DevMetricsPanel: Initializing and caching hardware info.")
	visible = false

	var player_node: Node = get_tree().get_first_node_in_group(&"player")
	if player_node is CharacterBody3D:
		player = player_node

	metrics_label.bbcode_enabled = true
	metrics_label.add_theme_color_override(&"font_outline_color", Color.BLACK)
	metrics_label.add_theme_constant_override(&"outline_size", 4)

	var vp_rid: RID = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp_rid, true)

	_init_ring_buffers()
	_cache_hardware_info()
	_cache_static_settings_info()
	set_process(false)


## Samples frametimes per frame and updates HUD at a throttled rate.
func _process(delta: float) -> void:
	if not visible or not player:
		return

	_update_frametime_history()

	_update_timer += delta
	if _update_timer >= METRICS_UPDATE_INTERVAL:
		_update_timer = 0.0
		_render_metrics_text()


## Toggles the visual state of the metrics panel on and off.
func toggle_window() -> void:
	visible = not visible
	set_process(visible)
	print("DevMetricsPanel: Visibility toggled to ", visible)


## Pre-allocates circular ring buffers with zeroes to avoid runtime allocations.
func _init_ring_buffers() -> void:
	_total_history.resize(HISTORY_NUM_FRAMES)
	_cpu_history.resize(HISTORY_NUM_FRAMES)
	_gpu_history.resize(HISTORY_NUM_FRAMES)
	for i: int in range(HISTORY_NUM_FRAMES):
		_total_history[i] = 0.0
		_cpu_history[i] = 0.0
		_gpu_history[i] = 0.0


## Assembles BBCode table strings and updates the HUD label.
func _render_metrics_text() -> void:
	var fps: float = Engine.get_frames_per_second()
	var vel: Vector3 = player.velocity
	var speed: float = vel.length()

	var fps_color: String = "green"
	if fps < 30.0:
		fps_color = "red"
	elif fps < 60.0:
		fps_color = "yellow"

	var current_input: Vector2 = GestureInputManager.get_vector(
		&"left", &"right", &"forward", &"backward"
	)
	var is_pressing_keys: bool = current_input.length() > 0.1

	var state: String = "UNKNOWN"
	var raw_sys_menu: Variant = player.get(&"system_menu")
	var sys_menu: Object = raw_sys_menu if raw_sys_menu is Object else null
	var raw_fsm: Variant = player.get(&"state_machine")
	var fsm: Object = raw_fsm if raw_fsm is Object else null

	if is_instance_valid(sys_menu) and sys_menu.get(&"flying"):
		state = "NOCLIP"
	elif is_instance_valid(fsm) and fsm.get(&"current_state"):
		var raw_fsm_state: Variant = fsm.get(&"current_state")
		var fsm_state: Object = raw_fsm_state if raw_fsm_state is Object else null
		if is_instance_valid(fsm_state):
			state = str(fsm_state.get(&"name")).to_upper()
			if state == "GROUND":
				var raw_loco: Variant = player.get(&"locomotion_component")
				var loco: Object = raw_loco if raw_loco is Object else null
				if is_instance_valid(loco):
					if loco.get(&"crouching"):
						state = "CROUCH WALKING" if is_pressing_keys else "CROUCH IDLE"
					elif loco.get(&"sprint_active"):
						state = "SPRINTING"
					elif is_pressing_keys:
						state = "WALKING"
					else:
						state = "IDLE"

	var cpu_process_ms: float = Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	var physics_process_ms: float = (
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
	)
	var nav_process_ms: float = (
		Performance.get_monitor(Performance.TIME_NAVIGATION_PROCESS) * 1000.0
	)

	var static_mem: int = OS.get_static_memory_usage()
	var vram_total: int = int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))
	var texture_mem: int = int(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED))
	var buffer_mem: int = int(Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED))
	var draw_calls: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var objects: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))
	var primitives: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	var node_count: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var orphan_count: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

	var flashlight_str: String = "OFF"
	var raw_f_ctrl: Variant = player.get(&"flashlight_controller")
	var f_ctrl: Object = raw_f_ctrl if raw_f_ctrl is Object else null
	if is_instance_valid(f_ctrl):
		var raw_fl: Variant = f_ctrl.get(&"flashlight")
		var fl: CanvasItem = raw_fl if raw_fl is CanvasItem else null
		if is_instance_valid(fl) and fl.visible:
			flashlight_str = "ON"

	var weapon_str: String = "NONE"
	var weapon_holder: Node = player.get_node_or_null("%WeaponHolder")
	if weapon_holder and weapon_holder.get_child_count() > 0:
		weapon_str = weapon_holder.get_child(0).name

	var text: String = ""
	text += "[color=%s][b]%d FPS[/b][/color]\n\n" % [fps_color, int(fps)]

	text += "[table=5]\n"
	text += "[cell][/cell][cell] [color=gray]Average[/color] [/cell]"
	text += "[cell] [color=gray]p99 (1% Low)[/color] [/cell]"
	text += "[cell] [color=gray]Worst[/color] [/cell][cell] [color=gray]Last[/color] [/cell]\n"

	text += _format_metric_row("CPU (Main):", _cpu_sum, _cpu_history)
	text += _format_metric_row("GPU:", _gpu_sum, _gpu_history)
	text += _format_metric_row("Frame Total:", _total_sum, _total_history)
	text += _format_headroom_row()
	text += "[/table]\n"

	text += "[color=gray]" + _hardware_info_str + _settings_info_static_str
	text += _get_dynamic_settings_string() + "[/color]\n"

	text += "[color=gray]--- CPU PROCESS TIMING ---[/color]\n"
	text += "Process (Idle): %.2f ms\n" % cpu_process_ms
	text += "Physics Process: %.2f ms\n" % physics_process_ms
	text += "Navigation Process: %.2f ms\n" % nav_process_ms

	text += "\n[color=gray]--- MEMORY & RENDERING ---[/color]\n"
	text += "RAM: %s\n" % String.humanize_size(static_mem)
	text += "VRAM (Total): %s\n" % String.humanize_size(vram_total)
	text += "  ├ Texture: %s\n" % String.humanize_size(texture_mem)
	text += "  └ Buffers: %s\n" % String.humanize_size(buffer_mem)
	text += "Draw Calls: %d\n" % draw_calls
	text += "Objects: %d\n" % objects
	text += "Primitives: %d\n" % primitives

	var orphan_color: String = "white" if orphan_count == 0 else "red"
	text += "\n[color=gray]--- NODES & ORPHANS ---[/color]\n"
	text += (
		"Active Nodes: %d | Orphans: [color=%s]%d[/color]\n"
		% [node_count, orphan_color, orphan_count]
	)

	text += "\n[color=gray]--- PLAYER STATE ---[/color]\n"
	text += "STATE: %s\n" % state
	text += "WEAPON: %s\n" % weapon_str
	text += "SPEED: %.2f m/s\n" % speed
	text += (
		"POS: (%.2f, %.2f, %.2f)\n"
		% [player.global_position.x, player.global_position.y, player.global_position.z]
	)
	text += "GROUNDED: %s\n" % ("YES" if player.is_on_floor() else "NO")
	text += "FLASHLIGHT: %s\n" % flashlight_str

	metrics_label.text = text


## Samples frame times from [RenderingServer] and updates ring buffers.
func _update_frametime_history() -> void:
	var current_tick: int = Time.get_ticks_usec()
	var frametime_total: float = (current_tick - _last_tick) * 0.001
	_last_tick = current_tick

	var vp_rid: RID = get_viewport().get_viewport_rid()
	var frame_setup: float = RenderingServer.get_frame_setup_time_cpu()
	var render_cpu: float = RenderingServer.viewport_get_measured_render_time_cpu(vp_rid)
	var proc_script: float = Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	var proc_phys: float = Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0

	var vsync_on: bool = DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED
	var frametime_cpu: float = 0.0
	if vsync_on or Engine.max_fps > 0:
		frametime_cpu = proc_phys + frame_setup + render_cpu
	else:
		frametime_cpu = proc_script + proc_phys + frame_setup + render_cpu

	var frametime_gpu: float = RenderingServer.viewport_get_measured_render_time_gpu(vp_rid)

	if _samples_count < HISTORY_NUM_FRAMES:
		_samples_count += 1
	else:
		_total_sum -= _total_history[_ring_index]
		_cpu_sum -= _cpu_history[_ring_index]
		_gpu_sum -= _gpu_history[_ring_index]

	_total_history[_ring_index] = frametime_total
	_cpu_history[_ring_index] = frametime_cpu
	_gpu_history[_ring_index] = frametime_gpu

	_total_sum += frametime_total
	_cpu_sum += frametime_cpu
	_gpu_sum += frametime_gpu

	_ring_index = (_ring_index + 1) % HISTORY_NUM_FRAMES


## Formats a metric category into a clean BBCode table row string.
func _format_metric_row(title: String, sum_val: float, history: Array[float]) -> String:
	if _samples_count == 0:
		return ""

	var avg_val: float = sum_val / float(_samples_count)
	var active_samples: Array[float] = history.slice(0, _samples_count)
	active_samples.sort()

	var p99_idx: int = mini(roundi(_samples_count * 0.99), _samples_count - 1)
	var p99_val: float = active_samples[p99_idx]
	var max_val: float = active_samples[_samples_count - 1]

	var last_idx: int = (_ring_index - 1 + HISTORY_NUM_FRAMES) % HISTORY_NUM_FRAMES
	var last_val: float = history[last_idx]

	var row_format: String = (
		"[cell]%s [/cell][cell][color=%s]%.2f[/color][/cell]"
		+ "[cell][color=%s]%.2f[/color][/cell][cell][color=%s]%.2f[/color][/cell]"
		+ "[cell][color=%s]%.2f[/color][/cell]\n"
	)

	return (
		row_format
		% [
			title,
			_get_ms_color(avg_val),
			avg_val,
			_get_ms_color(p99_val),
			p99_val,
			_get_ms_color(max_val),
			max_val,
			_get_ms_color(last_val),
			last_val,
		]
	)


## Formats remaining frame budget (headroom) into a table row.
func _format_headroom_row() -> String:
	if _samples_count == 0:
		return ""

	var avg_cpu: float = _cpu_sum / float(_samples_count)
	var avg_gpu: float = _gpu_sum / float(_samples_count)
	var avg_headroom: float = TARGET_FRAME_BUDGET_MS - maxf(avg_cpu, avg_gpu)

	var last_idx: int = (_ring_index - 1 + HISTORY_NUM_FRAMES) % HISTORY_NUM_FRAMES
	var last_cpu: float = _cpu_history[last_idx]
	var last_gpu: float = _gpu_history[last_idx]
	var last_headroom: float = TARGET_FRAME_BUDGET_MS - maxf(last_cpu, last_gpu)

	var headroom_samples: Array[float] = []
	headroom_samples.resize(_samples_count)
	for i: int in range(_samples_count):
		headroom_samples[i] = TARGET_FRAME_BUDGET_MS - maxf(_cpu_history[i], _gpu_history[i])
	headroom_samples.sort()

	var worst_headroom: float = headroom_samples[0]
	var p01_idx: int = mini(roundi(_samples_count * 0.01), _samples_count - 1)
	var p99_headroom: float = headroom_samples[p01_idx]

	var row_format: String = (
		"[cell]%s [/cell][cell][color=%s]%.2f[/color][/cell]"
		+ "[cell][color=%s]%.2f[/color][/cell][cell][color=%s]%.2f[/color][/cell]"
		+ "[cell][color=%s]%.2f[/color][/cell]\n"
	)

	return (
		row_format
		% [
			"Headroom (60fps):",
			_get_headroom_color(avg_headroom),
			avg_headroom,
			_get_headroom_color(p99_headroom),
			p99_headroom,
			_get_headroom_color(worst_headroom),
			worst_headroom,
			_get_headroom_color(last_headroom),
			last_headroom,
		]
	)


## Returns a hex color string based on remaining millisecond headroom.
func _get_headroom_color(headroom_ms: float) -> String:
	if headroom_ms > 5.0:
		return "#38bdf8"
	if headroom_ms > 2.0:
		return "#80e25f"
	if headroom_ms >= 0.0:
		return "#facc15"
	return "#ef4444"


## Returns a hex color string based on millisecond execution duration.
func _get_ms_color(ms: float) -> String:
	if ms < 8.34:
		return "#38bdf8"
	if ms < 16.67:
		return "#80e25f"
	if ms < 33.34:
		return "#facc15"
	return "#ef4444"


## Queries [OS] and [RenderingServer] once on load to build hardware info.
func _cache_hardware_info() -> void:
	print("DevMetricsPanel: Caching host hardware specs.")
	var cpu_name: String = OS.get_processor_name().replace("(R)", "").replace("(TM)", "")
	var threads: int = OS.get_processor_count()
	var os_name: String = OS.get_name()
	var bitness: String = "64-bit" if OS.has_feature("64") else "32-bit"

	var gpu_name: String = RenderingServer.get_video_adapter_name().trim_suffix("/PCIe/SSE2")
	var api_ver: String = RenderingServer.get_video_adapter_api_version()

	var driver: String = str(ProjectSettings.get_setting("rendering/rendering_device/driver"))
	var api_str: String = "Vulkan" if driver == "vulkan" else driver.capitalize()

	_hardware_info_str = (
		"%s, %d threads\n%s %s, %s %s\n%s\n"
		% [cpu_name, threads, os_name, bitness, api_str, api_ver, gpu_name]
	)


## Queries [ProjectSettings] to build strings for static graphics options.
func _cache_static_settings_info() -> void:
	print("DevMetricsPanel: Caching static renderer settings.")
	_settings_info_static_str = ""
	var method: String = str(ProjectSettings.get_setting("rendering/renderer/rendering_method"))
	var method_str: String = "Forward+" if method == "forward_plus" else method.capitalize()
	_settings_info_static_str += "Rendering Method: %s\n" % method_str


## Checks the active viewport to build strings for dynamic graphics options.
func _get_dynamic_settings_string() -> String:
	var dyn_str: String = ""
	var vp: Viewport = get_viewport()
	var win: Window = get_window()

	dyn_str += "Viewport: %dx%d\n" % [win.size.x, win.size.y]

	var fsr_str: String = "Disabled"
	if vp.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR2:
		fsr_str = "FSR2 (Scale: %.2f)" % vp.scaling_3d_scale
	elif vp.scaling_3d_scale < 1.0:
		fsr_str = "Bilinear (Scale: %.2f)" % vp.scaling_3d_scale
	dyn_str += "FSR/Scaling: %s\n" % fsr_str

	var aa_str: String = "Disabled"
	if vp.msaa_3d != Viewport.MSAA_DISABLED:
		aa_str = "MSAA"
	if vp.use_taa:
		aa_str += " + TAA"
	if vp.screen_space_aa == Viewport.SCREEN_SPACE_AA_FXAA:
		aa_str += "FXAA"
	dyn_str += "Anti-Aliasing: %s\n" % aa_str

	var cam: Camera3D = vp.get_camera_3d()
	if cam and cam.get_world_3d() and cam.get_world_3d().environment:
		var env: Environment = cam.get_world_3d().environment
		dyn_str += "SSR: %s\n" % ("On" if env.ssr_enabled else "Off")
		dyn_str += "SSAO: %s\n" % ("On" if env.ssao_enabled else "Off")
		dyn_str += "SSIL: %s\n" % ("On" if env.ssil_enabled else "Off")
		var sdfgi_str: String = "On (%d Cascades)" % env.sdfgi_cascades
		dyn_str += ("SDFGI: %s\n" % (sdfgi_str if env.sdfgi_enabled else "Off"))
		dyn_str += "Glow: %s\n" % ("On" if env.glow_enabled else "Off")
		dyn_str += ("Volumetric Fog: %s\n" % ("On" if env.volumetric_fog_enabled else "Off"))

	dyn_str += "Shadow Atlas Size: %d\n" % vp.positional_shadow_atlas_size
	dyn_str += "Mesh LOD Threshold: %.2f\n" % vp.mesh_lod_threshold

	return dyn_str
