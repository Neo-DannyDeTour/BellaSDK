## Coordinates global pause state, main menu presentation, and noclip debug flight.
class_name SystemMenuController
extends Node

# --------------------------------------
# SIGNALS
# --------------------------------------
## Emitted when the game's pause status changes.
signal pause_toggled(is_paused: bool)

## Emitted when noclip flight mode is toggled.
signal noclip_toggled(is_flying: bool)

# --------------------------------------
# CONSTANTS
# --------------------------------------
## Path to the default system menu scene loaded lazily on first pause.
const DEFAULT_MENU_SCENE_PATH: String = "res://ui/main_menu.tscn"

# --------------------------------------
# EXPORTS
# --------------------------------------
@export_category("Node References")

## The player character physics body.
@export var player_body: CharacterBody3D

## The primary gameplay camera.
@export var camera: Camera3D

## The head/eye node used for camera tilting effects.
@export var eyes: Node3D

## Collision shape representing standing height.
@export var standing_collision: CollisionShape3D

## Collision shape representing crouching height.
@export var crouching_collision: CollisionShape3D

@export_category("Menu Settings")

## Packed scene resource representing the main pause and system menu.
@export var menu_scene: PackedScene

@export_category("Noclip Settings")

## Base movement speed while sprinting in noclip mode.
@export var base_sprinting_speed: float = 6.5

## Multiplier scaling default noclip flight movement speed.
@export var default_noclip_speed_multiplier: float = 8.0

## Degrees of roll applied to the camera when strafing in noclip mode.
@export var camera_tilt_amount: float = 3.0

## Smoothing speed multiplier for camera rotations and tilts.
@export var lerp_speed: float = 15.0

# --------------------------------------
# VARIABLES
# --------------------------------------
## Indicates if debug commands (noclip) are allowed via input or events.
var is_debug_allowed: bool = OS.has_feature("debug")

## Indicates if the game is currently paused.
var is_paused: bool = false

## Indicates if an external debug menu or developer console is open.
var is_menu_open: bool = false

## Instance of the main menu [CanvasLayer].
var menu_instance: CanvasLayer

## Indicates if noclip flying is active.
var flying: bool = false

## Multiplier scaling noclip flight movement speed.
var noclip_speed_multiplier: float = 8.0

## Fallback fullbright [Environment] applied during debug mode.
var fullbright_env: Environment

## Tracks whether the player character is currently stunned.
var is_stunned: bool = false

## Cached original [Environment] applied to camera before fullbright toggle.
var _cached_camera_env: Environment = null

## Reference to the active developer console instance.
var _in_game_console: CanvasLayer = null

## Tracks whether sprint is actively held in noclip mode.
var _is_noclip_sprinting: bool = false

## Scene path currently being preloaded on a background worker thread.
var _threaded_menu_load_path: String = ""


## Lifecycle initialization connecting debug events and fullbright resources.
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	print("SystemMenuController: Initializing system menu and debug handlers.")
	noclip_speed_multiplier = default_noclip_speed_multiplier
	_setup_fullbright_environment()
	_find_console_reference()

	Utilities.safe_connect(Events.debug_menu_toggled, _on_debug_menu_toggled)
	Utilities.safe_connect(Events.console_toggled, _on_console_toggled)
	Utilities.safe_connect(Events.noclip_ui_button_pressed, toggle_noclip)
	Utilities.safe_connect(Events.fullbright_toggled, _on_fullbright_toggled)
	if is_instance_valid(SaveManager) and SaveManager.has_signal(&"load_completed"):
		Utilities.safe_connect(SaveManager.load_completed, _on_save_load_completed)

	if not is_instance_valid(menu_scene):
		_start_threaded_menu_preload()


## Disconnects global [Events] and [SaveManager] listeners when leaving the scene tree.
func _exit_tree() -> void:
	if not _threaded_menu_load_path.is_empty():
		var status: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(
			_threaded_menu_load_path
		)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			var drained: Resource = ResourceLoader.load_threaded_get(_threaded_menu_load_path)
			drained = null
			_threaded_menu_load_path = ""
	if is_instance_valid(Events):
		if Events.debug_menu_toggled.is_connected(_on_debug_menu_toggled):
			Events.debug_menu_toggled.disconnect(_on_debug_menu_toggled)
		if Events.console_toggled.is_connected(_on_console_toggled):
			Events.console_toggled.disconnect(_on_console_toggled)
		if Events.noclip_ui_button_pressed.is_connected(toggle_noclip):
			Events.noclip_ui_button_pressed.disconnect(toggle_noclip)
		if Events.fullbright_toggled.is_connected(_on_fullbright_toggled):
			Events.fullbright_toggled.disconnect(_on_fullbright_toggled)
	if is_instance_valid(SaveManager) and SaveManager.has_signal(&"load_completed"):
		if SaveManager.load_completed.is_connected(_on_save_load_completed):
			SaveManager.load_completed.disconnect(_on_save_load_completed)


## Starts a background worker-thread load of the default pause menu scene.
func _start_threaded_menu_preload() -> void:
	if not _threaded_menu_load_path.is_empty():
		return
	var err: Error = ResourceLoader.load_threaded_request(DEFAULT_MENU_SCENE_PATH, "PackedScene")
	if err == OK:
		_threaded_menu_load_path = DEFAULT_MENU_SCENE_PATH


## Locates and caches the developer console reference in the root tree.
func _find_console_reference() -> void:
	print("SystemMenuController: Locating in-game console instance.")
	# dynamic-autoload-lookup: ignore -- InGameConsole is a .tscn autoload (loader-thread safe)
	if has_node("/root/InGameConsole"):
		# dynamic-autoload-lookup: ignore -- InGameConsole is a .tscn autoload (loader-thread safe)
		_in_game_console = get_node_or_null("/root/InGameConsole") as CanvasLayer
	else:
		_in_game_console = get_node_or_null("/root/Console") as CanvasLayer


## Lazily loads and instantiates the menu scene on demand and attaches it safely.
func _setup_menu() -> void:
	if is_instance_valid(menu_instance):
		return

	print("SystemMenuController: Lazily setting up system menu scene.")
	if not is_instance_valid(menu_scene):
		if not _threaded_menu_load_path.is_empty():
			var status: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(
				_threaded_menu_load_path
			)
			if (
				status == ResourceLoader.THREAD_LOAD_LOADED
				or status == ResourceLoader.THREAD_LOAD_IN_PROGRESS
			):
				menu_scene = (
					ResourceLoader.load_threaded_get(_threaded_menu_load_path) as PackedScene
				)
			_threaded_menu_load_path = ""
		if not is_instance_valid(menu_scene):
			menu_scene = ResourceLoader.load(DEFAULT_MENU_SCENE_PATH) as PackedScene
		if not is_instance_valid(menu_scene):
			push_error(
				"SystemMenuController: Failed to load menu_scene from " + DEFAULT_MENU_SCENE_PATH
			)
			return

	var scene_node: Node = menu_scene.instantiate()
	if not is_instance_valid(scene_node):
		push_error("SystemMenuController: Failed to instantiate menu_scene.")
		return

	menu_instance = scene_node as CanvasLayer
	if is_instance_valid(menu_instance):
		add_child(menu_instance)
		menu_instance.hide()
		print("SystemMenuController: Menu instance initialized successfully.")
	else:
		push_error("SystemMenuController: menu_scene root is not a CanvasLayer.")
		scene_node.queue_free()


## Builds the environment configuration used for fullbright debug viewing.
func _setup_fullbright_environment() -> void:
	print("SystemMenuController: Building fullbright Environment resource.")
	fullbright_env = Environment.new()
	fullbright_env.background_mode = Environment.BG_COLOR
	fullbright_env.background_color = Color(0.5, 0.5, 0.5)
	fullbright_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	fullbright_env.ambient_light_color = Color.WHITE
	fullbright_env.ambient_light_energy = 2.0

	fullbright_env.ssao_enabled = false
	fullbright_env.ssil_enabled = false
	fullbright_env.sdfgi_enabled = false
	fullbright_env.glow_enabled = false


# --------------------------------------
# INPUT HANDLING
# --------------------------------------
## Intercepts unhandled [InputEvent] actions such as pause and noclip hotkeys.
## [param event] The unhandled input event being processed.
func _unhandled_input(event: InputEvent) -> void:
	if _is_console_active():
		return

	if event.is_action_pressed(&"exit") and not event.is_echo():
		if _is_player_dead():
			return
		print("SystemMenuController: exit intercepted. Toggling pause.")
		toggle_pause()
		get_viewport().set_input_as_handled()
		return

	if is_paused or is_menu_open:
		get_viewport().set_input_as_handled()
		return

	if flying and event is InputEventMouseButton and event.is_pressed():
		var mouse_event: InputEventMouseButton = event
		if mouse_event.button_index == MOUSE_BUTTON_WHEEL_UP:
			noclip_speed_multiplier = minf(100.0, noclip_speed_multiplier * 1.1)
			print("SystemMenuController: Noclip speed increased to ", noclip_speed_multiplier)
			var effective_speed: float = (
				noclip_speed_multiplier * (2.0 if _is_noclip_sprinting else 1.0)
			)
			Events.noclip_speed_changed.emit(effective_speed)
			get_viewport().set_input_as_handled()
			return
		if mouse_event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			noclip_speed_multiplier = maxf(0.1, noclip_speed_multiplier * 0.9)
			print("SystemMenuController: Noclip speed decreased to ", noclip_speed_multiplier)
			var effective_speed: float = (
				noclip_speed_multiplier * (2.0 if _is_noclip_sprinting else 1.0)
			)
			Events.noclip_speed_changed.emit(effective_speed)
			get_viewport().set_input_as_handled()
			return

	if is_debug_allowed and event.is_action_pressed(&"noclip", false):
		if _is_player_dead():
			return
		print("SystemMenuController: Noclip hotkey intercepted.")
		toggle_noclip()
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"quicksave", false):
		if _is_player_dead():
			return
		print("SystemMenuController: Quicksave hotkey intercepted.")
		_trigger_quicksave()
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"quickload", false):
		print("SystemMenuController: Quickload hotkey intercepted.")
		_trigger_quickload()
		get_viewport().set_input_as_handled()
		return


## Triggers a dedicated quicksave and emits a brief HUD hint.
func _trigger_quicksave() -> void:
	if _is_player_dead():
		return
	if is_instance_valid(SaveManager):
		SaveManager.quicksave()
	if is_instance_valid(Events):
		Events.hint_requested.emit(tr("Quicksaved"), 2.0)


## Triggers a quickload if a quicksave exists, otherwise shows a HUD hint.
func _trigger_quickload() -> void:
	if is_instance_valid(SaveManager):
		var started: bool = SaveManager.quickload()
		if is_instance_valid(Events):
			if started:
				Events.hint_requested.emit(tr("Loading Quicksave..."), 2.0)
			else:
				Events.hint_requested.emit(tr("No quicksave found."), 2.0)


## Checks if the developer console overlay is actively displayed.
## Returns [code]true[/code] if console reference is valid and visible.
func _is_console_active() -> bool:
	if not is_instance_valid(_in_game_console):
		_find_console_reference()
	return is_instance_valid(_in_game_console) and _in_game_console.visible


## Checks whether the associated player body is currently marked as dead.
func _is_player_dead() -> bool:
	if not is_instance_valid(player_body):
		return false
	if player_body is Player:
		return (player_body as Player).is_dead
	var raw_dead: Variant = player_body.get(&"is_dead")
	return raw_dead is bool and (raw_dead as bool)


## Checks if sprint input action is currently held down.
## Returns [code]true[/code] if sprint action is actively pressed.
func _is_sprint_active() -> bool:
	if is_instance_valid(GestureInputManager) and GestureInputManager.is_action_pressed("sprint"):
		return true
	return Input.is_action_pressed(&"sprint")


# --------------------------------------
# META LOGIC
# --------------------------------------
## Toggles the global pause state and shows or hides the system menu instance.
func toggle_pause() -> void:
	is_paused = not is_paused
	get_tree().paused = is_paused
	print("SystemMenuController: toggle_pause() called. Paused state: ", is_paused)

	if is_paused:
		_setup_menu()
		if is_instance_valid(menu_instance):
			menu_instance.show()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		if is_instance_valid(menu_instance):
			if menu_instance.has_method(&"reset_confirm_dialogs"):
				menu_instance.call(&"reset_confirm_dialogs")
			if menu_instance.has_method("_return_to_main_buttons"):
				menu_instance.call("_return_to_main_buttons")
			menu_instance.hide()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		if is_instance_valid(camera):
			camera.current = true
		if is_instance_valid(GraphicsManager):
			var tree: SceneTree = get_tree()
			if is_instance_valid(tree) and is_instance_valid(tree.root):
				tree.root.disable_3d = false
			if is_instance_valid(tree) and is_instance_valid(tree.current_scene):
				tree.current_scene.process_mode = Node.PROCESS_MODE_INHERIT
			GraphicsManager.commit_gameplay_pipeline()

	pause_toggled.emit(is_paused)


## Handles [signal SaveManager.load_completed] by closing active pause UI and resuming gameplay.
func _on_save_load_completed(_base_path: String, _same_level: bool) -> void:
	force_resume_from_load()


## Resets pause state, hides the system menu, restores gameplay pipeline, and emits pause_toggled.
func force_resume_from_load() -> void:
	is_paused = false
	var tree: SceneTree = get_tree()
	if is_instance_valid(tree):
		tree.paused = false

	if is_instance_valid(menu_instance):
		if menu_instance.has_method("_return_to_main_buttons"):
			menu_instance.call("_return_to_main_buttons")
		menu_instance.hide()

	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if is_instance_valid(camera):
		camera.current = true
	if is_instance_valid(GraphicsManager):
		if is_instance_valid(tree) and is_instance_valid(tree.root):
			tree.root.disable_3d = false
		if is_instance_valid(tree) and is_instance_valid(tree.current_scene):
			tree.current_scene.process_mode = Node.PROCESS_MODE_INHERIT
		GraphicsManager.commit_gameplay_pipeline()

	pause_toggled.emit(false)


## Tracks whether an external debug menu is opened.
## [param is_open] Target visibility state of the debug menu.
func _on_debug_menu_toggled(is_open: bool) -> void:
	is_menu_open = is_open
	print("SystemMenuController: _on_debug_menu_toggled() called. Open state: ", is_open)


## Tracks whether the developer console overlay is opened.
## [param is_open] Target visibility state of the developer console.
func _on_console_toggled(is_open: bool) -> void:
	print("SystemMenuController: _on_console_toggled() called. Open state: ", is_open)


## Handles fullbright debug rendering toggling across the active scene.
## [param is_fullbright] True if fullbright mode should be enabled.
func _on_fullbright_toggled(is_fullbright: bool) -> void:
	print("SystemMenuController: _on_fullbright_toggled() called. Active: ", is_fullbright)
	if not is_instance_valid(camera):
		return

	if is_fullbright:
		_cached_camera_env = camera.environment
		camera.environment = fullbright_env
	else:
		camera.environment = _cached_camera_env
		_cached_camera_env = null

	var sun: DirectionalLight3D = (
		get_tree().get_first_node_in_group("sun")
		if get_tree().get_first_node_in_group("sun") is DirectionalLight3D
		else null
	)
	if is_instance_valid(sun):
		sun.visible = not is_fullbright
		sun.shadow_enabled = not is_fullbright


# --------------------------------------
# NOCLIP LOGIC
# --------------------------------------
## Toggles the noclip state, disabling player physics collisions and gravities.
func toggle_noclip() -> void:
	if not is_debug_allowed or _is_player_dead():
		return

	print("SystemMenuController: toggle_noclip() called.")
	flying = not flying

	if is_instance_valid(standing_collision):
		standing_collision.disabled = flying
	if is_instance_valid(crouching_collision):
		crouching_collision.disabled = flying

	if flying:
		print("SystemMenuController: Noclip ON")
		if is_instance_valid(player_body):
			player_body.velocity.y = 0.0
	else:
		print("SystemMenuController: Noclip OFF")
		if is_instance_valid(player_body):
			player_body.velocity = Vector3.ZERO

			var loco: Node = player_body.get("locomotion_component")
			if is_instance_valid(loco):
				loco.set("last_velocity", Vector3.ZERO)

	Events.noclip_toggled.emit(flying)
	if flying:
		_is_noclip_sprinting = _is_sprint_active()
		var effective_speed: float = (
			noclip_speed_multiplier * (2.0 if _is_noclip_sprinting else 1.0)
		)
		Events.noclip_speed_changed.emit(effective_speed)
	else:
		_is_noclip_sprinting = false
	noclip_toggled.emit(flying)


## Calculates frame velocity and applies direct translations during noclip flight.
## [param delta] Frame execution delta time in seconds.
func process_noclip(delta: float) -> void:
	if not flying or not is_instance_valid(player_body):
		return

	var is_sprint: bool = _is_sprint_active()
	if is_sprint != _is_noclip_sprinting:
		_is_noclip_sprinting = is_sprint
		var effective_speed: float = (
			noclip_speed_multiplier * (2.0 if _is_noclip_sprinting else 1.0)
		)
		print("SystemMenuController: Noclip sprint state changed -> ", _is_noclip_sprinting)
		Events.noclip_speed_changed.emit(effective_speed)

	var input_dir: Vector2 = GestureInputManager.get_vector("left", "right", "forward", "backward")
	var basis: Basis = camera.global_transform.basis

	var fly_dir: Vector3 = basis * Vector3(input_dir.x, 0.0, input_dir.y)
	var vertical_input: float = GestureInputManager.get_axis("crouch", "jump")

	fly_dir += Vector3.UP * vertical_input
	fly_dir = fly_dir.normalized()

	var current_multiplier: float = noclip_speed_multiplier * (2.0 if _is_noclip_sprinting else 1.0)
	var current_speed: float = base_sprinting_speed * current_multiplier

	if fly_dir.length() > 0.0:
		player_body.velocity = fly_dir * current_speed
	else:
		player_body.velocity = Vector3.ZERO

	player_body.global_position += player_body.velocity * delta
