## Interactive security terminal displaying throttled camera feeds.
class_name CCTV
extends StaticBody3D

@export_category("CCTV Settings")
## Target [SubViewport] rendering the camera feed to monitor screen.
@export var camera_vp: SubViewport

## Marker points defining locations the CCTV camera can cycle through.
@export var camera_locations: Array[Node3D] = []

## Panning rotational speed in degrees per second when handling input.
@export var pan_speed: float = 60.0

## FOV modification step applied during mouse wheel zoom inputs.
@export var zoom_speed: float = 5.0

## Minimum permitted field of view angle in degrees.
@export var min_fov: float = 30.0

## Maximum permitted field of view angle in degrees.
@export var max_fov: float = 75.0

## Replaces main player view with a fullscreen HUD canvas overlay.
@export var replace_player_camera: bool = true

@export_category("Performance Optimization")
## The primary level [WorldEnvironment] toggling heavy effects.
@export var world_env: WorldEnvironment

## Disables global volumetric fog while looking through security terminals.
@export var disable_global_volumetrics: bool = true

## Refresh frame rate cap of the CCTV viewport when actively operated.
@export var cctv_fps: float = 15.0

## Refresh frame rate cap of CCTV monitor when player is nearby.
@export var idle_fps: float = 2.0

## Maximum distance in meters from player to permit idle screen updates.
@export var idle_update_distance: float = 8.0

## Fixed buffer resolution applied to [member camera_vp].
@export var internal_resolution: Vector2i = Vector2i(640, 360)

## Far clipping distance in meters applied to [member cctv_camera].
@export var camera_far_distance: float = 100.0

# --------------------------------------
# NODE REFERENCES
# --------------------------------------
## Screen mesh display instance mapping the CCTV render target.
@onready var screen_mesh: MeshInstance3D = $ScreenMesh

## Visibility notifier tracking player camera frustum intersection.
@onready var screen_notifier: VisibleOnScreenNotifier3D = (
	get_node_or_null("ScreenMesh/VisibleOnScreenNotifier3D") as VisibleOnScreenNotifier3D
)

## Interaction component receiving activation trigger events.
@onready var interact_comp: Node = $InteractComponent

## Perspective camera rendering the security feed inside [member camera_vp].
@onready var cctv_camera: Camera3D = $CCTVViewport/CCTVCamera

## UI label presenting terminal controls and keybind hints.
@onready var tutorial_label: Label = $CCTVViewport/CanvasLayer/MarginContainer/TutorialLabel

## UI label presenting active camera index or no-signal status.
@onready var status_label: Label = (
	get_node_or_null("CCTVViewport/CanvasLayer/StatusMarginContainer/StatusLabel") as Label
)

# --------------------------------------
# RUNTIME STATE
# --------------------------------------
## Surface material override bound to [member screen_mesh].
var screen_mat_override: StandardMaterial3D = null

## Array index pointing to active location in [member camera_locations].
var active_cam_idx: int = 0

## Tracks whether player is currently operating the CCTV monitor.
var is_controlling: bool = false

## Reference to player body currently controlling the security feed.
var current_player: Player = null

## Interpolation target field of view angle in degrees.
var target_fov: float = 75.0

## Current horizontal yaw angle of the camera in radians.
var current_yaw: float = 0.0

## Current vertical pitch angle of the camera in radians.
var current_pitch: float = 0.0

## Input debounce timer preventing instant exit upon terminal activation.
var _interaction_cooldown: float = 0.0

## Stored visual render mask of player camera before fullscreen override.
var _stored_player_cull_mask: int = 0

## Dedicated [CanvasLayer] presenting fullscreen camera overlay feed.
var _fullscreen_canvas: CanvasLayer = null

## Screen texture rect projecting CCTV feed onto fullscreen canvas.
var _fullscreen_rect: TextureRect = null

## Accumulator measuring elapsed frame time against target [member cctv_fps].
var _update_timer: float = 0.0

## Accumulator measuring elapsed frame time against target [member idle_fps].
var _idle_timer: float = 0.0

## Stored compositor resource removed to disable volumetrics.
var _stored_compositor: Compositor = null

## Stored volumetric fog activation state restored upon detachment.
var _stored_volumetric_state: bool = false

## Original sky resource cached to ensure visual state parity.
var _stored_cctv_sky: Sky = null

## Original background mode cached from camera environment.
var _stored_bg_mode: Environment.BGMode = Environment.BG_KEEP

## Stored original environment reference to restore upon tree exit.
var _original_cctv_env: Environment = null

## Cached squared idle update distance avoiding runtime sqrt calls.
var _idle_update_dist_sq: float = 64.0

## Empty compositor isolating CCTV camera from compute passes.
var _empty_cctv_compositor: Compositor = null

## Tracks whether monitor display mesh is currently visible on player screen.
var _screen_is_visible: bool = false


## Lifecycle teardown restoring modified environment states and feeds.
func _exit_tree() -> void:
	print("CCTV: Restoring environment states on exit tree.")
	if is_instance_valid(GlobalSettings):
		if GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.disconnect(_on_setting_changed)
	if is_instance_valid(UIFocusManager):
		if UIFocusManager.input_modality_changed.is_connected(_on_input_modality_changed):
			UIFocusManager.input_modality_changed.disconnect(_on_input_modality_changed)
	if is_instance_valid(screen_notifier):
		if screen_notifier.screen_entered.is_connected(_on_screen_entered):
			screen_notifier.screen_entered.disconnect(_on_screen_entered)
		if screen_notifier.screen_exited.is_connected(_on_screen_exited):
			screen_notifier.screen_exited.disconnect(_on_screen_exited)

	if is_instance_valid(cctv_camera):
		if is_instance_valid(_original_cctv_env):
			cctv_camera.environment = _original_cctv_env
		elif is_instance_valid(cctv_camera.environment):
			if _stored_cctv_sky != null:
				cctv_camera.environment.sky = _stored_cctv_sky
			if _stored_bg_mode != Environment.BG_KEEP:
				cctv_camera.environment.background_mode = _stored_bg_mode

	if is_controlling:
		_stop_controlling()


## Connects interactable components and applies viewport limits.
func _ready() -> void:
	add_to_group(&"cctv_controller")
	print("CCTV: Initializing security terminal instance: ", name)
	_idle_update_dist_sq = idle_update_distance * idle_update_distance

	if is_instance_valid(screen_notifier):
		screen_notifier.screen_entered.connect(_on_screen_entered)
		screen_notifier.screen_exited.connect(_on_screen_exited)
		_screen_is_visible = screen_notifier.is_on_screen()

	if not is_instance_valid(camera_vp):
		camera_vp = get_node_or_null("CCTVViewport") as SubViewport

	if is_instance_valid(interact_comp) and interact_comp.has_signal(&"interacted"):
		var raw_sig: Variant = interact_comp.get(&"interacted")
		if raw_sig is Signal:
			var interact_signal: Signal = raw_sig
			if not interact_signal.is_connected(_on_interacted):
				interact_signal.connect(_on_interacted)

	screen_mat_override = screen_mesh.get_material_override() as StandardMaterial3D
	if not is_instance_valid(screen_mat_override):
		screen_mat_override = screen_mesh.get_surface_override_material(0) as StandardMaterial3D

	if not is_instance_valid(screen_mat_override):
		screen_mat_override = StandardMaterial3D.new()
		screen_mesh.material_override = screen_mat_override

	_configure_cctv_viewport()

	if is_instance_valid(cctv_camera):
		cctv_camera.add_to_group(&"ignore_global_video_settings")
		cctv_camera.far = camera_far_distance
		target_fov = cctv_camera.fov
		_isolate_cctv_compositor()
		_configure_cctv_camera_cull_mask()
		_force_clear_environment()

	_update_status_text()
	_update_tutorial_text()

	if is_instance_valid(GlobalSettings):
		if not GlobalSettings.setting_changed.is_connected(_on_setting_changed):
			GlobalSettings.setting_changed.connect(_on_setting_changed)
	if is_instance_valid(UIFocusManager):
		if not UIFocusManager.input_modality_changed.is_connected(_on_input_modality_changed):
			UIFocusManager.input_modality_changed.connect(_on_input_modality_changed)

	_sync_tutorial_label_visibility()
	_sync_status_label_visibility()

	var valid_indices: Array[int] = _get_valid_camera_indices()
	if not valid_indices.is_empty():
		_set_camera(valid_indices[0])

	_sync_process_state()


## Strips shadow maps and anti-aliasing features from CCTV viewport.
func _configure_cctv_viewport() -> void:
	print("CCTV: Applying stripped graphics pipeline limits to viewport.")
	if not is_instance_valid(camera_vp):
		return

	camera_vp.add_to_group(&"ignore_global_video_settings")
	camera_vp.size = internal_resolution
	camera_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	camera_vp.positional_shadow_atlas_size = 0
	camera_vp.msaa_3d = Viewport.MSAA_DISABLED
	camera_vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	camera_vp.use_taa = false
	camera_vp.use_debanding = false
	camera_vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR

	if is_instance_valid(screen_mat_override):
		screen_mat_override.albedo_texture = camera_vp.get_texture()


## Assigns empty compositor to isolate CCTV camera from compute passes.
func _isolate_cctv_compositor() -> void:
	print("CCTV: Isolating compositor for: ", cctv_camera.name)
	if not is_instance_valid(cctv_camera.compositor):
		_empty_cctv_compositor = Compositor.new()
		_empty_cctv_compositor.compositor_effects = []
		cctv_camera.compositor = _empty_cctv_compositor


## Excludes portal and volumetric layers from CCTV camera cull mask.
func _configure_cctv_camera_cull_mask() -> void:
	print("CCTV: Configuring camera cull mask for: ", cctv_camera.name)
	var excluded_mask: int = (
		CollisionLayers.RENDER_MASK_PORTALS | CollisionLayers.RENDER_MASK_VOLUMETRICS
	)
	cctv_camera.cull_mask = cctv_camera.cull_mask & ~excluded_mask


## Manages camera rotation, FOV lerp, and throttles viewport updates.
func _process(delta: float) -> void:
	if _interaction_cooldown > 0.0:
		_interaction_cooldown -= delta
		if _interaction_cooldown <= 0.0 and not is_controlling and not _screen_is_visible:
			_sync_process_state()
			return

	if not is_controlling or not is_instance_valid(cctv_camera):
		_process_idle_screen(delta)
		return

	if _has_valid_cameras():
		_pan_camera(delta)
		_handle_zoom(delta)

	_update_timer += delta
	var frame_time: float = 1.0 / cctv_fps

	if _update_timer >= frame_time:
		_update_timer -= frame_time
		if is_instance_valid(camera_vp):
			camera_vp.render_target_update_mode = SubViewport.UPDATE_ONCE


## Throttles in-world monitor screen refresh when not actively controlled.
func _process_idle_screen(delta: float) -> void:
	if not _screen_is_visible or not is_instance_valid(camera_vp) or idle_fps <= 0.0:
		return

	var player_node: Node3D = current_player
	if not is_instance_valid(player_node):
		var tree_player: Node = get_tree().get_first_node_in_group(&"player")
		if tree_player is Node3D:
			player_node = tree_player as Node3D

	if not is_instance_valid(player_node):
		return

	var dist_sq: float = global_position.distance_squared_to(player_node.global_position)
	if dist_sq > _idle_update_dist_sq:
		_idle_timer = 0.0
		return

	_idle_timer += delta
	var idle_frame_time: float = 1.0 / idle_fps
	if _idle_timer >= idle_frame_time:
		_idle_timer -= idle_frame_time
		camera_vp.render_target_update_mode = SubViewport.UPDATE_ONCE


## Intercepts camera navigation inputs and detaches player upon exit command.
func _input(event: InputEvent) -> void:
	if not is_controlling:
		return

	if (
		(event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"exit"))
		and not event.is_echo()
	):
		print("CCTV: Player pressed cancel/exit to disconnect.")
		_stop_controlling()
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed("interact") and _interaction_cooldown <= 0.0:
		print("CCTV: Player pressed interact to disconnect.")
		_stop_controlling()
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed("shoot"):
		print("CCTV: Player requested camera cycle.")
		_cycle_camera()
		get_viewport().set_input_as_handled()
		return

	var zoom_dir: float = InspectionInput.get_zoom_step_direction(event)
	if not is_zero_approx(zoom_dir):
		target_fov -= zoom_speed * zoom_dir
		get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseButton:
		var mouse_event: InputEventMouseButton = event as InputEventMouseButton
		if mouse_event.is_pressed():
			if mouse_event.button_index == MOUSE_BUTTON_WHEEL_UP:
				print("CCTV: Zooming camera IN.")
				target_fov -= zoom_speed
				get_viewport().set_input_as_handled()
			elif mouse_event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				print("CCTV: Zooming camera OUT.")
				target_fov += zoom_speed
				get_viewport().set_input_as_handled()


## Overrides camera environment to permanently disable heavy render passes.
func _force_clear_environment() -> void:
	print("CCTV: Stripping camera environment of fog, sky, and SDFGI.")
	if _original_cctv_env == null and is_instance_valid(cctv_camera.environment):
		_original_cctv_env = cctv_camera.environment

	var cctv_env: Environment = cctv_camera.environment
	if not is_instance_valid(cctv_env):
		cctv_env = Environment.new()
		cctv_camera.environment = cctv_env
	else:
		cctv_env = cctv_env.duplicate() as Environment
		cctv_camera.environment = cctv_env

	_stored_cctv_sky = cctv_env.sky
	_stored_bg_mode = cctv_env.background_mode

	cctv_env.background_mode = Environment.BG_CLEAR_COLOR
	cctv_env.sky = null
	cctv_env.sdfgi_enabled = false
	cctv_env.volumetric_fog_enabled = false
	cctv_env.fog_enabled = false
	cctv_env.ssao_enabled = false
	cctv_env.ssil_enabled = false
	cctv_env.glow_enabled = false
	cctv_env.ssr_enabled = false


## Returns indices of valid [Node3D] entries in [member camera_locations].
func _get_valid_camera_indices() -> Array[int]:
	var valid_indices: Array[int] = []
	for idx: int in range(camera_locations.size()):
		if is_instance_valid(camera_locations[idx]):
			valid_indices.append(idx)
	return valid_indices


## Returns true when at least one valid camera marker is connected.
func _has_valid_cameras() -> bool:
	return not _get_valid_camera_indices().is_empty()


## Resolves the modality-aware exit prompt label for the interact action.
func _get_exit_action_label(is_gamepad: bool) -> String:
	var fallback: String = "X" if is_gamepad else "E"
	if is_instance_valid(InputHelper):
		return InputHelper.get_action_label_for_modality(&"interact", is_gamepad, fallback)
	return fallback


## Refreshes active camera status or no-signal alert with exit keybind.
func _update_status_text() -> void:
	if not is_instance_valid(status_label):
		return

	var valid_indices: Array[int] = _get_valid_camera_indices()
	var is_gamepad: bool = is_instance_valid(UIFocusManager) and UIFocusManager.is_using_gamepad()
	var exit_hint: String = _get_exit_action_label(is_gamepad)

	if valid_indices.is_empty():
		status_label.text = tr("NO SIGNAL\nPress %s to Exit") % exit_hint
		return

	var valid_pos: int = valid_indices.find(active_cam_idx)
	if valid_pos < 0:
		valid_pos = clampi(active_cam_idx, 0, valid_indices.size() - 1)
	var active_num: int = valid_pos + 1
	status_label.text = (
		tr("CAM %d / %d | %s - Exit") % [active_num, valid_indices.size(), exit_hint]
	)


## Refreshes localized CCTV control hints when the active locale changes.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_update_status_text()
		_update_tutorial_text()


## Refreshes onscreen control keybind hints and total camera numbers.
func _update_tutorial_text() -> void:
	print("CCTV: Refreshing onscreen terminal tutorial text.")
	if not is_instance_valid(tutorial_label):
		return

	var total_cams: int = _get_valid_camera_indices().size()
	var is_gamepad: bool = is_instance_valid(UIFocusManager) and UIFocusManager.is_using_gamepad()
	var switch_hint: String = "RT" if is_gamepad else "LMB"
	if is_instance_valid(InputHelper):
		switch_hint = InputHelper.get_action_label_for_modality(
			&"shoot", is_gamepad, "RT" if is_gamepad else "LMB"
		)
	var exit_hint: String = _get_exit_action_label(is_gamepad)
	var move_hint: String = tr("L-Stick") if is_gamepad else "WASD"
	var zoom_hint: String = "LB / RB" if is_gamepad else tr("Wheel or +/-")
	var display_text: String = tr("CONTROLS:") + "\n"
	display_text += (tr("%s - Move Camera") % move_hint) + "\n"
	display_text += (tr("%s - Zoom In / Out") % zoom_hint) + "\n"
	display_text += (tr("%s - Switch Camera") % switch_hint) + "\n"
	display_text += (tr("%s - Exit Terminal") % exit_hint) + "\n"
	display_text += tr("Cameras Connected: %d") % total_cams

	tutorial_label.text = display_text


## Refreshes HUD prompts and viewport texture immediately on input modality changes.
func _on_input_modality_changed(_modality: int) -> void:
	if not is_controlling:
		return
	_update_status_text()
	_update_tutorial_text()
	if is_instance_valid(camera_vp):
		camera_vp.render_target_update_mode = SubViewport.UPDATE_ONCE


## Binds player to CCTV controls and disables external volumetrics.
func _on_interacted(body: Node) -> void:
	if is_controlling or _interaction_cooldown > 0.0:
		return

	var player: Player = body as Player
	if not is_instance_valid(player):
		return

	print("CCTV: Player attached to terminal screen. Freezing outside systems.")
	is_controlling = true
	current_player = player
	_interaction_cooldown = 0.3
	_update_timer = 0.0
	_idle_timer = 0.0

	_update_status_text()
	_update_tutorial_text()
	_sync_tutorial_label_visibility()
	_sync_status_label_visibility()
	if is_instance_valid(camera_vp):
		camera_vp.render_target_update_mode = SubViewport.UPDATE_ONCE

	if disable_global_volumetrics and is_instance_valid(world_env):
		if is_instance_valid(world_env.compositor):
			print("CCTV: Unhooking Compositor from WorldEnvironment.")
			_stored_compositor = world_env.compositor
			world_env.compositor = null

		if is_instance_valid(world_env.environment):
			print("CCTV: Temporarily disabling volumetric fog.")
			_stored_volumetric_state = world_env.environment.volumetric_fog_enabled
			world_env.environment.volumetric_fog_enabled = false

	if is_instance_valid(current_player.system_menu):
		current_player.system_menu.is_stunned = true

	if replace_player_camera:
		_enable_fullscreen_mode()

	_sync_process_state()


## Detaches player from terminal controls and restores world states.
func _stop_controlling() -> void:
	print("CCTV: Player detaching from monitor. Restoring world states.")
	is_controlling = false
	_interaction_cooldown = 0.3

	_sync_tutorial_label_visibility()
	_sync_status_label_visibility()

	if disable_global_volumetrics and is_instance_valid(world_env):
		if is_instance_valid(_stored_compositor):
			print("CCTV: Restoring Compositor to WorldEnvironment.")
			world_env.compositor = _stored_compositor
			_stored_compositor = null

		if is_instance_valid(world_env.environment):
			print("CCTV: Restoring volumetric fog state.")
			world_env.environment.volumetric_fog_enabled = _stored_volumetric_state

	if is_instance_valid(camera_vp):
		camera_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED

	if is_instance_valid(current_player):
		if is_instance_valid(current_player.system_menu):
			current_player.system_menu.is_stunned = false

		if replace_player_camera:
			_disable_fullscreen_mode()

	current_player = null
	_sync_process_state()


## Resolves and returns active player [Camera3D], or null if absent.
func _get_player_camera() -> Camera3D:
	print("_get_player_camera() resolving player camera instance.")
	if not is_instance_valid(current_player):
		return null

	if not is_instance_valid(current_player.camera_controller):
		return null

	var raw_cam: Variant = current_player.camera_controller.get(&"camera")
	if raw_cam is Camera3D and is_instance_valid(raw_cam):
		var cam: Camera3D = raw_cam
		return cam

	return null


## Spawns fullscreen HUD overlay and hides main 3D player camera.
func _enable_fullscreen_mode() -> void:
	print("CCTV: Constructing fullscreen HUD overlay.")
	_fullscreen_canvas = CanvasLayer.new()
	_fullscreen_canvas.layer = 100
	add_child(_fullscreen_canvas)

	_fullscreen_rect = TextureRect.new()
	_fullscreen_rect.texture = camera_vp.get_texture()
	_fullscreen_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_fullscreen_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_fullscreen_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fullscreen_canvas.add_child(_fullscreen_rect)

	var p_cam: Camera3D = _get_player_camera()
	if is_instance_valid(p_cam):
		print("CCTV: Disabling player camera cull mask.")
		_stored_player_cull_mask = p_cam.cull_mask
		p_cam.cull_mask = 0


## Frees fullscreen HUD overlay and restores main player camera cull mask.
func _disable_fullscreen_mode() -> void:
	print("CCTV: Freeing fullscreen HUD overlay and restoring player camera.")
	if is_instance_valid(_fullscreen_canvas):
		_fullscreen_canvas.queue_free()
		_fullscreen_canvas = null
		_fullscreen_rect = null

	var p_cam: Camera3D = _get_player_camera()
	if is_instance_valid(p_cam):
		print("CCTV: Restoring player camera cull mask.")
		p_cam.cull_mask = _stored_player_cull_mask


## Snaps security camera to target index in [member camera_locations].
func _set_camera(index: int) -> void:
	if index < 0 or index >= camera_locations.size():
		return

	var target_loc: Node3D = camera_locations[index]
	if not is_instance_valid(target_loc):
		return

	print("CCTV: Setting active camera location to index: ", index)
	active_cam_idx = index
	cctv_camera.global_position = target_loc.global_position

	var marker_rot: Vector3 = target_loc.global_rotation
	current_yaw = marker_rot.y
	current_pitch = marker_rot.x

	cctv_camera.rotation.y = current_yaw
	cctv_camera.rotation.x = current_pitch
	cctv_camera.rotation.z = 0.0

	_update_status_text()
	_update_tutorial_text()

	if is_instance_valid(camera_vp) and (is_controlling or _screen_is_visible):
		camera_vp.render_target_update_mode = SubViewport.UPDATE_ONCE


## Increments through connected camera markers in sequential order.
func _cycle_camera() -> void:
	var valid_indices: Array[int] = _get_valid_camera_indices()
	if valid_indices.is_empty():
		_update_status_text()
		_update_tutorial_text()
		return

	print("CCTV: Cycling camera feed index.")
	var current_pos: int = valid_indices.find(active_cam_idx)
	var next_pos: int = (current_pos + 1) % valid_indices.size()
	_set_camera(valid_indices[next_pos])


## Rotates camera yaw and pitch axes based on directional inputs.
func _pan_camera(delta: float) -> void:
	var input_dir: Vector2 = GestureInputManager.get_vector("left", "right", "forward", "backward")
	if input_dir.length_squared() < 0.01:
		return

	var pan_rad: float = deg_to_rad(pan_speed)
	current_yaw += -input_dir.x * pan_rad * delta
	current_pitch += -input_dir.y * pan_rad * delta
	current_pitch = clampf(current_pitch, deg_to_rad(-80.0), deg_to_rad(80.0))

	cctv_camera.rotation.y = current_yaw
	cctv_camera.rotation.x = current_pitch
	cctv_camera.rotation.z = 0.0


## Interpolates camera field of view toward [member target_fov].
func _handle_zoom(delta: float) -> void:
	target_fov = clampf(target_fov, min_fov, max_fov)
	cctv_camera.fov = lerpf(cctv_camera.fov, target_fov, 10.0 * delta)


## Updates screen visibility state when monitor enters player view frustum.
func _on_screen_entered() -> void:
	_screen_is_visible = true
	_sync_process_state()


## Clears screen visibility state when monitor exits player view frustum.
func _on_screen_exited() -> void:
	_screen_is_visible = false
	if not is_controlling and is_instance_valid(camera_vp):
		camera_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_sync_process_state()


## Returns whether onscreen tutorial hints are enabled in [GlobalSettings].
func _should_show_tutorials() -> bool:
	if is_instance_valid(GlobalSettings):
		return GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_GAMEPLAY,
			SettingsSchema.KEY_SHOW_TUTORIALS,
			SettingsSchema.DEFAULT_SHOW_TUTORIALS
		)
	return SettingsSchema.DEFAULT_SHOW_TUTORIALS


## Synchronizes [member tutorial_label] visibility with active control and tutorial setting.
func _sync_tutorial_label_visibility() -> void:
	if is_instance_valid(tutorial_label):
		tutorial_label.visible = is_controlling and _should_show_tutorials()


## Synchronizes [member status_label] visibility with active terminal control.
func _sync_status_label_visibility() -> void:
	if is_instance_valid(status_label):
		status_label.visible = is_controlling


## Updates [member tutorial_label] visibility live when Gameplay/show_tutorials changes.
func _on_setting_changed(section: String, key: String, value: Variant) -> void:
	if (
		section == SettingsSchema.SECTION_GAMEPLAY
		and key == SettingsSchema.KEY_SHOW_TUTORIALS
		and value is bool
	):
		if is_instance_valid(tutorial_label):
			tutorial_label.visible = is_controlling and (value as bool)


## Enables [method _process] only while controlled, on screen, or cooling down.
func _sync_process_state() -> void:
	set_process(is_controlling or _screen_is_visible or _interaction_cooldown > 0.0)
