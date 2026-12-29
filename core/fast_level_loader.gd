## Fast level loader autoload handling zero-animation transitions, warm cache, and F5 hotkeys.
extends CanvasLayer

## Emitted when a fast level load or warp begins.
signal load_started(target_path: String)

## Emitted when a level load, anchor warp, or soft reset completes.
signal load_completed(target_path: String, elapsed_ms: float)

## Emitted when loading or instantiating a target level fails.
signal load_failed(target_path: String, reason: String)

## Explicit lifecycle states for fast level transitions.
enum LoadState {
	IDLE,
	LOADING,
	SWAPPING,
	ERROR,
}

## Default main menu scene path used by the inline error recovery prompt.
const MAIN_MENU_SCENE_PATH: String = "res://ui/main_menu.tscn"

## Default dev map loaded when pressing F5 in debug builds.
const DEFAULT_DEV_MAP_PATH: String = "res://levels/testbed.tscn"

## Self-contained fallback map used on clean clones without production assets.
const DEFAULT_FALLBACK_SCENE_PATH: String = "res://levels/sdk_starter.tscn"

## Maximum number of recently loaded standalone PackedScenes retained in RAM cache.
const MAX_CACHED_SCENES: int = 4

## Default micro-fade duration in seconds for level cuts.
const DEFAULT_FADE_DURATION: float = 0.12

## Delay in milliseconds before showing the minimal corner loading indicator.
const DEFAULT_SPINNER_DELAY_MS: int = 250

## Default player-facing message shown when a level cannot be loaded.
const DEFAULT_ERROR_MESSAGE: String = (
	"We couldn't load that level right now. " + "Please try again or return to the main menu."
)

## Player-facing message shown when a requested scene file does not exist.
const MISSING_SCENE_MESSAGE: String = (
	"The requested level could not be found. " + "Please try again or return to the main menu."
)

## Scene path launched by F5 in debug builds (overridden by [MapLoader]).
var dev_map_path: String = DEFAULT_DEV_MAP_PATH

## Optional chapter/spawn anchor ID used when F5 loads a partitioned world.
var dev_spawn_anchor: StringName = &""

## Clean-clone fallback scene path used when full production assets are absent.
var fallback_scene_path: String = DEFAULT_FALLBACK_SCENE_PATH

## Duration in seconds for the micro-fade overlay (0.0 for instant hard cut).
var fade_duration: float = DEFAULT_FADE_DURATION

## Milliseconds to wait before revealing the minimal corner spinner label.
var spinner_delay_ms: int = DEFAULT_SPINNER_DELAY_MS

## Current transition lifecycle state.
var _state: LoadState = LoadState.IDLE

## Full-screen micro-fade overlay rect.
var _fade_rect: ColorRect = null

## Minimal corner indicator shown only when loading exceeds [member spinner_delay_ms].
var _spinner_label: Label = null

## Inline error recovery overlay shown when a load fails.
var _error_overlay: Control = null

## Label showing the localized failure message inside the recovery overlay.
var _error_message_label: Label = null

## Retry button inside the inline recovery overlay.
var _error_retry_button: Button = null

## Return-to-menu button inside the inline recovery overlay.
var _error_return_button: Button = null

## Active tween driving micro-fade alpha.
var _fade_tween: Tween = null

## Target scene path for the active transition or last failed load.
var _target_path: String = ""

## Optional spawn anchor ID for the active transition or last failed load.
var _target_anchor: StringName = &""

## Monotonic start timestamp in microseconds for the active load.
var _load_start_usec: int = 0

## Whether the active transition uses threaded background loading.
var _is_threaded_load: bool = false

## Bounded FIFO order tracking cached scene paths for eviction.
var _cache_order: Array[String] = []

## Warm RAM cache of recent [PackedScene]s for instant standalone reloads.
var _scene_cache: Dictionary[String, PackedScene] = {}

## Holds an instantiated scene before atomic mount so failed swaps keep the old scene intact.
var _pending_scene: Node = null


## Initializes persistent CanvasLayer overlay and disables frame polling while idle.
func _ready() -> void:
	layer = 101
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	_setup_overlay()


## Cleans up any unmounted pending scene instance on exit.
func _exit_tree() -> void:
	_free_pending_scene()


## Handles debug hotkeys: F5 loads/restarts dev map, Shift+F5 restarts any current level.
func _unhandled_input(event: InputEvent) -> void:
	if not OS.is_debug_build():
		return
	if not (event is InputEventKey):
		return
	var key_event: InputEventKey = event as InputEventKey
	if not key_event.pressed or key_event.echo:
		return
	if key_event.keycode != KEY_F5:
		return
	if _state != LoadState.IDLE:
		return

	var console_layer: CanvasLayer = get_node_or_null("/root/InGameConsole") as CanvasLayer
	if is_instance_valid(console_layer) and console_layer.visible:
		return

	var viewport: Viewport = get_viewport()
	if is_instance_valid(viewport):
		viewport.set_input_as_handled()

	if key_event.shift_pressed:
		restart_current_level()
		return

	var target: String = _resolve_dev_map_path()
	var tree: SceneTree = get_tree()
	var active_scene: Node = tree.current_scene if is_instance_valid(tree) else null
	var active_path: String = (
		active_scene.scene_file_path if is_instance_valid(active_scene) else ""
	)
	if not target.is_empty() and active_path == target:
		restart_current_level()
	else:
		load_scene_fast(target, dev_spawn_anchor)


## Polls threaded load status and reveals the minimal spinner only past [member spinner_delay_ms].
func _process(_delta: float) -> void:
	if _state != LoadState.LOADING:
		set_process(false)
		return

	var elapsed_ms: int = int(float(Time.get_ticks_usec() - _load_start_usec) / 1000.0)
	if elapsed_ms >= spinner_delay_ms and is_instance_valid(_spinner_label):
		_spinner_label.visible = true

	if not _is_threaded_load:
		return

	var status: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(
		_target_path
	)
	match status:
		ResourceLoader.THREAD_LOAD_LOADED:
			_is_threaded_load = false
			var loaded_res: Resource = ResourceLoader.load_threaded_get(_target_path)
			var packed: PackedScene = loaded_res as PackedScene
			if not is_instance_valid(packed):
				_enter_error_state(
					_target_path,
					DEFAULT_ERROR_MESSAGE,
					"[FastLevelLoader] Threaded resource is not a PackedScene: " + _target_path
				)
				return
			_cache_scene(_target_path, packed)
			_perform_atomic_swap(packed)
		ResourceLoader.THREAD_LOAD_FAILED, ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			_is_threaded_load = false
			_enter_error_state(
				_target_path,
				DEFAULT_ERROR_MESSAGE,
				"[FastLevelLoader] Threaded load failed for: " + _target_path
			)


## Returns true while a fast load, swap, or soft reset is currently executing.
func is_loading() -> bool:
	return _state == LoadState.LOADING or _state == LoadState.SWAPPING


## Returns the current [enum LoadState].
func get_state() -> LoadState:
	return _state


## Registers the debug dev map target and clean-clone fallback used by F5.
func register_dev_map(
	map_path: String,
	anchor_id: StringName = &"",
	fallback_path: String = DEFAULT_FALLBACK_SCENE_PATH,
) -> void:
	if not map_path.is_empty():
		dev_map_path = map_path
	dev_spawn_anchor = anchor_id
	if not fallback_path.is_empty():
		fallback_scene_path = fallback_path


## Dismisses the inline error recovery overlay and returns to [constant LoadState.IDLE].
func dismiss_error_overlay() -> void:
	if is_instance_valid(_error_overlay):
		_error_overlay.visible = false
	if is_instance_valid(_fade_rect):
		_fade_rect.color.a = 0.0
		_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if is_instance_valid(_spinner_label):
		_spinner_label.visible = false
	_is_threaded_load = false
	set_process(false)
	_state = LoadState.IDLE


## Clears the bounded standalone scene RAM cache (useful for tests or memory pressure).
func clear_scene_cache() -> void:
	_scene_cache.clear()
	_cache_order.clear()


## Returns true if [param scene_path] is currently retained in the warm RAM cache.
func is_scene_cached(scene_path: String) -> bool:
	return _scene_cache.has(scene_path)


## Loads [param target_path] with micro-fade, warm cache, and optional [param spawn_anchor] warp.
func load_scene_fast(target_path: String, spawn_anchor: StringName = &"") -> void:
	if is_loading():
		push_warning("[FastLevelLoader] Transition already in progress.")
		return

	_target_path = target_path
	_target_anchor = spawn_anchor
	_load_start_usec = Time.get_ticks_usec()

	if (
		target_path == MAIN_MENU_SCENE_PATH
		or (is_instance_valid(SaveManager) and SaveManager.is_loading_save())
	):
		_clear_pending_carryover()

	if target_path.is_empty() or not ResourceLoader.exists(target_path):
		_enter_error_state(
			target_path,
			MISSING_SCENE_MESSAGE,
			"[FastLevelLoader] Target scene does not exist: " + target_path
		)
		return

	if is_instance_valid(_error_overlay):
		_error_overlay.visible = false
	if is_instance_valid(_spinner_label):
		_spinner_label.visible = false

	var tree: SceneTree = get_tree()
	if is_instance_valid(tree):
		tree.paused = false

	# Same-world anchor warp: skip reloading the shell completely.
	var active_scene: Node = tree.current_scene if is_instance_valid(tree) else null
	if (
		spawn_anchor != &""
		and is_instance_valid(active_scene)
		and active_scene.scene_file_path == target_path
	):
		var partition_mgr: WorldPartitionManager = _find_partition_manager(active_scene)
		if is_instance_valid(partition_mgr):
			_state = LoadState.SWAPPING
			load_started.emit(target_path)
			_warp_to_anchor_and_finish(active_scene, partition_mgr, spawn_anchor)
			return

	_state = LoadState.LOADING
	load_started.emit(target_path)
	_start_micro_fade_in()

	if _scene_cache.has(target_path):
		var cached: PackedScene = _scene_cache[target_path]
		if is_instance_valid(cached):
			_is_threaded_load = false
			_perform_atomic_swap(cached)
			return
		_scene_cache.erase(target_path)
		_cache_order.erase(target_path)

	# Keep use_sub_threads = false to avoid Godot ResourceLoader/RenderThread deadlocks.
	var req_err: Error = ResourceLoader.load_threaded_request(target_path, "PackedScene", false)
	if req_err != OK:
		_enter_error_state(
			target_path,
			DEFAULT_ERROR_MESSAGE,
			"[FastLevelLoader] Threaded request failed (" + str(req_err) + "): " + target_path
		)
		return

	_is_threaded_load = true
	set_process(true)


## Fast-restarts the active level: in-place soft reset for partitioned worlds, warm reload else.
func restart_current_level() -> void:
	if is_loading():
		return
	_clear_pending_carryover()

	var tree: SceneTree = get_tree()
	if not is_instance_valid(tree):
		return
	var active_scene: Node = tree.current_scene
	if not is_instance_valid(active_scene):
		return

	var partition_mgr: WorldPartitionManager = _find_partition_manager(active_scene)
	if is_instance_valid(partition_mgr):
		_perform_in_place_soft_reset(active_scene, partition_mgr)
		return

	var active_path: String = active_scene.scene_file_path
	if active_path.is_empty():
		push_warning("[FastLevelLoader] Active scene has no scene_file_path to reload.")
		return
	load_scene_fast(active_path, &"")


## Performs an in-place soft reset on a partitioned world without wiping static geometry or shaders.
func _perform_in_place_soft_reset(active_scene: Node, partition_mgr: WorldPartitionManager) -> void:
	var start_usec: int = Time.get_ticks_usec()
	_state = LoadState.SWAPPING
	var scene_path: String = active_scene.scene_file_path
	load_started.emit(scene_path)

	var tree: SceneTree = get_tree()
	if is_instance_valid(tree):
		tree.paused = false

	_clear_transient_vfx_pools()

	var player: Node3D = active_scene.find_child("Player", true, false) as Node3D
	partition_mgr.soft_reset_world()

	if is_instance_valid(player):
		_reset_player_state(active_scene, partition_mgr, player, dev_spawn_anchor)
		await partition_mgr.ensure_spawn_ready(player.global_position)

	var elapsed_ms: float = float(Time.get_ticks_usec() - start_usec) / 1000.0
	print("[FastLevelLoader] Soft-reset partitioned world in %.2f ms." % elapsed_ms)
	_finish_transition(scene_path, elapsed_ms)


## Warps player to [param anchor_id] inside the active partitioned world without shell reload.
func _warp_to_anchor_and_finish(
	active_scene: Node,
	partition_mgr: WorldPartitionManager,
	anchor_id: StringName,
) -> void:
	_start_micro_fade_in()
	var player: Node3D = active_scene.find_child("Player", true, false) as Node3D
	var anchor_pos: Vector3 = Vector3.ZERO
	if is_instance_valid(partition_mgr.manifest) and partition_mgr.manifest.has_anchor(anchor_id):
		var anchor_xform: Transform3D = partition_mgr.manifest.get_anchor(anchor_id)
		anchor_pos = anchor_xform.origin
		if is_instance_valid(player):
			player.global_transform = anchor_xform
			if player is CharacterBody3D:
				(player as CharacterBody3D).velocity = Vector3.ZERO
	elif is_instance_valid(player):
		anchor_pos = player.global_position

	await partition_mgr.ensure_spawn_ready(anchor_pos)
	var elapsed_ms: float = float(Time.get_ticks_usec() - _load_start_usec) / 1000.0
	print("[FastLevelLoader] Warped to anchor '%s' in %.2f ms." % [String(anchor_id), elapsed_ms])
	_finish_transition(_target_path, elapsed_ms)


## Instantiates [param packed] before evicting old scenes, mounts it, and awaits spawn gate.
func _perform_atomic_swap(packed: PackedScene) -> void:
	set_process(false)
	_state = LoadState.SWAPPING

	var new_scene: Node = packed.instantiate()
	if not is_instance_valid(new_scene):
		_enter_error_state(
			_target_path,
			DEFAULT_ERROR_MESSAGE,
			"[FastLevelLoader] Failed to instantiate scene: " + _target_path
		)
		return
	_pending_scene = new_scene

	var tree: SceneTree = get_tree()
	if not is_instance_valid(tree) or not is_instance_valid(tree.root):
		_free_pending_scene()
		_enter_error_state(
			_target_path,
			DEFAULT_ERROR_MESSAGE,
			"[FastLevelLoader] SceneTree root unavailable during swap."
		)
		return

	var root: Window = tree.root
	var scenes_to_evict: Array[Node] = _collect_scenes_to_evict(root)

	var carryover: LevelTransitionCarryover = (
		Global.transition_carryover if is_instance_valid(Global) else null
	)
	var has_active_carryover: bool = is_instance_valid(carryover) and carryover.is_active()
	if has_active_carryover:
		carryover.capture_from_scene(tree.current_scene)

	_pending_scene = null
	root.add_child(new_scene)
	tree.current_scene = new_scene
	tree.scene_changed.emit()

	for old_node: Node in scenes_to_evict:
		if is_instance_valid(old_node) and old_node != new_scene:
			old_node.queue_free()

	if is_instance_valid(GraphicsManager):
		GraphicsManager.set_diorama_mode(false)
		GraphicsManager.commit_gameplay_pipeline.call_deferred()

	var partition_mgr: WorldPartitionManager = _find_partition_manager(new_scene)
	if has_active_carryover and is_instance_valid(carryover):
		carryover.apply_to_scene(new_scene, partition_mgr)
		carryover.clear()

	if is_instance_valid(partition_mgr):
		var player: Node3D = new_scene.find_child("Player", true, false) as Node3D
		if (
			not has_active_carryover
			and _target_anchor != &""
			and is_instance_valid(partition_mgr.manifest)
			and partition_mgr.manifest.has_anchor(_target_anchor)
			and is_instance_valid(player)
		):
			player.global_transform = partition_mgr.manifest.get_anchor(_target_anchor)
		var spawn_pos: Vector3 = (
			player.global_position if is_instance_valid(player) else Vector3.ZERO
		)
		await partition_mgr.ensure_spawn_ready(spawn_pos)

	if has_active_carryover:
		_trigger_transition_autosave(_target_path)

	var elapsed_ms: float = float(Time.get_ticks_usec() - _load_start_usec) / 1000.0
	print("[FastLevelLoader] Loaded %s in %.2f ms." % [_target_path, elapsed_ms])
	_finish_transition(_target_path, elapsed_ms)


## Writes a rolling autosave for playable level transitions after carryover restoration.
func _trigger_transition_autosave(swapped_path: String) -> void:
	if not is_instance_valid(SaveManager):
		return
	if SaveManager.is_loading_save():
		return
	if not SaveManager.is_autosave_eligible_level(swapped_path):
		return
	var level_label: String = swapped_path.get_file().get_basename().replace("_", " ").capitalize()
	SaveManager.autosave(level_label)


## Clears any armed or captured player carryover state in [member Global.transition_carryover].
func _clear_pending_carryover() -> void:
	if is_instance_valid(Global) and is_instance_valid(Global.transition_carryover):
		Global.transition_carryover.clear()


## Hides spinner, fades out micro-overlay, returns to IDLE, and emits [signal load_completed].
func _finish_transition(target_path: String, elapsed_ms: float) -> void:
	if is_instance_valid(_spinner_label):
		_spinner_label.visible = false
	_state = LoadState.IDLE
	_fade_out_micro_overlay()
	load_completed.emit(target_path, elapsed_ms)


## Resolves the debug dev map path based on whether full production assets exist.
func _resolve_dev_map_path() -> String:
	if AssetAvailability.has_full_production_assets() and not dev_map_path.is_empty():
		return dev_map_path
	return fallback_scene_path


## Stores [param packed] inside the bounded FIFO RAM cache without touching MaterialCache.
func _cache_scene(scene_path: String, packed: PackedScene) -> void:
	if scene_path.is_empty() or not is_instance_valid(packed):
		return
	if _scene_cache.has(scene_path):
		_cache_order.erase(scene_path)
	_scene_cache[scene_path] = packed
	_cache_order.append(scene_path)
	while _cache_order.size() > MAX_CACHED_SCENES:
		var evict_path: String = _cache_order[0]
		_cache_order.remove_at(0)
		_scene_cache.erase(evict_path)


## Collects non-autoload root children to evict after the new scene is mounted.
func _collect_scenes_to_evict(root: Window) -> Array[Node]:
	var to_evict: Array[Node] = []
	for child: Node in root.get_children():
		if child == self or ProjectSettings.has_setting("autoload/" + child.name):
			continue
		to_evict.append(child)
	return to_evict


## Returns the first [WorldPartitionManager] inside [param scene_root], or null if absent.
func _find_partition_manager(scene_root: Node) -> WorldPartitionManager:
	if scene_root is WorldPartitionManager:
		return scene_root as WorldPartitionManager
	var found: Node = scene_root.find_child("WorldPartitionManager", true, false)
	if found is WorldPartitionManager:
		return found as WorldPartitionManager
	var candidates: Array[Node] = scene_root.find_children("*", "Node3D", true, false)
	for node: Node in candidates:
		if node is WorldPartitionManager:
			return node as WorldPartitionManager
	return null


## Clears transient VFX pools during fast in-place soft reset.
func _clear_transient_vfx_pools() -> void:
	SmokeManager.clear_all()
	DebrisBudget.clear_all()


## Resets player transform, velocity, and health during in-place soft reset.
func _reset_player_state(
	_scene_root: Node,
	partition_mgr: WorldPartitionManager,
	player: Node3D,
	anchor_id: StringName,
) -> void:
	if player is CharacterBody3D:
		(player as CharacterBody3D).velocity = Vector3.ZERO
	if (
		anchor_id != &""
		and is_instance_valid(partition_mgr.manifest)
		and partition_mgr.manifest.has_anchor(anchor_id)
	):
		player.global_transform = partition_mgr.manifest.get_anchor(anchor_id)
	elif player.has_meta(&"spawn_transform"):
		var raw_xform: Variant = player.get_meta(&"spawn_transform")
		if raw_xform is Transform3D:
			player.global_transform = raw_xform
	Events.player_health_set_requested.emit(100)


## Constructs the micro-fade overlay and minimal corner loading indicator.
func _setup_overlay() -> void:
	_fade_rect = ColorRect.new()
	_fade_rect.name = "FastFadeOverlay"
	_fade_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade_rect.color = Color(0.0, 0.0, 0.0, 0.0)
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fade_rect)

	_spinner_label = Label.new()
	_spinner_label.name = "MinimalSpinnerLabel"
	_spinner_label.text = tr("Loading...")
	_spinner_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_spinner_label.offset_left = -160.0
	_spinner_label.offset_top = -48.0
	_spinner_label.offset_right = -24.0
	_spinner_label.offset_bottom = -16.0
	_spinner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_spinner_label.visible = false
	add_child(_spinner_label)


## Starts the micro-fade to black (instant if [member fade_duration] is 0.0).
func _start_micro_fade_in() -> void:
	if not is_instance_valid(_fade_rect):
		return
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	if fade_duration <= 0.001:
		Utilities.safe_kill_tween(_fade_tween)
		_fade_tween = null
		_fade_rect.color.a = 1.0
		return
	_fade_tween = Utilities.reset_tween(self, _fade_tween)
	if is_instance_valid(_fade_tween):
		_fade_tween.tween_property(_fade_rect, "color:a", 1.0, minf(fade_duration, 0.15))
	else:
		_fade_rect.color.a = 1.0


## Fades the micro-overlay back out and restores pointer pass-through.
func _fade_out_micro_overlay() -> void:
	if not is_instance_valid(_fade_rect):
		return
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if fade_duration <= 0.001 or _fade_rect.color.a <= 0.001:
		Utilities.safe_kill_tween(_fade_tween)
		_fade_tween = null
		_fade_rect.color.a = 0.0
		return
	_fade_tween = Utilities.reset_tween(self, _fade_tween)
	if is_instance_valid(_fade_tween):
		_fade_tween.tween_property(_fade_rect, "color:a", 0.0, minf(fade_duration, 0.15))
	else:
		_fade_rect.color.a = 0.0


## Enters ERROR state, clears blackout, restores cursor, shows recovery UI, and emits failure.
func _enter_error_state(target_path: String, user_message: String, internal_detail: String) -> void:
	push_error(internal_detail)
	_clear_pending_carryover()
	set_process(false)
	_is_threaded_load = false
	_state = LoadState.ERROR
	if is_instance_valid(_spinner_label):
		_spinner_label.visible = false
	if is_instance_valid(_fade_rect):
		_fade_rect.color.a = 0.0
		_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	Utilities.safe_kill_tween(_fade_tween)
	_fade_tween = null
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var localized: String = tr(user_message)
	_ensure_error_overlay()
	if is_instance_valid(_error_message_label):
		_error_message_label.text = localized
	if is_instance_valid(_error_overlay):
		_error_overlay.visible = true
	if is_instance_valid(_error_retry_button):
		_error_retry_button.grab_focus()

	load_failed.emit(target_path, localized)


## Lazily builds the inline error recovery overlay with Retry and Return to Main Menu controls.
func _ensure_error_overlay() -> void:
	if is_instance_valid(_error_overlay):
		return

	var backdrop: ColorRect = ColorRect.new()
	backdrop.name = "FastLoaderErrorOverlay"
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.05, 0.05, 0.07, 0.85)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.visible = false

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.add_child(center)

	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(460.0, 0.0)
	center.add_child(panel)

	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_bottom", 24)
	panel.add_child(margin)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 16)
	margin.add_child(vbox)

	var title_label: Label = Label.new()
	title_label.text = tr("Unable to Load Level")
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title_label)

	var msg_label: Label = Label.new()
	msg_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	msg_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(msg_label)
	_error_message_label = msg_label

	var buttons_row: HBoxContainer = HBoxContainer.new()
	buttons_row.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons_row.add_theme_constant_override("separation", 12)
	vbox.add_child(buttons_row)

	var retry_btn: Button = Button.new()
	retry_btn.text = tr("Retry")
	retry_btn.pressed.connect(_on_retry_pressed)
	buttons_row.add_child(retry_btn)
	_error_retry_button = retry_btn

	var menu_btn: Button = Button.new()
	menu_btn.text = tr("Return to Main Menu")
	menu_btn.pressed.connect(_on_return_to_menu_pressed)
	buttons_row.add_child(menu_btn)
	_error_return_button = menu_btn

	add_child(backdrop)
	_error_overlay = backdrop


## Retries the last failed level load.
func _on_retry_pressed() -> void:
	var retry_path: String = _target_path
	var retry_anchor: StringName = _target_anchor
	dismiss_error_overlay()
	load_scene_fast(retry_path, retry_anchor)


## Returns to the main menu from the error recovery overlay.
func _on_return_to_menu_pressed() -> void:
	_clear_pending_carryover()
	dismiss_error_overlay()
	load_scene_fast(MAIN_MENU_SCENE_PATH, &"")


## Frees an unparented pending scene instance to prevent orphan node leaks.
func _free_pending_scene() -> void:
	var pending: Node = _pending_scene
	_pending_scene = null
	if (
		is_instance_valid(pending)
		and not pending.is_inside_tree()
		and pending.get_parent() == null
		and not pending.is_queued_for_deletion()
	):
		pending.free()
