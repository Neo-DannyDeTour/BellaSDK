## Interactive floor-mounted hand winch that rotates and drives a [RailMovingPlatform].
class_name HandWinch
extends StaticBody3D

## Emitted when the player cranks the winch ([param pulling] = true toward winch).
signal winch_toggled(pulling: bool)

## Optional default mechanical crank sound path played while turning the windlass.
const DEFAULT_CRANK_SFX_PATH: String = "res://assets/sounds/Valve_Move.wav"

## Minimum squared span distance required to orient the steel cable mesh.
const MIN_CABLE_SPAN_SQ: float = 0.0001

@export_group("Platform Link")
## Moving platform driven by this hand winch.
@export var target_platform: RailMovingPlatform

## Number of full drum/crank revolutions across the platform's entire travel span.
@export var crank_turns_per_trip: float = 8.0

@export_group("Audio & Prompts")
## Mechanical winch audio stream played via [AudioPool] during movement.
@export var crank_sfx: AudioStream = null

## Prompt shown when next interaction will pull the platform toward the winch.
@export var prompt_pull: String = "Turn Winch (Pull)"

## Prompt shown when next interaction will send the platform away from the winch.
@export var prompt_return: String = "Turn Winch (Return)"

@export_group("Internal References")
## Rotating cable drum mesh node inside the winch model.
@export var drum_node: Node3D

## Rotating crank arm mesh node inside the winch model.
@export var crank_node: Node3D

## Cable exit point at the winch fairlead roller.
@export var cable_origin: Marker3D

## Cylinder mesh stretched dynamically between [member cable_origin] and platform.
@export var cable_mesh: MeshInstance3D

## Interaction component receiving player crosshair focus and use input.
@export var interact_component: InteractComponent

## Highlight component controlling focus outline shaders.
@export var highlight_component: HighlightComponent

## Contextual 3D prompt label displayed when focused.
@export var prompt_label: Label3D

## Active pooled audio player reference for stopping SFX upon platform arrival.
var _active_sfx_player: AudioStreamPlayer3D


## Connects signals, validates components, and synchronizes initial cable pose.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)

	assert(is_instance_valid(interact_component), "HandWinch requires InteractComponent.")
	if crank_sfx == null:
		crank_sfx = AssetResolver.get_audio(DEFAULT_CRANK_SFX_PATH, &"interactables_audio")

	if is_instance_valid(interact_component):
		interact_component.focused.connect(_on_focused)
		interact_component.unfocused.connect(_on_unfocused)

	if is_instance_valid(target_platform):
		target_platform.progress_changed.connect(_on_platform_progress_changed)
		target_platform.movement_finished.connect(_on_platform_movement_finished)

	if is_instance_valid(prompt_label):
		prompt_label.visible = false
		_refresh_prompt_text()

	call_deferred(&"_sync_visuals_deferred")


## Cleans up active pooled audio playback when removed from the scene tree.
func _exit_tree() -> void:
	_stop_crank_sfx()


## Handles player interaction dispatched by [InteractComponent].
func interact_with(_character: CharacterBody3D) -> void:
	if not is_instance_valid(target_platform):
		printerr("HandWinch: No target_platform assigned!")
		return

	var pulling: bool = target_platform.toggle_direction()
	print("HandWinch: Cranked -> ", "pulling platform" if pulling else "returning platform")
	_refresh_prompt_text()
	_play_crank_sfx()
	winch_toggled.emit(pulling)


## Syncs initial drum angle and cable alignment once transforms settle in tree.
func _sync_visuals_deferred() -> void:
	if not is_inside_tree():
		return
	var progress: float = (
		target_platform.get_progress() if is_instance_valid(target_platform) else 0.0
	)
	_apply_crank_angle(progress)
	_update_cable_visual()


## Shows contextual prompt when crosshair focuses the winch.
func _on_focused() -> void:
	if is_instance_valid(prompt_label):
		_refresh_prompt_text()
		prompt_label.visible = true


## Hides contextual prompt when crosshair leaves the winch.
func _on_unfocused() -> void:
	if is_instance_valid(prompt_label):
		prompt_label.visible = false


## Updates drum rotation, crank handle rotation, and live cable span as platform moves.
func _on_platform_progress_changed(progress: float) -> void:
	_apply_crank_angle(progress)
	_update_cable_visual()


## Stops crank SFX and refreshes prompt text when platform arrives at an endpoint.
func _on_platform_movement_finished(_at_target: bool) -> void:
	_stop_crank_sfx()
	_refresh_prompt_text()


## Rotates drum and crank handle around local X proportional to travel [param progress].
func _apply_crank_angle(progress: float) -> void:
	var angle_rad: float = progress * crank_turns_per_trip * TAU
	if is_instance_valid(drum_node):
		drum_node.rotation.x = angle_rad
	if is_instance_valid(crank_node):
		crank_node.rotation.x = angle_rad


## Aligns and scales the steel cable cylinder between winch fairlead and platform hitch.
func _update_cable_visual() -> void:
	if (
		not is_instance_valid(cable_mesh)
		or not is_instance_valid(cable_origin)
		or not is_instance_valid(target_platform)
	):
		return

	var anchor: Node3D = target_platform.get_cable_anchor()
	if not is_instance_valid(anchor):
		return

	var start_pos: Vector3 = cable_origin.global_position
	var end_pos: Vector3 = anchor.global_position
	var span_sq: float = start_pos.distance_squared_to(end_pos)
	if span_sq <= MIN_CABLE_SPAN_SQ:
		cable_mesh.visible = false
		return

	cable_mesh.visible = true
	cable_mesh.global_transform = MathUtils.calculate_cylinder_span_transform(start_pos, end_pos)
	cable_mesh.scale = Vector3(1.0, sqrt(span_sq) * 0.5, 1.0)


## Updates the 3D prompt label text based on the next interaction direction.
func _refresh_prompt_text() -> void:
	if not is_instance_valid(prompt_label):
		return
	var next_is_return: bool = (
		is_instance_valid(target_platform) and target_platform.is_targeting_end()
	)
	prompt_label.text = prompt_return if next_is_return else prompt_pull


## Plays mechanical crank audio at the winch position using [AudioPool].
func _play_crank_sfx() -> void:
	_stop_crank_sfx()
	if crank_sfx == null:
		return
	var audio_pool: Node = get_node_or_null("/root/AudioPool")
	if is_instance_valid(audio_pool) and audio_pool.has_method(&"play_sfx_3d"):
		var player: Variant = audio_pool.call(&"play_sfx_3d", crank_sfx, global_position)
		if player is AudioStreamPlayer3D:
			_active_sfx_player = player


## Stops any currently playing mechanical crank audio player.
func _stop_crank_sfx() -> void:
	if is_instance_valid(_active_sfx_player) and _active_sfx_player.playing:
		_active_sfx_player.stop()
	_active_sfx_player = null
