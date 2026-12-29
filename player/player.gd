## Central coordinator for player locomotion, camera, input, and environment interactions.
class_name Player
extends CharacterBody3D

## Emitted when an Advisor psychic distortion pulse finishes on the player UI.
signal psychic_pulse_finished

## Group name identifier for detecting sand ground surfaces.
const GROUP_SAND: StringName = &"sand"

## Group name identifier for detecting ice ground surfaces.
const GROUP_ICE: StringName = &"ice"

## Group name identifier for save serialization.
const GROUP_SAVEABLE: StringName = &"saveable"

## Group name identifier for player entity lookup.
const GROUP_PLAYER: StringName = &"player"

## State machine identifier for grounded movement.
const STATE_GROUND: StringName = &"Ground"

## State machine identifier for airborne movement.
const STATE_AIR: StringName = &"Air"

## State machine identifier for terminal interaction.
const STATE_TERMINAL: StringName = &"Terminal"

## State machine identifier for machine lock.
const STATE_MACHINE_LOCK: StringName = &"MachineLock"

## State machine identifier for path sliding.
const STATE_PATH_SLIDE: StringName = &"PathSlide"

## State machine identifier for vacuum tube transport.
const STATE_TUBE: StringName = &"Tube"

## Gesture action identifier for environment description.
const ACTION_DESCRIBE: StringName = &"describe_surroundings"

## Gesture action identifier for sonar ping.
const ACTION_SONAR: StringName = &"sonar_ping"

## Signal identifier for surroundings description request.
const SIG_DESCRIBE: StringName = &"describe_surroundings_requested"

## Signal identifier for sonar ping request.
const SIG_SONAR: StringName = &"sonar_ping_requested"

## Signal identifier for player death broadcast.
const SIG_PLAYER_DIED: StringName = &"player_died"

## Signal identifier for primary camera registration.
const SIG_CAMERA_REGISTERED: StringName = &"player_camera_registered"

## Signal identifier for health mutation requests.
const SIG_HEALTH_SET: StringName = &"player_health_set_requested"

## Signal identifier for instant kill requests.
const SIG_KILL_REQ: StringName = &"player_kill_requested"

## Signal identifier for teleportation requests.
const SIG_TELEPORT_REQ: StringName = &"teleport_requested"

## Signal identifier for flight mode toggles.
const SIG_FLIGHT_TOGGLED: StringName = &"flight_mode_toggled"

## Signal identifier for cinematic lock toggles.
const SIG_CINEMATIC_LOCK: StringName = &"player_cinematic_lock_requested"

## Signal identifier for wolf mode transformation.
const SIG_WOLF_TOGGLED: StringName = &"wolf_mode_toggled"

## Signal identifier for Advisor psychic pulse completion.
const SIG_PSYCHIC_FINISHED: StringName = &"advisor_psychic_pulse_finished"

## Optional external scene path for first-person wolf claw overlay.
const WOLF_HANDS_SCENE_PATH: String = "res://assets/weapons/wolf_hands.tscn"

## Optional external scene path for Bella first-person / shadow body rig.
const BELLA_BODY_SCENE_PATH: String = "res://npcs/bella/bella_player.tscn"

## Optional external texture path for legacy reflection preview sprite.
const REFLECTION_SPRITE_PATH: String = "res://assets/images/Concept/BellaInGameReflection.png"

@export_category("Core Modules")

## Handles physics, gravity, and state machine locomotion updates.
@export var locomotion_component: PlayerLocomotionComponent

## Handles raycasting, item holding, and machine interactions.
@export var interaction_component: PlayerInteractionComponent

## Handles external triggers such as water, rain, updrafts, and ladders.
@export var environment_component: PlayerEnvironmentComponent

## Manages player health, damage calculation, and stat serialization.
@export var stats_component: PlayerStatsComponent

## Root [StateMachine] managing active player character states.
@export var state_machine: StateMachine

@export_category("System References")

## Controls camera orientation, positioning, and camera shake.
@export var camera_controller: CameraController

## Manages system menus, pause state, and developer noclip modes.
@export var system_menu: SystemMenuController

## Reference to main UI controller for HUD and screen overlays.
@export var ui_controller: UIController

## First-person claw overlay node displayed during wolf transformation.
@export var wolf_hands: Node3D

## Reference to global UI console overlay for debug commands.
var in_game_console: CanvasLayer

## Manages flashlight toggling and battery consumption.
var flashlight_controller: FlashlightController

## Tracks whether player character is dead to block inputs.
var is_dead: bool = false

## Tracks whether the player is currently standing on sand.
var is_on_sand_surface: bool = false

## Tracks whether the player is currently standing on ice.
var is_on_ice_surface: bool = false

## Tracks whether the player is interacting with a terminal.
var is_in_terminal_mode: bool = false

## Indicates if movement and camera look are locked by a terminal.
var is_terminal_locked: bool = false

## Sensitivity scale applied to mouse look during terminal interaction.
var terminal_mouse_sensitivity_scale: float = 1.0

## Tracks whether a cinematic sequence locks player input and physics.
var is_cinematic_locked: bool = false

## Tracks whether the player is currently in wolf form.
var is_wolf_mode: bool = false

## Local reference to the player's [HealthComponent] instance.
@onready var health_component: HealthComponent = (
	get_node_or_null("Components/HealthComponent") as HealthComponent
)

## The [FactionComponent] governing player faction allegiance.
@onready var faction_component: FactionComponent = (
	get_node_or_null("Components/FactionComponent") as FactionComponent
)

## Cached weapon inventory component for suppressing armaments.
@onready var weapon_inventory_component: WeaponInventoryComponent = (
	get_node_or_null("Components/WeaponInventoryComponent") as WeaponInventoryComponent
)

## Local reference to the screen drunk effect controller.
@onready var drunk_effect: CanvasLayer = get_node_or_null("DrunkEffect") as CanvasLayer

## Local reference to Bella's first-person / shadow body controller.
@onready var bella_body: PlayerBodyController = (
	get_node_or_null("BellaBody") if get_node_or_null("BellaBody") is PlayerBodyController else null
)

## Tracks whether psychic brace stretched-hands pose is active.
var _is_psychic_bracing: bool = false

## Remembers weapon holder visibility prior to psychic brace suppression.
var _weapon_holder_was_visible: bool = true

## Cached [InputHelper] autoload reference to avoid per-frame root lookups.
var _input_helper: Node = null


## Initializes groups, subcomponents, and global singleton bindings.
func _ready() -> void:
	print("Player: Initializing character controller.")
	assert(is_instance_valid(locomotion_component), "Player: Missing locomotion_component.")
	assert(is_instance_valid(interaction_component), "Player: Missing interaction_component.")
	assert(is_instance_valid(environment_component), "Player: Missing environment_component.")
	assert(is_instance_valid(camera_controller), "Player: Missing camera_controller.")

	add_to_group(GROUP_SAVEABLE)
	add_to_group(GROUP_PLAYER)
	_resolve_optional_player_assets()

	if is_instance_valid(Global):
		Global.main = self

	_capture_mouse()
	activate_gameplay_camera()

	# dynamic-autoload-lookup: ignore -- InGameConsole is a .tscn autoload (loader-thread safe)
	var console_node: Node = get_node_or_null("/root/InGameConsole")
	if not is_instance_valid(console_node):
		console_node = get_node_or_null("/root/Console")
	in_game_console = console_node as CanvasLayer
	_input_helper = get_node_or_null("/root/InputHelper")

	if not is_instance_valid(ui_controller):
		ui_controller = get_node_or_null("UI") as UIController

	if is_instance_valid(system_menu):
		system_menu.process_mode = Node.PROCESS_MODE_ALWAYS
		Utilities.safe_connect(system_menu.pause_toggled, _on_system_menu_pause_toggled)
	if is_instance_valid(ui_controller):
		ui_controller.process_mode = Node.PROCESS_MODE_ALWAYS
	if is_instance_valid(in_game_console):
		in_game_console.process_mode = Node.PROCESS_MODE_ALWAYS

	if is_instance_valid(locomotion_component):
		locomotion_component.initialize(self)
	if is_instance_valid(interaction_component):
		interaction_component.initialize(self)
	if is_instance_valid(environment_component):
		environment_component.initialize(self)
	if is_instance_valid(stats_component):
		stats_component.initialize(self)

	if is_instance_valid(health_component):
		Utilities.safe_connect(health_component.died, _on_player_died)

	Utilities.safe_connect(Events.player_health_set_requested, _on_health_set_requested)
	Utilities.safe_connect(Events.player_kill_requested, _on_player_died)
	Utilities.safe_connect(Events.teleport_requested, teleport_to)
	Utilities.safe_connect(Events.flight_mode_toggled, _on_flight_mode_toggled)
	Utilities.safe_connect(Events.player_cinematic_lock_requested, _on_cinematic_lock_requested)
	Utilities.safe_connect(Events.wolf_mode_toggled, set_wolf_mode)
	Utilities.safe_connect(
		Events.advisor_psychic_pulse_finished, _on_advisor_psychic_pulse_finished
	)
	_apply_molotok_playtest_spawn_override()


## Consumes any transient Molotok play-from-camera spawn override when launched from the editor.
func _apply_molotok_playtest_spawn_override() -> void:
	if not OS.has_feature("editor"):
		return
	if not is_inside_tree():
		return
	var tree: SceneTree = get_tree()
	if not is_instance_valid(tree) or not is_instance_valid(tree.current_scene):
		return
	var active_scene_path: String = tree.current_scene.scene_file_path
	if active_scene_path.is_empty():
		return
	var request: Dictionary = MolotokPlaytestRequest.consume(active_scene_path)
	if request.is_empty():
		return
	var raw_pos: Variant = request.get("spawn_position")
	if raw_pos is Vector3:
		global_position = raw_pos as Vector3
	if is_instance_valid(locomotion_component):
		locomotion_component.reset_momentum()
	var raw_yaw: Variant = request.get("spawn_yaw", 0.0)
	var raw_pitch: Variant = request.get("spawn_pitch", 0.0)
	var spawn_yaw: float = float(raw_yaw) if (raw_yaw is float or raw_yaw is int) else 0.0
	var spawn_pitch: float = float(raw_pitch) if (raw_pitch is float or raw_pitch is int) else 0.0
	var clamped_pitch: float = clampf(spawn_pitch, deg_to_rad(-89.0), deg_to_rad(89.0))
	if is_instance_valid(camera_controller):
		camera_controller.apply_saved_rotation(clamped_pitch, spawn_yaw)
		camera_controller.reset_head_yaw()


## Disconnects global event bus signals when removed from the scene tree.
func _exit_tree() -> void:
	if (
		is_instance_valid(system_menu)
		and system_menu.pause_toggled.is_connected(_on_system_menu_pause_toggled)
	):
		system_menu.pause_toggled.disconnect(_on_system_menu_pause_toggled)
	if Events.player_health_set_requested.is_connected(_on_health_set_requested):
		Events.player_health_set_requested.disconnect(_on_health_set_requested)
	if Events.player_kill_requested.is_connected(_on_player_died):
		Events.player_kill_requested.disconnect(_on_player_died)
	if Events.teleport_requested.is_connected(teleport_to):
		Events.teleport_requested.disconnect(teleport_to)
	if Events.flight_mode_toggled.is_connected(_on_flight_mode_toggled):
		Events.flight_mode_toggled.disconnect(_on_flight_mode_toggled)
	if Events.player_cinematic_lock_requested.is_connected(_on_cinematic_lock_requested):
		Events.player_cinematic_lock_requested.disconnect(_on_cinematic_lock_requested)
	if Events.wolf_mode_toggled.is_connected(set_wolf_mode):
		Events.wolf_mode_toggled.disconnect(set_wolf_mode)
	if Events.advisor_psychic_pulse_finished.is_connected(_on_advisor_psychic_pulse_finished):
		Events.advisor_psychic_pulse_finished.disconnect(_on_advisor_psychic_pulse_finished)


## Lazily mounts optional external player subscenes and textures via [AssetResolver].
func _resolve_optional_player_assets() -> void:
	if not is_instance_valid(wolf_hands):
		var cam_node: Node = get_node_or_null("Head/Eyes/Camera3D")
		if is_instance_valid(cam_node):
			var existing_hands: Node = cam_node.get_node_or_null("WolfHands")
			if existing_hands is Node3D:
				wolf_hands = existing_hands as Node3D
			else:
				var hands_inst: Node = AssetResolver.instantiate_optional_scene(
					WOLF_HANDS_SCENE_PATH, &"player_models"
				)
				if hands_inst is Node3D:
					hands_inst.name = "WolfHands"
					cam_node.add_child(hands_inst)
					wolf_hands = hands_inst as Node3D

	if not is_instance_valid(bella_body):
		var body_inst: Node = AssetResolver.instantiate_optional_scene(
			BELLA_BODY_SCENE_PATH, &"player_models"
		)
		if body_inst is Node3D:
			var body_3d: Node3D = body_inst as Node3D
			body_3d.name = "BellaBody"
			body_3d.position = Vector3(0.0, 0.0, 0.08)
			body_3d.set(&"player", self)
			body_3d.set(&"locomotion_component", locomotion_component)
			body_3d.set(&"camera_controller", camera_controller)
			body_3d.set(&"weapon_inventory_component", weapon_inventory_component)
			add_child(body_3d)
			if body_3d is PlayerBodyController:
				bella_body = body_3d as PlayerBodyController

	var reflection_sprite: Sprite3D = get_node_or_null("Sprite3D") as Sprite3D
	if is_instance_valid(reflection_sprite) and reflection_sprite.texture == null:
		var sprite_res: Resource = AssetResolver.try_load(
			REFLECTION_SPRITE_PATH, &"player_textures"
		)
		if sprite_res is Texture2D:
			reflection_sprite.texture = sprite_res as Texture2D


## Routes mouse motion events to the [CameraController].
func _input(event: InputEvent) -> void:
	if _is_input_blocked():
		return

	var motion_event: InputEventMouseMotion = event as InputEventMouseMotion
	if not motion_event or is_terminal_locked:
		return

	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if is_instance_valid(camera_controller) and is_instance_valid(interaction_component):
			if not is_zero_approx(terminal_mouse_sensitivity_scale - 1.0):
				motion_event = motion_event.duplicate() as InputEventMouseMotion
				motion_event.relative *= terminal_mouse_sensitivity_scale

			camera_controller.handle_mouse_input(
				motion_event,
				interaction_component.is_in_terminal_mode,
				interaction_component.is_heavy_lifting,
				interaction_component.heavy_lift_yaw_base
			)


## Forwards unhandled input events to the [member interaction_component].
func _unhandled_input(event: InputEvent) -> void:
	if _is_input_blocked():
		return

	if is_instance_valid(interaction_component):
		interaction_component.process_unhandled_input(event)


## Polls gamepad right-stick look axes each frame when player camera input is active.
func _process(delta: float) -> void:
	if _is_input_blocked() or is_terminal_locked:
		return

	if not is_instance_valid(camera_controller) or not is_instance_valid(interaction_component):
		return

	var joypad_id: int = InputHelper.get_active_joypad_id() if is_instance_valid(InputHelper) else 0

	var raw_stick: Vector2 = CameraController.poll_right_stick(joypad_id)
	camera_controller.handle_stick_input(
		raw_stick,
		delta,
		interaction_component.is_in_terminal_mode,
		interaction_component.is_heavy_lifting,
		interaction_component.heavy_lift_yaw_base,
		terminal_mouse_sensitivity_scale
	)


## Executes physics processing, locomotion, and surface detection.
func _physics_process(delta: float) -> void:
	var in_terminal_state: bool = (
		is_terminal_locked
		or (is_instance_valid(state_machine) and state_machine.is_in_state(STATE_TERMINAL))
	)

	if in_terminal_state:
		velocity = Vector3.ZERO
		if is_instance_valid(locomotion_component):
			locomotion_component.set_physics_active(false)

		if is_instance_valid(interaction_component):
			interaction_component.process_interaction(delta)
		return

	var is_blocked: bool = _is_input_blocked()
	var is_flying: bool = is_instance_valid(system_menu) and system_menu.flying
	var disable_states: bool = is_blocked or is_flying

	if is_instance_valid(state_machine):
		var target_mode: ProcessMode = (
			Node.PROCESS_MODE_DISABLED if disable_states else Node.PROCESS_MODE_INHERIT
		)
		if state_machine.process_mode != target_mode:
			state_machine.process_mode = target_mode

	if is_blocked:
		if is_instance_valid(locomotion_component):
			locomotion_component.set_physics_active(false)
		velocity = Vector3.ZERO
		return

	_handle_describe_input()

	if (
		is_instance_valid(GestureInputManager)
		and GestureInputManager.is_action_just_triggered(ACTION_SONAR)
	):
		print("Player: Sonar ping triggered via gesture manager.")
		Events.sonar_ping_requested.emit(self)

	if is_flying:
		if is_instance_valid(locomotion_component):
			locomotion_component.set_physics_active(false)
		system_menu.process_noclip(delta)
		if is_instance_valid(camera_controller):
			var noclip_input: Vector2 = GestureInputManager.get_vector(
				"left", "right", "forward", "backward"
			)
			var is_sprint: bool = GestureInputManager.is_action_pressed("sprint")
			camera_controller.update_noclip_camera(delta, noclip_input, is_sprint)
		if is_instance_valid(interaction_component):
			interaction_component.process_interaction(delta)
		return

	if is_instance_valid(locomotion_component):
		locomotion_component.set_physics_active(true)
		locomotion_component.process_movement(delta)

	_update_floor_surface_detection()

	if is_instance_valid(environment_component):
		environment_component.process_environment_physics(delta)

	if is_instance_valid(interaction_component):
		interaction_component.process_interaction(delta)


## Configures the mouse look sensitivity multiplier for terminal interfaces.
func set_terminal_mouse_sensitivity_scale(p_scale: float) -> void:
	print("Player: Setting terminal mouse sensitivity scale to: ", p_scale)
	terminal_mouse_sensitivity_scale = p_scale


## Forwards ladder entrance notifications to [member environment_component].
func enter_ladder(ladder_node: Node3D) -> void:
	print("Player: Forwarding ladder enter to EnvironmentComponent.")
	if is_instance_valid(environment_component):
		environment_component.enter_ladder(ladder_node)


## Forwards ladder exit notifications to [member environment_component].
func exit_ladder(ladder_node: Node3D) -> void:
	print("Player: Forwarding ladder exit to EnvironmentComponent.")
	if is_instance_valid(environment_component):
		environment_component.exit_ladder(ladder_node)


## Transitions locomotion into swimming state for water volumes.
func enter_water(water_volume: Node3D) -> void:
	print("Player: Forwarding water enter to EnvironmentComponent.")
	if is_instance_valid(environment_component):
		environment_component.enter_water(water_volume)


## Restores default locomotion upon leaving water volumes.
func exit_water(water_volume: Node3D) -> void:
	print("Player: Forwarding water exit to EnvironmentComponent.")
	if is_instance_valid(environment_component):
		environment_component.exit_water(water_volume)


## Applies vertical updraft force to [member environment_component].
func enter_updraft(strength: float, top_y: float) -> void:
	print("Player: Forwarding updraft enter to EnvironmentComponent.")
	if is_instance_valid(environment_component):
		environment_component.enter_updraft(strength, top_y)


## Notifies [member environment_component] of leaving updraft volume.
func exit_updraft() -> void:
	print("Player: Forwarding updraft exit to EnvironmentComponent.")
	if is_instance_valid(environment_component):
		environment_component.exit_updraft()


## Teleports player to [param new_position] with brief stun period.
func teleport_to(new_position: Vector3, stun_time: float = 0.1) -> void:
	print("Player: Teleporting player to: ", new_position)
	global_position = new_position
	if is_instance_valid(locomotion_component):
		locomotion_component.reset_momentum()

	if stun_time > 0.0 and is_instance_valid(system_menu):
		system_menu.is_stunned = true
		Utilities.delay_call(self, stun_time, func() -> void: system_menu.is_stunned = false)


## Registers an active monkey bar handle on [member environment_component].
func set_available_monkey_bar(bar_node: Node3D) -> void:
	print("Player: Setting active monkey bar handle.")
	if is_instance_valid(environment_component):
		environment_component.available_monkey_bar = bar_node


## Clears active monkey bar handle on [member environment_component].
func clear_available_monkey_bar(bar_node: Node3D) -> void:
	print("Player: Clearing active monkey bar handle.")
	if (
		is_instance_valid(environment_component)
		and environment_component.available_monkey_bar == bar_node
	):
		environment_component.available_monkey_bar = null


## Returns true if zipline interaction cooldown is currently active.
func has_zipline_cooldown() -> bool:
	if is_instance_valid(environment_component):
		return environment_component.zipline_cooldown > 0.0
	return false


## Toggles visibility of equipped glider mesh.
func set_glider_visible(p_is_visible: bool) -> void:
	print("Player: Updating glider mesh visibility: ", p_is_visible)
	if (
		is_instance_valid(interaction_component)
		and is_instance_valid(interaction_component.held_item)
	):
		var item: RigidBody3D = interaction_component.held_item
		if item.has_method(&"set_glider_mesh_visible"):
			item.call(&"set_glider_mesh_visible", p_is_visible)


## Focuses camera and input on the specified [param terminal] node.
func enter_terminal_mode(terminal: Node3D) -> void:
	print("Player: Entering terminal focus mode.")
	is_in_terminal_mode = true
	velocity = Vector3.ZERO

	var captures_wasd: bool = false
	if is_instance_valid(terminal):
		var wasd_variant: Variant = terminal.get(&"captures_wasd")
		captures_wasd = wasd_variant == true

	var lock_for_non_mouse: bool = (
		is_instance_valid(UIFocusManager) and UIFocusManager.is_using_keyboard_or_gamepad()
	)
	if (captures_wasd or lock_for_non_mouse) and is_instance_valid(state_machine):
		state_machine.transition_to(STATE_TERMINAL, {"terminal": terminal})

	if is_instance_valid(interaction_component):
		interaction_component.is_in_terminal_mode = true
		if is_instance_valid(interaction_component.interaction_scanner):
			interaction_component.interaction_scanner.enter_terminal_mode(terminal)


## Activates primary player camera as the current viewport camera.
func activate_gameplay_camera() -> void:
	print("Player: Re-asserting primary gameplay camera.")
	if is_instance_valid(camera_controller) and is_instance_valid(camera_controller.camera):
		camera_controller.camera.make_current()
		Events.player_camera_registered.emit(camera_controller.camera)


## Exits terminal mode and restores default camera and movement control.
func exit_terminal_mode() -> void:
	if not is_in_terminal_mode and not is_terminal_locked:
		return

	print("Player: Restoring movement and camera look.")
	is_in_terminal_mode = false
	is_terminal_locked = false
	terminal_mouse_sensitivity_scale = 1.0

	if is_instance_valid(locomotion_component):
		locomotion_component.set_physics_active(true)

	if is_instance_valid(state_machine) and state_machine.is_in_state(STATE_TERMINAL):
		state_machine.transition_to(STATE_GROUND)

	if is_instance_valid(interaction_component):
		interaction_component.is_in_terminal_mode = false
		if is_instance_valid(interaction_component.interaction_scanner):
			interaction_component.interaction_scanner.exit_terminal_mode()


## Updates machine lock state and transitions state machine.
func set_machine_lock(locked: bool) -> void:
	print("Player: Setting machine lock state to: ", locked)
	if is_instance_valid(interaction_component):
		interaction_component.is_operating_machine = locked

	if is_instance_valid(state_machine):
		if locked:
			state_machine.transition_to(STATE_MACHINE_LOCK)
		else:
			state_machine.transition_to(STATE_GROUND)


## Engages machine operation mode and zeroes velocity momentum.
func start_operating_machine(capture_mouse: bool = false) -> void:
	print("Player: Engaging machine operation. capture_mouse: ", capture_mouse)
	if is_instance_valid(interaction_component):
		interaction_component.is_operating_machine = true

	if is_instance_valid(locomotion_component):
		locomotion_component.reset_momentum()

	if is_instance_valid(state_machine):
		var msg: Dictionary = {"capture_mouse": capture_mouse}
		state_machine.transition_to(STATE_MACHINE_LOCK, msg)


## Disengages machine operation mode and restores default controls.
func stop_operating_machine() -> void:
	print("Player: Disengaging machine operation.")
	if is_instance_valid(interaction_component):
		interaction_component.is_operating_machine = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	if is_instance_valid(state_machine):
		state_machine.transition_to(STATE_GROUND)


## Returns serialized player position, rotation, weapon inventory, and component stats.
func get_save_data() -> Dictionary:
	print("Player: Serializing state data.")
	var data: Dictionary = {}
	if is_instance_valid(stats_component):
		data = stats_component.get_save_data()

	data["pos_x"] = global_position.x
	data["pos_y"] = global_position.y
	data["pos_z"] = global_position.z
	data["rot_y"] = global_rotation.y

	if is_instance_valid(camera_controller):
		data["head_rot_x"] = camera_controller.global_rotation.x
		data["head_rot_y"] = camera_controller.global_rotation.y

	var inv: WeaponInventoryComponent = _resolve_weapon_inventory_component()
	if is_instance_valid(inv):
		data["weapon_inventory"] = inv.get_save_data()

	return data


## Restores serialized player state, optionally preserving spawn transform during level transitions.
func load_save_data(data: Dictionary, apply_transform: bool = true) -> void:
	print("Player: Restoring serialized state data.")

	if is_instance_valid(locomotion_component):
		locomotion_component.reset_momentum()

	if apply_transform:
		var loaded_pos: Vector3 = global_position
		if data.has("pos_x"):
			loaded_pos.x = _extract_float_from_dict(data, "pos_x", loaded_pos.x)
		if data.has("pos_y"):
			loaded_pos.y = _extract_float_from_dict(data, "pos_y", loaded_pos.y)
		if data.has("pos_z"):
			loaded_pos.z = _extract_float_from_dict(data, "pos_z", loaded_pos.z)

		global_position = loaded_pos
		if data.has("rot_y"):
			global_rotation.y = _extract_float_from_dict(data, "rot_y", global_rotation.y)

		if is_instance_valid(camera_controller):
			var pitch: float = camera_controller.global_rotation.x
			var yaw: float = camera_controller.global_rotation.y
			if data.has("head_rot_x"):
				pitch = _extract_float_from_dict(data, "head_rot_x", pitch)
			if data.has("head_rot_y"):
				yaw = _extract_float_from_dict(data, "head_rot_y", yaw)
			camera_controller.global_rotation = Vector3(pitch, yaw, 0.0)

	var has_explicit_zero_health: bool = false
	if data.has("health"):
		var raw_health: Variant = data.get("health")
		if (
			(raw_health is int and int(raw_health) <= 0)
			or (raw_health is float and float(raw_health) <= 0.0)
		):
			has_explicit_zero_health = true

	if is_instance_valid(stats_component):
		stats_component.load_save_data(data)

	if data.has("weapon_inventory"):
		var raw_inv: Variant = data.get("weapon_inventory")
		if raw_inv is Dictionary:
			var inv: WeaponInventoryComponent = _resolve_weapon_inventory_component()
			if is_instance_valid(inv):
				inv.load_save_data(raw_inv as Dictionary)

	var is_living_player: bool = (
		not has_explicit_zero_health
		and (not is_instance_valid(health_component) or health_component.current_health > 0)
	)
	if is_living_player:
		is_dead = false
		if is_instance_valid(locomotion_component):
			locomotion_component.set_physics_active(true)
		_sync_state_machine_process_mode()


## Resolves the player's [WeaponInventoryComponent] via cached reference or child lookup.
func _resolve_weapon_inventory_component() -> WeaponInventoryComponent:
	if is_instance_valid(weapon_inventory_component):
		return weapon_inventory_component
	if (
		is_instance_valid(interaction_component)
		and is_instance_valid(interaction_component.weapon_inventory)
	):
		return interaction_component.weapon_inventory
	var found: Node = NodeQuery.find_first_child_of_type(self, WeaponInventoryComponent)
	if found is WeaponInventoryComponent:
		weapon_inventory_component = found as WeaponInventoryComponent
		return weapon_inventory_component
	return null


## Synchronizes [member state_machine] process mode with current input-block and flight state.
func _sync_state_machine_process_mode() -> void:
	if not is_instance_valid(state_machine):
		return
	var disable_states: bool = (
		_is_input_blocked() or (is_instance_valid(system_menu) and system_menu.flying)
	)
	state_machine.process_mode = (
		Node.PROCESS_MODE_DISABLED if disable_states else Node.PROCESS_MODE_INHERIT
	)


## Restores or disables [member state_machine] immediately when pause state changes.
func _on_system_menu_pause_toggled(_paused: bool) -> void:
	_sync_state_machine_process_mode()


## Forwards rain entrance notification to [member environment_component].
func enter_rain_volume() -> void:
	print("Player: Entering rain volume.")
	if is_instance_valid(environment_component):
		environment_component.enter_rain_volume()


## Forwards rain exit notification to [member environment_component].
func exit_rain_volume() -> void:
	print("Player: Exiting rain volume.")
	if is_instance_valid(environment_component):
		environment_component.exit_rain_volume()


## Sets or transitions screen drunk distortion and camera sway weight.
func set_drunk_intensity(intensity: float, duration: float = 0.6) -> void:
	print("Player: Setting drunk intensity -> ", intensity, " over ", duration, "s.")
	if is_instance_valid(drunk_effect) and drunk_effect.has_method(&"transition_intensity"):
		drunk_effect.call(&"transition_intensity", intensity, duration)
	else:
		Events.drunk_intensity_changed.emit(intensity, duration)


## Starts guide rail slide movement along target spline [param stick].
func enter_path_slide(stick: Node3D) -> void:
	print("Player: Entering rail slide.")

	if is_instance_valid(locomotion_component):
		locomotion_component.reset_momentum()

	if is_instance_valid(state_machine):
		state_machine.transition_to(STATE_PATH_SLIDE, {"stick": stick})


## Exits rail slide state into airborne state.
func exit_path_slide() -> void:
	print("Player: Exiting rail slide.")
	if is_instance_valid(state_machine):
		state_machine.transition_to(STATE_AIR)


## Launches player along [param throw_vel] impulse vector.
func launch_from_path(throw_vel: Vector3) -> void:
	print("Player: Launching from path with velocity: ", throw_vel)
	velocity = throw_vel
	if is_instance_valid(state_machine):
		state_machine.transition_to(STATE_AIR, {"release_dir": throw_vel})


## Routes damage reduction to [member health_component].
func take_damage(amount: int, source_position: Vector3 = Vector3.INF) -> void:
	print("Player: Routing damage to HealthComponent: ", amount)
	if is_instance_valid(health_component):
		health_component.take_damage(amount, source_position)


## Routes health point recovery to [member health_component].
func heal(amount: int) -> void:
	print("Player: Routing healing to HealthComponent: ", amount)
	if is_instance_valid(health_component):
		health_component.heal(amount)


## Applies impulse force [param force] and enters airborne state.
func apply_knockback(force: Vector3) -> void:
	print("Player: Applying knockback force and transitioning to Air state.")
	if is_instance_valid(state_machine):
		state_machine.transition_to(STATE_AIR, {"knockback_force": force})


## Enters vacuum tube transport sequence with [param tube_node].
func enter_tube(tube_node: Node3D) -> void:
	print("Player: Entering vacuum tube state.")
	if is_instance_valid(locomotion_component):
		locomotion_component.reset_momentum()
	if is_instance_valid(state_machine):
		state_machine.transition_to(STATE_TUBE, {"tube": tube_node})


## Ejects player from vacuum tube with [param throw_vel] velocity.
func exit_tube(throw_vel: Vector3) -> void:
	print("Player: Exiting tube with impulse velocity: ", throw_vel)
	launch_from_path(throw_vel)


## Configures wolf form state, adjusts locomotion scalars, and locks armaments.
func set_wolf_mode(active: bool) -> void:
	print("Player: Setting wolf mode active state to: ", active)
	is_wolf_mode = active

	Events.wolf_vision_toggled.emit(active)

	if is_instance_valid(wolf_hands) and wolf_hands.has_method(&"set_active"):
		wolf_hands.call(&"set_active", active)

	if is_instance_valid(weapon_inventory_component):
		weapon_inventory_component.set_process(not active)
		if is_instance_valid(weapon_inventory_component.weapon_holder):
			weapon_inventory_component.weapon_holder.visible = not active

	if is_instance_valid(locomotion_component):
		if active:
			locomotion_component.walking_speed = 7.0
			locomotion_component.sprinting_speed = 10.0
		else:
			locomotion_component.walking_speed = 5.0
			locomotion_component.sprinting_speed = 6.5


## Evaluates whether machine or terminal interaction is allowed.
func can_interact_with_machinery() -> bool:
	if is_wolf_mode:
		print("Player: Wolf form cannot operate machinery.")
		Events.hint_requested.emit(tr("Wolves cannot operate machinery."), 2.0)
		return false
	return true


## Triggers an Advisor psychic attack distortion pulse across the player UI.
func trigger_psychic_pulse(duration: float = 1.2) -> void:
	print("Player: Triggering Advisor psychic pulse (duration=", duration, ").")
	Events.advisor_psychic_pulse_requested.emit(duration, 1.0, Vector2(0.5, 0.5))


## Triggers an Advisor psychic attack pulse anchored to [param source_node] in 3D space.
func trigger_psychic_pulse_from(source_node: Node3D) -> void:
	print("Player: Triggering Advisor psychic pulse from node: ", source_node)
	Events.advisor_psychic_pulse_from_requested.emit(source_node, 1.2, 1.0)


## Sets sustained Advisor psychic distortion [param intensity] on the player UI.
func set_psychic_intensity(intensity: float) -> void:
	print("Player: Setting sustained Advisor psychic intensity -> ", intensity)
	Events.advisor_psychic_intensity_requested.emit(intensity)


## Toggles Bella's outstretched first-person psychic brace pose and hides held weapons.
func set_psychic_brace_active(active: bool) -> void:
	if _is_psychic_bracing == active:
		return
	_is_psychic_bracing = active
	print("Player: Setting psychic brace active -> ", active)

	if is_instance_valid(bella_body) and bella_body.has_method(&"set_psychic_brace_active"):
		bella_body.call(&"set_psychic_brace_active", active)

	if (
		is_instance_valid(weapon_inventory_component)
		and is_instance_valid(weapon_inventory_component.weapon_holder)
	):
		var holder: Node3D = weapon_inventory_component.weapon_holder
		if active:
			_weapon_holder_was_visible = holder.visible
			holder.visible = false
		else:
			holder.visible = _weapon_holder_was_visible


## Captures and locks the mouse cursor for first-person gameplay.
func _capture_mouse() -> void:
	print("Player: Capturing mouse cursor.")
	if not is_inside_tree():
		return
	await get_tree().process_frame
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Evaluates whether player input is blocked by UI, pause, or death.
func _is_input_blocked() -> bool:
	var is_console_open: bool = is_instance_valid(in_game_console) and in_game_console.visible
	var is_operating: bool = (
		is_instance_valid(interaction_component) and interaction_component.is_operating_machine
	)
	var is_menu_locked: bool = (
		is_instance_valid(system_menu)
		and (system_menu.is_paused or system_menu.is_menu_open or system_menu.is_stunned)
	)
	return is_menu_locked or is_console_open or is_operating or is_dead or is_cinematic_locked


## Dispatches surroundings description requests from gesture manager.
func _handle_describe_input() -> void:
	if not is_instance_valid(GestureInputManager):
		return

	if GestureInputManager.is_action_just_triggered(ACTION_DESCRIBE):
		print("Player: Describe surroundings triggered via gesture manager.")
		Events.describe_surroundings_requested.emit(self)


## Handles player death, disables physics, and broadcasts death state.
func _on_player_died() -> void:
	print("Player: Death detected. Locking controls and broadcasting event.")
	is_dead = true
	velocity = Vector3.ZERO

	var current_death_state: int = DeathScreen.DeathState.WALKING

	if is_instance_valid(locomotion_component):
		locomotion_component.set_physics_active(false)

		if locomotion_component.crouching:
			current_death_state = DeathScreen.DeathState.CROUCHING
			print("Player: Death state evaluated as CROUCHING.")
		elif locomotion_component.did_run_recently():
			current_death_state = DeathScreen.DeathState.SPRINTING
			print("Player: Death state evaluated as SPRINTING.")
		else:
			print("Player: Death state evaluated as WALKING.")

	Events.player_died.emit(current_death_state)


## Attaches player to zipline traversal segment.
func _on_zipline_grabbed(zipline_node: Node3D, start_pos: Vector3, end_pos: Vector3) -> void:
	print("Player: Traversing zipline segment.")
	if is_instance_valid(environment_component):
		environment_component.enter_zipline(zipline_node, start_pos, end_pos)


## Extracts a float value from a [Dictionary] safely handling [Variant] types and NaN/Inf guards.
func _extract_float_from_dict(source: Dictionary, key: String, default_val: float) -> float:
	var raw_val: Variant = source.get(key, default_val)
	if raw_val is float:
		var float_val: float = raw_val
		return float_val if is_finite(float_val) else default_val
	if raw_val is int:
		var int_val: int = raw_val
		return float(int_val)
	return default_val


## Zero-allocation floor scan updating sand and ice surface state.
func _update_floor_surface_detection() -> void:
	var on_sand: bool = false
	var on_ice: bool = false

	if is_on_floor():
		var collision_count: int = get_slide_collision_count()
		for i: int in range(collision_count):
			var collision: KinematicCollision3D = get_slide_collision(i)
			if collision.get_normal().dot(up_direction) > 0.5:
				var floor_node: Node = collision.get_collider() as Node
				if is_instance_valid(floor_node):
					var parent_node: Node = floor_node.get_parent()
					if (
						floor_node.is_in_group(GROUP_SAND)
						or (is_instance_valid(parent_node) and parent_node.is_in_group(GROUP_SAND))
					):
						on_sand = true
					if (
						floor_node.is_in_group(GROUP_ICE)
						or (is_instance_valid(parent_node) and parent_node.is_in_group(GROUP_ICE))
					):
						on_ice = true

	if on_sand != is_on_sand_surface:
		is_on_sand_surface = on_sand
		print("Player: Sand surface changed -> ", is_on_sand_surface)
		Events.sand_surface_toggled.emit(is_on_sand_surface)

	if on_ice != is_on_ice_surface:
		is_on_ice_surface = on_ice
		print("Player: Ice surface changed -> ", is_on_ice_surface)
		Events.ice_surface_toggled.emit(is_on_ice_surface)


## Logs entrance into water detector [param area] volume.
func _on_water_detector_area_entered(area: Area3D) -> void:
	print("Player: Entered water volume -> ", area.name)


## Logs exit from water detector [param area] volume.
func _on_water_detector_area_exited(area: Area3D) -> void:
	print("Player: Exited water volume -> ", area.name)


## Handles direct health change requests dispatched via [Events].
func _on_health_set_requested(amount: int) -> void:
	print("Player: Health set requested via event bus -> ", amount)
	if is_instance_valid(health_component):
		health_component.current_health = amount
		health_component.health_changed.emit(amount)
		if health_component.is_player_health:
			Events.player_health_changed.emit(amount)
		if amount <= 0:
			_on_player_died()


## Handles flight mode toggles dispatched via [Events].
func _on_flight_mode_toggled(is_flying: bool) -> void:
	print("Player: Flight mode toggled via event bus -> ", is_flying)
	if is_instance_valid(system_menu):
		system_menu.flying = is_flying
	if is_instance_valid(locomotion_component):
		locomotion_component.set_physics_active(not is_flying)


## Updates cinematic lock state and halts locomotion momentum.
func _on_cinematic_lock_requested(locked: bool) -> void:
	print("Player: Cinematic lock state updated -> ", locked)
	is_cinematic_locked = locked
	if locked:
		velocity = Vector3.ZERO
		if is_instance_valid(locomotion_component):
			locomotion_component.set_physics_active(false)
	elif is_instance_valid(locomotion_component):
		locomotion_component.set_physics_active(true)


## Relays Advisor psychic pulse completion for [EventSequenceTrigger] WAIT_SIGNAL steps.
func _on_advisor_psychic_pulse_finished() -> void:
	psychic_pulse_finished.emit()
