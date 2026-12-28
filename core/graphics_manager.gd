## Central video controller autoload managing graphics state, diorama isolation, and level parity.
extends Node

## Emitted when the active video configuration state is updated or reset.
@warning_ignore("unused_signal")
signal settings_changed(active_config: Dictionary)

## Emitted when the diorama sandbox switches between active and dormant states.
@warning_ignore("unused_signal")
signal diorama_mode_changed(is_active: bool)

## Emitted when a display transaction starts and the revert countdown begins.
signal display_revert_started(seconds_left: int)

## Emitted once per second while a display transaction countdown is active.
signal display_revert_tick(seconds_left: int)

## Emitted when the player confirms pending display changes and they are persisted.
signal display_transaction_confirmed

## Emitted when pending display changes are rolled back by cancel, Escape, or timeout.
signal display_transaction_reverted

## Duration in seconds before an unconfirmed display transaction automatically reverts.
const DISPLAY_REVERT_DURATION_SEC: int = 15

## Ordered display setting keys captured in a transactional [DisplaySnapshot].
const DISPLAY_SNAPSHOT_KEYS: Array[String] = [
	"display_mode",
	"display_mode_user_set",
	"screen_index",
	"resolution_x",
	"resolution_y",
	"resolution_user_set",
	"vsync_mode",
	"fps_limit",
	"ui_scale",
]

## Preloaded global settings script used for static CLI override parsing.
const GLOBAL_SETTINGS_SCRIPT = preload("res://core/global_settings.gd")

## Preloaded in-world shader prewarm script attached once per loaded gameplay scene.
const SHADER_PREWARM_SCRIPT: GDScript = preload("res://world/shader_prewarm.gd")

## Shared empty [Compositor] assigned to [SubViewport] cameras to strip world compositor effects.
static var _empty_subviewport_compositor: Compositor = null

## Shared registry of material RIDs already compiled by [LoadingScreen] in the current epoch.
static var _warmed_material_rids: Dictionary[RID, bool] = {}

## Monotonic epoch incremented whenever graphics pipeline state is invalidated or reset.
static var _shader_warmup_epoch: int = 0

## In-memory normalized dictionary storing the player's active video configuration.
var active_config: Dictionary = {}

## Tracks whether the options menu diorama preview is currently active.
var is_diorama_active: bool = false

## Override flag allowing developer or player to completely inhibit the diorama preview.
var is_diorama_killed: bool = false

## Instance ID of the last gameplay scene that received an in-world [ShaderPrewarm] node.
var _prewarmed_scene_id: int = 0

## Previous working display snapshot captured when a display transaction begins.
var _pending_display_snapshot: Dictionary = {}

## Pending display setting overrides applied live awaiting confirmation.
var _pending_display_changes: Dictionary = {}

## Repeating 1-second timer driving the display auto-revert countdown.
var _display_revert_timer: Timer = null

## Remaining whole seconds before the active display transaction rolls back.
var _display_revert_seconds_left: int = 0

## Cached non-diorama gameplay [WorldEnvironment] nodes tracked incrementally via [SceneTree].
var _gameplay_world_environments: Array[WorldEnvironment] = []

## Cached non-diorama gameplay [Light3D] nodes tracked incrementally via [SceneTree].
var _gameplay_lights: Array[Light3D] = []

## Cached non-diorama gameplay [Camera3D] nodes tracked incrementally via [SceneTree].
var _gameplay_cameras: Array[Camera3D] = []


## Returns the shared static empty [Compositor] instance used to isolate [SubViewport] cameras.
static func get_empty_subviewport_compositor() -> Compositor:
	if not is_instance_valid(_empty_subviewport_compositor):
		_empty_subviewport_compositor = Compositor.new()
	return _empty_subviewport_compositor


## Records [param mat_rid] as compiled by [LoadingScreen] for the current pipeline epoch.
static func register_warmed_material_rid(mat_rid: RID) -> void:
	if mat_rid.is_valid():
		_warmed_material_rids[mat_rid] = true


## Returns true if [param mat_rid] was already compiled in the current pipeline epoch.
static func is_material_rid_warmed(mat_rid: RID) -> bool:
	return mat_rid.is_valid() and _warmed_material_rids.has(mat_rid)


## Returns the number of unique material RIDs recorded as warmed in the current epoch.
static func get_warmed_material_count() -> int:
	return _warmed_material_rids.size()


## Returns the current shader warmup invalidation epoch.
static func get_shader_warmup_epoch() -> int:
	return _shader_warmup_epoch


## Clears warmed material RIDs and advances the epoch so warmup reruns on next level load.
static func invalidate_shader_warmup() -> void:
	_warmed_material_rids.clear()
	_shader_warmup_epoch += 1


## Initializes the central video controller, loads saved settings, and hooks SceneTree events.
func _ready() -> void:
	print("GraphicsManager: Initializing central video controller.")
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	set_physics_process(false)

	load_from_disk()
	_ensure_display_revert_timer()
	get_tree().node_added.connect(_on_node_added)
	commit_full_pipeline.call_deferred()


## Cleanly disconnects SceneTree observer on exit.
func _exit_tree() -> void:
	_stop_display_revert_timer()
	if is_instance_valid(get_tree()) and get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.disconnect(_on_node_added)
	_gameplay_world_environments.clear()
	_gameplay_lights.clear()
	_gameplay_cameras.clear()


## Loads all video settings from [GlobalSettings], defaulting missing keys to "Ultra" preset.
func load_from_disk() -> void:
	print("GraphicsManager: Loading video configuration into state cache.")
	var defaults: Dictionary = VideoConfig.get_default_settings_dict()
	active_config.clear()

	for key_var: Variant in defaults.keys():
		var key: String = str(key_var)
		var def_val: Variant = defaults[key]

		if def_val is bool:
			var def_bool: bool = def_val
			active_config[key] = GlobalSettings.get_setting_bool("Settings", key, def_bool)
		elif def_val is int:
			var def_int: int = def_val
			active_config[key] = GlobalSettings.get_setting_int("Settings", key, def_int)
		elif def_val is float:
			var def_float: float = def_val
			active_config[key] = GlobalSettings.get_setting_float("Settings", key, def_float)
		else:
			var saved_val: Variant = GlobalSettings.get_setting("Settings", key, def_val)
			active_config[key] = str(saved_val)

	var screen_idx: int = _get_config_int("screen_index", 0)
	var display_user_set: bool = GlobalSettings.get_setting_bool(
		"Settings", "display_mode_user_set", false
	)
	active_config["display_mode_user_set"] = display_user_set
	if not display_user_set:
		active_config["display_mode"] = VideoConfig.DEFAULT_DISPLAY

	var resolution_user_set: bool = GlobalSettings.get_setting_bool(
		"Settings", "resolution_user_set", false
	)
	active_config["resolution_user_set"] = resolution_user_set
	if not resolution_user_set:
		var native_res: Vector2i = VideoConfig.get_native_resolution(screen_idx)
		active_config["resolution_x"] = native_res.x
		active_config["resolution_y"] = native_res.y

	apply_display_cli_overrides(OS.get_cmdline_args())


## Layers CLI display overrides onto [member active_config] without writing to disk.
func apply_display_cli_overrides(args: PackedStringArray) -> void:
	var cli_overrides: Dictionary = GLOBAL_SETTINGS_SCRIPT.parse_display_cli_overrides(args)
	if cli_overrides.is_empty():
		return
	for key_var: Variant in cli_overrides.keys():
		var key: String = str(key_var)
		if key in DISPLAY_SNAPSHOT_KEYS:
			active_config[key] = cli_overrides[key]


## Captures the current display-related values into a rollback snapshot dictionary.
func capture_display_snapshot() -> Dictionary:
	return {
		"display_mode": _get_config_int("display_mode", VideoConfig.DEFAULT_DISPLAY),
		"display_mode_user_set": _get_config_bool("display_mode_user_set", false),
		"screen_index": _get_config_int("screen_index", 0),
		"resolution_x": _get_config_int("resolution_x", VideoConfig.DEFAULT_RES_X),
		"resolution_y": _get_config_int("resolution_y", VideoConfig.DEFAULT_RES_Y),
		"resolution_user_set": _get_config_bool("resolution_user_set", false),
		"vsync_mode": _get_config_int("vsync_mode", VideoConfig.DEFAULT_VSYNC),
		"fps_limit": _get_config_int("fps_limit", VideoConfig.DEFAULT_FPS),
		"ui_scale": _get_config_float("ui_scale", VideoConfig.DEFAULT_UI_SCALE),
	}


## Returns true if an unconfirmed display transaction is currently active.
func has_pending_display_transaction() -> bool:
	return not _pending_display_snapshot.is_empty()


## Returns the remaining countdown seconds for the active display transaction.
func get_display_revert_seconds_left() -> int:
	return _display_revert_seconds_left


## Returns a copy of the pending display changes currently awaiting confirmation.
func get_pending_display_changes() -> Dictionary:
	return _pending_display_changes.duplicate(true)


## Applies [param pending_changes] live without persisting to disk and starts a 15-second
## auto-revert timer.
func begin_display_transaction(pending_changes: Dictionary) -> void:
	if pending_changes.is_empty():
		return

	var filtered: Dictionary = {}
	for key_var: Variant in pending_changes.keys():
		var key: String = str(key_var)
		if key in DISPLAY_SNAPSHOT_KEYS:
			filtered[key] = pending_changes[key]

	if filtered.is_empty():
		return

	if filtered.has("display_mode") and not filtered.has("display_mode_user_set"):
		filtered["display_mode_user_set"] = true
	if (
		(filtered.has("resolution_x") or filtered.has("resolution_y"))
		and not filtered.has("resolution_user_set")
	):
		filtered["resolution_user_set"] = true

	if not has_pending_display_transaction():
		_pending_display_snapshot = capture_display_snapshot()

	for key_var: Variant in filtered.keys():
		var key: String = str(key_var)
		_pending_display_changes[key] = filtered[key]
		active_config[key] = filtered[key]

	apply_display_settings()
	_display_revert_seconds_left = DISPLAY_REVERT_DURATION_SEC
	_ensure_display_revert_timer()
	if is_instance_valid(_display_revert_timer):
		_display_revert_timer.start(1.0)

	display_revert_started.emit(_display_revert_seconds_left)
	settings_changed.emit(active_config)


## Confirms the active display transaction, stops the revert timer, and flushes changes to disk.
func confirm_display_transaction() -> void:
	if not has_pending_display_transaction():
		return

	_stop_display_revert_timer()
	_display_revert_seconds_left = 0

	var to_save: Dictionary = _pending_display_changes.duplicate(true)
	_pending_display_snapshot.clear()
	_pending_display_changes.clear()

	if not to_save.is_empty():
		GlobalSettings.save_settings_bulk("Settings", to_save, true)

	display_transaction_confirmed.emit()
	settings_changed.emit(active_config)


## Rolls back the active display transaction to the captured working snapshot.
func rollback_display_transaction() -> void:
	if not has_pending_display_transaction():
		return

	_stop_display_revert_timer()
	_display_revert_seconds_left = 0

	for key_var: Variant in _pending_display_snapshot.keys():
		var key: String = str(key_var)
		active_config[key] = _pending_display_snapshot[key]

	_pending_display_snapshot.clear()
	_pending_display_changes.clear()

	apply_display_settings()
	display_transaction_reverted.emit()
	settings_changed.emit(active_config)


## Creates and attaches the repeating 1-second display revert [Timer] with PROCESS_MODE_ALWAYS.
func _ensure_display_revert_timer() -> void:
	if is_instance_valid(_display_revert_timer):
		return
	_display_revert_timer = Timer.new()
	_display_revert_timer.name = "DisplayRevertTimer"
	_display_revert_timer.one_shot = false
	_display_revert_timer.wait_time = 1.0
	_display_revert_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	_display_revert_timer.timeout.connect(_on_display_revert_timer_tick)
	add_child(_display_revert_timer)


## Stops the active display revert timer if running.
func _stop_display_revert_timer() -> void:
	if is_instance_valid(_display_revert_timer) and not _display_revert_timer.is_stopped():
		_display_revert_timer.stop()


## Decrements the active display revert countdown and rolls back automatically on expiry.
func _on_display_revert_timer_tick() -> void:
	if not has_pending_display_transaction():
		_stop_display_revert_timer()
		return
	_display_revert_seconds_left -= 1
	if _display_revert_seconds_left <= 0:
		rollback_display_transaction()
	else:
		display_revert_tick.emit(_display_revert_seconds_left)


## Returns a value from the cached active configuration or [param default_val].
func get_setting(key: String, default_val: Variant = null) -> Variant:
	return active_config.get(key, default_val)


## Updates a single setting in cache, persists via [GlobalSettings], and applies live feedback.
func set_setting(key: String, value: Variant, apply_immediately: bool = true) -> void:
	var current: Variant = active_config.get(key, null)
	if typeof(current) == typeof(value) and current == value:
		return

	print("GraphicsManager: Updating setting [", key, "] -> ", value)
	active_config[key] = value
	GlobalSettings.save_setting("Settings", key, value)

	var is_display_setting: bool = (
		key
		in [
			"display_mode",
			"screen_index",
			"resolution_x",
			"resolution_y",
			"vsync_mode",
			"fps_limit",
			"ui_scale",
		]
	)
	if not is_display_setting:
		invalidate_shader_warmup()

	if apply_immediately:
		if is_display_setting:
			apply_display_settings()
		elif is_diorama_active:
			update_diorama_preview()
			if key == "clouds" and is_inside_tree():
				VideoApplier._apply_gameplay_clouds(get_tree(), active_config)
		else:
			commit_gameplay_pipeline()

	settings_changed.emit(active_config)


## Applies a master quality preset ("Low", "Medium", "High", "Ultra") atomically.
func apply_preset(preset_name: String) -> void:
	if not VideoConfig.PRESETS.has(preset_name):
		push_warning("GraphicsManager: Unknown quality preset requested: " + preset_name)
		return

	print("GraphicsManager: Applying master quality preset -> ", preset_name)
	var raw_preset: Variant = VideoConfig.PRESETS[preset_name]
	var preset_dict: Dictionary = raw_preset if raw_preset is Dictionary else {}

	active_config["preset"] = preset_name
	var bulk_save: Dictionary = {"preset": preset_name}
	for key_var: Variant in preset_dict.keys():
		var key: String = str(key_var)
		active_config[key] = preset_dict[key]
		bulk_save[key] = preset_dict[key]

	GlobalSettings.save_settings_bulk("Settings", bulk_save, true)
	invalidate_shader_warmup()

	if is_diorama_active:
		update_diorama_preview()
		if is_inside_tree():
			VideoApplier._apply_gameplay_clouds(get_tree(), active_config)
	else:
		commit_gameplay_pipeline()

	settings_changed.emit(active_config)


## Resets all video settings to the canonical "Ultra" preset and default display values.
func reset_to_defaults() -> void:
	print("GraphicsManager: Resetting all video settings to 'Ultra' defaults.")
	_stop_display_revert_timer()
	_display_revert_seconds_left = 0
	_pending_display_snapshot.clear()
	_pending_display_changes.clear()
	var defaults: Dictionary = VideoConfig.get_default_settings_dict()
	active_config = defaults.duplicate(true)
	active_config["display_mode_user_set"] = false
	active_config["resolution_user_set"] = false
	GlobalSettings.save_setting("Settings", "display_mode_user_set", false, false)
	GlobalSettings.save_setting("Settings", "resolution_user_set", false, false)
	GlobalSettings.save_settings_bulk("Settings", defaults, true)
	invalidate_shader_warmup()

	apply_display_settings()
	if is_diorama_active:
		update_diorama_preview()
		if is_inside_tree():
			VideoApplier._apply_gameplay_clouds(get_tree(), active_config)
	else:
		commit_gameplay_pipeline()

	settings_changed.emit(active_config)


## Applies window mode, monitor index, resolution, VSync, FPS cap, and UI scale.
func apply_display_settings() -> void:
	if not is_inside_tree():
		return
	var win: Window = get_window()
	if not is_instance_valid(win):
		return

	var mode_int: int = _get_config_int("display_mode", VideoConfig.DEFAULT_DISPLAY)
	var screen_idx: int = _get_config_int("screen_index", 0)
	var res_x: int = _get_config_int("resolution_x", VideoConfig.DEFAULT_RES_X)
	var res_y: int = _get_config_int("resolution_y", VideoConfig.DEFAULT_RES_Y)
	VideoApplier.apply_window_settings(
		win, mode_int as DisplayServer.WindowMode, screen_idx, Vector2i(res_x, res_y)
	)

	var vsync_int: int = _get_config_int("vsync_mode", VideoConfig.DEFAULT_VSYNC)
	var fps_cap: int = _get_config_int("fps_limit", VideoConfig.DEFAULT_FPS)
	VideoApplier.apply_engine_limits(vsync_int as DisplayServer.VSyncMode, fps_cap)

	var ui_scale: float = _get_config_float("ui_scale", VideoConfig.DEFAULT_UI_SCALE)
	if not is_equal_approx(win.content_scale_factor, ui_scale):
		win.content_scale_factor = ui_scale


## Updates the isolated diorama environment synchronously for real-time menu preview.
func update_diorama_preview() -> void:
	if not is_inside_tree():
		return
	var diorama_vp: SubViewport = VideoApplier.resolve_diorama_viewport(get_tree())
	if is_instance_valid(diorama_vp):
		VideoApplier.apply_diorama_preview(diorama_vp, active_config)


## Returns pruned read-only references to incrementally tracked gameplay graphics nodes.
func get_gameplay_node_cache() -> Dictionary:
	_prune_gameplay_caches()
	return {
		"world_environments": _gameplay_world_environments,
		"lights": _gameplay_lights,
		"cameras": _gameplay_cameras,
	}


## Atomically commits the full 3D rendering pipeline to the gameplay viewport and world.
func commit_gameplay_pipeline() -> void:
	if not is_inside_tree():
		return
	var tree: SceneTree = get_tree()
	if not is_instance_valid(tree) or not is_instance_valid(tree.root):
		return
	VideoApplier.apply_gameplay_pipeline(tree, tree.root, active_config, get_gameplay_node_cache())


## Applies both display/window settings and the active 3D rendering pipeline.
func commit_full_pipeline() -> void:
	apply_display_settings()
	if is_diorama_active:
		update_diorama_preview()
	else:
		commit_gameplay_pipeline()


## Switches between isolated Diorama Preview mode and active Gameplay rendering mode.
## Guarantees zero concurrent SDFGI or volumetric fog compute between viewports.
func set_diorama_mode(active: bool) -> void:
	if not is_inside_tree():
		is_diorama_active = active
		return

	var tree: SceneTree = get_tree()
	var root_vp: Window = tree.root
	var diorama_vp: SubViewport = VideoApplier.resolve_diorama_viewport(tree)
	var scene_name: StringName = (
		tree.current_scene.name if is_instance_valid(tree.current_scene) else &"Unknown"
	)

	if active and is_diorama_killed:
		is_diorama_active = false
		print("[Pipeline] DIORAMA KILLED: Preview suppressed. Main (", scene_name, ") active.")
		tree.call_group(&"sunshine_clouds", &"set_suspended", false)
		if is_instance_valid(diorama_vp):
			_disable_diorama_gi(diorama_vp)
			diorama_vp.disable_3d = true
			diorama_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
			diorama_vp.process_mode = Node.PROCESS_MODE_DISABLED
		if is_instance_valid(root_vp):
			root_vp.disable_3d = false
		if is_instance_valid(tree.current_scene) and tree.current_scene != diorama_vp:
			tree.current_scene.process_mode = Node.PROCESS_MODE_INHERIT
		diorama_mode_changed.emit(false)
		return

	if is_diorama_active == active and is_instance_valid(diorama_vp):
		tree.call_group(&"sunshine_clouds", &"set_suspended", active)
		if active:
			update_diorama_preview()
		return

	is_diorama_active = active
	tree.call_group(&"sunshine_clouds", &"set_suspended", active)

	if active:
		print(
			"[Pipeline] MAIN LEVEL (",
			scene_name,
			") FROZEN (process_mode=DISABLED) | DIORAMA ACTIVE (update=WHEN_VISIBLE)"
		)
		_suspend_gameplay_gi(tree, diorama_vp)
		if is_instance_valid(root_vp):
			root_vp.disable_3d = true
		if is_instance_valid(tree.current_scene) and tree.current_scene != diorama_vp:
			tree.current_scene.process_mode = Node.PROCESS_MODE_DISABLED
		if is_instance_valid(diorama_vp):
			VideoApplier.configure_diorama_sandbox(diorama_vp)
			diorama_vp.disable_3d = false
			diorama_vp.process_mode = Node.PROCESS_MODE_ALWAYS
			diorama_vp.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
			VideoApplier.apply_diorama_preview(diorama_vp, active_config)
	else:
		if is_instance_valid(diorama_vp):
			_disable_diorama_gi(diorama_vp)
			diorama_vp.disable_3d = true
			diorama_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
			diorama_vp.process_mode = Node.PROCESS_MODE_DISABLED
			_deactivate_diorama_cameras(diorama_vp)

		var menu_open: bool = _is_menu_visible()
		if menu_open:
			print(
				"[Pipeline] DIORAMA SLEEPING | MAIN LEVEL (", scene_name, ") KEPT FROZEN (in menu)"
			)
			if is_instance_valid(root_vp):
				root_vp.disable_3d = true
			if is_instance_valid(tree.current_scene) and tree.current_scene != diorama_vp:
				tree.current_scene.process_mode = Node.PROCESS_MODE_DISABLED
		else:
			print(
				"[Pipeline] DIORAMA SLEEPING (update=DISABLED) | MAIN LEVEL (",
				scene_name,
				") RESUMED"
			)
			if is_instance_valid(root_vp):
				root_vp.disable_3d = false
			if is_instance_valid(tree.current_scene) and tree.current_scene != diorama_vp:
				tree.current_scene.process_mode = Node.PROCESS_MODE_INHERIT
			commit_gameplay_pipeline()

	_assert_single_sdfgi_invariant()
	diorama_mode_changed.emit(active)


## Sets the diorama kill override switch.
func set_diorama_killed(killed: bool) -> void:
	is_diorama_killed = killed
	print("GraphicsManager: set_diorama_killed -> ", killed)
	if killed and is_diorama_active:
		set_diorama_mode(false)


## Configures Variable Rate Shading state on the root gameplay [Viewport].
func apply_vrs_state(enabled: bool) -> void:
	set_setting("vrs_mode", "Texture" if enabled else "Disabled")


## Suspends SDFGI and volumetric fog on gameplay environments while the diorama is open.
func _suspend_gameplay_gi(tree: SceneTree, diorama_vp: SubViewport) -> void:
	_prune_gameplay_world_environments()
	for we: WorldEnvironment in _gameplay_world_environments:
		if not is_instance_valid(we) or not is_instance_valid(we.environment):
			continue
		if is_instance_valid(diorama_vp) and diorama_vp.is_ancestor_of(we):
			continue
		we.environment.sdfgi_enabled = false
		we.environment.volumetric_fog_enabled = false

	var level_we: WorldEnvironment = (
		tree.get_first_node_in_group(&"level_environment") as WorldEnvironment
	)
	if is_instance_valid(level_we) and is_instance_valid(level_we.environment):
		if not is_instance_valid(diorama_vp) or not diorama_vp.is_ancestor_of(level_we):
			level_we.environment.sdfgi_enabled = false
			level_we.environment.volumetric_fog_enabled = false


## Disables SDFGI and volumetric fog on the diorama environment when sleeping.
func _disable_diorama_gi(diorama_vp: SubViewport) -> void:
	diorama_vp.disable_3d = true
	var dio_w: World3D = diorama_vp.find_world_3d()
	if is_instance_valid(dio_w) and is_instance_valid(dio_w.environment):
		dio_w.environment.sdfgi_enabled = false
		dio_w.environment.volumetric_fog_enabled = false

	var dio_cache: Dictionary = VideoApplier.get_diorama_node_cache(diorama_vp)
	if dio_cache.has("world_environments"):
		var cached_envs: Variant = dio_cache["world_environments"]
		if cached_envs is Array:
			for node_var: Variant in cached_envs as Array:
				var we: WorldEnvironment = node_var as WorldEnvironment
				if is_instance_valid(we) and is_instance_valid(we.environment):
					we.environment.sdfgi_enabled = false
					we.environment.volumetric_fog_enabled = false
		return

	var we_nodes: Array[Node] = diorama_vp.find_children("*", "WorldEnvironment", true, false)
	for node: Node in we_nodes:
		var we: WorldEnvironment = node as WorldEnvironment
		if is_instance_valid(we) and is_instance_valid(we.environment):
			we.environment.sdfgi_enabled = false
			we.environment.volumetric_fog_enabled = false


## Deactivates diorama cameras using the viewport node cache, falling back to a scan if uncached.
func _deactivate_diorama_cameras(diorama_vp: SubViewport) -> void:
	var dio_cache: Dictionary = VideoApplier.get_diorama_node_cache(diorama_vp)
	if dio_cache.has("cameras"):
		var cached_cams: Variant = dio_cache["cameras"]
		if cached_cams is Array:
			for cam_var: Variant in cached_cams as Array:
				var cam: Camera3D = cam_var as Camera3D
				if is_instance_valid(cam):
					cam.clear_current(false)
					cam.process_mode = Node.PROCESS_MODE_DISABLED
		return

	var dio_cams: Array[Node] = diorama_vp.find_children("*", "Camera3D", true, false)
	for c_node: Node in dio_cams:
		var c: Camera3D = c_node as Camera3D
		if is_instance_valid(c):
			c.clear_current(false)
			c.process_mode = Node.PROCESS_MODE_DISABLED


## Asserts that gameplay SDFGI and diorama SDFGI are never active concurrently.
func _assert_single_sdfgi_invariant() -> void:
	var tree: SceneTree = get_tree()
	if not is_instance_valid(tree) or not is_instance_valid(tree.root):
		return
	var diorama_vp: SubViewport = VideoApplier.resolve_diorama_viewport(tree)
	var diorama_sdfgi: bool = false
	if is_instance_valid(diorama_vp) and not diorama_vp.disable_3d:
		var dio_w: World3D = diorama_vp.find_world_3d()
		if is_instance_valid(dio_w) and is_instance_valid(dio_w.environment):
			diorama_sdfgi = dio_w.environment.sdfgi_enabled

	var gameplay_sdfgi: bool = false
	if not tree.root.disable_3d:
		var target_we: WorldEnvironment = (
			tree.get_first_node_in_group(&"level_environment") as WorldEnvironment
		)
		if is_instance_valid(target_we) and is_instance_valid(target_we.environment):
			gameplay_sdfgi = target_we.environment.sdfgi_enabled

	assert(
		not (diorama_sdfgi and gameplay_sdfgi),
		"GraphicsManager: Concurrent SDFGI invariant violated!"
	)


## SceneTree observer ensuring newly added gameplay environments, lights, cameras,
## and cloud drivers inherit parity and SubViewport isolation.
func _on_node_added(node: Node) -> void:
	if not is_instance_valid(node):
		return

	if node.is_in_group(&"sunshine_clouds"):
		var tree: SceneTree = get_tree()
		if is_instance_valid(tree):
			VideoApplier._apply_gameplay_clouds(tree, active_config)
		if node.has_method(&"set_suspended"):
			node.call(&"set_suspended", is_diorama_active)

	if node is WorldEnvironment:
		var we: WorldEnvironment = node as WorldEnvironment
		if _is_inside_diorama(we):
			return
		_register_gameplay_world_environment(we)
		if we.is_in_group(&"ignore_global_video_settings"):
			return
		var is_level_env: bool = we.is_in_group(&"level_environment")
		if not is_level_env:
			var tree: SceneTree = get_tree()
			var current: Node = tree.current_scene if is_instance_valid(tree) else null
			if not is_instance_valid(current) or we.get_parent() != current:
				return
		print("GraphicsManager: Gameplay WorldEnvironment entered tree -> ", we.name)
		VideoApplier.apply_to_world_environment(we, active_config)
		if is_diorama_active and is_instance_valid(we.environment):
			we.environment.sdfgi_enabled = false
			we.environment.volumetric_fog_enabled = false
	elif node is Light3D:
		var light: Light3D = node as Light3D
		var is_dio: bool = _is_inside_diorama(light)
		if not is_dio:
			_register_gameplay_light(light)
		VideoApplier.apply_to_light(light, active_config, is_dio)
	elif node is Camera3D:
		var cam: Camera3D = node as Camera3D
		var vp: Viewport = cam.get_viewport()
		if vp is SubViewport and cam.compositor == null:
			cam.compositor = get_empty_subviewport_compositor()
		var is_dio: bool = _is_inside_diorama(cam)
		if not is_dio and (not (vp is SubViewport) or VideoApplier.is_player_camera(cam)):
			_register_gameplay_camera(cam)
		if is_dio or VideoApplier.is_player_camera(cam):
			VideoApplier.apply_to_camera(cam, active_config, is_dio)
		if (
			not is_dio
			and VideoApplier.is_player_camera(cam)
			and DisplayServer.get_name() != "headless"
		):
			_ensure_scene_shader_prewarm.call_deferred()


## Registers a non-diorama [WorldEnvironment] and binds automatic exit pruning.
func _register_gameplay_world_environment(we: WorldEnvironment) -> void:
	if not is_instance_valid(we):
		return
	if not _gameplay_world_environments.has(we):
		_gameplay_world_environments.append(we)
	var exit_cb: Callable = _on_gameplay_world_environment_exiting.bind(we)
	if not we.tree_exiting.is_connected(exit_cb):
		we.tree_exiting.connect(exit_cb, CONNECT_ONE_SHOT)


## Registers a non-diorama [Light3D] and binds automatic exit pruning.
func _register_gameplay_light(light: Light3D) -> void:
	if not is_instance_valid(light):
		return
	if not _gameplay_lights.has(light):
		_gameplay_lights.append(light)
	var exit_cb: Callable = _on_gameplay_light_exiting.bind(light)
	if not light.tree_exiting.is_connected(exit_cb):
		light.tree_exiting.connect(exit_cb, CONNECT_ONE_SHOT)


## Registers a non-diorama gameplay [Camera3D] and binds automatic exit pruning.
func _register_gameplay_camera(cam: Camera3D) -> void:
	if not is_instance_valid(cam):
		return
	if not _gameplay_cameras.has(cam):
		_gameplay_cameras.append(cam)
	var exit_cb: Callable = _on_gameplay_camera_exiting.bind(cam)
	if not cam.tree_exiting.is_connected(exit_cb):
		cam.tree_exiting.connect(exit_cb, CONNECT_ONE_SHOT)


## Removes a departing gameplay [WorldEnvironment] from the incremental cache.
func _on_gameplay_world_environment_exiting(we: WorldEnvironment) -> void:
	_gameplay_world_environments.erase(we)


## Removes a departing gameplay [Light3D] from the incremental cache.
func _on_gameplay_light_exiting(light: Light3D) -> void:
	_gameplay_lights.erase(light)


## Removes a departing gameplay [Camera3D] from the incremental cache.
func _on_gameplay_camera_exiting(cam: Camera3D) -> void:
	_gameplay_cameras.erase(cam)


## Prunes freed or detached nodes from all incremental gameplay caches.
func _prune_gameplay_caches() -> void:
	_prune_gameplay_world_environments()
	var valid_lights: Array[Light3D] = []
	for light: Light3D in _gameplay_lights:
		if (
			is_instance_valid(light)
			and light.is_inside_tree()
			and not light.is_queued_for_deletion()
		):
			valid_lights.append(light)
	_gameplay_lights = valid_lights

	var valid_cams: Array[Camera3D] = []
	for cam: Camera3D in _gameplay_cameras:
		if is_instance_valid(cam) and cam.is_inside_tree() and not cam.is_queued_for_deletion():
			valid_cams.append(cam)
	_gameplay_cameras = valid_cams


## Prunes freed or detached [WorldEnvironment] nodes from the gameplay environment cache.
func _prune_gameplay_world_environments() -> void:
	var valid_envs: Array[WorldEnvironment] = []
	for we: WorldEnvironment in _gameplay_world_environments:
		if is_instance_valid(we) and we.is_inside_tree() and not we.is_queued_for_deletion():
			valid_envs.append(we)
	_gameplay_world_environments = valid_envs


## Attaches a single in-world [ShaderPrewarm] node per loaded gameplay scene.
func _ensure_scene_shader_prewarm() -> void:
	if not is_inside_tree():
		return
	var tree: SceneTree = get_tree()
	if not is_instance_valid(tree):
		return
	var current_scene: Node = tree.current_scene
	if not is_instance_valid(current_scene) or not current_scene is Node3D:
		return
	var scene_id: int = current_scene.get_instance_id()
	if scene_id == _prewarmed_scene_id:
		return
	if current_scene.get_node_or_null("ShaderPrewarm") != null:
		_prewarmed_scene_id = scene_id
		return
	_prewarmed_scene_id = scene_id
	var prewarm_node: Node3D = Node3D.new()
	prewarm_node.name = "ShaderPrewarm"
	prewarm_node.set_script(SHADER_PREWARM_SCRIPT)
	if current_scene.find_child("WorldPartitionManager", true, false) != null:
		prewarm_node.set(&"keep_alive_for_streaming", true)
	current_scene.add_child(prewarm_node)


## Enqueues a newly streamed [param subtree_root] on the active scene's [ShaderPrewarm] node.
func enqueue_shader_prewarm_subtree(subtree_root: Node) -> void:
	if DisplayServer.get_name() == "headless" or not is_instance_valid(subtree_root):
		return
	if not is_inside_tree():
		return
	var tree: SceneTree = get_tree()
	if not is_instance_valid(tree):
		return
	var current_scene: Node = tree.current_scene
	if not is_instance_valid(current_scene):
		return
	var prewarmer: Node = current_scene.get_node_or_null("ShaderPrewarm")
	if is_instance_valid(prewarmer) and prewarmer.has_method(&"enqueue_subtree"):
		prewarmer.call(&"enqueue_subtree", subtree_root)


## Returns true if [param node] resides inside the preview diorama [SubViewport].
func _is_inside_diorama(node: Node) -> bool:
	if not is_instance_valid(node):
		return false
	return node.find_parent("DioramaViewport") != null


## Returns true if the main or pause menu is currently present and visible in the tree.
func _is_menu_visible() -> bool:
	if not is_inside_tree():
		return false
	var tree: SceneTree = get_tree()
	if not is_instance_valid(tree) or not is_instance_valid(tree.root):
		return false
	var menu_nodes: Array[Node] = tree.get_nodes_in_group(&"main_menu")
	if menu_nodes.is_empty():
		menu_nodes = tree.root.find_children("MainMenu", "CanvasLayer", true, false)
	for m_node: Node in menu_nodes:
		var menu: CanvasLayer = m_node as CanvasLayer
		if is_instance_valid(menu) and menu.visible:
			return true
	return false


## Reads an integer setting from [member active_config] with type narrowing.
func _get_config_int(key: String, default_val: int) -> int:
	var raw: Variant = active_config.get(key, default_val)
	if raw is int:
		return raw
	if raw is float:
		var f_val: float = raw
		return int(f_val)
	return default_val


## Reads a float setting from [member active_config] with type narrowing.
func _get_config_float(key: String, default_val: float) -> float:
	var raw: Variant = active_config.get(key, default_val)
	if raw is float:
		return raw
	if raw is int:
		var i_val: int = raw
		return float(i_val)
	return default_val


## Reads a boolean setting from [member active_config] with type narrowing.
func _get_config_bool(key: String, default_val: bool) -> bool:
	var raw: Variant = active_config.get(key, default_val)
	if raw is bool:
		return raw
	return default_val


## Reads a string setting from [member active_config] with type narrowing.
func _get_config_str(key: String, default_val: String) -> String:
	var raw: Variant = active_config.get(key, default_val)
	return str(raw) if raw != null else default_val


## Updates window resolution width and height atomically and applies display settings.
func set_resolution(resolution: Vector2i) -> void:
	var cur_x: int = _get_config_int("resolution_x", VideoConfig.DEFAULT_RES_X)
	var cur_y: int = _get_config_int("resolution_y", VideoConfig.DEFAULT_RES_Y)
	if cur_x == resolution.x and cur_y == resolution.y:
		return

	active_config["resolution_x"] = resolution.x
	active_config["resolution_y"] = resolution.y
	active_config["resolution_user_set"] = true
	GlobalSettings.save_setting("Settings", "resolution_user_set", true, false)
	GlobalSettings.save_setting("Settings", "resolution_x", resolution.x, false)
	GlobalSettings.save_setting("Settings", "resolution_y", resolution.y, true)

	apply_display_settings()
	if not is_diorama_active:
		commit_gameplay_pipeline()
	settings_changed.emit(active_config)
